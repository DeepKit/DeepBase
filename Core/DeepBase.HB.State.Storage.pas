{ ============================================================================
  DeepBase.HB.State.Storage - Display State Manager (Core facade)

  Version: 2.0 (Delphi 13.1 on Win64 / Cross-Platform RTL)
  Description: Schema registry, typed/PII validation and dirty-delta assembly
               for US-05 display state. Storage and inter-process transactions
               are owned by an injected IHbDisplayStateBackend implementation
               (default file backend lives in Persistence).
  Thread Safety: Registry/cache guarded by an in-process critical section;
                 cross-process ordering is defined by the backend revision.
  ============================================================================ }

unit DeepBase.HB.State.Storage;

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.SyncObjs,
  System.JSON,
  System.DateUtils,
  System.Math,
  System.Generics.Collections,
  System.RegularExpressions,
  DeepBase.HB.Touchpoint.Types;

type
  THbFieldType = (
    ftInteger,
    ftFloat,
    ftBoolean,
    ftStringEnum,
    ftRatio,
    ftGeometry,
    ftIdentifier,
    ftLayoutJson
  );

  THbStateFieldDef = record
    FieldName: string;
    FieldType: THbFieldType;
    DefaultValue: string;
    AllowedEnumValues: TArray<string>;
    class function Create(const AName: string; AType: THbFieldType;
      const ADefault: string; const AAllowedEnums: TArray<string> = nil): THbStateFieldDef; static;
  end;

  THbStateScope = record
    SurfaceId: string;
    ControlId: string;
    class function Create(const ASurfaceId, AControlId: string): THbStateScope; static;
  end;

  /// <summary>
  /// One persisted display-state cell. Generation is retained as caller audit
  /// metadata only; ordering is defined by the shared commit Revision.
  /// </summary>
  THbStateCell = record
    SurfaceId: string;
    ControlId: string;
    FieldName: string;
    Value: string;
    Generation: Int64;
    Revision: Int64;
    TimestampUtc: TDateTime;
    IsDirty: Boolean;
    Epoch: Int64;
    OpId: string;
    class function Create(const ASurface, AControl, AField, AVal: string;
      AGen: Int64; ATimestamp: TDateTime; AIsDirty: Boolean = True; AEpoch: Int64 = 0;
      ARevision: Int64 = 0; const AOpId: string = ''): THbStateCell; static;
  end;

  /// <summary>
  /// Dirty field change carrying the epoch observed when the edit was formed.
  /// A delta whose epoch predates the published epoch is rejected by the
  /// backend and never resurrects pre-reset state.
  /// </summary>
  THbStateDelta = record
    SurfaceId: string;
    ControlId: string;
    FieldName: string;
    Value: string;
    OpId: string;
    Epoch: Int64;
  end;

  THbStateSnapshot = record
    SchemaVersion: Integer;
    Revision: Int64;
    Epoch: Int64;
    AppId: string;
    UserId: string;
    Cells: TArray<THbStateCell>;
    OpIds: TArray<string>;
  end;

  THbCommitStatus = (
    csCommitted,
    csPending,
    csConflict,
    csTimeout,
    csReadOnlySchema,
    csFailed
  );

  THbCommitReceipt = record
    Status: THbCommitStatus;
    Revision: Int64;
    Epoch: Int64;
    AppliedCount: Integer;
    DiscardedCount: Integer;
    Reason: string;
    class function Create(AStatus: THbCommitStatus; ARevision, AEpoch: Int64;
      AApplied, ADiscarded: Integer; const AReason: string): THbCommitReceipt; static;
    function Committed: Boolean;
    function StatusName: string;
  end;

  THbLoadStatus = (
    lsLoaded,
    lsNotFound,
    lsCorrupt,
    lsScopeMismatch,
    lsUnsupportedSchema,
    lsFailed
  );

  THbLoadResult = record
    Status: THbLoadStatus;
    Snapshot: THbStateSnapshot;
    Reason: string;
    class function Create(AStatus: THbLoadStatus; const ASnapshot: THbStateSnapshot;
      const AReason: string): THbLoadResult; static;
    function Loaded: Boolean;
    function StatusName: string;
  end;

  /// <summary>
  /// Single display-state backend contract. Implementations own storage and
  /// inter-process locking; all merge/epoch/revision decisions are made while
  /// the backend holds its cross-process transaction lock.
  /// </summary>
  IHbDisplayStateBackend = interface
    ['{6B1C0A57-6C17-4E44-9D9D-3A1A7E0C9B21}']
    function GetBackendId: string;
    function GetStorageDirectory: string;
    function Load: THbLoadResult;
    function Commit(const AAppId, AUserId: string; ASchemaVersion: Integer;
      const ADeltas: TArray<THbStateDelta>; ADeltaEpoch: Int64;
      ALockTimeoutMs: Cardinal): THbCommitReceipt;
    function Reset(const AAppId, AUserId: string; ASchemaVersion: Integer;
      ADeltaEpoch: Int64; ALockTimeoutMs: Cardinal): THbCommitReceipt;
  end;

  THbDisplayStateBackendFactory = reference to function(
    const AAppId, AUserId, AStorageDir: string): IHbDisplayStateBackend;


  /// <summary>
  /// Security audit log entry when non-whitelisted or PII payload is rejected.
  /// </summary>
  THbSecurityRejectLog = record
    TimestampUtc: TDateTime;
    SurfaceId: string;
    ControlId: string;
    FieldName: string;
    Reason: string;
  end;

  /// <summary>
  /// Cross-process display state manager. Storage/lock implementation is
  /// injected; this class owns the schema, validation and dirty queue.
  /// </summary>
  THbDisplayStateManager = class
  private
    FAppId: string;
    FUserId: string;
    FStorageDirectory: string;
    FSchemaVersion: Integer;
    FLockTimeoutMs: Cardinal;
    FObservedEpoch: Int64;
    FLocalLock: TCriticalSection;
    FRegisteredFields: TDictionary<string, THbStateFieldDef>;
    FMemoryCache: TDictionary<string, THbStateCell>;
    FSecurityLogs: TList<THbSecurityRejectLog>;
    FPIIRegex: TRegEx;
    FBackend: IHbDisplayStateBackend;
    FLastReceipt: THbCommitReceipt;

    function MakeKey(const ASurfaceId, AControlId, AFieldName: string): string;
    function ValidateValue(const AFieldDef: THbStateFieldDef; const AValue: string;
      out AErrorReason: string): Boolean;
    function ContainsPII(const AValue: string): Boolean;
    procedure LogSecurityRejection(const ASurface, AControl, AField, AReason: string);
    procedure Hydrate(const ASnapshot: THbStateSnapshot);
    procedure DropStaleDirty(AEpoch: Int64);
    function BuildDeltas: TArray<THbStateDelta>;
  public
    constructor Create(const AAppId, AUserId: string; const AStorageDir: string = '';
      const ABackend: IHbDisplayStateBackend = nil);
    destructor Destroy; override;

    // Schema Registration
    procedure RegisterField(const AFieldDef: THbStateFieldDef);
    function IsFieldRegistered(const AFieldName: string): Boolean;
    function GetFieldDef(const AFieldName: string; out ADef: THbStateFieldDef): Boolean;

    // Public State Access
    function SetValue(const ASurfaceId, AControlId, AFieldName, AValue: string;
      AGeneration: Int64 = 1): Boolean;
    function GetValue(const ASurfaceId, AControlId, AFieldName: string;
      out AValue: string): Boolean;
    function GetValueDef(const ASurfaceId, AControlId, AFieldName, ADefault: string): string;

    // Cross-Process Synchronization
    function Flush: Boolean;
    function FlushWithReceipt(out AReceipt: THbCommitReceipt): Boolean;
    function ReloadFromDisk: Boolean;
    procedure ClearCache;
    procedure ResetAllDefaults;
    function TryResetAllDefaults(out AReceipt: THbCommitReceipt): Boolean;

    // Fast Restore Benchmark Helper
    function BulkRestore(const ASurfaceId, AControlId: string;
      out AValues: TDictionary<string, string>): Integer;

    // Inspection & Audit
    function GetSecurityLogs: TArray<THbSecurityRejectLog>;
    function GetCachedCellCount: Integer;
    function GetObservedEpoch: Int64;

    property AppId: string read FAppId;
    property UserId: string read FUserId;
    property SchemaVersion: Integer read FSchemaVersion write FSchemaVersion;
    property StorageDirectory: string read FStorageDirectory write FStorageDirectory;
    property LockTimeoutMs: Cardinal read FLockTimeoutMs write FLockTimeoutMs;
    property Backend: IHbDisplayStateBackend read FBackend;
    property LastReceipt: THbCommitReceipt read FLastReceipt;
  end;

  /// <summary>
  /// Adapter that bridges IHbSnapshotProvider to THbDisplayStateManager.
  /// </summary>
  THbSnapshotAdapter = class(TInterfacedObject, IHbSnapshotProvider)
  private
    FManager: THbDisplayStateManager;
    FSurfaceId: string;
    FControlId: string;
  public
    constructor Create(AManager: THbDisplayStateManager; const ASurfaceId, AControlId: string);
    function GetSurfaceId: string;
    function GetControlId: string;
    function CaptureSnapshot: string;
    procedure RestoreSnapshot(const APayload: string);
  end;

