unit Test.DeepBase.Desktop.CuWp1;

{ ============================================================================
  Test.DeepBase.Desktop.CuWp1 - CU-WP1 V3.1 底座加固全量回归夹具
  覆盖：穷举枚举与信任根隔离、JCS 全表多槽位共存、老板裁决 #1/#2/#4、
  7 态漂移诊断、四零候选探测、三态无 LLM 回读与静态行数/依赖红线。
  ============================================================================ }

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  DUnitX.TestFramework,
  System.SysUtils,
  System.Classes,
  System.Types,
  System.IOUtils,
  System.JSON,
  System.DateUtils,
  System.Zip,
  System.RTTI,
  Winapi.Windows,
  Vcl.Graphics,
  FireDAC.Comp.Client,
  FireDAC.Phys.SQLite,
  DeepBase.Crypto.Hash,
  DeepBase.Crypto.RSA,
  DeepBase.Crypto.JCS,
  DeepBase.Manifest.Verifier,
  DeepBase.ICS.Contracts,
  DeepBase.Platform.Win32.WindowFinder,
  DeepBase.Desktop.Perception.ColorMatch,
  DeepBase.Desktop.Perception.OcrWinRt,
  DeepBase.Desktop.Perception.Readback,
  DeepBase.Desktop.Actor.Types,
  DeepBase.Desktop.Actor.Binding,
  DeepBase.Desktop.Actor.ProfileStore,
  DeepBase.Desktop.Actor.Calibration,
  DeepBase.Desktop.Actor.DispatchLedger,
  DeepBase.Desktop.Actor.CandidateProbe,
  DeepBase.Desktop.Actor.Locators,
  DeepBase.Desktop.Actor.Locator.WebDom,
  DeepBase.Desktop.Actor.Engine,
  Da001.TestKit;

{$I DesktopActor\CuWp1.TestKeys.inc}

  type
    [TestFixture]
    TTestDesktopCuWp1 = class
    public
      [Test]
      procedure Test_CuWp1_ExhaustiveEnums_And_IsolatedRoots;
      [Test]
      procedure Test_CuWp1_JcsMultiSlot_Coexistence_Cleanup_And_Binding;
      [Test]
      procedure Test_CuWp1_UserSelf_Policy_Decision1_And_RemoteSanitize;
      [Test]
      procedure Test_CuWp1_RevocationWindow_30DayOffline_Decision4;
      [Test]
      procedure Test_CuWp1_DriftDiagnose_SevenStates;
      [Test]
      procedure Test_CuWp1_CandidateProbe_FourZero_And_PositiveSemantic;
      [Test]
      procedure Test_CuWp1_Readback_ThreeState_NoLlm;
      [Test]
      procedure Test_CuWp1_StaticBoundaries_LineCounts_And_Imports;
      [Test]
      procedure Test_CuWp1_Cancellation_Win32_And_WebDomCdp;
      [Test]
      procedure Test_CuWp1_LegacyDbUpgrade_And_WatermarkIsolation;
    end;

implementation

type
  TFakeUiaBackend = class(TInterfacedObject, IUiaReadbackBackend)
  public
    ReturnBool: Boolean;
    RaiseOnCall: Boolean;
    Outcome: TReadbackOutcome;
    Source: TReadbackSource;
    Text: string;
    Err: string;
    function TryRead(const AReq: TReadbackRequest;
      out AOutcome: TReadbackOutcome; out ASource: TReadbackSource;
      out AText, AError: string): Boolean;
  end;

  TFakeOcrProvider = class(TInterfacedObject, IDesktopOcrProvider)
  public
    ResultText: string;
    RaiseOnCall: Boolean;
    function GetName: string;
    function IsAvailable: Boolean;
    function RecognizeBgra(const ABgra: TBytes; AWidth, AHeight: Integer): TDesktopOcrResult;
    function RecognizePixelBuffer(const ABuf: TPixelBuffer;
      AAutoUpscale: Boolean = True;
      AInvertRetryOnEmpty: Boolean = True): TDesktopOcrResult;
  end;

  TFakeWebDomExec = class(TInterfacedObject, IWebDomExecutor, IWebDomDispatchStateAware)
  public
    DispatchCalls: Integer;
    LastState: TGuiDispatchState;
    function ExecuteScript(const AScript: string;
      const AArgs: TArray<TValue>): TValue;
    function ExecuteDispatch(const APayloadJson: string): Boolean;
    function ExecuteDispatchEx(const APayloadJson: string;
      out ADispatchState: TGuiDispatchState): Boolean;
    function GetLastDispatchState: TGuiDispatchState;
  end;

function TFakeUiaBackend.TryRead(const AReq: TReadbackRequest;
  out AOutcome: TReadbackOutcome; out ASource: TReadbackSource;
  out AText, AError: string): Boolean;
begin
  if RaiseOnCall then
    raise Exception.Create('uia boom');
  Result := ReturnBool;
  AOutcome := Outcome;
  ASource := Source;
  AText := Text;
  AError := Err;
end;

function TFakeOcrProvider.GetName: string;
begin
  Result := 'FakeOcr';
end;

function TFakeOcrProvider.IsAvailable: Boolean;
begin
  Result := not RaiseOnCall;
end;

function TFakeOcrProvider.RecognizeBgra(const ABgra: TBytes;
  AWidth, AHeight: Integer): TDesktopOcrResult;
begin
  Result := Default(TDesktopOcrResult);
  if RaiseOnCall then
    raise Exception.Create('ocr unavailable');
  if ResultText = '' then
    Result.Outcome := ocrEmptyText
  else
  begin
    Result.Outcome := ocrOk;
    Result.Text := ResultText;
    Result.NormalizedText := ResultText;
  end;
end;

function TFakeOcrProvider.RecognizePixelBuffer(const ABuf: TPixelBuffer;
  AAutoUpscale, AInvertRetryOnEmpty: Boolean): TDesktopOcrResult;
begin
  Result := RecognizeBgra(nil, ABuf.Width, ABuf.Height);
end;

function TFakeWebDomExec.ExecuteScript(const AScript: string;
  const AArgs: TArray<TValue>): TValue;
begin
  Result := TValue.Empty;
end;

function TFakeWebDomExec.ExecuteDispatch(const APayloadJson: string): Boolean;
begin
  Inc(DispatchCalls);
  LastState := gdsDispatched;
  Result := True;
end;

function TFakeWebDomExec.ExecuteDispatchEx(const APayloadJson: string;
  out ADispatchState: TGuiDispatchState): Boolean;
begin
  Inc(DispatchCalls);
  ADispatchState := gdsDispatched;
  LastState := gdsDispatched;
  Result := True;
end;

function TFakeWebDomExec.GetLastDispatchState: TGuiDispatchState;
begin
  Result := LastState;
end;

function FindWorktreeRootLocal: string;
var
  LDir: string;
begin
  Result := GetCurrentDir;
  LDir := ExcludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0)));
  while LDir <> '' do
  begin
    if TFile.Exists(TPath.Combine(LDir, 'DeepBaseDesktopActor.dpk')) then
    begin
      Result := LDir;
      Break;
    end;
    if TPath.GetDirectoryName(LDir) = LDir then
      Break;
    LDir := TPath.GetDirectoryName(LDir);
  end;
end;

function BuildSignedPackEx(const AProfileJson: string; AGeneration: Int64;
  const AKeyId, AAlg, APrivPem: string; AExpiresInDays: Integer = 365): TBytes;
var
  LManifest, LSigning, LFile, LAbi: TJSONObject;
  LFiles: TJSONArray;
  LSigner: TRSASigner;
  LSignature, LCanon: string;
  LZip: TZipFile;
  LMs, LTmp: TMemoryStream;
  LProfileBytes, LManifestBytes: TBytes;
  LPair: TJSONPair;
  LNowUtc: TDateTime;
begin
  LNowUtc := TTimeZone.Local.ToUniversalTime(Now);
  LProfileBytes := FakeText(AProfileJson);
  LManifest := TJSONObject.Create;
  try
    LManifest.AddPair('signing_key_id', AKeyId);
    LManifest.AddPair('algorithm', AAlg);
    LManifest.AddPair('generation', TJSONNumber.Create(AGeneration));
    LManifest.AddPair('issued_at', DateToISO8601(IncSecond(LNowUtc, -10), True));
    LManifest.AddPair('expires_at', DateToISO8601(IncDay(LNowUtc, AExpiresInDays), True));
    LAbi := TJSONObject.Create;
    LAbi.AddPair('major', TJSONNumber.Create(1));
    LAbi.AddPair('minor', TJSONNumber.Create(1));
    LManifest.AddPair('abi', LAbi);
    LFiles := TJSONArray.Create;
    LFile := TJSONObject.Create;
    LFile.AddPair('path', 'profile.json');
    LFile.AddPair('sha256', Sha256HexOf(LProfileBytes));
    LFiles.AddElement(LFile);
    LManifest.AddPair('files', LFiles);
    LSigning := TJSONObject.Create;
    try
      for LPair in LManifest do
        if not SameText(LPair.JsonString.Value, 'signature') then
          LSigning.AddPair(LPair.Clone as TJSONPair);
      LCanon := TJsonCanonicalizer.Canonicalize(LSigning);
    finally
      LSigning.Free;
    end;
    LSigner := TRSASigner.Create;
    try
      Assert.IsTrue(LSigner.LoadPrivateKeyPEM(APrivPem), LSigner.LastError);
      LSignature := LSigner.Sign(LCanon);
    finally
      LSigner.Free;
    end;
    LManifest.AddPair('signature', LSignature);
    LManifestBytes := FakeText(LManifest.ToJSON);
  finally
    LManifest.Free;
  end;
  LMs := TMemoryStream.Create;
  LZip := TZipFile.Create;
  try
    LZip.Open(LMs, zmWrite);
    LTmp := TMemoryStream.Create;
    try
      LTmp.WriteBuffer(LProfileBytes[0], Length(LProfileBytes));
      LTmp.Position := 0;
      LZip.Add(LTmp, 'profile.json');
    finally
      LTmp.Free;
    end;
    LTmp := TMemoryStream.Create;
    try
      LTmp.WriteBuffer(LManifestBytes[0], Length(LManifestBytes));
      LTmp.Position := 0;
      LZip.Add(LTmp, 'manifest.json');
    finally
      LTmp.Free;
    end;
    LZip.Close;
    SetLength(Result, LMs.Size);
    if LMs.Size > 0 then
    begin
      LMs.Position := 0;
      LMs.ReadBuffer(Result[0], LMs.Size);
    end;
  finally
    LZip.Free;
    LMs.Free;
  end;
