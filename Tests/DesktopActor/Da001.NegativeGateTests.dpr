program Da001.NegativeGateTests;

{ WO-20261215-DA-001 甲(+R1)：DeepBaseDesktopActor P0 负例门禁 12 项 (+N13 模板篡改, +N17-N27 R1 补齐)。
  确定性、无真实桌面输入：假设备计数 + 注入环境/定位器/守卫钩子。
  退出码 = 失败数。 }

{$APPTYPE CONSOLE}

uses
  System.SysUtils, System.Classes, System.JSON, System.DateUtils, System.Types,
  System.IOUtils,
  FireDAC.Comp.Client, FireDAC.Stan.Intf, FireDAC.Stan.Def,
  FireDAC.Stan.Option, FireDAC.Stan.Async, FireDAC.DApt,
  FireDAC.Phys.SQLite, FireDAC.Phys.SQLiteDef,
  Vcl.Graphics,
  DeepBase.Desktop.Actor.Types, DeepBase.Desktop.Actor.ProfileStore,
  DeepBase.Desktop.Actor.Engine, DeepBase.Desktop.Perception.ColorMatch,
  DeepBase.Desktop.Screen.Click.RegionLocator,
  DeepBase.Desktop.Actor.Locators, Vcl.Imaging.pngimage,
  Da001.TestKit;

var
  GPass, GFail: Integer;
  GConfirmResult: Boolean;
  GGuardVerdict: TGuiGateVerdict;

procedure Check(ACond: Boolean; const AName: string);
begin
  if ACond then
  begin
    Inc(GPass);
    Writeln('PASS ', AName);
  end
  else
  begin
    Inc(GFail);
    Writeln('FAIL ', AName);
  end;
end;

function ControlJsonEx(const AKey, ARisk, ALocatorKind, ACommitMode,
  AVisualMatch, ATemplateName, AColorPoints: string;
  const AExpectedLabels: TArray<string>; const AGuardRoisJson: string = ''): string;
var
  LObj: TJSONObject;
  LArr: TJSONArray;
  S: string;
begin
  LObj := TJSONObject.Create;
  try
    LObj.AddPair('control_key', AKey);
    LObj.AddPair('risk_level', ARisk);
    LObj.AddPair('locator_kind', ALocatorKind);
    if ACommitMode <> '' then
      LObj.AddPair('commit_guard_mode', ACommitMode);
    if AVisualMatch <> '' then
      LObj.AddPair('visual_match', AVisualMatch);
    if ATemplateName <> '' then
      LObj.AddPair('template_name', ATemplateName);
    if AColorPoints <> '' then
      LObj.AddPair('color_points', AColorPoints);
    if AGuardRoisJson <> '' then
      LObj.AddPair('guard_rois',
        TJSONObject.ParseJSONValue(AGuardRoisJson));
    if Length(AExpectedLabels) > 0 then
    begin
      LArr := TJSONArray.Create;
      for S in AExpectedLabels do
        LArr.Add(S);
      LObj.AddPair('expected_labels', LArr);
    end;
    Result := LObj.ToJSON;
  finally
    LObj.Free;
  end;
end;

function ControlsArray(const AItems: TArray<string>): string;
var
  LArr: TJSONArray;
  S: string;
begin
  LArr := TJSONArray.Create;
  try
    for S in AItems do
      LArr.AddElement(TJSONObject.ParseJSONValue(S));
    Result := LArr.ToJSON;
  finally
    LArr.Free;
  end;
end;

function NewEngine(AStore: TGuiProfileStore; ADevice: TFakeDevice;
  AEnv: TTestEnv; ALocator: TFakeLocator): TGuiActionEngine;
begin
  Result := TGuiActionEngine.Create(AStore, ADevice);
  if ALocator <> nil then
    Result.RegisterLocator(ALocator.Kind, ALocator);
  Result.SetLiveWindowGateEnabled(False);
  Result.SetEnvProvider(AEnv.Provider);
  Result.SetConfirmCallback(
    function(const ARequest: TGuiActionRequest; const APoint: TPoint;
      const ARect: TRect): Boolean
    begin
      Result := GConfirmResult;
    end);
  Result.SetGuardVerifyHook(
    function(const ABundle: TGuiProfileBundle;
      const AControl: TGuiControlSpec; const AEnv: TGuiEnvFingerprint;
      out AMessage: string): TGuiGateVerdict
    begin
      AMessage := 'guard hook';
      Result := GGuardVerdict;
    end);
  Result.SetPostVerifyHook(
    function(const ABundle: TGuiProfileBundle;
      const AControl: TGuiControlSpec; const AEnv: TGuiEnvFingerprint;
      const APoint: TPoint; out AMessage: string): TGuiGateVerdict
    begin
      AMessage := 'post verify ok';
      Result := gvOk;
    end);
end;

function MakeRequest(const AActionId, AControlKey: string): TGuiActionRequest;
begin
  FillChar(Result, SizeOf(Result), 0);
  Result.ActionId := AActionId;
  Result.ProfileKey := 'da001.test';
  Result.ControlKey := AControlKey;
end;

procedure InstallOk(AStore: TGuiProfileStore; const AProfileJson: string;
  AGeneration: Int64);
var
  LMsg: string;
  LBundle: TGuiProfileBundle;
  LVerdict: TGuiGateVerdict;
begin
  LVerdict := InstallAndLoad(AStore,
    BuildPack(AProfileJson, AGeneration), 'da001.test', LBundle, LMsg);
  if LVerdict <> gvOk then
    raise Exception.Create('setup install failed: ' + LMsg);
end;

{ ---------- 12 项 P0 负例 + 正例对照 ---------- }

procedure TestN01_WriteDeniedWhenGuardFails;
var
  LStore: TGuiProfileStore;
  LDir: string;
  LDevice: TFakeDevice;
  LEnv: TTestEnv;
  LEngine: TGuiActionEngine;
  LReq: TGuiActionRequest;
  LResult: TGuiActionResult;
begin
  LStore := NewTestStore(LDir);
  LDevice := TFakeDevice.Create;
  LEnv := TTestEnv.Create;
  try
    InstallOk(LStore, MakeProfileJson('da001.test', 1,
      ControlsArray([ControlJsonEx('edit1', 'write', 'visual_map',
        '', '', '', '', nil,
        '[{"name":"roi1","baseline_sha256":"abc","verify_mode":"edge_zncc","rect":{"x":0,"y":0,"w":10,"h":10}}]')])), 1);
    LEngine := NewEngine(LStore, LDevice, LEnv,
      TFakeLocator.Create(glkVisualMap));
    try
      GGuardVerdict := gvGuardRoiCorrupted;
      LReq := MakeRequest('n01-act', 'edit1');
      LReq.Text := 'should-not-type';
      LResult := LEngine.WriteText(LReq);
      Check((LResult.Verdict = gvGuardRoiCorrupted) and
        (Length(LDevice.TypedTexts) = 0) and (LDevice.PasteCount = 0),
        'N01 write denied when guard ROI fails (no text entered)');
    finally
      LEngine.Free;
    end;
  finally
    {TFakeDevice: interfaced object, freed by Engine} LEnv.Free; LStore.Free;
  end;
end;

procedure TestN02_CommitWithoutConfirm;
var
  LStore: TGuiProfileStore;
  LDir: string;
  LDevice: TFakeDevice;
  LEnv: TTestEnv;
  LEngine: TGuiActionEngine;
  LResult: TGuiActionResult;
begin
  LStore := NewTestStore(LDir);
  LDevice := TFakeDevice.Create;
  LEnv := TTestEnv.Create;
  try
    InstallOk(LStore, MakeProfileJson('da001.test', 1,
      ControlsArray([ControlJsonEx('btn1', 'commit', 'visual_map',
        'human_confirm', '', '', '', nil)])), 1);
    LEngine := NewEngine(LStore, LDevice, LEnv,
      TFakeLocator.Create(glkVisualMap));
    try
      GGuardVerdict := gvOk;
      GConfirmResult := False;
      LResult := LEngine.CommitClick(MakeRequest('n02-act', 'btn1'));
      Check((LResult.Verdict <> gvOk) and (LDevice.ClickCount = 0),
        'N02 commit denied without human confirm (verdict=' +
        GuiGateVerdictToStr(LResult.Verdict) + ')');
    finally
      LEngine.Free;
    end;
  finally
    {TFakeDevice: interfaced object, freed by Engine} LEnv.Free; LStore.Free;
  end;
end;

procedure TestN03_ScopedTokenMismatch;
var
  LStore: TGuiProfileStore;
  LDir: string;
  LDevice: TFakeDevice;
  LEnv: TTestEnv;
  LEngine: TGuiActionEngine;
  LReq: TGuiActionRequest;
  LResult: TGuiActionResult;
  LBundle: TGuiProfileBundle;
  LMsg: string;
  LEnv2: TGuiEnvFingerprint;
  LEnvHash: string;
