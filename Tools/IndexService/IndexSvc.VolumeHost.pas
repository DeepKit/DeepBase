unit IndexSvc.VolumeHost;

{ ============================================================================
  IndexSvc.VolumeHost - Live Fixed-NTFS Volume Host & USN Tail Loop (L1-WP8H)

  Contract (WO-DEEPBASE-L1-WP8 V3.1 Sec 3.1 - 3.3 & 3.6):
    - Auto-enumerates fixed NTFS volumes (or honors explicit --volumes C:,D:).
    - Registers every TDbVolumeIndexEngine with TDbIndexRpcServer immediately
      so hello reports live volume state transitions without blocking accept.
    - Recovery order per volume:
        1) Load CRC32C snapshot & check USN continuity:
           JournalID unchanged AND max(FirstUsn,LowestValidUsn) <= AppliedUsn <= NextUsn.
           On hit: replay [AppliedUsn, NextUsn) -> vsReady (or vsDegradedPartial).
        2) On miss/invalid: Step 1-5 two-phase cold build:
           Step 1 QueryUsnJournal (U0) + root FileIdInfo (128-bit ID + 64-bit serial)
           Step 2 FSCTL_ENUM_USN_DATA skeleton -> vsBuildingSkeleton (preview search)
           Step 3 FileIdExtdDirectoryInfo hydration (THREAD_MODE_BACKGROUND_BEGIN,
                  never crosses reparse points, honors StopEvent per dir)
           Step 4 OpenFileById reconciliation for multi-hardlink conflicts
           Step 5 Replay [U0, U1) & publish AppliedUsn -> vsReady / vsDegradedPartial
    - Background FSCTL_READ_USN_JOURNAL tail loop pairs rename old/new, updates
      dirty-meta queue on long-open writes, saves periodic & shutdown CRC32C
      snapshots, and restarts cold build cleanly on journal wrap/deletion.
    - Zero Vcl.*, Indy, Commerce, Everything, or FileWatcher dependencies.
  ============================================================================ }

interface

uses
  System.SysUtils,
  System.Classes,
  System.SyncObjs,
  System.Generics.Collections,
  Winapi.Windows,
  DeepBase.FS.IndexContract,
  DeepBase.FS.NtfsIndex,
  IndexSvc.MmapStore,
  IndexSvc.Engine,
  IndexSvc.Snapshot,
  IndexSvc.RpcServer;

const
  DB_SNAPSHOT_INTERVAL_MS = 30000;
  DB_COMPACT_MIN_OPS = 8192;
  DB_COMPACT_MIN_BYTES = 16 * 1024 * 1024;
  DB_COMPACT_MAX_INTERVAL_MS = 15 * 60 * 1000;
  DB_USN_READ_TIMEOUT_MS = 500;
  DB_COLD_RETRY_DELAY_MS = 5000;
  DB_TRACE_LOG_MAX_BYTES = 2 * 1024 * 1024;

type
  TDbVolumeIdentity = record
    DriveRoot: string;
    VolumeGuid: string;
    VolumeSerial64: UInt64;
    RootFileId: TDbFileId128;
  end;

  TDbVolumeHostManager = class
  private
    FDataDir: string;
    FStopEvent: THandle;
    FServer: TDbIndexRpcServer;
    FEngines: TObjectList<TDbVolumeIndexEngine>;
    FThreads: TList<TThread>;
    function DiscoverFixedNtfsVolumes(const FilterCsv: string): TArray<string>;
  public
    constructor Create(const ADataDir: string; AStopEvent: THandle;
      AServer: TDbIndexRpcServer; const AVolumesCsv: string = '');
    destructor Destroy; override;
    procedure StartAll;
    procedure StopAndJoin;
    function VolumeCount: Integer;
  end;

function QueryVolumeRootIdentity(const DriveRoot: string;
  out Id: TDbVolumeIdentity; out Win32Error: DWORD): Boolean;
function SnapshotFilePathForVolume(const DataDir, VolumeGuid: string): string;

implementation

const
  CFileIdInfoClass = 18;
  CDriveFixed = 3;

type
  TFileIdInfoRec = record
    VolumeSerialNumber: UInt64;
    FileId: TDbFileId128;
  end;

  TVolumeWorkerThread = class(TThread)
  private
    FDriveRoot: string;
    FDataDir: string;
    FSnapPath: string;
    FLogPath: string;
    FStopEvent: THandle;
    FEngine: TDbVolumeIndexEngine;
    FBackend: INtfsVolumeBackend;
    FDirtyQueue: TDbDirtyMetaQueue;
    FPendingRenames: TDictionary<TDbFileId128, TDbUsnRecord>;
    FLastAppliedUsn: Int64;
    FLastJournalId: UInt64;
    FSnapDirty: Boolean;
    FLastSnapTick: UInt64;
    function Stopped: Boolean; inline;
    function SleepOrStop(Ms: Cardinal): Boolean;
    procedure TraceLog(const Msg: string);
    function TryLoadAndReplaySnapshot(const LiveInfo: TDbUsnJournalInfo;
      const VolId: TDbVolumeIdentity): Boolean;
    function RunColdBuild(const VolId: TDbVolumeIdentity;
      out OutJournalId: UInt64; out OutAppliedUsn: Int64): Boolean;
    function ReplayUsnRange(JournalId: UInt64; StartUsn, EndUsn: Int64;
      out NewUsn: Int64): Boolean;
    procedure ApplyUsnRecord(const Rec: TDbUsnRecord; EmitChange: Boolean);
    procedure FlushDueDirtyMeta;
    procedure SaveSnapshotIfNeeded(Force: Boolean);
  protected
    procedure Execute; override;
  public
    constructor Create(const ADriveRoot, ADataDir: string;
      AStopEvent: THandle; AEngine: TDbVolumeIndexEngine);
    destructor Destroy; override;
  end;

