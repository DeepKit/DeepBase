unit Test.DeepBase.Desktop.CuWp0Contract;

{ ============================================================================
  Test.DeepBase.Desktop.CuWp0Contract - CU-WP0 V3.1 契约样本与既有基线不变量
  零生产代码改动；验证 6 组黄金负测样本结构完整、ABI 1.0/1.1 门禁、
  local_dev 生产拒收与 BuildPreviewFrame 零输入/零写库基线。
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
  DeepBase.Crypto.RSA,
  DeepBase.Crypto.JCS,
  DeepBase.Manifest.Verifier,
  DeepBase.ICS.Contracts,
  DeepBase.Desktop.Actor.Types,
  DeepBase.Desktop.Actor.ProfileStore,
  DeepBase.Desktop.Actor.Calibration,
  DeepBase.Desktop.Actor.Engine,
  Da001.TestKit;

type
  [TestFixture]
  TTestDesktopCuWp0Contract = class
  public
    [Test]
    procedure Test_CuWp0_GoldenJson_SixCasesPresent;
    [Test]
    procedure Test_CuWp0_Baseline_AbiLocalDevAndPreviewFourZero;
  end;

implementation

function FindRepoRootLocal: string;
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

function BuildCuWp0Pack(const AProfileJson: string; AGeneration: Int64): TBytes;
var
  LManifest, LSigning, LFile: TJSONObject;
  LFiles: TJSONArray;
  LSigner: TRSASigner;
  LSignature, LCanon: string;
  LZip: TZipFile;
  LMs, LTmp: TMemoryStream;
  LProfileBytes, LManifestBytes: TBytes;
  LPair: TJSONPair;
begin
  LProfileBytes := FakeText(AProfileJson);
  LManifest := TJSONObject.Create;
  try
    LManifest.AddPair('signing_key_id', Da001TestKeyId);
    LManifest.AddPair('algorithm', CManifestAlgorithmRsaSha256);
    LManifest.AddPair('generation', TJSONNumber.Create(AGeneration));
    LManifest.AddPair('issued_at', DateToISO8601(IncSecond(TTimeZone.Local.ToUniversalTime(Now), -5), True));
    LManifest.AddPair('expires_at', DateToISO8601(IncDay(TTimeZone.Local.ToUniversalTime(Now), 30), True));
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
      Assert.IsTrue(LSigner.LoadPrivateKeyPEM(TEST_PRIVATE_PEM));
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
      LTmp.WriteBuffer(LManifestBytes[0], Length(LManifestBytes));
      LTmp.Position := 0;
      LZip.Add(LTmp, 'manifest.json');
    finally
      LTmp.Free;
    end;
    LTmp := TMemoryStream.Create;
    try
      LTmp.WriteBuffer(LProfileBytes[0], Length(LProfileBytes));
      LTmp.Position := 0;
      LZip.Add(LTmp, 'profile.json');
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

function MakeCuWp0ProfileJson(const AProfileKey: string; AAbiMinor: Integer;
  AIncludeOrigin: Boolean; const ATrustTier, AStage: string): string;
var
  LObj, LAbi, LCtrl, LRect: TJSONObject;
  LArr: TJSONArray;
begin
  LObj := TJSONObject.Create;
  try
    LObj.AddPair('profile_key', AProfileKey);
    LObj.AddPair('app_id', 'cu-wp0-app');
    LObj.AddPair('version', '1.0');
    LObj.AddPair('generation', TJSONNumber.Create(1));
    LObj.AddPair('locator_strategy', 'visual_map');
    LObj.AddPair('process_exe_name', 'da001-host.exe');
    LObj.AddPair('window_class', 'Da001HostWnd');
    LObj.AddPair('dpi_scale_pct', TJSONNumber.Create(100));
    LObj.AddPair('expected_w', TJSONNumber.Create(800));
    LObj.AddPair('expected_h', TJSONNumber.Create(600));
    LObj.AddPair('os_major', TJSONNumber.Create(10));
    LObj.AddPair('trust_tier', ATrustTier);
    LObj.AddPair('promotion_stage', AStage);
    LObj.AddPair('calibrator_id', 'cal-1');
    if ATrustTier = 'prod' then
      LObj.AddPair('approver_id', 'appr-1')
    else
      LObj.AddPair('approver_id', '');
    if AIncludeOrigin then
      LObj.AddPair('geometry_origin', 'client_physical_px');
    LAbi := TJSONObject.Create;
    LAbi.AddPair('major', TJSONNumber.Create(1));
    LAbi.AddPair('minor', TJSONNumber.Create(AAbiMinor));
    LObj.AddPair('abi', LAbi);
    LArr := TJSONArray.Create;
    LCtrl := TJSONObject.Create;
    LCtrl.AddPair('control_key', 'b1');
    LCtrl.AddPair('risk_level', 'read');
    LCtrl.AddPair('locator_kind', 'visual_map');
    LRect := TJSONObject.Create;
    LRect.AddPair('x', TJSONNumber.Create(100));
    LRect.AddPair('y', TJSONNumber.Create(110));
    LRect.AddPair('w', TJSONNumber.Create(40));
    LRect.AddPair('h', TJSONNumber.Create(40));
    LCtrl.AddPair('expected_rect_rel', LRect);
    LArr.AddElement(LCtrl);
    LObj.AddPair('controls', LArr);
    Result := LObj.ToJSON;
  finally
    LObj.Free;
  end;
end;

procedure TTestDesktopCuWp0Contract.Test_CuWp0_GoldenJson_SixCasesPresent;
var
  LPath: string;
  LParsed: TJSONValue;
  LCases: TJSONArray;
  LIds: TStringList;
  I: Integer;
begin
  LPath := TPath.Combine(FindRepoRootLocal, 'Tests\DesktopActor\CuWp0.GoldenNegatives.json');
  Assert.IsTrue(TFile.Exists(LPath), 'Missing golden baseline JSON: ' + LPath);
  LParsed := TJSONObject.ParseJSONValue(TFile.ReadAllText(LPath, TEncoding.UTF8));
  LIds := TStringList.Create;
  try
    Assert.IsTrue(LParsed is TJSONObject, 'Golden JSON root must be object');
    LCases := TJSONObject(LParsed).GetValue('cases') as TJSONArray;
    Assert.IsNotNull(LCases, 'Golden JSON missing cases array');
    Assert.AreEqual(6, LCases.Count, 'Expected exactly 6 CU-WP0 golden negative cases');
    for I := 0 to LCases.Count - 1 do
      LIds.Add((LCases.Items[I] as TJSONObject).GetValue<string>('id'));
    Assert.IsTrue(LIds.IndexOf('abi_10_vs_11') >= 0);
    Assert.IsTrue(LIds.IndexOf('same_profile_key_multi_slot_same_gen') >= 0);
    Assert.IsTrue(LIds.IndexOf('unknown_trust_tier_and_promotion_stage') >= 0);
    Assert.IsTrue(LIds.IndexOf('no_llm_readback_unavailable') >= 0);
    Assert.IsTrue(LIds.IndexOf('calibration_runner_three_pass_side_effects') >= 0);
    Assert.IsTrue(LIds.IndexOf('local_dev_production_rejected') >= 0);
  finally
    LIds.Free;
    LParsed.Free;
  end;
end;

procedure TTestDesktopCuWp0Contract.Test_CuWp0_Baseline_AbiLocalDevAndPreviewFourZero;
var
  LDir, LMsg, LReason, LConsPath: string;
  LStore: TGuiProfileStore;
  LBundle: TGuiProfileBundle;
  LV, LVOut: TGuiGateVerdict;
  LNow: TDateTime;
  LCtrl: TGuiControlSpec;
  LDev: TFakeDevice;
  LEnv: TTestEnv;
  LEngine: TGuiActionEngine;
  LReq: TGuiActionRequest;
  LRes: TGuiActionResult;
  LFrame: TIcsPreviewEnvFrame;
  LConsExisted: Boolean;
  LConsSizeBefore, LConsSizeAfter: Int64;
begin
  LNow := TTimeZone.Local.ToUniversalTime(Now);
  LStore := NewTestStore(LDir);
  try
    // ABI 1.1 missing geometry_origin rejected
    LV := LStore.InstallPack(BuildCuWp0Pack(
      MakeCuWp0ProfileJson('cu.abi11.noorig', 1, False, 'prod', 'prod'), 1), LMsg);
    if LV = gvOk then
    begin
      LV := LStore.LoadVerifiedProfile('cu.abi11.noorig', LNow, LBundle, LVOut, LMsg);
      FreeAndNil(LBundle.Templates);
    end;
    Assert.AreEqual(Ord(gvAbiIncompatible), Ord(LV), 'ABI 1.1 missing geometry_origin must fail');

    // local_dev rejected in default production build
    LBundle := Default(TGuiProfileBundle);
    LV := InstallAndLoad(LStore, BuildCuWp0Pack(
      MakeCuWp0ProfileJson('cu.localdev', 1, True, 'local_dev', 'local_approved'), 1),
      'cu.localdev', LBundle, LMsg);
    if LBundle.Templates <> nil then
      FreeAndNil(LBundle.Templates);
    Assert.AreEqual(Ord(gvTrustTierRejected), Ord(LV), 'local_dev must fail in prod build');

    // ABI 1.0 calibration ineligible + BuildPreviewFrame Four-Zero baseline
    LConsPath := TPath.Combine(LDir, 'consumer.db');
    LV := LStore.InstallPack(BuildCuWp0Pack(
      MakeCuWp0ProfileJson('cu.preview', 0, False, 'prod', 'prod'), 1), LMsg);
    Assert.AreEqual(Ord(gvOk), Ord(LV), LMsg);
    LV := LStore.VerifyProfileReadOnly('cu.preview', LNow, LBundle, LMsg);
    try
      Assert.AreEqual(Ord(gvOk), Ord(LV), LMsg);
      LCtrl := LBundle.Controls[0];
      Assert.IsFalse(IsControlCalibrationEligible(LBundle, LCtrl, LReason),
        'ABI 1.0 must be ineligible for calibration');
    finally
      FreeAndNil(LBundle.Templates);
    end;

    LConsExisted := TFile.Exists(LConsPath);
    if LConsExisted then LConsSizeBefore := TFile.GetSize(LConsPath) else LConsSizeBefore := -1;
    LDev := TFakeDevice.Create;
    LEnv := TTestEnv.Create;
    LEngine := TGuiActionEngine.Create(LStore, LDev);
    try
      LEngine.SetLiveWindowGateEnabled(False);
      LEngine.SetEnvProvider(LEnv.Provider);
      LEngine.RegisterLocator(glkVisualMap, TFakeLocator.Create(glkVisualMap));
      LReq := Default(TGuiActionRequest);
      LReq.ActionId := 'cu-wp0-preview';
      LReq.ProfileKey := 'cu.preview';
      LReq.ControlKey := 'b1';
      Assert.IsTrue(LEngine.BuildPreviewFrame(LReq, LFrame, LRes), LRes.Message);
      Assert.AreEqual(0, LDev.ClickCount);
      Assert.AreEqual(0, LDev.HoverCount);
      Assert.AreEqual(0, Integer(Length(LDev.TypedTexts)));
      Assert.AreEqual(0, LDev.PasteCount);
      if TFile.Exists(LConsPath) then LConsSizeAfter := TFile.GetSize(LConsPath) else LConsSizeAfter := -1;
      Assert.AreEqual(LConsSizeBefore, LConsSizeAfter, 'BuildPreviewFrame must not mutate consumer.db');
    finally
      LEngine.Free;
      LEnv.Free;
    end;
  finally
    LStore.Free;
    if TDirectory.Exists(LDir) then
      TDirectory.Delete(LDir, True);
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestDesktopCuWp0Contract);

end.