begin
  LStore := NewTestStore(LDir);
  LDevice := TFakeDevice.Create;
  LEnv := TTestEnv.Create;
  try
    InstallOk(LStore, MakeProfileJson('da001.test', 1,
      ControlsArray([ControlJsonEx('btn1', 'commit', 'visual_map',
        'scoped_token', '', '', '', nil)])), 1);
    LEngine := NewEngine(LStore, LDevice, LEnv,
      TFakeLocator.Create(glkVisualMap));
    try
      GGuardVerdict := gvOk;
      if LStore.LoadVerifiedProfile('da001.test', TTimeZone.Local.ToUniversalTime(Now), LBundle,
        LResult.Verdict, LMsg) <> gvOk then
        raise Exception.Create('load failed: ' + LMsg);
      LEnv.Provider(LBundle, LEnv2, LMsg);
      LEnvHash := LEnv2.ComputeHash;
      { 伪造作用域哈希 -> 必拒 }
      LReq := MakeRequest('n03-act', 'btn1');
      LReq.HasGrant := True;
      LReq.Grant.ActionId := 'n03-act';
      LReq.Grant.ProfileKey := 'da001.test';
      LReq.Grant.Generation := 1;
      LReq.Grant.ControlKey := 'btn1';
      LReq.Grant.Nonce := 'nonce-1';
      LReq.Grant.ExpiresAtUtc := IncDay(TTimeZone.Local.ToUniversalTime(Now), 1);
      LReq.Grant.ScopeHash := 'deadbeef';
      LResult := LEngine.CommitClick(LReq);
      Check((LResult.Verdict <> gvOk) and (LDevice.ClickCount = 0) and
        (Pos('scope', LowerCase(LResult.Message)) > 0),
        'N03 scoped token scope mismatch denied (' + LResult.Message + ')');
      { 正确作用域哈希 -> 放行 }
      LReq.ActionId := 'n03-act2';
      LReq.Grant.ActionId := 'n03-act2';
      LReq.Grant.ScopeHash := TGuiActionEngine.ComputeScopeHash(
        'da001.test', 'btn1', 1, LEnvHash);
      LResult := LEngine.CommitClick(LReq);
      Check((LResult.Verdict = gvOk) and (LDevice.ClickCount = 1),
        'N03+ scoped token valid grants commit click');
    finally
      LEngine.Free;
    end;
  finally
    {TFakeDevice: interfaced object, freed by Engine} LEnv.Free; LStore.Free;
  end;
end;

procedure TestN04_ExpiredNewGenerationDoesNotPolluteCurrent;
var
  LStore: TGuiProfileStore;
  LDir: string;
  LBundle: TGuiProfileBundle;
  LMsg: string;
  LVerdict: TGuiGateVerdict;
  LJson: string;
begin
  LStore := NewTestStore(LDir);
  try
    LJson := MakeProfileJson('da001.test', 1,
      ControlsArray([ControlJsonEx('b1', 'read', 'visual_map',
        '', '', '', '', nil)]));
    InstallOk(LStore, LJson, 1);
    { 过期包：gen2-expired 不得成为现行 }
    LVerdict := InstallAndLoad(LStore,
      BuildPack(MakeProfileJson('da001.test', 2,
        ControlsArray([ControlJsonEx('b1', 'read', 'visual_map',
          '', '', '', '', nil)])), 2, Da001TestKeyId, -1),
      'da001.test', LBundle, LMsg);
    Check(LVerdict <> gvOk, 'N04 expired generation rejected (' + LMsg + ')');
    LStore.DeleteProfileGeneration('da001.test', 2);
    LVerdict := LStore.LoadVerifiedProfile('da001.test', TTimeZone.Local.ToUniversalTime(Now), LBundle,
      LVerdict, LMsg);
    Check((LVerdict = gvOk) and (LBundle.Generation = 1),
      'N04 current generation intact after expired install');
  finally
    LStore.Free;
  end;
end;

procedure TestN05_RevokedGenerationWatermark;
var
  LStore: TGuiProfileStore;
  LDir: string;
  LBundle: TGuiProfileBundle;
  LMsg: string;
  LVerdict: TGuiGateVerdict;
  LJson: string;
begin
  LStore := NewTestStore(LDir);
  try
    LJson := MakeProfileJson('da001.test', 1,
      ControlsArray([ControlJsonEx('b1', 'read', 'visual_map',
        '', '', '', '', nil)]));
    InstallOk(LStore, LJson, 1);
    InstallOk(LStore, MakeProfileJson('da001.test', 2,
      ControlsArray([ControlJsonEx('b1', 'read', 'visual_map',
        '', '', '', '', nil)])), 2);
    LStore.RevokeProfile('da001.test', 2, 'da001 test revoke', TTimeZone.Local.ToUniversalTime(Now));
    LVerdict := LStore.LoadVerifiedProfile('da001.test', TTimeZone.Local.ToUniversalTime(Now), LBundle,
      LVerdict, LMsg);
    Check(LVerdict <> gvOk,
      'N05 revoked generation watermark blocks load (' + LMsg + ')');
    { 旧代重装同样不得绕过水位（gen1 <= revoked 2） }
    LVerdict := InstallAndLoad(LStore, BuildPack(LJson, 1),
      'da001.test', LBundle, LMsg);
    Check(LVerdict <> gvOk,
      'N05 old generation reinstall still blocked (' + LMsg + ')');
  finally
    LStore.Free;
  end;
end;

procedure TestN06_UnknownSigningKey;
var
  LStore: TGuiProfileStore;
  LDir: string;
  LBundle: TGuiProfileBundle;
  LMsg: string;
  LVerdict: TGuiGateVerdict;
begin
  LStore := NewTestStore(LDir);
  try
    LVerdict := InstallAndLoad(LStore,
      BuildPack(MakeProfileJson('da001.test', 1,
        ControlsArray([ControlJsonEx('b1', 'read', 'visual_map',
          '', '', '', '', nil)])), 1, 'unknown-key-id'),
      'da001.test', LBundle, LMsg);
    Check(LVerdict <> gvOk,
      'N06 unknown signing key rejected (' + LMsg + ')');
  finally
    LStore.Free;
  end;
end;

procedure TestN07_CorruptSignature;
var
  LStore: TGuiProfileStore;
  LDir: string;
  LBundle: TGuiProfileBundle;
  LMsg: string;
  LVerdict: TGuiGateVerdict;
begin
  LStore := NewTestStore(LDir);
  try
    LVerdict := InstallAndLoad(LStore,
      BuildPack(MakeProfileJson('da001.test', 1,
        ControlsArray([ControlJsonEx('b1', 'read', 'visual_map',
          '', '', '', '', nil)])), 1, Da001TestKeyId, 365, True),
      'da001.test', LBundle, LMsg);
    Check(LVerdict <> gvOk,
      'N07 corrupt signature rejected (' + LMsg + ')');
  finally
    LStore.Free;
  end;
end;

procedure TestN08_09_EnvDrift;
var
  LStore: TGuiProfileStore;
  LDir: string;
  LDevice: TFakeDevice;
  LEnv: TTestEnv;
  LEngine: TGuiActionEngine;
  LResult: TGuiActionResult;
begin
  LStore := NewTestStore(LDir);
  LDevice := TFakeDevice.Create;
  LEnv := TTestEnv.Create;
  try
    InstallOk(LStore, MakeProfileJson('da001.test', 1,
      ControlsArray([ControlJsonEx('b1', 'read', 'visual_map',
        '', '', '', '', nil)])), 1);
    LEngine := NewEngine(LStore, LDevice, LEnv,
      TFakeLocator.Create(glkVisualMap));
    try
      GGuardVerdict := gvOk;
      LEnv.Fingerprint.DpiScalePct := 150;
      LResult := LEngine.ReadOnlyClick(MakeRequest('n08-act', 'b1'));
      Check((LResult.Verdict = gvWindowSizeOrDpiMismatch) and (LDevice.ClickCount = 0),
        'N08 DPI drift denied (' + LResult.Message + ')');
      LEnv.Fingerprint.DpiScalePct := 100;
      LEnv.Fingerprint.ProcessExeName := 'evil.exe';
      LResult := LEngine.ReadOnlyClick(MakeRequest('n09-act', 'b1'));
      Check((LResult.Verdict = gvWindowSizeOrDpiMismatch) and (LDevice.ClickCount = 0),
        'N09 process mismatch denied (' + LResult.Message + ')');
    finally
      LEngine.Free;
    end;
  finally
    {TFakeDevice: interfaced object, freed by Engine} LEnv.Free; LStore.Free;
  end;
end;

procedure TestN10_ExpectedLabelsMismatch;
var
  LStore: TGuiProfileStore;
  LDir: string;
  LDevice: TFakeDevice;
  LEnv: TTestEnv;
  LEngine: TGuiActionEngine;
  LReq: TGuiActionRequest;
  LResult: TGuiActionResult;