end;

function MakeProfileJsonV31(const APublisherNs, AProfileKey: string;
  AGen: Int64; ADpi, AW, AH: Integer; const ATrustTier, AStage,
  AControlKey, ARisk, ALocator, ACommitMode: string;
  AHasExpectedRect: Boolean = True): string;
var
  LObj, LAbi, LCtrl, LRect: TJSONObject;
  LArr: TJSONArray;
begin
  LObj := TJSONObject.Create;
  try
    LObj.AddPair('publisher_ns', APublisherNs);
    LObj.AddPair('profile_key', AProfileKey);
    LObj.AddPair('app_id', 'cu-wp1-app');
    LObj.AddPair('app_ver_band', '1.x');
    LObj.AddPair('version', '1.0');
    LObj.AddPair('generation', TJSONNumber.Create(AGen));
    LObj.AddPair('locator_strategy', ALocator);
    LObj.AddPair('process_exe_name', 'da001-host.exe');
    LObj.AddPair('window_class', 'Da001HostWnd');
    LObj.AddPair('dpi_scale_pct', TJSONNumber.Create(ADpi));
    LObj.AddPair('expected_w', TJSONNumber.Create(AW));
    LObj.AddPair('expected_h', TJSONNumber.Create(AH));
    LObj.AddPair('os_major', TJSONNumber.Create(10));
    LObj.AddPair('geometry_origin', 'client_physical_px');
    LObj.AddPair('trust_tier', ATrustTier);
    LObj.AddPair('promotion_stage', AStage);
    LObj.AddPair('calibrator_id', 'cal-1');
    if ATrustTier = 'prod' then
      LObj.AddPair('approver_id', 'appr-1')
    else
      LObj.AddPair('approver_id', '');
    LAbi := TJSONObject.Create;
    LAbi.AddPair('major', TJSONNumber.Create(1));
    LAbi.AddPair('minor', TJSONNumber.Create(1));
    LObj.AddPair('abi', LAbi);
    LArr := TJSONArray.Create;
    LCtrl := TJSONObject.Create;
    LCtrl.AddPair('control_key', AControlKey);
    LCtrl.AddPair('risk_level', ARisk);
    LCtrl.AddPair('locator_kind', ALocator);
    if ACommitMode <> '' then
      LCtrl.AddPair('commit_guard_mode', ACommitMode);
    if ALocator = 'web_dom' then
    begin
      LCtrl.AddPair('web_selector', '#submit');
      LCtrl.AddPair('web_action_mode', 'cdp_dom_dispatch');
    end;
    if AHasExpectedRect then
    begin
      LRect := TJSONObject.Create;
      LRect.AddPair('x', TJSONNumber.Create(100));
      LRect.AddPair('y', TJSONNumber.Create(110));
      LRect.AddPair('w', TJSONNumber.Create(40));
      LRect.AddPair('h', TJSONNumber.Create(40));
      LCtrl.AddPair('expected_rect_rel', LRect);
      LCtrl.AddPair('layout_tolerance_px', TJSONNumber.Create(6));
    end;
    LArr.AddElement(LCtrl);
    LObj.AddPair('controls', LArr);
    Result := LObj.ToJSON;
  finally
    LObj.Free;
  end;
end;

procedure TTestDesktopCuWp1.Test_CuWp1_ExhaustiveEnums_And_IsolatedRoots;
var
  LTier: TGuiTrustTier;
  LStage: TGuiPromotionStage;
  LStore: TGuiProfileStore;
  LDir, LMsg: string;
  LBundle: TGuiProfileBundle;
  LV, LVOut: TGuiGateVerdict;
  LNow: TDateTime;
  LUserKey: TUserSelfTrustedKey;
  LProfJson: string;
begin
  Assert.IsFalse(TryStrToGuiTrustTier('mystery', LTier));
  Assert.AreEqual(Ord(gttUnknown), Ord(LTier));
  Assert.AreEqual(Ord(gttUnknown), Ord(StrToGuiTrustTier('mystery', gttProd)));
  Assert.IsFalse(TryStrToGuiPromotionStage('shadow', LStage));
  Assert.AreEqual(Ord(gpsUnknown), Ord(LStage));
  Assert.AreEqual(Ord(gpsUnknown), Ord(StrToGuiPromotionStage('shadow', gpsProd)));
  Assert.IsTrue(TryStrToGuiTrustTier('user_self', LTier));
  Assert.AreEqual(Ord(gttUserSelf), Ord(LTier));

  LNow := TTimeZone.Local.ToUniversalTime(Now);
  LStore := NewTestStore(LDir);
  try
    LStore.SetCurrentUserSidProvider(function: string begin Result := 'S-1-5-21-1001'; end);
    LUserKey := Default(TUserSelfTrustedKey);
    LUserKey.KeyId := 'user-self-key-1';
    LUserKey.Algorithm := 'user-self-rsa-sha256';
    LUserKey.PublicKeyData := USER_SELF_TEST_PUBLIC_PEM;
    LUserKey.OwnerSid := 'S-1-5-21-1001';
    LUserKey.PublisherNs := 'user_alice';
    LStore.AddUserSelfTrustedKey(LUserKey);

    // prod key must be rejected for user_self tier right at InstallPack time
    LProfJson := MakeProfileJsonV31('user_alice', 'self.isolated', 1, 100, 800, 600,
      'user_self', 'local_approved', 'btn', 'read', 'visual_map', '');
    LV := LStore.InstallPack(BuildSignedPackEx(LProfJson, 1, Da001TestKeyId,
      'user-self-rsa-sha256', TEST_PRIVATE_PEM), LMsg);
    Assert.AreEqual(Ord(gvSignatureInvalid), Ord(LV));

    // user_self key in official publisher_ns must be rejected
    LProfJson := MakeProfileJsonV31('official', 'self.badns', 1, 100, 800, 600,
      'user_self', 'local_approved', 'btn', 'read', 'visual_map', '');
    LV := LStore.InstallPack(BuildSignedPackEx(LProfJson, 1, 'user-self-key-1',
      'user-self-rsa-sha256', USER_SELF_TEST_PRIVATE_PEM), LMsg);
    Assert.AreEqual(Ord(gvTrustTierRejected), Ord(LV));

    // user_self key with matching owner SID + non-official ns loads cleanly
    LProfJson := MakeProfileJsonV31('user_alice', 'self.ok', 1, 100, 800, 600,
      'user_self', 'local_approved', 'btn', 'read', 'visual_map', '');
    LV := LStore.InstallPack(BuildSignedPackEx(LProfJson, 1, 'user-self-key-1',
      'user-self-rsa-sha256', USER_SELF_TEST_PRIVATE_PEM), LMsg);
    Assert.AreEqual(Ord(gvOk), Ord(LV), LMsg);
    LBundle := Default(TGuiProfileBundle);
    LV := LStore.LoadVerifiedProfile('self.ok', LNow, LBundle, LVOut, LMsg);
    try
      Assert.AreEqual(Ord(gvOk), Ord(LV), LMsg);
      Assert.AreEqual(Ord(gttUserSelf), Ord(LBundle.TrustTier));
    finally
      FreeAndNil(LBundle.Templates);
    end;
    // Wrong SID fails closed on user_self root
    LStore.SetCurrentUserSidProvider(function: string begin Result := 'S-1-5-21-9999'; end);
    LBundle := Default(TGuiProfileBundle);
    LV := LStore.LoadVerifiedProfile('self.ok', LNow, LBundle, LVOut, LMsg);
    FreeAndNil(LBundle.Templates);
    Assert.AreEqual(Ord(gvSignatureInvalid), Ord(LV));

    // Real Ed25519 domain separation: prefixed signature passes, raw unprefixed signature fails
    Assert.IsTrue(C_USER_SELF_ED25519_DOMAIN_PREFIX <> '');
    LStore.SetCurrentUserSidProvider(function: string begin Result := 'S-1-5-21-1001'; end);
    LUserKey.KeyId := 'user-self-ed-real';
    LUserKey.Algorithm := 'user-self-ed25519';
    LUserKey.PublicKeyData := USER_SELF_ED25519_PUB_B64;
    LUserKey.OwnerSid := 'S-1-5-21-1001';
    LUserKey.PublisherNs := 'user_alice';
    LStore.AddUserSelfTrustedKey(LUserKey);

    var LEdManifestObj: string;
    var LEdProfileJson: string;
    var LEdZip: TZipFile;
    var LEdMs, LEdTmp: TMemoryStream;
    var LEdPackBytes, LEdProfBytes, LEdManBytes: TBytes;
    var LEdSha: string;
    LEdProfileJson := MakeProfileJsonV31('user_alice', 'self.edsep', 1, 100, 800, 600,
      'user_self', 'local_approved', 'btn', 'read', 'visual_map', '');
    LEdProfBytes := FakeText(LEdProfileJson);
    LEdSha := StringOfChar('0', 64);
    LEdManifestObj := '{"abi":{"major":1,"minor":1},"algorithm":"user-self-ed25519","expires_at":"2035-01-01T00:00:00Z",' +
      '"files":[{"path":"profile.json","sha256":"' + LEdSha + '"}],"generation":1,"issued_at":"2025-01-01T00:00:00Z",' +
      '"signature":"' + USER_SELF_ED25519_MANIFEST_RAW_SIG + '","signing_key_id":"user-self-ed-real"}';
    LEdManBytes := FakeText(LEdManifestObj);
    LEdMs := TMemoryStream.Create;
    LEdZip := TZipFile.Create;
    try
      LEdZip.Open(LEdMs, zmWrite);
      LEdTmp := TMemoryStream.Create;
      try LEdTmp.WriteBuffer(LEdProfBytes[0], Length(LEdProfBytes)); LEdTmp.Position := 0; LEdZip.Add(LEdTmp, 'profile.json'); finally LEdTmp.Free; end;
      LEdTmp := TMemoryStream.Create;
      try LEdTmp.WriteBuffer(LEdManBytes[0], Length(LEdManBytes)); LEdTmp.Position := 0; LEdZip.Add(LEdTmp, 'manifest.json'); finally LEdTmp.Free; end;
      LEdZip.Close;
      SetLength(LEdPackBytes, LEdMs.Size);
      if LEdMs.Size > 0 then begin LEdMs.Position := 0; LEdMs.ReadBuffer(LEdPackBytes[0], LEdMs.Size); end;
    finally LEdZip.Free; LEdMs.Free; end;
    Assert.AreEqual(Ord(gvSignatureInvalid), Ord(LStore.InstallPack(LEdPackBytes, LMsg)));

    // Domain-separated signature MUST pass InstallPack verification (proving prefix enforcement)
    LEdManifestObj := '{"abi":{"major":1,"minor":1},"algorithm":"user-self-ed25519","expires_at":"2035-01-01T00:00:00Z",' +
      '"files":[{"path":"profile.json","sha256":"' + LEdSha + '"}],"generation":1,"issued_at":"2025-01-01T00:00:00Z",' +
      '"signature":"' + USER_SELF_ED25519_MANIFEST_PREFIXED_SIG + '","signing_key_id":"user-self-ed-real"}';
    LEdManBytes := FakeText(LEdManifestObj);
    LEdMs := TMemoryStream.Create;
    LEdZip := TZipFile.Create;
    try
      LEdZip.Open(LEdMs, zmWrite);
      LEdTmp := TMemoryStream.Create;
      try LEdTmp.WriteBuffer(LEdProfBytes[0], Length(LEdProfBytes)); LEdTmp.Position := 0; LEdZip.Add(LEdTmp, 'profile.json'); finally LEdTmp.Free; end;
      LEdTmp := TMemoryStream.Create;
      try LEdTmp.WriteBuffer(LEdManBytes[0], Length(LEdManBytes)); LEdTmp.Position := 0; LEdZip.Add(LEdTmp, 'manifest.json'); finally LEdTmp.Free; end;
      LEdZip.Close;
      SetLength(LEdPackBytes, LEdMs.Size);
      if LEdMs.Size > 0 then begin LEdMs.Position := 0; LEdMs.ReadBuffer(LEdPackBytes[0], LEdMs.Size); end;
    finally LEdZip.Free; LEdMs.Free; end;
    Assert.AreEqual(Ord(gvOk), Ord(LStore.InstallPack(LEdPackBytes, LMsg)), LMsg);
  finally
    LStore.Free;
    if TDirectory.Exists(LDir) then
      TDirectory.Delete(LDir, True);
  end;