/// <summary>
/// Encodes one identity component injectively. Components matching
/// [A-Za-z0-9-]+ are kept verbatim so existing simple stores keep their names;
/// everything else (including '_', ':', '/', Unicode and the empty string) is
/// UTF-8 percent-encoded. Encoded components always contain '%', so the
/// verbatim and encoded alphabets cannot alias.
/// </summary>
function EncodeStateIdentityPart(const S: string): string;
function MakeStateScopeKey(const ASurfaceId, AControlId: string): string;
function MakeStateFileName(const AAppId, AUserId: string): string;

procedure RegisterDisplayStateBackendFactory(const AFactory: THbDisplayStateBackendFactory);
function HasDisplayStateBackendFactory: Boolean;
function CreateDisplayStateBackend(const AAppId, AUserId, AStorageDir: string): IHbDisplayStateBackend;

implementation

{ ---- Display-state contract types, identity encoding and backend registry ---- }

function IsVerbatimIdentityChar(C: Char): Boolean;
begin
  Result := CharInSet(C, ['A'..'Z', 'a'..'z', '0'..'9', '-']);
end;

function EncodeStateIdentityPart(const S: string): string;
var
  Bytes: TBytes;
  B: Byte;
  I: Integer;
  NeedsEncoding: Boolean;
begin
  if S = '' then
    Exit('%00');

  NeedsEncoding := False;
  for I := 1 to Length(S) do
    if not IsVerbatimIdentityChar(S[I]) then
    begin
      NeedsEncoding := True;
      Break;
    end;

  if not NeedsEncoding then
    Exit(S);

  Bytes := TEncoding.UTF8.GetBytes(S);
  Result := '';
  for B in Bytes do
    Result := Result + '%' + IntToHex(B, 2);
