unit DeepBase.FS.IndexContract;

{ ============================================================================
  DeepBase.FS.IndexContract - Pure-RTL Shared Contract for Cross-Process FS Index

  Contract (WO-DEEPBASE-L1-WP8 V3.1 Frozen):
    - Pure RTL only (zero Winapi.*, Vcl.*, FMX.*, FireDAC*, Data.*, System.Masks).
    - Defines 128-bit TDbFileId128, wire framing (4-byte uint32 LE + strict UTF-8
      JSON, <= 256 KiB), capability bits, completeness reasons, lossless NTFS
      UTF-16 surrogate handling (utf16le_b64), and IDbFsIndexClient interface.
    - Tier-0 fallback rule: ONLY erServiceNotInstalled / erServiceStopped when
      AllowTier0Fallback=True. Access denied, untrusted server, or transitioning
      service states MUST fail closed.
    - Search contract omits global total_count (uses has_more + truncated_by_budget).
    - Stats contract omits v1 reclaimable_bytes (exposes visible external hardlinks).
  ============================================================================ }

interface

uses
  System.SysUtils,
  System.Classes,
  System.JSON,
  System.NetEncoding;

const
  DB_FS_INDEX_PROTO_VERSION = 1;
  DB_FS_INDEX_MAX_FRAME_BYTES = 262144; // 256 KiB
  DB_FS_INDEX_MAX_HELLO_BYTES = 16384;  // 16 KiB
  DB_FS_INDEX_PIPE_NAME = '\\.\pipe\DeepBase.FsIndex.v1';
  DB_FS_INDEX_SERVICE_NAME = 'DeepBaseFsIndexSvc';
  // SYNCHRONIZE | FILE_READ_DATA | FILE_WRITE_DATA | FILE_READ_ATTRIBUTES
  // Verified against Windows SDK 10.0.26100.0 winnt.h.
  DB_FS_INDEX_CLIENT_ACCESS_MASK = $00100083;
  DB_FS_INDEX_DEFAULT_LIMIT = 50;
  DB_FS_INDEX_MAX_LIMIT = 5000;
  DB_FS_INDEX_MAX_DIR_RETRIES = 3;
  DB_FS_INDEX_MAX_AUTH_RETRIES = 3;
  DB_FS_INDEX_AUTH_CACHE_TTL_MS = 5000;
  DB_FS_INDEX_DEFAULT_AUTH_DEADLINE_MS = 250;
  DB_FS_INDEX_DEFAULT_MAX_AUTH_CHECKS = 512;

