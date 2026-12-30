unit DeepBase.Desktop.Actor.ProfileStore;
{ ============================================================================
  DeepBase.Desktop.Actor.ProfileStore - DA M1 持久层（规格 §3.2/§3.3）：
  shared.db（宿主只写、Actor 只读 query_only）+ consumer.db（Actor 独占读写：
  高水位 / 时钟守卫 / 吊销 / commit_lock / circuit_breaker / audit）。
  装载顺序：SQL 列 vs profile.json 逐字段比对 → ManifestVerifier 验签 →
  文件哈希 → 吊销/水位/时钟守卫。经 Persistence.SQLiteLocal.FireDAC 隔离驱动。
  ============================================================================ }

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections, System.SyncObjs,
  System.JSON, System.Zip, System.IOUtils,
  DeepBase.Persistence.SQLiteLocal.FireDAC,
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
    function OpenSession(const APath: string; AReadOnly: Boolean): IDbLocalSqliteSession;
    function CurrentUserSid: string;
    function IsKeyRevokedInternal(const AKeyId: string): Boolean;
    function GetWatermarkInternal(const APublisherNs, ASlotKey: string): Int64;
    function GetClockGuardInternal: TDateTime;
    procedure MigrateSharedSchema(const ASession: IDbLocalSqliteSession);
    procedure MigrateConsumerSchema(const ASession: IDbLocalSqliteSession);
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

function TGuiProfileStore.OpenSession(const APath: string; AReadOnly: Boolean): IDbLocalSqliteSession;
var
  LJournal: string;
begin
  LJournal := '';
  if (not AReadOnly) and SameText(APath, FConsumerPath) then
    LJournal := 'WAL';
  Result := OpenLocalSqliteSession(APath, AReadOnly, LJournal, 1500, AReadOnly, False, '');
end;

procedure TGuiProfileStore.MigrateSharedSchema(const ASession: IDbLocalSqliteSession);
begin
  if not ASession.TableHasColumn('gui_profiles_cache', 'publisher_ns') then
  begin
    ASession.BeginImmediate;
    try
      ASession.ExecSQL('CREATE TABLE gui_profiles_cache_v31 ' + C_SQL_PROFILES_V31_BODY);
      ASession.ExecSQL(
        'INSERT INTO gui_profiles_cache_v31(publisher_ns,slot_key,profile_key,app_id,app_version_min,app_version_max,' +
        'os_major,version,generation,locator_strategy,process_exe_name,window_class,dpi_scale_pct,expected_w,expected_h,' +
        'trust_tier,promotion_stage,calibrator_id,approver_id,signing_key_id,profile_sha256,manifest_bytes,profile_bytes,' +
        'templates_blob,installed_at_utc) SELECT ''official'',slot_key,profile_key,app_id,app_version_min,app_version_max,' +
        'os_major,version,generation,locator_strategy,process_exe_name,window_class,dpi_scale_pct,expected_w,expected_h,' +
        'trust_tier,promotion_stage,calibrator_id,approver_id,signing_key_id,'''',manifest_bytes,profile_bytes,' +
        'templates_blob,installed_at_utc FROM gui_profiles_cache');
      ASession.ExecSQL('DROP TABLE gui_profiles_cache');
      ASession.ExecSQL('ALTER TABLE gui_profiles_cache_v31 RENAME TO gui_profiles_cache');
      ASession.Commit;
    except
      if ASession.InTransaction then try ASession.Rollback; except end;
      raise;
    end;
  end;
  ASession.ExecSQL('CREATE INDEX IF NOT EXISTS idx_gui_profiles_lookup ON gui_profiles_cache (publisher_ns, slot_key, generation DESC)');
  ASession.ExecSQL('CREATE INDEX IF NOT EXISTS idx_gui_profiles_pk ON gui_profiles_cache (profile_key, generation DESC)');
  if not ASession.TableHasColumn('gui_revocation_snapshots', 'synced_at_utc') then
    ASession.ExecSQL('ALTER TABLE gui_revocation_snapshots ADD COLUMN synced_at_utc TEXT NOT NULL DEFAULT ''''');
end;

procedure TGuiProfileStore.MigrateConsumerSchema(const ASession: IDbLocalSqliteSession);
begin
  if not ASession.TableHasColumn('gui_actor_audit_log', 'publisher_ns') then
    ASession.ExecSQL('ALTER TABLE gui_actor_audit_log ADD COLUMN publisher_ns TEXT NOT NULL DEFAULT ''''');
  if not ASession.TableHasColumn('gui_actor_audit_log', 'slot_key') then
    ASession.ExecSQL('ALTER TABLE gui_actor_audit_log ADD COLUMN slot_key TEXT NOT NULL DEFAULT ''''');
  if not ASession.TableHasColumn('gui_actor_audit_log', 'profile_sha256') then
    ASession.ExecSQL('ALTER TABLE gui_actor_audit_log ADD COLUMN profile_sha256 TEXT NOT NULL DEFAULT ''''');
  if not ASession.TableHasColumn('gui_actor_audit_log', 'binding_gen') then
    ASession.ExecSQL('ALTER TABLE gui_actor_audit_log ADD COLUMN binding_gen INTEGER NOT NULL DEFAULT 0');
  if not ASession.TableHasColumn('gate_failures', 'slot_key') then
    ASession.ExecSQL('ALTER TABLE gate_failures ADD COLUMN slot_key TEXT NOT NULL DEFAULT ''''');
  if not ASession.TableHasColumn('gui_consumer_watermarks', 'publisher_ns') then
  begin
    ASession.BeginImmediate;
    try
      ASession.ExecSQL('CREATE TABLE gui_consumer_watermarks_v31 (publisher_ns TEXT NOT NULL DEFAULT ''official'', slot_key TEXT NOT NULL, max_accepted_gen INTEGER NOT NULL CHECK (max_accepted_gen > 0), updated_at_utc TEXT NOT NULL, PRIMARY KEY (publisher_ns, slot_key))');
      ASession.ExecSQL('INSERT INTO gui_consumer_watermarks_v31(publisher_ns,slot_key,max_accepted_gen,updated_at_utc) SELECT ''official'',slot_key,max_accepted_gen,updated_at_utc FROM gui_consumer_watermarks');
      ASession.ExecSQL('DROP TABLE gui_consumer_watermarks');
      ASession.ExecSQL('ALTER TABLE gui_consumer_watermarks_v31 RENAME TO gui_consumer_watermarks');
      ASession.Commit;
    except
      if ASession.InTransaction then try ASession.Rollback; except end;
      raise;
    end;
  end;
  if not ASession.TableHasColumn('gui_actor_circuits', 'slot_key') then
  begin
    ASession.BeginImmediate;
    try
      ASession.ExecSQL('CREATE TABLE gui_actor_circuits_v31 (profile_key TEXT NOT NULL, slot_key TEXT NOT NULL DEFAULT '''', generation INTEGER NOT NULL, consecutive_failures INTEGER NOT NULL DEFAULT 0, is_open INTEGER NOT NULL DEFAULT 0 CHECK (is_open IN (0, 1)), trip_reason TEXT NOT NULL DEFAULT '''', tripped_at_utc TEXT, reset_by TEXT NOT NULL DEFAULT '''', reset_at_utc TEXT, PRIMARY KEY(profile_key, slot_key, generation))');
      ASession.ExecSQL('INSERT INTO gui_actor_circuits_v31(profile_key,slot_key,generation,consecutive_failures,is_open,trip_reason,tripped_at_utc,reset_by,reset_at_utc) SELECT profile_key,'''',generation,consecutive_failures,is_open,trip_reason,tripped_at_utc,reset_by,reset_at_utc FROM gui_actor_circuits');
      ASession.ExecSQL('DROP TABLE gui_actor_circuits');
      ASession.ExecSQL('ALTER TABLE gui_actor_circuits_v31 RENAME TO gui_actor_circuits');
      ASession.Commit;
    except
      if ASession.InTransaction then try ASession.Rollback; except end;
      raise;
    end;
  end;
