unit IndexSvc.MmapStore;

{ ============================================================================
  IndexSvc.MmapStore - 28-Section 4096B-Aligned Read-Only Mmap Snapshot (v2)

  Gate 0:
  1. 复用检查：现有最近邻是 Tools/IndexService/IndexSvc.Snapshot.pas（v1 序列化落盘）。
  2. 不复用理由：IndexSvc.Snapshot.pas 已达 935 行且只承担 v1 全量堆数组导入导出；
     v2 28 段 4096B 页对齐 ABI、Win32 CreateFileMappingW/MapViewOfFile 64KB 粒度对齐
     写槽、流式 CRC 校验与 .current 崩溃恢复需独立内聚单元，严守所有 .pas <= 2000 行红线。
  3. 落位：DeepBase/Tools/IndexService/IndexSvc.MmapStore.pas（Tools/IndexService/）。

  Design invariants (Astra 6.3 2-round converged):
    - Fixed 28-section ABI (25 hot sections + 3 cold tail sections: EndOfFile,
      AllocSize, LastWriteUtc) aligned to 4096-byte page boundaries.
    - Explicit packed little-endian header (<= 4096B) with HeaderCrc32C,
      HashAlgoVersion = 1, and trailing FileCrc32C over [0 .. FileSize - 4).
    - Strict overflow-checked validation of all 28 sections, NameOffsets
      monotonicity, strictly ascending PinyinNameIds & V3HiObjIdx, power-of-two
      hash capacities, and bounded open-addressing probes.
    - Crash-safe .current pointer (DBCUR001 + RecordCrc32C + basename-only check)
      with fallback scan over vol-<safe>.g*.dbidx descending before any cleanup.
    - File-backed 64KB-granularity MapViewOfFile(FILE_MAP_WRITE) hash-slot
      population: 0 Private Commit during compaction even at multi-million scale.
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
  DB_MMAP_MAGIC: array[0..7] of AnsiChar = 'DBIDX002';
  DB_MMAP_VERSION: UInt32 = 2;
  DB_MMAP_HASH_ALGO_V1: UInt32 = 1;
  DB_MMAP_PAGE_ALIGN: UInt64 = 4096;
  DB_MMAP_SECTION_COUNT = 28;

  DB_CURRENT_MAGIC: array[0..7] of AnsiChar = 'DBCUR001';

  // Section indices (0..24 hot, 25..27 cold tail)
  DB_SEC_NAME_OFFSETS       = 0;
  DB_SEC_NAME_ARENA         = 1;
  DB_SEC_SURROGATE_BLOB     = 2;
  DB_SEC_PINYIN_NAME_IDS    = 3;
  DB_SEC_PINYIN_ENTRIES     = 4;
  DB_SEC_PINYIN_TOKENS      = 5;
  DB_SEC_PINYIN_READINGS    = 6;
  DB_SEC_PINYIN_INITIALS    = 7;
  DB_SEC_OBJ_FILEID_LO      = 8;
  DB_SEC_OBJ_ATTRS          = 9;
  DB_SEC_OBJ_FLAGS          = 10;
  DB_SEC_OBJ_FIRST_EDGE     = 11;
  DB_SEC_OBJ_DIRMETA_IDX    = 12;
  DB_SEC_V3HI_OBJ_IDX       = 13;
  DB_SEC_V3HI_VALS          = 14;
  DB_SEC_DIR_METAS          = 15;
  DB_SEC_EDGE_PARENT_OBJ    = 16;
  DB_SEC_EDGE_CHILD_OBJ     = 17;
  DB_SEC_EDGE_NAME_ID       = 18;
  DB_SEC_EDGE_NEXT_SIBLING  = 19;
  DB_SEC_EDGE_NEXT_OBJ_EDGE = 20;
  DB_SEC_EDGE_STATE         = 21;
  DB_SEC_ID_SLOTS           = 22;
  DB_SEC_NAME_SLOTS         = 23;
  DB_SEC_FAILED_DIRS        = 24;
  // Cold tail sections (25..27) - NEVER touched by normal filename/pinyin search
  DB_SEC_OBJ_END_OF_FILE    = 25;
  DB_SEC_OBJ_ALLOC_SIZE     = 26;
  DB_SEC_OBJ_LAST_WRITE_UTC = 27;

  DB_SEC_FLAG_COLD = $00000001;

type
  PDbFileId128 = ^TDbFileId128;
  PDbDirMetaRow = ^TDbDirMetaRow;
  TDbDirMetaRow = packed record
    FirstChildEdge: UInt32;
    DirVersion: UInt32;
    SecurityEpoch: UInt32;
  end;

  TDbMmapSectionDesc = packed record
    SectionId: UInt32;
    ElemSize: UInt32;
    ElemCount: UInt32;
    Flags: UInt32;
    FileOffset: UInt64;
    ByteLength: UInt64;
    SectionCrc32C: UInt32;
    Reserved: UInt32;
  end;

  TDbMmapHeaderV2 = packed record
    Magic: array[0..7] of AnsiChar;
    FormatVersion: UInt32;
    HeaderSize: UInt32;
    HashAlgoVersion: UInt32;
    Flags: UInt32;
    Generation: UInt64;
    VolumeSerial: UInt64;
    AppliedJournalId: UInt64;
    AppliedUsn: Int64;
    RootFileId: TDbFileId128;
    ObjCount: UInt32;
    DirMetaCount: UInt32;
    EdgeCount: UInt32;
    NameCount: UInt32;
    NameArenaLen: UInt32;
    IdSlotCap: UInt32;
    NameSlotCap: UInt32;
    V3HiCount: UInt32;
    PinyinEntryCount: UInt32;
    PinyinTokenCount: UInt32;
    PinyinReadingCount: UInt32;
    PinyinInitCount: UInt32;
    FailedDirCount: UInt32;
    SurrogateCount: UInt32;
    DeadEdgeCount: UInt32;
    SectionCount: UInt32;
    VolumeGuidLen: UInt16;
    DriveRootLen: UInt16;
    VolumeGuidUtf8: array[0..255] of Byte;
    DriveRootUtf8: array[0..63] of Byte;
    Sections: array[0..DB_MMAP_SECTION_COUNT - 1] of TDbMmapSectionDesc;
    HeaderCrc32C: UInt32;
  end;

  TDbCurrentPointerRec = packed record
    Magic: array[0..7] of AnsiChar;
    FormatVersion: UInt32;
    FileCrc32C: UInt32;
    Generation: UInt64;
    FileSize: UInt64;
    FileNameLen: UInt16;
    Reserved: UInt16;
    FileNameUtf8: array[0..191] of Byte;
    RecordCrc32C: UInt32;
  end;

  IDbMmapSnapshotView = interface
    ['{D47C4A22-539E-4B1B-9F70-B19F88A16E22}']
    function GetFilePath: string;
    function GetFileSize: UInt64;
    function GetFileCrc32C: UInt32;
    function GetGeneration: UInt64;
    function GetVolumeGuid: string;
    function GetDriveRoot: string;
    function GetVolumeSerial: UInt64;
    function GetAppliedJournalId: UInt64;
    function GetAppliedUsn: Int64;
    function GetRootFileId: TDbFileId128;

    function GetObjCount: UInt32;
    function GetDirMetaCount: UInt32;
    function GetEdgeCount: UInt32;
    function GetNameCount: UInt32;
    function GetNameArenaLen: UInt32;
    function GetV3HiCount: UInt32;
    function GetDeadEdgeCount: UInt32;
    function GetIdSlotCap: UInt32;
    function GetNameSlotCap: UInt32;

    // Raw section pointers (valid for lifetime of interface reference)
    function GetNameOffsetsPtr: PUInt32;
    function GetNameArenaPtr: PByte;
    function GetPinyinView: TDbPinyinMappedView;
    function GetObjFileIdLoPtr: PUInt64;
    function GetObjAttrsPtr: PDWORD;
    function GetObjFlagsPtr: PByte;
    function GetObjFirstEdgePtr: PUInt32;
    function GetObjDirMetaIdxPtr: PUInt32;
    function GetV3HiObjIdxPtr: PUInt32;
    function GetV3HiValsPtr: PUInt64;
    function GetDirMetasPtr: PDbDirMetaRow;
    function GetEdgeParentPtr: PUInt32;
    function GetEdgeChildPtr: PUInt32;
    function GetEdgeNameIdPtr: PUInt32;
    function GetEdgeNextSiblingPtr: PUInt32;
    function GetEdgeNextObjEdgePtr: PUInt32;
    function GetEdgeStatePtr: PByte;
    function GetIdSlotsPtr: PUInt32;
    function GetNameSlotsPtr: PUInt32;
    function GetFailedDirsPtr: PDbFileId128;
    // Explicit cold tail pointers
    function GetObjEndOfFilePtr: PUInt64;
    function GetObjAllocSizePtr: PUInt64;
    function GetObjLastWriteUtcPtr: PUInt64;

    // High-level zero-copy accessors
    function GetObjFileId(ObjIdx: UInt32): TDbFileId128;
    function GetObjEndOfFile(ObjIdx: UInt32): UInt64;
    function GetObjAllocSize(ObjIdx: UInt32): UInt64;
    function GetObjLastWriteUtc(ObjIdx: UInt32): UInt64;
    function FindObjIdx(const Id: TDbFileId128): UInt32;
    function FindNameId(IsSurr: Boolean; const RawName: string;
      Utf8Ptr: PByte; Utf8Len: Integer; HashVal: UInt64): UInt32;
    function GetName(NameId: UInt32): string;
    function HasSurrogateName(NameId: UInt32): Boolean;
    function TryGetSurrogateName(NameId: UInt32; out Text: string): Boolean;
    function GetSurrogateCount: Integer;
    procedure ExportSurrogates(out Ids: TArray<UInt32>; out Texts: TArray<string>);
    function GetFailedDirCount: UInt32;

    procedure MarkRetireOnFree;
  end;

  TDbMmapHashPopulateProc = reference to procedure(Slots: PUInt32; SlotCap: UInt32);

function ComputeMmapCrc32C(Seed: UInt32; Data: PByte; Len: NativeUInt): UInt32;
function HashFileIdV1(const Id: TDbFileId128): UInt64; inline;
function HashBytesV1(P: PByte; Len: Integer): UInt64; inline;
function AlignUp4096(Val: UInt64): UInt64; inline;
function NextPowerOfTwoCap(MinNeeded: UInt64): UInt32;
function VolumeSafeToken(const VolumeGuid: string): string;
function GenSnapshotFileName(const VolSafe: string; Generation: UInt64): string;
function CurrentPointerFilePath(const DataDir, VolSafe: string): string;

function PopulateFileBackedSectionWrite(hFile: THandle; FileOffset, ByteLength: UInt64;
  SlotCap: UInt32; const Populate: TDbMmapHashPopulateProc; out ErrorMessage: string): Boolean;
function ComputeFileCrc32CStreaming(const FilePath: string; BodyBytes: UInt64;
  out CalcCrc: UInt32; out ErrorMessage: string): Boolean;
function FinalizeFileFooterCrc32C(const FilePath: string; out FileSize: UInt64;
  out FileCrc: UInt32; out ErrorMessage: string): Boolean;

function OpenMmapSnapshotView(const FilePath: string;
  out View: IDbMmapSnapshotView; out ErrorMessage: string): Boolean;

function WriteCurrentPointerAtomic(const DataDir, VolSafe: string;
  Generation: UInt64; const GenFileName: string; FileSize: UInt64;
  FileCrc32C: UInt32; out ErrorMessage: string): Boolean;
function ReadCurrentPointer(const DataDir, VolSafe: string;
  out Generation: UInt64; out GenFileName: string; out FileSize: UInt64;
  out FileCrc32C: UInt32; out ErrorMessage: string): Boolean;

function OpenBestSnapshotView(const DataDir, VolSafe: string;
  const LiveJournal: TDbUsnJournalInfo; CheckJournal: Boolean;
  out View: IDbMmapSnapshotView; out Generation: UInt64;
  out ErrorMessage: string): Boolean;
procedure CleanupOrphanSnapshotFiles(const DataDir, VolSafe: string;
  ActiveGeneration: UInt64);

implementation

const
  CMoveFileReplaceExisting = $00000001;
  CMoveFileWriteThrough = $00000008;
  CInvalidIdx = UInt32($FFFFFFFF);
  CSecElemSizes: array[0..DB_MMAP_SECTION_COUNT - 1] of UInt32 = (
    4,  // 0  NameOffsets
    1,  // 1  NameArena
    1,  // 2  SurrogateBlob
    4,  // 3  PinyinNameIds
    12, // 4  PinyinEntries
    8,  // 5  PinyinTokens
    2,  // 6  PinyinReadings
    1,  // 7  PinyinInitials
    8,  // 8  ObjFileIdLo
    4,  // 9  ObjAttrs
    1,  // 10 ObjFlags
    4,  // 11 ObjFirstEdge
    4,  // 12 ObjDirMetaIdx
    4,  // 13 V3HiObjIdx
    8,  // 14 V3HiVals
    12, // 15 DirMetas
    4,  // 16 EdgeParentObj
    4,  // 17 EdgeChildObj
    4,  // 18 EdgeNameId
    4,  // 19 EdgeNextSibling
    4,  // 20 EdgeNextObjEdge
    1,  // 21 EdgeState
    4,  // 22 IdSlots
    4,  // 23 NameSlots
    16, // 24 FailedDirs
    8,  // 25 ObjEndOfFile (cold)
    8,  // 26 ObjAllocSize (cold)
    8   // 27 ObjLastWriteUtc (cold)
  );

var
  GMmapCrcTable: array[0..255] of UInt32;
  GMmapCrcReady: Boolean = False;

procedure EnsureMmapCrcTable;
var
  I, J, C: UInt32;
begin
  if GMmapCrcReady then
    Exit;
  for I := 0 to 255 do
  begin
    C := I;
    for J := 0 to 7 do
      if (C and 1) <> 0 then
        C := (C shr 1) xor $82F63B78
      else
        C := C shr 1;
    GMmapCrcTable[I] := C;
  end;
  GMmapCrcReady := True;
end;

function ComputeMmapCrc32C(Seed: UInt32; Data: PByte; Len: NativeUInt): UInt32;
var
  I: NativeUInt;
begin
  EnsureMmapCrcTable;
  Result := not Seed;
  for I := 0 to Len - 1 do
    Result := (Result shr 8) xor GMmapCrcTable[(Result xor Data[I]) and $FF];
  Result := not Result;
end;

function HashFileIdV1(const Id: TDbFileId128): UInt64;
var
  H: UInt64;
begin
  H := Id.Lo xor (Id.Hi * UInt64($9E3779B97F4A7C15));
  H := (H xor (H shr 30)) * UInt64($BF58476D1CE4E5B9);
  H := (H xor (H shr 27)) * UInt64($94D049BB133111EB);
  Result := H xor (H shr 31);
end;

function HashBytesV1(P: PByte; Len: Integer): UInt64;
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

function AlignUp4096(Val: UInt64): UInt64;
begin
  Result := (Val + (DB_MMAP_PAGE_ALIGN - 1)) and (not (DB_MMAP_PAGE_ALIGN - 1));
end;

function IsPowerOfTwoU32(V: UInt32): Boolean; inline;
begin
  Result := (V > 0) and ((V and (V - 1)) = 0);
end;

function NextPowerOfTwoCap(MinNeeded: UInt64): UInt32;
var
  Cap: UInt64;
begin
  Cap := 1024;
  while (Cap < UInt64($40000000)) and (Cap * 3 < (MinNeeded + 1) * 4) do
    Cap := Cap shl 1;
  Result := UInt32(Cap);
end;

function AddUInt64Checked(A, B: UInt64; out Sum: UInt64): Boolean; inline;
begin
  if A > High(UInt64) - B then
  begin
    Sum := 0;
    Exit(False);
  end;
  Sum := A + B;
  Result := True;
end;

function MulUInt64Checked(A, B: UInt64; out Prod: UInt64): Boolean; inline;
begin
  if (A <> 0) and (B > High(UInt64) div A) then
  begin
    Prod := 0;
    Exit(False);
  end;
  Prod := A * B;
  Result := True;
end;

function VolumeSafeToken(const VolumeGuid: string): string;
var
  I: Integer;
  Ch: Char;
begin
  Result := '';
  for I := 1 to Length(VolumeGuid) do
  begin
    Ch := VolumeGuid[I];
    if CharInSet(Ch, ['0'..'9', 'a'..'z', 'A'..'Z', '-']) then
      Result := Result + LowerCase(Ch);
  end;
  if Result = '' then
    Result := 'vol';
end;

function GenSnapshotFileName(const VolSafe: string; Generation: UInt64): string;
begin
  Result := Format('vol-%s.g%u.dbidx', [VolSafe, Generation]);
end;

function CurrentPointerFilePath(const DataDir, VolSafe: string): string;
begin
  Result := IncludeTrailingPathDelimiter(DataDir) + 'vol-' + VolSafe + '.current';
end;

function IsSafeGenFileName(const VolSafe, Name: string): Boolean;
var
  Prefix, Suffix, NumPart: string;
  GenVal: UInt64;
begin
  Result := False;
  if (Pos('\', Name) > 0) or (Pos('/', Name) > 0) or (Pos(':', Name) > 0) or
     (Pos('..', Name) > 0) then
    Exit;
  Prefix := 'vol-' + VolSafe + '.g';
  Suffix := '.dbidx';
  if (Length(Name) <= Length(Prefix) + Length(Suffix)) then
    Exit;
  if (not SameText(Copy(Name, 1, Length(Prefix)), Prefix)) or
     (not SameText(Copy(Name, Length(Name) - Length(Suffix) + 1, Length(Suffix)), Suffix)) then
    Exit;
  NumPart := Copy(Name, Length(Prefix) + 1, Length(Name) - Length(Prefix) - Length(Suffix));
  Result := TryStrToUInt64(NumPart, GenVal) and (GenVal > 0);
end;

function TryParseGenFromFileName(const VolSafe, Name: string; out GenVal: UInt64): Boolean;
var
  Prefix, Suffix, NumPart: string;
begin
  GenVal := 0;
  if not IsSafeGenFileName(VolSafe, Name) then
    Exit(False);
  Prefix := 'vol-' + VolSafe + '.g';
  Suffix := '.dbidx';
  NumPart := Copy(Name, Length(Prefix) + 1, Length(Name) - Length(Prefix) - Length(Suffix));
  Result := TryStrToUInt64(NumPart, GenVal) and (GenVal > 0);
end;

function PopulateFileBackedSectionWrite(hFile: THandle; FileOffset, ByteLength: UInt64;
  SlotCap: UInt32; const Populate: TDbMmapHashPopulateProc; out ErrorMessage: string): Boolean;
var
  SI: TSystemInfo;
  Gran, MapOff, DeltaOff, MapBytes: UInt64;
  hMap: THandle;
  ViewPtr: Pointer;
  SlotPtr: PUInt32;
begin
  ErrorMessage := '';
  if (ByteLength = 0) or (SlotCap = 0) then
    Exit(True);
  GetSystemInfo(SI);
  Gran := SI.dwAllocationGranularity;
  if Gran = 0 then
    Gran := 65536;
  MapOff := (FileOffset div Gran) * Gran;
  DeltaOff := FileOffset - MapOff;
  if not AddUInt64Checked(DeltaOff, ByteLength, MapBytes) then
  begin
    ErrorMessage := 'Map window overflow';
    Exit(False);
  end;
  if MapBytes > UInt64(High(NativeUInt)) then
  begin
    ErrorMessage := 'Map window exceeds NativeUInt';
    Exit(False);
  end;

  hMap := CreateFileMappingW(hFile, nil, PAGE_READWRITE, 0, 0, nil);
  if hMap = 0 then
  begin
    ErrorMessage := Format('CreateFileMappingW(PAGE_READWRITE) failed (%u)', [GetLastError]);
    Exit(False);
  end;
  try
    ViewPtr := MapViewOfFile(hMap, FILE_MAP_READ or FILE_MAP_WRITE,
      DWORD(MapOff shr 32), DWORD(MapOff and $FFFFFFFF), NativeUInt(MapBytes));
    if ViewPtr = nil then
    begin
      ErrorMessage := Format('MapViewOfFile(FILE_MAP_WRITE) failed (%u)', [GetLastError]);
      Exit(False);
    end;
    try
      SlotPtr := PUInt32(PByte(ViewPtr) + NativeUInt(DeltaOff));
      FillChar(SlotPtr^, NativeUInt(ByteLength), 0);
      Populate(SlotPtr, SlotCap);
      if not FlushViewOfFile(ViewPtr, NativeUInt(MapBytes)) then
      begin
        ErrorMessage := Format('FlushViewOfFile failed (%u)', [GetLastError]);
        Exit(False);
      end;
    finally
      UnmapViewOfFile(ViewPtr);
    end;
  finally
    CloseHandle(hMap);
  end;
  if not FlushFileBuffers(hFile) then
  begin
    ErrorMessage := Format('FlushFileBuffers after hash slot write failed (%u)', [GetLastError]);
    Exit(False);
  end;
  Result := True;
end;

function ComputeFileCrc32CStreaming(const FilePath: string; BodyBytes: UInt64;
  out CalcCrc: UInt32; out ErrorMessage: string): Boolean;
const
  CBufSize = 262144;
var
  hFile: THandle;
  Buf: TBytes;
  Remaining: UInt64;
  ToRead, Got: DWORD;
begin
  CalcCrc := 0;
  ErrorMessage := '';
  hFile := CreateFileW(PWideChar(FilePath), GENERIC_READ,
    FILE_SHARE_READ or FILE_SHARE_DELETE, nil, OPEN_EXISTING,
    FILE_ATTRIBUTE_NORMAL or FILE_FLAG_SEQUENTIAL_SCAN, 0);
  if hFile = INVALID_HANDLE_VALUE then
  begin
    ErrorMessage := Format('Open for CRC failed (%u)', [GetLastError]);
    Exit(False);
  end;
  try
    SetLength(Buf, CBufSize);
    Remaining := BodyBytes;
    while Remaining > 0 do
    begin
      if Remaining > CBufSize then
        ToRead := CBufSize
      else
        ToRead := DWORD(Remaining);
      Got := 0;
      if (not ReadFile(hFile, Buf[0], ToRead, Got, nil)) or (Got = 0) then
      begin
        ErrorMessage := Format('ReadFile for CRC failed (%u)', [GetLastError]);
        Exit(False);
      end;
      CalcCrc := ComputeMmapCrc32C(CalcCrc, @Buf[0], NativeUInt(Got));
      Dec(Remaining, Got);
    end;
    Result := True;
  finally
    CloseHandle(hFile);
  end;
end;

function FinalizeFileFooterCrc32C(const FilePath: string; out FileSize: UInt64;
  out FileCrc: UInt32; out ErrorMessage: string): Boolean;
var
  hFile: THandle;
  SizeI64: Int64;
  Written: DWORD;
begin
  FileSize := 0;
  FileCrc := 0;
  ErrorMessage := '';
  // Query body size via independent sequential read pass first
  hFile := CreateFileW(PWideChar(FilePath), GENERIC_READ,
    FILE_SHARE_READ or FILE_SHARE_DELETE, nil, OPEN_EXISTING,
    FILE_ATTRIBUTE_NORMAL, 0);
  if hFile = INVALID_HANDLE_VALUE then
  begin
    ErrorMessage := Format('Open for footer size failed (%u)', [GetLastError]);
    Exit(False);
  end;
  try
    SizeI64 := 0;
    if not GetFileSizeEx(hFile, SizeI64) then
    begin
      ErrorMessage := Format('GetFileSizeEx failed (%u)', [GetLastError]);
      Exit(False);
    end;
    FileSize := UInt64(SizeI64);
  finally
    CloseHandle(hFile);
  end;
  if FileSize < DB_MMAP_PAGE_ALIGN then
  begin
    ErrorMessage := 'Snapshot body smaller than header page';
    Exit(False);
  end;
  if not ComputeFileCrc32CStreaming(FilePath, FileSize, FileCrc, ErrorMessage) then
    Exit(False);

  hFile := CreateFileW(PWideChar(FilePath), GENERIC_WRITE, 0, nil, OPEN_EXISTING,
    FILE_ATTRIBUTE_NORMAL, 0);
  if hFile = INVALID_HANDLE_VALUE then
  begin
    ErrorMessage := Format('Open for footer write failed (%u)', [GetLastError]);
    Exit(False);
  end;
  try
    if not SetFilePointerEx(hFile, 0, nil, FILE_END) then
    begin
      ErrorMessage := Format('Seek to footer failed (%u)', [GetLastError]);
      Exit(False);
    end;
    Written := 0;
    if (not WriteFile(hFile, FileCrc, SizeOf(FileCrc), Written, nil)) or (Written <> SizeOf(FileCrc)) then
    begin
      ErrorMessage := Format('Write footer CRC failed (%u)', [GetLastError]);
      Exit(False);
    end;
    if not FlushFileBuffers(hFile) then
    begin
      ErrorMessage := Format('FlushFileBuffers after footer CRC failed (%u)', [GetLastError]);
      Exit(False);
    end;
    Inc(FileSize, SizeOf(FileCrc));
    Result := True;
  finally
    CloseHandle(hFile);
  end;
end;

{ TDbMmapSnapshotView }

type
  TDbMmapSnapshotView = class(TInterfacedObject, IDbMmapSnapshotView)
  private
    FFilePath: string;
    FFileSize: UInt64;
    FFileCrc32C: UInt32;
    FFileHandle: THandle;
    FMapHandle: THandle;
    FBasePtr: PByte;
    FRetireOnFree: Integer;
    FHeader: TDbMmapHeaderV2;
    FVolumeGuid: string;
    FDriveRoot: string;
    FPinyinView: TDbPinyinMappedView;
    FSurrogateNames: TDictionary<UInt32, string>;
    function SecPtr(SecIdx: Integer): PByte; inline;
    function ParseSurrogates(out Err: string): Boolean;
  public
    constructor Create(const AFilePath: string; AFileSize: UInt64; AFileCrc: UInt32;
      AFileHandle, AMapHandle: THandle; ABasePtr: PByte; const AHeader: TDbMmapHeaderV2);
    destructor Destroy; override;
    function ValidateInternalStructures(out Err: string): Boolean;

    function GetFilePath: string;
    function GetFileSize: UInt64;
    function GetFileCrc32C: UInt32;
    function GetGeneration: UInt64;
    function GetVolumeGuid: string;
    function GetDriveRoot: string;
    function GetVolumeSerial: UInt64;
    function GetAppliedJournalId: UInt64;
    function GetAppliedUsn: Int64;
    function GetRootFileId: TDbFileId128;

    function GetObjCount: UInt32;
    function GetDirMetaCount: UInt32;
    function GetEdgeCount: UInt32;
    function GetNameCount: UInt32;
    function GetNameArenaLen: UInt32;
    function GetV3HiCount: UInt32;
    function GetDeadEdgeCount: UInt32;
    function GetIdSlotCap: UInt32;
    function GetNameSlotCap: UInt32;

    function GetNameOffsetsPtr: PUInt32;
    function GetNameArenaPtr: PByte;
    function GetPinyinView: TDbPinyinMappedView;
    function GetObjFileIdLoPtr: PUInt64;
    function GetObjAttrsPtr: PDWORD;
    function GetObjFlagsPtr: PByte;
    function GetObjFirstEdgePtr: PUInt32;
    function GetObjDirMetaIdxPtr: PUInt32;
    function GetV3HiObjIdxPtr: PUInt32;
    function GetV3HiValsPtr: PUInt64;
    function GetDirMetasPtr: PDbDirMetaRow;
    function GetEdgeParentPtr: PUInt32;
    function GetEdgeChildPtr: PUInt32;
    function GetEdgeNameIdPtr: PUInt32;
    function GetEdgeNextSiblingPtr: PUInt32;
    function GetEdgeNextObjEdgePtr: PUInt32;
    function GetEdgeStatePtr: PByte;
    function GetIdSlotsPtr: PUInt32;
    function GetNameSlotsPtr: PUInt32;
    function GetFailedDirsPtr: PDbFileId128;
    function GetObjEndOfFilePtr: PUInt64;
    function GetObjAllocSizePtr: PUInt64;
    function GetObjLastWriteUtcPtr: PUInt64;

    function GetObjFileId(ObjIdx: UInt32): TDbFileId128;
    function GetObjEndOfFile(ObjIdx: UInt32): UInt64;
    function GetObjAllocSize(ObjIdx: UInt32): UInt64;
    function GetObjLastWriteUtc(ObjIdx: UInt32): UInt64;
    function FindObjIdx(const Id: TDbFileId128): UInt32;
    function FindNameId(IsSurr: Boolean; const RawName: string;
      Utf8Ptr: PByte; Utf8Len: Integer; HashVal: UInt64): UInt32;
    function GetName(NameId: UInt32): string;
    function HasSurrogateName(NameId: UInt32): Boolean;
    function TryGetSurrogateName(NameId: UInt32; out Text: string): Boolean;
    function GetSurrogateCount: Integer;
    procedure ExportSurrogates(out Ids: TArray<UInt32>; out Texts: TArray<string>);
    function GetFailedDirCount: UInt32;

    procedure MarkRetireOnFree;
  end;

function Utf8BufToString(P: PByte; Len: Integer): string;
var
  Tmp: UTF8String;
begin
  if (Len <= 0) or (P = nil) then
    Exit('');
  SetLength(Tmp, Len);
  Move(P^, Tmp[1], Len);
  Result := string(Tmp);
end;

constructor TDbMmapSnapshotView.Create(const AFilePath: string; AFileSize: UInt64;
  AFileCrc: UInt32; AFileHandle, AMapHandle: THandle; ABasePtr: PByte;
  const AHeader: TDbMmapHeaderV2);
begin
  inherited Create;
  FFilePath := AFilePath;
  FFileSize := AFileSize;
  FFileCrc32C := AFileCrc;
  FFileHandle := AFileHandle;
  FMapHandle := AMapHandle;
  FBasePtr := ABasePtr;
  FHeader := AHeader;
  FRetireOnFree := 0;
  FSurrogateNames := TDictionary<UInt32, string>.Create;

  FVolumeGuid := Utf8BufToString(@FHeader.VolumeGuidUtf8[0], FHeader.VolumeGuidLen);
  FDriveRoot := Utf8BufToString(@FHeader.DriveRootUtf8[0], FHeader.DriveRootLen);

  FPinyinView.Clear;
  FPinyinView.NameIds := PUInt32(SecPtr(DB_SEC_PINYIN_NAME_IDS));
  FPinyinView.Entries := PDbPinyinNamePoolEntry(SecPtr(DB_SEC_PINYIN_ENTRIES));
  FPinyinView.Tokens := PDbPinyinPoolToken(SecPtr(DB_SEC_PINYIN_TOKENS));
  FPinyinView.Readings := System.PWord(SecPtr(DB_SEC_PINYIN_READINGS));
  FPinyinView.Initials := PByte(SecPtr(DB_SEC_PINYIN_INITIALS));
  FPinyinView.EntryCount := FHeader.PinyinEntryCount;
  FPinyinView.TokenCount := FHeader.PinyinTokenCount;
  FPinyinView.ReadingCount := FHeader.PinyinReadingCount;
  FPinyinView.InitialCount := FHeader.PinyinInitCount;
end;

destructor TDbMmapSnapshotView.Destroy;
begin
  FSurrogateNames.Free;
  if FBasePtr <> nil then
  begin
    UnmapViewOfFile(FBasePtr);
    FBasePtr := nil;
  end;
  if FMapHandle <> 0 then
  begin
    CloseHandle(FMapHandle);
    FMapHandle := 0;
  end;
  if (FFileHandle <> 0) and (FFileHandle <> INVALID_HANDLE_VALUE) then
  begin
    CloseHandle(FFileHandle);
    FFileHandle := INVALID_HANDLE_VALUE;
  end;
  if (FRetireOnFree <> 0) and (FFilePath <> '') then
    Winapi.Windows.DeleteFileW(PWideChar(FFilePath));
  inherited Destroy;
end;

function TDbMmapSnapshotView.SecPtr(SecIdx: Integer): PByte;
begin
  if (FBasePtr = nil) or (FHeader.Sections[SecIdx].ByteLength = 0) then
    Exit(nil);
  Result := FBasePtr + NativeUInt(FHeader.Sections[SecIdx].FileOffset);
end;

function TDbMmapSnapshotView.ParseSurrogates(out Err: string): Boolean;
var
  P: PByte;
  Len, PosOff: UInt64;
  Count, I, NameId, CharLen: UInt32;
  S: string;
begin
  Err := '';
  Count := FHeader.SurrogateCount;
  if Count = 0 then
    Exit(True);
  P := SecPtr(DB_SEC_SURROGATE_BLOB);
  Len := FHeader.Sections[DB_SEC_SURROGATE_BLOB].ByteLength;
  if P = nil then
  begin
    Err := 'Missing surrogate section data';
    Exit(False);
  end;
  PosOff := 0;
  for I := 0 to Count - 1 do
  begin
    if PosOff + 8 > Len then
    begin
      Err := 'Truncated surrogate header';
      Exit(False);
    end;
    NameId := PUInt32(P + NativeUInt(PosOff))^;
    Inc(PosOff, 4);
    CharLen := PUInt32(P + NativeUInt(PosOff))^;
    Inc(PosOff, 4);
    if (NameId >= FHeader.NameCount) or (CharLen > 65536) or (PosOff + UInt64(CharLen) * 2 > Len) then
    begin
      Err := 'Invalid surrogate entry bounds';
      Exit(False);
    end;
    SetLength(S, Integer(CharLen));
    if CharLen > 0 then
      Move((P + NativeUInt(PosOff))^, PWideChar(S)^, NativeUInt(CharLen) * 2);
    Inc(PosOff, UInt64(CharLen) * 2);
    FSurrogateNames.AddOrSetValue(NameId, S);
  end;
  Result := True;
end;

function TDbMmapSnapshotView.ValidateInternalStructures(out Err: string): Boolean;
var
  I: UInt32;
  OffPtr, PyIdsPtr, V3IdsPtr: PUInt32;
  PrevOff, CurOff, PrevId, CurId: UInt32;
  PyEntPtr: PDbPinyinNamePoolEntry;
  PyEnt: TDbPinyinNamePoolEntry;
  PyTokPtr: PDbPinyinPoolToken;
  PyTok: TDbPinyinPoolToken;
begin
  Err := '';
  // 1. Validate NameOffsets monotonicity & arena bounds
  if FHeader.NameCount > 0 then
  begin
    OffPtr := GetNameOffsetsPtr;
    if OffPtr = nil then
    begin
      Err := 'Missing NameOffsets';
      Exit(False);
    end;
    PrevOff := OffPtr^;
    if PrevOff <> 0 then
    begin
      Err := 'NameOffsets[0] <> 0';
      Exit(False);
    end;
    for I := 1 to FHeader.NameCount do
    begin
      CurOff := PUInt32(PByte(OffPtr) + NativeUInt(I) * 4)^;
      if (CurOff < PrevOff) or (CurOff > FHeader.NameArenaLen) then
      begin
        Err := 'NameOffsets out of bounds or non-monotonic';
        Exit(False);
      end;
      PrevOff := CurOff;
    end;
  end;

  // 2. Validate strictly ascending PinyinNameIds and all token/reading/initial slices
  if FHeader.PinyinEntryCount > 0 then
  begin
    PyIdsPtr := PUInt32(SecPtr(DB_SEC_PINYIN_NAME_IDS));
    PyEntPtr := PDbPinyinNamePoolEntry(SecPtr(DB_SEC_PINYIN_ENTRIES));
    if (PyIdsPtr = nil) or (PyEntPtr = nil) then
    begin
      Err := 'Missing Pinyin sections';
      Exit(False);
    end;
    PrevId := 0;
    for I := 0 to FHeader.PinyinEntryCount - 1 do
    begin
      CurId := PUInt32(PByte(PyIdsPtr) + NativeUInt(I) * 4)^;
      if (CurId >= FHeader.NameCount) or ((I > 0) and (CurId <= PrevId)) then
      begin
        Err := 'PinyinNameIds unsorted or out of range';
        Exit(False);
      end;
      PrevId := CurId;
      PyEnt := PDbPinyinNamePoolEntry(PByte(PyEntPtr) + NativeUInt(I) * SizeOf(TDbPinyinNamePoolEntry))^;
      if (UInt64(PyEnt.TokenOffset) + UInt64(PyEnt.TokenCount) > UInt64(FHeader.PinyinTokenCount)) or
         (UInt64(PyEnt.InitOffset) + UInt64(PyEnt.InitLen) > UInt64(FHeader.PinyinInitCount)) then
      begin
        Err := 'PinyinEntry slice exceeds section bounds';
        Exit(False);
      end;
    end;
    PyTokPtr := PDbPinyinPoolToken(SecPtr(DB_SEC_PINYIN_TOKENS));
    for I := 0 to FHeader.PinyinTokenCount - 1 do
    begin
      PyTok := PDbPinyinPoolToken(PByte(PyTokPtr) + NativeUInt(I) * SizeOf(TDbPinyinPoolToken))^;
      if UInt64(PyTok.ReadingOffset) + UInt64(PyTok.ReadingCount) > UInt64(FHeader.PinyinReadingCount) then
      begin
        Err := 'PinyinToken reading slice exceeds section bounds';
        Exit(False);
      end;
    end;
  end;

  // 3. Validate strictly ascending V3HiObjIdx
  if FHeader.V3HiCount > 0 then
  begin
    V3IdsPtr := GetV3HiObjIdxPtr;
    if (V3IdsPtr = nil) or (GetV3HiValsPtr = nil) then
    begin
      Err := 'Missing V3Hi sections';
      Exit(False);
    end;
    PrevId := 0;
    for I := 0 to FHeader.V3HiCount - 1 do
    begin
      CurId := PUInt32(PByte(V3IdsPtr) + NativeUInt(I) * 4)^;
      if (CurId >= FHeader.ObjCount) or ((I > 0) and (CurId <= PrevId)) then
      begin
        Err := 'V3HiObjIdx unsorted or out of range';
        Exit(False);
      end;
      PrevId := CurId;
    end;
  end;

  // 4. Parse sparse surrogates
  if not ParseSurrogates(Err) then
    Exit(False);

  Result := True;
end;

function TDbMmapSnapshotView.GetFilePath: string; begin Result := FFilePath; end;
function TDbMmapSnapshotView.GetFileSize: UInt64; begin Result := FFileSize; end;
function TDbMmapSnapshotView.GetFileCrc32C: UInt32; begin Result := FFileCrc32C; end;
function TDbMmapSnapshotView.GetGeneration: UInt64; begin Result := FHeader.Generation; end;
function TDbMmapSnapshotView.GetVolumeGuid: string; begin Result := FVolumeGuid; end;
function TDbMmapSnapshotView.GetDriveRoot: string; begin Result := FDriveRoot; end;
function TDbMmapSnapshotView.GetVolumeSerial: UInt64; begin Result := FHeader.VolumeSerial; end;
function TDbMmapSnapshotView.GetAppliedJournalId: UInt64; begin Result := FHeader.AppliedJournalId; end;
function TDbMmapSnapshotView.GetAppliedUsn: Int64; begin Result := FHeader.AppliedUsn; end;
function TDbMmapSnapshotView.GetRootFileId: TDbFileId128; begin Result := FHeader.RootFileId; end;

function TDbMmapSnapshotView.GetObjCount: UInt32; begin Result := FHeader.ObjCount; end;
function TDbMmapSnapshotView.GetDirMetaCount: UInt32; begin Result := FHeader.DirMetaCount; end;
function TDbMmapSnapshotView.GetEdgeCount: UInt32; begin Result := FHeader.EdgeCount; end;
function TDbMmapSnapshotView.GetNameCount: UInt32; begin Result := FHeader.NameCount; end;
function TDbMmapSnapshotView.GetNameArenaLen: UInt32; begin Result := FHeader.NameArenaLen; end;
function TDbMmapSnapshotView.GetV3HiCount: UInt32; begin Result := FHeader.V3HiCount; end;
function TDbMmapSnapshotView.GetDeadEdgeCount: UInt32; begin Result := FHeader.DeadEdgeCount; end;
function TDbMmapSnapshotView.GetIdSlotCap: UInt32; begin Result := FHeader.IdSlotCap; end;
function TDbMmapSnapshotView.GetNameSlotCap: UInt32; begin Result := FHeader.NameSlotCap; end;

function TDbMmapSnapshotView.GetNameOffsetsPtr: PUInt32; begin Result := PUInt32(SecPtr(DB_SEC_NAME_OFFSETS)); end;
function TDbMmapSnapshotView.GetNameArenaPtr: PByte; begin Result := SecPtr(DB_SEC_NAME_ARENA); end;
function TDbMmapSnapshotView.GetPinyinView: TDbPinyinMappedView; begin Result := FPinyinView; end;
function TDbMmapSnapshotView.GetObjFileIdLoPtr: PUInt64; begin Result := PUInt64(SecPtr(DB_SEC_OBJ_FILEID_LO)); end;
function TDbMmapSnapshotView.GetObjAttrsPtr: PDWORD; begin Result := PDWORD(SecPtr(DB_SEC_OBJ_ATTRS)); end;
function TDbMmapSnapshotView.GetObjFlagsPtr: PByte; begin Result := SecPtr(DB_SEC_OBJ_FLAGS); end;
function TDbMmapSnapshotView.GetObjFirstEdgePtr: PUInt32; begin Result := PUInt32(SecPtr(DB_SEC_OBJ_FIRST_EDGE)); end;
function TDbMmapSnapshotView.GetObjDirMetaIdxPtr: PUInt32; begin Result := PUInt32(SecPtr(DB_SEC_OBJ_DIRMETA_IDX)); end;
function TDbMmapSnapshotView.GetV3HiObjIdxPtr: PUInt32; begin Result := PUInt32(SecPtr(DB_SEC_V3HI_OBJ_IDX)); end;
function TDbMmapSnapshotView.GetV3HiValsPtr: PUInt64; begin Result := PUInt64(SecPtr(DB_SEC_V3HI_VALS)); end;
function TDbMmapSnapshotView.GetDirMetasPtr: PDbDirMetaRow; begin Result := PDbDirMetaRow(SecPtr(DB_SEC_DIR_METAS)); end;
function TDbMmapSnapshotView.GetEdgeParentPtr: PUInt32; begin Result := PUInt32(SecPtr(DB_SEC_EDGE_PARENT_OBJ)); end;
function TDbMmapSnapshotView.GetEdgeChildPtr: PUInt32; begin Result := PUInt32(SecPtr(DB_SEC_EDGE_CHILD_OBJ)); end;
function TDbMmapSnapshotView.GetEdgeNameIdPtr: PUInt32; begin Result := PUInt32(SecPtr(DB_SEC_EDGE_NAME_ID)); end;
function TDbMmapSnapshotView.GetEdgeNextSiblingPtr: PUInt32; begin Result := PUInt32(SecPtr(DB_SEC_EDGE_NEXT_SIBLING)); end;
function TDbMmapSnapshotView.GetEdgeNextObjEdgePtr: PUInt32; begin Result := PUInt32(SecPtr(DB_SEC_EDGE_NEXT_OBJ_EDGE)); end;
function TDbMmapSnapshotView.GetEdgeStatePtr: PByte; begin Result := SecPtr(DB_SEC_EDGE_STATE); end;
function TDbMmapSnapshotView.GetIdSlotsPtr: PUInt32; begin Result := PUInt32(SecPtr(DB_SEC_ID_SLOTS)); end;
function TDbMmapSnapshotView.GetNameSlotsPtr: PUInt32; begin Result := PUInt32(SecPtr(DB_SEC_NAME_SLOTS)); end;
function TDbMmapSnapshotView.GetFailedDirsPtr: PDbFileId128; begin Result := PDbFileId128(SecPtr(DB_SEC_FAILED_DIRS)); end;
function TDbMmapSnapshotView.GetObjEndOfFilePtr: PUInt64; begin Result := PUInt64(SecPtr(DB_SEC_OBJ_END_OF_FILE)); end;
function TDbMmapSnapshotView.GetObjAllocSizePtr: PUInt64; begin Result := PUInt64(SecPtr(DB_SEC_OBJ_ALLOC_SIZE)); end;
function TDbMmapSnapshotView.GetObjLastWriteUtcPtr: PUInt64; begin Result := PUInt64(SecPtr(DB_SEC_OBJ_LAST_WRITE_UTC)); end;

function TDbMmapSnapshotView.GetObjFileId(ObjIdx: UInt32): TDbFileId128;
var
  LoPtr: PUInt64;
  HiIdxPtr: PUInt32;
  HiValPtr: PUInt64;
  Lo, Hi, Mid: Int64;
  V: UInt32;
begin
  Result := TDbFileId128.Zero;
  if ObjIdx >= FHeader.ObjCount then
    Exit;
  LoPtr := GetObjFileIdLoPtr;
  if LoPtr <> nil then
    Result.Lo := PUInt64(PByte(LoPtr) + NativeUInt(ObjIdx) * 8)^;
  if FHeader.V3HiCount > 0 then
  begin
    HiIdxPtr := GetV3HiObjIdxPtr;
    HiValPtr := GetV3HiValsPtr;
    Lo := 0;
    Hi := Int64(FHeader.V3HiCount) - 1;
    while Lo <= Hi do
    begin
      Mid := Lo + ((Hi - Lo) shr 1);
      V := PUInt32(PByte(HiIdxPtr) + NativeUInt(Mid) * 4)^;
      if V = ObjIdx then
      begin
        Result.Hi := PUInt64(PByte(HiValPtr) + NativeUInt(Mid) * 8)^;
        Exit;
      end
      else if V < ObjIdx then
        Lo := Mid + 1
      else
        Hi := Mid - 1;
    end;
  end;
end;

function TDbMmapSnapshotView.GetObjEndOfFile(ObjIdx: UInt32): UInt64;
var
  P: PUInt64;
begin
  P := GetObjEndOfFilePtr;
  if (P = nil) or (ObjIdx >= FHeader.ObjCount) then
    Exit(0);
  Result := PUInt64(PByte(P) + NativeUInt(ObjIdx) * 8)^;
end;

function TDbMmapSnapshotView.GetObjAllocSize(ObjIdx: UInt32): UInt64;
var
  P: PUInt64;
begin
  P := GetObjAllocSizePtr;
  if (P = nil) or (ObjIdx >= FHeader.ObjCount) then
    Exit(0);
  Result := PUInt64(PByte(P) + NativeUInt(ObjIdx) * 8)^;
end;

function TDbMmapSnapshotView.GetObjLastWriteUtc(ObjIdx: UInt32): UInt64;
var
  P: PUInt64;
begin
  P := GetObjLastWriteUtcPtr;
  if (P = nil) or (ObjIdx >= FHeader.ObjCount) then
    Exit(0);
  Result := PUInt64(PByte(P) + NativeUInt(ObjIdx) * 8)^;
end;

function TDbMmapSnapshotView.FindObjIdx(const Id: TDbFileId128): UInt32;
var
  Slots: PUInt32;
  Cap, Mask, Slot, Steps, Entry, Idx: UInt32;
begin
  Cap := FHeader.IdSlotCap;
  Slots := GetIdSlotsPtr;
  if (Cap = 0) or (Slots = nil) or (FHeader.ObjCount = 0) then
    Exit(CInvalidIdx);
  Mask := Cap - 1;
  Slot := UInt32(HashFileIdV1(Id)) and Mask;
  for Steps := 0 to Mask do
  begin
    Entry := PUInt32(PByte(Slots) + NativeUInt(Slot) * 4)^;
    if Entry = 0 then
      Exit(CInvalidIdx);
    Idx := Entry - 1;
    if (Idx < FHeader.ObjCount) and GetObjFileId(Idx).Equals(Id) then
      Exit(Idx);
    Slot := (Slot + 1) and Mask;
  end;
  Result := CInvalidIdx;
end;

function TDbMmapSnapshotView.FindNameId(IsSurr: Boolean; const RawName: string;
  Utf8Ptr: PByte; Utf8Len: Integer; HashVal: UInt64): UInt32;
var
  Slots, Offs: PUInt32;
  Arena: PByte;
  Cap, Mask, Slot, Steps, Entry, NameId, StartOff, NextOff: UInt32;
  Surr: string;
begin
  Cap := FHeader.NameSlotCap;
  Slots := GetNameSlotsPtr;
  Offs := GetNameOffsetsPtr;
  Arena := GetNameArenaPtr;
  if (Cap = 0) or (Slots = nil) or (Offs = nil) or (FHeader.NameCount = 0) then
    Exit(CInvalidIdx);
  Mask := Cap - 1;
  Slot := UInt32(HashVal) and Mask;
  for Steps := 0 to Mask do
  begin
    Entry := PUInt32(PByte(Slots) + NativeUInt(Slot) * 4)^;
    if Entry = 0 then
      Exit(CInvalidIdx);
    NameId := Entry - 1;
    if NameId < FHeader.NameCount then
    begin
      StartOff := PUInt32(PByte(Offs) + NativeUInt(NameId) * 4)^;
      NextOff := PUInt32(PByte(Offs) + NativeUInt(NameId + 1) * 4)^;
      if IsSurr then
      begin
        if (NextOff = StartOff) and FSurrogateNames.TryGetValue(NameId, Surr) and (Surr = RawName) then
          Exit(NameId);
      end
      else
      begin
        if (NextOff - StartOff = UInt32(Utf8Len)) and
           ((Utf8Len = 0) or ((Arena <> nil) and CompareMem(Arena + NativeUInt(StartOff), Utf8Ptr, Utf8Len))) then
        begin
          if (FSurrogateNames.Count = 0) or (not FSurrogateNames.ContainsKey(NameId)) then
            Exit(NameId);
        end;
      end;
    end;
    Slot := (Slot + 1) and Mask;
  end;
  Result := CInvalidIdx;
end;

function TDbMmapSnapshotView.GetName(NameId: UInt32): string;
var
  Offs: PUInt32;
  Arena: PByte;
  StartOff, NextOff, ByteLen: UInt32;
  Tmp: UTF8String;
begin
  if NameId >= FHeader.NameCount then
    Exit('');
  Offs := GetNameOffsetsPtr;
  if Offs = nil then
    Exit('');
  StartOff := PUInt32(PByte(Offs) + NativeUInt(NameId) * 4)^;
  NextOff := PUInt32(PByte(Offs) + NativeUInt(NameId + 1) * 4)^;
  if (NextOff = StartOff) and (FSurrogateNames.Count > 0) and
     FSurrogateNames.TryGetValue(NameId, Result) then
    Exit;
  if NextOff <= StartOff then
    Exit('');
  Arena := GetNameArenaPtr;
  if Arena = nil then
    Exit('');
  ByteLen := NextOff - StartOff;
  SetLength(Tmp, Integer(ByteLen));
  Move((Arena + NativeUInt(StartOff))^, Tmp[1], ByteLen);
  Result := string(Tmp);
end;

function TDbMmapSnapshotView.HasSurrogateName(NameId: UInt32): Boolean;
begin
  Result := (FSurrogateNames.Count > 0) and FSurrogateNames.ContainsKey(NameId);
end;

function TDbMmapSnapshotView.TryGetSurrogateName(NameId: UInt32; out Text: string): Boolean;
begin
  if FSurrogateNames.Count = 0 then
  begin
    Text := '';
    Exit(False);
  end;
  Result := FSurrogateNames.TryGetValue(NameId, Text);
end;

function TDbMmapSnapshotView.GetSurrogateCount: Integer;
begin
  Result := FSurrogateNames.Count;
end;

procedure TDbMmapSnapshotView.ExportSurrogates(out Ids: TArray<UInt32>;
  out Texts: TArray<string>);
var
  Pair: TPair<UInt32, string>;
  I: Integer;
begin
  SetLength(Ids, FSurrogateNames.Count);
  SetLength(Texts, FSurrogateNames.Count);
  I := 0;
  for Pair in FSurrogateNames do
  begin
    Ids[I] := Pair.Key;
    Texts[I] := Pair.Value;
    Inc(I);
  end;
end;

function TDbMmapSnapshotView.GetFailedDirCount: UInt32;
begin
  Result := FHeader.FailedDirCount;
end;

procedure TDbMmapSnapshotView.MarkRetireOnFree;
begin
  InterlockedExchange(FRetireOnFree, 1);
end;

{ Opening & Validating v2 Mmap Snapshot }

function ValidateHeaderV2(const H: TDbMmapHeaderV2; FileSize: UInt64; out Err: string): Boolean;
var
  CalcHdrCrc: UInt32;
  I: Integer;
  Sec: TDbMmapSectionDesc;
  BodyLimit, NeedBytes, EndOff, PrevEnd: UInt64;
begin
  Err := '';
  if not CompareMem(@H.Magic[0], @DB_MMAP_MAGIC[0], 8) then
  begin
    Err := 'Invalid v2 magic';
    Exit(False);
  end;
  if H.FormatVersion <> DB_MMAP_VERSION then
  begin
    Err := Format('Unsupported v2 format version %u', [H.FormatVersion]);
    Exit(False);
  end;
  if H.HeaderSize <> SizeOf(TDbMmapHeaderV2) then
  begin
    Err := Format('HeaderSize mismatch (%u vs %u)', [H.HeaderSize, SizeOf(TDbMmapHeaderV2)]);
    Exit(False);
  end;
  if H.HashAlgoVersion <> DB_MMAP_HASH_ALGO_V1 then
  begin
    Err := Format('Unsupported HashAlgoVersion %u', [H.HashAlgoVersion]);
    Exit(False);
  end;
  if H.SectionCount <> DB_MMAP_SECTION_COUNT then
  begin
    Err := Format('SectionCount mismatch (%u vs %d)', [H.SectionCount, DB_MMAP_SECTION_COUNT]);
    Exit(False);
  end;
  if (H.VolumeGuidLen > Length(H.VolumeGuidUtf8)) or (H.DriveRootLen > Length(H.DriveRootUtf8)) then
  begin
    Err := 'Header string length out of bounds';
    Exit(False);
  end;
  CalcHdrCrc := ComputeMmapCrc32C(0, @H, SizeOf(TDbMmapHeaderV2) - SizeOf(UInt32));
  if CalcHdrCrc <> H.HeaderCrc32C then
  begin
    Err := Format('HeaderCrc32C mismatch (expected %.8x got %.8x)', [H.HeaderCrc32C, CalcHdrCrc]);
    Exit(False);
  end;
  if (not IsPowerOfTwoU32(H.IdSlotCap)) or (not IsPowerOfTwoU32(H.NameSlotCap)) then
  begin
    Err := 'IdSlotCap or NameSlotCap not power of two';
    Exit(False);
  end;
  if FileSize < DB_MMAP_PAGE_ALIGN + 4 then
  begin
    Err := 'File smaller than header page + footer';
    Exit(False);
  end;
  BodyLimit := FileSize - 4;
  PrevEnd := DB_MMAP_PAGE_ALIGN;
  for I := 0 to DB_MMAP_SECTION_COUNT - 1 do
  begin
    Sec := H.Sections[I];
    if Sec.SectionId <> UInt32(I) then
    begin
      Err := Format('Section %d id mismatch (%u)', [I, Sec.SectionId]);
      Exit(False);
    end;
    if Sec.ElemSize <> CSecElemSizes[I] then
    begin
      Err := Format('Section %d ElemSize mismatch (%u vs %u)', [I, Sec.ElemSize, CSecElemSizes[I]]);
      Exit(False);
    end;
    if (Sec.FileOffset and (DB_MMAP_PAGE_ALIGN - 1)) <> 0 then
    begin
      Err := Format('Section %d not 4096B aligned', [I]);
      Exit(False);
    end;
    if Sec.FileOffset < PrevEnd then
    begin
      Err := Format('Section %d overlaps previous section', [I]);
      Exit(False);
    end;
    if not MulUInt64Checked(UInt64(Sec.ElemCount), UInt64(Sec.ElemSize), NeedBytes) then
    begin
      Err := Format('Section %d byte size overflow', [I]);
      Exit(False);
    end;
    if NeedBytes > Sec.ByteLength then
    begin
      Err := Format('Section %d ElemCount*ElemSize > ByteLength', [I]);
      Exit(False);
    end;
    if not AddUInt64Checked(Sec.FileOffset, Sec.ByteLength, EndOff) then
    begin
      Err := Format('Section %d offset+length overflow', [I]);
      Exit(False);
    end;
    if EndOff > BodyLimit then
    begin
      Err := Format('Section %d extends past body limit', [I]);
      Exit(False);
    end;
    PrevEnd := EndOff;
  end;

  // Cross-check section counts against header counts
  if ((H.NameCount > 0) and (H.Sections[DB_SEC_NAME_OFFSETS].ElemCount <> H.NameCount + 1)) or
     (H.Sections[DB_SEC_NAME_ARENA].ElemCount <> H.NameArenaLen) or
     (H.Sections[DB_SEC_PINYIN_NAME_IDS].ElemCount <> H.PinyinEntryCount) or
     (H.Sections[DB_SEC_PINYIN_ENTRIES].ElemCount <> H.PinyinEntryCount) or
     (H.Sections[DB_SEC_PINYIN_TOKENS].ElemCount <> H.PinyinTokenCount) or
     (H.Sections[DB_SEC_PINYIN_READINGS].ElemCount <> H.PinyinReadingCount) or
     (H.Sections[DB_SEC_PINYIN_INITIALS].ElemCount <> H.PinyinInitCount) or
     (H.Sections[DB_SEC_OBJ_FILEID_LO].ElemCount <> H.ObjCount) or
     (H.Sections[DB_SEC_OBJ_ATTRS].ElemCount <> H.ObjCount) or
     (H.Sections[DB_SEC_OBJ_FLAGS].ElemCount <> H.ObjCount) or
     (H.Sections[DB_SEC_OBJ_FIRST_EDGE].ElemCount <> H.ObjCount) or
     (H.Sections[DB_SEC_OBJ_DIRMETA_IDX].ElemCount <> H.ObjCount) or
     (H.Sections[DB_SEC_V3HI_OBJ_IDX].ElemCount <> H.V3HiCount) or
     (H.Sections[DB_SEC_V3HI_VALS].ElemCount <> H.V3HiCount) or
     (H.Sections[DB_SEC_DIR_METAS].ElemCount <> H.DirMetaCount) or
     (H.Sections[DB_SEC_EDGE_PARENT_OBJ].ElemCount <> H.EdgeCount) or
     (H.Sections[DB_SEC_EDGE_CHILD_OBJ].ElemCount <> H.EdgeCount) or
     (H.Sections[DB_SEC_EDGE_NAME_ID].ElemCount <> H.EdgeCount) or
     (H.Sections[DB_SEC_EDGE_NEXT_SIBLING].ElemCount <> H.EdgeCount) or
     (H.Sections[DB_SEC_EDGE_NEXT_OBJ_EDGE].ElemCount <> H.EdgeCount) or
     (H.Sections[DB_SEC_EDGE_STATE].ElemCount <> H.EdgeCount) or
     (H.Sections[DB_SEC_ID_SLOTS].ElemCount <> H.IdSlotCap) or
     (H.Sections[DB_SEC_NAME_SLOTS].ElemCount <> H.NameSlotCap) or
     (H.Sections[DB_SEC_FAILED_DIRS].ElemCount <> H.FailedDirCount) or
     (H.Sections[DB_SEC_OBJ_END_OF_FILE].ElemCount <> H.ObjCount) or
     (H.Sections[DB_SEC_OBJ_ALLOC_SIZE].ElemCount <> H.ObjCount) or
     (H.Sections[DB_SEC_OBJ_LAST_WRITE_UTC].ElemCount <> H.ObjCount) then
  begin
    Err := 'Section ElemCount mismatch with header counts';
    Exit(False);
  end;
  Result := True;
end;

function OpenMmapSnapshotView(const FilePath: string;
  out View: IDbMmapSnapshotView; out ErrorMessage: string): Boolean;
var
  hCheck, hFile, hMap: THandle;
  SizeI64: Int64;
  FileSize: UInt64;
  Hdr: TDbMmapHeaderV2;
  Got, StoredCrc, CalcCrc: DWORD;
  BasePtr: PByte;
  Obj: TDbMmapSnapshotView;
begin
  View := nil;
  ErrorMessage := '';
  if not FileExists(FilePath) then
  begin
    ErrorMessage := 'Snapshot v2 file missing';
    Exit(False);
  end;

  // Step 1: sequential read handle to inspect header & verify trailing FileCrc32C,
  // then close immediately before mapping (reduces working-set pinning of cold pages).
  hCheck := CreateFileW(PWideChar(FilePath), GENERIC_READ,
    FILE_SHARE_READ or FILE_SHARE_DELETE, nil, OPEN_EXISTING,
    FILE_ATTRIBUTE_NORMAL or FILE_FLAG_SEQUENTIAL_SCAN, 0);
  if hCheck = INVALID_HANDLE_VALUE then
  begin
    ErrorMessage := Format('Open v2 snapshot failed (%u)', [GetLastError]);
    Exit(False);
  end;
  try
    SizeI64 := 0;
    if not GetFileSizeEx(hCheck, SizeI64) then
    begin
      ErrorMessage := Format('GetFileSizeEx failed (%u)', [GetLastError]);
      Exit(False);
    end;
    FileSize := UInt64(SizeI64);
    if FileSize < DB_MMAP_PAGE_ALIGN + 4 then
    begin
      ErrorMessage := 'v2 snapshot truncated';
      Exit(False);
    end;
    FillChar(Hdr, SizeOf(Hdr), 0);
    Got := 0;
    if (not ReadFile(hCheck, Hdr, SizeOf(Hdr), Got, nil)) or (Got <> SizeOf(Hdr)) then
    begin
      ErrorMessage := 'Failed to read v2 header';
      Exit(False);
    end;
    if not ValidateHeaderV2(Hdr, FileSize, ErrorMessage) then
      Exit(False);
    if not SetFilePointerEx(hCheck, Int64(FileSize - 4), nil, FILE_BEGIN) then
    begin
      ErrorMessage := 'Failed to seek footer CRC';
      Exit(False);
    end;
    StoredCrc := 0;
    Got := 0;
    if (not ReadFile(hCheck, StoredCrc, 4, Got, nil)) or (Got <> 4) then
    begin
      ErrorMessage := 'Failed to read footer CRC';
      Exit(False);
    end;
  finally
    CloseHandle(hCheck);
  end;

  if not ComputeFileCrc32CStreaming(FilePath, FileSize - 4, CalcCrc, ErrorMessage) then
    Exit(False);
  if CalcCrc <> StoredCrc then
  begin
    ErrorMessage := Format('v2 snapshot FileCrc32C mismatch (expected %.8x got %.8x)', [StoredCrc, CalcCrc]);
    Exit(False);
  end;

  // Step 2: open clean read-only handle & map whole file read-only
  hFile := CreateFileW(PWideChar(FilePath), GENERIC_READ,
    FILE_SHARE_READ or FILE_SHARE_DELETE, nil, OPEN_EXISTING,
    FILE_ATTRIBUTE_NORMAL, 0);
  if hFile = INVALID_HANDLE_VALUE then
  begin
    ErrorMessage := Format('Open v2 snapshot for mmap failed (%u)', [GetLastError]);
    Exit(False);
  end;
  hMap := CreateFileMappingW(hFile, nil, PAGE_READONLY, 0, 0, nil);
  if hMap = 0 then
  begin
    ErrorMessage := Format('CreateFileMappingW(PAGE_READONLY) failed (%u)', [GetLastError]);
    CloseHandle(hFile);
    Exit(False);
  end;
  BasePtr := MapViewOfFile(hMap, FILE_MAP_READ, 0, 0, 0);
  if BasePtr = nil then
  begin
    ErrorMessage := Format('MapViewOfFile(FILE_MAP_READ) failed (%u)', [GetLastError]);
    CloseHandle(hMap);
    CloseHandle(hFile);
    Exit(False);
  end;

  Obj := TDbMmapSnapshotView.Create(FilePath, FileSize, StoredCrc, hFile, hMap, BasePtr, Hdr);
  View := Obj;
  if not Obj.ValidateInternalStructures(ErrorMessage) then
  begin
    View := nil;
    Exit(False);
  end;
  Result := True;
end;

{ .current pointer protocol & crash-safe recovery }

function WriteCurrentPointerAtomic(const DataDir, VolSafe: string;
  Generation: UInt64; const GenFileName: string; FileSize: UInt64;
  FileCrc32C: UInt32; out ErrorMessage: string): Boolean;
var
  Rec: TDbCurrentPointerRec;
  Utf8Name: TBytes;
  CurPath, TmpPath: string;
  hFile: THandle;
  Written: DWORD;
begin
  ErrorMessage := '';
  if not IsSafeGenFileName(VolSafe, GenFileName) then
  begin
    ErrorMessage := 'Unsafe generation filename: ' + GenFileName;
    Exit(False);
  end;
  Utf8Name := TEncoding.UTF8.GetBytes(GenFileName);
  if Length(Utf8Name) > Length(Rec.FileNameUtf8) then
  begin
    ErrorMessage := 'Generation filename too long';
    Exit(False);
  end;
  FillChar(Rec, SizeOf(Rec), 0);
  Move(DB_CURRENT_MAGIC[0], Rec.Magic[0], 8);
  Rec.FormatVersion := DB_MMAP_VERSION;
  Rec.FileCrc32C := FileCrc32C;
  Rec.Generation := Generation;
  Rec.FileSize := FileSize;
  Rec.FileNameLen := Word(Length(Utf8Name));
  if Length(Utf8Name) > 0 then
    Move(Utf8Name[0], Rec.FileNameUtf8[0], Length(Utf8Name));
  Rec.RecordCrc32C := ComputeMmapCrc32C(0, @Rec, SizeOf(Rec) - SizeOf(UInt32));

  if not ForceDirectories(DataDir) then
  begin
    ErrorMessage := 'Failed to create data directory: ' + DataDir;
    Exit(False);
  end;
  CurPath := CurrentPointerFilePath(DataDir, VolSafe);
  TmpPath := CurPath + '.tmp';
  hFile := CreateFileW(PWideChar(TmpPath), GENERIC_WRITE, 0, nil, CREATE_ALWAYS,
    FILE_ATTRIBUTE_NORMAL, 0);
  if hFile = INVALID_HANDLE_VALUE then
  begin
    ErrorMessage := Format('Create .current.tmp failed (%u)', [GetLastError]);
    Exit(False);
  end;
  try
    Written := 0;
    if (not WriteFile(hFile, Rec, SizeOf(Rec), Written, nil)) or (Written <> SizeOf(Rec)) then
    begin
      ErrorMessage := Format('Write .current.tmp failed (%u)', [GetLastError]);
      Exit(False);
    end;
    if not FlushFileBuffers(hFile) then
    begin
      ErrorMessage := Format('Flush .current.tmp failed (%u)', [GetLastError]);
      Exit(False);
    end;
  finally
    CloseHandle(hFile);
  end;
  if not MoveFileExW(PWideChar(TmpPath), PWideChar(CurPath),
    CMoveFileReplaceExisting or CMoveFileWriteThrough) then
  begin
    ErrorMessage := Format('MoveFileExW .current failed (%u)', [GetLastError]);
    Winapi.Windows.DeleteFileW(PWideChar(TmpPath));
    Exit(False);
  end;
  Result := True;
end;

function ReadCurrentPointer(const DataDir, VolSafe: string;
  out Generation: UInt64; out GenFileName: string; out FileSize: UInt64;
  out FileCrc32C: UInt32; out ErrorMessage: string): Boolean;
var
  CurPath: string;
  hFile: THandle;
  Rec: TDbCurrentPointerRec;
  Got, CalcCrc: DWORD;
  SizeI64: Int64;
begin
  Generation := 0;
  GenFileName := '';
  FileSize := 0;
  FileCrc32C := 0;
  ErrorMessage := '';
  CurPath := CurrentPointerFilePath(DataDir, VolSafe);
  if not FileExists(CurPath) then
  begin
    ErrorMessage := '.current pointer missing';
    Exit(False);
  end;
  hFile := CreateFileW(PWideChar(CurPath), GENERIC_READ,
    FILE_SHARE_READ or FILE_SHARE_DELETE, nil, OPEN_EXISTING,
    FILE_ATTRIBUTE_NORMAL, 0);
  if hFile = INVALID_HANDLE_VALUE then
  begin
    ErrorMessage := Format('Open .current failed (%u)', [GetLastError]);
    Exit(False);
  end;
  try
    SizeI64 := 0;
    if (not GetFileSizeEx(hFile, SizeI64)) or (SizeI64 <> SizeOf(Rec)) then
    begin
      ErrorMessage := '.current size mismatch';
      Exit(False);
    end;
    FillChar(Rec, SizeOf(Rec), 0);
    Got := 0;
    if (not ReadFile(hFile, Rec, SizeOf(Rec), Got, nil)) or (Got <> SizeOf(Rec)) then
    begin
      ErrorMessage := 'Read .current failed';
      Exit(False);
    end;
  finally
    CloseHandle(hFile);
  end;
  if not CompareMem(@Rec.Magic[0], @DB_CURRENT_MAGIC[0], 8) then
  begin
    ErrorMessage := '.current invalid magic';
    Exit(False);
  end;
  if Rec.FormatVersion <> DB_MMAP_VERSION then
  begin
    ErrorMessage := '.current version mismatch';
    Exit(False);
  end;
  CalcCrc := ComputeMmapCrc32C(0, @Rec, SizeOf(Rec) - SizeOf(UInt32));
  if CalcCrc <> Rec.RecordCrc32C then
  begin
    ErrorMessage := '.current CRC mismatch';
    Exit(False);
  end;
  if (Rec.FileNameLen = 0) or (Rec.FileNameLen > Length(Rec.FileNameUtf8)) then
  begin
    ErrorMessage := '.current filename length invalid';
    Exit(False);
  end;
  GenFileName := Utf8BufToString(@Rec.FileNameUtf8[0], Rec.FileNameLen);
  if not IsSafeGenFileName(VolSafe, GenFileName) then
  begin
    ErrorMessage := '.current unsafe filename';
    Exit(False);
  end;
  Generation := Rec.Generation;
  FileSize := Rec.FileSize;
  FileCrc32C := Rec.FileCrc32C;
  Result := True;
end;

function OpenBestSnapshotView(const DataDir, VolSafe: string;
  const LiveJournal: TDbUsnJournalInfo; CheckJournal: Boolean;
  out View: IDbMmapSnapshotView; out Generation: UInt64;
  out ErrorMessage: string): Boolean;
type
  TGenCand = record
    Gen: UInt64;
    FileName: string;
  end;
var
  PtrGen, PtrSize: UInt64;
  PtrCrc: UInt32;
  PtrFile, FullPath, Err: string;
  CandView: IDbMmapSnapshotView;
  Cands: TList<TGenCand>;
  SR: TSearchRec;
  Cand: TGenCand;
  I: Integer;

  function CheckViewUsn(const V: IDbMmapSnapshotView; out UsnErr: string): Boolean;
  begin
    UsnErr := '';
    if not CheckJournal then
      Exit(True);
    if (LiveJournal.VolumeGuid <> '') and (not SameText(V.GetVolumeGuid, LiveJournal.VolumeGuid)) then
    begin
      UsnErr := 'Snapshot VolumeGuid mismatch';
      Exit(False);
    end;
    Result := CheckUsnContinuity(LiveJournal, V.GetAppliedJournalId, V.GetAppliedUsn, UsnErr);
  end;

begin
  View := nil;
  Generation := 0;
  ErrorMessage := '';
  if (DataDir = '') or (not DirectoryExists(DataDir)) then
  begin
    ErrorMessage := 'Snapshot directory missing';
    Exit(False);
  end;

  // 1. Try .current target first (verifying exact FileSize + FileCrc32C match)
  if ReadCurrentPointer(DataDir, VolSafe, PtrGen, PtrFile, PtrSize, PtrCrc, Err) then
  begin
    FullPath := IncludeTrailingPathDelimiter(DataDir) + PtrFile;
    if OpenMmapSnapshotView(FullPath, CandView, Err) then
    begin
      if (CandView.GetFileSize = PtrSize) and (CandView.GetFileCrc32C = PtrCrc) and
         (CandView.GetGeneration = PtrGen) and CheckViewUsn(CandView, Err) then
      begin
        View := CandView;
        Generation := PtrGen;
        Exit(True);
      end;
      CandView := nil;
    end;
    ErrorMessage := Err;
  end
  else
    ErrorMessage := Err;

  // 2. Fallback: scan vol-<safe>.g*.dbidx sorted descending by generation;
  // NEVER delete candidate generations before recovery succeeds!
  Cands := TList<TGenCand>.Create;
  try
    if System.SysUtils.FindFirst(IncludeTrailingPathDelimiter(DataDir) + 'vol-' + VolSafe + '.g*.dbidx',
      faAnyFile, SR) = 0 then
    begin
      try
        repeat
          if ((SR.Attr and faDirectory) = 0) and TryParseGenFromFileName(VolSafe, SR.Name, Cand.Gen) then
          begin
            Cand.FileName := SR.Name;
            Cands.Add(Cand);
          end;
        until System.SysUtils.FindNext(SR) <> 0;
      finally
        System.SysUtils.FindClose(SR);
      end;
    end;
    Cands.Sort(TComparer<TGenCand>.Construct(
      function(const L, R: TGenCand): Integer
      begin
        if L.Gen > R.Gen then Result := -1
        else if L.Gen < R.Gen then Result := 1
        else Result := 0;
      end));
    for I := 0 to Cands.Count - 1 do
    begin
      FullPath := IncludeTrailingPathDelimiter(DataDir) + Cands[I].FileName;
      if OpenMmapSnapshotView(FullPath, CandView, Err) then
      begin
        if CheckViewUsn(CandView, Err) then
        begin
          View := CandView;
          Generation := CandView.GetGeneration;
          // Repair .current pointer so subsequent startups hit fast path
          WriteCurrentPointerAtomic(DataDir, VolSafe, Generation, Cands[I].FileName,
            CandView.GetFileSize, CandView.GetFileCrc32C, Err);
          Exit(True);
        end;
        CandView := nil;
      end;
      ErrorMessage := Err;
    end;
  finally
    Cands.Free;
  end;
  Result := False;
end;

procedure CleanupOrphanSnapshotFiles(const DataDir, VolSafe: string;
  ActiveGeneration: UInt64);
var
  DirP, LegacyV1, FullP: string;
  SR: TSearchRec;
  GenVal: UInt64;
begin
  if (DataDir = '') or (not DirectoryExists(DataDir)) or (ActiveGeneration = 0) then
    Exit;
  DirP := IncludeTrailingPathDelimiter(DataDir);

  // Remove older/orphan vol-<safe>.g*.dbidx except active generation
  if System.SysUtils.FindFirst(DirP + 'vol-' + VolSafe + '.g*.dbidx', faAnyFile, SR) = 0 then
  begin
    try
      repeat
        if ((SR.Attr and faDirectory) = 0) and
           TryParseGenFromFileName(VolSafe, SR.Name, GenVal) and (GenVal <> ActiveGeneration) then
          Winapi.Windows.DeleteFileW(PWideChar(DirP + SR.Name));
      until System.SysUtils.FindNext(SR) <> 0;
    finally
      System.SysUtils.FindClose(SR);
    end;
  end;

  // Remove stale temp files for this volume
  if System.SysUtils.FindFirst(DirP + 'vol-' + VolSafe + '.*.tmp', faAnyFile, SR) = 0 then
  begin
    try
      repeat
        if (SR.Attr and faDirectory) = 0 then
        begin
          FullP := DirP + SR.Name;
          Winapi.Windows.DeleteFileW(PWideChar(FullP));
        end;
      until System.SysUtils.FindNext(SR) <> 0;
    finally
      System.SysUtils.FindClose(SR);
    end;
  end;

  // Remove legacy v1 vol-<safe>.dbidx once v2 active generation is verified
  LegacyV1 := DirP + 'vol-' + VolSafe + '.dbidx';
  if FileExists(LegacyV1) then
    Winapi.Windows.DeleteFileW(PWideChar(LegacyV1));
end;

initialization
  Assert(SizeOf(TDbDirMetaRow) = 12, 'TDbDirMetaRow ABI size must be 12');
  Assert(SizeOf(TDbFileId128) = 16, 'TDbFileId128 ABI size must be 16');
  Assert(SizeOf(TDbPinyinNamePoolEntry) = 12, 'TDbPinyinNamePoolEntry ABI size must be 12');
  Assert(SizeOf(TDbPinyinPoolToken) = 8, 'TDbPinyinPoolToken ABI size must be 8');
  Assert(SizeOf(TDbMmapSectionDesc) = 40, 'TDbMmapSectionDesc ABI size must be 40');
  Assert(SizeOf(TDbMmapHeaderV2) <= 4096, 'TDbMmapHeaderV2 must fit inside 4096B page 0');
  Assert(SizeOf(TDbCurrentPointerRec) <= 512, 'TDbCurrentPointerRec must be compact');

end.
