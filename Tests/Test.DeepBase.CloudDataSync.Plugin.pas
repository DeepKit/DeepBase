{ ============================================================================
  Test.DeepBase.CloudDataSync.Plugin - DUnitX Suite for Unified Cloud Sync

  Gate 0:
  1. 复用检查：参照 Tests/Test.DeepBase.DllPlugin.pas 与
     Tests/Test.DeepBase.PluginUI.pas；待 Lead 在 Phase 2 统一登记入 Tests/DeepBaseTests.dpr。
  2. 不复用理由：需集中覆盖统一云同步插件（WO §四.2）全部正例与反例故障，
     包含十进制 11 档配额、路径/配置/预签名边界、两级密钥信封、离组换代免重传、
     409 冲突双留、P2P 撤权与坏块回退、声明式界面卡严格解析及签名 DLL 停用解锁。
  3. 落位：DeepBase/Tests/Test.DeepBase.CloudDataSync.Plugin.pas（Layout Tests/）。
  ============================================================================ }

unit Test.DeepBase.CloudDataSync.Plugin;

interface

uses
  DUnitX.TestFramework,
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.JSON,
  System.Hash,
  System.DateUtils,
  System.Generics.Collections,
  DeepBase.Plugin,
  DeepBase.Plugin.UI.Types,
  DeepBase.Plugin.OfficialKeys,
  DeepBase.PluginManager,
  DeepBase.PluginManager.Context,
  DeepBase.Plugins.Verifier,
  DeepBase.CloudDataSync.Types,
  DeepBase.AssetVault.LocalLedger,
  DeepBase.AssetVault.CryptoSync,
  DeepBase.CloudDataSync.GroupCrypto,
  DeepBase.CloudDataSync.Pipeline,
  DeepBase.VCL.CloudDataSync.Cards;

type
  [TestFixture]
  TCloudDataSyncPluginTests = class
  private
    FTempRoot: string;
    function MakeTestRecoveryCode: string;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure Test_Types_11Tiers_DecimalGB_MonotonicPrices_And_HostIsolation;
    [Test]
    procedure Test_Types_GracePackPlan_No20GbCap_And_UpgradeHints;
    [Test]
    procedure Test_Types_PathSafety_AdsTraversal_ConfigNamespace_And_PresignTtl;
    [Test]
    procedure Test_Types_ZeroBrandLeak_AcrossNoticesAndUiCards;
    [Test]
    procedure Test_GroupCrypto_TwoLevelEnvelope_EpochRotation_ZeroReencrypt;
    [Test]
    procedure Test_GroupCrypto_PinRejected_And_RequiresTwoAdminRecoveryKeys;
    [Test]
    procedure Test_GroupCrypto_MemberTrash_SingleAdmin14DayUndo_BurstFreeze;
    [Test]
    procedure Test_GroupCrypto_TwoAdminConfirm_RejectsSameAdminTwice;
    [Test]
    procedure Test_Pipeline_SnapshotCallback_ChunkDedup_And_DormantGuard;
    [Test]
    procedure Test_Pipeline_Conflict409_PreservesBothCopies_And_PrimaryWriterGuard;
    [Test]
    procedure Test_Pipeline_P2P_AuthRevoked_TamperedChunkFallback_And_Cooldown;
    [Test]
    procedure Test_Pipeline_GraceExport_And_PortableZeroRegistry;
    [Test]
    procedure Test_Cards_AllDbpUi1Specs_ParseStrictly;
    [Test]
    procedure Test_DllPlugin_SignedManifest_3Callbacks_6Actions_And_DisableUnlock;
  end;

implementation

uses
  Winapi.Windows,
  DeepBase.CloudBackup;

type
  TTestHostStrFunc = reference to function(const AReq: string): string;
  TTestHostCallback = class(TInterfacedObject, IDeepBaseHostCallService)
  private
    FFn: TTestHostStrFunc;
  public
    constructor Create(const AFn: TTestHostStrFunc);
    function HandleHostCall(const ARequest: TBytes; out AResponse: TBytes): Boolean;
  end;

constructor TTestHostCallback.Create(const AFn: TTestHostStrFunc);
begin
  inherited Create;
  FFn := AFn;
end;

function TTestHostCallback.HandleHostCall(const ARequest: TBytes;
  out AResponse: TBytes): Boolean;
begin
  AResponse := TEncoding.UTF8.GetBytes(FFn(TEncoding.UTF8.GetString(ARequest)));
  Result := True;
end;

function Sha256BytesHex(const ABytes: TBytes): string;
var
  LH: THashSHA2;
begin
  LH := THashSHA2.Create(THashSHA2.TSHA2Version.SHA256);
  if Length(ABytes) > 0 then
    LH.Update(ABytes[0], Length(ABytes));
  Result := LowerCase(LH.HashAsString);
end;

procedure TCloudDataSyncPluginTests.Setup;
begin
  FTempRoot := TPath.Combine(TPath.GetTempPath,
    'deepbase_cds_test_' + IntToStr(GetCurrentProcessId) + '_' +
    IntToStr(GetTickCount64));
  TDirectory.CreateDirectory(FTempRoot);
end;

procedure TCloudDataSyncPluginTests.TearDown;
begin
  if (FTempRoot <> '') and TDirectory.Exists(FTempRoot) then
    try
      TDirectory.Delete(FTempRoot, True);
    except
    end;
end;

function TCloudDataSyncPluginTests.MakeTestRecoveryCode: string;
var
  LKey: TBytes;
  LErr: string;
begin
  Assert.IsTrue(VaultGenerateKey32(LKey, LErr), LErr);
  Assert.IsTrue(VaultEncodeRecoveryCode(LKey, Result, LErr, True), LErr);
end;

procedure TCloudDataSyncPluginTests.Test_Types_11Tiers_DecimalGB_MonotonicPrices_And_HostIsolation;
var
  LAll, LGeneral, LDeepRw: TArray<TCdsTierSpec>;
  LPacks: TArray<TCdsTrafficPackSpec>;
  LTier: TCdsTierSpec;
  LFound6m: Boolean;
