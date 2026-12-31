{ ============================================================================
  Test.DeepBase.L1Foundation - Counterexample Suite for Standard Components 1-5
  ============================================================================ }

unit Test.DeepBase.L1Foundation;

interface

uses
  DUnitX.TestFramework,
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.JSON,
  System.Math,
  System.DateUtils,
  Winapi.Windows,
  Vcl.Forms,
  Vcl.Controls,
  DeepBase.Portable,
  DeepBase.Privacy.Sanitizer,
  DeepBase.AssetVault.LocalLedger,
  DeepBase.AssetVault.CryptoSync,
  DeepBase.QrCode,
  DeepBase.Commerce.FoundationClient,
  DeepBase.VCL.LicenseAuthDialog,
  DeepBase.VCL.CoffeeDonateDialog,
  DeepBase.Plugin,
  DeepBase.PluginManager,
  DeepBase.Plugin.UI.Types,
  DeepBase.VCL.PluginManagerPanel,
  DeepBase.HB.FirstScreen.Types,
  DeepBase.SelfHeal.Tips,
  DeepBase.Funnel.Telemetry,
  DeepBase.Manifest.Verifier;

type
  [TestFixture]
  TL1FoundationTests = class
  private
    FTempDir: string;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure PortableFlag_AndDualAnchorRecovery;
    [Test]
    procedure Sanitizer_BlocksFullwidthPhonesPathsSecretsAndOverflow;
    [Test]
    procedure LocalLedger_SeedExcludedFromCountButExportable_OrphanAdopted;
    [Test]
    procedure CryptoSync_53CharRecoveryCode_BitFlipAndPadBitRejected;
    [Test]
    procedure CryptoSync_AesGcmRoundTrip_And409CrashBarrier;
    [Test]
    procedure CryptoSync_QuotaFull507_MarksHonestPendingState;
    [Test]
    procedure CommerceClient_LoyaltyAndOfflineSyntaxAndGraceExpiry;
    [Test]
    procedure SelfHealTips_AndTreasureCatalog_ParseCleanly;
    [Test]
    procedure FunnelTelemetry_ShortCircuitsToZeroTimersThreadsNetwork;
    [Test]
    procedure ManifestVerifier_AcceptsStringAndObjectAbi;
    [Test]
    procedure QrCode_ProducesRealFinderPatternsAndVersionedMatrix;
    [Test]
    procedure UnifiedCashier_BlocksFreeApps_AndValidatesExternalUrls;
    [Test]
    procedure UnifiedCashier_MultiSelectCart_BundleHint_PollResume_AndShowcasePng;
    [Test]
    procedure UnifiedCashier_TicketRedeem_WebHandoff_AndOfflineFallback;
    [Test]
    procedure UnifiedCoffee_Presets_CustomBounds_QrPoll_AndZeroEntitlementSideEffects;
    [Test]
    procedure UnifiedCoffee_OfflineFallback_SafeWebUrl_AndProviderGate;
    [Test]
    procedure UnifiedCoffee_Default1680_And_MultiDpiLayoutZeroClip;
    [Test]
    procedure UnifiedCashier_DpiScaling_NoOverlap_AndHostSanitization;
    [Test]
    procedure PluginManagerPanel_DpiScaling_NoOverlap_AndShowcasePng;
  end;

implementation

procedure TL1FoundationTests.Setup;
begin
  FTempDir := TPath.Combine(TPath.GetTempPath, 'db_l1_test_' + FormatDateTime('yyyymmddhhnnsszzz', Now));
  TDirectory.CreateDirectory(FTempDir);
  SetDeepKitPortableOverrideForTest(True, TPath.Combine(FTempDir, 'data'));
end;

procedure TL1FoundationTests.TearDown;
begin
  ClearDeepKitPortableOverrideForTest;
  if TDirectory.Exists(FTempDir) then
    try TDirectory.Delete(FTempDir, True); except end;
end;

procedure TL1FoundationTests.PortableFlag_AndDualAnchorRecovery;
var
  AnchorDir: string;
  R: TPortableAnchorRead;
begin
  Assert.IsTrue(IsDeepKitPortableMode);
  AnchorDir := ResolveDeepKitAppDataDir('duerun');
  Assert.IsTrue(Pos(TPath.Combine(FTempDir, 'data'), AnchorDir) = 1);

  R := ReadPortableDualAnchor(AnchorDir);
  Assert.IsFalse(R.Valid);
  Assert.IsTrue(R.NeedsOnlineCalibration);

  Assert.IsTrue(WritePortableDualAnchor(AnchorDir, 7, 1700000100));
  TFile.Delete(TPath.Combine(AnchorDir, 'anchor_a.dat'));
  R := ReadPortableDualAnchor(AnchorDir);
  Assert.IsTrue(R.Valid);
  Assert.IsTrue(R.UsedBackupFallback);
  Assert.AreEqual<Int64>(7, R.HighestGeneration);
end;

procedure TL1FoundationTests.Sanitizer_BlocksFullwidthPhonesPathsSecretsAndOverflow;
var
  Dict: TLocalSensitiveWordDict;
  S: TSanitizeResult;
  OutJson, Err: string;
