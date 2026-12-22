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
  System.Generics.Collections,
  System.Generics.Defaults,
  Winapi.Windows,
  DeepBase.FS.IndexContract,
  DeepBase.FS.NtfsIndex,
  DeepBase.Text.Pinyin;

const
  DB_OBJ_FLAG_DIR = $01;
  DB_OBJ_FLAG_REPARSE = $02;
  DB_OBJ_FLAG_CLOUD = $04;
  DB_OBJ_FLAG_DELETED = $08;
  DB_OBJ_META_SHIFT = 4;
  DB_OBJ_META_MASK = $30;

  DB_EDGE_DELETED = $80;
  DB_EDGE_STATE_MASK = $0F;

  DB_DEFAULT_CHANGE_RING_CAP = 65536;
  DB_INVALID_IDX = UInt32($FFFFFFFF);
  DB_LARGE_DIR_THRESHOLD = 4096;

type
  TDbVisibilityCheckResult = (vrAllowed, vrDenied, vrRetryNeeded, vrError);

  TDbCallerVisContext = record
    TokenHandle: THandle;
    ContextId: string;
    PolicyDigest: string;
    IsSystemBypassForTests: Boolean;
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
    function CheckPathChain(const Caller: TDbCallerVisContext;
      const VolumeRoot: string; VolumeSerial: UInt64;
      const ChainFileIds: TArray<TDbFileId128>;
      const ChainNames: TArray<string>;
      RequireListOnLast: Boolean): TDbVisibilityCheckResult;
  end;

  TDbDirMetaRow = packed record
    FirstChildEdge: UInt32;
    DirVersion: UInt32;
    SecurityEpoch: UInt32;
  end;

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
  private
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

    procedure LockShared;
    procedure UnlockShared;
    procedure LockExclusive;
    procedure UnlockExclusive;

    procedure EnsureObjCap(Need: UInt32);
    procedure EnsureDirMetaCap(Need: UInt32);
    procedure EnsureEdgeCap(Need: UInt32);
    procedure GrowIdSlots;
    procedure GrowNameSlots;

    function HashFileId(const Id: TDbFileId128): UInt64; inline;
    function HashBytes(P: PByte; Len: Integer): UInt64; inline;
    function FindObjIdxLocked(const Id: TDbFileId128): UInt32;
    procedure InsertIdSlotLocked(const Id: TDbFileId128; ObjIdx: UInt32);
    function GetObjFileIdLocked(ObjIdx: UInt32): TDbFileId128;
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

    // Snapshot import/export (never persists ChangeLogEpochGuid).
    function ExportSnapshot: TDbSnapshotRawData;
    procedure ImportSnapshot(const Data: TDbSnapshotRawData);

    // Build minimal verifiable parent reconcile scopes for a change event.
    function ComputeReconcileScope(const RootId, OldParentId, NewParentId: TDbFileId128;
      out NeedsFullResync: Boolean): TArray<string>;

    property EpochGuid: string read FEpochGuid;
    property VolumeGuid: string read FVolumeGuid;
    property DriveRoot: string read FDriveRoot;
    property VolumeSerial: UInt64 read FVolumeSerial;
    property VolumeState: TDbFsVolumeState read FVolumeState;
    property ObjectCount: UInt32 read FObjCount;
    property EdgeCount: UInt32 read FEdgeCount;
    property NameCount: UInt32 read FNameCount;
    property HeadSeq: UInt64 read FHeadSeq;
  end;

implementation

uses
  System.Math;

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

function ImpersonateLoggedOnUser(hToken: THandle): BOOL; stdcall;
  external 'advapi32.dll' name 'ImpersonateLoggedOnUser';
function RevertToSelf: BOOL; stdcall;
  external 'advapi32.dll' name 'RevertToSelf';
function GetFileInformationByHandleEx(hFile: THandle;
  FileInformationClass: DWORD; lpFileInformation: Pointer;
  dwBufferSize: DWORD): BOOL; stdcall;
  external 'kernel32.dll' name 'GetFileInformationByHandleEx';

{ TWin32ReparseSafeVisibilityChecker }

function TWin32ReparseSafeVisibilityChecker.CheckPathChain(
  const Caller: TDbCallerVisContext; const VolumeRoot: string;
  VolumeSerial: UInt64; const ChainFileIds: TArray<TDbFileId128>;
  const ChainNames: TArray<string>; RequireListOnLast: Boolean): TDbVisibilityCheckResult;
var
  I, LastIdx: Integer;
  CurPath: string;
  hItem: THandle;
  Desired: DWORD;
  TagInfo: TFileAttributeTagInfoRec;
  IdInfo: TFileIdInfoRec;
  Err: DWORD;
  Impersonated: Boolean;
