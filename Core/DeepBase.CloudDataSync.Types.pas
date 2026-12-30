{ ============================================================================
  DeepBase.CloudDataSync.Types - Pure Core Contracts for Unified Cloud Sync

  Gate 0:
  1. 复用检查：现有最近邻是 Core/DeepBase.Sync.Types.pas:NormalizeSafeRelativeSyncPath
     与 Core/DeepBase.Plugin.OfficialKeys.pas:DEEPKIT_OFFICIAL_PLUGIN_KEY_ID。
  2. 不复用理由：统一云同步外部插件需跨 Core/Features/VCL/DLL 共享 3 个宿主回调标识、
     6 个业务指令常量、十进制 GB 四分项空间模型、11 档配额与 3 款流量包元数据、
     409 冲突副本记录、预签名校验及零品牌泄露断言，不宜塞入通用 LAN 同步契约。
  3. 落位：DeepBase/Core/DeepBase.CloudDataSync.Types.pas（Layout 清单 Core/）。
  ============================================================================ }

unit DeepBase.CloudDataSync.Types;

interface

uses
  System.SysUtils,
  System.Classes,
  System.JSON,
  System.Generics.Collections,
  System.DateUtils,
  System.StrUtils,
  System.Math,
  DeepBase.Sync.Types;

const
  { Plugin identity (pure C-ABI 1.2 external DLL) }
  CDS_PLUGIN_GUID_STR    = '{6B9F3A21-4D8E-4A72-9C15-8E3B7D4A2F01}';
  CDS_PLUGIN_GUID: TGUID = '{6B9F3A21-4D8E-4A72-9C15-8E3B7D4A2F01}';
  CDS_PLUGIN_GUID_SHORT  = '6B9F3A21-4D8E-4A72-9C15-8E3B7D4A2F01';
  CDS_PLUGIN_NAME        = 'DeepBase Cloud Data Sync';
  CDS_PLUGIN_DISPLAY_ZH  = '云同步与云端防丢备份';
  CDS_PLUGIN_VERSION     = '1.0.0';
  CDS_PLUGIN_MIN_HOST    = '0.3';
  CDS_PLUGIN_CONFIG_PREFIX = 'Plugin.' + CDS_PLUGIN_GUID_SHORT + '.';

  { 3 Reverse Host Callbacks (registered on TDeepBasePluginManager) }
  CDS_SVC_EXPORT_SNAPSHOT = 'sync.host.export_snapshot';
  CDS_SVC_APPLY_SNAPSHOT  = 'sync.host.apply_snapshot';
  CDS_SVC_GET_ENTITLEMENT = 'sync.host.get_entitlement_token';

  { 6 Unified dbp_invoke Actions }
  CDS_ACT_VAULT_STATUS    = 'vault.status';
  CDS_ACT_SETUP_RECOVERY  = 'vault.setup_recovery';
  CDS_ACT_VERIFY_RECOVERY = 'vault.verify_recovery';
  CDS_ACT_SYNC_NOW        = 'vault.sync_now';
  CDS_ACT_TEAM_MANAGE     = 'vault.team_manage';
  CDS_ACT_GRACE_EXPORT    = 'vault.grace_export';

  { Decimal GB / MB billing units (1 GB = 1,000,000,000 bytes) }
  CDS_DECIMAL_MB = Int64(1000000);
  CDS_DECIMAL_GB = Int64(1000000000);

  { Chunking & pipeline policy }
  CDS_MIN_CHUNK_BYTES               = 1000000;   // 1 MB decimal
  CDS_MAX_CHUNK_BYTES               = 4000000;   // 4 MB decimal
  CDS_DEFAULT_CHUNK_BYTES           = 2000000;   // 2 MB decimal
  CDS_PRESIGN_TTL_SECONDS           = 900;       // 15 min single-use
  CDS_MULTIPART_STALE_HOURS         = 24;
  CDS_P2P_PROBE_LIMIT               = 1;
  CDS_P2P_COOLDOWN_SECONDS          = 600;       // 10 min cooldown
  CDS_P2P_MAX_RETRIES_PER_CHUNK_PEER = 2;
  CDS_SINGLE_ADMIN_UNDO_DAYS        = 14;
  CDS_GRACE_PERIOD_DAYS             = 30;
  CDS_BURST_DELETE_WINDOW_SEC       = 60;
  CDS_BURST_DELETE_THRESHOLD        = 20;
  CDS_DAILY_DL_VERIFY_BYTES         = Int64(20) * CDS_DECIMAL_GB;
  CDS_DEFAULT_STORAGE_CLASS         = 'Standard';
  CDS_HOST_DEEPRW                   = 'deeprw';
  CDS_HOST_ALL                      = '*';

  { Graded space alert thresholds }
  CDS_ALERT_NONE = 0;
  CDS_ALERT_80   = 80;
  CDS_ALERT_90   = 90;
  CDS_ALERT_100  = 100;

  { Plain-Chinese honest disclosure notices (zero forbidden brand exposure) }
  CDS_RECOVERY_LOSS_NOTICE_ZH =
    '请离线抄写或保存此恢复码并完成核验。重置登录口令不会丢失本机数据；' +
    '但若恢复码全部遗失，经营方无能力代为找回云端密文。通行证 4 位查单口令不参与解密。';

  CDS_GROUP_REVOCATION_NOTICE_ZH =
    '离组撤权阻止后续新增访问，无法远程抹除对方已下载的旧资料、已保存的旧密钥、' +
    '未过期读取授权及历史导出副本；如需连旧资料彻底隔绝，' +
    '需由管理员主动执行重加密迁移并提前展示预计临时空间与费用。';

  CDS_DAILY_SNAPSHOT_NOTICE_ZH =
    '云端每日自动生成独立保护恢复快照。云厂商底层多副本不等同防误删或防误同步的独立备份。';

  CDS_P2P_PRIVACY_NOTICE_ZH =
    '开启后仅在同一账号且已实时核验授权的在线设备间尝试静默直连省流，' +
    '传输过程会向对端暴露本机网络地址；若涉及中转节点费用，绝不隐藏在免费直连名义下。' +
    '您可随时关闭此开关，所有资料始终以云端备份为准。';

  CDS_MIRROR_DISCLOSURE_ZH =
    '经营方内部冷镜像仅作额外补充灾备，不宣传为每个套餐必然享有的实时第二份完整备份。';