type
  TDbFileId128 = packed record
    Lo: UInt64;
    Hi: UInt64;
    class function Create(ALo: UInt64; AHi: UInt64 = 0): TDbFileId128; static;
    class function Zero: TDbFileId128; static;
    function IsZero: Boolean;
    function Equals(const Other: TDbFileId128): Boolean;
    function CompareTo(const Other: TDbFileId128): Integer;
    function ToHex: string;
    class function TryParseHex(const S: string; out Id: TDbFileId128): Boolean; static;
  end;

  TDbFsIndexCapability = (
    capSearch,
    capPinyin,
    capScanTree,
    capChanges,
    capStats
  );
  TDbFsIndexCapabilities = set of TDbFsIndexCapability;

  TDbFsBackendKind = (
    fbNone,
    fbIndexService,
    fbFastScannerTier0,
    fbEverythingIpc
  );

  TDbFsServerMode = (
    smService,
    smSameUser
  );

  TDbFsVolumeState = (
    vsUnavailable,
    vsBuildingSkeleton,
    vsHydratingMeta,
    vsReplayingUsn,
    vsReady,
    vsDegradedPartial
  );

  TDbFsMetaState = (
    msProvisional,
    msHydrated,
    msDirty,
    msUnknownError
  );

  TDbFsEdgeState = (
    esProvisional,
    esAuthoritative
  );

  TDbFsNameEncoding = (
    neUtf8,
    neUtf16LeB64
  );

  TDbFsErrorReason = (
    erNone,
    erServiceNotInstalled,
    erServiceStopped,
    erServiceTransitioning,
    erAccessDenied,
    erUntrustedServer,
    erProtocolError,
    erVersionMismatch,
    erVolumeUnavailable,
    erResyncRequired,
    erTimeout,
    erCancelled,
    erUnsupportedCapability,
    erInternalError
  );

  TDbFsCompletenessReason = (
    crPartialIo,
    crSkeletonOnly,
    crAuthRetryExhausted,
    crDirRetryExhausted,
    crRingOverflow,
    crCancelled,
    crNonUtf8Unsupported,
    crMetadataDirty,
    crBudgetTruncated,
    crRootIdentityChanged
  );
  TDbFsCompletenessReasons = set of TDbFsCompletenessReason;

  TDbFsSearchSort = (
    ssRelevance,
    ssNameAsc,
    ssSizeDesc,
    ssMtimeDesc
  );

  TDbFsStatsKind = (
    skTree,
    skTopFiles,
    skSizeGroups
  );

  TDbFsChangeKind = (
    ckCreate,
    ckDelete,
    ckRenameMove,
    ckHardLink,
    ckMetaChange,
    ckSecurityChange,
    ckReparseChange,
    ckRootIdentityChanged,
    ckOverflow
  );

  TDbFsCursor = record
    VolumeGuid: string;
    RootFileId: TDbFileId128;
    ChangeLogEpochGuid: string;
    Seq: UInt64;
    CallerVisibilityContextId: string;
    PolicyDigest: string;
    function IsEmpty: Boolean;
    function ToJsonObject: TJSONObject;
    class function FromJsonObject(const Obj: TJSONObject;
      out Cursor: TDbFsCursor): Boolean; static;
  end;

  TDbFsVolumeStatus = record
    VolumeGuid: string;
    DriveRoot: string;
    VolumeSerial: UInt64;
    State: TDbFsVolumeState;
    Generation: UInt64;
    AppliedJournalId: UInt64;
    AppliedUsn: Int64;
    ObjectCount: UInt64;
    EdgeCount: UInt64;
    FailedDirCount: UInt64;
    HasDirtyMeta: Boolean;
    function ToJsonObject: TJSONObject;
    class function FromJsonObject(const Obj: TJSONObject;
      out Status: TDbFsVolumeStatus): Boolean; static;
  end;

  TDbFsHelloRequest = record
    ProtoVersion: Integer;
    Capabilities: TDbFsIndexCapabilities;
    SupportsUtf16B64: Boolean;
    ClientName: string;
    class function Default(const AClientName: string = 'DeepBaseClient'): TDbFsHelloRequest; static;
  end;

  TDbFsHelloResponse = record
    Ok: Boolean;
    ProtoVersion: Integer;
    ServerVersion: string;
    Backend: TDbFsBackendKind;
    Capabilities: TDbFsIndexCapabilities;
    ChangeLogEpochGuid: string;
    CallerVisibilityContextId: string;
    Volumes: TArray<TDbFsVolumeStatus>;
    ErrorReason: TDbFsErrorReason;
    ErrorMessage: string;
  end;

  TDbFsSearchRequest = record
    Query: string;
    RootPath: string;
    IncludeFiles: Boolean;
    IncludeDirs: Boolean;
    Limit: Integer;
    Sort: TDbFsSearchSort;
    UsePinyin: Boolean;
    AllowSkeletonPreview: Boolean;
    SupportsUtf16B64: Boolean;
    AuthDeadlineMs: Cardinal;
    MaxAuthChecks: Integer;
    IncludeExts: TArray<string>;
    ExcludeGlobs: TArray<string>;
    class function Default(const AQuery: string = ''): TDbFsSearchRequest; static;
  end;

  TDbFsSearchItem = record
    VolumeGuid: string;
    FileId: TDbFileId128;
    ParentFileId: TDbFileId128;
    Name: string;
    Path: string;
    PathUtf16B64: string;
    NameEncoding: TDbFsNameEncoding;
    IsDir: Boolean;
    IsReparsePoint: Boolean;
    IsCloudPlaceholder: Boolean;
    Attributes: Cardinal;
    Authoritative: Boolean;
    MetaAvailable: Boolean;
    EndOfFile: UInt64;
    AllocationSize: UInt64;
    LastWriteTimeUtc: UInt64;
    MatchScore: Integer;
    MatchKind: Integer;
    MatchIndices: TArray<Integer>;
  end;

  // V3.1: Intentionally NO global TotalCount field.
  TDbFsSearchResult = record
    Ok: Boolean;
    Backend: TDbFsBackendKind;
    Generation: UInt64;
    WatermarkUtc: UInt64;
    Items: TArray<TDbFsSearchItem>;
    HasMore: Boolean;
    TruncatedByBudget: Boolean;
    CompletenessReasons: TDbFsCompletenessReasons;
    SafeForReconcile: Boolean;
    ErrorReason: TDbFsErrorReason;
    ErrorMessage: string;
  end;

  TDbFsTreeItem = record
    FileId: TDbFileId128;
    ParentFileId: TDbFileId128;
    Name: string;
    RelativePath: string;
    PathUtf16B64: string;
    NameEncoding: TDbFsNameEncoding;
    IsDir: Boolean;
    IsReparsePoint: Boolean;
    IsCloudPlaceholder: Boolean;
    Attributes: Cardinal;
    EndOfFile: UInt64;
    AllocationSize: UInt64;
    LastWriteTimeUtc: UInt64;
    MetaAvailable: Boolean;
  end;

  TDbFsScanTreeRequest = record
    RootPath: string;
    IncludeFiles: Boolean;
    IncludeDirs: Boolean;
    ExcludeGlobs: TArray<string>;
    SupportsUtf16B64: Boolean;
    PolicyDigest: string;
    class function Default(const ARootPath: string): TDbFsScanTreeRequest; static;
  end;

  TDbFsScanTreeBatchCallback = reference to function(
    const Items: TArray<TDbFsTreeItem>): Boolean;

  TDbFsScanTreeResult = record
    Ok: Boolean;
    Backend: TDbFsBackendKind;
    Generation: UInt64;
    WatermarkUtc: UInt64;
    Cursor: TDbFsCursor;
    ItemCount: UInt64;
    Complete: Boolean;
    SafeForReconcile: Boolean;
    CompletenessReasons: TDbFsCompletenessReasons;
    ResyncRequired: Boolean;
    ErrorReason: TDbFsErrorReason;
    ErrorMessage: string;
  end;

  TDbFsChangeEvent = record
    Seq: UInt64;
    Kind: TDbFsChangeKind;
    FileId: TDbFileId128;
    OldParentFileId: TDbFileId128;
    NewParentFileId: TDbFileId128;
    OldPath: string;
    NewPath: string;
    OldPathUtf16B64: string;
    NewPathUtf16B64: string;
    NameEncoding: TDbFsNameEncoding;
    VisibleOld: Boolean;
    VisibleNew: Boolean;
    UtcTime: UInt64;
  end;

  TDbFsChangesRequest = record
    RootPath: string;
    Cursor: TDbFsCursor;
    MaxEvents: Integer;
    SupportsUtf16B64: Boolean;
    PolicyDigest: string;
    class function Default(const ARootPath: string;
      const ACursor: TDbFsCursor): TDbFsChangesRequest; static;
  end;

  TDbFsChangesResult = record
    Ok: Boolean;
    Backend: TDbFsBackendKind;
    Generation: UInt64;
    WatermarkUtc: UInt64;
    Cursor: TDbFsCursor;
    Events: TArray<TDbFsChangeEvent>;
    ReconcileScopes: TArray<string>;
    ResyncRequired: Boolean;
    RootIdentityChanged: Boolean;
    CompletenessReasons: TDbFsCompletenessReasons;
    SafeForReconcile: Boolean;
    ErrorReason: TDbFsErrorReason;
    ErrorMessage: string;
  end;

  TDbFsSizeGroup = record
    SizeBytes: UInt64;
    FileCount: UInt64;
    SamplePaths: TArray<string>;
  end;

  TDbFsStatsRequest = record
    RootPath: string;
    Kind: TDbFsStatsKind;
    TopLimit: Integer;
    MinSizeBytes: UInt64;
    SupportsUtf16B64: Boolean;
    class function Default(const ARootPath: string;
      AKind: TDbFsStatsKind = skTree): TDbFsStatsRequest; static;
  end;

  // V3.1: Intentionally NO reclaimable_bytes field in V1.
  TDbFsStatsResult = record
    Ok: Boolean;
    Backend: TDbFsBackendKind;
    Kind: TDbFsStatsKind;
    Generation: UInt64;
    WatermarkUtc: UInt64;
    PathLogicalBytes: UInt64;
    UniqueAllocatedBytes: UInt64;
    FileCount: UInt64;
    DirCount: UInt64;
    DeniedDirCount: UInt64;
    CloudPlaceholderBytes: UInt64;
    VisibleExternalHardlinkKnown: Boolean;
    VisibleExternalHardlinkCount: UInt64;
    VisibleExternalHardlinkBytes: UInt64;
    TopFiles: TArray<TDbFsTreeItem>;
    SizeGroups: TArray<TDbFsSizeGroup>;
    CompletenessReasons: TDbFsCompletenessReasons;
    SafeForReconcile: Boolean;
    ErrorReason: TDbFsErrorReason;
    ErrorMessage: string;
  end;

  IDbFsIndexClient = interface
    ['{9E4B17C2-38F5-4D1A-A60E-5B2F81D4C901}']
    function Hello(const Req: TDbFsHelloRequest): TDbFsHelloResponse;
    function Search(const Req: TDbFsSearchRequest): TDbFsSearchResult;
    function ScanTree(const Req: TDbFsScanTreeRequest;
      const OnBatch: TDbFsScanTreeBatchCallback): TDbFsScanTreeResult;
    function Changes(const Req: TDbFsChangesRequest): TDbFsChangesResult;
    function Stats(const Req: TDbFsStatsRequest): TDbFsStatsResult;
  end;