end;

procedure TTestDesktopCuWp1.Test_CuWp1_JcsMultiSlot_Coexistence_Cleanup_And_Binding;
var
  LStore: TGuiProfileStore;
  LDir, LMsg, LProfA, LProfB, LSlotA, LSlotB, LShaA, LShaB: string;
  LBundleA, LBundleB: TGuiProfileBundle;
  LBindA, LBindB, LBindBad: TReleaseBinding;
  LV, LVOut: TGuiGateVerdict;
  LNow: TDateTime;
  LCleaned: Integer;
begin
  LNow := TTimeZone.Local.ToUniversalTime(Now);
  LStore := NewTestStore(LDir);
  try
    LProfA := MakeProfileJsonV31('official', 'shared.multi', 1, 100, 800, 600,
      'prod', 'prod', 'btn', 'read', 'visual_map', '');
    LProfB := MakeProfileJsonV31('official', 'shared.multi', 1, 150, 1200, 900,
      'prod', 'prod', 'btn', 'read', 'visual_map', '');
    LSlotA := ComputeSlotKey('shared.multi', '1.x', 100, 800, 600, 'official');
    LSlotB := ComputeSlotKey('shared.multi', '1.x', 150, 1200, 900, 'official');
    Assert.IsTrue((Pos('|', LSlotA) = 0) and (Pos('|', LSlotB) = 0));
    Assert.AreNotEqual(LSlotA, LSlotB);

    LShaA := Sha256HexOf(FakeText(LProfA));
    LShaB := Sha256HexOf(FakeText(LProfB));
    Assert.AreEqual(Ord(gvOk), Ord(LStore.InstallPack(BuildSignedPackEx(LProfA, 1,
      Da001TestKeyId, CManifestAlgorithmRsaSha256, TEST_PRIVATE_PEM), LMsg)), LMsg);
    Assert.AreEqual(Ord(gvOk), Ord(LStore.InstallPack(BuildSignedPackEx(LProfB, 1,
      Da001TestKeyId, CManifestAlgorithmRsaSha256, TEST_PRIVATE_PEM), LMsg)), LMsg);

    // Ambiguous unbound lookup across two slots must fail with gvBindingMismatch
    LBundleA := Default(TGuiProfileBundle);
    LV := LStore.LoadVerifiedProfile('shared.multi', LNow, LBundleA, LVOut, LMsg);
    FreeAndNil(LBundleA.Templates);
    Assert.AreEqual(Ord(gvBindingMismatch), Ord(LV));

    // CleanupStaleArtifacts grouped by (publisher_ns, slot_key) keeps both active slots
    LCleaned := LStore.CleanupStaleArtifacts(30);
    Assert.AreEqual(0, LCleaned);

    LBindA := Default(TReleaseBinding);
    LBindA.PublisherNs := 'official'; LBindA.SlotKey := LSlotA;
    LBindA.ProfileKey := 'shared.multi'; LBindA.ProfileGen := 1;
    LBindA.ProfileSha256 := LShaA; LBindA.BindingGen := 1; LBindA.TrustTier := gttProd;
    LBindB := LBindA;
    LBindB.SlotKey := LSlotB; LBindB.ProfileSha256 := LShaB;

    LBundleA := Default(TGuiProfileBundle);
    LBundleB := Default(TGuiProfileBundle);
    try
      Assert.AreEqual(Ord(gvOk), Ord(LStore.LoadVerifiedProfileByBinding(LBindA, LNow, LBundleA, LVOut, LMsg)), LMsg);
      Assert.AreEqual(Ord(gvOk), Ord(LStore.LoadVerifiedProfileByBinding(LBindB, LNow, LBundleB, LVOut, LMsg)), LMsg);
      Assert.AreEqual(100, LBundleA.DpiScalePct);
      Assert.AreEqual(150, LBundleB.DpiScalePct);
    finally
      FreeAndNil(LBundleA.Templates);
      FreeAndNil(LBundleB.Templates);
    end;

    // Revoking slot A must leave slot B active
    LStore.RevokeProfileSlot('official', LSlotA, 'shared.multi', 1, 'bad-a', LNow);
    LBundleA := Default(TGuiProfileBundle);
    LV := LStore.LoadVerifiedProfileByBinding(LBindA, LNow, LBundleA, LVOut, LMsg);
    FreeAndNil(LBundleA.Templates);
    Assert.AreEqual(Ord(gvProfileRevoked), Ord(LV));
    LBundleB := Default(TGuiProfileBundle);
    LV := LStore.LoadVerifiedProfileByBinding(LBindB, LNow, LBundleB, LVOut, LMsg);
    FreeAndNil(LBundleB.Templates);
    Assert.AreEqual(Ord(gvOk), Ord(LV), LMsg);

    // Wrong sha256 binding must return gvBindingMismatch
    LBindBad := LBindB;
    LBindBad.ProfileSha256 := StringOfChar('0', 64);
    LBundleB := Default(TGuiProfileBundle);
    LV := LStore.LoadVerifiedProfileByBinding(LBindBad, LNow, LBundleB, LVOut, LMsg);
    FreeAndNil(LBundleB.Templates);
    Assert.AreEqual(Ord(gvBindingMismatch), Ord(LV));

    // Per-slot circuit isolation: tripping slot A does not open slot B
    LStore.RecordGateFailure('shared.multi', 'btn', 1, True, 1, LNow, LSlotA);
    Assert.IsTrue(LStore.IsCircuitOpen('shared.multi', 1, 'btn', LNow, LSlotA));
    Assert.IsFalse(LStore.IsCircuitOpen('shared.multi', 1, 'btn', LNow, LSlotB));
    LStore.ResetCircuit('shared.multi', 1, 'btn', LSlotA);
    Assert.IsFalse(LStore.IsCircuitOpen('shared.multi', 1, 'btn', LNow, LSlotA));
  finally
    LStore.Free;
    if TDirectory.Exists(LDir) then
      TDirectory.Delete(LDir, True);
  end;
