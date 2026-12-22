unit DeepBase.Desktop.Actor.ProfileStore;
{ ============================================================================
  DeepBase.Desktop.Actor.ProfileStore - DA M1 持久层（规格 §3.2/§3.3）：
  shared.db（宿主只写、Actor 只读 query_only）+ consumer.db（Actor 独占读写：
  高水位 / 时钟守卫 / 吊销 / commit_lock / circuit_breaker / audit）。
  装载顺序：SQL 列 vs profile.json 逐字段比对 → ManifestVerifier 验签 →
  文件哈希 → 吊销/水位/时钟守卫。FireDAC SQLite 唯一实现，经 DeepBasePersistence。
  ============================================================================ }

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections, System.SyncObjs,
  System.JSON, System.Zip, System.IOUtils,
  FireDAC.Comp.Client, FireDAC.Phys.SQLite,
  DeepBase.Desktop.Actor.Types, DeepBase.Desktop.Actor.Binding;

const
  DA_RUNTIME_ABI_MAJOR = 1;
  DA_RUNTIME_ABI_MINOR = 1;
  DA_PACK_MAX_FILES = 64;
  DA_PACK_MAX_FILE_BYTES = 2 * 1024 * 1024;
  DA_PACK_MAX_TOTAL_BYTES = 16 * 1024 * 1024;

type
  TGuiPackFile = record
    Name: string;
    Data: TBytes;
  end;

  TGuiProfileStore = class
  private
    FSharedPath: string;
    FConsumerPath: string;
    FTrustedKeys: TDictionary<string, string>;
    FUserSelfKeys: TDictionary<string, TUserSelfTrustedKey>;
    FCurrentUserSidProvider: TFunc<string>;
    FRevocationSnapshotEnforced: Boolean;
    FLiveLock: TCriticalSection;
    FLiveLocks: TDictionary<string, string>;
    function OpenConn(const APath: string; AReadOnly: Boolean): TFDConnection;
    function NewQuery(AConn: TFDConnection): TFDQuery;
    function CurrentUserSid: string;
    function IsKeyRevokedInternal(const AKeyId: string): Boolean;
    function GetWatermarkInternal(const APublisherNs, ASlotKey: string): Int64;
    function GetClockGuardInternal: TDateTime;
    function TableHasColumn(AConn: TFDConnection; const ATable, AColumn: string): Boolean;
    procedure MigrateSharedSchema(AConn: TFDConnection);
    procedure MigrateConsumerSchema(AConn: TFDConnection);
    function LoadVerifiedProfileCore(const AProfileKey: string;
      const ABinding: TReleaseBinding; AUseBinding: Boolean; ANowUtc: TDateTime;
      out ABundle: TGuiProfileBundle; out AVerdict: TGuiGateVerdict;
      out AMessage: string; AReadOnlyConsumer: Boolean): TGuiGateVerdict;
    function VerifyUserSelfManifest(const AManifestJson: string;
      AManifest: TJSONObject; const APublisherNs: string;
      AGeneration: Int64; ANowUtc: TDateTime;
      out AIssuedAtUtc: TDateTime; out AErr: string): Boolean;
  public
    constructor Create(const ASharedDbPath, AConsumerDbPath: string);
    destructor Destroy; override;
    procedure AddTrustedKey(const AKeyId, APem: string);
    procedure AddUserSelfTrustedKey(const AKey: TUserSelfTrustedKey);
    procedure SetCurrentUserSidProvider(const AProvider: TFunc<string>);
    procedure EnsureSchemas;
    function LoadVerifiedProfile(const AProfileKey: string; ANowUtc: TDateTime;
      out ABundle: TGuiProfileBundle; out AVerdict: TGuiGateVerdict;
      out AMessage: string; AReadOnlyConsumer: Boolean = False): TGuiGateVerdict;
    function LoadVerifiedProfileByBinding(const ABinding: TReleaseBinding;
      ANowUtc: TDateTime; out ABundle: TGuiProfileBundle;
      out AVerdict: TGuiGateVerdict; out AMessage: string;
      AReadOnlyConsumer: Boolean = False): TGuiGateVerdict;
    function VerifyProfileReadOnly(const AProfileKey: string; ANowUtc: TDateTime;
      out ABundle: TGuiProfileBundle; out AMessage: string): TGuiGateVerdict;
    function VerifyProfileByBindingReadOnly(const ABinding: TReleaseBinding;
      ANowUtc: TDateTime; out ABundle: TGuiProfileBundle;
      out AMessage: string): TGuiGateVerdict;
    function InstallPack(const APackBytes: TBytes; out AMessage: string): TGuiGateVerdict;
    procedure DeleteProfileGeneration(const AProfileKey: string; AGeneration: Int64);
    function CleanupStaleArtifacts(ATtlDays: Integer = 30): Integer;
    procedure RevokeKey(const AKeyId, AReason: string; ANowUtc: TDateTime);
    procedure RevokeProfile(const AProfileKey: string; AUpToGeneration: Int64;
      const AReason: string; ANowUtc: TDateTime);
    procedure RevokeProfileSlot(const APublisherNs, ASlotKey, AProfileKey: string;
      AUpToGeneration: Int64; const AReason: string; ANowUtc: TDateTime);
    procedure RecordRevocationSnapshotSync(ASnapshotGen: Int64;
      const APayloadBytes: TBytes; ASyncedAtUtc: TDateTime);
    function EvaluateActiveRevocationWindow(ATrustTier: TGuiTrustTier;
      ANowUtc: TDateTime; out AMode: TRevocationSnapshotMode;
      out AReason: string): TGuiGateVerdict;
    function LoadUserSelfPolicy(const ABindingScopeKey: string;
      out APolicy: TUserSelfPolicyRecord; out AErr: string): Boolean;
    function SaveUserSelfPolicy(var APolicy: TUserSelfPolicyRecord;
      const ACurrentSid: string; AFromInteractiveLocalDialog: Boolean;
      out AErr: string): Boolean;
    function RevokeUserSelfAutonomousPolicy(const ABindingScopeKey, AReason: string;
      ANowUtc: TDateTime; out AErr: string): Boolean;
    function AsSelfPolicyStore: IGuiSelfPolicyStore;
    function TryBeginCommit(const AActionId, AProfileKey, AControlKey: string;
      AGeneration: Int64; const AEnvHash: string; ANowUtc: TDateTime): Boolean;
    function MarkCommitConfirmed(const AActionId: string; ANowUtc: TDateTime): Boolean;
    function MarkCommitUncertain(const AActionId: string; ANowUtc: TDateTime): Boolean;
    function MarkCommitAborted(const AActionId, AReason: string; ANowUtc: TDateTime): Boolean;
    function ResolveUncertainCommit(const AActionId: string; AAborted: Boolean;
      const AOperatorId, ANote: string; ANowUtc: TDateTime): Boolean;
    function GetCommitState(const AActionId: string): string;
    procedure RecordAudit(const AActionId, AProfileKey, AControlKey,
      AGateResult, AEnvHash: string; ANowUtc: TDateTime;
      const APublisherNs: string = ''; const ASlotKey: string = '';
      AGeneration: Int64 = 0; const AProfileSha256: string = '';
      ABindingGen: Int64 = 0; const ARiskLevel: string = 'read');
    procedure RecordGateFailure(const AProfileKey, AControlKey: string;
      AGeneration: Int64; ACircuitable: Boolean; ATripThreshold: Integer;
      ANowUtc: TDateTime; const ASlotKey: string = '');
    procedure ClearConsecutiveFailures(const AProfileKey, AControlKey: string;
      AGeneration: Int64; const ASlotKey: string = '');
    function IsCircuitOpen(const AProfileKey: string; AGeneration: Int64;
      const AControlKey: string; ANowUtc: TDateTime;
      const ASlotKey: string = ''): Boolean;
    procedure ResetCircuit(const AProfileKey: string; AGeneration: Int64;
      const AControlKey: string; const ASlotKey: string = '');
    class function ValidatePackEntryName(const AName: string): Boolean;
    class function UnpackPack(const APackBytes: TBytes;
      out AFiles: TArray<TGuiPackFile>; out AMessage: string): Boolean;
    property ConsumerDbPath: string read FConsumerPath;
    property RevocationSnapshotEnforced: Boolean
      read FRevocationSnapshotEnforced write FRevocationSnapshotEnforced;
  end;

implementation

uses
  System.DateUtils, System.Math, System.StrUtils, System.NetEncoding,
  { FireDAC 静态工厂注册：缺 Stan.Def 时 TFDConnection.Connected 触发 'Object factory missing'
    (控制台程序表现为 TMonitor.Enter AV)；须显式拉入注册单元，勿依赖 dcl 包。 }
  FireDAC.Stan.Def, FireDAC.Stan.Error, FireDAC.Stan.ExprFuncs,
  FireDAC.Stan.Param, FireDAC.DatS,
  FireDAC.Phys.SQLiteDef,
  DeepBase.Manifest.Verifier, DeepBase.Gate.Verdict, DeepBase.Crypto.Hash,
  DeepBase.Crypto.JCS, DeepBase.Crypto.RSA, DeepBase.Crypto.Ed25519;

type
  TGuiSelfPolicyStoreAdapter = class(TInterfacedObject, IGuiSelfPolicyStore)
  private
    FStore: TGuiProfileStore;
  public
    constructor Create(AStore: TGuiProfileStore);
    function LoadUserSelfPolicy(const ABindingScopeKey: string;
      out APolicy: TUserSelfPolicyRecord; out AErr: string): Boolean;
    function SaveUserSelfPolicy(var APolicy: TUserSelfPolicyRecord;
      const ACurrentSid: string; AFromInteractiveLocalDialog: Boolean;
      out AErr: string): Boolean;
    function RevokeUserSelfAutonomousPolicy(const ABindingScopeKey, AReason: string;
      ANowUtc: TDateTime; out AErr: string): Boolean;
  end;

function InvariantSettings: TFormatSettings;
begin
  Result := TFormatSettings.Create;
  Result.DateSeparator := '-';
  Result.TimeSeparator := ':';
  Result.ShortDateFormat := 'yyyy-mm-dd';
  Result.ShortTimeFormat := 'hh:nn:ss';
  Result.DecimalSeparator := '.';
end;

function UtcToText(AUtc: TDateTime): string;
begin
  Result := FormatDateTime('yyyy-mm-dd"T"hh:nn:ss', AUtc, InvariantSettings) + 'Z';
end;

function TextToUtc(const AText: string; ADefault: TDateTime): TDateTime;
var
  S: string;
begin
  Result := ADefault;
  S := Trim(AText);
  if S = '' then Exit;
  if S.EndsWith('Z') then
    S := Copy(S, 1, Length(S) - 1);
  S := StringReplace(S, 'T', ' ', []);
  if not TryStrToDateTime(S, Result, InvariantSettings) then
    Result := ADefault;
end;

function ParseJsonObject(const AJson: string): TJSONObject;
var
  LValue: TJSONValue;
begin
  Result := nil;
  LValue := TJSONObject.ParseJSONValue(AJson);
  if LValue is TJSONObject then
    Result := TJSONObject(LValue)
  else
    LValue.Free;
end;

function PeekStr(AObj: TJSONObject; const AName: string): string;
var
  LValue: TJSONValue;
begin
  Result := '';
  if AObj = nil then Exit;
  LValue := AObj.GetValue(AName);
  if LValue is TJSONString then
    Result := TJSONString(LValue).Value;
end;

function PeekInt64(AObj: TJSONObject; const AName: string; ADefault: Int64): Int64;
var
  LValue: TJSONValue;
begin
  Result := ADefault;
  if AObj = nil then Exit;
  LValue := AObj.GetValue(AName);
  if LValue is TJSONNumber then
    Result := TJSONNumber(LValue).AsInt64;
end;

{ TGuiSelfPolicyStoreAdapter }
constructor TGuiSelfPolicyStoreAdapter.Create(AStore: TGuiProfileStore);
begin inherited Create; FStore := AStore; end;
function TGuiSelfPolicyStoreAdapter.LoadUserSelfPolicy(const ABindingScopeKey: string; out APolicy: TUserSelfPolicyRecord; out AErr: string): Boolean;
begin Result := (FStore <> nil) and FStore.LoadUserSelfPolicy(ABindingScopeKey, APolicy, AErr); end;
function TGuiSelfPolicyStoreAdapter.SaveUserSelfPolicy(var APolicy: TUserSelfPolicyRecord; const ACurrentSid: string; AFromInteractiveLocalDialog: Boolean; out AErr: string): Boolean;
begin Result := (FStore <> nil) and FStore.SaveUserSelfPolicy(APolicy, ACurrentSid, AFromInteractiveLocalDialog, AErr); end;
function TGuiSelfPolicyStoreAdapter.RevokeUserSelfAutonomousPolicy(const ABindingScopeKey, AReason: string; ANowUtc: TDateTime; out AErr: string): Boolean;
begin Result := (FStore <> nil) and FStore.RevokeUserSelfAutonomousPolicy(ABindingScopeKey, AReason, ANowUtc, AErr); end;