function IsValidStrictUtf8(const Data: TBytes): Boolean;
function EncodeFrameBytes(const JsonUtf8: TBytes;
  MaxBytes: Cardinal = DB_FS_INDEX_MAX_FRAME_BYTES): TBytes;
function EncodeFrameJson(const Obj: TJSONObject;
  MaxBytes: Cardinal = DB_FS_INDEX_MAX_FRAME_BYTES): TBytes;
function TryDecodeFrameLength(const Header4: array of Byte;
  MaxBytes: Cardinal; out PayloadLen: Cardinal; out ErrMsg: string): Boolean;
function TryDecodeFrameJson(const Payload: TBytes; out Obj: TJSONObject;
  out ErrMsg: string): Boolean;

function HasLoneUtf16Surrogate(const S: string): Boolean;
function EncodeUtf16LeBase64(const S: string): string;
function TryDecodeUtf16LeBase64(const B64: string; out S: string): Boolean;
function EncodePathLossless(const RawUtf16: string;
  ClientSupportsUtf16B64: Boolean; out TextPath, Utf16B64: string;
  out Encoding: TDbFsNameEncoding;
  var Reasons: TDbFsCompletenessReasons): Boolean;

function ComputeSafeForReconcile(Complete, InRing, RootUnchanged: Boolean;
  const Reasons: TDbFsCompletenessReasons): Boolean;
function CanFallbackToTier0(ErrReason: TDbFsErrorReason;
  AllowTier0Fallback: Boolean): Boolean;

function FsCapabilityToStr(Cap: TDbFsIndexCapability): string;
function StrToFsCapability(const S: string; out Cap: TDbFsIndexCapability): Boolean;
function FsBackendKindToStr(Kind: TDbFsBackendKind): string;
function FsVolumeStateToStr(State: TDbFsVolumeState): string;
function StrToFsVolumeState(const S: string; out State: TDbFsVolumeState): Boolean;
function FsErrorReasonToStr(Reason: TDbFsErrorReason): string;
function StrToFsErrorReason(const S: string; out Reason: TDbFsErrorReason): Boolean;
function FsCompletenessReasonToStr(Reason: TDbFsCompletenessReason): string;
function StrToFsCompletenessReason(const S: string;
  out Reason: TDbFsCompletenessReason): Boolean;
function FsReasonsToJsonArray(const Reasons: TDbFsCompletenessReasons): TJSONArray;
function FsJsonArrayToReasons(const Arr: TJSONArray): TDbFsCompletenessReasons;
function FsSearchSortToStr(Sort: TDbFsSearchSort): string;
function StrToFsSearchSort(const S: string; out Sort: TDbFsSearchSort): Boolean;
function FsStatsKindToStr(Kind: TDbFsStatsKind): string;
function StrToFsStatsKind(const S: string; out Kind: TDbFsStatsKind): Boolean;
function FsChangeKindToStr(Kind: TDbFsChangeKind): string;
function StrToFsChangeKind(const S: string; out Kind: TDbFsChangeKind): Boolean;
function FsNameEncodingToStr(Enc: TDbFsNameEncoding): string;
function StrToFsNameEncoding(const S: string; out Enc: TDbFsNameEncoding): Boolean;