var
  GTraceLogLock: TCriticalSection = nil;

function GetFileInformationByHandleEx(hFile: THandle;
  FileInformationClass: DWORD; lpFileInformation: Pointer;
  dwBufferSize: DWORD): BOOL; stdcall;
  external 'kernel32.dll' name 'GetFileInformationByHandleEx';

function GetVolumeNameForVolumeMountPointW(lpszVolumeMountPoint: LPCWSTR;
  lpszVolumeName: LPWSTR; cchBufferLength: DWORD): BOOL; stdcall;
  external 'kernel32.dll' name 'GetVolumeNameForVolumeMountPointW';

function QueryVolumeRootIdentity(const DriveRoot: string;
  out Id: TDbVolumeIdentity; out Win32Error: DWORD): Boolean;
var
  GuidBuf: array[0..127] of WideChar;
  hRoot: THandle;
  Info: TFileIdInfoRec;
  RootNorm: string;
begin
  Id := System.Default(TDbVolumeIdentity);
  RootNorm := IncludeTrailingPathDelimiter(DriveRoot);
  Id.DriveRoot := RootNorm;
  FillChar(GuidBuf, SizeOf(GuidBuf), 0);
  if GetVolumeNameForVolumeMountPointW(PWideChar(RootNorm), @GuidBuf[0], Length(GuidBuf)) then
    Id.VolumeGuid := string(PWideChar(@GuidBuf[0]))
  else
    Id.VolumeGuid := RootNorm;

  hRoot := CreateFileW(PWideChar(RootNorm), 0,
    FILE_SHARE_READ or FILE_SHARE_WRITE or FILE_SHARE_DELETE,
    nil, OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS, 0);
  if hRoot = INVALID_HANDLE_VALUE then
  begin
    Win32Error := GetLastError;
    Exit(False);
  end;
  try
    Info := System.Default(TFileIdInfoRec);
    if not GetFileInformationByHandleEx(hRoot, CFileIdInfoClass, @Info, SizeOf(Info)) then
    begin
      Win32Error := GetLastError;
      Exit(False);
    end;
    Id.VolumeSerial64 := Info.VolumeSerialNumber;
    Id.RootFileId := Info.FileId;
    Win32Error := ERROR_SUCCESS;
    Result := True;
  finally
    CloseHandle(hRoot);
  end;
end;

function SnapshotFilePathForVolume(const DataDir, VolumeGuid: string): string;
var
  I: Integer;
  Safe: string;
  Ch: Char;
begin
  Safe := '';
  for I := 1 to Length(VolumeGuid) do
  begin
    Ch := VolumeGuid[I];
    if CharInSet(Ch, ['0'..'9', 'a'..'z', 'A'..'Z', '-']) then
      Safe := Safe + LowerCase(Ch);
  end;
  if Safe = '' then
    Safe := 'vol';
  Result := IncludeTrailingPathDelimiter(DataDir) + 'vol-' + Safe + '.dbidx';
end;

function IsNtfsFixedDrive(const Root: string): Boolean;
var
  FsName: array[0..63] of WideChar;
  Serial, MaxComp, Flags: DWORD;
begin
  Result := False;
  if GetDriveTypeW(PWideChar(Root)) <> CDriveFixed then
    Exit;
  FillChar(FsName, SizeOf(FsName), 0);
  Serial := 0; MaxComp := 0; Flags := 0;
  if GetVolumeInformationW(PWideChar(Root), nil, 0, @Serial, MaxComp, Flags,
    @FsName[0], Length(FsName)) then
    Result := SameText(string(PWideChar(@FsName[0])), 'NTFS');
end;

{ TVolumeWorkerThread }

function AVolumeRootOrDefault(const S: string): string;
begin
  if Trim(S) = '' then
    Result := 'C:\'
  else
    Result := Trim(S);
end;

constructor TVolumeWorkerThread.Create(const ADriveRoot, ADataDir: string;
  AStopEvent: THandle; AEngine: TDbVolumeIndexEngine);
begin
  inherited Create(True);
  FreeOnTerminate := False;
  FDriveRoot := IncludeTrailingPathDelimiter(AVolumeRootOrDefault(ADriveRoot));
  FDataDir := ADataDir;
  FStopEvent := AStopEvent;
  FEngine := AEngine;
  FBackend := TWin32NtfsVolumeBackend.Create(FDriveRoot);
  FDirtyQueue := TDbDirtyMetaQueue.Create(16384);
  FPendingRenames := TDictionary<TDbFileId128, TDbUsnRecord>.Create;
  FSnapPath := SnapshotFilePathForVolume(FDataDir, FEngine.VolumeGuid);
  if FDataDir <> '' then
    FLogPath := IncludeTrailingPathDelimiter(FDataDir) + 'coldbuild.log'
  else
    FLogPath := '';
  FLastSnapTick := GetTickCount64;
