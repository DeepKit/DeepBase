unit DeepBase.Desktop.Actor.Engine;
  { ============================================================================
  DeepBase.Desktop.Actor.Engine - DA M1 执行引擎（规格 §3.2 七步管线）：
  环境捕获 → 图纸装载验签 → 熔断检查 → 窗口/遮挡门禁 → 定位（含布局漂移）→
  守卫 ROI 预验 → 风险分级分流（read 仅定位 / write 派发 / commit 三档：
  human_confirm 回调、scoped_token 授权、dry_run_stop 止步）→ 派发 →
  提交后验（post-verify）→ 审计 + 熔断记账。
  任一步失败返回精确裁决码并在派发前终止，保证 ClickCount = 0。
  输入设备、环境捕获、守卫/后验校验、确认回调全部可注入（测试以假件固化）。
  ============================================================================ }

interface

uses
  System.SysUtils, System.Types, System.Generics.Collections, System.Classes,
  System.Hash, System.Math, System.JSON, System.DateUtils,
  Winapi.Windows, Winapi.PsAPI,
  DeepBase.EHAI.Types, DeepBase.ICS.Contracts,
  DeepBase.Platform.Win32.Focus,
  DeepBase.Desktop.Actor.Types, DeepBase.Desktop.Actor.ProfileStore,
  DeepBase.Desktop.Actor.Locators, DeepBase.Desktop.Actor.Locator.WebDom,
  DeepBase.Desktop.Actor.InputWin32;

type
  { 环境捕获：按已验签图纸采集窗口指纹。 }
  TGuiEnvProvider = reference to function(const ABundle: TGuiProfileBundle;
    out AEnv: TGuiEnvFingerprint; out AMessage: string): TGuiGateVerdict;
  { 人工确认回调：返回 True 才允许派发提交级动作。 }
  TGuiConfirmCallback = reference to function(const ARequest: TGuiActionRequest;
    const APoint: TPoint; const ARect: TRect): Boolean;
  { 守卫 ROI 校验钩子（截图比对由宿主/测试实现）：gvOk 放行。 }
  TGuiGuardVerifyHook = reference to function(const ABundle: TGuiProfileBundle;
    const AControl: TGuiControlSpec; const AEnv: TGuiEnvFingerprint;
    out AMessage: string): TGuiGateVerdict;
  { 提交后验钩子：gvOk 放行，gvPostMismatch 熔断（阈值 1）。 }
  TGuiPostVerifyHook = reference to function(const ABundle: TGuiProfileBundle;
    const AControl: TGuiControlSpec; const AEnv: TGuiEnvFingerprint;
    const APoint: TPoint; out AMessage: string): TGuiGateVerdict;
  TGuiClockFunc = reference to function: TDateTime;

  { 遮挡扫描的窗口快照（纯判定与 WinAPI 采集共用）：IsAboveTarget 表示
    在 Z 序上位于目标窗口之上（先枚举到的在上）。 }
  TWindowOcclusionInfo = record
    WindowHandle: HWND;
    WindowRect: TRect;
    IsAboveTarget: Boolean;
    IsLayered: Boolean;     // WS_EX_LAYERED
    IsTransparent: Boolean; // WS_EX_TRANSPARENT
    IsCloaked: Boolean;     // DWMWA_CLOAKED != 0（被遮挡/他桌面隐藏，不计入遮挡）
  end;

  { 窗口遮挡枚举替身：返回候选浮层信息数组（门禁测试注入；未注入时实时门禁走真实枚举）。
    判定仍由纯函数 OcclusionVerdict 完成，替身只替代 WinAPI 枚举数据源。 }
  TGuiOcclusionProvider = reference to function(
    const ABundle: TGuiProfileBundle;
    const AEnv: TGuiEnvFingerprint): TArray<TWindowOcclusionInfo>;

  { 纯判定：位于目标之上、与目标矩形相交、WS_EX_LAYERED|WS_EX_TRANSPARENT
    且未被 DWM cloaked 的浮层 => gvWindowOccluded；其余 gvOk。
    cloaked 窗口（全屏应用/他桌面）不误报。 }
  { WinAPI 采集：枚举可见顶层窗口，按 Z 序标记相对目标位置与样式，
    供 OcclusionVerdict 判定。采集失败返回空数组（不放行与否由门禁开关决定）。 }

  TEnumWindowsProc = function(Wnd: HWND; LParam: LPARAM): BOOL stdcall;

  { 桌面操作引擎：定位→校验→执行→复核管线。 }
  TGuiActionEngine = class
private
  FStore: TGuiProfileStore;
  FDevice: IDesktopInputDevice;
  FFocusGuard: TWin32FocusGuard;
  FOwnsFocusGuard: Boolean;
  FLocators: TDictionary<TGuiLocatorKind, ILocatorStrategy>;
  FClock: TGuiClockFunc;
  FLiveWindowGate: Boolean;
  FEnvProvider: TGuiEnvProvider;
  FConfirmCallback: TGuiConfirmCallback;
  FDestructiveConfirmCallback: TGuiConfirmCallback;
  FGuardHook: TGuiGuardVerifyHook;
  FWebDomExecutor: IWebDomExecutor;
  FPostHook: TGuiPostVerifyHook;
  FOcclusionProvider: TGuiOcclusionProvider;
  function NowUtc: TDateTime;
  function CircuitThreshold(AVerdict: TGuiGateVerdict): Integer;
  function Fail(const ARequest: TGuiActionRequest;
    const ABundle: PGuiProfileBundle; const AEnvHash: string;
    AVerdict: TGuiGateVerdict; const AMessage: string;
    const APoint: TPoint; const ARect: TRect): TGuiActionResult;
  function Succeed(const ARequest: TGuiActionRequest;
    const ABundle: TGuiProfileBundle; const AEnvHash: string;
    const APoint: TPoint; const ARect: TRect; AClicked: Boolean): TGuiActionResult;
  function VerifyGuards(const ABundle: TGuiProfileBundle;
    const AControl: TGuiControlSpec; const AEnv: TGuiEnvFingerprint;
    out AMessage: string): TGuiGateVerdict;
  function ValidateGrant(const ARequest: TGuiActionRequest;
    const ABundle: TGuiProfileBundle; const AEnvHash: string;
    ANowUtc: TDateTime; out AMessage: string): Boolean;
  function ResolveLocator(const ABundle: TGuiProfileBundle;
    AKind: TGuiLocatorKind): ILocatorStrategy;
  function BuildWebDispatchPayload(const AControl: TGuiControlSpec;
    const APoint: TPoint): string;
  function LocateControl(const ARequest: TGuiActionRequest;
    out ABundle: TGuiProfileBundle; out AControl: TGuiControlSpec;
    out AEnv: TGuiEnvFingerprint): TGuiActionResult;
  function ExecuteInternal(const ARequest: TGuiActionRequest;
    AExpectRisk: TGuiRiskLevel; AActByControl: Boolean): TGuiActionResult;