begin
  LStore := NewTestStore(LDir);
  LDevice := TFakeDevice.Create;
  LEnv := TTestEnv.Create;
  try
    InstallOk(LStore, MakeProfileJson('da001.test', 1,
      ControlsArray([ControlJsonEx('b1', 'read', 'visual_map',
        '', '', '', '', ['确定'])])), 1);
    LEngine := NewEngine(LStore, LDevice, LEnv,
      TFakeLocator.Create(glkVisualMap));
    try
      GGuardVerdict := gvOk;
      LReq := MakeRequest('n10-act', 'b1');
      LReq.OcrExpectedText := '取消';
      LResult := LEngine.ReadOnlyClick(LReq);
      Check((LResult.Verdict <> gvOk) and (LDevice.ClickCount = 0),
        'N10 expected-labels mismatch denied (verdict=' +
        GuiGateVerdictToStr(LResult.Verdict) + ')');
    finally
      LEngine.Free;
    end;
  finally
    {TFakeDevice: interfaced object, freed by Engine} LEnv.Free; LStore.Free;
  end;
end;

procedure TestN11_ColorMatch;
var
  LBuf: TPixelBuffer;
  LColor: TColor32;
  LSpecs: TColorPointSpecArray;
  LRes: TColorMatchResult;
begin
  FillChar(LBuf, SizeOf(LBuf), 0);
  LBuf.Bitmap := TBitmap.Create;
  try
    LBuf.Bitmap.PixelFormat := pf32bit;
    LBuf.Bitmap.SetSize(16, 16);
    LBuf.Bitmap.Canvas.Brush.Color := clWhite;
    LBuf.Bitmap.Canvas.FillRect(TRect.Create(0, 0, 16, 16));
    Check(TColorMatcher.ParseHexColor('#00FF00', LColor),
      'N11 color spec parses');
    LRes := TColorMatcher.FindColor(LBuf, LColor, 30);
    Check(not LRes.Found,
      'N11 color match on mismatched buffer -> not found');
    Check(not TColorMatcher.ParseMultiSpec('garbage!!', LSpecs),
      'N11 malformed multi-color spec rejected');
    LBuf.Bitmap.Canvas.Brush.Color := clLime;
    LBuf.Bitmap.Canvas.FillRect(TRect.Create(0, 0, 16, 16));
    LRes := TColorMatcher.FindColor(LBuf, LColor, 30);
    Check(LRes.Found, 'N11+ color match on matching buffer -> found');
  finally
    LBuf.Bitmap.Free;
  end;
end;

procedure TestN12_TemplateGuardMissing;
var
  LStore: TGuiProfileStore;
  LDir: string;
  LDevice: TFakeDevice;
  LEnv: TTestEnv;
  LEngine: TGuiActionEngine;
  LResult: TGuiActionResult;
begin
  LStore := NewTestStore(LDir);
  LDevice := TFakeDevice.Create;
  LEnv := TTestEnv.Create;
  try
    InstallOk(LStore, MakeProfileJson('da001.test', 1,
      ControlsArray([ControlJsonEx('b1', 'read', 'visual_map',
        '', 'edge_zncc', 'missing-template.png', '', nil)])), 1);
    { 不注册假定位器：走真实 VisualMap 定位器，模板缺失必须拒绝 }
    LEngine := NewEngine(LStore, LDevice, LEnv, nil);
    try
      GGuardVerdict := gvOk;
      LResult := LEngine.ReadOnlyClick(MakeRequest('n12-act', 'b1'));
      Check((LResult.Verdict <> gvOk) and (LDevice.ClickCount = 0),
        'N12 missing template denied (verdict=' +
        GuiGateVerdictToStr(LResult.Verdict) + ')');
    finally
      LEngine.Free;
    end;
  finally
    {TFakeDevice: interfaced object, freed by Engine} LEnv.Free; LStore.Free;
  end;
end;

procedure TestN13_TemplateBytesTampered;
var
  LStore: TGuiProfileStore;
  LDir: string;
  LDevice: TFakeDevice;
  LEnv: TTestEnv;
  LEngine: TGuiActionEngine;
  LResult: TGuiActionResult;
  LBundle: TGuiProfileBundle;
  LMsg: string;
  LVerdict: TGuiGateVerdict;
begin
  LStore := NewTestStore(LDir);
  LDevice := TFakeDevice.Create;
  LEnv := TTestEnv.Create;
  try
    LVerdict := InstallAndLoad(LStore,
      BuildPack(MakeProfileJson('da001.test', 1,
        ControlsArray([ControlJsonEx('b1', 'read', 'visual_map',
          '', 'edge_zncc', 't1.png', '', nil)])), 1, Da001TestKeyId, 365,
        False, 't1.png', FakeText('NOT-A-PNG garbage bytes')),
      'da001.test', LBundle, LMsg);
    if LVerdict <> gvOk then
      raise Exception.Create('setup tampered-template install failed: ' + LMsg);
    LEngine := NewEngine(LStore, LDevice, LEnv, nil);
    try
      GGuardVerdict := gvOk;
      LResult := LEngine.ReadOnlyClick(MakeRequest('n13-act', 'b1'));
      Check((LResult.Verdict <> gvOk) and (LDevice.ClickCount = 0),
        'N13 tampered template bytes denied (verdict=' +
        GuiGateVerdictToStr(LResult.Verdict) + ')');
    finally
      LEngine.Free;
    end;
  finally
    {TFakeDevice: interfaced object, freed by Engine} LEnv.Free; LStore.Free;
  end;
end;

procedure TestN14_CalibratorEqualsApproverRejected;
var
  LStore: TGuiProfileStore;
  LDir: string;
  LBundle: TGuiProfileBundle;
  LMsg: string;
  LVerdict: TGuiGateVerdict;
begin
  LStore := NewTestStore(LDir);
  try
    LVerdict := InstallAndLoad(LStore,
      BuildPack(MakeProfileJson('da001.test', 1,
        ControlsArray([ControlJsonEx('b1', 'read', 'visual_map',
          '', '', '', '', nil)]), 'prod', 'active', 'cal-a', 'cal-a'), 1),
      'da001.test', LBundle, LMsg);
    Check(LVerdict <> gvOk,
      'N14 calibrator_id = approver_id install rejected (verdict=' +
      GuiGateVerdictToStr(LVerdict) + ', msg=' + LMsg + ')');
  finally
    LStore.Free;
  end;
end;

procedure TestN15_DbCheckRejectsEqualCalibratorApprover;
var
  LStore: TGuiProfileStore;
  LDir: string;
  LLink: TFDPhysSQLiteDriverLink;
  LConn: TFDConnection;
  LRejected: Boolean;
begin
  LStore := NewTestStore(LDir);
  try
    InstallOk(LStore, MakeProfileJson('da001.test', 1,
      ControlsArray([ControlJsonEx('b1', 'read', 'visual_map',
        '', '', '', '', nil)])), 1);
    LRejected := False;
    LLink := TFDPhysSQLiteDriverLink.Create(nil);
    LConn := TFDConnection.Create(nil);
    try
      LConn.DriverName := 'SQLite';
      LConn.Params.Database := TPath.Combine(LDir, 'shared.db');
      LConn.Connected := True;
      try
        LConn.ExecSQL('INSERT INTO gui_profiles_cache (slot_key, profile_key,' +
          'app_id, app_version_min, app_version_max, os_major, version,' +
          'generation, locator_strategy, process_exe_name, window_class,' +
          'dpi_scale_pct, expected_w, expected_h, trust_tier,' +
          'promotion_stage, calibrator_id, approver_id, signing_key_id,' +
          'manifest_bytes, profile_bytes, templates_blob, installed_at_utc)' +
          ' VALUES (''da001.dbcheck#*|100|800x600'', ''da001.dbcheck'', ' +
          '''da001-app'', ''0'', ''999'', 10, ''1.0'', 1, ''visual_map'', ' +
          '''da001-host.exe'', ''Da001HostWnd'', 100, 800, 600, ''prod'', ' +
          '''canary'', ''same'', ''same'', ''da001-test-key'', zeroblob(0), zeroblob(0), zeroblob(0), ' +
          '''2026-01-01 00:00:00'')');
      except
        LRejected := True;
      end;
    finally
      LConn.Free;
      LLink.Free;
    end;
    Check(LRejected, 'N15 DB CHECK rejects calibrator_id = approver_id');
  finally
    LStore.Free;
  end;
end;

procedure TestN16_UncertainResolveAbortedAllowsRetry;
var
  LStore: TGuiProfileStore;
  LDir: string;
  LDevice: TFakeDevice;
  LEnv: TTestEnv;
  LEngine: TGuiActionEngine;
  LResult, LRetry: TGuiActionResult;
  LResolved: Boolean;