end;

procedure TTestDesktopCuWp1.Test_CuWp1_UserSelf_Policy_Decision1_And_RemoteSanitize;
var
  LStore: TGuiProfileStore;
  LDir, LMsg, LProfCommit, LProfDry, LSlotCommit, LSlotDry, LErr: string;
  LUserKey: TUserSelfTrustedKey;
  LPol, LLoaded: TUserSelfPolicyRecord;
  LDev: TFakeDevice;
  LLoc: TFakeLocator;
  LEnv: TTestEnv;
  LEngine: TGuiActionEngine;
  LLedger: TCuDispatchLedger;
  LReq: TGuiActionRequest;
  LRes: TGuiActionResult;
  LConfirmCalls, LPostCalls: Integer;
  LNow: TDateTime;
  LFrame: TIcsPreviewEnvFrame;
begin
  LNow := TTimeZone.Local.ToUniversalTime(Now);
  LStore := NewTestStore(LDir);
  LDev := TFakeDevice.Create;
  LLoc := TFakeLocator.Create(glkVisualMap);
  LEnv := TTestEnv.Create;
  LLedger := TCuDispatchLedger.Create(TPath.Combine(LDir, 'cu_dispatch_ledger.db'));
  LEngine := TGuiActionEngine.Create(LStore, LDev);
  try
    LStore.SetCurrentUserSidProvider(function: string begin Result := 'S-1-5-21-5555'; end);
    LEngine.SetCurrentUserSidProvider(function: string begin Result := 'S-1-5-21-5555'; end);
    LEngine.SetLiveWindowGateEnabled(False);
    LEngine.SetEnvProvider(LEnv.Provider);
    LEngine.RegisterLocator(glkVisualMap, LLoc);
    LEngine.SetDispatchLedger(LLedger);
    LPostCalls := 0;
    LEngine.SetPostVerifyHook(function(const AB: TGuiProfileBundle; const AC: TGuiControlSpec;
      const AE: TGuiEnvFingerprint; const APt: TPoint; out AM: string): TGuiGateVerdict
      begin Inc(LPostCalls); AM := ''; Result := gvOk; end);
    LConfirmCalls := 0;
    LEngine.SetConfirmCallback(function(const AR: TGuiActionRequest; const APt: TPoint;
      const ARect: TRect): Boolean
      begin Inc(LConfirmCalls); Result := True; end);

    LUserKey := Default(TUserSelfTrustedKey);
    LUserKey.KeyId := 'self-k';
    LUserKey.Algorithm := 'user-self-rsa-sha256';
    LUserKey.PublicKeyData := USER_SELF_TEST_PUBLIC_PEM;
    LUserKey.OwnerSid := 'S-1-5-21-5555';
    LUserKey.PublisherNs := 'user_bob';
    LStore.AddUserSelfTrustedKey(LUserKey);

    LProfCommit := MakeProfileJsonV31('user_bob', 'bob.commit', 1, 100, 800, 600,
      'user_self', 'local_approved', 'submit', 'commit', 'visual_map', 'scoped_token');
    LSlotCommit := ComputeSlotKey('bob.commit', '1.x', 100, 800, 600, 'user_bob');
    Assert.AreEqual(Ord(gvOk), Ord(LStore.InstallPack(BuildSignedPackEx(LProfCommit, 1,
      'self-k', 'user-self-rsa-sha256', USER_SELF_TEST_PRIVATE_PEM), LMsg)), LMsg);

    // 1. Default usepConfirmCommit requires BOTH scoped grant AND human confirm popup
    LReq := Default(TGuiActionRequest);
    LReq.ActionId := 'us-def-1';
    LReq.ProfileKey := 'bob.commit';
    LReq.ControlKey := 'submit';
    Assert.IsTrue(LEngine.BuildPreviewFrame(LReq, LFrame, LRes), LRes.Message);
    LReq.HasGrant := True;
    LReq.Grant.ActionId := 'us-def-1';
    LReq.Grant.ProfileKey := 'bob.commit';
    LReq.Grant.Generation := 1;
    LReq.Grant.ControlKey := 'submit';
    LReq.Grant.Nonce := 'nonce-us-1';
    LReq.Grant.ExpiresAtUtc := IncHour(LNow, 1);
    LReq.Grant.GrantSchemaVer := 2;
    LReq.Grant.ScopeHash := Copy(LFrame.ContextBinding.InputRevision, Length('gui_scope_v2:') + 1, 200);
    LRes := LEngine.CommitClick(LReq);
    Assert.AreEqual(Ord(gvOk), Ord(LRes.Verdict), LRes.Message);
    Assert.AreEqual(1, LConfirmCalls);
    Assert.AreEqual(1, LDev.ClickCount);

    // 2. Remote import attempting autonomous mode MUST be hard-rejected; SanitizeImportedPolicy resets to confirm_commit
    LPol := Default(TUserSelfPolicyRecord);
    LPol.BindingScopeKey := LSlotCommit;
    LPol.Policy := usepFullAutonomousSelfRisk;
    LPol.AllowAutonomousCommitSelfRisk := True;
    LPol.LogonUserSid := 'S-1-5-21-5555';
    LPol.ConsentTimestampUtc := LNow;
    LPol.ConsentStatement := C_USER_SELF_RISK_CONSENT_TEXT;
    LPol.ImportedFromRemote := True;
    Assert.IsFalse(LStore.SaveUserSelfPolicy(LPol, 'S-1-5-21-5555', False, LErr));
    Assert.AreEqual('REMOTE_IMPORT_CANNOT_ENABLE_AUTONOMOUS', LErr);
    SanitizeImportedPolicy(LPol);
    Assert.IsTrue(LStore.SaveUserSelfPolicy(LPol, 'S-1-5-21-5555', False, LErr), LErr);
    Assert.IsTrue(LStore.LoadUserSelfPolicy(LSlotCommit, LLoaded, LErr), LErr);
    Assert.AreEqual(Ord(usepConfirmCommit), Ord(LLoaded.Policy));
    Assert.IsFalse(LLoaded.AllowAutonomousCommitSelfRisk);

    // 3. Explicit interactive local consent enables usepFullAutonomousSelfRisk (0 popup, post-verify & ledger still enforced)
    LPol := Default(TUserSelfPolicyRecord);
    LPol.BindingScopeKey := LSlotCommit;
    LPol.Policy := usepFullAutonomousSelfRisk;
    LPol.AllowAutonomousCommitSelfRisk := True;
    LPol.LogonUserSid := 'S-1-5-21-5555';
    LPol.ConsentTimestampUtc := LNow;
    LPol.ConsentStatement := C_USER_SELF_RISK_CONSENT_TEXT;
    LPol.ImportedFromRemote := False;
    Assert.IsTrue(LStore.SaveUserSelfPolicy(LPol, 'S-1-5-21-5555', True, LErr), LErr);

    LReq := Default(TGuiActionRequest);
    LReq.ActionId := 'us-auto-1';
    LReq.ProfileKey := 'bob.commit';
    LReq.ControlKey := 'submit';
    LRes := LEngine.CommitClick(LReq);
    Assert.AreEqual(Ord(gvOk), Ord(LRes.Verdict), LRes.Message);
    Assert.AreEqual(1, LConfirmCalls);
    Assert.AreEqual(2, LDev.ClickCount);
    Assert.AreEqual(2, LPostCalls);

    // 4. WindowClass mismatch still blocks under autonomous mode
    LEnv.Fingerprint.WindowClass := 'WrongWndClass';
    LReq.ActionId := 'us-auto-badcls';
    LRes := LEngine.CommitClick(LReq);
    Assert.AreEqual(Ord(gvWindowSizeOrDpiMismatch), Ord(LRes.Verdict));
    Assert.AreEqual(Ord(gddProcessMismatch), Ord(LRes.DriftDiagnose));
    Assert.AreEqual(2, LDev.ClickCount);
    LEnv.Fingerprint.WindowClass := 'Da001HostWnd';

    // 5. cgmDryRunStop ALWAYS blocks even under autonomous mode
    LProfDry := MakeProfileJsonV31('user_bob', 'bob.dry', 1, 100, 800, 600,
      'user_self', 'local_approved', 'submit', 'commit', 'visual_map', 'dry_run_stop');
    LSlotDry := ComputeSlotKey('bob.dry', '1.x', 100, 800, 600, 'user_bob');
    Assert.AreEqual(Ord(gvOk), Ord(LStore.InstallPack(BuildSignedPackEx(LProfDry, 1,
      'self-k', 'user-self-rsa-sha256', USER_SELF_TEST_PRIVATE_PEM), LMsg)), LMsg);
    LPol.BindingScopeKey := LSlotDry;
    Assert.IsTrue(LStore.SaveUserSelfPolicy(LPol, 'S-1-5-21-5555', True, LErr), LErr);
    LReq.ActionId := 'us-dry-1';
    LReq.ProfileKey := 'bob.dry';
    LRes := LEngine.CommitClick(LReq);
    Assert.AreEqual(Ord(gvHumanConfirmRequired), Ord(LRes.Verdict));
    Assert.AreEqual(2, LDev.ClickCount);

    // 6. grlDestructive under user_self: blocked without flag, allowed with local interactive flag, fails closed on SID mismatch
    LProfDry := MakeProfileJsonV31('user_bob', 'bob.destr', 1, 100, 800, 600,
      'user_self', 'local_approved', 'submit', 'destructive', 'visual_map', 'human_confirm');
    LSlotDry := ComputeSlotKey('bob.destr', '1.x', 100, 800, 600, 'user_bob');
    Assert.AreEqual(Ord(gvOk), Ord(LStore.InstallPack(BuildSignedPackEx(LProfDry, 1,
      'self-k', 'user-self-rsa-sha256', USER_SELF_TEST_PRIVATE_PEM), LMsg)), LMsg);
    LPol.BindingScopeKey := LSlotDry;
    LPol.AllowAutonomousDestructiveSelfRisk := False;
    Assert.IsTrue(LStore.SaveUserSelfPolicy(LPol, 'S-1-5-21-5555', True, LErr), LErr);
    LReq.ActionId := 'us-destr-off';
    LReq.ProfileKey := 'bob.destr';
    LRes := LEngine.ExecuteAction(LReq);
    Assert.AreEqual(Ord(gvHumanConfirmRequired), Ord(LRes.Verdict));
    Assert.AreEqual(2, LDev.ClickCount);

    LPol.AllowAutonomousDestructiveSelfRisk := True;
    Assert.IsTrue(LStore.SaveUserSelfPolicy(LPol, 'S-1-5-21-5555', True, LErr), LErr);
    LReq.ActionId := 'us-destr-on';
    LRes := LEngine.ExecuteAction(LReq);
    Assert.AreEqual(Ord(gvOk), Ord(LRes.Verdict), LRes.Message);
    Assert.AreEqual(3, LDev.ClickCount);
    Assert.AreEqual(3, LPostCalls);

    LEngine.SetCurrentUserSidProvider(function: string begin Result := 'S-1-5-21-8888'; end);
    LReq.ActionId := 'us-destr-badsid';
    LRes := LEngine.ExecuteAction(LReq);
    Assert.AreEqual(Ord(gvHumanConfirmRequired), Ord(LRes.Verdict));
    Assert.AreEqual(3, LDev.ClickCount);

    // 7. Cross-slot policy isolation: slot A policy MUST NOT authorize slot B even with same publisher_ns & SID
    LEngine.SetCurrentUserSidProvider(function: string begin Result := 'S-1-5-21-5555'; end);
    var LBundleX: TGuiProfileBundle := Default(TGuiProfileBundle);
    var LCtrlX: TGuiControlSpec := Default(TGuiControlSpec);
    var LNeedPop: Boolean;
    var LGateReason: string;
    LBundleX.TrustTier := gttUserSelf;
    LBundleX.PublisherNs := 'user_bob';
    LBundleX.ProfileKey := 'bob.other';
    LBundleX.AppVerBand := '1.x';
    LBundleX.DpiScalePct := 100;
    LBundleX.ExpectedW := 800;
    LBundleX.ExpectedH := 600;
    LBundleX.Generation := 1;
    LBundleX.ProfileSha256 := StringOfChar('a', 64);
    LCtrlX.RiskLevel := grlCommit;
    LCtrlX.CommitGuardMode := cgmHumanConfirm;
    Assert.AreEqual(Ord(gvOk), Ord(EvaluateUserSelfExecutionGate(LBundleX, LCtrlX, LPol, 'S-1-5-21-5555', LNeedPop, LGateReason)));
    Assert.IsTrue(LNeedPop, 'Policy bound to different slot_key must NOT waive confirm popup');

    // 8. Guard ROI + dispatch ledger dedup enforced under autonomous user_self
    LReq.ActionId := 'us-destr-on';
    LReq.ProfileKey := 'bob.destr';
    LRes := LEngine.ExecuteAction(LReq);
    Assert.AreEqual(Ord(gvCommitDuplicateBlocked), Ord(LRes.Verdict));
    Assert.AreEqual(3, LDev.ClickCount);
  finally
    LEngine.Free;
    LLedger.Free;
    LEnv.Free;
    LStore.Free;
    if TDirectory.Exists(LDir) then
      TDirectory.Delete(LDir, True);
  end;
