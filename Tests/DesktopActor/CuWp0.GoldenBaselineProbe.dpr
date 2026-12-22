program CuWp0.GoldenBaselineProbe;

{ ============================================================================
  CuWp0.GoldenBaselineProbe - CU-WP0 V3.1 黄金负测样本纯控制台基线探针
  零 GUI、零鼠标键盘输入、零写业务库。
  支持 --strict：CU-WP0 基线期（3058e55b）预期 2 PASS / 4 RED_BASELINE_PRE_WP1；
  CU-WP1 收口后要求全部 6 项 PASS 且退出码 0。
  ============================================================================ }

{$APPTYPE CONSOLE}

uses
  System.SysUtils,
  System.Classes,
  System.Types,
  System.IOUtils,
  System.JSON,
  System.DateUtils,
  System.Zip,
  Winapi.Windows,
  FireDAC.Comp.Client, FireDAC.Stan.Intf, FireDAC.Stan.Def,
  FireDAC.Stan.Option, FireDAC.Stan.Async, FireDAC.DApt,
  FireDAC.Phys.SQLite, FireDAC.Phys.SQLiteDef,
  DeepBase.Crypto.RSA,
  DeepBase.Crypto.JCS,
  DeepBase.Manifest.Verifier,
  DeepBase.Desktop.Perception.Readback,
  DeepBase.Desktop.Actor.Types,
  DeepBase.Desktop.Actor.Binding,
  DeepBase.Desktop.Actor.ProfileStore,
  DeepBase.Desktop.Actor.Calibration,
  DeepBase.Desktop.Actor.CandidateProbe,
  DeepBase.Desktop.Actor.Engine,
  DeepBase.ICS.Contracts,
  Da001.TestKit;

var
  GStrict: Boolean;
  GPassCount, GRedCount, GFailCount: Integer;

procedure ReportPass(const ACaseId, ADetail: string);
begin
  Inc(GPassCount);
  Writeln(Format('[PASS] %s | %s', [ACaseId, ADetail]));
end;

procedure ReportRedBaseline(const ACaseId, ADetail: string);
begin
  Inc(GRedCount);
  Writeln(Format('[RED_BASELINE_PRE_WP1] %s | %s', [ACaseId, ADetail]));
end;

procedure ReportFail(const ACaseId, ADetail: string);
begin
  Inc(GFailCount);
  Writeln(Format('[FAIL] %s | %s', [ACaseId, ADetail]));
end;

function FindRepoRoot: string;
var
  LDir: string;
begin
  LDir := ExcludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0)));
  while LDir <> '' do
  begin
    if TFile.Exists(TPath.Combine(LDir, 'DeepBaseDesktopActor.dpk')) then
      Exit(LDir);
    if TPath.GetDirectoryName(LDir) = LDir then
      Break;
    LDir := TPath.GetDirectoryName(LDir);
  end;
  Result := GetCurrentDir;
end;

function BuildCustomPack(const AProfileJson: string; AGeneration: Int64;
  AManAbiMajor: Integer = -1; AManAbiMinor: Integer = -1): TBytes;
var
  LManifest, LSigning, LFile, LAbi: TJSONObject;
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
    if (AManAbiMajor >= 0) and (AManAbiMinor >= 0) then
    begin
      LAbi := TJSONObject.Create;
      LAbi.AddPair('major', TJSONNumber.Create(AManAbiMajor));
      LAbi.AddPair('minor', TJSONNumber.Create(AManAbiMinor));
      LManifest.AddPair('abi', LAbi);
    end;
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
      if not LSigner.LoadPrivateKeyPEM(TEST_PRIVATE_PEM) then
        raise Exception.Create('LoadPrivateKeyPEM failed');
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

function MakeAbiProfileJson(const AProfileKey: string; AGen: Int64;
  AAbiMajor, AAbiMinor: Integer; AIncludeOrigin: Boolean;
  const AOrigin, ATrustTier, APromotionStage: string): string;
var
  LObj, LAbi, LCtrl: TJSONObject;
  LArr: TJSONArray;
