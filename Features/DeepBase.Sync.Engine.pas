unit DeepBase.Sync.Engine;

{*******************************************************************************
  DeepBase.Sync.Engine - Chunked Hashing, Safe Rename/Resume & Sync Executor
  Reuses IDbFsIndexClient (optional fast discovery) with Win32 FileIdInfo +
  streaming SHA-256 chunking and .dbsync.part durable atomic commit.
*******************************************************************************}

interface

uses
  System.SysUtils,
  System.Classes,
  System.Generics.Collections,
  System.Hash,
  System.IOUtils,
  System.DateUtils,
  System.Math,
  {$IFDEF MSWINDOWS}
  Winapi.Windows,
  {$ENDIF}
  DeepBase.FS.IndexContract,
  DeepBase.Sync.Types,
  DeepBase.Sync.StateStore;

function TryQueryWin32FileId128(const AFullPath: string; out AFileId: TDbFileId128): Boolean;
function TryQueryWin32ChangeTime100ns(const AFullPath: string;
  out AChangeTime100ns: Int64; out AIsReparsePoint: Boolean): Boolean;
procedure EnsureNoReparsePointUnderRoot(const ARootFull, ATargetFull: string);
function GetFileMtimeUtcMs(const AFullPath: string): Int64;
procedure SetFileMtimeUtcMs(const AFullPath: string; AMtimeUtcMs: Int64);
function HashFileChunked(const AFullPath: string; AChunkSize: Integer;
  out AWholeSha256: string; out AChunks: TArray<TDbSyncChunkInfo>): Int64;
function ReadFileChunkBytes(const AFullPath: string; AOffset: Int64;
  ASize: Integer): TBytes;

type
  TDbSyncEngine = class
  private
    FChunkSize: Integer;
    FVerifyContentHashes: Boolean;
    procedure SetChunkSize(AValue: Integer);
    procedure DownloadFileAtomic(const ALocalRoot, ARelPath: string;
      const AEntry: TDbSyncFileEntry; const ATransport: IDbSyncTransport;
      var AStats: TDbSyncStats);
    procedure UploadFileResumable(const ALocalRoot: string;
      const AEntry: TDbSyncFileEntry; const ATransport: IDbSyncTransport;
      AStateStore: TDbSyncStateStore; var AStats: TDbSyncStats);
  public
    constructor Create(AChunkSize: Integer = DB_SYNC_DEFAULT_CHUNK_SIZE);

    function ScanDirectory(const ARootDir: string;
      const ABaseline: TArray<TDbSyncFileEntry>;
      const AIndexClient: IDbFsIndexClient = nil;
      AForceRehash: Boolean = False): TArray<TDbSyncFileEntry>;

    procedure SyncOnce(const ALocalRoot: string;
      const ATransport: IDbSyncTransport;
      AMode: TDbSyncMode;
      AConflictPolicy: TDbSyncConflictPolicy;
      out AStats: TDbSyncStats;
      const AIndexClient: IDbFsIndexClient = nil);

    property ChunkSize: Integer read FChunkSize write SetChunkSize;
    property VerifyContentHashes: Boolean read FVerifyContentHashes write FVerifyContentHashes;
  end;

implementation

{$IFDEF MSWINDOWS}
type
  TFileBasicInfo = record
    CreationTime: Int64;
    LastAccessTime: Int64;
    LastWriteTime: Int64;
    ChangeTime: Int64;
    FileAttributes: DWORD;
  end;

  TFileIdInfo = record
    VolumeSerialNumber: UInt64;
    FileId: array[0..15] of Byte;
  end;

const
  FILE_BASIC_INFO_CLASS = 0;
  FILE_ID_INFO_CLASS = 18;
  FILE_FLAG_OPEN_REPARSE_POINT_CONST = $00200000;
  FILE_ATTRIBUTE_REPARSE_POINT_CONST = $00000400;
  INVALID_FILE_ATTRIBUTES_CONST = DWORD($FFFFFFFF);