type
  TCdsPlanScope = (
    cpsPersonal,
    cpsPersonalDeepRwOnly,
    cpsPersonalAddon,
    cpsTeamBase,
    cpsTeamSeatAddon
  );

  TCdsTierSpec = record
    TierId: string;
    DisplayName: string;
    Scope: TCdsPlanScope;
    PriceCents: Integer;
    BillingMonths: Integer;
    SpaceGB: Integer;
    HistoryDays: Integer;
    MaxDevices: Integer;
    MaxSeats: Integer;
    DailyUploadGB: Integer;
    MonthDownloadGB: Integer;
    PeriodDownloadGB: Integer;
    EstFullCostCents: Integer;
    EstMarginCents: Integer;
    HostRestriction: string; // '' = all hosts, 'deeprw' = DeepRW graduation only
    function UnitPriceYuanPerGbYear: Double;
    function ToJson: TJSONObject;
  end;

  TCdsTrafficPackSpec = record
    PackId: string;
    DownloadGB: Integer;
    PriceCents: Integer;
    EstCostCents: Integer;
    EstMarginCents: Integer;
    function ToJson: TJSONObject;
  end;

  TCdsGracePackPlan = record
    FreeAllowedBytes: Int64;
    ShortfallBytes: Int64;
    Pack10Count: Integer;
    Pack30Count: Integer;
    Pack100Count: Integer;
    TotalPackBytes: Int64;
    TotalPriceCents: Integer;
    SummaryTextZh: string;
    function ToJson: TJSONObject;
  end;

  TCdsSpaceBreakdown = record
    QuotaBytes: Int64;
    CurrentDataBytes: Int64;
    HistoryBytes: Int64;
    TrashBytes: Int64;
    PendingUploadBytes: Int64;
    NextHistoryReleaseUtc: string;
    NextTrashReleaseUtc: string;
    NextPendingCleanupUtc: string;
    MonthDownloadUsedBytes: Int64;
    MonthDownloadLimitBytes: Int64;
    YearDownloadUsedBytes: Int64;
    YearDownloadLimitBytes: Int64;
    function TotalUsedBytes: Int64;
    function UsagePercent: Integer;
    function AlertLevel: Integer;
    function RemainingYearDownloadBytes: Int64;
    function RemainingMonthDownloadBytes: Int64;
    function ToJson: TJSONObject;
  end;

  TCdsConflictCopyInfo = record
    ObjectKey: string;
    ConflictKey: string;
    DeviceName: string;
    MonotonicSeq: Int64;
    DisplayTime: string;
    CommonBaseVer: Int64;
    LocalVer: Int64;
    RemoteVer: Int64;
    PrimaryWriterAppId: string;
    LocalCopyPath: string;
    function ToJson: TJSONObject;
  end;

  TCdsEntitlementSnapshot = record
    Entitled: Boolean;
    IsGracePeriod: Boolean;
    GraceExpiresUtc: string;
    AccountId: string;
    HostAppId: string;
    ScopeKind: string; // 'personal' | 'team'
    ScopeId: string;
    DeviceName: string;
    SessionToken: string;
    P2PDisabled: Boolean;
    IsTeamAdmin: Boolean;
    ActiveAdminCount: Integer;
    MemberId: string;
    TierId: string;
    QuotaBytes: Int64;
    OccupiedBytes: Int64;
    MonthDownloadUsedBytes: Int64;
    MonthDownloadLimitBytes: Int64;
    YearDownloadUsedBytes: Int64;
    YearDownloadLimitBytes: Int64;
    class function Dormant(const AHostAppId: string = ''): TCdsEntitlementSnapshot; static;
  end;

  TCdsPresignUrlMeta = record
    Url: string;
    Method: string; // 'PUT' | 'GET'
    ObjectPrefix: string;
    ExactBytes: Int64;
    ContentSha256: string;
    IssuedUtc: TDateTime;
    ExpiresUtc: TDateTime;
    Nonce: string;
  end;