begin
  if Caller.IsSystemBypassForTests then
    Exit(vrAllowed);
  if Caller.TokenHandle = 0 then
    Exit(vrDenied);
  if (Length(ChainNames) = 0) or (Length(ChainNames) <> Length(ChainFileIds)) then
    Exit(vrDenied);

  Impersonated := ImpersonateLoggedOnUser(Caller.TokenHandle);
  if not Impersonated then
    Exit(vrError);
  try
    CurPath := IncludeTrailingPathDelimiter(VolumeRoot);
    LastIdx := High(ChainNames);
    for I := 0 to LastIdx do
    begin
      if I > 0 then
        CurPath := ExcludeTrailingPathDelimiter(CurPath) + '\' + ChainNames[I];
      if (I < LastIdx) or RequireListOnLast then
        Desired := FILE_LIST_DIRECTORY or FILE_READ_ATTRIBUTES
      else
        Desired := FILE_READ_ATTRIBUTES;

      hItem := CreateFileW(PWideChar(CurPath), Desired,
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
        if (I < LastIdx) and ((TagInfo.FileAttributes and FILE_ATTRIBUTE_REPARSE_POINT) <> 0) then
          Exit(vrDenied);
        IdInfo := System.Default(TFileIdInfoRec);
        if not GetFileInformationByHandleEx(hItem, CFileIdInfoClass,
          @IdInfo, SizeOf(IdInfo)) then
          Exit(vrError);
        if (VolumeSerial <> 0) and (IdInfo.VolumeSerialNumber <> VolumeSerial) and
           ((VolumeSerial > $FFFFFFFF) or ((IdInfo.VolumeSerialNumber and $FFFFFFFF) <> VolumeSerial)) then
          Exit(vrDenied);
        if (not ChainFileIds[I].IsZero) and (not IdInfo.FileId.Equals(ChainFileIds[I])) then
          Exit(vrRetryNeeded);
      finally
        CloseHandle(hItem);
      end;
    end;
    Result := vrAllowed;
  finally
    RevertToSelf;
  end;
end;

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

procedure AddUniqueStr(var Arr: TArray<string>; const S: string);
var
  I: Integer;
begin
  if S = '' then
    Exit;
  for I := 0 to High(Arr) do
    if SameText(Arr[I], S) then
      Exit;
  I := Length(Arr);
  SetLength(Arr, I + 1);
  Arr[I] := S;
end;

function JoinWinPath(const ParentPath, Name: string): string;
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
  Rel := Trim(FullPath);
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

function ContainsAsciiCI(const Haystack, NeedleLower: string): Boolean;
begin
  if NeedleLower = '' then
    Exit(True);
  Result := Pos(NeedleLower, LowerCase(Haystack)) > 0;
end;

function NewGuidCompact: string;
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
  FEpochGuid := NewGuidCompact;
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
  FVisCache.Free;
  FFailedDirs.Free;
  FPinyinPool.Free;
  FSurrogateNames.Free;
  FV3HiMap.Free;
  inherited Destroy;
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

procedure TDbVolumeIndexEngine.EnsureObjCap(Need: UInt32);
var
  Cur, NewCap: UInt32;
begin
  Cur := UInt32(Length(FObjFileIdLo));
  if Need <= Cur then
    Exit;
  if Cur < 1024 then
    NewCap := 1024
  else
    NewCap := Cur + (Cur shr 1);
  if NewCap < Need then
    NewCap := Need;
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
  if Cur < 256 then
    NewCap := 256
  else
    NewCap := Cur + (Cur shr 1);
  if NewCap < Need then
    NewCap := Need;
  SetLength(FDirMetas, NewCap);
end;

procedure TDbVolumeIndexEngine.EnsureEdgeCap(Need: UInt32);
var
  Cur, NewCap: UInt32;
begin
  Cur := UInt32(Length(FEdgeParentObj));
  if Need <= Cur then
    Exit;
  if Cur < 1024 then
    NewCap := 1024
  else
    NewCap := Cur + (Cur shr 1);
  if NewCap < Need then
    NewCap := Need;
  SetLength(FEdgeParentObj, NewCap);
  SetLength(FEdgeChildObj, NewCap);
  SetLength(FEdgeNameId, NewCap);
  SetLength(FEdgeNextSibling, NewCap);
  SetLength(FEdgeNextObjEdge, NewCap);
  SetLength(FEdgeState, NewCap);
end;

function TDbVolumeIndexEngine.HashFileId(const Id: TDbFileId128): UInt64;
var
  H: UInt64;
begin
  H := Id.Lo xor (Id.Hi * UInt64($9E3779B97F4A7C15));
  H := (H xor (H shr 30)) * UInt64($BF58476D1CE4E5B9);
  H := (H xor (H shr 27)) * UInt64($94D049BB133111EB);
  Result := H xor (H shr 31);
end;

function TDbVolumeIndexEngine.HashBytes(P: PByte; Len: Integer): UInt64;
var
  I: Integer;
begin
  Result := UInt64($CBF29CE484222325);
  for I := 0 to Len - 1 do
  begin
    Result := Result xor P[I];
    Result := Result * UInt64($100000001B3);
  end;
end;

function TDbVolumeIndexEngine.GetObjFileIdLocked(ObjIdx: UInt32): TDbFileId128;
var
  HiVal: UInt64;
begin
  Result.Lo := FObjFileIdLo[ObjIdx];
  if (FV3HiMap.Count > 0) and FV3HiMap.TryGetValue(ObjIdx, HiVal) then
    Result.Hi := HiVal
  else
    Result.Hi := 0;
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
begin
  Utf8 := EncodeUtf8Arena(RawName, IsSurr);
  if IsSurr then
    H := HashBytes(PByte(PWideChar(RawName)), Length(RawName) * 2) xor UInt64($55AA)
  else if Length(Utf8) > 0 then
    H := HashBytes(@Utf8[0], Length(Utf8))
  else
    H := UInt64($CBF29CE484222325);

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
    SetLength(FNameOffsets, Max(64, Length(FNameOffsets) * 2));

  if IsSurr then
  begin
    FSurrogateNames.Add(NameId, RawName);
    FNameOffsets[NameId + 1] := FNameArenaLen;
  end
  else
  begin
    NeedArena := FNameArenaLen + UInt32(Length(Utf8));
    if NeedArena > UInt32(Length(FNameArena)) then
      SetLength(FNameArena, Max(Integer(NeedArena), Length(FNameArena) * 2));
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
begin
  Result := FObjDirMetaIdx[ObjIdx];
  if Result <> 0 then
    Exit;
  Inc(FDirMetaCount);
  EnsureDirMetaCap(FDirMetaCount);
  FDirMetas[FDirMetaCount - 1].FirstChildEdge := DB_INVALID_IDX;
  FDirMetas[FDirMetaCount - 1].DirVersion := 1;
  FDirMetas[FDirMetaCount - 1].SecurityEpoch := 1;
  FObjDirMetaIdx[ObjIdx] := FDirMetaCount;
  Result := FDirMetaCount;
end;

function TDbVolumeIndexEngine.FindEdgeLocked(ParentObj, ChildObj, NameId: UInt32): UInt32;
var
  DirIdx, E: UInt32;
begin
  if ParentObj = DB_INVALID_IDX then
    Exit(DB_INVALID_IDX);
  DirIdx := FObjDirMetaIdx[ParentObj];
  if DirIdx = 0 then
    Exit(DB_INVALID_IDX);
  E := FDirMetas[DirIdx - 1].FirstChildEdge;
  while E <> DB_INVALID_IDX do
  begin
    if ((FEdgeState[E] and DB_EDGE_DELETED) = 0) and
       (FEdgeChildObj[E] = ChildObj) and
       (FEdgeNameId[E] = NameId) then
      Exit(E);
    E := FEdgeNextSibling[E];
  end;
  Result := DB_INVALID_IDX;
end;

function TDbVolumeIndexEngine.AddEdgeLocked(ParentObj, ChildObj, NameId: UInt32;
  State: TDbFsEdgeState): UInt32;
var
  DirIdx, E: UInt32;
begin
  E := FindEdgeLocked(ParentObj, ChildObj, NameId);
  if E <> DB_INVALID_IDX then
  begin
    if State = esAuthoritative then
      FEdgeState[E] := Byte(esAuthoritative);
    Exit(E);
  end;
  DirIdx := EnsureDirMetaLocked(ParentObj);
  E := FEdgeCount;
  Inc(FEdgeCount);
  EnsureEdgeCap(FEdgeCount);
  FEdgeParentObj[E] := ParentObj;
  FEdgeChildObj[E] := ChildObj;
  FEdgeNameId[E] := NameId;
  FEdgeState[E] := Byte(Ord(State));
  FEdgeNextSibling[E] := FDirMetas[DirIdx - 1].FirstChildEdge;
  FDirMetas[DirIdx - 1].FirstChildEdge := E;
  Inc(FDirMetas[DirIdx - 1].DirVersion);
  FEdgeNextObjEdge[E] := FObjFirstEdge[ChildObj];
  FObjFirstEdge[ChildObj] := E;
  Result := E;
end;

function TDbVolumeIndexEngine.RemoveEdgeLocked(ParentObj, ChildObj, NameId: UInt32): Boolean;
var
  DirIdx, E: UInt32;
begin
  E := FindEdgeLocked(ParentObj, ChildObj, NameId);
  if E = DB_INVALID_IDX then
    Exit(False);
  FEdgeState[E] := FEdgeState[E] or DB_EDGE_DELETED;
  DirIdx := FObjDirMetaIdx[ParentObj];
  if DirIdx <> 0 then
    Inc(FDirMetas[DirIdx - 1].DirVersion);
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
  if ObjIdx = DB_INVALID_IDX then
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
    E := FObjFirstEdge[Cur];
    FoundEdge := False;
    while E <> DB_INVALID_IDX do
    begin
      if (FEdgeState[E] and DB_EDGE_DELETED) = 0 then
      begin
        RevNames[Depth] := GetNameLocked(FEdgeNameId[E]);
        Cur := FEdgeParentObj[E];
        FoundEdge := True;
        Break;
      end;
      E := FEdgeNextObjEdge[E];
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
      FullPath := JoinWinPath(FullPath, ChainNames[I]);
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
    DirIdx := FObjDirMetaIdx[Cur];
    if DirIdx = 0 then
      Exit(DB_INVALID_IDX);
    E := FDirMetas[DirIdx - 1].FirstChildEdge;
    Found := False;
    while E <> DB_INVALID_IDX do
    begin
      if ((FEdgeState[E] and DB_EDGE_DELETED) = 0) and
         SameText(GetNameLocked(FEdgeNameId[E]), Parts[I]) then
      begin
        Cur := FEdgeChildObj[E];
        Found := True;
        Break;
      end;
      E := FEdgeNextSibling[E];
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
    E := FObjFirstEdge[Cur];
    Found := False;
    while E <> DB_INVALID_IDX do
    begin
      if (FEdgeState[E] and DB_EDGE_DELETED) = 0 then
      begin
        Cur := FEdgeParentObj[E];
        if Cur = AncestorObj then
          Exit(True);
        Found := True;
        Break;
      end;
      E := FEdgeNextObjEdge[E];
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
  Result := TDbFsMetaState((FObjFlags[ObjIdx] and DB_OBJ_META_MASK) shr DB_OBJ_META_SHIFT);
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
      Idx := FObjCount;
      Inc(FObjCount);
      EnsureObjCap(FObjCount);
      FObjFileIdLo[Idx] := Id.Lo;
      if Id.Hi <> 0 then
        FV3HiMap.AddOrSetValue(Idx, Id.Hi);
      FObjAttrs[Idx] := FILE_ATTRIBUTE_DIRECTORY;
      FObjFlags[Idx] := DB_OBJ_FLAG_DIR or Byte(Ord(msHydrated) shl DB_OBJ_META_SHIFT);
      FObjFirstEdge[Idx] := DB_INVALID_IDX;
      FObjDirMetaIdx[Idx] := 0;
      EnsureDirMetaLocked(Idx);
      InsertIdSlotLocked(Id, Idx);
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
    FFailedDirs.AddOrSetValue(DirId, 1);
  finally
    UnlockExclusive;
  end;
end;

procedure TDbVolumeIndexEngine.ClearDirFailed(const DirId: TDbFileId128);
begin
  LockExclusive;
  try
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

procedure TDbVolumeIndexEngine.UpsertObject(const FileId, ParentFileId: TDbFileId128;
  const Name: string; Attrs: DWORD; EndOfFile, AllocSize, LastWriteUtc: UInt64;
  MetaState: TDbFsMetaState; EdgeState: TDbFsEdgeState;
  EmitChange: Boolean; ChangeUtc: UInt64);
var
  ObjIdx, ParentIdx, NameId: UInt32;
  IsNew: Boolean;
  Flags: Byte;
  PPath: string;
  PIds: TArray<TDbFileId128>;
  PNames: TArray<string>;
begin
  LockExclusive;
  try
    ObjIdx := FindObjIdxLocked(FileId);
    IsNew := (ObjIdx = DB_INVALID_IDX);
    if IsNew then
    begin
      ObjIdx := FObjCount;
      Inc(FObjCount);
      EnsureObjCap(FObjCount);
      FObjFileIdLo[ObjIdx] := FileId.Lo;
      if FileId.Hi <> 0 then
        FV3HiMap.AddOrSetValue(ObjIdx, FileId.Hi);
      FObjFirstEdge[ObjIdx] := DB_INVALID_IDX;
      FObjDirMetaIdx[ObjIdx] := 0;
      InsertIdSlotLocked(FileId, ObjIdx);
    end;
    FObjAttrs[ObjIdx] := Attrs;
    Flags := Byte(Ord(MetaState) shl DB_OBJ_META_SHIFT);
    if (Attrs and FILE_ATTRIBUTE_DIRECTORY) <> 0 then
      Flags := Flags or DB_OBJ_FLAG_DIR;
    if (Attrs and FILE_ATTRIBUTE_REPARSE_POINT) <> 0 then
      Flags := Flags or DB_OBJ_FLAG_REPARSE;
    if IsCloudPlaceholderAttrs(Attrs) then
      Flags := Flags or DB_OBJ_FLAG_CLOUD;
    FObjFlags[ObjIdx] := Flags;
    if MetaState in [msHydrated, msDirty] then
    begin
      FObjEndOfFile[ObjIdx] := EndOfFile;
      FObjAllocSize[ObjIdx] := AllocSize;
      FObjLastWriteUtc[ObjIdx] := LastWriteUtc;
    end;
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
              '', JoinWinPath(PPath, Name), ChangeUtc, False)
          else
            AppendChangeLocked(ckMetaChange, FileId, ParentFileId, ParentFileId,
              JoinWinPath(PPath, Name), JoinWinPath(PPath, Name), ChangeUtc, False);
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
          JoinWinPath(PPath, Name), '', UtcTime, False);
      end;
    end;
  finally
    UnlockExclusive;
  end;