begin
  LObj := TJSONObject.Create;
  try
    LObj.AddPair('profile_key', AProfileKey);
    LObj.AddPair('app_id', 'cu-wp0-app');
    LObj.AddPair('version', '1.0');
    LObj.AddPair('generation', TJSONNumber.Create(AGen));
    LObj.AddPair('locator_strategy', 'visual_map');
    LObj.AddPair('process_exe_name', 'cu-wp0-host.exe');
    LObj.AddPair('window_class', 'CuWp0HostWnd');
    LObj.AddPair('dpi_scale_pct', TJSONNumber.Create(100));
    LObj.AddPair('expected_w', TJSONNumber.Create(800));
    LObj.AddPair('expected_h', TJSONNumber.Create(600));
    LObj.AddPair('os_major', TJSONNumber.Create(10));
    LObj.AddPair('trust_tier', ATrustTier);
    LObj.AddPair('promotion_stage', APromotionStage);
    if ATrustTier = 'prod' then
    begin
      LObj.AddPair('calibrator_id', 'cal-1');
      LObj.AddPair('approver_id', 'appr-1');
    end
    else
    begin
      LObj.AddPair('calibrator_id', 'dev-1');
      LObj.AddPair('approver_id', '');
    end;
    if AIncludeOrigin then
      LObj.AddPair('geometry_origin', AOrigin);
    LAbi := TJSONObject.Create;
    LAbi.AddPair('major', TJSONNumber.Create(AAbiMajor));
    LAbi.AddPair('minor', TJSONNumber.Create(AAbiMinor));
    LObj.AddPair('abi', LAbi);
    LArr := TJSONArray.Create;
    LCtrl := TJSONObject.Create;
    LCtrl.AddPair('control_key', 'b1');
    LCtrl.AddPair('risk_level', 'read');
    LCtrl.AddPair('locator_kind', 'visual_map');
    LArr.AddElement(LCtrl);
    LObj.AddPair('controls', LArr);
    Result := LObj.ToJSON;
  finally
    LObj.Free;
  end;
end;

procedure RunCase1_Abi10Vs11;
var
  LStore: TGuiProfileStore;
  LDir, LMsg, LReason: string;
  LBundle: TGuiProfileBundle;
  LV, LVOut: TGuiGateVerdict;
  LNow: TDateTime;
  LCtrl: TGuiControlSpec;
begin
  LNow := TTimeZone.Local.ToUniversalTime(Now);
  LStore := NewTestStore(LDir);
  try
    // ABI 1.0 no geometry_origin -> loads, calibration ineligible
    LBundle := Default(TGuiProfileBundle);
    LV := InstallAndLoad(LStore, BuildCustomPack(
      MakeAbiProfileJson('cu.abi10', 1, 1, 0, False, '', 'prod', 'prod'), 1),
      'cu.abi10', LBundle, LMsg);
    try
      LCtrl := Default(TGuiControlSpec);
      LCtrl.ExpectedRectRel.X := 10; LCtrl.ExpectedRectRel.Y := 10;
      LCtrl.ExpectedRectRel.W := 40; LCtrl.ExpectedRectRel.H := 20;
      if (LV <> gvOk) or IsControlCalibrationEligible(LBundle, LCtrl, LReason) then
      begin
        ReportFail('abi_10_vs_11', 'ABI 1.0 unexpected verdict=' + GuiGateVerdictToStr(LV));
        Exit;
      end;
    finally
      FreeAndNil(LBundle.Templates);
    end;

    // ABI 1.1 missing geometry_origin -> gvAbiIncompatible
    LV := LStore.InstallPack(BuildCustomPack(
      MakeAbiProfileJson('cu.abi11miss', 1, 1, 1, False, '', 'prod', 'prod'), 1), LMsg);
    if LV = gvOk then
    begin
      LV := LStore.LoadVerifiedProfile('cu.abi11miss', LNow, LBundle, LVOut, LMsg);
      FreeAndNil(LBundle.Templates);
    end;
    if LV <> gvAbiIncompatible then
    begin
      ReportFail('abi_10_vs_11', 'ABI 1.1 missing origin expected gvAbiIncompatible, got ' + GuiGateVerdictToStr(LV));
      Exit;
    end;

    // Manifest/profile ABI mismatch -> gvAbiIncompatible
    LV := LStore.InstallPack(BuildCustomPack(
      MakeAbiProfileJson('cu.abimismatch', 1, 1, 1, True, 'client_physical_px', 'prod', 'prod'), 1, 1, 0), LMsg);
    if LV = gvOk then
    begin
      LV := LStore.LoadVerifiedProfile('cu.abimismatch', LNow, LBundle, LVOut, LMsg);
      FreeAndNil(LBundle.Templates);
    end;
    if LV <> gvAbiIncompatible then
    begin
      ReportFail('abi_10_vs_11', 'ABI mismatch expected gvAbiIncompatible, got ' + GuiGateVerdictToStr(LV));
      Exit;
    end;

    // ABI 1.2 unsupported -> gvAbiIncompatible
    LV := LStore.InstallPack(BuildCustomPack(
      MakeAbiProfileJson('cu.abi12', 1, 1, 2, True, 'client_physical_px', 'prod', 'prod'), 1, 1, 2), LMsg);
    if LV = gvOk then
    begin
      LV := LStore.LoadVerifiedProfile('cu.abi12', LNow, LBundle, LVOut, LMsg);
      FreeAndNil(LBundle.Templates);
    end;
    if LV <> gvAbiIncompatible then
    begin
      ReportFail('abi_10_vs_11', 'ABI 1.2 expected gvAbiIncompatible, got ' + GuiGateVerdictToStr(LV));
      Exit;
    end;

    ReportPass('abi_10_vs_11', 'all 4 ABI 1.0/1.1/1.2 negative checks enforced');
  finally
    LStore.Free;
    if TDirectory.Exists(LDir) then
      TDirectory.Delete(LDir, True);
  end;
