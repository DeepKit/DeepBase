program Da001.NegativeGateTests;

{ WO-20261215-DA-001 甲：DeepBaseDesktopActor P0 负例门禁 12 项 (+N13 模板篡改)。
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
  LReq, LRes: TGuiActionRequest;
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
        LConn.ExecSQL('INSERT INTO gui_profiles (profile_key, generation, ' +
          'calibrator_id, approver_id) VALUES (''da001.dbcheck'', 1, ''same'', ''same'')');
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
  Writeln(Format('RESULT: %d passed, %d failed', [GPass, GFail]));
  Halt(GFail);
end.