end;

destructor TVolumeWorkerThread.Destroy;
begin
  FPendingRenames.Free;
  FDirtyQueue.Free;
  inherited Destroy;
end;

function TVolumeWorkerThread.Stopped: Boolean;
begin
  Result := Terminated or (WaitForSingleObject(FStopEvent, 0) = WAIT_OBJECT_0);
end;

function TVolumeWorkerThread.SleepOrStop(Ms: Cardinal): Boolean;
begin
  if Terminated then
    Exit(True);
  Result := WaitForSingleObject(FStopEvent, Ms) = WAIT_OBJECT_0;
end;

procedure TVolumeWorkerThread.TraceLog(const Msg: string);
var
  Line: UTF8String;
  FS: TFileStream;
  OldPath: string;
begin
  if FLogPath = '' then
    Exit;
  try
    Line := UTF8String(Format('[%s][%s] %s'#13#10,
      [FormatDateTime('hh:nn:ss.zzz', Now), FDriveRoot, Msg]));
    if GTraceLogLock <> nil then
      GTraceLogLock.Acquire;
    try
      if FileExists(FLogPath) then
      begin
        FS := TFileStream.Create(FLogPath, fmOpenReadWrite or fmShareDenyNone);
        if FS.Size >= DB_TRACE_LOG_MAX_BYTES then
        begin
          FS.Free;
          OldPath := FLogPath + '.old';
          if FileExists(OldPath) then
            System.SysUtils.DeleteFile(OldPath);
          if not RenameFile(FLogPath, OldPath) then
            System.SysUtils.DeleteFile(FLogPath);
          FS := TFileStream.Create(FLogPath, fmCreate or fmShareDenyNone);
        end;
      end
      else
        FS := TFileStream.Create(FLogPath, fmCreate or fmShareDenyNone);
      try
        FS.Seek(0, soEnd);
        FS.WriteBuffer(Line[1], Length(Line));
      finally
        FS.Free;
      end;
    finally
      if GTraceLogLock <> nil then
        GTraceLogLock.Release;
    end;
  except
    // Diagnostic log must never abort indexing.
  end;
end;

procedure TVolumeWorkerThread.SaveSnapshotIfNeeded(Force: Boolean);
var
  Err: string;
  Ops, EstBytes, ElapsedMs: UInt64;
  ShouldCompact: Boolean;
begin
  FEngine.RetryRetiredFileDeletes;
  if (FDataDir = '') or (FLastJournalId = 0) then
    Exit;
  Ops := FEngine.DeltaOpsCount;
  EstBytes := FEngine.DeltaEstimatedBytes;
  ElapsedMs := GetTickCount64 - FLastSnapTick;

  if not FEngine.IsMappedMode then
    ShouldCompact := Force or FSnapDirty
  else if Force then
    ShouldCompact := (Ops > 0) or FSnapDirty
  else
    ShouldCompact := (Ops >= DB_COMPACT_MIN_OPS) or
      (EstBytes >= DB_COMPACT_MIN_BYTES) or
      ((Ops > 0) and (ElapsedMs >= DB_COMPACT_MAX_INTERVAL_MS));

  if not ShouldCompact then
    Exit;

  FEngine.PublishAppliedWatermark(FLastJournalId, FLastAppliedUsn);
  if FEngine.CommitToMmapSnapshot(FDataDir, Err) then
  begin
    FSnapDirty := False;
    FLastSnapTick := GetTickCount64;
    TraceLog(Format('Compacted v2 mmap gen=%u objects=%u delta_ops_before=%u',
      [FEngine.ActiveGeneration, FEngine.ObjectCount, Ops]));
  end
  else
    TraceLog('CommitToMmapSnapshot failed: ' + Err);
end;

procedure TVolumeWorkerThread.ApplyUsnRecord(const Rec: TDbUsnRecord;
  EmitChange: Boolean);
var
  OldRec: TDbUsnRecord;
  Meta: TDbNtfsAuthoritativeMeta;
  Err: DWORD;
  HaveMeta: Boolean;
  EofVal, AllocVal, MtimeVal: UInt64;
  Attrs: DWORD;
  State: TDbFsMetaState;