begin
  LStore := NewTestStore(LDir);
  LDevice := TFakeDevice.Create;
  LEnv := TTestEnv.Create;
  try
    InstallOk(LStore, MakeProfileJson('da001.test', 1,
      ControlsArray([ControlJsonEx('btn1', 'commit', 'visual_map',
        'human_confirm', '', '', '', nil)])), 1);
    LEngine := NewEngine(LStore, LDevice, LEnv,
      TFakeLocator.Create(glkVisualMap));
    try
      GGuardVerdict := gvOk;
      GConfirmResult := True;
      LDevice.ClickVerdict := gvCommitUncertain;
      LResult := LEngine.CommitClick(MakeRequest('n16-act', 'btn1'));
      Check((LResult.Verdict <> gvOk) and (LDevice.ClickCount = 1) and
        (LStore.GetCommitState('n16-act') = 'uncertain'),
        'N16a device failure leaves commit uncertain (verdict=' +
        GuiGateVerdictToStr(LResult.Verdict) + ', state=' +
        LStore.GetCommitState('n16-act') + ')');
      LDevice.ClickVerdict := gvOk;
      LResolved := LStore.ResolveUncertainCommit('n16-act', True,
        'tester', 'operator confirms not landed',
        TTimeZone.Local.ToUniversalTime(Now));
      LRetry := LEngine.CommitClick(MakeRequest('n16-act', 'btn1'));
      Check(LResolved and (LRetry.Verdict = gvOk) and (LDevice.ClickCount = 2),
        'N16b aborted resolve clears livelock, same action_id retry allowed (verdict=' +
        GuiGateVerdictToStr(LRetry.Verdict) + ')');
    finally
      LEngine.Free;
    end;
  finally
    LEnv.Free; LStore.Free;
  end;
end;

{ ===== R1 补齐（WO-20261215-DA-001-R1）：N17-N27 ===== }

type
  TGateTestProc = procedure;

procedure RunGateTest(const AName: string; AProc: TGateTestProc);
begin
  Writeln('>> ', AName);
  try
    AProc;
  except
    on E: Exception do
    begin
      Writeln('EXCEPTION ', E.ClassName, ': ', E.Message);
      Inc(GFail);
    end;
  end;
end;

function MakePatternBitmap(AW, AH: Integer; AInvert: Boolean): TBitmap;
var
  X, Y: Integer;
  C: TColor;
begin
  Result := TBitmap.Create;
  Result.PixelFormat := pf32bit;
  Result.SetSize(AW, AH);
  for Y := 0 to AH - 1 do
    for X := 0 to AW - 1 do
    begin
      if ((X div 4) + (Y div 4)) mod 2 = 0 then
        C := clWhite
      else
        C := clBlack;
      if AInvert then
      begin
        if C = clWhite then
          C := clBlack
        else
          C := clWhite;
      end;
      Result.Canvas.Pixels[X, Y] := C;
    end;
end;

function SolidBitmap(AW, AH: Integer; AColor: TColor): TBitmap;
begin
  Result := TBitmap.Create;
  Result.PixelFormat := pf32bit;
  Result.SetSize(AW, AH);
  Result.Canvas.Brush.Color := AColor;
  Result.Canvas.FillRect(TRect.Create(0, 0, AW, AH));
end;

function BitmapToBuffer(ABmp: TBitmap): TPixelBuffer; // ownership -> buffer
begin
  Result.Bitmap := ABmp;
  Result.OriginX := 0;
  Result.OriginY := 0;
end;

function BuildTwoIconSnapshot: TPixelBuffer;
var
  LBmp, LIcon: TBitmap;
begin
  LBmp := TBitmap.Create;
  LBmp.PixelFormat := pf32bit;
  LBmp.SetSize(160, 40);
  LBmp.Canvas.Brush.Color := clBlack;
  LBmp.Canvas.FillRect(TRect.Create(0, 0, 160, 40));
  LIcon := MakePatternBitmap(16, 16, False);
  try
    LBmp.Canvas.Draw(10, 10, LIcon);
    LBmp.Canvas.Draw(120, 10, LIcon);
  finally
    LIcon.Free;
  end;
  Result := BitmapToBuffer(LBmp);
end;

function PatternPngBytes: TBytes;
var
  LBmp: TBitmap;
  LPng: TPngImage;
  LMS: TMemoryStream;
begin
  LBmp := MakePatternBitmap(16, 16, False);
  LPng := TPngImage.Create;
  LMS := TMemoryStream.Create;
  try
    LPng.Assign(LBmp);
    LPng.SaveToStream(LMS);
    LMS.Position := 0;
    SetLength(Result, LMS.Size);
    if LMS.Size > 0 then
      LMS.ReadBuffer(Result[0], LMS.Size);
  finally
    LMS.Free;
    LPng.Free;
    LBmp.Free;
  end;
end;

procedure ExecSharedDbSql(const ASharedDir, ASql: string);
{ 测试专用：直改 shared.db（模拟攻击者物理改库 / SQL 注入面）。 }
var
  LConn: TFDConnection;
  LLink: TFDPhysSQLiteDriverLink;
  LQuery: TFDQuery;
begin
  LLink := TFDPhysSQLiteDriverLink.Create(nil);
  LLink.DriverID := 'SQLite';
  LConn := TFDConnection.Create(nil);
  try
    LConn.DriverName := 'SQLite';
    LConn.Params.Database := TPath.Combine(ASharedDir, 'shared.db');
    LConn.Connected := True;
    LQuery := TFDQuery.Create(nil);
    try
      LQuery.Connection := LConn;
      LQuery.SQL.Text := ASql;
      LQuery.ExecSQL;
    finally
      LQuery.Free;
    end;
  finally
    LConn.Free;
    LLink.Free;
  end;
end;

function ReopenTestStore(const ASharedDir: string): TGuiProfileStore;
begin
  Result := TGuiProfileStore.Create(
    TPath.Combine(ASharedDir, 'shared.db'),
    TPath.Combine(ASharedDir, 'consumer.db'));
  Result.AddTrustedKey(Da001TestKeyId, TEST_PUBLIC_PEM);
  Result.EnsureSchemas;
end;

procedure TestN17_TamperedExpandedColumn;
{ WO N17: 直改 shared DB 展开列 expected_w（已签名 manifest Blob 不动）
  → 加载期展开列 vs 签名清单强比对必拒 gvSignatureInvalid。 }
var
  LStore: TGuiProfileStore;
  LDir: string;
  LBundle: TGuiProfileBundle;
  LCtrl: string;
  LMsg: string;
  LVerdict, LV2: TGuiGateVerdict;
begin
  LStore := NewTestStore(LDir);
  try
    LCtrl := ControlsArray([ControlJsonEx('btn1', 'read', 'visual_map',
      '', '', '', '', nil)]);
    LVerdict := InstallAndLoad(LStore,
      BuildPack(MakeProfileJson('da001.test', 1, LCtrl), 1),
      'da001.test', LBundle, LMsg);
    Check(LVerdict = gvOk, 'N17 setup install ok');
  finally
    LStore.Free;
  end;
  ExecSharedDbSql(LDir,
    'UPDATE gui_profiles_cache SET expected_w = expected_w + 7 ' +
    'WHERE profile_key = ' + chr(39) + 'da001.test' + chr(39) + '');
  LStore := ReopenTestStore(LDir);
  try
    LVerdict := LStore.LoadVerifiedProfile('da001.test', Now, LBundle, LV2, LMsg);
    Check((LVerdict = gvSignatureInvalid),
      'N17 tampered expanded column rejected: ' +
      GuiGateVerdictToStr(LVerdict) + ' (' + LMsg + ')');
  finally
    LStore.Free;
  end;
end;

procedure TestN18_ZipSlipTemplatePath;
{ WO N18: 模板名含 ../ 路径穿越 → 安装期包条目路径校验拒止，绝不写出包外路径。 }
var
  LStore: TGuiProfileStore;
  LDir: string;
  LBundle: TGuiProfileBundle;
  LCtrl: string;
  LMsg: string;
  LVerdict: TGuiGateVerdict;
begin
  LStore := NewTestStore(LDir);
  try
    LCtrl := ControlsArray([ControlJsonEx('btn1', 'read', 'visual_map',
      '', '', '', '', nil)]);
    LVerdict := InstallAndLoad(LStore,
      BuildPack(MakeProfileJson('da001.test', 1, LCtrl), 1,
        Da001TestKeyId, 365, False, '../evil.png', PatternPngBytes),
      'da001.test', LBundle, LMsg);
    Check((LVerdict = gvSignatureInvalid),
      'N18 zip-slip template name rejected: ' +
      GuiGateVerdictToStr(LVerdict) + ' (' + LMsg + ')');
    Check(not TFile.Exists(TPath.Combine(LDir, 'evil.png')),
      'N18 no file escaped the pack directory');
  finally
    LStore.Free;
  end;
end;

procedure TestN19_LocalDevTierRejected;
{ WO N19: local_dev 信任层包在默认构建（无 ALLOW_LOCAL_DEV_KEY）中必须拒载 gvTrustTierRejected。 }
var
  LStore: TGuiProfileStore;
  LDir: string;
  LBundle: TGuiProfileBundle;
  LCtrl: string;
  LMsg: string;
  LVerdict: TGuiGateVerdict;
begin
  LStore := NewTestStore(LDir);
  try
    LCtrl := ControlsArray([ControlJsonEx('btn1', 'read', 'visual_map',
      '', '', '', '', nil)]);
    LVerdict := InstallAndLoad(LStore,
      BuildPack(MakeProfileJson('da001.test', 1, LCtrl, 'local_dev'), 1),
      'da001.test', LBundle, LMsg);
    Check((LVerdict = gvTrustTierRejected),
      'N19 local_dev tier rejected in production build: ' +
      GuiGateVerdictToStr(LVerdict) + ' (' + LMsg + ')');
  finally
    LStore.Free;
  end;