end;

procedure TTestDesktopCuWp1.Test_CuWp1_RevocationWindow_30DayOffline_Decision4;
var
  LStore: TGuiProfileStore;
  LDir, LMsg, LProfProd, LProfSelf: string;
  LUserKey: TUserSelfTrustedKey;
  LDev: TFakeDevice;
  LLoc: TFakeLocator;
  LEnv: TTestEnv;
  LEngine: TGuiActionEngine;
  LReq: TGuiActionRequest;
  LRes: TGuiActionResult;
  LFrame: TIcsPreviewEnvFrame;
  LNow: TDateTime;
begin
  LNow := TTimeZone.Local.ToUniversalTime(Now);
  // Default-on enforcement: fresh store with ZERO revocation snapshot must degrade prod immediately
  var LNoSnapDir: string := TPath.Combine(TPath.GetTempPath, 'cu-nosnap-' + FormatDateTime('yyyymmddhhnnsszzz', Now));
  TDirectory.CreateDirectory(LNoSnapDir);
  var LNoSnapStore: TGuiProfileStore := TGuiProfileStore.Create(
    TPath.Combine(LNoSnapDir, 'shared.db'), TPath.Combine(LNoSnapDir, 'consumer.db'));
  var LNoSnapDev: TFakeDevice := TFakeDevice.Create;
  var LNoSnapEnv: TTestEnv := TTestEnv.Create;
  var LNoSnapEng: TGuiActionEngine := TGuiActionEngine.Create(LNoSnapStore, LNoSnapDev);
  try
    LNoSnapStore.AddTrustedKey(Da001TestKeyId, TEST_PUBLIC_PEM);
    LNoSnapStore.EnsureSchemas;
    Assert.IsTrue(LNoSnapStore.RevocationSnapshotEnforced);
    LNoSnapEng.SetLiveWindowGateEnabled(False);
    LNoSnapEng.SetEnvProvider(LNoSnapEnv.Provider);
    LNoSnapEng.RegisterLocator(glkVisualMap, TFakeLocator.Create(glkVisualMap));
    LNoSnapEng.SetClock(function: TDateTime begin Result := LNow; end);
    Assert.AreEqual(Ord(gvOk), Ord(LNoSnapStore.InstallPack(BuildSignedPackEx(
      MakeProfileJsonV31('official', 'prod.nosnap', 1, 100, 800, 600, 'prod', 'prod', 'btn', 'read', 'visual_map', ''),
      1, Da001TestKeyId, CManifestAlgorithmRsaSha256, TEST_PRIVATE_PEM), LMsg)), LMsg);
    LReq := Default(TGuiActionRequest);
    LReq.ActionId := 'nosnap-prod'; LReq.ProfileKey := 'prod.nosnap'; LReq.ControlKey := 'btn';
    LRes := LNoSnapEng.ReadOnlyClick(LReq);
    Assert.AreEqual(Ord(gvRevocationSnapshotExpired), Ord(LRes.Verdict));
    Assert.AreEqual(0, LNoSnapDev.ClickCount);
    Assert.IsTrue(LNoSnapEng.BuildPreviewFrame(LReq, LFrame, LRes), LRes.Message);
  finally
    LNoSnapEng.Free; LNoSnapEnv.Free; LNoSnapStore.Free;
    if TDirectory.Exists(LNoSnapDir) then TDirectory.Delete(LNoSnapDir, True);
  end;

  LStore := NewTestStore(LDir);
  LDev := TFakeDevice.Create;
  LLoc := TFakeLocator.Create(glkVisualMap);
  LEnv := TTestEnv.Create;
  LEngine := TGuiActionEngine.Create(LStore, LDev);
  try
    LStore.SetCurrentUserSidProvider(function: string begin Result := 'S-1-5-21-7777'; end);
    LEngine.SetLiveWindowGateEnabled(False);
    LEngine.SetEnvProvider(LEnv.Provider);
    LEngine.RegisterLocator(glkVisualMap, LLoc);
    LEngine.SetClock(function: TDateTime begin Result := LNow; end);

    LProfProd := MakeProfileJsonV31('official', 'prod.revwin', 1, 100, 800, 600,
      'prod', 'prod', 'btn', 'read', 'visual_map', '');
    Assert.AreEqual(Ord(gvOk), Ord(LStore.InstallPack(BuildSignedPackEx(LProfProd, 1,
      Da001TestKeyId, CManifestAlgorithmRsaSha256, TEST_PRIVATE_PEM), LMsg)), LMsg);

    LUserKey := Default(TUserSelfTrustedKey);
    LUserKey.KeyId := 'self-rev-k';
    LUserKey.Algorithm := 'user-self-rsa-sha256';
    LUserKey.PublicKeyData := USER_SELF_TEST_PUBLIC_PEM;
    LUserKey.OwnerSid := 'S-1-5-21-7777';
    LUserKey.PublisherNs := 'user_rev';
    LStore.AddUserSelfTrustedKey(LUserKey);
    LProfSelf := MakeProfileJsonV31('user_rev', 'self.revwin', 1, 100, 800, 600,
      'user_self', 'local_approved', 'btn', 'read', 'visual_map', '');
    Assert.AreEqual(Ord(gvOk), Ord(LStore.InstallPack(BuildSignedPackEx(LProfSelf, 1,
      'self-rev-k', 'user-self-rsa-sha256', USER_SELF_TEST_PRIVATE_PEM), LMsg)), LMsg);

    // Sync official revocation snapshot 31 days ago
    LStore.RecordRevocationSnapshotSync(1, FakeText('rev-snap-1'), IncDay(LNow, -31));

    // Prod ReadOnlyClick must be blocked with gvRevocationSnapshotExpired
    LReq := Default(TGuiActionRequest);
    LReq.ActionId := 'rev-prod-click';
    LReq.ProfileKey := 'prod.revwin';
    LReq.ControlKey := 'btn';
    LRes := LEngine.ReadOnlyClick(LReq);
    Assert.AreEqual(Ord(gvRevocationSnapshotExpired), Ord(LRes.Verdict));
    Assert.IsFalse(LRes.ClickDispatched);
    Assert.AreEqual(0, LDev.ClickCount);

    // Preview frame remains allowed in degraded PreviewOnly mode
    Assert.IsTrue(LEngine.BuildPreviewFrame(LReq, LFrame, LRes), LRes.Message);

    // user_self remains permanently offline available
    LReq.ActionId := 'rev-self-click';
    LReq.ProfileKey := 'self.revwin';
    LRes := LEngine.ReadOnlyClick(LReq);
    Assert.AreEqual(Ord(gvOk), Ord(LRes.Verdict), LRes.Message);
    Assert.AreEqual(1, LDev.ClickCount);
  finally
    LEngine.Free;
    LEnv.Free;
    LStore.Free;
    if TDirectory.Exists(LDir) then
      TDirectory.Delete(LDir, True);
  end;
