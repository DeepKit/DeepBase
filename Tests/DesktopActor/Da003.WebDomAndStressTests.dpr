program Da003.WebDomAndStressTests;

{ WO-20261216-DA-003 甲：web_dom 契约机测 W01-W07 + 压力机测 S01/S02。
  确定性、无真实桌面输入：假 WebDom 执行器 + 假浏览器会话 + 假设备。
  退出码 = 失败数。复用只读 Da001.TestKit (TFakeDevice/TTestEnv/MakeProfileJson)。 }

{$APPTYPE CONSOLE}

uses
  Winapi.Windows,
  System.SysUtils, System.Classes, FireDAC.Stan.Option, FireDAC.Stan.Async, System.JSON, System.DateUtils, System.Types,
  System.IOUtils, System.SyncObjs, System.Generics.Collections, System.RTTI,
  FireDAC.Comp.Client, FireDAC.Stan.Intf, FireDAC.Stan.Def,
  FireDAC.Phys.SQLite, FireDAC.Stan.ExprFuncs, FireDAC.DApt,
  DeepBase.Desktop.Actor.Types,
  DeepBase.Desktop.Actor.ProfileStore,
  DeepBase.Desktop.Actor.Engine,
  DeepBase.Desktop.Actor.Locators,
  DeepBase.Desktop.Actor.Locator.WebDom,
  DeepBase.Desktop.Actor.Bridge.Cdp,
  DeepBase.Browser.Types,
  DeepBase.Browser.CDP,
  DeepBase.Desktop.Perception.OcrWinRt,
  DeepBase.Desktop.Perception.ColorMatch,
  DeepBase.Desktop.Screen.Click.RegionLocator,
  System.Zip, Winapi.Psapi, Vcl.Graphics,
  Da001.TestKit in 'Da001.TestKit.pas';

var
  GFail: Integer = 0;
  GConfirmResult: Boolean = True;
  GGuardVerdict: TGuiGateVerdict = gvOk;

procedure Check(ACond: Boolean; const AName: string);
begin
  if ACond then
    Writeln('PASS: ' + AName)
  else
  begin
    Inc(GFail);
    Writeln('FAIL: ' + AName);
  end;
end;

{ ---------------- 假 WebDom 执行器 ---------------- }

type
  TFakeWebDomExecutor = class(TInterfacedObject, IWebDomExecutor)
  public
    ResponseJson: string;   { ExecuteScript 返回的 locator 响应 JSON }
    FailScript: Boolean;    { True 时抛异常（模拟 CDP 断链） }
    DispatchCount: Integer;
    DispatchOk: Boolean;
    LastPayload: string;
    constructor Create;
    function ExecuteScript(const AScript: string;
      const AArgs: TArray<TValue>): TValue;
    function ExecuteDispatch(const APayloadJson: string): Boolean;
  end;

constructor TFakeWebDomExecutor.Create;
begin
  inherited Create;
  DispatchOk := True;
end;

function TFakeWebDomExecutor.ExecuteScript(const AScript: string;
  const AArgs: TArray<TValue>): TValue;
begin
  if FailScript then
    raise Exception.Create('fake cdp broken pipe');
  Result := TValue.From<string>(ResponseJson);
end;

function TFakeWebDomExecutor.ExecuteDispatch(const APayloadJson: string): Boolean;
begin
  Inc(DispatchCount);
  LastPayload := APayloadJson;
  Result := DispatchOk;
end;

{ ---------------- 假浏览器会话 (W07) ---------------- }

type
  TFakeBrowserSession = class(TInterfacedObject, IBrowserSession)
  public
    Mode: Integer; { 0 正常; 1 断链(False); 2 value 非法 JSON }
    CallCount: Integer;
    InnerValue: string;
    function IsReady: Boolean;
    function GetCurrentUrl: string;
    function GetLastError: string;
    function Navigate(const AUrl: string; ATimeoutMs: Integer;
      out AError: string): Boolean;
    function ExecuteScript(const AScript: string; out AError: string): Boolean;
    function EvaluateScript(const AScript: string; ATimeoutMs: Integer;
      out AJsonResult, AError: string): Boolean;
    function CallDevToolsProtocol(const AMethod, AParams: string;
      ATimeoutMs: Integer; out AJsonResult, AError: string): Boolean;
    function CaptureScreenshot(out AImage: TBytes; out AError: string): Boolean;
    function GetSessionId: TBrowserSessionId;
    function GetState: TBrowserSessionState;
    function AsAutomationSession: IBrowserAutomationSession;
  end;

function TFakeBrowserSession.IsReady: Boolean;
begin
  Result := Mode <> 1;
end;

function TFakeBrowserSession.GetCurrentUrl: string;
begin
  Result := 'https://example.invalid/app';
end;

function TFakeBrowserSession.GetLastError: string;
begin
  Result := '';
end;

function TFakeBrowserSession.Navigate(const AUrl: string; ATimeoutMs: Integer;
  out AError: string): Boolean;
begin
  AError := '';
  Result := Mode <> 1;
end;

function TFakeBrowserSession.ExecuteScript(const AScript: string;
  out AError: string): Boolean;
begin
  AError := '';
  Result := Mode <> 1;
end;

function TFakeBrowserSession.EvaluateScript(const AScript: string;
  ATimeoutMs: Integer; out AJsonResult, AError: string): Boolean;
begin
  AJsonResult := '';
  AError := '';
  Result := Mode <> 1;
end;

function TFakeBrowserSession.CallDevToolsProtocol(const AMethod, AParams: string;
  ATimeoutMs: Integer; out AJsonResult, AError: string): Boolean;
var
  LInner: string;
begin
  Inc(CallCount);
  AError := '';
  if Mode = 1 then
  begin
    AJsonResult := '';
    AError := 'fake session broken';
    Exit(False);
  end;
  if Mode = 2 then
    LInner := 'not-json!!'
  else
    LInner := InnerValue;
  { CDP Runtime.evaluate 响应形态：result.result.value = 字符串值 }
  AJsonResult := '{"result":{"result":{"type":"string","value":' +
    TJSONString.Create(LInner).ToJSON + '}}}';
  Result := True;
end;

function TFakeBrowserSession.CaptureScreenshot(out AImage: TBytes;
  out AError: string): Boolean;
begin
  AImage := nil;
  AError := '';
  Result := Mode <> 1;
end;

function TFakeBrowserSession.GetSessionId: TBrowserSessionId;
begin
  Result := 'da003-fake-session';
end;

function TFakeBrowserSession.GetState: TBrowserSessionState;
begin
  Result := bssReady;
end;

function TFakeBrowserSession.AsAutomationSession: IBrowserAutomationSession;
begin
  Result := Self as IBrowserAutomationSession;
end;

{ ---------------- 引擎装配辅助 ---------------- }

function ControlJsonEx(const AKey, ARisk, ALocatorKind, ACommitMode: string;
  const AExtraPairs: string = ''): string;
var
  LObj, LExtra: TJSONObject;
  I: Integer;
begin
  LObj := TJSONObject.Create;
  try
    LObj.AddPair('control_key', AKey);
    LObj.AddPair('risk_level', ARisk);
    LObj.AddPair('locator_kind', ALocatorKind);
    if ACommitMode <> '' then
      LObj.AddPair('commit_guard_mode', ACommitMode);
    if AExtraPairs <> '' then
    begin
      LExtra := TJSONObject.ParseJSONValue('{' + AExtraPairs + '}') as TJSONObject;
      try
        for I := 0 to LExtra.Count - 1 do
          LObj.AddPair(LExtra.Pairs[I].JsonString.Value,
            LExtra.Pairs[I].JsonValue.Clone as TJSONValue);
      finally
        LExtra.Free;
      end;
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
  AEnv: TTestEnv; AExecutor: IWebDomExecutor): TGuiActionEngine;
begin
  Result := TGuiActionEngine.Create(AStore, ADevice);
  Result.SetLiveWindowGateEnabled(False);
  Result.SetEnvProvider(AEnv.Provider);
  Result.SetWebDomExecutor(AExecutor);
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
  Result.ProfileKey := 'da003.test';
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
    BuildPack(AProfileJson, AGeneration), 'da003.test', LBundle, LMsg);
  if LVerdict <> gvOk then
    raise Exception.Create('setup install failed: ' + LMsg);
end;

function WebFoundJson(const AX, AY, AW, AH: Double; ADpr: Double;
  AMatchCount: Integer; AInViewport: Boolean = True;
  const AUrl: string = 'https://example.invalid/app';
  AUrlMatched: Boolean = True; ARowMatched: Boolean = True): string;
