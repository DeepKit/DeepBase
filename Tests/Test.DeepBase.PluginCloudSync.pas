{ ============================================================================
  Test.DeepBase.PluginCloudSync - End-to-End Cloud Plugin Sync Verification

  Covers all finalized Phase 3 invariants hermetically (zero Python/network):
  1. Pure-data *.plugin.json live hot-swap (gen 1 -> gen 2) preserving Enabled pref
  2. Real native C-ABI SampleTaskDll.dll staged as pending_gen without live unload,
     then promoted & invoked on next startup while GCing stale unreferenced gens
  3. Empty clear-all plugins bundle unloads data plugins & revokes permissions
  4. 2-strike trial crash quarantine, poison-gen skip, fixed gen+1 recovery,
     and safe-mode bypass
  5. Security negatives: wrong key_usage, wrong app_id, download-time expiry vs
     offline committed expiry tolerance, undeclared extra ZIP file, anti-rollback
     < MaxSeenGen vs reinstall re-download == MaxSeenGen
  ============================================================================ }

unit Test.DeepBase.PluginCloudSync;

interface

uses
  DUnitX.TestFramework,
  System.SysUtils,
  System.Classes,
  System.Generics.Collections,
  DeepBase.Plugin,
  DeepBase.PluginManager,
  DeepBase.Plugin.CloudSync;

type
  [TestFixture]
  TPluginCloudSyncTests = class
  private
    FTempRoot: string;
    FConfigStore: TDictionary<string, string>;
    FRevokedIds: TList<TGUID>;
    FMaxSeenGen: Int64;
    FNowUtc: TDateTime;
    FManifestJson: string;
    FBundleZip: TBytes;
    function MakeContext(const ARoot: string): IDeepBasePluginContext;
    function MakeConfig(const AStorageRoot, AFallbackDir: string): TPluginCloudSyncConfig;
    function BuildSignedZip(AGen: Int64; const AFiles: TArray<TPair<string, TBytes>>;
      const AKeyUsage: string = CPluginCloudKeyUsage;
      const AAppId: string = 'deeplaunch';
      const AChannel: string = 'stable';
      const AIssuedIso: string = '2026-05-01T00:00:00Z';
      const AExpiresIso: string = '2026-05-31T00:00:00Z';
      const AExtraName: string = '';
      const AExtraBytes: TBytes = nil): TBytes;
    function BuildManifestApiResponse(AGen: Int64; const AStatus: string = 'update_available';
      AUpdateAvail: Boolean = True): string;
    function MakeDataPluginBytes(const AIdStr, AName, AVersion: string): TBytes;
    function FindSampleDllPath: string;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure Test_PureDataHotSwap_PreservesEnabledPref_AndUpdatesLive;
    [Test]
    procedure Test_NativeDll_PendingRestart_NextStartupPromotes_AndGCsOldGen;
    [Test]
    procedure Test_EmptyClearBundle_UnloadsLive_AndRevokesRemovedPermissions;
    [Test]
    procedure Test_TwoStrikeQuarantine_PoisonSkip_FixedGenRecovery_AndSafeMode;
    [Test]
    procedure Test_SecurityNegatives_ClaimsExpiryExtraFileAndReinstallAnchor;
    [Test]
    procedure Test_HostVersionVectors_MatchesSharedFixture;
    [Test]
    procedure Test_PortableMode_ZeroHkcu_And_HighWaterAnchor;
    [Test]
    procedure Test_SlotLocks_TrialOwnerLease_ReaderLease_And_GcProtectsLeasedGen;
    [Test]
    procedure Test_PackOnlyChannel_BansDll_HumanEdition_Expired_And_SkipPending;
    [Test]
    procedure Test_BeginShutdown_StopsWorkerCleanlyUnderOneSecond;
  end;

implementation

uses
  Winapi.Windows,
  System.IOUtils,
  System.JSON,
  System.Hash,
  System.Zip,
  System.SyncObjs,
  System.DateUtils,
  DeepBase.Crypto.JCS,
  DeepBase.Plugin.UI.Types,
  DeepBase.Plugin.OfficialKeys,
  DeepBase.Plugin.CloudSync.SlotLocks,
  Test.DeepBase.UpdateFixtures;

const
  DATA_ID_STR = '{B2C3D4E5-1111-4222-8333-1234567890AB}';
  DATA_ID: TGUID = '{B2C3D4E5-1111-4222-8333-1234567890AB}';
  SAMPLE_DLL_ID: TGUID = '{A1B2C3D4-E5F6-4789-ABCD-1234567890EF}';
  TEST_CLOUD_KEY_ID = 'cloud-test-2026';

function Sha256BytesHex(const ABytes: TBytes): string;
var
  LH: THashSHA2;
begin
  LH := THashSHA2.Create(THashSHA2.TSHA2Version.SHA256);
  if Length(ABytes) > 0 then
    LH.Update(ABytes, Length(ABytes));
  Result := LowerCase(LH.HashAsString);
end;

procedure TPluginCloudSyncTests.Setup;
var
  LG: TGUID;
begin
  CreateGUID(LG);
  FTempRoot := TPath.Combine(TPath.GetTempPath, 'db_cloudsync_' + GUIDToShortString(LG));
  TDirectory.CreateDirectory(FTempRoot);
  FConfigStore := TDictionary<string, string>.Create;
  FRevokedIds := TList<TGUID>.Create;
  FMaxSeenGen := 0;
  FNowUtc := EncodeDateTime(2026, 5, 10, 12, 0, 0, 0);
  FManifestJson := '';
  FBundleZip := nil;
end;

procedure TPluginCloudSyncTests.TearDown;
begin
  FreeAndNil(FRevokedIds);
  FreeAndNil(FConfigStore);
  if (FTempRoot <> '') and TDirectory.Exists(FTempRoot) then
  begin
    try
      TDirectory.Delete(FTempRoot, True);
    except
      // Best-effort temp cleanup
    end;
  end;
