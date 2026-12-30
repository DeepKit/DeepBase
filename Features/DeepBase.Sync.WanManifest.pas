unit DeepBase.Sync.WanManifest;

{*******************************************************************************
  DeepBase.Sync.WanManifest - Keyed-HMAC Delta Journal, MAC Checkpoints,
  NTFS Ordinal Equivalence, SmallFilePack Per-File Commit & Conflict Convergence

  Gate 0:
  1. 复用检查：现有最近邻是 Features/DeepBase.Sync.StateStore.pas 与 Engine.pas。
  2. 不复用理由：StateStore 缺代际 delta 日志、HMAC 绑定 ckpt.v3、PackCommitJournal、
     条件提交与 NTFS 序数等价判定；独立单元避免改动既有 LAN 语义并严控行数。
  3. 落位：新路径是 DeepBase/AGENTS.md Layout 清单中的 Features（Features/DeepBase.Sync.WanManifest.pas）。
*******************************************************************************}

interface

uses
  System.SysUtils,
  System.Classes,
  System.Generics.Collections,
  System.SyncObjs,
  DeepBase.Sync.Types,
  DeepBase.Sync.WanTypes;

type
  TDbWanCheckpointV3 = record
    PairIdHex: string;
    LocalDeviceIdHex: string;
    PeerDeviceIdHex: string;
    RootInstanceGuid: string;
    RemoteGeneration: UInt64;
    ManifestHash: string;
    RelPath: string;
    ExpectedBaseSha256: string;
    TargetWholeSha256: string;
    TargetSize: Int64;
    ChunkSize: Integer;
    ChunkListHash: string;
    VerifiedBitmapBase64: string;
    CommitState: string;
    CkptSeq: UInt64;
  end;

  TDbWanSmallPackEntry = record
    RelPath: string;
    ExpectedBaseSha256: string;
    Entry: TDbSyncFileEntry;
    Data: TBytes;
  end;

  /// <summary>Keyed-HMAC delta log, checkpoint store, pack unpacker & conditional committer.</summary>
  TDbWanManifestStore = class
  private
    FRootDir: string;
    FMacKey: IDbSecretBuffer;
    FDeltaPath: string;
    FHeadPath: string;
    FCkptPath: string;
    FPackJournalPath: string;
    FHead: TDbWanManifestHead;
    FMaxRetainedRecords: Integer;
    FLock: TCriticalSection;
    FPackJournal: TDictionary<string, TDbWanPackFileStatus>;
    procedure LoadHead;
    procedure SaveHeadAtomic;
    procedure LoadPackJournal;
    procedure SavePackJournal;
    function ComputeDeltaMac16(const AHeader20, APayload: TBytes): TBytes16;
    function ComputeCkptMacHex(const ACkpt: TDbWanCheckpointV3): string;
    function RecoverTornDeltaLog: TList<TDbWanDeltaRecord>;
    procedure AppendDeltaInternal(const ARec: TDbWanDeltaRecord);
  public
    constructor Create(const ARootDir: string; const AStoreMacKey: IDbSecretBuffer;
      AMaxRetainedRecords: Integer = 50000);
    destructor Destroy; override;

    procedure AppendChange(AOp: TDbWanTombstoneOp; const ARelPath: string;
      const AEntry: TDbSyncFileEntry;
      const ADeletedFromWholeSha256: string = '';
      const ARenamedToPath: string = '');
    function GetHead: TDbWanManifestHead;
    function QueryDelta(ABaseGen: UInt64; AMaxBytes: Integer;
      out AExpiredFallback: Boolean): TArray<TDbWanDeltaRecord>;
    procedure CompactRetainFrom(AMinKeepGen: UInt64);
    function HasBlockingTombstone(const ARelPath: string; ABaseGen: UInt64;
      const AIncomingWholeSha256: string): Boolean;

    procedure SaveCheckpointV3(const ACkpt: TDbWanCheckpointV3);
    function TryLoadCheckpointV3(const APairIdHex, ARootGuid: string;
      ARemoteGen: UInt64; AChunkSize: Integer; const AChunkListHash: string;
      out ACkpt: TDbWanCheckpointV3): Boolean;
    procedure ClearCheckpointV3;

    function CommitFileIfMatch(const ATempPartPath, ARelPath: string;
      const AExpectedBaseSha256: string;
      const ANewEntry: TDbSyncFileEntry;
      const ABaseGen: UInt64;
      out ADetail: string): TDbWanCommitResult;

    function ApplySmallFilePack(const APackId: string; ABaseGen: UInt64;
      const AEntries: TArray<TDbWanSmallPackEntry>): TArray<TDbWanPackFileResult>;

    function ScanUploadGeneration(const ABaseline: TArray<TDbSyncFileEntry>;
      out ADeferredHotPaths: TArray<string>;
      AUtcNowFileTime100ns: Int64 = 0;
      ACoolOffMs: Integer = DB_WAN_HOT_FILE_COOLOFF_MS): TArray<TDbSyncFileEntry>;

    property RootDir: string read FRootDir;
  end;

function NormalizeUnicodeNfc(const S: string): string;
function AreWindowsPathsEquivalent(const ADirHint, APathA, APathB: string): Boolean;
function BuildWindowsCollisionKey(const ADirHint, ARelPath: string): string;
function BuildSmallFilePackBytes(const APackId: string;
  const AEntries: TArray<TDbWanSmallPackEntry>): TBytes;
function TryDecodeSmallFilePackBytes(const APackBytes: TBytes;
  out APackId: string; out AEntries: TArray<TDbWanSmallPackEntry>;
  out AErr: string): Boolean;
function ComputeChunkListHash(const AChunks: TArray<TDbSyncChunkInfo>): string;
function ReadVerifiedSingleFileInfo(const AFullPath: string;
  out ASize, AChangeTime100ns: Int64; out AFileIdHex: string): Boolean;
function IsPathWithinHotFileCoolOff(const AFullPath: string;
  AUtcNowFileTime100ns: Int64 = 0;
  ACoolOffMs: Integer = DB_WAN_HOT_FILE_COOLOFF_MS): Boolean;

implementation

uses
  Winapi.Windows,
  System.IOUtils,
  System.JSON,
  System.Hash,
  System.NetEncoding,
  DeepBase.Crypto.CNGEcc,
  DeepBase.Sync.StateStore,
  DeepBase.Sync.Engine,
  DeepBase.Sync.WanCodec;

const
  NORM_C = 1;
  CSTR_EQUAL = 2;
  LOCALE_INVARIANT_CONST = $007F;
  LCMAP_UPPERCASE_CONST = $00000200;
  FILE_CASE_SENSITIVE_INFO_CLASS = 23;
  FILE_BASIC_INFO_CLASS = 0;
  FILE_ID_INFO_CLASS = 18;
  FILE_RENAME_INFO_EX_CLASS = 22;
  FILE_RENAME_REPLACE_IF_EXISTS = $00000001;
  DELETE_ACCESS = $00010000;
  ERROR_VIRUS_INFECTED_CONST = 225;
  FILE_FLAG_OPEN_REPARSE_POINT_VAL = $00200000;

type
  TWinBasicInfo = record
    CreationTime: Int64;
    LastAccessTime: Int64;
    LastWriteTime: Int64;
    ChangeTime: Int64;
    FileAttributes: DWORD;
  end;
  TWinFileIdInfo = record
    VolumeSerialNumber: UInt64;
    FileId: array[0..15] of Byte;
  end;

function NormalizeString(NormForm: Integer; lpSrcString: PWideChar; cwSrcLength: Integer;
  lpDstString: PWideChar; cwDstLength: Integer): Integer; stdcall;
  external 'normaliz.dll';
function CompareStringOrdinal(lpString1: PWideChar; cchCount1: Integer;
  lpString2: PWideChar; cchCount2: Integer; bIgnoreCase: Integer): Integer; stdcall;
  external kernel32;
function LCMapStringW(Locale: LCID; dwMapFlags: DWORD; lpSrcStr: PWideChar;
  cchSrc: Integer; lpDestStr: PWideChar; cchDest: Integer): Integer; stdcall;
  external kernel32;