end;

procedure TestN20_ClockRollbackOnLoad;
var
  LStore: TGuiProfileStore;
  LDir: string;
  LBundle: TGuiProfileBundle;
  LCtrl: string;
  LMsg: string;
  LVerdict, LV2: TGuiGateVerdict;
begin
  LStore := NewTestStore(LDir);
  try
    LCtrl := ControlsArray([ControlJsonEx('btn1', 'read', 'visual_map',
      '', '', '', '', nil)]);
    LVerdict := InstallAndLoad(LStore,
      BuildPack(MakeProfileJson('da001.test', 1, LCtrl), 1),
      'da001.test', LBundle, LMsg);
    Check(LVerdict = gvOk, 'N20 setup install ok');
    LVerdict := LStore.LoadVerifiedProfile('da001.test', Now - 2, LBundle, LV2, LMsg);
    Check((LVerdict = gvClockRollbackDetected),
      'N20 load with clock moved backwards 2d rejected: ' +
      GuiGateVerdictToStr(LVerdict));
    LVerdict := LStore.LoadVerifiedProfile('da001.test', Now, LBundle, LV2, LMsg);
    Check(LVerdict = gvOk, 'N20 load at real now still ok (state not poisoned)');
  finally
    LStore.Free;
  end;
end;

procedure TestN21_RevokedSigningKey;
var
  LStore: TGuiProfileStore;
  LDir: string;
  LBundle: TGuiProfileBundle;
  LCtrl: string;
  LMsg: string;
  LVerdict, LV2: TGuiGateVerdict;
begin
  LStore := NewTestStore(LDir);
  try
    LCtrl := ControlsArray([ControlJsonEx('btn1', 'read', 'visual_map',
      '', '', '', '', nil)]);
    LVerdict := InstallAndLoad(LStore,
      BuildPack(MakeProfileJson('da001.test', 1, LCtrl), 1),
      'da001.test', LBundle, LMsg);
    Check(LVerdict = gvOk, 'N21 setup install ok');
    LStore.RevokeKey(Da001TestKeyId, 'N21 test revoke', Now);
    LVerdict := LStore.LoadVerifiedProfile('da001.test', Now, LBundle, LV2, LMsg);
    Check((LVerdict = gvKeyRevoked),
      'N21 load after signing-key revoke denied: ' +
      GuiGateVerdictToStr(LVerdict));
    LVerdict := InstallAndLoad(LStore,
      BuildPack(MakeProfileJson('da001.test', 2, LCtrl), 2),
      'da001.test', LBundle, LMsg);
    Check((LVerdict = gvKeyRevoked),
      'N21 gen2 install with revoked key denied: ' +
      GuiGateVerdictToStr(LVerdict));
  finally
    LStore.Free;
  end;
end;

procedure TestN22_WatermarkRollback;
{ WO N22: 消费端正常加载 gen2（consumer.db 水位=2）后，共享只读库被替换为
  仅含旧 gen1 合法签名包的库文件 → DB2 水位拦截返回 gvGenerationRollback。 }
var
  LStore, LProd: TGuiProfileStore;
  LDir, LProdDir: string;
  LBundle: TGuiProfileBundle;
  LCtrl: string;
  LMsg: string;
  LVerdict, LV2: TGuiGateVerdict;
begin
  LCtrl := ControlsArray([ControlJsonEx('btn1', 'read', 'visual_map',
    '', '', '', '', nil)]);
  LStore := NewTestStore(LDir);
  try
    LVerdict := InstallAndLoad(LStore,
      BuildPack(MakeProfileJson('da001.test', 2, LCtrl), 2),
      'da001.test', LBundle, LMsg);
    Check((LVerdict = gvOk) and (LBundle.Generation = 2),
      'N22 setup consumer loaded gen2 (watermark=2)');
  finally
    LStore.Free;
  end;
  LProd := NewTestStore(LProdDir);
  try
    LVerdict := InstallAndLoad(LProd,
      BuildPack(MakeProfileJson('da001.test', 1, LCtrl), 1),
      'da001.test', LBundle, LMsg);
    Check(LVerdict = gvOk, 'N22 setup attacker old-gen pack itself is valid');
  finally
    LProd.Free;
  end;
  TFile.Copy(TPath.Combine(LProdDir, 'shared.db'),
    TPath.Combine(LDir, 'shared.db'), True);
  LStore := ReopenTestStore(LDir);
  try
    LVerdict := LStore.LoadVerifiedProfile('da001.test', Now, LBundle, LV2, LMsg);
    Check((LVerdict = gvGenerationRollback),
      'N22 consumer watermark blocks replaced old generation: ' +
      GuiGateVerdictToStr(LVerdict) + ' (' + LMsg + ')');
  finally
    LStore.Free;
  end;
end;

procedure TestN22b_SameGenerationReplacement;
{ 加固（非 WO 编号）：同代不同内容包重装必须被不可变代际拦截，活跃仍为首装内容。 }
var
  LStore: TGuiProfileStore;
  LDir: string;
  LBundle: TGuiProfileBundle;
  LCtrlA, LCtrlB: string;
  LSpec: TGuiControlSpec;
  LMsg: string;
  LVerdict, LV2: TGuiGateVerdict;
begin
  LStore := NewTestStore(LDir);
  try
    LCtrlA := ControlsArray([ControlJsonEx('btn1', 'read', 'visual_map',
      '', '', '', '', nil)]);
    LCtrlB := ControlsArray([ControlJsonEx('btn2', 'read', 'visual_map',
      '', '', '', '', nil)]);
    LVerdict := InstallAndLoad(LStore,
      BuildPack(MakeProfileJson('da001.test', 1, LCtrlA), 1),
      'da001.test', LBundle, LMsg);
    Check(LVerdict = gvOk, 'N22b setup gen1(A) install ok');
    LVerdict := InstallAndLoad(LStore,
      BuildPack(MakeProfileJson('da001.test', 1, LCtrlB), 1),
      'da001.test', LBundle, LMsg);
    Check((LVerdict <> gvOk),
      'N22b same-generation different-content reinstall blocked: ' +
      GuiGateVerdictToStr(LVerdict));
    LVerdict := LStore.LoadVerifiedProfile('da001.test', Now, LBundle, LV2, LMsg);
    Check((LVerdict = gvOk) and (LBundle.Generation = 1) and
      LBundle.FindControl('btn1', LSpec) and
      not LBundle.FindControl('btn2', LSpec),
      'N22b active profile remains original gen1(A) content');
  finally
    LStore.Free;
  end;
end;

procedure TestN23_OccludingOverlayBlocksClick;
var
  LStore: TGuiProfileStore;
  LDir: string;
  LDevice: TFakeDevice;
  LEnv: TTestEnv;
  LEngine: TGuiActionEngine;
  LResult: TGuiActionResult;
