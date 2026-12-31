unit IndexSvc.Engine;

{ ============================================================================
  IndexSvc.Engine - Compact SoA Object+Edge FS Index Engine & Visibility Gate

  Contract (WO-DEEPBASE-L1-WP8 V3.1 Sec 3.1 - 3.5):
    - Compact SoA storage + open-addressing FileId map + UTF-8 arena string
      pool + CJK-only TDbPinyinNamePool targeting <= 100 MB RSS / 1M objects.
    - Sparse V3 Hi-64 map preserves full 128-bit FILE_ID_128 without bloating
      common 64-bit V2 entries. Sparse TDictionary preserves lone UTF-16
      surrogates losslessly (zero U+FFFD collisions).
    - SRWLOCK protects all Object+Edge + ChangeRing transitions atomically.
      NO disk I/O or token impersonation ever runs inside SRWLOCK.
    - Fresh ChangeLogEpochGuid per process start (never persisted in snapshot).
    - scan_tree uses FileId128 work stack + DirVersion check + ring watermark.
    - search has NO global total_count; lazy Top-K ACL check stops at Limit+1
      or AuthDeadlineMs/MaxAuthChecks budget. Supports vsSkeletonReady preview.
    - changes uses half-open (cursor.Seq, EndSeq] and emits minimal verifiable
      parent reconcile_scopes[] without leaking hidden deleted paths.
    - stats distinguishes PathLogicalBytes, UniqueAllocatedBytes, and
      VisibleExternalHardlinkCount/Bytes (no v1 reclaimable_bytes).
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
  DeepBase.Text.Pinyin,
  IndexSvc.Visibility,
  IndexSvc.MmapStore,
  IndexSvc.DeltaOverlay;

const
  DB_OBJ_FLAG_DIR = $01;
  DB_OBJ_FLAG_REPARSE = $02;
  DB_OBJ_FLAG_CLOUD = $04;
  DB_OBJ_FLAG_DELETED = $08;
  DB_OBJ_META_SHIFT = 4;
  DB_OBJ_META_MASK = $30;

  DB_EDGE_DELETED = $80;
  DB_EDGE_STATE_MASK = $0F;

  DB_DEFAULT_CHANGE_RING_CAP = 4096;
  DB_INVALID_IDX = UInt32($FFFFFFFF);
  DB_LARGE_DIR_THRESHOLD = 4096;

type
  // Re-exported from IndexSvc.Visibility & IndexSvc.MmapStore for source compatibility.
  TDbVisibilityCheckResult = IndexSvc.Visibility.TDbVisibilityCheckResult;
  TDbCallerVisContext = IndexSvc.Visibility.TDbCallerVisContext;
  IDbVisibilityChecker = IndexSvc.Visibility.IDbVisibilityChecker;
  TWin32ReparseSafeVisibilityChecker = IndexSvc.Visibility.TWin32ReparseSafeVisibilityChecker;
  TDbDirMetaRow = IndexSvc.MmapStore.TDbDirMetaRow;

  TDbChangeRingEntry = record
    Seq: UInt64;
    Kind: TDbFsChangeKind;
    FileId: TDbFileId128;
    OldParentFileId: TDbFileId128;
    NewParentFileId: TDbFileId128;
    OldPath: string;
    NewPath: string;
    UtcTime: UInt64;
    Ambiguous: Boolean;
  end;

  TDbSnapshotRawData = record
    VolumeGuid: string;
    DriveRoot: string;
    VolumeSerial: UInt64;
    AppliedJournalId: UInt64;
    AppliedUsn: Int64;
    RootFileId: TDbFileId128;
    ObjCount: UInt32;
    ObjFileIdLo: TArray<UInt64>;
    ObjEndOfFile: TArray<UInt64>;
    ObjAllocSize: TArray<UInt64>;
    ObjLastWriteUtc: TArray<UInt64>;
    ObjAttrs: TArray<DWORD>;
    ObjFlags: TArray<Byte>;
    ObjFirstEdge: TArray<UInt32>;
    ObjDirMetaIdx: TArray<UInt32>;
    V3HiObjIdx: TArray<UInt32>;
    V3HiVals: TArray<UInt64>;
    DirMetaCount: UInt32;
    DirMetas: TArray<TDbDirMetaRow>;
    EdgeCount: UInt32;
    EdgeParentObj: TArray<UInt32>;
    EdgeChildObj: TArray<UInt32>;
    EdgeNameId: TArray<UInt32>;
    EdgeNextSibling: TArray<UInt32>;
    EdgeNextObjEdge: TArray<UInt32>;
    EdgeState: TArray<Byte>;
    NameCount: UInt32;
    NameOffsets: TArray<UInt32>;
    NameArena: TBytes;
    SurrogateNameIds: TArray<UInt32>;
    SurrogateTexts: TArray<string>;
    FailedDirs: TArray<TDbFileId128>;
  end;

  TDbVolumeIndexEngine = class
  protected
    FSrwLock: THandle; // 8-byte aligned RTL_SRWLOCK storage on Win64
    FVolumeGuid: string;
    FDriveRoot: string;
    FVolumeSerial: UInt64;
    FVolumeState: TDbFsVolumeState;
    FGeneration: UInt64;
    FAppliedJournalId: UInt64;
    FAppliedUsn: Int64;
    FEpochGuid: string;
    FHasDirtyMeta: Boolean;
    FRootFileId: TDbFileId128;

    // Compact SoA object columns (~45 bytes/object for V2).
    FObjCount: UInt32;
    FObjFileIdLo: TArray<UInt64>;
    FObjEndOfFile: TArray<UInt64>;
    FObjAllocSize: TArray<UInt64>;
    FObjLastWriteUtc: TArray<UInt64>;
    FObjAttrs: TArray<DWORD>;
    FObjFlags: TArray<Byte>;
    FObjFirstEdge: TArray<UInt32>;
    FObjDirMetaIdx: TArray<UInt32>; // 1-based into FDirMetas, 0 = not dir
    FV3HiMap: TDictionary<UInt32, UInt64>; // Sparse Hi64 for V3 128-bit IDs

    // Open-addressing hash table: slot stores ObjIdx + 1 (0 = empty).
    FIdSlots: TArray<UInt32>;
    FIdSlotCount: UInt32;

    // Sparse directory metadata (~12 bytes/dir only).
    FDirMetaCount: UInt32;
    FDirMetas: TArray<TDbDirMetaRow>;

    // Compact SoA edge columns (~21 bytes/edge).
    FEdgeCount: UInt32;
    FEdgeParentObj: TArray<UInt32>;
    FEdgeChildObj: TArray<UInt32>;
    FEdgeNameId: TArray<UInt32>;
    FEdgeNextSibling: TArray<UInt32>;
    FEdgeNextObjEdge: TArray<UInt32>;
    FEdgeState: TArray<Byte>;

    // UTF-8 arena unique name pool + sparse lone-surrogate map.
    FNameCount: UInt32;
    FNameOffsets: TArray<UInt32>; // length FNameCount + 1 sentinel
    FNameArena: TBytes;
    FNameArenaLen: UInt32;
    FNameSlots: TArray<UInt32>; // open-addressing hash, stores NameId + 1
    FNameSlotMask: UInt32;
    FSurrogateNames: TDictionary<UInt32, string>;
    FPinyinPool: TDbPinyinNamePool;

    FFailedDirs: TDictionary<TDbFileId128, Byte>;

    // Bounded ring change log (cleared/fresh epoch on restart).
    FChangeRing: TArray<TDbChangeRingEntry>;
    FHeadSeq: UInt64;
    FRingCap: UInt64;

    // Short-TTL caller dir visibility cache (pre-filter only, not proof!).
    FVisCacheLock: THandle;
    FVisCache: TDictionary<string, UInt64>; // key -> expire tick

    // v2 read-only mmap view + two-layer USN delta overlay (zero heap bloat).
    FMappedMode: Boolean;
    FBaseView: IDbMmapSnapshotView;
    FFrozenDelta: TDbIndexDeltaOverlay;
    FDelta: TDbIndexDeltaOverlay;
    FCompactionLock: TCriticalSection;
    FRetiredFiles: TList<string>;
    FActiveGeneration: UInt64;

    procedure LockShared;
    procedure UnlockShared;
    procedure LockExclusive;
    procedure UnlockExclusive;

    procedure EnsureObjCap(Need: UInt32);
    procedure EnsureDirMetaCap(Need: UInt32);
    procedure EnsureEdgeCap(Need: UInt32);
    procedure GrowIdSlots;
    procedure GrowNameSlots;
    procedure ReleaseBuildHeapArraysLocked;

    function HashFileId(const Id: TDbFileId128): UInt64; inline;
    function HashBytes(P: PByte; Len: Integer): UInt64; inline;
    function TotalObjCountLocked: UInt32; inline;
    function TotalDirMetaCountLocked: UInt32; inline;
    function TotalEdgeCountLocked: UInt32; inline;
    function TotalNameCountLocked: UInt32; inline;
    function FailedDirCountLocked: UInt64;
    function IsDirFailedLocked(const DirId: TDbFileId128): Boolean;

    function FindObjIdxLocked(const Id: TDbFileId128): UInt32;
    procedure InsertIdSlotLocked(const Id: TDbFileId128; ObjIdx: UInt32);
    function GetObjFileIdLocked(ObjIdx: UInt32): TDbFileId128;
    function GetObjAttrsLocked(ObjIdx: UInt32): DWORD;
    function GetObjFlagsLocked(ObjIdx: UInt32): Byte;
    function GetObjFirstEdgeLocked(ObjIdx: UInt32): UInt32;
    function GetObjDirMetaIdxLocked(ObjIdx: UInt32): UInt32;
    function GetObjEndOfFileLocked(ObjIdx: UInt32): UInt64;
    function GetObjAllocSizeLocked(ObjIdx: UInt32): UInt64;
    function GetObjLastWriteUtcLocked(ObjIdx: UInt32): UInt64;
    function GetDirMetaLocked(DirMetaIdx: UInt32): TDbDirMetaRow;
    procedure SetDirMetaLocked(DirMetaIdx: UInt32; const Row: TDbDirMetaRow);
    function GetEdgeParentLocked(EdgeIdx: UInt32): UInt32;
    function GetEdgeChildLocked(EdgeIdx: UInt32): UInt32;
    function GetEdgeNameIdLocked(EdgeIdx: UInt32): UInt32;
    function GetEdgeNextSiblingLocked(EdgeIdx: UInt32): UInt32;
    function GetEdgeNextObjEdgeLocked(EdgeIdx: UInt32): UInt32;
    function GetEdgeStateLocked(EdgeIdx: UInt32): Byte;
    procedure SetEdgeStateLocked(EdgeIdx: UInt32; State: Byte);

    function AddObjectLocked(const FileId: TDbFileId128; Attrs: DWORD; Flags: Byte;
      EndOfFile, AllocSize, LastWriteUtc: UInt64; HasMeta: Boolean): UInt32;
    procedure UpdateObjectMetaLocked(ObjIdx: UInt32; Attrs: DWORD; Flags: Byte;
      EndOfFile, AllocSize, LastWriteUtc: UInt64; HasMeta: Boolean);
    procedure SetObjFirstEdgeLocked(ObjIdx, EdgeIdx: UInt32);
    procedure SetObjDirMetaIdxLocked(ObjIdx, DirMetaIdx: UInt32);

    function GetOrAddNameLocked(const RawName: string; AddToPinyin: Boolean): UInt32;
    function GetNameLocked(NameId: UInt32): string;
    function FindEdgeLocked(ParentObj, ChildObj, NameId: UInt32): UInt32;
    function AddEdgeLocked(ParentObj, ChildObj, NameId: UInt32; State: TDbFsEdgeState): UInt32;
    function RemoveEdgeLocked(ParentObj, ChildObj, NameId: UInt32): Boolean;
    function EnsureDirMetaLocked(ObjIdx: UInt32): UInt32;
    function BuildChainFromObjLocked(ObjIdx: UInt32;
      out ChainIds: TArray<TDbFileId128>; out ChainNames: TArray<string>;
      out FullPath: string): Boolean;
    function ResolvePathLocked(const Path: string): UInt32;
    function IsAncestorLocked(AncestorObj, ObjIdx: UInt32): Boolean;
    function RingMinSeqLocked: UInt64;
    procedure AppendChangeLocked(Kind: TDbFsChangeKind; const FileId, OldParent, NewParent: TDbFileId128;
      const OldPath, NewPath: string; UtcTime: UInt64; Ambiguous: Boolean);
    function GetObjMetaStateLocked(ObjIdx: UInt32): TDbFsMetaState;
    function CheckDirVisWithRetry(const Checker: IDbVisibilityChecker;
      const Caller: TDbCallerVisContext; const ChainIds: TArray<TDbFileId128>;
      const ChainNames: TArray<string>; RequireListOnLast: Boolean;
      out UsedRetryExhaust: Boolean): TDbVisibilityCheckResult;
    function GetObjectCount: UInt32;
    function GetEdgeCount: UInt32;
    function GetNameCount: UInt32;
  public
    constructor Create(const AVolumeGuid, ADriveRoot: string;
      AVolumeSerial: UInt64; AChangeRingCap: Integer = DB_DEFAULT_CHANGE_RING_CAP);
    destructor Destroy; override;

    procedure ReserveCapacity(ObjCap, EdgeCap: UInt32);
    procedure SetVolumeState(State: TDbFsVolumeState);
    procedure SetRootFileId(const Id: TDbFileId128);
    procedure SetHasDirtyMeta(Value: Boolean);
    procedure MarkDirFailed(const DirId: TDbFileId128);
    procedure ClearDirFailed(const DirId: TDbFileId128);
    procedure PublishAppliedWatermark(JournalId: UInt64; AppliedUsn: Int64);
    function LookupObjIdx(const Id: TDbFileId128): UInt32;

    // Mutators (acquire exclusive SRWLOCK atomically with ChangeRing).
    procedure UpsertObject(const FileId, ParentFileId: TDbFileId128;
      const Name: string; Attrs: DWORD; EndOfFile, AllocSize, LastWriteUtc: UInt64;
      MetaState: TDbFsMetaState; EdgeState: TDbFsEdgeState;
      EmitChange: Boolean = False; ChangeUtc: UInt64 = 0);
    procedure RemoveEdge(const FileId, ParentFileId: TDbFileId128;
      const Name: string; UtcTime: UInt64 = 0);
    procedure RenameOrMove(const FileId, OldParentId, NewParentId: TDbFileId128;
      const OldName, NewName: string; UtcTime: UInt64 = 0);
    procedure RecordSecurityChange(const FileId: TDbFileId128; UtcTime: UInt64 = 0);
    procedure ReplaceDirAuthoritative(const DirId: TDbFileId128;
      const Entries: TArray<TDbNtfsDirEntry>);
    procedure RecordSyntheticOverflow;

    // Read-only RPC execution (NO locks held during visibility checks or callbacks).
    function GetVolumeStatus: TDbFsVolumeStatus;
    function Search(const Req: TDbFsSearchRequest;
      const Caller: TDbCallerVisContext;
      const Checker: IDbVisibilityChecker): TDbFsSearchResult;
    function ScanTree(const Req: TDbFsScanTreeRequest;
      const Caller: TDbCallerVisContext;
      const Checker: IDbVisibilityChecker;
      const OnBatch: TDbFsScanTreeBatchCallback): TDbFsScanTreeResult;
    function Changes(const Req: TDbFsChangesRequest;
      const Caller: TDbCallerVisContext;
      const Checker: IDbVisibilityChecker): TDbFsChangesResult;
    function Stats(const Req: TDbFsStatsRequest;
      const Caller: TDbCallerVisContext;
      const Checker: IDbVisibilityChecker): TDbFsStatsResult;

    // Snapshot import/export & v2 mmap lifecycle (never persists ChangeLogEpochGuid).
    function ExportSnapshot: TDbSnapshotRawData;
    procedure ImportSnapshot(const Data: TDbSnapshotRawData);
    procedure ImportSnapshotConsume(var Data: TDbSnapshotRawData);
    procedure TrimPinyinExcess;
    function MountMmapSnapshot(const View: IDbMmapSnapshotView; Generation: UInt64): Boolean;
    function CommitToMmapSnapshot(const DataDir: string; out ErrorMessage: string): Boolean;
    function IsMappedMode: Boolean;
    function ActiveGeneration: UInt64;
    function DeltaOpsCount: UInt64;
    function DeltaEstimatedBytes: UInt64;
    procedure RetryRetiredFileDeletes;

    // Build minimal verifiable parent reconcile scopes for a change event.
    function ComputeReconcileScope(const RootId, OldParentId, NewParentId: TDbFileId128;
      out NeedsFullResync: Boolean): TArray<string>;

    property EpochGuid: string read FEpochGuid;
    property VolumeGuid: string read FVolumeGuid;
    property DriveRoot: string read FDriveRoot;
    property VolumeSerial: UInt64 read FVolumeSerial;
    property VolumeState: TDbFsVolumeState read FVolumeState;
    property ObjectCount: UInt32 read GetObjectCount;
    property EdgeCount: UInt32 read GetEdgeCount;
    property NameCount: UInt32 read GetNameCount;
    property HeadSeq: UInt64 read FHeadSeq;
  end;

function EngineJoinWinPath(const ParentPath, Name: string): string;
function EngineNewGuidCompact: string;

implementation

uses
  System.Math,
  IndexSvc.Queries,
  IndexSvc.Snapshot;

procedure InitializeSRWLock(var SRWLock: THandle); stdcall;
  external 'kernel32.dll' name 'InitializeSRWLock';
procedure AcquireSRWLockExclusive(var SRWLock: THandle); stdcall;
  external 'kernel32.dll' name 'AcquireSRWLockExclusive';
procedure ReleaseSRWLockExclusive(var SRWLock: THandle); stdcall;
  external 'kernel32.dll' name 'ReleaseSRWLockExclusive';
procedure AcquireSRWLockShared(var SRWLock: THandle); stdcall;
  external 'kernel32.dll' name 'AcquireSRWLockShared';
procedure ReleaseSRWLockShared(var SRWLock: THandle); stdcall;
  external 'kernel32.dll' name 'ReleaseSRWLockShared';

{ Helper: UTF-16 <-> strict UTF-8 detection }

function EncodeUtf8Arena(const S: string; out IsSurrogate: Boolean): TBytes;
begin
  if HasLoneUtf16Surrogate(S) then
  begin
    IsSurrogate := True;
    Result := nil;
  end
  else
  begin
    IsSurrogate := False;
    Result := TEncoding.UTF8.GetBytes(S);
  end;
end;

function EngineJoinWinPath(const ParentPath, Name: string): string;
begin
  if ParentPath = '' then
    Result := Name
  else if ParentPath[Length(ParentPath)] = '\' then
    Result := ParentPath + Name
  else
    Result := ParentPath + '\' + Name;
end;

function SplitPathParts(const RootPrefix, FullPath: string): TArray<string>;
var
  Rel: string;
begin
  Rel := StringReplace(Trim(FullPath), '/', '\', [rfReplaceAll]);
  if (RootPrefix <> '') and (Length(Rel) >= Length(RootPrefix)) and
     SameText(Copy(Rel, 1, Length(RootPrefix)), RootPrefix) then
    Delete(Rel, 1, Length(RootPrefix));
  while (Rel <> '') and (Rel[1] = '\') do
    Delete(Rel, 1, 1);
  while (Rel <> '') and (Rel[Length(Rel)] = '\') do
    Delete(Rel, Length(Rel), 1);
  if Rel = '' then
    Result := nil
  else
    Result := Rel.Split(['\']);
end;

function EngineNewGuidCompact: string;
begin
  Result := LowerCase(TGUID.NewGuid.ToString.Replace('{', '').Replace('}', ''));
end;

{ TDbVolumeIndexEngine }

constructor TDbVolumeIndexEngine.Create(const AVolumeGuid, ADriveRoot: string;
  AVolumeSerial: UInt64; AChangeRingCap: Integer);
begin
  inherited Create;
  InitializeSRWLock(FSrwLock);
  InitializeSRWLock(FVisCacheLock);
  FVolumeGuid := AVolumeGuid;
  FDriveRoot := IncludeTrailingPathDelimiter(ADriveRoot);
  FVolumeSerial := AVolumeSerial;
  FVolumeState := vsUnavailable;
  FGeneration := 1;
  // Fresh epoch on every process/engine start (never persisted in snapshots).
  FEpochGuid := EngineNewGuidCompact;
  if AChangeRingCap < 16 then
    AChangeRingCap := 16;
  FRingCap := UInt64(AChangeRingCap);
  SetLength(FChangeRing, Integer(FRingCap));
  FHeadSeq := 0;

  FV3HiMap := TDictionary<UInt32, UInt64>.Create;
  FSurrogateNames := TDictionary<UInt32, string>.Create;
  FPinyinPool := TDbPinyinNamePool.Create;
  FFailedDirs := TDictionary<TDbFileId128, Byte>.Create;
  FVisCache := TDictionary<string, UInt64>.Create;
  FCompactionLock := TCriticalSection.Create;
  FRetiredFiles := TList<string>.Create;
  FMappedMode := False;
  FBaseView := nil;
  FFrozenDelta := nil;
  FDelta := nil;
  FActiveGeneration := 0;

  SetLength(FIdSlots, 1024);
  FIdSlotCount := 0;
  SetLength(FNameOffsets, 1);
  FNameOffsets[0] := 0;
  SetLength(FNameArena, 4096);
  SetLength(FNameSlots, 1024);
  FNameSlotMask := 1023;
end;

destructor TDbVolumeIndexEngine.Destroy;
begin
  FDelta.Free;
  FFrozenDelta.Free;
  FBaseView := nil;
  RetryRetiredFileDeletes;
  FRetiredFiles.Free;
  FCompactionLock.Free;
  FVisCache.Free;
  FFailedDirs.Free;
  FPinyinPool.Free;
  FSurrogateNames.Free;
  FV3HiMap.Free;
  inherited Destroy;
end;

procedure TDbVolumeIndexEngine.ReleaseBuildHeapArraysLocked;
begin
  FObjCount := 0;
  FObjFileIdLo := nil;
  FObjEndOfFile := nil;
  FObjAllocSize := nil;
  FObjLastWriteUtc := nil;
  FObjAttrs := nil;
  FObjFlags := nil;
  FObjFirstEdge := nil;
  FObjDirMetaIdx := nil;
  FreeAndNil(FV3HiMap);
  FV3HiMap := TDictionary<UInt32, UInt64>.Create;
  FIdSlots := nil;
  FIdSlotCount := 0;
  FDirMetaCount := 0;
  FDirMetas := nil;
  FEdgeCount := 0;
  FEdgeParentObj := nil;
  FEdgeChildObj := nil;
  FEdgeNameId := nil;
  FEdgeNextSibling := nil;
  FEdgeNextObjEdge := nil;
  FEdgeState := nil;
  FNameCount := 0;
  FNameOffsets := nil;
  FNameArena := nil;
  FNameArenaLen := 0;
  FNameSlots := nil;
  FNameSlotMask := 0;
  FreeAndNil(FSurrogateNames);
  FSurrogateNames := TDictionary<UInt32, string>.Create;
  FreeAndNil(FPinyinPool);
  FPinyinPool := TDbPinyinNamePool.Create;
  FreeAndNil(FFailedDirs);
  FFailedDirs := TDictionary<TDbFileId128, Byte>.Create;
end;

procedure TDbVolumeIndexEngine.LockShared;
begin
  AcquireSRWLockShared(FSrwLock);
end;

procedure TDbVolumeIndexEngine.UnlockShared;
begin
  ReleaseSRWLockShared(FSrwLock);
end;

procedure TDbVolumeIndexEngine.LockExclusive;
begin
  AcquireSRWLockExclusive(FSrwLock);
end;

procedure TDbVolumeIndexEngine.UnlockExclusive;
begin
  ReleaseSRWLockExclusive(FSrwLock);
end;

procedure TDbVolumeIndexEngine.ReserveCapacity(ObjCap, EdgeCap: UInt32);
var
  SlotLen: Integer;
begin
  LockExclusive;
  try
    if ObjCap > UInt32(Length(FObjFileIdLo)) then
    begin
      SetLength(FObjFileIdLo, ObjCap);
      SetLength(FObjEndOfFile, ObjCap);
      SetLength(FObjAllocSize, ObjCap);
      SetLength(FObjLastWriteUtc, ObjCap);
      SetLength(FObjAttrs, ObjCap);
      SetLength(FObjFlags, ObjCap);
      SetLength(FObjFirstEdge, ObjCap);
      SetLength(FObjDirMetaIdx, ObjCap);
    end;
    if EdgeCap > UInt32(Length(FEdgeParentObj)) then
    begin
      SetLength(FEdgeParentObj, EdgeCap);
      SetLength(FEdgeChildObj, EdgeCap);
      SetLength(FEdgeNameId, EdgeCap);
      SetLength(FEdgeNextSibling, EdgeCap);
      SetLength(FEdgeNextObjEdge, EdgeCap);
      SetLength(FEdgeState, EdgeCap);
    end;
    if (ObjCap > 0) and (UInt64(Length(FIdSlots)) < UInt64(ObjCap) * 4 div 3) then
    begin
      SlotLen := 1024;
      while UInt64(SlotLen) < UInt64(ObjCap) * 4 div 3 do
        SlotLen := SlotLen shl 1;
      if FObjCount = 0 then
        SetLength(FIdSlots, SlotLen);
    end;
  finally
    UnlockExclusive;
  end;
end;

function GrowBoundedCap(Cur, Need, MinCap, MaxStep: UInt32): UInt32;
var
  Step: UInt32;
begin
  if Cur < MinCap then
    Result := MinCap
  else
  begin
    Step := Cur shr 1;
    if Step > MaxStep then
      Step := MaxStep;
    if Step < MinCap then
      Step := MinCap;
    Result := Cur + Step;
  end;
  if Result < Need then
    Result := Need;
end;

procedure TDbVolumeIndexEngine.EnsureObjCap(Need: UInt32);
var
  Cur, NewCap: UInt32;
begin
  Cur := UInt32(Length(FObjFileIdLo));
  if Need <= Cur then
    Exit;
  NewCap := GrowBoundedCap(Cur, Need, 1024, 262144);
  SetLength(FObjFileIdLo, NewCap);
  SetLength(FObjEndOfFile, NewCap);
  SetLength(FObjAllocSize, NewCap);
  SetLength(FObjLastWriteUtc, NewCap);
  SetLength(FObjAttrs, NewCap);
  SetLength(FObjFlags, NewCap);
  SetLength(FObjFirstEdge, NewCap);
  SetLength(FObjDirMetaIdx, NewCap);
end;

procedure TDbVolumeIndexEngine.EnsureDirMetaCap(Need: UInt32);
var
  Cur, NewCap: UInt32;
begin
  Cur := UInt32(Length(FDirMetas));
  if Need <= Cur then
    Exit;
  NewCap := GrowBoundedCap(Cur, Need, 256, 32768);
  SetLength(FDirMetas, NewCap);
end;

procedure TDbVolumeIndexEngine.EnsureEdgeCap(Need: UInt32);
var
  Cur, NewCap: UInt32;
begin
  Cur := UInt32(Length(FEdgeParentObj));
  if Need <= Cur then
    Exit;
  NewCap := GrowBoundedCap(Cur, Need, 1024, 262144);
  SetLength(FEdgeParentObj, NewCap);
  SetLength(FEdgeChildObj, NewCap);
  SetLength(FEdgeNameId, NewCap);
  SetLength(FEdgeNextSibling, NewCap);
  SetLength(FEdgeNextObjEdge, NewCap);
  SetLength(FEdgeState, NewCap);
end;

function TDbVolumeIndexEngine.HashFileId(const Id: TDbFileId128): UInt64;
begin
  Result := HashFileIdV1(Id);
end;

function TDbVolumeIndexEngine.HashBytes(P: PByte; Len: Integer): UInt64;
begin
  Result := HashBytesV1(P, Len);
end;

function TDbVolumeIndexEngine.TotalObjCountLocked: UInt32;
begin
  if FMappedMode then Result := LayeredTotalObjCount(FBaseView, FFrozenDelta, FDelta)
  else Result := FObjCount;
end;

function TDbVolumeIndexEngine.TotalDirMetaCountLocked: UInt32;
begin
  if FMappedMode then Result := LayeredTotalDirMetaCount(FBaseView, FFrozenDelta, FDelta)
  else Result := FDirMetaCount;
end;

function TDbVolumeIndexEngine.TotalEdgeCountLocked: UInt32;
begin
  if FMappedMode then Result := LayeredTotalEdgeCount(FBaseView, FFrozenDelta, FDelta)
  else Result := FEdgeCount;
end;

function TDbVolumeIndexEngine.TotalNameCountLocked: UInt32;
begin
  if FMappedMode then Result := LayeredTotalNameCount(FBaseView, FFrozenDelta, FDelta)
  else Result := FNameCount;
end;

function TDbVolumeIndexEngine.IsDirFailedLocked(const DirId: TDbFileId128): Boolean;
begin
  if FMappedMode then Result := LayeredIsDirFailed(FBaseView, FFrozenDelta, FDelta, DirId)
  else Result := FFailedDirs.ContainsKey(DirId);
end;

function TDbVolumeIndexEngine.FailedDirCountLocked: UInt64;
begin
  if FMappedMode then Result := LayeredFailedDirCount(FBaseView, FFrozenDelta, FDelta)
  else Result := UInt64(FFailedDirs.Count);
end;

function TDbVolumeIndexEngine.GetObjFileIdLocked(ObjIdx: UInt32): TDbFileId128;
var
  HiVal: UInt64;
begin
  if FMappedMode then
    Exit(LayeredObjFileId(FBaseView, FFrozenDelta, FDelta, ObjIdx));
  Result.Lo := FObjFileIdLo[ObjIdx];
  if (FV3HiMap.Count > 0) and FV3HiMap.TryGetValue(ObjIdx, HiVal) then Result.Hi := HiVal
  else Result.Hi := 0;
end;

function TDbVolumeIndexEngine.GetObjAttrsLocked(ObjIdx: UInt32): DWORD;
begin
  if FMappedMode then Result := LayeredObjAttrs(FBaseView, FFrozenDelta, FDelta, ObjIdx)
  else Result := FObjAttrs[ObjIdx];
end;

function TDbVolumeIndexEngine.GetObjFlagsLocked(ObjIdx: UInt32): Byte;
begin
  if FMappedMode then Result := LayeredObjFlags(FBaseView, FFrozenDelta, FDelta, ObjIdx)
  else Result := FObjFlags[ObjIdx];
end;

function TDbVolumeIndexEngine.GetObjFirstEdgeLocked(ObjIdx: UInt32): UInt32;
begin
  if FMappedMode then Result := LayeredObjFirstEdge(FBaseView, FFrozenDelta, FDelta, ObjIdx)
  else Result := FObjFirstEdge[ObjIdx];
end;

function TDbVolumeIndexEngine.GetObjDirMetaIdxLocked(ObjIdx: UInt32): UInt32;
begin
  if FMappedMode then Result := LayeredObjDirMetaIdx(FBaseView, FFrozenDelta, FDelta, ObjIdx)
  else Result := FObjDirMetaIdx[ObjIdx];
end;

function TDbVolumeIndexEngine.GetObjEndOfFileLocked(ObjIdx: UInt32): UInt64;
begin
  if FMappedMode then Result := LayeredObjEndOfFile(FBaseView, FFrozenDelta, FDelta, ObjIdx)
  else Result := FObjEndOfFile[ObjIdx];
end;

function TDbVolumeIndexEngine.GetObjAllocSizeLocked(ObjIdx: UInt32): UInt64;
begin
  if FMappedMode then Result := LayeredObjAllocSize(FBaseView, FFrozenDelta, FDelta, ObjIdx)
  else Result := FObjAllocSize[ObjIdx];
end;

function TDbVolumeIndexEngine.GetObjLastWriteUtcLocked(ObjIdx: UInt32): UInt64;
begin
  if FMappedMode then Result := LayeredObjLastWriteUtc(FBaseView, FFrozenDelta, FDelta, ObjIdx)
  else Result := FObjLastWriteUtc[ObjIdx];
end;

function TDbVolumeIndexEngine.GetDirMetaLocked(DirMetaIdx: UInt32): TDbDirMetaRow;
begin
  if DirMetaIdx = 0 then Exit(System.Default(TDbDirMetaRow));
  if FMappedMode then Result := LayeredDirMeta(FBaseView, FFrozenDelta, FDelta, DirMetaIdx)
  else Result := FDirMetas[DirMetaIdx - 1];
end;

procedure TDbVolumeIndexEngine.SetDirMetaLocked(DirMetaIdx: UInt32; const Row: TDbDirMetaRow);
begin
  if DirMetaIdx = 0 then Exit;
  if FMappedMode then FDelta.SetDirMeta(DirMetaIdx, Row)
  else FDirMetas[DirMetaIdx - 1] := Row;
end;

function TDbVolumeIndexEngine.GetEdgeParentLocked(EdgeIdx: UInt32): UInt32;
begin
  if FMappedMode then Result := LayeredEdgeParent(FBaseView, FFrozenDelta, FDelta, EdgeIdx)
  else Result := FEdgeParentObj[EdgeIdx];
end;

function TDbVolumeIndexEngine.GetEdgeChildLocked(EdgeIdx: UInt32): UInt32;
begin
  if FMappedMode then Result := LayeredEdgeChild(FBaseView, FFrozenDelta, FDelta, EdgeIdx)
  else Result := FEdgeChildObj[EdgeIdx];
end;

function TDbVolumeIndexEngine.GetEdgeNameIdLocked(EdgeIdx: UInt32): UInt32;
begin
  if FMappedMode then Result := LayeredEdgeNameId(FBaseView, FFrozenDelta, FDelta, EdgeIdx)
  else Result := FEdgeNameId[EdgeIdx];
end;

function TDbVolumeIndexEngine.GetEdgeNextSiblingLocked(EdgeIdx: UInt32): UInt32;
begin
  if FMappedMode then Result := LayeredEdgeNextSibling(FBaseView, FFrozenDelta, FDelta, EdgeIdx)
  else Result := FEdgeNextSibling[EdgeIdx];
end;

function TDbVolumeIndexEngine.GetEdgeNextObjEdgeLocked(EdgeIdx: UInt32): UInt32;
begin
  if FMappedMode then Result := LayeredEdgeNextObjEdge(FBaseView, FFrozenDelta, FDelta, EdgeIdx)
  else Result := FEdgeNextObjEdge[EdgeIdx];
end;

function TDbVolumeIndexEngine.GetEdgeStateLocked(EdgeIdx: UInt32): Byte;
begin
  if FMappedMode then Result := LayeredEdgeState(FBaseView, FFrozenDelta, FDelta, EdgeIdx)
  else Result := FEdgeState[EdgeIdx];
end;

procedure TDbVolumeIndexEngine.SetEdgeStateLocked(EdgeIdx: UInt32; State: Byte);
begin
  if FMappedMode then FDelta.SetEdgeState(EdgeIdx, State)
  else FEdgeState[EdgeIdx] := State;
end;

function TDbVolumeIndexEngine.AddObjectLocked(const FileId: TDbFileId128; Attrs: DWORD;
  Flags: Byte; EndOfFile, AllocSize, LastWriteUtc: UInt64; HasMeta: Boolean): UInt32;
begin
  if FMappedMode then
    Exit(FDelta.AddNewObject(FileId, Attrs, Flags, EndOfFile, AllocSize, LastWriteUtc, HasMeta));
  Result := FObjCount;
  Inc(FObjCount);
  EnsureObjCap(FObjCount);
  FObjFileIdLo[Result] := FileId.Lo;
  if FileId.Hi <> 0 then
    FV3HiMap.AddOrSetValue(Result, FileId.Hi);
  FObjAttrs[Result] := Attrs;
  FObjFlags[Result] := Flags;
  if HasMeta then
  begin
    FObjEndOfFile[Result] := EndOfFile;
    FObjAllocSize[Result] := AllocSize;
    FObjLastWriteUtc[Result] := LastWriteUtc;
  end
  else
  begin
    FObjEndOfFile[Result] := 0;
    FObjAllocSize[Result] := 0;
    FObjLastWriteUtc[Result] := 0;
  end;
  FObjFirstEdge[Result] := DB_INVALID_IDX;
  FObjDirMetaIdx[Result] := 0;
  InsertIdSlotLocked(FileId, Result);
end;

procedure TDbVolumeIndexEngine.UpdateObjectMetaLocked(ObjIdx: UInt32; Attrs: DWORD;
  Flags: Byte; EndOfFile, AllocSize, LastWriteUtc: UInt64; HasMeta: Boolean);
begin
  if FMappedMode then
  begin
    FDelta.SetObjMeta(ObjIdx, Attrs, Flags, EndOfFile, AllocSize, LastWriteUtc, HasMeta);
    Exit;
  end;
  FObjAttrs[ObjIdx] := Attrs;
  FObjFlags[ObjIdx] := Flags;
  if HasMeta then
  begin
    FObjEndOfFile[ObjIdx] := EndOfFile;
    FObjAllocSize[ObjIdx] := AllocSize;
    FObjLastWriteUtc[ObjIdx] := LastWriteUtc;
  end;
end;

procedure TDbVolumeIndexEngine.SetObjFirstEdgeLocked(ObjIdx, EdgeIdx: UInt32);
begin
  if FMappedMode then
    FDelta.SetObjFirstEdge(ObjIdx, EdgeIdx)
  else
    FObjFirstEdge[ObjIdx] := EdgeIdx;
end;

procedure TDbVolumeIndexEngine.SetObjDirMetaIdxLocked(ObjIdx, DirMetaIdx: UInt32);
begin
  if FMappedMode then
    FDelta.SetObjDirMetaIdx(ObjIdx, DirMetaIdx)
  else
    FObjDirMetaIdx[ObjIdx] := DirMetaIdx;
end;

procedure TDbVolumeIndexEngine.GrowIdSlots;
var
  NewSlots: TArray<UInt32>;
  NewMask, Slot, Idx: UInt32;
  I: Integer;
  Id: TDbFileId128;
begin
  NewMask := UInt32(Length(FIdSlots) * 2) - 1;
  SetLength(NewSlots, NewMask + 1);
  for I := 0 to High(FIdSlots) do
  begin
    if FIdSlots[I] <> 0 then
    begin
      Idx := FIdSlots[I] - 1;
      Id := GetObjFileIdLocked(Idx);
      Slot := UInt32(HashFileId(Id)) and NewMask;
      while NewSlots[Slot] <> 0 do
        Slot := (Slot + 1) and NewMask;
      NewSlots[Slot] := Idx + 1;
    end;
  end;
  FIdSlots := NewSlots;
end;

function TDbVolumeIndexEngine.FindObjIdxLocked(const Id: TDbFileId128): UInt32;
var
  Mask, Slot, Entry, Idx: UInt32;
begin
  if FMappedMode then
    Exit(LayeredFindObjIdx(FBaseView, FFrozenDelta, FDelta, Id));
  if Length(FIdSlots) = 0 then
    Exit(DB_INVALID_IDX);
  Mask := UInt32(Length(FIdSlots)) - 1;
  Slot := UInt32(HashFileId(Id)) and Mask;
  while True do
  begin
    Entry := FIdSlots[Slot];
    if Entry = 0 then
      Exit(DB_INVALID_IDX);
    Idx := Entry - 1;
    if GetObjFileIdLocked(Idx).Equals(Id) then
      Exit(Idx);
    Slot := (Slot + 1) and Mask;
  end;
end;

procedure TDbVolumeIndexEngine.InsertIdSlotLocked(const Id: TDbFileId128; ObjIdx: UInt32);
var
  Mask, Slot: UInt32;
begin
  if UInt64(FIdSlotCount + 1) * 4 >= UInt64(Length(FIdSlots)) * 3 then
    GrowIdSlots;
  Mask := UInt32(Length(FIdSlots)) - 1;
  Slot := UInt32(HashFileId(Id)) and Mask;
  while FIdSlots[Slot] <> 0 do
    Slot := (Slot + 1) and Mask;
  FIdSlots[Slot] := ObjIdx + 1;
  Inc(FIdSlotCount);
end;

procedure TDbVolumeIndexEngine.GrowNameSlots;
var
  NewSlots: TArray<UInt32>;
  NewMask, Slot, NameId, StartOff, NextOff: UInt32;
  I: Integer;
  Surr: string;
  H: UInt64;
begin
  NewMask := UInt32(Length(FNameSlots) * 2) - 1;
  SetLength(NewSlots, NewMask + 1);
  for I := 0 to High(FNameSlots) do
  begin
    if FNameSlots[I] <> 0 then
    begin
      NameId := FNameSlots[I] - 1;
      StartOff := FNameOffsets[NameId];
      NextOff := FNameOffsets[NameId + 1];
      if (NextOff = StartOff) and FSurrogateNames.TryGetValue(NameId, Surr) then
        H := HashBytes(PByte(PWideChar(Surr)), Length(Surr) * 2) xor UInt64($55AA)
      else
        H := HashBytes(@FNameArena[StartOff], Integer(NextOff - StartOff));
      Slot := UInt32(H) and NewMask;
      while NewSlots[Slot] <> 0 do
        Slot := (Slot + 1) and NewMask;
      NewSlots[Slot] := NameId + 1;
    end;
  end;
  FNameSlots := NewSlots;
  FNameSlotMask := NewMask;
end;

function TDbVolumeIndexEngine.GetOrAddNameLocked(const RawName: string;
  AddToPinyin: Boolean): UInt32;
var
  IsSurr: Boolean;
  Utf8: TBytes;
  H: UInt64;
  Slot, Entry, NameId, StartOff, NextOff, NeedArena: UInt32;
  Surr: string;
  Utf8Ptr: PByte;
begin
  Utf8 := EncodeUtf8Arena(RawName, IsSurr);
  if IsSurr then
    H := HashBytes(PByte(PWideChar(RawName)), Length(RawName) * 2) xor UInt64($55AA)
  else if Length(Utf8) > 0 then
    H := HashBytes(@Utf8[0], Length(Utf8))
  else
    H := UInt64($CBF29CE484222325);

  if FMappedMode then
  begin
    if Length(Utf8) > 0 then Utf8Ptr := @Utf8[0] else Utf8Ptr := nil;
    if FBaseView <> nil then
    begin
      NameId := FBaseView.FindNameId(IsSurr, RawName, Utf8Ptr, Length(Utf8), H);
      if NameId <> DB_INVALID_IDX then Exit(NameId);
    end;
    if FFrozenDelta <> nil then
    begin
      NameId := FFrozenDelta.FindNewNameId(RawName);
      if NameId <> DB_INVALID_IDX then Exit(NameId);
    end;
    if FDelta <> nil then
    begin
      NameId := FDelta.FindNewNameId(RawName);
      if NameId <> DB_INVALID_IDX then Exit(NameId);
    end;
    Exit(FDelta.AddNewName(RawName, IsSurr, Utf8, AddToPinyin));
  end;

  Slot := UInt32(H) and FNameSlotMask;
  while True do
  begin
    Entry := FNameSlots[Slot];
    if Entry = 0 then
      Break;
    NameId := Entry - 1;
    StartOff := FNameOffsets[NameId];
    NextOff := FNameOffsets[NameId + 1];
    if IsSurr then
    begin
      if (NextOff = StartOff) and FSurrogateNames.TryGetValue(NameId, Surr) and
         (Surr = RawName) then
        Exit(NameId);
    end
    else
    begin
      if (NextOff - StartOff = UInt32(Length(Utf8))) and
         ((Length(Utf8) = 0) or CompareMem(@FNameArena[StartOff], @Utf8[0], Length(Utf8))) then
      begin
        if not FSurrogateNames.ContainsKey(NameId) then
          Exit(NameId);
      end;
    end;
    Slot := (Slot + 1) and FNameSlotMask;
  end;

  if UInt64(FNameCount + 1) * 4 >= UInt64(Length(FNameSlots)) * 3 then
  begin
    GrowNameSlots;
    Slot := UInt32(H) and FNameSlotMask;
    while FNameSlots[Slot] <> 0 do
      Slot := (Slot + 1) and FNameSlotMask;
  end;

  NameId := FNameCount;
  Inc(FNameCount);
  if Int64(FNameCount + 1) > Length(FNameOffsets) then
    SetLength(FNameOffsets, GrowBoundedCap(UInt32(Length(FNameOffsets)), FNameCount + 1, 64, 65536));

  if IsSurr then
  begin
    FSurrogateNames.Add(NameId, RawName);
    FNameOffsets[NameId + 1] := FNameArenaLen;
  end
  else
  begin
    NeedArena := FNameArenaLen + UInt32(Length(Utf8));
    if NeedArena > UInt32(Length(FNameArena)) then
      SetLength(FNameArena, GrowBoundedCap(UInt32(Length(FNameArena)), NeedArena, 4096, 2 * 1024 * 1024));
    if Length(Utf8) > 0 then
      Move(Utf8[0], FNameArena[FNameArenaLen], Length(Utf8));
    FNameArenaLen := NeedArena;
    FNameOffsets[NameId + 1] := FNameArenaLen;
  end;
  FNameSlots[Slot] := NameId + 1;

  if AddToPinyin and (not IsSurr) then
    FPinyinPool.AddName(NameId, RawName);
  Result := NameId;
end;

function TDbVolumeIndexEngine.GetNameLocked(NameId: UInt32): string;
var
  StartOff, NextOff: UInt32;
begin
  if FMappedMode then
    Exit(LayeredName(FBaseView, FFrozenDelta, FDelta, NameId));
  if NameId >= FNameCount then
    Exit('');
  StartOff := FNameOffsets[NameId];
  NextOff := FNameOffsets[NameId + 1];
  if (NextOff = StartOff) and FSurrogateNames.TryGetValue(NameId, Result) then
    Exit;
  if NextOff = StartOff then
    Exit('');
  Result := TEncoding.UTF8.GetString(FNameArena, Integer(StartOff),
    Integer(NextOff - StartOff));
end;

function TDbVolumeIndexEngine.EnsureDirMetaLocked(ObjIdx: UInt32): UInt32;
var
  Row: TDbDirMetaRow;
begin
  Result := GetObjDirMetaIdxLocked(ObjIdx);
  if Result <> 0 then
    Exit;
  Row.FirstChildEdge := DB_INVALID_IDX;
  Row.DirVersion := 1;
  Row.SecurityEpoch := 1;
  if FMappedMode then
  begin
    Result := FDelta.AddNewDirMeta(Row);
    SetObjDirMetaIdxLocked(ObjIdx, Result);
    Exit;
  end;
  Inc(FDirMetaCount);
  EnsureDirMetaCap(FDirMetaCount);
  FDirMetas[FDirMetaCount - 1] := Row;
  FObjDirMetaIdx[ObjIdx] := FDirMetaCount;
  Result := FDirMetaCount;
end;

function TDbVolumeIndexEngine.FindEdgeLocked(ParentObj, ChildObj, NameId: UInt32): UInt32;
var
  E: UInt32;
begin
  // Walk ChildObj's incoming edges (typically length 1) instead of ParentObj's
  // sibling list so Step-2 skeleton insert stays O(N) even on 1M-entry dirs.
  if (ParentObj = DB_INVALID_IDX) or (ChildObj = DB_INVALID_IDX) or
     (ChildObj >= TotalObjCountLocked) then
    Exit(DB_INVALID_IDX);
  E := GetObjFirstEdgeLocked(ChildObj);
  while E <> DB_INVALID_IDX do
  begin
    if ((GetEdgeStateLocked(E) and DB_EDGE_DELETED) = 0) and
       (GetEdgeParentLocked(E) = ParentObj) and
       (GetEdgeNameIdLocked(E) = NameId) then
      Exit(E);
    E := GetEdgeNextObjEdgeLocked(E);
  end;
  Result := DB_INVALID_IDX;
end;

function TDbVolumeIndexEngine.AddEdgeLocked(ParentObj, ChildObj, NameId: UInt32;
  State: TDbFsEdgeState): UInt32;
var
  DirIdx, E: UInt32;
  DirRow: TDbDirMetaRow;
begin
  E := FindEdgeLocked(ParentObj, ChildObj, NameId);
  if E <> DB_INVALID_IDX then
  begin
    if State = esAuthoritative then
      SetEdgeStateLocked(E, Byte(esAuthoritative));
    Exit(E);
  end;
  DirIdx := EnsureDirMetaLocked(ParentObj);
  DirRow := GetDirMetaLocked(DirIdx);
  if FMappedMode then
  begin
    E := FDelta.AddNewEdge(ParentObj, ChildObj, NameId,
      DirRow.FirstChildEdge, GetObjFirstEdgeLocked(ChildObj), Byte(Ord(State)));
    DirRow.FirstChildEdge := E;
    Inc(DirRow.DirVersion);
    SetDirMetaLocked(DirIdx, DirRow);
    SetObjFirstEdgeLocked(ChildObj, E);
    Exit(E);
  end;
  E := FEdgeCount;
  Inc(FEdgeCount);
  EnsureEdgeCap(FEdgeCount);
  FEdgeParentObj[E] := ParentObj;
  FEdgeChildObj[E] := ChildObj;
  FEdgeNameId[E] := NameId;
  FEdgeState[E] := Byte(Ord(State));
  FEdgeNextSibling[E] := DirRow.FirstChildEdge;
  DirRow.FirstChildEdge := E;
  Inc(DirRow.DirVersion);
  FDirMetas[DirIdx - 1] := DirRow;
  FEdgeNextObjEdge[E] := FObjFirstEdge[ChildObj];
  FObjFirstEdge[ChildObj] := E;
  Result := E;
end;

function TDbVolumeIndexEngine.RemoveEdgeLocked(ParentObj, ChildObj, NameId: UInt32): Boolean;
var
  DirIdx, E: UInt32;
  DirRow: TDbDirMetaRow;
begin
  E := FindEdgeLocked(ParentObj, ChildObj, NameId);
  if E = DB_INVALID_IDX then
    Exit(False);
  SetEdgeStateLocked(E, GetEdgeStateLocked(E) or DB_EDGE_DELETED);
  DirIdx := GetObjDirMetaIdxLocked(ParentObj);
  if DirIdx <> 0 then
  begin
    DirRow := GetDirMetaLocked(DirIdx);
    Inc(DirRow.DirVersion);
    SetDirMetaLocked(DirIdx, DirRow);
  end;
  Result := True;
end;

function TDbVolumeIndexEngine.BuildChainFromObjLocked(ObjIdx: UInt32;
  out ChainIds: TArray<TDbFileId128>; out ChainNames: TArray<string>;
  out FullPath: string): Boolean;
var
  RevIds: TArray<TDbFileId128>;
  RevNames: TArray<string>;
  Depth, Cur, E, I: UInt32;
  FoundEdge: Boolean;
begin
  ChainIds := nil;
  ChainNames := nil;
  FullPath := '';
  if (ObjIdx = DB_INVALID_IDX) or (ObjIdx >= TotalObjCountLocked) then
    Exit(False);
  SetLength(RevIds, 32);
  SetLength(RevNames, 32);
  Depth := 0;
  Cur := ObjIdx;
  while (Cur <> DB_INVALID_IDX) and (Depth < 128) do
  begin
    if Integer(Depth) >= Length(RevIds) then
    begin
      SetLength(RevIds, Length(RevIds) * 2);
      SetLength(RevNames, Length(RevNames) * 2);
    end;
    RevIds[Depth] := GetObjFileIdLocked(Cur);
    if RevIds[Depth].Equals(FRootFileId) then
    begin
      RevNames[Depth] := ExcludeTrailingPathDelimiter(FDriveRoot);
      Inc(Depth);
      Break;
    end;
    E := GetObjFirstEdgeLocked(Cur);
    FoundEdge := False;
    while E <> DB_INVALID_IDX do
    begin
      if (GetEdgeStateLocked(E) and DB_EDGE_DELETED) = 0 then
      begin
        RevNames[Depth] := GetNameLocked(GetEdgeNameIdLocked(E));
        Cur := GetEdgeParentLocked(E);
        FoundEdge := True;
        Break;
      end;
      E := GetEdgeNextObjEdgeLocked(E);
    end;
    if not FoundEdge then
      Exit(False);
    Inc(Depth);
  end;
  if Depth = 0 then
    Exit(False);
  SetLength(ChainIds, Depth);
  SetLength(ChainNames, Depth);
  FullPath := IncludeTrailingPathDelimiter(FDriveRoot);
  for I := 0 to Depth - 1 do
  begin
    ChainIds[I] := RevIds[Depth - 1 - I];
    ChainNames[I] := RevNames[Depth - 1 - I];
    if I > 0 then
      FullPath := EngineJoinWinPath(FullPath, ChainNames[I]);
  end;
  Result := True;
end;

function TDbVolumeIndexEngine.ResolvePathLocked(const Path: string): UInt32;
var
  Parts: TArray<string>;
  Cur, DirIdx, E: UInt32;
  I: Integer;
  Found: Boolean;
begin
  if FRootFileId.IsZero then
    Exit(DB_INVALID_IDX);
  Cur := FindObjIdxLocked(FRootFileId);
  if Cur = DB_INVALID_IDX then
    Exit(DB_INVALID_IDX);
  if (Trim(Path) = '') or SameText(IncludeTrailingPathDelimiter(Trim(Path)), FDriveRoot) then
    Exit(Cur);
  Parts := SplitPathParts(FDriveRoot, Path);
  for I := 0 to High(Parts) do
  begin
    DirIdx := GetObjDirMetaIdxLocked(Cur);
    if DirIdx = 0 then
      Exit(DB_INVALID_IDX);
    E := GetDirMetaLocked(DirIdx).FirstChildEdge;
    Found := False;
    while E <> DB_INVALID_IDX do
    begin
      if ((GetEdgeStateLocked(E) and DB_EDGE_DELETED) = 0) and
         SameText(GetNameLocked(GetEdgeNameIdLocked(E)), Parts[I]) then
      begin
        Cur := GetEdgeChildLocked(E);
        Found := True;
        Break;
      end;
      E := GetEdgeNextSiblingLocked(E);
    end;
    if not Found then
      Exit(DB_INVALID_IDX);
  end;
  Result := Cur;
end;

function TDbVolumeIndexEngine.IsAncestorLocked(AncestorObj, ObjIdx: UInt32): Boolean;
var
  Cur, E, Depth: UInt32;
  Found: Boolean;
begin
  if AncestorObj = ObjIdx then
    Exit(True);
  Cur := ObjIdx;
  Depth := 0;
  while (Cur <> DB_INVALID_IDX) and (Depth < 128) do
  begin
    E := GetObjFirstEdgeLocked(Cur);
    Found := False;
    while E <> DB_INVALID_IDX do
    begin
      if (GetEdgeStateLocked(E) and DB_EDGE_DELETED) = 0 then
      begin
        Cur := GetEdgeParentLocked(E);
        if Cur = AncestorObj then
          Exit(True);
        Found := True;
        Break;
      end;
      E := GetEdgeNextObjEdgeLocked(E);
    end;
    if not Found then
      Break;
    Inc(Depth);
  end;
  Result := False;
end;

function TDbVolumeIndexEngine.RingMinSeqLocked: UInt64;
begin
  if FHeadSeq <= FRingCap then
    Result := 0
  else
    Result := FHeadSeq - FRingCap;
end;

procedure TDbVolumeIndexEngine.AppendChangeLocked(Kind: TDbFsChangeKind;
  const FileId, OldParent, NewParent: TDbFileId128;
  const OldPath, NewPath: string; UtcTime: UInt64; Ambiguous: Boolean);
var
  Slot: Integer;
begin
  Inc(FHeadSeq);
  Slot := Integer((FHeadSeq - 1) mod FRingCap);
  FChangeRing[Slot].Seq := FHeadSeq;
  FChangeRing[Slot].Kind := Kind;
  FChangeRing[Slot].FileId := FileId;
  FChangeRing[Slot].OldParentFileId := OldParent;
  FChangeRing[Slot].NewParentFileId := NewParent;
  FChangeRing[Slot].OldPath := OldPath;
  FChangeRing[Slot].NewPath := NewPath;
  FChangeRing[Slot].UtcTime := UtcTime;
  FChangeRing[Slot].Ambiguous := Ambiguous;
end;

function TDbVolumeIndexEngine.GetObjMetaStateLocked(ObjIdx: UInt32): TDbFsMetaState;
begin
  Result := TDbFsMetaState((GetObjFlagsLocked(ObjIdx) and DB_OBJ_META_MASK) shr DB_OBJ_META_SHIFT);
end;

function TDbVolumeIndexEngine.CheckDirVisWithRetry(
  const Checker: IDbVisibilityChecker; const Caller: TDbCallerVisContext;
  const ChainIds: TArray<TDbFileId128>; const ChainNames: TArray<string>;
  RequireListOnLast: Boolean; out UsedRetryExhaust: Boolean): TDbVisibilityCheckResult;
var
  Attempt: Integer;
begin
  UsedRetryExhaust := False;
  if Checker = nil then
    Exit(vrDenied);
  for Attempt := 1 to DB_FS_INDEX_MAX_AUTH_RETRIES do
  begin
    Result := Checker.CheckPathChain(Caller, FDriveRoot, FVolumeSerial,
      ChainIds, ChainNames, RequireListOnLast);
    if Result <> vrRetryNeeded then
      Exit;
  end;
  UsedRetryExhaust := True;
  Result := vrDenied;
end;

{ Public mutators }

procedure TDbVolumeIndexEngine.SetVolumeState(State: TDbFsVolumeState);
begin
  LockExclusive;
  try
    FVolumeState := State;
    Inc(FGeneration);
  finally
    UnlockExclusive;
  end;
end;

procedure TDbVolumeIndexEngine.SetRootFileId(const Id: TDbFileId128);
var
  Idx: UInt32;
begin
  LockExclusive;
  try
    FRootFileId := Id;
    Idx := FindObjIdxLocked(Id);
    if Idx = DB_INVALID_IDX then
    begin
      Idx := AddObjectLocked(Id, FILE_ATTRIBUTE_DIRECTORY,
        DB_OBJ_FLAG_DIR or Byte(Ord(msHydrated) shl DB_OBJ_META_SHIFT), 0, 0, 0, True);
      EnsureDirMetaLocked(Idx);
    end;
  finally
    UnlockExclusive;
  end;
end;

procedure TDbVolumeIndexEngine.SetHasDirtyMeta(Value: Boolean);
begin
  LockExclusive;
  try
    FHasDirtyMeta := Value;
  finally
    UnlockExclusive;
  end;
end;

procedure TDbVolumeIndexEngine.MarkDirFailed(const DirId: TDbFileId128);
begin
  LockExclusive;
  try
    if FMappedMode then
      FDelta.MarkDirFailed(DirId)
    else
      FFailedDirs.AddOrSetValue(DirId, 1);
  finally
    UnlockExclusive;
  end;
end;

procedure TDbVolumeIndexEngine.ClearDirFailed(const DirId: TDbFileId128);
begin
  LockExclusive;
  try
    if FMappedMode then
      FDelta.ClearDirFailed(DirId)
    else
      FFailedDirs.Remove(DirId);
  finally
    UnlockExclusive;
  end;
end;

procedure TDbVolumeIndexEngine.PublishAppliedWatermark(JournalId: UInt64; AppliedUsn: Int64);
begin
  LockExclusive;
  try
    FAppliedJournalId := JournalId;
    FAppliedUsn := AppliedUsn;
    Inc(FGeneration);
  finally
    UnlockExclusive;
  end;
end;

function TDbVolumeIndexEngine.LookupObjIdx(const Id: TDbFileId128): UInt32;
begin
  LockShared;
  try
    Result := FindObjIdxLocked(Id);
  finally
    UnlockShared;
  end;
end;

procedure TDbVolumeIndexEngine.UpsertObject(const FileId, ParentFileId: TDbFileId128;
  const Name: string; Attrs: DWORD; EndOfFile, AllocSize, LastWriteUtc: UInt64;
  MetaState: TDbFsMetaState; EdgeState: TDbFsEdgeState;
  EmitChange: Boolean; ChangeUtc: UInt64);
var
  ObjIdx, ParentIdx, NameId: UInt32;
  IsNew, HasMeta: Boolean;
  Flags: Byte;
  PPath: string;
  PIds: TArray<TDbFileId128>;
  PNames: TArray<string>;
begin
  LockExclusive;
  try
    Flags := Byte(Ord(MetaState) shl DB_OBJ_META_SHIFT);
    if (Attrs and FILE_ATTRIBUTE_DIRECTORY) <> 0 then
      Flags := Flags or DB_OBJ_FLAG_DIR;
    if (Attrs and FILE_ATTRIBUTE_REPARSE_POINT) <> 0 then
      Flags := Flags or DB_OBJ_FLAG_REPARSE;
    if IsCloudPlaceholderAttrs(Attrs) then
      Flags := Flags or DB_OBJ_FLAG_CLOUD;
    HasMeta := MetaState in [msHydrated, msDirty];

    ObjIdx := FindObjIdxLocked(FileId);
    IsNew := (ObjIdx = DB_INVALID_IDX);
    if IsNew then
      ObjIdx := AddObjectLocked(FileId, Attrs, Flags, EndOfFile, AllocSize, LastWriteUtc, HasMeta)
    else
      UpdateObjectMetaLocked(ObjIdx, Attrs, Flags, EndOfFile, AllocSize, LastWriteUtc, HasMeta);
    if (Flags and DB_OBJ_FLAG_DIR) <> 0 then
      EnsureDirMetaLocked(ObjIdx);

    if (not ParentFileId.IsZero) and (Name <> '') then
    begin
      ParentIdx := FindObjIdxLocked(ParentFileId);
      if ParentIdx <> DB_INVALID_IDX then
      begin
        NameId := GetOrAddNameLocked(Name, True);
        AddEdgeLocked(ParentIdx, ObjIdx, NameId, EdgeState);
        if EmitChange then
        begin
          PPath := '';
          BuildChainFromObjLocked(ParentIdx, PIds, PNames, PPath);
          if IsNew then
            AppendChangeLocked(ckCreate, FileId, TDbFileId128.Zero, ParentFileId,
              '', EngineJoinWinPath(PPath, Name), ChangeUtc, False)
          else
            AppendChangeLocked(ckMetaChange, FileId, ParentFileId, ParentFileId,
              EngineJoinWinPath(PPath, Name), EngineJoinWinPath(PPath, Name), ChangeUtc, False);
        end;
      end;
    end;
  finally
    UnlockExclusive;
  end;
end;

procedure TDbVolumeIndexEngine.RemoveEdge(const FileId, ParentFileId: TDbFileId128;
  const Name: string; UtcTime: UInt64);
var
  ObjIdx, ParentIdx, NameId: UInt32;
  PPath: string;
  PIds: TArray<TDbFileId128>;
  PNames: TArray<string>;
begin
  LockExclusive;
  try
    ObjIdx := FindObjIdxLocked(FileId);
    ParentIdx := FindObjIdxLocked(ParentFileId);
    if (ObjIdx <> DB_INVALID_IDX) and (ParentIdx <> DB_INVALID_IDX) then
    begin
      NameId := GetOrAddNameLocked(Name, False);
      if RemoveEdgeLocked(ParentIdx, ObjIdx, NameId) then
      begin
        PPath := '';
        BuildChainFromObjLocked(ParentIdx, PIds, PNames, PPath);
        AppendChangeLocked(ckDelete, FileId, ParentFileId, TDbFileId128.Zero,
          EngineJoinWinPath(PPath, Name), '', UtcTime, False);
      end;
    end;
  finally
    UnlockExclusive;
  end;
end;

procedure TDbVolumeIndexEngine.RenameOrMove(const FileId, OldParentId,
  NewParentId: TDbFileId128; const OldName, NewName: string; UtcTime: UInt64);
var
  ObjIdx, OldPIdx, NewPIdx, OldNameId, NewNameId, DirIdx: UInt32;
  DirRow: TDbDirMetaRow;
  OldPPath, NewPPath: string;
  PIds: TArray<TDbFileId128>;
  PNames: TArray<string>;
begin
  LockExclusive;
  try
    ObjIdx := FindObjIdxLocked(FileId);
    OldPIdx := FindObjIdxLocked(OldParentId);
    NewPIdx := FindObjIdxLocked(NewParentId);
    if (ObjIdx = DB_INVALID_IDX) or (OldPIdx = DB_INVALID_IDX) or (NewPIdx = DB_INVALID_IDX) then
      Exit;
    // Capture old/new paths strictly BEFORE mutating edges.
    OldPPath := '';
    NewPPath := '';
    BuildChainFromObjLocked(OldPIdx, PIds, PNames, OldPPath);
    BuildChainFromObjLocked(NewPIdx, PIds, PNames, NewPPath);
    OldNameId := GetOrAddNameLocked(OldName, False);
    NewNameId := GetOrAddNameLocked(NewName, True);
    RemoveEdgeLocked(OldPIdx, ObjIdx, OldNameId);
    AddEdgeLocked(NewPIdx, ObjIdx, NewNameId, esAuthoritative);
    DirIdx := GetObjDirMetaIdxLocked(ObjIdx);
    if DirIdx <> 0 then
    begin
      DirRow := GetDirMetaLocked(DirIdx);
      Inc(DirRow.DirVersion);
      SetDirMetaLocked(DirIdx, DirRow);
    end;
    AppendChangeLocked(ckRenameMove, FileId, OldParentId, NewParentId,
      EngineJoinWinPath(OldPPath, OldName), EngineJoinWinPath(NewPPath, NewName), UtcTime, False);
  finally
    UnlockExclusive;
  end;
end;

procedure TDbVolumeIndexEngine.RecordSecurityChange(const FileId: TDbFileId128;
  UtcTime: UInt64);
var
  ObjIdx, DirIdx, E, PIdx: UInt32;
  DirRow: TDbDirMetaRow;
  PId: TDbFileId128;
  PPath: string;
  PIds: TArray<TDbFileId128>;
  PNames: TArray<string>;
begin
  LockExclusive;
  try
    ObjIdx := FindObjIdxLocked(FileId);
    if ObjIdx = DB_INVALID_IDX then
      Exit;
    DirIdx := GetObjDirMetaIdxLocked(ObjIdx);
    if DirIdx <> 0 then
    begin
      DirRow := GetDirMetaLocked(DirIdx);
      Inc(DirRow.SecurityEpoch);
      SetDirMetaLocked(DirIdx, DirRow);
    end;
    PId := FileId;
    E := GetObjFirstEdgeLocked(ObjIdx);
    while E <> DB_INVALID_IDX do
    begin
      if (GetEdgeStateLocked(E) and DB_EDGE_DELETED) = 0 then
      begin
        PIdx := GetEdgeParentLocked(E);
        PId := GetObjFileIdLocked(PIdx);
        Break;
      end;
      E := GetEdgeNextObjEdgeLocked(E);
    end;
    BuildChainFromObjLocked(ObjIdx, PIds, PNames, PPath);
    AppendChangeLocked(ckSecurityChange, FileId, PId, PId, PPath, PPath, UtcTime, False);
  finally
    UnlockExclusive;
  end;
end;

procedure TDbVolumeIndexEngine.ReplaceDirAuthoritative(const DirId: TDbFileId128;
  const Entries: TArray<TDbNtfsDirEntry>);
var
  DirIdx, MetaIdx, E, ChildIdx, NameId: UInt32;
  DirRow: TDbDirMetaRow;
  I: Integer;
  ExistingEdges: TDictionary<UInt64, UInt32>;
  SeenEdges: TDictionary<UInt32, Byte>;
  EdgeKey: UInt64;
  Flags: Byte;
begin
  ExistingEdges := TDictionary<UInt64, UInt32>.Create(Length(Entries) + 4);
  SeenEdges := TDictionary<UInt32, Byte>.Create(Length(Entries) + 4);
  try
    LockExclusive;
    try
      DirIdx := FindObjIdxLocked(DirId);
      if DirIdx = DB_INVALID_IDX then
        Exit;
      MetaIdx := EnsureDirMetaLocked(DirIdx);
      // Pre-index current sibling edges once so huge dirs (e.g. WinSxS) stay O(N).
      E := GetDirMetaLocked(MetaIdx).FirstChildEdge;
      while E <> DB_INVALID_IDX do
      begin
        if (GetEdgeStateLocked(E) and DB_EDGE_DELETED) = 0 then
        begin
          EdgeKey := (UInt64(GetEdgeChildLocked(E)) shl 32) or UInt64(GetEdgeNameIdLocked(E));
          ExistingEdges.AddOrSetValue(EdgeKey, E);
        end;
        E := GetEdgeNextSiblingLocked(E);
      end;
      for I := 0 to High(Entries) do
      begin
        Flags := Byte(Ord(msHydrated) shl DB_OBJ_META_SHIFT);
        if Entries[I].IsDirectory then
          Flags := Flags or DB_OBJ_FLAG_DIR;
        if Entries[I].IsReparsePoint then
          Flags := Flags or DB_OBJ_FLAG_REPARSE;
        if Entries[I].IsCloudPlaceholder then
          Flags := Flags or DB_OBJ_FLAG_CLOUD;
        ChildIdx := FindObjIdxLocked(Entries[I].FileId);
        if ChildIdx = DB_INVALID_IDX then
          ChildIdx := AddObjectLocked(Entries[I].FileId, Entries[I].FileAttributes, Flags,
            Entries[I].EndOfFile, Entries[I].AllocationSize, Entries[I].LastWriteTimeUtc, True)
        else
          UpdateObjectMetaLocked(ChildIdx, Entries[I].FileAttributes, Flags,
            Entries[I].EndOfFile, Entries[I].AllocationSize, Entries[I].LastWriteTimeUtc, True);
        if Entries[I].IsDirectory then
          EnsureDirMetaLocked(ChildIdx);
        NameId := GetOrAddNameLocked(Entries[I].Name, True);
        EdgeKey := (UInt64(ChildIdx) shl 32) or UInt64(NameId);
        if ExistingEdges.TryGetValue(EdgeKey, E) then
        begin
          SetEdgeStateLocked(E, Byte(Ord(esAuthoritative)));
        end
        else
        begin
          E := AddEdgeLocked(DirIdx, ChildIdx, NameId, esAuthoritative);
          ExistingEdges.Add(EdgeKey, E);
        end;
        SeenEdges.AddOrSetValue(E, 1);
      end;
      // Prune stale provisional edges under this parent directory.
      E := GetDirMetaLocked(MetaIdx).FirstChildEdge;
      while E <> DB_INVALID_IDX do
      begin
        if ((GetEdgeStateLocked(E) and DB_EDGE_DELETED) = 0) and
           (TDbFsEdgeState(GetEdgeStateLocked(E) and DB_EDGE_STATE_MASK) = esProvisional) and
           (not SeenEdges.ContainsKey(E)) then
          SetEdgeStateLocked(E, GetEdgeStateLocked(E) or DB_EDGE_DELETED);
        E := GetEdgeNextSiblingLocked(E);
      end;
      DirRow := GetDirMetaLocked(MetaIdx);
      Inc(DirRow.DirVersion);
      SetDirMetaLocked(MetaIdx, DirRow);
    finally
      UnlockExclusive;
    end;
  finally
    SeenEdges.Free;
    ExistingEdges.Free;
  end;
end;

procedure TDbVolumeIndexEngine.RecordSyntheticOverflow;
var
  I: UInt64;
begin
  LockExclusive;
  try
    for I := 1 to FRingCap + 5 do
      AppendChangeLocked(ckOverflow, TDbFileId128.Zero, TDbFileId128.Zero,
        TDbFileId128.Zero, '', '', 0, True);
  finally
    UnlockExclusive;
  end;
end;

{ Queries }

function TDbVolumeIndexEngine.GetVolumeStatus: TDbFsVolumeStatus;
begin
  LockShared;
  try
    Result := System.Default(TDbFsVolumeStatus);
    Result.VolumeGuid := FVolumeGuid;
    Result.DriveRoot := FDriveRoot;
    Result.VolumeSerial := FVolumeSerial;
    Result.State := FVolumeState;
    Result.Generation := FGeneration;
    Result.AppliedJournalId := FAppliedJournalId;
    Result.AppliedUsn := FAppliedUsn;
    Result.ObjectCount := TotalObjCountLocked;
    Result.EdgeCount := TotalEdgeCountLocked;
    Result.FailedDirCount := FailedDirCountLocked;
    Result.HasDirtyMeta := FHasDirtyMeta;
  finally
    UnlockShared;
  end;
end;

function TDbVolumeIndexEngine.GetObjectCount: UInt32;
begin
  LockShared;
  try
    Result := TotalObjCountLocked;
  finally
    UnlockShared;
  end;
end;

function TDbVolumeIndexEngine.GetEdgeCount: UInt32;
begin
  LockShared;
  try
    Result := TotalEdgeCountLocked;
  finally
    UnlockShared;
  end;
end;

function TDbVolumeIndexEngine.GetNameCount: UInt32;
begin
  LockShared;
  try
    Result := TotalNameCountLocked;
  finally
    UnlockShared;
  end;
end;

function TDbVolumeIndexEngine.Search(const Req: TDbFsSearchRequest;
  const Caller: TDbCallerVisContext;
  const Checker: IDbVisibilityChecker): TDbFsSearchResult;
begin
  Result := EngineSearch(Self, Req, Caller, Checker);
end;

function TDbVolumeIndexEngine.ScanTree(const Req: TDbFsScanTreeRequest;
  const Caller: TDbCallerVisContext; const Checker: IDbVisibilityChecker;
  const OnBatch: TDbFsScanTreeBatchCallback): TDbFsScanTreeResult;
begin
  Result := EngineScanTree(Self, Req, Caller, Checker, OnBatch);
end;

function TDbVolumeIndexEngine.ComputeReconcileScope(
  const RootId, OldParentId, NewParentId: TDbFileId128;
  out NeedsFullResync: Boolean): TArray<string>;
begin
  Result := EngineComputeReconcileScope(Self, RootId, OldParentId, NewParentId, NeedsFullResync);
end;

function TDbVolumeIndexEngine.Changes(const Req: TDbFsChangesRequest;
  const Caller: TDbCallerVisContext;
  const Checker: IDbVisibilityChecker): TDbFsChangesResult;
begin
  Result := EngineChanges(Self, Req, Caller, Checker);
end;

function TDbVolumeIndexEngine.Stats(const Req: TDbFsStatsRequest;
  const Caller: TDbCallerVisContext;
  const Checker: IDbVisibilityChecker): TDbFsStatsResult;
begin
  Result := EngineStats(Self, Req, Caller, Checker);
end;

{ Snapshot export/import }

function TDbVolumeIndexEngine.ExportSnapshot: TDbSnapshotRawData;
begin
  Result := ExportEngineSnapshot(Self);
end;

procedure TDbVolumeIndexEngine.ImportSnapshot(const Data: TDbSnapshotRawData);
begin
  ImportEngineSnapshot(Self, Data);
end;

procedure TDbVolumeIndexEngine.ImportSnapshotConsume(var Data: TDbSnapshotRawData);
begin
  ImportEngineSnapshotConsume(Self, Data);
end;

procedure TDbVolumeIndexEngine.TrimPinyinExcess;
begin
  LockExclusive;
  try
    if not FMappedMode then
      FPinyinPool.TrimExcess
    else if FDelta <> nil then
      FDelta.NewPinyinPool.TrimExcess;
  finally
    UnlockExclusive;
  end;
end;

function TDbVolumeIndexEngine.MountMmapSnapshot(const View: IDbMmapSnapshotView;
  Generation: UInt64): Boolean;
begin
  if View = nil then
    Exit(False);
  LockExclusive;
  try
    ReleaseBuildHeapArraysLocked;
    FreeAndNil(FFrozenDelta);
    FreeAndNil(FDelta);
    FBaseView := View;
    FMappedMode := True;
    FActiveGeneration := Generation;
    FVolumeGuid := View.GetVolumeGuid;
    FDriveRoot := IncludeTrailingPathDelimiter(View.GetDriveRoot);
    FVolumeSerial := View.GetVolumeSerial;
    FAppliedJournalId := View.GetAppliedJournalId;
    FAppliedUsn := View.GetAppliedUsn;
    FRootFileId := View.GetRootFileId;
    // Always generate a fresh ChangeLogEpochGuid on snapshot mount/restart.
    FEpochGuid := EngineNewGuidCompact;
    FHeadSeq := 0;
    Inc(FGeneration);
    FDelta := TDbIndexDeltaOverlay.Create(
      View.GetObjCount, View.GetDirMetaCount, View.GetEdgeCount, View.GetNameCount);
    if View.GetFailedDirCount > 0 then
      FVolumeState := vsDegradedPartial
    else
      FVolumeState := vsReplayingUsn;
  finally
    UnlockExclusive;
  end;
  HeapCompact(GetProcessHeap, 0);
  Result := True;
end;

function TDbVolumeIndexEngine.CommitToMmapSnapshot(const DataDir: string;
  out ErrorMessage: string): Boolean;
begin
  Result := CommitEngineToMmapV2(Self, DataDir, ErrorMessage);
end;

function TDbVolumeIndexEngine.IsMappedMode: Boolean;
begin
  LockShared;
  try
    Result := FMappedMode;
  finally
    UnlockShared;
  end;
end;

function TDbVolumeIndexEngine.ActiveGeneration: UInt64;
begin
  LockShared;
  try
    Result := FActiveGeneration;
  finally
    UnlockShared;
  end;
end;

function TDbVolumeIndexEngine.DeltaOpsCount: UInt64;
begin
  LockShared;
  try
    Result := 0;
    if FDelta <> nil then
      Inc(Result, FDelta.OpsCount);
    if FFrozenDelta <> nil then
      Inc(Result, FFrozenDelta.OpsCount);
  finally
    UnlockShared;
  end;
end;

function TDbVolumeIndexEngine.DeltaEstimatedBytes: UInt64;
begin
  LockShared;
  try
    Result := 0;
    if FDelta <> nil then
      Inc(Result, FDelta.EstimatedBytes);
    if FFrozenDelta <> nil then
      Inc(Result, FFrozenDelta.EstimatedBytes);
  finally
    UnlockShared;
  end;
end;

procedure TDbVolumeIndexEngine.RetryRetiredFileDeletes;
var
  I: Integer;
  Path: string;
begin
  FCompactionLock.Acquire;
  try
    for I := FRetiredFiles.Count - 1 downto 0 do
    begin
      Path := FRetiredFiles[I];
      if (not FileExists(Path)) or Winapi.Windows.DeleteFileW(PWideChar(Path)) then
        FRetiredFiles.Delete(I);
    end;
  finally
    FCompactionLock.Release;
  end;
end;

end.