function TryParseUInt64Str(const S: string; out Value: UInt64): Boolean;
function TryParseInt64Str(const S: string; out Value: Int64): Boolean;

implementation

uses
  System.Generics.Collections;

const
  CBlockingReconcileReasons: TDbFsCompletenessReasons = [
    crPartialIo,
    crSkeletonOnly,
    crAuthRetryExhausted,
    crDirRetryExhausted,
    crRingOverflow,
    crCancelled,
    crNonUtf8Unsupported,
    crRootIdentityChanged
  ];

function HexNibble(Ch: Char): Integer; inline;
begin
  case Ch of
    '0'..'9': Result := Ord(Ch) - Ord('0');
    'a'..'f': Result := Ord(Ch) - Ord('a') + 10;
    'A'..'F': Result := Ord(Ch) - Ord('A') + 10;
  else
    Result := -1;
  end;
end;

{ TDbFileId128 }

class function TDbFileId128.Create(ALo, AHi: UInt64): TDbFileId128;
begin
  Result.Lo := ALo;
  Result.Hi := AHi;
end;

class function TDbFileId128.Zero: TDbFileId128;
begin
  Result.Lo := 0;
  Result.Hi := 0;
end;

function TDbFileId128.IsZero: Boolean;
begin
  Result := (Lo = 0) and (Hi = 0);
end;

function TDbFileId128.Equals(const Other: TDbFileId128): Boolean;
begin
  Result := (Lo = Other.Lo) and (Hi = Other.Hi);
end;

function TDbFileId128.CompareTo(const Other: TDbFileId128): Integer;
begin
  if Hi < Other.Hi then
    Exit(-1);
  if Hi > Other.Hi then
    Exit(1);
  if Lo < Other.Lo then
    Exit(-1);
  if Lo > Other.Lo then
    Exit(1);
  Result := 0;
end;

function TDbFileId128.ToHex: string;
begin
  Result := LowerCase(IntToHex(Hi, 16) + IntToHex(Lo, 16));
end;

class function TDbFileId128.TryParseHex(const S: string; out Id: TDbFileId128): Boolean;
var
  T: string;
  I, N: Integer;
  ValHi, ValLo: UInt64;
begin
  Id := TDbFileId128.Zero;
  T := Trim(S);
  if Length(T) <> 32 then
    Exit(False);
  ValHi := 0;
  ValLo := 0;
  for I := 1 to 16 do
  begin
    N := HexNibble(T[I]);
    if N < 0 then
      Exit(False);
    ValHi := (ValHi shl 4) or UInt64(N);
  end;
  for I := 17 to 32 do
  begin
    N := HexNibble(T[I]);
    if N < 0 then
      Exit(False);
    ValLo := (ValLo shl 4) or UInt64(N);
  end;
  Id.Hi := ValHi;
  Id.Lo := ValLo;
  Result := True;
end;

{ Helper parsers }

function TryParseUInt64Str(const S: string; out Value: UInt64): Boolean;
begin
  Result := TryStrToUInt64(Trim(S), Value);
end;

function TryParseInt64Str(const S: string; out Value: Int64): Boolean;
begin
  Result := TryStrToInt64(Trim(S), Value);
end;

{ TDbFsCursor }

function TDbFsCursor.IsEmpty: Boolean;
begin
  Result := (VolumeGuid = '') and RootFileId.IsZero and (ChangeLogEpochGuid = '') and
    (Seq = 0);
end;

function TDbFsCursor.ToJsonObject: TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.AddPair('volume_guid', VolumeGuid);
  Result.AddPair('root_file_id', RootFileId.ToHex);
  Result.AddPair('epoch_guid', ChangeLogEpochGuid);
  Result.AddPair('seq', UIntToStr(Seq));
  Result.AddPair('vis_ctx_id', CallerVisibilityContextId);
  Result.AddPair('policy_digest', PolicyDigest);
end;

class function TDbFsCursor.FromJsonObject(const Obj: TJSONObject;
  out Cursor: TDbFsCursor): Boolean;
var
  LHex, LSeq: string;
begin
  Cursor := Default(TDbFsCursor);
  if Obj = nil then
    Exit(False);
  Obj.TryGetValue<string>('volume_guid', Cursor.VolumeGuid);
  if Obj.TryGetValue<string>('root_file_id', LHex) and (LHex <> '') then
  begin
    if not TDbFileId128.TryParseHex(LHex, Cursor.RootFileId) then
      Exit(False);
  end;
  Obj.TryGetValue<string>('epoch_guid', Cursor.ChangeLogEpochGuid);
  if Obj.TryGetValue<string>('seq', LSeq) and (LSeq <> '') then
  begin
    if not TryParseUInt64Str(LSeq, Cursor.Seq) then
      Exit(False);
  end;
  Obj.TryGetValue<string>('vis_ctx_id', Cursor.CallerVisibilityContextId);
  Obj.TryGetValue<string>('policy_digest', Cursor.PolicyDigest);
  Result := True;
end;

{ TDbFsVolumeStatus }

function TDbFsVolumeStatus.ToJsonObject: TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.AddPair('volume_guid', VolumeGuid);
  Result.AddPair('drive_root', DriveRoot);
  Result.AddPair('volume_serial', UIntToStr(VolumeSerial));
  Result.AddPair('state', FsVolumeStateToStr(State));
  Result.AddPair('generation', UIntToStr(Generation));
  Result.AddPair('applied_journal_id', UIntToStr(AppliedJournalId));
  Result.AddPair('applied_usn', IntToStr(AppliedUsn));
  Result.AddPair('object_count', UIntToStr(ObjectCount));
  Result.AddPair('edge_count', UIntToStr(EdgeCount));
  Result.AddPair('failed_dir_count', UIntToStr(FailedDirCount));
  Result.AddPair('has_dirty_meta', TJSONBool.Create(HasDirtyMeta));