end;

function MakeStateScopeKey(const ASurfaceId, AControlId: string): string;
begin
  Result := Format('%d:%s/%d:%s',
    [Length(ASurfaceId), ASurfaceId, Length(AControlId), AControlId]);
end;

function MakeStateFileName(const AAppId, AUserId: string): string;
begin
  Result := Format('state_%s_%s.json',
    [EncodeStateIdentityPart(AAppId), EncodeStateIdentityPart(AUserId)]);
end;

var
  GBackendFactory: THbDisplayStateBackendFactory;
  GFactoryLock: TObject;

procedure RegisterDisplayStateBackendFactory(const AFactory: THbDisplayStateBackendFactory);
var
  Lock: TObject;
begin
  Lock := GFactoryLock;
  TMonitor.Enter(Lock);
  try
    GBackendFactory := AFactory;
  finally
    TMonitor.Exit(Lock);
  end;
end;

function HasDisplayStateBackendFactory: Boolean;
begin
  TMonitor.Enter(GFactoryLock);
  try
    Result := Assigned(GBackendFactory);
  finally
    TMonitor.Exit(GFactoryLock);
  end;
end;

function CreateDisplayStateBackend(const AAppId, AUserId,
  AStorageDir: string): IHbDisplayStateBackend;
var
  Factory: THbDisplayStateBackendFactory;
begin
  TMonitor.Enter(GFactoryLock);
  try
    Factory := GBackendFactory;
  finally
    TMonitor.Exit(GFactoryLock);
  end;
  if not Assigned(Factory) then
    raise EInvalidOperation.Create(
      'No display-state backend factory registered. Link the Persistence ' +
      'backend unit (DeepBase.Persistence.HB.DisplayState.FileJson) or register ' +
      'a product backend before creating THbDisplayStateManager.');
  Result := Factory(AAppId, AUserId, AStorageDir);