end;

procedure TGuiProfileStore.EnsureSchemas;
var
  LSession: IDbLocalSqliteSession;
begin
  LSession := OpenSession(FSharedPath, False);
  LSession.ExecSQL(C_SQL_SHARED_SCHEMA);
  MigrateSharedSchema(LSession);
  LSession := OpenSession(FConsumerPath, False);
  LSession.ExecSQL(C_SQL_CONSUMER_SCHEMA);
  MigrateConsumerSchema(LSession);
end;

class function TGuiProfileStore.ValidatePackEntryName(const AName: string): Boolean;
var
  LNormalized: string;
begin
  // Zip-Slip 硬防线：仅相对 POSIX 路径，禁绝对路径/盘符/反斜杠/'..' 段。
  Result := False;
  if AName = '' then Exit;
  if AName[1] = '/' then Exit;
  if ContainsText(AName, '\') then Exit;
  if ContainsText(AName, ':') then Exit;
  if Pos('..', AName) > 0 then Exit;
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
  if Length(APackBytes) = 0 then begin AMessage := 'empty pack'; Exit; end;
  LStream := TMemoryStream.Create;
  LZip := TZipFile.Create;
  try
    LStream.WriteBuffer(APackBytes, Length(APackBytes));
    LStream.Position := 0;
    try
      LZip.Open(LStream, zmRead);
    except
      on E: Exception do begin AMessage := 'zip open failed: ' + E.Message; Exit; end;
    end;
    if LZip.FileCount > DA_PACK_MAX_FILES then
    begin AMessage := 'pack file count exceeds limit'; Exit; end;
    LTotal := 0;
    SetLength(AFiles, LZip.FileCount);
    for I := 0 to LZip.FileCount - 1 do
    begin
      LName := LZip.FileNames[I];
      if not ValidatePackEntryName(LName) then
      begin AMessage := 'zip-slip rejected entry: ' + LName; Exit; end;
      if LZip.FileInfo[I].UncompressedSize64 > DA_PACK_MAX_FILE_BYTES then
      begin AMessage := 'pack entry too large: ' + LName; Exit; end;
      LTotal := LTotal + Int64(LZip.FileInfo[I].UncompressedSize64);
      if LTotal > DA_PACK_MAX_TOTAL_BYTES then
      begin AMessage := 'pack total size exceeds limit'; Exit; end;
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
  LManifestJson, LProfileJson, LInstalledAt: string;
  LManifest, LProfile: TJSONObject;
  LTemplates: TDictionary<string, TBytes>;
  LFile: TGuiPackFile;
  LBundle: TGuiProfileBundle;
  LSession: IDbLocalSqliteSession;
  LJsonBytes, LManifestFileBytes: TBytes;
  LIssuedAtInst: TDateTime;
begin
  Result := gvSignatureInvalid;
  AMessage := '';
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
    begin AMessage := 'pack missing manifest.json/profile.json'; Exit; end;
    LManifest := ParseJsonObject(LManifestJson);
    if LManifest = nil then begin AMessage := 'manifest parse failed'; Exit; end;
    try
      LProfile := ParseJsonObject(LProfileJson);
      if LProfile = nil then begin AMessage := 'profile parse failed'; Exit; end;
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
      if Result <> gvOk then Exit;
      // user_self 包在安装期即以隔离信任根验签并校验 OwnerSid（防任意脏包写入 shared.db）。
      if LBundle.TrustTier = gttUserSelf then
        if not VerifyUserSelfManifest(LManifestJson, LManifest,
            LBundle.EffectivePublisherNs, LBundle.Generation,
            TTimeZone.Local.ToUniversalTime(Now), LIssuedAtInst, AMessage) then
          Exit(gvSignatureInvalid);
    finally
      LManifest.Free;
    end;
    { D1：templates_blob 存原始 .dbguipack ZIP 字节（LoadVerifiedProfile 以 TZipFile 解包），不再转 Base64 JSON。 }
    LInstalledAt := UtcToText(TTimeZone.Local.ToUniversalTime(Now));
    LJsonBytes := TEncoding.UTF8.GetBytes(LProfileJson);
    LSession := OpenSession(FSharedPath, False);
    try
      LSession.ExecSQL(
        'INSERT INTO gui_profiles_cache (publisher_ns, slot_key, profile_key, app_id,' +
        'app_version_min, app_version_max, os_major, version, generation,' +
        'locator_strategy, process_exe_name, window_class, dpi_scale_pct,' +
        'expected_w, expected_h, trust_tier, promotion_stage, calibrator_id,' +
        'approver_id, signing_key_id, profile_sha256, manifest_bytes, profile_bytes,' +
        'templates_blob, installed_at_utc) VALUES ' +
        '(:pns,:slot,:pk,:appid,:avmin,:avmax,:os,:ver,:gen,:loc,:exe,:wcls,:dpi,' +
        ':ew,:eh,:tier,:stage,:cal,:appr,:key,:psha,:manifest,:bytes,:templates,:installed)', [
        TDbSqliteParam.Str('pns', LBundle.EffectivePublisherNs),
        TDbSqliteParam.Str('slot', LBundle.SlotKey),
        TDbSqliteParam.Str('pk', LBundle.ProfileKey),
        TDbSqliteParam.Str('appid', LBundle.AppId),
        TDbSqliteParam.Str('avmin', LBundle.AppVersionMin),
        TDbSqliteParam.Str('avmax', LBundle.AppVersionMax),
        TDbSqliteParam.Int('os', LBundle.OsMajor),
        TDbSqliteParam.Str('ver', LBundle.Version),
        TDbSqliteParam.I64('gen', LBundle.Generation),
        TDbSqliteParam.Str('loc', GuiLocatorKindToStr(LBundle.LocatorStrategy)),
        TDbSqliteParam.Str('exe', LBundle.ProcessExeName),
        TDbSqliteParam.Str('wcls', LBundle.WindowClass),
        TDbSqliteParam.Int('dpi', LBundle.DpiScalePct),
        TDbSqliteParam.Int('ew', LBundle.ExpectedW),
        TDbSqliteParam.Int('eh', LBundle.ExpectedH),
        TDbSqliteParam.Str('tier', GuiTrustTierToStr(LBundle.TrustTier)),
        TDbSqliteParam.Str('stage', GuiPromotionStageToStr(LBundle.PromotionStage)),
        TDbSqliteParam.Str('cal', LBundle.CalibratorId),
        TDbSqliteParam.Str('appr', LBundle.ApproverId),
        TDbSqliteParam.Str('key', LBundle.SigningKeyId),
        TDbSqliteParam.Str('psha', LowerCase(THashUtils.HashToHex(LJsonBytes))),
        TDbSqliteParam.Bytes('manifest', LManifestFileBytes),
        TDbSqliteParam.Bytes('bytes', LJsonBytes),
        TDbSqliteParam.Bytes('templates', APackBytes),
        TDbSqliteParam.Str('installed', LInstalledAt)]);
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
    LTemplates.Free;
  end;
  Result := gvOk;
end;

function TGuiProfileStore.CleanupStaleArtifacts(ATtlDays: Integer): Integer;
var
  LSession: IDbLocalSqliteSession;
  LCutoff: string;
  LAffected: Int64;
begin
  Result := 0;
  if ATtlDays < 0 then ATtlDays := 0;
  LCutoff := UtcToText(TTimeZone.Local.ToUniversalTime(Now) - ATtlDays);
  LSession := OpenSession(FSharedPath, False);
  { 按 (publisher_ns, slot_key) 规范化结构身份清理旧代次，严禁仅按 profile_key 误删异槽位。 }
  LAffected := LSession.ExecSQLAffected(
    'DELETE FROM gui_profiles_cache WHERE generation < ' +
    '(SELECT MAX(c2.generation) FROM gui_profiles_cache c2 ' +
    'WHERE c2.publisher_ns = gui_profiles_cache.publisher_ns ' +
    'AND c2.slot_key = gui_profiles_cache.slot_key)');
  if LAffected > 0 then Inc(Result, LAffected);
  { 超 TTL 的行（ISO 文本可排序比较）。 }
  LAffected := LSession.ExecSQLAffected(
    'DELETE FROM gui_profiles_cache WHERE installed_at_utc < :cutoff',
    [TDbSqliteParam.Str('cutoff', LCutoff)]);
  if LAffected > 0 then Inc(Result, LAffected);
end;

procedure TGuiProfileStore.DeleteProfileGeneration(const AProfileKey: string;
  AGeneration: Int64);
begin
  OpenSession(FSharedPath, False).ExecSQL(
    'DELETE FROM gui_profiles_cache WHERE profile_key=:pk AND generation=:gen',
    [TDbSqliteParam.Str('pk', AProfileKey), TDbSqliteParam.I64('gen', AGeneration)]);
end;

function TGuiProfileStore.IsKeyRevokedInternal(const AKeyId: string): Boolean;
var
  LSession: IDbLocalSqliteSession;
begin
  LSession := OpenSession(FConsumerPath, True);
  if LSession = nil then Exit(False);
  Result := not LSession.Query(
    'SELECT 1 FROM gui_consumer_revoked_keys WHERE signing_key_id=:k',
    [TDbSqliteParam.Str('k', AKeyId)]).Eof;
end;

function TGuiProfileStore.GetWatermarkInternal(const APublisherNs, ASlotKey: string): Int64;
var
  LSession: IDbLocalSqliteSession;
  LCur: IDbLocalSqliteCursor;
begin
  Result := 0;
  LSession := OpenSession(FConsumerPath, True);
  if LSession = nil then Exit;
  LCur := LSession.Query(
    'SELECT max_accepted_gen FROM gui_consumer_watermarks WHERE publisher_ns=:pns AND slot_key=:s',
    [TDbSqliteParam.Str('pns', APublisherNs), TDbSqliteParam.Str('s', ASlotKey)]);
  if not LCur.Eof then Result := LCur.AsInt64(0);
end;

function TGuiProfileStore.GetClockGuardInternal: TDateTime;
var
  LSession: IDbLocalSqliteSession;
  LCur: IDbLocalSqliteCursor;
begin
  Result := 0;
  LSession := OpenSession(FConsumerPath, True);
  if LSession = nil then Exit;
  LCur := LSession.Query('SELECT max_trusted_issued_utc FROM gui_consumer_clock_guard WHERE singleton_id=1');
  if not LCur.Eof then Result := TextToUtc(LCur.AsString(0), 0);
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

const
  C_SELECT_PROFILE_COLS =
    'SELECT publisher_ns, profile_key, slot_key, generation, profile_sha256, profile_bytes, manifest_bytes,' +
    'templates_blob, locator_strategy, trust_tier, signing_key_id, installed_at_utc,' +
    'app_id, app_version_min, app_version_max, os_major, version,' +
    'dpi_scale_pct, expected_w, expected_h, window_class, process_exe_name,' +
    'promotion_stage, calibrator_id, approver_id FROM gui_profiles_cache ';
var
  LSession, LSession2: IDbLocalSqliteSession;
  LCur, LCur2: IDbLocalSqliteCursor;
  LProfileBytes, LManifestBytes, LPackBytes, LEntryData: TBytes;
  LManifestJson, LEntryName, LRiskText: string;
  LSql: TStringList;
  LZip: TZipFile;
  LZipStream: TMemoryStream;
  LControlsArr, LFilesArray: TJSONArray;
  LManifest, LProfile, LFilesArr: TJSONObject;
  LFilesValue: TJSONValue;
  I: Integer;
  LMeta: TManifestMetadata;
  LVerifier: TManifestVerifier;
  LPair: TPair<string, string>;
  LGeneration, LManAbiMajor, LManAbiMinor: Int64;
  LSigningKeyId, LSlotKey, LBand, LPublisherNs, LProfileShaActual: string;
  LRawTier, LRawStage, LSqlProfileSha, LIssuedStr: string;
  LTier: TGuiTrustTier;
  LStage: TGuiPromotionStage;
  LHasProfileFile: Boolean;
  LTemplates: TDictionary<string, TBytes>;
  LExpectedHash, LActualHash, LPath, LBindErr: string;
  LClockGuard, LIssuedAtUtc: TDateTime;
  LBPair: TPair<string, TBytes>;
begin
  AVerdict := gvSignatureInvalid;
  AMessage := '';
  FillChar(ABundle, SizeOf(ABundle), 0);
  if AUseBinding and (not ABinding.IsValid) then
    Exit(Reject(gvBindingMismatch, 'invalid release binding'));
  LSession := OpenSession(FSharedPath, True);
  if LSession = nil then
    Exit(Reject(gvNoMatchingProfile, 'shared db missing'));
  LSql := TStringList.Create;
  LTemplates := TDictionary<string, TBytes>.Create;
  try
    if AUseBinding then
    begin
      LCur := LSession.Query(
        C_SELECT_PROFILE_COLS + 'WHERE publisher_ns=:pns AND slot_key=:sk AND profile_key=:pk AND generation=:gen', [
        TDbSqliteParam.Str('pns', ABinding.PublisherNs), TDbSqliteParam.Str('sk', ABinding.SlotKey),
        TDbSqliteParam.Str('pk', ABinding.ProfileKey), TDbSqliteParam.I64('gen', ABinding.ProfileGen)]);
      if LCur.Eof then
        Exit(Reject(gvBindingMismatch, 'no profile row matches release binding'));
    end
    else
    begin
      LCur := LSession.Query(
        'SELECT COUNT(*) FROM (SELECT DISTINCT publisher_ns, slot_key FROM gui_profiles_cache WHERE profile_key=:pk)',
        [TDbSqliteParam.Str('pk', AProfileKey)]);
      if LCur.AsInteger(0) > 1 then
        Exit(Reject(gvBindingMismatch, 'multiple slots match profile_key; explicit TReleaseBinding required'));
      LCur := LSession.Query(
        C_SELECT_PROFILE_COLS + 'WHERE profile_key=:pk ORDER BY generation DESC LIMIT 1',
        [TDbSqliteParam.Str('pk', AProfileKey)]);
      if LCur.Eof then
        Exit(Reject(gvNoMatchingProfile, 'no profile row for key'));
    end;
    LSql.Add(LCur.AsString('profile_key'));            // [0]
    LSql.Add(LCur.AsString('slot_key'));               // [1]
    LSql.Add(IntToStr(LCur.AsInt64('generation')));    // [2]
    LSql.Add(LCur.AsString('locator_strategy'));       // [3]
    LSql.Add(LCur.AsString('trust_tier'));             // [4]
    LSql.Add(LCur.AsString('signing_key_id'));         // [5]
    LSql.Add(LCur.AsString('app_id'));                 // [6]
    LSql.Add(LCur.AsString('app_version_min'));        // [7]
    LSql.Add(LCur.AsString('app_version_max'));        // [8]
    LSql.Add(IntToStr(LCur.AsInt64('os_major')));      // [9]
    LSql.Add(LCur.AsString('version'));                // [10]
    LSql.Add(IntToStr(LCur.AsInt64('dpi_scale_pct'))); // [11]
    LSql.Add(IntToStr(LCur.AsInt64('expected_w')));    // [12]
    LSql.Add(IntToStr(LCur.AsInt64('expected_h')));    // [13]
    LSql.Add(LCur.AsString('window_class'));           // [14]
    LSql.Add(LCur.AsString('process_exe_name'));       // [15]
    LSql.Add(LCur.AsString('promotion_stage'));        // [16]
    LSql.Add(LCur.AsString('calibrator_id'));          // [17]
    LSql.Add(LCur.AsString('approver_id'));            // [18]
    LSql.Add(LCur.AsString('publisher_ns'));           // [19]
    LSqlProfileSha := LowerCase(LCur.AsString('profile_sha256'));
    LProfileBytes := LCur.AsBytes('profile_bytes');
    LManifestBytes := LCur.AsBytes('manifest_bytes');
    LPackBytes := LCur.AsBytes('templates_blob');
    LCur := nil;
    LManifestJson := TEncoding.UTF8.GetString(LManifestBytes);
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
        LSession2 := OpenSession(FConsumerPath, True);
        if LSession2 <> nil then
        begin
          LCur2 := LSession2.Query(
            'SELECT revoke_up_to_gen FROM gui_consumer_revoked_slots WHERE publisher_ns=:pns AND slot_key=:sk AND profile_key=:pk', [
            TDbSqliteParam.Str('pns', LPublisherNs), TDbSqliteParam.Str('sk', LSlotKey),
            TDbSqliteParam.Str('pk', PeekStr(LProfile, 'profile_key'))]);
          if (not LCur2.Eof) and (LGeneration <= LCur2.AsInt64(0)) then
            Exit(Reject(gvProfileRevoked, 'profile slot generation revoked'));
          LCur2 := LSession2.Query(
            'SELECT revoke_up_to_gen FROM gui_consumer_revoked_profiles WHERE profile_key=:pk',
            [TDbSqliteParam.Str('pk', PeekStr(LProfile, 'profile_key'))]);
          if (not LCur2.Eof) and (LGeneration <= LCur2.AsInt64(0)) then
            Exit(Reject(gvProfileRevoked, 'profile generation revoked'));
          LCur2 := nil;
          LSession2 := nil;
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
          LIssuedStr := UtcToText(LMeta.IssuedAt);
          LSession2 := OpenSession(FConsumerPath, False);
          { 捆绑 SQLite (<3.24) 不支持 UPSERT ON CONFLICT，改 UPDATE/INSERT 两步。 }
          if LSession2.ExecSQLAffected(
            'UPDATE gui_consumer_watermarks SET max_accepted_gen=MAX(max_accepted_gen,:g), updated_at_utc=:t WHERE publisher_ns=:pns AND slot_key=:s', [
            TDbSqliteParam.Str('pns', LPublisherNs), TDbSqliteParam.Str('s', LSlotKey),
            TDbSqliteParam.I64('g', LGeneration), TDbSqliteParam.Str('t', LIssuedStr)]) = 0 then
            LSession2.ExecSQL(
              'INSERT INTO gui_consumer_watermarks(publisher_ns, slot_key, max_accepted_gen, updated_at_utc) VALUES(:pns,:s,:g,:t)', [
              TDbSqliteParam.Str('pns', LPublisherNs), TDbSqliteParam.Str('s', LSlotKey),
              TDbSqliteParam.I64('g', LGeneration), TDbSqliteParam.Str('t', LIssuedStr)]);
          if LSession2.ExecSQLAffected(
            'UPDATE gui_consumer_clock_guard SET max_trusted_issued_utc=MAX(max_trusted_issued_utc,:t), updated_at_utc=:t WHERE singleton_id=1',
            [TDbSqliteParam.Str('t', LIssuedStr)]) = 0 then
            LSession2.ExecSQL(
              'INSERT INTO gui_consumer_clock_guard(singleton_id, max_trusted_issued_utc, updated_at_utc) VALUES(1,:t,:t)',
              [TDbSqliteParam.Str('t', LIssuedStr)]);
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
begin
  OpenSession(FConsumerPath, False).ExecSQL(
    'INSERT OR REPLACE INTO gui_consumer_revoked_slots(publisher_ns, slot_key, profile_key, revoke_up_to_gen, reason, updated_at_utc) ' +
    'VALUES(:pns,:sk,:pk,:g,:r,:t)', [
    TDbSqliteParam.Str('pns', APublisherNs), TDbSqliteParam.Str('sk', ASlotKey),
    TDbSqliteParam.Str('pk', AProfileKey), TDbSqliteParam.I64('g', AUpToGeneration),
    TDbSqliteParam.Str('r', AReason), TDbSqliteParam.Str('t', UtcToText(ANowUtc))]);
end;

procedure TGuiProfileStore.RecordRevocationSnapshotSync(ASnapshotGen: Int64;
  const APayloadBytes: TBytes; ASyncedAtUtc: TDateTime);
begin
  OpenSession(FSharedPath, False).ExecSQL(
    'INSERT OR REPLACE INTO gui_revocation_snapshots(snapshot_gen, signed_payload_bytes, installed_at_utc, synced_at_utc) ' +
    'VALUES(:g,:p,:t,:t)', [
    TDbSqliteParam.I64('g', ASnapshotGen),
    TDbSqliteParam.Bytes('p', APayloadBytes),
    TDbSqliteParam.Str('t', UtcToText(ASyncedAtUtc))]);
end;

function TGuiProfileStore.EvaluateActiveRevocationWindow(ATrustTier: TGuiTrustTier;
  ANowUtc: TDateTime; out AMode: TRevocationSnapshotMode;
  out AReason: string): TGuiGateVerdict;
var
  LSession: IDbLocalSqliteSession;
  LCur: IDbLocalSqliteCursor;
  LHasSnap: Boolean;
  LSyncedAt: TDateTime;
begin
  AMode := rsmActive;
  AReason := '';
  if ATrustTier = gttUserSelf then Exit(gvOk);
  LHasSnap := False;
  LSyncedAt := 0;
  LSession := OpenSession(FSharedPath, True);
  if LSession <> nil then
  begin
    LCur := LSession.Query('SELECT synced_at_utc, installed_at_utc FROM gui_revocation_snapshots ORDER BY snapshot_gen DESC LIMIT 1');
    if not LCur.Eof then
    begin
      LHasSnap := True;
      LSyncedAt := TextToUtc(LCur.AsString(0), 0);
      if LSyncedAt <= 0 then
        LSyncedAt := TextToUtc(LCur.AsString(1), 0);
    end;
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
  LSession: IDbLocalSqliteSession;
  LCur: IDbLocalSqliteCursor;
  LPol: TUserSelfExecutionPolicy;
begin
  Result := False;
  AErr := '';
  APolicy := Default(TUserSelfPolicyRecord);
  APolicy.BindingScopeKey := ABindingScopeKey;
  APolicy.Policy := usepConfirmCommit;
  LSession := OpenSession(FConsumerPath, True);
  if (LSession = nil) or (not LSession.TableExists('gui_self_policy')) then
    Exit(False);
  LCur := LSession.Query('SELECT * FROM gui_self_policy WHERE binding_scope_key=:k',
    [TDbSqliteParam.Str('k', ABindingScopeKey)]);
  if LCur.Eof then Exit(False);
  if not TryStrToUserSelfPolicy(LCur.AsString('policy'), LPol) then
  begin AErr := 'INVALID_POLICY_VALUE'; Exit(False); end;
  APolicy.BindingScopeKey := LCur.AsString('binding_scope_key');
  APolicy.Policy := LPol;
  APolicy.AllowAutonomousCommitSelfRisk := LCur.AsBoolean('allow_autonomous_commit_self_risk');
  APolicy.AllowAutonomousDestructiveSelfRisk := LCur.AsBoolean('allow_autonomous_destructive_self_risk');
  APolicy.LogonUserSid := LCur.AsString('logon_user_sid');
  APolicy.ConsentTimestampUtc := TextToUtc(LCur.AsString('consent_timestamp_utc'), 0);
  APolicy.ConsentStatement := LCur.AsString('consent_statement');
  APolicy.ImportedFromRemote := LCur.AsBoolean('imported_from_remote');
  APolicy.RowSha256 := LCur.AsString('row_sha256');
  if LowerCase(APolicy.RowSha256) <> APolicy.ComputeRowSha256 then
  begin
    AErr := 'POLICY_INTEGRITY_MISMATCH';
    APolicy := Default(TUserSelfPolicyRecord);
    APolicy.BindingScopeKey := ABindingScopeKey;
    APolicy.Policy := usepConfirmCommit;
    Exit(False);
  end;
  Result := True;
end;

function TGuiProfileStore.SaveUserSelfPolicy(var APolicy: TUserSelfPolicyRecord;
  const ACurrentSid: string; AFromInteractiveLocalDialog: Boolean;
  out AErr: string): Boolean;
var
  LConsentStr: string;
begin
  Result := False;
  if not ValidateUserSelfPolicyForSave(APolicy, ACurrentSid, AFromInteractiveLocalDialog, AErr) then
    Exit;
  if APolicy.ConsentTimestampUtc > 0 then
    LConsentStr := UtcToText(APolicy.ConsentTimestampUtc)
  else
    LConsentStr := '';
  OpenSession(FConsumerPath, False).ExecSQL(
    'INSERT OR REPLACE INTO gui_self_policy(binding_scope_key, policy, ' +
    'allow_autonomous_commit_self_risk, allow_autonomous_destructive_self_risk, ' +
    'logon_user_sid, consent_timestamp_utc, consent_statement, imported_from_remote, ' +
    'row_sha256, updated_at_utc) VALUES(:k,:p,:ac,:ad,:sid,:ct,:cs,:imp,:sha,:upd)', [
    TDbSqliteParam.Str('k', APolicy.BindingScopeKey),
    TDbSqliteParam.Str('p', UserSelfPolicyToStr(APolicy.Policy)),
    TDbSqliteParam.Bool('ac', APolicy.AllowAutonomousCommitSelfRisk),
    TDbSqliteParam.Bool('ad', APolicy.AllowAutonomousDestructiveSelfRisk),
    TDbSqliteParam.Str('sid', APolicy.LogonUserSid),
    TDbSqliteParam.Str('ct', LConsentStr),
    TDbSqliteParam.Str('cs', APolicy.ConsentStatement),
    TDbSqliteParam.Bool('imp', APolicy.ImportedFromRemote),
    TDbSqliteParam.Str('sha', APolicy.RowSha256),
    TDbSqliteParam.Str('upd', UtcToText(TTimeZone.Local.ToUniversalTime(Now)))]);
  Result := True;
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
begin
  OpenSession(FConsumerPath, False).ExecSQL(
    'INSERT OR REPLACE INTO gui_consumer_revoked_keys(signing_key_id, reason, revoked_at_utc) VALUES(:k,:r,:t)',
    [TDbSqliteParam.Str('k', AKeyId), TDbSqliteParam.Str('r', AReason), TDbSqliteParam.Str('t', UtcToText(ANowUtc))]);
end;

procedure TGuiProfileStore.RevokeProfile(const AProfileKey: string;
  AUpToGeneration: Int64; const AReason: string; ANowUtc: TDateTime);
begin
  OpenSession(FConsumerPath, False).ExecSQL(
    'INSERT OR REPLACE INTO gui_consumer_revoked_profiles(profile_key, revoke_up_to_gen, reason, updated_at_utc) VALUES(:pk,:g,:r,:t)',
    [TDbSqliteParam.Str('pk', AProfileKey), TDbSqliteParam.I64('g', AUpToGeneration),
     TDbSqliteParam.Str('r', AReason), TDbSqliteParam.Str('t', UtcToText(ANowUtc))]);
end;

function TGuiProfileStore.TryBeginCommit(const AActionId, AProfileKey,
  AControlKey: string; AGeneration: Int64; const AEnvHash: string;
  ANowUtc: TDateTime): Boolean;
var
  LSession: IDbLocalSqliteSession;
  LCur: IDbLocalSqliteCursor;
  LNowStr: string;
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
    LNowStr := UtcToText(ANowUtc);
    LSession := OpenSession(FConsumerPath, False);
    { D11：BEGIN IMMEDIATE 串行化写者，SELECT-then-INSERT/UPDATE 在单事务内原子完成。 }
    LSession.BeginImmediate;
    try
      LCur := LSession.Query('SELECT commit_state FROM gui_commit_locks WHERE action_id=:a',
        [TDbSqliteParam.Str('a', AActionId)]);
      if LCur.Eof then
      begin
        LCur := nil;
        LSession.ExecSQL(
          'INSERT INTO gui_commit_locks(action_id, profile_key, control_key, generation, commit_state, created_at_utc, updated_at_utc) VALUES(:a,:pk,:ck,:g,''in_flight'',:t,:t)',
          [TDbSqliteParam.Str('a', AActionId), TDbSqliteParam.Str('pk', AProfileKey),
           TDbSqliteParam.Str('ck', AControlKey), TDbSqliteParam.I64('g', AGeneration),
           TDbSqliteParam.Str('t', LNowStr)]);
        Result := True;
      end
      else if LCur.AsString(0) = 'aborted' then
      begin
        LCur := nil;
        LSession.ExecSQL(
          'UPDATE gui_commit_locks SET commit_state=''in_flight'', created_at_utc=:t, updated_at_utc=:t WHERE action_id=:a',
          [TDbSqliteParam.Str('t', LNowStr), TDbSqliteParam.Str('a', AActionId)]);
        Result := True;
      end;
      LCur := nil;
      if Result then LSession.Commit else LSession.Rollback;
    finally
      LCur := nil;
      if LSession.InTransaction then try LSession.Rollback; except end;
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
begin
  OpenSession(FConsumerPath, False).ExecSQL(
    'UPDATE gui_commit_locks SET commit_state=''confirmed'', updated_at_utc=:t WHERE action_id=:a',
    [TDbSqliteParam.Str('t', UtcToText(ANowUtc)), TDbSqliteParam.Str('a', AActionId)]);
  Result := True;
end;

function TGuiProfileStore.MarkCommitUncertain(const AActionId: string;
  ANowUtc: TDateTime): Boolean;
begin
  OpenSession(FConsumerPath, False).ExecSQL(
    'UPDATE gui_commit_locks SET commit_state=''uncertain'', updated_at_utc=:t WHERE action_id=:a',
    [TDbSqliteParam.Str('t', UtcToText(ANowUtc)), TDbSqliteParam.Str('a', AActionId)]);
  Result := True;
end;

function TGuiProfileStore.MarkCommitAborted(const AActionId, AReason: string;
  ANowUtc: TDateTime): Boolean;
begin
  OpenSession(FConsumerPath, False).ExecSQL(
    'UPDATE gui_commit_locks SET commit_state=''aborted'', operator_note=:n, updated_at_utc=:t WHERE action_id=:a',
    [TDbSqliteParam.Str('n', AReason), TDbSqliteParam.Str('t', UtcToText(ANowUtc)),
     TDbSqliteParam.Str('a', AActionId)]);
  Result := True;
  FLiveLock.Acquire;
  try
    FLiveLocks.Remove(AActionId);
  finally
    FLiveLock.Release;
  end;
end;

function TGuiProfileStore.ResolveUncertainCommit(const AActionId: string;
  AAborted: Boolean; const AOperatorId, ANote: string; ANowUtc: TDateTime): Boolean;
var
  LSession: IDbLocalSqliteSession;
  LCur: IDbLocalSqliteCursor;
  LState, LNowStr: string;
begin
  { §3.1 gui_commit_locks CHECK 仅 in_flight/confirmed/uncertain/aborted：
    人工核实已落手 -> confirmed（参数 AAborted=False 即已确认派发），未落手 -> aborted。 }
  if AAborted then LState := 'aborted' else LState := 'confirmed';
  LNowStr := UtcToText(ANowUtc);
  LSession := OpenSession(FConsumerPath, False);
  LSession.ExecSQL(
    'UPDATE gui_commit_locks SET commit_state=:s, updated_at_utc=:t, operator_note=:n WHERE action_id=:a',
    [TDbSqliteParam.Str('s', LState), TDbSqliteParam.Str('t', LNowStr),
     TDbSqliteParam.Str('n', AOperatorId + ': ' + ANote), TDbSqliteParam.Str('a', AActionId)]);
  Result := True;
  LCur := LSession.Query(
    'SELECT profile_key, control_key, generation FROM gui_commit_locks WHERE action_id=:a',
    [TDbSqliteParam.Str('a', AActionId)]);
  if not LCur.Eof then
    LSession.ExecSQL(
      'INSERT INTO gui_actor_audit_log(audit_id, action_id, profile_key, generation, control_key, risk_level, verdict, created_at_utc) VALUES(lower(hex(randomblob(16))),:a,:pk,:g,:ck,''commit'',:gr,:t)',
      [TDbSqliteParam.Str('a', AActionId),
       TDbSqliteParam.Str('pk', LCur.AsString('profile_key')),
       TDbSqliteParam.I64('g', LCur.AsInt64('generation')),
       TDbSqliteParam.Str('ck', LCur.AsString('control_key')),
       TDbSqliteParam.Str('gr', 'resolve_uncertain:' + LState),
       TDbSqliteParam.Str('t', LNowStr)]);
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
  LSession: IDbLocalSqliteSession;
  LCur: IDbLocalSqliteCursor;
begin
  Result := '';
  LSession := OpenSession(FConsumerPath, True);
  if LSession = nil then Exit;
  LCur := LSession.Query('SELECT commit_state FROM gui_commit_locks WHERE action_id=:a',
    [TDbSqliteParam.Str('a', AActionId)]);
  if not LCur.Eof then Result := LCur.AsString(0);
end;

procedure TGuiProfileStore.RecordAudit(const AActionId, AProfileKey,
  AControlKey, AGateResult, AEnvHash: string; ANowUtc: TDateTime;
  const APublisherNs: string; const ASlotKey: string;
  AGeneration: Int64; const AProfileSha256: string;
  ABindingGen: Int64; const ARiskLevel: string);
var
  LRisk: string;
begin
  LRisk := LowerCase(Trim(ARiskLevel));
  if not MatchStr(LRisk, ['read', 'write', 'commit', 'destructive']) then LRisk := 'read';
  OpenSession(FConsumerPath, False).ExecSQL(
    'INSERT INTO gui_actor_audit_log(audit_id, action_id, publisher_ns, slot_key, profile_key, ' +
    'generation, profile_sha256, binding_gen, control_key, risk_level, verdict, created_at_utc) ' +
    'VALUES(lower(hex(randomblob(16))),:a,:pns,:sk,:pk,:g,:sha,:bg,:ck,:rl,:gr,:t)', [
    TDbSqliteParam.Str('a', AActionId), TDbSqliteParam.Str('pns', APublisherNs),
    TDbSqliteParam.Str('sk', ASlotKey), TDbSqliteParam.Str('pk', AProfileKey),
    TDbSqliteParam.I64('g', AGeneration), TDbSqliteParam.Str('sha', AProfileSha256),
    TDbSqliteParam.I64('bg', ABindingGen), TDbSqliteParam.Str('ck', AControlKey),
    TDbSqliteParam.Str('rl', LRisk), TDbSqliteParam.Str('gr', AGateResult),
    TDbSqliteParam.Str('t', UtcToText(ANowUtc))]);
end;

procedure TGuiProfileStore.RecordGateFailure(const AProfileKey, AControlKey: string;
  AGeneration: Int64; ACircuitable: Boolean; ATripThreshold: Integer;
  ANowUtc: TDateTime; const ASlotKey: string);
var
  LSession: IDbLocalSqliteSession;
  LCount: Integer;
  LNowStr: string;
begin
  LNowStr := UtcToText(ANowUtc);
  LSession := OpenSession(FConsumerPath, False);
  LSession.ExecSQL(
    'INSERT INTO gate_failures(profile_key, slot_key, control_key, generation, circuitable, failed_at) VALUES(:pk,:sk,:ck,:g,:c,:t)',
    [TDbSqliteParam.Str('pk', AProfileKey), TDbSqliteParam.Str('sk', ASlotKey),
     TDbSqliteParam.Str('ck', AControlKey), TDbSqliteParam.I64('g', AGeneration),
     TDbSqliteParam.Bool('c', ACircuitable), TDbSqliteParam.Str('t', LNowStr)]);
  if not ACircuitable or (ATripThreshold <= 0) then Exit;
  LCount := LSession.Query(
    'SELECT COUNT(*) FROM gate_failures WHERE profile_key=:pk AND slot_key=:sk AND control_key=:ck AND generation=:g AND circuitable=1',
    [TDbSqliteParam.Str('pk', AProfileKey), TDbSqliteParam.Str('sk', ASlotKey),
     TDbSqliteParam.Str('ck', AControlKey), TDbSqliteParam.I64('g', AGeneration)]).AsInteger(0);
  if LCount >= ATripThreshold then
    if LSession.ExecSQLAffected(
      'UPDATE gui_actor_circuits SET tripped_at_utc=:t, consecutive_failures=:n, is_open=1 WHERE profile_key=:pk AND slot_key=:sk AND generation=:g',
      [TDbSqliteParam.Str('pk', AProfileKey), TDbSqliteParam.Str('sk', ASlotKey),
       TDbSqliteParam.I64('g', AGeneration), TDbSqliteParam.Str('t', LNowStr),
       TDbSqliteParam.Int('n', LCount)]) = 0 then
      LSession.ExecSQL(
        'INSERT INTO gui_actor_circuits(profile_key, slot_key, generation, tripped_at_utc, consecutive_failures, is_open, trip_reason) VALUES(:pk,:sk,:g,:t,:n,1,''gate_failures'')',
        [TDbSqliteParam.Str('pk', AProfileKey), TDbSqliteParam.Str('sk', ASlotKey),
         TDbSqliteParam.I64('g', AGeneration), TDbSqliteParam.Str('t', LNowStr),
         TDbSqliteParam.Int('n', LCount)]);
end;

procedure TGuiProfileStore.ClearConsecutiveFailures(const AProfileKey,
  AControlKey: string; AGeneration: Int64; const ASlotKey: string);
begin
  OpenSession(FConsumerPath, False).ExecSQL(
    'DELETE FROM gate_failures WHERE profile_key=:pk AND slot_key=:sk AND control_key=:ck AND generation=:g AND circuitable=1',
    [TDbSqliteParam.Str('pk', AProfileKey), TDbSqliteParam.Str('sk', ASlotKey),
     TDbSqliteParam.Str('ck', AControlKey), TDbSqliteParam.I64('g', AGeneration)]);
end;

function TGuiProfileStore.IsCircuitOpen(const AProfileKey: string;
  AGeneration: Int64; const AControlKey: string; ANowUtc: TDateTime;
  const ASlotKey: string): Boolean;
var
  LSession: IDbLocalSqliteSession;
  LCur: IDbLocalSqliteCursor;
begin
  Result := False;
  LSession := OpenSession(FConsumerPath, True);
  if LSession = nil then Exit;
  if ASlotKey = '' then
    LCur := LSession.Query(
      'SELECT tripped_at_utc FROM gui_actor_circuits WHERE profile_key=:pk AND generation=:g AND is_open=1 LIMIT 1',
      [TDbSqliteParam.Str('pk', AProfileKey), TDbSqliteParam.I64('g', AGeneration)])
  else
    LCur := LSession.Query(
      'SELECT tripped_at_utc FROM gui_actor_circuits WHERE profile_key=:pk AND slot_key=:sk AND generation=:g AND is_open=1',
      [TDbSqliteParam.Str('pk', AProfileKey), TDbSqliteParam.Str('sk', ASlotKey),
       TDbSqliteParam.I64('g', AGeneration)]);
  if LCur.Eof then Exit;
  Result := TextToUtc(LCur.AsString(0), 0) > 0;
end;

procedure TGuiProfileStore.ResetCircuit(const AProfileKey: string;
  AGeneration: Int64; const AControlKey: string; const ASlotKey: string);
var
  LSession: IDbLocalSqliteSession;
begin
  LSession := OpenSession(FConsumerPath, False);
  if ASlotKey = '' then
  begin
    LSession.ExecSQL('DELETE FROM gui_actor_circuits WHERE profile_key=:pk AND generation=:g',
      [TDbSqliteParam.Str('pk', AProfileKey), TDbSqliteParam.I64('g', AGeneration)]);
    LSession.ExecSQL('DELETE FROM gate_failures WHERE profile_key=:pk AND generation=:g AND control_key=:ck',
      [TDbSqliteParam.Str('pk', AProfileKey), TDbSqliteParam.I64('g', AGeneration),
       TDbSqliteParam.Str('ck', AControlKey)]);
  end
  else
  begin
    LSession.ExecSQL('DELETE FROM gui_actor_circuits WHERE profile_key=:pk AND slot_key=:sk AND generation=:g',
      [TDbSqliteParam.Str('pk', AProfileKey), TDbSqliteParam.Str('sk', ASlotKey),
       TDbSqliteParam.I64('g', AGeneration)]);
    LSession.ExecSQL('DELETE FROM gate_failures WHERE profile_key=:pk AND slot_key=:sk AND generation=:g AND control_key=:ck',
      [TDbSqliteParam.Str('pk', AProfileKey), TDbSqliteParam.Str('sk', ASlotKey),
       TDbSqliteParam.I64('g', AGeneration), TDbSqliteParam.Str('ck', AControlKey)]);
  end;
  LSession.ExecSQL(
    'INSERT INTO gui_actor_audit_log(audit_id, action_id, slot_key, profile_key, generation, control_key, risk_level, verdict, created_at_utc) VALUES(lower(hex(randomblob(16))),'''',:sk,:pk,:g,:ck,''read'',''circuit_reset'',:t)',
    [TDbSqliteParam.Str('sk', ASlotKey), TDbSqliteParam.Str('pk', AProfileKey),
     TDbSqliteParam.I64('g', AGeneration), TDbSqliteParam.Str('ck', AControlKey),
     TDbSqliteParam.Str('t', UtcToText(TTimeZone.Local.ToUniversalTime(Now)))]);
end;

end.