begin
  Assert.AreEqual(Int64(1000000000), CDS_DECIMAL_GB);
  LAll := CdsGetAllTiers;
  Assert.AreEqual<Integer>(11, Length(LAll), 'Must define exact 11 storage/seat tiers');
  for LTier in LAll do
    Assert.IsTrue(LTier.EstMarginCents > 0, 'Every tier must have positive cloud margin: ' + LTier.TierId);

  Assert.IsTrue(CdsVerifyMonotonicPersonalUnitPrices, 'Personal annual GB unit price must decrease monotonically');

  LGeneral := CdsGetTiersForHost('duerun');
  LFound6m := False;
  for LTier in LGeneral do
    if LTier.TierId = 'personal_starter_6m_deeprw' then
      LFound6m := True;
  Assert.IsFalse(LFound6m, 'DeepRW 6-month graduation tier must NOT appear in non-DeepRW hosts');

  LDeepRw := CdsGetTiersForHost('deeprw');
  Assert.AreEqual<Integer>(11, Length(LDeepRw));

  LPacks := CdsGetTrafficPacks;
  Assert.AreEqual<Integer>(3, Length(LPacks));
  Assert.AreEqual(990, LPacks[0].PriceCents);
  Assert.AreEqual(2490, LPacks[1].PriceCents);
  Assert.AreEqual(7900, LPacks[2].PriceCents);
end;

procedure TCloudDataSyncPluginTests.Test_Types_GracePackPlan_No20GbCap_And_UpgradeHints;
var
  LPlan: TCdsGracePackPlan;
begin
  // Remaining 35 GB covers 30 GB occupied with zero extra cost (proves NO 20 GB hard cap!).
  LPlan := CdsCalcGracePackPlan(Int64(35) * CDS_DECIMAL_GB, Int64(30) * CDS_DECIMAL_GB);
  Assert.AreEqual(Int64(30) * CDS_DECIMAL_GB, LPlan.FreeAllowedBytes);
  Assert.AreEqual(Int64(0), LPlan.ShortfallBytes);
  Assert.AreEqual(0, LPlan.TotalPriceCents);

  // Shortfall 25 GB -> optimal combo is 1 x 30 GB (24.90 yuan) vs 3 x 10 GB (29.70 yuan)!
  LPlan := CdsCalcGracePackPlan(Int64(5) * CDS_DECIMAL_GB, Int64(30) * CDS_DECIMAL_GB);
  Assert.AreEqual(Int64(25) * CDS_DECIMAL_GB, LPlan.ShortfallBytes);
  Assert.AreEqual(1, LPlan.Pack30Count);
  Assert.AreEqual(0, LPlan.Pack10Count);
  Assert.AreEqual(2490, LPlan.TotalPriceCents);

  // Shortfall 100 GB -> 1 x 100 GB (79.00 yuan)
  LPlan := CdsCalcGracePackPlan(0, Int64(100) * CDS_DECIMAL_GB);
  Assert.AreEqual(1, LPlan.Pack100Count);
  Assert.AreEqual(7900, LPlan.TotalPriceCents);

  Assert.IsNotEmpty(CdsCheckUpgradeHint('team_5', 5), '5-seat + 5 extra must suggest team_10');
  Assert.IsNotEmpty(CdsCheckUpgradeHint('team_10', 7), '10-seat + 7 extra must suggest team_30');
end;

procedure TCloudDataSyncPluginTests.Test_Types_PathSafety_AdsTraversal_ConfigNamespace_And_PresignTtl;
var
  LNorm, LErr: string;
  LMeta: TCdsPresignUrlMeta;
  LNow: TDateTime;