end;

class function TDbFsVolumeStatus.FromJsonObject(const Obj: TJSONObject;
  out Status: TDbFsVolumeStatus): Boolean;
var
  S: string;
begin
  Status := Default(TDbFsVolumeStatus);
  if Obj = nil then
    Exit(False);
  Obj.TryGetValue<string>('volume_guid', Status.VolumeGuid);
  Obj.TryGetValue<string>('drive_root', Status.DriveRoot);
  if Obj.TryGetValue<string>('volume_serial', S) then
    TryParseUInt64Str(S, Status.VolumeSerial);
  if Obj.TryGetValue<string>('state', S) then
    StrToFsVolumeState(S, Status.State);
  if Obj.TryGetValue<string>('generation', S) then
    TryParseUInt64Str(S, Status.Generation);
  if Obj.TryGetValue<string>('applied_journal_id', S) then
    TryParseUInt64Str(S, Status.AppliedJournalId);
  if Obj.TryGetValue<string>('applied_usn', S) then
    TryParseInt64Str(S, Status.AppliedUsn);
  if Obj.TryGetValue<string>('object_count', S) then
    TryParseUInt64Str(S, Status.ObjectCount);
  if Obj.TryGetValue<string>('edge_count', S) then
    TryParseUInt64Str(S, Status.EdgeCount);
  if Obj.TryGetValue<string>('failed_dir_count', S) then
    TryParseUInt64Str(S, Status.FailedDirCount);
  Obj.TryGetValue<Boolean>('has_dirty_meta', Status.HasDirtyMeta);
  Result := True;
end;

{ Default request factories }

class function TDbFsHelloRequest.Default(const AClientName: string): TDbFsHelloRequest;
begin
  Result := System.Default(TDbFsHelloRequest);
  Result.ProtoVersion := DB_FS_INDEX_PROTO_VERSION;
  Result.Capabilities := [capSearch, capPinyin, capScanTree, capChanges, capStats];
  Result.SupportsUtf16B64 := True;
  Result.ClientName := AClientName;
end;

class function TDbFsSearchRequest.Default(const AQuery: string): TDbFsSearchRequest;
begin
  Result := System.Default(TDbFsSearchRequest);
  Result.Query := AQuery;
  Result.IncludeFiles := True;
  Result.IncludeDirs := True;
  Result.Limit := DB_FS_INDEX_DEFAULT_LIMIT;
  Result.Sort := ssRelevance;
  Result.UsePinyin := True;
  Result.AllowSkeletonPreview := True;
  Result.SupportsUtf16B64 := True;
  Result.AuthDeadlineMs := DB_FS_INDEX_DEFAULT_AUTH_DEADLINE_MS;
  Result.MaxAuthChecks := DB_FS_INDEX_DEFAULT_MAX_AUTH_CHECKS;
end;

class function TDbFsScanTreeRequest.Default(const ARootPath: string): TDbFsScanTreeRequest;
begin
  Result := System.Default(TDbFsScanTreeRequest);
  Result.RootPath := ARootPath;
  Result.IncludeFiles := True;
  Result.IncludeDirs := True;
  Result.SupportsUtf16B64 := True;
end;

class function TDbFsChangesRequest.Default(const ARootPath: string;
  const ACursor: TDbFsCursor): TDbFsChangesRequest;
begin
  Result := System.Default(TDbFsChangesRequest);
  Result.RootPath := ARootPath;
  Result.Cursor := ACursor;
  Result.MaxEvents := 1024;
  Result.SupportsUtf16B64 := True;
  Result.PolicyDigest := ACursor.PolicyDigest;
end;

class function TDbFsStatsRequest.Default(const ARootPath: string;
  AKind: TDbFsStatsKind): TDbFsStatsRequest;
begin
  Result := System.Default(TDbFsStatsRequest);
  Result.RootPath := ARootPath;
  Result.Kind := AKind;
  Result.TopLimit := 100;
  Result.SupportsUtf16B64 := True;
end;

{ Strict RFC 3629 UTF-8 validation and framing }

function IsValidStrictUtf8(const Data: TBytes): Boolean;
var
  I, Len: Integer;
  B0, B1, B2, B3: Byte;
begin
  I := 0;
  Len := Length(Data);
  while I < Len do
  begin
    B0 := Data[I];
    if B0 < $80 then
    begin
      Inc(I);
    end
    else if (B0 >= $C2) and (B0 <= $DF) then
    begin
      if I + 1 >= Len then
        Exit(False);
      B1 := Data[I + 1];
      if (B1 and $C0) <> $80 then
        Exit(False);
      Inc(I, 2);
    end
    else if (B0 >= $E0) and (B0 <= $EF) then
    begin
      if I + 2 >= Len then
        Exit(False);
      B1 := Data[I + 1];
      B2 := Data[I + 2];
      if ((B1 and $C0) <> $80) or ((B2 and $C0) <> $80) then
        Exit(False);
      // Reject overlong (< U+0800) and UTF-16 surrogates (U+D800..U+DFFF).
      if (B0 = $E0) and (B1 < $A0) then
        Exit(False);
      if (B0 = $ED) and (B1 >= $A0) then
        Exit(False);
      Inc(I, 3);
    end
    else if (B0 >= $F0) and (B0 <= $F4) then
    begin
      if I + 3 >= Len then
        Exit(False);
      B1 := Data[I + 1];
      B2 := Data[I + 2];
      B3 := Data[I + 3];
      if ((B1 and $C0) <> $80) or ((B2 and $C0) <> $80) or ((B3 and $C0) <> $80) then
        Exit(False);
      // Reject overlong (< U+10000) and > U+10FFFF.
      if (B0 = $F0) and (B1 < $90) then
        Exit(False);
      if (B0 = $F4) and (B1 >= $90) then
        Exit(False);
      Inc(I, 4);
    end
    else
      Exit(False);
  end;
  Result := True;
