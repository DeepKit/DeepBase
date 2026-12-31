unit IndexSvc.DeltaOverlay;

{ ============================================================================
  IndexSvc.DeltaOverlay - Compact Stable-ID USN Delta Overlay (Two-Layer Safe)

  Gate 0:
  1. 复用检查：现有最近邻是 Tools/IndexService/IndexSvc.Engine.pas（全量内存 SoA 引擎）。
  2. 不复用理由：IndexSvc.Engine.pas 已达 1447 行；将双层 USN 增量叠加层（活跃 Delta +
     冻结合并 Delta）、稀疏覆盖表、增量名称/拼音池与错误回滚 FoldFrom 拆为独立单元，
     既严守所有 .pas <= 2000 行红线，又让 compaction 期间并发写入零丢失且不阻塞读者。
  3. 落位：DeepBase/Tools/IndexService/IndexSvc.DeltaOverlay.pas（Tools/IndexService/）。
  ============================================================================ }

interface

uses
  System.SysUtils,
  System.Generics.Collections,
  Winapi.Windows,
  DeepBase.FS.IndexContract,
  DeepBase.Text.Pinyin,
  IndexSvc.MmapStore;

const
  DB_DELTA_INVALID_IDX = UInt32($FFFFFFFF);

type
  TDbDeltaObjPatch = record
    Attrs: DWORD;
    Flags: Byte;
    HasMeta: Boolean;
    EndOfFile: UInt64;
    AllocSize: UInt64;
    LastWriteUtc: UInt64;
  end;

  TDbIndexDeltaOverlay = class
  private
    FBaseObjCount: UInt32;
    FBaseDirMetaCount: UInt32;
    FBaseEdgeCount: UInt32;
    FBaseNameCount: UInt32;

    // Newly added objects: global ObjIdx = FBaseObjCount + LocalIdx
    FNewObjCount: UInt32;
    FNewObjFileIdLo: TArray<UInt64>;
    FNewObjEndOfFile: TArray<UInt64>;
    FNewObjAllocSize: TArray<UInt64>;
    FNewObjLastWriteUtc: TArray<UInt64>;
    FNewObjAttrs: TArray<DWORD>;
    FNewObjFlags: TArray<Byte>;
    FNewObjFirstEdge: TArray<UInt32>;
    FNewObjDirMetaIdx: TArray<UInt32>;
    FNewV3HiMap: TDictionary<UInt32, UInt64>; // global ObjIdx -> Hi64
    FNewIdMap: TDictionary<TDbFileId128, UInt32>; // FileId -> global ObjIdx

    // Sparse overrides for base objects (< FBaseObjCount)
    FObjPatch: TDictionary<UInt32, TDbDeltaObjPatch>;
    FObjFirstEdgeOvr: TDictionary<UInt32, UInt32>;
    FObjDirMetaIdxOvr: TDictionary<UInt32, UInt32>;

    // Directory metas: global 1-based DirMetaIdx > FBaseDirMetaCount
    FNewDirMetaCount: UInt32;
    FNewDirMetas: TArray<TDbDirMetaRow>;
    FDirMetaOvr: TDictionary<UInt32, TDbDirMetaRow>; // 1-based <= FBaseDirMetaCount

    // Newly added edges: global EdgeIdx = FBaseEdgeCount + LocalIdx
    FNewEdgeCount: UInt32;
    FNewEdgeParentObj: TArray<UInt32>;
    FNewEdgeChildObj: TArray<UInt32>;
    FNewEdgeNameId: TArray<UInt32>;
    FNewEdgeNextSibling: TArray<UInt32>;
    FNewEdgeNextObjEdge: TArray<UInt32>;
    FNewEdgeState: TArray<Byte>;
    FEdgeStateOvr: TDictionary<UInt32, Byte>; // global EdgeIdx < FBaseEdgeCount

    // Newly added names: global NameId = FBaseNameCount + LocalIdx
    FNewNameCount: UInt32;
    FNewNameOffsets: TArray<UInt32>; // length FNewNameCount + 1 (local offsets into FNewNameArena)
    FNewNameArena: TBytes;
    FNewNameArenaLen: UInt32;
    FNewNameMap: TDictionary<string, UInt32>; // exact UTF-16 string -> global NameId
    FNewSurrogates: TDictionary<UInt32, string>;
    FNewPinyinPool: TDbPinyinNamePool;

    // Failed dirs delta
    FFailedAdd: TDictionary<TDbFileId128, Byte>;
    FFailedDel: TDictionary<TDbFileId128, Byte>;

    FOpsCount: UInt64;
    procedure EnsureNewObjCap(Need: UInt32);
    procedure EnsureNewDirMetaCap(Need: UInt32);
    procedure EnsureNewEdgeCap(Need: UInt32);
  public
    constructor Create(ABaseObjCount, ABaseDirMetaCount, ABaseEdgeCount, ABaseNameCount: UInt32);
    destructor Destroy; override;

    function TotalObjCount: UInt32; inline;
    function TotalDirMetaCount: UInt32; inline;
    function TotalEdgeCount: UInt32; inline;
    function TotalNameCount: UInt32; inline;
    function EstimatedBytes: UInt64;

    // Object operations
    function FindNewObjIdx(const Id: TDbFileId128): UInt32;
    function AddNewObject(const Id: TDbFileId128; Attrs: DWORD; Flags: Byte;
      EndOfFile, AllocSize, LastWriteUtc: UInt64; HasMeta: Boolean): UInt32;
    procedure SetObjMeta(ObjIdx: UInt32; Attrs: DWORD; Flags: Byte;
      EndOfFile, AllocSize, LastWriteUtc: UInt64; HasMeta: Boolean);
    procedure SetObjFirstEdge(ObjIdx, EdgeIdx: UInt32);
    procedure SetObjDirMetaIdx(ObjIdx, DirMetaIdx: UInt32);

    function TryGetObjFileId(ObjIdx: UInt32; out Id: TDbFileId128): Boolean;
    function TryGetObjAttrs(ObjIdx: UInt32; out Attrs: DWORD): Boolean;
    function TryGetObjFlags(ObjIdx: UInt32; out Flags: Byte): Boolean;
    function TryGetObjFirstEdge(ObjIdx: UInt32; out FirstEdge: UInt32): Boolean;
    function TryGetObjDirMetaIdx(ObjIdx: UInt32; out DirMetaIdx: UInt32): Boolean;
    function TryGetObjColdMeta(ObjIdx: UInt32; out EndOfFile, AllocSize, LastWriteUtc: UInt64): Boolean;

    // DirMeta operations (1-based DirMetaIdx)
    function AddNewDirMeta(const Row: TDbDirMetaRow): UInt32;
    procedure SetDirMeta(DirMetaIdx: UInt32; const Row: TDbDirMetaRow);
    function TryGetDirMeta(DirMetaIdx: UInt32; out Row: TDbDirMetaRow): Boolean;

    // Edge operations
    function AddNewEdge(ParentObj, ChildObj, NameId, NextSibling, NextObjEdge: UInt32;
      State: Byte): UInt32;
    procedure SetEdgeState(EdgeIdx: UInt32; State: Byte);
    function TryGetEdgeState(EdgeIdx: UInt32; out State: Byte): Boolean;
    function TryGetNewEdge(EdgeIdx: UInt32; out ParentObj, ChildObj, NameId,
      NextSibling, NextObjEdge: UInt32; out State: Byte): Boolean;

    // Name operations
    function FindNewNameId(const RawName: string): UInt32;
    function AddNewName(const RawName: string; IsSurr: Boolean;
      const Utf8Bytes: TBytes; AddToPinyin: Boolean): UInt32;
    function TryGetNewName(NameId: UInt32; out RawName: string): Boolean;
    function TryGetNewNameUtf8Slice(NameId: UInt32; out Ptr: PByte;
      out ByteLen: Integer; out IsSurr: Boolean): Boolean;

    // FailedDirs operations
    procedure MarkDirFailed(const DirId: TDbFileId128);
    procedure ClearDirFailed(const DirId: TDbFileId128);

    // Rollback helper if compaction fails: folds Newer (whose Base* = Self.Total*) into Self
    procedure FoldFrom(Newer: TDbIndexDeltaOverlay);

    property BaseObjCount: UInt32 read FBaseObjCount;
    property BaseDirMetaCount: UInt32 read FBaseDirMetaCount;
    property BaseEdgeCount: UInt32 read FBaseEdgeCount;
    property BaseNameCount: UInt32 read FBaseNameCount;
    property NewObjCount: UInt32 read FNewObjCount;
    property NewDirMetaCount: UInt32 read FNewDirMetaCount;
    property NewEdgeCount: UInt32 read FNewEdgeCount;
    property NewNameCount: UInt32 read FNewNameCount;
    property NewNameArenaLen: UInt32 read FNewNameArenaLen;
    property NewPinyinPool: TDbPinyinNamePool read FNewPinyinPool;
    property NewV3HiMap: TDictionary<UInt32, UInt64> read FNewV3HiMap;
    property NewSurrogates: TDictionary<UInt32, string> read FNewSurrogates;
    property FailedAdd: TDictionary<TDbFileId128, Byte> read FFailedAdd;
    property FailedDel: TDictionary<TDbFileId128, Byte> read FFailedDel;
    property OpsCount: UInt64 read FOpsCount;
    function HasEdgeStateOverrides: Boolean; inline;
  end;