end;

{ THbStateFieldDef }

class function THbStateFieldDef.Create(const AName: string; AType: THbFieldType;
  const ADefault: string; const AAllowedEnums: TArray<string>): THbStateFieldDef;
begin
  Result.FieldName := AName;
  Result.FieldType := AType;
  Result.DefaultValue := ADefault;
  Result.AllowedEnumValues := AAllowedEnums;
end;

{ THbStateScope }

class function THbStateScope.Create(const ASurfaceId, AControlId: string): THbStateScope;
begin
  Result.SurfaceId := ASurfaceId;
  Result.ControlId := AControlId;
end;

{ THbStateCell }

class function THbStateCell.Create(const ASurface, AControl, AField, AVal: string;
  AGen: Int64; ATimestamp: TDateTime; AIsDirty: Boolean; AEpoch: Int64;
  ARevision: Int64; const AOpId: string): THbStateCell;
begin
  Result.SurfaceId := ASurface;
  Result.ControlId := AControl;
  Result.FieldName := AField;
  Result.Value := AVal;
  Result.Generation := AGen;
  Result.Revision := ARevision;
  Result.TimestampUtc := ATimestamp;
  Result.IsDirty := AIsDirty;
  Result.Epoch := AEpoch;
  Result.OpId := AOpId;
end;

{ THbCommitReceipt }

class function THbCommitReceipt.Create(AStatus: THbCommitStatus; ARevision,
  AEpoch: Int64; AApplied, ADiscarded: Integer;
  const AReason: string): THbCommitReceipt;
begin
  Result.Status := AStatus;
  Result.Revision := ARevision;
  Result.Epoch := AEpoch;
  Result.AppliedCount := AApplied;
  Result.DiscardedCount := ADiscarded;
  Result.Reason := AReason;
end;

function THbCommitReceipt.Committed: Boolean;
begin
  Result := Status = csCommitted;
end;

function THbCommitReceipt.StatusName: string;
const
  NAMES: array[THbCommitStatus] of string = (
    'Committed', 'Pending', 'Conflict', 'Timeout', 'ReadOnlySchema', 'Failed');
begin
  Result := NAMES[Status];
end;

{ THbLoadResult }

class function THbLoadResult.Create(AStatus: THbLoadStatus;
  const ASnapshot: THbStateSnapshot; const AReason: string): THbLoadResult;
begin
  Result.Status := AStatus;
  Result.Snapshot := ASnapshot;
  Result.Reason := AReason;
end;

function THbLoadResult.Loaded: Boolean;
begin
  Result := Status in [lsLoaded, lsNotFound];
end;

function THbLoadResult.StatusName: string;
const
  NAMES: array[THbLoadStatus] of string = (
    'Loaded', 'NotFound', 'Corrupt', 'ScopeMismatch', 'UnsupportedSchema', 'Failed');
begin
  Result := NAMES[Status];
end;


{ THbDisplayStateManager }

constructor THbDisplayStateManager.Create(const AAppId, AUserId, AStorageDir: string;
  const ABackend: IHbDisplayStateBackend);
begin
  inherited Create;
  FAppId := AAppId;
  FUserId := AUserId;
  FSchemaVersion := 1;
  FLockTimeoutMs := 1000;
  FObservedEpoch := 0;

  FBackend := ABackend;
  if FBackend = nil then
    FBackend := CreateDisplayStateBackend(AAppId, AUserId, AStorageDir);

  if AStorageDir <> '' then
    FStorageDirectory := AStorageDir
  else
    FStorageDirectory := FBackend.GetStorageDirectory;

  FLocalLock := TCriticalSection.Create;
  FRegisteredFields := TDictionary<string, THbStateFieldDef>.Create;
  FMemoryCache := TDictionary<string, THbStateCell>.Create;
  FSecurityLogs := TList<THbSecurityRejectLog>.Create;

  FPIIRegex := TRegEx.Create(
    '(?i)(bearer\s+[a-z0-9\-\._~\+\/]+=*)|' +
    '([a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,})|' +
    '((?:\+?86[-.\s]?)?1[3-9]\d{9}\b)|' +
    '((?:\+?\d{1,4}[-.\s])?\(?\d{2,4}\)?[-.\s]\d{6,8}\b)|' +
    '("password"\s*:\s*"[^"]+")|' +
    '("token"\s*:\s*"[^"]+")'
  );