end;

procedure TDbVolumeIndexEngine.RenameOrMove(const FileId, OldParentId,
  NewParentId: TDbFileId128; const OldName, NewName: string; UtcTime: UInt64);
var
  ObjIdx, OldPIdx, NewPIdx, OldNameId, NewNameId: UInt32;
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
    if FObjDirMetaIdx[ObjIdx] <> 0 then
      Inc(FDirMetas[FObjDirMetaIdx[ObjIdx] - 1].DirVersion);
    AppendChangeLocked(ckRenameMove, FileId, OldParentId, NewParentId,
      JoinWinPath(OldPPath, OldName), JoinWinPath(NewPPath, NewName), UtcTime, False);
  finally
    UnlockExclusive;
  end;
end;

procedure TDbVolumeIndexEngine.RecordSecurityChange(const FileId: TDbFileId128;
  UtcTime: UInt64);
var
  ObjIdx, DirIdx, E, PIdx: UInt32;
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
    DirIdx := FObjDirMetaIdx[ObjIdx];
    if DirIdx <> 0 then
      Inc(FDirMetas[DirIdx - 1].SecurityEpoch);
    PId := FileId;
    E := FObjFirstEdge[ObjIdx];
    while E <> DB_INVALID_IDX do
    begin
      if (FEdgeState[E] and DB_EDGE_DELETED) = 0 then
      begin
        PIdx := FEdgeParentObj[E];
        PId := GetObjFileIdLocked(PIdx);
        Break;
      end;
      E := FEdgeNextObjEdge[E];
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
      E := FDirMetas[MetaIdx - 1].FirstChildEdge;
      while E <> DB_INVALID_IDX do
      begin
        if (FEdgeState[E] and DB_EDGE_DELETED) = 0 then
        begin
          EdgeKey := (UInt64(FEdgeChildObj[E]) shl 32) or UInt64(FEdgeNameId[E]);
          ExistingEdges.AddOrSetValue(EdgeKey, E);
        end;
        E := FEdgeNextSibling[E];
      end;
      for I := 0 to High(Entries) do
      begin
        ChildIdx := FindObjIdxLocked(Entries[I].FileId);
        if ChildIdx = DB_INVALID_IDX then
        begin
          ChildIdx := FObjCount;
          Inc(FObjCount);
          EnsureObjCap(FObjCount);
          FObjFileIdLo[ChildIdx] := Entries[I].FileId.Lo;
          if Entries[I].FileId.Hi <> 0 then
            FV3HiMap.AddOrSetValue(ChildIdx, Entries[I].FileId.Hi);
          FObjFirstEdge[ChildIdx] := DB_INVALID_IDX;
          FObjDirMetaIdx[ChildIdx] := 0;
          InsertIdSlotLocked(Entries[I].FileId, ChildIdx);
        end;
        FObjAttrs[ChildIdx] := Entries[I].FileAttributes;
        Flags := Byte(Ord(msHydrated) shl DB_OBJ_META_SHIFT);
        if Entries[I].IsDirectory then
          Flags := Flags or DB_OBJ_FLAG_DIR;
        if Entries[I].IsReparsePoint then
          Flags := Flags or DB_OBJ_FLAG_REPARSE;
        if Entries[I].IsCloudPlaceholder then
          Flags := Flags or DB_OBJ_FLAG_CLOUD;
        FObjFlags[ChildIdx] := Flags;
        FObjEndOfFile[ChildIdx] := Entries[I].EndOfFile;
        FObjAllocSize[ChildIdx] := Entries[I].AllocationSize;
        FObjLastWriteUtc[ChildIdx] := Entries[I].LastWriteTimeUtc;
        if Entries[I].IsDirectory then
          EnsureDirMetaLocked(ChildIdx);
        NameId := GetOrAddNameLocked(Entries[I].Name, True);
        EdgeKey := (UInt64(ChildIdx) shl 32) or UInt64(NameId);
        if ExistingEdges.TryGetValue(EdgeKey, E) then
        begin
          FEdgeState[E] := Byte(Ord(esAuthoritative));
        end
        else
        begin
          E := FEdgeCount;
          Inc(FEdgeCount);
          EnsureEdgeCap(FEdgeCount);
          FEdgeParentObj[E] := DirIdx;
          FEdgeChildObj[E] := ChildIdx;
          FEdgeNameId[E] := NameId;
          FEdgeState[E] := Byte(Ord(esAuthoritative));
          FEdgeNextSibling[E] := FDirMetas[MetaIdx - 1].FirstChildEdge;
          FDirMetas[MetaIdx - 1].FirstChildEdge := E;
          FEdgeNextObjEdge[E] := FObjFirstEdge[ChildIdx];
          FObjFirstEdge[ChildIdx] := E;
          ExistingEdges.Add(EdgeKey, E);
        end;
        SeenEdges.AddOrSetValue(E, 1);
      end;
      // Prune stale provisional edges under this parent directory.
      E := FDirMetas[MetaIdx - 1].FirstChildEdge;
      while E <> DB_INVALID_IDX do
      begin
        if ((FEdgeState[E] and DB_EDGE_DELETED) = 0) and
           (TDbFsEdgeState(FEdgeState[E] and DB_EDGE_STATE_MASK) = esProvisional) and
           (not SeenEdges.ContainsKey(E)) then
          FEdgeState[E] := FEdgeState[E] or DB_EDGE_DELETED;
        E := FEdgeNextSibling[E];
      end;
      Inc(FDirMetas[MetaIdx - 1].DirVersion);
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
    Result.ObjectCount := FObjCount;
    Result.EdgeCount := FEdgeCount;
    Result.FailedDirCount := UInt64(FFailedDirs.Count);
    Result.HasDirtyMeta := FHasDirtyMeta;
  finally
    UnlockShared;
  end;
end;

function TDbVolumeIndexEngine.Search(const Req: TDbFsSearchRequest;
  const Caller: TDbCallerVisContext;
  const Checker: IDbVisibilityChecker): TDbFsSearchResult;
type
  TCand = record
    ObjIdx: UInt32;
    EdgeIdx: UInt32;
    ParentObj: UInt32;
    NameId: UInt32;
    Score: Integer;
    MatchKind: Integer;
    IsDir: Boolean;
    IsAuth: Boolean;
    MetaAvail: Boolean;
    EndOfFile: UInt64;
    AllocSize: UInt64;
    LastWriteUtc: UInt64;
    Attrs: DWORD;
    NameSort: string;
  end;
var
  LQueryLower: string;
  LLimit, LMaxChecks, LChecksDone, I, Collected: Integer;
  LDeadline: UInt64;
  LRootObj, E, ChildObj, PObj: UInt32;
  LIsSkeleton: Boolean;
  LCands: TList<TCand>;
  C: TCand;
  LScratch: TDbPinyinScratch;
  LName: string;
  LPyKind: TDbPinyinMatchKind;
  LChainIds: TArray<TDbFileId128>;
  LChainNames: TArray<string>;
  LFullPath, LTextPath, LB64: string;
  LEnc: TDbFsNameEncoding;
  LItem: TDbFsSearchItem;
  LItems: TList<TDbFsSearchItem>;
  LVis: TDbVisibilityCheckResult;
  LRetryEx, LQueryIsAscii: Boolean;
  LNameScore: TArray<SmallInt>;
  LNamePyKind: TArray<Byte>;
  LQBytes: TBytes;
  LNId, LOff, LNextOff: UInt32;
  LNameLen, LQLen, J, K: Integer;
  LB: Byte;
  LAsciiHit: Boolean;