// Unified 3-layer (Delta -> FrozenDelta -> BaseView) zero-copy read helpers
function LayeredTotalObjCount(const BaseView: IDbMmapSnapshotView; Frozen, Delta: TDbIndexDeltaOverlay): UInt32; inline;
function LayeredTotalDirMetaCount(const BaseView: IDbMmapSnapshotView; Frozen, Delta: TDbIndexDeltaOverlay): UInt32; inline;
function LayeredTotalEdgeCount(const BaseView: IDbMmapSnapshotView; Frozen, Delta: TDbIndexDeltaOverlay): UInt32; inline;
function LayeredTotalNameCount(const BaseView: IDbMmapSnapshotView; Frozen, Delta: TDbIndexDeltaOverlay): UInt32; inline;
function LayeredIsDirFailed(const BaseView: IDbMmapSnapshotView; Frozen, Delta: TDbIndexDeltaOverlay; const DirId: TDbFileId128): Boolean;
function LayeredFailedDirCount(const BaseView: IDbMmapSnapshotView; Frozen, Delta: TDbIndexDeltaOverlay): UInt64;
function LayeredFindObjIdx(const BaseView: IDbMmapSnapshotView; Frozen, Delta: TDbIndexDeltaOverlay; const Id: TDbFileId128): UInt32;
function LayeredObjFileId(const BaseView: IDbMmapSnapshotView; Frozen, Delta: TDbIndexDeltaOverlay; ObjIdx: UInt32): TDbFileId128;
function LayeredObjAttrs(const BaseView: IDbMmapSnapshotView; Frozen, Delta: TDbIndexDeltaOverlay; ObjIdx: UInt32): DWORD;
function LayeredObjFlags(const BaseView: IDbMmapSnapshotView; Frozen, Delta: TDbIndexDeltaOverlay; ObjIdx: UInt32): Byte;
function LayeredObjFirstEdge(const BaseView: IDbMmapSnapshotView; Frozen, Delta: TDbIndexDeltaOverlay; ObjIdx: UInt32): UInt32;
function LayeredObjDirMetaIdx(const BaseView: IDbMmapSnapshotView; Frozen, Delta: TDbIndexDeltaOverlay; ObjIdx: UInt32): UInt32;
function LayeredObjEndOfFile(const BaseView: IDbMmapSnapshotView; Frozen, Delta: TDbIndexDeltaOverlay; ObjIdx: UInt32): UInt64;
function LayeredObjAllocSize(const BaseView: IDbMmapSnapshotView; Frozen, Delta: TDbIndexDeltaOverlay; ObjIdx: UInt32): UInt64;
function LayeredObjLastWriteUtc(const BaseView: IDbMmapSnapshotView; Frozen, Delta: TDbIndexDeltaOverlay; ObjIdx: UInt32): UInt64;
function LayeredDirMeta(const BaseView: IDbMmapSnapshotView; Frozen, Delta: TDbIndexDeltaOverlay; DirMetaIdx: UInt32): TDbDirMetaRow;
function LayeredEdgeParent(const BaseView: IDbMmapSnapshotView; Frozen, Delta: TDbIndexDeltaOverlay; EdgeIdx: UInt32): UInt32;
function LayeredEdgeChild(const BaseView: IDbMmapSnapshotView; Frozen, Delta: TDbIndexDeltaOverlay; EdgeIdx: UInt32): UInt32;
function LayeredEdgeNameId(const BaseView: IDbMmapSnapshotView; Frozen, Delta: TDbIndexDeltaOverlay; EdgeIdx: UInt32): UInt32;
function LayeredEdgeNextSibling(const BaseView: IDbMmapSnapshotView; Frozen, Delta: TDbIndexDeltaOverlay; EdgeIdx: UInt32): UInt32;
function LayeredEdgeNextObjEdge(const BaseView: IDbMmapSnapshotView; Frozen, Delta: TDbIndexDeltaOverlay; EdgeIdx: UInt32): UInt32;
function LayeredEdgeState(const BaseView: IDbMmapSnapshotView; Frozen, Delta: TDbIndexDeltaOverlay; EdgeIdx: UInt32): Byte;
function LayeredName(const BaseView: IDbMmapSnapshotView; Frozen, Delta: TDbIndexDeltaOverlay; NameId: UInt32): string;

implementation

function GrowCapSmall(Cur, Need, MinCap: UInt32): UInt32;
begin
  if Cur < MinCap then
    Result := MinCap
  else
    Result := Cur + (Cur shr 1);
  if Result < Need then
    Result := Need;
end;

constructor TDbIndexDeltaOverlay.Create(ABaseObjCount, ABaseDirMetaCount,
  ABaseEdgeCount, ABaseNameCount: UInt32);