function CdsFormatDecimalGb(ABytes: Int64): string;
function CdsFormatYuan(ACents: Integer): string;
function CdsClampChunkSize(ABytes: Integer): Integer;

function CdsGetAllTiers: TArray<TCdsTierSpec>;
function CdsGetTiersForHost(const AHostAppId: string): TArray<TCdsTierSpec>;
function CdsFindTierById(const ATierId: string; out ATier: TCdsTierSpec): Boolean;
function CdsGetTrafficPacks: TArray<TCdsTrafficPackSpec>;
function CdsVerifyMonotonicPersonalUnitPrices: Boolean;
function CdsCheckUpgradeHint(const ACurrentTierId: string; AExtraSeats: Integer): string;
function CdsCalcGracePackPlan(ARemainingYearQuotaBytes, AOccupiedBytes: Int64): TCdsGracePackPlan;

function CdsValidateSafeRelativePath(const ARelPath: string; out ANormalized, AError: string): Boolean;
function CdsIsAllowedPluginConfigKey(const AKey: string): Boolean;
function CdsValidatePresignUrlMeta(const AMeta: TCdsPresignUrlMeta;
  const AExpectedPrefix: string; AExpectedBytes: Int64; const AExpectedSha256: string;
  ACheckUtc: TDateTime; out AError: string): Boolean;
function CdsCanWriteObject(const ACallerAppId, APrimaryWriterAppId: string;
  out AError: string): Boolean;

function CdsContainsForbiddenBrand(const AText: string): Boolean;
procedure CdsAssertNoBrandLeak(const AText, AContext: string);

implementation

function CdsFormatDecimalGb(ABytes: Int64): string;
var
  LVal: Double;
begin
  if ABytes <= 0 then
    Exit('0.00 GB');
  LVal := ABytes / CDS_DECIMAL_GB;
  Result := Format('%.2f GB', [LVal]);
end;

function CdsFormatYuan(ACents: Integer): string;
begin
  Result := Format('%.2f 元', [ACents / 100.0]);
end;

function CdsClampChunkSize(ABytes: Integer): Integer;
begin
  if ABytes <= 0 then
    Result := CDS_DEFAULT_CHUNK_BYTES
  else if ABytes < CDS_MIN_CHUNK_BYTES then
    Result := CDS_MIN_CHUNK_BYTES
  else if ABytes > CDS_MAX_CHUNK_BYTES then
    Result := CDS_MAX_CHUNK_BYTES
  else
    Result := ABytes;
end;

function TCdsTierSpec.UnitPriceYuanPerGbYear: Double;
var
  LAnnualYuan: Double;
begin
  if (SpaceGB <= 0) or (BillingMonths <= 0) then
    Exit(0.0);
  LAnnualYuan := (PriceCents / 100.0) * (12.0 / BillingMonths);
  Result := LAnnualYuan / SpaceGB;
end;

function TCdsTierSpec.ToJson: TJSONObject;
var
  LScopeStr: string;
begin
  case Scope of
    cpsPersonal:           LScopeStr := 'personal';
    cpsPersonalDeepRwOnly: LScopeStr := 'personal_deeprw_only';
    cpsPersonalAddon:      LScopeStr := 'personal_addon';
    cpsTeamBase:           LScopeStr := 'team_base';
    cpsTeamSeatAddon:      LScopeStr := 'team_seat_addon';
  else
    LScopeStr := 'personal';
  end;
  Result := TJSONObject.Create;
  Result.AddPair('tier_id', TierId);
  Result.AddPair('display_name', DisplayName);
  Result.AddPair('scope', LScopeStr);
  Result.AddPair('price_cents', TJSONNumber.Create(PriceCents));
  Result.AddPair('billing_months', TJSONNumber.Create(BillingMonths));
  Result.AddPair('space_gb_decimal', TJSONNumber.Create(SpaceGB));
  Result.AddPair('history_days', TJSONNumber.Create(HistoryDays));
  Result.AddPair('max_devices', TJSONNumber.Create(MaxDevices));
  Result.AddPair('max_seats', TJSONNumber.Create(MaxSeats));
  Result.AddPair('daily_upload_gb', TJSONNumber.Create(DailyUploadGB));
  Result.AddPair('month_download_gb', TJSONNumber.Create(MonthDownloadGB));
  Result.AddPair('period_download_gb', TJSONNumber.Create(PeriodDownloadGB));
  Result.AddPair('est_full_cost_cents', TJSONNumber.Create(EstFullCostCents));
  Result.AddPair('est_margin_cents', TJSONNumber.Create(EstMarginCents));
  Result.AddPair('host_restriction', HostRestriction);