begin
  if (Rec.Reason and DB_USN_REASON_RENAME_OLD_NAME) <> 0 then
  begin
    FPendingRenames.AddOrSetValue(Rec.FileId, Rec);
    Exit;
  end;

  if (Rec.Reason and DB_USN_REASON_RENAME_NEW_NAME) <> 0 then
  begin
    if FPendingRenames.TryGetValue(Rec.FileId, OldRec) then
    begin
      FPendingRenames.Remove(Rec.FileId);
      if EmitChange then
        FEngine.RenameOrMove(Rec.FileId, OldRec.ParentFileId, Rec.ParentFileId,
          OldRec.FileName, Rec.FileName, Rec.TimeStampUtc)
      else
      begin
        FEngine.RemoveEdge(OldRec.FileId, OldRec.ParentFileId, OldRec.FileName, 0);
        FEngine.UpsertObject(Rec.FileId, Rec.ParentFileId, Rec.FileName,
          Rec.FileAttributes, 0, 0, Rec.TimeStampUtc, msProvisional, esAuthoritative, False, 0);
      end;
      Exit;
    end;
    // Unpaired rename-in from outside tracked set: upsert new edge cleanly.
  end;

  if (Rec.Reason and DB_USN_REASON_FILE_DELETE) <> 0 then
  begin
    FPendingRenames.Remove(Rec.FileId);
    FDirtyQueue.ClearDirty(Rec.FileId);
    FEngine.RemoveEdge(Rec.FileId, Rec.ParentFileId, Rec.FileName, Rec.TimeStampUtc);
    Exit;
  end;

  if (Rec.Reason and DB_USN_REASON_SECURITY_CHANGE) <> 0 then
    FEngine.RecordSecurityChange(Rec.FileId, Rec.TimeStampUtc);

  if IsUsnWriteReasonWithoutClose(Rec.Reason) then
  begin
    FDirtyQueue.MarkDirty(Rec.FileId, GetTickCount64);
    FEngine.SetHasDirtyMeta(True);
  end
  else if (Rec.Reason and DB_USN_REASON_CLOSE) <> 0 then
  begin
    FDirtyQueue.ClearDirty(Rec.FileId);
    FEngine.SetHasDirtyMeta(FDirtyQueue.Count > 0);
  end;

  if ((Rec.Reason and (DB_USN_REASON_FILE_CREATE or DB_USN_REASON_RENAME_NEW_NAME or
      DB_USN_REASON_HARD_LINK_CHANGE or DB_USN_REASON_BASIC_INFO_CHANGE or
      DB_USN_REASON_REPARSE_POINT_CHANGE or DB_USN_REASON_CLOSE)) <> 0) then
  begin
    HaveMeta := FBackend.QueryAuthoritativeMetaById(Rec.FileId, Meta, Err);
    if HaveMeta then
    begin
      EofVal := Meta.EndOfFile;
      AllocVal := Meta.AllocationSize;
      MtimeVal := Meta.LastWriteTimeUtc;
      Attrs := Meta.FileAttributes;
      State := msHydrated;
    end
    else
    begin
      EofVal := 0;
      AllocVal := 0;
      MtimeVal := Rec.TimeStampUtc;
      Attrs := Rec.FileAttributes;
      State := msProvisional;
    end;
    FEngine.UpsertObject(Rec.FileId, Rec.ParentFileId, Rec.FileName, Attrs,
      EofVal, AllocVal, MtimeVal, State, esAuthoritative, EmitChange, Rec.TimeStampUtc);
  end;
end;

procedure TVolumeWorkerThread.FlushDueDirtyMeta;
var
  Due: TArray<TDbFileId128>;
  I: Integer;
  Meta: TDbNtfsAuthoritativeMeta;
  Err: DWORD;
begin
  Due := FDirtyQueue.PopDue(GetTickCount64, 32);
  for I := 0 to High(Due) do
  begin
    if Stopped then
      Break;
    if FBackend.QueryAuthoritativeMetaById(Due[I], Meta, Err) then
      FEngine.UpsertObject(Due[I], TDbFileId128.Zero, '', Meta.FileAttributes,
        Meta.EndOfFile, Meta.AllocationSize, Meta.LastWriteTimeUtc,
        msDirty, esAuthoritative, False, 0);
  end;
  FEngine.SetHasDirtyMeta((FDirtyQueue.Count > 0) or FDirtyQueue.Overflowed);
end;

function TVolumeWorkerThread.ReplayUsnRange(JournalId: UInt64;
  StartUsn, EndUsn: Int64; out NewUsn: Int64): Boolean;
var
  CurUsn: Int64;
  Res: TDbUsnParseResult;
  I: Integer;
begin
  NewUsn := StartUsn;
  CurUsn := StartUsn;
  while (not Stopped) and (CurUsn < EndUsn) do
  begin
    Res := FBackend.ReadUsnJournal(JournalId, CurUsn, DB_USN_WATCH_MASK, 0);
    if not Res.Ok then
      Exit(False);
    if Length(Res.Records) = 0 then
    begin
      if Res.NextStartUsn > CurUsn then
        CurUsn := Res.NextStartUsn;
      Break;
    end;
    for I := 0 to High(Res.Records) do
    begin
      if Res.Records[I].Usn >= EndUsn then
      begin
        NewUsn := EndUsn;
        Exit(True);
      end;
      ApplyUsnRecord(Res.Records[I], False);
    end;
    if Res.NextStartUsn <= CurUsn then
      Break;
    CurUsn := Res.NextStartUsn;
  end;
  NewUsn := CurUsn;
  Result := not Stopped;
end;

function TVolumeWorkerThread.TryLoadAndReplaySnapshot(
  const LiveInfo: TDbUsnJournalInfo; const VolId: TDbVolumeIdentity): Boolean;
var
  BaseView: IDbMmapSnapshotView;
  LoadedGen: UInt64;
  VolSafe, Err: string;
  NewUsn, SavedAppliedUsn: Int64;