begin
  Assert.IsTrue(CdsValidateSafeRelativePath('papers/chapter1.docx', LNorm, LErr));
  Assert.IsFalse(CdsValidateSafeRelativePath('..\secret.dat', LNorm, LErr), 'Reject parent traversal');
  Assert.IsFalse(CdsValidateSafeRelativePath('doc.txt:hidden_stream', LNorm, LErr), 'Reject ADS colon');
  Assert.IsFalse(CdsValidateSafeRelativePath('/etc/passwd', LNorm, LErr), 'Reject root escape');
  Assert.IsFalse(CdsValidateSafeRelativePath('C:\Windows\win.ini', LNorm, LErr), 'Reject drive letter');

  Assert.IsTrue(CdsIsAllowedPluginConfigKey(CDS_PLUGIN_CONFIG_PREFIX + 'p2p_enabled'));
  Assert.IsFalse(CdsIsAllowedPluginConfigKey(CDS_PLUGIN_CONFIG_PREFIX + 'Enabled'), 'Block .Enabled control key');
  Assert.IsFalse(CdsIsAllowedPluginConfigKey('Plugin.OTHER-GUID.foo'), 'Block cross-plugin config');
  Assert.IsFalse(CdsIsAllowedPluginConfigKey(CDS_PLUGIN_CONFIG_PREFIX + 'session_token'), 'Block security token key');

  LNow := TTimeZone.Local.ToUniversalTime(Now);
  LMeta.Url := 'https://oss.example.invalid/u/a1/s1/chunks/abc';
  LMeta.Method := 'PUT';
  LMeta.ObjectPrefix := 'u/a1/s1/chunks/abc';
  LMeta.ExactBytes := 128;
  LMeta.ContentSha256 := StringOfChar('a', 64);
  LMeta.IssuedUtc := LNow;
  LMeta.ExpiresUtc := IncSecond(LNow, CDS_PRESIGN_TTL_SECONDS);
  LMeta.Nonce := 'nonce-1';
  Assert.IsTrue(CdsValidatePresignUrlMeta(LMeta, 'u/a1/s1/', 128, StringOfChar('a', 64), LNow, LErr), LErr);

  // Prefix escape, remote http://, backslash, and 0-byte rejected
  Assert.IsFalse(CdsValidatePresignUrlMeta(LMeta, 'u/other/', 128, StringOfChar('a', 64), LNow, LErr));
  Assert.IsFalse(CdsValidatePresignUrlMeta(LMeta, 'u/a1/s1/', 0, StringOfChar('a', 64), LNow, LErr));
  var LHttpMeta := LMeta;
  LHttpMeta.Url := 'http://oss.example.invalid/u/a1/s1/chunks/abc';
  Assert.IsFalse(CdsValidatePresignUrlMeta(LHttpMeta, 'u/a1/s1/', 128, StringOfChar('a', 64), LNow, LErr));
  LHttpMeta.Url := 'http://127.0.0.1:9000/u/a1/s1/chunks/abc';
  Assert.IsTrue(CdsValidatePresignUrlMeta(LHttpMeta, 'u/a1/s1/', 128, StringOfChar('a', 64), LNow, LErr), LErr);
  var LTravMeta := LMeta;
  LTravMeta.ObjectPrefix := 'u/a1/s1/../other/x';
  Assert.IsFalse(CdsValidatePresignUrlMeta(LTravMeta, 'u/a1/s1/', 128, StringOfChar('a', 64), LNow, LErr));
  LTravMeta.ObjectPrefix := 'u/a1/s1\bad';
  Assert.IsFalse(CdsValidatePresignUrlMeta(LTravMeta, 'u/a1/s1/', 128, StringOfChar('a', 64), LNow, LErr));
  // Expired rejected
  Assert.IsFalse(CdsValidatePresignUrlMeta(LMeta, 'u/a1/s1/', 128, StringOfChar('a', 64),
    IncSecond(LNow, CDS_PRESIGN_TTL_SECONDS + 10), LErr));
  // Over-TTL (>15 min) rejected
  LMeta.ExpiresUtc := IncSecond(LNow, CDS_PRESIGN_TTL_SECONDS + 60);
  Assert.IsFalse(CdsValidatePresignUrlMeta(LMeta, 'u/a1/s1/', 128, StringOfChar('a', 64), LNow, LErr));
end;

procedure TCloudDataSyncPluginTests.Test_Types_ZeroBrandLeak_AcrossNoticesAndUiCards;
var
  LSpace: TCdsSpaceBreakdown;
  LConflict: TCdsConflictCopyInfo;
  LPlan: TCdsGracePackPlan;
begin
  Assert.IsFalse(CdsContainsForbiddenBrand(CDS_RECOVERY_LOSS_NOTICE_ZH));
  Assert.IsFalse(CdsContainsForbiddenBrand(CDS_GROUP_REVOCATION_NOTICE_ZH));
  Assert.IsFalse(CdsContainsForbiddenBrand(CDS_DAILY_SNAPSHOT_NOTICE_ZH));
  Assert.IsFalse(CdsContainsForbiddenBrand(CDS_P2P_PRIVACY_NOTICE_ZH));
  Assert.IsFalse(CdsContainsForbiddenBrand(CDS_MIRROR_DISCLOSURE_ZH));
  Assert.IsFalse(CdsContainsForbiddenBrand(BuildCloudDataSyncPluginUiMetaJson));

  LSpace := Default(TCdsSpaceBreakdown);
  LSpace.QuotaBytes := Int64(10) * CDS_DECIMAL_GB;
  LSpace.CurrentDataBytes := Int64(8) * CDS_DECIMAL_GB;
  Assert.IsFalse(CdsContainsForbiddenBrand(BuildSpaceStatusCardJson('s1', LSpace)));

  LConflict := Default(TCdsConflictCopyInfo);
  LConflict.ObjectKey := 'thesis/ch1';
  LConflict.PrimaryWriterAppId := 'deeprw';
  Assert.IsFalse(CdsContainsForbiddenBrand(BuildConflictCopyGuideJson('s1', LConflict)));
  Assert.IsFalse(CdsContainsForbiddenBrand(BuildRecoveryCodeCardJson('s1', 'DKVK1:TEST', False)));
  Assert.IsFalse(CdsContainsForbiddenBrand(BuildGroupRevocationDialogJson('s1', 'sub', 1000, 100)));
  Assert.IsFalse(CdsContainsForbiddenBrand(BuildP2PPrivacyToggleJson('s1', True)));
  LPlan := CdsCalcGracePackPlan(0, Int64(10) * CDS_DECIMAL_GB);
  Assert.IsFalse(CdsContainsForbiddenBrand(BuildGraceExportCardJson('s1', LPlan, Int64(10) * CDS_DECIMAL_GB)));
end;

procedure TCloudDataSyncPluginTests.Test_GroupCrypto_TwoLevelEnvelope_EpochRotation_ZeroReencrypt;
var
  LMgr: TCdsGroupKeyManager;
  LC1, LC2, LErr: string;
  LK1, LK2, LK3, LPlainOld, LPlainNew, LOut: TBytes;
  LEnvOld, LEnvNew: TCdsGroupChunkEnvelope;
  LRot: TCdsRotateOutcome;