begin
  inherited Create;
  FBaseObjCount := ABaseObjCount;
  FBaseDirMetaCount := ABaseDirMetaCount;
  FBaseEdgeCount := ABaseEdgeCount;
  FBaseNameCount := ABaseNameCount;

  FNewV3HiMap := TDictionary<UInt32, UInt64>.Create;
  FNewIdMap := TDictionary<TDbFileId128, UInt32>.Create;
  FObjPatch := TDictionary<UInt32, TDbDeltaObjPatch>.Create;
  FObjFirstEdgeOvr := TDictionary<UInt32, UInt32>.Create;
  FObjDirMetaIdxOvr := TDictionary<UInt32, UInt32>.Create;
  FDirMetaOvr := TDictionary<UInt32, TDbDirMetaRow>.Create;
  FEdgeStateOvr := TDictionary<UInt32, Byte>.Create;
  FNewNameMap := TDictionary<string, UInt32>.Create;
  FNewSurrogates := TDictionary<UInt32, string>.Create;
  FNewPinyinPool := TDbPinyinNamePool.Create;
  FFailedAdd := TDictionary<TDbFileId128, Byte>.Create;
  FFailedDel := TDictionary<TDbFileId128, Byte>.Create;

  SetLength(FNewNameOffsets, 1);
  FNewNameOffsets[0] := 0;
  FNewNameArenaLen := 0;
  FOpsCount := 0;
end;

destructor TDbIndexDeltaOverlay.Destroy;
begin
  FFailedDel.Free;
  FFailedAdd.Free;
  FNewPinyinPool.Free;
  FNewSurrogates.Free;
  FNewNameMap.Free;
  FEdgeStateOvr.Free;
  FDirMetaOvr.Free;
  FObjDirMetaIdxOvr.Free;
  FObjFirstEdgeOvr.Free;
  FObjPatch.Free;
  FNewIdMap.Free;
  FNewV3HiMap.Free;
  inherited Destroy;
end;

function TDbIndexDeltaOverlay.TotalObjCount: UInt32;
begin
  Result := FBaseObjCount + FNewObjCount;
end;

function TDbIndexDeltaOverlay.TotalDirMetaCount: UInt32;
begin
  Result := FBaseDirMetaCount + FNewDirMetaCount;
end;

function TDbIndexDeltaOverlay.TotalEdgeCount: UInt32;
begin
  Result := FBaseEdgeCount + FNewEdgeCount;
end;

function TDbIndexDeltaOverlay.TotalNameCount: UInt32;
begin
  Result := FBaseNameCount + FNewNameCount;
end;

function TDbIndexDeltaOverlay.HasEdgeStateOverrides: Boolean;
begin
  Result := FEdgeStateOvr.Count > 0;
end;

function TDbIndexDeltaOverlay.EstimatedBytes: UInt64;
begin
  Result :=
    UInt64(FNewObjCount) * 80 +
    UInt64(FNewDirMetaCount) * 16 +
    UInt64(FNewEdgeCount) * 32 +
    UInt64(FNewNameArenaLen) +
    UInt64(FNewNameCount) * 48 +
    UInt64(FObjPatch.Count) * 64 +
    UInt64(FObjFirstEdgeOvr.Count + FObjDirMetaIdxOvr.Count + FDirMetaOvr.Count + FEdgeStateOvr.Count) * 32 +
    UInt64(FNewPinyinPool.EntryCount) * 48 +
    UInt64(FNewPinyinPool.TokenCount) * 12;
end;

procedure TDbIndexDeltaOverlay.EnsureNewObjCap(Need: UInt32);
var
  NewCap: UInt32;
begin
  if Need <= UInt32(Length(FNewObjFileIdLo)) then
    Exit;
  NewCap := GrowCapSmall(UInt32(Length(FNewObjFileIdLo)), Need, 64);
  SetLength(FNewObjFileIdLo, NewCap);
  SetLength(FNewObjEndOfFile, NewCap);
  SetLength(FNewObjAllocSize, NewCap);
  SetLength(FNewObjLastWriteUtc, NewCap);
  SetLength(FNewObjAttrs, NewCap);
  SetLength(FNewObjFlags, NewCap);
  SetLength(FNewObjFirstEdge, NewCap);
  SetLength(FNewObjDirMetaIdx, NewCap);
end;

procedure TDbIndexDeltaOverlay.EnsureNewDirMetaCap(Need: UInt32);
var
  NewCap: UInt32;
begin
  if Need <= UInt32(Length(FNewDirMetas)) then
    Exit;
  NewCap := GrowCapSmall(UInt32(Length(FNewDirMetas)), Need, 32);
  SetLength(FNewDirMetas, NewCap);
end;

procedure TDbIndexDeltaOverlay.EnsureNewEdgeCap(Need: UInt32);
var
  NewCap: UInt32;
begin
  if Need <= UInt32(Length(FNewEdgeParentObj)) then
    Exit;
  NewCap := GrowCapSmall(UInt32(Length(FNewEdgeParentObj)), Need, 64);
  SetLength(FNewEdgeParentObj, NewCap);
  SetLength(FNewEdgeChildObj, NewCap);
  SetLength(FNewEdgeNameId, NewCap);
  SetLength(FNewEdgeNextSibling, NewCap);
  SetLength(FNewEdgeNextObjEdge, NewCap);
  SetLength(FNewEdgeState, NewCap);
end;

function TDbIndexDeltaOverlay.FindNewObjIdx(const Id: TDbFileId128): UInt32;
begin
  if (FNewIdMap.Count > 0) and FNewIdMap.TryGetValue(Id, Result) then
    Exit;
  Result := DB_DELTA_INVALID_IDX;
end;

function TDbIndexDeltaOverlay.AddNewObject(const Id: TDbFileId128; Attrs: DWORD;
  Flags: Byte; EndOfFile, AllocSize, LastWriteUtc: UInt64; HasMeta: Boolean): UInt32;
var
  Loc: UInt32;
begin
  Loc := FNewObjCount;
  Inc(FNewObjCount);
  EnsureNewObjCap(FNewObjCount);
  Result := FBaseObjCount + Loc;
  FNewObjFileIdLo[Loc] := Id.Lo;
  if Id.Hi <> 0 then
    FNewV3HiMap.AddOrSetValue(Result, Id.Hi);
  FNewObjAttrs[Loc] := Attrs;
  FNewObjFlags[Loc] := Flags;
  if HasMeta then
  begin
    FNewObjEndOfFile[Loc] := EndOfFile;
    FNewObjAllocSize[Loc] := AllocSize;
    FNewObjLastWriteUtc[Loc] := LastWriteUtc;
  end
  else
  begin
    FNewObjEndOfFile[Loc] := 0;
    FNewObjAllocSize[Loc] := 0;
    FNewObjLastWriteUtc[Loc] := 0;
  end;
  FNewObjFirstEdge[Loc] := DB_DELTA_INVALID_IDX;
  FNewObjDirMetaIdx[Loc] := 0;
  FNewIdMap.AddOrSetValue(Id, Result);
  Inc(FOpsCount);
end;

procedure TDbIndexDeltaOverlay.SetObjMeta(ObjIdx: UInt32; Attrs: DWORD; Flags: Byte;
  EndOfFile, AllocSize, LastWriteUtc: UInt64; HasMeta: Boolean);
var
  Loc: UInt32;
  Patch: TDbDeltaObjPatch;