begin
  Result := False;
  VolSafe := VolumeSafeToken(FEngine.VolumeGuid);
  if not OpenBestSnapshotView(FDataDir, VolSafe, LiveInfo, True, BaseView, LoadedGen, Err) then
  begin
    TraceLog('v2 mmap snapshot miss/invalid (will rebuild v2): ' + Err);
    Exit;
  end;
  if (BaseView.GetVolumeSerial <> VolId.VolumeSerial64) or
     (not BaseView.GetRootFileId.Equals(VolId.RootFileId)) then
  begin
    TraceLog('v2 mmap snapshot identity mismatch');
    Exit;
  end;
  SavedAppliedUsn := BaseView.GetAppliedUsn;
  if not FEngine.MountMmapSnapshot(BaseView, LoadedGen) then
  begin
    TraceLog('MountMmapSnapshot failed');
    Exit;
  end;
  BaseView := nil;
  CleanupOrphanSnapshotFiles(FDataDir, VolSafe, LoadedGen);

  FEngine.SetVolumeState(vsReplayingUsn);
  if not ReplayUsnRange(LiveInfo.JournalId, SavedAppliedUsn, LiveInfo.NextUsn, NewUsn) then
  begin
    TraceLog('Snapshot ReplayUsnRange failed');
    Exit;
  end;
  FLastJournalId := LiveInfo.JournalId;
  FLastAppliedUsn := LiveInfo.NextUsn;
  FEngine.PublishAppliedWatermark(FLastJournalId, FLastAppliedUsn);
  if FEngine.GetVolumeStatus.FailedDirCount > 0 then
    FEngine.SetVolumeState(vsDegradedPartial)
  else
    FEngine.SetVolumeState(vsReady);
  FLastSnapTick := GetTickCount64;
  FSnapDirty := (FEngine.DeltaOpsCount > 0);
  TraceLog(Format('v2 mmap gen=%u mounted & replayed [%d..%d] objects=%u delta_ops=%u state=%s',
    [LoadedGen, SavedAppliedUsn, LiveInfo.NextUsn, FEngine.ObjectCount,
     FEngine.DeltaOpsCount, FsVolumeStateToStr(FEngine.GetVolumeStatus.State)]));
  Result := True;
end;

function TVolumeWorkerThread.RunColdBuild(const VolId: TDbVolumeIdentity;
  out OutJournalId: UInt64; out OutAppliedUsn: Int64): Boolean;
type
  TDirWork = record
    DirId: TDbFileId128;
    DirPath: string;
  end;
var
  U0Info, U1Info: TDbUsnJournalInfo;
  WinErr: DWORD;
  ErrMsg, FailReason: string;
  StartFrn: UInt64;
  EnumRes: TDbEnumUsnResult;
  SkelDirs, SkelFiles: TList<TDbUsnRecord>;
  Queue: TList<TDirWork>;
  QHead: Integer;
  Cur: TDirWork;
  Entries: TArray<TDbNtfsDirEntry>;
  Child: TDbNtfsDirEntry;
  NextWork: TDirWork;
  I: Integer;
  NewUsn: Int64;
  ConflictMeta: TDbNtfsAuthoritativeMeta;
  VisitedArr: TArray<Byte>;
  EdgeSeenArr: TArray<Byte>;
  MultiLinkIds: TList<TDbFileId128>;
  ObjIdx: UInt32;
  HlTotal, HlDone, DirsFailed: Integer;
  T0, TStep: UInt64;

  procedure EnsureFlatMarkCap(Idx: UInt32);
  var
    NewCap: UInt32;
  begin
    if Idx < UInt32(Length(VisitedArr)) then Exit;
    NewCap := UInt32(Length(VisitedArr));
    if NewCap < 4096 then NewCap := 4096;
    while NewCap <= Idx do NewCap := NewCap + (NewCap shr 1) + 4096;
    SetLength(VisitedArr, NewCap);
    SetLength(EdgeSeenArr, NewCap);
  end;