begin
  Result := System.Default(TDbFsSearchResult);
  Result.Backend := fbIndexService;
  LLimit := Req.Limit;
  if LLimit <= 0 then
    LLimit := DB_FS_INDEX_DEFAULT_LIMIT;
  if LLimit > DB_FS_INDEX_MAX_LIMIT then
    LLimit := DB_FS_INDEX_MAX_LIMIT;
  LMaxChecks := Req.MaxAuthChecks;
  if LMaxChecks <= 0 then
    LMaxChecks := DB_FS_INDEX_DEFAULT_MAX_AUTH_CHECKS;
  if Req.AuthDeadlineMs > 0 then
    LDeadline := GetTickCount64 + UInt64(Req.AuthDeadlineMs)
  else
    LDeadline := GetTickCount64 + UInt64(DB_FS_INDEX_DEFAULT_AUTH_DEADLINE_MS);

  LQueryLower := LowerCase(Trim(Req.Query));
  LCands := TList<TCand>.Create;
  LItems := TList<TDbFsSearchItem>.Create;
  try
    // Phase 1: short shared lock to collect candidate edges (no ACL I/O!).
    LockShared;
    try
      Result.Generation := FGeneration;
      if FVolumeState = vsUnavailable then
      begin
        Result.ErrorReason := erVolumeUnavailable;
        Result.ErrorMessage := 'Volume index unavailable';
        Exit;
      end;
      LIsSkeleton := (FVolumeState = vsBuildingSkeleton);
      if LIsSkeleton and (not Req.AllowSkeletonPreview) then
      begin
        Result.ErrorReason := erVolumeUnavailable;
        Result.ErrorMessage := 'Volume skeleton preview disabled';
        Exit;
      end;
      if LIsSkeleton then
        Include(Result.CompletenessReasons, crSkeletonOnly);
      if FHasDirtyMeta then
        Include(Result.CompletenessReasons, crMetadataDirty);

      LRootObj := ResolvePathLocked(Req.RootPath);
      if (Req.RootPath <> '') and (LRootObj = DB_INVALID_IDX) then
      begin
        Result.Ok := True;
        Exit;
      end;

      // Pre-match unique NameIds once (eliminates repeated UTF-8 decode & pinyin DP on duplicate names).
      SetLength(LNameScore, FNameCount);
      SetLength(LNamePyKind, FNameCount);
      LQueryIsAscii := True;
      LQLen := Length(LQueryLower);
      SetLength(LQBytes, LQLen);
      for J := 1 to LQLen do
      begin
        if Ord(LQueryLower[J]) >= $80 then
        begin
          LQueryIsAscii := False;
          Break;
        end;
        LQBytes[J - 1] := Byte(Ord(LQueryLower[J]));
      end;

      LScratch := System.Default(TDbPinyinScratch);
      if (LQLen > 0) and (FNameCount > 0) then
      begin
        for LNId := 0 to FNameCount - 1 do
        begin
          LOff := FNameOffsets[LNId];
          LNextOff := FNameOffsets[LNId + 1];
          LNameLen := Integer(LNextOff - LOff);
          if LQueryIsAscii and (LNameLen > 0) and (not FSurrogateNames.ContainsKey(LNId)) then
          begin
            LAsciiHit := False;
            if LNameLen >= LQLen then
              for J := 0 to LNameLen - LQLen do
              begin
                LAsciiHit := True;
                for K := 0 to LQLen - 1 do
                begin
                  LB := FNameArena[LOff + UInt32(J + K)];
                  if (LB >= 65) and (LB <= 90) then
                    LB := LB + 32;
                  if LB <> LQBytes[K] then
                  begin
                    LAsciiHit := False;
                    Break;
                  end;
                end;
                if LAsciiHit then
                  Break;
              end;
            if LAsciiHit then
            begin
              if LNameLen = LQLen then
                LNameScore[LNId] := 100
              else
                LNameScore[LNId] := 60;
            end
            else if Req.UsePinyin and FPinyinPool.HasEntry(LNId) and
                    FPinyinPool.MatchNameId(LNId, LQueryLower, LScratch, LPyKind) then
            begin
              LNamePyKind[LNId] := Byte(Ord(LPyKind));
              LNameScore[LNId] := SmallInt(30 + Ord(LPyKind) * 5);
            end;
          end
          else
          begin
            LName := GetNameLocked(LNId);
            if SameText(LName, Req.Query) then
              LNameScore[LNId] := 100
            else if ContainsAsciiCI(LName, LQueryLower) then
              LNameScore[LNId] := 60
            else if Req.UsePinyin and FPinyinPool.HasEntry(LNId) and
                    FPinyinPool.MatchNameId(LNId, LQueryLower, LScratch, LPyKind) then
            begin
              LNamePyKind[LNId] := Byte(Ord(LPyKind));
              LNameScore[LNId] := SmallInt(30 + Ord(LPyKind) * 5);
            end;
          end;
        end;
      end;

      for E := 0 to FEdgeCount - 1 do
      begin
        if (FEdgeState[E] and DB_EDGE_DELETED) <> 0 then
          Continue;
        C.IsAuth := (TDbFsEdgeState(FEdgeState[E] and DB_EDGE_STATE_MASK) = esAuthoritative);
        if (not C.IsAuth) and (not Req.AllowSkeletonPreview) then
          Continue;
        C.NameId := FEdgeNameId[E];
        if LQLen = 0 then
        begin
          C.Score := 10;
          C.MatchKind := 0;
        end
        else
        begin
          C.Score := LNameScore[C.NameId];
          if C.Score = 0 then
            Continue;
          C.MatchKind := LNamePyKind[C.NameId];
        end;
        ChildObj := FEdgeChildObj[E];
        PObj := FEdgeParentObj[E];
        C.IsDir := (FObjFlags[ChildObj] and DB_OBJ_FLAG_DIR) <> 0;
        if (C.IsDir and (not Req.IncludeDirs)) or ((not C.IsDir) and (not Req.IncludeFiles)) then
          Continue;
        if (LRootObj <> DB_INVALID_IDX) and
           ((ChildObj = LRootObj) or (not IsAncestorLocked(LRootObj, ChildObj))) then
          Continue;

        C.ObjIdx := ChildObj;
        C.EdgeIdx := E;
        C.ParentObj := PObj;
        C.Attrs := FObjAttrs[ChildObj];
        C.MetaAvail := C.IsAuth and (GetObjMetaStateLocked(ChildObj) in [msHydrated, msDirty]);
        if C.MetaAvail then
        begin
          C.EndOfFile := FObjEndOfFile[ChildObj];
          C.AllocSize := FObjAllocSize[ChildObj];
          C.LastWriteUtc := FObjLastWriteUtc[ChildObj];
        end
        else
        begin
          C.EndOfFile := 0;
          C.AllocSize := 0;
          C.LastWriteUtc := 0;
        end;
        C.NameSort := LowerCase(GetNameLocked(C.NameId));
        LCands.Add(C);
      end;
    finally
      UnlockShared;
    end;

    // Sort candidates strictly according to requested sort order.
    LCands.Sort(TComparer<TCand>.Construct(
      function(const A, B: TCand): Integer
      begin
        case Req.Sort of
          ssNameAsc:
            Result := CompareStr(A.NameSort, B.NameSort);
          ssSizeDesc:
            if A.EndOfFile > B.EndOfFile then Result := -1
            else if A.EndOfFile < B.EndOfFile then Result := 1
            else Result := CompareStr(A.NameSort, B.NameSort);
          ssMtimeDesc:
            if A.LastWriteUtc > B.LastWriteUtc then Result := -1
            else if A.LastWriteUtc < B.LastWriteUtc then Result := 1
            else Result := CompareStr(A.NameSort, B.NameSort);
        else
          Result := B.Score - A.Score;
          if Result = 0 then
            Result := CompareStr(A.NameSort, B.NameSort);
        end;
      end));

    // Phase 2: lazy ACL verification strictly outside SRWLOCK, stopping at Limit+1.
    LChecksDone := 0;
    Collected := 0;
    for I := 0 to LCands.Count - 1 do
    begin
      if (LChecksDone >= LMaxChecks) or (GetTickCount64 >= LDeadline) then
      begin
        Result.TruncatedByBudget := True;
        Include(Result.CompletenessReasons, crBudgetTruncated);
        Break;
      end;
      C := LCands[I];
      LockShared;
      try
        if not BuildChainFromObjLocked(C.ParentObj, LChainIds, LChainNames, LFullPath) then
          Continue;
        LName := GetNameLocked(C.NameId);
        LFullPath := JoinWinPath(LFullPath, LName);
      finally
        UnlockShared;
      end;
      Inc(LChecksDone);
      LVis := CheckDirVisWithRetry(Checker, Caller, LChainIds, LChainNames, True, LRetryEx);
      if LRetryEx then
        Include(Result.CompletenessReasons, crAuthRetryExhausted);
      if LVis <> vrAllowed then
        Continue;

      Inc(Collected);
      if Collected > LLimit then
      begin
        Result.HasMore := True;
        Break;
      end;

      LItem := System.Default(TDbFsSearchItem);
      LItem.VolumeGuid := FVolumeGuid;
      LockShared;
      try
        LItem.FileId := GetObjFileIdLocked(C.ObjIdx);
        LItem.ParentFileId := GetObjFileIdLocked(C.ParentObj);
      finally
        UnlockShared;
      end;
      EncodePathLossless(LFullPath, Req.SupportsUtf16B64, LTextPath, LB64, LEnc,
        Result.CompletenessReasons);
      LItem.Name := LName;
      if LEnc = neUtf16LeB64 then
      begin
        LItem.Name := '';
        LItem.Path := '';
        LItem.PathUtf16B64 := LB64;
      end
      else
        LItem.Path := LTextPath;
      LItem.NameEncoding := LEnc;
      LItem.IsDir := C.IsDir;
      LItem.IsReparsePoint := (C.Attrs and FILE_ATTRIBUTE_REPARSE_POINT) <> 0;
      LItem.IsCloudPlaceholder := IsCloudPlaceholderAttrs(C.Attrs);
      LItem.Attributes := C.Attrs;
      LItem.Authoritative := C.IsAuth and (not LIsSkeleton);
      LItem.MetaAvailable := C.MetaAvail;
      LItem.EndOfFile := C.EndOfFile;
      LItem.AllocationSize := C.AllocSize;
      LItem.LastWriteTimeUtc := C.LastWriteUtc;
      LItem.MatchScore := C.Score;
      LItem.MatchKind := C.MatchKind;
      LItems.Add(LItem);
    end;

    Result.Items := LItems.ToArray;
    Result.SafeForReconcile := ComputeSafeForReconcile(not Result.TruncatedByBudget,
      True, True, Result.CompletenessReasons);
    Result.Ok := True;
  finally
    LItems.Free;
    LCands.Free;
  end;
end;

function TDbVolumeIndexEngine.ScanTree(const Req: TDbFsScanTreeRequest;
  const Caller: TDbCallerVisContext; const Checker: IDbVisibilityChecker;
  const OnBatch: TDbFsScanTreeBatchCallback): TDbFsScanTreeResult;
type
  TChildSnap = record
    FileId: TDbFileId128;
    Name: string;
    IsDir: Boolean;
    IsReparse: Boolean;
    IsCloud: Boolean;
    Attrs: DWORD;
    EndOfFile: UInt64;
    AllocSize: UInt64;
    LastWriteUtc: UInt64;
    MetaAvail: Boolean;
  end;
