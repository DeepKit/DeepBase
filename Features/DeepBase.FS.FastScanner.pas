unit DeepBase.FS.FastScanner;

{ ============================================================================
  DeepBase.FS.FastScanner - Streaming Unordered Win32 Directory Scanner

  Contract (WO-20261220-DEEPBASE-FS-SCAN-QUERY):
    - Lives in DeepBasePlatform.dpk; zero coupling to DeepBase.FileWatcher.
    - Non-recursive LIFO unordered streaming using FindFirstFileExW with
      FindExInfoBasic + FIND_FIRST_EX_LARGE_FETCH (falls back to 0 on
      ERROR_INVALID_PARAMETER).
    - No default excludes, no reserved-device filter, no built-in sorting.
    - Transparently applies extended-length '\\?\' / '\\?\UNC\' prefix for
      Win32 API calls while keeping emitted Entry.Path in caller's format.
    - FollowReparsePoints uses a visited NTFS FileID set (each unique target
      directory enumerated once; cycles broken cleanly).
  ============================================================================ }

interface

uses
  System.SysUtils,
  System.Classes,
  System.Generics.Collections,
  {$IFDEF MSWINDOWS}
  Winapi.Windows;
  {$ELSE}
  System.Types;
  {$ENDIF}

const
  DB_FIND_FIRST_EX_LARGE_FETCH = $00000002;

type
  TDbScanEntry = record
    Path: string;
    IsDirectory: Boolean;
    Attributes: Cardinal;
    Size: UInt64;
    LastWriteTime: {$IFDEF MSWINDOWS}TFileTime{$ELSE}Int64{$ENDIF};
  end;

  TDbScanOptions = record
    IncludeFiles: Boolean;
    IncludeDirectories: Boolean;
    Recurse: Boolean;
    FollowReparsePoints: Boolean;
    class function Default: TDbScanOptions; static;
  end;

  TDbScanCallback = reference to function(const Entry: TDbScanEntry): Boolean;
  TDbBeforeEnterDirCallback = reference to function(const DirPath: string): Boolean;
  TDbScanErrorAction = (seaSkipSubtree, seaAbort);
  TDbScanErrorCallback = reference to function(const DirPath: string;
    ErrorCode: Cardinal): TDbScanErrorAction;
  TDbScanCompletion = (scComplete, scPartial, scCancelled, scFailed);

  TDbScanSummary = record
    Completion: TDbScanCompletion;
    ErrorCount: Integer;
    PrunedDirCount: Integer;
    FirstErrorCode: Cardinal;
    FirstErrorPath: string;
  end;

  {$IFDEF MSWINDOWS}
  IDbFsFindBackend = interface
    ['{7D3A9E21-4B6C-48F2-91A4-3E7C5B8D2001}']
    function FindFirst(const Pattern: string; AdditionalFlags: Cardinal;
      out FindData: TWin32FindDataW; out LastError: Cardinal): THandle;
    function FindNext(Handle: THandle; out FindData: TWin32FindDataW;
      out LastError: Cardinal): Boolean;
    procedure FindClose(Handle: THandle);
    function TryGetDirectoryIdentity(const DirPath: string;
      out IdentityKey: string): Boolean;
  end;

  TWin32FsFindBackend = class(TInterfacedObject, IDbFsFindBackend)
  public
    function FindFirst(const Pattern: string; AdditionalFlags: Cardinal;
      out FindData: TWin32FindDataW; out LastError: Cardinal): THandle;
    function FindNext(Handle: THandle; out FindData: TWin32FindDataW;
      out LastError: Cardinal): Boolean;
    procedure FindClose(Handle: THandle);
    function TryGetDirectoryIdentity(const DirPath: string;
      out IdentityKey: string): Boolean;
  end;
  {$ENDIF}

function FormatWin32ScanPattern(const DirPath: string): string;
function ScanDirectory(const Root: string; const Options: TDbScanOptions;
  const OnEntry: TDbScanCallback;
  const OnError: TDbScanErrorCallback = nil): Boolean;
function ScanDirectoryEx(const Root: string; const Options: TDbScanOptions;
  const OnEntry: TDbScanCallback;
  const OnError: TDbScanErrorCallback = nil;
  const OnBeforeEnterDir: TDbBeforeEnterDirCallback = nil): TDbScanSummary;
{$IFDEF MSWINDOWS}
function ScanDirectoryWithBackend(const Root: string;
  const Options: TDbScanOptions; const OnEntry: TDbScanCallback;
  const OnError: TDbScanErrorCallback; const Backend: IDbFsFindBackend): Boolean;