end;

function TPluginCloudSyncTests.MakeContext(const ARoot: string): IDeepBasePluginContext;
begin
  Result := TPluginContext.Create(
    function(const Key, Default: string): string
    begin
      if not FConfigStore.TryGetValue(Key, Result) then
        Result := Default;
    end,
    procedure(const Key, Value: string)
    begin
      FConfigStore.AddOrSetValue(Key, Value);
    end,
    function(const Text: string): string
    begin
      Result := Text;
    end,
    procedure(const Msg: string; Level: Integer)
    begin
    end,
    ARoot);
end;

function TPluginCloudSyncTests.MakeConfig(const AStorageRoot,
  AFallbackDir: string): TPluginCloudSyncConfig;
begin
  Result := Default(TPluginCloudSyncConfig);
  Result.BaseUrl := 'https://deepkit.top';
  Result.AppId := 'deeplaunch';
  Result.Channel := 'stable';
  Result.HostVersion := '2.1.0';
  Result.StorageRootDir := AStorageRoot;
  Result.FallbackPluginsDir := AFallbackDir;
  Result.PollIntervalSec := 3600;
  Result.HttpTimeoutMs := 5000;
  Result.PortableMode := True;
  Result.MinGcAgeSec := -1;
  Result.TrustedKeys := [TPair<string, string>.Create(TEST_CLOUD_KEY_ID, TEST_PUBLIC_KEY_PEM)];
  Result.NowUtcProvider :=
    function: TDateTime
    begin
      Result := FNowUtc;
    end;
  Result.OnReadMaxSeenGen :=
    function: Int64
    begin
      Result := FMaxSeenGen;
    end;
  Result.OnWriteMaxSeenGen :=
    procedure(AGen: Int64)
    begin
      if AGen > FMaxSeenGen then
        FMaxSeenGen := AGen;
    end;
  Result.OnRevokeRemovedPluginPermissions :=
    procedure(AId: TGUID)
    begin
      FRevokedIds.Add(AId);
    end;
  Result.HttpGetBytes :=
    function(const AUrl: string; ATimeoutMs: Integer): TBytes
    begin
      if Pos('/manifest', AUrl) > 0 then
        Result := TEncoding.UTF8.GetBytes(FManifestJson)
      else
        Result := FBundleZip;
    end;
end;

function TPluginCloudSyncTests.MakeDataPluginBytes(const AIdStr, AName,
  AVersion: string): TBytes;
var
  LJson: string;
begin
  LJson :=
    '{' +
    '"schema_version":1,' +
    '"id":"' + AIdStr + '",' +
    '"name":"' + AName + '",' +
    '"version":"' + AVersion + '",' +
    '"description":"Cloud data plugin",' +
    '"permissions":["clipboard.write"],' +
    '"commands":[{"id":"open","title":"' + AName + '","ui":{"type":"toast","text":"hi"}}]' +
    '}';
  Result := TEncoding.UTF8.GetBytes(LJson);
end;

function TPluginCloudSyncTests.BuildSignedZip(AGen: Int64;
  const AFiles: TArray<TPair<string, TBytes>>; const AKeyUsage, AAppId, AChannel,
  AIssuedIso, AExpiresIso, AExtraName: string; const AExtraBytes: TBytes): TBytes;
var
  LRoot, LPlugins, LItem: TJSONObject;
  LPair: TPair<string, TBytes>;
  LCanonical, LSig: string;
  LManifestBytes: TBytes;
  LStream: TMemoryStream;
  LZip: TZipFile;
begin
  LRoot := TJSONObject.Create;
  LStream := TMemoryStream.Create;
  LZip := TZipFile.Create;
  try
    LRoot.AddPair('artifact_id', 'deeplaunch.plugins');
    LRoot.AddPair('artifact_type', CPluginCloudArtifactType);
    LRoot.AddPair('version', '1.0.' + IntToStr(AGen));
    LRoot.AddPair('schema_version', TJSONNumber.Create(1));
    LRoot.AddPair('algorithm', 'rsa-sha256');
    LRoot.AddPair('signing_key_id', TEST_CLOUD_KEY_ID);
    LRoot.AddPair('key_usage', AKeyUsage);
    LRoot.AddPair('app_id', AAppId);
    LRoot.AddPair('channel', AChannel);
    LRoot.AddPair('generation', TJSONNumber.Create(AGen));
    LRoot.AddPair('issued_at', AIssuedIso);
    LRoot.AddPair('expires_at', AExpiresIso);

    LPlugins := TJSONObject.Create;
    for LPair in AFiles do
    begin
      LItem := TJSONObject.Create;
      if LowerCase(LPair.Key).EndsWith('.dll') then
        LItem.AddPair('dll', LPair.Key)
      else
        LItem.AddPair('file', LPair.Key);
      LItem.AddPair('sha256', Sha256BytesHex(LPair.Value));
      LPlugins.AddPair(LPair.Key, LItem);
    end;
    LRoot.AddPair('plugins', LPlugins);

    LCanonical := TJsonCanonicalizer.Canonicalize(LRoot);
    LSig := TestRSASign(LCanonical);
    Assert.IsNotEmpty(LSig, 'TestRSASign failed');
    LRoot.AddPair('signature', LSig);
    LManifestBytes := TEncoding.UTF8.GetBytes(LRoot.ToJSON);

    LZip.Open(LStream, zmWrite);
    LZip.Add(LManifestBytes, CPluginCloudManifestName);
    for LPair in AFiles do
      LZip.Add(LPair.Value, LPair.Key);
    if AExtraName <> '' then
      LZip.Add(AExtraBytes, AExtraName);
    LZip.Close;

    SetLength(Result, LStream.Size);
    if LStream.Size > 0 then
    begin
      LStream.Position := 0;
      LStream.ReadBuffer(Result[0], LStream.Size);
    end;
  finally
    LZip.Free;
    LStream.Free;
    LRoot.Free;
  end;