begin
  LMgr := TCdsGroupKeyManager.Create;
  try
    LC1 := MakeTestRecoveryCode;
    LC2 := MakeTestRecoveryCode;
    VaultGenerateKey32(LK1, LErr);
    VaultGenerateKey32(LK2, LErr);
    VaultGenerateKey32(LK3, LErr);

    Assert.IsTrue(LMgr.InitSubGroup('lab-exp', ['adm1', 'adm2'], [LC1, LC2],
      ['adm1', 'adm2', 'grad'], [LK1, LK2, LK3], LErr), LErr);

    LPlainOld := TEncoding.UTF8.GetBytes('epoch-1-historical-data');
    Assert.IsTrue(LMgr.EncryptChunk('lab-exp', 'adm1', 'old.dat', 0, LPlainOld, LEnvOld, LErr), LErr);
    Assert.AreEqual(Int64(1), LEnvOld.Epoch);
    Assert.IsTrue(LMgr.DecryptChunk('grad', LEnvOld, LOut, LErr), LErr);

    // Remove graduating member -> epoch rotates 1 -> 2, ZERO re-encrypt/re-upload of old chunks!
    LRot := LMgr.RemoveMemberAndRotateEpoch('lab-exp', 'adm1', 'grad', 1024 * 1024);
    Assert.IsTrue(LRot.Ok, LRot.ErrorMessage);
    Assert.AreEqual(Int64(1), LRot.OldEpoch);
    Assert.AreEqual(Int64(2), LRot.NewEpoch);
    Assert.AreEqual(Int64(0), LRot.ReencryptedChunkCount);
    Assert.AreEqual(Int64(0), LRot.ReuploadedBytes);
    Assert.IsTrue(LRot.HonestNoticeZh.Contains('无法远程抹除'));

    // Revoked member cannot upload new chunk or decrypt new epoch 2 chunk
    LPlainNew := TEncoding.UTF8.GetBytes('epoch-2-secret-after-leave');
    Assert.IsFalse(LMgr.EncryptChunk('lab-exp', 'grad', 'bad.dat', 0, LPlainNew, LEnvNew, LErr));
    Assert.IsTrue(LMgr.EncryptChunk('lab-exp', 'adm1', 'new.dat', 0, LPlainNew, LEnvNew, LErr), LErr);
    Assert.AreEqual(Int64(2), LEnvNew.Epoch);
    Assert.IsFalse(LMgr.DecryptChunk('grad', LEnvNew, LOut, LErr), 'Revoked member must NOT decrypt epoch 2');
    Assert.IsTrue(LMgr.DecryptChunk('adm2', LEnvNew, LOut, LErr), 'Active admin MUST decrypt epoch 2');
    Assert.AreEqual('epoch-2-secret-after-leave', TEncoding.UTF8.GetString(LOut));

    // Offline recovery drill succeeds for both admins
    Assert.IsTrue(LMgr.VerifyAdminRecoveryDrill('lab-exp', 'adm1', LC1, LErr), LErr);
    Assert.IsTrue(LMgr.VerifyAdminRecoveryDrill('lab-exp', 'adm2', LC2, LErr), LErr);
    Assert.IsFalse(LMgr.VerifyAdminRecoveryDrill('lab-exp', 'adm1', '1234', LErr));
  finally
    LMgr.Free;
  end;
end;

procedure TCloudDataSyncPluginTests.Test_GroupCrypto_PinRejected_And_RequiresTwoAdminRecoveryKeys;
var
  LMgr: TCdsGroupKeyManager;
  LC1, LErr: string;
  LK1, LOut: TBytes;
begin
  LMgr := TCdsGroupKeyManager.Create;
  try
    Assert.IsTrue(TCdsGroupKeyManager.IsPinLikeNonRecoveryCode('1234'));
    Assert.IsFalse(TCdsGroupKeyManager.ValidateRecoveryCodeIsolated('1234', LOut, LErr));

    LC1 := MakeTestRecoveryCode;
    VaultGenerateKey32(LK1, LErr);
    // Single admin recovery key rejected!
    Assert.IsFalse(LMgr.InitSubGroup('bad1', ['adm1'], [LC1], ['adm1'], [LK1], LErr));
    // Duplicate recovery code for two admins rejected!
    Assert.IsFalse(LMgr.InitSubGroup('bad2', ['adm1', 'adm2'], [LC1, LC1], ['adm1', 'adm2'], [LK1, LK1], LErr));
  finally
    LMgr.Free;
  end;
end;

procedure TCloudDataSyncPluginTests.Test_GroupCrypto_MemberTrash_SingleAdmin14DayUndo_BurstFreeze;
var
  LMgr: TCdsGroupKeyManager;
  LC1, LC2, LErr: string;
  LK1, LK2, LK3: TBytes;
  LDel: TCdsDeleteOutcome;
  LNow: TDateTime;
begin
  LMgr := TCdsGroupKeyManager.Create;
  try
    LC1 := MakeTestRecoveryCode;
    LC2 := MakeTestRecoveryCode;
    VaultGenerateKey32(LK1, LErr);
    VaultGenerateKey32(LK2, LErr);
    VaultGenerateKey32(LK3, LErr);
    Assert.IsTrue(LMgr.InitSubGroup('lab-trash', ['adm1', 'adm2'], [LC1, LC2],
      ['adm1', 'adm2', 'mem'], [LK1, LK2, LK3], LErr, 4), LErr);

    // Ordinary member -> trash only (cannot permanently delete)
    LDel := LMgr.RequestDeleteObject('lab-trash', 'mem', 'doc1');
    Assert.AreEqual(dsoMovedToTrash, LDel.Status);
    Assert.IsTrue(LMgr.IsInTrash('lab-trash', 'doc1'));

    // Reduce to single admin -> 14-day undo hold enforced, and last admin cannot be revoked!
    LMgr.RemoveMemberAndRotateEpoch('lab-trash', 'adm1', 'adm2');
    Assert.IsFalse(LMgr.RemoveMemberAndRotateEpoch('lab-trash', 'adm1', 'adm1').Ok,
      'Must reject removing the last active admin');
    LNow := TTimeZone.Local.ToUniversalTime(Now);
    LDel := LMgr.RequestDeleteObject('lab-trash', 'adm1', 'doc2', LNow);
    var LDelSameMs := LMgr.RequestDeleteObject('lab-trash', 'adm1', 'doc2', LNow);
    Assert.AreNotEqual(LDel.RequestId, LDelSameMs.RequestId,
      'Same-millisecond delete requests must have distinct RequestIds');
    Assert.AreEqual(dsoPending14DayUndo, LDel.Status);
    Assert.AreEqual(dsoPending14DayUndo,
      LMgr.ConfirmPermanentDelete('lab-trash', 'adm1', LDel.RequestId, IncDay(LNow, 5)).Status);
    Assert.AreEqual(dsoPermanentlyDeleted,
      LMgr.ConfirmPermanentDelete('lab-trash', 'adm1', LDel.RequestId, IncDay(LNow, 15)).Status);

    // Burst delete threshold (4) freezes group automatically and alerts mentor!
    LMgr.RequestDeleteObject('lab-trash', 'mem', 'd2', LNow);
    LMgr.RequestDeleteObject('lab-trash', 'mem', 'd3', LNow);
    LMgr.RequestDeleteObject('lab-trash', 'mem', 'd4', LNow);
    LDel := LMgr.RequestDeleteObject('lab-trash', 'mem', 'd5', LNow);
    Assert.AreEqual(dsoBlockedFrozen, LDel.Status);
    Assert.IsTrue(LDel.AlertMentor);
    Assert.IsTrue(LMgr.IsDeleteFrozen('lab-trash'));
    Assert.IsTrue(LMgr.UnfreezeGroupDelete('lab-trash', 'adm1', LErr), LErr);
    Assert.IsFalse(LMgr.IsDeleteFrozen('lab-trash'));
  finally
    LMgr.Free;
  end;