end;

procedure TTestDesktopCuWp1.Test_CuWp1_DriftDiagnose_SevenStates;
var
  LBundle: TGuiProfileBundle;
  LEnv: TGuiEnvFingerprint;
  LDiag: TGuiDriftDiagnose;
  LV: TGuiGateVerdict;
  LMsg: string;
begin
  LBundle := Default(TGuiProfileBundle);
  LBundle.ProcessExeName := 'app.exe';
  LBundle.WindowClass := 'MainWnd';
  LBundle.DpiScalePct := 100;
  LBundle.ExpectedW := 800;
  LBundle.ExpectedH := 600;

  LEnv := Default(TGuiEnvFingerprint);
  LEnv.ProcessExeName := 'app.exe';
  LEnv.WindowClass := 'MainWnd';
  LEnv.DpiScalePct := 100;
  LEnv.WindowRect := Rect(0, 0, 800, 600);
  Assert.IsTrue(DiagnoseEnvDrift(LBundle, LEnv, False, LDiag, LV, LMsg));
  Assert.AreEqual(Ord(gddNone), Ord(LDiag));

  LEnv.ProcessExeName := 'other.exe';
  Assert.IsFalse(DiagnoseEnvDrift(LBundle, LEnv, False, LDiag, LV, LMsg));
  Assert.AreEqual(Ord(gddProcessMismatch), Ord(LDiag));

  LEnv.ProcessExeName := 'app.exe';
  LEnv.WindowClass := 'OtherWnd';
  Assert.IsFalse(DiagnoseEnvDrift(LBundle, LEnv, False, LDiag, LV, LMsg));
  Assert.AreEqual(Ord(gddProcessMismatch), Ord(LDiag));

  LEnv.WindowClass := 'MainWnd';
  LEnv.DpiScalePct := 125;
  Assert.IsFalse(DiagnoseEnvDrift(LBundle, LEnv, False, LDiag, LV, LMsg));
  Assert.AreEqual(Ord(gddDpiMismatch), Ord(LDiag));

  LEnv.DpiScalePct := 100;
  LEnv.WindowRect := Rect(0, 0, 900, 600);
  Assert.IsFalse(DiagnoseEnvDrift(LBundle, LEnv, False, LDiag, LV, LMsg));
  Assert.AreEqual(Ord(gddSizeMismatch), Ord(LDiag));

  Assert.AreEqual('gddAnchorMissing', GuiDriftDiagnoseToStr(gddAnchorMissing));
  Assert.AreEqual('gddLayoutShifted', GuiDriftDiagnoseToStr(gddLayoutShifted));
  Assert.AreEqual('gddGuardOrSemanticChanged', GuiDriftDiagnoseToStr(gddGuardOrSemanticChanged));
end;

procedure TTestDesktopCuWp1.Test_CuWp1_CandidateProbe_FourZero_And_PositiveSemantic;
var
  LCtrl: TGuiControlSpec;
  LRb: TReadbackResult;
  LReason: string;
  LHint: TAuthoringHintEntry;
  LOpts: TCandidateProbeOptions;
  LFrame: TIcsPreviewEnvFrame;
  LRes: TGuiActionResult;
  LWarn: Boolean;
  LReq: TGuiActionRequest;
begin
  LCtrl := Default(TGuiControlSpec);
  LCtrl.ExpectedLabels := TArray<string>.Create('ConfirmOrder');
  LRb := Default(TReadbackResult);
  LRb.Outcome := rboOk;
  LRb.Text := 'ConfirmOrder';
  Assert.IsTrue(VerifyPositiveSemanticIdentity(LCtrl, 'ConfirmOrder', LRb, nil, LReason), LReason);
  LRb.Text := 'DeleteAll';
  Assert.IsFalse(VerifyPositiveSemanticIdentity(LCtrl, 'DeleteAll', LRb, nil, LReason));

  LHint := Default(TAuthoringHintEntry);
  LHint.ControlKey := 'ok_btn';
  LHint.DpiX := 96; LHint.DpiY := 96;
  Assert.IsTrue(Pos('"executable_lease_generated":false', BuildAuthoringHintJson(LHint)) > 0);

  LOpts := TCandidateProbeOptions.DefaultFourZero;
  Assert.IsFalse(LOpts.AllowExplicitSinglePointHover);
  LReq := Default(TGuiActionRequest);
  Assert.IsFalse(ExecuteExplicitSinglePointHover(LReq, LOpts, nil, False, nil, 0, nil, nil, nil, nil, LFrame, LRes, LWarn));
  Assert.AreEqual(Ord(gvCalibrationRejected), Ord(LRes.Verdict));

  // UIA positive semantic verification MUST fail closed when readback is empty/unavailable
  LCtrl := Default(TGuiControlSpec);
  LCtrl.UiaName := 'SubmitOrder';
  LRb := Default(TReadbackResult);
  LRb.Outcome := rboUnavailable;
  LRb.Text := '';
  Assert.IsFalse(VerifyPositiveSemanticIdentity(LCtrl, '', LRb, nil, LReason));
  LRb.Outcome := rboOk;
  LRb.Text := 'SubmitOrder';
  Assert.IsTrue(VerifyPositiveSemanticIdentity(LCtrl, '', LRb, nil, LReason), LReason);

  // UiaAutomationId must match observed readback or OCR label (never self-match spec)
  LCtrl := Default(TGuiControlSpec);
  LCtrl.UiaAutomationId := 'btn_confirm_pay';
  LCtrl.UiaName := '';
  LRb := Default(TReadbackResult);
  LRb.Outcome := rboOk;
  LRb.Text := 'CancelOrder';
  Assert.IsFalse(VerifyPositiveSemanticIdentity(LCtrl, '', LRb, nil, LReason));
  Assert.IsTrue(Pos('mismatch', LReason) > 0, 'expected mismatch reason, got: ' + LReason);
  LRb.Text := 'Confirm btn_confirm_pay';
  Assert.IsTrue(VerifyPositiveSemanticIdentity(LCtrl, '', LRb, nil, LReason), LReason);
  LRb.Text := 'Confirm';
  Assert.IsTrue(VerifyPositiveSemanticIdentity(LCtrl, 'btn_confirm_pay', LRb, nil, LReason), LReason);
  LRb.Outcome := rboUnavailable;
  LRb.Text := '';
  Assert.IsFalse(VerifyPositiveSemanticIdentity(LCtrl, 'btn_confirm_pay', LRb, nil, LReason));

  // ProbeAllControls must populate full release binding (BindingGen + ExpectedTrustTier)
  var LCapReq: TGuiActionRequest := Default(TGuiActionRequest);
  var LBundleP: TGuiProfileBundle := Default(TGuiProfileBundle);
  LBundleP.PublisherNs := 'user_probe';
  LBundleP.ProfileKey := 'probe.self';
  LBundleP.AppVerBand := '1.x';
  LBundleP.DpiScalePct := 100;
  LBundleP.ExpectedW := 800;
  LBundleP.ExpectedH := 600;
  LBundleP.Generation := 2;
  LBundleP.ProfileSha256 := StringOfChar('b', 64);
  LBundleP.TrustTier := gttUserSelf;
  SetLength(LBundleP.Controls, 1);
  LBundleP.Controls[0].ControlKey := 'btn1';
  var LProbeObj: TActorCandidateProbe := TActorCandidateProbe.Create(nil);
  try
    LProbeObj.ProbeAllControls(LBundleP,
      function(const AR: TGuiActionRequest; const AL: IBoundWindowLease; ASq: Int64;
        out AB: TGuiProfileBundle; out AC: TGuiControlSpec; out AE: TGuiEnvFingerprint;
        out ASn: TEffectiveActionSnapshot; out AHL: Boolean; out ALe: TGuiCalibrationLease): TGuiActionResult
      begin
        LCapReq := AR; AB := Default(TGuiProfileBundle); AC := Default(TGuiControlSpec);
        AE := Default(TGuiEnvFingerprint); ASn := Default(TEffectiveActionSnapshot);
        AHL := False; ALe := Default(TGuiCalibrationLease);
        Result := Default(TGuiActionResult); Result.Verdict := gvOk;
      end,
      'p', nil, 0, LOpts, 5);
  finally
    LProbeObj.Free;
  end;
  Assert.IsTrue(LCapReq.HasReleaseBinding);
  Assert.AreEqual(Int64(5), LCapReq.BindingGen);
  Assert.AreEqual(Ord(gttUserSelf), Ord(LCapReq.ExpectedTrustTier));