end;

destructor THbDisplayStateManager.Destroy;
begin
  FSecurityLogs.Free;
  FMemoryCache.Free;
  FRegisteredFields.Free;
  FLocalLock.Free;
  FBackend := nil;
  inherited Destroy;
end;

function THbDisplayStateManager.MakeKey(const ASurfaceId, AControlId,
  AFieldName: string): string;
begin
  Result := MakeStateScopeKey(ASurfaceId, AControlId) + '/' + AFieldName;
end;

function THbDisplayStateManager.ContainsPII(const AValue: string): Boolean;
begin
  Result := FPIIRegex.IsMatch(AValue);
end;

procedure THbDisplayStateManager.LogSecurityRejection(const ASurface, AControl,
  AField, AReason: string);
var
  L: THbSecurityRejectLog;
begin
  L.TimestampUtc := TTimeZone.Local.ToUniversalTime(Now);
  L.SurfaceId := ASurface;
  L.ControlId := AControl;
  L.FieldName := AField;
  L.Reason := AReason;
  FSecurityLogs.Add(L);
end;

function THbDisplayStateManager.ValidateValue(const AFieldDef: THbStateFieldDef;
  const AValue: string; out AErrorReason: string): Boolean;
var
  IVal: Integer;
  FVal: Double;
  BVal: Boolean;
  Found: Boolean;
begin
  AErrorReason := '';

  if ContainsPII(AValue) then
  begin
    AErrorReason := 'PII_DETECTED_FORBIDDEN_CONTENT';
    Exit(False);
  end;

  case AFieldDef.FieldType of
    ftInteger:
      if not TryStrToInt(AValue, IVal) then
      begin
        AErrorReason := 'INVALID_INTEGER_FORMAT';
        Exit(False);
      end;
    ftFloat:
      if not TryStrToFloat(AValue, FVal) then
      begin
        AErrorReason := 'INVALID_FLOAT_FORMAT';
        Exit(False);
      end;
    ftBoolean:
      if not TryStrToBool(AValue, BVal) then
      begin
        AErrorReason := 'INVALID_BOOLEAN_FORMAT';
        Exit(False);
      end;
    ftRatio:
      begin
        if (not TryStrToFloat(AValue, FVal)) or (FVal < 0.0) or (FVal > 1.0) then
        begin
          AErrorReason := 'RATIO_OUT_OF_BOUNDS_0_1';
          Exit(False);
        end;
      end;
    ftStringEnum:
      begin
        Found := False;
        for var E in AFieldDef.AllowedEnumValues do
        begin
          if SameText(E, AValue) then
          begin
            Found := True;
            Break;
          end;
        end;
        if not Found then
        begin
          AErrorReason := 'VALUE_NOT_IN_ALLOWED_ENUM_WHITELIST';
          Exit(False);
        end;
      end;
    ftGeometry:
      begin
        if Length(AValue) > 64 then
        begin
          AErrorReason := 'GEOMETRY_STRING_TOO_LONG';
          Exit(False);
        end;
      end;
    ftIdentifier:
      begin
        if (Length(AValue) = 0) or (Length(AValue) > 64) then
        begin
          AErrorReason := 'IDENTIFIER_LENGTH_OUT_OF_BOUNDS';
          Exit(False);
        end;
        if not CharInSet(AValue[1], ['A'..'Z', 'a'..'z', '0'..'9']) then
        begin
          AErrorReason := 'IDENTIFIER_MUST_START_ALPHANUMERIC';
          Exit(False);
        end;
        for var C in AValue do
          if not CharInSet(C, ['A'..'Z', 'a'..'z', '0'..'9', '_', '.', ':', '-']) then
          begin
            AErrorReason := 'IDENTIFIER_CHARSET_VIOLATION';
            Exit(False);
          end;
      end;
    ftLayoutJson:
      begin
        if TEncoding.UTF8.GetByteCount(AValue) > 65536 then
        begin
          AErrorReason := 'LAYOUT_JSON_TOO_LARGE';
          Exit(False);
        end;
        var Parsed := TJSONObject.ParseJSONValue(AValue);
        try
          if Parsed = nil then
          begin
            AErrorReason := 'INVALID_LAYOUT_JSON_SYNTAX';
            Exit(False);
          end;
          if not (Parsed is TJSONObject) then
          begin
            AErrorReason := 'LAYOUT_JSON_MUST_BE_OBJECT';
            Exit(False);
          end;
        finally
          Parsed.Free;
        end;
      end;
  end;

  Result := True;