function ScanDirectoryWithBackendEx(const Root: string;
  const Options: TDbScanOptions; const OnEntry: TDbScanCallback;
  const OnError: TDbScanErrorCallback; const Backend: IDbFsFindBackend;
  const OnBeforeEnterDir: TDbBeforeEnterDirCallback = nil): TDbScanSummary;
{$ENDIF}

implementation

const
  EXTENDED_PATH_THRESHOLD = 248;

function NormalizeDirForJoin(const ADir: string): string;
begin
  Result := StringReplace(Trim(ADir), '/', '\', [rfReplaceAll]);
  if (Length(Result) > 3) and (Result[Length(Result)] = '\') then
    Result := ExcludeTrailingPathDelimiter(Result)
  else if (Length(Result) = 2) and (Result[2] = ':') then
    Result := Result + '\';
end;

function JoinChildPath(const ADir, AName: string): string;
begin
  if (ADir <> '') and (ADir[Length(ADir)] = '\') then
    Result := ADir + AName
  else
    Result := ADir + '\' + AName;
end;

function ToExtendedWin32Path(const APath: string): string;
var
  S: string;
begin
  S := StringReplace(Trim(APath), '/', '\', [rfReplaceAll]);
  if S = '' then
    Exit('');
  if (Length(S) >= 4) and (Copy(S, 1, 4) = '\\?\') then
    Exit(S);
  if Length(S) >= EXTENDED_PATH_THRESHOLD then
  begin
    if (Length(S) >= 2) and (S[1] = '\') and (S[2] = '\') then
      Exit('\\?\UNC\' + Copy(S, 3, MaxInt));
    Exit('\\?\' + S);
  end;
  Result := S;
end;

function FormatWin32ScanPattern(const DirPath: string): string;
var
  LBase: string;
begin
  LBase := ToExtendedWin32Path(DirPath);
  if LBase = '' then
    Exit('');
  if LBase[Length(LBase)] = '\' then
    Result := LBase + '*'
  else
    Result := LBase + '\*';
end;

{ TDbScanOptions }

class function TDbScanOptions.Default: TDbScanOptions;
begin
  Result.IncludeFiles := True;
  Result.IncludeDirectories := False;
  Result.Recurse := True;
  Result.FollowReparsePoints := False;
end;

{$IFDEF MSWINDOWS}
{ TWin32FsFindBackend }

function TWin32FsFindBackend.FindFirst(const Pattern: string;
  AdditionalFlags: Cardinal; out FindData: TWin32FindDataW;
  out LastError: Cardinal): THandle;
begin
  FindData := Default(TWin32FindDataW);
  Result := FindFirstFileExW(PWideChar(Pattern), FindExInfoBasic, @FindData,
    FindExSearchNameMatch, nil, AdditionalFlags);
  if Result = INVALID_HANDLE_VALUE then
    LastError := GetLastError
  else
    LastError := ERROR_SUCCESS;
end;

function TWin32FsFindBackend.FindNext(Handle: THandle;
  out FindData: TWin32FindDataW; out LastError: Cardinal): Boolean;
begin
  FindData := Default(TWin32FindDataW);
  Result := FindNextFileW(Handle, FindData);
  if Result then
    LastError := ERROR_SUCCESS
  else
    LastError := GetLastError;
end;

procedure TWin32FsFindBackend.FindClose(Handle: THandle);
begin
  if Handle <> INVALID_HANDLE_VALUE then
    Winapi.Windows.FindClose(Handle);
end;

function TWin32FsFindBackend.TryGetDirectoryIdentity(const DirPath: string;
  out IdentityKey: string): Boolean;
var
  LOpenPath: string;
  LHDir: THandle;
  LInfo: TByHandleFileInformation;
begin
  Result := False;
  IdentityKey := '';
  LOpenPath := ToExtendedWin32Path(DirPath);
  if LOpenPath = '' then
    Exit;
  // Desired access 0 queries volume/file index metadata without requiring read ACLs.
  LHDir := CreateFileW(PWideChar(LOpenPath), 0,
    FILE_SHARE_READ or FILE_SHARE_WRITE or FILE_SHARE_DELETE,
    nil, OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS, 0);
  if LHDir = INVALID_HANDLE_VALUE then
    Exit;
  try
    LInfo := Default(TByHandleFileInformation);
    if GetFileInformationByHandle(LHDir, LInfo) and
       ((LInfo.nFileIndexHigh <> 0) or (LInfo.nFileIndexLow <> 0)) then
    begin
      IdentityKey := Format('id:%.8x:%.8x:%.8x',
        [LInfo.dwVolumeSerialNumber, LInfo.nFileIndexHigh, LInfo.nFileIndexLow]);
      Result := True;
    end;
  finally
    CloseHandle(LHDir);
  end;
end;

function ScanDirectoryWithBackendEx(const Root: string;
  const Options: TDbScanOptions; const OnEntry: TDbScanCallback;
  const OnError: TDbScanErrorCallback; const Backend: IDbFsFindBackend;
  const OnBeforeEnterDir: TDbBeforeEnterDirCallback): TDbScanSummary;
var
  LBackend: IDbFsFindBackend;
  LRootNorm: string;
  LPending: TList<string>;
  LVisited: TDictionary<string, Byte>;
  LCurrentDir: string;
  LPattern: string;
  LHandle: THandle;
  LData: TWin32FindDataW;
  LErr: Cardinal;
  LIsRoot: Boolean;
  LName: string;
  LFullPath: string;
  LIsDir: Boolean;
  LIsReparse: Boolean;
  LEntry: TDbScanEntry;
  LIdKey: string;
  LShouldDescend: Boolean;
  LAction: TDbScanErrorAction;

  procedure RecordError(const ADir: string; ACode: Cardinal; AIsRootFail: Boolean);
  begin
    Inc(Result.ErrorCount);
    if Result.FirstErrorCode = 0 then
    begin
      Result.FirstErrorCode := ACode;
      Result.FirstErrorPath := ADir;
    end;
    if AIsRootFail then
      Result.Completion := scFailed
    else if Result.Completion = scComplete then
      Result.Completion := scPartial;
  end;

begin
  Result := Default(TDbScanSummary);
  Result.Completion := scComplete;
  LRootNorm := NormalizeDirForJoin(Root);
  if LRootNorm = '' then
  begin
    RecordError(Root, ERROR_INVALID_PARAMETER, True);
    if Assigned(OnError) then
      OnError(Root, ERROR_INVALID_PARAMETER);
    Exit;
  end;

  if Backend <> nil then
    LBackend := Backend
  else
    LBackend := TWin32FsFindBackend.Create;

  LPending := TList<string>.Create;
  LVisited := nil;
  try
    if Options.Recurse and Options.FollowReparsePoints then
    begin
      LVisited := TDictionary<string, Byte>.Create;
      if LBackend.TryGetDirectoryIdentity(LRootNorm, LIdKey) then
        LVisited.AddOrSetValue(LIdKey, 1)
      else
      begin
        // Fail-closed: cannot prove root identity when following reparse points.
        RecordError(LRootNorm, ERROR_ACCESS_DENIED, False);
        if Assigned(OnError) and (OnError(LRootNorm, ERROR_ACCESS_DENIED) = seaAbort) then
        begin
          Result.Completion := scCancelled;
          Exit;
        end;
        LVisited.AddOrSetValue('path:' + LowerCase(LRootNorm), 1);
      end;
    end;

    LPending.Add(LRootNorm);
    LIsRoot := True;
    while LPending.Count > 0 do
    begin
      LCurrentDir := LPending[LPending.Count - 1];
      LPending.Delete(LPending.Count - 1);
      LPattern := FormatWin32ScanPattern(LCurrentDir);

      LHandle := LBackend.FindFirst(LPattern, DB_FIND_FIRST_EX_LARGE_FETCH, LData, LErr);
      if (LHandle = INVALID_HANDLE_VALUE) and (LErr = ERROR_INVALID_PARAMETER) then
        LHandle := LBackend.FindFirst(LPattern, 0, LData, LErr);

      if LHandle = INVALID_HANDLE_VALUE then
      begin
        RecordError(LCurrentDir, LErr, LIsRoot);
        if Assigned(OnError) then
        begin
          LAction := OnError(LCurrentDir, LErr);
          if LAction = seaAbort then
          begin
            Result.Completion := scCancelled;
            Exit;
          end;
        end;
        if LIsRoot then
          Exit;
        LIsRoot := False;
        Continue;
      end;
      LIsRoot := False;

      try
        repeat
          LName := string(LData.cFileName);
          if (LName <> '.') and (LName <> '..') then
          begin
            LFullPath := JoinChildPath(LCurrentDir, LName);
            LIsDir := (LData.dwFileAttributes and FILE_ATTRIBUTE_DIRECTORY) <> 0;
            LIsReparse := (LData.dwFileAttributes and FILE_ATTRIBUTE_REPARSE_POINT) <> 0;

            if (LIsDir and Options.IncludeDirectories) or
               ((not LIsDir) and Options.IncludeFiles) then
            begin
              LEntry.Path := LFullPath;
              LEntry.IsDirectory := LIsDir;
              LEntry.Attributes := LData.dwFileAttributes;
              if LIsDir then
                LEntry.Size := 0
              else
                LEntry.Size := (UInt64(LData.nFileSizeHigh) shl 32) or
                  UInt64(LData.nFileSizeLow);
              LEntry.LastWriteTime := LData.ftLastWriteTime;
              if Assigned(OnEntry) and (not OnEntry(LEntry)) then
              begin
                Result.Completion := scCancelled;
                Exit;
              end;
            end;

            if LIsDir and Options.Recurse then
            begin
              if LIsReparse and (not Options.FollowReparsePoints) then
                LShouldDescend := False
              else if Assigned(OnBeforeEnterDir) and (not OnBeforeEnterDir(LFullPath)) then
              begin
                Inc(Result.PrunedDirCount);
                LShouldDescend := False;
              end
              else if Options.FollowReparsePoints and (LVisited <> nil) then
              begin
                if LBackend.TryGetDirectoryIdentity(LFullPath, LIdKey) then
                begin
                  if LVisited.ContainsKey(LIdKey) then
                    LShouldDescend := False
                  else
                  begin
                    LVisited.Add(LIdKey, 1);
                    LShouldDescend := True;
                  end;
                end
                else
                begin
                  // Fail-closed: refuse recursion when target identity cannot be verified.
                  LShouldDescend := False;
                  RecordError(LFullPath, ERROR_ACCESS_DENIED, False);
                  if Assigned(OnError) then
                  begin
                    LAction := OnError(LFullPath, ERROR_ACCESS_DENIED);
                    if LAction = seaAbort then
                    begin
                      Result.Completion := scCancelled;
                      Exit;
                    end;
                  end;
                end;
              end
              else
                LShouldDescend := True;

              if LShouldDescend then
                LPending.Add(LFullPath);
            end;
          end;

          if not LBackend.FindNext(LHandle, LData, LErr) then
          begin
            if (LErr <> ERROR_NO_MORE_FILES) and (LErr <> ERROR_SUCCESS) then
            begin
              RecordError(LCurrentDir, LErr, False);
              if Assigned(OnError) then
              begin
                LAction := OnError(LCurrentDir, LErr);
                if LAction = seaAbort then
                begin
                  Result.Completion := scCancelled;
                  Exit;
                end;
              end;
            end;
            Break;
          end;
        until False;
      finally
        LBackend.FindClose(LHandle);
      end;
    end;
  finally
    LVisited.Free;
    LPending.Free;
  end;
end;

function ScanDirectoryWithBackend(const Root: string;
  const Options: TDbScanOptions; const OnEntry: TDbScanCallback;
  const OnError: TDbScanErrorCallback; const Backend: IDbFsFindBackend): Boolean;
var
  LSummary: TDbScanSummary;
begin
  LSummary := ScanDirectoryWithBackendEx(Root, Options, OnEntry, OnError, Backend, nil);
  // Preserve legacy contract: when caller explicitly supplied OnError and chose
  // seaSkipSubtree, return True; otherwise only scComplete returns True.
  Result := (LSummary.Completion = scComplete) or
    ((LSummary.Completion = scPartial) and Assigned(OnError));
end;
{$ENDIF}

function ScanDirectoryEx(const Root: string; const Options: TDbScanOptions;
  const OnEntry: TDbScanCallback; const OnError: TDbScanErrorCallback;
  const OnBeforeEnterDir: TDbBeforeEnterDirCallback): TDbScanSummary;
begin
  {$IFDEF MSWINDOWS}
  Result := ScanDirectoryWithBackendEx(Root, Options, OnEntry, OnError, nil,
    OnBeforeEnterDir);
  {$ELSE}
  Result := Default(TDbScanSummary);
  Result.Completion := scFailed;
  Result.ErrorCount := 1;
  Result.FirstErrorCode := 50;
  Result.FirstErrorPath := Root;
  if Assigned(OnError) then
    OnError(Root, 50);
  {$ENDIF}
end;

function ScanDirectory(const Root: string; const Options: TDbScanOptions;
  const OnEntry: TDbScanCallback;
  const OnError: TDbScanErrorCallback): Boolean;
var
  LSummary: TDbScanSummary;
begin
  {$IFDEF MSWINDOWS}
  LSummary := ScanDirectoryWithBackendEx(Root, Options, OnEntry, OnError, nil, nil);
  Result := (LSummary.Completion = scComplete) or
    ((LSummary.Completion = scPartial) and Assigned(OnError));
  {$ELSE}
  Result := False;
  if Assigned(OnError) then
    OnError(Root, 50);
  {$ENDIF}
end;

end.