public
  constructor Create(AStore: TGuiProfileStore;
    const ADevice: IDesktopInputDevice);
  class function CreateWithWin32Platform(
    AStore: TGuiProfileStore): TGuiActionEngine; static;
  destructor Destroy; override;
  procedure RegisterLocator(AKind: TGuiLocatorKind;
    const AStrategy: ILocatorStrategy);
  procedure SetEnvProvider(const AProvider: TGuiEnvProvider);
  procedure SetWebDomExecutor(const AExecutor: IWebDomExecutor);
  procedure SetConfirmCallback(const ACallback: TGuiConfirmCallback);
  procedure SetDestructiveConfirmCallback(const ACallback: TGuiConfirmCallback);
  procedure SetFocusGuard(AFocusGuard: TWin32FocusGuard;
    AOwnsGuard: Boolean = False);
  procedure SetGuardVerifyHook(const AHook: TGuiGuardVerifyHook);
  procedure SetPostVerifyHook(const AHook: TGuiPostVerifyHook);
  procedure SetOcclusionProvider(const AProvider: TGuiOcclusionProvider);
  procedure SetClock(const AClock: TGuiClockFunc);
  procedure SetLiveWindowGateEnabled(AEnabled: Boolean);
  class function ComputeScopeHash(const AProfileKey, AControlKey: string;
    AGeneration: Int64; const AEnvHash: string): string;
  { 公开供门禁测试直测真实环境捕获（D7/A08）；生产路径内部同源调用。 }
  class function DefaultEnvCapture(const ABundle: TGuiProfileBundle;
    out AEnv: TGuiEnvFingerprint; out AMessage: string): TGuiGateVerdict;
  function BuildPreviewFrame(const ARequest: TGuiActionRequest;
    out AFrame: TIcsPreviewEnvFrame; out AResult: TGuiActionResult): Boolean;
  function ExecuteAction(const ARequest: TGuiActionRequest):
    TGuiActionResult;
  function ReadOnlyClick(const ARequest: TGuiActionRequest):
    TGuiActionResult;
  function WriteText(const ARequest: TGuiActionRequest): TGuiActionResult;
  function CommitClick(const ARequest: TGuiActionRequest):
    TGuiActionResult;
  function ExecuteDestructive(const ARequest: TGuiActionRequest;
    const AHumanAction: TEhaiInteractionAction): TGuiActionResult;
  function ReconcileUncertainCommit(const AActionId: string;
    const AHumanAction: TEhaiInteractionAction; AAborted: Boolean;
    const ANote: string; out AError: string): Boolean;
end;

function OcclusionVerdict(const AInfos: TArray<TWindowOcclusionInfo>;
  const ATargetRect: TRect): TGuiGateVerdict;

{ WinAPI 枚举采集（导出供 H03 真窗对照测试直接核对枚举+纯判定）。
  采集失败返回空数组。 }
function GatherWindowOcclusion(AHandle: HWND;
  const ATargetRect: TRect): TArray<TWindowOcclusionInfo>;

implementation

uses
  DeepBase.Platform.Win32.Ime,
  DeepBase.Platform.Win32.Input;

function QueryFullProcessImageNameW(hProcess: THandle; dwFlags: DWORD;
  lpExeName: PWideChar; var lpdwSize: DWORD): BOOL; stdcall;
  external kernel32 name 'QueryFullProcessImageNameW';

function OcclusionVerdict(const AInfos: TArray<TWindowOcclusionInfo>;
  const ATargetRect: TRect): TGuiGateVerdict;
var
  LInfo: TWindowOcclusionInfo;
begin
  Result := gvOk;
  for LInfo in AInfos do
  begin
    if not LInfo.IsAboveTarget then Continue;
    if LInfo.IsCloaked then Continue;
    { D3（WO-20261216-DA-003-A1 §D3 + 设计 §3 双层防遮挡）：凡上层、非
      cloaked、与目标相交的顶层窗一律遮挡——实心不透明窗（TOPMOST/
      NOACTIVATE）与 WS_EX_LAYERED|WS_EX_TRANSPARENT 透明穿透浮层均含之
      （透明浮层视觉上盖住目标，点击穿透不改变截图/锚点不可见事实）。
      可见性已在枚举回调 IsWindowVisible 过滤，cloaked 在此跳过。 }
    if (LInfo.WindowRect.Right <= ATargetRect.Left) or
       (LInfo.WindowRect.Left >= ATargetRect.Right) or
       (LInfo.WindowRect.Bottom <= ATargetRect.Top) or
       (LInfo.WindowRect.Top >= ATargetRect.Bottom) then
      Continue;
    Exit(gvWindowOccluded);
  end;
end;

type
  TOcclusionEnumState = record
    TargetHandle: HWND;
    SeenTarget: Boolean;
    DwmGet: function(H: HWND; Attr: DWORD; Pv: Pointer; Sz: DWORD): HRESULT
      stdcall;
    List: TList<TWindowOcclusionInfo>;
  end;

  PTOcclusionEnumState = ^TOcclusionEnumState;

function OcclusionEnumCallback(Wnd: HWND; LParam: LPARAM): BOOL; stdcall;
var
  LState: PTOcclusionEnumState;
  LInfo: TWindowOcclusionInfo;
  LExStyle: DWORD;
  LCloak: Integer;
begin
  LState := PTOcclusionEnumState(LParam);
  if not IsWindowVisible(Wnd) then Exit(True);
  if Wnd = LState.TargetHandle then
  begin
    LState.SeenTarget := True;
    Exit(True);
  end;
  FillChar(LInfo, SizeOf(LInfo), 0);
  LInfo.WindowHandle := Wnd;
  GetWindowRect(Wnd, LInfo.WindowRect);
  LInfo.IsAboveTarget := not LState.SeenTarget;
  LExStyle := GetWindowLong(Wnd, GWL_EXSTYLE);
  LInfo.IsLayered := (LExStyle and WS_EX_LAYERED) <> 0;
  LInfo.IsTransparent := (LExStyle and WS_EX_TRANSPARENT) <> 0;
  if Assigned(LState.DwmGet) then
  begin
    LCloak := 0;
    { DWMWA_CLOAKED = 14 }
    if LState.DwmGet(Wnd, 14, @LCloak, SizeOf(LCloak)) = S_OK then
      LInfo.IsCloaked := LCloak <> 0;
  end;
  LState.List.Add(LInfo);
  Result := True;
end;

function GatherWindowOcclusion(AHandle: HWND;
  const ATargetRect: TRect): TArray<TWindowOcclusionInfo>;
var
  LDwm: HMODULE;
  LState: TOcclusionEnumState;
  LList: TList<TWindowOcclusionInfo>;
begin
  Result := nil;
  if AHandle = 0 then Exit;
  LDwm := LoadLibrary('dwmapi.dll');
  try
    FillChar(LState, SizeOf(LState), 0);
    LState.TargetHandle := AHandle;
    if LDwm <> 0 then
      @LState.DwmGet := GetProcAddress(LDwm, 'DwmGetWindowAttribute')
    else
      @LState.DwmGet := nil;
    LList := TList<TWindowOcclusionInfo>.Create;
    try
      LState.List := LList;
      EnumWindows(@OcclusionEnumCallback, LPARAM(@LState));
      Result := LList.ToArray;
    finally
      LList.Free;
    end;
  finally
    if LDwm <> 0 then FreeLibrary(LDwm);
  end;
end;

function TGuiActionEngine.NowUtc: TDateTime;
begin
  if Assigned(FClock) then
    Result := FClock()
  else
    Result := TTimeZone.Local.ToUniversalTime(Now);