begin
  Result := False;
  OutJournalId := 0;
  OutAppliedUsn := 0;
  T0 := GetTickCount64;

  // Step 1: capture starting watermark U0.
  if not FBackend.QueryUsnJournal(U0Info, WinErr, ErrMsg) then
  begin
    TraceLog(Format('Step1 QueryUsnJournal failed err=%u %s', [WinErr, ErrMsg]));
    Exit;
  end;
  TraceLog(Format('Step1 ok u0=%d jid=%u', [U0Info.NextUsn, U0Info.JournalId]));
  FEngine.SetRootFileId(VolId.RootFileId);
  FEngine.SetVolumeState(vsBuildingSkeleton);

  // Step 2: FSCTL_ENUM_USN_DATA skeleton (dirs first so edges link immediately).
  TStep := GetTickCount64;
  SkelDirs := TList<TDbUsnRecord>.Create;
  SkelFiles := TList<TDbUsnRecord>.Create;
  try
    StartFrn := 0;
    while not Stopped do
    begin
      EnumRes := FBackend.EnumUsnData(StartFrn, U0Info.NextUsn);
      if not EnumRes.Ok then
      begin
        TraceLog(Format('Step2 EnumUsnData failed err=%u %s', [EnumRes.Win32Error, EnumRes.ErrorMessage]));
        Break;
      end;
      for I := 0 to High(EnumRes.Records) do
      begin
        if EnumRes.Records[I].IsDirectory then
          SkelDirs.Add(EnumRes.Records[I])
        else
          SkelFiles.Add(EnumRes.Records[I]);
      end;
      if EnumRes.EndOfData or (EnumRes.NextStartFrn = StartFrn) then
        Break;
      StartFrn := EnumRes.NextStartFrn;
    end;
    if Stopped then
      Exit;
    FEngine.ReserveCapacity(UInt32(SkelDirs.Count + SkelFiles.Count + 1024),
      UInt32(SkelDirs.Count + SkelFiles.Count + 1024));
    for I := 0 to SkelDirs.Count - 1 do
    begin
      if ((I and $3FF) = 0) and Stopped then
        Exit;
      FEngine.UpsertObject(SkelDirs[I].FileId, TDbFileId128.Zero, '',
        SkelDirs[I].FileAttributes, 0, 0, 0, msProvisional, esProvisional, False, 0);
    end;
    for I := 0 to SkelDirs.Count - 1 do
    begin
      if ((I and $3FF) = 0) and Stopped then
        Exit;
      FEngine.UpsertObject(SkelDirs[I].FileId, SkelDirs[I].ParentFileId, SkelDirs[I].FileName,
        SkelDirs[I].FileAttributes, 0, 0, 0, msProvisional, esProvisional, False, 0);
    end;
    for I := 0 to SkelFiles.Count - 1 do
    begin
      if ((I and $3FF) = 0) and Stopped then
        Exit;
      FEngine.UpsertObject(SkelFiles[I].FileId, SkelFiles[I].ParentFileId, SkelFiles[I].FileName,
        SkelFiles[I].FileAttributes, 0, 0, 0, msProvisional, esProvisional, False, 0);
    end;
    TraceLog(Format('Step2 ok dirs=%d files=%d ms=%u',
      [SkelDirs.Count, SkelFiles.Count, GetTickCount64 - TStep]));
  finally
    SkelFiles.Free;
    SkelDirs.Free;
  end;
  if Stopped then
    Exit;

  // Step 3: background FileIdExtdDirectoryInfo hydration (never crosses reparse points).
  // Uses flat ObjIdx-indexed byte arrays (~2 MB/1M objects, OS-reclaimable) instead of
  // two full-volume TDictionary<TDbFileId128, *> maps.
  TStep := GetTickCount64;
  DirsFailed := 0;
  FEngine.SetVolumeState(vsHydratingMeta);
  SetLowIoPriorityForCurrentThread;
  Queue := TList<TDirWork>.Create;
  MultiLinkIds := TList<TDbFileId128>.Create;
  SetLength(VisitedArr, FEngine.ObjectCount + 1024);
  SetLength(EdgeSeenArr, FEngine.ObjectCount + 1024);
  try
    try
      Cur.DirId := VolId.RootFileId;
      Cur.DirPath := FDriveRoot;
      Queue.Add(Cur);
      ObjIdx := FEngine.LookupObjIdx(Cur.DirId);
      if ObjIdx <> DB_INVALID_IDX then
      begin
        EnsureFlatMarkCap(ObjIdx);
        VisitedArr[ObjIdx] := 1;
      end;
      QHead := 0;
      while (QHead < Queue.Count) and (not Stopped) do
      begin
        Cur := Queue[QHead];
        Inc(QHead);
        if (QHead mod 2000) = 0 then
          TraceLog(Format('Step3 progress qhead=%d qcount=%d failed=%d ms=%u last=%s',
            [QHead, Queue.Count, DirsFailed, GetTickCount64 - TStep, Cur.DirPath]));
        if not FBackend.EnumDirectoryExtd(Cur.DirPath, Entries, WinErr) then
        begin
          FEngine.MarkDirFailed(Cur.DirId);
          Inc(DirsFailed);
          Continue;
        end;
        FEngine.ReplaceDirAuthoritative(Cur.DirId, Entries);
        for I := 0 to High(Entries) do
        begin
          Child := Entries[I];
          ObjIdx := FEngine.LookupObjIdx(Child.FileId);
          if ObjIdx = DB_INVALID_IDX then
            Continue;
          EnsureFlatMarkCap(ObjIdx);
          if Child.IsDirectory then
          begin
            if (not Child.IsReparsePoint) and (VisitedArr[ObjIdx] = 0) then
            begin
              VisitedArr[ObjIdx] := 1;
              NextWork.DirId := Child.FileId;
              if Cur.DirPath[Length(Cur.DirPath)] = '\' then
                NextWork.DirPath := Cur.DirPath + Child.Name
              else
                NextWork.DirPath := Cur.DirPath + '\' + Child.Name;
              Queue.Add(NextWork);
            end;
          end
          else
          begin
            // Step 4 prep: track multi-hardlink objects with flat 1-byte counter (capped at 2).
            if EdgeSeenArr[ObjIdx] = 0 then
              EdgeSeenArr[ObjIdx] := 1
            else if EdgeSeenArr[ObjIdx] = 1 then
            begin
              EdgeSeenArr[ObjIdx] := 2;
              MultiLinkIds.Add(Child.FileId);
            end;
          end;
        end;
      end;
    finally
      // Exit THREAD_MODE_BACKGROUND_BEGIN ($00020000 = THREAD_MODE_BACKGROUND_END)
      // so Step 4/5 and live USN tail are never starved.
      SetThreadPriority(GetCurrentThread, $00020000);
    end;
    VisitedArr := nil;
    EdgeSeenArr := nil;
    Queue.Clear;
    Queue.TrimExcess;
    TraceLog(Format('Step3 done dirs=%d failed=%d multi_links=%d ms=%u',
      [QHead, DirsFailed, MultiLinkIds.Count, GetTickCount64 - TStep]));
    if Stopped then
      Exit;

    // Step 4: reconcile multi-hardlink objects via OpenFileById.
    TStep := GetTickCount64;
    HlTotal := MultiLinkIds.Count;
    TraceLog(Format('Step4 start hl_multi=%d', [HlTotal]));
    HlDone := 0;
    for I := 0 to MultiLinkIds.Count - 1 do
    begin
      if Stopped then
        Break;
      Inc(HlDone);
      if (HlDone mod 5000) = 0 then
        TraceLog(Format('Step4 progress %d/%d ms=%u', [HlDone, HlTotal, GetTickCount64 - TStep]));
      if FBackend.QueryAuthoritativeMetaById(MultiLinkIds[I], ConflictMeta, WinErr) then
        FEngine.UpsertObject(MultiLinkIds[I], TDbFileId128.Zero, '', ConflictMeta.FileAttributes,
          ConflictMeta.EndOfFile, ConflictMeta.AllocationSize,
          ConflictMeta.LastWriteTimeUtc, msHydrated, esAuthoritative, False, 0);
    end;
    TraceLog(Format('Step4 done hl_done=%d ms=%u', [HlDone, GetTickCount64 - TStep]));
  finally
    VisitedArr := nil;
    EdgeSeenArr := nil;
    MultiLinkIds.Free;
    Queue.Free;
  end;
  if Stopped then
    Exit;

  // Step 5: close replay window [U0, U1) under strict USN continuity invariant.
  TStep := GetTickCount64;
  FEngine.SetVolumeState(vsReplayingUsn);
  if not FBackend.QueryUsnJournal(U1Info, WinErr, ErrMsg) then
  begin
    TraceLog(Format('Step5 QueryUsnJournal failed err=%u %s', [WinErr, ErrMsg]));
    Exit;
  end;
  if not CheckUsnContinuity(U1Info, U0Info.JournalId, U0Info.NextUsn, FailReason) then
  begin
    TraceLog('Step5 continuity failed: ' + FailReason);
    Exit;
  end;
  if not ReplayUsnRange(U1Info.JournalId, U0Info.NextUsn, U1Info.NextUsn, NewUsn) then
  begin
    TraceLog('Step5 ReplayUsnRange failed');
    Exit;
  end;
  OutJournalId := U1Info.JournalId;
  OutAppliedUsn := U1Info.NextUsn;
  FLastJournalId := OutJournalId;
  FLastAppliedUsn := OutAppliedUsn;
  FEngine.PublishAppliedWatermark(OutJournalId, OutAppliedUsn);
  if FEngine.GetVolumeStatus.FailedDirCount > 0 then
    FEngine.SetVolumeState(vsDegradedPartial)
  else
    FEngine.SetVolumeState(vsReady);
  FEngine.TrimPinyinExcess;
  FSnapDirty := True;
  SaveSnapshotIfNeeded(True);
  TraceLog(Format('Step5 done state=%s u1=%d step_ms=%u total_ms=%u',
    [FsVolumeStateToStr(FEngine.GetVolumeStatus.State), OutAppliedUsn,
     GetTickCount64 - TStep, GetTickCount64 - T0]));
  Result := True;