end;

procedure TCloudDataSyncPluginTests.Test_GroupCrypto_TwoAdminConfirm_RejectsSameAdminTwice;
var
  LMgr: TCdsGroupKeyManager;
  LC1, LC2, LErr: string;
  LK1, LK2: TBytes;
  LReq, LSelfConfirm, LSecondConfirm: TCdsDeleteOutcome;
begin
  LMgr := TCdsGroupKeyManager.Create;
  try
    LC1 := MakeTestRecoveryCode;
    LC2 := MakeTestRecoveryCode;
    VaultGenerateKey32(LK1, LErr);
    VaultGenerateKey32(LK2, LErr);
    Assert.IsTrue(LMgr.InitSubGroup('lab-2adm', ['adm1', 'adm2'], [LC1, LC2],
      ['adm1', 'adm2'], [LK1, LK2], LErr), LErr);

    LReq := LMgr.RequestDeleteObject('lab-2adm', 'adm1', 'critical.db');
    Assert.AreEqual(dsoAwaitingSecondAdmin, LReq.Status);
    LSelfConfirm := LMgr.ConfirmPermanentDelete('lab-2adm', 'adm1', LReq.RequestId);
    Assert.AreEqual(dsoAwaitingSecondAdmin, LSelfConfirm.Status, 'Same admin cannot self-approve');
    LSecondConfirm := LMgr.ConfirmPermanentDelete('lab-2adm', 'adm2', LReq.RequestId);
    Assert.AreEqual(dsoPermanentlyDeleted, LSecondConfirm.Status);
  finally
    LMgr.Free;
  end;
end;

procedure TCloudDataSyncPluginTests.Test_Pipeline_SnapshotCallback_ChunkDedup_And_DormantGuard;
var
  LPipe: TCdsSyncPipeline;
  LKey: TBytes;
  LErr, LSnapPath: string;
  LEnt: TCdsEntitlementSnapshot;
  LRes: TCdsSyncResult;
  LNow: TDateTime;
  LServerVer: Int64;
begin
  LPipe := TCdsSyncPipeline.Create(TPath.Combine(FTempRoot, 'pipe1'), CDS_DEFAULT_CHUNK_BYTES, True);
  try
    VaultGenerateKey32(LKey, LErr);
    // Dormant when unentitled
    LRes := LPipe.ExecuteSyncNow('deeprw', LKey);
    Assert.IsTrue(LRes.DormantSkipped);
    Assert.IsFalse(LRes.Ok);

    LEnt := TCdsEntitlementSnapshot.Dormant('deeprw');
    LEnt.Entitled := True;
    LEnt.AccountId := 'u1';
    LEnt.ScopeId := 's1';
    LNow := TTimeZone.Local.ToUniversalTime(Now);
    LServerVer := 0;

    LPipe.OnGetEntitlement := function: TCdsEntitlementSnapshot begin Result := LEnt; end;
    LPipe.OnExportSnapshot := function(const ATmpDir: string): TCdsSnapshotExportResp
      begin
        LSnapPath := TPath.Combine(ATmpDir, 'snap.bin');
        TFile.WriteAllBytes(LSnapPath, TEncoding.UTF8.GetBytes('snap-data-v1'));
        Result.Ok := True;
        Result.SnapshotFilePath := LSnapPath;
        Result.ObjectKey := 'notes/a.note';
        Result.ContentSha256 := LowerCase(THashSHA2.GetHashStringFromFile(LSnapPath));
        Result.BaseServerVer := LServerVer;
        Result.PrimaryWriterAppId := 'deeprw';
      end;
    LPipe.OnPresign := function(const AMethod, AObjPrefix: string; AExactBytes: Int64;
      const ASha: string): TCdsPresignUrlMeta
      var LG: TGUID;
      begin
        CreateGUID(LG);
        Result.Url := 'https://oss.example.invalid/' + AObjPrefix;
        Result.Method := AMethod;
        Result.ObjectPrefix := AObjPrefix;
        Result.ExactBytes := AExactBytes;
        Result.ContentSha256 := ASha;
        Result.IssuedUtc := LNow;
        Result.ExpiresUtc := IncSecond(LNow, CDS_PRESIGN_TTL_SECONDS);
        Result.Nonce := GUIDToString(LG);
      end;
    LPipe.OnCloudPut := function(const AMeta: TCdsPresignUrlMeta; const ABytes: TBytes): Boolean
      begin Result := True; end;
    LPipe.OnCommitManifest := function(const AObjectKey: string; AExpectedBaseVer: Int64;
      const APrimaryWriter: string; const AChunks: TArray<TCdsChunkManifestItem>): TCdsCloudManifestCommitResp
      begin
        Inc(LServerVer);
        Result := Default(TCdsCloudManifestCommitResp);
        Result.HttpStatus := 200;
        Result.NewVer := LServerVer;
      end;

    LRes := LPipe.ExecuteSyncNow('deeprw', LKey);
    Assert.IsTrue(LRes.Ok, LRes.MessageZh);
    Assert.AreEqual(1, LRes.ChunksUploaded);

    // Second sync with unchanged snapshot -> 100% chunk dedup!
    LRes := LPipe.ExecuteSyncNow('deeprw', LKey);
    Assert.IsTrue(LRes.Ok, LRes.MessageZh);
    Assert.AreEqual(1, LRes.ChunksReused);
    Assert.AreEqual(0, LRes.ChunksUploaded);
  finally
    LPipe.Free;
  end;