end;

function TPluginCloudSyncTests.BuildManifestApiResponse(AGen: Int64;
  const AStatus: string; AUpdateAvail: Boolean): string;
var
  LAvailStr: string;
begin
  if AUpdateAvail then
    LAvailStr := 'true'
  else
    LAvailStr := 'false';
  Result := Format(
    '{"schema":"dk.plugin.public_manifest.v1","status":"%s","update_available":%s,' +
    '"download_path":"/dk/plugins/public/releases/r%d/bundle",' +
    '"release":{"release_id":"r%d","generation":%d,"manifest_sha256":""}}',
    [AStatus, LAvailStr, AGen, AGen, AGen]);
end;

function TPluginCloudSyncTests.FindSampleDllPath: string;
var
  LCand: string;
begin
  LCand := TPath.Combine(ExtractFilePath(ParamStr(0)), 'PrebuiltDllFixtures\SampleTaskDll.dll');
  if FileExists(LCand) then
    Result := LCand
  else
    Result := '';
end;

procedure TPluginCloudSyncTests.Test_PureDataHotSwap_PreservesEnabledPref_AndUpdatesLive;
var
  LStorage, LFallback: string;
  LMgr: TDeepBasePluginManager;
  LSync: TPluginCloudSyncClient;
  LOut: TPluginSyncOutcome;
  LMeta: TPluginUiMetaSnapshot;
begin
  LStorage := TPath.Combine(FTempRoot, 's1');
  LFallback := TPath.Combine(FTempRoot, 'fb1');
  TDirectory.CreateDirectory(LFallback);
  LMgr := TDeepBasePluginManager.Create(LFallback, MakeContext(LFallback));
  LSync := TPluginCloudSyncClient.Create(MakeConfig(LStorage, LFallback), LMgr);
  try
    // Gen 1 applied live
    FManifestJson := BuildManifestApiResponse(1);
    FBundleZip := BuildSignedZip(1, [TPair<string, TBytes>.Create(
      'quick.plugin.json', MakeDataPluginBytes(DATA_ID_STR, 'Quick v1', '1.0.0'))]);
    Assert.IsTrue(LSync.SyncOnce(LOut), LOut.Message);
    Assert.AreEqual(psaHotSwappedData, LOut.Action);
    Assert.IsTrue(LMgr.GetPluginUiMeta(DATA_ID, LMeta));
    Assert.AreEqual('Quick v1', LMeta.Name);

    // Gen 2 applied live with updated title
    FManifestJson := BuildManifestApiResponse(2);
    FBundleZip := BuildSignedZip(2, [TPair<string, TBytes>.Create(
      'quick.plugin.json', MakeDataPluginBytes(DATA_ID_STR, 'Quick v2', '2.0.0'))]);
    Assert.IsTrue(LSync.SyncOnce(LOut), LOut.Message);
    Assert.AreEqual(psaHotSwappedData, LOut.Action);
    Assert.IsTrue(LMgr.GetPluginUiMeta(DATA_ID, LMeta));
    Assert.AreEqual('Quick v2', LMeta.Name);
    Assert.AreEqual('2.0.0', LMeta.Version);

    // User disables plugin, then gen 3 hot-swaps -> plugin stays disabled
    LMgr.DisablePlugin(DATA_ID);
    FManifestJson := BuildManifestApiResponse(3);
    FBundleZip := BuildSignedZip(3, [TPair<string, TBytes>.Create(
      'quick.plugin.json', MakeDataPluginBytes(DATA_ID_STR, 'Quick v3', '3.0.0'))]);
    Assert.IsTrue(LSync.SyncOnce(LOut), LOut.Message);
    Assert.AreEqual(psaHotSwappedData, LOut.Action);
    Assert.AreNotEqual(psActive, LMgr.GetPluginState(DATA_ID));
  finally
    LSync.Free;
    LMgr.Free;
  end;
end;

procedure TPluginCloudSyncTests.Test_NativeDll_PendingRestart_NextStartupPromotes_AndGCsOldGen;
var
  LStorage, LFallback, LDllPath, LActiveDir: string;
  LDllBytes, LRespBytes: TBytes;
  LMgr, LMgr2: TDeepBasePluginManager;
  LSync, LSync2: TPluginCloudSyncClient;
  LOut: TPluginSyncOutcome;
  LUsingCloud: Boolean;
  LErr: string;
