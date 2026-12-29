unit IndexSvc.Visibility;

{ ============================================================================
  IndexSvc.Visibility - Reparse-Safe Win32 Handle-Chain ACL Visibility Checker

  Contract (WO-DEEPBASE-L1-WP8 V3.1 Sec 3.3 & 3.5):
    - Always runs strictly OUTSIDE index SRWLOCK.
    - Impersonates caller token and walks path segment-by-segment using
      FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT.
    - Verifies FileAttributeTagInfo (no reparse traversal on ancestors) and
      FileIdInfo (64-bit VolumeSerialNumber + 128-bit FILE_ID_128).
    - Fail-closed: missing token, access denied, or errors never yield vrAllowed.
    - Zero Vcl.*, Indy, Commerce, Everything, or FileWatcher dependencies.
  ============================================================================ }

interface

uses
  System.SysUtils,
  Winapi.Windows,
  DeepBase.FS.IndexContract;

type
  TDbVisibilityCheckResult = (vrAllowed, vrDenied, vrRetryNeeded, vrError);

  TDbCallerVisContext = record
    TokenHandle: THandle;
    ContextId: string;
    PolicyDigest: string;
  end;

  IDbVisibilityChecker = interface
    ['{D7E21054-63AB-4F08-B421-9A3C0D881E12}']
    function CheckPathChain(const Caller: TDbCallerVisContext;
      const VolumeRoot: string; VolumeSerial: UInt64;
      const ChainFileIds: TArray<TDbFileId128>;
      const ChainNames: TArray<string>;
      RequireListOnLast: Boolean): TDbVisibilityCheckResult;
  end;

  // Production Win32 checker: impersonates caller outside SRWLOCK and walks
  // segment-by-segment with FILE_FLAG_BACKUP_SEMANTICS | OPEN_REPARSE_POINT,
  // checking FileAttributeTagInfo + FileIdInfo against expected identity.
  TWin32ReparseSafeVisibilityChecker = class(TInterfacedObject, IDbVisibilityChecker)
  public
    function BeginCallerImpersonation(const Caller: TDbCallerVisContext): Boolean;
    procedure EndCallerImpersonation;
    function CheckSingleSegmentImpersonated(const FullPath: string;
      VolumeSerial: UInt64; const ExpectedFileId: TDbFileId128;
      RequireListAccess: Boolean; out IsReparsePoint: Boolean): TDbVisibilityCheckResult;
    function CheckPathChain(const Caller: TDbCallerVisContext;
      const VolumeRoot: string; VolumeSerial: UInt64;
      const ChainFileIds: TArray<TDbFileId128>;
      const ChainNames: TArray<string>;
      RequireListOnLast: Boolean): TDbVisibilityCheckResult;
  end;

implementation

const
  CFileAttributeTagInfoClass = 9;
  CFileIdInfoClass = 18;
  CFileFlagOpenReparse = $00200000;

type
  TFileAttributeTagInfoRec = record
    FileAttributes: DWORD;
    ReparseTag: DWORD;
  end;

  TFileIdInfoRec = record
    VolumeSerialNumber: UInt64;
    FileId: TDbFileId128;
  end;

function ImpersonateLoggedOnUser(hToken: THandle): BOOL; stdcall;
  external 'advapi32.dll' name 'ImpersonateLoggedOnUser';
function RevertToSelf: BOOL; stdcall;
  external 'advapi32.dll' name 'RevertToSelf';
function GetFileInformationByHandleEx(hFile: THandle;
  FileInformationClass: DWORD; lpFileInformation: Pointer;
  dwBufferSize: DWORD): BOOL; stdcall;
  external 'kernel32.dll' name 'GetFileInformationByHandleEx';

{ TWin32ReparseSafeVisibilityChecker }

function TWin32ReparseSafeVisibilityChecker.BeginCallerImpersonation(
  const Caller: TDbCallerVisContext): Boolean;
begin
  if Caller.TokenHandle = 0 then
    Exit(False);
  Result := ImpersonateLoggedOnUser(Caller.TokenHandle);
end;

procedure TWin32ReparseSafeVisibilityChecker.EndCallerImpersonation;
begin
  RevertToSelf;