end;

function EncodeFrameBytes(const JsonUtf8: TBytes; MaxBytes: Cardinal): TBytes;
var
  LLen: Cardinal;
begin
  if Length(JsonUtf8) = 0 then
    raise EArgumentException.Create('Frame payload cannot be empty');
  LLen := Cardinal(Length(JsonUtf8));
  if LLen > MaxBytes then
    raise EArgumentException.CreateFmt('Frame payload exceeds max %u bytes (got %u)',
      [MaxBytes, LLen]);
  if not IsValidStrictUtf8(JsonUtf8) then
    raise EEncodingError.Create('Frame payload is not valid strict UTF-8');
  SetLength(Result, 4 + Integer(LLen));
  Result[0] := Byte(LLen and $FF);
  Result[1] := Byte((LLen shr 8) and $FF);
  Result[2] := Byte((LLen shr 16) and $FF);
  Result[3] := Byte((LLen shr 24) and $FF);
  Move(JsonUtf8[0], Result[4], Integer(LLen));
end;

function EncodeFrameJson(const Obj: TJSONObject; MaxBytes: Cardinal): TBytes;
var
  LUtf8: TBytes;
begin
  if Obj = nil then
    raise EArgumentNilException.Create('Frame JSON object is nil');
  LUtf8 := TEncoding.UTF8.GetBytes(Obj.ToJSON);
  Result := EncodeFrameBytes(LUtf8, MaxBytes);
end;

function TryDecodeFrameLength(const Header4: array of Byte; MaxBytes: Cardinal;
  out PayloadLen: Cardinal; out ErrMsg: string): Boolean;
begin
  PayloadLen := 0;
  ErrMsg := '';
  if Length(Header4) < 4 then
  begin
    ErrMsg := 'Truncated frame header';
    Exit(False);
  end;
  PayloadLen := Cardinal(Header4[0]) or (Cardinal(Header4[1]) shl 8) or
    (Cardinal(Header4[2]) shl 16) or (Cardinal(Header4[3]) shl 24);
  if PayloadLen = 0 then
  begin
    ErrMsg := 'Zero-length frame rejected';
    Exit(False);
  end;
  if PayloadLen > MaxBytes then
  begin
    ErrMsg := Format('Frame length %u exceeds limit %u', [PayloadLen, MaxBytes]);
    Exit(False);
  end;
  Result := True;
end;

function TryDecodeFrameJson(const Payload: TBytes; out Obj: TJSONObject;
  out ErrMsg: string): Boolean;
var
  LVal: TJSONValue;
  LStr: string;
begin
  Obj := nil;
  ErrMsg := '';
  if Length(Payload) = 0 then
  begin
    ErrMsg := 'Empty payload';
    Exit(False);
  end;
  if not IsValidStrictUtf8(Payload) then
  begin
    ErrMsg := 'Invalid strict UTF-8 sequence';
    Exit(False);
  end;
  try
    LStr := TEncoding.UTF8.GetString(Payload);
    LVal := TJSONObject.ParseJSONValue(LStr, False, True);
  except
    on E: Exception do
    begin
      ErrMsg := 'JSON parse error: ' + E.Message;
      Exit(False);
    end;
  end;
  if (LVal = nil) or not (LVal is TJSONObject) then
  begin
    LVal.Free;
    ErrMsg := 'Frame root must be a JSON object';
    Exit(False);
  end;
  Obj := TJSONObject(LVal);
  Result := True;
end;

{ Lossless NTFS UTF-16 handling }

function HasLoneUtf16Surrogate(const S: string): Boolean;
var
  I, Len: Integer;
  W: Word;
begin
  I := 1;
  Len := Length(S);
  while I <= Len do
  begin
    W := Ord(S[I]);
    if (W >= $D800) and (W <= $DBFF) then
    begin
      if (I + 1 > Len) or (Ord(S[I + 1]) < $DC00) or (Ord(S[I + 1]) > $DFFF) then
        Exit(True);
      Inc(I, 2);
    end
    else if (W >= $DC00) and (W <= $DFFF) then
      Exit(True)
    else
      Inc(I);
  end;
  Result := False;
end;

function EncodeUtf16LeBase64(const S: string): string;
var
  LBytes: TBytes;
  Len, I: Integer;
  W: Word;
begin
  Len := Length(S);
  if Len = 0 then
    Exit('');
  SetLength(LBytes, Len * 2);
  for I := 0 to Len - 1 do
  begin
    W := Ord(S[I + 1]);
    LBytes[I * 2] := Byte(W and $FF);
    LBytes[I * 2 + 1] := Byte((W shr 8) and $FF);
  end;
  Result := TNetEncoding.Base64String.EncodeBytesToString(LBytes);
end;

function TryDecodeUtf16LeBase64(const B64: string; out S: string): Boolean;
var
  LBytes: TBytes;
  I, CharCount: Integer;
  W: Word;
begin
  S := '';
  if B64 = '' then
    Exit(True);
  try
    LBytes := TNetEncoding.Base64String.DecodeStringToBytes(B64);
  except
    Exit(False);
  end;
  if (Length(LBytes) and 1) <> 0 then
    Exit(False);
  CharCount := Length(LBytes) div 2;
  SetLength(S, CharCount);
  for I := 0 to CharCount - 1 do
  begin
    W := Word(LBytes[I * 2]) or (Word(LBytes[I * 2 + 1]) shl 8);
    S[I + 1] := Char(W);
  end;
  Result := True;
end;

function EncodePathLossless(const RawUtf16: string;
  ClientSupportsUtf16B64: Boolean; out TextPath, Utf16B64: string;
  out Encoding: TDbFsNameEncoding;
  var Reasons: TDbFsCompletenessReasons): Boolean;