function GetFileInformationByHandleExW(hFile: THandle; FileInformationClass: Integer;
  lpFileInformation: Pointer; dwBufferSize: DWORD): BOOL; stdcall;
  external kernel32 name 'GetFileInformationByHandleEx';
function SetFileInformationByHandleW(hFile: THandle; FileInformationClass: Integer;
  lpFileInformation: Pointer; dwBufferSize: DWORD): BOOL; stdcall;
  external kernel32 name 'SetFileInformationByHandle';

var
  GRootMutexLock: TCriticalSection;
  GRootMutexes: TDictionary<string, TCriticalSection>;

function GetRootCommitMutex(const ARootDir: string): TCriticalSection;
var
  LKey: string;
begin
  LKey := LowerCase(IncludeTrailingPathDelimiter(TPath.GetFullPath(ARootDir)));
  GRootMutexLock.Acquire;
  try
    if not GRootMutexes.TryGetValue(LKey, Result) then
    begin
      Result := TCriticalSection.Create;
      GRootMutexes.Add(LKey, Result);
    end;
  finally
    GRootMutexLock.Release;
  end;
end;

function NormalizeUnicodeNfc(const S: string): string;
var
  LNeed: Integer;
begin
  if S = '' then Exit('');
  LNeed := NormalizeString(NORM_C, PWideChar(S), Length(S), nil, 0);
  if LNeed <= 0 then Exit(S);
  SetLength(Result, LNeed);
  LNeed := NormalizeString(NORM_C, PWideChar(S), Length(S), PWideChar(Result), LNeed);
  if LNeed > 0 then SetLength(Result, LNeed) else Result := S;
end;

function IsDirCaseSensitive(const ADirPath: string): Boolean;
var
  LH: THandle;
  LFlags: DWORD;
begin
  Result := False;
  if (ADirPath = '') or (not TDirectory.Exists(ADirPath)) then Exit;
  LH := CreateFileW(PChar(ADirPath), FILE_READ_ATTRIBUTES,
    FILE_SHARE_READ or FILE_SHARE_WRITE or FILE_SHARE_DELETE,
    nil, OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS, 0);
  if LH = INVALID_HANDLE_VALUE then Exit;
  try
    LFlags := 0;
    if GetFileInformationByHandleExW(LH, FILE_CASE_SENSITIVE_INFO_CLASS, @LFlags, SizeOf(LFlags)) then
      Result := (LFlags and 1) <> 0;
  finally
    CloseHandle(LH);
  end;
end;

function IsEffectiveParentDirCaseSensitive(const ARootDir, AParentWinRel: string): Boolean;
var
  LCur, LRootFull: string;
begin
  LRootFull := ExcludeTrailingPathDelimiter(TPath.GetFullPath(ARootDir));
  if AParentWinRel = '' then
    LCur := LRootFull
  else
    LCur := ExcludeTrailingPathDelimiter(TPath.GetFullPath(TPath.Combine(LRootFull, AParentWinRel)));
  while (LCur <> '') and (not TDirectory.Exists(LCur)) do
  begin
    if SameText(LCur, LRootFull) then Break;
    LCur := ExcludeTrailingPathDelimiter(TPath.GetDirectoryName(LCur));
  end;
  if LCur = '' then LCur := LRootFull;
  Result := IsDirCaseSensitive(LCur);
end;

function OrdinalUpperWin32(const S: string): string;
var
  I: Integer;
  C, U: WideChar;
begin
  SetLength(Result, Length(S));
  for I := 1 to Length(S) do
  begin
    C := S[I];
    U := C;
    // Map only 1-to-1 invariant uppercase pairs verified equivalent by CompareStringOrdinal
    if (LCMapStringW(LOCALE_INVARIANT_CONST, LCMAP_UPPERCASE_CONST, @C, 1, @U, 1) = 1) and
       (CompareStringOrdinal(@C, 1, @U, 1, 1) = CSTR_EQUAL) then
      Result[I] := U
    else
      Result[I] := C;
  end;
end;

function AreWindowsPathsEquivalent(const ADirHint, APathA, APathB: string): Boolean;
var
  LSegsA, LSegsB: TArray<string>;
  LParentRel: string;
  LIgnoreCase, I: Integer;