begin
  if ObjIdx >= FBaseObjCount then
  begin
    Loc := ObjIdx - FBaseObjCount;
    FNewObjAttrs[Loc] := Attrs;
    FNewObjFlags[Loc] := Flags;
    if HasMeta then
    begin
      FNewObjEndOfFile[Loc] := EndOfFile;
      FNewObjAllocSize[Loc] := AllocSize;
      FNewObjLastWriteUtc[Loc] := LastWriteUtc;
    end;
  end
  else
  begin
    if not FObjPatch.TryGetValue(ObjIdx, Patch) then
      Patch := System.Default(TDbDeltaObjPatch);
    Patch.Attrs := Attrs;
    Patch.Flags := Flags;
    if HasMeta then
    begin
      Patch.HasMeta := True;
      Patch.EndOfFile := EndOfFile;
      Patch.AllocSize := AllocSize;
      Patch.LastWriteUtc := LastWriteUtc;
    end;
    FObjPatch.AddOrSetValue(ObjIdx, Patch);
  end;
  Inc(FOpsCount);
end;

procedure TDbIndexDeltaOverlay.SetObjFirstEdge(ObjIdx, EdgeIdx: UInt32);
begin
  if ObjIdx >= FBaseObjCount then
    FNewObjFirstEdge[ObjIdx - FBaseObjCount] := EdgeIdx
  else
    FObjFirstEdgeOvr.AddOrSetValue(ObjIdx, EdgeIdx);
  Inc(FOpsCount);
end;

procedure TDbIndexDeltaOverlay.SetObjDirMetaIdx(ObjIdx, DirMetaIdx: UInt32);
begin
  if ObjIdx >= FBaseObjCount then
    FNewObjDirMetaIdx[ObjIdx - FBaseObjCount] := DirMetaIdx
  else
    FObjDirMetaIdxOvr.AddOrSetValue(ObjIdx, DirMetaIdx);
  Inc(FOpsCount);
end;

function TDbIndexDeltaOverlay.TryGetObjFileId(ObjIdx: UInt32; out Id: TDbFileId128): Boolean;
var
  Loc: UInt32;
  HiVal: UInt64;
begin
  if (ObjIdx < FBaseObjCount) or (ObjIdx >= FBaseObjCount + FNewObjCount) then
    Exit(False);
  Loc := ObjIdx - FBaseObjCount;
  Id.Lo := FNewObjFileIdLo[Loc];
  if (FNewV3HiMap.Count > 0) and FNewV3HiMap.TryGetValue(ObjIdx, HiVal) then
    Id.Hi := HiVal
  else
    Id.Hi := 0;
  Result := True;
end;

function TDbIndexDeltaOverlay.TryGetObjAttrs(ObjIdx: UInt32; out Attrs: DWORD): Boolean;
var
  Patch: TDbDeltaObjPatch;
begin
  if ObjIdx >= FBaseObjCount then
  begin
    if ObjIdx >= FBaseObjCount + FNewObjCount then
      Exit(False);
    Attrs := FNewObjAttrs[ObjIdx - FBaseObjCount];
    Exit(True);
  end;
  if (FObjPatch.Count > 0) and FObjPatch.TryGetValue(ObjIdx, Patch) then
  begin
    Attrs := Patch.Attrs;
    Exit(True);
  end;
  Result := False;
end;

function TDbIndexDeltaOverlay.TryGetObjFlags(ObjIdx: UInt32; out Flags: Byte): Boolean;
var
  Patch: TDbDeltaObjPatch;
begin
  if ObjIdx >= FBaseObjCount then
  begin
    if ObjIdx >= FBaseObjCount + FNewObjCount then
      Exit(False);
    Flags := FNewObjFlags[ObjIdx - FBaseObjCount];
    Exit(True);
  end;
  if (FObjPatch.Count > 0) and FObjPatch.TryGetValue(ObjIdx, Patch) then
  begin
    Flags := Patch.Flags;
    Exit(True);
  end;
  Result := False;
end;

function TDbIndexDeltaOverlay.TryGetObjFirstEdge(ObjIdx: UInt32; out FirstEdge: UInt32): Boolean;
begin
  if ObjIdx >= FBaseObjCount then
  begin
    if ObjIdx >= FBaseObjCount + FNewObjCount then
      Exit(False);
    FirstEdge := FNewObjFirstEdge[ObjIdx - FBaseObjCount];
    Exit(True);
  end;
  Result := (FObjFirstEdgeOvr.Count > 0) and FObjFirstEdgeOvr.TryGetValue(ObjIdx, FirstEdge);
end;

function TDbIndexDeltaOverlay.TryGetObjDirMetaIdx(ObjIdx: UInt32; out DirMetaIdx: UInt32): Boolean;
begin
  if ObjIdx >= FBaseObjCount then
  begin
    if ObjIdx >= FBaseObjCount + FNewObjCount then
      Exit(False);
    DirMetaIdx := FNewObjDirMetaIdx[ObjIdx - FBaseObjCount];
    Exit(True);
  end;
  Result := (FObjDirMetaIdxOvr.Count > 0) and FObjDirMetaIdxOvr.TryGetValue(ObjIdx, DirMetaIdx);
end;

function TDbIndexDeltaOverlay.TryGetObjColdMeta(ObjIdx: UInt32;
  out EndOfFile, AllocSize, LastWriteUtc: UInt64): Boolean;
var
  Loc: UInt32;
  Patch: TDbDeltaObjPatch;
begin
  if ObjIdx >= FBaseObjCount then
  begin
    if ObjIdx >= FBaseObjCount + FNewObjCount then
      Exit(False);
    Loc := ObjIdx - FBaseObjCount;
    EndOfFile := FNewObjEndOfFile[Loc];
    AllocSize := FNewObjAllocSize[Loc];
    LastWriteUtc := FNewObjLastWriteUtc[Loc];
    Exit(True);
  end;
  if (FObjPatch.Count > 0) and FObjPatch.TryGetValue(ObjIdx, Patch) and Patch.HasMeta then
  begin
    EndOfFile := Patch.EndOfFile;
    AllocSize := Patch.AllocSize;
    LastWriteUtc := Patch.LastWriteUtc;
    Exit(True);
  end;
  Result := False;
end;

function TDbIndexDeltaOverlay.AddNewDirMeta(const Row: TDbDirMetaRow): UInt32;
var
  Loc: UInt32;
begin
  Loc := FNewDirMetaCount;
  Inc(FNewDirMetaCount);
  EnsureNewDirMetaCap(FNewDirMetaCount);
  FNewDirMetas[Loc] := Row;
  Result := FBaseDirMetaCount + FNewDirMetaCount; // 1-based
  Inc(FOpsCount);
end;

procedure TDbIndexDeltaOverlay.SetDirMeta(DirMetaIdx: UInt32; const Row: TDbDirMetaRow);
begin
  if DirMetaIdx = 0 then
    Exit;
  if DirMetaIdx > FBaseDirMetaCount then
    FNewDirMetas[DirMetaIdx - FBaseDirMetaCount - 1] := Row
  else
    FDirMetaOvr.AddOrSetValue(DirMetaIdx, Row);
  Inc(FOpsCount);
end;