end;

constructor TGuiActionEngine.Create(AStore: TGuiProfileStore;
  const ADevice: IDesktopInputDevice);
begin
  inherited Create;
  FStore := AStore;
  FDevice := ADevice;
  FFocusGuard := nil;
  FOwnsFocusGuard := False;
  FLocators := TDictionary<TGuiLocatorKind, ILocatorStrategy>.Create;
  FClock := nil;
  FLiveWindowGate := True;
end;

class function TGuiActionEngine.CreateWithWin32Platform(
  AStore: TGuiProfileStore): TGuiActionEngine;
var
  LFocus: TWin32FocusGuard;
  LDriver: TWin32InputDriver;
  LDevice: IDesktopInputDevice;
begin
  LFocus := TWin32FocusGuard.Create;
  LDriver := TWin32InputDriver.Create(nil, LFocus, TWin32ImeGuard.Create, nil);
  LDevice := TWin32DesktopInputDevice.Create(LDriver, True);
  Result := TGuiActionEngine.Create(AStore, LDevice);
  Result.SetFocusGuard(LFocus, True);
end;

destructor TGuiActionEngine.Destroy;
begin
  { D6：显式释放所持接口/回调引用（文档化所有权边界：Store 为借用不释放，
    Device/Locators/Executor 为引擎持有引用，析构时断开）。
    Release FDevice BEFORE freeing FFocusGuard so TWin32InputDriver never
    holds a dangling borrowed focus guard during destruction. }
  FDevice := nil;
  if FOwnsFocusGuard then
    FreeAndNil(FFocusGuard)
  else
    FFocusGuard := nil;
  FWebDomExecutor := nil;
  FEnvProvider := nil;
  FConfirmCallback := nil;
  FDestructiveConfirmCallback := nil;
  FGuardHook := nil;
  FPostHook := nil;
  FOcclusionProvider := nil;
  FClock := nil;
  if FLocators <> nil then
  begin
    FLocators.Clear;
    FLocators.Free;
    FLocators := nil;
  end;
  inherited Destroy;
end;

procedure TGuiActionEngine.RegisterLocator(AKind: TGuiLocatorKind;
  const AStrategy: ILocatorStrategy);
begin
  FLocators.AddOrSetValue(AKind, AStrategy);
end;

procedure TGuiActionEngine.SetEnvProvider(const AProvider: TGuiEnvProvider);
begin
  FEnvProvider := AProvider;
end;

procedure TGuiActionEngine.SetConfirmCallback(const ACallback: TGuiConfirmCallback);
begin
  FConfirmCallback := ACallback;
end;

procedure TGuiActionEngine.SetDestructiveConfirmCallback(
  const ACallback: TGuiConfirmCallback);
begin
  FDestructiveConfirmCallback := ACallback;
end;

procedure TGuiActionEngine.SetFocusGuard(AFocusGuard: TWin32FocusGuard;
  AOwnsGuard: Boolean);
begin
  if FOwnsFocusGuard and (FFocusGuard <> AFocusGuard) then
    FreeAndNil(FFocusGuard);
  FFocusGuard := AFocusGuard;
  FOwnsFocusGuard := AOwnsGuard;
end;

procedure TGuiActionEngine.SetGuardVerifyHook(const AHook: TGuiGuardVerifyHook);
begin
  FGuardHook := AHook;
end;

procedure TGuiActionEngine.SetPostVerifyHook(const AHook: TGuiPostVerifyHook);
begin
  FPostHook := AHook;
end;

procedure TGuiActionEngine.SetOcclusionProvider(
  const AProvider: TGuiOcclusionProvider);
begin
  FOcclusionProvider := AProvider;
end;

procedure TGuiActionEngine.SetClock(const AClock: TGuiClockFunc);
begin
  FClock := AClock;
end;

procedure TGuiActionEngine.SetLiveWindowGateEnabled(AEnabled: Boolean);
begin
  FLiveWindowGate := AEnabled;
end;

procedure TGuiActionEngine.SetWebDomExecutor(const AExecutor: IWebDomExecutor);
begin
  FWebDomExecutor := AExecutor;
end;

class function TGuiActionEngine.ComputeScopeHash(const AProfileKey,
  AControlKey: string; AGeneration: Int64; const AEnvHash: string): string;
begin
  Result := THashSHA2.GetHashString(
    AProfileKey + '|' + AControlKey + '|' + IntToStr(AGeneration) + '|' + AEnvHash);
end;

function TGuiActionEngine.CircuitThreshold(AVerdict: TGuiGateVerdict): Integer;
begin
  { 设计 §2 电路矩阵：单次熔断 / 连续两次熔断 / 不熔断三档。 }
  case AVerdict of
    gvPostMismatch, gvGuardRoiCorrupted: Result := 1;
    gvAnchorMismatch, gvAnchorAmbiguous, gvLayoutDrifted: Result := 2;
  else
    Result := 0;
  end;
end;

function TGuiActionEngine.Fail(const ARequest: TGuiActionRequest;
  const ABundle: PGuiProfileBundle; const AEnvHash: string;
  AVerdict: TGuiGateVerdict; const AMessage: string;
  const APoint: TPoint; const ARect: TRect): TGuiActionResult;
var
  LThreshold: Integer;
begin
  Result.Verdict := AVerdict;
  Result.Message := AMessage;
  Result.ClickDispatched := False;
  Result.LocatedPoint := APoint;
  Result.LocatedRect := ARect;
  Result.EnvHash := AEnvHash;
  if (ABundle <> nil) and (FStore <> nil) then
  begin
    LThreshold := CircuitThreshold(AVerdict);
    FStore.RecordGateFailure(ABundle.ProfileKey, ARequest.ControlKey,
      ABundle.Generation, LThreshold > 0, LThreshold, NowUtc);
    FStore.RecordAudit(ARequest.ActionId, ABundle.ProfileKey,
      ARequest.ControlKey, GuiGateVerdictToStr(AVerdict), AEnvHash, NowUtc);
  end;
end;

function TGuiActionEngine.Succeed(const ARequest: TGuiActionRequest;
  const ABundle: TGuiProfileBundle; const AEnvHash: string;
  const APoint: TPoint; const ARect: TRect; AClicked: Boolean): TGuiActionResult;
begin
  Result.Verdict := gvOk;
  Result.Message := '';
  Result.ClickDispatched := AClicked;
  Result.LocatedPoint := APoint;
  Result.LocatedRect := ARect;
  Result.EnvHash := AEnvHash;
  if FStore <> nil then
  begin
    FStore.ClearConsecutiveFailures(ABundle.ProfileKey, ARequest.ControlKey,
      ABundle.Generation);
    FStore.RecordAudit(ARequest.ActionId, ABundle.ProfileKey,
      ARequest.ControlKey, GuiGateVerdictToStr(gvOk), AEnvHash, NowUtc);
  end;
end;

function TGuiActionEngine.VerifyGuards(const ABundle: TGuiProfileBundle;
  const AControl: TGuiControlSpec; const AEnv: TGuiEnvFingerprint;
  out AMessage: string): TGuiGateVerdict;