end;

procedure RunCase2_MultiSlotSameGen;
var
  LSlot1, LSlot2: string;
  LObj: TJSONValue;
begin
  LSlot1 := ComputeSlotKey('cu.wp0.shared', '1.x', 100, 800, 600);
  LSlot2 := ComputeSlotKey('cu.wp0.shared', '1.x', 150, 1200, 900);
  if (Pos('|', LSlot1) > 0) or (Pos('|', LSlot2) > 0) then
  begin
    ReportRedBaseline('same_profile_key_multi_slot_same_gen',
      'ComputeSlotKey still uses pipe concatenation: ' + LSlot1);
    Exit;
  end;
  LObj := TJSONObject.ParseJSONValue(LSlot1);
  try
    if not (LObj is TJSONObject) then
    begin
      ReportRedBaseline('same_profile_key_multi_slot_same_gen',
        'ComputeSlotKey is not JCS JSON: ' + LSlot1);
      Exit;
    end;
  finally
    LObj.Free;
  end;
  if LSlot1 = LSlot2 then
  begin
    ReportFail('same_profile_key_multi_slot_same_gen', 'distinct slots collided');
    Exit;
  end;
  ReportPass('same_profile_key_multi_slot_same_gen', 'JCS slot keys distinct without pipe delimiters');
end;

procedure RunCase3_UnknownEnums;
var
  LTier: TGuiTrustTier;
  LStage: TGuiPromotionStage;
begin
  LTier := StrToGuiTrustTier('bogus_tier', gttProd);
  LStage := StrToGuiPromotionStage('bogus_stage', gpsProd);
  if (LTier = gttProd) or (LStage = gpsProd) then
  begin
    ReportRedBaseline('unknown_trust_tier_and_promotion_stage',
      Format('unknown enum defaulted to prod (tier=%s stage=%s)',
        [GuiTrustTierToStr(LTier), GuiPromotionStageToStr(LStage)]));
    Exit;
  end;
  ReportPass('unknown_trust_tier_and_promotion_stage', 'unknown trust_tier/promotion_stage do not default to prod');
end;

procedure RunCase4_NoLlmReadback;
var
  LSvc: TDesktopReadbackService;
  LReq: TReadbackRequest;
  LRes: TReadbackResult;
begin
  // Zero UIA backend, zero WinRT OCR fallback -> must return rboUnavailable with zero LLM.
  LSvc := TDesktopReadbackService.Create(nil, nil, nil, False);
  try
    LReq := TReadbackRequest.CreateDefault(0, Rect(0, 0, 100, 40));
    LRes := LSvc.ReadText(LReq);
    if (LRes.Outcome = rboUnavailable) and (not LRes.IsVerifiedNonEmpty) then
      ReportPass('no_llm_readback_unavailable', 'ReadbackService returned rboUnavailable without LLM')
    else
      ReportFail('no_llm_readback_unavailable', 'expected rboUnavailable, got ' + ReadbackOutcomeToStr(LRes.Outcome));
  finally
    LSvc.Free;
  end;
end;

procedure RunCase5_CandidateProbeFourZero;
var
  LProbe: TActorCandidateProbe;
  LHint: TAuthoringHintEntry;
  LHintJson: string;
  LItem: TCandidateProbeItem;
  LReq: TGuiActionRequest;
  LOpts: TCandidateProbeOptions;
  LFrame: TIcsPreviewEnvFrame;
  LRes: TGuiActionResult;
  LWarn: Boolean;