begin
  LDllPath := FindSampleDllPath;
  Assert.IsNotEmpty(LDllPath, 'PrebuiltDllFixtures\SampleTaskDll.dll must be present in test env');
  LDllBytes := TFile.ReadAllBytes(LDllPath);

  LStorage := TPath.Combine(FTempRoot, 's2');
  LFallback := TPath.Combine(FTempRoot, 'fb2');
  TDirectory.CreateDirectory(LFallback);

  LMgr := TDeepBasePluginManager.Create(LFallback, MakeContext(LFallback));
  LSync := TPluginCloudSyncClient.Create(MakeConfig(LStorage, LFallback), LMgr);
  try
    // Gen 1 pure data
    FManifestJson := BuildManifestApiResponse(1);
    FBundleZip := BuildSignedZip(1, [TPair<string, TBytes>.Create(
      'quick.plugin.json', MakeDataPluginBytes(DATA_ID_STR, 'Quick v1', '1.0.0'))]);
    Assert.IsTrue(LSync.SyncOnce(LOut), LOut.Message);

    // Gen 2 pure data
    FManifestJson := BuildManifestApiResponse(2);
    FBundleZip := BuildSignedZip(2, [TPair<string, TBytes>.Create(
      'quick.plugin.json', MakeDataPluginBytes(DATA_ID_STR, 'Quick v2', '2.0.0'))]);
    Assert.IsTrue(LSync.SyncOnce(LOut), LOut.Message);

    // Gen 3 introduces native C-ABI DLL -> staged pending_restart, NOT loaded live
    FManifestJson := BuildManifestApiResponse(3);
    FBundleZip := BuildSignedZip(3, [
      TPair<string, TBytes>.Create('quick.plugin.json', MakeDataPluginBytes(DATA_ID_STR, 'Quick v3', '3.0.0')),
      TPair<string, TBytes>.Create('SampleTaskDll.dll', LDllBytes)
    ]);
    Assert.IsTrue(LSync.SyncOnce(LOut), LOut.Message);
    Assert.AreEqual(psaPendingRestart, LOut.Action);
    Assert.AreEqual(Int64(3), LOut.PendingGeneration);
    Assert.IsFalse(LMgr.IsPluginLoaded(SAMPLE_DLL_ID));
  finally
    LSync.Free;
    LMgr.Free;
  end;

  // Simulated restart: promotes gen 3 -> trial -> committed, invokes real DLL, GCs gen 1
  LMgr2 := TDeepBasePluginManager.Create(LFallback, MakeContext(LFallback));
  LSync2 := TPluginCloudSyncClient.Create(MakeConfig(LStorage, LFallback), LMgr2);
  try
    Assert.IsTrue(LSync2.PrepareStartupPluginsDirectory(LActiveDir, LUsingCloud));
    Assert.IsTrue(LUsingCloud);
    LMgr2.LoadAllPlugins;
    Assert.IsTrue(LMgr2.IsPluginLoaded(SAMPLE_DLL_ID));
    Assert.IsTrue(LMgr2.InvokePlugin(SAMPLE_DLL_ID,
      TEncoding.UTF8.GetBytes('{"action":"ping"}'), LRespBytes, LErr), LErr);
    Assert.IsTrue(Pos('"SampleTaskDll"', TEncoding.UTF8.GetString(LRespBytes)) > 0);
    LSync2.ConfirmStartupHealthy;
    Assert.AreEqual(Int64(3), LSync2.CurrentState.CommittedGen);
    Assert.AreEqual(Int64(2), LSync2.CurrentState.PreviousGen);
    Assert.IsFalse(TDirectory.Exists(TPath.Combine(LSync2.VersionsDir, '1')),
      'Stale unreferenced gen 1 should be GCed');
  finally
    LSync2.Free;
    LMgr2.Free;
  end;
end;

procedure TPluginCloudSyncTests.Test_EmptyClearBundle_UnloadsLive_AndRevokesRemovedPermissions;
var
  LStorage, LFallback: string;
  LMgr: TDeepBasePluginManager;
  LSync: TPluginCloudSyncClient;
  LOut: TPluginSyncOutcome;
begin
  LStorage := TPath.Combine(FTempRoot, 's3');
  LFallback := TPath.Combine(FTempRoot, 'fb3');
  TDirectory.CreateDirectory(LFallback);
  LMgr := TDeepBasePluginManager.Create(LFallback, MakeContext(LFallback));
  LSync := TPluginCloudSyncClient.Create(MakeConfig(LStorage, LFallback), LMgr);
  try
    FManifestJson := BuildManifestApiResponse(1);
    FBundleZip := BuildSignedZip(1, [TPair<string, TBytes>.Create(
      'quick.plugin.json', MakeDataPluginBytes(DATA_ID_STR, 'Quick', '1.0.0'))]);
    Assert.IsTrue(LSync.SyncOnce(LOut), LOut.Message);
    Assert.IsTrue(LMgr.IsPluginLoaded(DATA_ID));

    // Gen 2 empty clear-all bundle
    FRevokedIds.Clear;
    FManifestJson := BuildManifestApiResponse(2);
    FBundleZip := BuildSignedZip(2, []);
    Assert.IsTrue(LSync.SyncOnce(LOut), LOut.Message);
    Assert.AreEqual(psaHotSwappedData, LOut.Action);
    Assert.IsFalse(LMgr.IsPluginLoaded(DATA_ID));
    Assert.AreEqual(Integer(1), Integer(FRevokedIds.Count));
    Assert.AreEqual(DATA_ID, FRevokedIds[0]);
  finally
    LSync.Free;
    LMgr.Free;
  end;
end;

procedure TPluginCloudSyncTests.Test_TwoStrikeQuarantine_PoisonSkip_FixedGenRecovery_AndSafeMode;
var
  LStorage, LFallback, LDllPath, LActiveDir: string;
  LDllBytes: TBytes;
  LCfg: TPluginCloudSyncConfig;
  LMgr: TDeepBasePluginManager;
  LSync: TPluginCloudSyncClient;
  LOut: TPluginSyncOutcome;
  LUsingCloud: Boolean;