end;

procedure TCloudDataSyncPluginTests.Test_Pipeline_Conflict409_PreservesBothCopies_And_PrimaryWriterGuard;
var
  LPipe: TCdsSyncPipeline;
  LKey: TBytes;
  LErr, LSnapPath: string;
  LEnt: TCdsEntitlementSnapshot;
  LRes: TCdsSyncResult;
  LApplyCalled: Boolean;
begin
  LPipe := TCdsSyncPipeline.Create(TPath.Combine(FTempRoot, 'pipe409'), CDS_DEFAULT_CHUNK_BYTES, True);
  try
    VaultGenerateKey32(LKey, LErr);
    LEnt := TCdsEntitlementSnapshot.Dormant('deeprw');
    LEnt.Entitled := True;
    LEnt.AccountId := 'u1';
    LEnt.ScopeId := 's1';
    LEnt.DeviceName := 'LAB-NOTEBOOK';
    LApplyCalled := False;

    LPipe.OnGetEntitlement := function: TCdsEntitlementSnapshot begin Result := LEnt; end;
    LPipe.OnExportSnapshot := function(const ATmpDir: string): TCdsSnapshotExportResp
      begin
        LSnapPath := TPath.Combine(ATmpDir, 'conflict.bin');
        TFile.WriteAllBytes(LSnapPath, TEncoding.UTF8.GetBytes('offline-local-edit'));
        Result.Ok := True;
        Result.SnapshotFilePath := LSnapPath;
        Result.ObjectKey := 'papers/doc.bin';
        Result.ContentSha256 := LowerCase(THashSHA2.GetHashStringFromFile(LSnapPath));
        Result.BaseServerVer := 1;
        Result.PrimaryWriterAppId := 'deeprw';
      end;

    // Non-primary writer app MUST be rejected!
    LRes := LPipe.ExecuteSyncNow('printemo', LKey);
    Assert.IsFalse(LRes.Ok);
    Assert.IsTrue(LRes.MessageZh.Contains('主写'));

    LPipe.OnCommitManifest := function(const AObjectKey: string; AExpectedBaseVer: Int64;
      const APrimaryWriter: string; const AChunks: TArray<TCdsChunkManifestItem>): TCdsCloudManifestCommitResp
      begin
        Result := Default(TCdsCloudManifestCommitResp);
        Result.HttpStatus := 409;
        Result.ServerCurrentVer := 3;
        Result.ServerPlaintextBytes := TEncoding.UTF8.GetBytes('remote-edit');
      end;
    LPipe.OnApplySnapshot := function(const AObjectKey, AFilePath, ASha: string;
      AHasConflict: Boolean; const AConflict: TCdsConflictCopyInfo): Boolean
      begin
        LApplyCalled := AHasConflict and FileExists(AConflict.LocalCopyPath) and
          (AConflict.DeviceName = 'LAB-NOTEBOOK') and (AConflict.MonotonicSeq >= 1) and
          (AConflict.PrimaryWriterAppId = 'deeprw');
        Result := True;
      end;

    LRes := LPipe.ExecuteSyncNow('deeprw', LKey);
    Assert.IsTrue(LRes.Ok and LRes.ConflictHandled);
    Assert.IsTrue(LApplyCalled, 'Apply callback must receive durable conflict copy metadata');
    Assert.AreEqual(1, LPipe.UnresolvedConflictCount);
  finally
    LPipe.Free;
  end;
end;

procedure TCloudDataSyncPluginTests.Test_Pipeline_P2P_AuthRevoked_TamperedChunkFallback_And_Cooldown;
var
  LPipe: TCdsSyncPipeline;
  LComp: TBackupCompressor;
  LKey, LCompressed, LCipher: TBytes;
  LErr: string;
  LItem: TCdsChunkManifestItem;
  LEnt: TCdsEntitlementSnapshot;
  LNow: TDateTime;
  LDl: TCdsDownloadResult;
  LPeerCalls: Integer;