begin
  LOpts := TCandidateProbeOptions.DefaultFourZero;
  if LOpts.AllowExplicitSinglePointHover then
  begin
    ReportFail('calibration_runner_three_pass_side_effects', 'DefaultFourZero enabled hover');
    Exit;
  end;
  LProbe := TActorCandidateProbe.Create(nil);
  try
    LReq := Default(TGuiActionRequest);
    LReq.ActionId := 'probe-fz-1';
    LReq.ProfileKey := 'cu.wp0.fz';
    LReq.ControlKey := 'btn_ok';
    LItem := LProbe.ProbeSingle(nil, LReq, nil, 0, LOpts);
    if LItem.Verdict = gvOk then
    begin
      ReportFail('calibration_runner_three_pass_side_effects', 'nil locate callback should not return gvOk');
      Exit;
    end;
  finally
    LProbe.Free;
  end;
  if ExecuteExplicitSinglePointHover(LReq, LOpts, nil, False, nil, 0, nil, nil, nil, nil, LFrame, LRes, LWarn) then
  begin
    ReportFail('calibration_runner_three_pass_side_effects', 'hover ran without explicit opt-in');
    Exit;
  end;
  LHint := Default(TAuthoringHintEntry);
  LHint.ControlKey := 'btn_ok';
  LHint.DpiX := 96; LHint.DpiY := 96;
  LHintJson := BuildAuthoringHintJson(LHint);
  if Pos('"executable_lease_generated":false', LHintJson) = 0 then
  begin
    ReportFail('calibration_runner_three_pass_side_effects', 'authoring hint missing executable_lease_generated:false: ' + LHintJson);
    Exit;
  end;
  ReportPass('calibration_runner_three_pass_side_effects', 'CandidateProbe enforces Four-Zero and non-executable authoring hints');
end;

procedure RunCase6_LocalDevProdRejected;
var
  LStore: TGuiProfileStore;
  LDir, LMsg: string;
  LBundle: TGuiProfileBundle;
  LV: TGuiGateVerdict;
begin
  LBundle := Default(TGuiProfileBundle);
  LStore := NewTestStore(LDir);
  try
    LV := InstallAndLoad(LStore, BuildCustomPack(
      MakeAbiProfileJson('cu.localdev', 1, 1, 1, True, 'client_physical_px', 'local_dev', 'local_approved'), 1),
      'cu.localdev', LBundle, LMsg);
    if LBundle.Templates <> nil then
      FreeAndNil(LBundle.Templates);
    if LV = gvTrustTierRejected then
      ReportPass('local_dev_production_rejected', 'local_dev rejected with gvTrustTierRejected: ' + LMsg)
    else
      ReportFail('local_dev_production_rejected', 'expected gvTrustTierRejected, got ' + GuiGateVerdictToStr(LV));
  finally
    LStore.Free;
    if TDirectory.Exists(LDir) then
      TDirectory.Delete(LDir, True);
  end;
end;

var
  LRoot, LJsonPath: string;
  LParsed: TJSONValue;
  LCases: TJSONArray;
  I: Integer;
begin
  GStrict := False;
  for I := 1 to ParamCount do
    if SameText(ParamStr(I), '--strict') then
      GStrict := True;
  LRoot := FindRepoRoot;
  LJsonPath := TPath.Combine(LRoot, 'Tests\DesktopActor\CuWp0.GoldenNegatives.json');
  if not TFile.Exists(LJsonPath) then
  begin
    Writeln('[FAIL] golden JSON missing: ' + LJsonPath);
    Halt(2);
  end;
  LParsed := TJSONObject.ParseJSONValue(TFile.ReadAllText(LJsonPath, TEncoding.UTF8));
  try
    if not (LParsed is TJSONObject) then
    begin
      Writeln('[FAIL] golden JSON invalid root');
      Halt(2);
    end;
    LCases := TJSONObject(LParsed).GetValue('cases') as TJSONArray;
    if (LCases = nil) or (LCases.Count <> 6) then
    begin
      Writeln('[FAIL] expected 6 golden negative cases');
      Halt(2);
    end;
  finally
    LParsed.Free;
  end;

  Writeln('CuWp0.GoldenBaselineProbe (strict=' + BoolToStr(GStrict, True) + ')');
  RunCase1_Abi10Vs11;
  RunCase2_MultiSlotSameGen;
  RunCase3_UnknownEnums;
  RunCase4_NoLlmReadback;
  RunCase5_CandidateProbeFourZero;
  RunCase6_LocalDevProdRejected;
  Writeln(Format('SUMMARY pass=%d red_baseline=%d fail=%d', [GPassCount, GRedCount, GFailCount]));
  if (GFailCount > 0) or (GStrict and (GRedCount > 0)) then
    Halt(1);
end.