begin
  TextPath := '';
  Utf16B64 := '';
  if not HasLoneUtf16Surrogate(RawUtf16) then
  begin
    TextPath := RawUtf16;
    Encoding := neUtf8;
    Exit(True);
  end;
  // Lossless transport: never silently collapse lone surrogates into U+FFFD.
  Encoding := neUtf16LeB64;
  Utf16B64 := EncodeUtf16LeBase64(RawUtf16);
  if not ClientSupportsUtf16B64 then
  begin
    Include(Reasons, crNonUtf8Unsupported);
    Exit(False);
  end;
  Result := True;
end;

{ Policy helpers }

function ComputeSafeForReconcile(Complete, InRing, RootUnchanged: Boolean;
  const Reasons: TDbFsCompletenessReasons): Boolean;
begin
  Result := Complete and InRing and RootUnchanged and
    ((Reasons * CBlockingReconcileReasons) = []);
end;

function CanFallbackToTier0(ErrReason: TDbFsErrorReason;
  AllowTier0Fallback: Boolean): Boolean;
begin
  // Strictly limited to absent/stopped service when explicitly allowed.
  Result := AllowTier0Fallback and
    (ErrReason in [erServiceNotInstalled, erServiceStopped]);
end;

{ Enum string codecs }

function FsCapabilityToStr(Cap: TDbFsIndexCapability): string;
begin
  case Cap of
    capSearch:   Result := 'search';
    capPinyin:   Result := 'pinyin';
    capScanTree: Result := 'scan_tree';
    capChanges:  Result := 'changes';
    capStats:    Result := 'stats';
  else
    Result := '';
  end;
end;

function StrToFsCapability(const S: string; out Cap: TDbFsIndexCapability): Boolean;
var
  L: string;
begin
  L := LowerCase(Trim(S));
  if L = 'search' then Cap := capSearch
  else if L = 'pinyin' then Cap := capPinyin
  else if L = 'scan_tree' then Cap := capScanTree
  else if L = 'changes' then Cap := capChanges
  else if L = 'stats' then Cap := capStats
  else Exit(False);
  Result := True;
end;

function FsBackendKindToStr(Kind: TDbFsBackendKind): string;
begin
  case Kind of
    fbIndexService:     Result := 'index_service';
    fbFastScannerTier0: Result := 'fast_scanner_tier0';
    fbEverythingIpc:    Result := 'everything_ipc';
  else
    Result := 'none';
  end;
end;

function FsVolumeStateToStr(State: TDbFsVolumeState): string;
begin
  case State of
    vsBuildingSkeleton: Result := 'building_skeleton';
    vsHydratingMeta:    Result := 'hydrating_meta';
    vsReplayingUsn:     Result := 'replaying_usn';
    vsReady:            Result := 'ready';
    vsDegradedPartial:  Result := 'degraded_partial';
  else
    Result := 'unavailable';
  end;
end;

function StrToFsVolumeState(const S: string; out State: TDbFsVolumeState): Boolean;
var
  L: string;
begin
  L := LowerCase(Trim(S));
  if L = 'unavailable' then State := vsUnavailable
  else if L = 'building_skeleton' then State := vsBuildingSkeleton
  else if L = 'hydrating_meta' then State := vsHydratingMeta
  else if L = 'replaying_usn' then State := vsReplayingUsn
  else if L = 'ready' then State := vsReady
  else if L = 'degraded_partial' then State := vsDegradedPartial
  else Exit(False);
  Result := True;
end;

function FsErrorReasonToStr(Reason: TDbFsErrorReason): string;
begin
  case Reason of
    erNone:                  Result := 'none';
    erServiceNotInstalled:   Result := 'service_not_installed';
    erServiceStopped:        Result := 'service_stopped';
    erServiceTransitioning:  Result := 'service_transitioning';
    erAccessDenied:          Result := 'access_denied';
    erUntrustedServer:       Result := 'untrusted_server';
    erProtocolError:         Result := 'protocol_error';
    erVersionMismatch:       Result := 'version_mismatch';
    erVolumeUnavailable:     Result := 'volume_unavailable';
    erResyncRequired:        Result := 'resync_required';
    erTimeout:               Result := 'timeout';
    erCancelled:             Result := 'cancelled';
    erUnsupportedCapability: Result := 'unsupported_capability';
    erInternalError:         Result := 'internal_error';
  else
    Result := 'internal_error';
  end;
end;

function StrToFsErrorReason(const S: string; out Reason: TDbFsErrorReason): Boolean;
var
  L: string;
begin
  L := LowerCase(Trim(S));
  if L = 'none' then Reason := erNone
  else if L = 'service_not_installed' then Reason := erServiceNotInstalled
  else if L = 'service_stopped' then Reason := erServiceStopped
  else if L = 'service_transitioning' then Reason := erServiceTransitioning
  else if L = 'access_denied' then Reason := erAccessDenied
  else if L = 'untrusted_server' then Reason := erUntrustedServer
  else if L = 'protocol_error' then Reason := erProtocolError
  else if L = 'version_mismatch' then Reason := erVersionMismatch
  else if L = 'volume_unavailable' then Reason := erVolumeUnavailable
  else if L = 'resync_required' then Reason := erResyncRequired
  else if L = 'timeout' then Reason := erTimeout
  else if L = 'cancelled' then Reason := erCancelled
  else if L = 'unsupported_capability' then Reason := erUnsupportedCapability
  else if L = 'internal_error' then Reason := erInternalError
  else Exit(False);
  Result := True;
end;