end;

procedure THbDisplayStateManager.RegisterField(const AFieldDef: THbStateFieldDef);
begin
  FLocalLock.Enter;
  try
    FRegisteredFields.AddOrSetValue(AFieldDef.FieldName, AFieldDef);
  finally
    FLocalLock.Leave;
  end;
end;

function THbDisplayStateManager.IsFieldRegistered(const AFieldName: string): Boolean;
begin
  FLocalLock.Enter;
  try
    Result := FRegisteredFields.ContainsKey(AFieldName);
  finally
    FLocalLock.Leave;
  end;
end;

function THbDisplayStateManager.GetFieldDef(const AFieldName: string;
  out ADef: THbStateFieldDef): Boolean;
begin
  FLocalLock.Enter;
  try
    Result := FRegisteredFields.TryGetValue(AFieldName, ADef);
  finally
    FLocalLock.Leave;
  end;
end;

function THbDisplayStateManager.SetValue(const ASurfaceId, AControlId, AFieldName,
  AValue: string; AGeneration: Int64): Boolean;
var
  Def: THbStateFieldDef;
  Err: string;
  Cell: THbStateCell;
  Key: string;
begin
  FLocalLock.Enter;
  try
    if not FRegisteredFields.TryGetValue(AFieldName, Def) then
    begin
      LogSecurityRejection(ASurfaceId, AControlId, AFieldName, 'UNREGISTERED_FIELD_NAME');
      Exit(False);
    end;

    if not ValidateValue(Def, AValue, Err) then
    begin
      LogSecurityRejection(ASurfaceId, AControlId, AFieldName, Err);
      Exit(False);
    end;

    Key := MakeKey(ASurfaceId, AControlId, AFieldName);
    Cell := THbStateCell.Create(
      ASurfaceId, AControlId, AFieldName, AValue,
      AGeneration, TTimeZone.Local.ToUniversalTime(Now),
      True, FObservedEpoch, 0, TGuid.NewGuid.ToString);
    FMemoryCache.AddOrSetValue(Key, Cell);
    Result := True;
  finally
    FLocalLock.Leave;
  end;
end;

function THbDisplayStateManager.GetValue(const ASurfaceId, AControlId,
  AFieldName: string; out AValue: string): Boolean;
var
  Key: string;
  Cell: THbStateCell;
begin
  FLocalLock.Enter;
  try
    Key := MakeKey(ASurfaceId, AControlId, AFieldName);
    if FMemoryCache.TryGetValue(Key, Cell) then
    begin
      AValue := Cell.Value;
      Result := True;
    end
    else
    begin
      AValue := '';
      Result := False;
    end;
  finally
    FLocalLock.Leave;
  end;
end;

function THbDisplayStateManager.GetValueDef(const ASurfaceId, AControlId,
  AFieldName, ADefault: string): string;
var
  V: string;
begin
  if GetValue(ASurfaceId, AControlId, AFieldName, V) then
    Result := V
  else
    Result := ADefault;
end;

procedure THbDisplayStateManager.Hydrate(const ASnapshot: THbStateSnapshot);
var
  Def: THbStateFieldDef;
  Err: string;
  Key: string;
begin
  // Caller holds FLocalLock.
  FMemoryCache.Clear;
  for var Stored in ASnapshot.Cells do
  begin
    if not FRegisteredFields.TryGetValue(Stored.FieldName, Def) then
    begin
      LogSecurityRejection(Stored.SurfaceId, Stored.ControlId, Stored.FieldName,
        'UNREGISTERED_FIELD_NAME');
      Continue;
    end;

    if not ValidateValue(Def, Stored.Value, Err) then
    begin
      LogSecurityRejection(Stored.SurfaceId, Stored.ControlId, Stored.FieldName, Err);
      Continue;
    end;

    Key := MakeKey(Stored.SurfaceId, Stored.ControlId, Stored.FieldName);
    var Clean := Stored;
    Clean.IsDirty := False;
    FMemoryCache.AddOrSetValue(Key, Clean);
  end;
  FObservedEpoch := ASnapshot.Epoch;