end;

procedure TVolumeWorkerThread.Execute;
var
  VolId: TDbVolumeIdentity;
  LiveInfo: TDbUsnJournalInfo;
  WinErr: DWORD;
  ErrMsg, FailReason: string;
  UsnRes: TDbUsnParseResult;
  I: Integer;
begin
  try
    while not Stopped do
    begin
      if not QueryVolumeRootIdentity(FDriveRoot, VolId, WinErr) then
      begin
        TraceLog(Format('QueryVolumeRootIdentity failed err=%u', [WinErr]));
        FEngine.SetVolumeState(vsUnavailable);
        if SleepOrStop(DB_COLD_RETRY_DELAY_MS) then
          Exit;
        Continue;
      end;
      if not FBackend.QueryUsnJournal(LiveInfo, WinErr, ErrMsg) then
      begin
        TraceLog(Format('QueryUsnJournal failed err=%u %s', [WinErr, ErrMsg]));
        FEngine.SetVolumeState(vsUnavailable);
        if SleepOrStop(DB_COLD_RETRY_DELAY_MS) then
          Exit;
        Continue;
      end;

      // Try fast atomic snapshot recovery first, else run full two-phase cold build.
      if not TryLoadAndReplaySnapshot(LiveInfo, VolId) then
      begin
        if not RunColdBuild(VolId, FLastJournalId, FLastAppliedUsn) then
        begin
          if Stopped then
            Exit;
          SleepOrStop(DB_COLD_RETRY_DELAY_MS);
          Continue;
        end;
      end;

      // Live FSCTL_READ_USN_JOURNAL tail loop.
      while not Stopped do
      begin
        UsnRes := FBackend.ReadUsnJournal(FLastJournalId, FLastAppliedUsn,
          DB_USN_WATCH_MASK, DB_USN_READ_TIMEOUT_MS);
        if not UsnRes.Ok then
        begin
          if (UsnRes.Win32Error = DB_ERROR_JOURNAL_ENTRY_DELETED) or
             (UsnRes.Win32Error = DB_ERROR_JOURNAL_NOT_ACTIVE) then
          begin
            TraceLog(Format('USN journal invalidated err=%u, restarting cold build', [UsnRes.Win32Error]));
            Break;
          end;
          if FBackend.QueryUsnJournal(LiveInfo, WinErr, ErrMsg) and
             (not CheckUsnContinuity(LiveInfo, FLastJournalId, FLastAppliedUsn, FailReason)) then
          begin
            TraceLog('USN continuity lost: ' + FailReason);
            Break;
          end;
          if SleepOrStop(250) then
            Break;
          Continue;
        end;
        for I := 0 to High(UsnRes.Records) do
        begin
          ApplyUsnRecord(UsnRes.Records[I], True);
          FSnapDirty := True;
        end;
        if UsnRes.NextStartUsn > FLastAppliedUsn then
        begin
          FLastAppliedUsn := UsnRes.NextStartUsn;
          FEngine.PublishAppliedWatermark(FLastJournalId, FLastAppliedUsn);
          FSnapDirty := True;
        end;
        FlushDueDirtyMeta;
        SaveSnapshotIfNeeded(False);
      end;
    end;
    SaveSnapshotIfNeeded(True);
  except
    on E: Exception do
    begin
      TraceLog('UNHANDLED EXCEPTION: ' + E.ClassName + ': ' + E.Message);
      FEngine.SetVolumeState(vsUnavailable);
    end;
  end;