function GetFileInformationByHandleEx(hFile: THandle; FileInformationClass: Integer;
  lpFileInformation: Pointer; dwBufferSize: DWORD): BOOL; stdcall;
  external kernel32 name 'GetFileInformationByHandleEx';
{$ENDIF}

function TryQueryWin32ChangeTime100ns(const AFullPath: string;
  out AChangeTime100ns: Int64; out AIsReparsePoint: Boolean): Boolean;
{$IFDEF MSWINDOWS}
var
  LH: THandle;
  LInfo: TFileBasicInfo;
begin
  Result := False;
  AChangeTime100ns := 0;
  AIsReparsePoint := False;
  LH := CreateFileW(PChar(AFullPath), FILE_READ_ATTRIBUTES,
    FILE_SHARE_READ or FILE_SHARE_WRITE or FILE_SHARE_DELETE,
    nil, OPEN_EXISTING, FILE_FLAG_OPEN_REPARSE_POINT_CONST or FILE_FLAG_BACKUP_SEMANTICS, 0);
  if LH = INVALID_HANDLE_VALUE then Exit;
  try
    FillChar(LInfo, SizeOf(LInfo), 0);
    if GetFileInformationByHandleEx(LH, FILE_BASIC_INFO_CLASS, @LInfo, SizeOf(LInfo)) then
    begin
      AChangeTime100ns := LInfo.ChangeTime;
      AIsReparsePoint := (LInfo.FileAttributes and FILE_ATTRIBUTE_REPARSE_POINT_CONST) <> 0;
      Result := True;
    end;
  finally
    CloseHandle(LH);
  end;
end;
{$ELSE}
begin
  AChangeTime100ns := 0;
  AIsReparsePoint := False;
  Result := False;
end;
{$ENDIF}

procedure EnsureNoReparsePointUnderRoot(const ARootFull, ATargetFull: string);
{$IFDEF MSWINDOWS}
var
  LRoot, LTarget, LRel, LCur: string;
  LSegs: TArray<string>;
  LSeg: string;
  LAttr: DWORD;
begin
  LRoot := IncludeTrailingPathDelimiter(TPath.GetFullPath(ARootFull));
  LTarget := TPath.GetFullPath(ATargetFull);
  if (not SameText(IncludeTrailingPathDelimiter(LTarget), LRoot)) and
     (not LTarget.StartsWith(LRoot, True)) then
    raise EDbSyncSecurityException.CreateFmt('Sync path escapes root directory: "%s"', [ATargetFull]);

  LAttr := GetFileAttributesW(PChar(ExcludeTrailingPathDelimiter(LRoot)));
  if (LAttr <> INVALID_FILE_ATTRIBUTES_CONST) and
     ((LAttr and FILE_ATTRIBUTE_REPARSE_POINT_CONST) <> 0) then
    raise EDbSyncSecurityException.CreateFmt('Sync root must not be a reparse point: "%s"', [LRoot]);

  if SameText(IncludeTrailingPathDelimiter(LTarget), LRoot) then
    Exit;
  LRel := Copy(LTarget, Length(LRoot) + 1, MaxInt);
  if LRel = '' then Exit;
  LSegs := StringReplace(LRel, '/', PathDelim, [rfReplaceAll]).Split([PathDelim]);
  LCur := ExcludeTrailingPathDelimiter(LRoot);
  for LSeg in LSegs do
  begin
    if LSeg = '' then Continue;
    LCur := LCur + PathDelim + LSeg;
    LAttr := GetFileAttributesW(PChar(LCur));
    if LAttr = INVALID_FILE_ATTRIBUTES_CONST then
      Break; // non-existent suffix cannot yet be a reparse point
    if (LAttr and FILE_ATTRIBUTE_REPARSE_POINT_CONST) <> 0 then
      raise EDbSyncSecurityException.CreateFmt('Reparse point rejected inside sync root: "%s"', [LCur]);
  end;
end;
{$ELSE}
begin
  // No-op on non-Windows.
end;
{$ENDIF}