end;

procedure THbDisplayStateManager.DropStaleDirty(AEpoch: Int64);
var
  Stale: TArray<string>;
begin
  // Caller holds FLocalLock.
  SetLength(Stale, 0);
  for var Pair in FMemoryCache do
    if Pair.Value.IsDirty and (Pair.Value.Epoch < AEpoch) then
    begin
      SetLength(Stale, Length(Stale) + 1);
      Stale[High(Stale)] := Pair.Key;
    end;
  for var K in Stale do
    FMemoryCache.Remove(K);
end;

function THbDisplayStateManager.BuildDeltas: TArray<THbStateDelta>;
var
  Count: Integer;
begin
  // Caller holds FLocalLock.
  Count := 0;
  for var Pair in FMemoryCache do
    if Pair.Value.IsDirty then
      Inc(Count);
  SetLength(Result, Count);
  Count := 0;
  for var Pair in FMemoryCache do
    if Pair.Value.IsDirty then
    begin
      Result[Count].SurfaceId := Pair.Value.SurfaceId;
      Result[Count].ControlId := Pair.Value.ControlId;
      Result[Count].FieldName := Pair.Value.FieldName;
      Result[Count].Value := Pair.Value.Value;
      Result[Count].OpId := Pair.Value.OpId;
      Result[Count].Epoch := Pair.Value.Epoch;
      Inc(Count);
    end;
end;

function THbDisplayStateManager.FlushWithReceipt(out AReceipt: THbCommitReceipt): Boolean;
var
  Deltas: TArray<THbStateDelta>;
  Epoch: Int64;
begin
  FLocalLock.Enter;
  try
    Deltas := BuildDeltas;
    Epoch := FObservedEpoch;
  finally
    FLocalLock.Leave;
  end;

  AReceipt := FBackend.Commit(FAppId, FUserId, FSchemaVersion, Deltas, Epoch, FLockTimeoutMs);
  FLastReceipt := AReceipt;

  case AReceipt.Status of
    csCommitted:
      begin
        FLocalLock.Enter;
        try
          DropStaleDirty(AReceipt.Epoch);
          FObservedEpoch := Max(FObservedEpoch, AReceipt.Epoch);
        finally
          FLocalLock.Leave;
        end;
        ReloadFromDisk;
        Result := True;
      end;
    csConflict:
      begin
        FLocalLock.Enter;
        try
          DropStaleDirty(AReceipt.Epoch);
          FObservedEpoch := Max(FObservedEpoch, AReceipt.Epoch);
        finally
          FLocalLock.Leave;
        end;
        ReloadFromDisk;
        Result := False;
      end;
  else
    // Pending work stays dirty; never report a failed publication as committed.
    Result := False;
  end;
end;

function THbDisplayStateManager.Flush: Boolean;
var
  Receipt: THbCommitReceipt;
begin
  Result := FlushWithReceipt(Receipt);
end;

function THbDisplayStateManager.ReloadFromDisk: Boolean;
var
  LoadResult: THbLoadResult;
begin
  LoadResult := FBackend.Load;
  if LoadResult.Status in [lsLoaded, lsNotFound] then
  begin
    // A newer on-disk schema is not interpreted by this build: no cell of it is
    // published to callers, and the backend refuses every write attempt with a
    // ReadOnlySchema receipt, so a downgrade can never rewrite the newer store.
    if LoadResult.Snapshot.SchemaVersion > FSchemaVersion then
    begin
      FLocalLock.Enter;
      try
        FMemoryCache.Clear;
      finally
        FLocalLock.Leave;
      end;
      Exit(False);
    end;

    FLocalLock.Enter;
    try
      Hydrate(LoadResult.Snapshot);
    finally
      FLocalLock.Leave;
    end;
    Result := True;
  end
  else
  begin
    // Corrupt / scope mismatch / unsupported schema / read failure: publish no
    // stale view of the store. The backend preserves the original bytes.
    FLocalLock.Enter;
    try
      FMemoryCache.Clear;
    finally
      FLocalLock.Leave;
    end;
    Result := False;
  end;
end;

procedure THbDisplayStateManager.ClearCache;
begin
  FLocalLock.Enter;
  try
    FMemoryCache.Clear;
  finally
    FLocalLock.Leave;
  end;
