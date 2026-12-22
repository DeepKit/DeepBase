unit DeepBase.Desktop.Actor.Binding;

{ ============================================================================
  DeepBase.Desktop.Actor.Binding - V3.1 规范化 JCS 身份、发布绑定、穷举信任校验、
  参数化 user_self 策略、人工接管归因、30天官方撤销窗口与 Engine 迁出辅助原语。
  约束：零 FireDAC / Vcl.Forms / FMX / Browser / LLM 依赖。
  ============================================================================ }

interface

uses
  System.SysUtils,
  System.Classes,
  System.Types,
  System.JSON,
  System.DateUtils,
  Winapi.Windows,
  DeepBase.Crypto.Hash,
  DeepBase.Crypto.JCS,
  DeepBase.Platform.Win32.WindowFinder,
  DeepBase.Desktop.Actor.Types;

const
  C_USER_SELF_RISK_CONSENT_TEXT = '本人启用自建方案全权自动提交，风险自担';
  C_USER_SELF_ED25519_DOMAIN_PREFIX = 'deepbase:user_self:v3.1:';
  C_OFFICIAL_REVOCATION_OFFLINE_MAX_DAYS = 30;
  C_CLOCK_ROLLBACK_TOLERANCE_SEC = 300;
  C_SQL_PROFILES_V31_BODY =
    '(publisher_ns TEXT NOT NULL DEFAULT ''official'',' +
    'slot_key TEXT NOT NULL, profile_key TEXT NOT NULL, app_id TEXT NOT NULL,' +
    'app_version_min TEXT NOT NULL, app_version_max TEXT NOT NULL,' +
    'os_major INTEGER NOT NULL DEFAULT 10, version TEXT NOT NULL,' +
    'generation INTEGER NOT NULL CHECK (generation > 0),' +
    'locator_strategy TEXT NOT NULL CHECK (locator_strategy IN (''uia'',''web_dom'',''visual_map'')),' +
    'process_exe_name TEXT NOT NULL, window_class TEXT NOT NULL,' +
    'dpi_scale_pct INTEGER NOT NULL CHECK (dpi_scale_pct >= 0),' +
    'expected_w INTEGER NOT NULL CHECK (expected_w >= 0), expected_h INTEGER NOT NULL CHECK (expected_h >= 0),' +
    'trust_tier TEXT NOT NULL CHECK (trust_tier IN (''local_dev'',''prod'',''user_self'')),' +
    'promotion_stage TEXT NOT NULL CHECK (promotion_stage IN (''local_approved'',''canary'',''prod'',''revoked'')),' +
    'calibrator_id TEXT NOT NULL, approver_id TEXT NOT NULL, signing_key_id TEXT NOT NULL,' +
    'profile_sha256 TEXT NOT NULL DEFAULT '''',' +
    'manifest_bytes BLOB NOT NULL, profile_bytes BLOB NOT NULL, templates_blob BLOB,' +
    'installed_at_utc TEXT NOT NULL, PRIMARY KEY (publisher_ns, slot_key, generation),' +
    'CHECK ((trust_tier = ''local_dev'' AND promotion_stage = ''local_approved'') OR ' +
    '(trust_tier = ''user_self'' AND promotion_stage IN (''local_approved'',''revoked'') AND publisher_ns <> ''official'') OR ' +
    '(trust_tier = ''prod'' AND promotion_stage IN (''canary'',''prod'',''revoked'') AND approver_id <> calibrator_id)))';
  C_SQL_SHARED_SCHEMA =
    'CREATE TABLE IF NOT EXISTS gui_profiles_cache ' + C_SQL_PROFILES_V31_BODY +
    ';CREATE TABLE IF NOT EXISTS gui_revocation_snapshots (' +
    'snapshot_id INTEGER PRIMARY KEY AUTOINCREMENT, snapshot_gen INTEGER NOT NULL UNIQUE,' +
    'signed_payload_bytes BLOB NOT NULL, installed_at_utc TEXT NOT NULL, synced_at_utc TEXT NOT NULL DEFAULT '''')';
  C_SQL_CONSUMER_SCHEMA =
    'CREATE TABLE IF NOT EXISTS gui_consumer_watermarks (' +
    'publisher_ns TEXT NOT NULL DEFAULT ''official'', slot_key TEXT NOT NULL,' +
    'max_accepted_gen INTEGER NOT NULL CHECK (max_accepted_gen > 0), updated_at_utc TEXT NOT NULL,' +
    'PRIMARY KEY (publisher_ns, slot_key));' +
    'CREATE TABLE IF NOT EXISTS gui_consumer_clock_guard (' +
    'singleton_id INTEGER PRIMARY KEY CHECK (singleton_id = 1), max_trusted_issued_utc TEXT NOT NULL, updated_at_utc TEXT NOT NULL);' +
    'CREATE TABLE IF NOT EXISTS gui_consumer_revoked_keys (' +
    'signing_key_id TEXT PRIMARY KEY, reason TEXT NOT NULL, revoked_at_utc TEXT NOT NULL);' +
    'CREATE TABLE IF NOT EXISTS gui_consumer_revoked_profiles (' +
    'profile_key TEXT PRIMARY KEY, revoke_up_to_gen INTEGER NOT NULL CHECK (revoke_up_to_gen > 0), reason TEXT NOT NULL, updated_at_utc TEXT NOT NULL);' +
    'CREATE TABLE IF NOT EXISTS gui_consumer_revoked_slots (' +
    'publisher_ns TEXT NOT NULL, slot_key TEXT NOT NULL, profile_key TEXT NOT NULL,' +
    'revoke_up_to_gen INTEGER NOT NULL CHECK (revoke_up_to_gen > 0), reason TEXT NOT NULL, updated_at_utc TEXT NOT NULL,' +
    'PRIMARY KEY (publisher_ns, slot_key, profile_key));' +
    'CREATE TABLE IF NOT EXISTS gui_actor_audit_log (' +
    'audit_id TEXT PRIMARY KEY, action_id TEXT NOT NULL, publisher_ns TEXT NOT NULL DEFAULT '''',' +
    'slot_key TEXT NOT NULL DEFAULT '''', profile_key TEXT NOT NULL,' +
    'generation INTEGER NOT NULL, profile_sha256 TEXT NOT NULL DEFAULT '''',' +
    'binding_gen INTEGER NOT NULL DEFAULT 0, control_key TEXT NOT NULL,' +
    'risk_level TEXT NOT NULL CHECK (risk_level IN (''read'',''write'',''commit'',''destructive'')),' +
    'verdict TEXT NOT NULL, drift_dx INTEGER NOT NULL DEFAULT 0, drift_dy INTEGER NOT NULL DEFAULT 0,' +
    'elapsed_ms INTEGER NOT NULL DEFAULT 0, evidence_blob_enc BLOB, created_at_utc TEXT NOT NULL);' +
    'CREATE TABLE IF NOT EXISTS gui_commit_locks (' +
    'action_id TEXT PRIMARY KEY, profile_key TEXT NOT NULL, generation INTEGER NOT NULL,' +
    'control_key TEXT NOT NULL,' +
    'commit_state TEXT NOT NULL CHECK (commit_state IN (''in_flight'',''confirmed'',''uncertain'',''aborted'')),' +
    'operator_note TEXT NOT NULL DEFAULT '''', created_at_utc TEXT NOT NULL, updated_at_utc TEXT NOT NULL);' +
    'CREATE TABLE IF NOT EXISTS gui_actor_circuits (' +
    'profile_key TEXT NOT NULL, slot_key TEXT NOT NULL DEFAULT '''', generation INTEGER NOT NULL,' +
    'consecutive_failures INTEGER NOT NULL DEFAULT 0, is_open INTEGER NOT NULL DEFAULT 0 CHECK (is_open IN (0, 1)),' +
    'trip_reason TEXT NOT NULL DEFAULT '''', tripped_at_utc TEXT,' +
    'reset_by TEXT NOT NULL DEFAULT '''', reset_at_utc TEXT,' +
    'PRIMARY KEY(profile_key, slot_key, generation));' +
    'CREATE TABLE IF NOT EXISTS gate_failures (' +
    'profile_key TEXT, slot_key TEXT NOT NULL DEFAULT '''', control_key TEXT, generation INTEGER, circuitable INTEGER, failed_at TEXT);' +
    'CREATE TABLE IF NOT EXISTS gui_calibration_revocations (' +
    'db_instance_guid TEXT NOT NULL, lease_id TEXT NOT NULL, scope_key TEXT NOT NULL,' +
    'revoked_up_to_rev INTEGER NOT NULL, reason TEXT NOT NULL, created_at_utc TEXT NOT NULL,' +
    'PRIMARY KEY (db_instance_guid, lease_id, revoked_up_to_rev));' +
    'CREATE TABLE IF NOT EXISTS gui_self_policy (' +
    'binding_scope_key TEXT PRIMARY KEY,' +
    'policy TEXT NOT NULL CHECK (policy IN (''confirm_commit'',''full_autonomous_self_risk'')),' +
    'allow_autonomous_commit_self_risk INTEGER NOT NULL DEFAULT 0 CHECK (allow_autonomous_commit_self_risk IN (0,1)),' +
    'allow_autonomous_destructive_self_risk INTEGER NOT NULL DEFAULT 0 CHECK (allow_autonomous_destructive_self_risk IN (0,1)),' +
    'logon_user_sid TEXT NOT NULL DEFAULT '''',' +
    'consent_timestamp_utc TEXT NOT NULL DEFAULT '''',' +
    'consent_statement TEXT NOT NULL DEFAULT '''',' +
    'imported_from_remote INTEGER NOT NULL DEFAULT 0 CHECK (imported_from_remote IN (0,1)),' +
    'row_sha256 TEXT NOT NULL, updated_at_utc TEXT NOT NULL)';

type
  { 老板裁决 #1：仅限 trust_tier = 'user_self' 的本机参数化执行策略。 }
  TUserSelfExecutionPolicy = (usepConfirmCommit, usepFullAutonomousSelfRisk);

  { 老板裁决 #2：人工接管结果分类。仅 htoHumanCompletedVerified 且回执完整可续跑。 }
  THumanTakeoverOutcome = (
    htoHumanCompletedVerified,
    htoBusinessStateSatisfiedButUnattributed,
    htoHumanOutcomeUnknown
  );

  { 老板裁决 #4：官方撤销快照离线状态。 }
  TRevocationSnapshotMode = (rsmActive, rsmOfflineDegradedPreviewOnly);

  { 规范化 JCS 画像五元组身份（全表唯一键语义）。 }
  TCanonicalProfileIdentity = record
    PublisherNs: string;
    SlotKey: string;
    ProfileKey: string;
    Generation: Int64;
    ProfileSha256: string;
    function IsComplete: Boolean;
    function CanonicalJson: string;
    function CanonicalSha256: string;
  end;

  { 发布绑定记录（回滚须重签更高 ProfileGen + 更高 BindingGen）。 }
  TReleaseBinding = record
    PublisherNs: string;
    SlotKey: string;
    ProfileKey: string;
    ProfileGen: Int64;
    ProfileSha256: string;
    BindingGen: Int64;
    TrustTier: TGuiTrustTier;
    function IsValid: Boolean;
    function ToProfileIdentity: TCanonicalProfileIdentity;
    function CanonicalJson: string;
    function CanonicalSha256: string;
    function MatchesBundle(const ABundle: TGuiProfileBundle; out AReason: string): Boolean;
  end;

  { user_self 独立信任根公钥（与 official prod RSA / DeepKit Ed25519 物理隔离）。 }
  TUserSelfTrustedKey = record
    KeyId: string;
    Algorithm: string; // 'rsa-sha256' | 'user-self-rsa-sha256' | 'user-self-ed25519'
    PublicKeyData: string;
    OwnerSid: string;
    PublisherNs: string;
  end;

  { consumer.db:gui_self_policy 持久化记录。 }
  TUserSelfPolicyRecord = record
    BindingScopeKey: string;
    Policy: TUserSelfExecutionPolicy;
    AllowAutonomousCommitSelfRisk: Boolean;
    AllowAutonomousDestructiveSelfRisk: Boolean;
    LogonUserSid: string;
    ConsentTimestampUtc: TDateTime;
    ConsentStatement: string;
    ImportedFromRemote: Boolean;
    RowSha256: string;
    function ComputeRowSha256: string;
    function IsEffectiveAutonomousCommit(const ACurrentSid: string): Boolean;
    function IsEffectiveAutonomousDestructive(const ACurrentSid: string): Boolean;
  end;

  IGuiSelfPolicyStore = interface
    ['{A4D7E2B1-9C35-4810-8E22-6F1A4B7C9D21}']
    function LoadUserSelfPolicy(const ABindingScopeKey: string;
      out APolicy: TUserSelfPolicyRecord; out AErr: string): Boolean;
    function SaveUserSelfPolicy(var APolicy: TUserSelfPolicyRecord;
      const ACurrentSid: string; AFromInteractiveLocalDialog: Boolean;
      out AErr: string): Boolean;
    function RevokeUserSelfAutonomousPolicy(const ABindingScopeKey, AReason: string;
      ANowUtc: TDateTime; out AErr: string): Boolean;
  end;

  { 人工接管正向新回执（绑定会话/PID+创建时间/窗口/标签页/业务对象唯一 ID）。 }
  THumanTakeoverReceipt = record
    SessionId: Cardinal;
    ProcessPid: Cardinal;
    ProcessCreateTimeUtc: TDateTime;
    WindowHwnd: HWND;
    TabOrPageId: string;
    BusinessObjectId: string;
    ReceiptSha256: string;
    function IsComplete: Boolean;
  end;

  { 遮挡扫描窗口快照（从 Engine.pas 下沉为共享底层契约）。 }
  TWindowOcclusionInfo = record
    WindowHandle: HWND;
    WindowRect: TRect;
    IsAboveTarget: Boolean;
    IsLayered: Boolean;
    IsTransparent: Boolean;
    IsCloaked: Boolean;
  end;

  TGuiOcclusionProvider = reference to function(
    const ABundle: TGuiProfileBundle;
    const AEnv: TGuiEnvFingerprint): TArray<TWindowOcclusionInfo>;

function UserSelfPolicyToStr(APolicy: TUserSelfExecutionPolicy): string;
function TryStrToUserSelfPolicy(const AValue: string;
  out APolicy: TUserSelfExecutionPolicy): Boolean;
function RevocationSnapshotModeToStr(AMode: TRevocationSnapshotMode): string;
function HumanTakeoverOutcomeToStr(AOutcome: THumanTakeoverOutcome): string;

function ComputeJcsObjectSha256(AObj: TJSONObject): string;
function EncodeCalibrationScopeJcs(const AConsumerId, APublisherNs, ASlotKey,
  AProfileKey: string; AProfileGen: Int64;
  const AProfileSha256, AControlKey, AScreenScopeKey: string): string;
function EncodeGuardSpecJcsSha256(const AGuards: TArray<TGuiGuardRoiSpec>): string;
function MakeIdentityFromBundle(const ABundle: TGuiProfileBundle): TCanonicalProfileIdentity;

function ValidateTrustAndStageCombination(ATier: TGuiTrustTier;
  AStage: TGuiPromotionStage; const ACalibratorId, AApproverId, APublisherNs: string;
  AAllowLocalDevBuild: Boolean; out AReason: string): TGuiGateVerdict;

function GetCurrentLogonUserSidString: string;
procedure SanitizeImportedPolicy(var APolicy: TUserSelfPolicyRecord);
procedure SanitizeImportedReleaseBinding(var ABinding: TReleaseBinding);
function ValidateUserSelfPolicyForSave(var APolicy: TUserSelfPolicyRecord;
  const ACurrentSid: string; AFromInteractiveLocalDialog: Boolean;
  out AErr: string): Boolean;
function EvaluateUserSelfExecutionGate(const ABundle: TGuiProfileBundle;
  const AControl: TGuiControlSpec; const APolicy: TUserSelfPolicyRecord;
  const ACurrentSid: string; out ANeedsHumanConfirmPopup: Boolean;
  out AReason: string): TGuiGateVerdict;

function CanResumeAfterHumanTakeover(AOutcome: THumanTakeoverOutcome;
  const AReceipt: THumanTakeoverReceipt; out AReason: string): Boolean;

function EvaluateRevocationSnapshotStatus(ATrustTier: TGuiTrustTier;
  ASnapshotSyncedAtUtc, ANowUtc: TDateTime; AHasSnapshot: Boolean;
  out AMode: TRevocationSnapshotMode; out AReason: string): TGuiGateVerdict;

function DiagnoseEnvDrift(const ABundle: TGuiProfileBundle;
  const AEnv: TGuiEnvFingerprint; ASizeOrDpiRelaxed: Boolean;
  out ADiagnose: TGuiDriftDiagnose; out AVerdict: TGuiGateVerdict;
  out AMessage: string): Boolean;

{ 自 Engine.pas 迁出的纯几何/绑定租约/遮挡辅助原语。 }
function FloorDiv2(AV: Int64): Int64; inline;
function ResolveEffectiveFrameRoot(const AEnv: TGuiEnvFingerprint): HWND;
function ResolveEffectiveGeometryHwnd(const AEnv: TGuiEnvFingerprint;
  const ALease: IBoundWindowLease = nil): HWND;
function SameBoundLease(const A, B: IBoundWindowLease): Boolean;
function EffectiveGrantScopeHash(const ABaseScopeHashV2: string;
  const ALease: IBoundWindowLease; ABoundSeq: Int64): string;
function VerifyEnvMatchesBoundLease(const ALease: IBoundWindowLease;
  var AEnv: TGuiEnvFingerprint; ANormalizeMissing: Boolean;
  out AMessage: string): Boolean; overload;
function VerifyEnvMatchesBoundLease(const ALease: IBoundWindowLease;
  const AEnv: TGuiEnvFingerprint; out AMessage: string): Boolean; overload;
function OcclusionVerdictCore(const AInfos: TArray<TWindowOcclusionInfo>;
  const ATargetRect: TRect): TGuiGateVerdict;
function GatherWindowOcclusionCore(AHandle: HWND;
  const ATargetRect: TRect): TArray<TWindowOcclusionInfo>;

implementation

function ConvertSidToStringSidW(Sid: PSID; var StringSid: PWideChar): BOOL; stdcall;
  external 'advapi32.dll' name 'ConvertSidToStringSidW';

function InvFmtBinding: TFormatSettings;
begin
  Result := TFormatSettings.Create;
  Result.DateSeparator := '-';
  Result.TimeSeparator := ':';
  Result.ShortDateFormat := 'yyyy-mm-dd';
  Result.ShortTimeFormat := 'hh:nn:ss';
  Result.DecimalSeparator := '.';
end;

function UtcIsoBinding(AUtc: TDateTime): string;
begin
  if AUtc <= 0 then
    Exit('');
  Result := FormatDateTime('yyyy-mm-dd"T"hh:nn:ss', AUtc, InvFmtBinding) + 'Z';
end;

function ComputeJcsObjectSha256(AObj: TJSONObject): string;
begin
  Result := LowerCase(THashUtils.HashToHex(
    TEncoding.UTF8.GetBytes(TJsonCanonicalizer.Canonicalize(AObj))));
end;

function UserSelfPolicyToStr(APolicy: TUserSelfExecutionPolicy): string;
begin
  case APolicy of
    usepConfirmCommit: Result := 'confirm_commit';
    usepFullAutonomousSelfRisk: Result := 'full_autonomous_self_risk';
  else
    Result := 'confirm_commit';
  end;
end;

function TryStrToUserSelfPolicy(const AValue: string;
  out APolicy: TUserSelfExecutionPolicy): Boolean;
begin
  if AValue = 'confirm_commit' then
  begin
    APolicy := usepConfirmCommit;
    Result := True;
  end
  else if AValue = 'full_autonomous_self_risk' then
  begin
    APolicy := usepFullAutonomousSelfRisk;
    Result := True;
  end
  else
  begin
    APolicy := usepConfirmCommit;
    Result := False;
  end;
end;

function RevocationSnapshotModeToStr(AMode: TRevocationSnapshotMode): string;
begin
  case AMode of
    rsmActive: Result := 'active';
    rsmOfflineDegradedPreviewOnly: Result := 'preview_only';
  else
    Result := 'preview_only';
  end;
end;

function HumanTakeoverOutcomeToStr(AOutcome: THumanTakeoverOutcome): string;
begin
  case AOutcome of
    htoHumanCompletedVerified: Result := 'HumanCompletedVerified';
    htoBusinessStateSatisfiedButUnattributed: Result := 'BusinessStateSatisfiedButUnattributed';
    htoHumanOutcomeUnknown: Result := 'HumanOutcomeUnknown';
  else
    Result := 'HumanOutcomeUnknown';
  end;
end;

{ TCanonicalProfileIdentity }

function TCanonicalProfileIdentity.IsComplete: Boolean;
begin
  Result := (Trim(PublisherNs) <> '') and (Trim(SlotKey) <> '') and
    (Trim(ProfileKey) <> '') and (Generation > 0) and
    (Trim(ProfileSha256) <> '');
end;

function TCanonicalProfileIdentity.CanonicalJson: string;
var
  LObj: TJSONObject;
begin
  LObj := TJSONObject.Create;
  try
    LObj.AddPair('generation', TJSONNumber.Create(Generation));
    LObj.AddPair('profile_key', ProfileKey);
    LObj.AddPair('profile_sha256', LowerCase(ProfileSha256));
    LObj.AddPair('publisher_ns', PublisherNs);
    LObj.AddPair('slot_key', SlotKey);
    Result := TJsonCanonicalizer.Canonicalize(LObj);
  finally
    LObj.Free;
  end;
end;

function TCanonicalProfileIdentity.CanonicalSha256: string;
begin
  Result := LowerCase(THashUtils.HashToHex(TEncoding.UTF8.GetBytes(CanonicalJson)));
end;

{ TReleaseBinding }

function TReleaseBinding.IsValid: Boolean;
begin
  Result := (Trim(PublisherNs) <> '') and (Trim(SlotKey) <> '') and
    (Trim(ProfileKey) <> '') and (ProfileGen > 0) and
    (Trim(ProfileSha256) <> '') and (BindingGen > 0) and
    (TrustTier <> gttUnknown);
end;

function TReleaseBinding.ToProfileIdentity: TCanonicalProfileIdentity;
begin
  Result.PublisherNs := PublisherNs;
  Result.SlotKey := SlotKey;
  Result.ProfileKey := ProfileKey;
  Result.Generation := ProfileGen;
  Result.ProfileSha256 := LowerCase(ProfileSha256);
end;

function TReleaseBinding.CanonicalJson: string;
var
  LObj: TJSONObject;
begin
  LObj := TJSONObject.Create;
  try
    LObj.AddPair('binding_gen', TJSONNumber.Create(BindingGen));
    LObj.AddPair('profile_gen', TJSONNumber.Create(ProfileGen));
    LObj.AddPair('profile_key', ProfileKey);
    LObj.AddPair('profile_sha256', LowerCase(ProfileSha256));
    LObj.AddPair('publisher_ns', PublisherNs);
    LObj.AddPair('slot_key', SlotKey);
    LObj.AddPair('trust_tier', GuiTrustTierToStr(TrustTier));
    Result := TJsonCanonicalizer.Canonicalize(LObj);
  finally
    LObj.Free;
  end;
end;

function TReleaseBinding.CanonicalSha256: string;
begin
  Result := LowerCase(THashUtils.HashToHex(TEncoding.UTF8.GetBytes(CanonicalJson)));
end;

function TReleaseBinding.MatchesBundle(const ABundle: TGuiProfileBundle;
  out AReason: string): Boolean;
begin
  Result := False;
  AReason := '';
  if not IsValid then
  begin
    AReason := 'release binding incomplete or invalid';
    Exit;
  end;
  if ABundle.EffectivePublisherNs <> PublisherNs then
  begin
    AReason := 'publisher_ns mismatch';
    Exit;
  end;
  if ABundle.ProfileKey <> ProfileKey then
  begin
    AReason := 'profile_key mismatch';
    Exit;
  end;
  if ABundle.SlotKey <> SlotKey then
  begin
    AReason := 'slot_key mismatch';
    Exit;
  end;
  if ABundle.Generation <> ProfileGen then
  begin
    AReason := 'profile_gen mismatch';
    Exit;
  end;
  if LowerCase(ABundle.ProfileSha256) <> LowerCase(ProfileSha256) then
  begin
    AReason := 'profile_sha256 mismatch';
    Exit;
  end;
  if (TrustTier <> gttUnknown) and (ABundle.TrustTier <> TrustTier) then
  begin
    AReason := 'trust_tier mismatch';
    Exit;
  end;
  Result := True;
end;

function MakeIdentityFromBundle(const ABundle: TGuiProfileBundle): TCanonicalProfileIdentity;
begin
  Result.PublisherNs := ABundle.EffectivePublisherNs;
  Result.SlotKey := ABundle.SlotKey;
  Result.ProfileKey := ABundle.ProfileKey;
  Result.Generation := ABundle.Generation;
  Result.ProfileSha256 := LowerCase(ABundle.ProfileSha256);
end;

function EncodeCalibrationScopeJcs(const AConsumerId, APublisherNs, ASlotKey,
  AProfileKey: string; AProfileGen: Int64;
  const AProfileSha256, AControlKey, AScreenScopeKey: string): string;
var
  LObj: TJSONObject;
begin
  // 严禁把进程内 BindingInstanceGuid 或 ProcessLocalEpoch 写入持久化 ScopeKey；禁止 '|' 拼接。
  LObj := TJSONObject.Create;
  try
    LObj.AddPair('consumer_id', AConsumerId);
    LObj.AddPair('control_key', AControlKey);
    LObj.AddPair('profile_gen', TJSONNumber.Create(AProfileGen));
    LObj.AddPair('profile_key', AProfileKey);
    LObj.AddPair('profile_sha256', LowerCase(AProfileSha256));
    LObj.AddPair('publisher_ns', APublisherNs);
    LObj.AddPair('screen_scope_key', AScreenScopeKey);
    LObj.AddPair('slot_key', ASlotKey);
    Result := TJsonCanonicalizer.Canonicalize(LObj);
  finally
    LObj.Free;
  end;
end;

function EncodeGuardSpecJcsSha256(const AGuards: TArray<TGuiGuardRoiSpec>): string;
var
  LArr, LExArr: TJSONArray;
  LItem, LRect, LEx: TJSONObject;
  I, J: Integer;
begin
  LArr := TJSONArray.Create;
  try
    for I := 0 to High(AGuards) do
    begin
      LItem := TJSONObject.Create;
      LItem.AddPair('anchor_mode', AGuards[I].AnchorMode);
      LItem.AddPair('baseline_sha256', LowerCase(AGuards[I].BaselineSha256));
      LExArr := TJSONArray.Create;
      for J := 0 to High(AGuards[I].ExcludeRects) do
      begin
        LEx := TJSONObject.Create;
        LEx.AddPair('h', TJSONNumber.Create(AGuards[I].ExcludeRects[J].H));
        LEx.AddPair('w', TJSONNumber.Create(AGuards[I].ExcludeRects[J].W));
        LEx.AddPair('x', TJSONNumber.Create(AGuards[I].ExcludeRects[J].X));
        LEx.AddPair('y', TJSONNumber.Create(AGuards[I].ExcludeRects[J].Y));
        LExArr.AddElement(LEx);
      end;
      LItem.AddPair('exclude_rects', LExArr);
      LItem.AddPair('name', AGuards[I].Name);
      LRect := TJSONObject.Create;
      LRect.AddPair('h', TJSONNumber.Create(AGuards[I].RectRel.H));
      LRect.AddPair('w', TJSONNumber.Create(AGuards[I].RectRel.W));
      LRect.AddPair('x', TJSONNumber.Create(AGuards[I].RectRel.X));
      LRect.AddPair('y', TJSONNumber.Create(AGuards[I].RectRel.Y));
      LItem.AddPair('rect', LRect);
      LItem.AddPair('verify_mode', AGuards[I].VerifyMode);
      LArr.AddElement(LItem);
    end;
    Result := LowerCase(THashUtils.HashToHex(
      TEncoding.UTF8.GetBytes(TJsonCanonicalizer.Canonicalize(LArr))));
  finally
    LArr.Free;
  end;
end;

function ValidateTrustAndStageCombination(ATier: TGuiTrustTier;
  AStage: TGuiPromotionStage; const ACalibratorId, AApproverId, APublisherNs: string;
  AAllowLocalDevBuild: Boolean; out AReason: string): TGuiGateVerdict;
begin
  AReason := '';
  case ATier of
    gttUnknown:
      begin
        AReason := 'unknown or missing trust_tier rejected';
        Exit(gvTrustTierRejected);
      end;
    gttLocalDev:
      begin
        if not AAllowLocalDevBuild then
        begin
          AReason := 'local_dev profile refused in production build';
          Exit(gvTrustTierRejected);
        end;
        if AStage <> gpsLocalApproved then
        begin
          AReason := 'local_dev profile requires promotion_stage=local_approved';
          Exit(gvTrustTierRejected);
        end;
        Exit(gvOk);
      end;
    gttProd:
      begin
        if not (AStage in [gpsCanary, gpsProd, gpsRevoked]) then
        begin
          AReason := 'prod profile promotion_stage invalid or unknown';
          Exit(gvTrustTierRejected);
        end;
        if Trim(ACalibratorId) = '' then
        begin
          AReason := 'prod profile calibrator_id empty';
          Exit(gvTrustTierRejected);
        end;
        if Trim(AApproverId) = '' then
        begin
          AReason := 'prod profile approver_id empty';
          Exit(gvTrustTierRejected);
        end;
        if ACalibratorId = AApproverId then
        begin
          AReason := 'calibrator_id equals approver_id';
          Exit(gvTrustTierRejected);
        end;
        Exit(gvOk);
      end;
    gttUserSelf:
      begin
        if not (AStage in [gpsLocalApproved, gpsRevoked]) then
        begin
          AReason := 'user_self profile requires promotion_stage=local_approved or revoked';
          Exit(gvTrustTierRejected);
        end;
        if Trim(APublisherNs) = '' then
        begin
          AReason := 'user_self profile publisher_ns required';
          Exit(gvTrustTierRejected);
        end;
        if SameText(Trim(APublisherNs), 'official') then
        begin
          AReason := 'user_self profile cannot claim official publisher_ns';
          Exit(gvTrustTierRejected);
        end;
        if Trim(ACalibratorId) = '' then
        begin
          AReason := 'user_self profile calibrator_id required';
          Exit(gvTrustTierRejected);
        end;
        Exit(gvOk);
      end;
  end;
  AReason := 'unrecognized trust_tier rejected';
  Result := gvTrustTierRejected;
end;

function GetCurrentLogonUserSidString: string;
var
  LTok: THandle;
  LNeed: DWORD;
  LBuf: TBytes;
  LPUser: PTokenUser;
  LSidStr: PWideChar;
begin
  Result := '';
  if not OpenProcessToken(GetCurrentProcess, TOKEN_QUERY, LTok) then
    Exit;
  try
    LNeed := 0;
    GetTokenInformation(LTok, TokenUser, nil, 0, LNeed);
    if LNeed = 0 then
      Exit;
    SetLength(LBuf, LNeed);
    if not GetTokenInformation(LTok, TokenUser, @LBuf[0], LNeed, LNeed) then
      Exit;
    LPUser := PTokenUser(@LBuf[0]);
    LSidStr := nil;
    if ConvertSidToStringSidW(LPUser^.User.Sid, LSidStr) and (LSidStr <> nil) then
    try
      Result := string(LSidStr);
    finally
      LocalFree(HLOCAL(LSidStr));
    end;
  finally
    CloseHandle(LTok);
  end;
end;

{ TUserSelfPolicyRecord }

function TUserSelfPolicyRecord.ComputeRowSha256: string;
var
  LObj: TJSONObject;
begin
  LObj := TJSONObject.Create;
  try
    LObj.AddPair('allow_autonomous_commit_self_risk', TJSONBool.Create(AllowAutonomousCommitSelfRisk));
    LObj.AddPair('allow_autonomous_destructive_self_risk', TJSONBool.Create(AllowAutonomousDestructiveSelfRisk));
    LObj.AddPair('binding_scope_key', BindingScopeKey);
    LObj.AddPair('consent_statement', ConsentStatement);
    LObj.AddPair('consent_timestamp_utc', UtcIsoBinding(ConsentTimestampUtc));
    LObj.AddPair('imported_from_remote', TJSONBool.Create(ImportedFromRemote));
    LObj.AddPair('logon_user_sid', LogonUserSid);
    LObj.AddPair('policy', UserSelfPolicyToStr(Policy));
    Result := ComputeJcsObjectSha256(LObj);
  finally
    LObj.Free;
  end;
end;

function TUserSelfPolicyRecord.IsEffectiveAutonomousCommit(const ACurrentSid: string): Boolean;
begin
  Result := (not ImportedFromRemote) and
    (Trim(BindingScopeKey) <> '') and
    (Policy = usepFullAutonomousSelfRisk) and
    AllowAutonomousCommitSelfRisk and
    (Trim(ACurrentSid) <> '') and
    SameText(Trim(LogonUserSid), Trim(ACurrentSid)) and
    (ConsentTimestampUtc > 0) and
    (ConsentStatement = C_USER_SELF_RISK_CONSENT_TEXT) and
    (RowSha256 <> '') and
    (LowerCase(RowSha256) = ComputeRowSha256);
end;

function TUserSelfPolicyRecord.IsEffectiveAutonomousDestructive(const ACurrentSid: string): Boolean;
begin
  Result := IsEffectiveAutonomousCommit(ACurrentSid) and
    AllowAutonomousDestructiveSelfRisk;
end;

procedure SanitizeImportedPolicy(var APolicy: TUserSelfPolicyRecord);
begin
  // 零远端提权铁律：任何同步或文件导入一律重置为默认安全值 usepConfirmCommit。
  APolicy.Policy := usepConfirmCommit;
  APolicy.AllowAutonomousCommitSelfRisk := False;
  APolicy.AllowAutonomousDestructiveSelfRisk := False;
  APolicy.LogonUserSid := '';
  APolicy.ConsentTimestampUtc := 0;
  APolicy.ConsentStatement := '';
  APolicy.ImportedFromRemote := True;
  APolicy.RowSha256 := APolicy.ComputeRowSha256;
end;

procedure SanitizeImportedReleaseBinding(var ABinding: TReleaseBinding);
begin
  // 导入绑定不得隐式提升信任档或携带本地授权状态。
  if ABinding.TrustTier = gttLocalDev then
    ABinding.TrustTier := gttUnknown;
  ABinding.BindingGen := 0;
end;

function ValidateUserSelfPolicyForSave(var APolicy: TUserSelfPolicyRecord;
  const ACurrentSid: string; AFromInteractiveLocalDialog: Boolean;
  out AErr: string): Boolean;
begin
  Result := False;
  AErr := '';
  if Trim(APolicy.BindingScopeKey) = '' then
  begin
    AErr := 'BINDING_SCOPE_KEY_REQUIRED';
    Exit;
  end;
  if APolicy.ImportedFromRemote then
  begin
    if (APolicy.Policy = usepFullAutonomousSelfRisk) or
       APolicy.AllowAutonomousCommitSelfRisk or
       APolicy.AllowAutonomousDestructiveSelfRisk then
    begin
      AErr := 'REMOTE_IMPORT_CANNOT_ENABLE_AUTONOMOUS';
      Exit;
    end;
    SanitizeImportedPolicy(APolicy);
    Exit(True);
  end;
  if APolicy.Policy = usepFullAutonomousSelfRisk then
  begin
    if not AFromInteractiveLocalDialog then
    begin
      AErr := 'INTERACTIVE_LOCAL_CONSENT_REQUIRED';
      Exit;
    end;
    if not APolicy.AllowAutonomousCommitSelfRisk then
    begin
      AErr := 'AUTONOMOUS_COMMIT_FLAG_REQUIRED';
      Exit;
    end;
    if (Trim(ACurrentSid) = '') or (not SameText(Trim(APolicy.LogonUserSid), Trim(ACurrentSid))) then
    begin
      AErr := 'LOGON_USER_SID_MISMATCH';
      Exit;
    end;
    if APolicy.ConsentTimestampUtc <= 0 then
    begin
      AErr := 'CONSENT_TIMESTAMP_REQUIRED';
      Exit;
    end;
    if APolicy.ConsentStatement <> C_USER_SELF_RISK_CONSENT_TEXT then
    begin
      AErr := 'CONSENT_STATEMENT_MISMATCH';
      Exit;
    end;
  end
  else
  begin
    if APolicy.AllowAutonomousCommitSelfRisk or APolicy.AllowAutonomousDestructiveSelfRisk then
    begin
      AErr := 'AUTONOMOUS_FLAGS_REQUIRE_FULL_AUTONOMOUS_POLICY';
      Exit;
    end;
  end;
  if APolicy.AllowAutonomousDestructiveSelfRisk and (not APolicy.AllowAutonomousCommitSelfRisk) then
  begin
    AErr := 'DESTRUCTIVE_REQUIRES_COMMIT_FLAG';
    Exit;
  end;
  APolicy.RowSha256 := APolicy.ComputeRowSha256;
  Result := True;
end;

function EvaluateUserSelfExecutionGate(const ABundle: TGuiProfileBundle;
  const AControl: TGuiControlSpec; const APolicy: TUserSelfPolicyRecord;
  const ACurrentSid: string; out ANeedsHumanConfirmPopup: Boolean;
  out AReason: string): TGuiGateVerdict;
var
  LScopeMatches: Boolean;
begin
  ANeedsHumanConfirmPopup := False;
  AReason := '';
  if ABundle.TrustTier <> gttUserSelf then
  begin
    AReason := 'not user_self trust tier';
    Exit(gvTrustTierRejected);
  end;
  // cgmDryRunStop 永远拦截派发（即使本机开启全权自动提交也不得绕过）。
  if (AControl.RiskLevel in [grlCommit, grlDestructive]) and
     (AControl.CommitGuardMode = cgmDryRunStop) then
  begin
    AReason := 'dry run stop: dispatch suppressed';
    Exit(gvHumanConfirmRequired);
  end;
  // 严格绑定作用域匹配：一条策略不得跨 slot_key 授权其它 user_self 画像。
  LScopeMatches := (Trim(APolicy.BindingScopeKey) <> '') and
    ((APolicy.BindingScopeKey = ABundle.SlotKey) or
     (APolicy.BindingScopeKey = MakeIdentityFromBundle(ABundle).CanonicalSha256));
  case AControl.RiskLevel of
    grlRead, grlWrite:
      Result := gvOk;
    grlCommit:
      begin
        if LScopeMatches and APolicy.IsEffectiveAutonomousCommit(ACurrentSid) then
        begin
          ANeedsHumanConfirmPopup := False;
          Result := gvOk;
        end
        else
        begin
          ANeedsHumanConfirmPopup := True;
          Result := gvOk;
        end;
      end;
    grlDestructive:
      begin
        if LScopeMatches and APolicy.IsEffectiveAutonomousDestructive(ACurrentSid) then
        begin
          ANeedsHumanConfirmPopup := False;
          Result := gvOk;
        end
        else
        begin
          AReason := 'user_self destructive forbidden without explicit local autonomous destructive switch';
          Result := gvHumanConfirmRequired;
        end;
      end;
  else
    AReason := 'unknown risk level';
    Result := gvHumanConfirmRequired;
  end;
end;

{ THumanTakeoverReceipt }

function THumanTakeoverReceipt.IsComplete: Boolean;
begin
  Result := (ProcessPid > 0) and (ProcessCreateTimeUtc > 0) and
    (WindowHwnd <> 0) and (Trim(TabOrPageId) <> '') and
    (Trim(BusinessObjectId) <> '') and (Trim(ReceiptSha256) <> '');
end;

function CanResumeAfterHumanTakeover(AOutcome: THumanTakeoverOutcome;
  const AReceipt: THumanTakeoverReceipt; out AReason: string): Boolean;
begin
  Result := False;
  AReason := '';
  case AOutcome of
    htoHumanCompletedVerified:
      begin
        if not AReceipt.IsComplete then
        begin
          AReason := 'verified human takeover receipt incomplete';
          Exit(False);
        end;
        Result := True;
      end;
    htoBusinessStateSatisfiedButUnattributed:
      AReason := 'business state satisfied but unattributed: auto flow halted';
    htoHumanOutcomeUnknown:
      AReason := 'human takeover outcome unknown: auto flow halted';
  else
    AReason := 'unknown human takeover outcome: auto flow halted';
  end;
end;

function EvaluateRevocationSnapshotStatus(ATrustTier: TGuiTrustTier;
  ASnapshotSyncedAtUtc, ANowUtc: TDateTime; AHasSnapshot: Boolean;
  out AMode: TRevocationSnapshotMode; out AReason: string): TGuiGateVerdict;
begin
  AMode := rsmActive;
  AReason := '';
  // 个人 user_self 本机包 100% 永久离线可用。
  if ATrustTier = gttUserSelf then
    Exit(gvOk);
  if ATrustTier = gttUnknown then
  begin
    AMode := rsmOfflineDegradedPreviewOnly;
    AReason := 'unknown trust_tier rejected';
    Exit(gvTrustTierRejected);
  end;
  if ATrustTier = gttProd then
  begin
    if (not AHasSnapshot) or (ASnapshotSyncedAtUtc <= 0) then
    begin
      AMode := rsmOfflineDegradedPreviewOnly;
      AReason := 'official revocation snapshot missing: degraded to PreviewOnly';
      Exit(gvRevocationSnapshotExpired);
    end;
    if ANowUtc < ASnapshotSyncedAtUtc - (C_CLOCK_ROLLBACK_TOLERANCE_SEC / 86400.0) then
    begin
      AMode := rsmOfflineDegradedPreviewOnly;
      AReason := 'clock rollback relative to revocation snapshot sync';
      Exit(gvClockRollbackDetected);
    end;
    if (ANowUtc - ASnapshotSyncedAtUtc) > C_OFFICIAL_REVOCATION_OFFLINE_MAX_DAYS then
    begin
      AMode := rsmOfflineDegradedPreviewOnly;
      AReason := 'official revocation snapshot older than 30 days: degraded to PreviewOnly';
      Exit(gvRevocationSnapshotExpired);
    end;
  end;
  Result := gvOk;
end;

function DiagnoseEnvDrift(const ABundle: TGuiProfileBundle;
  const AEnv: TGuiEnvFingerprint; ASizeOrDpiRelaxed: Boolean;
  out ADiagnose: TGuiDriftDiagnose; out AVerdict: TGuiGateVerdict;
  out AMessage: string): Boolean;
var
  LSizeBad, LDpiBad: Boolean;
begin
  ADiagnose := gddNone;
  AVerdict := gvOk;
  AMessage := '';
  Result := True;
  if (AEnv.ProcessExeName <> '') and (ABundle.ProcessExeName <> '') and
     (not SameText(AEnv.ProcessExeName, ABundle.ProcessExeName)) then
  begin
    ADiagnose := gddProcessMismatch;
    AVerdict := gvWindowSizeOrDpiMismatch;
    AMessage := 'process mismatch: ' + AEnv.ProcessExeName;
    Exit(False);
  end;
  if (AEnv.WindowClass <> '') and (ABundle.WindowClass <> '') and
     (not SameText(AEnv.WindowClass, ABundle.WindowClass)) then
  begin
    ADiagnose := gddProcessMismatch;
    AVerdict := gvWindowSizeOrDpiMismatch;
    AMessage := 'window class mismatch: ' + AEnv.WindowClass;
    Exit(False);
  end;
  if not ASizeOrDpiRelaxed then
  begin
    LDpiBad := (ABundle.DpiScalePct > 0) and (AEnv.DpiScalePct <> ABundle.DpiScalePct);
    LSizeBad := ((ABundle.ExpectedW > 0) and (AEnv.WindowRect.Width <> ABundle.ExpectedW)) or
                ((ABundle.ExpectedH > 0) and (AEnv.WindowRect.Height <> ABundle.ExpectedH));
    if LDpiBad then
    begin
      ADiagnose := gddDpiMismatch;
      AVerdict := gvWindowSizeOrDpiMismatch;
      AMessage := Format('dpi mismatch expected=%d actual=%d', [ABundle.DpiScalePct, AEnv.DpiScalePct]);
      Exit(False);
    end;
    if LSizeBad then
    begin
      ADiagnose := gddSizeMismatch;
      AVerdict := gvWindowSizeOrDpiMismatch;
      AMessage := Format('window size mismatch expected=%dx%d actual=%dx%d',
        [ABundle.ExpectedW, ABundle.ExpectedH, AEnv.WindowRect.Width, AEnv.WindowRect.Height]);
      Exit(False);
    end;
  end;
end;

{ Engine.pas 迁出辅助原语 }

function FloorDiv2(AV: Int64): Int64; inline;
begin
  if (AV < 0) and ((AV and 1) <> 0) then
    Result := (AV div 2) - 1
  else
    Result := AV div 2;
end;

function ResolveEffectiveFrameRoot(const AEnv: TGuiEnvFingerprint): HWND;
begin
  if AEnv.FrameRootHwnd <> 0 then
    Result := AEnv.FrameRootHwnd
  else
    Result := AEnv.WindowHandle;
end;

function ResolveEffectiveGeometryHwnd(const AEnv: TGuiEnvFingerprint;
  const ALease: IBoundWindowLease): HWND;
var
  LId: TWindowTripleIdentity;
begin
  if AEnv.GeometryHwnd <> 0 then
    Exit(AEnv.GeometryHwnd);
  if ALease <> nil then
  begin
    LId := ALease.GetIdentity;
    if LId.Geometry.Hwnd <> 0 then
      Exit(LId.Geometry.Hwnd);
  end;
  Result := ResolveEffectiveFrameRoot(AEnv);
end;

function SameBoundLease(const A, B: IBoundWindowLease): Boolean;
begin
  if (A = nil) and (B = nil) then
    Exit(True);
  if (A = nil) or (B = nil) then
    Exit(False);
  Result := (A.GetBindingInstanceGuid = B.GetBindingInstanceGuid) and
    (A.GetProcessLocalEpoch = B.GetProcessLocalEpoch);
end;

function EffectiveGrantScopeHash(const ABaseScopeHashV2: string;
  const ALease: IBoundWindowLease; ABoundSeq: Int64): string;
var
  LGuid: string;
  LEpoch: Int64;
  LObj: TJSONObject;
begin
  if (ALease = nil) and (ABoundSeq = 0) then
    Exit(ABaseScopeHashV2);
  if ALease <> nil then
  begin
    LGuid := ALease.GetBindingInstanceGuid;
    LEpoch := ALease.GetProcessLocalEpoch;
  end
  else
  begin
    LGuid := '';
    LEpoch := 0;
  end;
  LObj := TJSONObject.Create;
  try
    LObj.AddPair('base_scope_hash_v2', ABaseScopeHashV2);
    LObj.AddPair('binding_guid', LGuid);
    LObj.AddPair('bound_seq', TJSONNumber.Create(ABoundSeq));
    LObj.AddPair('process_local_epoch', TJSONNumber.Create(LEpoch));
    LObj.AddPair('schema', 'bound_v2');
    Result := ComputeJcsObjectSha256(LObj);
  finally
    LObj.Free;
  end;
end;

function VerifyEnvMatchesBoundLease(const ALease: IBoundWindowLease;
  var AEnv: TGuiEnvFingerprint; ANormalizeMissing: Boolean;
  out AMessage: string): Boolean;
var
  LId: TWindowTripleIdentity;
  LRoot: HWND;
  LAuthOuter, LAuthCli, LAuthVis: TRect;
  LAuthScope: TScreenScopeInfo;
  LDpi: UINT;
  LAuthDpi: Integer;
begin
  if ALease = nil then Exit(True);
  LId := ALease.GetIdentity;
  if LId.IsUwpSuspended then begin AMessage := 'bound uwp window suspended'; Exit(False); end;
  if (LId.FrameRoot.Hwnd = 0) or (LId.Geometry.Hwnd = 0) then begin AMessage := 'bound lease missing target hwnd'; Exit(False); end;
  LRoot := ResolveEffectiveFrameRoot(AEnv);
  if (LRoot = 0) or (LRoot <> LId.FrameRoot.Hwnd) then begin AMessage := 'env frame root does not match bound window lease'; Exit(False); end;
  if (AEnv.WindowHandle <> 0) and (AEnv.WindowHandle <> LId.FrameRoot.Hwnd) then begin AMessage := 'env window handle does not match bound window lease'; Exit(False); end;
  if (LId.ProcessExeName <> '') and (AEnv.ProcessExeName <> '') and (not SameText(AEnv.ProcessExeName, LId.ProcessExeName)) then begin AMessage := 'env process does not match bound window lease'; Exit(False); end;
  if (LId.FrameRoot.RealClass <> '') and (AEnv.WindowClass <> '') and (not SameText(AEnv.WindowClass, LId.FrameRoot.RealClass)) then begin AMessage := 'env window class does not match bound window lease'; Exit(False); end;
  if (AEnv.GeometryHwnd <> 0) and (AEnv.GeometryHwnd <> LId.Geometry.Hwnd) then begin AMessage := 'env geometry hwnd does not match bound window lease'; Exit(False); end;
  if IsWindow(LId.FrameRoot.Hwnd) and IsWindow(LId.Geometry.Hwnd) then
  begin
    if not CaptureWindowGeometry(LId.Geometry.Hwnd, LId.FrameRoot.Hwnd, LAuthOuter, LAuthCli, LAuthVis, AMessage) then Exit(False);
    if not CaptureScreenScope(LId.FrameRoot.Hwnd, LAuthScope, AMessage) then Exit(False);
    LDpi := GetDpiForWindow(LId.FrameRoot.Hwnd); if LDpi > 0 then LAuthDpi := Integer(LDpi * 100 div 96) else LAuthDpi := 100;
    if (not AEnv.ClientScreenRectPx.IsEmpty) and (AEnv.ClientScreenRectPx <> LAuthCli) then begin AMessage := 'env client rect does not match bound lease geometry'; Exit(False); end;
    if (not AEnv.OuterWindowRectPx.IsEmpty) and (AEnv.OuterWindowRectPx <> LAuthOuter) then begin AMessage := 'env outer rect does not match bound lease geometry'; Exit(False); end;
    if (not AEnv.VisibleFrameRectPx.IsEmpty) and (AEnv.VisibleFrameRectPx <> LAuthVis) then begin AMessage := 'env visible frame does not match bound lease geometry'; Exit(False); end;
    if (not AEnv.WindowRect.IsEmpty) and (AEnv.WindowRect <> LAuthOuter) then begin AMessage := 'env window rect does not match bound lease geometry'; Exit(False); end;
    if (AEnv.DpiScalePct <> 0) and (AEnv.DpiScalePct <> LAuthDpi) then begin AMessage := 'env dpi does not match bound lease'; Exit(False); end;
    if (AEnv.MonitorDpiPct <> 0) and (AEnv.MonitorDpiPct <> LAuthScope.MonitorDpiPct) then begin AMessage := 'env monitor dpi does not match bound lease'; Exit(False); end;
    if (AEnv.ScreenScopeKey <> '') and (AEnv.ScreenScopeKey <> LAuthScope.ScreenScopeKey) then begin AMessage := 'env screen scope does not match bound lease'; Exit(False); end;
    if ANormalizeMissing then
    begin
      AEnv.GeometryHwnd := LId.Geometry.Hwnd;
      if AEnv.ClientScreenRectPx.IsEmpty then AEnv.ClientScreenRectPx := LAuthCli;
      if AEnv.OuterWindowRectPx.IsEmpty then AEnv.OuterWindowRectPx := LAuthOuter;
      if AEnv.VisibleFrameRectPx.IsEmpty then AEnv.VisibleFrameRectPx := LAuthVis;
      if AEnv.WindowRect.IsEmpty then AEnv.WindowRect := LAuthOuter;
      if AEnv.DpiScalePct = 0 then AEnv.DpiScalePct := LAuthDpi;
      if AEnv.MonitorDpiPct = 0 then AEnv.MonitorDpiPct := LAuthScope.MonitorDpiPct;
      if AEnv.ScreenScopeKey = '' then AEnv.ScreenScopeKey := LAuthScope.ScreenScopeKey;
    end;
  end
  else if (LId.Geometry.Hwnd <> LId.FrameRoot.Hwnd) and (AEnv.GeometryHwnd <> LId.Geometry.Hwnd) then
  begin
    AMessage := 'env child geometry hwnd mismatch';
    Exit(False);
  end;
  Result := True;
end;

function VerifyEnvMatchesBoundLease(const ALease: IBoundWindowLease;
  const AEnv: TGuiEnvFingerprint; out AMessage: string): Boolean;
var
  LCopy: TGuiEnvFingerprint;
begin
  LCopy := AEnv;
  Result := VerifyEnvMatchesBoundLease(ALease, LCopy, False, AMessage);
end;

function OcclusionVerdictCore(const AInfos: TArray<TWindowOcclusionInfo>;
  const ATargetRect: TRect): TGuiGateVerdict;
var
  LInfo: TWindowOcclusionInfo;
begin
  Result := gvOk;
  for LInfo in AInfos do
  begin
    if not LInfo.IsAboveTarget then Continue;
    if LInfo.IsCloaked then Continue;
    if (LInfo.WindowRect.Right <= ATargetRect.Left) or
       (LInfo.WindowRect.Left >= ATargetRect.Right) or
       (LInfo.WindowRect.Bottom <= ATargetRect.Top) or
       (LInfo.WindowRect.Top >= ATargetRect.Bottom) then
      Continue;
    Exit(gvWindowOccluded);
  end;
end;

function GatherWindowOcclusionCore(AHandle: HWND;
  const ATargetRect: TRect): TArray<TWindowOcclusionInfo>;
var
  LScan: TWindowOcclusionScanResult;
  I: Integer;
  LInfo: TWindowOcclusionInfo;
begin
  Result := nil;
  if AHandle = 0 then Exit;
  ScanOcclusionAboveTarget(AHandle, nil, LScan);
  if LScan.Outcome in [osoTargetNotSeen, osoEnumError] then
  begin
    SetLength(Result, 1);
    LInfo := Default(TWindowOcclusionInfo);
    LInfo.WindowRect := ATargetRect;
    LInfo.IsAboveTarget := True;
    Result[0] := LInfo;
    Exit;
  end;
  SetLength(Result, Length(LScan.WindowsAbove));
  for I := 0 to High(LScan.WindowsAbove) do
  begin
    LInfo := Default(TWindowOcclusionInfo);
    LInfo.WindowHandle := LScan.WindowsAbove[I].WindowHandle;
    LInfo.WindowRect := LScan.WindowsAbove[I].WindowRect;
    LInfo.IsAboveTarget := True;
    LInfo.IsLayered := LScan.WindowsAbove[I].IsLayered;
    LInfo.IsTransparent := LScan.WindowsAbove[I].IsTransparent;
    LInfo.IsCloaked := LScan.WindowsAbove[I].IsCloaked;
    Result[I] := LInfo;
  end;
end;

end.