procedure EnumSyncFilesFailClosedOnReparse(const ARootFull: string; AOutFiles: TList<string>);
{$IFDEF MSWINDOWS}
  procedure WalkDir(const ADir: string);
  var
    LFind: TWin32FindDataW;
    LH: THandle;
    LName, LFull: string;
  begin
    LH := FindFirstFileW(PChar(IncludeTrailingPathDelimiter(ADir) + '*'), LFind);
    if LH = INVALID_HANDLE_VALUE then
      Exit;
    try
      repeat
        LName := LFind.cFileName;
        if (LName = '.') or (LName = '..') then
          Continue;
        if LowerCase(LName).StartsWith('.dbsync.') then
          Continue;
        LFull := IncludeTrailingPathDelimiter(ADir) + LName;
        // Fail closed before descending or omitting so a junction/symlink can never cause remote deletion.
        if (LFind.dwFileAttributes and FILE_ATTRIBUTE_REPARSE_POINT_CONST) <> 0 then
          raise EDbSyncSecurityException.CreateFmt('Reparse point rejected inside sync root: "%s"', [LFull]);
        if (LFind.dwFileAttributes and FILE_ATTRIBUTE_DIRECTORY) <> 0 then
          WalkDir(LFull)
        else
          AOutFiles.Add(LFull);
      until not FindNextFileW(LH, LFind);
    finally
      Winapi.Windows.FindClose(LH);
    end;
  end;

var
  LRootClean: string;
  LAttr: DWORD;
begin
  LRootClean := ExcludeTrailingPathDelimiter(TPath.GetFullPath(ARootFull));
  LAttr := GetFileAttributesW(PChar(LRootClean));
  if (LAttr <> INVALID_FILE_ATTRIBUTES_CONST) and
     ((LAttr and FILE_ATTRIBUTE_REPARSE_POINT_CONST) <> 0) then
    raise EDbSyncSecurityException.CreateFmt('Sync root must not be a reparse point: "%s"', [LRootClean]);
  WalkDir(LRootClean);
end;
{$ELSE}
var
  LFiles: TArray<string>;
  LF: string;
begin
  LFiles := TDirectory.GetFiles(ARootFull, '*', TSearchOption.soAllDirectories);
  for LF in LFiles do
    AOutFiles.Add(LF);
end;
{$ENDIF}

function TryQueryWin32FileId128(const AFullPath: string; out AFileId: TDbFileId128): Boolean;
{$IFDEF MSWINDOWS}
var
  LH: THandle;
  LInfo: TFileIdInfo;
begin
  Result := False;
  AFileId := TDbFileId128.Zero;
  LH := CreateFileW(PChar(AFullPath), FILE_READ_ATTRIBUTES,
    FILE_SHARE_READ or FILE_SHARE_WRITE or FILE_SHARE_DELETE,
    nil, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, 0);
  if LH = INVALID_HANDLE_VALUE then Exit;
  try
    FillChar(LInfo, SizeOf(LInfo), 0);
    if GetFileInformationByHandleEx(LH, FILE_ID_INFO_CLASS, @LInfo, SizeOf(LInfo)) then
    begin
      Move(LInfo.FileId[0], AFileId.Lo, SizeOf(UInt64));
      Move(LInfo.FileId[8], AFileId.Hi, SizeOf(UInt64));
      Result := not AFileId.IsZero;
    end;
  finally
    CloseHandle(LH);
  end;
end;
{$ELSE}
begin
  AFileId := TDbFileId128.Zero;
  Result := False;
end;
{$ENDIF}

function GetFileMtimeUtcMs(const AFullPath: string): Int64;
{$IFDEF MSWINDOWS}
var
  LAttr: WIN32_FILE_ATTRIBUTE_DATA;
  LFileTime: UInt64;
begin
  Result := 0;
  if GetFileAttributesExW(PChar(AFullPath), GetFileExInfoStandard, @LAttr) then
  begin
    LFileTime := (UInt64(LAttr.ftLastWriteTime.dwHighDateTime) shl 32) or
                 LAttr.ftLastWriteTime.dwLowDateTime;
    if LFileTime >= UInt64(116444736000000000) then
      Result := Int64((LFileTime - UInt64(116444736000000000)) div UInt64(10000));
  end;