begin
  LStore := NewTestStore(LDir);
  LDevice := TFakeDevice.Create;
  LEnv := TTestEnv.Create;
  try
    InstallOk(LStore, MakeProfileJson('da001.test', 1,
      ControlsArray([ControlJsonEx('btn1', 'read', 'visual_map',
        '', '', '', '', nil)])), 1);
    LEnv.Fingerprint.WindowRect := TRect.Create(0, 0, 800, 600);
    LEngine := NewEngine(LStore, LDevice, LEnv,
      TFakeLocator.Create(glkVisualMap));
    try
      GGuardVerdict := gvOk;
      LEngine.SetOcclusionProvider(
        function(const ABundle: TGuiProfileBundle;
          const AEnv: TGuiEnvFingerprint): TArray<TWindowOcclusionInfo>
        var
          LInfo: TWindowOcclusionInfo;
        begin
          LInfo := Default(TWindowOcclusionInfo);
          LInfo.WindowRect := TRect.Create(100, 100, 300, 300);
          LInfo.IsAboveTarget := True;
          LInfo.IsLayered := True;
          LInfo.IsTransparent := False; { D3：实心 layered 遮挡窗（非 WS_EX_TRANSPARENT 穿透位）}
          Result := TArray<TWindowOcclusionInfo>.Create(LInfo);
        end);
      LResult := LEngine.ReadOnlyClick(MakeRequest('n23-act', 'btn1'));
      Check((LResult.Verdict = gvWindowOccluded) and (LDevice.ClickCount = 0),
        'N23 solid layered overlay above target blocks click');
      { D3 补（A1 §D3 + 设计 §3）：WS_EX_LAYERED|WS_EX_TRANSPARENT 透明穿透浮层
        视觉盖住目标，同样构成遮挡 -> gvWindowOccluded，0 点击 }
      LEngine.SetOcclusionProvider(
        function(const ABundle: TGuiProfileBundle;
          const AEnv: TGuiEnvFingerprint): TArray<TWindowOcclusionInfo>
        var
          LInfo: TWindowOcclusionInfo;
        begin
          LInfo := Default(TWindowOcclusionInfo);
          LInfo.WindowRect := TRect.Create(100, 100, 300, 300);
          LInfo.IsAboveTarget := True;
          LInfo.IsLayered := True;
          LInfo.IsTransparent := True;
          Result := TArray<TWindowOcclusionInfo>.Create(LInfo);
        end);
      LResult := LEngine.ReadOnlyClick(MakeRequest('n23-passthru', 'btn1'));
      Check((LResult.Verdict = gvWindowOccluded) and (LDevice.ClickCount = 0),
        'N23 D3 transparent click-through overlay blocks: ' +
        GuiGateVerdictToStr(LResult.Verdict));
      { WO ②: 上层 cloaked 幽灵窗（全屏/他桌面）→ OcclusionVerdict 跳过，不误报 }
      LEngine.SetOcclusionProvider(
        function(const ABundle: TGuiProfileBundle;
          const AEnv: TGuiEnvFingerprint): TArray<TWindowOcclusionInfo>
        var
          LInfo: TWindowOcclusionInfo;
        begin
          LInfo := Default(TWindowOcclusionInfo);
          LInfo.WindowRect := TRect.Create(100, 100, 300, 300);
          LInfo.IsAboveTarget := True;
          LInfo.IsLayered := True;
          LInfo.IsTransparent := False; { D3：实心 layered 遮挡窗（非 WS_EX_TRANSPARENT 穿透位）}
          LInfo.IsCloaked := True;
          Result := TArray<TWindowOcclusionInfo>.Create(LInfo);
        end);
      LResult := LEngine.ReadOnlyClick(MakeRequest('n23-cloak', 'btn1'));
      Check((LResult.Verdict = gvOk) and (LDevice.ClickCount = 1),
        'N23 cloaked ghost overlay does not block click: ' +
        GuiGateVerdictToStr(LResult.Verdict));
    finally
      LEngine.Free;
    end;
  finally
    {TFakeDevice: freed by Engine} LEnv.Free; LStore.Free;
  end;
end;

procedure TestN24_EdgeZnccAmbiguityTriad;
var
  LSnap, LTmpl: TPixelBuffer;
  LEdge: TEdgeZnccResult;
  LStore: TGuiProfileStore;
  LDir: string;
  LBundle: TGuiProfileBundle;
  LControl: TGuiControlSpec;
  LEnv: TGuiEnvFingerprint;
  LMsg: string;
  LVerdict, LV2: TGuiGateVerdict;
  LVisual: TVisualMapLocator;
  LPoint: TPoint;
  LRect: TRect;
begin
  { ① template inverted vs snapshot -> strong negative -> ezNotFound }
  LSnap := BitmapToBuffer(MakePatternBitmap(32, 32, False));
  LTmpl := BitmapToBuffer(MakePatternBitmap(32, 32, True));
  try
    TTemplateMatcher.FindEdgeZncc(LSnap, LTmpl, TRect.Create(0, 0, 32, 32), LEdge);
    Check((LEdge.Outcome = ezNotFound) and (LEdge.Score < -0.5),
      'N24a inverted template -> ezNotFound, score=' + FloatToStr(LEdge.Score));
  finally
    LSnap.Release;
    LTmpl.Release;
  end;
  { ② flat template (zero edge variance) -> ezFlat }
  LSnap := BitmapToBuffer(MakePatternBitmap(32, 32, False));
  LTmpl := BitmapToBuffer(SolidBitmap(16, 16, clGray));
  try
    TTemplateMatcher.FindEdgeZncc(LSnap, LTmpl, TRect.Create(0, 0, 32, 32), LEdge);
    Check(LEdge.Outcome = ezFlat,
      'N24b flat template -> ezFlat, score=' + FloatToStr(LEdge.Score));
  finally
    LSnap.Release;
    LTmpl.Release;
  end;
  { ③ two identical icons -> Top-2 ambiguity (matcher level) }
  LSnap := BuildTwoIconSnapshot;
  LTmpl := BitmapToBuffer(MakePatternBitmap(16, 16, False));
  try
    TTemplateMatcher.FindEdgeZncc(LSnap, LTmpl, TRect.Create(0, 0, 160, 40), LEdge);
    Check(LEdge.Outcome = ezAmbiguous,
      'N24c two identical icons -> ezAmbiguous (top2 margin <= 0.08), second=' +
      FloatToStr(LEdge.SecondScore));
  finally
    LSnap.Release;
    LTmpl.Release;
  end;
  { ③ engine locator level: ambiguity must surface as gvAnchorAmbiguous }
  LStore := NewTestStore(LDir);
  try
    LVerdict := InstallAndLoad(LStore,
      BuildPack(MakeProfileJson('da001.test', 1,
        ControlsArray([ControlJsonEx('icon1', 'read', 'visual_map',
          '', '', 'edge.png', '', nil)])), 1,
        Da001TestKeyId, 365, False, 'edge.png', PatternPngBytes),
      'da001.test', LBundle, LMsg);
    Check(LVerdict = gvOk, 'N24 setup install with edge.png ok: ' +
      GuiGateVerdictToStr(LVerdict));
    LVerdict := LStore.LoadVerifiedProfile('da001.test', Now, LBundle, LV2, LMsg);
    Check((LVerdict = gvOk) and LBundle.FindControl('icon1', LControl),
      'N24 setup bundle loads, icon1 control present');
    LVisual := TVisualMapLocator.Create(
      TBundleTemplateProvider.Create(@LBundle), nil);
    try
      LVisual.SetSnapshotProvider(
        function(const AEnv: TGuiEnvFingerprint): TPixelBuffer
        begin
          Result := BuildTwoIconSnapshot;
        end);
      LEnv := Default(TGuiEnvFingerprint);
      LVerdict := LVisual.Locate(LBundle, LControl, LEnv, LPoint, LRect, LMsg);
      Check((LVerdict = gvAnchorAmbiguous),
        'N24d two-icon snapshot -> gvAnchorAmbiguous: ' +
        GuiGateVerdictToStr(LVerdict) + ' (' + LMsg + ')');
    finally
      LVisual.Free;
    end;
  finally
    LStore.Free;
  end;
end;

procedure TestN25_EnvDriftAfterConfirm;
var
  LStore: TGuiProfileStore;
  LDir: string;
  LDevice: TFakeDevice;
  LEnv: TTestEnv;
  LEngine: TGuiActionEngine;
  LResult: TGuiActionResult;
  LConfirmed: Boolean;
begin
  LStore := NewTestStore(LDir);
  LDevice := TFakeDevice.Create;
  LEnv := TTestEnv.Create;
  try
    InstallOk(LStore, MakeProfileJson('da001.test', 1,
      ControlsArray([ControlJsonEx('btn1', 'commit', 'visual_map',
        'human_confirm', '', '', '', nil)])), 1);
    LEngine := NewEngine(LStore, LDevice, LEnv,
      TFakeLocator.Create(glkVisualMap));
    try
      GGuardVerdict := gvOk;
      LConfirmed := False;
      LEngine.SetConfirmCallback(
        function(const ARequest: TGuiActionRequest; const APoint: TPoint;
          const ARect: TRect): Boolean
        begin
          LConfirmed := True;
          Result := True;
        end);
      LEngine.SetEnvProvider(
        function(const ABundle: TGuiProfileBundle;
          out AEnv: TGuiEnvFingerprint; out AMessage: string): TGuiGateVerdict
        begin
          AEnv := LEnv.Fingerprint;
          if LConfirmed then
            AEnv.Title := 'ChangedAfterConfirm';
          AMessage := '';
          Result := gvOk;
        end);
      LResult := LEngine.ExecuteAction(MakeRequest('n25-act', 'btn1'));
      Check((LResult.Verdict = gvContextChangedAfterConfirm) and
        (LDevice.ClickCount = 0),
        'N25 env drift after confirm blocks commit click: ' +
        GuiGateVerdictToStr(LResult.Verdict));
    finally
      LEngine.Free;
    end;
  finally
    {TFakeDevice: freed by Engine} LEnv.Free; LStore.Free;
  end;
end;

procedure TestN26_CommitRetryAndDuplicate;
{ WO N26: ① commit 在 Gate-2 遭遮挡（0 点击、未建锁）后同 action_id 重试成功，不撞 commit_locks；
  ② 已存在 in_flight 锁记录时同 action_id 重发 → gvCommitDuplicateBlocked，0 点击。 }
var
  LStore: TGuiProfileStore;
  LDir: string;
  LDevice: TFakeDevice;
  LEnv: TTestEnv;
  LEngine: TGuiActionEngine;
  LResult: TGuiActionResult;