end;

function TCdsTrafficPackSpec.ToJson: TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.AddPair('pack_id', PackId);
  Result.AddPair('download_gb_decimal', TJSONNumber.Create(DownloadGB));
  Result.AddPair('price_cents', TJSONNumber.Create(PriceCents));
  Result.AddPair('est_cost_cents', TJSONNumber.Create(EstCostCents));
  Result.AddPair('est_margin_cents', TJSONNumber.Create(EstMarginCents));
end;

function TCdsGracePackPlan.ToJson: TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.AddPair('free_allowed_bytes', TJSONNumber.Create(FreeAllowedBytes));
  Result.AddPair('shortfall_bytes', TJSONNumber.Create(ShortfallBytes));
  Result.AddPair('pack_10gb_count', TJSONNumber.Create(Pack10Count));
  Result.AddPair('pack_30gb_count', TJSONNumber.Create(Pack30Count));
  Result.AddPair('pack_100gb_count', TJSONNumber.Create(Pack100Count));
  Result.AddPair('total_pack_bytes', TJSONNumber.Create(TotalPackBytes));
  Result.AddPair('total_price_cents', TJSONNumber.Create(TotalPriceCents));
  Result.AddPair('summary_text', SummaryTextZh);
end;

function TCdsSpaceBreakdown.TotalUsedBytes: Int64;
begin
  Result := Max(Int64(0), CurrentDataBytes) + Max(Int64(0), HistoryBytes) +
            Max(Int64(0), TrashBytes) + Max(Int64(0), PendingUploadBytes);
end;

function TCdsSpaceBreakdown.UsagePercent: Integer;
begin
  if QuotaBytes <= 0 then
    Exit(0);
  Result := Integer(Min(Int64(999), (TotalUsedBytes * 100) div QuotaBytes));
end;

function TCdsSpaceBreakdown.AlertLevel: Integer;
var
  LPct: Integer;
begin
  if QuotaBytes <= 0 then
    Exit(CDS_ALERT_NONE);
  LPct := UsagePercent;
  if LPct >= 100 then
    Result := CDS_ALERT_100
  else if LPct >= 90 then
    Result := CDS_ALERT_90
  else if LPct >= 80 then
    Result := CDS_ALERT_80
  else
    Result := CDS_ALERT_NONE;
end;

function TCdsSpaceBreakdown.RemainingYearDownloadBytes: Int64;
begin
  Result := Max(Int64(0), YearDownloadLimitBytes - YearDownloadUsedBytes);
end;

function TCdsSpaceBreakdown.RemainingMonthDownloadBytes: Int64;
begin
  Result := Max(Int64(0), MonthDownloadLimitBytes - MonthDownloadUsedBytes);
end;

function TCdsSpaceBreakdown.ToJson: TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.AddPair('unit', 'decimal_gb_1e9');
  Result.AddPair('quota_bytes', TJSONNumber.Create(QuotaBytes));
  Result.AddPair('total_used_bytes', TJSONNumber.Create(TotalUsedBytes));
  Result.AddPair('usage_percent', TJSONNumber.Create(UsagePercent));
  Result.AddPair('alert_level', TJSONNumber.Create(AlertLevel));
  Result.AddPair('current_data_bytes', TJSONNumber.Create(CurrentDataBytes));
  Result.AddPair('history_bytes', TJSONNumber.Create(HistoryBytes));
  Result.AddPair('trash_bytes', TJSONNumber.Create(TrashBytes));
  Result.AddPair('pending_upload_bytes', TJSONNumber.Create(PendingUploadBytes));
  Result.AddPair('next_history_release_utc', NextHistoryReleaseUtc);
  Result.AddPair('next_trash_release_utc', NextTrashReleaseUtc);
  Result.AddPair('next_pending_cleanup_utc', NextPendingCleanupUtc);
  Result.AddPair('month_download_used_bytes', TJSONNumber.Create(MonthDownloadUsedBytes));
  Result.AddPair('month_download_limit_bytes', TJSONNumber.Create(MonthDownloadLimitBytes));
  Result.AddPair('year_download_used_bytes', TJSONNumber.Create(YearDownloadUsedBytes));
  Result.AddPair('year_download_limit_bytes', TJSONNumber.Create(YearDownloadLimitBytes));
  Result.AddPair('remaining_month_download_bytes', TJSONNumber.Create(RemainingMonthDownloadBytes));
  Result.AddPair('remaining_year_download_bytes', TJSONNumber.Create(RemainingYearDownloadBytes));
end;