begin
  LDllPath := FindSampleDllPath;
  Assert.IsNotEmpty(LDllPath, 'PrebuiltDllFixtures\SampleTaskDll.dll missing');
  LDllBytes := TFile.ReadAllBytes(LDllPath);
  LStorage := TPath.Combine(FTempRoot, 's4');
  LFallback := TPath.Combine(FTempRoot, 'fb4');
  TDirectory.CreateDirectory(LFallback);

  LMgr := TDeepBasePluginManager.Create(LFallback, MakeContext(LFallback));
  LSync := TPluginCloudSyncClient.Create(MakeConfig(LStorage, LFallback), LMgr);
  try
    // Commit gen 1 pure data
    FManifestJson := BuildManifestApiResponse(1);
    FBundleZip := BuildSignedZip(1, [TPair<string, TBytes>.Create(
      'quick.plugin.json', MakeDataPluginBytes(DATA_ID_STR, 'Stable', '1.0.0'))]);
    Assert.IsTrue(LSync.SyncOnce(LOut), LOut.Message);

    // Stage gen 2 native DLL (pending_gen = 2)
    FManifestJson := BuildManifestApiResponse(2);
    FBundleZip := BuildSignedZip(2, [
      TPair<string, TBytes>.Create('quick.plugin.json', MakeDataPluginBytes(DATA_ID_STR, 'Bad2', '2.0.0')),
      TPair<string, TBytes>.Create('SampleTaskDll.dll', LDllBytes)
    ]);
    Assert.IsTrue(LSync.SyncOnce(LOut), LOut.Message);
    Assert.AreEqual(psaPendingRestart, LOut.Action);

    // Crash 1 (no ConfirmStartupHealthy)
    Assert.IsTrue(LSync.PrepareStartupPluginsDirectory(LActiveDir, LUsingCloud));
    Assert.AreEqual(Int64(2), LSync.CurrentState.TrialGen);
    Assert.AreEqual(1, LSync.CurrentState.TrialAttempts);

    // Crash 2 (still no ConfirmStartupHealthy)
    Assert.IsTrue(LSync.PrepareStartupPluginsDirectory(LActiveDir, LUsingCloud));
    Assert.AreEqual(2, LSync.CurrentState.TrialAttempts);

    // Boot 3 -> quarantines gen 2 and falls back to committed gen 1
    Assert.IsTrue(LSync.PrepareStartupPluginsDirectory(LActiveDir, LUsingCloud));
    Assert.IsTrue(LActiveDir.EndsWith('\1'));
    Assert.AreEqual(Integer(1), Integer(Length(LSync.CurrentState.Quarantined)));
    Assert.AreEqual(Int64(2), LSync.CurrentState.Quarantined[0].Generation);

    // Polling same poison gen 2 is skipped
    FManifestJson := BuildManifestApiResponse(2);
    Assert.IsTrue(LSync.SyncOnce(LOut));
    Assert.AreEqual(psaSkippedQuarantined, LOut.Action);

    // Fixed gen 3 is accepted
    FManifestJson := BuildManifestApiResponse(3);
    FBundleZip := BuildSignedZip(3, [TPair<string, TBytes>.Create(
      'quick.plugin.json', MakeDataPluginBytes(DATA_ID_STR, 'Fixed3', '3.0.0'))]);
    Assert.IsTrue(LSync.SyncOnce(LOut), LOut.Message);
    Assert.AreEqual(psaHotSwappedData, LOut.Action);
  finally
    LSync.Free;
    LMgr.Free;
  end;

  // ForceSafeMode bypasses cloud dir completely
  LCfg := MakeConfig(LStorage, LFallback);
  LCfg.ForceSafeMode := True;
  LSync := TPluginCloudSyncClient.Create(LCfg, nil);
  try
    Assert.IsFalse(LSync.PrepareStartupPluginsDirectory(LActiveDir, LUsingCloud));
    Assert.IsFalse(LUsingCloud);
    Assert.IsTrue(LSync.SyncOnce(LOut));
    Assert.AreEqual(psaSafeModeBypass, LOut.Action);
  finally
    LSync.Free;
  end;
end;

procedure TPluginCloudSyncTests.Test_SecurityNegatives_ClaimsExpiryExtraFileAndReinstallAnchor;
var
  LStorage, LFallback, LActiveDir: string;
  LSync: TPluginCloudSyncClient;
  LOut: TPluginSyncOutcome;
  LUsingCloud: Boolean;