var
  LObj: TJSONObject;
begin
  LObj := TJSONObject.Create;
  try
    LObj.AddPair('found', TJSONBool.Create(True));
    LObj.AddPair('x', TJSONNumber.Create(AX));
    LObj.AddPair('y', TJSONNumber.Create(AY));
    LObj.AddPair('w', TJSONNumber.Create(AW));
    LObj.AddPair('h', TJSONNumber.Create(AH));
    LObj.AddPair('dpr', TJSONNumber.Create(ADpr));
    LObj.AddPair('matchCount', TJSONNumber.Create(AMatchCount));
    LObj.AddPair('inViewport', TJSONBool.Create(AInViewport));
    LObj.AddPair('url', AUrl);
    LObj.AddPair('urlMatched', TJSONBool.Create(AUrlMatched));
    LObj.AddPair('rowMatched', TJSONBool.Create(ARowMatched));
    Result := LObj.ToJSON;
  finally
    LObj.Free;
  end;
end;

function WebControlJson(const AKey, ARisk, ACommitMode: string;
  const ASelector: string = '#submit'; const AActionMode: string = '';
  const ATargetMatch: string = ''): string;
var
  LExtra: string;
begin
  LExtra := '"web_selector":"' + ASelector + '"';
  if AActionMode <> '' then
    LExtra := LExtra + ',"action_mode":"' + AActionMode + '"';
  if ATargetMatch <> '' then
    LExtra := LExtra + ',"target_match":"' + ATargetMatch + '"';
  Result := ControlJsonEx(AKey, ARisk, 'web_dom', ACommitMode, LExtra);
end;

var
  GKeepExecutor: IWebDomExecutor;
  GKeepDevice: IDesktopInputDevice;
  GKeepSession: IBrowserSession;

{ 假件为 TInterfacedObject: 引擎释放其接口引用后对象自毁, 裸对象变量悬垂;
  全局接口变量钉住引用 (旧实例在下次 Pin 时释放)。 }
procedure PinExecutor(const AObj: TFakeWebDomExecutor);
begin GKeepExecutor := AObj; end;

procedure PinDevice(const AObj: TFakeDevice);
begin GKeepDevice := AObj; end;

procedure PinSession(const AObj: TFakeBrowserSession);
begin GKeepSession := AObj; end;

{ ---------------- W01 DPR/滚动/缩放折算 ---------------- }

procedure TestW01_DprScrollZoomConversion;
var
  LExecutor: TFakeWebDomExecutor;
  LLocator: TWebDomLocator;
  LProfile: TGuiProfileBundle;
  LControl: TGuiControlSpec;
  LEnv: TGuiEnvFingerprint;
  LPoint: TPoint;
  LRect: TRect;
  LMsg: string;
  LVerdict: TGuiGateVerdict;