end;

procedure TTestDesktopCuWp1.Test_CuWp1_Readback_ThreeState_NoLlm;
var
  LUia: TFakeUiaBackend;
  LOcr: TFakeOcrProvider;
  LSvc: TDesktopReadbackService;
  LReq: TReadbackRequest;
  LRes: TReadbackResult;
  LSnap: TReadbackSnapshotFunc;
begin
  LSnap := function(const AR: TRect): TPixelBuffer
    begin
      Result := Default(TPixelBuffer);
      Result.Bitmap := TBitmap.Create;
      Result.Bitmap.PixelFormat := pf32bit;
      Result.Bitmap.SetSize(4, 4);
    end;
  LReq := TReadbackRequest.CreateDefault(0, Rect(0, 0, 40, 20));

  LUia := TFakeUiaBackend.Create;
  LUia.ReturnBool := True; LUia.Outcome := rboOk; LUia.Source := rbsUiaValue; LUia.Text := '123.45';
  LSvc := TDesktopReadbackService.Create(LUia, nil, LSnap, False);
  try
    LRes := LSvc.ReadText(LReq);
    Assert.AreEqual(Ord(rboOk), Ord(LRes.Outcome));
    Assert.AreEqual('123.45', LRes.Text);
  finally
    LSvc.Free;
  end;

  LUia := TFakeUiaBackend.Create;
  LUia.ReturnBool := False; LUia.Outcome := rboEmpty;
  LOcr := TFakeOcrProvider.Create;
  LOcr.ResultText := '';
  LSvc := TDesktopReadbackService.Create(LUia, LOcr, LSnap, False);
  try
    LRes := LSvc.ReadText(LReq);
    Assert.AreEqual(Ord(rboEmpty), Ord(LRes.Outcome));
  finally
    LSvc.Free;
  end;

  LSvc := TDesktopReadbackService.Create(nil, nil, nil, False);
  try
    LRes := LSvc.ReadText(LReq);
    Assert.AreEqual(Ord(rboUnavailable), Ord(LRes.Outcome));
    Assert.IsFalse(LRes.IsVerifiedNonEmpty);
  finally
    LSvc.Free;
  end;

  // UIA returning rboOk with empty text must normalize to rboEmpty
  LUia := TFakeUiaBackend.Create;
  LUia.ReturnBool := True; LUia.Outcome := rboOk; LUia.Source := rbsUiaValue; LUia.Text := '   ';
  LSvc := TDesktopReadbackService.Create(LUia, nil, LSnap, False);
  try
    LRes := LSvc.ReadText(LReq);
    Assert.AreEqual(Ord(rboEmpty), Ord(LRes.Outcome));
  finally
    LSvc.Free;
  end;

  // UIA exception + OCR exception must collapse to rboUnavailable without escaping
  LUia := TFakeUiaBackend.Create;
  LUia.RaiseOnCall := True;
  LOcr := TFakeOcrProvider.Create;
  LOcr.RaiseOnCall := True;
  LSvc := TDesktopReadbackService.Create(LUia, LOcr, LSnap, False);
  try
    LRes := LSvc.ReadText(LReq);
    Assert.AreEqual(Ord(rboUnavailable), Ord(LRes.Outcome));
  finally
    LSvc.Free;
  end;
end;

procedure TTestDesktopCuWp1.Test_CuWp1_StaticBoundaries_LineCounts_And_Imports;
var
  LRoot, LText, LUsesLower: string;
  LEngineLines, LCalLines, LStoreLines, LIdx, LEndIdx: Integer;
  LUnit, LLine, LTrimmed: string;
  LNarrowUnits: TArray<string>;
  LLines: TArray<string>;
  LInBlockComment: Boolean;
begin
  LRoot := FindWorktreeRootLocal;
  LEngineLines := Length(TFile.ReadAllLines(TPath.Combine(LRoot, 'Features\DeepBase.Desktop.Actor.Engine.pas'), TEncoding.UTF8));
  LCalLines := Length(TFile.ReadAllLines(TPath.Combine(LRoot, 'Features\DeepBase.Desktop.Actor.Calibration.pas'), TEncoding.UTF8));
  LStoreLines := Length(TFile.ReadAllLines(TPath.Combine(LRoot, 'Features\DeepBase.Desktop.Actor.ProfileStore.pas'), TEncoding.UTF8));
  Assert.IsTrue(LEngineLines < 1940, Format('Engine.pas must be < 1940 lines, got %d', [LEngineLines]));
  Assert.IsTrue(LCalLines <= 600, Format('Calibration.pas must be <= 600 lines, got %d', [LCalLines]));
  Assert.IsTrue(LStoreLines <= 2000, Format('ProfileStore.pas must be <= 2000 lines, got %d', [LStoreLines]));

  LNarrowUnits := TArray<string>.Create(
    'Features\DeepBase.Desktop.Actor.Binding.pas',
    'Features\DeepBase.Desktop.Actor.CandidateProbe.pas',
    'Features\DeepBase.Desktop.Actor.DispatchLedger.pas',
    'Features\DeepBase.Desktop.Perception.Readback.pas');
  for LUnit in LNarrowUnits do
  begin
    LLines := TFile.ReadAllLines(TPath.Combine(LRoot, LUnit), TEncoding.UTF8);
    LUsesLower := '';
    LInBlockComment := False;
    for LLine in LLines do
    begin
      LTrimmed := LLine;
      if LInBlockComment then
      begin
        LEndIdx := Pos('}', LTrimmed);
        if LEndIdx > 0 then
        begin
          LTrimmed := Copy(LTrimmed, LEndIdx + 1, MaxInt);
          LInBlockComment := False;
        end
        else
          LTrimmed := '';
      end;
      LIdx := Pos('{', LTrimmed);
      while LIdx > 0 do
      begin
        LEndIdx := Pos('}', LTrimmed, LIdx + 1);
        if LEndIdx > 0 then
          Delete(LTrimmed, LIdx, LEndIdx - LIdx + 1)
        else
        begin
          LTrimmed := Copy(LTrimmed, 1, LIdx - 1);
          LInBlockComment := True;
          Break;
        end;
        LIdx := Pos('{', LTrimmed);
      end;
      LIdx := Pos('//', LTrimmed);
      if LIdx > 0 then
        LTrimmed := Copy(LTrimmed, 1, LIdx - 1);
      LUsesLower := LUsesLower + ' ' + LowerCase(LTrimmed);
    end;
    LText := LUsesLower;
    Assert.IsFalse(Pos('vcl.forms', LText) > 0, LUnit + ' must not reference Vcl.Forms');
    Assert.IsFalse(Pos('fmx.', LText) > 0, LUnit + ' must not reference FMX');
    Assert.IsFalse(Pos('deepbase.llm', LText) > 0, LUnit + ' must not reference DeepBase.LLM');
    Assert.IsFalse(Pos('deepbase.browser', LText) > 0, LUnit + ' must not reference DeepBase.Browser');
  end;
end;

procedure TTestDesktopCuWp1.Test_CuWp1_Cancellation_Win32_And_WebDomCdp;
var
  LStore: TGuiProfileStore;
  LDir, LMsg, LProfWeb, LProfWin: string;
  LDev: TFakeDevice;
  LLoc: TFakeLocator;
  LWebExec: TFakeWebDomExec;
  LEnv: TTestEnv;
  LEngine: TGuiActionEngine;
  LGuard: TUnifiedCancellationGuard;
  LReq: TGuiActionRequest;
  LRes: TGuiActionResult;
begin
  LStore := NewTestStore(LDir);
  LDev := TFakeDevice.Create;
  LLoc := TFakeLocator.Create(glkVisualMap);
  LWebExec := TFakeWebDomExec.Create;
  LEnv := TTestEnv.Create;
  LGuard := TUnifiedCancellationGuard.Create(TEmergencyStopConfig.DefaultLaptopSafe,
    function(AVk: Integer): SmallInt begin Result := 0; end);
  LEngine := TGuiActionEngine.Create(LStore, LDev);
  try
    LEngine.SetLiveWindowGateEnabled(False);
    LEngine.SetEnvProvider(LEnv.Provider);
    LEngine.RegisterLocator(glkVisualMap, LLoc);
    LEngine.RegisterLocator(glkWebDom, TFakeLocator.Create(glkWebDom));
    LEngine.SetWebDomExecutor(LWebExec);
    LEngine.SetCancellationGuard(LGuard);

    LProfWin := MakeProfileJsonV31('official', 'cancel.win', 1, 100, 800, 600,
      'prod', 'prod', 'btn', 'read', 'visual_map', '');
    LProfWeb := MakeProfileJsonV31('official', 'cancel.web', 1, 100, 800, 600,
      'prod', 'prod', 'btn', 'read', 'web_dom', '');
    Assert.AreEqual(Ord(gvOk), Ord(LStore.InstallPack(BuildSignedPackEx(LProfWin, 1,
      Da001TestKeyId, CManifestAlgorithmRsaSha256, TEST_PRIVATE_PEM), LMsg)), LMsg);
    Assert.AreEqual(Ord(gvOk), Ord(LStore.InstallPack(BuildSignedPackEx(LProfWeb, 1,
      Da001TestKeyId, CManifestAlgorithmRsaSha256, TEST_PRIVATE_PEM), LMsg)), LMsg);

    LGuard.RequestCancel('operator cancel');
    LReq := Default(TGuiActionRequest);
    LReq.ActionId := 'can-win'; LReq.ProfileKey := 'cancel.win'; LReq.ControlKey := 'btn';
    LRes := LEngine.ReadOnlyClick(LReq);
    Assert.AreEqual(Ord(gvUserInterrupted), Ord(LRes.Verdict));
    Assert.AreEqual(0, LDev.ClickCount);

    LReq.ActionId := 'can-web'; LReq.ProfileKey := 'cancel.web';
    LRes := LEngine.ReadOnlyClick(LReq);
    Assert.AreEqual(Ord(gvUserInterrupted), Ord(LRes.Verdict));
    Assert.AreEqual(0, LWebExec.DispatchCalls);
  finally
    LEngine.Free;
    LGuard.Free;
    LEnv.Free;
    LStore.Free;
    if TDirectory.Exists(LDir) then
      TDirectory.Delete(LDir, True);
  end;