begin
  LStorage := TPath.Combine(FTempRoot, 's5');
  LFallback := TPath.Combine(FTempRoot, 'fb5');
  TDirectory.CreateDirectory(LFallback);
  LSync := TPluginCloudSyncClient.Create(MakeConfig(LStorage, LFallback), nil);
  try
    // 1. Wrong key_usage rejected
    FManifestJson := BuildManifestApiResponse(1);
    FBundleZip := BuildSignedZip(1, [TPair<string, TBytes>.Create(
      'q.plugin.json', MakeDataPluginBytes(DATA_ID_STR, 'Q', '1.0.0'))], 'cu_official_pack');
    Assert.IsFalse(LSync.SyncOnce(LOut));
    Assert.AreEqual('verify_rejected', LOut.ErrorCode);

    // 2. Wrong app_id rejected
    FManifestJson := BuildManifestApiResponse(2);
    FBundleZip := BuildSignedZip(2, [TPair<string, TBytes>.Create(
      'q.plugin.json', MakeDataPluginBytes(DATA_ID_STR, 'Q', '1.0.0'))],
      CPluginCloudKeyUsage, 'other_app');
    Assert.IsFalse(LSync.SyncOnce(LOut));
    Assert.AreEqual('verify_rejected', LOut.ErrorCode);

    // 3. Download-time expired rejected
    FManifestJson := BuildManifestApiResponse(3);
    FBundleZip := BuildSignedZip(3, [TPair<string, TBytes>.Create(
      'q.plugin.json', MakeDataPluginBytes(DATA_ID_STR, 'Q', '1.0.0'))],
      CPluginCloudKeyUsage, 'deeplaunch', 'stable',
      '2026-01-01T00:00:00Z', '2026-01-20T00:00:00Z');
    Assert.IsFalse(LSync.SyncOnce(LOut));
    Assert.AreEqual('verify_rejected', LOut.ErrorCode);

    // 4. Undeclared extra file inside ZIP rejected
    FManifestJson := BuildManifestApiResponse(4);
    FBundleZip := BuildSignedZip(4, [TPair<string, TBytes>.Create(
      'q.plugin.json', MakeDataPluginBytes(DATA_ID_STR, 'Q', '1.0.0'))],
      CPluginCloudKeyUsage, 'deeplaunch', 'stable',
      '2026-05-01T00:00:00Z', '2026-05-31T00:00:00Z',
      'extra.plugin.json', MakeDataPluginBytes(DATA_ID_STR, 'Evil', '9.9.9'));
    Assert.IsFalse(LSync.SyncOnce(LOut));
    Assert.AreEqual('verify_rejected', LOut.ErrorCode);

    // 5. Commit valid gen 5, then jump clock forward 1 year -> offline startup STILL passes
    FManifestJson := BuildManifestApiResponse(5);
    FBundleZip := BuildSignedZip(5, [TPair<string, TBytes>.Create(
      'q.plugin.json', MakeDataPluginBytes(DATA_ID_STR, 'Valid5', '5.0.0'))]);
    Assert.IsTrue(LSync.SyncOnce(LOut), LOut.Message);
    Assert.AreEqual(Int64(5), FMaxSeenGen);

    FNowUtc := EncodeDateTime(2027, 6, 1, 0, 0, 0, 0);
    Assert.IsTrue(LSync.PrepareStartupPluginsDirectory(LActiveDir, LUsingCloud));
    Assert.IsTrue(LUsingCloud);

    // 6. Rollback < MaxSeenGen (gen 4) rejected
    FManifestJson := BuildManifestApiResponse(4);
    Assert.IsFalse(LSync.SyncOnce(LOut));
    Assert.AreEqual(psaSkippedRollback, LOut.Action);

    // 7. Reinstall (local dir removed) allows re-downloading == MaxSeenGen (gen 5) with matching manifest_sha256
    FNowUtc := EncodeDateTime(2026, 5, 10, 12, 0, 0, 0);
    TDirectory.Delete(TPath.Combine(LSync.VersionsDir, '5'), True);
    FManifestJson := Format(
      '{"schema":"dk.plugin.public_manifest.v1","status":"update_available","update_available":true,' +
      '"download_path":"/dk/plugins/public/releases/r5/bundle",' +
      '"release":{"release_id":"r5","generation":5,"manifest_sha256":"%s"}}',
      [LSync.CurrentState.CommittedManifestSha256]);
    FBundleZip := BuildSignedZip(5, [TPair<string, TBytes>.Create(
      'q.plugin.json', MakeDataPluginBytes(DATA_ID_STR, 'Valid5', '5.0.0'))]);
    Assert.IsTrue(LSync.SyncOnce(LOut), LOut.Message);
    Assert.AreEqual(psaHotSwappedData, LOut.Action);
  finally
    LSync.Free;
  end;
end;

procedure TPluginCloudSyncTests.Test_HostVersionVectors_MatchesSharedFixture;
var
  LPath, LText, LHost, LMin, LMax, LName: string;
  LRoot, LCaseObj: TJSONObject;
  LCases: TJSONArray;
  LExpCompat, LExpValid: Boolean;
  I: Integer;
begin
  LPath := TPath.Combine(ExtractFilePath(ParamStr(0)), '..\..\Tests\Fixtures\plugin_host_version_vectors.json');
  if not TFile.Exists(LPath) then
    LPath := TPath.Combine(ExtractFilePath(ParamStr(0)), 'Fixtures\plugin_host_version_vectors.json');
  if not TFile.Exists(LPath) then
    LPath := 'D:\_Progs\02Business\DeepBase\Tests\Fixtures\plugin_host_version_vectors.json';
  Assert.IsTrue(TFile.Exists(LPath), 'Shared fixture missing: ' + LPath);
  LText := TFile.ReadAllText(LPath, TEncoding.UTF8);
  LRoot := TJSONObject.ParseJSONValue(LText) as TJSONObject;
  try
    Assert.IsNotNull(LRoot);
    LCases := LRoot.GetValue<TJSONArray>('cases');
    Assert.AreEqual(12, LCases.Count);
    for I := 0 to LCases.Count - 1 do
    begin
      LCaseObj := LCases.Items[I] as TJSONObject;
      LName := LCaseObj.GetValue<string>('name');
      LHost := LCaseObj.GetValue<string>('host');
      LMin := LCaseObj.GetValue<string>('min');
      LMax := LCaseObj.GetValue<string>('max');
      LExpCompat := LCaseObj.GetValue<Boolean>('compatible');
      LExpValid := LCaseObj.GetValue<Boolean>('range_valid');
      Assert.AreEqual(LExpValid, IsHostVersionRangeValid(LMin, LMax), 'range_valid mismatch: ' + LName);
      Assert.AreEqual(LExpCompat, IsHostVersionCompatible(LHost, LMin, LMax), 'compatible mismatch: ' + LName);
    end;
  finally
    LRoot.Free;
  end;
end;

procedure TPluginCloudSyncTests.Test_PortableMode_ZeroHkcu_And_HighWaterAnchor;
var
  LStore: TPluginHighWaterStore;
  LAnchor: THighWaterAnchor;
  LExtGen: Int64;
  LExtSha, LCustomReg: string;
begin
  LExtGen := 7;
  LExtSha := StringOfChar('a', 64);
  LCustomReg := 'Software\DeepKit\UnitTestShouldNeverExist\PluginSlots\stable-v1';
  LStore := TPluginHighWaterStore.Create('ut_portable', 'stable-v1', True, LCustomReg);
  try
    Assert.IsTrue(LStore.PortableMode);
    LAnchor := LStore.Reconcile(5, StringOfChar('b', 64), 3,
      function: Int64 begin Result := LExtGen; end,
      function: string begin Result := LExtSha; end);
    Assert.IsFalse(LAnchor.ConflictDetected);
    Assert.AreEqual(Int64(7), LAnchor.MaxSeenGen);
    Assert.AreEqual(LExtSha, LAnchor.MaxSeenSha256);

    // Same gen with differing digest must flag conflict
    LAnchor := LStore.Reconcile(7, StringOfChar('c', 64), 0,
      function: Int64 begin Result := LExtGen; end,
      function: string begin Result := LExtSha; end);
    Assert.IsTrue(LAnchor.ConflictDetected, 'Same-gen differing digest must conflict');

    // Persist in portable mode updates DB callbacks only
    Assert.IsTrue(LStore.Persist(9, StringOfChar('d', 64),
      procedure(G: Int64) begin LExtGen := G; end,
      procedure(S: string) begin LExtSha := S; end));
    Assert.AreEqual(Int64(9), LExtGen);
    Assert.AreEqual(StringOfChar('d', 64), LExtSha);
  finally
    LStore.Free;
  end;