begin
  AMessage := '';
  if Length(AControl.GuardRois) = 0 then
    Exit(gvOk);
  if not Assigned(FGuardHook) then
  begin
    AMessage := 'guard rois present but no guard verifier bound';
    Exit(gvGuardRoiCorrupted);
  end;
  Result := FGuardHook(ABundle, AControl, AEnv, AMessage);
end;

function TGuiActionEngine.ValidateGrant(const ARequest: TGuiActionRequest;
  const ABundle: TGuiProfileBundle; const AEnvHash: string;
  ANowUtc: TDateTime; out AMessage: string): Boolean;
var
  LG: TCommitGrant;
begin
  Result := False;
  if not ARequest.HasGrant then
  begin
    AMessage := 'scoped token required but grant missing';
    Exit;
  end;
  LG := ARequest.Grant;
  if (LG.ActionId <> ARequest.ActionId) or
     (LG.ProfileKey <> ABundle.ProfileKey) or (LG.Generation <> ABundle.Generation) or
     (LG.ControlKey <> ARequest.ControlKey) or (LG.Nonce = '') then
  begin
    AMessage := 'grant identity mismatch';
    Exit;
  end;
  if LG.ExpiresAtUtc <= ANowUtc then
  begin
    AMessage := 'grant expired';
    Exit;
  end;
  if LG.ScopeHash <> ComputeScopeHash(ABundle.ProfileKey, ARequest.ControlKey,
      ABundle.Generation, AEnvHash) then
  begin
    AMessage := 'grant scope hash mismatch';
    Exit;
  end;
  Result := True;
end;

function WebStrArrayJson(AValues: TArray<string>): TJSONArray;
var
  LItem: string;
begin
  Result := TJSONArray.Create;
  for LItem in AValues do
    Result.AddElement(TJSONString.Create(LItem));
end;

function TGuiActionEngine.BuildWebDispatchPayload(
  const AControl: TGuiControlSpec; const APoint: TPoint): string;
var
  LObj: TJSONObject;
begin
  LObj := TJSONObject.Create;
  try
    LObj.AddPair('selector', AControl.WebSelector);
    LObj.AddPair('rowSelector', AControl.WebRowSelector);
    LObj.AddPair('targetMatch', GuiWebTargetMatchToStr(AControl.WebTargetMatch));
    LObj.AddPair('framePath', WebStrArrayJson(AControl.WebFramePath));
    LObj.AddPair('shadowHosts', WebStrArrayJson(AControl.WebShadowHosts));
    LObj.AddPair('urlRegex', AControl.WebUrlRegex);
    LObj.AddPair('actionMode', GuiActionModeToStr(AControl.WebActionMode));
    LObj.AddPair('x', TJSONNumber.Create(APoint.X));
    LObj.AddPair('y', TJSONNumber.Create(APoint.Y));
    Result := LObj.ToJSON;
  finally
    LObj.Free;
  end;
end;

function TGuiActionEngine.ResolveLocator(const ABundle: TGuiProfileBundle;
  AKind: TGuiLocatorKind): ILocatorStrategy;
begin
  if FLocators.TryGetValue(AKind, Result) then
    Exit;
  case AKind of
    glkVisualMap:
      Result := TVisualMapLocator.Create(TBundleTemplateProvider.Create(
        @ABundle), nil);
    glkUia:
      Result := TUIALocator.Create;
    glkWebDom:
      Result := TWebDomLocator.Create(FWebDomExecutor);
  else
    Result := nil;
  end;
end;

function TGuiActionEngine.LocateControl(const ARequest: TGuiActionRequest;
  out ABundle: TGuiProfileBundle; out AControl: TGuiControlSpec;
  out AEnv: TGuiEnvFingerprint): TGuiActionResult;
var
  LMsg: string;
  LVerdict: TGuiGateVerdict;
  LEnvVerdict: TGuiGateVerdict;
  LPoint: TPoint;
  LRect: TRect;
  LLocator: ILocatorStrategy;
  LEnvHash: string;
  LExpected: TRect;
  LDx, LDy: Integer;
  LFound: Boolean;
  LLabel: string;
  LOccluded: TGuiGateVerdict;