function TDbIndexDeltaOverlay.TryGetDirMeta(DirMetaIdx: UInt32; out Row: TDbDirMetaRow): Boolean;
begin
  if DirMetaIdx = 0 then
    Exit(False);
  if DirMetaIdx > FBaseDirMetaCount then
  begin
    if DirMetaIdx > FBaseDirMetaCount + FNewDirMetaCount then
      Exit(False);
    Row := FNewDirMetas[DirMetaIdx - FBaseDirMetaCount - 1];
    Exit(True);
  end;
  Result := (FDirMetaOvr.Count > 0) and FDirMetaOvr.TryGetValue(DirMetaIdx, Row);
end;

function TDbIndexDeltaOverlay.AddNewEdge(ParentObj, ChildObj, NameId,
  NextSibling, NextObjEdge: UInt32; State: Byte): UInt32;
var
  Loc: UInt32;
begin
  Loc := FNewEdgeCount;
  Inc(FNewEdgeCount);
  EnsureNewEdgeCap(FNewEdgeCount);
  FNewEdgeParentObj[Loc] := ParentObj;
  FNewEdgeChildObj[Loc] := ChildObj;
  FNewEdgeNameId[Loc] := NameId;
  FNewEdgeNextSibling[Loc] := NextSibling;
  FNewEdgeNextObjEdge[Loc] := NextObjEdge;
  FNewEdgeState[Loc] := State;
  Result := FBaseEdgeCount + Loc;
  Inc(FOpsCount);
end;

procedure TDbIndexDeltaOverlay.SetEdgeState(EdgeIdx: UInt32; State: Byte);
begin
  if EdgeIdx >= FBaseEdgeCount then
    FNewEdgeState[EdgeIdx - FBaseEdgeCount] := State
  else
    FEdgeStateOvr.AddOrSetValue(EdgeIdx, State);
  Inc(FOpsCount);
end;

function TDbIndexDeltaOverlay.TryGetEdgeState(EdgeIdx: UInt32; out State: Byte): Boolean;
begin
  if EdgeIdx >= FBaseEdgeCount then
  begin
    if EdgeIdx >= FBaseEdgeCount + FNewEdgeCount then
      Exit(False);
    State := FNewEdgeState[EdgeIdx - FBaseEdgeCount];
    Exit(True);
  end;
  Result := (FEdgeStateOvr.Count > 0) and FEdgeStateOvr.TryGetValue(EdgeIdx, State);
end;

function TDbIndexDeltaOverlay.TryGetNewEdge(EdgeIdx: UInt32; out ParentObj, ChildObj,
  NameId, NextSibling, NextObjEdge: UInt32; out State: Byte): Boolean;
var
  Loc: UInt32;
begin
  if (EdgeIdx < FBaseEdgeCount) or (EdgeIdx >= FBaseEdgeCount + FNewEdgeCount) then
    Exit(False);
  Loc := EdgeIdx - FBaseEdgeCount;
  ParentObj := FNewEdgeParentObj[Loc];
  ChildObj := FNewEdgeChildObj[Loc];
  NameId := FNewEdgeNameId[Loc];
  NextSibling := FNewEdgeNextSibling[Loc];
  NextObjEdge := FNewEdgeNextObjEdge[Loc];
  State := FNewEdgeState[Loc];
  Result := True;
end;

function TDbIndexDeltaOverlay.FindNewNameId(const RawName: string): UInt32;
begin
  if (FNewNameMap.Count > 0) and FNewNameMap.TryGetValue(RawName, Result) then
    Exit;
  Result := DB_DELTA_INVALID_IDX;
end;

function TDbIndexDeltaOverlay.AddNewName(const RawName: string; IsSurr: Boolean;
  const Utf8Bytes: TBytes; AddToPinyin: Boolean): UInt32;
var
  Loc, NeedArena: UInt32;
begin
  Loc := FNewNameCount;
  Inc(FNewNameCount);
  if Int64(FNewNameCount + 1) > Length(FNewNameOffsets) then
    SetLength(FNewNameOffsets, GrowCapSmall(UInt32(Length(FNewNameOffsets)), FNewNameCount + 1, 64));
  Result := FBaseNameCount + Loc;
  if IsSurr then
  begin
    FNewSurrogates.AddOrSetValue(Result, RawName);
    FNewNameOffsets[Loc + 1] := FNewNameArenaLen;
  end
  else
  begin
    NeedArena := FNewNameArenaLen + UInt32(Length(Utf8Bytes));
    if NeedArena > UInt32(Length(FNewNameArena)) then
      SetLength(FNewNameArena, GrowCapSmall(UInt32(Length(FNewNameArena)), NeedArena, 2048));
    if Length(Utf8Bytes) > 0 then
      Move(Utf8Bytes[0], FNewNameArena[FNewNameArenaLen], Length(Utf8Bytes));
    FNewNameArenaLen := NeedArena;
    FNewNameOffsets[Loc + 1] := FNewNameArenaLen;
  end;
  FNewNameMap.AddOrSetValue(RawName, Result);
  if AddToPinyin and (not IsSurr) then
    FNewPinyinPool.AddName(Result, RawName);
  Inc(FOpsCount);
end;

function TDbIndexDeltaOverlay.TryGetNewName(NameId: UInt32; out RawName: string): Boolean;
var
  Loc, StartOff, NextOff: UInt32;
begin
  if (NameId < FBaseNameCount) or (NameId >= FBaseNameCount + FNewNameCount) then
    Exit(False);
  Loc := NameId - FBaseNameCount;
  StartOff := FNewNameOffsets[Loc];
  NextOff := FNewNameOffsets[Loc + 1];
  if (NextOff = StartOff) and (FNewSurrogates.Count > 0) and
     FNewSurrogates.TryGetValue(NameId, RawName) then
    Exit(True);
  if NextOff <= StartOff then
  begin
    RawName := '';
    Exit(True);
  end;
  RawName := TEncoding.UTF8.GetString(FNewNameArena, Integer(StartOff), Integer(NextOff - StartOff));
  Result := True;
end;

function TDbIndexDeltaOverlay.TryGetNewNameUtf8Slice(NameId: UInt32;
  out Ptr: PByte; out ByteLen: Integer; out IsSurr: Boolean): Boolean;
var
  Loc, StartOff, NextOff: UInt32;
begin
  Ptr := nil;
  ByteLen := 0;
  IsSurr := False;
  if (NameId < FBaseNameCount) or (NameId >= FBaseNameCount + FNewNameCount) then
    Exit(False);
  Loc := NameId - FBaseNameCount;
  StartOff := FNewNameOffsets[Loc];
  NextOff := FNewNameOffsets[Loc + 1];
  if (NextOff = StartOff) and (FNewSurrogates.Count > 0) and FNewSurrogates.ContainsKey(NameId) then
  begin
    IsSurr := True;
    Exit(True);
  end;
  ByteLen := Integer(NextOff - StartOff);
  if ByteLen > 0 then
    Ptr := @FNewNameArena[StartOff];
  Result := True;
end;

procedure TDbIndexDeltaOverlay.MarkDirFailed(const DirId: TDbFileId128);
begin
  FFailedDel.Remove(DirId);
  FFailedAdd.AddOrSetValue(DirId, 1);
  Inc(FOpsCount);