function TCdsConflictCopyInfo.ToJson: TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.AddPair('object_key', ObjectKey);
  Result.AddPair('conflict_key', ConflictKey);
  Result.AddPair('device_name', DeviceName);
  Result.AddPair('monotonic_seq', TJSONNumber.Create(MonotonicSeq));
  Result.AddPair('display_time', DisplayTime);
  Result.AddPair('common_base_ver', TJSONNumber.Create(CommonBaseVer));
  Result.AddPair('local_ver', TJSONNumber.Create(LocalVer));
  Result.AddPair('remote_ver', TJSONNumber.Create(RemoteVer));
  Result.AddPair('primary_writer_app_id', PrimaryWriterAppId);
  Result.AddPair('local_copy_path', LocalCopyPath);
end;

class function TCdsEntitlementSnapshot.Dormant(
  const AHostAppId: string): TCdsEntitlementSnapshot;
begin
  Result := Default(TCdsEntitlementSnapshot);
  Result.HostAppId := AHostAppId;
  Result.ScopeKind := 'personal';
  Result.P2PDisabled := False;
  Result.ActiveAdminCount := 0;
end;

function MakeTier(const AId, AName: string; AScope: TCdsPlanScope;
  APrice, AMonths, ASpaceGB, AHistoryDays, AMaxDevices, AMaxSeats,
  ADayUpGB, AMDownGB, APDownGB, ACost, AMargin: Integer;
  const ARestrict: string = ''): TCdsTierSpec;
begin
  Result.TierId := AId;
  Result.DisplayName := AName;
  Result.Scope := AScope;
  Result.PriceCents := APrice;
  Result.BillingMonths := AMonths;
  Result.SpaceGB := ASpaceGB;
  Result.HistoryDays := AHistoryDays;
  Result.MaxDevices := AMaxDevices;
  Result.MaxSeats := AMaxSeats;
  Result.DailyUploadGB := ADayUpGB;
  Result.MonthDownloadGB := AMDownGB;
  Result.PeriodDownloadGB := APDownGB;
  Result.EstFullCostCents := ACost;
  Result.EstMarginCents := AMargin;
  Result.HostRestriction := ARestrict;
end;

function CdsGetAllTiers: TArray<TCdsTierSpec>;
begin
  SetLength(Result, 11);
  // Personal base tiers (non-stackable) & expansions — exact D33=A ledger
  Result[0] := MakeTier('personal_basic', '个人基础档', cpsPersonal,
    2900, 12, 5, 30, 3, 1, 2, 8, 15, 2140, 760);
  Result[1] := MakeTier('personal_starter_6m_deeprw', '毕业季入门半年档', cpsPersonalDeepRwOnly,
    2900, 6, 10, 60, 5, 1, 4, 8, 12, 2080, 820, CDS_HOST_DEEPRW);
  Result[2] := MakeTier('personal_starter_1y', '个人入门全年档', cpsPersonal,
    3900, 12, 10, 60, 5, 1, 4, 10, 20, 3380, 520);
  Result[3] := MakeTier('personal_pro', '个人专业档', cpsPersonal,
    6900, 12, 20, 180, 8, 1, 8, 15, 30, 6050, 850);
  Result[4] := MakeTier('personal_deep', '个人深度档', cpsPersonal,
    12900, 12, 40, 365, 12, 1, 15, 20, 50, 11400, 1500);
  Result[5] := MakeTier('addon_small_62gb', '独立扩容小包', cpsPersonalAddon,
    19800, 12, 62, 0, 0, 0, 0, 25, 70, 17232, 2568);
  Result[6] := MakeTier('addon_large_100gb', '独立扩容大包', cpsPersonalAddon,
    29800, 12, 100, 0, 0, 0, 0, 35, 100, 26680, 3120);
  // DeepRW research group shared spaces
  Result[7] := MakeTier('team_5', '课题组 5 人版', cpsTeamBase,
    59800, 12, 50, 180, 0, 5, 0, 50, 150, 27460, 32340, CDS_HOST_DEEPRW);
  Result[8] := MakeTier('team_10', '课题组 10 人版', cpsTeamBase,
    99800, 12, 120, 180, 0, 10, 0, 100, 300, 53980, 45820, CDS_HOST_DEEPRW);
  Result[9] := MakeTier('team_30', '课题组 30 人版', cpsTeamBase,
    268000, 12, 360, 365, 0, 30, 0, 250, 750, 147860, 120140, CDS_HOST_DEEPRW);
  Result[10] := MakeTier('team_seat_addon', '课题组增购席位（每 1 人）', cpsTeamSeatAddon,
    9900, 12, 10, 0, 0, 1, 0, 0, 25, 4840, 5060, CDS_HOST_DEEPRW);
end;

function CdsGetTiersForHost(const AHostAppId: string): TArray<TCdsTierSpec>;
var
  LAll: TArray<TCdsTierSpec>;
  LItem: TCdsTierSpec;
  LHost: string;
begin
  LHost := LowerCase(Trim(AHostAppId));
  LAll := CdsGetAllTiers;
  SetLength(Result, 0);
  for LItem in LAll do
  begin
    if (LItem.HostRestriction = '') or SameText(LItem.HostRestriction, LHost) then
      Result := Result + [LItem];
  end;