begin
  ABundle := Default(TGuiProfileBundle);
  AControl := Default(TGuiControlSpec);
  AEnv := Default(TGuiEnvFingerprint);
  LPoint := Point(0, 0);
  LRect := Rect(0, 0, 0, 0);
  if (ARequest.ActionId = '') or (ARequest.ProfileKey = '') or
     (ARequest.ControlKey = '') or (FStore = nil) then
    Exit(Fail(ARequest, nil, '', gvAnchorMismatch,
      'invalid action request', LPoint, LRect));
  LVerdict := FStore.LoadVerifiedProfile(ARequest.ProfileKey, NowUtc,
    ABundle, LVerdict, LMsg);
  if LVerdict <> gvOk then
    Exit(Fail(ARequest, nil, '', LVerdict, LMsg, LPoint, LRect));
  if FStore.IsCircuitOpen(ABundle.ProfileKey, ABundle.Generation,
      ARequest.ControlKey, NowUtc) then
    Exit(Fail(ARequest, @ABundle, '', gvCircuitOpen,
      'circuit open for control: ' + ARequest.ControlKey, LPoint, LRect));
  if not ABundle.FindControl(ARequest.ControlKey, AControl) then
    Exit(Fail(ARequest, @ABundle, '', gvAnchorMismatch,
      'control not in profile: ' + ARequest.ControlKey, LPoint, LRect));
  if Assigned(FEnvProvider) then
    LEnvVerdict := FEnvProvider(ABundle, AEnv, LMsg)
  else
    LEnvVerdict := DefaultEnvCapture(ABundle, AEnv, LMsg);
  if LEnvVerdict <> gvOk then
    Exit(Fail(ARequest, @ABundle, '', LEnvVerdict, LMsg, LPoint, LRect));
  LEnvHash := AEnv.ComputeHash;
  if (AEnv.ProcessExeName <> '') and (ABundle.ProcessExeName <> '') and
     not SameText(AEnv.ProcessExeName, ABundle.ProcessExeName) then
    Exit(Fail(ARequest, @ABundle, LEnvHash, gvWindowSizeOrDpiMismatch,
      'process mismatch: ' + AEnv.ProcessExeName, LPoint, LRect));
  { WO-20261216-DA-003 S02：ExpectedW/H <= 0 表示任意尺寸放行（缩放回归）。 }
  if (((ABundle.ExpectedW > 0) and
       ((AEnv.WindowRect.Right - AEnv.WindowRect.Left) <> ABundle.ExpectedW)) or
      ((ABundle.ExpectedH > 0) and
       ((AEnv.WindowRect.Bottom - AEnv.WindowRect.Top) <> ABundle.ExpectedH))) or
     ((ABundle.DpiScalePct > 0) and (AEnv.DpiScalePct > 0) and
      (AEnv.DpiScalePct <> ABundle.DpiScalePct)) then
    Exit(Fail(ARequest, @ABundle, LEnvHash, gvWindowSizeOrDpiMismatch,
      'window size or dpi mismatch', LPoint, LRect));
  { 环境快照前台字段：前台不是目标窗口 => 已被切窗/遮挡（S02）。 }
  if (AEnv.WindowHandle <> 0) and (AEnv.ForegroundHwnd <> 0) and
     (AEnv.ForegroundHwnd <> AEnv.WindowHandle) then
    Exit(Fail(ARequest, @ABundle, LEnvHash, gvWindowOccluded,
      'window not foreground (env snapshot)', LPoint, LRect));
  if (FFocusGuard <> nil) and (AEnv.WindowHandle <> 0) then
  begin
    var LFocusState: TWin32FocusState := FFocusGuard.ProbeWindow(AEnv.WindowHandle);
    if LFocusState.UipiBlocked then
      Exit(Fail(ARequest, @ABundle, LEnvHash, gvUipiBlocked,
        'uipi blocked by higher-integrity target window', LPoint, LRect));
    if LFocusState.IsHung then
      Exit(Fail(ARequest, @ABundle, LEnvHash, gvWindowOccluded,
        'target window is hung', LPoint, LRect));
  end;
  if FLiveWindowGate then
  begin
    if (AEnv.WindowHandle = 0) or not IsWindowVisible(AEnv.WindowHandle) or
       IsIconic(AEnv.WindowHandle) or
       (GetForegroundWindow <> AEnv.WindowHandle) then
      Exit(Fail(ARequest, @ABundle, LEnvHash, gvWindowOccluded,
        'window occluded or not foreground', LPoint, LRect));
  end;
  { 透明穿透浮层扫描：Z 序在目标之上且 layered|transparent 未 cloaked。
    注入遮挡替身（枚举替身）时以替身数据判定；否则实时门禁开启时走真实枚举。 }
  LOccluded := gvOk;
  if Assigned(FOcclusionProvider) then
    LOccluded := OcclusionVerdict(
      FOcclusionProvider(ABundle, AEnv), AEnv.WindowRect)
  else if FLiveWindowGate then
    LOccluded := OcclusionVerdict(GatherWindowOcclusion(AEnv.WindowHandle,
      AEnv.WindowRect), AEnv.WindowRect);
  if LOccluded = gvWindowOccluded then
    Exit(Fail(ARequest, @ABundle, LEnvHash, gvWindowOccluded,
      'transparent layered overlay above target window', LPoint, LRect));
  LLocator := ResolveLocator(ABundle, AControl.LocatorKind);
  if LLocator = nil then
    Exit(Fail(ARequest, @ABundle, LEnvHash, gvAnchorMismatch,
      'no locator strategy for kind', LPoint, LRect));
  LVerdict := LLocator.Locate(ABundle, AControl, AEnv, LPoint, LRect, LMsg);
  if LVerdict <> gvOk then
    Exit(Fail(ARequest, @ABundle, LEnvHash, LVerdict, LMsg, LPoint, LRect));
  if AControl.ExpectedRectRel.IsSet then
  begin
    LExpected := AControl.ExpectedRectRel.ToRect;
    LDx := (LRect.Left + LRect.Right) div 2 -
      (AEnv.WindowRect.Left + (LExpected.Left + LExpected.Right) div 2);
    LDy := (LRect.Top + LRect.Bottom) div 2 -
      (AEnv.WindowRect.Top + (LExpected.Top + LExpected.Bottom) div 2);
    if (Abs(LDx) > AControl.LayoutTolerancePx) or
       (Abs(LDy) > AControl.LayoutTolerancePx) then
      Exit(Fail(ARequest, @ABundle, LEnvHash, gvLayoutDrifted,
        Format('layout drift dx=%d dy=%d tol=%d', [LDx, LDy,
          AControl.LayoutTolerancePx]), LPoint, LRect));
  end;
  LVerdict := VerifyGuards(ABundle, AControl, AEnv, LMsg);
  if LVerdict <> gvOk then
    Exit(Fail(ARequest, @ABundle, LEnvHash, LVerdict, LMsg, LPoint, LRect));
  if ARequest.OcrExpectedText <> '' then
  begin
    LFound := False;
    for LLabel in AControl.ExpectedLabels do
      if NormalizeOcrText(LLabel) =
          NormalizeOcrText(ARequest.OcrExpectedText) then
      begin
        LFound := True;
        Break;
      end;
    if not LFound then
      Exit(Fail(ARequest, @ABundle, LEnvHash, gvAnchorMismatch,
        'ocr expected text not among expected labels: ' +
        ARequest.OcrExpectedText, LPoint, LRect));
  end;
  Result := Succeed(ARequest, ABundle, LEnvHash, LPoint, LRect, False);
end;

function TGuiActionEngine.ExecuteInternal(const ARequest: TGuiActionRequest;
  AExpectRisk: TGuiRiskLevel; AActByControl: Boolean): TGuiActionResult;
var
  LBundle: TGuiProfileBundle;
  LControl: TGuiControlSpec;
  LEnv: TGuiEnvFingerprint;
  Llocated: TGuiActionResult;
  LMsg: string;
  LVerdict: TGuiGateVerdict;
  LEnvHash: string;
  LEnv2: TGuiEnvFingerprint;
  LHoverMs: Cardinal;