end;

procedure TTestDesktopCuWp1.Test_CuWp1_LegacyDbUpgrade_And_WatermarkIsolation;
var
  LDir, LSharedDb, LConsDb, LMsg, LSlot: string;
  LConn: TFDConnection;
  LLink: TFDPhysSQLiteDriverLink;
  LStore: TGuiProfileStore;
  LUserKey: TUserSelfTrustedKey;
  LBundle: TGuiProfileBundle;
  LV, LVOut: TGuiGateVerdict;
  LNow: TDateTime;
begin
  LNow := TTimeZone.Local.ToUniversalTime(Now);
  LDir := TPath.Combine(TPath.GetTempPath, 'cu-mig-' + FormatDateTime('yyyymmddhhnnsszzz', Now));
  TDirectory.CreateDirectory(LDir);
  LSharedDb := TPath.Combine(LDir, 'shared.db');
  LConsDb := TPath.Combine(LDir, 'consumer.db');
  try
    LConn := TFDConnection.Create(nil);
    try
      LLink := TFDPhysSQLiteDriverLink.Create(LConn);
      LLink.DriverID := 'SQLite';
      LConn.DriverName := 'SQLite';
      LConn.Params.Database := LSharedDb;
      LConn.Params.Add('OpenMode=CreateUTF8');
      LConn.Connected := True;
      LConn.ExecSQL(
        'CREATE TABLE gui_profiles_cache (slot_key TEXT NOT NULL, profile_key TEXT NOT NULL, app_id TEXT NOT NULL,' +
        'app_version_min TEXT NOT NULL, app_version_max TEXT NOT NULL, os_major INTEGER NOT NULL DEFAULT 10, version TEXT NOT NULL,' +
        'generation INTEGER NOT NULL, locator_strategy TEXT NOT NULL, process_exe_name TEXT NOT NULL, window_class TEXT NOT NULL,' +
        'dpi_scale_pct INTEGER NOT NULL, expected_w INTEGER NOT NULL, expected_h INTEGER NOT NULL, trust_tier TEXT NOT NULL,' +
        'promotion_stage TEXT NOT NULL, calibrator_id TEXT NOT NULL, approver_id TEXT NOT NULL, signing_key_id TEXT NOT NULL,' +
        'manifest_bytes BLOB NOT NULL, profile_bytes BLOB NOT NULL, templates_blob BLOB, installed_at_utc TEXT NOT NULL,' +
        'PRIMARY KEY (slot_key, generation))');
      LConn.ExecSQL('CREATE TABLE gui_revocation_snapshots (snapshot_id INTEGER PRIMARY KEY AUTOINCREMENT, snapshot_gen INTEGER NOT NULL UNIQUE, signed_payload_bytes BLOB NOT NULL, installed_at_utc TEXT NOT NULL)');
    finally
      LConn.Free;
    end;
    LConn := TFDConnection.Create(nil);
    try
      LLink := TFDPhysSQLiteDriverLink.Create(LConn);
      LLink.DriverID := 'SQLite';
      LConn.DriverName := 'SQLite';
      LConn.Params.Database := LConsDb;
      LConn.Params.Add('OpenMode=CreateUTF8');
      LConn.Connected := True;
      LConn.ExecSQL('CREATE TABLE gui_consumer_watermarks (slot_key TEXT PRIMARY KEY, max_accepted_gen INTEGER NOT NULL, updated_at_utc TEXT NOT NULL)');
      LConn.ExecSQL('CREATE TABLE gui_actor_audit_log (audit_id TEXT PRIMARY KEY, action_id TEXT NOT NULL, profile_key TEXT NOT NULL, generation INTEGER NOT NULL, control_key TEXT NOT NULL, risk_level TEXT NOT NULL, verdict TEXT NOT NULL, created_at_utc TEXT NOT NULL)');
      LConn.ExecSQL('CREATE TABLE gui_actor_circuits (profile_key TEXT NOT NULL, generation INTEGER NOT NULL, consecutive_failures INTEGER NOT NULL DEFAULT 0, is_open INTEGER NOT NULL DEFAULT 0, trip_reason TEXT NOT NULL DEFAULT '''', tripped_at_utc TEXT, reset_by TEXT NOT NULL DEFAULT '''', reset_at_utc TEXT, PRIMARY KEY(profile_key, generation))');
      LConn.ExecSQL('CREATE TABLE gate_failures (profile_key TEXT, control_key TEXT, generation INTEGER, circuitable INTEGER, failed_at TEXT)');
    finally
      LConn.Free;
    end;

    LStore := TGuiProfileStore.Create(LSharedDb, LConsDb);
    try
      LStore.AddTrustedKey(Da001TestKeyId, TEST_PUBLIC_PEM);
      LStore.SetCurrentUserSidProvider(function: string begin Result := 'S-1-5-21-3333'; end);
      LUserKey := Default(TUserSelfTrustedKey);
      LUserKey.KeyId := 'self-mig-k'; LUserKey.Algorithm := 'user-self-rsa-sha256';
      LUserKey.PublicKeyData := USER_SELF_TEST_PUBLIC_PEM;
      LUserKey.OwnerSid := 'S-1-5-21-3333'; LUserKey.PublisherNs := 'user_mig';
      LStore.AddUserSelfTrustedKey(LUserKey);
      LStore.EnsureSchemas;
      LStore.RecordRevocationSnapshotSync(1, FakeText('rev-mig'), IncSecond(LNow, -30));

      // Install prod gen=5 then user_self gen=1: watermark must stay isolated by (publisher_ns, slot_key)
      Assert.AreEqual(Ord(gvOk), Ord(LStore.InstallPack(BuildSignedPackEx(
        MakeProfileJsonV31('official', 'mig.p1', 5, 100, 800, 600, 'prod', 'prod', 'btn', 'read', 'visual_map', ''),
        5, Da001TestKeyId, CManifestAlgorithmRsaSha256, TEST_PRIVATE_PEM), LMsg)), LMsg);
      Assert.AreEqual(Ord(gvOk), Ord(LStore.InstallPack(BuildSignedPackEx(
        MakeProfileJsonV31('user_mig', 'mig.p1', 1, 100, 800, 600, 'user_self', 'local_approved', 'btn', 'read', 'visual_map', ''),
        1, 'self-mig-k', 'user-self-rsa-sha256', USER_SELF_TEST_PRIVATE_PEM), LMsg)), LMsg);

      var LBindP: TReleaseBinding := Default(TReleaseBinding);
      LSlot := ComputeSlotKey('mig.p1', '1.x', 100, 800, 600, 'official');
      LBindP.PublisherNs := 'official'; LBindP.SlotKey := LSlot; LBindP.ProfileKey := 'mig.p1';
      LBindP.ProfileGen := 5; LBindP.BindingGen := 1; LBindP.TrustTier := gttProd;
      LBindP.ProfileSha256 := Sha256HexOf(FakeText(MakeProfileJsonV31('official', 'mig.p1', 5, 100, 800, 600, 'prod', 'prod', 'btn', 'read', 'visual_map', '')));
      LBundle := Default(TGuiProfileBundle);
      LV := LStore.LoadVerifiedProfileByBinding(LBindP, LNow, LBundle, LVOut, LMsg);
      FreeAndNil(LBundle.Templates);
      Assert.AreEqual(Ord(gvOk), Ord(LV), LMsg);

      LBindP.PublisherNs := 'user_mig';
      LBindP.SlotKey := ComputeSlotKey('mig.p1', '1.x', 100, 800, 600, 'user_mig');
      LBindP.ProfileGen := 1; LBindP.TrustTier := gttUserSelf;
      LBindP.ProfileSha256 := Sha256HexOf(FakeText(MakeProfileJsonV31('user_mig', 'mig.p1', 1, 100, 800, 600, 'user_self', 'local_approved', 'btn', 'read', 'visual_map', '')));
      LBundle := Default(TGuiProfileBundle);
      LV := LStore.LoadVerifiedProfileByBinding(LBindP, LNow, LBundle, LVOut, LMsg);
      FreeAndNil(LBundle.Templates);
      Assert.AreEqual(Ord(gvOk), Ord(LV), LMsg);
    finally
      LStore.Free;
    end;
  finally
    if TDirectory.Exists(LDir) then
      TDirectory.Delete(LDir, True);
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestDesktopCuWp1);

end.