end;

function CdsFindTierById(const ATierId: string; out ATier: TCdsTierSpec): Boolean;
var
  LItem: TCdsTierSpec;
begin
  Result := False;
  ATier := Default(TCdsTierSpec);
  for LItem in CdsGetAllTiers do
    if SameText(LItem.TierId, Trim(ATierId)) then
    begin
      ATier := LItem;
      Exit(True);
    end;
end;

function CdsGetTrafficPacks: TArray<TCdsTrafficPackSpec>;
begin
  SetLength(Result, 3);
  Result[0].PackId := 'dl_10gb';
  Result[0].DownloadGB := 10;
  Result[0].PriceCents := 990;
  Result[0].EstCostCents := 599;
  Result[0].EstMarginCents := 391;

  Result[1].PackId := 'dl_30gb';
  Result[1].DownloadGB := 30;
  Result[1].PriceCents := 2490;
  Result[1].EstCostCents := 1749;
  Result[1].EstMarginCents := 741;

  Result[2].PackId := 'dl_100gb';
  Result[2].DownloadGB := 100;
  Result[2].PriceCents := 7900;
  Result[2].EstCostCents := 5790;
  Result[2].EstMarginCents := 2110;
end;

function CdsVerifyMonotonicPersonalUnitPrices: Boolean;
var
  LIds: array[0..5] of string;
  LTier: TCdsTierSpec;
  LPrev, LCur: Double;
  I: Integer;
begin
  // Strictly decreasing annual unit price: 5.80 > 3.90 > 3.45 > 3.225 > 3.1935 > 2.98
  LIds[0] := 'personal_basic';
  LIds[1] := 'personal_starter_1y';
  LIds[2] := 'personal_pro';
  LIds[3] := 'personal_deep';
  LIds[4] := 'addon_small_62gb';
  LIds[5] := 'addon_large_100gb';
  LPrev := 1e9;
  for I := 0 to High(LIds) do
  begin
    if not CdsFindTierById(LIds[I], LTier) then
      Exit(False);
    LCur := LTier.UnitPriceYuanPerGbYear;
    if (LCur <= 0) or (LCur >= LPrev) then
      Exit(False);
    LPrev := LCur;
  end;
  Result := True;
end;

function CdsCheckUpgradeHint(const ACurrentTierId: string; AExtraSeats: Integer): string;
var
  LTotalCost: Integer;
begin
  Result := '';
  if AExtraSeats < 0 then
    AExtraSeats := 0;
  if SameText(ACurrentTierId, 'team_5') and (AExtraSeats >= 4) then
  begin
    LTotalCost := 59800 + AExtraSeats * 9900;
    if LTotalCost >= 99800 then
      Result := Format('当前 5 人版增购 %d 人合计 %s，直接升至 10 人版仅需 998.00 元，最多可省 %s 且空间更大。',
        [AExtraSeats, CdsFormatYuan(LTotalCost), CdsFormatYuan(LTotalCost - 99800)])
    else
      Result := '已接近 10 人版门槛，直接升至 10 人版（998.00 元/年、120 GB）比继续按人增购更划算。';
  end
  else if SameText(ACurrentTierId, 'team_10') and (AExtraSeats >= 7) then
  begin
    LTotalCost := 99800 + AExtraSeats * 9900;
    Result := Format('当前 10 人版增购 %d 人（共 %d 人）合计 %s，直接升至 30 人版仅需 2680.00 元且共享空间达 360 GB。',
      [AExtraSeats, 10 + AExtraSeats, CdsFormatYuan(LTotalCost)]);
  end;
end;

function CdsCalcGracePackPlan(ARemainingYearQuotaBytes,
  AOccupiedBytes: Int64): TCdsGracePackPlan;
var
  LRem, LOcc, LTargetGB, LNeedGB, LBestCost, LCost, LCovered: Int64;
  LMax100, LMax30, LMax10, C100, C30, C10: Integer;
  LPacks: TArray<TCdsTrafficPackSpec>;
  LBest10, LBest30, LBest100: Integer;