begin
  LStore := NewTestStore(LDir);
  LDevice := TFakeDevice.Create;
  LEnv := TTestEnv.Create;
  try
    InstallOk(LStore, MakeProfileJson('da001.test', 1,
      ControlsArray([ControlJsonEx('btn1', 'commit', 'visual_map',
        'human_confirm', '', '', '', nil)])), 1);
    LEngine := NewEngine(LStore, LDevice, LEnv,
      TFakeLocator.Create(glkVisualMap));
    try
      GConfirmResult := True;
      GGuardVerdict := gvOk;
      LEngine.SetOcclusionProvider(
        function(const ABundle: TGuiProfileBundle;
          const AEnv: TGuiEnvFingerprint): TArray<TWindowOcclusionInfo>
        var
          LInfo: TWindowOcclusionInfo;
        begin
          LInfo := Default(TWindowOcclusionInfo);
          LInfo.WindowRect := TRect.Create(100, 100, 300, 300);
          LInfo.IsAboveTarget := True;
          LInfo.IsLayered := True;
          LInfo.IsTransparent := False; { D3：实心 layered 遮挡窗（非 WS_EX_TRANSPARENT 穿透位）}
          Result := TArray<TWindowOcclusionInfo>.Create(LInfo);
        end);
      LResult := LEngine.ExecuteAction(MakeRequest('n26-retry', 'btn1'));
      Check((LResult.Verdict = gvWindowOccluded) and (LDevice.ClickCount = 0),
        'N26a occluded commit blocked before lock creation: ' +
        GuiGateVerdictToStr(LResult.Verdict));
      LEngine.SetOcclusionProvider(nil);
      LResult := LEngine.ExecuteAction(MakeRequest('n26-retry', 'btn1'));
      Check((LResult.Verdict = gvOk) and (LDevice.ClickCount = 1),
        'N26a same action_id retry succeeds (no lock collision): ' +
        GuiGateVerdictToStr(LResult.Verdict));
      Check(LStore.TryBeginCommit('n26-dup', 'da001.test', 'btn1', 1,
        'envhash-n26', Now),
        'N26b pre-seeded in-flight commit lock');
      LResult := LEngine.ExecuteAction(MakeRequest('n26-dup', 'btn1'));
      Check((LResult.Verdict = gvCommitDuplicateBlocked) and
        (LDevice.ClickCount = 1),
        'N26b duplicate commit blocked, no extra click: ' +
        GuiGateVerdictToStr(LResult.Verdict));
    finally
      LEngine.Free;
    end;
  finally
    {TFakeDevice: freed by Engine} LEnv.Free; LStore.Free;
  end;
end;

procedure TestN27_CircuitBreakerMatrix;
{ WO N27 熔断计分矩阵: ① gvGuardRoiCorrupted 阈值 1 次开闸, 二次调用直接返 gvCircuitOpen 且 0 输入;
  ② gvWindowOccluded 连续 5 次不触发熔断; ③ ResetCircuit 留痕解封后恢复可用。 }
var
  LStore: TGuiProfileStore;
  LDir: string;
  LDevice: TFakeDevice;
  LEnv: TTestEnv;
  LEngine: TGuiActionEngine;
  LReq: TGuiActionRequest;
  LResult: TGuiActionResult;
  LAllOccluded: Boolean;
  I: Integer;
begin
  { ①③ guard-corrupted 熔断 + ResetCircuit 解封 }
  LStore := NewTestStore(LDir);
  LDevice := TFakeDevice.Create;
  LEnv := TTestEnv.Create;
  try
    InstallOk(LStore, MakeProfileJson('da001.test', 1,
      ControlsArray([ControlJsonEx('edit1', 'write', 'visual_map',
        '', '', '', '', nil,
        '[{"name":"roi1","baseline_sha256":"abc","verify_mode":"edge_zncc","rect":{"x":0,"y":0,"w":10,"h":10}}]')])), 1);
    LEngine := NewEngine(LStore, LDevice, LEnv,
      TFakeLocator.Create(glkVisualMap));
    try
      GGuardVerdict := gvGuardRoiCorrupted;
      LReq := MakeRequest('n27-act', 'edit1');
      LReq.Text := 'should-not-type';
      LResult := LEngine.WriteText(LReq);
      Check((LResult.Verdict = gvGuardRoiCorrupted) and
        (Length(LDevice.TypedTexts) = 0),
        'N27a first guard-corrupted failure recorded, no input: ' +
        GuiGateVerdictToStr(LResult.Verdict));
      LResult := LEngine.WriteText(LReq);
      Check((LResult.Verdict = gvCircuitOpen) and
        (Length(LDevice.TypedTexts) = 0),
        'N27a circuit open on second call: ' +
        GuiGateVerdictToStr(LResult.Verdict));
      LStore.ResetCircuit('da001.test', 1, 'edit1');
      GGuardVerdict := gvOk;
      LResult := LEngine.WriteText(LReq);
      Check((LResult.Verdict = gvOk),
        'N27c ResetCircuit unblocks, write proceeds: ' +
        GuiGateVerdictToStr(LResult.Verdict));
    finally
      LEngine.Free;
    end;
  finally
    {TFakeDevice: freed by Engine} LEnv.Free; LStore.Free;
  end;
  { ② occluded x5 不熔断 }
  LStore := NewTestStore(LDir);
  LDevice := TFakeDevice.Create;
  LEnv := TTestEnv.Create;
  try
    InstallOk(LStore, MakeProfileJson('da001.test', 1,
      ControlsArray([ControlJsonEx('btn1', 'read', 'visual_map',
        '', '', '', '', nil)])), 1);
    LEngine := NewEngine(LStore, LDevice, LEnv,
      TFakeLocator.Create(glkVisualMap));
    try
      GGuardVerdict := gvOk;
      LEngine.SetOcclusionProvider(
        function(const ABundle: TGuiProfileBundle;
          const AEnv: TGuiEnvFingerprint): TArray<TWindowOcclusionInfo>
        var
          LInfo: TWindowOcclusionInfo;
        begin
          LInfo := Default(TWindowOcclusionInfo);
          LInfo.WindowRect := TRect.Create(100, 100, 300, 300);
          LInfo.IsAboveTarget := True;
          LInfo.IsLayered := True;
          LInfo.IsTransparent := False; { D3：实心 layered 遮挡窗（非 WS_EX_TRANSPARENT 穿透位）}
          Result := TArray<TWindowOcclusionInfo>.Create(LInfo);
        end);
      LAllOccluded := True;
      for I := 1 to 5 do
      begin
        LResult := LEngine.ReadOnlyClick(MakeRequest('n27-occ', 'btn1'));
        LAllOccluded := LAllOccluded and
          (LResult.Verdict = gvWindowOccluded);
      end;
      Check(LAllOccluded and (LDevice.ClickCount = 0),
        'N27b gvWindowOccluded x5 without circuit trip');
      LEngine.SetOcclusionProvider(nil);
      LResult := LEngine.ReadOnlyClick(MakeRequest('n27-occ-ok', 'btn1'));
      Check((LResult.Verdict = gvOk) and (LDevice.ClickCount = 1),
        'N27b click proceeds after 5 occlusions: ' +
        GuiGateVerdictToStr(LResult.Verdict));
    finally
      LEngine.Free;
    end;
  finally
    {TFakeDevice: freed by Engine} LEnv.Free; LStore.Free;
  end;
end;

procedure TestN28_RiskLitmusMatrix;
{ D8 litmus 泛化: 每风险级 x 入口匹配矩阵 — typed 入口错配必拒,
  通用入口按 control spec 派生, destructive 通用入口必拒。 }
var
  LStore: TGuiProfileStore;
  LDir: string;
  LDevice: TFakeDevice;
  LEnv: TTestEnv;
  LEngine: TGuiActionEngine;
  LReq: TGuiActionRequest;
  LResult: TGuiActionResult;
begin
  LStore := NewTestStore(LDir);
  LDevice := TFakeDevice.Create;
  LEnv := TTestEnv.Create;
  try
    InstallOk(LStore, MakeProfileJson('da001.test', 1,
      ControlsArray([
        ControlJsonEx('b1', 'read', 'visual_map', '', '', '', '', nil),
        ControlJsonEx('edit1', 'write', 'visual_map', '', '', '', '', nil),
        ControlJsonEx('btn1', 'commit', 'visual_map', 'human_confirm',
          '', '', '', nil),
        ControlJsonEx('del1', 'destructive', 'visual_map', 'human_confirm',
          '', '', '', nil)])), 1);
    LEngine := NewEngine(LStore, LDevice, LEnv,
      TFakeLocator.Create(glkVisualMap));
    try
      GGuardVerdict := gvOk;
      GConfirmResult := True;
      LReq := MakeRequest('n28-a', 'b1');
      LReq.Text := 'x';
      LResult := LEngine.WriteText(LReq);
      Check((LResult.Verdict = gvAnchorMismatch) and
        (Length(LDevice.TypedTexts) = 0),
        'N28a WriteText on read control denied as risk mismatch (' +
        LResult.Message + ')');
      LResult := LEngine.ReadOnlyClick(MakeRequest('n28-b', 'btn1'));
      Check((LResult.Verdict = gvAnchorMismatch) and (LDevice.ClickCount = 0),
        'N28b ReadOnlyClick on commit control denied (' + LResult.Message + ')');
      LResult := LEngine.ExecuteAction(MakeRequest('n28-c', 'del1'));
      Check((LResult.Verdict = gvHumanConfirmRequired) and
        (LDevice.ClickCount = 0) and (Length(LDevice.TypedTexts) = 0),
        'N28c generic entry on destructive control denied (' +
        LResult.Message + ')');
      LReq := MakeRequest('n28-d', 'edit1');
      LReq.Text := 'litmus';
      LResult := LEngine.ExecuteAction(LReq);
      Check((LResult.Verdict = gvOk) and (Length(LDevice.TypedTexts) = 1) and
        (LDevice.TypedTexts[0] = 'litmus'),
        'N28d generic entry derives write risk from control spec (' +
        LResult.Message + ')');
    finally
      LEngine.Free;
    end;
  finally
    LEnv.Free; LStore.Free;
  end;