begin
  Dict := TLocalSensitiveWordDict.Create;
  try
    Dict.AddWord('某保密客户');
    Assert.IsTrue(ContainsSensitiveData('电话 +86 138 0013 8000'));
    Assert.IsTrue(ContainsSensitiveData('全角１３８００１３８０００'));
    Assert.IsTrue(ContainsSensitiveData('路径 C:\Users\Alice\Desktop\a.xlsx'));
    Assert.IsTrue(ContainsSensitiveData('路径 /home/alice/secret.txt'));
    Assert.IsTrue(ContainsSensitiveData('密钥 sk-proj1234567890abcdefghij'));
    Assert.IsTrue(ContainsSensitiveData('邮箱 boss@example.com'));
    Assert.IsTrue(ContainsSensitiveData('客户：某保密客户', Dict));

    S := ScanAndRedactText(StringOfChar('a', PRIVACY_MAX_SCAN_LEN + 1));
    Assert.AreEqual('input_too_long', S.BlockedReason);
    Assert.IsFalse(TSanitizeResult.IsSafe(S));

    S := ScanAndRedactText('abc'#0'def');
    Assert.AreEqual('binary_control_char', S.BlockedReason);

    Assert.IsFalse(BuildSanitizedPoolTemplateJson('duerun', 'schedule_recipe',
      '联系13800138000', 'scene', 'summary', nil, Dict, OutJson, Err));
    Assert.IsTrue(BuildSanitizedPoolTemplateJson('duerun', 'schedule_recipe',
      '工作日晨检模板', 'office', '每早九点本地检查目录', ['daily'], Dict, OutJson, Err));
  finally
    Dict.Free;
  end;
end;

procedure TL1FoundationTests.LocalLedger_SeedExcludedFromCountButExportable_OrphanAdopted;
var
  VDir, SeedPath, OrphanPath, JsonOut: string;
  Ledger: TLocalAssetLedger;
  E: TVaultAssetEntry;
begin
  VDir := TPath.Combine(FTempDir, 'vault');
  TDirectory.CreateDirectory(VDir);
  SeedPath := TPath.Combine(VDir, 'seed1.json');
  TFile.WriteAllText(SeedPath, '{"hello":"seed"}', TEncoding.UTF8);

  Ledger := TLocalAssetLedger.Create(VDir);
  try
    E := Default(TVaultAssetEntry);
    E.ObjectKey := 'seed-1'; E.Kind := akScheduleRecipe; E.Title := '示例配方';
    E.AppId := 'duerun'; E.LocalFilePath := SeedPath; E.IsSeed := True;
    Ledger.UpsertAsset(E);
    Assert.AreEqual(0, Ledger.OwnedAssetCount);
    Assert.IsTrue(Ledger.ExportPlaintextJson('seed-1', JsonOut));
    Assert.IsTrue(Pos('seed', JsonOut) > 0);

    E.ObjectKey := 'user-1'; E.IsSeed := False; E.Title := '我的晨检';
    Ledger.UpsertAsset(E);
    Assert.AreEqual(1, Ledger.OwnedAssetCount);
    Assert.AreEqual('已在深工坊妥善保管 1 份家当', Ledger.SummaryBadgeText);

    OrphanPath := TPath.Combine(VDir, 'note-conflict-20261229.json');
    TFile.WriteAllText(OrphanPath, '{"orphan":true}', TEncoding.UTF8);
    Assert.AreEqual(1, Ledger.AdoptOrphanConflictFiles);
    Assert.IsTrue(Ledger.TryGetByKey('note-conflict-20261229', E));
    Assert.AreEqual(assPendingConflictUpload, E.SyncState);
  finally
    Ledger.Free;
  end;
end;

procedure TL1FoundationTests.CryptoSync_53CharRecoveryCode_BitFlipAndPadBitRejected;
var
  Key32, Decoded, Dummy: TBytes;
  Code, Compact, Flipped, PadBad, Err: string;
  LastIdx: Integer;
begin
  Assert.IsTrue(VaultGenerateKey32(Key32, Err), Err);
  Assert.AreEqual<Integer>(32, Length(Key32));
  Assert.IsTrue(VaultEncodeRecoveryCode(Key32, Code, Err, False), Err);
  Assert.IsTrue(Code.StartsWith(VAULT_RECOVERY_PREFIX));
  Compact := Copy(Code, Length(VAULT_RECOVERY_PREFIX) + 1, MaxInt);
  Assert.AreEqual<Integer>(53, Length(Compact), '33B -> exact 53 unpadded Base32 chars');

  Assert.IsTrue(VaultDecodeRecoveryCode(Code, Decoded, Err), Err);
  Assert.IsTrue(CompareMem(@Key32[0], @Decoded[0], 32));

  // Flip 1 character -> CRC-8 must reject!
  Flipped := Compact;
  if Flipped[5] = 'A' then Flipped[5] := 'B' else Flipped[5] := 'A';
  Assert.IsFalse(VaultDecodeRecoveryCode(VAULT_RECOVERY_PREFIX + Flipped, Dummy, Err));

  // Force trailing 1 padding bit to 1 -> strict Base32 check must reject!
  PadBad := Compact;
  LastIdx := Pos(PadBad[53], 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567') - 1;
  PadBad[53] := 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567'[(LastIdx xor 1) + 1];
  Assert.IsFalse(VaultDecodeRecoveryCode(VAULT_RECOVERY_PREFIX + PadBad, Dummy, Err));
end;

procedure TL1FoundationTests.CryptoSync_AesGcmRoundTrip_And409CrashBarrier;
var
  Key32, Plain, Aad, Cipher, Dec, ServerPlain, ServerCipher: TBytes;
  VDir, PrimaryPath, Err: string;
  Ledger: TLocalAssetLedger;
  Out1, Out2: TVaultSyncOutcome;
  E: TVaultAssetEntry;
begin
  Assert.IsTrue(VaultGenerateKey32(Key32, Err));
  Plain := TEncoding.UTF8.GetBytes('{"local":"draft-v2"}');
  ServerPlain := TEncoding.UTF8.GetBytes('{"server":"latest-v2"}');
  Aad := TEncoding.UTF8.GetBytes('doc-1|schedule_recipe|');
  Assert.IsTrue(VaultAes256GcmEncrypt(Key32, Plain, Aad, Cipher, Err));
  Assert.IsTrue(VaultAes256GcmDecrypt(Key32, Cipher, Aad, Dec, Err));
  Assert.AreEqual('{"local":"draft-v2"}', TEncoding.UTF8.GetString(Dec));
  // Tamper 1 byte -> GCM auth tag rejects!
  Cipher[High(Cipher)] := Cipher[High(Cipher)] xor $FF;
  Assert.IsFalse(VaultAes256GcmDecrypt(Key32, Cipher, Aad, Dec, Err));

  Assert.IsTrue(VaultAes256GcmEncrypt(Key32, ServerPlain, Aad, ServerCipher, Err));
  VDir := TPath.Combine(FTempDir, 'v409');
  TDirectory.CreateDirectory(VDir);
  PrimaryPath := TPath.Combine(VDir, 'doc-1.json');
  TFile.WriteAllBytes(PrimaryPath, Plain);
  Ledger := TLocalAssetLedger.Create(VDir);
  try
    E := Default(TVaultAssetEntry);
    E.ObjectKey := 'doc-1'; E.LocalFilePath := PrimaryPath; E.SyncState := assDirty;
    Ledger.UpsertAsset(E);

    // Crash after conflict file created -> primary untouched!
    Out1 := VaultSyncUploadWith409Barrier(Ledger, 'doc-1', 'schedule_recipe', '', PrimaryPath, Key32, 1,
      function(const AObjectKey: string; AExpectedVer: Int64; const AAssetKind, ATeamScope: string;
        const ACiphertext: TBytes; const ACipherSha256: string): TVaultUploadResponse
      begin
        Result := Default(TVaultUploadResponse);
        Result.HttpStatus := 409;
        Result.ServerCurrentVer := 2;
        Result.ServerCiphertext := ServerCipher;
      end,
      cpAfterConflictFile);
    Assert.IsTrue(Out1.ConflictHandled);
    Assert.IsTrue(TFile.Exists(Out1.ConflictFilePath));
    Assert.AreEqual('{"local":"draft-v2"}', TFile.ReadAllText(PrimaryPath, TEncoding.UTF8));

    // Full 4-step 409 barrier succeeds -> primary has server version, conflict copy preserved & uploaded!
    Out2 := VaultSyncUploadWith409Barrier(Ledger, 'doc-1', 'schedule_recipe', '', PrimaryPath, Key32, 1,
      function(const AObjectKey: string; AExpectedVer: Int64; const AAssetKind, ATeamScope: string;
        const ACiphertext: TBytes; const ACipherSha256: string): TVaultUploadResponse
      begin
        Result := Default(TVaultUploadResponse);
        if AAssetKind = 'conflict_copy' then
        begin
          Result.HttpStatus := 200; Result.NewVer := 1;
        end
        else
        begin
          Result.HttpStatus := 409; Result.ServerCurrentVer := 2; Result.ServerCiphertext := ServerCipher;
        end;
      end,
      cpNone);
    Assert.IsTrue(Out2.Ok);
    Assert.AreEqual('{"server":"latest-v2"}', TFile.ReadAllText(PrimaryPath, TEncoding.UTF8));
  finally
    Ledger.Free;
  end;
end;

procedure TL1FoundationTests.CryptoSync_QuotaFull507_MarksHonestPendingState;
var
  Key32: TBytes;
  VDir, P, Err: string;
  Ledger: TLocalAssetLedger;
  E: TVaultAssetEntry;
  OutRes: TVaultSyncOutcome;
begin
  Assert.IsTrue(VaultGenerateKey32(Key32, Err));
  VDir := TPath.Combine(FTempDir, 'v507');
  TDirectory.CreateDirectory(VDir);
  P := TPath.Combine(VDir, 'item.json');
  TFile.WriteAllText(P, '{"k":"v"}', TEncoding.UTF8);
  Ledger := TLocalAssetLedger.Create(VDir);
  try
    E := Default(TVaultAssetEntry); E.ObjectKey := 'item'; E.LocalFilePath := P;
    Ledger.UpsertAsset(E);
    OutRes := VaultSyncUploadWith409Barrier(Ledger, 'item', 'schedule_recipe', '', P, Key32, 0,
      function(const AObjectKey: string; AExpectedVer: Int64; const AAssetKind, ATeamScope: string;
        const ACiphertext: TBytes; const ACipherSha256: string): TVaultUploadResponse
      begin
        Result := Default(TVaultUploadResponse);
        Result.HttpStatus := 507;
      end);
    Assert.IsFalse(OutRes.Ok);
    Assert.IsTrue(OutRes.QuotaFullPending);
    Assert.IsTrue(Ledger.TryGetByKey('item', E));
    Assert.AreEqual(assPendingQuotaConflict, E.SyncState);
  finally
    Ledger.Free;
  end;
end;

procedure TL1FoundationTests.CommerceClient_LoyaltyAndOfflineSyntaxAndGraceExpiry;
var
  AppId, ExpAt, Err: string;
begin
  Assert.AreEqual('首款原价', TFoundationCommerceClient.PlainChineseLoyaltyBadge(0));
  Assert.AreEqual('老客第 2 款 7 折', TFoundationCommerceClient.PlainChineseLoyaltyBadge(1));
  Assert.AreEqual('老客第 3 款 6 折', TFoundationCommerceClient.PlainChineseLoyaltyBadge(2));
  Assert.AreEqual('老客第 4 款 5 折', TFoundationCommerceClient.PlainChineseLoyaltyBadge(3));
  Assert.AreEqual('老客第 5 款起 4 折封顶', TFoundationCommerceClient.PlainChineseLoyaltyBadge(4));
  Assert.AreEqual(2000, TFoundationCommerceClient.GentleBackoffMs(1));
  Assert.AreEqual(5000, TFoundationCommerceClient.GentleBackoffMs(5));
  Assert.IsFalse(TFoundationCommerceClient.ValidateOfflineCodeEnvelopeSyntax('BAD', AppId, ExpAt, Err));
  Assert.IsTrue(TFoundationCommerceClient.IsGraceExpiredReadOnly('2020-01-01T00:00:00Z', EncodeDateTime(2026, 12, 29, 0, 0, 0, 0)));
end;

procedure TL1FoundationTests.SelfHealTips_AndTreasureCatalog_ParseCleanly;
var
  Tips: TArray<TSelfHealTip>;
  Catalog: TArray<THbTreasureCatalogItem>;
begin
  Tips := BuiltInSelfHealTips;
  Assert.AreEqual<Integer>(5, Length(Tips));
  Catalog := BuiltInTreasureCatalog;
  Assert.IsTrue(Length(Catalog) >= 5);
  Assert.IsTrue(ParseSelfHealTipsPackJson(
    '{"tips":[{"tip_id":"tip_proxy_check","title":"代理提示","step1":"1. 检查","step2":"2. 重试","action_label":"重试"}]}', Tips));
  Assert.AreEqual<Integer>(1, Length(Tips));
  Assert.IsTrue(ParseTreasureCatalogJson(
    '{"items":[{"app_id":"duerun","display_name":"DueRun 准点办","tag_line":"定时助手"}]}', Catalog));
  Assert.AreEqual<Integer>(1, Length(Catalog));
end;

procedure TL1FoundationTests.FunnelTelemetry_ShortCircuitsToZeroTimersThreadsNetwork;
var
  Cfg: TFunnelTelemetryConfig;
  T: TFunnelTelemetryClient;
  Sent: Integer;
begin
  Sent := 0;
  Cfg := Default(TFunnelTelemetryConfig);
  Cfg.AppId := 'duerun'; Cfg.AppEdition := '1.2.0';
  Cfg.EndpointUrl := 'https://deepkit.top/dk/foundation/funnel/batch';
  Cfg.TelemetryEnabled := True; Cfg.IsOnline := True; Cfg.PureToolMode := True;
  Cfg.PostJson := function(const AUrl, AJsonBody: string): Boolean begin Inc(Sent); Result := True; end;

  T := TFunnelTelemetryClient.Create(Cfg);
  try
    Assert.IsTrue(T.IsShortCircuited);
    Assert.AreEqual(0, T.TimerCount);
    Assert.AreEqual(0, T.ThreadCount);
    T.RecordStep(fmStep1OpenTemplateOrSelfTest, False, 1);
    Assert.AreEqual(0, T.PendingTotalCount);
    Assert.IsFalse(T.TryFlushIfDue(Now, True));
    Assert.AreEqual(0, Sent);

    // Enable online non-pure-tool -> ignores seed, batches real integer counts!
    T.SetPureToolMode(False);
    T.RecordStep(fmStep2FirstResult, True, 5);
    Assert.AreEqual(0, T.PendingTotalCount);
    T.RecordStep(fmStep2FirstResult, False, 2);
    Assert.AreEqual(2, T.PendingTotalCount);
    Assert.IsTrue(T.TryFlushIfDue(Now, True));
    Assert.AreEqual(1, Sent);
  finally
    T.Free;
  end;
end;

procedure TL1FoundationTests.ManifestVerifier_AcceptsStringAndObjectAbi;
var
  V: TManifestVerifier;
  Meta: TManifestMetadata;
  Raised: Boolean;
begin
  V := TManifestVerifier.Create;
  try
    // Safe-fail when no trusted key injected (confirms verifier initializes cleanly).
    Assert.IsFalse(V.HasTrustedKeys);
    Meta := Default(TManifestMetadata);
    Raised := False;
    try
      V.VerifyManifest('{"abi":"1.2"}', 1, TManifestVerifier.CurrentUtcTime, False, Meta);
    except
      on E: EManifestVerificationError do
        Raised := True;
    end;
    Assert.IsTrue(Raised, 'Expected EManifestVerificationError when no trusted keys configured');
  finally
    V.Free;
  end;
end;

type
  TMockCashierTransport = class(TInterfacedObject, IFoundationHttpTransport)
  public
    PollStatus: string;
    OfflineMode: Boolean;
    CheckoutCalls: Integer;
    PollCalls: Integer;
    RedeemCalls: Integer;
    HandoffCalls: Integer;
    DonateCreateCalls: Integer;
    DonatePollCalls: Integer;
    LastCheckoutBody: string;
    LastDonateBearer: string;
    LastDonateBody: string;
    DonateStatus: string;
    AlipayEnabled: Boolean;
    constructor Create;
    function Execute(const AMethod, AUrl, ABearerToken, ABodyJson: string;
      const AIdempotencyKey: string = ''): TFoundationHttpResult;
  end;

constructor TMockCashierTransport.Create;
begin
  inherited Create;
  PollStatus := 'pending';
  DonateStatus := 'pending';
  AlipayEnabled := False;
  OfflineMode := False;
end;

function TMockCashierTransport.Execute(const AMethod, AUrl, ABearerToken,
  ABodyJson, AIdempotencyKey: string): TFoundationHttpResult;
begin
  Result := Default(TFoundationHttpResult);
  if OfflineMode then
  begin
    Result.StatusCode := 0;
    Result.ErrorMessage := 'network offline';
  end
  else if Pos('/dk/auth/login', AUrl) > 0 then
  begin
    Result.StatusCode := 200;
    Result.Body := '{"access_token":"tok_anon_1","user_id":"usr_1"}';
  end
  else if Pos('/dk/foundation/cashier/catalog', AUrl) > 0 then
  begin
    Result.StatusCode := 200;
    Result.Body :=
      '{"host_app_id":"deeplaunch","cashier_enabled":true,"free_forever":false,' +
      '"min_checkout_minor":100,"manual_invoice_min_minor":2000,' +
      '"expiry_honesty_promise":"不买或到期停续，本机已有资料、票样、文稿与基础导出永久免费可用，绝不锁死。",' +
      '"free_tier_honesty_note":"若只需单机基础功能，免费版已足够。",' +
      '"base_plans":[{"app_id":"deeplaunch","product_id":"deeplaunch_full_annual","name":"全功能年度版","description":"畅用高级插件","perks_note":"已免费内含 1 元高精度离线语音插件","amount_minor":6800,"duration_days":365,"recommended":true}],' +
      '"plugins_and_templates":[{"app_id":"deeplaunch","product_id":"deeplaunch_micro_plugin_base","name":"通用小插件","description":"","perks_note":"","amount_minor":8,"requires_min_bundle":true},' +
      '{"app_id":"deeplaunch","product_id":"plugin_voice_input_offline","name":"高精度离线语音插件","description":"","perks_note":"年卡内含免单买","amount_minor":100,"requires_min_bundle":false}],' +
      '"cloud_sync_plans":[{"app_id":"deepbase_cloud","product_id":"cloud_personal_5g_annual","name":"个人工作金库 5 GB/年","description":"","perks_note":"","amount_minor":2900,"duration_days":365}],' +
      '"loyalty_status":{"prior_owned_apps_count":0,"matured_pool_apps_count":0,"discount_badge":"首款原价"},' +
      '"ticket_wallet":{"supported":true,"pool_name":"general_monthly","pool_label":"通用月票池","gift_days":10,"purchased_days":30,"total_days":40,"available_cards":0,"can_redeem_now":true,"campaign_day_hint":"每月 8/18/28 日转赠好友得 41 天"}}';
  end
  else if Pos('/dk/foundation/cashier/quote', AUrl) > 0 then
  begin
    Result.StatusCode := 200;
    if (Pos('deeplaunch_micro_plugin_base', ABodyJson) > 0) and
       (Pos('plugin_voice_input_offline', ABodyJson) = 0) and
       (Pos('deeplaunch_full_annual', ABodyJson) = 0) then
      Result.Body := '{"amount_minor":8,"list_amount_minor":8,"discount_minor":0,"prior_owned_apps_count":0,"discount_badge":"首款原价","below_min_checkout":true,"shortfall_minor":92,"min_checkout_hint":"还差 0.92 元，可顺手勾选 1 元语音插件凑单"}'
    else
      Result.Body := '{"amount_minor":108,"list_amount_minor":108,"discount_minor":0,"prior_owned_apps_count":0,"discount_badge":"首款原价","below_min_checkout":false,"shortfall_minor":0,"min_checkout_hint":""}';
  end
  else if Pos('/dk/foundation/cashier/checkout', AUrl) > 0 then
  begin
    Inc(CheckoutCalls);
    LastCheckoutBody := ABodyJson;
    Result.StatusCode := 200;
    Result.Body := '{"order_id":"ord_t1","out_trade_no":"DKT1","provider":"wechat_pay","amount_minor":108,"discount_badge":"首款原价","qr_code_data":"weixin://wxpay/bizpayurl?pr=TEST12345","pay_url":"https://deepkit.top/pay/t1","retry_after_s":2}';
  end
  else if Pos('/dk/foundation/cashier/orders/', AUrl) > 0 then
  begin
    Inc(PollCalls);
    Result.StatusCode := 200;
    if PollStatus = 'paid' then
      Result.Body := '{"order_id":"ord_t1","status":"paid","app_id":"deeplaunch","code":"DK1.e30","envelopes_by_app":{"deeplaunch":{"code":"DK1.e30"}},"message":"已到账"}'
    else
      Result.Body := '{"order_id":"ord_t1","status":"pending","retry_after_s":2,"message":"支付核实中"}';
  end
  else if Pos('/dk/foundation/cashier/tickets/redeem', AUrl) > 0 then
  begin
    Inc(RedeemCalls);
    Result.StatusCode := 200;
    Result.Body := '{"ok":true,"app_id":"deeplaunch","pool_name":"general_monthly","code":"DK1.e30","message":"已兑换 30 天","wallet":{"total_days":10,"available_cards":0}}';
  end
  else if Pos('/dk/foundation/cashier/web-handoff', AUrl) > 0 then
  begin
    Inc(HandoffCalls);
    Result.StatusCode := 200;
    Result.Body := '{"handoff_token":"hnd_abc12345678901234567890","handoff_url":"https://deepkit.top/cashier?handoff=hnd_abc12345678901234567890&intent=invoice","expires_in":300,"intent":"invoice"}';
  end
  else if Pos('/dk/donate/config', AUrl) > 0 then
  begin
    Result.StatusCode := 200;
    Result.Body :=
      '{"policy_id":"matrix.coffee_donation_v1","title":"请开发人员喝一杯咖啡","currency":"CNY",' +
      '"preset_amounts_minor":[98,498,1680,4980,9800,19800,49800],' +
      '"allow_custom_amount":true,"min_minor":98,"max_minor":999900,' +
      '"selectable_apps":["deepinput","deeplaunch","deepsync","deepmovec"],' +
      '"default_target":"deep_team","default_target_label":"Deep 全家桶团队",' +
      '"selected_target":"deeplaunch","url_template":"https://deepkit.top/coffee?app={app_id}"}';
  end
  else if Pos('/dk/commerce/payments/providers', AUrl) > 0 then
  begin
    Result.StatusCode := 200;
    if AlipayEnabled then
      Result.Body := '{"providers":{"wechat_pay":{"enabled":true,"status":"ready"},"alipay":{"enabled":true,"status":"ready"}}}'
    else
      Result.Body := '{"providers":{"wechat_pay":{"enabled":true,"status":"ready"},"alipay":{"enabled":false,"status":"unconfigured"}}}';
  end
  else if (Pos('/dk/donate/orders', AUrl) > 0) and SameText(AMethod, 'POST') then
  begin
    Inc(DonateCreateCalls);
    LastDonateBearer := ABearerToken;
    LastDonateBody := ABodyJson;
    Result.StatusCode := 200;
    Result.Body :=
      '{"success":true,"donation_id":"dn_t1","out_trade_no":"DKDN1","amount_minor":1234,' +
      '"qr_code_data":"weixin://wxpay/bizpayurl?pr=COFFEE12345","pay_url":"https://deepkit.top/coffee/pay/dn_t1",' +
      '"donation":{"donation_id":"dn_t1","target_app_id":"deeplaunch","is_custom_amount":true,"status":"pending"}}';
  end
  else if (Pos('/dk/donate/orders/', AUrl) > 0) and SameText(AMethod, 'GET') then
  begin
    Inc(DonatePollCalls);
    Result.StatusCode := 200;
    Result.Body := '{"donation_id":"dn_t1","status":"' + DonateStatus + '","amount_minor":1234,"paid_at":""}';
  end
  else
    Result.StatusCode := 404;
end;

procedure TL1FoundationTests.QrCode_ProducesRealFinderPatternsAndVersionedMatrix;
var
  M: TQrMatrix;
begin
  M := EncodeQrMatrix('weixin://wxpay/bizpayurl?pr=DEEPLAUNCH123');
  Assert.IsTrue(M.Size >= 21, 'QR matrix must be at least Version 1 (21x21)');
  Assert.AreEqual(0, (M.Size - 17) mod 4, 'QR size must match 17 + 4*version');
  Assert.IsTrue(M.At(0, 0) and M.At(6, 0) and M.At(0, 6) and M.At(6, 6) and M.At(3, 3),
    'Top-left finder pattern missing');
  Assert.IsFalse(M.At(1, 1) or M.At(5, 5), 'Top-left finder white ring missing');
  Assert.IsTrue(M.At(M.Size - 1, 0) and M.At(M.Size - 7, 6) and M.At(M.Size - 4, 3),
    'Top-right finder pattern missing');
  Assert.IsTrue(M.At(0, M.Size - 1) and M.At(6, M.Size - 7) and M.At(3, M.Size - 4),
    'Bottom-left finder pattern missing');
end;

procedure TL1FoundationTests.UnifiedCashier_BlocksFreeApps_AndValidatesExternalUrls;
var
  Cfg: THostCashierConfig;
begin
  Assert.IsTrue(TFoundationCommerceClient.IsFreeForeverAppId('deepinput'));
  Assert.IsTrue(TFoundationCommerceClient.IsFreeForeverAppId('deepmovec'));
  Assert.IsFalse(TFoundationCommerceClient.IsFreeForeverAppId('deeplaunch'));
  Assert.IsTrue(TFoundationCommerceClient.IsSafeCashierExternalUrl('https://deepkit.top/cashier?handoff=1'));
  Assert.IsFalse(TFoundationCommerceClient.IsSafeCashierExternalUrl('javascript:alert(1)'));
  Assert.IsFalse(TFoundationCommerceClient.IsSafeCashierExternalUrl('file:///C:/Windows/win.ini'));
  Assert.IsFalse(TFoundationCommerceClient.IsSafeCashierExternalUrl('http://evil.example/pay'));

  Cfg := Default(THostCashierConfig);
  Cfg.HostAppId := 'deepinput';
  Cfg.SuppressExternalBrowser := True;
  Assert.IsFalse(TLicenseAuthDialog.ExecuteHostCashier(nil, Cfg),
    'Free-forever app must fail-closed and never open cashier dialog');
end;

procedure TL1FoundationTests.UnifiedCashier_MultiSelectCart_BundleHint_PollResume_AndShowcasePng;
var
  Mock: TMockCashierTransport;
  Cfg: THostCashierConfig;
  Dlg: TLicenseAuthDialog;
  AppliedCode, PngPath: string;
  Pending: TPendingCashierOrder;
begin
  Mock := TMockCashierTransport.Create;
  AppliedCode := '';
  Cfg := Default(THostCashierConfig);
  Cfg.HostAppId := 'deeplaunch';
  Cfg.HostDisplayName := 'DeepLaunch 深启';
  Cfg.BaseUrl := 'https://deepkit.top';
  Cfg.DeviceId := 'dev-l1-test';
  Cfg.DeviceFingerprint := 'fp-l1-test-0001';
  Cfg.HighlightProductId := 'deeplaunch_micro_plugin_base';
  Cfg.SuppressExternalBrowser := True;
  Cfg.Transport := Mock;
  Cfg.OnApplySignedEnvelope := function(const ADk1OrJson: string; out AMessage: string): Boolean
    begin
      AppliedCode := ADk1OrJson;
      AMessage := '';
      Result := True;
    end;

  Dlg := TLicenseAuthDialog.Create(nil);
  try
    Dlg.ConfigureHostCashier(Cfg);
    Assert.IsTrue(Dlg.CurrentQuote.Ok);
    Assert.IsTrue(Dlg.CurrentQuote.BelowMinCheckout, '8-fen micro SKU must trigger below-min hint');
    Assert.AreEqual<Int64>(92, Dlg.CurrentQuote.ShortfallMinor);
    Assert.IsFalse(Dlg.TriggerCreateOrderForTest, 'Checkout below 1 RMB must be blocked');
    Assert.IsTrue(Pos('DeepSync', Dlg.CollectVisibleCaptions) = 0, 'Must never expose DeepSync branding');

    // Select voice plugin too -> reaches 108 minor, creates order, paints real QR, exports PNG.
    Cfg.HighlightProductId := 'plugin_voice_input_offline';
    Dlg.ConfigureHostCashier(Cfg);
    Assert.IsFalse(Dlg.CurrentQuote.BelowMinCheckout);
    Assert.IsTrue(Dlg.TriggerCreateOrderForTest);
    Assert.AreEqual(1, Mock.CheckoutCalls);
    Assert.IsTrue(Pos('"host_app_id":"deeplaunch"', Mock.LastCheckoutBody) > 0,
      'Checkout payload must carry host_app_id');
    Assert.IsTrue(TFoundationCommerceClient.LoadPendingOrderLocal('deeplaunch', Pending));
    Assert.AreEqual('ord_t1', Pending.OrderId);

    PngPath := TPath.Combine(FTempDir, 'cashier-showcase.png');
    Dlg.SaveShowcasePng(PngPath);
    Assert.IsTrue(TFile.Exists(PngPath));
    Assert.IsTrue(TFile.GetSize(PngPath) > 2000, 'Exported cashier PNG must be non-empty');
    Assert.IsTrue(Dlg.QrMatrixSize >= 21, 'QR box must render a real ISO/IEC 18004 matrix');

    // Read-only poll transitions pending -> paid, invokes callback, clears pending order.
    Assert.IsFalse(Dlg.TriggerPollOnceForTest);
    Mock.PollStatus := 'paid';
    Assert.IsTrue(Dlg.TriggerPollOnceForTest);
    Assert.AreEqual('DK1.e30', AppliedCode);
    Assert.IsFalse(TFoundationCommerceClient.LoadPendingOrderLocal('deeplaunch', Pending));
  finally
    Dlg.Free;
  end;
end;

procedure TL1FoundationTests.UnifiedCashier_TicketRedeem_WebHandoff_AndOfflineFallback;
const
  FakeValidDk1 =
    'DK1.eyJhcHBfaWQiOiJkZWVwbGF1bmNoIiwiZXhwaXJlc19hdCI6IjIwOTktMDEtMDFUMDA6MDA6MDBaIiwicGF5bG9hZCI6Int9Iiwic2lnbmF0dXJlIjoiZmFrZSJ9';
var
  Mock: TMockCashierTransport;
  Cfg: THostCashierConfig;
  Dlg: TLicenseAuthDialog;
  AppliedCount: Integer;
  Pending: TPendingCashierOrder;
begin
  Mock := TMockCashierTransport.Create;
  AppliedCount := 0;
  Cfg := Default(THostCashierConfig);
  Cfg.HostAppId := 'deeplaunch';
  Cfg.HostDisplayName := 'DeepLaunch 深启';
  Cfg.BaseUrl := 'https://deepkit.top';
  Cfg.DeviceId := 'dev-l1-2';
  Cfg.DeviceFingerprint := 'fp-l1-test-0002';
  Cfg.HighlightProductId := 'plugin_voice_input_offline';
  Cfg.SuppressExternalBrowser := True;
  Cfg.Transport := Mock;
  Cfg.OfflineReferenceSkus := [
    TCashierCatalogSku.Create('deeplaunch', 'deeplaunch_full_annual', '全功能年度版', '离线参考', '', 'base', 6800, 365, True)
  ];

  Dlg := TLicenseAuthDialog.Create(nil);
  try
    // Fail-closed: without OnApplySignedEnvelope, never save unverified DK1 or clear pending order.
    Cfg.OnApplySignedEnvelope := nil;
    Dlg.ConfigureHostCashier(Cfg);
    Assert.IsTrue(Dlg.TriggerCreateOrderForTest);
    Assert.IsFalse(Dlg.TriggerOfflineActivateForTest('DK1.e30'));
    Assert.IsFalse(Dlg.TriggerOfflineActivateForTest(FakeValidDk1));
    Assert.AreEqual('', TFoundationCommerceClient.LoadOfflineCodeLocal('deeplaunch'));
    Mock.PollStatus := 'paid';
    Assert.IsFalse(Dlg.TriggerPollOnceForTest, 'Paid poll must fail closed when verifier callback is nil');
    Assert.AreEqual('', TFoundationCommerceClient.LoadOfflineCodeLocal('deeplaunch'));
    Assert.IsTrue(TFoundationCommerceClient.LoadPendingOrderLocal('deeplaunch', Pending),
      'Pending order must stay intact when envelope verification fails closed');
    TFoundationCommerceClient.ClearPendingOrderLocal('deeplaunch');
    Mock.PollStatus := 'pending';

    Cfg.OnApplySignedEnvelope := function(const ADk1OrJson: string; out AMessage: string): Boolean
      begin
        Inc(AppliedCount);
        AMessage := '';
        Result := True;
      end;
    Dlg.ConfigureHostCashier(Cfg);
    Assert.IsTrue(Dlg.TriggerTicketRedeemForTest);
    Assert.AreEqual(1, Mock.RedeemCalls);
    Assert.AreEqual(1, AppliedCount);
    Assert.IsTrue(Dlg.TriggerWebHandoffForTest('invoice'));
    Assert.IsTrue(Dlg.LastWebHandoffUrl.StartsWith('https://deepkit.top/cashier?handoff='));

    Mock.OfflineMode := True;
    Dlg.ConfigureHostCashier(Cfg);
    Assert.IsTrue(Dlg.CurrentCatalog.IsOfflineFallback);
    Assert.AreEqual(1, Dlg.ActiveTabIndex, 'Offline mode must auto-switch to offline DK1 tab');
    Assert.IsFalse(Dlg.TriggerCreateOrderForTest, 'Offline mode must never create fake orders');
  finally
    Dlg.Free;
  end;
end;

procedure TL1FoundationTests.UnifiedCoffee_Presets_CustomBounds_QrPoll_AndZeroEntitlementSideEffects;
var
  Mock: TMockCashierTransport;
  Cfg: TCoffeeDonateDialogConfig;
  Dlg: TCoffeeDonateDialog;
  Captions, PngPath: string;
  Pending: TPendingCashierOrder;
begin
  // Ambient entry suppressed in pure tool mode and on DeepInput main UI.
  Assert.IsFalse(TFoundationCommerceClient.ShouldShowAmbientCoffeeEntry(True, 'deeplaunch'));
  Assert.IsFalse(TFoundationCommerceClient.ShouldShowAmbientCoffeeEntry(False, 'deepinput'));
  Assert.IsTrue(TFoundationCommerceClient.ShouldShowAmbientCoffeeEntry(False, 'deepmovec'));
  Cfg := Default(TCoffeeDonateDialogConfig);
  Cfg.HostAppId := 'deepinput';
  Cfg.IsAmbientTrigger := True;
  Cfg.SuppressExternalBrowser := True;
  Assert.IsFalse(TCoffeeDonateDialog.ExecuteCoffeeDonate(nil, Cfg),
    'Ambient coffee dialog must not pop up on DeepInput');

  Mock := TMockCashierTransport.Create;
  Cfg := Default(TCoffeeDonateDialogConfig);
  Cfg.HostAppId := 'deeplaunch';
  Cfg.HostDisplayName := 'DeepLaunch 深启';
  Cfg.BaseUrl := 'https://deepkit.top';
  Cfg.SuppressExternalBrowser := True;
  Cfg.Transport := Mock;

  Dlg := TCoffeeDonateDialog.Create(nil);
  try
    Dlg.ConfigureCoffeeDonate(Cfg);
    Captions := Dlg.CollectVisibleCaptions;
    Assert.IsTrue(Pos('请开发人员喝一杯咖啡', Captions) > 0);
    Assert.IsTrue(Pos('挂耳', Captions) > 0);
    Assert.IsTrue(Pos('美式', Captions) > 0);
    Assert.IsTrue(Pos('不产生软件权益', Captions) > 0);
    Assert.IsTrue(Pos('DeepLaunch 深启', Captions) > 0);

    // Custom bounds enforced fail-closed (0.98 ~ 9999.00).
    Dlg.SetCustomYuanForTest('0.50');
    Assert.IsFalse(Dlg.TriggerCreateDonationForTest, 'Amount < 0.98 must be rejected');
    Dlg.SetCustomYuanForTest('10000.00');
    Assert.IsFalse(Dlg.TriggerCreateDonationForTest, 'Amount > 9999 must be rejected');
    Assert.AreEqual(0, Mock.DonateCreateCalls);

    // Valid custom donation is anonymous, renders real QR, exports PNG, polls paid.
    Assert.IsTrue(Dlg.SetTargetAppForTest('deeplaunch'));
    Dlg.SetCustomYuanForTest('12.34');
    Dlg.SetNoteForTest('顺手好用，继续加油');
    Assert.IsTrue(Dlg.TriggerCreateDonationForTest);
    Assert.AreEqual(1, Mock.DonateCreateCalls);
    Assert.AreEqual('', Mock.LastDonateBearer, 'Coffee donation must stay anonymous');
    Assert.IsTrue(Pos('"target_app_id":"deeplaunch"', Mock.LastDonateBody) > 0);
    Assert.IsTrue(Pos('"amount_minor":1234', Mock.LastDonateBody) > 0);

    PngPath := TPath.Combine(FTempDir, 'coffee-showcase.png');
    Dlg.SaveShowcasePng(PngPath);
    Assert.IsTrue(TFile.Exists(PngPath));
    Assert.IsTrue(TFile.GetSize(PngPath) > 2000, 'Exported coffee PNG must be non-empty');
    Assert.IsTrue(Dlg.QrMatrixSize >= 21, 'Coffee QR box must render a real ISO/IEC 18004 matrix');

    Assert.IsFalse(Dlg.TriggerPollOnceForTest);
    Mock.DonateStatus := 'paid';
    Assert.IsTrue(Dlg.TriggerPollOnceForTest);
    Assert.IsTrue(Dlg.IsPaidThankYou);

    // Strict isolation: coffee donation never writes offline DK1 code or pending cashier order.
    Assert.AreEqual('', TFoundationCommerceClient.LoadOfflineCodeLocal('deeplaunch'));
    Assert.IsFalse(TFoundationCommerceClient.LoadPendingOrderLocal('deeplaunch', Pending));
  finally
    Dlg.Free;
  end;
end;

procedure TL1FoundationTests.UnifiedCoffee_OfflineFallback_SafeWebUrl_AndProviderGate;
var
  Mock: TMockCashierTransport;
  MockRef: IFoundationHttpTransport;
  Client: TFoundationCommerceClient;
  Cfg: TCoffeeDonateDialogConfig;
  DonateCfg: TCoffeeDonateConfig;
  OrdRes: TCoffeeDonateOrderInfo;
  Dlg: TCoffeeDonateDialog;
begin
  Mock := TMockCashierTransport.Create;
  MockRef := Mock;
  Mock.AlipayEnabled := False;
  Client := TFoundationCommerceClient.Create('https://deepkit.top', MockRef);
  try
    DonateCfg := Client.FetchCoffeeDonateConfig('deepmovec');
    Assert.IsTrue(DonateCfg.Ok);
    Assert.IsFalse(DonateCfg.AlipayEnabled);
    OrdRes := Client.CreateCoffeeDonationOrder('deepmovec', 'alipay', 498, '', DonateCfg);
    Assert.IsFalse(OrdRes.Ok, 'Unconfigured Alipay must fail closed');
  finally
    Client.Free;
  end;

  Cfg := Default(TCoffeeDonateDialogConfig);
  Cfg.HostAppId := 'deeplaunch';
  Cfg.BaseUrl := 'https://deepkit.top';
  Cfg.SuppressExternalBrowser := True;
  Cfg.Transport := MockRef;
  Dlg := TCoffeeDonateDialog.Create(nil);
  try
    Dlg.ConfigureCoffeeDonate(Cfg);
    Assert.IsTrue(Dlg.TriggerOpenWebCoffeeForTest);
    Assert.AreEqual('https://deepkit.top/coffee?app=deeplaunch', Dlg.LastWebCoffeeUrl);

    Mock.OfflineMode := True;
    Dlg.ConfigureCoffeeDonate(Cfg);
    Assert.IsTrue(Dlg.CurrentConfig.IsOfflineFallback);
    Assert.AreEqual<Integer>(7, Length(Dlg.CurrentConfig.PresetAmountsMinor));
    Assert.IsFalse(Dlg.TriggerCreateDonationForTest, 'Offline mode must never create fake donation');
  finally
    Dlg.Free;
  end;
end;

type
  TPollutedCatalogTransport = class(TInterfacedObject, IFoundationHttpTransport)
  public
    function Execute(const AMethod, AUrl, ABearerToken, ABodyJson: string;
      const AIdempotencyKey: string = ''): TFoundationHttpResult;
  end;

function TPollutedCatalogTransport.Execute(const AMethod, AUrl, ABearerToken,
  ABodyJson, AIdempotencyKey: string): TFoundationHttpResult;
begin
  Result := Default(TFoundationHttpResult);
  Result.StatusCode := 200;
  if Pos('/dk/auth/login', AUrl) > 0 then
    Result.Body := '{"access_token":"tok_polluted","user_id":"usr_p1"}'
  else if Pos('/dk/foundation/cashier/catalog', AUrl) > 0 then
    Result.Body :=
      '{"host_app_id":"deeplaunch","cashier_enabled":true,"free_forever":false,' +
      '"min_checkout_minor":100,"manual_invoice_min_minor":2000,' +
      '"expiry_honesty_promise":"不买或到期停续，已有论文、证据卡片绝不锁死。",' +
      '"free_tier_honesty_note":"若只需单机查稿与论文阅读，免费版已足够。",' +
      '"base_plans":[{"app_id":"deeplaunch","product_id":"deeplaunch_full_annual","name":"全功能年度版","description":"畅用高级插件","perks_note":"含 1 元高精度离线语音插件","amount_minor":6800,"duration_days":365,"recommended":true}],' +
      '"plugins_and_templates":[{"app_id":"deeplaunch","product_id":"plugin_voice_input_offline","name":"高精度离线语音插件","description":"离线识别","perks_note":"年卡内含免单买","amount_minor":100},' +
      '{"app_id":"deeprw","product_id":"plugin_deeprw_only","name":"论文润色插件","description":"DeepRW 专属","perks_note":"","amount_minor":2900,"policy_json":{"allowed_hosts":["deeprw"]}}],' +
      '"cloud_sync_plans":[{"app_id":"deeprw","product_id":"cloud_deeprw_10g_6m","name":"DeepRW 毕业季入门云同步 10 GB/半年","description":"毕业论文专属云盘","perks_note":"","amount_minor":1900,"duration_days":180,"policy_json":{"allowed_hosts":["deeprw"]}},' +
      '{"app_id":"duerun","product_id":"cloud_duerun_only","name":"准点办专属云盘","description":"","perks_note":"","amount_minor":2500,"duration_days":365,"policy_json":{"allowed_hosts":["duerun"]}},' +
      '{"app_id":"deepbase_cloud","product_id":"cloud_personal_5g_annual","name":"个人工作金库 5 GB/年","description":"跨机加密备份","perks_note":"","amount_minor":2900,"duration_days":365}],' +
      '"loyalty_status":{"prior_owned_apps_count":0,"matured_pool_apps_count":0,"discount_badge":"首款原价"},' +
      '"ticket_wallet":{"supported":false}}'
  else if Pos('/dk/foundation/cashier/quote', AUrl) > 0 then
    Result.Body := '{"amount_minor":6800,"list_amount_minor":6800,"discount_minor":0,"prior_owned_apps_count":0,"discount_badge":"首款原价","below_min_checkout":false,"shortfall_minor":0,"min_checkout_hint":""}'
  else
    Result.StatusCode := 404;
end;

procedure TL1FoundationTests.UnifiedCashier_DpiScaling_NoOverlap_AndHostSanitization;
const
  CDpis: array[0..3] of Integer = (96, 144, 192, 240);
var
  Cfg: THostCashierConfig;
  Dlg: TLicenseAuthDialog;
  Mock: IFoundationHttpTransport;
  Captions, Report, EvidDir, PngPath: string;
  I, LDpi: Integer;
begin
  EvidDir := TPath.Combine(ExtractFilePath(ParamStr(0)), 'evidence_ui');
  ForceDirectories(EvidDir);
  Mock := TPollutedCatalogTransport.Create;
  Cfg := Default(THostCashierConfig);
  Cfg.HostAppId := 'deeplaunch';
  Cfg.HostDisplayName := 'DeepLaunch 深启';
  Cfg.BaseUrl := 'https://deepkit.top';
  Cfg.DeviceId := 'dev-l1-dpi';
  Cfg.DeviceFingerprint := 'fp-l1-dpi-0001';
  Cfg.SuppressExternalBrowser := True;
  Cfg.Transport := Mock;

  Dlg := TLicenseAuthDialog.Create(nil);
  try
    Dlg.ConfigureHostCashier(Cfg);
    Assert.IsTrue(Dlg.CurrentCatalog.Ok);
    Assert.AreEqual<Integer>(1, Length(Dlg.CurrentCatalog.CloudSyncPlans),
      'Only generic cloud_personal_5g_annual should remain for deeplaunch');
    Assert.AreEqual('cloud_personal_5g_annual', Dlg.CurrentCatalog.CloudSyncPlans[0].ProductId);
    Assert.AreEqual<Integer>(1, Length(Dlg.CurrentCatalog.PluginsAndTemplates),
      'DeepRW-only plugin must be stripped for deeplaunch');
    Assert.AreEqual(TFoundationCommerceClient.DefaultExpiryHonestyPromise,
      Dlg.CurrentCatalog.ExpiryHonestyPromise, 'Polluted honesty promise must fall back to default');

    Captions := Dlg.CollectVisibleCaptions;
    Assert.IsTrue(Pos('DeepRW', Captions) = 0, 'Must never show DeepRW SKU in DeepLaunch cashier');
    Assert.IsTrue(Pos('毕业论文', Captions) = 0, 'Must never show 毕业论文 copy in DeepLaunch cashier');
    Assert.IsTrue(Pos('证据卡片', Captions) = 0, 'Must never show 证据卡片 copy in DeepLaunch cashier');
    Assert.IsTrue(Pos('查稿', Captions) = 0, 'Must never show 查稿 copy in DeepLaunch cashier');

    for I := 0 to High(CDpis) do
    begin
      LDpi := CDpis[I];
      Dlg.ApplyDpiForTest(LDpi);
      Assert.IsTrue(Dlg.VerifyRightPaneLayoutForTest(Report),
        Format('Cashier %ddpi layout failed: %s', [LDpi, Report]));
      PngPath := TPath.Combine(EvidDir, Format('cashier_%ddpi.png', [LDpi]));
      Dlg.SaveShowcasePng(PngPath);
      Assert.IsTrue(TFile.Exists(PngPath) and (TFile.GetSize(PngPath) > 2000),
        'Cashier showcase PNG must exist and be non-empty');
    end;
  finally
    Dlg.Free;
  end;
end;

type
  TShowcasePlugin = class(TDeepBasePluginBase, IDeepBasePluginUiMetaProvider)
  private
    FId: TGUID;
    FName: string;
    FDesc: string;
  protected
    function DoGetPluginInfo: TPluginInfo; override;
    function DoInitialize: Boolean; override;
  public
    constructor Create(const AId: TGUID; const AName, ADesc: string);
    function GetUiMetaJson: string;
  end;

constructor TShowcasePlugin.Create(const AId: TGUID; const AName, ADesc: string);
begin
  inherited Create;
  FId := AId;
  FName := AName;
  FDesc := ADesc;
end;

function TShowcasePlugin.DoGetPluginInfo: TPluginInfo;
begin
  Result := MakePluginInfo(FId, FName, '1.2.0', 'DeepKit', FDesc, [pcSettingsPage]);
end;

function TShowcasePlugin.DoInitialize: Boolean;
begin
  Result := True;
end;

function TShowcasePlugin.GetUiMetaJson: string;
begin
  Result :=
    '{"id":"' + GUIDToString(FId) + '","name":"' + FName + '","ui_protocol":"dbp-ui/1",' +
    '"commands":[{"id":"voice.toggle","title":"开始或停止语音输入","default_hotkey":"F2"}],' +
    '"settings":[{"key":"auto_stop_sec","label":"静音自动停止秒数","type":"text","default":"3"},' +
    '{"key":"model_channel","label":"识别引擎模式","type":"text","default":"local_sensevoice"}]}';
end;

procedure TL1FoundationTests.PluginManagerPanel_DpiScaling_NoOverlap_AndShowcasePng;
const
  CDpis: array[0..3] of Integer = (96, 144, 192, 240);
  CP1: TGUID = '{4C8E2F1A-7B63-4D52-9E0A-1F3B5D7C9A21}';
  CP2: TGUID = '{4C8E2F1A-7B63-4D52-9E0A-1F3B5D7C9A22}';
var
  LForm: TForm;
  LPanel: TPluginManagerPanel;
  LMgr: TDeepBasePluginManager;
  LHeights: array[0..3] of Integer;
  LReport, LEvidDir, LPng: string;
  I, LDpi: Integer;
begin
  LEvidDir := TPath.Combine(ExtractFilePath(ParamStr(0)), 'evidence_ui');
  ForceDirectories(LEvidDir);
  LMgr := TDeepBasePluginManager.Create(FTempDir, nil);
  LForm := TForm.CreateNew(nil);
  try
    LMgr.RegisterBuiltinPluginFactory(CP1,
      function: IDeepBasePlugin
      begin
        Result := TShowcasePlugin.Create(CP1, '离线语音输入',
          '通用高精离线语音插件，支持按快捷键一键录制并输入到任意前景窗口，无网可用。');
      end, True);
    LMgr.RegisterBuiltinPluginFactory(CP2,
      function: IDeepBasePlugin
      begin
        Result := TShowcasePlugin.Create(CP2, '云端加密备份',
          '按需加密同步本地重要配置与历史记录。');
      end, True);
    LMgr.LoadAllPlugins;

    LForm.BorderStyle := bsNone;
    LForm.Position := poDesigned;
    LForm.SetBounds(0, 0, 720, 480);
    LPanel := TPluginManagerPanel.Create(LForm);
    LPanel.Parent := LForm;
    LPanel.Align := alClient;
    LPanel.Bind(LMgr, nil);

    for I := 0 to High(CDpis) do
    begin
      LDpi := CDpis[I];
      LForm.SetBounds(0, 0, Min(1000, MulDiv(680, LDpi, 96)), Min(740, MulDiv(460, LDpi, 96)));
      LPanel.UpdateDpiMetrics(LDpi);
      LHeights[I] := LPanel.ListItemHeight;
      Assert.IsTrue(LPanel.VerifyDetailLayoutForTest(LReport),
        Format('PluginManagerPanel %ddpi layout failed: %s', [LDpi, LReport]));
      LPng := TPath.Combine(LEvidDir, Format('plugin_panel_%ddpi.png', [LDpi]));
      LPanel.SaveShowcasePng(LPng);
      Assert.IsTrue(TFile.Exists(LPng) and (TFile.GetSize(LPng) > 2000),
        'Plugin panel showcase PNG must exist and be non-empty');
    end;
    Assert.IsTrue((LHeights[0] < LHeights[1]) and (LHeights[1] < LHeights[2]) and (LHeights[2] < LHeights[3]),
      Format('ListItemHeight must strictly increase across DPIs: %d < %d < %d < %d',
        [LHeights[0], LHeights[1], LHeights[2], LHeights[3]]));
  finally
    LForm.Free;
    LMgr.Free;
  end;
end;

type
  TNo1680CoffeeTransport = class(TInterfacedObject, IFoundationHttpTransport)
  public
    function Execute(const AMethod, AUrl, ABearerToken, ABodyJson: string;
      const AIdempotencyKey: string = ''): TFoundationHttpResult;
  end;

function TNo1680CoffeeTransport.Execute(const AMethod, AUrl, ABearerToken,
  ABodyJson, AIdempotencyKey: string): TFoundationHttpResult;
begin
  Result := Default(TFoundationHttpResult);
  Result.StatusCode := 200;
  Result.Body :=
    '{"enabled":true,"title":"请开发人员喝一杯咖啡","default_target":"deep_team",' +
    '"default_target_label":"Deep 全家桶团队","preset_amounts_minor":[98,498,4980],' +
    '"allow_custom_amount":true,"min_minor":98,"max_minor":999900,' +
    '"selectable_apps":["deeplaunch"],"providers":{"wechat_pay":true,"alipay":false}}';
end;

procedure TL1FoundationTests.UnifiedCoffee_Default1680_And_MultiDpiLayoutZeroClip;
const
  CDpis: array[0..3] of Integer = (96, 144, 192, 240);
  CWorkW: array[0..3] of Integer = (1920, 2560, 3840, 3840);
  CWorkH: array[0..3] of Integer = (1040, 1400, 2100, 2100);
var
  Mock: TMockCashierTransport;
  MockRef, No1680Ref: IFoundationHttpTransport;
  Cfg: TCoffeeDonateDialogConfig;
  Dlg: TCoffeeDonateDialog;
  Captions, Report, EvidDir, PngPath: string;
  I, LDpi: Integer;
begin
  EvidDir := TPath.Combine(ExtractFilePath(ParamStr(0)), 'evidence_ui');
  ForceDirectories(EvidDir);

  Mock := TMockCashierTransport.Create;
  MockRef := Mock;
  Cfg := Default(TCoffeeDonateDialogConfig);
  Cfg.HostAppId := 'deeplaunch';
  Cfg.HostDisplayName := 'DeepLaunch 深启';
  Cfg.BaseUrl := 'https://deepkit.top';
  Cfg.SuppressExternalBrowser := True;
  Cfg.Transport := MockRef;

  Dlg := TCoffeeDonateDialog.Create(nil);
  try
    // Default amount before Configure must be 1680 (16.80 元 · 拿铁)
    Assert.AreEqual<Int64>(1680, Dlg.SelectedAmountMinor, 'Initial default must be 1680');
    Dlg.ConfigureCoffeeDonate(Cfg);
    Assert.AreEqual<Int64>(1680, Dlg.SelectedAmountMinor, 'Configured default must be 1680');
    Captions := Dlg.CollectVisibleCaptions;
    Assert.IsTrue(Pos('16.80 元', Captions) > 0, 'CTA and amount label must reflect 16.80 元');

    // Verify zero-clip & zero-overlap across 96 / 144 / 192 / 240 DPI in both collapsed and expanded states
    for I := 0 to High(CDpis) do
    begin
      LDpi := CDpis[I];
      Assert.IsTrue(Dlg.SelectPresetMinorForTest(1680));
      Dlg.ApplyDpiForTest(LDpi, CWorkW[I], CWorkH[I]);
      Assert.IsTrue(Dlg.ValidateLayoutNoClipForTest(Report),
        Format('Coffee collapsed %ddpi layout failed: %s', [LDpi, Report]));
      PngPath := TPath.Combine(EvidDir, Format('coffee_%ddpi_collapsed.png', [LDpi]));
      Dlg.SaveShowcasePng(PngPath);
      Assert.IsTrue(TFile.Exists(PngPath) and (TFile.GetSize(PngPath) > 2000),
        'Coffee collapsed showcase PNG must exist');

      Dlg.SetCustomYuanForTest('28.80');
      Dlg.ApplyDpiForTest(LDpi, CWorkW[I], CWorkH[I]);
      Assert.IsTrue(Dlg.ValidateLayoutNoClipForTest(Report),
        Format('Coffee expanded %ddpi layout failed: %s', [LDpi, Report]));
      PngPath := TPath.Combine(EvidDir, Format('coffee_%ddpi_expanded.png', [LDpi]));
      Dlg.SaveShowcasePng(PngPath);
      Assert.IsTrue(TFile.Exists(PngPath) and (TFile.GetSize(PngPath) > 2000),
        'Coffee expanded showcase PNG must exist');
    end;

    // Small-screen clamp check: 1366x728 @ 144 DPI must clamp height <= 92% workarea
    Dlg.SetCustomYuanForTest('18.80');
    Dlg.ApplyDpiForTest(144, 1366, 728);
    Assert.IsTrue(Dlg.Height <= MulDiv(728, 92, 100) + 4,
      Format('Small screen height must clamp <= 92%% workarea (got %d)', [Dlg.Height]));

    // Fallback when server omits 1680 from presets: must pick first available preset
    No1680Ref := TNo1680CoffeeTransport.Create;
    Cfg.Transport := No1680Ref;
    Cfg.DefaultAmountMinor := 0;
    Dlg.ConfigureCoffeeDonate(Cfg);
    Assert.AreEqual<Int64>(98, Dlg.SelectedAmountMinor,
      'When server omits 1680, dialog must fall back to first available preset');
  finally
    Dlg.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TL1FoundationTests);

end.