begin
  LSegsA := NormalizeUnicodeNfc(StringReplace(APathA, '\', '/', [rfReplaceAll])).Split(['/']);
  LSegsB := NormalizeUnicodeNfc(StringReplace(APathB, '\', '/', [rfReplaceAll])).Split(['/']);
  if Length(LSegsA) <> Length(LSegsB) then Exit(False);
  LParentRel := '';
  for I := 0 to High(LSegsA) do
  begin
    LIgnoreCase := Ord(not IsEffectiveParentDirCaseSensitive(ADirHint, LParentRel)); // 1 or 0
    if CompareStringOrdinal(PWideChar(LSegsA[I]), Length(LSegsA[I]),
      PWideChar(LSegsB[I]), Length(LSegsB[I]), LIgnoreCase) <> CSTR_EQUAL then
      Exit(False);
    if LParentRel = '' then LParentRel := LSegsA[I]
    else LParentRel := LParentRel + PathDelim + LSegsA[I];
  end;
  Result := True;
end;

function BuildWindowsCollisionKey(const ADirHint, ARelPath: string): string;
var
  LSegs: TArray<string>;
  LParentRel: string;
  I: Integer;
begin
  LSegs := NormalizeUnicodeNfc(StringReplace(ARelPath, '\', '/', [rfReplaceAll])).Split(['/']);
  LParentRel := '';
  Result := '';
  for I := 0 to High(LSegs) do
  begin
    if I > 0 then Result := Result + '/';
    if IsEffectiveParentDirCaseSensitive(ADirHint, LParentRel) then
      Result := Result + LSegs[I]
    else
      Result := Result + OrdinalUpperWin32(LSegs[I]);
    if LParentRel = '' then LParentRel := LSegs[I]
    else LParentRel := LParentRel + PathDelim + LSegs[I];
  end;
end;

function ComputeChunkListHash(const AChunks: TArray<TDbSyncChunkInfo>): string;
var
  LSB: TStringBuilder;
  I: Integer;
begin
  LSB := TStringBuilder.Create;
  try
    for I := 0 to High(AChunks) do
      LSB.Append(AChunks[I].Index).Append(':').Append(AChunks[I].Size).Append(':')
         .Append(LowerCase(AChunks[I].Sha256Hex)).Append(';');
    Result := LowerCase(THashSHA2.GetHashString(LSB.ToString, THashSHA2.TSHA2Version.SHA256));
  finally
    LSB.Free;
  end;
end;

function QueryOpenHandleVerifiedMeta(AHandle: THandle;
  out ASize, AChangeTime100ns: Int64; out AFileIdHex: string): Boolean;
var
  LBasic: TWinBasicInfo;
  LId: TWinFileIdInfo;
  LSizeRec: TLargeInteger;
begin
  Result := False;
  ASize := 0; AChangeTime100ns := 0; AFileIdHex := '';
  if AHandle = INVALID_HANDLE_VALUE then Exit;
  FillChar(LBasic, SizeOf(LBasic), 0);
  if not GetFileInformationByHandleExW(AHandle, FILE_BASIC_INFO_CLASS, @LBasic, SizeOf(LBasic)) then Exit;
  if (LBasic.FileAttributes and $00000400) <> 0 then Exit; // reparse point
  AChangeTime100ns := LBasic.ChangeTime;
  if not GetFileSizeEx(AHandle, LSizeRec) then Exit;
  ASize := LSizeRec;
  FillChar(LId, SizeOf(LId), 0);
  if GetFileInformationByHandleExW(AHandle, FILE_ID_INFO_CLASS, @LId, SizeOf(LId)) then
    AFileIdHex := BytesToHexLower(@LId.FileId[0], 16);
  Result := True;
end;

function ReadVerifiedSingleFileInfo(const AFullPath: string;
  out ASize, AChangeTime100ns: Int64; out AFileIdHex: string): Boolean;
var
  LH: THandle;
begin
  Result := False;
  ASize := 0; AChangeTime100ns := 0; AFileIdHex := '';
  LH := CreateFileW(PChar(AFullPath), FILE_READ_ATTRIBUTES,
    FILE_SHARE_READ, nil, OPEN_EXISTING, FILE_FLAG_OPEN_REPARSE_POINT_VAL, 0);
  if LH = INVALID_HANDLE_VALUE then Exit;
  try
    Result := QueryOpenHandleVerifiedMeta(LH, ASize, AChangeTime100ns, AFileIdHex);
  finally
    CloseHandle(LH);
  end;
end;

function IsPathWithinHotFileCoolOff(const AFullPath: string;
  AUtcNowFileTime100ns: Int64; ACoolOffMs: Integer): Boolean;
var
  LSize, LChg, LNow: Int64;
  LIdHex: string;
  LFT: TFileTime;
  LU: ULARGE_INTEGER;
begin
  Result := False;
  if ACoolOffMs <= 0 then Exit;
  if not ReadVerifiedSingleFileInfo(AFullPath, LSize, LChg, LIdHex) then Exit;
  if AUtcNowFileTime100ns > 0 then
    LNow := AUtcNowFileTime100ns
  else
  begin
    GetSystemTimeAsFileTime(LFT);
    LU.LowPart := LFT.dwLowDateTime;
    LU.HighPart := LFT.dwHighDateTime;
    LNow := Int64(LU.QuadPart);
  end;
  Result := (LChg > 0) and (LNow >= LChg) and ((LNow - LChg) < Int64(ACoolOffMs) * 10000);
end;

function HashOpenHandleWholeSha256(AHandle: THandle): string;
var
  LPos: TLargeInteger;
  LHash: THashSHA2;
  LBuf: TBytes;
  LRead: DWORD;
begin
  LPos := 0;
  SetFilePointerEx(AHandle, LPos, nil, FILE_BEGIN);
  LHash := THashSHA2.Create(THashSHA2.TSHA2Version.SHA256);
  SetLength(LBuf, 65536);
  repeat
    LRead := 0;
    if not ReadFile(AHandle, LBuf[0], DWORD(Length(LBuf)), LRead, nil) then
      raise EInOutError.CreateFmt('ReadFile failed: %d', [GetLastError]);
    if LRead > 0 then LHash.Update(LBuf[0], Integer(LRead));
  until LRead = 0;
  Result := LowerCase(LHash.HashAsString);
end;

function TryReplaceByHandleRenameEx(const ASrcPath, ADstPath: string;
  out AWinErr: DWORD): Boolean;
var
  LH: THandle;
  LByteLen, LStructLen: DWORD;
  LBuf: TBytes;
begin
  Result := False;
  AWinErr := 0;
  LH := CreateFileW(PChar(ASrcPath), DELETE_ACCESS or SYNCHRONIZE,
    FILE_SHARE_READ, nil, OPEN_EXISTING, FILE_FLAG_OPEN_REPARSE_POINT_VAL, 0);
  if LH = INVALID_HANDLE_VALUE then
  begin
    AWinErr := GetLastError;
    Exit;
  end;
  try
    LByteLen := DWORD(Length(ADstPath) * SizeOf(WideChar));
    // Win64 FILE_RENAME_INFO layout: Flags(4) + pad(4) + RootDirectory(8) + FileNameLength(4) + FileName[...] + NUL
    // Reserve trailing UTF-16 NUL because SetFileInformationByHandle reads past FileNameLength on Windows.
    LStructLen := 20 + LByteLen + SizeOf(WideChar);
    SetLength(LBuf, LStructLen);
    FillChar(LBuf[0], LStructLen, 0);
    PDWORD(@LBuf[0])^ := FILE_RENAME_REPLACE_IF_EXISTS;
    PDWORD(@LBuf[16])^ := LByteLen;
    if LByteLen > 0 then
      Move(PWideChar(ADstPath)^, LBuf[20], LByteLen);
    if SetFileInformationByHandleW(LH, FILE_RENAME_INFO_EX_CLASS, @LBuf[0], LStructLen) then
      Result := True
    else
      AWinErr := GetLastError;
  finally
    CloseHandle(LH);
  end;
end;

function TryGetActualDiskLeafName(const AFullPath: string; out AActualLeaf: string): Boolean;
var
  LData: TWin32FindDataW;
  LH: THandle;
begin
  Result := False;
  AActualLeaf := '';
  LH := FindFirstFileW(PChar(AFullPath), LData);
  if LH = INVALID_HANDLE_VALUE then Exit;
  try
    AActualLeaf := string(LData.cFileName);
    Result := True;
  finally
    Winapi.Windows.FindClose(LH);
  end;
end;

function HashFileWholeSha256(const AFullPath: string): string;
var
  LFS: TFileStream;
  LHash: THashSHA2;
  LBuf: TBytes;
  LRead: Integer;
begin
  LHash := THashSHA2.Create(THashSHA2.TSHA2Version.SHA256);
  LFS := TFileStream.Create(AFullPath, fmOpenRead or fmShareDenyNone);
  try
    SetLength(LBuf, 65536);
    repeat
      LRead := LFS.Read(LBuf[0], Length(LBuf));
      if LRead > 0 then LHash.Update(LBuf[0], LRead);
    until LRead = 0;
    Result := LowerCase(LHash.HashAsString);
  finally
    LFS.Free;
  end;
end;

function BuildSmallFilePackBytes(const APackId: string;
  const AEntries: TArray<TDbWanSmallPackEntry>): TBytes;
var
  LMs: TMemoryStream;
  LIdBytes, LPathBytes, LBaseBytes, LShaBytes: TBytes;
  LCount: Cardinal;
  LTotal: Int64;
  I: Integer;
  LWord: Word;
  LCard: Cardinal;
begin
  if Length(AEntries) > DB_WAN_SMALL_PACK_MAX_FILES then
    raise EDbWanProtocolException.Create('SmallFilePack exceeds 256 files');
  LTotal := 0;
  for I := 0 to High(AEntries) do
  begin
    if Length(AEntries[I].Data) > DB_WAN_SMALL_FILE_THRESHOLD then
      raise EDbWanProtocolException.Create('File too large for SmallFilePack');
    Inc(LTotal, Length(AEntries[I].Data));
  end;
  if LTotal > DB_WAN_SMALL_PACK_MAX_BYTES then
    raise EDbWanProtocolException.Create('SmallFilePack exceeds 2 MiB');

  LMs := TMemoryStream.Create;
  try
    LMs.WriteBuffer(PAnsiChar('SWP3')^, 4);
    LIdBytes := TEncoding.UTF8.GetBytes(APackId);
    LWord := Word(Length(LIdBytes));
    LMs.WriteBuffer(LWord, 2);
    if LWord > 0 then LMs.WriteBuffer(LIdBytes[0], LWord);
    LCount := Cardinal(Length(AEntries));
    LMs.WriteBuffer(LCount, 4);
    for I := 0 to High(AEntries) do
    begin
      LPathBytes := TEncoding.UTF8.GetBytes(AEntries[I].RelPath);
      LWord := Word(Length(LPathBytes));
      LMs.WriteBuffer(LWord, 2);
      if LWord > 0 then LMs.WriteBuffer(LPathBytes[0], LWord);
      LBaseBytes := TEncoding.ASCII.GetBytes(AEntries[I].ExpectedBaseSha256);
      LWord := Word(Length(LBaseBytes));
      LMs.WriteBuffer(LWord, 2);
      if LWord > 0 then LMs.WriteBuffer(LBaseBytes[0], LWord);
      LShaBytes := TEncoding.ASCII.GetBytes(LowerCase(AEntries[I].Entry.WholeSha256));
      LWord := Word(Length(LShaBytes));
      LMs.WriteBuffer(LWord, 2);
      if LWord > 0 then LMs.WriteBuffer(LShaBytes[0], LWord);
      LCard := Cardinal(Length(AEntries[I].Data));
      LMs.WriteBuffer(LCard, 4);
      if LCard > 0 then LMs.WriteBuffer(AEntries[I].Data[0], LCard);
    end;
    SetLength(Result, LMs.Size);
    if LMs.Size > 0 then Move(LMs.Memory^, Result[0], LMs.Size);
  finally
    LMs.Free;
  end;
end;

function TryDecodeSmallFilePackBytes(const APackBytes: TBytes;
  out APackId: string; out AEntries: TArray<TDbWanSmallPackEntry>;
  out AErr: string): Boolean;
var
  LPos, LCount, I: Integer;
  LWord: Word;
  LCard: Cardinal;
  LTotal: Int64;

  function ReadBytesSlice(ALen: Integer; out ASlice: TBytes): Boolean;
  begin
    if (ALen < 0) or (LPos + ALen > Length(APackBytes)) then Exit(False);
    SetLength(ASlice, ALen);
    if ALen > 0 then Move(APackBytes[LPos], ASlice[0], ALen);
    Inc(LPos, ALen);
    Result := True;
  end;

  var LSlice: TBytes;
begin
  Result := False; APackId := ''; SetLength(AEntries, 0); AErr := '';
  if Length(APackBytes) < 10 then begin AErr := 'pack truncated'; Exit; end;
  if not CompareMem(@APackBytes[0], PAnsiChar('SWP3'), 4) then
  begin AErr := 'bad SWP3 magic'; Exit; end;
  LPos := 4;
  Move(APackBytes[LPos], LWord, 2); Inc(LPos, 2);
  if not ReadBytesSlice(LWord, LSlice) then begin AErr := 'bad packId'; Exit; end;
  APackId := TEncoding.UTF8.GetString(LSlice);
  if LPos + 4 > Length(APackBytes) then begin AErr := 'missing count'; Exit; end;
  Move(APackBytes[LPos], LCard, 4); Inc(LPos, 4);
  if LCard > DB_WAN_SMALL_PACK_MAX_FILES then begin AErr := 'too many files'; Exit; end;
  LCount := Integer(LCard);
  SetLength(AEntries, LCount);
  LTotal := 0;
  for I := 0 to LCount - 1 do
  begin
    if LPos + 2 > Length(APackBytes) then begin AErr := 'entry path len'; Exit; end;
    Move(APackBytes[LPos], LWord, 2); Inc(LPos, 2);
    if not ReadBytesSlice(LWord, LSlice) then begin AErr := 'entry path'; Exit; end;
    AEntries[I].RelPath := TEncoding.UTF8.GetString(LSlice);
    if LPos + 2 > Length(APackBytes) then begin AErr := 'entry base len'; Exit; end;
    Move(APackBytes[LPos], LWord, 2); Inc(LPos, 2);
    if not ReadBytesSlice(LWord, LSlice) then begin AErr := 'entry base'; Exit; end;
    AEntries[I].ExpectedBaseSha256 := TEncoding.ASCII.GetString(LSlice);
    if LPos + 2 > Length(APackBytes) then begin AErr := 'entry sha len'; Exit; end;
    Move(APackBytes[LPos], LWord, 2); Inc(LPos, 2);
    if not ReadBytesSlice(LWord, LSlice) then begin AErr := 'entry sha'; Exit; end;
    AEntries[I].Entry.WholeSha256 := TEncoding.ASCII.GetString(LSlice);
    if LPos + 4 > Length(APackBytes) then begin AErr := 'entry data len'; Exit; end;
    Move(APackBytes[LPos], LCard, 4); Inc(LPos, 4);
    if LCard > DB_WAN_SMALL_FILE_THRESHOLD then begin AErr := 'entry too large'; Exit; end;
    Inc(LTotal, LCard);
    if LTotal > DB_WAN_SMALL_PACK_MAX_BYTES then begin AErr := 'pack over 2 MiB'; Exit; end;
    if not ReadBytesSlice(Integer(LCard), AEntries[I].Data) then
    begin AErr := 'entry data truncated'; Exit; end;
    AEntries[I].Entry.RelPath := AEntries[I].RelPath;
    AEntries[I].Entry.Size := Int64(LCard);
  end;
  if LPos <> Length(APackBytes) then begin AErr := 'trailing pack bytes'; Exit; end;
  Result := True;
end;

{ TDbWanManifestStore }

constructor TDbWanManifestStore.Create(const ARootDir: string;
  const AStoreMacKey: IDbSecretBuffer; AMaxRetainedRecords: Integer);
begin
  inherited Create;
  if (AStoreMacKey = nil) or (AStoreMacKey.Size < 32) then
    raise EDbWanCryptoException.Create('StoreMacKey must be >= 32 bytes');
  FRootDir := TPath.GetFullPath(ARootDir);
  if not TDirectory.Exists(FRootDir) then
    TDirectory.CreateDirectory(FRootDir);
  FMacKey := AStoreMacKey;
  FMaxRetainedRecords := AMaxRetainedRecords;
  FDeltaPath := TPath.Combine(FRootDir, DB_WAN_DELTA_LOG_FILENAME);
  FHeadPath := TPath.Combine(FRootDir, DB_WAN_HEAD_FILENAME);
  FCkptPath := TPath.Combine(FRootDir, DB_WAN_CKPT_V3_FILENAME);
  FPackJournalPath := TPath.Combine(FRootDir, DB_WAN_PACK_JOURNAL_FILENAME);
  FLock := TCriticalSection.Create;
  FPackJournal := TDictionary<string, TDbWanPackFileStatus>.Create;
  LoadHead;
  LoadPackJournal;
  var LRecs := RecoverTornDeltaLog;
  try
    if LRecs.Count > 0 then
    begin
      if LRecs[LRecs.Count - 1].GenId > FHead.GenerationId then
      begin
        FHead.GenerationId := LRecs[LRecs.Count - 1].GenId;
        SaveHeadAtomic;
      end;
    end;
  finally
    LRecs.Free;
  end;
end;

destructor TDbWanManifestStore.Destroy;
begin
  FreeAndNil(FPackJournal);
  FreeAndNil(FLock);
  inherited Destroy;
end;

function TDbWanManifestStore.ComputeDeltaMac16(const AHeader20, APayload: TBytes): TBytes16;
var
  LBuf: TBytes;
  LMac: TBytes32;
begin
  SetLength(LBuf, Length(AHeader20) + Length(APayload));
  if Length(AHeader20) > 0 then Move(AHeader20[0], LBuf[0], Length(AHeader20));
  if Length(APayload) > 0 then Move(APayload[0], LBuf[Length(AHeader20)], Length(APayload));
  LMac := CngHmacSha256(FMacKey.DataPtr, FMacKey.Size, @LBuf[0], Length(LBuf));
  Move(LMac[0], Result[0], 16);
end;

procedure TDbWanManifestStore.LoadHead;
var
  LObj: TJSONObject;
begin
  FHead := Default(TDbWanManifestHead);
  FHead.ChunkSize := DB_SYNC_DEFAULT_CHUNK_SIZE;
  FHead.MinRetainedGen := 1;
  if not TFile.Exists(FHeadPath) then Exit;
  try
    LObj := TJSONObject.ParseJSONValue(TFile.ReadAllText(FHeadPath, TEncoding.UTF8)) as TJSONObject;
    if LObj = nil then Exit;
    try
      FHead.GenerationId := StrToUInt64Def(LObj.GetValue<string>('gen', '0'), 0);
      FHead.MinRetainedGen := StrToUInt64Def(LObj.GetValue<string>('minGen', '1'), 1);
      FHead.EntryCount := LObj.GetValue<Integer>('count', 0);
      FHead.TotalBytes := LObj.GetValue<Int64>('bytes', 0);
      FHead.ChunkSize := LObj.GetValue<Integer>('chunkSize', DB_SYNC_DEFAULT_CHUNK_SIZE);
      FHead.WholeManifestHash := LObj.GetValue<string>('hash', '');
    finally
      LObj.Free;
    end;
  except
    FHead := Default(TDbWanManifestHead);
    FHead.ChunkSize := DB_SYNC_DEFAULT_CHUNK_SIZE;
    FHead.MinRetainedGen := 1;
  end;
end;

procedure TDbWanManifestStore.SaveHeadAtomic;
var
  LObj: TJSONObject;
begin
  LObj := TJSONObject.Create;
  try
    LObj.AddPair('gen', UIntToStr(FHead.GenerationId));
    LObj.AddPair('minGen', UIntToStr(FHead.MinRetainedGen));
    LObj.AddPair('count', TJSONNumber.Create(FHead.EntryCount));
    LObj.AddPair('bytes', TJSONNumber.Create(FHead.TotalBytes));
    LObj.AddPair('chunkSize', TJSONNumber.Create(FHead.ChunkSize));
    LObj.AddPair('hash', FHead.WholeManifestHash);
    WriteFileAtomicDurableUtf8(FHeadPath, LObj.ToJSON);
  finally
    LObj.Free;
  end;
end;

procedure TDbWanManifestStore.LoadPackJournal;
var
  LObj: TJSONObject;
  I: Integer;
begin
  FPackJournal.Clear;
  if not TFile.Exists(FPackJournalPath) then Exit;
  try
    LObj := TJSONObject.ParseJSONValue(TFile.ReadAllText(FPackJournalPath, TEncoding.UTF8)) as TJSONObject;
    if LObj = nil then Exit;
    try
      for I := 0 to LObj.Count - 1 do
        FPackJournal.AddOrSetValue(LObj.Pairs[I].JsonString.Value,
          TDbWanPackFileStatus(StrToIntDef(LObj.Pairs[I].JsonValue.Value, 0)));
    finally
      LObj.Free;
    end;
  except
    FPackJournal.Clear;
  end;
end;

procedure TDbWanManifestStore.SavePackJournal;
var
  LObj: TJSONObject;
  LPair: TPair<string, TDbWanPackFileStatus>;
begin
  LObj := TJSONObject.Create;
  try
    for LPair in FPackJournal do
      LObj.AddPair(LPair.Key, TJSONNumber.Create(Ord(LPair.Value)));
    WriteFileAtomicDurableUtf8(FPackJournalPath, LObj.ToJSON);
  finally
    LObj.Free;
  end;
end;

function TDbWanManifestStore.RecoverTornDeltaLog: TList<TDbWanDeltaRecord>;
var
  LFS: TFileStream;
  LValidEnd: Int64;
  LHdr: TBytes;
  LPayload: TBytes;
  LMacStored, LMacCalc: TBytes16;
  LLen: Cardinal;
  LObj: TJSONObject;
  LRec: TDbWanDeltaRecord;
begin
  Result := TList<TDbWanDeltaRecord>.Create;
  if not TFile.Exists(FDeltaPath) then Exit;
  LFS := TFileStream.Create(FDeltaPath, fmOpenReadWrite or fmShareExclusive);
  try
    LValidEnd := 0;
    SetLength(LHdr, 24);
    while LFS.Position + 24 <= LFS.Size do
    begin
      if LFS.Read(LHdr[0], 24) <> 24 then Break;
      if not CompareMem(@LHdr[0], @DB_WAN_DELTA_MAGIC[0], 4) then Break;
      LLen := ReadUInt32BE(LHdr, 20);
      if (LLen > 1048576) or (LFS.Position + Int64(LLen) + 16 > LFS.Size) then Break;
      SetLength(LPayload, Integer(LLen));
      if (LLen > 0) and (LFS.Read(LPayload[0], Integer(LLen)) <> Integer(LLen)) then Break;
      if LFS.Read(LMacStored[0], 16) <> 16 then Break;
      // Keyed HMAC over 24B header || payload (G-08)
      LMacCalc := ComputeDeltaMac16(LHdr, LPayload);
      if not ConstantTimeEqualPtr(@LMacStored[0], @LMacCalc[0], 16) then Break;
      LObj := TJSONObject.ParseJSONValue(TEncoding.UTF8.GetString(LPayload)) as TJSONObject;
      if LObj = nil then Break;
      try
        LRec := Default(TDbWanDeltaRecord);
        LRec.GenId := ReadUInt64BE(LHdr, 4);
        LRec.PrevGenId := ReadUInt64BE(LHdr, 12);
        LRec.Op := TDbWanTombstoneOp(LObj.GetValue<Integer>('op', 0));
        LRec.RelPath := LObj.GetValue<string>('path', '');
        LRec.RenamedToPath := LObj.GetValue<string>('to', '');
        LRec.DeletedFromWholeSha256 := LObj.GetValue<string>('delSha', '');
        LRec.Entry.RelPath := LRec.RelPath;
        LRec.Entry.WholeSha256 := LObj.GetValue<string>('sha', '');
        LRec.Entry.Size := LObj.GetValue<Int64>('size', 0);
        Result.Add(LRec);
      finally
        LObj.Free;
      end;
      LValidEnd := LFS.Position;
    end;
    // Truncate torn/corrupt tail deterministically and rewind head if needed
    var LLastValidGen: UInt64 := FHead.MinRetainedGen;
    if Result.Count > 0 then
      LLastValidGen := Result[Result.Count - 1].GenId;
    var LTruncated: Boolean := LValidEnd < LFS.Size;
    if LTruncated then
    begin
      LFS.Position := LValidEnd;
      SetEndOfFile(LFS.Handle);
      FlushFileBuffers(LFS.Handle);
    end;
    if LTruncated or (FHead.GenerationId > LLastValidGen) then
    begin
      FHead.GenerationId := LLastValidGen;
      SaveHeadAtomic;
    end;
  finally
    LFS.Free;
  end;
end;

procedure TDbWanManifestStore.AppendDeltaInternal(const ARec: TDbWanDeltaRecord);
var
  LObj: TJSONObject;
  LPayload, LHdr: TBytes;
  LMac: TBytes16;
  LFS: TFileStream;
begin
  LObj := TJSONObject.Create;
  try
    LObj.AddPair('op', TJSONNumber.Create(Ord(ARec.Op)));
    LObj.AddPair('path', ARec.RelPath);
    if ARec.RenamedToPath <> '' then LObj.AddPair('to', ARec.RenamedToPath);
    if ARec.DeletedFromWholeSha256 <> '' then LObj.AddPair('delSha', ARec.DeletedFromWholeSha256);
    if ARec.Entry.WholeSha256 <> '' then LObj.AddPair('sha', LowerCase(ARec.Entry.WholeSha256));
    LObj.AddPair('size', TJSONNumber.Create(ARec.Entry.Size));
    LPayload := TEncoding.UTF8.GetBytes(LObj.ToJSON);
  finally
    LObj.Free;
  end;
  SetLength(LHdr, 24);
  Move(DB_WAN_DELTA_MAGIC[0], LHdr[0], 4);
  WriteUInt64BE(LHdr, 4, ARec.GenId);
  WriteUInt64BE(LHdr, 12, ARec.PrevGenId);
  WriteUInt32BE(LHdr, 20, Cardinal(Length(LPayload)));
  LMac := ComputeDeltaMac16(LHdr, LPayload);
  if not TFile.Exists(FDeltaPath) then
    LFS := TFileStream.Create(FDeltaPath, fmCreate or fmShareExclusive)
  else
    LFS := TFileStream.Create(FDeltaPath, fmOpenReadWrite or fmShareExclusive);
  try
    LFS.Seek(0, soEnd);
    LFS.WriteBuffer(LHdr[0], 24);
    if Length(LPayload) > 0 then LFS.WriteBuffer(LPayload[0], Length(LPayload));
    LFS.WriteBuffer(LMac[0], 16);
    FlushFileBuffers(LFS.Handle);
  finally
    LFS.Free;
  end;
end;

procedure TDbWanManifestStore.AppendChange(AOp: TDbWanTombstoneOp;
  const ARelPath: string; const AEntry: TDbSyncFileEntry;
  const ADeletedFromWholeSha256, ARenamedToPath: string);
var
  LRec: TDbWanDeltaRecord;
begin
  FLock.Acquire;
  try
    LRec.PrevGenId := FHead.GenerationId;
    LRec.GenId := FHead.GenerationId + 1;
    LRec.Op := AOp;
    LRec.RelPath := ARelPath;
    LRec.RenamedToPath := ARenamedToPath;
    LRec.DeletedFromWholeSha256 := LowerCase(ADeletedFromWholeSha256);
    LRec.Entry := AEntry;
    AppendDeltaInternal(LRec);
    FHead.GenerationId := LRec.GenId;
    if AOp = topUpsert then Inc(FHead.EntryCount);
    SaveHeadAtomic;
  finally
    FLock.Release;
  end;
end;

function TDbWanManifestStore.GetHead: TDbWanManifestHead;
begin
  FLock.Acquire;
  try
    Result := FHead;
  finally
    FLock.Release;
  end;
end;

function TDbWanManifestStore.QueryDelta(ABaseGen: UInt64; AMaxBytes: Integer;
  out AExpiredFallback: Boolean): TArray<TDbWanDeltaRecord>;
var
  LAll: TList<TDbWanDeltaRecord>;
  LOut: TList<TDbWanDeltaRecord>;
  LBytes, I: Integer;
begin
  SetLength(Result, 0);
  AExpiredFallback := False;
  FLock.Acquire;
  try
    if (ABaseGen > 0) and (ABaseGen < FHead.MinRetainedGen) then
    begin
      AExpiredFallback := True;
      Exit;
    end;
    LAll := RecoverTornDeltaLog;
    LOut := TList<TDbWanDeltaRecord>.Create;
    try
      if (ABaseGen > 0) and ((ABaseGen < FHead.MinRetainedGen) or (ABaseGen > FHead.GenerationId)) then
      begin
        AExpiredFallback := True;
        Exit;
      end;
      LBytes := 0;
      for I := 0 to LAll.Count - 1 do
        if LAll[I].GenId > ABaseGen then
        begin
          Inc(LBytes, 128 + Length(LAll[I].RelPath));
          if (LOut.Count > 0) and (LBytes > AMaxBytes) then Break;
          LOut.Add(LAll[I]);
        end;
      Result := LOut.ToArray;
    finally
      LOut.Free;
      LAll.Free;
    end;
  finally
    FLock.Release;
  end;
end;

procedure TDbWanManifestStore.CompactRetainFrom(AMinKeepGen: UInt64);
var
  LAll: TList<TDbWanDeltaRecord>;
  I: Integer;
begin
  FLock.Acquire;
  try
    LAll := RecoverTornDeltaLog;
    try
      if TFile.Exists(FDeltaPath) then TFile.Delete(FDeltaPath);
      for I := 0 to LAll.Count - 1 do
        if LAll[I].GenId >= AMinKeepGen then
          AppendDeltaInternal(LAll[I]);
      FHead.MinRetainedGen := AMinKeepGen;
      SaveHeadAtomic;
    finally
      LAll.Free;
    end;
  finally
    FLock.Release;
  end;
end;

function TDbWanManifestStore.HasBlockingTombstone(const ARelPath: string;
  ABaseGen: UInt64; const AIncomingWholeSha256: string): Boolean;
var
  LAll: TList<TDbWanDeltaRecord>;
  I: Integer;
  LLowSha: string;
begin
  Result := False;
  LLowSha := LowerCase(AIncomingWholeSha256);
  FLock.Acquire;
  try
    LAll := RecoverTornDeltaLog;
    try
      for I := LAll.Count - 1 downto 0 do
      begin
        if not AreWindowsPathsEquivalent(FRootDir, LAll[I].RelPath, ARelPath) then Continue;
        if (LAll[I].Op in [topDelete, topRenameFrom]) and
           (ABaseGen < LAll[I].GenId) and
           (LowerCase(LAll[I].DeletedFromWholeSha256) = LLowSha) then
          Exit(True);
        if LAll[I].Op = topUpsert then
          Exit(False);
      end;
    finally
      LAll.Free;
    end;
  finally
    FLock.Release;
  end;
end;

function TDbWanManifestStore.ComputeCkptMacHex(const ACkpt: TDbWanCheckpointV3): string;
var
  LCanon: TBytes;
  LMac: TBytes32;
begin
  LCanon := TEncoding.UTF8.GetBytes(
    'CKPT3|' + ACkpt.PairIdHex + '|' + ACkpt.LocalDeviceIdHex + '|' +
    ACkpt.PeerDeviceIdHex + '|' + ACkpt.RootInstanceGuid + '|' +
    UIntToStr(ACkpt.RemoteGeneration) + '|' + ACkpt.ManifestHash + '|' +
    ACkpt.RelPath + '|' + ACkpt.ExpectedBaseSha256 + '|' +
    ACkpt.TargetWholeSha256 + '|' + IntToStr(ACkpt.TargetSize) + '|' +
    IntToStr(ACkpt.ChunkSize) + '|' + ACkpt.ChunkListHash + '|' +
    ACkpt.VerifiedBitmapBase64 + '|' + ACkpt.CommitState + '|' +
    UIntToStr(ACkpt.CkptSeq));
  LMac := CngHmacSha256(FMacKey.DataPtr, FMacKey.Size, @LCanon[0], Length(LCanon));
  Result := BytesToHexLower(@LMac[0], 32);
end;

procedure TDbWanManifestStore.SaveCheckpointV3(const ACkpt: TDbWanCheckpointV3);
var
  LObj: TJSONObject;
begin
  LObj := TJSONObject.Create;
  try
    LObj.AddPair('v', TJSONNumber.Create(3));
    LObj.AddPair('pairId', ACkpt.PairIdHex);
    LObj.AddPair('localDev', ACkpt.LocalDeviceIdHex);
    LObj.AddPair('peerDev', ACkpt.PeerDeviceIdHex);
    LObj.AddPair('rootGuid', ACkpt.RootInstanceGuid);
    LObj.AddPair('gen', UIntToStr(ACkpt.RemoteGeneration));
    LObj.AddPair('manifestHash', ACkpt.ManifestHash);
    LObj.AddPair('relPath', ACkpt.RelPath);
    LObj.AddPair('baseSha', ACkpt.ExpectedBaseSha256);
    LObj.AddPair('targetSha', ACkpt.TargetWholeSha256);
    LObj.AddPair('targetSize', TJSONNumber.Create(ACkpt.TargetSize));
    LObj.AddPair('chunkSize', TJSONNumber.Create(ACkpt.ChunkSize));
    LObj.AddPair('chunkListHash', ACkpt.ChunkListHash);
    LObj.AddPair('bitmap', ACkpt.VerifiedBitmapBase64);
    LObj.AddPair('commitState', ACkpt.CommitState);
    LObj.AddPair('ckptSeq', UIntToStr(ACkpt.CkptSeq));
    LObj.AddPair('mac', ComputeCkptMacHex(ACkpt));
    WriteFileAtomicDurableUtf8(FCkptPath, LObj.ToJSON);
  finally
    LObj.Free;
  end;
end;

function TDbWanManifestStore.TryLoadCheckpointV3(const APairIdHex, ARootGuid: string;
  ARemoteGen: UInt64; AChunkSize: Integer; const AChunkListHash: string;
  out ACkpt: TDbWanCheckpointV3): Boolean;
var
  LObj: TJSONObject;
  LGotMac, LExpMac: string;
  LGotB, LExpB: TBytes;
begin
  Result := False;
  ACkpt := Default(TDbWanCheckpointV3);
  if not TFile.Exists(FCkptPath) then Exit;
  try
    LObj := TJSONObject.ParseJSONValue(TFile.ReadAllText(FCkptPath, TEncoding.UTF8)) as TJSONObject;
    if LObj = nil then Exit;
    try
      if LObj.GetValue<Integer>('v', 0) <> 3 then Exit;
      ACkpt.PairIdHex := LObj.GetValue<string>('pairId', '');
      ACkpt.LocalDeviceIdHex := LObj.GetValue<string>('localDev', '');
      ACkpt.PeerDeviceIdHex := LObj.GetValue<string>('peerDev', '');
      ACkpt.RootInstanceGuid := LObj.GetValue<string>('rootGuid', '');
      ACkpt.RemoteGeneration := StrToUInt64Def(LObj.GetValue<string>('gen', '0'), 0);
      ACkpt.ManifestHash := LObj.GetValue<string>('manifestHash', '');
      ACkpt.RelPath := LObj.GetValue<string>('relPath', '');
      ACkpt.ExpectedBaseSha256 := LObj.GetValue<string>('baseSha', '');
      ACkpt.TargetWholeSha256 := LObj.GetValue<string>('targetSha', '');
      ACkpt.TargetSize := LObj.GetValue<Int64>('targetSize', 0);
      ACkpt.ChunkSize := LObj.GetValue<Integer>('chunkSize', 0);
      ACkpt.ChunkListHash := LObj.GetValue<string>('chunkListHash', '');
      ACkpt.VerifiedBitmapBase64 := LObj.GetValue<string>('bitmap', '');
      ACkpt.CommitState := LObj.GetValue<string>('commitState', '');
      ACkpt.CkptSeq := StrToUInt64Def(LObj.GetValue<string>('ckptSeq', '0'), 0);
      LGotMac := LObj.GetValue<string>('mac', '');
    finally
      LObj.Free;
    end;
    LExpMac := ComputeCkptMacHex(ACkpt);
    if (not TryHexToBytes(LGotMac, LGotB)) or (not TryHexToBytes(LExpMac, LExpB)) or
       (Length(LGotB) <> 32) or (not ConstantTimeEqualPtr(@LGotB[0], @LExpB[0], 32)) then
      Exit(False); // tampered or rotated MAC key -> fail-safe discard
    if (ACkpt.PairIdHex <> APairIdHex) or (ACkpt.RootInstanceGuid <> ARootGuid) or
       (ACkpt.RemoteGeneration <> ARemoteGen) or (ACkpt.ChunkSize <> AChunkSize) or
       (ACkpt.ChunkListHash <> AChunkListHash) then
      Exit(False);
    Result := True;
  except
    Result := False;
  end;
end;

procedure TDbWanManifestStore.ClearCheckpointV3;
begin
  if TFile.Exists(FCkptPath) then
    try TFile.Delete(FCkptPath); except end;
end;

function TDbWanManifestStore.CommitFileIfMatch(const ATempPartPath, ARelPath: string;
  const AExpectedBaseSha256: string; const ANewEntry: TDbSyncFileEntry;
  const ABaseGen: UInt64; out ADetail: string): TDbWanCommitResult;
var
  LNorm, LTargetFull, LTargetDir, LCurSha, LCaseTmp, LPartSha, LActualLeaf, LActualFull: string;
  LSize1, LChg1, LSize2, LChg2: Int64;
  LId1, LId2: string;
  LTargetH: THandle;
  LMutex: TCriticalSection;
  LErr: DWORD;
begin
  ADetail := '';
  if not IsSafeWanRelativePath(ARelPath, LNorm) then
  begin ADetail := 'unsafe path'; Exit(wcrPathRejected); end;
  LTargetFull := TPath.Combine(FRootDir, StringReplace(LNorm, '/', PathDelim, [rfReplaceAll]));
  try
    EnsureNoReparsePointUnderRoot(FRootDir, LTargetFull);
  except
    on E: Exception do
    begin ADetail := E.Message; Exit(wcrPathRejected); end;
  end;
  if HasBlockingTombstone(LNorm, ABaseGen, ANewEntry.WholeSha256) then
  begin ADetail := 'blocked by newer tombstone'; Exit(wcrStaleTombstoneBlocked); end;

  LMutex := GetRootCommitMutex(FRootDir);
  LMutex.Acquire;
  try
    if not TFile.Exists(ATempPartPath) then
    begin ADetail := 'missing temp file'; Exit(wcrTargetChanged); end;
    LPartSha := HashFileWholeSha256(ATempPartPath);
    if (ANewEntry.WholeSha256 <> '') and (not SameText(LPartSha, ANewEntry.WholeSha256)) then
    begin ADetail := 'part sha256 mismatch'; Exit(wcrTargetChanged); end;

    if TFile.Exists(LTargetFull) then
    begin
      if not TryGetActualDiskLeafName(LTargetFull, LActualLeaf) then
        LActualLeaf := TPath.GetFileName(LTargetFull);
      LTargetDir := TPath.GetDirectoryName(LTargetFull);
      LActualFull := TPath.Combine(LTargetDir, LActualLeaf);
      // G-06: open live target with FILE_SHARE_READ only so concurrent writers fail closed
      LTargetH := CreateFileW(PChar(LActualFull), GENERIC_READ,
        FILE_SHARE_READ, nil, OPEN_EXISTING, FILE_FLAG_OPEN_REPARSE_POINT_VAL, 0);
      if LTargetH = INVALID_HANDLE_VALUE then
      begin
        LErr := GetLastError;
        if LErr in [ERROR_ACCESS_DENIED, ERROR_VIRUS_INFECTED_CONST] then
        begin ADetail := 'target access denied/quarantined'; Exit(wcrAccessDenied); end;
        ADetail := 'target locked';
        Exit(wcrTargetLocked);
      end;
      try
        if not QueryOpenHandleVerifiedMeta(LTargetH, LSize1, LChg1, LId1) then
        begin ADetail := 'target reparse or unreadable meta'; Exit(wcrPathRejected); end;
        try
          LCurSha := HashOpenHandleWholeSha256(LTargetH);
        except
          on E: Exception do
          begin
            LErr := GetLastError;
            if LErr in [ERROR_ACCESS_DENIED, ERROR_VIRUS_INFECTED_CONST] then
            begin ADetail := 'target access denied/quarantined'; Exit(wcrAccessDenied); end;
            ADetail := 'target locked';
            Exit(wcrTargetLocked);
          end;
        end;
        if (not QueryOpenHandleVerifiedMeta(LTargetH, LSize2, LChg2, LId2)) or
           (LSize1 <> LSize2) or (LChg1 <> LChg2) or (LId1 <> LId2) then
        begin ADetail := 'target changed during hash verify'; Exit(wcrTargetChanged); end;
      finally
        CloseHandle(LTargetH);
      end;

      if SameText(LCurSha, LPartSha) then
      begin
        // Pure case-only rename check against actual on-disk NTFS leaf casing (G-06)
        if not SameStr(LActualLeaf, TPath.GetFileName(LTargetFull)) then
        begin
          LCaseTmp := LTargetDir + PathDelim + '.dbsync.case.' + NewSyncGuid8 + '.tmp';
          if not MoveFileExW(PChar(LActualFull), PChar(LCaseTmp), MOVEFILE_REPLACE_EXISTING) then
          begin ADetail := 'case-only rename hop1 failed'; Exit(wcrTargetLocked); end;
          if not MoveFileExW(PChar(LCaseTmp), PChar(LTargetFull), MOVEFILE_REPLACE_EXISTING or MOVEFILE_WRITE_THROUGH) then
          begin
            MoveFileExW(PChar(LCaseTmp), PChar(LActualFull), MOVEFILE_REPLACE_EXISTING);
            ADetail := 'case-only rename hop2 failed';
            Exit(wcrTargetLocked);
          end;
          try TFile.Delete(ATempPartPath); except end;
          AppendChange(topUpsert, LNorm, ANewEntry);
          Exit(wcrCommitted);
        end;
        try TFile.Delete(ATempPartPath); except end;
        Exit(wcrAlreadyMatched);
      end;
      if (AExpectedBaseSha256 = '') or (not SameText(LCurSha, AExpectedBaseSha256)) then
      begin ADetail := 'target modified concurrently'; Exit(wcrConflict); end;
    end
    else if (AExpectedBaseSha256 <> '') and
            (AExpectedBaseSha256 <> StringOfChar('0', 64)) then
    begin
      ADetail := 'expected base missing on target';
      Exit(wcrTargetChanged);
    end;

    LTargetDir := TPath.GetDirectoryName(LTargetFull);
    if (LTargetDir <> '') and (not TDirectory.Exists(LTargetDir)) then
      TDirectory.CreateDirectory(LTargetDir);

    if not TryReplaceByHandleRenameEx(ATempPartPath, LTargetFull, LErr) then
    begin
      if not MoveFileExW(PChar(ATempPartPath), PChar(LTargetFull),
        MOVEFILE_REPLACE_EXISTING or MOVEFILE_WRITE_THROUGH) then
      begin
        LErr := GetLastError;
        if LErr in [ERROR_SHARING_VIOLATION, ERROR_LOCK_VIOLATION] then
        begin ADetail := 'target locked by another app'; Exit(wcrTargetLocked); end;
        if LErr in [ERROR_ACCESS_DENIED, ERROR_VIRUS_INFECTED_CONST] then
        begin ADetail := 'access denied or quarantined'; Exit(wcrAccessDenied); end;
        ADetail := 'replace error ' + IntToStr(LErr);
        Exit(wcrAccessDenied);
      end;
    end;
    AppendChange(topUpsert, LNorm, ANewEntry);
    Result := wcrCommitted;
  finally
    LMutex.Release;
  end;
end;

function TDbWanManifestStore.ApplySmallFilePack(const APackId: string;
  ABaseGen: UInt64;
  const AEntries: TArray<TDbWanSmallPackEntry>): TArray<TDbWanPackFileResult>;
var
  LSeen: TDictionary<string, Integer>;
  LCollided: TDictionary<Integer, Byte>;
  I, LOther: Integer;
  LNorm, LColKey, LPartPath, LJournalKey, LDetail: string;
  LFS: TFileStream;
  LCommit: TDbWanCommitResult;
  LMutex: TCriticalSection;
  LAlreadyDone: Boolean;
begin
  SetLength(Result, Length(AEntries));
  LSeen := TDictionary<string, Integer>.Create;
  LCollided := TDictionary<Integer, Byte>.Create;
  try
    // G-07: pre-check collisions inside pack; mark ONLY colliding pair
    for I := 0 to High(AEntries) do
    begin
      Result[I].Index := I;
      Result[I].RelPath := AEntries[I].RelPath;
      if not IsSafeWanRelativePath(AEntries[I].RelPath, LNorm) then
      begin
        Result[I].Status := pfsPathCollision;
        Result[I].Detail := 'unsafe path';
        LCollided.AddOrSetValue(I, 1);
        Continue;
      end;
      LColKey := BuildWindowsCollisionKey(FRootDir, LNorm);
      if LSeen.TryGetValue(LColKey, LOther) then
      begin
        LCollided.AddOrSetValue(I, 1);
        LCollided.AddOrSetValue(LOther, 1);
      end
      else
        LSeen.Add(LColKey, I);
    end;

    // Strict lock order: LMutex -> FLock (prevents ABBA deadlock with CommitFileIfMatch)
    LMutex := GetRootCommitMutex(FRootDir);
    LMutex.Acquire;
    try
      for I := 0 to High(AEntries) do
      begin
        if LCollided.ContainsKey(I) then
        begin
          Result[I].Status := pfsPathCollision;
          if Result[I].Detail = '' then Result[I].Detail := 'Windows case/NFC collision inside pack';
          Continue;
        end;
        LJournalKey := APackId + '#' + IntToStr(I);
        FLock.Acquire;
        try
          LAlreadyDone := FPackJournal.ContainsKey(LJournalKey) and
            (FPackJournal[LJournalKey] in [pfsCommitted, pfsAlreadyCommittedIdempotent]);
        finally
          FLock.Release;
        end;
        if LAlreadyDone then
        begin
          Result[I].Status := pfsAlreadyCommittedIdempotent;
          Result[I].Detail := 'journal replay skipped';
          Continue;
        end;
        LPartPath := TPath.Combine(FRootDir,
          '.dbsync.pack.' + APackId + '.' + IntToStr(I) + '.part');
        try
          LFS := TFileStream.Create(LPartPath, fmCreate or fmShareExclusive);
          try
            if Length(AEntries[I].Data) > 0 then
              LFS.WriteBuffer(AEntries[I].Data[0], Length(AEntries[I].Data));
            FlushFileBuffers(LFS.Handle);
          finally
            LFS.Free;
          end;
        except
          Result[I].Status := pfsLockedRetryable;
          Result[I].Detail := 'failed writing temp part';
          Continue;
        end;
        LCommit := CommitFileIfMatch(LPartPath, AEntries[I].RelPath,
          AEntries[I].ExpectedBaseSha256, AEntries[I].Entry, ABaseGen, LDetail);
        case LCommit of
          wcrCommitted:
            begin
              Result[I].Status := pfsCommitted;
              FLock.Acquire;
              try FPackJournal.AddOrSetValue(LJournalKey, pfsCommitted); finally FLock.Release; end;
            end;
          wcrAlreadyMatched:
            begin
              Result[I].Status := pfsAlreadyCommittedIdempotent;
              FLock.Acquire;
              try FPackJournal.AddOrSetValue(LJournalKey, pfsAlreadyCommittedIdempotent); finally FLock.Release; end;
            end;
          wcrTargetLocked:
            Result[I].Status := pfsLockedRetryable;
          wcrAccessDenied:
            Result[I].Status := pfsQuarantinedOrAccessDenied;
          wcrConflict, wcrTargetChanged, wcrStaleTombstoneBlocked:
            Result[I].Status := pfsConflict;
          wcrPathRejected:
            Result[I].Status := pfsPathCollision;
        end;
        Result[I].Detail := LDetail;
        if (Result[I].Status <> pfsCommitted) and TFile.Exists(LPartPath) then
          try TFile.Delete(LPartPath); except end;
      end;
      FLock.Acquire;
      try
        SavePackJournal;
      finally
        FLock.Release;
      end;
    finally
      LMutex.Release;
    end;
  finally
    LCollided.Free;
    LSeen.Free;
  end;
end;

function TDbWanManifestStore.ScanUploadGeneration(
  const ABaseline: TArray<TDbSyncFileEntry>;
  out ADeferredHotPaths: TArray<string>;
  AUtcNowFileTime100ns: Int64; ACoolOffMs: Integer): TArray<TDbSyncFileEntry>;
var
  LEngine: TDbSyncEngine;
  LScanned: TArray<TDbSyncFileEntry>;
  LBaseMap: TDictionary<string, TDbSyncFileEntry>;
  LEligible: TList<TDbSyncFileEntry>;
  LDeferred: TList<string>;
  LPrev, LEntry: TDbSyncFileEntry;
  LNorm, LColKey, LFullPath: string;
  I: Integer;
begin
  SetLength(Result, 0);
  SetLength(ADeferredHotPaths, 0);
  LEngine := TDbSyncEngine.Create(FHead.ChunkSize);
  LBaseMap := TDictionary<string, TDbSyncFileEntry>.Create;
  LEligible := TList<TDbSyncFileEntry>.Create;
  LDeferred := TList<string>.Create;
  try
    for I := 0 to High(ABaseline) do
    begin
      LPrev := ABaseline[I];
      if not LPrev.Deleted then
        LBaseMap.AddOrSetValue(BuildWindowsCollisionKey(FRootDir, LPrev.RelPath), LPrev);
    end;
    LScanned := LEngine.ScanDirectory(FRootDir, ABaseline);
    for I := 0 to High(LScanned) do
    begin
      LEntry := LScanned[I];
      if not IsSafeWanRelativePath(LEntry.RelPath, LNorm) then
        Continue;
      LColKey := BuildWindowsCollisionKey(FRootDir, LNorm);
      if LBaseMap.TryGetValue(LColKey, LPrev) and
         (LPrev.Size = LEntry.Size) and
         SameText(LPrev.WholeSha256, LEntry.WholeSha256) and
         SameStr(LPrev.RelPath, LNorm) then
        Continue;
      LFullPath := TPath.Combine(FRootDir, StringReplace(LNorm, '/', PathDelim, [rfReplaceAll]));
      if IsPathWithinHotFileCoolOff(LFullPath, AUtcNowFileTime100ns, ACoolOffMs) then
      begin
        LDeferred.Add(LNorm);
        Continue;
      end;
      LEntry.RelPath := LNorm;
      LEligible.Add(LEntry);
    end;
    ADeferredHotPaths := LDeferred.ToArray;
    Result := LEligible.ToArray;
  finally
    LDeferred.Free;
    LEligible.Free;
    LBaseMap.Free;
    LEngine.Free;
  end;
end;

initialization
  GRootMutexLock := TCriticalSection.Create;
  GRootMutexes := TDictionary<string, TCriticalSection>.Create;

finalization
  var MPair: TPair<string, TCriticalSection>;
  for MPair in GRootMutexes do MPair.Value.Free;
  FreeAndNil(GRootMutexes);
  FreeAndNil(GRootMutexLock);

end.