begin
  LPipe := TCdsSyncPipeline.Create(TPath.Combine(FTempRoot, 'pipep2p'), CDS_DEFAULT_CHUNK_BYTES, True);
  LComp := TBackupCompressor.Create(clNormal);
  try
    VaultGenerateKey32(LKey, LErr);
    LNow := TTimeZone.Local.ToUniversalTime(Now);
    LItem := Default(TCdsChunkManifestItem);
    LItem.Index := 0;
    LItem.RawSha256 := LowerCase(THashSHA2.GetHashString('verified-payload'));
    LCompressed := LComp.CompressBytes(TEncoding.UTF8.GetBytes('verified-payload'));
    Assert.IsTrue(VaultAes256GcmEncrypt(LKey, LCompressed,
      TEncoding.UTF8.GetBytes('obj|' + LItem.RawSha256 + '|0'), LCipher, LErr), LErr);
    LItem.CipherSize := Length(LCipher);
    LItem.CipherSha256 := Sha256BytesHex(LCipher);
    LItem.StorageKey := 'u/a/s/chunks/' + LItem.CipherSha256;

    LEnt := TCdsEntitlementSnapshot.Dormant('deeprw');
    LEnt.Entitled := True;
    LEnt.AccountId := 'a';
    LEnt.ScopeId := 's';

    LPipe.OnPresign := function(const AMethod, AObjPrefix: string; AExactBytes: Int64;
      const ASha: string): TCdsPresignUrlMeta
      var LG: TGUID;
      begin
        CreateGUID(LG);
        Result.Url := 'https://oss.example.invalid/' + AObjPrefix;
        Result.Method := AMethod;
        Result.ObjectPrefix := AObjPrefix;
        Result.ExactBytes := AExactBytes;
        Result.ContentSha256 := ASha;
        Result.IssuedUtc := LNow;
        Result.ExpiresUtc := IncSecond(LNow, CDS_PRESIGN_TTL_SECONDS);
        Result.Nonce := GUIDToString(LG);
      end;
    LPipe.OnCloudGet := function(const AMeta: TCdsPresignUrlMeta; out ABytes: TBytes): Boolean
      begin
        ABytes := LCipher;
        Result := True;
      end;

    // 1) Revoked peer -> NEVER fetched, immediate cloud fallback
    LPeerCalls := 0;
    LPipe.OnPeerAuthCheck := function(const APeer, AAcc, AScp: string): Boolean
      begin Result := False; end;
    LPipe.OnPeerFetchChunk := function(const APeer, ASha: string; ALen: Integer;
      AVer: Int64; out ABytes: TBytes): Boolean
      begin Inc(LPeerCalls); Result := False; end;
    LDl := LPipe.FetchChunkWithP2PFallback(LEnt, LItem, 'obj', 'u/a/s/', 1, ['peer-revoked'], LKey);
    Assert.IsTrue(LDl.Ok and LDl.FellBackToCloud);
    Assert.AreEqual(0, LPeerCalls, 'Revoked peer must be denied before fetch');
    Assert.AreEqual('verified-payload', TEncoding.UTF8.GetString(LDl.PlaintextBytes));

    // 2) Tampered chunk from authorized peer -> rejected, cooldown triggered, cloud fallback succeeds
    LPipe.OnPeerAuthCheck := function(const APeer, AAcc, AScp: string): Boolean
      begin Result := True; end;
    LPipe.OnPeerFetchChunk := function(const APeer, ASha: string; ALen: Integer;
      AVer: Int64; out ABytes: TBytes): Boolean
      begin
        SetLength(ABytes, Length(LCipher));
        Move(LCipher[0], ABytes[0], Length(LCipher));
        ABytes[0] := ABytes[0] xor $AA;
        Result := True;
      end;
    LDl := LPipe.FetchChunkWithP2PFallback(LEnt, LItem, 'obj', 'u/a/s/', 1, ['peer-bad'], LKey);
    Assert.IsTrue(LDl.Ok and LDl.TamperedRejected and LDl.CooldownTriggered and LDl.FellBackToCloud);
    Assert.AreEqual('verified-payload', TEncoding.UTF8.GetString(LDl.PlaintextBytes));
  finally
    LComp.Free;
    LPipe.Free;
  end;
end;

procedure TCloudDataSyncPluginTests.Test_Pipeline_GraceExport_And_PortableZeroRegistry;
var
  LPipe: TCdsSyncPipeline;
  LEnt: TCdsEntitlementSnapshot;
  LEntry: TVaultAssetEntry;
  LRes: TCdsGraceExportResult;
  LErr: string;
begin
  LPipe := TCdsSyncPipeline.Create(TPath.Combine(FTempRoot, 'portable'), CDS_DEFAULT_CHUNK_BYTES, True);
  try
    Assert.IsTrue(LPipe.PortableActive);
    Assert.IsTrue(LPipe.SetScopedConfig(CDS_PLUGIN_CONFIG_PREFIX + 'p2p_enabled', 'false', LErr), LErr);
    Assert.AreEqual('false', LPipe.GetScopedConfig(CDS_PLUGIN_CONFIG_PREFIX + 'p2p_enabled', 'true'));
    Assert.IsFalse(LPipe.SetScopedConfig('Plugin.OTHER.key', '1', LErr));

    LEntry := Default(TVaultAssetEntry);
    LEntry.ObjectKey := 'local.item';
    LEntry.Title := '本地保留稿';
    LPipe.Ledger.UpsertAsset(LEntry);

    LEnt := TCdsEntitlementSnapshot.Dormant('deeprw');
    LEnt.IsGracePeriod := True;
    LEnt.OccupiedBytes := Int64(25) * CDS_DECIMAL_GB;
    LEnt.YearDownloadLimitBytes := Int64(30) * CDS_DECIMAL_GB;
    LEnt.YearDownloadUsedBytes := Int64(28) * CDS_DECIMAL_GB;
    LPipe.OnGetEntitlement := function: TCdsEntitlementSnapshot begin Result := LEnt; end;

    LRes := LPipe.ExecuteGraceExport('local.item');
    Assert.IsTrue(LRes.Ok);
    Assert.IsNotEmpty(LRes.ExportedLocalJson, 'Local plaintext export MUST work even after expiry');
    Assert.AreEqual(Int64(23) * CDS_DECIMAL_GB, LRes.PackPlan.ShortfallBytes);
    Assert.AreEqual(2490, LRes.PackPlan.TotalPriceCents);
  finally
    LPipe.Free;
  end;
end;

procedure TCloudDataSyncPluginTests.Test_Cards_AllDbpUi1Specs_ParseStrictly;
var
  LResp: TPluginUiResponse;
  LMeta: TPluginUiMetaSnapshot;
  LSpace: TCdsSpaceBreakdown;
  LConflict: TCdsConflictCopyInfo;
  LPlan: TCdsGracePackPlan;
  LErr: string;