end;

function THbDisplayStateManager.TryResetAllDefaults(out AReceipt: THbCommitReceipt): Boolean;
var
  Epoch: Int64;
begin
  FLocalLock.Enter;
  try
    Epoch := FObservedEpoch;
  finally
    FLocalLock.Leave;
  end;

  AReceipt := FBackend.Reset(FAppId, FUserId, FSchemaVersion, Epoch, FLockTimeoutMs);
  FLastReceipt := AReceipt;

  if AReceipt.Committed then
  begin
    FLocalLock.Enter;
    try
      FMemoryCache.Clear;
      FObservedEpoch := Max(FObservedEpoch, AReceipt.Epoch);
    finally
      FLocalLock.Leave;
    end;
    Result := True;
  end
  else
    Result := False;
end;

procedure THbDisplayStateManager.ResetAllDefaults;
var
  Receipt: THbCommitReceipt;
begin
  // Lock timeout / failed publication must preserve the previous committed
  // file, the in-memory committed cells and the effective epoch.
  TryResetAllDefaults(Receipt);
end;

function THbDisplayStateManager.BulkRestore(const ASurfaceId, AControlId: string;
  out AValues: TDictionary<string, string>): Integer;
var
  Prefix: string;
begin
  AValues := TDictionary<string, string>.Create;
  Prefix := MakeStateScopeKey(ASurfaceId, AControlId) + '/';

  FLocalLock.Enter;
  try
    for var Pair in FMemoryCache do
    begin
      if Pair.Key.StartsWith(Prefix) then
        AValues.AddOrSetValue(Pair.Value.FieldName, Pair.Value.Value);
    end;
    Result := AValues.Count;
  finally
    FLocalLock.Leave;
  end;
end;

function THbDisplayStateManager.GetSecurityLogs: TArray<THbSecurityRejectLog>;
begin
  FLocalLock.Enter;
  try
    Result := FSecurityLogs.ToArray;
  finally
    FLocalLock.Leave;
  end;
end;

function THbDisplayStateManager.GetCachedCellCount: Integer;
begin
  FLocalLock.Enter;
  try
    Result := FMemoryCache.Count;
  finally
    FLocalLock.Leave;
  end;
end;

function THbDisplayStateManager.GetObservedEpoch: Int64;
begin
  FLocalLock.Enter;
  try
    Result := FObservedEpoch;
  finally
    FLocalLock.Leave;
  end;
end;

{ THbSnapshotAdapter }

constructor THbSnapshotAdapter.Create(AManager: THbDisplayStateManager;
  const ASurfaceId, AControlId: string);
begin
  inherited Create;
  FManager := AManager;
  FSurfaceId := ASurfaceId;
  FControlId := AControlId;
end;

function THbSnapshotAdapter.GetSurfaceId: string;
begin
  Result := FSurfaceId;
end;

function THbSnapshotAdapter.GetControlId: string;
begin
  Result := FControlId;
end;

function THbSnapshotAdapter.CaptureSnapshot: string;
var
  Dict: TDictionary<string, string>;
  JO: TJSONObject;
begin
  if FManager = nil then
    Exit('{}');

  FManager.BulkRestore(FSurfaceId, FControlId, Dict);
  try
    JO := TJSONObject.Create;
    try
      for var Pair in Dict do
        JO.AddPair(Pair.Key, Pair.Value);
      Result := JO.ToJSON;
    finally
      JO.Free;
    end;
  finally
    Dict.Free;
  end;
end;

procedure THbSnapshotAdapter.RestoreSnapshot(const APayload: string);
var
  Val: TJSONValue;
  JO: TJSONObject;
begin
  if (FManager = nil) or (APayload = '') then
    Exit;

  Val := TJSONObject.ParseJSONValue(APayload);
  if Val is TJSONObject then
  begin
    JO := TJSONObject(Val);
    try
      for var I := 0 to JO.Count - 1 do
      begin
        var P := JO.Pairs[I];
        FManager.SetValue(FSurfaceId, FControlId, P.JsonString.Value, P.JsonValue.Value);
      end;
    finally
      JO.Free;
    end;
  end
  else
    Val.Free;
end;

initialization
  GFactoryLock := TObject.Create;

finalization
  GFactoryLock.Free;

end.