end;
{$ELSE}
begin
  Result := MilliSecondsBetween(TFile.GetLastWriteTimeUtc(AFullPath), UnixDateDelta);
end;
{$ENDIF}

procedure SetFileMtimeUtcMs(const AFullPath: string; AMtimeUtcMs: Int64);
{$IFDEF MSWINDOWS}
var
  LH: THandle;
  LFileTime64: UInt64;
  LFT: TFileTime;
begin
  if AMtimeUtcMs <= 0 then Exit;
  LFileTime64 := UInt64(AMtimeUtcMs) * UInt64(10000) + UInt64(116444736000000000);
  LFT.dwLowDateTime := DWORD(LFileTime64 and $FFFFFFFF);
  LFT.dwHighDateTime := DWORD(LFileTime64 shr 32);
  LH := CreateFileW(PChar(AFullPath), FILE_WRITE_ATTRIBUTES,
    FILE_SHARE_READ or FILE_SHARE_WRITE or FILE_SHARE_DELETE,
    nil, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, 0);
  if LH = INVALID_HANDLE_VALUE then Exit;
  try
    SetFileTime(LH, nil, nil, @LFT);
  finally
    CloseHandle(LH);
  end;
end;
{$ELSE}
begin
  // No-op fallback on non-Windows.
end;
{$ENDIF}

function HashFileChunked(const AFullPath: string; AChunkSize: Integer;
  out AWholeSha256: string; out AChunks: TArray<TDbSyncChunkInfo>): Int64;
var
  LStream: TFileStream;
  LWholeHash: THashSHA2;
  LBuf: TBytes;
  LRead: Integer;
  LOffset: Int64;
  LIdx: Integer;
  LList: TList<TDbSyncChunkInfo>;
  LInfo: TDbSyncChunkInfo;
begin
  if AChunkSize < DB_SYNC_MIN_CHUNK_SIZE then
    AChunkSize := DB_SYNC_DEFAULT_CHUNK_SIZE;
  LWholeHash := THashSHA2.Create(THashSHA2.TSHA2Version.SHA256);
  LList := TList<TDbSyncChunkInfo>.Create;
  try
    LStream := TFileStream.Create(AFullPath, fmOpenRead or fmShareDenyWrite);
    try
      Result := LStream.Size;
      SetLength(LBuf, AChunkSize);
      LOffset := 0;
      LIdx := 0;
      repeat
        LRead := LStream.Read(LBuf[0], AChunkSize);
        if LRead > 0 then
        begin
          LWholeHash.Update(LBuf[0], LRead);
          LInfo.Index := LIdx;
          LInfo.Offset := LOffset;
          LInfo.Size := LRead;
          var LChunkHash := THashSHA2.Create(THashSHA2.TSHA2Version.SHA256);
          LChunkHash.Update(LBuf[0], LRead);
          LInfo.Sha256Hex := LowerCase(LChunkHash.HashAsString);
          LList.Add(LInfo);
          Inc(LOffset, LRead);
          Inc(LIdx);
        end;
      until LRead = 0;
    finally
      LStream.Free;
    end;
    AWholeSha256 := LowerCase(LWholeHash.HashAsString);
    AChunks := LList.ToArray;
  finally
    LList.Free;
  end;
end;

function ReadFileChunkBytes(const AFullPath: string; AOffset: Int64;
  ASize: Integer): TBytes;
var
  LStream: TFileStream;
begin
  if ASize <= 0 then
  begin
    SetLength(Result, 0);
    Exit;
  end;
  LStream := TFileStream.Create(AFullPath, fmOpenRead or fmShareDenyWrite);
  try
    LStream.Position := AOffset;
    SetLength(Result, ASize);
    if LStream.Read(Result[0], ASize) <> ASize then
      raise EDbSyncException.CreateFmt('Short read while chunking "%s" at %d', [AFullPath, AOffset]);
  finally
    LStream.Free;
  end;