end;

procedure TDbIndexDeltaOverlay.ClearDirFailed(const DirId: TDbFileId128);
begin
  FFailedAdd.Remove(DirId);
  FFailedDel.AddOrSetValue(DirId, 1);
  Inc(FOpsCount);
end;

procedure TDbIndexDeltaOverlay.FoldFrom(Newer: TDbIndexDeltaOverlay);
var
  I, GlobalId: UInt32;
  Id: TDbFileId128;
  Patch: TDbDeltaObjPatch;
  DirRow: TDbDirMetaRow;
  POvrU32: TPair<UInt32, UInt32>;
  POvrByte: TPair<UInt32, Byte>;
  POvrPatch: TPair<UInt32, TDbDeltaObjPatch>;
  POvrDir: TPair<UInt32, TDbDirMetaRow>;
  PFailed: TPair<TDbFileId128, Byte>;
  RawName: string;
  IsSurr: Boolean;
  Utf8B: TBytes;
  StartOff, NextOff: UInt32;
begin
  if Newer = nil then
    Exit;
  // Append new objects from Newer (preserving exact global ObjIdx)
  for I := 0 to Newer.FNewObjCount - 1 do
  begin
    GlobalId := Newer.FBaseObjCount + I;
    Newer.TryGetObjFileId(GlobalId, Id);
    AddNewObject(Id, Newer.FNewObjAttrs[I], Newer.FNewObjFlags[I],
      Newer.FNewObjEndOfFile[I], Newer.FNewObjAllocSize[I],
      Newer.FNewObjLastWriteUtc[I], True);
    SetObjFirstEdge(GlobalId, Newer.FNewObjFirstEdge[I]);
    SetObjDirMetaIdx(GlobalId, Newer.FNewObjDirMetaIdx[I]);
  end;
  for POvrPatch in Newer.FObjPatch do
  begin
    Patch := POvrPatch.Value;
    SetObjMeta(POvrPatch.Key, Patch.Attrs, Patch.Flags,
      Patch.EndOfFile, Patch.AllocSize, Patch.LastWriteUtc, Patch.HasMeta);
  end;
  for POvrU32 in Newer.FObjFirstEdgeOvr do
    SetObjFirstEdge(POvrU32.Key, POvrU32.Value);
  for POvrU32 in Newer.FObjDirMetaIdxOvr do
    SetObjDirMetaIdx(POvrU32.Key, POvrU32.Value);

  for I := 0 to Newer.FNewDirMetaCount - 1 do
    AddNewDirMeta(Newer.FNewDirMetas[I]);
  for POvrDir in Newer.FDirMetaOvr do
  begin
    DirRow := POvrDir.Value;
    SetDirMeta(POvrDir.Key, DirRow);
  end;

  for I := 0 to Newer.FNewEdgeCount - 1 do
    AddNewEdge(Newer.FNewEdgeParentObj[I], Newer.FNewEdgeChildObj[I],
      Newer.FNewEdgeNameId[I], Newer.FNewEdgeNextSibling[I],
      Newer.FNewEdgeNextObjEdge[I], Newer.FNewEdgeState[I]);
  for POvrByte in Newer.FEdgeStateOvr do
    SetEdgeState(POvrByte.Key, POvrByte.Value);

  for I := 0 to Newer.FNewNameCount - 1 do
  begin
    GlobalId := Newer.FBaseNameCount + I;
    Newer.TryGetNewName(GlobalId, RawName);
    IsSurr := Newer.FNewSurrogates.ContainsKey(GlobalId);
    if IsSurr then
      Utf8B := nil
    else
    begin
      StartOff := Newer.FNewNameOffsets[I];
      NextOff := Newer.FNewNameOffsets[I + 1];
      Utf8B := Copy(Newer.FNewNameArena, Integer(StartOff), Integer(NextOff - StartOff));
    end;
    AddNewName(RawName, IsSurr, Utf8B, Newer.FNewPinyinPool.HasEntry(GlobalId));
  end;

  for PFailed in Newer.FFailedDel do
    ClearDirFailed(PFailed.Key);
  for PFailed in Newer.FFailedAdd do
    MarkDirFailed(PFailed.Key);
end;

{ Unified 3-layer (Delta -> FrozenDelta -> BaseView) helpers }

function LayeredTotalObjCount(const BaseView: IDbMmapSnapshotView; Frozen, Delta: TDbIndexDeltaOverlay): UInt32;
begin
  if Delta <> nil then Result := Delta.TotalObjCount
  else if Frozen <> nil then Result := Frozen.TotalObjCount
  else if BaseView <> nil then Result := BaseView.GetObjCount
  else Result := 0;
end;

function LayeredTotalDirMetaCount(const BaseView: IDbMmapSnapshotView; Frozen, Delta: TDbIndexDeltaOverlay): UInt32;
begin
  if Delta <> nil then Result := Delta.TotalDirMetaCount
  else if Frozen <> nil then Result := Frozen.TotalDirMetaCount
  else if BaseView <> nil then Result := BaseView.GetDirMetaCount
  else Result := 0;
end;

function LayeredTotalEdgeCount(const BaseView: IDbMmapSnapshotView; Frozen, Delta: TDbIndexDeltaOverlay): UInt32;
begin
  if Delta <> nil then Result := Delta.TotalEdgeCount
  else if Frozen <> nil then Result := Frozen.TotalEdgeCount
  else if BaseView <> nil then Result := BaseView.GetEdgeCount
  else Result := 0;
end;

function LayeredTotalNameCount(const BaseView: IDbMmapSnapshotView; Frozen, Delta: TDbIndexDeltaOverlay): UInt32;
begin
  if Delta <> nil then Result := Delta.TotalNameCount
  else if Frozen <> nil then Result := Frozen.TotalNameCount
  else if BaseView <> nil then Result := BaseView.GetNameCount
  else Result := 0;
end;

function LayeredIsDirFailed(const BaseView: IDbMmapSnapshotView; Frozen, Delta: TDbIndexDeltaOverlay; const DirId: TDbFileId128): Boolean;
var
  P: PDbFileId128;
  Cnt, I: UInt32;
begin
  if Delta <> nil then
  begin
    if Delta.FailedDel.ContainsKey(DirId) then Exit(False);
    if Delta.FailedAdd.ContainsKey(DirId) then Exit(True);
  end;
  if Frozen <> nil then
  begin
    if Frozen.FailedDel.ContainsKey(DirId) then Exit(False);
    if Frozen.FailedAdd.ContainsKey(DirId) then Exit(True);
  end;
  if BaseView <> nil then
  begin
    Cnt := BaseView.GetFailedDirCount;
    P := BaseView.GetFailedDirsPtr;
    if (Cnt > 0) and (P <> nil) then
      for I := 0 to Cnt - 1 do
        if PDbFileId128(PByte(P) + NativeUInt(I) * SizeOf(TDbFileId128))^.Equals(DirId) then
          Exit(True);
  end;
  Result := False;
end;

function LayeredFailedDirCount(const BaseView: IDbMmapSnapshotView; Frozen, Delta: TDbIndexDeltaOverlay): UInt64;
var
  SetMap: TDictionary<TDbFileId128, Byte>;
  P: PDbFileId128;
  Cnt, I: UInt32;
  Pair: TPair<TDbFileId128, Byte>;