end;

procedure TPluginCloudSyncTests.Test_SlotLocks_TrialOwnerLease_ReaderLease_And_GcProtectsLeasedGen;
var
  LSlotDir, LLeasesDir: string;
  LLock1, LLock2: TPluginSlotFileLock;
  LTrial1, LTrial2: TPluginTrialOwnerLease;
  LReader: TPluginGenerationReaderLease;
  LStorage, LFallback, LGen1Dir: string;
  LSync: TPluginCloudSyncClient;
  LOut: TPluginSyncOutcome;
begin
  LSlotDir := TPath.Combine(FTempRoot, 'locks');
  LLeasesDir := TPath.Combine(LSlotDir, 'leases');
  LLock1 := TPluginSlotFileLock.Create(TPath.Combine(LSlotDir, 'slot.lock'));
  LLock2 := TPluginSlotFileLock.Create(TPath.Combine(LSlotDir, 'slot.lock'));
  try
    Assert.IsTrue(LLock1.TryAcquire);
    Assert.IsFalse(LLock2.TryAcquire, 'Second exclusive slot lock must fail non-blocking');
    LLock1.Release;
    Assert.IsTrue(LLock2.TryAcquire);
  finally
    LLock2.Free;
    LLock1.Free;
  end;

  LTrial1 := TPluginTrialOwnerLease.Create(TPath.Combine(LSlotDir, 'trial.owner.lease'));
  LTrial2 := TPluginTrialOwnerLease.Create(TPath.Combine(LSlotDir, 'trial.owner.lease'));
  try
    Assert.IsTrue(LTrial1.TryAcquire('a1'));
    Assert.IsTrue(LTrial2.IsHeldByOtherProcess);
    Assert.IsFalse(LTrial2.TryAcquire('a2'));
    LTrial1.Release;
    Assert.IsFalse(LTrial2.IsHeldByOtherProcess);
  finally
    LTrial2.Free;
    LTrial1.Free;
  end;

  // Verify GC skips leased old generation 1 even when MinGcAgeSec = -1 (0 age)
  LStorage := TPath.Combine(FTempRoot, 'sgc');
  LFallback := TPath.Combine(FTempRoot, 'fbgc');
  TDirectory.CreateDirectory(LFallback);
  LSync := TPluginCloudSyncClient.Create(MakeConfig(LStorage, LFallback), nil);
  LReader := TPluginGenerationReaderLease.Create(TPath.Combine(LSync.SlotRootDir, 'leases'));
  try
    FManifestJson := BuildManifestApiResponse(1);
    FBundleZip := BuildSignedZip(1, [TPair<string, TBytes>.Create(
      'q.plugin.json', MakeDataPluginBytes(DATA_ID_STR, 'G1', '1.0.0'))]);
    Assert.IsTrue(LSync.SyncOnce(LOut), LOut.Message);
    LGen1Dir := TPath.Combine(LSync.VersionsDir, '1');
    Assert.IsTrue(LReader.Acquire(1));
    Assert.IsTrue(TPluginGenerationReaderLease.IsGenerationLeased(TPath.Combine(LSync.SlotRootDir, 'leases'), 1));

    FManifestJson := BuildManifestApiResponse(2);
    FBundleZip := BuildSignedZip(2, [TPair<string, TBytes>.Create(
      'q.plugin.json', MakeDataPluginBytes(DATA_ID_STR, 'G2', '2.0.0'))]);
    Assert.IsTrue(LSync.SyncOnce(LOut), LOut.Message);
    FManifestJson := BuildManifestApiResponse(3);
    FBundleZip := BuildSignedZip(3, [TPair<string, TBytes>.Create(
      'q.plugin.json', MakeDataPluginBytes(DATA_ID_STR, 'G3', '3.0.0'))]);
    Assert.IsTrue(LSync.SyncOnce(LOut), LOut.Message);
    Assert.IsTrue(TDirectory.Exists(LGen1Dir), 'GC must preserve leased generation 1');
    LReader.Release;
    Assert.IsFalse(TPluginGenerationReaderLease.IsGenerationLeased(TPath.Combine(LSync.SlotRootDir, 'leases'), 1));
  finally
    LReader.Free;
    LSync.Free;
  end;
end;

procedure TPluginCloudSyncTests.Test_PackOnlyChannel_BansDll_HumanEdition_Expired_And_SkipPending;
var
  LStorage, LFallback, LDllPath: string;
  LCfg: TPluginCloudSyncConfig;
  LSync: TPluginCloudSyncClient;
  LOut: TPluginSyncOutcome;
  LValidated, LCommitted: Boolean;
  LGetCount: Integer;
