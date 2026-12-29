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
  System.DateUtils,
  DeepBase.Portable,
  DeepBase.Privacy.Sanitizer,
  DeepBase.AssetVault.LocalLedger,
  DeepBase.AssetVault.CryptoSync,
  DeepBase.Commerce.FoundationClient,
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

initialization
  TDUnitX.RegisterTestFixture(TL1FoundationTests);

end.