var
  LEpoch: string;
  LStartSeq: UInt64;
  LRootId, LCurDirId: TDbFileId128;
  LStack: TList<TDbFileId128>;
  LChildren: TArray<TChildSnap>;
  LBatch: TList<TDbFsTreeItem>;
  LDirIdx, LMetaIdx, LVer1, LVer2, E, CIdx: UInt32;
  LAttempt, I: Integer;
  LDirPath, LItemPath, LTextPath, LB64: string;
  LChainIds: TArray<TDbFileId128>;
  LChainNames: TArray<string>;
  LVis: TDbVisibilityCheckResult;
  LRetryEx, LInRing, LRootUnchanged, LCancelled: Boolean;
  LChild: TChildSnap;
  LTreeItem: TDbFsTreeItem;
  LEnc: TDbFsNameEncoding;
begin
  Result := System.Default(TDbFsScanTreeResult);
  Result.Backend := fbIndexService;
  LStack := TList<TDbFileId128>.Create;
  LBatch := TList<TDbFsTreeItem>.Create;
  try
    // Step 1: atomically snapshot epoch, StartSeq, and RootFileId128.
    LockShared;
    try
      Result.Generation := FGeneration;
      if FVolumeState = vsBuildingSkeleton then
      begin
        Include(Result.CompletenessReasons, crSkeletonOnly);
        Result.ErrorReason := erVolumeUnavailable;
        Result.ErrorMessage := 'Skeleton-only volume cannot serve scan_tree';
        Exit;
      end;
      if FVolumeState = vsUnavailable then
      begin
        Result.ErrorReason := erVolumeUnavailable;
        Exit;
      end;
      if FHasDirtyMeta then
        Include(Result.CompletenessReasons, crMetadataDirty);
      LDirIdx := ResolvePathLocked(Req.RootPath);
      if LDirIdx = DB_INVALID_IDX then
      begin
        Result.ErrorReason := erVolumeUnavailable;
        Result.ErrorMessage := 'Root path not found in index';
        Exit;
      end;
      LEpoch := FEpochGuid;
      LStartSeq := FHeadSeq;
      LRootId := GetObjFileIdLocked(LDirIdx);
    finally
      UnlockShared;
    end;

    LStack.Add(LRootId);
    LCancelled := False;
    while (LStack.Count > 0) and (not LCancelled) do
    begin
      LCurDirId := LStack[LStack.Count - 1];
      LStack.Delete(LStack.Count - 1);

      // Step 2: dir-versioned copy of direct children (never hold array index across lock!).
      LChildren := nil;
      for LAttempt := 1 to DB_FS_INDEX_MAX_DIR_RETRIES do
      begin
        LockShared;
        try
          LDirIdx := FindObjIdxLocked(LCurDirId);
          if LDirIdx = DB_INVALID_IDX then
          begin
            LChildren := nil;
            Break;
          end;
          if FFailedDirs.ContainsKey(LCurDirId) then
            Include(Result.CompletenessReasons, crPartialIo);
          LMetaIdx := FObjDirMetaIdx[LDirIdx];
          if LMetaIdx = 0 then
            Break;
          LVer1 := FDirMetas[LMetaIdx - 1].DirVersion;
          BuildChainFromObjLocked(LDirIdx, LChainIds, LChainNames, LDirPath);
          SetLength(LChildren, 0);
          E := FDirMetas[LMetaIdx - 1].FirstChildEdge;
          while E <> DB_INVALID_IDX do
          begin
            if ((FEdgeState[E] and DB_EDGE_DELETED) = 0) and
               (TDbFsEdgeState(FEdgeState[E] and DB_EDGE_STATE_MASK) = esAuthoritative) then
            begin
              CIdx := FEdgeChildObj[E];
              LChild.FileId := GetObjFileIdLocked(CIdx);
              LChild.Name := GetNameLocked(FEdgeNameId[E]);
              LChild.IsDir := (FObjFlags[CIdx] and DB_OBJ_FLAG_DIR) <> 0;
              LChild.IsReparse := (FObjFlags[CIdx] and DB_OBJ_FLAG_REPARSE) <> 0;
              LChild.IsCloud := (FObjFlags[CIdx] and DB_OBJ_FLAG_CLOUD) <> 0;
              LChild.Attrs := FObjAttrs[CIdx];
              LChild.MetaAvail := GetObjMetaStateLocked(CIdx) in [msHydrated, msDirty];
              LChild.EndOfFile := FObjEndOfFile[CIdx];
              LChild.AllocSize := FObjAllocSize[CIdx];
              LChild.LastWriteUtc := FObjLastWriteUtc[CIdx];
              I := Length(LChildren);
              SetLength(LChildren, I + 1);
              LChildren[I] := LChild;
            end;
            E := FEdgeNextSibling[E];
          end;
          LVer2 := FDirMetas[LMetaIdx - 1].DirVersion;
        finally
          UnlockShared;
        end;
        if LVer1 = LVer2 then
          Break;
        if LAttempt = DB_FS_INDEX_MAX_DIR_RETRIES then
          Include(Result.CompletenessReasons, crDirRetryExhausted);
      end;

      if Length(LChainIds) = 0 then
        Continue;

      // Step 3: ACL verification strictly outside SRWLOCK.
      LVis := CheckDirVisWithRetry(Checker, Caller, LChainIds, LChainNames, True, LRetryEx);
      if LRetryEx then
        Include(Result.CompletenessReasons, crAuthRetryExhausted);
      if LVis <> vrAllowed then
      begin
        if LVis = vrError then
          Include(Result.CompletenessReasons, crPartialIo);
        Continue;
      end;

      // Deterministic order by FileId128.
      TArray.Sort<TChildSnap>(LChildren, TComparer<TChildSnap>.Construct(
        function(const A, B: TChildSnap): Integer
        begin
          Result := A.FileId.CompareTo(B.FileId);
        end));

      LBatch.Clear;
      for I := 0 to High(LChildren) do
      begin
        LChild := LChildren[I];
        if LChild.IsDir and (not LChild.IsReparse) then
          LStack.Add(LChild.FileId);
        if (LChild.IsDir and (not Req.IncludeDirs)) or
           ((not LChild.IsDir) and (not Req.IncludeFiles)) then
          Continue;
        LItemPath := JoinWinPath(LDirPath, LChild.Name);
        EncodePathLossless(LItemPath, Req.SupportsUtf16B64, LTextPath, LB64, LEnc,
          Result.CompletenessReasons);
        LTreeItem := System.Default(TDbFsTreeItem);
        LTreeItem.FileId := LChild.FileId;
        LTreeItem.ParentFileId := LCurDirId;
        if LEnc = neUtf16LeB64 then
        begin
          LTreeItem.Name := '';
          LTreeItem.RelativePath := '';
          LTreeItem.PathUtf16B64 := LB64;
        end
        else
        begin
          LTreeItem.Name := LChild.Name;
          LTreeItem.RelativePath := LTextPath;
        end;
        LTreeItem.NameEncoding := LEnc;
        LTreeItem.IsDir := LChild.IsDir;
        LTreeItem.IsReparsePoint := LChild.IsReparse;
        LTreeItem.IsCloudPlaceholder := LChild.IsCloud;
        LTreeItem.Attributes := LChild.Attrs;
        LTreeItem.EndOfFile := LChild.EndOfFile;
        LTreeItem.AllocationSize := LChild.AllocSize;
        LTreeItem.LastWriteTimeUtc := LChild.LastWriteUtc;
        LTreeItem.MetaAvailable := LChild.MetaAvail;
        LBatch.Add(LTreeItem);
        Inc(Result.ItemCount);
        if LBatch.Count >= 256 then
        begin
          if Assigned(OnBatch) and (not OnBatch(LBatch.ToArray)) then
          begin
            LCancelled := True;
            Include(Result.CompletenessReasons, crCancelled);
            Break;
          end;
          LBatch.Clear;
        end;
      end;
      if (not LCancelled) and (LBatch.Count > 0) and Assigned(OnBatch) then
      begin
        if not OnBatch(LBatch.ToArray) then
        begin
          LCancelled := True;
          Include(Result.CompletenessReasons, crCancelled);
        end;
      end;
    end;

    // Step 4: verify epoch, root identity, and ring window before end frame.
    LockShared;
    try
      LInRing := (LStartSeq >= RingMinSeqLocked);
      LRootUnchanged := (FEpochGuid = LEpoch) and (ResolvePathLocked(Req.RootPath) <> DB_INVALID_IDX) and
        GetObjFileIdLocked(ResolvePathLocked(Req.RootPath)).Equals(LRootId);
    finally
      UnlockShared;
    end;
    if not LInRing then
    begin
      Include(Result.CompletenessReasons, crRingOverflow);
      Result.ResyncRequired := True;
    end;
    if not LRootUnchanged then
    begin
      Include(Result.CompletenessReasons, crRootIdentityChanged);
      Result.ResyncRequired := True;
    end;

    Result.Complete := not LCancelled;
    Result.SafeForReconcile := ComputeSafeForReconcile(Result.Complete, LInRing,
      LRootUnchanged, Result.CompletenessReasons);
    Result.Cursor.VolumeGuid := FVolumeGuid;
    Result.Cursor.RootFileId := LRootId;
    Result.Cursor.ChangeLogEpochGuid := LEpoch;
    Result.Cursor.Seq := LStartSeq;
    Result.Cursor.CallerVisibilityContextId := Caller.ContextId;
    Result.Cursor.PolicyDigest := Req.PolicyDigest;
    Result.Ok := True;
  finally
    LBatch.Free;
    LStack.Free;
  end;