end;

function ResolveLocalTargetPath(const ARootDir, ARelPath: string): string;
var
  LNorm, LRootFull, LCandFull: string;
begin
  if not NormalizeSafeRelativeSyncPath(ARelPath, LNorm) then
    raise EDbSyncSecurityException.CreateFmt('Unsafe sync relative path rejected: "%s"', [ARelPath]);
  LRootFull := IncludeTrailingPathDelimiter(TPath.GetFullPath(ARootDir));
  LCandFull := TPath.GetFullPath(TPath.Combine(LRootFull,
    StringReplace(LNorm, '/', PathDelim, [rfReplaceAll])));
  if not LCandFull.StartsWith(LRootFull, True) then
    raise EDbSyncSecurityException.CreateFmt('Sync path escapes root directory: "%s"', [ARelPath]);
  EnsureNoReparsePointUnderRoot(LRootFull, LCandFull);
  Result := LCandFull;
end;

{ TDbSyncEngine }

constructor TDbSyncEngine.Create(AChunkSize: Integer);
begin
  inherited Create;
  SetChunkSize(AChunkSize);
  // Default to strong content verification so equal-size/equal-mtime in-place edits are never missed.
  FVerifyContentHashes := True;
end;

procedure TDbSyncEngine.SetChunkSize(AValue: Integer);
begin
  if AValue < DB_SYNC_MIN_CHUNK_SIZE then
    FChunkSize := DB_SYNC_MIN_CHUNK_SIZE
  else if AValue > DB_SYNC_MAX_CHUNK_SIZE then
    FChunkSize := DB_SYNC_MAX_CHUNK_SIZE
  else
    FChunkSize := AValue;
end;

function TDbSyncEngine.ScanDirectory(const ARootDir: string;
  const ABaseline: TArray<TDbSyncFileEntry>;
  const AIndexClient: IDbFsIndexClient;
  AForceRehash: Boolean): TArray<TDbSyncFileEntry>;
var
  LRootFull, LFile, LRel, LNorm: string;
  LBaseMap: TDictionary<string, TDbSyncFileEntry>;
  LFiles: TList<string>;
  LList: TList<TDbSyncFileEntry>;
  LEntry, LPrev: TDbSyncFileEntry;
  LMtimeMs, LChangeTime100ns: Int64;
  LSize: Int64;
  LFileId: TDbFileId128;
  LIsReparse: Boolean;