begin
  Assert.AreEqual('2026-12-29 版', FormatPluginHumanEdition('2026-12-29T00:00:00Z', 1));
  Assert.AreEqual('2026-12-29 版 · #4', FormatPluginHumanEdition('2026-12-29T00:00:00Z', 4));

  LStorage := TPath.Combine(FTempRoot, 'spack');
  LFallback := TPath.Combine(FTempRoot, 'fbpack');
  TDirectory.CreateDirectory(LFallback);
  LValidated := False;
  LCommitted := False;
  LCfg := MakeConfig(LStorage, LFallback);
  LCfg.Channel := 'pack-rules';
  LCfg.OnValidatePackJson :=
    function(AName: string; ABytes: TBytes): Boolean
    begin
      LValidated := SameText(AName, 'rules.plugin.json') and (Length(ABytes) > 10);
      Result := LValidated;
    end;
  LCfg.OnPackCommittedBytes :=
    procedure(AName: string; ABytes: TBytes)
    begin
      LCommitted := SameText(AName, 'rules.plugin.json') and (Length(ABytes) > 10);
    end;

  LSync := TPluginCloudSyncClient.Create(LCfg, nil);
  try
    // Server status="expired" returns psaExpiredRelease without quarantine
    FManifestJson := BuildManifestApiResponse(1, 'expired', False);
    Assert.IsFalse(LSync.SyncOnce(LOut));
    Assert.AreEqual(psaExpiredRelease, LOut.Action);
    Assert.AreEqual<Integer>(0, Length(LSync.CurrentState.Quarantined));

    // Native DLL inside pack-* channel MUST be rejected
    LDllPath := FindSampleDllPath;
    if LDllPath <> '' then
    begin
      FManifestJson := BuildManifestApiResponse(1);
      FBundleZip := BuildSignedZip(1, [TPair<string, TBytes>.Create(
        'SampleTaskDll.dll', TFile.ReadAllBytes(LDllPath))],
        CPluginCloudKeyUsage, 'deeplaunch', 'pack-rules');
      Assert.IsFalse(LSync.SyncOnce(LOut));
      Assert.AreEqual('zip_rejected', LOut.ErrorCode);
    end;

    // Valid pack-rules bundle triggers in-memory validate + commit callbacks and HumanEdition
    FManifestJson := BuildManifestApiResponse(2);
    FBundleZip := BuildSignedZip(2, [TPair<string, TBytes>.Create(
      'rules.plugin.json', MakeDataPluginBytes(DATA_ID_STR, 'Rules2', '2.0.0'))],
      CPluginCloudKeyUsage, 'deeplaunch', 'pack-rules');
    Assert.IsTrue(LSync.SyncOnce(LOut), LOut.Message);
    Assert.IsTrue(LValidated);
    Assert.IsTrue(LCommitted);
    Assert.AreEqual('2026-05-01 版 · #2', LOut.HumanEdition);
  finally
    LSync.Free;
  end;

  // Verify PendingGen skips duplicate bundle download on re-poll (fresh client anchor)
  FMaxSeenGen := 0;
  LGetCount := 0;
  LCfg := MakeConfig(TPath.Combine(FTempRoot, 'spend'), LFallback);
  LCfg.HttpGetBytes :=
    function(const AUrl: string; ATimeoutMs: Integer): TBytes
    begin
      if Pos('/manifest', AUrl) > 0 then
        Result := TEncoding.UTF8.GetBytes(FManifestJson)
      else
      begin
        Inc(LGetCount);
        Result := FBundleZip;
      end;
    end;
  LDllPath := FindSampleDllPath;
  if LDllPath <> '' then
  begin
    LSync := TPluginCloudSyncClient.Create(LCfg, nil);
    try
      FManifestJson := BuildManifestApiResponse(1);
      FBundleZip := BuildSignedZip(1, [TPair<string, TBytes>.Create(
        'SampleTaskDll.dll', TFile.ReadAllBytes(LDllPath))]);
      Assert.IsTrue(LSync.SyncOnce(LOut), LOut.Message);
      Assert.AreEqual(psaPendingRestart, LOut.Action);
      Assert.AreEqual(1, LGetCount);
      FManifestJson := Format(
        '{"schema":"dk.plugin.public_manifest.v1","status":"update_available","update_available":true,' +
        '"download_path":"/dk/plugins/public/releases/r1/bundle",' +
        '"release":{"release_id":"r1","generation":1,"manifest_sha256":"%s"}}',
        [LSync.CurrentState.PendingManifestSha256]);
      Assert.IsTrue(LSync.SyncOnce(LOut), LOut.Message);
      Assert.AreEqual(psaPendingRestart, LOut.Action);
      Assert.AreEqual(1, LGetCount, 'Already-staged pending_gen must not re-download');
    finally
      LSync.Free;
    end;
  end;
end;

procedure TPluginCloudSyncTests.Test_BeginShutdown_StopsWorkerCleanlyUnderOneSecond;
var
  LCfg: TPluginCloudSyncConfig;
  LSync: TPluginCloudSyncClient;
  LUnblock: TEvent;
  LStartTick: UInt64;
begin
  LUnblock := TEvent.Create(nil, True, False, '');
  try
    LCfg := MakeConfig(TPath.Combine(FTempRoot, 'sshut'), TPath.Combine(FTempRoot, 'fbshut'));
    TDirectory.CreateDirectory(LCfg.FallbackPluginsDir);
    LCfg.HttpGetBytes :=
      function(const AUrl: string; ATimeoutMs: Integer): TBytes
      begin
        LUnblock.WaitFor(200);
        Result := TEncoding.UTF8.GetBytes(BuildManifestApiResponse(1, 'none', False));
      end;
    LSync := TPluginCloudSyncClient.Create(LCfg, nil);
    try
      LSync.StartAutoSync;
      LSync.CheckNowAsync;
      Sleep(50);
      LStartTick := GetTickCount64;
      LSync.BeginShutdown;
      LUnblock.SetEvent;
      LSync.StopAutoSync;
      Assert.IsTrue((GetTickCount64 - LStartTick) < 1000, 'Shutdown must complete < 1s');
    finally
      LSync.Free;
    end;
  finally
    LUnblock.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TPluginCloudSyncTests);

end.