{ TGuiProfileStore }

constructor TGuiProfileStore.Create(const ASharedDbPath, AConsumerDbPath: string);
begin
  inherited Create;
  FSharedPath := ASharedDbPath;
  FConsumerPath := AConsumerDbPath;
  FTrustedKeys := TDictionary<string, string>.Create;
  FUserSelfKeys := TDictionary<string, TUserSelfTrustedKey>.Create;
  FCurrentUserSidProvider := nil;
  FRevocationSnapshotEnforced := True;
  FLiveLock := TCriticalSection.Create;
  FLiveLocks := TDictionary<string, string>.Create;
end;

destructor TGuiProfileStore.Destroy;
begin
  FCurrentUserSidProvider := nil;
  FLiveLocks.Free;
  FLiveLock.Free;
  FUserSelfKeys.Free;
  FTrustedKeys.Free;
  inherited;
end;

procedure TGuiProfileStore.AddTrustedKey(const AKeyId, APem: string);
begin
  FTrustedKeys.AddOrSetValue(AKeyId, APem);
end;

procedure TGuiProfileStore.AddUserSelfTrustedKey(const AKey: TUserSelfTrustedKey);
begin
  if (Trim(AKey.KeyId) <> '') and (Trim(AKey.OwnerSid) <> '') and
     (Trim(AKey.PublisherNs) <> '') and (not SameText(Trim(AKey.PublisherNs), 'official')) then
    FUserSelfKeys.AddOrSetValue(AKey.KeyId, AKey);
end;

procedure TGuiProfileStore.SetCurrentUserSidProvider(const AProvider: TFunc<string>);
begin
  FCurrentUserSidProvider := AProvider;
end;

function TGuiProfileStore.CurrentUserSid: string;
begin
  if Assigned(FCurrentUserSidProvider) then
    Result := FCurrentUserSidProvider()
  else
    Result := GetCurrentLogonUserSidString;
end;

function TGuiProfileStore.AsSelfPolicyStore: IGuiSelfPolicyStore;
begin
  Result := TGuiSelfPolicyStoreAdapter.Create(Self);
end;

function TGuiProfileStore.OpenConn(const APath: string; AReadOnly: Boolean): TFDConnection;
var
  LLink: TFDPhysSQLiteDriverLink;
  LQuery: TFDQuery;
  LF: THandle;
  LHdr: array[0..19] of Byte;
begin
  if AReadOnly and (not TFile.Exists(APath)) then
    Exit(nil);
  Result := TFDConnection.Create(nil);
  LLink := TFDPhysSQLiteDriverLink.Create(Result);
  LLink.DriverID := 'SQLite';
  Result.DriverName := 'SQLite';
  Result.Params.Database := APath;
  Result.Params.Add('Synchronous=Full');
  Result.Params.Add('LockingMode=Normal');
  Result.Params.Add('BusyTimeout=1500');
  if AReadOnly then
  begin
    Result.Params.Add('OpenMode=ReadOnly');
    LF := FileOpen(APath, fmOpenRead or fmShareDenyNone);
    if LF <> THandle(-1) then
    try
      if (FileRead(LF, LHdr, 20) = 20) and (LHdr[18] = 2) then
        Result.Params.Add('JournalMode=WAL');
    finally
      FileClose(LF);
    end;
  end
  else
  begin
    Result.Params.Add('OpenMode=CreateUTF8');
    if SameText(APath, FConsumerPath) then
      Result.Params.Add('JournalMode=WAL');
  end;
  Result.Connected := True;
  if AReadOnly then
  begin
    LQuery := NewQuery(Result);
    try
      LQuery.SQL.Text := 'PRAGMA query_only=ON';
      LQuery.ExecSQL;
    finally
      LQuery.Free;
    end;
  end;
end;

function TGuiProfileStore.NewQuery(AConn: TFDConnection): TFDQuery;
begin
  Result := TFDQuery.Create(nil);
  Result.Connection := AConn;
end;

function TGuiProfileStore.TableHasColumn(AConn: TFDConnection;
  const ATable, AColumn: string): Boolean;
var LQ: TFDQuery;
begin
  Result := False; LQ := NewQuery(AConn);
  try
    LQ.SQL.Text := 'PRAGMA table_info(' + ATable + ')'; LQ.Open;
    while not LQ.Eof do
    begin
      if SameText(LQ.FieldByName('name').AsString, AColumn) then begin Result := True; Break; end;
      LQ.Next;
    end;
  finally LQ.Free; end;
end;

procedure TGuiProfileStore.MigrateSharedSchema(AConn: TFDConnection);
var LQ: TFDQuery;
begin
  LQ := NewQuery(AConn);
  try
    if not TableHasColumn(AConn, 'gui_profiles_cache', 'publisher_ns') then
    begin
      LQ.SQL.Text := 'BEGIN IMMEDIATE'; LQ.ExecSQL;
      try
        LQ.SQL.Text := 'CREATE TABLE gui_profiles_cache_v31 ' + C_SQL_PROFILES_V31_BODY; LQ.ExecSQL;
        LQ.SQL.Text :=
          'INSERT INTO gui_profiles_cache_v31(publisher_ns,slot_key,profile_key,app_id,app_version_min,app_version_max,' +
          'os_major,version,generation,locator_strategy,process_exe_name,window_class,dpi_scale_pct,expected_w,expected_h,' +
          'trust_tier,promotion_stage,calibrator_id,approver_id,signing_key_id,profile_sha256,manifest_bytes,profile_bytes,' +
          'templates_blob,installed_at_utc) SELECT ''official'',slot_key,profile_key,app_id,app_version_min,app_version_max,' +
          'os_major,version,generation,locator_strategy,process_exe_name,window_class,dpi_scale_pct,expected_w,expected_h,' +
          'trust_tier,promotion_stage,calibrator_id,approver_id,signing_key_id,'''',manifest_bytes,profile_bytes,' +
          'templates_blob,installed_at_utc FROM gui_profiles_cache'; LQ.ExecSQL;
        LQ.SQL.Text := 'DROP TABLE gui_profiles_cache'; LQ.ExecSQL;
        LQ.SQL.Text := 'ALTER TABLE gui_profiles_cache_v31 RENAME TO gui_profiles_cache'; LQ.ExecSQL;
        LQ.SQL.Text := 'COMMIT'; LQ.ExecSQL;
      except LQ.SQL.Text := 'ROLLBACK'; try LQ.ExecSQL; except end; raise; end;
    end;
    LQ.SQL.Text := 'CREATE INDEX IF NOT EXISTS idx_gui_profiles_lookup ON gui_profiles_cache (publisher_ns, slot_key, generation DESC)'; LQ.ExecSQL;
    LQ.SQL.Text := 'CREATE INDEX IF NOT EXISTS idx_gui_profiles_pk ON gui_profiles_cache (profile_key, generation DESC)'; LQ.ExecSQL;
    if not TableHasColumn(AConn, 'gui_revocation_snapshots', 'synced_at_utc') then
    begin LQ.SQL.Text := 'ALTER TABLE gui_revocation_snapshots ADD COLUMN synced_at_utc TEXT NOT NULL DEFAULT '''''; LQ.ExecSQL; end;
  finally LQ.Free; end;
end;

procedure TGuiProfileStore.MigrateConsumerSchema(AConn: TFDConnection);
var LQ: TFDQuery;
begin
  LQ := NewQuery(AConn);
  try
    if not TableHasColumn(AConn, 'gui_actor_audit_log', 'publisher_ns') then
    begin LQ.SQL.Text := 'ALTER TABLE gui_actor_audit_log ADD COLUMN publisher_ns TEXT NOT NULL DEFAULT '''''; LQ.ExecSQL; end;
    if not TableHasColumn(AConn, 'gui_actor_audit_log', 'slot_key') then
    begin LQ.SQL.Text := 'ALTER TABLE gui_actor_audit_log ADD COLUMN slot_key TEXT NOT NULL DEFAULT '''''; LQ.ExecSQL; end;
    if not TableHasColumn(AConn, 'gui_actor_audit_log', 'profile_sha256') then
    begin LQ.SQL.Text := 'ALTER TABLE gui_actor_audit_log ADD COLUMN profile_sha256 TEXT NOT NULL DEFAULT '''''; LQ.ExecSQL; end;
    if not TableHasColumn(AConn, 'gui_actor_audit_log', 'binding_gen') then
    begin LQ.SQL.Text := 'ALTER TABLE gui_actor_audit_log ADD COLUMN binding_gen INTEGER NOT NULL DEFAULT 0'; LQ.ExecSQL; end;
    if not TableHasColumn(AConn, 'gate_failures', 'slot_key') then
    begin LQ.SQL.Text := 'ALTER TABLE gate_failures ADD COLUMN slot_key TEXT NOT NULL DEFAULT '''''; LQ.ExecSQL; end;
    if not TableHasColumn(AConn, 'gui_consumer_watermarks', 'publisher_ns') then
    begin
      LQ.SQL.Text := 'BEGIN IMMEDIATE'; LQ.ExecSQL;
      try
        LQ.SQL.Text := 'CREATE TABLE gui_consumer_watermarks_v31 (publisher_ns TEXT NOT NULL DEFAULT ''official'', slot_key TEXT NOT NULL, max_accepted_gen INTEGER NOT NULL CHECK (max_accepted_gen > 0), updated_at_utc TEXT NOT NULL, PRIMARY KEY (publisher_ns, slot_key))'; LQ.ExecSQL;
        LQ.SQL.Text := 'INSERT INTO gui_consumer_watermarks_v31(publisher_ns,slot_key,max_accepted_gen,updated_at_utc) SELECT ''official'',slot_key,max_accepted_gen,updated_at_utc FROM gui_consumer_watermarks'; LQ.ExecSQL;
        LQ.SQL.Text := 'DROP TABLE gui_consumer_watermarks'; LQ.ExecSQL;
        LQ.SQL.Text := 'ALTER TABLE gui_consumer_watermarks_v31 RENAME TO gui_consumer_watermarks'; LQ.ExecSQL;
        LQ.SQL.Text := 'COMMIT'; LQ.ExecSQL;
      except LQ.SQL.Text := 'ROLLBACK'; try LQ.ExecSQL; except end; raise; end;
    end;
    if not TableHasColumn(AConn, 'gui_actor_circuits', 'slot_key') then
    begin
      LQ.SQL.Text := 'BEGIN IMMEDIATE'; LQ.ExecSQL;
      try
        LQ.SQL.Text := 'CREATE TABLE gui_actor_circuits_v31 (profile_key TEXT NOT NULL, slot_key TEXT NOT NULL DEFAULT '''', generation INTEGER NOT NULL, consecutive_failures INTEGER NOT NULL DEFAULT 0, is_open INTEGER NOT NULL DEFAULT 0 CHECK (is_open IN (0, 1)), trip_reason TEXT NOT NULL DEFAULT '''', tripped_at_utc TEXT, reset_by TEXT NOT NULL DEFAULT '''', reset_at_utc TEXT, PRIMARY KEY(profile_key, slot_key, generation))'; LQ.ExecSQL;
        LQ.SQL.Text := 'INSERT INTO gui_actor_circuits_v31(profile_key,slot_key,generation,consecutive_failures,is_open,trip_reason,tripped_at_utc,reset_by,reset_at_utc) SELECT profile_key,'''',generation,consecutive_failures,is_open,trip_reason,tripped_at_utc,reset_by,reset_at_utc FROM gui_actor_circuits'; LQ.ExecSQL;
        LQ.SQL.Text := 'DROP TABLE gui_actor_circuits'; LQ.ExecSQL;
        LQ.SQL.Text := 'ALTER TABLE gui_actor_circuits_v31 RENAME TO gui_actor_circuits'; LQ.ExecSQL;
        LQ.SQL.Text := 'COMMIT'; LQ.ExecSQL;
      except LQ.SQL.Text := 'ROLLBACK'; try LQ.ExecSQL; except end; raise; end;
    end;
  finally LQ.Free; end;