begin
  LRootFull := IncludeTrailingPathDelimiter(TPath.GetFullPath(ARootDir));
  if not TDirectory.Exists(LRootFull) then
  begin
    SetLength(Result, 0);
    Exit;
  end;

  LBaseMap := TDictionary<string, TDbSyncFileEntry>.Create;
  LFiles := TList<string>.Create;
  LList := TList<TDbSyncFileEntry>.Create;
  try
    for LPrev in ABaseline do
      if not LPrev.Deleted then
        LBaseMap.AddOrSetValue(LPrev.RelPath, LPrev);

    // Optional IndexClient fast check kept strictly non-fatal; direct walk guarantees completeness.
    if AIndexClient <> nil then
      AIndexClient.Hello(TDbFsHelloRequest.Default('DeepBaseSync'));

    // Fail-closed directory walk: never traverse junctions and never silently drop entries as deleted.
    EnumSyncFilesFailClosedOnReparse(LRootFull, LFiles);
    for LFile in LFiles do
    begin
      LRel := Copy(LFile, Length(LRootFull) + 1, MaxInt);
      if not NormalizeSafeRelativeSyncPath(LRel, LNorm) then
        Continue; // skips internal .dbsync.* files/dirs cleanly

      LIsReparse := False;
      LChangeTime100ns := 0;
      TryQueryWin32ChangeTime100ns(LFile, LChangeTime100ns, LIsReparse);
      if LIsReparse then
        raise EDbSyncSecurityException.CreateFmt('Reparse point rejected inside sync root: "%s"', [LFile]);
      EnsureNoReparsePointUnderRoot(LRootFull, LFile);

      LSize := TFile.GetSize(LFile);
      LMtimeMs := GetFileMtimeUtcMs(LFile);
      TryQueryWin32FileId128(LFile, LFileId);

      LEntry := Default(TDbSyncFileEntry);
      LEntry.RelPath := LNorm;
      LEntry.Size := LSize;
      LEntry.MtimeUtcMs := LMtimeMs;
      LEntry.ChangeTime100ns := LChangeTime100ns;
      LEntry.FileId := LFileId;

      if (not FVerifyContentHashes) and (not AForceRehash) and
         LBaseMap.TryGetValue(LNorm, LPrev) and
         (LPrev.Size = LSize) and
         (LPrev.MtimeUtcMs = LMtimeMs) and
         (LChangeTime100ns > 0) and (LPrev.ChangeTime100ns = LChangeTime100ns) and
         (LPrev.WholeSha256 <> '') and
         ((LPrev.FileId.IsZero and LFileId.IsZero) or LPrev.FileId.Equals(LFileId)) then
      begin
        LEntry.WholeSha256 := LPrev.WholeSha256;
        LEntry.Chunks := LPrev.Chunks;
      end
      else
        LEntry.Size := HashFileChunked(LFile, FChunkSize, LEntry.WholeSha256, LEntry.Chunks);

      LList.Add(LEntry);
    end;
    Result := LList.ToArray;
  finally
    LList.Free;
    LFiles.Free;
    LBaseMap.Free;
  end;
end;

procedure TDbSyncEngine.UploadFileResumable(const ALocalRoot: string;
  const AEntry: TDbSyncFileEntry; const ATransport: IDbSyncTransport;
  AStateStore: TDbSyncStateStore; var AStats: TDbSyncStats);
var
  LFullPath: string;
  I: Integer;
  LChunk: TDbSyncChunkInfo;
  LBytes: TBytes;
begin
  LFullPath := ResolveLocalTargetPath(ALocalRoot, AEntry.RelPath);
  for I := 0 to High(AEntry.Chunks) do
  begin
    LChunk := AEntry.Chunks[I];
    if not IsValidSha256Hex(LChunk.Sha256Hex) then
      raise EDbSyncSecurityException.Create('Invalid chunk SHA-256 hex');

    if AStateStore.HasCompletedChunk(AEntry.RelPath, AEntry.WholeSha256, LChunk.Sha256Hex) and
       ATransport.HasChunk(LChunk.Sha256Hex) then
    begin
      Inc(AStats.ChunksSkippedByResume);
      Continue;
    end;

    if ATransport.HasChunk(LChunk.Sha256Hex) then
    begin
      Inc(AStats.ChunksSkippedByResume);
      AStateStore.MarkChunkCompleted(AEntry.RelPath, AEntry.WholeSha256,
        Length(AEntry.Chunks), LChunk.Sha256Hex);
      Continue;
    end;

    LBytes := ReadFileChunkBytes(LFullPath, LChunk.Offset, LChunk.Size);
    ATransport.PutChunk(LChunk.Sha256Hex, LBytes);
    Inc(AStats.ChunksUploaded);
    Inc(AStats.BytesUploaded, Length(LBytes));
    AStateStore.MarkChunkCompleted(AEntry.RelPath, AEntry.WholeSha256,
      Length(AEntry.Chunks), LChunk.Sha256Hex);
  end;
  ATransport.CommitRemoteFile(AEntry, '');
  AStateStore.ClearFileCheckpoint(AEntry.RelPath);
  Inc(AStats.FilesUploaded);
end;

procedure TDbSyncEngine.DownloadFileAtomic(const ALocalRoot, ARelPath: string;
  const AEntry: TDbSyncFileEntry; const ATransport: IDbSyncTransport;
  var AStats: TDbSyncStats);