begin
  LExecutor := TFakeWebDomExecutor.Create;
  PinExecutor(LExecutor);
  try
    LLocator := TWebDomLocator.Create(LExecutor);
    try
      FillChar(LProfile, SizeOf(LProfile), 0);
      FillChar(LControl, SizeOf(LControl), 0);
      LControl.ControlKey := 'btn1';
      LControl.LocatorKind := glkWebDom;
      LControl.WebSelector := '#submit';
      FillChar(LEnv, SizeOf(LEnv), 0);
      LEnv.ScreenOrigin := Point(10, 20);
      LEnv.DpiScalePct := 125;
      { dpr=1.25: CSS (100,50,80,40) -> 期望屏幕矩形
        (10+125, 20+Round(62.5)=63->83?, ...)
        按分量: L=10+Round(100*1.25)=135, T=20+Round(50*1.25)=20+63=83 (Round 半偶数: 62.5->62? Delphi Round=banker's: 62.5->62)
        用整除友好的坐标避免半值歧义：(100,48,80,32) }
      LExecutor.ResponseJson := WebFoundJson(100, 48, 80, 32, 1.25, 1);
      LVerdict := LLocator.Locate(LProfile, LControl, LEnv, LPoint, LRect, LMsg);
      Check((LVerdict = gvOk) and (LRect.Left = 135) and (LRect.Top = 80) and
        (LRect.Right = 235) and (LRect.Bottom = 120),
        'W01 dpr=1.25 css->screen rect exact (got ' + IntToStr(LRect.Left) + ',' +
        IntToStr(LRect.Top) + ',' + IntToStr(LRect.Right) + ',' +
        IntToStr(LRect.Bottom) + ' verdict=' + IntToStr(Ord(LVerdict)) + ' ' + LMsg + ')');
      Check((LPoint.X = 185) and (LPoint.Y = 100), 'W01 center point');
      { 滚动后：脚本以 getBoundingClientRect 返回视口坐标，
        同一元素滚动后 y 减小 200 CSS px -> 屏幕 Top 相应上移 250 物理 px }
      LExecutor.ResponseJson := WebFoundJson(100, -152, 80, 32, 1.25, 1);
      LVerdict := LLocator.Locate(LProfile, LControl, LEnv, LPoint, LRect, LMsg);
      Check((LVerdict = gvOk) and (LRect.Top = 20 - 190) ,
        'W01 scrolled rect shifts by scroll*dpr (top=' + IntToStr(LRect.Top) + ')');
      { dpr=1.5 缩放档 }
      LExecutor.ResponseJson := WebFoundJson(10, 10, 20, 20, 1.5, 1);
      LVerdict := LLocator.Locate(LProfile, LControl, LEnv, LPoint, LRect, LMsg);
      Check((LVerdict = gvOk) and (LRect.Left = 25) and (LRect.Top = 35) and
        (LRect.Right = 55) and (LRect.Bottom = 65),
        'W01 dpr=1.5 zoom conversion exact');
    finally
      LLocator.Free;
    end;
  finally
    { TFakeWebDomExecutor 为 TInterfacedObject: 接口引用归零自毁, 不手动 Free }
  end;
end;

{ ---------------- W02 多命中拒绝 ---------------- }

procedure TestW02_MultiMatchRejected;
var
  LStore: TGuiProfileStore;
  LDir: string;
  LDevice: TFakeDevice;
  LEnv: TTestEnv;
  LExecutor: TFakeWebDomExecutor;
  LEngine: TGuiActionEngine;
  LResult: TGuiActionResult;
begin
  LStore := NewTestStore(LDir);
  LDevice := TFakeDevice.Create;
  PinDevice(LDevice);
  LEnv := TTestEnv.Create;
  LExecutor := TFakeWebDomExecutor.Create;
  PinExecutor(LExecutor);
  try
    InstallOk(LStore, MakeProfileJson('da003.test', 1,
      ControlsArray([WebControlJson('btn1', 'read', '')])), 1);
    LEngine := NewEngine(LStore, LDevice, LEnv, LExecutor);
    try
      GGuardVerdict := gvOk;
      LExecutor.ResponseJson := WebFoundJson(100, 100, 80, 40, 1.0, 3);
      LResult := LEngine.ReadOnlyClick(MakeRequest('w02-act', 'btn1'));
      Check((LResult.Verdict = gvAnchorAmbiguous) and (LDevice.ClickCount = 0),
        'W02 matchCount=3 first_unique -> gvAnchorAmbiguous 0 clicks (' +
        LResult.Message + ')');
      { first_visible 模式：脚本侧收敛为首个可见元素，响应 matchCount=1 -> 放行 }
      InstallOk(LStore, MakeProfileJson('da003.test', 2,
        ControlsArray([WebControlJson('btn1', 'read', '', '#submit',
          'cdp_dom_dispatch', 'first_visible')])), 2);
      LEngine.Free;
      LEngine := NewEngine(LStore, LDevice, LEnv, LExecutor);
      LExecutor.ResponseJson := WebFoundJson(100, 100, 80, 40, 1.0, 1);
      LResult := LEngine.ReadOnlyClick(MakeRequest('w02-act2', 'btn1'));
      Check((LResult.Verdict = gvOk) and (LDevice.ClickCount = 0),
        'W02b first_visible resolved single -> ok read (' + LResult.Message + ')');
    finally
      LEngine.Free;
    end;
  finally
    LEnv.Free; LStore.Free;
  end;
end;

{ ---------------- W03 iframe/shadow 穿透 ---------------- }

procedure TestW03_FrameShadowPenetration;
var
  LExecutor: TFakeWebDomExecutor;
  LLocator: TWebDomLocator;
  LProfile: TGuiProfileBundle;
  LControl: TGuiControlSpec;
  LEnv: TGuiEnvFingerprint;
  LPoint: TPoint;
  LRect: TRect;
  LMsg: string;
  LVerdict: TGuiGateVerdict;
begin
  LExecutor := TFakeWebDomExecutor.Create;
  PinExecutor(LExecutor);
  try
    LLocator := TWebDomLocator.Create(LExecutor);
    try
      FillChar(LProfile, SizeOf(LProfile), 0);
      FillChar(LControl, SizeOf(LControl), 0);
      LControl.ControlKey := 'deep1';
      LControl.LocatorKind := glkWebDom;
      LControl.WebSelector := '.inner-btn';
      LControl.WebFramePath := TArray<string>.Create('iframe#host');
      LControl.WebShadowHosts := TArray<string>.Create('#shadow-host');
      FillChar(LEnv, SizeOf(LEnv), 0);
      LEnv.ScreenOrigin := Point(0, 0);
      LExecutor.ResponseJson := WebFoundJson(40, 30, 60, 24, 1.0, 1);
      LVerdict := LLocator.Locate(LProfile, LControl, LEnv, LPoint, LRect, LMsg);
      Check((LVerdict = gvOk) and (LRect.Left = 40) and (LRect.Top = 30),
        'W03 iframe+shadow host penetration located (' + LMsg + ')');
    finally
      LLocator.Free;
    end;
  finally
  end;
end;

{ ---------------- W04 URL 不一致拒绝 ---------------- }

procedure TestW04_UrlMismatchRejected;
var
  LStore: TGuiProfileStore;
  LDir: string;
  LDevice: TFakeDevice;
  LEnv: TTestEnv;
  LExecutor: TFakeWebDomExecutor;
  LEngine: TGuiActionEngine;
  LResult: TGuiActionResult;
begin
  LStore := NewTestStore(LDir);
  LDevice := TFakeDevice.Create;
  PinDevice(LDevice);
  LEnv := TTestEnv.Create;
  LExecutor := TFakeWebDomExecutor.Create;
  PinExecutor(LExecutor);
  try
    InstallOk(LStore, MakeProfileJson('da003.test', 1,
      ControlsArray([ControlJsonEx('btn1', 'read', 'web_dom', '',
        '"web_selector":"#s","web_url_regex":"^https://trusted\\.invalid/app"')])), 1);
    LEngine := NewEngine(LStore, LDevice, LEnv, LExecutor);
    try
      GGuardVerdict := gvOk;
      LExecutor.ResponseJson := WebFoundJson(10, 10, 50, 20, 1.0, 1, True,
        'https://evil.invalid/phish', False);
      LResult := LEngine.ReadOnlyClick(MakeRequest('w04-act', 'btn1'));
      Check((LResult.Verdict <> gvOk) and (LDevice.ClickCount = 0),
        'W04 url regex mismatch rejected 0 clicks (verdict=' +
        IntToStr(Ord(LResult.Verdict)) + ' ' + LResult.Message + ')');
      LExecutor.ResponseJson := WebFoundJson(10, 10, 50, 20, 1.0, 1, True,
        'https://trusted.invalid/app/page');
      LResult := LEngine.ReadOnlyClick(MakeRequest('w04-act2', 'btn1'));
      Check((LResult.Verdict = gvOk),
        'W04b url regex match passes (' + LResult.Message + ')');
    finally
      LEngine.Free;
    end;
  finally
    LEnv.Free; LStore.Free;
  end;
end;

{ ---------------- W05 行内多义拒绝 ---------------- }

procedure TestW05_RowAmbiguityRejected;
var
  LStore: TGuiProfileStore;
  LDir: string;
  LDevice: TFakeDevice;
  LEnv: TTestEnv;
  LExecutor: TFakeWebDomExecutor;
  LEngine: TGuiActionEngine;
  LResult: TGuiActionResult;
  LResp: string;
begin
  LStore := NewTestStore(LDir);
  LDevice := TFakeDevice.Create;
  PinDevice(LDevice);
  LEnv := TTestEnv.Create;
  LExecutor := TFakeWebDomExecutor.Create;
  PinExecutor(LExecutor);
  try
    InstallOk(LStore, MakeProfileJson('da003.test', 1,
      ControlsArray([ControlJsonEx('rowbtn', 'read', 'web_dom', '',
        '"web_selector":".row-btn","row_selector":"tr.row"')])), 1);
    LEngine := NewEngine(LStore, LDevice, LEnv, LExecutor);
    try
      GGuardVerdict := gvOk;
      { rowMatched=false -> 行上下文未证 -> 拒 }
      LResp := WebFoundJson(10, 10, 50, 20, 1.0, 1, True,
        'https://example.invalid/app', True, False);
      LExecutor.ResponseJson := LResp;
      LResult := LEngine.ReadOnlyClick(MakeRequest('w05-act', 'rowbtn'));
      Check((LResult.Verdict <> gvOk) and (LDevice.ClickCount = 0),
        'W05 missing rowMatched rejected (verdict=' +
        IntToStr(Ord(LResult.Verdict)) + ' ' + LResult.Message + ')');
    finally
      LEngine.Free;
    end;
  finally
    LEnv.Free; LStore.Free;
  end;
end;

{ ---------------- W06 commit 确认 + 重复锁 ---------------- }

procedure TestW06_CommitConfirmAndDuplicateLock;
var
  LStore: TGuiProfileStore;
  LDir: string;
  LDevice: TFakeDevice;
  LEnv: TTestEnv;
  LExecutor: TFakeWebDomExecutor;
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
  PinDevice(LDevice);
  LEnv := TTestEnv.Create;
  LExecutor := TFakeWebDomExecutor.Create;
  PinExecutor(LExecutor);
  try
    InstallOk(LStore, MakeProfileJson('da003.test', 1,
      ControlsArray([WebControlJson('btn1', 'commit', 'human_confirm',
        '#submit', 'cdp_dom_dispatch')])), 1);
    LEngine := NewEngine(LStore, LDevice, LEnv, LExecutor);
    LEngine.SetConfirmCallback(
      function(const ARequest: TGuiActionRequest; const APoint: TPoint;
        const ARect: TRect): Boolean
      begin
        Result := GConfirmResult;
      end);
    try
      GGuardVerdict := gvOk;
      LExecutor.ResponseJson := WebFoundJson(10, 10, 50, 20, 1.0, 1);
      { 未确认 -> gvHumanConfirmRequired, 0 dispatch }
      GConfirmResult := False;
      LResult := LEngine.CommitClick(MakeRequest('w06-act', 'btn1'));
      Check((LResult.Verdict = gvHumanConfirmRequired) and
        (LExecutor.DispatchCount = 0) and (LDevice.ClickCount = 0),
        'W06 unconfirmed commit -> gvHumanConfirmRequired 0 dispatch (' +
        LResult.Message + ')');
      { 确认 -> DOM dispatch 一次, 物理点击 0 }
      GConfirmResult := True;
      { 换新 action_id: 未确认尝试的幂等锁已占位 (DUPLICATE 语义由第三步验) }
      LResult := LEngine.CommitClick(MakeRequest('w06-act2', 'btn1'));
      Check((LResult.Verdict = gvOk) and (LExecutor.DispatchCount = 1) and
        (LDevice.ClickCount = 0),
        'W06 confirmed commit -> dom dispatch once (' + LResult.Message + ')');
      { 重复同 action_id -> gvCommitDuplicateBlocked, dispatch 仍 1 }
      LResult := LEngine.CommitClick(MakeRequest('w06-act2', 'btn1'));
      Check((LResult.Verdict = gvCommitDuplicateBlocked) and
        (LExecutor.DispatchCount = 1),
        'W06 duplicate commit blocked (' + LResult.Message + ')');
    finally
      LEngine.Free;
    end;
  finally
    LEnv.Free; LStore.Free;
  end;
end;

{ ---------------- W07 CDP 桥接真链 (假会话) ---------------- }

procedure TestW07_CdpBridgeFakeSession;
var
  LSession: TFakeBrowserSession;
  LStrategy: TCDPStrategy;
  LExecutor: TCdpWebDomExecutor;
  LLocator: TWebDomLocator;
  LProfile: TGuiProfileBundle;
  LControl: TGuiControlSpec;
  LEnv: TGuiEnvFingerprint;
  LPoint: TPoint;
  LRect: TRect;
  LMsg: string;
  LVerdict: TGuiGateVerdict;
begin
  LSession := TFakeBrowserSession.Create;
  PinSession(LSession);
  LStrategy := TCDPStrategy.Create(LSession);
  LExecutor := TCdpWebDomExecutor.Create(LStrategy);
  try
    LLocator := TWebDomLocator.Create(LExecutor);
    try
      FillChar(LProfile, SizeOf(LProfile), 0);
      FillChar(LControl, SizeOf(LControl), 0);
      LControl.ControlKey := 'btn1';
      LControl.LocatorKind := glkWebDom;
      LControl.WebSelector := '#submit';
      FillChar(LEnv, SizeOf(LEnv), 0);
      { 正常链：fake session 返回 CDP 形态 -> 桥接解包 -> locator 解析 }
      LSession.Mode := 0;
      LSession.InnerValue := WebFoundJson(30, 20, 70, 28, 1.0, 1);
      LVerdict := LLocator.Locate(LProfile, LControl, LEnv, LPoint, LRect, LMsg);
      Check((LVerdict = gvOk) and (LRect.Left = 30) and (LRect.Top = 20),
        'W07 cdp bridge normal chain (verdict=' + IntToStr(Ord(LVerdict)) +
        ' ' + LMsg + ')');
      Check(LSession.CallCount >= 1, 'W07 session protocol called');
      { 异常断链 -> gvAnchorMismatch }
      LSession.Mode := 1;
      LVerdict := LLocator.Locate(LProfile, LControl, LEnv, LPoint, LRect, LMsg);
      Check(LVerdict = gvAnchorMismatch,
        'W07 broken cdp link -> gvAnchorMismatch (' + LMsg + ')');
      { 非法返回 -> gvAnchorMismatch }
      LSession.Mode := 2;
      LVerdict := LLocator.Locate(LProfile, LControl, LEnv, LPoint, LRect, LMsg);
      Check(LVerdict = gvAnchorMismatch,
        'W07 malformed cdp payload -> gvAnchorMismatch (' + LMsg + ')');
    finally
      LLocator.Free;
    end;
  finally
    LStrategy.Free;
    { LSession 接口引用随 strategy 释放归零自毁 }
  end;
end;

{ ---------------- S01 STA/MTA 并发压力 ---------------- }

type
  TEngineLoopThread = class(TThread)
  public
    Engine: TGuiActionEngine;
    Iterations: Integer;
    Succeeded: Integer;
    ErrorMessage: string;
  protected
    procedure Execute; override;
  end;

procedure TEngineLoopThread.Execute;
var
  I: Integer;
  LResult: TGuiActionResult;
begin
  try
    for I := 1 to Iterations do
    begin
      LResult := Engine.ReadOnlyClick(MakeRequest('s01-act-' + IntToStr(I), 'btn1'));
      if LResult.Verdict = gvOk then
        InterlockedIncrement(Succeeded);
    end;
  except
    on E: Exception do
      ErrorMessage := E.ClassName + ': ' + E.Message;
  end;
end;

procedure TestS01_StaMtaConcurrencyStress;
var
  LStore: TGuiProfileStore;
  LDir: string;
  LDevice: TFakeDevice;
  LEnv: TTestEnv;
  LExecutor: TFakeWebDomExecutor;
  LEngine: TGuiActionEngine;
  LThread: TEngineLoopThread;
  LOcr: TWinRtDesktopOcrProvider;
  I: Integer;
  LBuf: TBytes;
  LOcrOk: Integer;
  LOcrAvail: Boolean;
  LDeadline: UInt64;
begin
  LStore := NewTestStore(LDir);
  LDevice := TFakeDevice.Create;
  PinDevice(LDevice);
  LEnv := TTestEnv.Create;
  LExecutor := TFakeWebDomExecutor.Create;
  PinExecutor(LExecutor);
  LExecutor.ResponseJson := WebFoundJson(10, 10, 50, 20, 1.0, 1);
  LOcr := nil;
  try
    InstallOk(LStore, MakeProfileJson('da003.test', 1,
      ControlsArray([WebControlJson('btn1', 'read', '')])), 1);
    LEngine := NewEngine(LStore, LDevice, LEnv, LExecutor);
    try
      GGuardVerdict := gvOk;
      LThread := TEngineLoopThread.Create(True);
      LThread.Engine := LEngine;
      LThread.Iterations := 200;
      { 主线程 (MTA) 并发跑 STA OCR provider: 常驻单 STA 工作线程内识别 }
      LOcr := TWinRtDesktopOcrProvider.Create;
      LOcrAvail := LOcr.IsAvailable;
      SetLength(LBuf, 4 * 4 * 4);
      FillChar(LBuf[0], Length(LBuf), 0);
      LOcrOk := 0;
      LThread.Start;
      for I := 1 to 60 do
      begin
        LOcr.RecognizeBgra(LBuf, 4, 4);
        Inc(LOcrOk);
      end;
      LDeadline := GetTickCount64 + 60000;
      while not LThread.Finished do
      begin
        if GetTickCount64 > LDeadline then
          raise Exception.Create('S01 engine thread timeout');
        Sleep(10);
      end;
      LThread.WaitFor;
      Check(LThread.ErrorMessage = '',
        'S01 no exception under concurrency (' + LThread.ErrorMessage + ')');
      Check(LThread.Succeeded = 200,
        'S01 200 engine reads ok concurrently (got ' +
        IntToStr(LThread.Succeeded) + ')');
      Check(LOcrOk = 60,
        'S01 60 STA-ocr calls completed without hang (available=' +
        BoolToStr(LOcrAvail) + ')');
      LThread.Free;
    finally
      LEngine.Free;
      if LOcr <> nil then
        LOcr.Free;
    end;
  finally
    LEnv.Free; LStore.Free;
  end;
end;

{ ---------------- S02 长会话: 零期望尺寸 + 切窗拒绝 ---------------- }

function ProfileJsonWithSize(const AControlsJson: string;
  AExpectedW, AExpectedH, ADpiPct: Integer): string;
var
  LObj: TJSONObject;
begin
  LObj := TJSONObject.ParseJSONValue(
    MakeProfileJson('da003.test', 1, AControlsJson)) as TJSONObject;
  try
    LObj.RemovePair('expected_w');
    LObj.AddPair('expected_w', TJSONNumber.Create(AExpectedW));
    LObj.RemovePair('expected_h');
    LObj.AddPair('expected_h', TJSONNumber.Create(AExpectedH));
    LObj.RemovePair('dpi_scale_pct');
    LObj.AddPair('dpi_scale_pct', TJSONNumber.Create(ADpiPct));
    Result := LObj.ToJSON;
  finally
    LObj.Free;
  end;
end;

procedure TestS02_LongSessionScaleAndWindowSwitch;
var
  LStore: TGuiProfileStore;
  LDir: string;
  LDevice: TFakeDevice;
  LEnv: TTestEnv;
  LExecutor: TFakeWebDomExecutor;
  LEngine: TGuiActionEngine;
  LResult: TGuiActionResult;
  LReports: Integer;
  LClicksBefore: Integer;
begin
  LStore := NewTestStore(LDir);
  LDevice := TFakeDevice.Create;
  PinDevice(LDevice);
  LEnv := TTestEnv.Create;
  LExecutor := TFakeWebDomExecutor.Create;
  PinExecutor(LExecutor);
  LExecutor.ResponseJson := WebFoundJson(10, 10, 50, 20, 1.0, 1);
  try
    { expected_w/h=0 => 尺寸不参与判定; dpi=0 同理 }
    InstallOk(LStore, ProfileJsonWithSize(
      ControlsArray([WebControlJson('btn1', 'read', '')]), 0, 0, 0), 1);
    LEngine := NewEngine(LStore, LDevice, LEnv, LExecutor);
    try
      GGuardVerdict := gvOk;
      { 长会话: 窗口变大 + DPI 150 -> 仍放行 (零期望跳过) }
      LEnv.Fingerprint.WindowRect := Rect(0, 0, 1920, 1080);
      LEnv.Fingerprint.DpiScalePct := 150;
      LReports := 0;
      repeat
        LResult := LEngine.ReadOnlyClick(
          MakeRequest('s02-act-' + IntToStr(LReports), 'btn1'));
        if LResult.Verdict = gvOk then
          Inc(LReports);
      until (LReports >= 20) or (LResult.Verdict <> gvOk);
      Check((LResult.Verdict = gvOk) and (LReports >= 20),
        'S02 long session scaled 1920x1080@150 passes with zero expected size');
      { 切窗: 前台窗 != 目标窗 -> gvWindowOccluded, 不新增点击 }
      LClicksBefore := LDevice.ClickCount;
      LEnv.Fingerprint.ForegroundHwnd := NativeUInt(999999);
      LResult := LEngine.ReadOnlyClick(MakeRequest('s02-switch', 'btn1'));
      Check((LResult.Verdict = gvWindowOccluded) and
        (LDevice.ClickCount = LClicksBefore),
        'S02 window switch rejected gvWindowOccluded 0 clicks (verdict=' +
        IntToStr(Ord(LResult.Verdict)) + ' ' + LResult.Message + ')');
    finally
      LEngine.Free;
    end;
  finally
    LEnv.Free; LStore.Free;
  end;
end;

{ ---------------- A1 强制补单 A01-A12 回归（WO-20261216-DA-003-A1） ---------------- }

function CropBufHelper(const ASrc: TPixelBuffer; AX, AY, AW, AH: Integer): TPixelBuffer; forward;

type
  TFakeOcrA = class(TInterfacedObject, IGuiOcrProvider)
  public
    Items: TArray<TGuiOcrItem>;
    function RecognizeItems(const ABuf: TPixelBuffer;
      out AItems: TArray<TGuiOcrItem>): Boolean;
  end;

  TFakeTemplatesA = class(TInterfacedObject, IGuiTemplateProvider)
  public
    TemplateBuf: TPixelBuffer;
    function LoadTemplate(const AName: string;
      out ATemplate: TPixelBuffer): Boolean;
  end;

function TFakeOcrA.RecognizeItems(const ABuf: TPixelBuffer;
  out AItems: TArray<TGuiOcrItem>): Boolean;
begin
  AItems := Items;
  Result := True;
end;

function TFakeTemplatesA.LoadTemplate(const AName: string;
  out ATemplate: TPixelBuffer): Boolean;
begin
  { 每次返回独立副本（所有权转移给调用方，须 Release），供 A11 泄漏探针。 }
  ATemplate := CropBufHelper(TemplateBuf, 0, 0,
    TemplateBuf.Width, TemplateBuf.Height);
  Result := ATemplate.IsValid;
end;

function SqlScalarText(const ADbPath, ASql: string): string;
var
  LConn: TFDConnection;
  LLink: TFDPhysSQLiteDriverLink;
  LQuery: TFDQuery;
begin
  Result := '';
  LLink := TFDPhysSQLiteDriverLink.Create(nil);
  LLink.DriverID := 'SQLite';
  LConn := TFDConnection.Create(nil);
  try
    LConn.DriverName := 'SQLite';
    LConn.Params.Database := ADbPath;
    LConn.Connected := True;
    LQuery := TFDQuery.Create(nil);
    try
      LQuery.Connection := LConn;
      LQuery.SQL.Text := ASql;
      LQuery.Open;
      if not LQuery.Eof then
        Result := LQuery.Fields[0].AsString;
    finally
      LQuery.Free;
    end;
  finally
    LConn.Free;
    LLink.Free;
  end;
end;

function SqlExec(const ADbPath, ASql: string): Boolean;
var
  LConn: TFDConnection;
  LLink: TFDPhysSQLiteDriverLink;
  LQuery: TFDQuery;
begin
  Result := False;
  LLink := TFDPhysSQLiteDriverLink.Create(nil);
  LLink.DriverID := 'SQLite';
  LConn := TFDConnection.Create(nil);
  try
    LConn.DriverName := 'SQLite';
    LConn.Params.Database := ADbPath;
    LConn.Connected := True;
    LQuery := TFDQuery.Create(nil);
    try
      LQuery.Connection := LConn;
      LQuery.SQL.Text := ASql;
      LQuery.ExecSQL;
      Result := True;
    finally
      LQuery.Free;
    end;
  finally
    LConn.Free;
    LLink.Free;
  end;
end;

function MakeGrayBuf(AW, AH, AMode: Integer): TPixelBuffer;
var
  LBmp: TBitmap;
  X, Y, V: Integer;
begin
  LBmp := TBitmap.Create;
  LBmp.PixelFormat := pf32bit;
  LBmp.SetSize(AW, AH);
  for Y := 0 to AH - 1 do
    for X := 0 to AW - 1 do
    begin
      if AMode = 0 then
        V := (X * X * 3 + X * Y * 7 + Y * 29 + X * 11) mod 251
      else if AMode = 1 then
        V := ((X mod 32) * 8 + Y * 3) mod 256
      else
        V := 255 - ((X * 7 + Y * 13) mod 256);
      LBmp.Canvas.Pixels[X, Y] := TColor(V or (V shl 8) or (V shl 16));
    end;
  Result.Bitmap := LBmp;
  Result.OriginX := 0;
  Result.OriginY := 0;
end;

function CropBufHelper(const ASrc: TPixelBuffer; AX, AY, AW, AH: Integer): TPixelBuffer;
var
  LBmp: TBitmap;
  X, Y: Integer;
begin
  LBmp := TBitmap.Create;
  LBmp.PixelFormat := pf32bit;
  LBmp.SetSize(AW, AH);
  for Y := 0 to AH - 1 do
    for X := 0 to AW - 1 do
      LBmp.Canvas.Pixels[X, Y] := ASrc.Bitmap.Canvas.Pixels[AX + X, AY + Y];
  Result.Bitmap := LBmp;
  Result.OriginX := ASrc.OriginX + AX;
  Result.OriginY := ASrc.OriginY + AY;
end;

function CommitBytesOfCurrentProcess: NativeUInt;
var
  LPmc: PROCESS_MEMORY_COUNTERS;
  LOk: BOOL;
begin
  FillChar(LPmc, SizeOf(LPmc), 0);
  LPmc.cb := SizeOf(LPmc);
  LOk := GetProcessMemoryInfo(GetCurrentProcess, @LPmc, SizeOf(LPmc));
  if LOk then
    Result := LPmc.PagefileUsage
  else
    Result := 0;
end;

procedure TestA01_SchemaAligned;
var
  LStore: TGuiProfileStore;
  LDir, LSql, LCnt: string;
  LPack: TBytes;
begin
  LStore := NewTestStore(LDir);
  try
    LStore.EnsureSchemas;
    LSql := LowerCase(SqlScalarText(
      TPath.Combine(LDir, 'shared.db'),
      'SELECT sql FROM sqlite_master WHERE type=''table'' AND name=''gui_profiles_cache'''));
    LCnt := SqlScalarText(TPath.Combine(LDir, 'shared.db'),
      'SELECT CAST(COUNT(*) AS TEXT) FROM pragma_table_info(''gui_profiles_cache'')');
    Check(Pos('manifest_bytes', LSql) > 0,
      'A01 gui_profiles_cache carries manifest_bytes (DB1 alignment)');
    Check(Pos('slot_key', LSql) > 0,
      'A01 gui_profiles_cache carries slot_key (DB1 alignment)');
    Check(StrToIntDef(LCnt, 0) >= 23,
      'A01 gui_profiles_cache column count >= 23 (actual ' + LCnt + ')');
    InstallOk(LStore, MakeProfileJson('da003.test', 7,
      ControlsArray([MakeControlJson('c1', 'read', 'visual_map')]),
      'prod', '', 'cal-1', 'appr-1'), 7);
    Check(SqlScalarText(TPath.Combine(LDir, 'shared.db'),
      'SELECT CAST(COUNT(*) AS TEXT) FROM gui_profiles_cache WHERE profile_key=''da003.test''') = '1',
      'A01 installed row persisted in gui_profiles_cache');
  finally
    LStore.Free;
  end;
end;

procedure TestA02_AuditTimestampUtc;
var
  LStore: TGuiProfileStore;
  LDir: string;
  LEnv: TTestEnv;
  LDev: TFakeDevice;
  LExec: TFakeWebDomExecutor;
  LEngine: TGuiActionEngine;
  LCanon: string;
  LDelta: Integer;
begin
  LStore := NewTestStore(LDir);
  LEnv := TTestEnv.Create;
  LDev := TFakeDevice.Create;
  LExec := TFakeWebDomExecutor.Create;
  try
    LExec.ResponseJson := WebFoundJson(10, 10, 20, 20, 1, 1);
    InstallOk(LStore, MakeProfileJson('da003.test', 7,
      ControlsArray([ControlJsonEx('btn1', 'read', 'web_dom', '',
        '"web_selector":"#submit"')]),
      'prod', '', 'cal-1', 'appr-1'), 7);
    LEngine := NewEngine(LStore, LDev, LEnv, LExec);
    try
      Check(LEngine.ReadOnlyClick(MakeRequest('a02-1', 'btn1')).Verdict = gvOk,
        'A02 readOnly execute ok');
    finally
      LEngine.Free;
    end;
    LDelta := StrToIntDef(SqlScalarText(TPath.Combine(LDir, 'consumer.db'),
      'SELECT CAST(ABS(julianday(created_at_utc)-julianday(''now''))*86400 AS INTEGER) FROM gui_actor_audit_log ORDER BY created_at_utc DESC LIMIT 1'), -999);
    Check((LDelta >= 0) and (LDelta < 10),
      'A02 audit created_at_utc within 10s of UTC now (delta=' +
      IntToStr(LDelta) + 's)');

  finally
  end;
end;

procedure TestA03_SolidTopmostOccludes;
var
  LStore: TGuiProfileStore;
  LDir: string;
  LEnv: TTestEnv;
  LDev: TFakeDevice;
  LExec: TFakeWebDomExecutor;
  LEngine: TGuiActionEngine;
  LCanon: string;
  LRes: TGuiActionResult;
begin

  LStore := NewTestStore(LDir);
  LEnv := TTestEnv.Create;
  LDev := TFakeDevice.Create;
  LExec := TFakeWebDomExecutor.Create;
  try
    LExec.ResponseJson := WebFoundJson(10, 10, 20, 20, 1, 1);
    InstallOk(LStore, MakeProfileJson('da003.test', 7,
      ControlsArray([ControlJsonEx('btn1', 'read', 'web_dom', '',
        '"web_selector":"#submit"')]),
      'prod', '', 'cal-1', 'appr-1'), 7);
    LEngine := NewEngine(LStore, LDev, LEnv, LExec);
    try
      LEngine.SetOcclusionProvider(
        function(const ABundle: TGuiProfileBundle;
          const AEnv: TGuiEnvFingerprint): TArray<TWindowOcclusionInfo>
        var
          LInfo: TWindowOcclusionInfo;
        begin
          LInfo := Default(TWindowOcclusionInfo);
          LInfo.WindowHandle := NativeUInt($9999);
          LInfo.WindowRect := AEnv.WindowRect;
          LInfo.IsAboveTarget := True;
          LInfo.IsCloaked := False;
          LInfo.IsLayered := False;
          LInfo.IsTransparent := False;
          Result := TArray<TWindowOcclusionInfo>.Create(LInfo);
        end);
    LRes := LEngine.ReadOnlyClick(MakeRequest('a03-1', 'btn1'));
      Check(LRes.Verdict = gvWindowOccluded,
        'A03 solid topmost (no layered/transparent flags) occludes: ' +
        GuiGateVerdictToStr(LRes.Verdict));
      Check(LDev.ClickCount = 0, 'A03 no click dispatched');
    finally
      LEngine.Free;
    end;
  finally
  end;
end;

procedure TestA04_AbortProbeUsesProvider;
var
  LStore: TGuiProfileStore;
  LDir: string;
  LEnv: TTestEnv;
  LDev: TFakeDevice;
  LExec: TFakeWebDomExecutor;
  LEngine: TGuiActionEngine;
  LCanon: string;
  LRes: TGuiActionResult;
  LCalls: Integer;
begin
  LStore := NewTestStore(LDir);
  LEnv := TTestEnv.Create;
  LDev := TFakeDevice.Create;
  LDev.HonorAbort := True;
  LExec := TFakeWebDomExecutor.Create;
  LCalls := 0;
  try
    LExec.ResponseJson := WebFoundJson(10, 10, 20, 20, 1, 1);
    InstallOk(LStore, MakeProfileJson('da003.test', 7,
      ControlsArray([ControlJsonEx('btn1', 'read', 'web_dom', '',
        '"web_selector":"#submit"')]),
      'prod', '', 'cal-1', 'appr-1'), 7);
    LEngine := NewEngine(LStore, LDev, LEnv, LExec); { live gate disabled }
    try
      LEngine.SetOcclusionProvider(
        function(const ABundle: TGuiProfileBundle;
          const AEnv: TGuiEnvFingerprint): TArray<TWindowOcclusionInfo>
        var
          LInfo: TWindowOcclusionInfo;
        begin
          Inc(LCalls);
          SetLength(Result, 0);
          if LCalls >= 2 then
          begin
            { 派发前第 1 次调用返回空；中止探测第 2 次起返回遮挡 →
              探针与派发前判定同源（D4）}
            FillChar(LInfo, SizeOf(LInfo), 0);
            LInfo.WindowHandle := NativeUInt($9999);
            LInfo.WindowRect := AEnv.WindowRect;
            LInfo.IsAboveTarget := True;
            SetLength(Result, 1);
            Result[0] := LInfo;
          end;
        end);
      LRes := LEngine.ReadOnlyClick(MakeRequest('a04-1', 'btn1'));
      Check(LRes.Verdict = gvWindowOccluded,
        'A04 abort probe honours provider occlusion: ' +
        GuiGateVerdictToStr(LRes.Verdict));
      Check(LDev.ClickCount = 0, 'A04 click aborted, none dispatched');
      Check(LCalls >= 2, 'A04 provider consulted at abort (calls=' +
        IntToStr(LCalls) + ')');
    finally
      LEngine.Free;
    end;
  finally
    { executor: TInterfacedObject, engine holds iface ref; freed on engine destroy }{ device: TInterfacedObject via engine iface; freed on engine destroy }LEnv.Free; LStore.Free;
  end;
end;

procedure TestA05_EdgeAndOcrTolerance;
var
  LSnap, LTmpl, LInv: TPixelBuffer;
  LRes: TEdgeZnccResult;
  LOkr: Boolean;
begin
  LSnap := MakeGrayBuf(64, 64, 1);
  LTmpl := CropBufHelper(LSnap, 16, 16, 16, 16);
  try
    LOkr := TTemplateMatcher.FindEdgeZncc(LSnap, LTmpl,
      TRect.Create(0, 0, 64, 64), LRes);
    Check(LOkr and (LRes.Outcome = ezAmbiguous),
      'A05a doubled gradient tie -> ezAmbiguous (outcome=' +
      IntToStr(Ord(LRes.Outcome)) + ' x=' + IntToStr(LRes.X) + ')');
  finally
    LSnap.Release; LTmpl.Release;
  end;
  LSnap := MakeGrayBuf(64, 64, 0);
  LTmpl := CropBufHelper(LSnap, 16, 16, 16, 16);
  try
    LOkr := TTemplateMatcher.FindEdgeZncc(LSnap, LTmpl,
      TRect.Create(0, 0, 64, 64), LRes);
    Check(LOkr and (LRes.Outcome = ezOk) and (LRes.X = 16) and
      (LRes.Y = 16), 'A05b unique gradient exact hit at (16,16)');
    LInv := MakeGrayBuf(64, 64, 2);
    try
      TTemplateMatcher.FindEdgeZncc(LInv, LTmpl,
        TRect.Create(0, 0, 64, 64), LRes);
      Check(LRes.Outcome <> ezOk,
        'A05c inverted gradient rejected (outcome=' +
        IntToStr(Ord(LRes.Outcome)) + ')');
    finally
      LInv.Release;
    end;
  finally
    LSnap.Release; LTmpl.Release;
  end;
end;

procedure TestA05b_OcrOriginAndTolerance;
var
  LOcr: TFakeOcrA;
  LTmpls: TFakeTemplatesA;
  LLoc: TVisualMapLocator;
  LBundle: TGuiProfileBundle;
  LControl: TGuiControlSpec;
  LEnv: TGuiEnvFingerprint;
  LSnap: TPixelBuffer;
  LPt: TPoint;
  LRect: TRect;
  LMsg: string;
  LVerdict: TGuiGateVerdict;
begin
  LOcr := TFakeOcrA.Create;
  LTmpls := TFakeTemplatesA.Create;
  SetLength(LOcr.Items, 1);
  LOcr.Items[0].Text := 'Login';
  LOcr.Items[0].Bounds := TRect.Create(16, 6, 36, 26);
  LLoc := TVisualMapLocator.Create(LTmpls, LOcr);
  try
    FillChar(LBundle, SizeOf(LBundle), 0);
    FillChar(LControl, SizeOf(LControl), 0);
    LControl.ControlKey := 'loginBtn';
    LControl.LocatorKind := glkVisualMap;
    LControl.VisualMatch := gvmOcrLabel;
    LControl.ExpectedLabels := TArray<string>.Create('Login');
    LControl.ExpectedRectRel.X := 20;
    LControl.ExpectedRectRel.Y := 10;
    LControl.ExpectedRectRel.W := 40;
    LControl.ExpectedRectRel.H := 20;
    LControl.LayoutTolerancePx := 6;
    FillChar(LEnv, SizeOf(LEnv), 0);
    LEnv.WindowHandle := NativeUInt($1234);
    LEnv.WindowRect := TRect.Create(500, 300, 1500, 900);
    LSnap := MakeGrayBuf(1200, 800, 0);
    LSnap.OriginX := 400;
    LSnap.OriginY := 200;
    LLoc.SetSnapshotProvider(
      function(const AEnv: TGuiEnvFingerprint): TPixelBuffer
      begin
        Result := CropBufHelper(LSnap, 0, 0, LSnap.Width, LSnap.Height);
      end);
    try
      LVerdict := LLoc.Locate(LBundle, LControl, LEnv, LPt, LRect, LMsg);
      Check((LVerdict = gvOk) and (LPt.X = 526) and (LPt.Y = 316),
        'A05d OCR origin-corrected point (526,316) = origin(400,200)+found-center(26,16)+win-offset(100,100): ' +
        GuiGateVerdictToStr(LVerdict) + ' pt=(' + IntToStr(LPt.X) + ',' +
        IntToStr(LPt.Y) + ') ' + LMsg);
    finally
      LSnap.Release;
    end;
  finally
    LLoc.Free; { LOcr/LTmpls: TInterfacedObject, released via locator iface refs }
  end;
end;

procedure TestA06_NoProfileAndApprover;
var
  LStore: TGuiProfileStore;
  LDir: string;
  LPack, LStripped: TBytes;
  LSrcZip, LDstZip: TZipFile;
  LSrcMs, LDstMs: TMemoryStream;
  LEntryMs: TMemoryStream;
  LBytes: TBytes;
  I: Integer;
  LMsg: string;
  LVerdict: TGuiGateVerdict;
begin
  LStore := NewTestStore(LDir);
  try
    { A06a：包内缺 profile.json 条目必须拒绝且不落库（D11a） }
    LPack := BuildPack(MakeProfileJson('da003.test', 7,
      ControlsArray([MakeControlJson('c1', 'read', 'visual_map')]),
      'prod', '', 'cal-1', 'appr-1'), 7);
    LSrcMs := TMemoryStream.Create;
    LSrcMs.WriteBuffer(LPack[0], Length(LPack));
    LSrcMs.Position := 0;
    LDstMs := TMemoryStream.Create;
    LSrcZip := TZipFile.Create;
    LDstZip := TZipFile.Create;
    try
      LSrcZip.Open(LSrcMs, zmRead);
      LDstZip.Open(LDstMs, zmWrite);
      for I := 0 to LSrcZip.FileCount - 1 do
      begin
        if LSrcZip.FileName[I] = 'profile.json' then
          Continue;
        LEntryMs := TMemoryStream.Create;
        try
          LSrcZip.Read(I, LBytes);
          LEntryMs.WriteBuffer(LBytes[0], Length(LBytes));
          LEntryMs.Position := 0;
          LDstZip.Add(LEntryMs, LSrcZip.FileName[I]);
        finally
          LEntryMs.Free;
        end;
      end;
      LDstZip.Close;
      LSrcZip.Close;
      LDstMs.Position := 0;
      SetLength(LStripped, LDstMs.Size);
      LDstMs.ReadBuffer(LStripped[0], LDstMs.Size);
    finally
      LDstZip.Free; LSrcZip.Free;
      LDstMs.Free; LSrcMs.Free;
    end;
    LVerdict := LStore.InstallPack(LStripped, LMsg);
    Check(LVerdict <> gvOk,
      'A06a missing profile.json rejected: ' + GuiGateVerdictToStr(LVerdict));
    Check(SqlScalarText(TPath.Combine(LDir, 'shared.db'),
      'SELECT CAST(COUNT(*) AS TEXT) FROM gui_profiles_cache WHERE profile_key=''da003.test''') = '0',
      'A06a no row persisted');
    { A06b：prod + 空白 approver 拒绝（D11b，Trim 后判空） }
    LVerdict := LStore.InstallPack(BuildPack(MakeProfileJson('da003.test', 8,
      ControlsArray([MakeControlJson('c1', 'read', 'visual_map')]),
      'prod', '', 'cal-1', ' '), 8), LMsg);
    Check(LVerdict = gvTrustTierRejected,
      'A06b prod blank approver rejected: ' + GuiGateVerdictToStr(LVerdict));
    LVerdict := LStore.InstallPack(BuildPack(MakeProfileJson('da003.test', 9,
      ControlsArray([MakeControlJson('c1', 'read', 'visual_map')]),
      'prod', '', ' ', 'appr-1'), 9), LMsg);
    Check(LVerdict = gvTrustTierRejected,
      'A06c prod blank calibrator rejected: ' + GuiGateVerdictToStr(LVerdict));
  finally
    LStore.Free;
  end;
end;

procedure TestA07_UiaZeroHandle;
var
  LLoc: TUIALocator;
  LBundle: TGuiProfileBundle;
  LControl: TGuiControlSpec;
  LEnv: TGuiEnvFingerprint;
  LPt: TPoint;
  LRect: TRect;
  LMsg: string;
  LVerdict: TGuiGateVerdict;
begin
  LLoc := TUIALocator.Create;
  try
    FillChar(LBundle, SizeOf(LBundle), 0);
    FillChar(LControl, SizeOf(LControl), 0);
    LControl.ControlKey := 'u1';
    LControl.LocatorKind := glkUia;
    LControl.UiaAutomationId := 'btnOk';
    FillChar(LEnv, SizeOf(LEnv), 0);
    LEnv.WindowHandle := 0;
    LVerdict := LLoc.Locate(LBundle, LControl, LEnv, LPt, LRect, LMsg);
    Check(LVerdict = gvAnchorMismatch,
      'A07 UIA zero window handle rejected (no crash): ' +
      GuiGateVerdictToStr(LVerdict) + ' ' + LMsg);
  finally
    LLoc.Free;
  end;
end;

procedure TestA08_DefaultEnvCaptureOrigin;
var
  LBundle: TGuiProfileBundle;
  LEnv: TGuiEnvFingerprint;
  LMsg: string;
  LVerdict: TGuiGateVerdict;
  LHwnd: HWND;
  LPt: TPoint;
begin
  FillChar(LBundle, SizeOf(LBundle), 0);
  LBundle.ExpectedW := 800;
  LBundle.ExpectedH := 600;
  LHwnd := GetConsoleWindow;
  if LHwnd = 0 then
  begin
    Check(True, 'A08 skipped (no console window)');
    Exit;
  end;
  LVerdict := TGuiActionEngine.DefaultEnvCapture(LBundle, LEnv, LMsg);
  LPt := Point(0, 0);
  ClientToScreen(LHwnd, LPt);
  Check((LVerdict = gvOk) and (LEnv.ScreenOrigin.X = LPt.X) and
    (LEnv.ScreenOrigin.Y = LPt.Y),
    'A08 DefaultEnvCapture ScreenOrigin == ClientToScreen(0,0) (' +
    IntToStr(LEnv.ScreenOrigin.X) + ',' + IntToStr(LEnv.ScreenOrigin.Y) +
    ' vs ' + IntToStr(LPt.X) + ',' + IntToStr(LPt.Y) + ')');
end;

procedure TestA09_WindowSizeOrDpiMismatch;
var
  LStore: TGuiProfileStore;
  LDir: string;
  LEnv: TTestEnv;
  LDev: TFakeDevice;
  LExec: TFakeWebDomExecutor;
  LEngine: TGuiActionEngine;
  LRes: TGuiActionResult;
begin
  LStore := NewTestStore(LDir);
  LEnv := TTestEnv.Create;
  LDev := TFakeDevice.Create;
  LExec := TFakeWebDomExecutor.Create;
  try
    LExec.ResponseJson := WebFoundJson(10, 10, 20, 20, 1, 1);
    InstallOk(LStore, MakeProfileJson('da003.test', 7,
      ControlsArray([ControlJsonEx('btn1', 'read', 'web_dom', '',
        '"web_selector":"#submit"')]),
      'prod', '', 'cal-1', 'appr-1'), 7);
    LEngine := NewEngine(LStore, LDev, LEnv, LExec);
    try
      LEnv.Fingerprint.WindowRect := TRect.Create(0, 0, 1024, 768);
      LRes := LEngine.ReadOnlyClick(MakeRequest('a09-1', 'btn1'));
      Check(LRes.Verdict = gvWindowSizeOrDpiMismatch,
        'A09a window size mismatch: ' + GuiGateVerdictToStr(LRes.Verdict));
      LEnv.Fingerprint.WindowRect := TRect.Create(0, 0, 800, 600);
      LEnv.Fingerprint.DpiScalePct := 125;
      LRes := LEngine.ReadOnlyClick(MakeRequest('a09-2', 'btn1'));
      Check(LRes.Verdict = gvWindowSizeOrDpiMismatch,
        'A09b dpi mismatch: ' + GuiGateVerdictToStr(LRes.Verdict));
    finally
      LEngine.Free;
    end;
  finally
    { executor: TInterfacedObject, engine holds iface ref; freed on engine destroy }{ device: TInterfacedObject via engine iface; freed on engine destroy }LEnv.Free; LStore.Free;
  end;
end;

procedure TestA10_MixedOkFailNoLeak;
var
  LStore: TGuiProfileStore;
  LDir: string;
  LEnv: TTestEnv;
  LDev: TFakeDevice;
  LExec: TFakeWebDomExecutor;
  LEngine: TGuiActionEngine;
  I: Integer;
  LBefore, LAfter: NativeUInt;
begin
  LStore := NewTestStore(LDir);
  LEnv := TTestEnv.Create;
  LDev := TFakeDevice.Create;
  LExec := TFakeWebDomExecutor.Create;
  try
    LExec.ResponseJson := WebFoundJson(10, 10, 20, 20, 1, 1);
    InstallOk(LStore, MakeProfileJson('da003.test', 7,
      ControlsArray([ControlJsonEx('btn1', 'read', 'web_dom', '',
        '"web_selector":"#submit"')]),
      'prod', '', 'cal-1', 'appr-1'), 7);
    LEngine := NewEngine(LStore, LDev, LEnv, LExec);
    try
      for I := 0 to 19 do
        LEngine.ReadOnlyClick(MakeRequest('a10-w' + IntToStr(I), 'btn1'));
      LBefore := CommitBytesOfCurrentProcess;
      for I := 0 to 299 do
      begin
        LEngine.ReadOnlyClick(MakeRequest('a10-ok' + IntToStr(I), 'btn1'));
        LEngine.ReadOnlyClick(MakeRequest('a10-f' + IntToStr(I), 'nope'));
      end;
      LAfter := CommitBytesOfCurrentProcess;
      Check(LAfter < LBefore + 24 * 1024 * 1024,
        'A10 300 ok + 300 fail memory stable (delta=' +
        IntToStr(Integer(LAfter) - Integer(LBefore)) + ' bytes)');
    finally
      LEngine.Free;
    end;
  finally
    { executor: TInterfacedObject, engine holds iface ref; freed on engine destroy }{ device: TInterfacedObject via engine iface; freed on engine destroy }LEnv.Free; LStore.Free;
  end;
end;

procedure TestA11_LocatorTemplateReleaseOnFail;
var
  LOcr: TFakeOcrA;
  LTmpls: TFakeTemplatesA;
  LLoc: TVisualMapLocator;
  LBundle: TGuiProfileBundle;
  LControl: TGuiControlSpec;
  LEnv: TGuiEnvFingerprint;
  LBase: TPixelBuffer;
  LPt: TPoint;
  LRect: TRect;
  LMsg: string;
  I: Integer;
  LBefore, LAfter: NativeUInt;
begin
  LOcr := TFakeOcrA.Create;
  LTmpls := TFakeTemplatesA.Create;
  LBase := MakeGrayBuf(64, 64, 0);
  LTmpls.TemplateBuf := CropBufHelper(LBase, 0, 0, 64, 64);
  LLoc := TVisualMapLocator.Create(LTmpls, LOcr);
  try
    FillChar(LBundle, SizeOf(LBundle), 0);
    FillChar(LControl, SizeOf(LControl), 0);
    LControl.ControlKey := 'tpl1';
    LControl.LocatorKind := glkVisualMap;
    LControl.VisualMatch := gvmEdgeZncc;
    LControl.TemplateName := 'tpl';
    LControl.ExpectedRectRel.X := 0;
    LControl.ExpectedRectRel.Y := 0;
    LControl.ExpectedRectRel.W := 800;
    LControl.ExpectedRectRel.H := 600;
    FillChar(LEnv, SizeOf(LEnv), 0);
    LEnv.WindowHandle := NativeUInt($1234);
    LEnv.WindowRect := TRect.Create(0, 0, 800, 600);
    LLoc.SetSnapshotProvider(
      function(const AEnv: TGuiEnvFingerprint): TPixelBuffer
      begin
        { 空白快照：模板永不命中，走失败路径（所有权须在失败时释放） }
        Result := MakeGrayBuf(64, 64, 3);
      end);
    for I := 0 to 9 do
      LLoc.Locate(LBundle, LControl, LEnv, LPt, LRect, LMsg);
    LBefore := CommitBytesOfCurrentProcess;
    for I := 0 to 199 do
      LLoc.Locate(LBundle, LControl, LEnv, LPt, LRect, LMsg);
    LAfter := CommitBytesOfCurrentProcess;
    Check(LAfter < LBefore + 16 * 1024 * 1024,
      'A11 template released on every fail path (delta=' +
      IntToStr(Integer(LAfter) - Integer(LBefore)) + ' bytes)');
  finally
    LLoc.Free;
    LTmpls.TemplateBuf.Release;
    LBase.Release; { LOcr/LTmpls: TInterfacedObject released via locator }
  end;
end;

procedure TestA12_CircuitNoAutoReset;
var
  LStore: TGuiProfileStore;
  LDir: string;
  I: Integer;
begin
  LStore := NewTestStore(LDir);
  try
    for I := 1 to 3 do
      LStore.RecordGateFailure('da003.test', 'c1', 7, True, 3, Now);
    Check(LStore.IsCircuitOpen('da003.test', 7, 'c1', Now),
      'A12a circuit opens at threshold');
    SqlExec(TPath.Combine(LDir, 'consumer.db'),
      'UPDATE gui_actor_circuits SET tripped_at_utc=' +
      'strftime(''%Y-%m-%dT%H:%M:%fZ'', ''now'', ''-2 hours'')');
    Check(LStore.IsCircuitOpen('da003.test', 7, 'c1', Now),
      'A12b expired circuit stays open (no silent auto-reset)');
    LStore.ResetCircuit('da003.test', 7, 'c1');
    Check(not LStore.IsCircuitOpen('da003.test', 7, 'c1', Now),
      'A12c manual ResetCircuit closes circuit');
    Check(StrToIntDef(SqlScalarText(TPath.Combine(LDir, 'consumer.db'),
      'SELECT CAST(COUNT(*) AS TEXT) FROM gui_actor_audit_log WHERE verdict=''circuit_reset'''), 0) >= 1,
      'A12d circuit_reset audit row written');
  finally
    LStore.Free;
  end;
end;

begin
  try
    TestW01_DprScrollZoomConversion;
    TestW02_MultiMatchRejected;
    TestW03_FrameShadowPenetration;
    TestW04_UrlMismatchRejected;
    TestW05_RowAmbiguityRejected;
    TestW06_CommitConfirmAndDuplicateLock;
    TestW07_CdpBridgeFakeSession;
    TestS01_StaMtaConcurrencyStress;
    TestS02_LongSessionScaleAndWindowSwitch;
    TestA01_SchemaAligned;
    TestA02_AuditTimestampUtc;
    TestA03_SolidTopmostOccludes;
    TestA04_AbortProbeUsesProvider;
    TestA05_EdgeAndOcrTolerance;
    TestA05b_OcrOriginAndTolerance;
    TestA06_NoProfileAndApprover;
    TestA07_UiaZeroHandle;
    TestA08_DefaultEnvCaptureOrigin;
    TestA09_WindowSizeOrDpiMismatch;
    TestA10_MixedOkFailNoLeak;
    TestA11_LocatorTemplateReleaseOnFail;
    TestA12_CircuitNoAutoReset;
  except
    on E: Exception do
    begin
      Writeln('HARNESS-EXCEPTION: ' + E.ClassName + ': ' + E.Message);
      Inc(GFail);
    end;
  end;
  Writeln('--- Da003 WebDomAndStress: ' + IntToStr(GFail) + ' failed ---');
  Halt(GFail);
end.