end;

function TDbVolumeIndexEngine.ComputeReconcileScope(
  const RootId, OldParentId, NewParentId: TDbFileId128;
  out NeedsFullResync: Boolean): TArray<string>;
var
  RootIdx: UInt32;

  function NearestVerifiableParent(const PId: TDbFileId128): string;
  var
    Cur, E, Depth: UInt32;
    Ids: TArray<TDbFileId128>;
    Names: TArray<string>;
    Full: string;
    Found: Boolean;
  begin
    Result := '';
    if PId.IsZero then
      Exit;
    Cur := FindObjIdxLocked(PId);
    Depth := 0;
    while (Cur <> DB_INVALID_IDX) and (Depth < 64) do
    begin
      if IsAncestorLocked(RootIdx, Cur) then
      begin
        if BuildChainFromObjLocked(Cur, Ids, Names, Full) then
          Exit(Full);
      end;
      E := FObjFirstEdge[Cur];
      Found := False;
      while E <> DB_INVALID_IDX do
      begin
        if (FEdgeState[E] and DB_EDGE_DELETED) = 0 then
        begin
          Cur := FEdgeParentObj[E];
          Found := True;
          Break;
        end;
        E := FEdgeNextObjEdge[E];
      end;
      if not Found then
        Break;
      Inc(Depth);
    end;
  end;

var
  OldScope, NewScope: string;
begin
  Result := nil;
  NeedsFullResync := False;
  LockShared;
  try
    RootIdx := FindObjIdxLocked(RootId);
    if RootIdx = DB_INVALID_IDX then
    begin
      NeedsFullResync := True;
      Exit;
    end;
    OldScope := NearestVerifiableParent(OldParentId);
    NewScope := NearestVerifiableParent(NewParentId);
    AddUniqueStr(Result, OldScope);
    AddUniqueStr(Result, NewScope);
    if Length(Result) = 0 then
      NeedsFullResync := True;
  finally
    UnlockShared;
  end;
end;

function TDbVolumeIndexEngine.Changes(const Req: TDbFsChangesRequest;
  const Caller: TDbCallerVisContext;
  const Checker: IDbVisibilityChecker): TDbFsChangesResult;
var
  LEndSeq, LMinSeq, S: UInt64;
  LRootIdx: UInt32;
  LRootId: TDbFileId128;
  LBatch: TList<TDbChangeRingEntry>;
  LEvents: TList<TDbFsChangeEvent>;
  Entry: TDbChangeRingEntry;
  Ev: TDbFsChangeEvent;
  LScopes, LAllScopes: TArray<string>;
  LNeedsResync, LRetryEx: Boolean;
  LOldIds, LNewIds: TArray<TDbFileId128>;
  LOldNames, LNewNames: TArray<string>;
  LOldPath, LNewPath, LText, LB64: string;
  LEnc: TDbFsNameEncoding;
  I, J: Integer;
begin
  Result := System.Default(TDbFsChangesResult);
  Result.Backend := fbIndexService;
  LBatch := TList<TDbChangeRingEntry>.Create;
  LEvents := TList<TDbFsChangeEvent>.Create;
  try
    LockShared;
    try
      Result.Generation := FGeneration;
      // Strict cursor binding validation (including post-restart new EpochGuid).
      if (Req.Cursor.ChangeLogEpochGuid = '') or
         (Req.Cursor.ChangeLogEpochGuid <> FEpochGuid) or
         (Req.Cursor.VolumeGuid <> FVolumeGuid) or
         (Req.Cursor.CallerVisibilityContextId <> Caller.ContextId) or
         (Req.Cursor.PolicyDigest <> Caller.PolicyDigest) then
      begin
        Result.ResyncRequired := True;
        Result.ErrorReason := erResyncRequired;
        Result.Ok := True;
        Exit;
      end;
      LRootIdx := ResolvePathLocked(Req.RootPath);
      if LRootIdx = DB_INVALID_IDX then
      begin
        Result.RootIdentityChanged := True;
        Result.ResyncRequired := True;
        Include(Result.CompletenessReasons, crRootIdentityChanged);
        Result.Ok := True;
        Exit;
      end;
      LRootId := GetObjFileIdLocked(LRootIdx);
      if not LRootId.Equals(Req.Cursor.RootFileId) then
      begin
        Result.RootIdentityChanged := True;
        Result.ResyncRequired := True;
        Include(Result.CompletenessReasons, crRootIdentityChanged);
        Result.Ok := True;
        Exit;
      end;
      LMinSeq := RingMinSeqLocked;
      LEndSeq := FHeadSeq;
      if (Req.Cursor.Seq > LEndSeq) or (Req.Cursor.Seq < LMinSeq) then
      begin
        Result.ResyncRequired := True;
        Include(Result.CompletenessReasons, crRingOverflow);
        Result.Ok := True;
        Exit;
      end;
      // Half-open interval: (cursor.Seq, EndSeq].
      S := Req.Cursor.Seq + 1;
      while (S <= LEndSeq) and ((Req.MaxEvents <= 0) or (LBatch.Count < Req.MaxEvents)) do
      begin
        LBatch.Add(FChangeRing[Integer((S - 1) mod FRingCap)]);
        Inc(S);
      end;
      if S <= LEndSeq then
        LEndSeq := S - 1;
    finally
      UnlockShared;
    end;

    LAllScopes := nil;
    for I := 0 to LBatch.Count - 1 do
    begin
      Entry := LBatch[I];
      if Entry.Kind = ckOverflow then
      begin
        Result.ResyncRequired := True;
        Include(Result.CompletenessReasons, crRingOverflow);
        Break;
      end;
      if Entry.FileId.Equals(LRootId) and (Entry.Kind in [ckDelete, ckRenameMove]) then
      begin
        Result.RootIdentityChanged := True;
        Result.ResyncRequired := True;
        Include(Result.CompletenessReasons, crRootIdentityChanged);
        Ev := System.Default(TDbFsChangeEvent);
        Ev.Seq := Entry.Seq;
        Ev.Kind := ckRootIdentityChanged;
        Ev.FileId := Entry.FileId;
        Ev.UtcTime := Entry.UtcTime;
        LEvents.Add(Ev);
        Break;
      end;

      Ev := System.Default(TDbFsChangeEvent);
      Ev.Seq := Entry.Seq;
      Ev.Kind := Entry.Kind;
      Ev.FileId := Entry.FileId;
      Ev.OldParentFileId := Entry.OldParentFileId;
      Ev.NewParentFileId := Entry.NewParentFileId;
      Ev.UtcTime := Entry.UtcTime;

      // Verify old parent visibility outside lock; never leak hidden deleted path!
      if not Entry.OldParentFileId.IsZero then
      begin
        LockShared;
        try
          LOldIds := nil; LOldNames := nil; LOldPath := '';
          if FindObjIdxLocked(Entry.OldParentFileId) <> DB_INVALID_IDX then
            BuildChainFromObjLocked(FindObjIdxLocked(Entry.OldParentFileId),
              LOldIds, LOldNames, LOldPath);
        finally
          UnlockShared;
        end;
        if (Length(LOldIds) > 0) and
           (CheckDirVisWithRetry(Checker, Caller, LOldIds, LOldNames, True, LRetryEx) = vrAllowed) then
        begin
          Ev.VisibleOld := True;
          EncodePathLossless(Entry.OldPath, Req.SupportsUtf16B64, LText, LB64, LEnc,
            Result.CompletenessReasons);
          if LEnc = neUtf16LeB64 then
          begin
            Ev.OldPathUtf16B64 := LB64;
            Ev.NameEncoding := neUtf16LeB64;
          end
          else
            Ev.OldPath := LText;
        end
        else
          Ev.VisibleOld := False;
      end;

      if not Entry.NewParentFileId.IsZero then
      begin
        LockShared;
        try
          LNewIds := nil; LNewNames := nil; LNewPath := '';
          if FindObjIdxLocked(Entry.NewParentFileId) <> DB_INVALID_IDX then
            BuildChainFromObjLocked(FindObjIdxLocked(Entry.NewParentFileId),
              LNewIds, LNewNames, LNewPath);
        finally
          UnlockShared;
        end;
        if (Length(LNewIds) > 0) and
           (CheckDirVisWithRetry(Checker, Caller, LNewIds, LNewNames, True, LRetryEx) = vrAllowed) then
        begin
          Ev.VisibleNew := True;
          EncodePathLossless(Entry.NewPath, Req.SupportsUtf16B64, LText, LB64, LEnc,
            Result.CompletenessReasons);
          if LEnc = neUtf16LeB64 then
          begin
            Ev.NewPathUtf16B64 := LB64;
            Ev.NameEncoding := neUtf16LeB64;
          end
          else
            Ev.NewPath := LText;
        end
        else
          Ev.VisibleNew := False;
      end;

      // Compute minimal verifiable parent reconcile_scopes (never old deleted dir!).
      LScopes := ComputeReconcileScope(LRootId, Entry.OldParentFileId,
        Entry.NewParentFileId, LNeedsResync);
      if LNeedsResync then
      begin
        Result.ResyncRequired := True;
        Break;
      end;
      for J := 0 to High(LScopes) do
        AddUniqueStr(LAllScopes, LScopes[J]);
      if Ev.VisibleOld or Ev.VisibleNew then
        LEvents.Add(Ev);
    end;

    Result.Events := LEvents.ToArray;
    Result.ReconcileScopes := LAllScopes;
    // Always advance cursor to EndSeq even when 0 visible events occurred.
    Result.Cursor := Req.Cursor;
    Result.Cursor.Seq := LEndSeq;
    Result.SafeForReconcile := ComputeSafeForReconcile(not Result.ResyncRequired,
      not (crRingOverflow in Result.CompletenessReasons),
      not Result.RootIdentityChanged, Result.CompletenessReasons);
    Result.Ok := True;
  finally
    LEvents.Free;
    LBatch.Free;
  end;