end;

{ TDbVolumeHostManager }

constructor TDbVolumeHostManager.Create(const ADataDir: string;
  AStopEvent: THandle; AServer: TDbIndexRpcServer; const AVolumesCsv: string);
var
  Roots: TArray<string>;
  I: Integer;
  VolId: TDbVolumeIdentity;
  Err: DWORD;
  Eng: TDbVolumeIndexEngine;
  Thr: TVolumeWorkerThread;
begin
  inherited Create;
  FDataDir := ADataDir;
  FStopEvent := AStopEvent;
  FServer := AServer;
  FEngines := TObjectList<TDbVolumeIndexEngine>.Create(True);
  FThreads := TList<TThread>.Create;
  if FDataDir <> '' then
    ForceDirectories(FDataDir);

  Roots := DiscoverFixedNtfsVolumes(AVolumesCsv);
  for I := 0 to High(Roots) do
  begin
    if not QueryVolumeRootIdentity(Roots[I], VolId, Err) then
      Continue;
    Eng := TDbVolumeIndexEngine.Create(VolId.VolumeGuid, VolId.DriveRoot,
      VolId.VolumeSerial64);
    Eng.SetRootFileId(VolId.RootFileId);
    Eng.SetVolumeState(vsBuildingSkeleton);
    FEngines.Add(Eng);
    if FServer <> nil then
      FServer.AddVolume(Eng);
    Thr := TVolumeWorkerThread.Create(VolId.DriveRoot, FDataDir, FStopEvent, Eng);
    FThreads.Add(Thr);
  end;
end;

destructor TDbVolumeHostManager.Destroy;
begin
  StopAndJoin;
  FThreads.Free;
  FEngines.Free;
  inherited Destroy;
end;

function TDbVolumeHostManager.DiscoverFixedNtfsVolumes(
  const FilterCsv: string): TArray<string>;
var
  Parts: TArray<string>;
  Mask: DWORD;
  I: Integer;
  Root: string;
  List: TList<string>;
begin
  List := TList<string>.Create;
  try
    if Trim(FilterCsv) <> '' then
    begin
      Parts := FilterCsv.Split([',', ';']);
      for I := 0 to High(Parts) do
      begin
        Root := Trim(Parts[I]);
        if Root = '' then
          Continue;
        if (Length(Root) = 1) and CharInSet(Root[1], ['A'..'Z', 'a'..'z']) then
          Root := UpperCase(Root) + ':\'
        else if (Length(Root) = 2) and (Root[2] = ':') then
          Root := UpperCase(Root) + '\'
        else
          Root := IncludeTrailingPathDelimiter(Root);
        if IsNtfsFixedDrive(Root) and (not List.Contains(Root)) then
          List.Add(Root);
      end;
    end
    else
    begin
      Mask := GetLogicalDrives;
      for I := 0 to 25 do
      begin
        if (Mask and (DWORD(1) shl I)) <> 0 then
        begin
          Root := Char(Ord('A') + I) + ':\';
          if IsNtfsFixedDrive(Root) then
            List.Add(Root);
        end;
      end;
    end;
    Result := List.ToArray;
  finally
    List.Free;
  end;
end;

procedure TDbVolumeHostManager.StartAll;
var
  T: TThread;
begin
  for T in FThreads do
    T.Start;
end;

procedure TDbVolumeHostManager.StopAndJoin;
var
  T: TThread;
begin
  for T in FThreads do
    T.Terminate;
  for T in FThreads do
  begin
    T.WaitFor;
    T.Free;
  end;
  FThreads.Clear;
end;

function TDbVolumeHostManager.VolumeCount: Integer;
begin
  Result := FEngines.Count;
end;

initialization
  GTraceLogLock := TCriticalSection.Create;

finalization
  FreeAndNil(GTraceLogLock);

end.