begin
  { D10：模板字典所有权——LocateControl 装载的 LBundle.Templates 由本层
    在所有出口（含早退 Fail）统一释放，禁止逐出口手动释放漏路径。 }
  LBundle.Templates := nil;
  try
  Llocated := LocateControl(ARequest, LBundle, LControl, LEnv);
  Result := Llocated;
  if Llocated.Verdict <> gvOk then
    Exit;
  LEnvHash := Llocated.EnvHash;
  { D4: risk 单源于 control spec，调用方不传风险等级。typed 入口须与控制面一致；
    通用入口按控制面风险行事，但 destructive 永不经通用入口执行。 }
  if (not AActByControl) and (LControl.RiskLevel <> AExpectRisk) then
    Exit(Fail(ARequest, @LBundle, LEnvHash, gvAnchorMismatch,
      'risk level mismatch: control is ' + GuiRiskLevelToStr(LControl.RiskLevel),
      Llocated.LocatedPoint, Llocated.LocatedRect));
  if LControl.RiskLevel = grlDestructive then
    Exit(Fail(ARequest, @LBundle, LEnvHash, gvHumanConfirmRequired,
      'destructive control requires explicit destructive-action API (none bound)',
      Llocated.LocatedPoint, Llocated.LocatedRect));
  if (FDevice = nil) and not ((LControl.LocatorKind = glkWebDom) and
     (LControl.WebActionMode = gamCdpDomDispatch) and
     (FWebDomExecutor <> nil)) then
    Exit(Fail(ARequest, @LBundle, LEnvHash, gvInputDispatchFailed,
      'no input device bound', Llocated.LocatedPoint, Llocated.LocatedRect));
  LHoverMs := LControl.HoverSettleMs;
  var LBindable: IDesktopInputTargetBindable;
  if (FDevice <> nil) and Supports(FDevice, IDesktopInputTargetBindable, LBindable) then
    LBindable.BindTargetWindow(LEnv.WindowHandle);
  if LControl.RiskLevel = grlCommit then
  begin
    case LControl.CommitGuardMode of
      cgmDryRunStop:
        Exit(Fail(ARequest, @LBundle, LEnvHash, gvHumanConfirmRequired,
          'dry run stop: dispatch suppressed', Llocated.LocatedPoint,
          Llocated.LocatedRect));
      cgmScopedToken:
        if not ValidateGrant(ARequest, LBundle, LEnvHash, NowUtc, LMsg) then
          Exit(Fail(ARequest, @LBundle, LEnvHash, gvCommitGrantInvalid, LMsg,
            Llocated.LocatedPoint, Llocated.LocatedRect));
      cgmHumanConfirm:
      begin
        if not Assigned(FConfirmCallback) or
           not FConfirmCallback(ARequest, Llocated.LocatedPoint,
             Llocated.LocatedRect) then
          Exit(Fail(ARequest, @LBundle, LEnvHash, gvHumanConfirmRequired,
            'human confirm denied or callback missing',
            Llocated.LocatedPoint, Llocated.LocatedRect));
        if Assigned(FEnvProvider) then
          LVerdict := FEnvProvider(LBundle, LEnv2, LMsg)
        else
          LVerdict := DefaultEnvCapture(LBundle, LEnv2, LMsg);
        if LVerdict <> gvOk then
          Exit(Fail(ARequest, @LBundle, LEnvHash, LVerdict, LMsg,
            Llocated.LocatedPoint, Llocated.LocatedRect));
        if LEnv2.ComputeHash <> LEnvHash then
          Exit(Fail(ARequest, @LBundle, LEnvHash, gvContextChangedAfterConfirm,
            'context changed after confirm', Llocated.LocatedPoint,
            Llocated.LocatedRect));
        LVerdict := VerifyGuards(LBundle, LControl, LEnv2, LMsg);
        if LVerdict <> gvOk then
          Exit(Fail(ARequest, @LBundle, LEnvHash, LVerdict, LMsg,
            Llocated.LocatedPoint, Llocated.LocatedRect));
      end;
    end;
    if not FStore.TryBeginCommit(ARequest.ActionId, LBundle.ProfileKey,
        ARequest.ControlKey, LBundle.Generation, LEnvHash, NowUtc) then
      Exit(Fail(ARequest, @LBundle, LEnvHash, gvCommitDuplicateBlocked,
        'duplicate or locked commit', Llocated.LocatedPoint,
        Llocated.LocatedRect));
  end;
  { cdp_dom_dispatch：DOM 派发替代物理点击，但仍受上游全部确认/幂等锁约束
    （本调用点已在 TryBeginCommit 之后，重复/未授权在此之前已被拦截）。 }
  if (LControl.LocatorKind = glkWebDom) and
     (LControl.WebActionMode = gamCdpDomDispatch) then
  begin
    if (FWebDomExecutor = nil) or
       not FWebDomExecutor.ExecuteDispatch(
         BuildWebDispatchPayload(LControl, Llocated.LocatedPoint)) then
      LVerdict := gvInputDispatchFailed
    else
      LVerdict := gvOk;
  end
  else
    { D4：Hover 期间中止检查——活窗门禁开启时复查前台窗与遮挡，任一变化即中止（0 点击由设备层保证：MoveAndLeftClick 在回调 True 时不落点击）。 }
    LVerdict := FDevice.MoveAndLeftClick(Llocated.LocatedPoint, LHoverMs,
      function: Boolean
      begin
        Result := False;
        { D4：注入 FOcclusionProvider 时中止探测与派发前遮挡判定同源，禁止 FLiveWindowGate 关闭时旁路 provider 遮挡面（A1 §1 D4）。 }
        if Assigned(FOcclusionProvider) then
          Result := OcclusionVerdict(FOcclusionProvider(LBundle, LEnv),
            Llocated.LocatedRect) <> gvOk
        else if FLiveWindowGate then
          Result := (GetForegroundWindow <> LEnv.WindowHandle) or
            (OcclusionVerdict(GatherWindowOcclusion(LEnv.WindowHandle,
             Llocated.LocatedRect), Llocated.LocatedRect) <> gvOk);
      end);
  if LVerdict <> gvOk then
  begin
    if LControl.RiskLevel = grlCommit then
      FStore.MarkCommitUncertain(ARequest.ActionId, NowUtc);
    Exit(Fail(ARequest, @LBundle, LEnvHash, LVerdict,
      'input dispatch failed: ' + GuiGateVerdictToStr(LVerdict),
      Llocated.LocatedPoint, Llocated.LocatedRect));
  end;
  Result.ClickDispatched := True;
  if (ARequest.Text <> '') and (LControl.RiskLevel <> grlRead) then
  begin
    if FDevice = nil then
      LVerdict := gvInputDispatchFailed
    else if ARequest.UseClipboardPaste then
      LVerdict := FDevice.PasteWithGuard(ARequest.Text, nil)
    else
      LVerdict := FDevice.SendUnicodeText(ARequest.Text);
    if LVerdict <> gvOk then
    begin
      if LControl.RiskLevel = grlCommit then
        FStore.MarkCommitUncertain(ARequest.ActionId, NowUtc);
      Exit(Fail(ARequest, @LBundle, LEnvHash, LVerdict,
        'text input failed: ' + GuiGateVerdictToStr(LVerdict),
        Llocated.LocatedPoint, Llocated.LocatedRect));
    end;
  end;
  if LControl.RiskLevel = grlCommit then
  begin
    if not FStore.MarkCommitConfirmed(ARequest.ActionId, NowUtc) then
    begin
      FStore.MarkCommitUncertain(ARequest.ActionId, NowUtc);
      Exit(Fail(ARequest, @LBundle, LEnvHash, gvCommitUncertain,
        'commit outcome uncertain', Llocated.LocatedPoint,
        Llocated.LocatedRect));
    end;
  end;
  if Assigned(FPostHook) then
  begin
    LVerdict := FPostHook(LBundle, LControl, LEnv, Llocated.LocatedPoint, LMsg);
    if LVerdict <> gvOk then
      Exit(Fail(ARequest, @LBundle, LEnvHash, LVerdict, LMsg,
        Llocated.LocatedPoint, Llocated.LocatedRect));
  end;
  Result := Succeed(ARequest, LBundle, LEnvHash, Llocated.LocatedPoint,
    Llocated.LocatedRect, True);
  finally
    FreeAndNil(LBundle.Templates);
  end;
end;

function TGuiActionEngine.BuildPreviewFrame(const ARequest: TGuiActionRequest;
  out AFrame: TIcsPreviewEnvFrame; out AResult: TGuiActionResult): Boolean;
var
  LBundle: TGuiProfileBundle;
  LControl: TGuiControlSpec;
  LEnv: TGuiEnvFingerprint;
  LBinding: TEhaiContextBinding;
begin
  AFrame := Default(TIcsPreviewEnvFrame);
  LBundle.Templates := nil;
  try
    AResult := LocateControl(ARequest, LBundle, LControl, LEnv);
    Result := AResult.Verdict = gvOk;
    if not Result then
      Exit;
    LBinding := TEhaiContextBinding.CreateVersioned(
      'desktop',
      ARequest.ActionId,
      LBundle.ProfileKey,
      ARequest.ControlKey,
      LEnv.ProcessExeName,
      'desktop.w4b',
      AResult.EnvHash,
      LBundle.Generation);
    AFrame := TIcsPreviewEnvFrame.CreateExploratory(
      LBinding,
      Format('Desktop %s -> %s', [GuiRiskLevelToStr(LControl.RiskLevel), ARequest.ControlKey]),
      Format('profile=%s env=%s pt=(%d,%d)',
        [LBundle.ProfileKey, Copy(AResult.EnvHash, 1, 12),
         AResult.LocatedPoint.X, AResult.LocatedPoint.Y]),
      'Exploratory dry-run only; zero input dispatched until explicit human commit',
      'control=' + ARequest.ControlKey);
  finally
    FreeAndNil(LBundle.Templates);
  end;