begin
  Assert.IsTrue(ParsePluginUiMetaFromJson(BuildCloudDataSyncPluginUiMetaJson,
    CDS_PLUGIN_GUID, plkExternalDll, LMeta, LErr), LErr);
  Assert.AreEqual<Integer>(5, Length(LMeta.Commands));

  Assert.IsTrue(ParsePluginUiResponseJson(
    BuildRecoveryCodeCardJson('s:1', 'DKVK1:ABCDE-FGHIJ', False), LResp, LErr), LErr);
  Assert.AreEqual(purForm, LResp.UiKind);

  LSpace := Default(TCdsSpaceBreakdown);
  LSpace.QuotaBytes := Int64(10) * CDS_DECIMAL_GB;
  LSpace.CurrentDataBytes := Int64(9) * CDS_DECIMAL_GB;
  Assert.IsTrue(ParsePluginUiResponseJson(
    BuildSpaceStatusCardJson('s:2', LSpace, '建议升档'), LResp, LErr), LErr);

  LConflict := Default(TCdsConflictCopyInfo);
  LConflict.ObjectKey := 'thesis/ch1';
  LConflict.PrimaryWriterAppId := 'deeprw';
  Assert.IsTrue(ParsePluginUiResponseJson(
    BuildConflictCopyGuideJson('s:3', LConflict), LResp, LErr), LErr);

  Assert.IsTrue(ParsePluginUiResponseJson(
    BuildGroupRevocationDialogJson('s:4', 'sub-a', Int64(1) * CDS_DECIMAL_GB, 198), LResp, LErr), LErr);
  Assert.AreEqual(purDialog, LResp.UiKind);

  Assert.IsTrue(ParsePluginUiResponseJson(
    BuildP2PPrivacyToggleJson('s:5', True), LResp, LErr), LErr);

  LPlan := CdsCalcGracePackPlan(0, Int64(15) * CDS_DECIMAL_GB);
  Assert.IsTrue(ParsePluginUiResponseJson(
    BuildGraceExportCardJson('s:6', LPlan, Int64(15) * CDS_DECIMAL_GB), LResp, LErr), LErr);
end;

procedure TCloudDataSyncPluginTests.Test_DllPlugin_SignedManifest_3Callbacks_6Actions_And_DisableUnlock;
var
  LPluginsDir, LDllPath, LResp, LErr: string;
  LVerifier: TSignedManifestDllTrustVerifier;
  LMgr: TDeepBasePluginManager;
  LCtx: IDeepBasePluginContext;
  LConfig: TDictionary<string, string>;
  LObj: TJSONObject;
  LH: THandle;
begin
  LPluginsDir := TPath.Combine(ExtractFilePath(ParamStr(0)), 'Plugins\Win64\CloudDataSync');
  if not FileExists(TPath.Combine(LPluginsDir, 'dbp_cloud_data_sync.dll')) then
    LPluginsDir := ExpandFileName('.tmp\cloud-data-sync-build\Plugins');
  LDllPath := TPath.Combine(LPluginsDir, 'dbp_cloud_data_sync.dll');
  Assert.IsTrue(FileExists(LDllPath), 'Build dbp_cloud_data_sync.dll first: ' + LDllPath);

  LConfig := TDictionary<string, string>.Create;
  LVerifier := TSignedManifestDllTrustVerifier.Create(
    TPath.Combine(LPluginsDir, 'plugins.manifest.json'), 1);
  LVerifier.AddTrustedKey(DEEPKIT_OFFICIAL_PLUGIN_KEY_ID, DEEPKIT_OFFICIAL_PLUGIN_PUB_PEM);
  LVerifier.ExpectedKeyUsage := DEEPKIT_OFFICIAL_PLUGIN_KEY_USAGE;
  LCtx := TPluginContext.Create(
    function(const K, D: string): string
    begin if not LConfig.TryGetValue(K, Result) then Result := D; end,
    procedure(const K, V: string)
    begin LConfig.AddOrSetValue(K, V); end,
    function(const T: string): string begin Result := T; end,
    procedure(const M: string; L: Integer) begin Assert.IsFalse(CdsContainsForbiddenBrand(M)); end,
    FTempRoot);
  LMgr := TDeepBasePluginManager.Create(LPluginsDir, LCtx);
  try
    LMgr.DllTrustVerifier := LVerifier;
    LMgr.RegisterHostService(CDS_SVC_GET_ENTITLEMENT, TTestHostCallback.Create(
      function(const R: string): string
      begin Result := '{"entitled":false,"host_app_id":"deeprw","quota_bytes":5000000000}'; end));
    LMgr.RegisterHostService(CDS_SVC_EXPORT_SNAPSHOT, TTestHostCallback.Create(
      function(const R: string): string begin Result := '{"ok":false,"error":"dormant"}'; end));
    LMgr.RegisterHostService(CDS_SVC_APPLY_SNAPSHOT, TTestHostCallback.Create(
      function(const R: string): string begin Result := '{"ok":true}'; end));

    Assert.IsTrue(LMgr.LoadDllPlugin(LDllPath));
    Assert.IsTrue(LMgr.InvokePluginJson(CDS_PLUGIN_GUID, '{"action":"vault.status"}', LResp, LErr), LErr);
    Assert.IsFalse(CdsContainsForbiddenBrand(LResp));
    LObj := TJSONObject.ParseJSONValue(LResp) as TJSONObject;
    try
      Assert.IsTrue(LObj.GetValue<Boolean>('dormant', False));
    finally
      LObj.Free;
    end;

    Assert.IsTrue(LMgr.DisablePlugin(CDS_PLUGIN_GUID));
    LH := CreateFileW(PWideChar(LDllPath), GENERIC_READ or GENERIC_WRITE, 0, nil,
      OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, 0);
    Assert.AreNotEqual(INVALID_HANDLE_VALUE, LH, 'DLL file lock must be released after DisablePlugin');
    CloseHandle(LH);
  finally
    LMgr.Free;
    LConfig.Free;
  end;
end;

end.