end;

procedure TGuiProfileStore.EnsureSchemas;
var LConn: TFDConnection; LQuery: TFDQuery;
begin
  LConn := OpenConn(FSharedPath, False);
  try
    LQuery := NewQuery(LConn);
    try LQuery.SQL.Text := C_SQL_SHARED_SCHEMA; LQuery.ExecSQL; finally LQuery.Free; end;
    MigrateSharedSchema(LConn);
  finally LConn.Free; end;
  LConn := OpenConn(FConsumerPath, False);
  try
    LQuery := NewQuery(LConn);
    try LQuery.SQL.Text := C_SQL_CONSUMER_SCHEMA; LQuery.ExecSQL; finally LQuery.Free; end;
    MigrateConsumerSchema(LConn);
  finally LConn.Free; end;
end;

class function TGuiProfileStore.ValidatePackEntryName(const AName: string): Boolean;
var
  LNormalized: string;
  LDrivePos: Integer;
begin
  // Zip-Slip 硬防线：仅相对 POSIX 路径，禁绝对路径/盘符/反斜杠/'..' 段。
  Result := False;
  if AName = '' then Exit;
  if AName[1] = '/' then Exit;
  if ContainsText(AName, '\') then Exit;
  if ContainsText(AName, ':') then Exit;
  LDrivePos := Pos('..', AName);
  if LDrivePos > 0 then
    Exit; // 任意 '..' 出现即拒绝（模板名无此合法用途）
  LNormalized := AName;
  if LNormalized.StartsWith('./') then
    LNormalized := Copy(LNormalized, 3, Length(LNormalized));
  if (LNormalized = '') or (LNormalized[1] = '/') then Exit;
  Result := True;
end;

class function TGuiProfileStore.UnpackPack(const APackBytes: TBytes;
  out AFiles: TArray<TGuiPackFile>; out AMessage: string): Boolean;
var
  LZip: TZipFile;
  LStream: TMemoryStream;
  I: Integer;
  LTotal: Int64;
  LName: string;
begin
  Result := False;
  AFiles := nil;
  AMessage := '';
  if Length(APackBytes) = 0 then
  begin
    AMessage := 'empty pack';
    Exit;
  end;
  LStream := TMemoryStream.Create;
  LZip := TZipFile.Create;
  try
    LStream.WriteBuffer(APackBytes, Length(APackBytes));
    LStream.Position := 0;
    try
      LZip.Open(LStream, zmRead);
    except
      on E: Exception do
      begin
        AMessage := 'zip open failed: ' + E.Message;
        Exit;
      end;
    end;
    if LZip.FileCount > DA_PACK_MAX_FILES then
    begin
      AMessage := 'pack file count exceeds limit';
      Exit;
    end;
    LTotal := 0;
    SetLength(AFiles, LZip.FileCount);
    for I := 0 to LZip.FileCount - 1 do
    begin
      LName := LZip.FileNames[I];
      if not ValidatePackEntryName(LName) then
      begin
        AMessage := 'zip-slip rejected entry: ' + LName;
        Exit;
      end;
      if LZip.FileInfo[I].UncompressedSize64 > DA_PACK_MAX_FILE_BYTES then
      begin
        AMessage := 'pack entry too large: ' + LName;
        Exit;
      end;
      LTotal := LTotal + Int64(LZip.FileInfo[I].UncompressedSize64);
      if LTotal > DA_PACK_MAX_TOTAL_BYTES then
      begin
        AMessage := 'pack total size exceeds limit';
        Exit;
      end;
      AFiles[I].Name := LName;
      LZip.Read(I, AFiles[I].Data);
    end;
  finally
    LZip.Free;
    LStream.Free;
  end;
  Result := True;
end;

function TGuiProfileStore.InstallPack(const APackBytes: TBytes;
  out AMessage: string): TGuiGateVerdict;
var
  LFiles: TArray<TGuiPackFile>;
  LManifestJson, LProfileJson: string;
  LManifest, LProfile: TJSONObject;
  LTemplates: TDictionary<string, TBytes>;
  LFile: TGuiPackFile;
  LBundle: TGuiProfileBundle;
  LConn: TFDConnection;
  LQuery: TFDQuery;
  LBlobStream: TMemoryStream;
  LManifestStream, LPackStream: TMemoryStream;
  LJsonBytes: TBytes;
  LManifestFileBytes: TBytes;
  LInstalledAt: string;
begin
  Result := gvSignatureInvalid;
  AMessage := '';
  LBlobStream := nil;
  LManifestStream := nil;
  LPackStream := nil;
  LManifestFileBytes := nil;
  if not UnpackPack(APackBytes, LFiles, AMessage) then Exit;
  LManifestJson := '';
  LProfileJson := '';
  LTemplates := TDictionary<string, TBytes>.Create;
  try
    for LFile in LFiles do
      if LFile.Name = 'manifest.json' then
      begin
        LManifestFileBytes := LFile.Data;
        LManifestJson := TEncoding.UTF8.GetString(LFile.Data);
      end
      else if LFile.Name = 'profile.json' then
        LProfileJson := TEncoding.UTF8.GetString(LFile.Data)
      else
        LTemplates.Add(LFile.Name, LFile.Data);
    if (LManifestJson = '') or (LProfileJson = '') then
    begin
      AMessage := 'pack missing manifest.json/profile.json';
      Exit;
    end;
    LManifest := ParseJsonObject(LManifestJson);
    if LManifest = nil then
    begin
      AMessage := 'manifest parse failed';
      Exit;
    end;
    try
      LProfile := ParseJsonObject(LProfileJson);
      if LProfile = nil then
      begin
        AMessage := 'profile parse failed';
        Exit;
      end;
      try
        LBundle := BundleFromJsonObject(LProfile);
      finally
        LProfile.Free;
      end;
      Result := ValidateTrustAndStageCombination(
        LBundle.TrustTier, LBundle.PromotionStage,
        LBundle.CalibratorId, LBundle.ApproverId,
        LBundle.EffectivePublisherNs,
        {$IFDEF ALLOW_LOCAL_DEV_KEY}True{$ELSE}False{$ENDIF}, AMessage);
      if Result <> gvOk then
        Exit;
      // user_self 包在安装期即以隔离信任根验签并校验 OwnerSid（防任意脏包写入 shared.db）。
      if LBundle.TrustTier = gttUserSelf then
      begin
        var LIssuedAtInst: TDateTime;
        if not VerifyUserSelfManifest(LManifestJson, LManifest,
            LBundle.EffectivePublisherNs, LBundle.Generation,
            TTimeZone.Local.ToUniversalTime(Now), LIssuedAtInst, AMessage) then
          Exit(gvSignatureInvalid);
      end;
    finally
      LManifest.Free;
    end;
    { D1：templates_blob 存原始 .dbguipack ZIP 字节（LoadVerifiedProfile 以 TZipFile 解包），不再转 Base64 JSON。 }
    LInstalledAt := UtcToText(TTimeZone.Local.ToUniversalTime(Now));
    LConn := OpenConn(FSharedPath, False);
    try
      LQuery := NewQuery(LConn);
      try
        LQuery.SQL.Text :=
          'INSERT INTO gui_profiles_cache (publisher_ns, slot_key, profile_key, app_id,' +
          'app_version_min, app_version_max, os_major, version, generation,' +
          'locator_strategy, process_exe_name, window_class, dpi_scale_pct,' +
          'expected_w, expected_h, trust_tier, promotion_stage, calibrator_id,' +
          'approver_id, signing_key_id, profile_sha256, manifest_bytes, profile_bytes,' +
          'templates_blob, installed_at_utc) VALUES ' +
          '(:pns,:slot,:pk,:appid,:avmin,:avmax,:os,:ver,:gen,:loc,:exe,:wcls,:dpi,' +
          ':ew,:eh,:tier,:stage,:cal,:appr,:key,:psha,:manifest,:bytes,:templates,:installed)';
        LQuery.ParamByName('pns').AsString := LBundle.EffectivePublisherNs;
        LQuery.ParamByName('pk').AsString := LBundle.ProfileKey;
        LQuery.ParamByName('slot').AsString := LBundle.SlotKey;
        LQuery.ParamByName('gen').AsLargeInt := LBundle.Generation;
        LJsonBytes := TEncoding.UTF8.GetBytes(LProfileJson);
        LQuery.ParamByName('psha').AsString := LowerCase(THashUtils.HashToHex(LJsonBytes));
        LBlobStream := TMemoryStream.Create;
        LBlobStream.WriteBuffer(LJsonBytes, Length(LJsonBytes));
        LBlobStream.Position := 0;
        LQuery.ParamByName('bytes').AsStream := LBlobStream;
        LBlobStream := nil; // 所有权已转移给 FDParam, Query 释放时由 FireDAC 释放流
        LManifestStream := TMemoryStream.Create;
        LManifestStream.WriteBuffer(LManifestFileBytes, Length(LManifestFileBytes));
        LManifestStream.Position := 0;
        LQuery.ParamByName('manifest').AsStream := LManifestStream;
        LManifestStream := nil;
        LPackStream := TMemoryStream.Create;
        LPackStream.WriteBuffer(APackBytes, Length(APackBytes));
        LPackStream.Position := 0;
        LQuery.ParamByName('templates').AsStream := LPackStream;
        LPackStream := nil;
        LQuery.ParamByName('appid').AsString := LBundle.AppId;
        LQuery.ParamByName('avmin').AsString := LBundle.AppVersionMin;
        LQuery.ParamByName('avmax').AsString := LBundle.AppVersionMax;
        LQuery.ParamByName('os').AsInteger := LBundle.OsMajor;
        LQuery.ParamByName('ver').AsString := LBundle.Version;
        LQuery.ParamByName('loc').AsString := GuiLocatorKindToStr(LBundle.LocatorStrategy);
        LQuery.ParamByName('exe').AsString := LBundle.ProcessExeName;
        LQuery.ParamByName('wcls').AsString := LBundle.WindowClass;
        LQuery.ParamByName('dpi').AsInteger := LBundle.DpiScalePct;
        LQuery.ParamByName('ew').AsInteger := LBundle.ExpectedW;
        LQuery.ParamByName('eh').AsInteger := LBundle.ExpectedH;
        LQuery.ParamByName('tier').AsString := GuiTrustTierToStr(LBundle.TrustTier);
        LQuery.ParamByName('stage').AsString := GuiPromotionStageToStr(LBundle.PromotionStage);
        LQuery.ParamByName('cal').AsString := LBundle.CalibratorId;
        LQuery.ParamByName('appr').AsString := LBundle.ApproverId;
        LQuery.ParamByName('key').AsString := LBundle.SigningKeyId;
        LQuery.ParamByName('installed').AsString := LInstalledAt;
        try
          LQuery.ExecSQL;
        except
          on E: Exception do
          begin
            AMessage := 'generation already installed (immutable) ' +
              LBundle.ProfileKey + '#' + IntToStr(LBundle.Generation) +
              ': ' + E.Message;
            Exit(gvGenerationRollback);
          end;
        end;
      finally
        LQuery.Free;
        LBlobStream.Free; // 未成功转移所有权时为已建流的兜底释放(nil 安全)
        LManifestStream.Free;
        LPackStream.Free;
      end;
    finally
      LConn.Free;
    end;
  finally
    LTemplates.Free;
  end;
  Result := gvOk;
end;

function TGuiProfileStore.CleanupStaleArtifacts(ATtlDays: Integer): Integer;
var
  LConn: TFDConnection;
  LQuery: TFDQuery;
  LCutoff: string;
begin
  Result := 0;
  if ATtlDays < 0 then
    ATtlDays := 0;
  LCutoff := UtcToText(TTimeZone.Local.ToUniversalTime(Now) - ATtlDays);
  LConn := OpenConn(FSharedPath, False);
  try
    LQuery := NewQuery(LConn);
    try
      { 按 (publisher_ns, slot_key) 规范化结构身份清理旧代次，严禁仅按 profile_key 误删异槽位。 }
      LQuery.SQL.Text :=
        'DELETE FROM gui_profiles_cache WHERE generation < ' +
        '(SELECT MAX(c2.generation) FROM gui_profiles_cache c2 ' +
        'WHERE c2.publisher_ns = gui_profiles_cache.publisher_ns ' +
        'AND c2.slot_key = gui_profiles_cache.slot_key)';
      LQuery.ExecSQL;
      if LQuery.RowsAffected > 0 then
        Inc(Result, LQuery.RowsAffected);
      { 超 TTL 的行（ISO 文本可排序比较）。 }
      LQuery.SQL.Text :=
        'DELETE FROM gui_profiles_cache WHERE installed_at_utc < :cutoff';
      LQuery.ParamByName('cutoff').AsString := LCutoff;
      LQuery.ExecSQL;
      if LQuery.RowsAffected > 0 then
        Inc(Result, LQuery.RowsAffected);
    finally
      LQuery.Free;
    end;
  finally
    LConn.Free;
  end;
end;

procedure TGuiProfileStore.DeleteProfileGeneration(const AProfileKey: string;
  AGeneration: Int64);
var
  LConn: TFDConnection;
  LQuery: TFDQuery;
begin
  LConn := OpenConn(FSharedPath, False);
  try
    LQuery := NewQuery(LConn);
    try
      LQuery.SQL.Text := 'DELETE FROM gui_profiles_cache WHERE profile_key=:pk AND generation=:gen';
      LQuery.ParamByName('pk').AsString := AProfileKey;
      LQuery.ParamByName('gen').AsLargeInt := AGeneration;
      LQuery.ExecSQL;
    finally
      LQuery.Free;
    end;
  finally
    LConn.Free;
  end;
end;

function TGuiProfileStore.IsKeyRevokedInternal(const AKeyId: string): Boolean;
var
  LConn: TFDConnection;
  LQuery: TFDQuery;
begin
  LConn := OpenConn(FConsumerPath, True);
  if LConn = nil then Exit(False);
  try
    LQuery := NewQuery(LConn);
    try
      LQuery.SQL.Text := 'SELECT 1 FROM gui_consumer_revoked_keys WHERE signing_key_id=:k';
      LQuery.ParamByName('k').AsString := AKeyId;
      LQuery.Open;
      Result := not LQuery.Eof;
    finally
      LQuery.Free;
    end;
  finally
    LConn.Free;
  end;
end;

function TGuiProfileStore.GetWatermarkInternal(const APublisherNs, ASlotKey: string): Int64;
var LConn: TFDConnection; LQuery: TFDQuery;
begin
  Result := 0; LConn := OpenConn(FConsumerPath, True);
  if LConn = nil then Exit;
  try
    LQuery := NewQuery(LConn);
    try
      LQuery.SQL.Text := 'SELECT max_accepted_gen FROM gui_consumer_watermarks WHERE publisher_ns=:pns AND slot_key=:s';
      LQuery.ParamByName('pns').AsString := APublisherNs;
      LQuery.ParamByName('s').AsString := ASlotKey;
      LQuery.Open;
      if not LQuery.Eof then Result := LQuery.Fields[0].AsLargeInt;
    finally LQuery.Free; end;
  finally LConn.Free; end;
end;

function TGuiProfileStore.GetClockGuardInternal: TDateTime;
var
  LConn: TFDConnection;
  LQuery: TFDQuery;
begin
  Result := 0;
  LConn := OpenConn(FConsumerPath, True);
  if LConn = nil then Exit;
  try
    LQuery := NewQuery(LConn);
    try
      LQuery.SQL.Text := 'SELECT max_trusted_issued_utc FROM gui_consumer_clock_guard WHERE singleton_id=1';
      LQuery.Open;
      if not LQuery.Eof then
        Result := TextToUtc(LQuery.Fields[0].AsString, 0);
    finally
      LQuery.Free;
    end;
  finally
    LConn.Free;
  end;
end;

function TGuiProfileStore.VerifyUserSelfManifest(const AManifestJson: string;
  AManifest: TJSONObject; const APublisherNs: string; AGeneration: Int64;
  ANowUtc: TDateTime; out AIssuedAtUtc: TDateTime; out AErr: string): Boolean;
var
  LKeyId, LAlg, LSigB64, LCanon, LCurSid: string;
  LKey: TUserSelfTrustedKey;
  LSigningObj: TJSONObject;
  LPair: TJSONPair;
  LRsa: TRSAVerifier;
begin
  Result := False; AIssuedAtUtc := 0; AErr := '';
  if FUserSelfKeys.Count = 0 then begin AErr := 'no user_self trusted keys configured'; Exit; end;
  LKeyId := PeekStr(AManifest, 'signing_key_id');
  if not FUserSelfKeys.TryGetValue(LKeyId, LKey) then begin AErr := 'user_self signing_key_id not in user_self keyset (isolated from official root)'; Exit; end;
  LCurSid := CurrentUserSid;
  if (Trim(LKey.OwnerSid) = '') or (Trim(LCurSid) = '') or (not SameText(Trim(LKey.OwnerSid), Trim(LCurSid))) then
  begin AErr := 'user_self key owner SID missing or mismatch'; Exit; end;
  if (Trim(LKey.PublisherNs) = '') or SameText(Trim(LKey.PublisherNs), 'official') or
     (not SameText(Trim(LKey.PublisherNs), Trim(APublisherNs))) then
  begin AErr := 'user_self key publisher_ns missing, official, or mismatch'; Exit; end;
  LAlg := LowerCase(PeekStr(AManifest, 'algorithm')); LSigB64 := PeekStr(AManifest, 'signature');
  if LSigB64 = '' then begin AErr := 'user_self manifest missing signature'; Exit; end;
  if PeekStr(AManifest, 'issued_at') <> '' then
  begin
    AIssuedAtUtc := TextToUtc(PeekStr(AManifest, 'issued_at'), 0);
    if (AIssuedAtUtc > 0) and (AIssuedAtUtc > ANowUtc) then begin AErr := 'user_self manifest issued_at in future'; Exit; end;
  end;
  LSigningObj := TJSONObject.Create;
  try
    for LPair in AManifest do
      if not SameText(LPair.JsonString.Value, 'signature') then LSigningObj.AddPair(LPair.Clone as TJSONPair);
    LCanon := TJsonCanonicalizer.Canonicalize(LSigningObj);
  finally LSigningObj.Free; end;
  if (LAlg = 'rsa-sha256') or (LAlg = 'user-self-rsa-sha256') then
  begin
    LRsa := TRSAVerifier.Create;
    try
      if not LRsa.LoadPublicKeyPEM(LKey.PublicKeyData) then begin AErr := 'user_self rsa key load failed: ' + LRsa.LastError; Exit; end;
      if not LRsa.VerifySignature(LCanon, LSigB64) then begin AErr := 'user_self rsa signature invalid: ' + LRsa.LastError; Exit; end;
      Exit(True);
    finally LRsa.Free; end;
  end
  else if LAlg = 'user-self-ed25519' then
  begin
    // 域分离前缀确保与 DeepKit 授权 Ed25519 根绝不可跨用途重放。
    if not TEd25519Verifier.VerifyEncoded(TEncoding.UTF8.GetBytes(C_USER_SELF_ED25519_DOMAIN_PREFIX + LCanon), LSigB64, LKey.PublicKeyData) then
    begin AErr := 'user_self ed25519 signature invalid'; Exit; end;
    Exit(True);
  end;
  AErr := 'unsupported user_self signature algorithm: ' + LAlg;
end;

function TGuiProfileStore.LoadVerifiedProfileCore(const AProfileKey: string;
  const ABinding: TReleaseBinding; AUseBinding: Boolean; ANowUtc: TDateTime;
  out ABundle: TGuiProfileBundle; out AVerdict: TGuiGateVerdict;
  out AMessage: string; AReadOnlyConsumer: Boolean): TGuiGateVerdict;

  function Reject(const AV: TGuiGateVerdict; const AMsg: string): TGuiGateVerdict;
  begin
    FreeAndNil(ABundle.Templates);
    AVerdict := AV;
    AMessage := AMsg;
    Result := AV;
  end;

var
  LConn: TFDConnection;
  LQuery: TFDQuery;
  LProfileBytes: TBytes;
  LManifestBytes, LPackBytes: TBytes;
  LManifestJson: string;
  LSql: TStringList;
  LZip: TZipFile;
  LZipStream: TMemoryStream;
  LEntryName: string;
  LEntryData: TBytes;
  LControlsArr: TJSONArray;
  LRiskText: string;
  LManifest, LProfile, LFilesArr: TJSONObject;
  LFilesValue: TJSONValue;
  LFilesArray: TJSONArray;
  I: Integer;
  LMeta: TManifestMetadata;
  LVerifier: TManifestVerifier;
  LPair: TPair<string, string>;
  LGeneration: Int64;
  LSigningKeyId, LSlotKey, LBand, LPublisherNs, LProfileShaActual: string;
  LRawTier, LRawStage, LSqlProfileSha: string;
  LTier: TGuiTrustTier;
  LStage: TGuiPromotionStage;
  LHasProfileFile: Boolean;
  LTemplates: TDictionary<string, TBytes>;
  LExpectedHash, LActualHash, LPath, LBindErr: string;
  LClockGuard, LIssuedAtUtc: TDateTime;
  LManAbiMajor, LManAbiMinor: Int64;
  LBPair: TPair<string, TBytes>;
  LConn2: TFDConnection;
  LQuery2: TFDQuery;
  LSlotCount: Integer;
begin
  AVerdict := gvSignatureInvalid;
  AMessage := '';
  FillChar(ABundle, SizeOf(ABundle), 0);
  if AUseBinding and (not ABinding.IsValid) then
    Exit(Reject(gvBindingMismatch, 'invalid release binding'));
  LConn := OpenConn(FSharedPath, True);
  if LConn = nil then
    Exit(Reject(gvNoMatchingProfile, 'shared db missing'));
  LSql := TStringList.Create;
  LTemplates := TDictionary<string, TBytes>.Create;
  try
    LQuery := NewQuery(LConn);
    try
      if AUseBinding then
      begin
        LQuery.SQL.Text :=
          'SELECT publisher_ns, profile_key, slot_key, generation, profile_sha256, profile_bytes, manifest_bytes,' +
          'templates_blob, locator_strategy, trust_tier, signing_key_id, installed_at_utc,' +
          'app_id, app_version_min, app_version_max, os_major, version,' +
          'dpi_scale_pct, expected_w, expected_h, window_class, process_exe_name,' +
          'promotion_stage, calibrator_id, approver_id' +
          ' FROM gui_profiles_cache WHERE publisher_ns=:pns AND slot_key=:sk AND profile_key=:pk AND generation=:gen';
        LQuery.ParamByName('pns').AsString := ABinding.PublisherNs;
        LQuery.ParamByName('sk').AsString := ABinding.SlotKey;
        LQuery.ParamByName('pk').AsString := ABinding.ProfileKey;
        LQuery.ParamByName('gen').AsLargeInt := ABinding.ProfileGen;
        LQuery.Open;
        if LQuery.Eof then
          Exit(Reject(gvBindingMismatch, 'no profile row matches release binding'));
      end
      else
      begin
        LQuery.SQL.Text :=
          'SELECT COUNT(*) FROM (SELECT DISTINCT publisher_ns, slot_key FROM gui_profiles_cache WHERE profile_key=:pk)';
        LQuery.ParamByName('pk').AsString := AProfileKey;
        LQuery.Open;
        LSlotCount := LQuery.Fields[0].AsInteger;
        LQuery.Close;
        if LSlotCount > 1 then
          Exit(Reject(gvBindingMismatch, 'multiple slots match profile_key; explicit TReleaseBinding required'));
        LQuery.SQL.Text :=
          'SELECT publisher_ns, profile_key, slot_key, generation, profile_sha256, profile_bytes, manifest_bytes,' +
          'templates_blob, locator_strategy, trust_tier, signing_key_id, installed_at_utc,' +
          'app_id, app_version_min, app_version_max, os_major, version,' +
          'dpi_scale_pct, expected_w, expected_h, window_class, process_exe_name,' +
          'promotion_stage, calibrator_id, approver_id' +
          ' FROM gui_profiles_cache WHERE profile_key=:pk' +
          ' ORDER BY generation DESC LIMIT 1';
        LQuery.ParamByName('pk').AsString := AProfileKey;
        LQuery.Open;
        if LQuery.Eof then
          Exit(Reject(gvNoMatchingProfile, 'no profile row for key'));
      end;
      LSql.Add(LQuery.FieldByName('profile_key').AsString);       // [0]
      LSql.Add(LQuery.FieldByName('slot_key').AsString);          // [1]
      LSql.Add(IntToStr(LQuery.FieldByName('generation').AsLargeInt)); // [2]
      LSql.Add(LQuery.FieldByName('locator_strategy').AsString);  // [3]
      LSql.Add(LQuery.FieldByName('trust_tier').AsString);        // [4]
      LSql.Add(LQuery.FieldByName('signing_key_id').AsString);    // [5]
      LSql.Add(LQuery.FieldByName('app_id').AsString);             // [6]
      LSql.Add(LQuery.FieldByName('app_version_min').AsString);    // [7]
      LSql.Add(LQuery.FieldByName('app_version_max').AsString);    // [8]
      LSql.Add(IntToStr(LQuery.FieldByName('os_major').AsLargeInt)); // [9]
      LSql.Add(LQuery.FieldByName('version').AsString);            // [10]
      LSql.Add(IntToStr(LQuery.FieldByName('dpi_scale_pct').AsLargeInt)); // [11]
      LSql.Add(IntToStr(LQuery.FieldByName('expected_w').AsLargeInt));    // [12]
      LSql.Add(IntToStr(LQuery.FieldByName('expected_h').AsLargeInt));    // [13]
      LSql.Add(LQuery.FieldByName('window_class').AsString);       // [14]
      LSql.Add(LQuery.FieldByName('process_exe_name').AsString);   // [15]
      LSql.Add(LQuery.FieldByName('promotion_stage').AsString);    // [16]
      LSql.Add(LQuery.FieldByName('calibrator_id').AsString);      // [17]
      LSql.Add(LQuery.FieldByName('approver_id').AsString);        // [18]
      LSql.Add(LQuery.FieldByName('publisher_ns').AsString);       // [19]
      LSqlProfileSha := LowerCase(LQuery.FieldByName('profile_sha256').AsString);
      LProfileBytes := LQuery.FieldByName('profile_bytes').AsBytes;
      LManifestBytes := LQuery.FieldByName('manifest_bytes').AsBytes;
      LPackBytes := LQuery.FieldByName('templates_blob').AsBytes;
      LManifestJson := TEncoding.UTF8.GetString(LManifestBytes);
    finally
      LQuery.Free;
    end;
    LProfileShaActual := LowerCase(THashUtils.HashToHex(LProfileBytes));
    if (LSqlProfileSha <> '') and (LSqlProfileSha <> LProfileShaActual) then
      Exit(Reject(gvBindingMismatch, 'sql profile_sha256 mismatch'));
    LManifest := ParseJsonObject(LManifestJson);
    if LManifest = nil then
      Exit(Reject(gvSignatureInvalid, 'manifest parse failed'));
    try
      LProfile := ParseJsonObject(TEncoding.UTF8.GetString(LProfileBytes));
      if LProfile = nil then
        Exit(Reject(gvSignatureInvalid, 'profile parse failed'));
      try
        LGeneration := PeekInt64(LManifest, 'generation', PeekInt64(LProfile, 'generation', 0));
        LSigningKeyId := PeekStr(LManifest, 'signing_key_id');
        LRawTier := PeekStr(LProfile, 'trust_tier');
        LRawStage := PeekStr(LProfile, 'promotion_stage');
        // 穷举映射 fail-closed：未知/缺失枚举一律拒绝，绝不默认落 prod。
        if not TryStrToGuiTrustTier(LRawTier, LTier) then
          Exit(Reject(gvTrustTierRejected, 'unknown or missing trust_tier: ' + LRawTier));
        if not TryStrToGuiPromotionStage(LRawStage, LStage) then
          Exit(Reject(gvTrustTierRejected, 'unknown or missing promotion_stage: ' + LRawStage));
        LPublisherNs := Trim(PeekStr(LProfile, 'publisher_ns'));
        if (LPublisherNs = '') and (LTier in [gttProd, gttLocalDev]) then
          LPublisherNs := 'official';
        LBand := PeekStr(LProfile, 'app_ver_band');
        if LBand = '' then LBand := '*';
        LSlotKey := ComputeSlotKey(PeekStr(LProfile, 'profile_key'), LBand,
          Integer(PeekInt64(LProfile, 'dpi_scale_pct', 0)),
          Integer(PeekInt64(LProfile, 'expected_w', 0)),
          Integer(PeekInt64(LProfile, 'expected_h', 0)),
          LPublisherNs);
        LClockGuard := GetClockGuardInternal;
        if (LClockGuard > 0) and (ANowUtc < LClockGuard - (C_CLOCK_ROLLBACK_TOLERANCE_SEC / 86400)) then
          Exit(Reject(gvClockRollbackDetected, 'system clock moved backwards beyond tolerance'));
        AVerdict := ValidateTrustAndStageCombination(LTier, LStage,
          PeekStr(LProfile, 'calibrator_id'), PeekStr(LProfile, 'approver_id'),
          LPublisherNs, {$IFDEF ALLOW_LOCAL_DEV_KEY}True{$ELSE}False{$ENDIF}, AMessage);
        if AVerdict <> gvOk then
          Exit(Reject(AVerdict, AMessage));
        if LStage = gpsRevoked then
          Exit(Reject(gvProfileRevoked, 'profile promotion_stage=revoked'));
        if IsKeyRevokedInternal(LSigningKeyId) then
          Exit(Reject(gvKeyRevoked, 'signing key revoked: ' + LSigningKeyId));
        LConn2 := OpenConn(FConsumerPath, True);
        if LConn2 <> nil then
        try
          LQuery2 := NewQuery(LConn2);
          try
            LQuery2.SQL.Text := 'SELECT revoke_up_to_gen FROM gui_consumer_revoked_slots WHERE publisher_ns=:pns AND slot_key=:sk AND profile_key=:pk';
            LQuery2.ParamByName('pns').AsString := LPublisherNs;
            LQuery2.ParamByName('sk').AsString := LSlotKey;
            LQuery2.ParamByName('pk').AsString := PeekStr(LProfile, 'profile_key');
            LQuery2.Open;
            if (not LQuery2.Eof) and (LGeneration <= LQuery2.Fields[0].AsLargeInt) then
              Exit(Reject(gvProfileRevoked, 'profile slot generation revoked'));
            LQuery2.Close;
            LQuery2.SQL.Text := 'SELECT revoke_up_to_gen FROM gui_consumer_revoked_profiles WHERE profile_key=:pk';
            LQuery2.ParamByName('pk').AsString := PeekStr(LProfile, 'profile_key');
            LQuery2.Open;
            if (not LQuery2.Eof) and (LGeneration <= LQuery2.Fields[0].AsLargeInt) then
              Exit(Reject(gvProfileRevoked, 'profile generation revoked'));
          finally
            LQuery2.Free;
          end;
        finally
          LConn2.Free;
        end;
        if LGeneration < GetWatermarkInternal(LPublisherNs, LSlotKey) then
          Exit(Reject(gvGenerationRollback, 'generation below accepted watermark'));
        if PeekStr(LManifest, 'expires_at') <> '' then
          if ANowUtc > TextToUtc(PeekStr(LManifest, 'expires_at'), 0) then
            Exit(Reject(gvProfileExpired, 'manifest expired'));
        // 信任根物理隔离：user_self 仅认 FUserSelfKeys；prod/local_dev 仅认 FTrustedKeys。
        if LTier = gttUserSelf then
        begin
          if not VerifyUserSelfManifest(LManifestJson, LManifest, LPublisherNs,
              LGeneration, ANowUtc, LIssuedAtUtc, AMessage) then
            Exit(Reject(gvSignatureInvalid, AMessage));
          LMeta := Default(TManifestMetadata);
          LMeta.IssuedAt := LIssuedAtUtc;
        end
        else
        begin
          if FTrustedKeys.Count = 0 then
            Exit(Reject(gvSignatureInvalid, 'no trusted signing keys configured'));
          LVerifier := TManifestVerifier.Create;
          try
            for LPair in FTrustedKeys do
              LVerifier.AddTrustedKey(LPair.Key, LPair.Value);
            if not LVerifier.VerifyManifest(LManifestJson, LGeneration, ANowUtc, LMeta).IsApproved then
              Exit(Reject(gvSignatureInvalid, 'manifest verification failed: ' + LVerifier.LastError));
          finally
            LVerifier.Free;
          end;
        end;
        // 模板解包（D1：templates_blob 为原始 .dbguipack ZIP，逐条目校验名与上限后载入）
        if Length(LPackBytes) = 0 then
          Exit(Reject(gvSignatureInvalid, 'templates_blob empty'));
        LZipStream := TMemoryStream.Create;
        LZip := TZipFile.Create;
        try
          LZipStream.WriteBuffer(LPackBytes, Length(LPackBytes));
          LZipStream.Position := 0;
          try
            LZip.Open(LZipStream, zmRead);
          except
            on E: Exception do
              Exit(Reject(gvSignatureInvalid, 'templates_blob zip open failed: ' + E.Message));
          end;
          if LZip.FileCount > DA_PACK_MAX_FILES then
            Exit(Reject(gvSignatureInvalid, 'templates_blob file count exceeds limit'));
          for I := 0 to LZip.FileCount - 1 do
          begin
            LEntryName := LZip.FileNames[I];
            if not ValidatePackEntryName(LEntryName) then
              Exit(Reject(gvSignatureInvalid, 'templates_blob zip-slip entry: ' + LEntryName));
            if LZip.FileInfo[I].UncompressedSize64 > DA_PACK_MAX_FILE_BYTES then
              Exit(Reject(gvSignatureInvalid, 'templates_blob entry too large: ' + LEntryName));
            LZip.Read(I, LEntryData);
            LTemplates.Add(LEntryName, LEntryData);
          end;
        finally
          LZip.Free;
          LZipStream.Free;
        end;
        // 文件哈希全量校核（manifest files[] ↔ profile_bytes/templates）
        LFilesValue := LManifest.GetValue('files');
        if not (LFilesValue is TJSONArray) then
          Exit(Reject(gvSignatureInvalid, 'manifest files missing'));
        LFilesArray := TJSONArray(LFilesValue);
        { D11：files[] 必含 profile.json（图纸哈希锚点），缺失即签名无效。 }
        LHasProfileFile := False;
        for I := 0 to LFilesArray.Count - 1 do
        begin
          if not (LFilesArray.Items[I] is TJSONObject) then
            Exit(Reject(gvSignatureInvalid, 'manifest files entry invalid'));
          LFilesArr := TJSONObject(LFilesArray.Items[I]);
          LPath := PeekStr(LFilesArr, 'path');
          LExpectedHash := LowerCase(PeekStr(LFilesArr, 'sha256'));
          if LPath = 'profile.json' then
          begin
            LHasProfileFile := True;
            LActualHash := LowerCase(THashUtils.HashToHex(LProfileBytes));
          end
          else if LTemplates.ContainsKey(LPath) then
            LActualHash := LowerCase(THashUtils.HashToHex(LTemplates[LPath]))
          else
            Exit(Reject(gvSignatureInvalid, 'manifest file missing in pack: ' + LPath));
          if LActualHash <> LExpectedHash then
            Exit(Reject(gvSignatureInvalid, 'file hash mismatch: ' + LPath));
        end;
        if not LHasProfileFile then
          Exit(Reject(gvSignatureInvalid, 'manifest files missing profile.json'));
        // SQL 列 vs profile.json 逐字段比对（含 publisher_ns 与穷举信任档）
        ABundle := BundleFromJsonObject(LProfile);
        ABundle.ProfileSha256 := LProfileShaActual;
        if (ABundle.ProfileKey <> LSql[0])
          or (ABundle.EffectivePublisherNs <> LSql[19])
          or (ABundle.Generation <> StrToInt64Def(LSql[2], 0))
          or (ABundle.LocatorStrategy <> StrToGuiLocatorKind(LSql[3], glkVisualMap))
          or (ABundle.TrustTier = gttUnknown)
          or (ABundle.PromotionStage = gpsUnknown)
          or (GuiTrustTierToStr(ABundle.TrustTier) <> LSql[4])
          or (ABundle.SigningKeyId <> LSql[5])
          or (LSlotKey <> LSql[1])
          or (ABundle.AppId <> LSql[6])
          or (ABundle.AppVersionMin <> LSql[7])
          or (ABundle.AppVersionMax <> LSql[8])
          or (ABundle.OsMajor <> StrToIntDef(LSql[9], -1))
          or (ABundle.Version <> LSql[10])
          or (ABundle.DpiScalePct <> StrToIntDef(LSql[11], -1))
          or (ABundle.ExpectedW <> StrToIntDef(LSql[12], -1))
          or (ABundle.ExpectedH <> StrToIntDef(LSql[13], -1))
          or (ABundle.WindowClass <> LSql[14])
          or (ABundle.ProcessExeName <> LSql[15])
          or (GuiPromotionStageToStr(ABundle.PromotionStage) <> LSql[16])
          or (ABundle.CalibratorId <> LSql[17])
          or (ABundle.ApproverId <> LSql[18]) then
          Exit(Reject(gvSignatureInvalid, 'sql/profile field mismatch'));
        if AUseBinding and (not ABinding.MatchesBundle(ABundle, LBindErr)) then
          Exit(Reject(gvBindingMismatch, LBindErr));
        // D5：加载期风险级别白名单（未知字符串在解析层默认降级 read，必须在此拒绝）
        LFilesValue := LProfile.GetValue('controls');
        if LFilesValue is TJSONArray then
        begin
          LControlsArr := TJSONArray(LFilesValue);
          for I := 0 to LControlsArr.Count - 1 do
          begin
            if not (LControlsArr.Items[I] is TJSONObject) then
              Exit(Reject(gvSignatureInvalid, 'controls entry invalid'));
            LRiskText := PeekStr(TJSONObject(LControlsArr.Items[I]), 'risk_level');
            if (LRiskText <> 'read') and (LRiskText <> 'write')
              and (LRiskText <> 'commit') and (LRiskText <> 'destructive') then
              Exit(Reject(gvSignatureInvalid, 'unknown risk_level: ' + LRiskText));
          end;
        end;
        // ABI：manifest（已验签内容）与图纸须一致，运行时只认 major=1 且 minor 不超过已理解版本
        LFilesValue := LManifest.GetValue('abi');
        if LFilesValue is TJSONObject then
        begin
          LManAbiMajor := PeekInt64(TJSONObject(LFilesValue), 'major', ABundle.AbiMajor);
          LManAbiMinor := PeekInt64(TJSONObject(LFilesValue), 'minor', ABundle.AbiMinor);
        end
        else
        begin
          LManAbiMajor := PeekInt64(LManifest, 'abi_major', ABundle.AbiMajor);
          LManAbiMinor := PeekInt64(LManifest, 'abi_minor', ABundle.AbiMinor);
        end;
        if (LManAbiMajor <> ABundle.AbiMajor) or (LManAbiMinor <> ABundle.AbiMinor)
          or (ABundle.AbiMajor <> DA_RUNTIME_ABI_MAJOR)
          or (ABundle.AbiMinor > DA_RUNTIME_ABI_MINOR) then
          Exit(Reject(gvAbiIncompatible, 'abi mismatch or unsupported'));
        if (ABundle.AbiMinor >= 1) and (ABundle.GeometryOrigin = ggoUnknownLegacy) then
          Exit(Reject(gvAbiIncompatible, 'abi >= 1.1 requires geometry_origin'));
        for LBPair in LTemplates do
          ABundle.Templates.Add(LBPair.Key, LBPair.Value);
        // 成功装载后推进高水位与时钟守卫（守卫只取 issued_at，绝不取 now，防自锁）
        if not AReadOnlyConsumer then
        begin
        LConn2 := OpenConn(FConsumerPath, False);
        try
          LQuery2 := NewQuery(LConn2);
          try
            { 捆绑 SQLite (&lt;3.24) 不支持 UPSERT ON CONFLICT，改 UPDATE/INSERT 两步。 }
            LQuery2.SQL.Text :=
              'UPDATE gui_consumer_watermarks SET max_accepted_gen=MAX(max_accepted_gen,:g), updated_at_utc=:t WHERE publisher_ns=:pns AND slot_key=:s';
            LQuery2.ParamByName('pns').AsString := LPublisherNs;
            LQuery2.ParamByName('s').AsString := LSlotKey;
            LQuery2.ParamByName('g').AsLargeInt := LGeneration;
            LQuery2.ParamByName('t').AsString := UtcToText(LMeta.IssuedAt);
            LQuery2.ExecSQL;
            if LQuery2.RowsAffected = 0 then
            begin
              LQuery2.SQL.Text :=
                'INSERT INTO gui_consumer_watermarks(publisher_ns, slot_key, max_accepted_gen, updated_at_utc) VALUES(:pns,:s,:g,:t)';
              LQuery2.ExecSQL;
            end;
            LQuery2.SQL.Text :=
              'UPDATE gui_consumer_clock_guard SET max_trusted_issued_utc=MAX(max_trusted_issued_utc,:t), updated_at_utc=:t WHERE singleton_id=1';
            LQuery2.ParamByName('t').AsString := UtcToText(LMeta.IssuedAt);
            LQuery2.ExecSQL;
            if LQuery2.RowsAffected = 0 then
            begin
              LQuery2.SQL.Text :=
                'INSERT INTO gui_consumer_clock_guard(singleton_id, max_trusted_issued_utc, updated_at_utc) VALUES(1,:t,:t)';
              LQuery2.ExecSQL;
            end;
          finally
            LQuery2.Free;
          end;
        finally
          LConn2.Free;
        end;
        end;
        AVerdict := gvOk;
        Result := gvOk;
      finally
        LProfile.Free;
      end;
    finally
      LManifest.Free;
    end;
  finally
    LTemplates.Free;
    LSql.Free;
    LConn.Free;
  end;
end;

function TGuiProfileStore.LoadVerifiedProfile(const AProfileKey: string;
  ANowUtc: TDateTime; out ABundle: TGuiProfileBundle;
  out AVerdict: TGuiGateVerdict; out AMessage: string;
  AReadOnlyConsumer: Boolean): TGuiGateVerdict;
var
  LEmpty: TReleaseBinding;
begin
  LEmpty := Default(TReleaseBinding);
  Result := LoadVerifiedProfileCore(AProfileKey, LEmpty, False, ANowUtc,
    ABundle, AVerdict, AMessage, AReadOnlyConsumer);
end;

function TGuiProfileStore.LoadVerifiedProfileByBinding(const ABinding: TReleaseBinding;
  ANowUtc: TDateTime; out ABundle: TGuiProfileBundle;
  out AVerdict: TGuiGateVerdict; out AMessage: string;
  AReadOnlyConsumer: Boolean): TGuiGateVerdict;
begin
  Result := LoadVerifiedProfileCore(ABinding.ProfileKey, ABinding, True, ANowUtc,
    ABundle, AVerdict, AMessage, AReadOnlyConsumer);
end;

function TGuiProfileStore.VerifyProfileReadOnly(const AProfileKey: string;
  ANowUtc: TDateTime; out ABundle: TGuiProfileBundle;
  out AMessage: string): TGuiGateVerdict;
var
  LV: TGuiGateVerdict;
begin
  Result := LoadVerifiedProfile(AProfileKey, ANowUtc, ABundle, LV, AMessage, True);
end;

function TGuiProfileStore.VerifyProfileByBindingReadOnly(const ABinding: TReleaseBinding;
  ANowUtc: TDateTime; out ABundle: TGuiProfileBundle;
  out AMessage: string): TGuiGateVerdict;
var
  LV: TGuiGateVerdict;
begin
  Result := LoadVerifiedProfileByBinding(ABinding, ANowUtc, ABundle, LV, AMessage, True);
end;

procedure TGuiProfileStore.RevokeProfileSlot(const APublisherNs, ASlotKey,
  AProfileKey: string; AUpToGeneration: Int64; const AReason: string;
  ANowUtc: TDateTime);
var
  LConn: TFDConnection;
  LQuery: TFDQuery;
begin
  LConn := OpenConn(FConsumerPath, False);
  try
    LQuery := NewQuery(LConn);
    try
      LQuery.SQL.Text :=
        'INSERT OR REPLACE INTO gui_consumer_revoked_slots(publisher_ns, slot_key, profile_key, revoke_up_to_gen, reason, updated_at_utc) ' +
        'VALUES(:pns,:sk,:pk,:g,:r,:t)';
      LQuery.ParamByName('pns').AsString := APublisherNs;
      LQuery.ParamByName('sk').AsString := ASlotKey;
      LQuery.ParamByName('pk').AsString := AProfileKey;
      LQuery.ParamByName('g').AsLargeInt := AUpToGeneration;
      LQuery.ParamByName('r').AsString := AReason;
      LQuery.ParamByName('t').AsString := UtcToText(ANowUtc);
      LQuery.ExecSQL;
    finally
      LQuery.Free;
    end;
  finally
    LConn.Free;
  end;
end;

procedure TGuiProfileStore.RecordRevocationSnapshotSync(ASnapshotGen: Int64;
  const APayloadBytes: TBytes; ASyncedAtUtc: TDateTime);
var
  LConn: TFDConnection;
  LQuery: TFDQuery;
  LStream: TMemoryStream;
  LNowStr: string;
begin
  LNowStr := UtcToText(ASyncedAtUtc);
  LStream := nil;
  LConn := OpenConn(FSharedPath, False);
  try
    LQuery := NewQuery(LConn);
    try
      LQuery.SQL.Text :=
        'INSERT OR REPLACE INTO gui_revocation_snapshots(snapshot_gen, signed_payload_bytes, installed_at_utc, synced_at_utc) ' +
        'VALUES(:g,:p,:t,:t)';
      LQuery.ParamByName('g').AsLargeInt := ASnapshotGen;
      LStream := TMemoryStream.Create;
      if Length(APayloadBytes) > 0 then
        LStream.WriteBuffer(APayloadBytes[0], Length(APayloadBytes));
      LStream.Position := 0;
      LQuery.ParamByName('p').AsStream := LStream;
      LStream := nil;
      LQuery.ParamByName('t').AsString := LNowStr;
      LQuery.ExecSQL;
    finally
      LStream.Free;
      LQuery.Free;
    end;
  finally
    LConn.Free;
  end;
end;

function TGuiProfileStore.EvaluateActiveRevocationWindow(ATrustTier: TGuiTrustTier;
  ANowUtc: TDateTime; out AMode: TRevocationSnapshotMode;
  out AReason: string): TGuiGateVerdict;
var
  LConn: TFDConnection;
  LQuery: TFDQuery;
  LHasSnap: Boolean;
  LSyncedAt: TDateTime;
begin
  AMode := rsmActive;
  AReason := '';
  if ATrustTier = gttUserSelf then
    Exit(gvOk);
  LHasSnap := False;
  LSyncedAt := 0;
  LConn := OpenConn(FSharedPath, True);
  if LConn <> nil then
  try
    LQuery := NewQuery(LConn);
    try
      LQuery.SQL.Text := 'SELECT synced_at_utc, installed_at_utc FROM gui_revocation_snapshots ORDER BY snapshot_gen DESC LIMIT 1';
      LQuery.Open;
      if not LQuery.Eof then
      begin
        LHasSnap := True;
        LSyncedAt := TextToUtc(LQuery.Fields[0].AsString, 0);
        if LSyncedAt <= 0 then
          LSyncedAt := TextToUtc(LQuery.Fields[1].AsString, 0);
      end;
    finally
      LQuery.Free;
    end;
  finally
    LConn.Free;
  end;
  // 仅当显式启用撤销快照强制门禁或库中存在撤销快照时检查 30 天离线有效期。
  if (not FRevocationSnapshotEnforced) and (not LHasSnap) then
    Exit(gvOk);
  Result := EvaluateRevocationSnapshotStatus(ATrustTier, LSyncedAt, ANowUtc,
    LHasSnap, AMode, AReason);
end;

function TGuiProfileStore.LoadUserSelfPolicy(const ABindingScopeKey: string;
  out APolicy: TUserSelfPolicyRecord; out AErr: string): Boolean;
var
  LConn: TFDConnection;
  LQuery: TFDQuery;
  LPol: TUserSelfExecutionPolicy;
begin
  Result := False;
  AErr := '';
  APolicy := Default(TUserSelfPolicyRecord);
  APolicy.BindingScopeKey := ABindingScopeKey;
  APolicy.Policy := usepConfirmCommit;
  LConn := OpenConn(FConsumerPath, True);
  if LConn = nil then
    Exit(False);
  try
    LQuery := NewQuery(LConn);
    try
      LQuery.SQL.Text := 'SELECT 1 FROM sqlite_master WHERE type=''table'' AND name=''gui_self_policy''';
      LQuery.Open;
      if LQuery.Eof then
        Exit(False);
      LQuery.Close;
      LQuery.SQL.Text := 'SELECT * FROM gui_self_policy WHERE binding_scope_key=:k';
      LQuery.ParamByName('k').AsString := ABindingScopeKey;
      LQuery.Open;
      if LQuery.Eof then
        Exit(False);
      if not TryStrToUserSelfPolicy(LQuery.FieldByName('policy').AsString, LPol) then
      begin
        AErr := 'INVALID_POLICY_VALUE';
        Exit(False);
      end;
      APolicy.BindingScopeKey := LQuery.FieldByName('binding_scope_key').AsString;
      APolicy.Policy := LPol;
      APolicy.AllowAutonomousCommitSelfRisk := LQuery.FieldByName('allow_autonomous_commit_self_risk').AsInteger <> 0;
      APolicy.AllowAutonomousDestructiveSelfRisk := LQuery.FieldByName('allow_autonomous_destructive_self_risk').AsInteger <> 0;
      APolicy.LogonUserSid := LQuery.FieldByName('logon_user_sid').AsString;
      APolicy.ConsentTimestampUtc := TextToUtc(LQuery.FieldByName('consent_timestamp_utc').AsString, 0);
      APolicy.ConsentStatement := LQuery.FieldByName('consent_statement').AsString;
      APolicy.ImportedFromRemote := LQuery.FieldByName('imported_from_remote').AsInteger <> 0;
      APolicy.RowSha256 := LQuery.FieldByName('row_sha256').AsString;
      if LowerCase(APolicy.RowSha256) <> APolicy.ComputeRowSha256 then
      begin
        AErr := 'POLICY_INTEGRITY_MISMATCH';
        APolicy := Default(TUserSelfPolicyRecord);
        APolicy.BindingScopeKey := ABindingScopeKey;
        APolicy.Policy := usepConfirmCommit;
        Exit(False);
      end;
      Result := True;
    finally
      LQuery.Free;
    end;
  finally
    LConn.Free;
  end;
end;

function TGuiProfileStore.SaveUserSelfPolicy(var APolicy: TUserSelfPolicyRecord;
  const ACurrentSid: string; AFromInteractiveLocalDialog: Boolean;
  out AErr: string): Boolean;
var
  LConn: TFDConnection;
  LQuery: TFDQuery;
  LNowStr: string;
begin
  Result := False;
  if not ValidateUserSelfPolicyForSave(APolicy, ACurrentSid, AFromInteractiveLocalDialog, AErr) then
    Exit;
  LNowStr := UtcToText(TTimeZone.Local.ToUniversalTime(Now));
  LConn := OpenConn(FConsumerPath, False);
  try
    LQuery := NewQuery(LConn);
    try
      LQuery.SQL.Text :=
        'INSERT OR REPLACE INTO gui_self_policy(binding_scope_key, policy, ' +
        'allow_autonomous_commit_self_risk, allow_autonomous_destructive_self_risk, ' +
        'logon_user_sid, consent_timestamp_utc, consent_statement, imported_from_remote, ' +
        'row_sha256, updated_at_utc) VALUES(:k,:p,:ac,:ad,:sid,:ct,:cs,:imp,:sha,:upd)';
      LQuery.ParamByName('k').AsString := APolicy.BindingScopeKey;
      LQuery.ParamByName('p').AsString := UserSelfPolicyToStr(APolicy.Policy);
      LQuery.ParamByName('ac').AsInteger := Ord(APolicy.AllowAutonomousCommitSelfRisk);
      LQuery.ParamByName('ad').AsInteger := Ord(APolicy.AllowAutonomousDestructiveSelfRisk);
      LQuery.ParamByName('sid').AsString := APolicy.LogonUserSid;
      if APolicy.ConsentTimestampUtc > 0 then
        LQuery.ParamByName('ct').AsString := UtcToText(APolicy.ConsentTimestampUtc)
      else
        LQuery.ParamByName('ct').AsString := '';
      LQuery.ParamByName('cs').AsString := APolicy.ConsentStatement;
      LQuery.ParamByName('imp').AsInteger := Ord(APolicy.ImportedFromRemote);
      LQuery.ParamByName('sha').AsString := APolicy.RowSha256;
      LQuery.ParamByName('upd').AsString := LNowStr;
      LQuery.ExecSQL;
      Result := True;
    finally
      LQuery.Free;
    end;
  finally
    LConn.Free;
  end;
end;

function TGuiProfileStore.RevokeUserSelfAutonomousPolicy(
  const ABindingScopeKey, AReason: string; ANowUtc: TDateTime;
  out AErr: string): Boolean;
var
  LPol: TUserSelfPolicyRecord;
begin
  LPol := Default(TUserSelfPolicyRecord);
  LPol.BindingScopeKey := ABindingScopeKey;
  LPol.Policy := usepConfirmCommit;
  LPol.ConsentStatement := '';
  LPol.ImportedFromRemote := False;
  Result := SaveUserSelfPolicy(LPol, CurrentUserSid, False, AErr);
end;

procedure TGuiProfileStore.RevokeKey(const AKeyId, AReason: string; ANowUtc: TDateTime);
var
  LConn: TFDConnection;
  LQuery: TFDQuery;
begin
  LConn := OpenConn(FConsumerPath, False);
  try
    LQuery := NewQuery(LConn);
    try
      LQuery.SQL.Text := 'INSERT OR REPLACE INTO gui_consumer_revoked_keys(signing_key_id, reason, revoked_at_utc) VALUES(:k,:r,:t)';
      LQuery.ParamByName('k').AsString := AKeyId;
      LQuery.ParamByName('r').AsString := AReason;
      LQuery.ParamByName('t').AsString := UtcToText(ANowUtc);
      LQuery.ExecSQL;
    finally
      LQuery.Free;
    end;
  finally
    LConn.Free;
  end;
end;

procedure TGuiProfileStore.RevokeProfile(const AProfileKey: string;
  AUpToGeneration: Int64; const AReason: string; ANowUtc: TDateTime);
var
  LConn: TFDConnection;
  LQuery: TFDQuery;
begin
  LConn := OpenConn(FConsumerPath, False);
  try
    LQuery := NewQuery(LConn);
    try
      LQuery.SQL.Text := 'INSERT OR REPLACE INTO gui_consumer_revoked_profiles(profile_key, revoke_up_to_gen, reason, updated_at_utc) VALUES(:pk,:g,:r,:t)';
      LQuery.ParamByName('pk').AsString := AProfileKey;
      LQuery.ParamByName('g').AsLargeInt := AUpToGeneration;
      LQuery.ParamByName('r').AsString := AReason;
      LQuery.ParamByName('t').AsString := UtcToText(ANowUtc);
      LQuery.ExecSQL;
    finally
      LQuery.Free;
    end;
  finally
    LConn.Free;
  end;
end;

function TGuiProfileStore.TryBeginCommit(const AActionId, AProfileKey,
  AControlKey: string; AGeneration: Int64; const AEnvHash: string;
  ANowUtc: TDateTime): Boolean;
var
  LConn: TFDConnection;
  LQuery: TFDQuery;
  LState: string;
begin
  Result := False;
  FLiveLock.Acquire;
  try
    if FLiveLocks.ContainsKey(AActionId) then Exit;
    FLiveLocks.Add(AActionId, 'in_flight');
  finally
    FLiveLock.Release;
  end;
  try
    LConn := OpenConn(FConsumerPath, False);
    try
      LQuery := NewQuery(LConn);
      try
        { D11：BEGIN IMMEDIATE 串行化写者，SELECT-then-INSERT/UPDATE 在单事务内原子完成。 }
        LQuery.SQL.Text := 'BEGIN IMMEDIATE';
        LQuery.ExecSQL;
        LQuery.SQL.Text := 'SELECT commit_state FROM gui_commit_locks WHERE action_id=:a';
        LQuery.ParamByName('a').AsString := AActionId;
        LQuery.Open;
        if LQuery.Eof then
        begin
          LQuery.Close;
          LQuery.SQL.Text := 'INSERT INTO gui_commit_locks(action_id, profile_key, control_key, generation, commit_state, created_at_utc, updated_at_utc) VALUES(:a,:pk,:ck,:g,''in_flight'',:t,:t)';
          LQuery.ParamByName('a').AsString := AActionId;
          LQuery.ParamByName('pk').AsString := AProfileKey;
          LQuery.ParamByName('ck').AsString := AControlKey;
          LQuery.ParamByName('g').AsLargeInt := AGeneration;
          LQuery.ParamByName('t').AsString := UtcToText(ANowUtc);
          LQuery.ExecSQL;
          Result := True;
        end
        else
        begin
          LState := LQuery.Fields[0].AsString;
          if LState = 'aborted' then
          begin
            LQuery.Close;
            LQuery.SQL.Text := 'UPDATE gui_commit_locks SET commit_state=''in_flight'', created_at_utc=:t, updated_at_utc=:t WHERE action_id=:a';
              LQuery.ParamByName('t').AsString := UtcToText(ANowUtc);
            LQuery.ParamByName('a').AsString := AActionId;
            LQuery.ExecSQL;
            Result := True;
          end;
        end;
        if Result then
        begin
          LQuery.Close;
          LQuery.SQL.Text := 'COMMIT';
          LQuery.ExecSQL;
        end
        else
        begin
          LQuery.Close;
          LQuery.SQL.Text := 'ROLLBACK';
          LQuery.ExecSQL;
        end;
      finally
        LQuery.Free;
      end;
    finally
      LConn.Free;
    end;
  except
    Result := False;
  end;
  if not Result then
  begin
    FLiveLock.Acquire;
    try
      FLiveLocks.Remove(AActionId);
    finally
      FLiveLock.Release;
    end;
  end;
end;

function TGuiProfileStore.MarkCommitConfirmed(const AActionId: string;
  ANowUtc: TDateTime): Boolean;
var
  LConn: TFDConnection;
  LQuery: TFDQuery;
begin
  LConn := OpenConn(FConsumerPath, False);
  try
    LQuery := NewQuery(LConn);
    try
      LQuery.SQL.Text := 'UPDATE gui_commit_locks SET commit_state=''confirmed'', updated_at_utc=:t WHERE action_id=:a';
      LQuery.ParamByName('t').AsString := UtcToText(ANowUtc);
      LQuery.ParamByName('a').AsString := AActionId;
      LQuery.ExecSQL;
      Result := True;
    finally
      LQuery.Free;
    end;
  finally
    LConn.Free;
  end;
end;

function TGuiProfileStore.MarkCommitUncertain(const AActionId: string;
  ANowUtc: TDateTime): Boolean;
var
  LConn: TFDConnection;
  LQuery: TFDQuery;
begin
  LConn := OpenConn(FConsumerPath, False);
  try
    LQuery := NewQuery(LConn);
    try
      LQuery.SQL.Text := 'UPDATE gui_commit_locks SET commit_state=''uncertain'', updated_at_utc=:t WHERE action_id=:a';
      LQuery.ParamByName('t').AsString := UtcToText(ANowUtc);
      LQuery.ParamByName('a').AsString := AActionId;
      LQuery.ExecSQL;
      Result := True;
    finally
      LQuery.Free;
    end;
  finally
    LConn.Free;
  end;
end;

function TGuiProfileStore.MarkCommitAborted(const AActionId, AReason: string;
  ANowUtc: TDateTime): Boolean;
var
  LConn: TFDConnection;
  LQuery: TFDQuery;
begin
  LConn := OpenConn(FConsumerPath, False);
  try
    LQuery := NewQuery(LConn);
    try
      LQuery.SQL.Text := 'UPDATE gui_commit_locks SET commit_state=''aborted'', operator_note=:n, updated_at_utc=:t WHERE action_id=:a';
      LQuery.ParamByName('n').AsString := AReason;
      LQuery.ParamByName('t').AsString := UtcToText(ANowUtc);
      LQuery.ParamByName('a').AsString := AActionId;
      LQuery.ExecSQL;
      Result := True;
    finally
      LQuery.Free;
    end;
  finally
    LConn.Free;
  end;
  if Result then
  begin
    FLiveLock.Acquire;
    try
      FLiveLocks.Remove(AActionId);
    finally
      FLiveLock.Release;
    end;
  end;
end;

function TGuiProfileStore.ResolveUncertainCommit(const AActionId: string;
  AAborted: Boolean; const AOperatorId, ANote: string; ANowUtc: TDateTime): Boolean;
var
  LConn: TFDConnection;
  LQuery: TFDQuery;
  LState, LAuditProfile, LAuditControl, LAuditEnv: string;
  LAuditGen: Int64;
begin
  { §3.1 gui_commit_locks CHECK 仅 in_flight/confirmed/uncertain/aborted：
    人工核实已落手 -> confirmed（参数 AAborted=False 即已确认派发），未落手 -> aborted。 }
  if AAborted then LState := 'aborted' else LState := 'confirmed';
  LConn := OpenConn(FConsumerPath, False);
  try
    LQuery := NewQuery(LConn);
    try
      LQuery.SQL.Text := 'UPDATE gui_commit_locks SET commit_state=:s, updated_at_utc=:t, operator_note=:n WHERE action_id=:a';
      LQuery.ParamByName('s').AsString := LState;
      LQuery.ParamByName('t').AsString := UtcToText(ANowUtc);
      LQuery.ParamByName('n').AsString := AOperatorId + ': ' + ANote;
      LQuery.ParamByName('a').AsString := AActionId;
      LQuery.ExecSQL;
      Result := True;
      LQuery.SQL.Text := 'SELECT profile_key, control_key, generation FROM gui_commit_locks WHERE action_id=:a';
      LQuery.ParamByName('a').AsString := AActionId;
      LQuery.Open;
      if not LQuery.Eof then
      begin
        LAuditProfile := LQuery.FieldByName('profile_key').AsString;
        LAuditControl := LQuery.FieldByName('control_key').AsString;
        LAuditEnv := ''; LAuditGen := LQuery.FieldByName('generation').AsLargeInt;
        LQuery.Close;
        LQuery.SQL.Text := 'INSERT INTO gui_actor_audit_log(audit_id, action_id, profile_key, generation, control_key, risk_level, verdict, created_at_utc) VALUES(lower(hex(randomblob(16))),:a,:pk,:g,:ck,''commit'',:gr,:t)';
        LQuery.ParamByName('a').AsString := AActionId;
        LQuery.ParamByName('pk').AsString := LAuditProfile;
        LQuery.ParamByName('g').AsLargeInt := LAuditGen;
        LQuery.ParamByName('ck').AsString := LAuditControl;
        LQuery.ParamByName('gr').AsString := 'resolve_uncertain:' + LState;
        LQuery.ParamByName('t').AsString := UtcToText(ANowUtc);
        LQuery.ExecSQL;
      end;
    finally
      LQuery.Free;
    end;
  finally
    LConn.Free;
  end;
  if Result and AAborted then  { 已判定未落手: 解封活锁允许同 action_id 重发, DB 状态 aborted 仍留审 (WO-DA-001 §四#11) }
  begin
    FLiveLock.Acquire;
    try
      FLiveLocks.Remove(AActionId);
    finally
      FLiveLock.Release;
    end;
  end;
end;

function TGuiProfileStore.GetCommitState(const AActionId: string): string;
var
  LConn: TFDConnection;
  LQuery: TFDQuery;
begin
  Result := '';
  LConn := OpenConn(FConsumerPath, True);
  if LConn = nil then Exit;
  try
    LQuery := NewQuery(LConn);
    try
      LQuery.SQL.Text := 'SELECT commit_state FROM gui_commit_locks WHERE action_id=:a';
      LQuery.ParamByName('a').AsString := AActionId;
      LQuery.Open;
      if not LQuery.Eof then
        Result := LQuery.Fields[0].AsString;
    finally
      LQuery.Free;
    end;
  finally
    LConn.Free;
  end;
end;

procedure TGuiProfileStore.RecordAudit(const AActionId, AProfileKey,
  AControlKey, AGateResult, AEnvHash: string; ANowUtc: TDateTime;
  const APublisherNs: string; const ASlotKey: string;
  AGeneration: Int64; const AProfileSha256: string;
  ABindingGen: Int64; const ARiskLevel: string);
var LConn: TFDConnection; LQuery: TFDQuery; LRisk: string;
begin
  LRisk := LowerCase(Trim(ARiskLevel));
  if not MatchStr(LRisk, ['read', 'write', 'commit', 'destructive']) then LRisk := 'read';
  LConn := OpenConn(FConsumerPath, False);
  try
    LQuery := NewQuery(LConn);
    try
      LQuery.SQL.Text :=
        'INSERT INTO gui_actor_audit_log(audit_id, action_id, publisher_ns, slot_key, profile_key, ' +
        'generation, profile_sha256, binding_gen, control_key, risk_level, verdict, created_at_utc) ' +
        'VALUES(lower(hex(randomblob(16))),:a,:pns,:sk,:pk,:g,:sha,:bg,:ck,:rl,:gr,:t)';
      LQuery.ParamByName('a').AsString := AActionId; LQuery.ParamByName('pns').AsString := APublisherNs;
      LQuery.ParamByName('sk').AsString := ASlotKey; LQuery.ParamByName('pk').AsString := AProfileKey;
      LQuery.ParamByName('g').AsLargeInt := AGeneration; LQuery.ParamByName('sha').AsString := AProfileSha256;
      LQuery.ParamByName('bg').AsLargeInt := ABindingGen; LQuery.ParamByName('ck').AsString := AControlKey;
      LQuery.ParamByName('rl').AsString := LRisk; LQuery.ParamByName('gr').AsString := AGateResult;
      LQuery.ParamByName('t').AsString := UtcToText(ANowUtc);
      LQuery.ExecSQL;
    finally LQuery.Free; end;
  finally LConn.Free; end;
end;

procedure TGuiProfileStore.RecordGateFailure(const AProfileKey, AControlKey: string;
  AGeneration: Int64; ACircuitable: Boolean; ATripThreshold: Integer;
  ANowUtc: TDateTime; const ASlotKey: string);
var
  LConn: TFDConnection;
  LQuery: TFDQuery;
  LCount: Integer;
begin
  LConn := OpenConn(FConsumerPath, False);
  try
    LQuery := NewQuery(LConn);
    try
      LQuery.SQL.Text := 'INSERT INTO gate_failures(profile_key, slot_key, control_key, generation, circuitable, failed_at) VALUES(:pk,:sk,:ck,:g,:c,:t)';
      LQuery.ParamByName('pk').AsString := AProfileKey;
      LQuery.ParamByName('sk').AsString := ASlotKey;
      LQuery.ParamByName('ck').AsString := AControlKey;
      LQuery.ParamByName('g').AsLargeInt := AGeneration;
      LQuery.ParamByName('c').AsInteger := Ord(ACircuitable);
      LQuery.ParamByName('t').AsString := UtcToText(ANowUtc);
      LQuery.ExecSQL;
      if not ACircuitable or (ATripThreshold <= 0) then Exit;
      LQuery.SQL.Text := 'SELECT COUNT(*) FROM gate_failures WHERE profile_key=:pk AND slot_key=:sk AND control_key=:ck AND generation=:g AND circuitable=1';
      LQuery.ParamByName('pk').AsString := AProfileKey;
      LQuery.ParamByName('sk').AsString := ASlotKey;
      LQuery.ParamByName('ck').AsString := AControlKey;
      LQuery.ParamByName('g').AsLargeInt := AGeneration;
      LQuery.Open;
      LCount := LQuery.Fields[0].AsInteger;
      if LCount >= ATripThreshold then
      begin
        LQuery.Close;
        LQuery.SQL.Text := 'UPDATE gui_actor_circuits SET tripped_at_utc=:t, consecutive_failures=:n, is_open=1 WHERE profile_key=:pk AND slot_key=:sk AND generation=:g';
        LQuery.ParamByName('pk').AsString := AProfileKey;
        LQuery.ParamByName('sk').AsString := ASlotKey;
        LQuery.ParamByName('g').AsLargeInt := AGeneration;
        LQuery.ParamByName('t').AsString := UtcToText(ANowUtc);
        LQuery.ParamByName('n').AsInteger := LCount;
        LQuery.ExecSQL;
        if LQuery.RowsAffected = 0 then
        begin
          LQuery.SQL.Text := 'INSERT INTO gui_actor_circuits(profile_key, slot_key, generation, tripped_at_utc, consecutive_failures, is_open, trip_reason) VALUES(:pk,:sk,:g,:t,:n,1,''gate_failures'')';
          LQuery.ExecSQL;
        end;
      end;
    finally
      LQuery.Free;
    end;
  finally
    LConn.Free;
  end;
end;

procedure TGuiProfileStore.ClearConsecutiveFailures(const AProfileKey,
  AControlKey: string; AGeneration: Int64; const ASlotKey: string);
var
  LConn: TFDConnection;
  LQuery: TFDQuery;
begin
  LConn := OpenConn(FConsumerPath, False);
  try
    LQuery := NewQuery(LConn);
    try
      LQuery.SQL.Text := 'DELETE FROM gate_failures WHERE profile_key=:pk AND slot_key=:sk AND control_key=:ck AND generation=:g AND circuitable=1';
      LQuery.ParamByName('pk').AsString := AProfileKey;
      LQuery.ParamByName('sk').AsString := ASlotKey;
      LQuery.ParamByName('ck').AsString := AControlKey;
      LQuery.ParamByName('g').AsLargeInt := AGeneration;
      LQuery.ExecSQL;
    finally
      LQuery.Free;
    end;
  finally
    LConn.Free;
  end;
end;

function TGuiProfileStore.IsCircuitOpen(const AProfileKey: string;
  AGeneration: Int64; const AControlKey: string; ANowUtc: TDateTime;
  const ASlotKey: string): Boolean;
var
  LConn: TFDConnection;
  LQuery: TFDQuery;
  LOpened: TDateTime;
begin
  Result := False;
  LConn := OpenConn(FConsumerPath, True);
  if LConn = nil then Exit;
  try
    LQuery := NewQuery(LConn);
    try
      if ASlotKey = '' then
        LQuery.SQL.Text := 'SELECT tripped_at_utc FROM gui_actor_circuits WHERE profile_key=:pk AND generation=:g AND is_open=1 LIMIT 1'
      else
      begin
        LQuery.SQL.Text := 'SELECT tripped_at_utc FROM gui_actor_circuits WHERE profile_key=:pk AND slot_key=:sk AND generation=:g AND is_open=1';
        LQuery.ParamByName('sk').AsString := ASlotKey;
      end;
      LQuery.ParamByName('pk').AsString := AProfileKey;
      LQuery.ParamByName('g').AsLargeInt := AGeneration;
      LQuery.Open;
      if LQuery.Eof then Exit;
      LOpened := TextToUtc(LQuery.Fields[0].AsString, 0);
    finally
      LQuery.Free;
    end;
  finally
    LConn.Free;
  end;
  if LOpened <= 0 then Exit;
  Result := True;
end;

procedure TGuiProfileStore.ResetCircuit(const AProfileKey: string;
  AGeneration: Int64; const AControlKey: string; const ASlotKey: string);
var
  LConn: TFDConnection;
  LQuery: TFDQuery;
begin
  LConn := OpenConn(FConsumerPath, False);
  try
    LQuery := NewQuery(LConn);
    try
      if ASlotKey = '' then
        LQuery.SQL.Text := 'DELETE FROM gui_actor_circuits WHERE profile_key=:pk AND generation=:g'
      else
      begin
        LQuery.SQL.Text := 'DELETE FROM gui_actor_circuits WHERE profile_key=:pk AND slot_key=:sk AND generation=:g';
        LQuery.ParamByName('sk').AsString := ASlotKey;
      end;
      LQuery.ParamByName('pk').AsString := AProfileKey;
      LQuery.ParamByName('g').AsLargeInt := AGeneration;
      LQuery.ExecSQL;
      if ASlotKey = '' then
        LQuery.SQL.Text := 'DELETE FROM gate_failures WHERE profile_key=:pk AND generation=:g AND control_key=:ck'
      else
      begin
        LQuery.SQL.Text := 'DELETE FROM gate_failures WHERE profile_key=:pk AND slot_key=:sk AND generation=:g AND control_key=:ck';
        LQuery.ParamByName('sk').AsString := ASlotKey;
      end;
      LQuery.ParamByName('pk').AsString := AProfileKey;
      LQuery.ParamByName('g').AsLargeInt := AGeneration;
      LQuery.ParamByName('ck').AsString := AControlKey;
      LQuery.ExecSQL;
      LQuery.SQL.Text := 'INSERT INTO gui_actor_audit_log(audit_id, action_id, slot_key, profile_key, generation, control_key, risk_level, verdict, created_at_utc) VALUES(lower(hex(randomblob(16))),'''',:sk,:pk,:g,:ck,''read'',''circuit_reset'',:t)';
      LQuery.ParamByName('sk').AsString := ASlotKey;
      LQuery.ParamByName('pk').AsString := AProfileKey;
      LQuery.ParamByName('g').AsLargeInt := AGeneration;
      LQuery.ParamByName('ck').AsString := AControlKey;
      LQuery.ParamByName('t').AsString := UtcToText(TTimeZone.Local.ToUniversalTime(Now));
      LQuery.ExecSQL;
    finally
      LQuery.Free;
    end;
  finally
    LConn.Free;
  end;
end;

end.