var
  LFinalPath, LDir, LPartPath, LChunkSha, LWholeSha: string;
  LStream: TFileStream;
  LWholeHash: THashSHA2;
  I: Integer;
  LChunk: TDbSyncChunkInfo;
  LBytes: TBytes;
  {$IFDEF MSWINDOWS}
  LMoveOk: Boolean;
  {$ENDIF}
begin
  LFinalPath := ResolveLocalTargetPath(ALocalRoot, ARelPath);
  LDir := TPath.GetDirectoryName(LFinalPath);
  if (LDir <> '') and (not TDirectory.Exists(LDir)) then
    TDirectory.CreateDirectory(LDir);

  LPartPath := LFinalPath + '.' + NewSyncGuid8 + DB_SYNC_PART_SUFFIX;
  LWholeHash := THashSHA2.Create(THashSHA2.TSHA2Version.SHA256);
  try
    LStream := TFileStream.Create(LPartPath, fmCreate or fmShareExclusive);
    try
      for I := 0 to High(AEntry.Chunks) do
      begin
        LChunk := AEntry.Chunks[I];
        if not IsValidSha256Hex(LChunk.Sha256Hex) then
          raise EDbSyncSecurityException.Create('Remote chunk SHA-256 invalid');
        LBytes := ATransport.GetChunk(LChunk.Sha256Hex);
        var LChunkHash := THashSHA2.Create(THashSHA2.TSHA2Version.SHA256);
        if Length(LBytes) > 0 then
          LChunkHash.Update(LBytes[0], Length(LBytes));
        LChunkSha := LowerCase(LChunkHash.HashAsString);
        if (Length(LBytes) <> LChunk.Size) or (not SameText(LChunkSha, LChunk.Sha256Hex)) then
          raise EDbSyncSecurityException.CreateFmt('Downloaded chunk integrity check failed for "%s"', [ARelPath]);
        if Length(LBytes) > 0 then
        begin
          LStream.WriteBuffer(LBytes[0], Length(LBytes));
          LWholeHash.Update(LBytes[0], Length(LBytes));
        end;
        Inc(AStats.ChunksDownloaded);
        Inc(AStats.BytesDownloaded, Length(LBytes));
      end;
      LWholeSha := LowerCase(LWholeHash.HashAsString);
      if (AEntry.WholeSha256 <> '') and (not SameText(LWholeSha, AEntry.WholeSha256)) then
        raise EDbSyncSecurityException.CreateFmt('Downloaded file SHA-256 mismatch for "%s"', [ARelPath]);
      {$IFDEF MSWINDOWS}
      if not FlushFileBuffers(LStream.Handle) then
        RaiseLastOSError;
      {$ENDIF}
    finally
      LStream.Free;
    end;

    {$IFDEF MSWINDOWS}
    LMoveOk := MoveFileExW(PChar(LPartPath), PChar(LFinalPath),
      MOVEFILE_REPLACE_EXISTING or MOVEFILE_WRITE_THROUGH);
    if not LMoveOk then
      RaiseLastOSError;
    {$ELSE}
    if TFile.Exists(LFinalPath) then TFile.Delete(LFinalPath);
    TFile.Move(LPartPath, LFinalPath);
    {$ENDIF}
    SetFileMtimeUtcMs(LFinalPath, AEntry.MtimeUtcMs);
    Inc(AStats.FilesDownloaded);
  except
    if TFile.Exists(LPartPath) then
      try TFile.Delete(LPartPath); except end;
    raise;
  end;
end;

procedure TDbSyncEngine.SyncOnce(const ALocalRoot: string;
  const ATransport: IDbSyncTransport; AMode: TDbSyncMode;
  AConflictPolicy: TDbSyncConflictPolicy; out AStats: TDbSyncStats;
  const AIndexClient: IDbFsIndexClient);
var
  LStateStore: TDbSyncStateStore;
  LBaseline, LLocal, LRemote, LNewBaseline: TArray<TDbSyncFileEntry>;
  LPlan: TArray<TDbSyncPlanItem>;
  LItem: TDbSyncPlanItem;
  LEntry: TDbSyncFileEntry;
  LOldFull, LNewFull, LDir: string;