end;

function TDbVolumeIndexEngine.Stats(const Req: TDbFsStatsRequest;
  const Caller: TDbCallerVisContext;
  const Checker: IDbVisibilityChecker): TDbFsStatsResult;
type
  TStatEdge = record
    ObjIdx: UInt32;
    ParentObj: UInt32;
    NameId: UInt32;
    IsDir: Boolean;
    IsCloud: Boolean;
    EndOfFile: UInt64;
    AllocSize: UInt64;
    Attrs: DWORD;
    LastWriteUtc: UInt64;
    ExternalParents: TArray<UInt32>;
    ExternalEdgeIds: TArray<UInt32>;
  end;
var
  LRootObj, E, OE, ChildObj, PObj: UInt32;
  LEdges: TList<TStatEdge>;
  SeenObjs: TDictionary<UInt32, Byte>;
  SeenExtObjs: TDictionary<UInt32, Byte>;
  SeenExtEdges: TDictionary<UInt32, Byte>;
  SizeMap: TDictionary<UInt64, TDbFsSizeGroup>;
  SE: TStatEdge;
  LIds: TArray<TDbFileId128>;
  LNames: TArray<string>;
  LPath, LText, LB64: string;
  LRetryEx, AllExtKnown: Boolean;
  I, J: Integer;
  LVis: TDbVisibilityCheckResult;
  LTop: TList<TDbFsTreeItem>;
  LItem: TDbFsTreeItem;
  LEnc: TDbFsNameEncoding;
  LGroup: TDbFsSizeGroup;
  Pair: TPair<UInt64, TDbFsSizeGroup>;
  LGroups: TList<TDbFsSizeGroup>;
  ExtArr: TList<UInt32>;
  ExtEdgeArr: TList<UInt32>;
begin
  Result := System.Default(TDbFsStatsResult);
  Result.Backend := fbIndexService;
  Result.Kind := Req.Kind;
  LEdges := TList<TStatEdge>.Create;
  SeenObjs := TDictionary<UInt32, Byte>.Create;
  SeenExtObjs := TDictionary<UInt32, Byte>.Create;
  SeenExtEdges := TDictionary<UInt32, Byte>.Create;
  SizeMap := TDictionary<UInt64, TDbFsSizeGroup>.Create;
  LTop := TList<TDbFsTreeItem>.Create;
  LGroups := TList<TDbFsSizeGroup>.Create;
  ExtArr := TList<UInt32>.Create;
  ExtEdgeArr := TList<UInt32>.Create;
  try
    LockShared;
    try
      Result.Generation := FGeneration;
      if FVolumeState = vsBuildingSkeleton then
      begin
        Include(Result.CompletenessReasons, crSkeletonOnly);
        Result.ErrorReason := erVolumeUnavailable;
        Exit;
      end;
      if FHasDirtyMeta then
        Include(Result.CompletenessReasons, crMetadataDirty);
      LRootObj := ResolvePathLocked(Req.RootPath);
      if LRootObj = DB_INVALID_IDX then
      begin
        Result.ErrorReason := erVolumeUnavailable;
        Exit;
      end;
      for E := 0 to FEdgeCount - 1 do
      begin
        if ((FEdgeState[E] and DB_EDGE_DELETED) <> 0) or
           (TDbFsEdgeState(FEdgeState[E] and DB_EDGE_STATE_MASK) <> esAuthoritative) then
          Continue;
        PObj := FEdgeParentObj[E];
        if not IsAncestorLocked(LRootObj, PObj) then
          Continue;
        ChildObj := FEdgeChildObj[E];
        SE := System.Default(TStatEdge);
        SE.ObjIdx := ChildObj;
        SE.ParentObj := PObj;
        SE.NameId := FEdgeNameId[E];
        SE.IsDir := (FObjFlags[ChildObj] and DB_OBJ_FLAG_DIR) <> 0;
        SE.IsCloud := (FObjFlags[ChildObj] and DB_OBJ_FLAG_CLOUD) <> 0;
        SE.EndOfFile := FObjEndOfFile[ChildObj];
        SE.AllocSize := FObjAllocSize[ChildObj];
        SE.Attrs := FObjAttrs[ChildObj];
        SE.LastWriteUtc := FObjLastWriteUtc[ChildObj];
        // Collect external hardlink parents (if any) outside query scope.
        ExtArr.Clear;
        ExtEdgeArr.Clear;
        OE := FObjFirstEdge[ChildObj];
        while OE <> DB_INVALID_IDX do
        begin
          if ((FEdgeState[OE] and DB_EDGE_DELETED) = 0) and
             (OE <> E) and (not IsAncestorLocked(LRootObj, FEdgeParentObj[OE])) then
          begin
            ExtArr.Add(FEdgeParentObj[OE]);
            ExtEdgeArr.Add(OE);
          end;
          OE := FEdgeNextObjEdge[OE];
        end;
        SE.ExternalParents := ExtArr.ToArray;
        SE.ExternalEdgeIds := ExtEdgeArr.ToArray;
        LEdges.Add(SE);
      end;
    finally
      UnlockShared;
    end;

    AllExtKnown := True;
    for I := 0 to LEdges.Count - 1 do
    begin
      SE := LEdges[I];
      LockShared;
      try
        BuildChainFromObjLocked(SE.ParentObj, LIds, LNames, LPath);
        LPath := JoinWinPath(LPath, GetNameLocked(SE.NameId));
      finally
        UnlockShared;
      end;
      LVis := CheckDirVisWithRetry(Checker, Caller, LIds, LNames, True, LRetryEx);
      if LRetryEx then
        Include(Result.CompletenessReasons, crAuthRetryExhausted);
      if LVis <> vrAllowed then
      begin
        if SE.IsDir then
          Inc(Result.DeniedDirCount);
        Continue;
      end;
      if SE.IsDir then
      begin
        Inc(Result.DirCount);
        Continue;
      end;
      Inc(Result.FileCount);
      Inc(Result.PathLogicalBytes, SE.EndOfFile);
      if SE.IsCloud then
        Inc(Result.CloudPlaceholderBytes, SE.EndOfFile);
      if not SeenObjs.ContainsKey(SE.ObjIdx) then
      begin
        SeenObjs.Add(SE.ObjIdx, 1);
        Inc(Result.UniqueAllocatedBytes, SE.AllocSize);
      end;
      // Caller-visible external hardlinks only (dedup by external edge ID).
      for J := 0 to High(SE.ExternalParents) do
      begin
        if SeenExtEdges.ContainsKey(SE.ExternalEdgeIds[J]) then
          Continue;
        LockShared;
        try
          BuildChainFromObjLocked(SE.ExternalParents[J], LIds, LNames, LPath);
        finally
          UnlockShared;
        end;
        LVis := CheckDirVisWithRetry(Checker, Caller, LIds, LNames, True, LRetryEx);
        if LVis = vrAllowed then
        begin
          SeenExtEdges.Add(SE.ExternalEdgeIds[J], 1);
          Inc(Result.VisibleExternalHardlinkCount);
          if not SeenExtObjs.ContainsKey(SE.ObjIdx) then
          begin
            SeenExtObjs.Add(SE.ObjIdx, 1);
            Inc(Result.VisibleExternalHardlinkBytes, SE.AllocSize);
          end;
        end
        else if LVis = vrError then
          AllExtKnown := False;
      end;

      if Req.Kind = skTopFiles then
      begin
        LItem := System.Default(TDbFsTreeItem);
        EncodePathLossless(LPath, Req.SupportsUtf16B64, LText, LB64, LEnc,
          Result.CompletenessReasons);
        if LEnc = neUtf16LeB64 then
          LItem.PathUtf16B64 := LB64
        else
          LItem.RelativePath := LText;
        LItem.NameEncoding := LEnc;
        LItem.EndOfFile := SE.EndOfFile;
        LItem.AllocationSize := SE.AllocSize;
        LItem.LastWriteTimeUtc := SE.LastWriteUtc;
        LItem.MetaAvailable := True;
        LTop.Add(LItem);
      end
      else if (Req.Kind = skSizeGroups) and (SE.EndOfFile >= Req.MinSizeBytes) then
      begin
        if not SizeMap.TryGetValue(SE.EndOfFile, LGroup) then
        begin
          LGroup := System.Default(TDbFsSizeGroup);
          LGroup.SizeBytes := SE.EndOfFile;
        end;
        Inc(LGroup.FileCount);
        if Length(LGroup.SamplePaths) < 5 then
          AddUniqueStr(LGroup.SamplePaths, LPath);
        SizeMap.AddOrSetValue(SE.EndOfFile, LGroup);
      end;
    end;

    Result.VisibleExternalHardlinkKnown := AllExtKnown;
    if Req.Kind = skTopFiles then
    begin
      LTop.Sort(TComparer<TDbFsTreeItem>.Construct(
        function(const A, B: TDbFsTreeItem): Integer
        begin
          if A.EndOfFile > B.EndOfFile then Result := -1
          else if A.EndOfFile < B.EndOfFile then Result := 1
          else Result := 0;
        end));
      if (Req.TopLimit > 0) and (LTop.Count > Req.TopLimit) then
        LTop.Count := Req.TopLimit;
      Result.TopFiles := LTop.ToArray;
    end
    else if Req.Kind = skSizeGroups then
    begin
      for Pair in SizeMap do
        if Pair.Value.FileCount >= 2 then
          LGroups.Add(Pair.Value);
      Result.SizeGroups := LGroups.ToArray;
    end;
    Result.SafeForReconcile := ComputeSafeForReconcile(True, True, True,
      Result.CompletenessReasons);
    Result.Ok := True;
  finally
    ExtEdgeArr.Free;
    ExtArr.Free;
    LGroups.Free;
    LTop.Free;
    SizeMap.Free;
    SeenExtEdges.Free;
    SeenExtObjs.Free;
    SeenObjs.Free;
    LEdges.Free;
  end;