end;

function TWin32ReparseSafeVisibilityChecker.CheckSingleSegmentImpersonated(
  const FullPath: string; VolumeSerial: UInt64;
  const ExpectedFileId: TDbFileId128; RequireListAccess: Boolean;
  out IsReparsePoint: Boolean): TDbVisibilityCheckResult;
var
  Desired: DWORD;
  hItem: THandle;
  TagInfo: TFileAttributeTagInfoRec;
  IdInfo: TFileIdInfoRec;
  Err: DWORD;
begin
  IsReparsePoint := False;
  if RequireListAccess then
    Desired := FILE_LIST_DIRECTORY or FILE_READ_ATTRIBUTES
  else
    Desired := FILE_READ_ATTRIBUTES;

  hItem := CreateFileW(PWideChar(FullPath), Desired,
    FILE_SHARE_READ or FILE_SHARE_WRITE or FILE_SHARE_DELETE,
    nil, OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS or CFileFlagOpenReparse, 0);
  if hItem = INVALID_HANDLE_VALUE then
  begin
    Err := GetLastError;
    if (Err = ERROR_ACCESS_DENIED) or (Err = ERROR_FILE_NOT_FOUND) or
       (Err = ERROR_PATH_NOT_FOUND) then
      Exit(vrDenied);
    if Err = ERROR_SHARING_VIOLATION then
      Exit(vrRetryNeeded);
    Exit(vrError);
  end;
  try
    TagInfo := System.Default(TFileAttributeTagInfoRec);
    if not GetFileInformationByHandleEx(hItem, CFileAttributeTagInfoClass,
      @TagInfo, SizeOf(TagInfo)) then
      Exit(vrError);
    IsReparsePoint := (TagInfo.FileAttributes and FILE_ATTRIBUTE_REPARSE_POINT) <> 0;
    IdInfo := System.Default(TFileIdInfoRec);
    if not GetFileInformationByHandleEx(hItem, CFileIdInfoClass,
      @IdInfo, SizeOf(IdInfo)) then
      Exit(vrError);
    if (VolumeSerial <> 0) and (IdInfo.VolumeSerialNumber <> VolumeSerial) and
       ((VolumeSerial > $FFFFFFFF) or ((IdInfo.VolumeSerialNumber and $FFFFFFFF) <> VolumeSerial)) then
      Exit(vrDenied);
    if (not ExpectedFileId.IsZero) and (not IdInfo.FileId.Equals(ExpectedFileId)) then
      Exit(vrRetryNeeded);
    Result := vrAllowed;
  finally
    CloseHandle(hItem);
  end;
end;

function TWin32ReparseSafeVisibilityChecker.CheckPathChain(
  const Caller: TDbCallerVisContext; const VolumeRoot: string;
  VolumeSerial: UInt64; const ChainFileIds: TArray<TDbFileId128>;
  const ChainNames: TArray<string>; RequireListOnLast: Boolean): TDbVisibilityCheckResult;
var
  I, LastIdx: Integer;
  CurPath: string;
  IsReparse: Boolean;
begin
  if Caller.TokenHandle = 0 then
    Exit(vrDenied);
  if (Length(ChainNames) = 0) or (Length(ChainNames) <> Length(ChainFileIds)) then
    Exit(vrDenied);

  if not BeginCallerImpersonation(Caller) then
    Exit(vrError);
  try
    CurPath := IncludeTrailingPathDelimiter(VolumeRoot);
    LastIdx := High(ChainNames);
    for I := 0 to LastIdx do
    begin
      if I > 0 then
        CurPath := ExcludeTrailingPathDelimiter(CurPath) + '\' + ChainNames[I];
      Result := CheckSingleSegmentImpersonated(CurPath, VolumeSerial,
        ChainFileIds[I], (I < LastIdx) or RequireListOnLast, IsReparse);
      if Result <> vrAllowed then
        Exit;
      if (I < LastIdx) and IsReparse then
        Exit(vrDenied);
    end;
    Result := vrAllowed;
  finally
    EndCallerImpersonation;
  end;
end;

end.