begin
  if ((BaseView = nil) or (BaseView.GetFailedDirCount = 0)) and
     ((Frozen = nil) or (Frozen.FailedAdd.Count = 0)) and
     ((Delta = nil) or (Delta.FailedAdd.Count = 0)) then
    Exit(0);
  SetMap := TDictionary<TDbFileId128, Byte>.Create;
  try
    if BaseView <> nil then
    begin
      Cnt := BaseView.GetFailedDirCount;
      P := BaseView.GetFailedDirsPtr;
      if (Cnt > 0) and (P <> nil) then
        for I := 0 to Cnt - 1 do
          SetMap.AddOrSetValue(PDbFileId128(PByte(P) + NativeUInt(I) * SizeOf(TDbFileId128))^, 1);
    end;
    if Frozen <> nil then
    begin
      for Pair in Frozen.FailedDel do SetMap.Remove(Pair.Key);
      for Pair in Frozen.FailedAdd do SetMap.AddOrSetValue(Pair.Key, 1);
    end;
    if Delta <> nil then
    begin
      for Pair in Delta.FailedDel do SetMap.Remove(Pair.Key);
      for Pair in Delta.FailedAdd do SetMap.AddOrSetValue(Pair.Key, 1);
    end;
    Result := UInt64(SetMap.Count);
  finally
    SetMap.Free;
  end;
end;

function LayeredFindObjIdx(const BaseView: IDbMmapSnapshotView; Frozen, Delta: TDbIndexDeltaOverlay; const Id: TDbFileId128): UInt32;
begin
  if Delta <> nil then
  begin
    Result := Delta.FindNewObjIdx(Id);
    if Result <> DB_DELTA_INVALID_IDX then Exit;
  end;
  if Frozen <> nil then
  begin
    Result := Frozen.FindNewObjIdx(Id);
    if Result <> DB_DELTA_INVALID_IDX then Exit;
  end;
  if BaseView <> nil then
    Exit(BaseView.FindObjIdx(Id));
  Result := DB_DELTA_INVALID_IDX;
end;

function LayeredObjFileId(const BaseView: IDbMmapSnapshotView; Frozen, Delta: TDbIndexDeltaOverlay; ObjIdx: UInt32): TDbFileId128;
begin
  if (Delta <> nil) and Delta.TryGetObjFileId(ObjIdx, Result) then Exit;
  if (Frozen <> nil) and Frozen.TryGetObjFileId(ObjIdx, Result) then Exit;
  if BaseView <> nil then Exit(BaseView.GetObjFileId(ObjIdx));
  Result := TDbFileId128.Zero;
end;

function LayeredObjAttrs(const BaseView: IDbMmapSnapshotView; Frozen, Delta: TDbIndexDeltaOverlay; ObjIdx: UInt32): DWORD;
var
  P: PDWORD;
begin
  if (Delta <> nil) and Delta.TryGetObjAttrs(ObjIdx, Result) then Exit;
  if (Frozen <> nil) and Frozen.TryGetObjAttrs(ObjIdx, Result) then Exit;
  if BaseView <> nil then
  begin
    P := BaseView.GetObjAttrsPtr;
    if (P <> nil) and (ObjIdx < BaseView.GetObjCount) then
      Exit(PDWORD(PByte(P) + NativeUInt(ObjIdx) * 4)^);
  end;
  Result := 0;
end;

function LayeredObjFlags(const BaseView: IDbMmapSnapshotView; Frozen, Delta: TDbIndexDeltaOverlay; ObjIdx: UInt32): Byte;
var
  P: PByte;
begin
  if (Delta <> nil) and Delta.TryGetObjFlags(ObjIdx, Result) then Exit;
  if (Frozen <> nil) and Frozen.TryGetObjFlags(ObjIdx, Result) then Exit;
  if BaseView <> nil then
  begin
    P := BaseView.GetObjFlagsPtr;
    if (P <> nil) and (ObjIdx < BaseView.GetObjCount) then
      Exit((P + NativeUInt(ObjIdx))^);
  end;
  Result := 0;
end;

function LayeredObjFirstEdge(const BaseView: IDbMmapSnapshotView; Frozen, Delta: TDbIndexDeltaOverlay; ObjIdx: UInt32): UInt32;
var
  P: PUInt32;
begin
  if (Delta <> nil) and Delta.TryGetObjFirstEdge(ObjIdx, Result) then Exit;
  if (Frozen <> nil) and Frozen.TryGetObjFirstEdge(ObjIdx, Result) then Exit;
  if BaseView <> nil then
  begin
    P := BaseView.GetObjFirstEdgePtr;
    if (P <> nil) and (ObjIdx < BaseView.GetObjCount) then
      Exit(PUInt32(PByte(P) + NativeUInt(ObjIdx) * 4)^);
  end;
  Result := DB_DELTA_INVALID_IDX;
end;

function LayeredObjDirMetaIdx(const BaseView: IDbMmapSnapshotView; Frozen, Delta: TDbIndexDeltaOverlay; ObjIdx: UInt32): UInt32;
var
  P: PUInt32;
begin
  if (Delta <> nil) and Delta.TryGetObjDirMetaIdx(ObjIdx, Result) then Exit;
  if (Frozen <> nil) and Frozen.TryGetObjDirMetaIdx(ObjIdx, Result) then Exit;
  if BaseView <> nil then
  begin
    P := BaseView.GetObjDirMetaIdxPtr;
    if (P <> nil) and (ObjIdx < BaseView.GetObjCount) then
      Exit(PUInt32(PByte(P) + NativeUInt(ObjIdx) * 4)^);
  end;
  Result := 0;
end;

function LayeredObjEndOfFile(const BaseView: IDbMmapSnapshotView; Frozen, Delta: TDbIndexDeltaOverlay; ObjIdx: UInt32): UInt64;
var
  A, M: UInt64;
begin
  if (Delta <> nil) and Delta.TryGetObjColdMeta(ObjIdx, Result, A, M) then Exit;
  if (Frozen <> nil) and Frozen.TryGetObjColdMeta(ObjIdx, Result, A, M) then Exit;
  if BaseView <> nil then Exit(BaseView.GetObjEndOfFile(ObjIdx));
  Result := 0;
end;

function LayeredObjAllocSize(const BaseView: IDbMmapSnapshotView; Frozen, Delta: TDbIndexDeltaOverlay; ObjIdx: UInt32): UInt64;
var
  E, M: UInt64;
begin
  if (Delta <> nil) and Delta.TryGetObjColdMeta(ObjIdx, E, Result, M) then Exit;
  if (Frozen <> nil) and Frozen.TryGetObjColdMeta(ObjIdx, E, Result, M) then Exit;
  if BaseView <> nil then Exit(BaseView.GetObjAllocSize(ObjIdx));
  Result := 0;
end;

function LayeredObjLastWriteUtc(const BaseView: IDbMmapSnapshotView; Frozen, Delta: TDbIndexDeltaOverlay; ObjIdx: UInt32): UInt64;
var
  E, A: UInt64;