end;

function QuerySharedDbCount(const ASharedDir, ASql: string): Integer;
var
  LConn: TFDConnection;
  LLink: TFDPhysSQLiteDriverLink;
  LQuery: TFDQuery;
begin
  LLink := TFDPhysSQLiteDriverLink.Create(nil);
  LLink.DriverID := 'SQLite';
  LConn := TFDConnection.Create(nil);
  try
    LConn.DriverName := 'SQLite';
    LConn.Params.Database := TPath.Combine(ASharedDir, 'shared.db');
    LConn.Connected := True;
    LQuery := TFDQuery.Create(nil);
    try
      LQuery.Connection := LConn;
      LQuery.SQL.Text := ASql;
      LQuery.Open;
      Result := LQuery.Fields[0].AsInteger;
    finally
      LQuery.Free;
    end;
  finally
    LConn.Free;
    LLink.Free;
  end;
end;

procedure TestN29_CleanupStaleArtifacts;
var
  LStore: TGuiProfileStore;
  LDir: string;
  LBundle: TGuiProfileBundle;
  LVerdict: TGuiGateVerdict;
  LMsg: string;
  LRemoved: Integer;
begin
  LStore := NewTestStore(LDir);
  try
    InstallOk(LStore, MakeProfileJson('da001.test', 1,
      ControlsArray([ControlJsonEx('b1', 'read', 'visual_map', '', '', '', '', nil)])), 1);
    InstallOk(LStore, MakeProfileJson('da001.test', 2,
      ControlsArray([ControlJsonEx('b1', 'read', 'visual_map', '', '', '', '', nil)])), 1);
    Check(QuerySharedDbCount(LDir,
      'SELECT COUNT(*) FROM gui_profiles_cache WHERE profile_key=''da001.test''') = 2,
      'N29a two generations cached before cleanup');
    LRemoved := LStore.CleanupStaleArtifacts(30);
    Check((LRemoved >= 1) and (QuerySharedDbCount(LDir,
      'SELECT COUNT(*) FROM gui_profiles_cache WHERE profile_key=''da001.test''') = 1),
      'N29b superseded generation removed, latest kept (removed=' +
      IntToStr(LRemoved) + ')');
    LVerdict := LStore.LoadVerifiedProfile('da001.test', Now, LBundle, LVerdict, LMsg);
    Check((LVerdict = gvOk) and (LBundle.Generation = 2),
      'N29c latest generation still loadable after cleanup (' + LMsg + ')');
  finally
    LStore.Free;
  end;
end;

procedure TestPositives;
var
  LStore: TGuiProfileStore;
  LDir: string;
  LDevice: TFakeDevice;
  LEnv: TTestEnv;
  LEngine: TGuiActionEngine;
  LReq: TGuiActionRequest;
  LResult: TGuiActionResult;
begin
  LStore := NewTestStore(LDir);
  LDevice := TFakeDevice.Create;
  LEnv := TTestEnv.Create;
  try
    InstallOk(LStore, MakeProfileJson('da001.test', 1,
      ControlsArray([
        ControlJsonEx('b1', 'read', 'visual_map', '', '', '', '', nil),
        ControlJsonEx('edit1', 'write', 'visual_map', '', '', '', '', nil),
        ControlJsonEx('btn1', 'commit', 'visual_map', 'human_confirm',
          '', '', '', nil)])), 1);
    LEngine := NewEngine(LStore, LDevice, LEnv,
      TFakeLocator.Create(glkVisualMap));
    try
      GGuardVerdict := gvOk;
      GConfirmResult := True;
      LResult := LEngine.ReadOnlyClick(MakeRequest('p1', 'b1'));
      Check((LResult.Verdict = gvOk) and (LDevice.ClickCount = 1),
        'POS read click dispatched');
      LReq := MakeRequest('p2', 'edit1');
      LReq.Text := 'hello';
      LResult := LEngine.WriteText(LReq);
      Check((LResult.Verdict = gvOk) and (Length(LDevice.TypedTexts) = 1) and
        (LDevice.TypedTexts[0] = 'hello'), 'POS write text dispatched');
      LResult := LEngine.CommitClick(MakeRequest('p3', 'btn1'));
      Check((LResult.Verdict = gvOk) and (LDevice.ClickCount = 3),
        'POS commit click after confirm dispatched');
    finally
      LEngine.Free;
    end;
  finally
    {TFakeDevice: interfaced object, freed by Engine} LEnv.Free; LStore.Free;
  end;
end;

begin
  Randomize;
  GPass := 0; GFail := 0;
  GConfirmResult := True;
  GGuardVerdict := gvOk;
  try
    Writeln('>> TestN28_RiskLitmusMatrix');
    TestN28_RiskLitmusMatrix;
    Writeln('>> TestN29_CleanupStaleArtifacts');
    TestN29_CleanupStaleArtifacts;
    Writeln('>> TestPositives');
    TestPositives;
    Writeln('>> TestN01_WriteDeniedWhenGuardFails');
    TestN01_WriteDeniedWhenGuardFails;
    Writeln('>> TestN02_CommitWithoutConfirm');
    TestN02_CommitWithoutConfirm;
    Writeln('>> TestN03_ScopedTokenMismatch');
    TestN03_ScopedTokenMismatch;
    Writeln('>> TestN04_ExpiredNewGenerationDoesNotPolluteCurrent');
    TestN04_ExpiredNewGenerationDoesNotPolluteCurrent;
    Writeln('>> TestN05_RevokedGenerationWatermark');
    TestN05_RevokedGenerationWatermark;
    Writeln('>> TestN06_UnknownSigningKey');
    TestN06_UnknownSigningKey;
    Writeln('>> TestN07_CorruptSignature');
    TestN07_CorruptSignature;
    Writeln('>> TestN08_09_EnvDrift');
    TestN08_09_EnvDrift;
    Writeln('>> TestN10_ExpectedLabelsMismatch');
    TestN10_ExpectedLabelsMismatch;
    Writeln('>> TestN11_ColorMatch');
    TestN11_ColorMatch;
    Writeln('>> TestN12_TemplateGuardMissing');
    TestN12_TemplateGuardMissing;
    Writeln('>> TestN13_TemplateBytesTampered');
    TestN13_TemplateBytesTampered;
    Writeln('>> TestN14_CalibratorEqualsApproverRejected');
    TestN14_CalibratorEqualsApproverRejected;
    Writeln('>> TestN15_DbCheckRejectsEqualCalibratorApprover');
    TestN15_DbCheckRejectsEqualCalibratorApprover;
    Writeln('>> TestN16_UncertainResolveAbortedAllowsRetry');
    TestN16_UncertainResolveAbortedAllowsRetry;
  except
    on E: Exception do
    begin
      Writeln('EXCEPTION ', E.ClassName, ': ', E.Message);
      Inc(GFail);
    end;
  end;
  RunGateTest('TestN17_TamperedExpandedColumn', TestN17_TamperedExpandedColumn);
  RunGateTest('TestN18_ZipSlipTemplatePath', TestN18_ZipSlipTemplatePath);
  RunGateTest('TestN19_LocalDevTierRejected', TestN19_LocalDevTierRejected);
  RunGateTest('TestN20_ClockRollbackOnLoad', TestN20_ClockRollbackOnLoad);
  RunGateTest('TestN21_RevokedSigningKey', TestN21_RevokedSigningKey);
  RunGateTest('TestN22_WatermarkRollback', TestN22_WatermarkRollback);
  RunGateTest('TestN22b_SameGenerationReplacement', TestN22b_SameGenerationReplacement);
  RunGateTest('TestN23_OccludingOverlayBlocksClick', TestN23_OccludingOverlayBlocksClick);
  RunGateTest('TestN24_EdgeZnccAmbiguityTriad', TestN24_EdgeZnccAmbiguityTriad);
  RunGateTest('TestN25_EnvDriftAfterConfirm', TestN25_EnvDriftAfterConfirm);
  RunGateTest('TestN26_CommitRetryAndDuplicate', TestN26_CommitRetryAndDuplicate);
  RunGateTest('TestN27_CircuitBreakerMatrix', TestN27_CircuitBreakerMatrix);
  Writeln(Format('RESULT: %d passed, %d failed', [GPass, GFail]));
  Halt(GFail);
end.