function FsCompletenessReasonToStr(Reason: TDbFsCompletenessReason): string;
begin
  case Reason of
    crPartialIo:           Result := 'partial_io';
    crSkeletonOnly:        Result := 'skeleton_only';
    crAuthRetryExhausted:  Result := 'auth_retry_exhausted';
    crDirRetryExhausted:   Result := 'dir_retry_exhausted';
    crRingOverflow:        Result := 'ring_overflow';
    crCancelled:           Result := 'cancelled';
    crNonUtf8Unsupported:  Result := 'non_utf8_unsupported';
    crMetadataDirty:       Result := 'metadata_dirty';
    crBudgetTruncated:     Result := 'budget_truncated';
    crRootIdentityChanged: Result := 'root_identity_changed';
  else
    Result := '';
  end;
end;

function StrToFsCompletenessReason(const S: string;
  out Reason: TDbFsCompletenessReason): Boolean;
var
  L: string;
begin
  L := LowerCase(Trim(S));
  if L = 'partial_io' then Reason := crPartialIo
  else if L = 'skeleton_only' then Reason := crSkeletonOnly
  else if L = 'auth_retry_exhausted' then Reason := crAuthRetryExhausted
  else if L = 'dir_retry_exhausted' then Reason := crDirRetryExhausted
  else if L = 'ring_overflow' then Reason := crRingOverflow
  else if L = 'cancelled' then Reason := crCancelled
  else if L = 'non_utf8_unsupported' then Reason := crNonUtf8Unsupported
  else if L = 'metadata_dirty' then Reason := crMetadataDirty
  else if L = 'budget_truncated' then Reason := crBudgetTruncated
  else if L = 'root_identity_changed' then Reason := crRootIdentityChanged
  else Exit(False);
  Result := True;
end;

function FsReasonsToJsonArray(const Reasons: TDbFsCompletenessReasons): TJSONArray;
var
  R: TDbFsCompletenessReason;
begin
  Result := TJSONArray.Create;
  for R := Low(TDbFsCompletenessReason) to High(TDbFsCompletenessReason) do
    if R in Reasons then
      Result.Add(FsCompletenessReasonToStr(R));
end;

function FsJsonArrayToReasons(const Arr: TJSONArray): TDbFsCompletenessReasons;
var
  I: Integer;
  R: TDbFsCompletenessReason;
begin
  Result := [];
  if Arr = nil then
    Exit;
  for I := 0 to Arr.Count - 1 do
    if StrToFsCompletenessReason(Arr.Items[I].Value, R) then
      Include(Result, R);
end;

function FsSearchSortToStr(Sort: TDbFsSearchSort): string;
begin
  case Sort of
    ssRelevance: Result := 'relevance';
    ssNameAsc:   Result := 'name_asc';
    ssSizeDesc:  Result := 'size_desc';
    ssMtimeDesc: Result := 'mtime_desc';
  else
    Result := 'relevance';
  end;
end;

function StrToFsSearchSort(const S: string; out Sort: TDbFsSearchSort): Boolean;
var
  L: string;
begin
  L := LowerCase(Trim(S));
  if L = 'relevance' then Sort := ssRelevance
  else if L = 'name_asc' then Sort := ssNameAsc
  else if L = 'size_desc' then Sort := ssSizeDesc
  else if L = 'mtime_desc' then Sort := ssMtimeDesc
  else Exit(False);
  Result := True;
end;

function FsStatsKindToStr(Kind: TDbFsStatsKind): string;
begin
  case Kind of
    skTree:       Result := 'tree';
    skTopFiles:   Result := 'top_files';
    skSizeGroups: Result := 'size_groups';
  else
    Result := 'tree';
  end;
end;

function StrToFsStatsKind(const S: string; out Kind: TDbFsStatsKind): Boolean;
var
  L: string;
begin
  L := LowerCase(Trim(S));
  if L = 'tree' then Kind := skTree
  else if L = 'top_files' then Kind := skTopFiles
  else if L = 'size_groups' then Kind := skSizeGroups
  else Exit(False);
  Result := True;
end;

function FsChangeKindToStr(Kind: TDbFsChangeKind): string;
begin
  case Kind of
    ckCreate:              Result := 'create';
    ckDelete:              Result := 'delete';
    ckRenameMove:          Result := 'rename_move';
    ckHardLink:            Result := 'hard_link';
    ckMetaChange:          Result := 'meta_change';
    ckSecurityChange:      Result := 'security_change';
    ckReparseChange:       Result := 'reparse_change';
    ckRootIdentityChanged: Result := 'root_identity_changed';
    ckOverflow:            Result := 'overflow';
  else
    Result := 'meta_change';
  end;
end;

function StrToFsChangeKind(const S: string; out Kind: TDbFsChangeKind): Boolean;
var
  L: string;
begin
  L := LowerCase(Trim(S));
  if L = 'create' then Kind := ckCreate
  else if L = 'delete' then Kind := ckDelete
  else if L = 'rename_move' then Kind := ckRenameMove
  else if L = 'hard_link' then Kind := ckHardLink
  else if L = 'meta_change' then Kind := ckMetaChange
  else if L = 'security_change' then Kind := ckSecurityChange
  else if L = 'reparse_change' then Kind := ckReparseChange
  else if L = 'root_identity_changed' then Kind := ckRootIdentityChanged
  else if L = 'overflow' then Kind := ckOverflow
  else Exit(False);
  Result := True;
end;

function FsNameEncodingToStr(Enc: TDbFsNameEncoding): string;
begin
  if Enc = neUtf16LeB64 then
    Result := 'utf16le_b64'
  else
    Result := 'utf8';
end;

function StrToFsNameEncoding(const S: string; out Enc: TDbFsNameEncoding): Boolean;
var
  L: string;
begin
  L := LowerCase(Trim(S));
  if L = 'utf8' then Enc := neUtf8
  else if L = 'utf16le_b64' then Enc := neUtf16LeB64
  else Exit(False);
  Result := True;
end;

end.