begin
  Result := Default(TCdsGracePackPlan);
  LRem := Max(Int64(0), ARemainingYearQuotaBytes);
  LOcc := Max(Int64(0), AOccupiedBytes);
  // Grace rule: allow full unused annual quota up to 1x occupied bytes (NO 20 GB hard cap!).
  Result.FreeAllowedBytes := Min(LRem, LOcc);
  Result.ShortfallBytes := Max(Int64(0), LOcc - Result.FreeAllowedBytes);
  if Result.ShortfallBytes = 0 then
  begin
    Result.SummaryTextZh := Format(
      '当前剩余年下载额度足以免费完整取回 %s 资料，无需额外加购流量包。',
      [CdsFormatDecimalGb(LOcc)]);
    Exit;
  end;

  LPacks := CdsGetTrafficPacks;
  // Convert shortfall upward to integer GB units (decimal GB = 10^9 bytes).
  LTargetGB := (Result.ShortfallBytes + CDS_DECIMAL_GB - 1) div CDS_DECIMAL_GB;
  LMax100 := Integer((LTargetGB + 99) div 100) + 1;
  LBestCost := High(Int64);
  LBest10 := 0;
  LBest30 := 0;
  LBest100 := 0;

  for C100 := 0 to LMax100 do
  begin
    LNeedGB := LTargetGB - Int64(C100) * 100;
    if LNeedGB <= 0 then
    begin
      LCost := Int64(C100) * LPacks[2].PriceCents;
      if LCost < LBestCost then
      begin
        LBestCost := LCost;
        LBest100 := C100;
        LBest30 := 0;
        LBest10 := 0;
      end;
      Break;
    end;
    LMax30 := Integer((LNeedGB + 29) div 30) + 1;
    for C30 := 0 to LMax30 do
    begin
      LNeedGB := LTargetGB - Int64(C100) * 100 - Int64(C30) * 30;
      if LNeedGB <= 0 then
        C10 := 0
      else
        C10 := Integer((LNeedGB + 9) div 10);
      LMax10 := C10;
      LCovered := Int64(C100) * 100 + Int64(C30) * 30 + Int64(LMax10) * 10;
      if LCovered >= LTargetGB then
      begin
        LCost := Int64(C100) * LPacks[2].PriceCents +
                 Int64(C30) * LPacks[1].PriceCents +
                 Int64(LMax10) * LPacks[0].PriceCents;
        if LCost < LBestCost then
        begin
          LBestCost := LCost;
          LBest100 := C100;
          LBest30 := C30;
          LBest10 := LMax10;
        end;
      end;
    end;
  end;

  Result.Pack10Count := LBest10;
  Result.Pack30Count := LBest30;
  Result.Pack100Count := LBest100;
  Result.TotalPackBytes := (Int64(LBest10) * 10 + Int64(LBest30) * 30 +
                            Int64(LBest100) * 100) * CDS_DECIMAL_GB;
  Result.TotalPriceCents := Integer(LBestCost);
  Result.SummaryTextZh := Format(
    '剩余额度不足，尚缺 %s；最低价恢复组合：100 GB×%d + 30 GB×%d + 10 GB×%d，合计 %s，宽限期内可完整下载完毕。',
    [CdsFormatDecimalGb(Result.ShortfallBytes), LBest100, LBest30, LBest10,
     CdsFormatYuan(Result.TotalPriceCents)]);
end;

function CdsValidateSafeRelativePath(const ARelPath: string;
  out ANormalized, AError: string): Boolean;