begin
  AStats.Reset;
  if ATransport = nil then
    raise EDbSyncException.Create('Sync transport is nil');

  LStateStore := TDbSyncStateStore.Create(ALocalRoot);
  try
    LBaseline := LStateStore.LoadBaseline;
    LLocal := ScanDirectory(ALocalRoot, LBaseline, AIndexClient);
    AStats.FilesScanned := Length(LLocal);

    LRemote := ATransport.ListRemoteEntries;
    for LEntry in LRemote do
      if (not LEntry.Deleted) and (not IsSafeRelativeSyncPath(LEntry.RelPath)) then
        raise EDbSyncSecurityException.CreateFmt(
          'Remote entry contains unsafe relative path: "%s"', [LEntry.RelPath]);

    LPlan := TDbSyncPlanner.BuildPlan(AMode, AConflictPolicy, LBaseline, LLocal, LRemote);
    for LItem in LPlan do
    begin
      case LItem.Kind of
        sakRemoteRenameMove:
          if ATransport.RenameRemoteFile(LItem.OldRelPath, LItem.RelPath) then
            Inc(AStats.FilesRenamedMoved)
          else
          begin
            UploadFileResumable(ALocalRoot, LItem.SourceEntry, ATransport, LStateStore, AStats);
            ATransport.DeleteRemoteFile(LItem.OldRelPath);
          end;

        sakLocalRenameMove:
          begin
            LOldFull := ResolveLocalTargetPath(ALocalRoot, LItem.OldRelPath);
            LNewFull := ResolveLocalTargetPath(ALocalRoot, LItem.RelPath);
            LDir := TPath.GetDirectoryName(LNewFull);
            if (LDir <> '') and (not TDirectory.Exists(LDir)) then
              TDirectory.CreateDirectory(LDir);
            TFile.Move(LOldFull, LNewFull);
            Inc(AStats.FilesRenamedMoved);
          end;

        sakUploadFile:
          UploadFileResumable(ALocalRoot, LItem.SourceEntry, ATransport, LStateStore, AStats);

        sakDownloadFile:
          DownloadFileAtomic(ALocalRoot, LItem.RelPath, LItem.SourceEntry, ATransport, AStats);

        sakDeleteRemote:
          begin
            ATransport.DeleteRemoteFile(LItem.RelPath);
            Inc(AStats.FilesDeleted);
          end;

        sakDeleteLocal:
          begin
            LOldFull := ResolveLocalTargetPath(ALocalRoot, LItem.RelPath);
            if TFile.Exists(LOldFull) then
            begin
              TFile.Delete(LOldFull);
              Inc(AStats.FilesDeleted);
            end;
          end;

        sakConflictCopy:
          begin
            // Preserve BOTH versions and converge both peers cleanly so subsequent rounds never lose local A:
            // 1) Save remote B locally under conflict path while remote still holds B's chunks;
            // 2) Persist conflict copy B on remote as well;
            // 3) Upload local canonical A to remote so Local == Remote == NewBaseline.
            DownloadFileAtomic(ALocalRoot, LItem.ConflictRelPath, LItem.SourceEntry, ATransport, AStats);
            var LConflictRemoteEntry := LItem.SourceEntry;
            LConflictRemoteEntry.RelPath := LItem.ConflictRelPath;
            UploadFileResumable(ALocalRoot, LConflictRemoteEntry, ATransport, LStateStore, AStats);
            UploadFileResumable(ALocalRoot, LItem.TargetEntry, ATransport, LStateStore, AStats);
            Inc(AStats.ConflictsCreated);
          end;
      end;
    end;

    // Persist refreshed baseline after successful execution.
    LNewBaseline := ScanDirectory(ALocalRoot, LLocal, AIndexClient);
    LStateStore.SaveBaseline(LNewBaseline);
  finally
    LStateStore.Free;
  end;
end;

end.