end;

function TGuiActionEngine.ExecuteDestructive(const ARequest: TGuiActionRequest;
  const AHumanAction: TEhaiInteractionAction): TGuiActionResult;
var
  LBundle: TGuiProfileBundle;
  LControl: TGuiControlSpec;
  LEnv: TGuiEnvFingerprint;
  LEnv2: TGuiEnvFingerprint;
  Llocated: TGuiActionResult;
  LEnvHash: string;
  LExpectedBinding: TEhaiContextBinding;
  LMsg: string;
  LVerdict: TGuiGateVerdict;
  LBindable: IDesktopInputTargetBindable;
begin
  if (AHumanAction.Source <> esHuman) or (AHumanAction.MetaAction <> emaChoose) then
    Exit(Fail(ARequest, nil, '', gvHumanConfirmRequired,
      'destructive action requires explicit esHuman emaChoose provenance',
      Point(0, 0), Rect(0, 0, 0, 0)));
  if AHumanAction.Profile in [eipInform, eipProvide] then
    Exit(Fail(ARequest, nil, '', gvHumanConfirmRequired,
      'destructive action requires committing profile (Judge/Authorize/Act)',
      Point(0, 0), Rect(0, 0, 0, 0)));
  if (AHumanAction.Key < 1) or (AHumanAction.Key > 7) then
    Exit(Fail(ARequest, nil, '', gvHumanConfirmRequired,
      'destructive action requires explicit candidate key 1..7',
      Point(0, 0), Rect(0, 0, 0, 0)));
  if Trim(AHumanAction.Text) = '' then
    Exit(Fail(ARequest, nil, '', gvHumanConfirmRequired,
      'destructive action requires non-empty human operator identity',
      Point(0, 0), Rect(0, 0, 0, 0)));
  if not AHumanAction.TimestampUtc.IsSet then
    Exit(Fail(ARequest, nil, '', gvHumanConfirmRequired,
      'destructive action requires explicit human action timestamp',
      Point(0, 0), Rect(0, 0, 0, 0)));
  if (not AHumanAction.Context.IsValid) or
     (not SameText(Trim(AHumanAction.Context.ContextTitle), Trim(ARequest.ActionId))) or
     (not SameText(Trim(AHumanAction.Context.StepInfo), Trim(ARequest.ProfileKey))) or
     (not SameText(Trim(AHumanAction.Context.ObservableObjectRef), Trim(ARequest.ControlKey))) then
    Exit(Fail(ARequest, nil, '', gvHumanConfirmRequired,
      'destructive action context does not match request target',
      Point(0, 0), Rect(0, 0, 0, 0)));

  LBundle.Templates := nil;
  try
    Llocated := LocateControl(ARequest, LBundle, LControl, LEnv);
    Result := Llocated;
    if Llocated.Verdict <> gvOk then
      Exit;
    LEnvHash := Llocated.EnvHash;
    LExpectedBinding := TEhaiContextBinding.CreateVersioned(
      'desktop',
      ARequest.ActionId,
      LBundle.ProfileKey,
      ARequest.ControlKey,
      LEnv.ProcessExeName,
      'desktop.w4b',
      LEnvHash,
      LBundle.Generation);
    if EhaiCheckContextDrift(LExpectedBinding, AHumanAction.Context) then
      Exit(Fail(ARequest, @LBundle, LEnvHash, gvContextChangedAfterConfirm,
        'human action context drift detected',
        Llocated.LocatedPoint, Llocated.LocatedRect));
    if LControl.RiskLevel <> grlDestructive then
      Exit(Fail(ARequest, @LBundle, LEnvHash, gvAnchorMismatch,
        'control is not destructive: ' + GuiRiskLevelToStr(LControl.RiskLevel),
        Llocated.LocatedPoint, Llocated.LocatedRect));
    if (FDevice = nil) and not ((LControl.LocatorKind = glkWebDom) and
       (LControl.WebActionMode = gamCdpDomDispatch) and (FWebDomExecutor <> nil)) then
      Exit(Fail(ARequest, @LBundle, LEnvHash, gvInputDispatchFailed,
        'no input device bound', Llocated.LocatedPoint, Llocated.LocatedRect));
    if not Assigned(FDestructiveConfirmCallback) or
       not FDestructiveConfirmCallback(ARequest, Llocated.LocatedPoint, Llocated.LocatedRect) then
      Exit(Fail(ARequest, @LBundle, LEnvHash, gvHumanConfirmRequired,
        'destructive confirmation denied or callback missing',
        Llocated.LocatedPoint, Llocated.LocatedRect));
    if Assigned(FEnvProvider) then
      LVerdict := FEnvProvider(LBundle, LEnv2, LMsg)
    else
      LVerdict := DefaultEnvCapture(LBundle, LEnv2, LMsg);
    if LVerdict <> gvOk then
      Exit(Fail(ARequest, @LBundle, LEnvHash, LVerdict, LMsg,
        Llocated.LocatedPoint, Llocated.LocatedRect));
    if LEnv2.ComputeHash <> LEnvHash then
      Exit(Fail(ARequest, @LBundle, LEnvHash, gvContextChangedAfterConfirm,
        'context changed after destructive confirm',
        Llocated.LocatedPoint, Llocated.LocatedRect));
    LVerdict := VerifyGuards(LBundle, LControl, LEnv2, LMsg);
    if LVerdict <> gvOk then
      Exit(Fail(ARequest, @LBundle, LEnvHash, LVerdict, LMsg,
        Llocated.LocatedPoint, Llocated.LocatedRect));
    if not FStore.TryBeginCommit(ARequest.ActionId, LBundle.ProfileKey,
        ARequest.ControlKey, LBundle.Generation, LEnvHash, NowUtc) then
      Exit(Fail(ARequest, @LBundle, LEnvHash, gvCommitDuplicateBlocked,
        'duplicate or locked destructive commit',
        Llocated.LocatedPoint, Llocated.LocatedRect));
    if (FDevice <> nil) and Supports(FDevice, IDesktopInputTargetBindable, LBindable) then
      LBindable.BindTargetWindow(LEnv.WindowHandle);
    if (LControl.LocatorKind = glkWebDom) and
       (LControl.WebActionMode = gamCdpDomDispatch) then
    begin
      if (FWebDomExecutor = nil) or
         not FWebDomExecutor.ExecuteDispatch(
           BuildWebDispatchPayload(LControl, Llocated.LocatedPoint)) then
        LVerdict := gvInputDispatchFailed
      else
        LVerdict := gvOk;
    end
    else
      LVerdict := FDevice.MoveAndLeftClick(Llocated.LocatedPoint,
        LControl.HoverSettleMs,
        function: Boolean
        begin
          Result := False;
          if Assigned(FOcclusionProvider) then
            Result := OcclusionVerdict(FOcclusionProvider(LBundle, LEnv),
              Llocated.LocatedRect) <> gvOk
          else if FLiveWindowGate then
            Result := (GetForegroundWindow <> LEnv.WindowHandle) or
              (OcclusionVerdict(GatherWindowOcclusion(LEnv.WindowHandle,
               Llocated.LocatedRect), Llocated.LocatedRect) <> gvOk);
        end);
    if LVerdict <> gvOk then
    begin
      FStore.MarkCommitUncertain(ARequest.ActionId, NowUtc);
      Exit(Fail(ARequest, @LBundle, LEnvHash, LVerdict,
        'destructive dispatch failed: ' + GuiGateVerdictToStr(LVerdict),
        Llocated.LocatedPoint, Llocated.LocatedRect));
    end;
    if not FStore.MarkCommitConfirmed(ARequest.ActionId, NowUtc) then
    begin
      FStore.MarkCommitUncertain(ARequest.ActionId, NowUtc);
      Exit(Fail(ARequest, @LBundle, LEnvHash, gvCommitUncertain,
        'destructive commit outcome uncertain',
        Llocated.LocatedPoint, Llocated.LocatedRect));
    end;
    if Assigned(FPostHook) then
    begin
      LVerdict := FPostHook(LBundle, LControl, LEnv, Llocated.LocatedPoint, LMsg);
      if LVerdict <> gvOk then
        Exit(Fail(ARequest, @LBundle, LEnvHash, LVerdict, LMsg,
          Llocated.LocatedPoint, Llocated.LocatedRect));
    end;
    Result := Succeed(ARequest, LBundle, LEnvHash, Llocated.LocatedPoint,
      Llocated.LocatedRect, True);
  finally
    FreeAndNil(LBundle.Templates);
  end;