end;

{ Snapshot export/import }

function TDbVolumeIndexEngine.ExportSnapshot: TDbSnapshotRawData;
var
  PairV3: TPair<UInt32, UInt64>;
  PairS: TPair<UInt32, string>;
  PairF: TPair<TDbFileId128, Byte>;
  I: Integer;
begin
  Result := System.Default(TDbSnapshotRawData);
  LockShared;
  try
    Result.VolumeGuid := FVolumeGuid;
    Result.DriveRoot := FDriveRoot;
    Result.VolumeSerial := FVolumeSerial;
    Result.AppliedJournalId := FAppliedJournalId;
    Result.AppliedUsn := FAppliedUsn;
    Result.RootFileId := FRootFileId;
    Result.ObjCount := FObjCount;
    Result.ObjFileIdLo := Copy(FObjFileIdLo, 0, FObjCount);
    Result.ObjEndOfFile := Copy(FObjEndOfFile, 0, FObjCount);
    Result.ObjAllocSize := Copy(FObjAllocSize, 0, FObjCount);
    Result.ObjLastWriteUtc := Copy(FObjLastWriteUtc, 0, FObjCount);
    Result.ObjAttrs := Copy(FObjAttrs, 0, FObjCount);
    Result.ObjFlags := Copy(FObjFlags, 0, FObjCount);
    Result.ObjFirstEdge := Copy(FObjFirstEdge, 0, FObjCount);
    Result.ObjDirMetaIdx := Copy(FObjDirMetaIdx, 0, FObjCount);
    SetLength(Result.V3HiObjIdx, FV3HiMap.Count);
    SetLength(Result.V3HiVals, FV3HiMap.Count);
    I := 0;
    for PairV3 in FV3HiMap do
    begin
      Result.V3HiObjIdx[I] := PairV3.Key;
      Result.V3HiVals[I] := PairV3.Value;
      Inc(I);
    end;
    Result.DirMetaCount := FDirMetaCount;
    Result.DirMetas := Copy(FDirMetas, 0, FDirMetaCount);
    Result.EdgeCount := FEdgeCount;
    Result.EdgeParentObj := Copy(FEdgeParentObj, 0, FEdgeCount);
    Result.EdgeChildObj := Copy(FEdgeChildObj, 0, FEdgeCount);
    Result.EdgeNameId := Copy(FEdgeNameId, 0, FEdgeCount);
    Result.EdgeNextSibling := Copy(FEdgeNextSibling, 0, FEdgeCount);
    Result.EdgeNextObjEdge := Copy(FEdgeNextObjEdge, 0, FEdgeCount);
    Result.EdgeState := Copy(FEdgeState, 0, FEdgeCount);
    Result.NameCount := FNameCount;
    Result.NameOffsets := Copy(FNameOffsets, 0, FNameCount + 1);
    Result.NameArena := Copy(FNameArena, 0, FNameArenaLen);
    SetLength(Result.SurrogateNameIds, FSurrogateNames.Count);
    SetLength(Result.SurrogateTexts, FSurrogateNames.Count);
    I := 0;
    for PairS in FSurrogateNames do
    begin
      Result.SurrogateNameIds[I] := PairS.Key;
      Result.SurrogateTexts[I] := PairS.Value;
      Inc(I);
    end;
    SetLength(Result.FailedDirs, FFailedDirs.Count);
    I := 0;
    for PairF in FFailedDirs do
    begin
      Result.FailedDirs[I] := PairF.Key;
      Inc(I);
    end;
  finally
    UnlockShared;
  end;
end;

procedure TDbVolumeIndexEngine.ImportSnapshot(const Data: TDbSnapshotRawData);
var
  I, SlotLen, Mask, Slot: UInt32;
  J: Integer;
  StartOff, NextOff: UInt32;
  H: UInt64;
  Id: TDbFileId128;
  RawName: string;
begin
  LockExclusive;
  try
    FVolumeGuid := Data.VolumeGuid;
    FDriveRoot := Data.DriveRoot;
    FVolumeSerial := Data.VolumeSerial;
    FAppliedJournalId := Data.AppliedJournalId;
    FAppliedUsn := Data.AppliedUsn;
    FRootFileId := Data.RootFileId;
    // ALWAYS issue a brand new ChangeLogEpochGuid on snapshot import/restart!
    FEpochGuid := NewGuidCompact;
    FHeadSeq := 0;
    Inc(FGeneration);

    FObjCount := Data.ObjCount;
    FObjFileIdLo := Copy(Data.ObjFileIdLo, 0, FObjCount);
    FObjEndOfFile := Copy(Data.ObjEndOfFile, 0, FObjCount);
    FObjAllocSize := Copy(Data.ObjAllocSize, 0, FObjCount);
    FObjLastWriteUtc := Copy(Data.ObjLastWriteUtc, 0, FObjCount);
    FObjAttrs := Copy(Data.ObjAttrs, 0, FObjCount);
    FObjFlags := Copy(Data.ObjFlags, 0, FObjCount);
    FObjFirstEdge := Copy(Data.ObjFirstEdge, 0, FObjCount);
    FObjDirMetaIdx := Copy(Data.ObjDirMetaIdx, 0, FObjCount);

    FV3HiMap.Clear;
    for J := 0 to High(Data.V3HiObjIdx) do
      FV3HiMap.AddOrSetValue(Data.V3HiObjIdx[J], Data.V3HiVals[J]);

    FDirMetaCount := Data.DirMetaCount;
    FDirMetas := Copy(Data.DirMetas, 0, FDirMetaCount);

    FEdgeCount := Data.EdgeCount;
    FEdgeParentObj := Copy(Data.EdgeParentObj, 0, FEdgeCount);
    FEdgeChildObj := Copy(Data.EdgeChildObj, 0, FEdgeCount);
    FEdgeNameId := Copy(Data.EdgeNameId, 0, FEdgeCount);
    FEdgeNextSibling := Copy(Data.EdgeNextSibling, 0, FEdgeCount);
    FEdgeNextObjEdge := Copy(Data.EdgeNextObjEdge, 0, FEdgeCount);
    FEdgeState := Copy(Data.EdgeState, 0, FEdgeCount);

    FNameCount := Data.NameCount;
    FNameOffsets := Copy(Data.NameOffsets, 0, FNameCount + 1);
    FNameArena := Copy(Data.NameArena, 0, Length(Data.NameArena));
    FNameArenaLen := UInt32(Length(FNameArena));

    FSurrogateNames.Clear;
    for J := 0 to High(Data.SurrogateNameIds) do
      FSurrogateNames.AddOrSetValue(Data.SurrogateNameIds[J], Data.SurrogateTexts[J]);

    FFailedDirs.Clear;
    for J := 0 to High(Data.FailedDirs) do
      FFailedDirs.AddOrSetValue(Data.FailedDirs[J], 1);

    // Rebuild open-addressing FileId hash table.
    SlotLen := 1024;
    while UInt64(SlotLen) * 3 < UInt64(FObjCount + 1) * 4 do
      SlotLen := SlotLen shl 1;
    SetLength(FIdSlots, SlotLen);
    FillChar(FIdSlots[0], SlotLen * 4, 0);
    FIdSlotCount := 0;
    Mask := SlotLen - 1;
    for I := 0 to FObjCount - 1 do
    begin
      Id := GetObjFileIdLocked(I);
      Slot := UInt32(HashFileId(Id)) and Mask;
      while FIdSlots[Slot] <> 0 do
        Slot := (Slot + 1) and Mask;
      FIdSlots[Slot] := I + 1;
      Inc(FIdSlotCount);
    end;

    // Rebuild name hash table & CJK-only pinyin pool.
    SlotLen := 1024;
    while UInt64(SlotLen) * 3 < UInt64(FNameCount + 1) * 4 do
      SlotLen := SlotLen shl 1;
    SetLength(FNameSlots, SlotLen);
    FillChar(FNameSlots[0], SlotLen * 4, 0);
    FNameSlotMask := SlotLen - 1;
    FPinyinPool.Clear;
    for I := 0 to FNameCount - 1 do
    begin
      StartOff := FNameOffsets[I];
      NextOff := FNameOffsets[I + 1];
      if (NextOff = StartOff) and FSurrogateNames.TryGetValue(I, RawName) then
        H := HashBytes(PByte(PWideChar(RawName)), Length(RawName) * 2) xor UInt64($55AA)
      else
      begin
        if NextOff > StartOff then
          H := HashBytes(@FNameArena[StartOff], Integer(NextOff - StartOff))
        else
          H := UInt64($CBF29CE484222325);
        RawName := GetNameLocked(I);
        FPinyinPool.AddName(I, RawName);
      end;
      Slot := UInt32(H) and FNameSlotMask;
      while FNameSlots[Slot] <> 0 do
        Slot := (Slot + 1) and FNameSlotMask;
      FNameSlots[Slot] := I + 1;
    end;
    if FFailedDirs.Count > 0 then
      FVolumeState := vsDegradedPartial
    else
      FVolumeState := vsReplayingUsn;
  finally
    UnlockExclusive;
  end;
end;

end.