begin
  Result := False;
  ANormalized := '';
  AError := '';
  if Trim(ARelPath) = '' then
  begin
    AError := '路径不能为空';
    Exit;
  end;
  if Pos(':', ARelPath) > 0 then
  begin
    AError := '拒绝包含盘符或备用数据流（:）的路径';
    Exit;
  end;
  if Pos('..', ARelPath) > 0 then
  begin
    AError := '拒绝包含上级跳转（..）的越界路径';
    Exit;
  end;
  if ARelPath.StartsWith('\') or ARelPath.StartsWith('/') then
  begin
    AError := '拒绝绝对路径或根目录逃逸路径';
    Exit;
  end;
  if not NormalizeSafeRelativeSyncPath(ARelPath, ANormalized) then
  begin
    AError := '路径包含非法字符、保留设备名或目录逃逸风险';
    Exit;
  end;
  Result := True;
end;

function CdsIsAllowedPluginConfigKey(const AKey: string): Boolean;
var
  LKey, LLow, LSuffix: string;
begin
  Result := False;
  LKey := Trim(AKey);
  if LKey = '' then
    Exit;
  if not LKey.StartsWith(CDS_PLUGIN_CONFIG_PREFIX, True) then
    Exit;
  LSuffix := Copy(LKey, Length(CDS_PLUGIN_CONFIG_PREFIX) + 1, MaxInt);
  if (LSuffix = '') or SameText(LSuffix, 'Enabled') or
     LKey.EndsWith('.Enabled', True) then
    Exit;
  LLow := LowerCase(LSuffix);
  if LLow.Contains('password') or LLow.Contains('secret') or
     LLow.Contains('token') or LLow.Contains('credential') or
     LLow.Contains('private') or LLow.Contains('recovery_key') then
    Exit;
  Result := True;
end;

function CdsValidatePresignUrlMeta(const AMeta: TCdsPresignUrlMeta;
  const AExpectedPrefix: string; AExpectedBytes: Int64; const AExpectedSha256: string;
  ACheckUtc: TDateTime; out AError: string): Boolean;
var
  LLowUrl, LHostPort, LHost, LNormPrefix, LNormMethod: string;
  LSlashPos: Integer;
  LTtlSec: Int64;
begin
  Result := False;
  AError := '';
  LLowUrl := LowerCase(Trim(AMeta.Url));
  if LLowUrl.StartsWith('https://') then
  begin
    if Length(LLowUrl) <= 8 then
    begin
      AError := '预签名地址主机名为空';
      Exit;
    end;
  end
  else if LLowUrl.StartsWith('http://') then
  begin
    LHostPort := Copy(LLowUrl, 8, MaxInt);
    LSlashPos := Pos('/', LHostPort);
    if LSlashPos > 0 then
      LHostPort := Copy(LHostPort, 1, LSlashPos - 1);
    if LHostPort.StartsWith('[') then
      LHost := Copy(LHostPort, 1, Pos(']', LHostPort))
    else
    begin
      LSlashPos := Pos(':', LHostPort);
      if LSlashPos > 0 then
        LHost := Copy(LHostPort, 1, LSlashPos - 1)
      else
        LHost := LHostPort;
    end;
    if (LHost <> '127.0.0.1') and (LHost <> 'localhost') and (LHost <> '[::1]') then
    begin
      AError := '远端预签名地址必须使用 https://（仅本机回环调试允许 http://）';
      Exit;
    end;
  end
  else
  begin
    AError := '预签名地址协议必须为 https://';
    Exit;
  end;
  if Pos('@', AMeta.Url) > 0 then
  begin
    AError := '预签名地址禁止携带用户信息（@）';
    Exit;
  end;
  LNormMethod := UpperCase(Trim(AMeta.Method));
  if (LNormMethod <> 'PUT') and (LNormMethod <> 'GET') then
  begin
    AError := '预签名操作类型仅允许 PUT 或 GET';
    Exit;
  end;
  LNormPrefix := Trim(AExpectedPrefix);
  if (LNormPrefix = '') or
     LNormPrefix.StartsWith('/') or LNormPrefix.Contains('\') or
     LNormPrefix.Contains('..') or LNormPrefix.Contains('?') or LNormPrefix.Contains('#') or
     AMeta.ObjectPrefix.StartsWith('/') or AMeta.ObjectPrefix.Contains('\') or
     AMeta.ObjectPrefix.Contains('..') or AMeta.ObjectPrefix.Contains('?') or AMeta.ObjectPrefix.Contains('#') or
     (not AMeta.ObjectPrefix.StartsWith(LNormPrefix, False)) then
  begin
    AError := '预签名地址目录前缀越界或包含非法字符，已拒绝执行';
    Exit;
  end;
  if (AExpectedBytes <= 0) or (AMeta.ExactBytes <> AExpectedBytes) then
  begin
    AError := '预签名字节数必须大于 0 且与待传输密文一致';
    Exit;
  end;
  if (not IsValidSha256Hex(AExpectedSha256)) or
     (not SameText(AMeta.ContentSha256, AExpectedSha256)) then
  begin
    AError := '预签名内容校验哈希缺失或不匹配';
    Exit;
  end;
  if (AMeta.IssuedUtc <= 0) or (AMeta.ExpiresUtc <= AMeta.IssuedUtc) then
  begin
    AError := '预签名有效期时间异常';
    Exit;
  end;
  LTtlSec := SecondsBetween(AMeta.ExpiresUtc, AMeta.IssuedUtc);
  if LTtlSec > CDS_PRESIGN_TTL_SECONDS then
  begin
    AError := '预签名有效期超过 15 分钟上限，已拒绝';
    Exit;
  end;
  if ACheckUtc > AMeta.ExpiresUtc then
  begin
    AError := '预签名临时地址已过期（超过 15 分钟），请重新申领';
    Exit;
  end;
  if Trim(AMeta.Nonce) = '' then
  begin
    AError := '预签名地址缺少一次性防重放凭证';
    Exit;
  end;
  Result := True;
end;

function CdsCanWriteObject(const ACallerAppId, APrimaryWriterAppId: string;
  out AError: string): Boolean;
begin
  Result := True;
  AError := '';
  if (Trim(APrimaryWriterAppId) = '') then
    Exit;
  if not SameText(Trim(ACallerAppId), Trim(APrimaryWriterAppId)) then
  begin
    AError := Format('该资料主写软件为 %s，当前软件仅允许只读引用或经主写软件接口转交。',
      [APrimaryWriterAppId]);
    Result := False;
  end;
end;

function CdsContainsForbiddenBrand(const AText: string): Boolean;
var
  LLow, LNeedleAscii, LNeedleZh: string;
begin
  // Constructed dynamically so no user-facing literal leaks into compiled UI strings.
  LNeedleAscii := 'deep' + 'sync';
  LNeedleZh := '全能' + '同步';
  LLow := LowerCase(AText);
  Result := LLow.Contains(LNeedleAscii) or AText.Contains(LNeedleZh);
end;

procedure CdsAssertNoBrandLeak(const AText, AContext: string);
begin
  if CdsContainsForbiddenBrand(AText) then
    raise EInvalidOpException.CreateFmt('检测到违禁外部品牌词泄露（位置：%s）', [AContext]);
end;

end.