end;

function TGuiActionEngine.ReconcileUncertainCommit(const AActionId: string;
  const AHumanAction: TEhaiInteractionAction; AAborted: Boolean;
  const ANote: string; out AError: string): Boolean;
var
  LOperator: string;
begin
  AError := '';
  if AHumanAction.Source <> esHuman then
  begin
    AError := 'ES_HUMAN_PROVENANCE_REQUIRED';
    Exit(False);
  end;
  if AHumanAction.MetaAction <> emaChoose then
  begin
    AError := 'EXPLICIT_HUMAN_CHOOSE_REQUIRED';
    Exit(False);
  end;
  if AHumanAction.Profile in [eipInform, eipProvide] then
  begin
    AError := 'COMMITTING_PROFILE_REQUIRED';
    Exit(False);
  end;
  if (AHumanAction.Key < 1) or (AHumanAction.Key > 7) then
  begin
    AError := 'EXPLICIT_CANDIDATE_KEY_REQUIRED';
    Exit(False);
  end;
  LOperator := Trim(AHumanAction.Text);
  if LOperator = '' then
  begin
    AError := 'HUMAN_OPERATOR_REQUIRED';
    Exit(False);
  end;
  if not AHumanAction.TimestampUtc.IsSet then
  begin
    AError := 'HUMAN_TIMESTAMP_REQUIRED';
    Exit(False);
  end;
  if (not AHumanAction.Context.IsValid) or
     (not SameText(Trim(AHumanAction.Context.ContextTitle), Trim(AActionId))) then
  begin
    AError := 'ACTION_CONTEXT_MISMATCH';
    Exit(False);
  end;
  if Trim(ANote) = '' then
  begin
    AError := 'EVIDENCE_NOTE_REQUIRED';
    Exit(False);
  end;
  if FStore = nil then
  begin
    AError := 'PROFILE_STORE_NIL';
    Exit(False);
  end;
  Result := FStore.ResolveUncertainCommit(
    Trim(AActionId), AAborted, LOperator, Trim(ANote), NowUtc);
  if not Result then
    AError := 'RECONCILE_REJECTED';
end;

function TGuiActionEngine.ExecuteAction(const ARequest: TGuiActionRequest):
  TGuiActionResult;
begin
  Result := ExecuteInternal(ARequest, grlRead, True);
end;

function TGuiActionEngine.ReadOnlyClick(const ARequest: TGuiActionRequest):
  TGuiActionResult;
begin
  Result := ExecuteInternal(ARequest, grlRead, False);
end;

function TGuiActionEngine.WriteText(const ARequest: TGuiActionRequest):
  TGuiActionResult;
begin
  Result := ExecuteInternal(ARequest, grlWrite, False);
end;

function TGuiActionEngine.CommitClick(const ARequest: TGuiActionRequest):
  TGuiActionResult;
begin
  Result := ExecuteInternal(ARequest, grlCommit, False);
end;

class function TGuiActionEngine.DefaultEnvCapture(const ABundle: TGuiProfileBundle;
  out AEnv: TGuiEnvFingerprint; out AMessage: string): TGuiGateVerdict;
var
  LClass: string;
  LExe: array[0..511] of Char;
  LHProcess: THandle;
  LProcessId: Cardinal;
  LNeed: Cardinal;
  LTitle: array[0..511] of Char;
  LClientRect: TRect;
  LClientOrigin: TPoint;
  LDpi: Cardinal;
begin
  AEnv := Default(TGuiEnvFingerprint);
  AMessage := '';
  LClass := ABundle.WindowClass;
  if LClass <> '' then
    AEnv.WindowHandle := FindWindow(PChar(LClass), nil)
  else
    AEnv.WindowHandle := GetForegroundWindow;
  if (AEnv.WindowHandle = 0) or not IsWindow(AEnv.WindowHandle) then
  begin
    AMessage := 'window not found';
    Exit(gvWindowNotFound);
  end;
  AEnv.WindowClass := LClass;
  GetWindowRect(AEnv.WindowHandle, AEnv.WindowRect);
  AEnv.ForegroundHwnd := GetForegroundWindow;
  GetWindowText(AEnv.WindowHandle, LTitle, Length(LTitle));
  AEnv.Title := LTitle;
  GetWindowThreadProcessId(AEnv.WindowHandle, @LProcessId);
  LHProcess := OpenProcess(PROCESS_QUERY_INFORMATION or PROCESS_VM_READ,
    False, LProcessId);
  if LHProcess <> 0 then
  try
    LNeed := Length(LExe);
    if QueryFullProcessImageNameW(LHProcess, 0, PWideChar(@LExe[0]), LNeed) then
      AEnv.ProcessExeName := ExtractFileName(LExe);
  finally
    CloseHandle(LHProcess);
  end;
  AEnv.DpiScalePct := 96;
  if LClass <> '' then
  begin
    LDpi := GetDpiForWindow(AEnv.WindowHandle);
    if LDpi > 0 then
      AEnv.DpiScalePct := LDpi * 100 div 96;
  end;
  { 客户区屏幕原点：WebDom 坐标换算基准（禁止用外框左上造成标题栏偏移）。 }
  AEnv.ScreenOrigin := AEnv.WindowRect.TopLeft;
  if GetClientRect(AEnv.WindowHandle, LClientRect) then
  begin
    LClientOrigin := LClientRect.TopLeft;
    if ClientToScreen(AEnv.WindowHandle, LClientOrigin) then
      AEnv.ScreenOrigin := LClientOrigin;
  end;
  Result := gvOk;
end;

end.