begin
  if (Delta <> nil) and Delta.TryGetObjColdMeta(ObjIdx, E, A, Result) then Exit;
  if (Frozen <> nil) and Frozen.TryGetObjColdMeta(ObjIdx, E, A, Result) then Exit;
  if BaseView <> nil then Exit(BaseView.GetObjLastWriteUtc(ObjIdx));
  Result := 0;
end;

function LayeredDirMeta(const BaseView: IDbMmapSnapshotView; Frozen, Delta: TDbIndexDeltaOverlay; DirMetaIdx: UInt32): TDbDirMetaRow;
var
  P: PDbDirMetaRow;
begin
  if DirMetaIdx = 0 then Exit(System.Default(TDbDirMetaRow));
  if (Delta <> nil) and Delta.TryGetDirMeta(DirMetaIdx, Result) then Exit;
  if (Frozen <> nil) and Frozen.TryGetDirMeta(DirMetaIdx, Result) then Exit;
  if BaseView <> nil then
  begin
    P := BaseView.GetDirMetasPtr;
    if (P <> nil) and (DirMetaIdx <= BaseView.GetDirMetaCount) then
      Exit(PDbDirMetaRow(PByte(P) + NativeUInt(DirMetaIdx - 1) * SizeOf(TDbDirMetaRow))^);
  end;
  Result := System.Default(TDbDirMetaRow);
end;

function LayeredEdgeParent(const BaseView: IDbMmapSnapshotView; Frozen, Delta: TDbIndexDeltaOverlay; EdgeIdx: UInt32): UInt32;
var
  C, N, NS, NO: UInt32;
  St: Byte;
  P: PUInt32;
begin
  if (Delta <> nil) and Delta.TryGetNewEdge(EdgeIdx, Result, C, N, NS, NO, St) then Exit;
  if (Frozen <> nil) and Frozen.TryGetNewEdge(EdgeIdx, Result, C, N, NS, NO, St) then Exit;
  if BaseView <> nil then
  begin
    P := BaseView.GetEdgeParentPtr;
    if (P <> nil) and (EdgeIdx < BaseView.GetEdgeCount) then
      Exit(PUInt32(PByte(P) + NativeUInt(EdgeIdx) * 4)^);
  end;
  Result := DB_DELTA_INVALID_IDX;
end;

function LayeredEdgeChild(const BaseView: IDbMmapSnapshotView; Frozen, Delta: TDbIndexDeltaOverlay; EdgeIdx: UInt32): UInt32;
var
  Par, N, NS, NO: UInt32;
  St: Byte;
  P: PUInt32;
begin
  if (Delta <> nil) and Delta.TryGetNewEdge(EdgeIdx, Par, Result, N, NS, NO, St) then Exit;
  if (Frozen <> nil) and Frozen.TryGetNewEdge(EdgeIdx, Par, Result, N, NS, NO, St) then Exit;
  if BaseView <> nil then
  begin
    P := BaseView.GetEdgeChildPtr;
    if (P <> nil) and (EdgeIdx < BaseView.GetEdgeCount) then
      Exit(PUInt32(PByte(P) + NativeUInt(EdgeIdx) * 4)^);
  end;
  Result := DB_DELTA_INVALID_IDX;
end;

function LayeredEdgeNameId(const BaseView: IDbMmapSnapshotView; Frozen, Delta: TDbIndexDeltaOverlay; EdgeIdx: UInt32): UInt32;
var
  Par, C, NS, NO: UInt32;
  St: Byte;
  P: PUInt32;
begin
  if (Delta <> nil) and Delta.TryGetNewEdge(EdgeIdx, Par, C, Result, NS, NO, St) then Exit;
  if (Frozen <> nil) and Frozen.TryGetNewEdge(EdgeIdx, Par, C, Result, NS, NO, St) then Exit;
  if BaseView <> nil then
  begin
    P := BaseView.GetEdgeNameIdPtr;
    if (P <> nil) and (EdgeIdx < BaseView.GetEdgeCount) then
      Exit(PUInt32(PByte(P) + NativeUInt(EdgeIdx) * 4)^);
  end;
  Result := 0;
end;

function LayeredEdgeNextSibling(const BaseView: IDbMmapSnapshotView; Frozen, Delta: TDbIndexDeltaOverlay; EdgeIdx: UInt32): UInt32;
var
  Par, C, N, NO: UInt32;
  St: Byte;
  P: PUInt32;
begin
  if (Delta <> nil) and Delta.TryGetNewEdge(EdgeIdx, Par, C, N, Result, NO, St) then Exit;
  if (Frozen <> nil) and Frozen.TryGetNewEdge(EdgeIdx, Par, C, N, Result, NO, St) then Exit;
  if BaseView <> nil then
  begin
    P := BaseView.GetEdgeNextSiblingPtr;
    if (P <> nil) and (EdgeIdx < BaseView.GetEdgeCount) then
      Exit(PUInt32(PByte(P) + NativeUInt(EdgeIdx) * 4)^);
  end;
  Result := DB_DELTA_INVALID_IDX;
end;

function LayeredEdgeNextObjEdge(const BaseView: IDbMmapSnapshotView; Frozen, Delta: TDbIndexDeltaOverlay; EdgeIdx: UInt32): UInt32;
var
  Par, C, N, NS: UInt32;
  St: Byte;
  P: PUInt32;
begin
  if (Delta <> nil) and Delta.TryGetNewEdge(EdgeIdx, Par, C, N, NS, Result, St) then Exit;
  if (Frozen <> nil) and Frozen.TryGetNewEdge(EdgeIdx, Par, C, N, NS, Result, St) then Exit;
  if BaseView <> nil then
  begin
    P := BaseView.GetEdgeNextObjEdgePtr;
    if (P <> nil) and (EdgeIdx < BaseView.GetEdgeCount) then
      Exit(PUInt32(PByte(P) + NativeUInt(EdgeIdx) * 4)^);
  end;
  Result := DB_DELTA_INVALID_IDX;
end;

function LayeredEdgeState(const BaseView: IDbMmapSnapshotView; Frozen, Delta: TDbIndexDeltaOverlay; EdgeIdx: UInt32): Byte;
var
  P: PByte;
begin
  if (Delta <> nil) and Delta.TryGetEdgeState(EdgeIdx, Result) then Exit;
  if (Frozen <> nil) and Frozen.TryGetEdgeState(EdgeIdx, Result) then Exit;
  if BaseView <> nil then
  begin
    P := BaseView.GetEdgeStatePtr;
    if (P <> nil) and (EdgeIdx < BaseView.GetEdgeCount) then
      Exit((P + NativeUInt(EdgeIdx))^);
  end;
  Result := $80; // DB_EDGE_DELETED
end;

function LayeredName(const BaseView: IDbMmapSnapshotView; Frozen, Delta: TDbIndexDeltaOverlay; NameId: UInt32): string;
begin
  if (BaseView <> nil) and (NameId < BaseView.GetNameCount) then Exit(BaseView.GetName(NameId));
  if (Frozen <> nil) and Frozen.TryGetNewName(NameId, Result) then Exit;
  if (Delta <> nil) and Delta.TryGetNewName(NameId, Result) then Exit;
  Result := '';
end;

end.
