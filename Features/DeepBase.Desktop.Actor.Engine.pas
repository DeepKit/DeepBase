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
  DeepBase.Platform.Win32.Focus, DeepBase.Platform.Win32.WindowFinder,
  DeepBase.Desktop.Actor.Types, DeepBase.Desktop.Actor.ProfileStore,
  DeepBase.Desktop.Actor.Calibration,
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
  TGuiLocateMode = (glmProduction, glmCalibrationProbe);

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
  FCalibrationStore: TGuiCalibrationStore;
  FConsumerId: string;
  FBoundLease: IBoundWindowLease;
  FBoundLeaseSwitchSeq: Int64;
  FLogonLuidProvider: TFunc<string>;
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
  function CurrentLogonLuid: string;
  function CircuitThreshold(AVerdict: TGuiGateVerdict): Integer;
  function CaptureEnv(const ABundle: TGuiProfileBundle;
    const AFrozenLease: IBoundWindowLease; AFrozenSeq: Int64;
    out AEnv: TGuiEnvFingerprint; out AMessage: string): TGuiGateVerdict;
  function CaptureEnvFromBoundLease(const ALease: IBoundWindowLease;
    AFrozenSeq: Int64; out AEnv: TGuiEnvFingerprint;
    out AMessage: string): TGuiGateVerdict;
  function Fail(const ARequest: TGuiActionRequest;
    const ABundle: PGuiProfileBundle; const AEnvHash: string;
    AVerdict: TGuiGateVerdict; const AMessage: string;
    const APoint: TPoint; const ARect: TRect;
    ADispatchState: TGuiDispatchState = gdsNotDispatched;
    AClickDispatched: Boolean = False): TGuiActionResult;
  function Succeed(const ARequest: TGuiActionRequest;
    const ABundle: TGuiProfileBundle; const AEnvHash: string;
    const APoint: TPoint; const ARect: TRect; AClicked: Boolean;
    ADispatchState: TGuiDispatchState = gdsDispatched): TGuiActionResult;
  function VerifyGuards(const ABundle: TGuiProfileBundle;
    const AControl: TGuiControlSpec; const AEnv: TGuiEnvFingerprint;
    out AMessage: string): TGuiGateVerdict;
  function ValidateGrant(const ARequest: TGuiActionRequest;
    const ABundle: TGuiProfileBundle; const AEnvHash: string;
    const ASnap: TEffectiveActionSnapshot;
    const AFrozenLease: IBoundWindowLease; AFrozenSeq: Int64;
    ANowUtc: TDateTime; out AMessage: string): Boolean;
  function VerifyFrozenLeaseActive(const AFrozenLease: IBoundWindowLease;
    AFrozenSeq: Int64; out AVerdict: TGuiGateVerdict; out AErr: string): Boolean;
  function VerifyPostConfirmAndRelocate(const ABundle: TGuiProfileBundle;
    const AControl: TGuiControlSpec; const AEnvHash: string;
    const AOrigEnv: TGuiEnvFingerprint; const AFrozenLease: IBoundWindowLease;
    AFrozenSeq: Int64; const AOcrExpectedText: string;
    const ASnap: TEffectiveActionSnapshot; out AEnv2: TGuiEnvFingerprint;
    out AMessage: string): TGuiGateVerdict;
  function DispatchClickWithTruth(const ABundle: TGuiProfileBundle;
    const AControl: TGuiControlSpec; const AEnv: TGuiEnvFingerprint;
    const AFrozenLease: IBoundWindowLease; AFrozenSeq: Int64;
    const APoint: TPoint; const ARect: TRect;
    out ADispatchState: TGuiDispatchState; out ADispatchErr: string): TGuiGateVerdict;
  function ResolveLocator(const ABundle: TGuiProfileBundle;
    AKind: TGuiLocatorKind): ILocatorStrategy;
  function BuildWebDispatchPayload(const AControl: TGuiControlSpec;
    const APoint: TPoint): string;
  function LocateCore(const ARequest: TGuiActionRequest; AMode: TGuiLocateMode;
    const AFrozenLease: IBoundWindowLease; AFrozenSeq: Int64;
    out ABundle: TGuiProfileBundle; out AControl: TGuiControlSpec;
    out AEnv: TGuiEnvFingerprint; out ASnap: TEffectiveActionSnapshot;
    out AHasLease: Boolean; out ALease: TGuiCalibrationLease): TGuiActionResult;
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
  procedure SetCalibrationStore(ACalStore: TGuiCalibrationStore;
    const AConsumerId: string = 'default');
  procedure SetBoundWindowLease(const ALease: IBoundWindowLease);
  procedure SetLogonLuidProvider(const AProvider: TFunc<string>);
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
  function ProbeAndHoverStep(const ARequest: TGuiActionRequest;
    out AFrame: TIcsPreviewEnvFrame; out AResult: TGuiActionResult;
    out AActiveWindowTrackingWarning: Boolean): Boolean;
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

function GatherWindowOcclusion(AHandle: HWND;
  const ATargetRect: TRect): TArray<TWindowOcclusionInfo>;
var
  LScan: TWindowOcclusionScanResult;
  I: Integer;
  LInfo: TWindowOcclusionInfo;
begin
  Result := nil;
  if AHandle = 0 then Exit;
  ScanOcclusionAboveTarget(AHandle, nil, LScan);
  // Fail-closed: if the target frame was not seen or enumeration failed, block with a synthetic occluder.
  if LScan.Outcome in [osoTargetNotSeen, osoEnumError] then
  begin
    SetLength(Result, 1);
    LInfo := Default(TWindowOcclusionInfo);
    LInfo.WindowRect := ATargetRect;
    LInfo.IsAboveTarget := True;
    Result[0] := LInfo;
    Exit;
  end;
  SetLength(Result, Length(LScan.WindowsAbove));
  for I := 0 to High(LScan.WindowsAbove) do
  begin
    LInfo := Default(TWindowOcclusionInfo);
    LInfo.WindowHandle := LScan.WindowsAbove[I].WindowHandle;
    LInfo.WindowRect := LScan.WindowsAbove[I].WindowRect;
    LInfo.IsAboveTarget := True;
    LInfo.IsLayered := LScan.WindowsAbove[I].IsLayered;
    LInfo.IsTransparent := LScan.WindowsAbove[I].IsTransparent;
    LInfo.IsCloaked := LScan.WindowsAbove[I].IsCloaked;
    Result[I] := LInfo;
  end;
end;

function TGuiActionEngine.NowUtc: TDateTime;
begin
  if Assigned(FClock) then
    Result := FClock()
  else
    Result := TTimeZone.Local.ToUniversalTime(Now);
end;

function TGuiActionEngine.CurrentLogonLuid: string;
begin
  if Assigned(FLogonLuidProvider) then
    Result := FLogonLuidProvider()
  else
    Result := GetNormalizedLogonLuidHex;
end;

constructor TGuiActionEngine.Create(AStore: TGuiProfileStore;
  const ADevice: IDesktopInputDevice);
begin
  inherited Create;
  FStore := AStore;
  FCalibrationStore := nil;
  FConsumerId := 'default';
  FBoundLease := nil;
  FBoundLeaseSwitchSeq := 0;
  FLogonLuidProvider := nil;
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
  FBoundLease := nil;
  FBoundLeaseSwitchSeq := 0;
  FLogonLuidProvider := nil;
  FCalibrationStore := nil;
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

procedure TGuiActionEngine.SetCalibrationStore(ACalStore: TGuiCalibrationStore;
  const AConsumerId: string);
begin
  FCalibrationStore := ACalStore;
  if Trim(AConsumerId) <> '' then
    FConsumerId := Trim(AConsumerId)
  else
    FConsumerId := 'default';
end;

function SameBoundLease(const A, B: IBoundWindowLease): Boolean;
begin
  if (A = nil) and (B = nil) then
    Exit(True);
  if (A = nil) or (B = nil) then
    Exit(False);
  Result := (A.GetBindingInstanceGuid = B.GetBindingInstanceGuid) and
    (A.GetProcessLocalEpoch = B.GetProcessLocalEpoch);
end;

function EffectiveGrantScopeHash(const ABaseScopeHashV2: string;
  const ALease: IBoundWindowLease; ABoundSeq: Int64): string;
var
  LGuid: string;
  LEpoch: Int64;
begin
  // Keep unbound/never-rebound scopes unchanged; mix process-local lease identity on rebind without polluting CalibrationScopeKey.
  if (ALease = nil) and (ABoundSeq = 0) then
    Exit(ABaseScopeHashV2);
  if ALease <> nil then
  begin
    LGuid := ALease.GetBindingInstanceGuid;
    LEpoch := ALease.GetProcessLocalEpoch;
  end
  else
  begin
    LGuid := '';
    LEpoch := 0;
  end;
  Result := LowerCase(THashSHA2.GetHashString(
    'bound_v2|' + ABaseScopeHashV2 + '|' + LGuid + '|' + IntToStr(LEpoch) +
    '|' + IntToStr(ABoundSeq)));
end;

procedure TGuiActionEngine.SetBoundWindowLease(const ALease: IBoundWindowLease);
begin
  if not SameBoundLease(FBoundLease, ALease) then
    Inc(FBoundLeaseSwitchSeq);
  FBoundLease := ALease;
end;

procedure TGuiActionEngine.SetLogonLuidProvider(const AProvider: TFunc<string>);
begin
  FLogonLuidProvider := AProvider;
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
  { 设计 §2 电路矩阵：单次熔断 / 连续两次熔断 / 不熔断三档（校准拒绝与用户中断永不熔断）。 }
  case AVerdict of
    gvPostMismatch, gvGuardRoiCorrupted: Result := 1;
    gvAnchorMismatch, gvAnchorAmbiguous, gvLayoutDrifted: Result := 2;
    gvCalibrationRejected, gvUserInterrupted: Result := 0;
  else
    Result := 0;
  end;
end;

function TGuiActionEngine.Fail(const ARequest: TGuiActionRequest;
  const ABundle: PGuiProfileBundle; const AEnvHash: string;
  AVerdict: TGuiGateVerdict; const AMessage: string;
  const APoint: TPoint; const ARect: TRect;
  ADispatchState: TGuiDispatchState; AClickDispatched: Boolean): TGuiActionResult;
var
  LThreshold: Integer;
begin
  Result.Verdict := AVerdict;
  Result.Message := AMessage;
  Result.ClickDispatched := AClickDispatched;
  Result.LocatedPoint := APoint;
  Result.LocatedRect := ARect;
  Result.EnvHash := AEnvHash;
  Result.DispatchState := ADispatchState;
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
  const APoint: TPoint; const ARect: TRect; AClicked: Boolean;
  ADispatchState: TGuiDispatchState): TGuiActionResult;
begin
  Result.Verdict := gvOk;
  Result.Message := '';
  Result.ClickDispatched := AClicked;
  Result.LocatedPoint := APoint;
  Result.LocatedRect := ARect;
  Result.EnvHash := AEnvHash;
  Result.DispatchState := ADispatchState;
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
  const ASnap: TEffectiveActionSnapshot;
  const AFrozenLease: IBoundWindowLease; AFrozenSeq: Int64;
  ANowUtc: TDateTime; out AMessage: string): Boolean;
var
  LG: TCommitGrant;
  LExpectedV2: string;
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
  LExpectedV2 := EffectiveGrantScopeHash(ASnap.ScopeHashV2, AFrozenLease, AFrozenSeq);
  if (ABundle.AbiMinor >= 1) or ASnap.HasCalibrationLease or
     (AFrozenLease <> nil) or (AFrozenSeq > 0) then
  begin
    if LG.GrantSchemaVer <> 2 then
    begin
      AMessage := 'grant schema v2 required';
      Exit;
    end;
    if LG.ScopeHash <> LExpectedV2 then
    begin
      AMessage := 'grant scope hash v2 mismatch';
      Exit;
    end;
  end
  else if LG.GrantSchemaVer >= 2 then
  begin
    if LG.ScopeHash <> LExpectedV2 then
    begin
      AMessage := 'grant scope hash v2 mismatch';
      Exit;
    end;
  end
  else if LG.ScopeHash <> ComputeScopeHash(ABundle.ProfileKey, ARequest.ControlKey,
      ABundle.Generation, AEnvHash) then
  begin
    AMessage := 'grant scope hash mismatch';
    Exit;
  end;
  Result := True;
end;

function FloorDiv2(AV: Int64): Int64; inline;
begin if (AV < 0) and ((AV and 1) <> 0) then Result := (AV div 2) - 1 else Result := AV div 2; end;

function ResolveEffectiveFrameRoot(const AEnv: TGuiEnvFingerprint): HWND;
begin if AEnv.FrameRootHwnd <> 0 then Result := AEnv.FrameRootHwnd else Result := AEnv.WindowHandle; end;

function ResolveEffectiveGeometryHwnd(const AEnv: TGuiEnvFingerprint; const ALease: IBoundWindowLease = nil): HWND;
var LId: TWindowTripleIdentity;
begin
  if AEnv.GeometryHwnd <> 0 then Exit(AEnv.GeometryHwnd);
  if ALease <> nil then begin LId := ALease.GetIdentity; if LId.Geometry.Hwnd <> 0 then Exit(LId.Geometry.Hwnd); end;
  Result := ResolveEffectiveFrameRoot(AEnv);
end;

function VerifyEnvMatchesBoundLease(const ALease: IBoundWindowLease; var AEnv: TGuiEnvFingerprint;
  ANormalizeMissing: Boolean; out AMessage: string): Boolean; overload;
var LId: TWindowTripleIdentity; LRoot: HWND; LAuthOuter, LAuthCli, LAuthVis: TRect; LAuthScope: TScreenScopeInfo; LDpi: UINT; LAuthDpi: Integer;
begin
  if ALease = nil then Exit(True);
  LId := ALease.GetIdentity;
  if LId.IsUwpSuspended then begin AMessage := 'bound uwp window suspended'; Exit(False); end;
  if (LId.FrameRoot.Hwnd = 0) or (LId.Geometry.Hwnd = 0) then begin AMessage := 'bound lease missing target hwnd'; Exit(False); end;
  LRoot := ResolveEffectiveFrameRoot(AEnv);
  if (LRoot = 0) or (LRoot <> LId.FrameRoot.Hwnd) then begin AMessage := 'env frame root does not match bound window lease'; Exit(False); end;
  if (AEnv.WindowHandle <> 0) and (AEnv.WindowHandle <> LId.FrameRoot.Hwnd) then begin AMessage := 'env window handle does not match bound window lease'; Exit(False); end;
  if (LId.ProcessExeName <> '') and (AEnv.ProcessExeName <> '') and (not SameText(AEnv.ProcessExeName, LId.ProcessExeName)) then begin AMessage := 'env process does not match bound window lease'; Exit(False); end;
  if (LId.FrameRoot.RealClass <> '') and (AEnv.WindowClass <> '') and (not SameText(AEnv.WindowClass, LId.FrameRoot.RealClass)) then begin AMessage := 'env window class does not match bound window lease'; Exit(False); end;
  if (AEnv.GeometryHwnd <> 0) and (AEnv.GeometryHwnd <> LId.Geometry.Hwnd) then begin AMessage := 'env geometry hwnd does not match bound window lease'; Exit(False); end;
  if IsWindow(LId.FrameRoot.Hwnd) and IsWindow(LId.Geometry.Hwnd) then
  begin
    if not CaptureWindowGeometry(LId.Geometry.Hwnd, LId.FrameRoot.Hwnd, LAuthOuter, LAuthCli, LAuthVis, AMessage) then Exit(False);
    if not CaptureScreenScope(LId.FrameRoot.Hwnd, LAuthScope, AMessage) then Exit(False);
    LDpi := GetDpiForWindow(LId.FrameRoot.Hwnd); if LDpi > 0 then LAuthDpi := Integer(LDpi * 100 div 96) else LAuthDpi := 100;
    if (not AEnv.ClientScreenRectPx.IsEmpty) and (AEnv.ClientScreenRectPx <> LAuthCli) then begin AMessage := 'env client rect does not match bound lease geometry'; Exit(False); end;
    if (not AEnv.OuterWindowRectPx.IsEmpty) and (AEnv.OuterWindowRectPx <> LAuthOuter) then begin AMessage := 'env outer rect does not match bound lease geometry'; Exit(False); end;
    if (not AEnv.VisibleFrameRectPx.IsEmpty) and (AEnv.VisibleFrameRectPx <> LAuthVis) then begin AMessage := 'env visible frame does not match bound lease geometry'; Exit(False); end;
    if (not AEnv.WindowRect.IsEmpty) and (AEnv.WindowRect <> LAuthOuter) then begin AMessage := 'env window rect does not match bound lease geometry'; Exit(False); end;
    if (AEnv.DpiScalePct <> 0) and (AEnv.DpiScalePct <> LAuthDpi) then begin AMessage := 'env dpi does not match bound lease'; Exit(False); end;
    if (AEnv.MonitorDpiPct <> 0) and (AEnv.MonitorDpiPct <> LAuthScope.MonitorDpiPct) then begin AMessage := 'env monitor dpi does not match bound lease'; Exit(False); end;
    if (AEnv.ScreenScopeKey <> '') and (AEnv.ScreenScopeKey <> LAuthScope.ScreenScopeKey) then begin AMessage := 'env screen scope does not match bound lease'; Exit(False); end;
    if ANormalizeMissing then
    begin
      AEnv.GeometryHwnd := LId.Geometry.Hwnd;
      if AEnv.ClientScreenRectPx.IsEmpty then AEnv.ClientScreenRectPx := LAuthCli;
      if AEnv.OuterWindowRectPx.IsEmpty then AEnv.OuterWindowRectPx := LAuthOuter;
      if AEnv.VisibleFrameRectPx.IsEmpty then AEnv.VisibleFrameRectPx := LAuthVis;
      if AEnv.WindowRect.IsEmpty then AEnv.WindowRect := LAuthOuter;
      if AEnv.DpiScalePct = 0 then AEnv.DpiScalePct := LAuthDpi;
      if AEnv.MonitorDpiPct = 0 then AEnv.MonitorDpiPct := LAuthScope.MonitorDpiPct;
      if AEnv.ScreenScopeKey = '' then AEnv.ScreenScopeKey := LAuthScope.ScreenScopeKey;
    end;
  end
  else if (LId.Geometry.Hwnd <> LId.FrameRoot.Hwnd) and (AEnv.GeometryHwnd <> LId.Geometry.Hwnd) then
  begin AMessage := 'env child geometry hwnd mismatch'; Exit(False); end;
  Result := True;
end;

function VerifyEnvMatchesBoundLease(const ALease: IBoundWindowLease; const AEnv: TGuiEnvFingerprint; out AMessage: string): Boolean; overload;
var LCopy: TGuiEnvFingerprint;
begin LCopy := AEnv; Result := VerifyEnvMatchesBoundLease(ALease, LCopy, False, AMessage); end;

function TGuiActionEngine.CaptureEnvFromBoundLease(const ALease: IBoundWindowLease; AFrozenSeq: Int64;
  out AEnv: TGuiEnvFingerprint; out AMessage: string): TGuiGateVerdict;
var LVerdict: TWindowBindVerdict; LId: TWindowTripleIdentity; LOuter, LCli, LVis: TRect; LScope: TScreenScopeInfo; LScopeErr: string; LDpi: Cardinal;
begin
  AEnv := Default(TGuiEnvFingerprint); AMessage := '';
  if ALease = nil then begin AMessage := 'bound window lease missing'; Exit(gvWindowNotFound); end;
  if not ALease.Verify(LVerdict, AMessage) then Exit(gvWindowNotFound);
  if (not SameBoundLease(ALease, FBoundLease)) or (AFrozenSeq <> FBoundLeaseSwitchSeq) then begin AMessage := 'bound window lease changed during env verify'; Exit(gvContextChangedAfterConfirm); end;
  LId := ALease.GetIdentity;
  if LId.IsUwpSuspended then begin AMessage := 'bound uwp window suspended'; Exit(gvWindowNotFound); end;
  if not CaptureWindowGeometry(LId.Geometry.Hwnd, LId.FrameRoot.Hwnd, LOuter, LCli, LVis, AMessage) then Exit(gvDpiAwarenessInvalid);
  AEnv.WindowHandle := LId.FrameRoot.Hwnd; AEnv.FrameRootHwnd := LId.FrameRoot.Hwnd; AEnv.GeometryHwnd := LId.Geometry.Hwnd;
  AEnv.WindowRect := LOuter; AEnv.OuterWindowRectPx := LOuter; AEnv.ClientScreenRectPx := LCli; AEnv.VisibleFrameRectPx := LVis;
  AEnv.ScreenOrigin := LCli.TopLeft; AEnv.ForegroundHwnd := GetForegroundWindow; AEnv.WindowClass := LId.FrameRoot.RealClass;
  AEnv.ProcessExeName := LId.ProcessExeName; AEnv.Title := LId.Title; AEnv.DpiScalePct := 100;
  LDpi := GetDpiForWindow(LId.FrameRoot.Hwnd); if LDpi > 0 then AEnv.DpiScalePct := LDpi * 100 div 96;
  if not CaptureScreenScope(LId.FrameRoot.Hwnd, LScope, LScopeErr) then begin AMessage := 'capture screen scope failed: ' + LScopeErr; Exit(gvDpiAwarenessInvalid); end;
  AEnv.ScreenScopeKey := LScope.ScreenScopeKey; AEnv.MonitorDpiPct := LScope.MonitorDpiPct;
  Result := gvOk;
end;

function TGuiActionEngine.CaptureEnv(const ABundle: TGuiProfileBundle;
  const AFrozenLease: IBoundWindowLease; AFrozenSeq: Int64;
  out AEnv: TGuiEnvFingerprint; out AMessage: string): TGuiGateVerdict;
begin
  if Assigned(FEnvProvider) then
  begin
    Result := FEnvProvider(ABundle, AEnv, AMessage);
    if (Result = gvOk) and (AFrozenLease <> nil) and (not VerifyEnvMatchesBoundLease(AFrozenLease, AEnv, True, AMessage)) then Exit(gvWindowNotFound);
  end
  else if AFrozenLease <> nil then Result := CaptureEnvFromBoundLease(AFrozenLease, AFrozenSeq, AEnv, AMessage)
  else Result := DefaultEnvCapture(ABundle, AEnv, AMessage);
end;

function TGuiActionEngine.VerifyFrozenLeaseActive(
  const AFrozenLease: IBoundWindowLease; AFrozenSeq: Int64;
  out AVerdict: TGuiGateVerdict; out AErr: string): Boolean;
var
  LBindV: TWindowBindVerdict;
  LBindErr: string;
begin
  AVerdict := gvOk;
  AErr := '';
  if (not SameBoundLease(AFrozenLease, FBoundLease)) or
     (AFrozenSeq <> FBoundLeaseSwitchSeq) then
  begin
    AVerdict := gvContextChangedAfterConfirm;
    AErr := 'bound window lease replaced';
    Exit(False);
  end;
  if AFrozenLease <> nil then
  begin
    if not AFrozenLease.Verify(LBindV, LBindErr) then
    begin
      AVerdict := gvWindowOccluded;
      AErr := 'bound window lease invalid: ' + LBindErr;
      Exit(False);
    end;
    if (not SameBoundLease(AFrozenLease, FBoundLease)) or
       (AFrozenSeq <> FBoundLeaseSwitchSeq) then
    begin
      AVerdict := gvContextChangedAfterConfirm;
      AErr := 'bound window lease replaced during verify';
      Exit(False);
    end;
  end;
  Result := True;
end;

function TGuiActionEngine.VerifyPostConfirmAndRelocate(
  const ABundle: TGuiProfileBundle; const AControl: TGuiControlSpec;
  const AEnvHash: string; const AOrigEnv: TGuiEnvFingerprint;
  const AFrozenLease: IBoundWindowLease; AFrozenSeq: Int64;
  const AOcrExpectedText: string; const ASnap: TEffectiveActionSnapshot;
  out AEnv2: TGuiEnvFingerprint; out AMessage: string): TGuiGateVerdict;
var
  LLocator: ILocatorStrategy;
  LOcrRep: IOcrMatchLabelReporter;
  LPt2: TPoint;
  LRect2: TRect;
  LCalErr, LBindErr: string;
  LBindV: TWindowBindVerdict;
begin
  AEnv2 := Default(TGuiEnvFingerprint);
  if (not SameBoundLease(AFrozenLease, FBoundLease)) or
     (AFrozenSeq <> FBoundLeaseSwitchSeq) then
  begin
    AMessage := 'bound window lease replaced after confirm';
    Exit(gvContextChangedAfterConfirm);
  end;
  Result := CaptureEnv(ABundle, AFrozenLease, AFrozenSeq, AEnv2, AMessage);
  if Result <> gvOk then
  begin
    if (Result = gvWindowNotFound) and (AFrozenLease <> nil) and
       (not VerifyEnvMatchesBoundLease(AFrozenLease, AEnv2, LBindErr)) then
      Exit(gvContextChangedAfterConfirm);
    Exit;
  end;
  if (not SameBoundLease(AFrozenLease, FBoundLease)) or
     (AFrozenSeq <> FBoundLeaseSwitchSeq) then
  begin
    AMessage := 'bound window lease replaced after confirm';
    Exit(gvContextChangedAfterConfirm);
  end;
  if AFrozenLease <> nil then
  begin
    if not AFrozenLease.Verify(LBindV, LBindErr) then
    begin
      AMessage := 'bound window lease invalid after confirm: ' + LBindErr;
      Exit(gvContextChangedAfterConfirm);
    end;
    if (not SameBoundLease(AFrozenLease, FBoundLease)) or
       (AFrozenSeq <> FBoundLeaseSwitchSeq) then
    begin
      AMessage := 'bound window lease replaced during confirm verify';
      Exit(gvContextChangedAfterConfirm);
    end;
  end;
  if AEnv2.ComputeHash <> AEnvHash then
  begin
    AMessage := 'context changed after confirm';
    Exit(gvContextChangedAfterConfirm);
  end;
  if AEnv2.ScreenScopeKey <> AOrigEnv.ScreenScopeKey then
  begin
    AMessage := 'screen scope changed after confirm';
    Exit(gvContextChangedAfterConfirm);
  end;
  if (ResolveEffectiveFrameRoot(AEnv2) <> ResolveEffectiveFrameRoot(AOrigEnv)) or
     (ResolveEffectiveGeometryHwnd(AEnv2, AFrozenLease) <> ResolveEffectiveGeometryHwnd(AOrigEnv, AFrozenLease)) or
     (AEnv2.MonitorDpiPct <> AOrigEnv.MonitorDpiPct) or
     (AEnv2.OuterWindowRectPx <> AOrigEnv.OuterWindowRectPx) or
     (AEnv2.ClientScreenRectPx <> AOrigEnv.ClientScreenRectPx) or
     (AEnv2.VisibleFrameRectPx <> AOrigEnv.VisibleFrameRectPx) then
  begin
    AMessage := 'v2 environment changed after confirm';
    Exit(gvContextChangedAfterConfirm);
  end;
  if (FCalibrationStore <> nil) and
     (not FCalibrationStore.VerifySnapshotUnchanged(ASnap, CurrentLogonLuid, NowUtc, LCalErr)) then
  begin
    AMessage := 'calibration snapshot changed after confirm: ' + LCalErr;
    Exit(gvContextChangedAfterConfirm);
  end;
  LLocator := ResolveLocator(ABundle, AControl.LocatorKind);
  if LLocator = nil then
  begin
    AMessage := 'no locator strategy for post-confirm relocate';
    Exit(gvContextChangedAfterConfirm);
  end;
  if LLocator.Locate(ABundle, AControl, AEnv2, LPt2, LRect2, AMessage) <> gvOk then
  begin
    AMessage := 'post-confirm relocate failed: ' + AMessage;
    Exit(gvContextChangedAfterConfirm);
  end;
  var LNeedOcr: string := AOcrExpectedText;
  if LNeedOcr = '' then LNeedOcr := ASnap.MatchedOcrLabel;
  if (LNeedOcr <> '') or ((AControl.LocatorKind = glkVisualMap) and (AControl.VisualMatch = gvmOcrLabel)) then
  begin
    if (LNeedOcr = '') or (not Supports(LLocator, IOcrMatchLabelReporter, LOcrRep)) or
       (Trim(LOcrRep.GetLastMatchedOcrLabel) = '') or
       (NormalizeOcrText(LOcrRep.GetLastMatchedOcrLabel) <> NormalizeOcrText(LNeedOcr)) then
    begin
      AMessage := 'post-confirm ocr matched label proof missing or mismatch';
      Exit(gvContextChangedAfterConfirm);
    end;
  end;
  if not VerifyConfirmedPointTolerance(ASnap, LPt2, AControl.LayoutTolerancePx) then
  begin
    AMessage := Format('post-confirm point shifted (%d,%d)->(%d,%d)',
      [ASnap.ConfirmedClickPointPx.X, ASnap.ConfirmedClickPointPx.Y, LPt2.X, LPt2.Y]);
    Exit(gvContextChangedAfterConfirm);
  end;
  Result := VerifyGuards(ABundle, AControl, AEnv2, AMessage);
  if (Result = gvOk) and
     ((not SameBoundLease(AFrozenLease, FBoundLease)) or (AFrozenSeq <> FBoundLeaseSwitchSeq)) then
  begin
    AMessage := 'bound window lease replaced after confirm guards';
    Exit(gvContextChangedAfterConfirm);
  end;
end;

function TGuiActionEngine.DispatchClickWithTruth(
  const ABundle: TGuiProfileBundle; const AControl: TGuiControlSpec;
  const AEnv: TGuiEnvFingerprint; const AFrozenLease: IBoundWindowLease;
  AFrozenSeq: Int64; const APoint: TPoint; const ARect: TRect;
  out ADispatchState: TGuiDispatchState; out ADispatchErr: string): TGuiGateVerdict;
var
  LWebAware: IWebDomDispatchStateAware;
  LDevEx: IDesktopInputDeviceEx;
  LFrameRoot: HWND;
  LAbortCheck: TFunc<Boolean>;
  LBindable: IDesktopInputTargetBindable;
  LGeoBindable: IDesktopInputGeometryBindable;
  LCheckVerdict: TGuiGateVerdict;
begin
  ADispatchState := gdsNotDispatched; ADispatchErr := '';
  if not VerifyFrozenLeaseActive(AFrozenLease, AFrozenSeq, LCheckVerdict, ADispatchErr) then Exit(LCheckVerdict);
  if not VerifyEnvMatchesBoundLease(AFrozenLease, AEnv, ADispatchErr) then Exit(gvWindowNotFound);
  LFrameRoot := ResolveEffectiveFrameRoot(AEnv);
  if (FDevice <> nil) and Supports(FDevice, IDesktopInputTargetBindable, LBindable) then
  begin
    try
      LBindable.BindTargetWindow(LFrameRoot);
      if Supports(FDevice, IDesktopInputGeometryBindable, LGeoBindable) then
      begin LGeoBindable.BindGeometryWindow(ResolveEffectiveGeometryHwnd(AEnv, AFrozenLease)); LGeoBindable.BindLiveForegroundGate(FLiveWindowGate); end;
    except
      on E: Exception do
      begin ADispatchState := gdsNotDispatched; ADispatchErr := 'bind target exception: ' + E.Message; Exit(gvInputDispatchFailed); end;
    end;
    if not VerifyFrozenLeaseActive(AFrozenLease, AFrozenSeq, LCheckVerdict, ADispatchErr) then
    begin ADispatchState := gdsNotDispatched; Exit(LCheckVerdict); end;
  end;
  if (AControl.LocatorKind = glkWebDom) and
     (AControl.WebActionMode = gamCdpDomDispatch) then
  begin
    if FWebDomExecutor = nil then
      Exit(gvInputDispatchFailed);
    try
      if Supports(FWebDomExecutor, IWebDomDispatchStateAware, LWebAware) then
      begin
        if LWebAware.ExecuteDispatchEx(BuildWebDispatchPayload(AControl, APoint), ADispatchState) then
          Exit(gvOk);
        Exit(gvInputDispatchFailed);
      end;
      if FWebDomExecutor.ExecuteDispatch(BuildWebDispatchPayload(AControl, APoint)) then
      begin
        ADispatchState := gdsDispatched;
        Exit(gvOk);
      end;
      ADispatchState := gdsDispatchUncertain;
      Exit(gvInputDispatchFailed);
    except
      on E: Exception do
      begin
        ADispatchState := gdsDispatchUncertain;
        ADispatchErr := 'dispatch exception: ' + E.Message;
        Exit(gvCommitUncertain);
      end;
    end;
  end;
  LAbortCheck :=
    function: Boolean
    var
      LAbortV: TGuiGateVerdict;
      LCheckErr: string;
      LScan: TWindowOcclusionScanResult;
    begin
      Result := False;
      if not VerifyFrozenLeaseActive(AFrozenLease, AFrozenSeq, LAbortV, LCheckErr) then Exit(True);
      // Foreground check stays independent of FOcclusionProvider so injected providers cannot bypass focus loss.
      if FLiveWindowGate and ((LFrameRoot = 0) or (not IsWindowVisible(LFrameRoot)) or IsIconic(LFrameRoot) or (GetForegroundWindow <> LFrameRoot)) then
        Exit(True);
      if Assigned(FOcclusionProvider) then
        Result := OcclusionVerdict(FOcclusionProvider(ABundle, AEnv), ARect) <> gvOk
      else if FLiveWindowGate then
      begin
        if not ScanOcclusionAboveTarget(LFrameRoot, AFrozenLease, LScan) then Exit(True);
        Result := LScan.Outcome <> osoClearAboveTarget;
      end;
      if (not Result) and FLiveWindowGate and ((LFrameRoot = 0) or (not IsWindowVisible(LFrameRoot)) or IsIconic(LFrameRoot) or (GetForegroundWindow <> LFrameRoot)) then
        Exit(True);
      if (not Result) and (not VerifyFrozenLeaseActive(AFrozenLease, AFrozenSeq, LAbortV, LCheckErr)) then Exit(True);
      if (not Result) and (AFrozenLease <> nil) and (not VerifyEnvMatchesBoundLease(AFrozenLease, AEnv, LCheckErr)) then Exit(True);
      if (not Result) and (AFrozenLease = nil) and FLiveWindowGate and (LFrameRoot <> 0) and IsWindow(LFrameRoot) then
      begin
        var LCurOut, LCurCli, LCurVis: TRect;
        if (not CaptureWindowGeometry(ResolveEffectiveGeometryHwnd(AEnv, nil), LFrameRoot, LCurOut, LCurCli, LCurVis, LCheckErr)) or
           (AEnv.ClientScreenRectPx.IsEmpty and AEnv.OuterWindowRectPx.IsEmpty and AEnv.VisibleFrameRectPx.IsEmpty and AEnv.WindowRect.IsEmpty) or
           ((not AEnv.ClientScreenRectPx.IsEmpty) and (LCurCli <> AEnv.ClientScreenRectPx)) or
           ((not AEnv.OuterWindowRectPx.IsEmpty) and (LCurOut <> AEnv.OuterWindowRectPx)) or
           ((not AEnv.VisibleFrameRectPx.IsEmpty) and (LCurVis <> AEnv.VisibleFrameRectPx)) or
           ((not AEnv.WindowRect.IsEmpty) and (LCurOut <> AEnv.WindowRect)) then Exit(True);
      end;
    end;
  try
    if Supports(FDevice, IDesktopInputDeviceEx, LDevEx) then
    begin
      var LClientRect: TRect;
      if not AEnv.ClientScreenRectPx.IsEmpty then
        LClientRect := AEnv.ClientScreenRectPx
      else
        LClientRect := AEnv.WindowRect;
      Result := LDevEx.MoveAndLeftClickEx(APoint, AControl.HoverSettleMs, LAbortCheck,
        LFrameRoot, LClientRect, ARect, ADispatchState);
    end
    else
    begin
      Result := FDevice.MoveAndLeftClick(APoint, AControl.HoverSettleMs, LAbortCheck);
      if Result = gvOk then
        ADispatchState := gdsDispatched
      else if Result in [gvWindowOccluded, gvUserInterrupted, gvUipiBlocked, gvGeometryOutOfBounds] then
        ADispatchState := gdsNotDispatched
      else
        ADispatchState := gdsDispatchUncertain;
    end;
  except
    on E: Exception do
    begin
      ADispatchState := gdsDispatchUncertain;
      ADispatchErr := 'dispatch exception: ' + E.Message;
      Exit(gvCommitUncertain);
    end;
  end;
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

function TGuiActionEngine.LocateCore(const ARequest: TGuiActionRequest;
  AMode: TGuiLocateMode; const AFrozenLease: IBoundWindowLease; AFrozenSeq: Int64;
  out ABundle: TGuiProfileBundle; out AControl: TGuiControlSpec;
  out AEnv: TGuiEnvFingerprint; out ASnap: TEffectiveActionSnapshot;
  out AHasLease: Boolean; out ALease: TGuiCalibrationLease): TGuiActionResult;

  function EmitFail(const APBundle: PGuiProfileBundle; const AEnvHash: string;
    AVerdict: TGuiGateVerdict; const AMessage: string;
    const APoint: TPoint; const ARect: TRect): TGuiActionResult;
  begin
    if AMode = glmCalibrationProbe then
    begin
      Result := Default(TGuiActionResult);
      Result.Verdict := AVerdict;
      Result.Message := AMessage;
      Result.LocatedPoint := APoint;
      Result.LocatedRect := ARect;
      Result.EnvHash := AEnvHash;
      Result.DispatchState := gdsNotDispatched;
    end
    else
      Result := Fail(ARequest, APBundle, AEnvHash, AVerdict, AMessage, APoint, ARect);
  end;

var
  LMsg: string;
  LVerdict, LEnvVerdict, LOccluded: TGuiGateVerdict;
  LPoint, LOrigin: TPoint;
  LRect, LExpected, LDriftRect: TRect;
  LLocator: ILocatorStrategy;
  LOcrRep: IOcrMatchLabelReporter;
  LSampleRep: ISampleBoundsReporter;
  LEnvHash, LScopeKey, LLuid, LMatchedOcrLabel: string;
  LRawControl: TGuiControlSpec;
  LCalStatus: TGuiCalibrationLoadStatus;
  LTombMaxRev: Int64;
  LClientW, LClientH, LOffX, LOffY, LDx, LDy: Integer;
  LFrameRoot: HWND;
  LScan: TWindowOcclusionScanResult;
  LFound: Boolean;
  LLabel: string;
begin
  ABundle := Default(TGuiProfileBundle);
  AControl := Default(TGuiControlSpec);
  AEnv := Default(TGuiEnvFingerprint);
  ASnap := Default(TEffectiveActionSnapshot);
  AHasLease := False;
  ALease := Default(TGuiCalibrationLease);
  LTombMaxRev := -1;
  LPoint := Point(0, 0);
  LRect := Rect(0, 0, 0, 0);
  if (ARequest.ActionId = '') or (ARequest.ProfileKey = '') or
     (ARequest.ControlKey = '') or (FStore = nil) then
    Exit(EmitFail(nil, '', gvAnchorMismatch, 'invalid action request', LPoint, LRect));
  if AMode = glmCalibrationProbe then
    LVerdict := FStore.VerifyProfileReadOnly(ARequest.ProfileKey, NowUtc, ABundle, LMsg)
  else
    LVerdict := FStore.LoadVerifiedProfile(ARequest.ProfileKey, NowUtc, ABundle, LVerdict, LMsg);
  if LVerdict <> gvOk then
    Exit(EmitFail(nil, '', LVerdict, LMsg, LPoint, LRect));
  if FStore.IsCircuitOpen(ABundle.ProfileKey, ABundle.Generation,
      ARequest.ControlKey, NowUtc) then
    Exit(EmitFail(@ABundle, '', gvCircuitOpen,
      'circuit open for control: ' + ARequest.ControlKey, LPoint, LRect));
  if not ABundle.FindControl(ARequest.ControlKey, LRawControl) then
    Exit(EmitFail(@ABundle, '', gvAnchorMismatch,
      'control not in profile: ' + ARequest.ControlKey, LPoint, LRect));
  AControl := LRawControl;
  LEnvVerdict := CaptureEnv(ABundle, AFrozenLease, AFrozenSeq, AEnv, LMsg);
  if LEnvVerdict <> gvOk then
    Exit(EmitFail(@ABundle, '', LEnvVerdict, LMsg, LPoint, LRect));
  LEnvHash := AEnv.ComputeHash;
  if AEnv.FrameRootHwnd <> 0 then
    LFrameRoot := AEnv.FrameRootHwnd
  else
    LFrameRoot := AEnv.WindowHandle;
  if (AEnv.ProcessExeName <> '') and (ABundle.ProcessExeName <> '') and
     not SameText(AEnv.ProcessExeName, ABundle.ProcessExeName) then
    Exit(EmitFail(@ABundle, LEnvHash, gvWindowSizeOrDpiMismatch,
      'process mismatch: ' + AEnv.ProcessExeName, LPoint, LRect));
  // Load calibration lease after FindControl so size/DPI exemption is strictly per-control.
  if FCalibrationStore <> nil then
  begin
    LLuid := CurrentLogonLuid;
    LScopeKey := MakeCalibrationScopeKey(FConsumerId, ABundle.ProfileKey,
      ABundle.Generation, ARequest.ControlKey, AEnv.ScreenScopeKey);
    LCalStatus := FCalibrationStore.TryLoadActiveLease(
      LScopeKey, LLuid, NowUtc, ALease, LTombMaxRev, LMsg);
    if LCalStatus = clsErrorFailClosed then
      Exit(EmitFail(@ABundle, LEnvHash, gvCalibrationRejected,
        'calibration store fail-closed: ' + LMsg, LPoint, LRect));
    AHasLease := (LCalStatus = clsActive);
  end;
  if not IsSizeOrDpiLeaseExemptionAllowed(ABundle, LRawControl, ALease, AHasLease) then
  begin
    if (((ABundle.ExpectedW > 0) and
         ((AEnv.WindowRect.Right - AEnv.WindowRect.Left) <> ABundle.ExpectedW)) or
        ((ABundle.ExpectedH > 0) and
         ((AEnv.WindowRect.Bottom - AEnv.WindowRect.Top) <> ABundle.ExpectedH))) or
       ((ABundle.DpiScalePct > 0) and (AEnv.DpiScalePct <> ABundle.DpiScalePct)) then
      Exit(EmitFail(@ABundle, LEnvHash, gvWindowSizeOrDpiMismatch,
        'window size or dpi mismatch', LPoint, LRect));
  end;
  if AHasLease then
  begin
    if not AEnv.ClientScreenRectPx.IsEmpty then
    begin
      LClientW := AEnv.ClientScreenRectPx.Width;
      LClientH := AEnv.ClientScreenRectPx.Height;
    end
    else
    begin
      LClientW := AEnv.WindowRect.Width;
      LClientH := AEnv.WindowRect.Height;
    end;
    LVerdict := ApplyCalibrationPrior(ABundle, LRawControl, ALease,
      LClientW, LClientH, AControl, LOffX, LOffY, LMsg);
    if LVerdict <> gvOk then
    begin
      if (AMode = glmProduction) and (FCalibrationStore <> nil) then
        FCalibrationStore.WriteRevocationTombstone(
          ALease.DbInstanceGuid, ALease.LeaseId, ALease.ScopeKey,
          ALease.LeaseRev, LMsg, NowUtc);
      Exit(EmitFail(@ABundle, LEnvHash, gvCalibrationRejected, LMsg, LPoint, LRect));
    end;
  end;
  if (LFrameRoot <> 0) and (AEnv.ForegroundHwnd <> 0) and
     (AEnv.ForegroundHwnd <> LFrameRoot) then
    Exit(EmitFail(@ABundle, LEnvHash, gvWindowOccluded,
      'window not foreground (env snapshot)', LPoint, LRect));
  if (FFocusGuard <> nil) and (LFrameRoot <> 0) then
  begin
    var LFocusState: TWin32FocusState := FFocusGuard.ProbeWindow(LFrameRoot);
    if LFocusState.UipiBlocked then
      Exit(EmitFail(@ABundle, LEnvHash, gvUipiBlocked,
        'uipi blocked by higher-integrity target window', LPoint, LRect));
    if LFocusState.IsHung then
      Exit(EmitFail(@ABundle, LEnvHash, gvWindowOccluded,
        'target window is hung', LPoint, LRect));
  end;
  if FLiveWindowGate then
  begin
    if (LFrameRoot = 0) or not IsWindowVisible(LFrameRoot) or
       IsIconic(LFrameRoot) or
       (GetForegroundWindow <> LFrameRoot) then
      Exit(EmitFail(@ABundle, LEnvHash, gvWindowOccluded,
        'window occluded or not foreground', LPoint, LRect));
  end;
  LOccluded := gvOk;
  if Assigned(FOcclusionProvider) then
    LOccluded := OcclusionVerdict(FOcclusionProvider(ABundle, AEnv), AEnv.WindowRect)
  else if FLiveWindowGate then
  begin
    if (not ScanOcclusionAboveTarget(LFrameRoot, AFrozenLease, LScan)) or
       (LScan.Outcome <> osoClearAboveTarget) then
      LOccluded := gvWindowOccluded;
  end;
  if LOccluded = gvWindowOccluded then
    Exit(EmitFail(@ABundle, LEnvHash, gvWindowOccluded,
      'window occluded or occlusion scan failed closed', LPoint, LRect));
  if ((AMode = glmCalibrationProbe) or AHasLease) and (not AControl.ExpectedRectRel.IsSet) then
    Exit(EmitFail(@ABundle, LEnvHash, gvCalibrationRejected,
      'empty expected_rect_rel forbidden in calibration mode', LPoint, LRect));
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
      Exit(EmitFail(@ABundle, LEnvHash, gvAnchorMismatch,
        'ocr expected text not among expected labels: ' +
        ARequest.OcrExpectedText, LPoint, LRect));
    if (AControl.LocatorKind <> glkVisualMap) or (AControl.VisualMatch <> gvmOcrLabel) then
      Exit(EmitFail(@ABundle, LEnvHash, gvAnchorMismatch,
        'ocr expected text requires visual_map ocr_label locator', LPoint, LRect));
    // Narrow local control copy so LocateByOcrLabel and post-confirm relocate match only the requested label.
    AControl.ExpectedLabels := TArray<string>.Create(ARequest.OcrExpectedText);
  end;
  LLocator := ResolveLocator(ABundle, AControl.LocatorKind);
  if LLocator = nil then
    Exit(EmitFail(@ABundle, LEnvHash, gvAnchorMismatch,
      'no locator strategy for kind', LPoint, LRect));
  LVerdict := LLocator.Locate(ABundle, AControl, AEnv, LPoint, LRect, LMsg);
  if LVerdict <> gvOk then
    Exit(EmitFail(@ABundle, LEnvHash, LVerdict, LMsg, LPoint, LRect));
  LMatchedOcrLabel := '';
  if (ARequest.OcrExpectedText <> '') or
     ((AControl.LocatorKind = glkVisualMap) and (AControl.VisualMatch = gvmOcrLabel)) then
  begin
    if (not Supports(LLocator, IOcrMatchLabelReporter, LOcrRep)) or
       (Trim(LOcrRep.GetLastMatchedOcrLabel) = '') then
      Exit(EmitFail(@ABundle, LEnvHash, gvAnchorMismatch,
        'ocr locator missing verified matched label proof', LPoint, LRect));
    LMatchedOcrLabel := LOcrRep.GetLastMatchedOcrLabel;
    if (ARequest.OcrExpectedText <> '') and
       (NormalizeOcrText(LMatchedOcrLabel) <> NormalizeOcrText(ARequest.OcrExpectedText)) then
      Exit(EmitFail(@ABundle, LEnvHash, gvAnchorMismatch,
        'ocr locator matched label mismatch: ' + ARequest.OcrExpectedText, LPoint, LRect));
  end;
  if Supports(LLocator, ISampleBoundsReporter, LSampleRep) and
     LSampleRep.TryGetSampleBounds(LDriftRect) then
  else
    LDriftRect := LRect;
  if AControl.ExpectedRectRel.IsSet then
  begin
    if (ABundle.GeometryOrigin = ggoClientPhysicalPx) and (not AEnv.ClientScreenRectPx.IsEmpty) then
      LOrigin := AEnv.ClientScreenRectPx.TopLeft
    else
      LOrigin := AEnv.WindowRect.TopLeft;
    LExpected := AControl.ExpectedRectRel.ToRect;
    // Translate into origin-relative coordinates before FloorDiv2 so negative odd origins never drift by 1px.
    // For color_multi, ExpectedRectRel defines the expected sampling-bbox geometry checked within +-LayoutTolerancePx.
    LDx := Integer(FloorDiv2(Int64(LDriftRect.Left - LOrigin.X) + Int64(LDriftRect.Right - LOrigin.X)) -
      FloorDiv2(Int64(LExpected.Left) + Int64(LExpected.Right)));
    LDy := Integer(FloorDiv2(Int64(LDriftRect.Top - LOrigin.Y) + Int64(LDriftRect.Bottom - LOrigin.Y)) -
      FloorDiv2(Int64(LExpected.Top) + Int64(LExpected.Bottom)));
    if (Abs(LDx) > AControl.LayoutTolerancePx) or
       (Abs(LDy) > AControl.LayoutTolerancePx) then
      Exit(EmitFail(@ABundle, LEnvHash, gvLayoutDrifted,
        Format('layout drift dx=%d dy=%d tol=%d', [LDx, LDy,
          AControl.LayoutTolerancePx]), LPoint, LRect));
  end;
  LVerdict := VerifyGuards(ABundle, AControl, AEnv, LMsg);
  if LVerdict <> gvOk then
    Exit(EmitFail(@ABundle, LEnvHash, LVerdict, LMsg, LPoint, LRect));
  ASnap.ConsumerId := FConsumerId;
  ASnap.ActionId := ARequest.ActionId;
  ASnap.SlotKey := ABundle.SlotKey;
  if ABundle.ProfileSha256 = '' then
    Exit(EmitFail(@ABundle, LEnvHash, gvSignatureInvalid,
      'verified profile sha256 missing', LPoint, LRect));
  ASnap.ProfileSha256 := ABundle.ProfileSha256;
  ASnap.ProfileGen := ABundle.Generation;
  ASnap.ControlKey := ARequest.ControlKey;
  ASnap.HasCalibrationLease := AHasLease;
  if AHasLease then
  begin
    ASnap.DbInstanceGuid := ALease.DbInstanceGuid;
    ASnap.LeaseId := ALease.LeaseId;
    ASnap.LeaseRev := ALease.LeaseRev;
    ASnap.LeaseRowSha256 := ALease.RowSha256;
    ASnap.TombstoneMaxRev := LTombMaxRev;
  end;
  ASnap.ScreenScopeKey := AEnv.ScreenScopeKey;
  ASnap.GeometryOrigin := ABundle.GeometryOrigin;
  ASnap.ExpectedRectEffective := AControl.ExpectedRectRel;
  ASnap.GuardSpecSha256 := ComputeGuardSpecSha256(AControl.GuardRois);
  ASnap.ActionMode := GuiActionModeToStr(AControl.WebActionMode);
  if ARequest.UseClipboardPaste then
    ASnap.InputMethod := 'paste'
  else
    ASnap.InputMethod := 'unicode';
  if (ARequest.OcrExpectedText <> '') or
     ((AControl.LocatorKind = glkVisualMap) and (AControl.VisualMatch = gvmOcrLabel)) then
    ASnap.PayloadSha256 := LowerCase(THashSHA2.GetHashString(
      ARequest.Text + '|ocr_req:' + NormalizeOcrText(ARequest.OcrExpectedText) +
      '|ocr_hit:' + NormalizeOcrText(LMatchedOcrLabel)))
  else
    ASnap.PayloadSha256 := LowerCase(THashSHA2.GetHashString(ARequest.Text));
  ASnap.EnvHash := LEnvHash; ASnap.MatchedOcrLabel := LMatchedOcrLabel;
  ASnap.FrameRootHwnd := ResolveEffectiveFrameRoot(AEnv); ASnap.GeometryHwnd := ResolveEffectiveGeometryHwnd(AEnv, AFrozenLease);
  ASnap.MonitorDpiPct := AEnv.MonitorDpiPct; ASnap.OuterWindowRectPx := AEnv.OuterWindowRectPx;
  ASnap.ClientScreenRectPx := AEnv.ClientScreenRectPx; ASnap.VisibleFrameRectPx := AEnv.VisibleFrameRectPx;
  ASnap.ConfirmedLocatedRectPx := LRect; ASnap.ConfirmedClickPointPx := LPoint;
  ASnap.ScopeHashV2 := ComputeScopeHashV2(ASnap);
  // Defer ClearConsecutiveFailures until final execution Succeed (never on locate alone).
  Result := Default(TGuiActionResult);
  Result.Verdict := gvOk;
  Result.LocatedPoint := LPoint;
  Result.LocatedRect := LRect;
  Result.EnvHash := LEnvHash;
  Result.ClickDispatched := False;
  Result.DispatchState := gdsNotDispatched;
end;

function TGuiActionEngine.ExecuteInternal(const ARequest: TGuiActionRequest;
  AExpectRisk: TGuiRiskLevel; AActByControl: Boolean): TGuiActionResult;
var
  LReq: TGuiActionRequest;
  LBundle: TGuiProfileBundle;
  LControl: TGuiControlSpec;
  LEnv, LEnv2: TGuiEnvFingerprint;
  LSnap: TEffectiveActionSnapshot;
  LHasLease: Boolean;
  LLease: TGuiCalibrationLease;
  Llocated: TGuiActionResult;
  LMsg, LEnvHash: string;
  LVerdict: TGuiGateVerdict;
  LDispatchState: TGuiDispatchState;
  LPostHook: TGuiPostVerifyHook;
  LBindable: IDesktopInputTargetBindable;
  LGeoBindable: IDesktopInputGeometryBindable;
  LTextTarget: HWND;
  LBoundLease: IBoundWindowLease;
  LBoundSeq: Int64;
  LDispatchErr, LTextErr: string;
begin
  // Freeze caller-supplied request snapshot and bound lease so callbacks cannot mutate them mid-flight.
  LReq := ARequest;
  LBoundLease := FBoundLease;
  LBoundSeq := FBoundLeaseSwitchSeq;
  LBundle.Templates := nil;
  try
    Llocated := LocateCore(LReq, glmProduction, LBoundLease, LBoundSeq, LBundle, LControl, LEnv,
      LSnap, LHasLease, LLease);
    Result := Llocated;
    if Llocated.Verdict <> gvOk then
      Exit;
    LEnvHash := Llocated.EnvHash;
    if (not SameBoundLease(LBoundLease, FBoundLease)) or (LBoundSeq <> FBoundLeaseSwitchSeq) then
      Exit(Fail(LReq, @LBundle, LEnvHash, gvContextChangedAfterConfirm,
        'bound window lease changed during locate', Llocated.LocatedPoint, Llocated.LocatedRect));
    if (not AActByControl) and (LControl.RiskLevel <> AExpectRisk) then
      Exit(Fail(LReq, @LBundle, LEnvHash, gvAnchorMismatch,
        'risk level mismatch: control is ' + GuiRiskLevelToStr(LControl.RiskLevel),
        Llocated.LocatedPoint, Llocated.LocatedRect));
    if LControl.RiskLevel = grlDestructive then
      Exit(Fail(LReq, @LBundle, LEnvHash, gvHumanConfirmRequired,
        'destructive control requires explicit destructive-action API (none bound)',
        Llocated.LocatedPoint, Llocated.LocatedRect));
    if (FDevice = nil) and not ((LControl.LocatorKind = glkWebDom) and
       (LControl.WebActionMode = gamCdpDomDispatch) and (FWebDomExecutor <> nil)) then
      Exit(Fail(LReq, @LBundle, LEnvHash, gvInputDispatchFailed,
        'no input device bound', Llocated.LocatedPoint, Llocated.LocatedRect));
    if LControl.RiskLevel = grlCommit then
    begin
      if LControl.CommitGuardMode = cgmDryRunStop then
        Exit(Fail(LReq, @LBundle, LEnvHash, gvHumanConfirmRequired,
          'dry run stop: dispatch suppressed', Llocated.LocatedPoint,
          Llocated.LocatedRect));
      if not Assigned(FPostHook) then
        Exit(Fail(LReq, @LBundle, LEnvHash, gvHumanConfirmRequired,
          'post-verify hook required for commit action',
          Llocated.LocatedPoint, Llocated.LocatedRect));
      case LControl.CommitGuardMode of
        cgmScopedToken:
          if not ValidateGrant(LReq, LBundle, LEnvHash, LSnap, LBoundLease, LBoundSeq, NowUtc, LMsg) then
            Exit(Fail(LReq, @LBundle, LEnvHash, gvCommitGrantInvalid, LMsg,
              Llocated.LocatedPoint, Llocated.LocatedRect));
        cgmHumanConfirm:
        begin
          if not Assigned(FConfirmCallback) or
             not FConfirmCallback(LReq, Llocated.LocatedPoint,
               Llocated.LocatedRect) then
            Exit(Fail(LReq, @LBundle, LEnvHash, gvHumanConfirmRequired,
              'human confirm denied or callback missing',
              Llocated.LocatedPoint, Llocated.LocatedRect));
          LVerdict := VerifyPostConfirmAndRelocate(LBundle, LControl, LEnvHash,
            LEnv, LBoundLease, LBoundSeq, LReq.OcrExpectedText, LSnap, LEnv2, LMsg);
          if LVerdict <> gvOk then
            Exit(Fail(LReq, @LBundle, LEnvHash, LVerdict, LMsg,
              Llocated.LocatedPoint, Llocated.LocatedRect));
        end;
      end;
      LPostHook := FPostHook;
      if not Assigned(LPostHook) then
        Exit(Fail(LReq, @LBundle, LEnvHash, gvHumanConfirmRequired,
          'post-verify hook cleared during confirmation',
          Llocated.LocatedPoint, Llocated.LocatedRect));
      if not FStore.TryBeginCommit(LReq.ActionId, LBundle.ProfileKey,
          LReq.ControlKey, LBundle.Generation, LEnvHash, NowUtc) then
        Exit(Fail(LReq, @LBundle, LEnvHash, gvCommitDuplicateBlocked,
          'duplicate or locked commit', Llocated.LocatedPoint,
          Llocated.LocatedRect));
    end
    else
      LPostHook := FPostHook;
    LDispatchErr := '';
    try
      LVerdict := DispatchClickWithTruth(LBundle, LControl, LEnv, LBoundLease, LBoundSeq,
        Llocated.LocatedPoint, Llocated.LocatedRect, LDispatchState, LDispatchErr);
    except
      on E: Exception do
      begin
        LDispatchState := gdsDispatchUncertain;
        LVerdict := gvCommitUncertain;
        LDispatchErr := 'dispatch exception: ' + E.Message;
      end;
    end;
    if LVerdict <> gvOk then
    begin
      if LControl.RiskLevel = grlCommit then
      begin
        if LDispatchState = gdsNotDispatched then
          FStore.MarkCommitAborted(LReq.ActionId, GuiGateVerdictToStr(LVerdict), NowUtc)
        else
          FStore.MarkCommitUncertain(LReq.ActionId, NowUtc);
      end;
      if LDispatchErr <> '' then
        LMsg := LDispatchErr
      else
        LMsg := 'input dispatch failed: ' + GuiGateVerdictToStr(LVerdict);
      Exit(Fail(LReq, @LBundle, LEnvHash, LVerdict, LMsg,
        Llocated.LocatedPoint, Llocated.LocatedRect, LDispatchState, False));
    end;
    Result.ClickDispatched := True;
    if (LReq.Text <> '') and (LControl.RiskLevel <> grlRead) then
    begin
      LTextErr := '';
      LTextTarget := ResolveEffectiveFrameRoot(LEnv);
      // Guard the entire post-click text preparation, lease checks, bind, and send so commit locks never leak.
      try
        if not VerifyFrozenLeaseActive(LBoundLease, LBoundSeq, LVerdict, LTextErr) then
        begin
        end
        else if not VerifyEnvMatchesBoundLease(LBoundLease, LEnv, LTextErr) then
          LVerdict := gvWindowNotFound
        else if FDevice = nil then
          LVerdict := gvInputDispatchFailed
        else if Supports(FDevice, IDesktopInputTargetBindable, LBindable) and (LTextTarget = 0) then
          LVerdict := gvWindowNotFound
        else
        begin
          if Supports(FDevice, IDesktopInputTargetBindable, LBindable) then
          begin
            LBindable.BindTargetWindow(LTextTarget);
            if Supports(FDevice, IDesktopInputGeometryBindable, LGeoBindable) then
              LGeoBindable.BindGeometryWindow(ResolveEffectiveGeometryHwnd(LEnv, LBoundLease));
          end;
          if VerifyFrozenLeaseActive(LBoundLease, LBoundSeq, LVerdict, LTextErr) then
          begin
            if LReq.UseClipboardPaste then
              LVerdict := FDevice.PasteWithGuard(LReq.Text, nil)
            else
              LVerdict := FDevice.SendUnicodeText(LReq.Text);
          end;
        end;
      except
        on E: Exception do
        begin
          LVerdict := gvCommitUncertain;
          LTextErr := 'text input exception: ' + E.Message;
        end;
      end;
      if LVerdict <> gvOk then
      begin
        if LControl.RiskLevel = grlCommit then
          FStore.MarkCommitUncertain(LReq.ActionId, NowUtc);
        if LTextErr = '' then
          LTextErr := 'text input failed: ' + GuiGateVerdictToStr(LVerdict);
        Exit(Fail(LReq, @LBundle, LEnvHash, LVerdict, LTextErr,
          Llocated.LocatedPoint, Llocated.LocatedRect, gdsDispatchUncertain, True));
      end;
    end;
    if (LControl.RiskLevel = grlCommit) and (not Assigned(LPostHook)) then
    begin
      FStore.MarkCommitUncertain(LReq.ActionId, NowUtc);
      Exit(Fail(LReq, @LBundle, LEnvHash, gvCommitUncertain,
        'post-verify hook missing after dispatch',
        Llocated.LocatedPoint, Llocated.LocatedRect, gdsPostVerifyFailedAfterDispatch, True));
    end;
    if Assigned(LPostHook) then
    begin
      try
        LVerdict := LPostHook(LBundle, LControl, LEnv, Llocated.LocatedPoint, LMsg);
      except
        on E: Exception do
        begin
          LVerdict := gvCommitUncertain;
          LMsg := 'post-verify exception: ' + E.Message;
        end;
      end;
      if LVerdict <> gvOk then
      begin
        if LControl.RiskLevel = grlCommit then
          FStore.MarkCommitUncertain(LReq.ActionId, NowUtc);
        Exit(Fail(LReq, @LBundle, LEnvHash, LVerdict, LMsg,
          Llocated.LocatedPoint, Llocated.LocatedRect, gdsPostVerifyFailedAfterDispatch, True));
      end;
    end;
    if LControl.RiskLevel = grlCommit then
    begin
      if not FStore.MarkCommitConfirmed(LReq.ActionId, NowUtc) then
      begin
        FStore.MarkCommitUncertain(LReq.ActionId, NowUtc);
        Exit(Fail(LReq, @LBundle, LEnvHash, gvCommitUncertain,
          'commit outcome uncertain', Llocated.LocatedPoint,
          Llocated.LocatedRect, gdsDispatchUncertain, True));
      end;
    end;
    Result := Succeed(LReq, LBundle, LEnvHash, Llocated.LocatedPoint,
      Llocated.LocatedRect, True, gdsDispatched);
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
  LSnap: TEffectiveActionSnapshot;
  LHasLease: Boolean;
  LLease: TGuiCalibrationLease;
  LBinding: TEhaiContextBinding;
  LBoundLease: IBoundWindowLease;
  LBoundSeq: Int64;
begin
  AFrame := Default(TIcsPreviewEnvFrame);
  LBoundLease := FBoundLease;
  LBoundSeq := FBoundLeaseSwitchSeq;
  LBundle.Templates := nil;
  try
    AResult := LocateCore(ARequest, glmCalibrationProbe, LBoundLease, LBoundSeq, LBundle, LControl, LEnv,
      LSnap, LHasLease, LLease);
    Result := AResult.Verdict = gvOk;
    if not Result then
      Exit;
    if (not SameBoundLease(LBoundLease, FBoundLease)) or (LBoundSeq <> FBoundLeaseSwitchSeq) then
    begin
      AResult.Verdict := gvContextChangedAfterConfirm;
      AResult.Message := 'bound window lease changed during preview';
      Exit(False);
    end;
    LBinding := TEhaiContextBinding.CreateVersioned(
      'desktop',
      ARequest.ActionId,
      LBundle.ProfileKey,
      ARequest.ControlKey,
      LEnv.ProcessExeName,
      'desktop.w4b',
      FormatEhaiScopeSlotV2(EffectiveGrantScopeHash(LSnap.ScopeHashV2, LBoundLease, LBoundSeq)),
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

function TGuiActionEngine.ProbeAndHoverStep(const ARequest: TGuiActionRequest;
  out AFrame: TIcsPreviewEnvFrame; out AResult: TGuiActionResult;
  out AActiveWindowTrackingWarning: Boolean): Boolean;
var
  LBundle: TGuiProfileBundle;
  LControl: TGuiControlSpec;
  LEnv: TGuiEnvFingerprint;
  LSnap: TEffectiveActionSnapshot;
  LHasLease: Boolean;
  LLease: TGuiCalibrationLease;
  LBinding: TEhaiContextBinding;
  LTrackEnabled: BOOL;
  LFrameRoot: HWND;
  LBindable: IDesktopInputTargetBindable;
  LHoverVerdict: TGuiGateVerdict;
  LBoundLease: IBoundWindowLease;
  LBoundSeq: Int64;
  LLeaseErr: string;
begin
  AFrame := Default(TIcsPreviewEnvFrame);
  LBoundLease := FBoundLease;
  LBoundSeq := FBoundLeaseSwitchSeq;
  LTrackEnabled := False;
  SystemParametersInfo(SPI_GETACTIVEWINDOWTRACKING, 0, @LTrackEnabled, 0);
  AActiveWindowTrackingWarning := LTrackEnabled;
  LBundle.Templates := nil;
  try
    AResult := LocateCore(ARequest, glmCalibrationProbe, LBoundLease, LBoundSeq, LBundle, LControl, LEnv,
      LSnap, LHasLease, LLease);
    if AResult.Verdict <> gvOk then
      Exit(False);
    if (not SameBoundLease(LBoundLease, FBoundLease)) or (LBoundSeq <> FBoundLeaseSwitchSeq) then
    begin
      AResult.Verdict := gvContextChangedAfterConfirm;
      AResult.Message := 'bound window lease changed during hover probe';
      Exit(False);
    end;
    LBinding := TEhaiContextBinding.CreateVersioned(
      'desktop',
      ARequest.ActionId,
      LBundle.ProfileKey,
      ARequest.ControlKey,
      LEnv.ProcessExeName,
      'desktop.w4b',
      FormatEhaiScopeSlotV2(EffectiveGrantScopeHash(LSnap.ScopeHashV2, LBoundLease, LBoundSeq)),
      LBundle.Generation);
    AFrame := TIcsPreviewEnvFrame.CreateExploratory(
      LBinding,
      Format('Calibration probe -> %s', [ARequest.ControlKey]),
      Format('profile=%s scope=%s pt=(%d,%d)',
        [LBundle.ProfileKey, Copy(LSnap.ScopeHashV2, 1, 12),
         AResult.LocatedPoint.X, AResult.LocatedPoint.Y]),
      'Read-only hover probe; zero consumer.db writes and zero clicks',
      'control=' + ARequest.ControlKey);
    if FDevice = nil then
    begin
      AResult.Verdict := gvInputDispatchFailed;
      AResult.Message := 'no input device bound for hover probe';
      Exit(False);
    end;
    if LEnv.FrameRootHwnd <> 0 then
      LFrameRoot := LEnv.FrameRootHwnd
    else
      LFrameRoot := LEnv.WindowHandle;
    var LHoverGeo: HWND := ResolveEffectiveGeometryHwnd(LEnv, LBoundLease);
    var LGeoBindable: IDesktopInputGeometryBindable;
    if Supports(FDevice, IDesktopInputTargetBindable, LBindable) then
    begin
      LBindable.BindTargetWindow(LFrameRoot);
      if Supports(FDevice, IDesktopInputGeometryBindable, LGeoBindable) then LGeoBindable.BindGeometryWindow(LHoverGeo);
    end;
    if not VerifyFrozenLeaseActive(LBoundLease, LBoundSeq, LHoverVerdict, LLeaseErr) then begin AResult.Verdict := LHoverVerdict; AResult.Message := LLeaseErr; Exit(False); end;
    if not VerifyEnvMatchesBoundLease(LBoundLease, LEnv, LLeaseErr) then begin AResult.Verdict := gvContextChangedAfterConfirm; AResult.Message := 'bound window geometry changed before hover: ' + LLeaseErr; Exit(False); end;
    if FLiveWindowGate and ((LFrameRoot = 0) or (not IsWindowVisible(LFrameRoot)) or IsIconic(LFrameRoot) or (GetForegroundWindow <> LFrameRoot)) then begin AResult.Verdict := gvWindowOccluded; AResult.Message := 'target lost foreground before hover'; Exit(False); end;
    var LHoverBounds: TRect := LEnv.ClientScreenRectPx; if LHoverBounds.IsEmpty then LHoverBounds := LEnv.WindowRect;
    if (not LHoverBounds.IsEmpty) and (not PtInRect(LHoverBounds, AResult.LocatedPoint)) then begin AResult.Verdict := gvGeometryOutOfBounds; AResult.Message := 'hover point outside current bound geometry'; Exit(False); end;
    if FLiveWindowGate or ((LFrameRoot <> 0) and IsWindow(LFrameRoot)) then
    begin
      var LPrevCtx: DPI_AWARENESS_CONTEXT := SetThreadDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
      var LHitWnd, LHitRoot: HWND;
      try
        LHitWnd := WindowFromPoint(AResult.LocatedPoint); LHitRoot := 0; if LHitWnd <> 0 then LHitRoot := GetAncestor(LHitWnd, GA_ROOT);
      finally if NativeUInt(LPrevCtx) <> 0 then SetThreadDpiAwarenessContext(LPrevCtx); end;
      if (LHitWnd = 0) or (LHitRoot <> LFrameRoot) then begin AResult.Verdict := gvWindowOccluded; AResult.Message := 'hover point hit different top-level window'; Exit(False); end;
      if (LHoverGeo <> 0) and (LHoverGeo <> LFrameRoot) and (LHitWnd <> LHoverGeo) and (not (IsWindow(LHoverGeo) and IsChild(LHoverGeo, LHitWnd))) then
      begin AResult.Verdict := gvWindowOccluded; AResult.Message := 'hover point hit outside bound geometry subtree'; Exit(False); end;
    end;
    LHoverVerdict := FDevice.HoverMove(AResult.LocatedPoint);
    if LHoverVerdict <> gvOk then
    begin
      AResult.Verdict := LHoverVerdict;
      AResult.Message := 'hover probe failed: ' + GuiGateVerdictToStr(LHoverVerdict);
      Exit(False);
    end;
    Result := True;
  finally
    FreeAndNil(LBundle.Templates);
  end;
end;

function TGuiActionEngine.ExecuteDestructive(const ARequest: TGuiActionRequest;
  const AHumanAction: TEhaiInteractionAction): TGuiActionResult;
var
  LReq: TGuiActionRequest;
  LHuman: TEhaiInteractionAction;
  LBundle: TGuiProfileBundle;
  LControl: TGuiControlSpec;
  LEnv, LEnv2: TGuiEnvFingerprint;
  LSnap: TEffectiveActionSnapshot;
  LHasLease: Boolean;
  LLease: TGuiCalibrationLease;
  Llocated: TGuiActionResult;
  LEnvHash, LMsg: string;
  LExpectedBinding: TEhaiContextBinding;
  LVerdict: TGuiGateVerdict;
  LDispatchState: TGuiDispatchState;
  LPostHook: TGuiPostVerifyHook;
  LBoundLease: IBoundWindowLease;
  LBoundSeq: Int64;
  LDispatchErr: string;
begin
  // Freeze caller-supplied request, human-action, and bound lease snapshots so callbacks cannot mutate them.
  LReq := ARequest;
  LHuman := AHumanAction;
  LBoundLease := FBoundLease;
  LBoundSeq := FBoundLeaseSwitchSeq;
  if (LHuman.Source <> esHuman) or (LHuman.MetaAction <> emaChoose) then
    Exit(Fail(LReq, nil, '', gvHumanConfirmRequired,
      'destructive action requires explicit esHuman emaChoose provenance',
      Point(0, 0), Rect(0, 0, 0, 0)));
  if LHuman.Profile in [eipInform, eipProvide] then
    Exit(Fail(LReq, nil, '', gvHumanConfirmRequired,
      'destructive action requires committing profile (Judge/Authorize/Act)',
      Point(0, 0), Rect(0, 0, 0, 0)));
  if (LHuman.Key < 1) or (LHuman.Key > 7) then
    Exit(Fail(LReq, nil, '', gvHumanConfirmRequired,
      'destructive action requires explicit candidate key 1..7',
      Point(0, 0), Rect(0, 0, 0, 0)));
  if Trim(LHuman.Text) = '' then
    Exit(Fail(LReq, nil, '', gvHumanConfirmRequired,
      'destructive action requires non-empty human operator identity',
      Point(0, 0), Rect(0, 0, 0, 0)));
  if not LHuman.TimestampUtc.IsSet then
    Exit(Fail(LReq, nil, '', gvHumanConfirmRequired,
      'destructive action requires explicit human action timestamp',
      Point(0, 0), Rect(0, 0, 0, 0)));
  if (not LHuman.Context.IsValid) or
     (not SameText(Trim(LHuman.Context.ContextTitle), Trim(LReq.ActionId))) or
     (not SameText(Trim(LHuman.Context.StepInfo), Trim(LReq.ProfileKey))) or
     (not SameText(Trim(LHuman.Context.ObservableObjectRef), Trim(LReq.ControlKey))) then
    Exit(Fail(LReq, nil, '', gvHumanConfirmRequired,
      'destructive action context does not match request target',
      Point(0, 0), Rect(0, 0, 0, 0)));

  LBundle.Templates := nil;
  try
    Llocated := LocateCore(LReq, glmProduction, LBoundLease, LBoundSeq, LBundle, LControl, LEnv,
      LSnap, LHasLease, LLease);
    Result := Llocated;
    if Llocated.Verdict <> gvOk then
      Exit;
    LEnvHash := Llocated.EnvHash;
    if (not SameBoundLease(LBoundLease, FBoundLease)) or (LBoundSeq <> FBoundLeaseSwitchSeq) then
      Exit(Fail(LReq, @LBundle, LEnvHash, gvContextChangedAfterConfirm,
        'bound window lease changed during locate',
        Llocated.LocatedPoint, Llocated.LocatedRect));
    LExpectedBinding := TEhaiContextBinding.CreateVersioned(
      'desktop',
      LReq.ActionId,
      LBundle.ProfileKey,
      LReq.ControlKey,
      LEnv.ProcessExeName,
      'desktop.w4b',
      FormatEhaiScopeSlotV2(EffectiveGrantScopeHash(LSnap.ScopeHashV2, LBoundLease, LBoundSeq)),
      LBundle.Generation);
    if EhaiCheckContextDrift(LExpectedBinding, LHuman.Context) then
      Exit(Fail(LReq, @LBundle, LEnvHash, gvContextChangedAfterConfirm,
        'human action context drift detected',
        Llocated.LocatedPoint, Llocated.LocatedRect));
    if LControl.RiskLevel <> grlDestructive then
      Exit(Fail(LReq, @LBundle, LEnvHash, gvAnchorMismatch,
        'control is not destructive: ' + GuiRiskLevelToStr(LControl.RiskLevel),
        Llocated.LocatedPoint, Llocated.LocatedRect));
    if (FDevice = nil) and not ((LControl.LocatorKind = glkWebDom) and
       (LControl.WebActionMode = gamCdpDomDispatch) and (FWebDomExecutor <> nil)) then
      Exit(Fail(LReq, @LBundle, LEnvHash, gvInputDispatchFailed,
        'no input device bound', Llocated.LocatedPoint, Llocated.LocatedRect));
    if not Assigned(FPostHook) then
      Exit(Fail(LReq, @LBundle, LEnvHash, gvHumanConfirmRequired,
        'post-verify hook required for destructive action',
        Llocated.LocatedPoint, Llocated.LocatedRect));
    if not Assigned(FDestructiveConfirmCallback) or
       not FDestructiveConfirmCallback(LReq, Llocated.LocatedPoint, Llocated.LocatedRect) then
      Exit(Fail(LReq, @LBundle, LEnvHash, gvHumanConfirmRequired,
        'destructive confirmation denied or callback missing',
        Llocated.LocatedPoint, Llocated.LocatedRect));
    LVerdict := VerifyPostConfirmAndRelocate(LBundle, LControl, LEnvHash,
      LEnv, LBoundLease, LBoundSeq, LReq.OcrExpectedText, LSnap, LEnv2, LMsg);
    if LVerdict <> gvOk then
      Exit(Fail(LReq, @LBundle, LEnvHash, LVerdict, LMsg,
        Llocated.LocatedPoint, Llocated.LocatedRect));
    LPostHook := FPostHook;
    if not Assigned(LPostHook) then
      Exit(Fail(LReq, @LBundle, LEnvHash, gvHumanConfirmRequired,
        'post-verify hook cleared during destructive confirmation',
        Llocated.LocatedPoint, Llocated.LocatedRect));
    if not FStore.TryBeginCommit(LReq.ActionId, LBundle.ProfileKey,
        LReq.ControlKey, LBundle.Generation, LEnvHash, NowUtc) then
      Exit(Fail(LReq, @LBundle, LEnvHash, gvCommitDuplicateBlocked,
        'duplicate or locked destructive commit',
        Llocated.LocatedPoint, Llocated.LocatedRect));
    LDispatchErr := '';
    try
      LVerdict := DispatchClickWithTruth(LBundle, LControl, LEnv, LBoundLease, LBoundSeq,
        Llocated.LocatedPoint, Llocated.LocatedRect, LDispatchState, LDispatchErr);
    except
      on E: Exception do
      begin
        LDispatchState := gdsDispatchUncertain;
        LVerdict := gvCommitUncertain;
        LDispatchErr := 'dispatch exception: ' + E.Message;
      end;
    end;
    if LVerdict <> gvOk then
    begin
      if LDispatchState = gdsNotDispatched then
        FStore.MarkCommitAborted(LReq.ActionId, GuiGateVerdictToStr(LVerdict), NowUtc)
      else
        FStore.MarkCommitUncertain(LReq.ActionId, NowUtc);
      if LDispatchErr <> '' then
        LMsg := LDispatchErr
      else
        LMsg := 'destructive dispatch failed: ' + GuiGateVerdictToStr(LVerdict);
      Exit(Fail(LReq, @LBundle, LEnvHash, LVerdict, LMsg,
        Llocated.LocatedPoint, Llocated.LocatedRect, LDispatchState, False));
    end;
    if not Assigned(LPostHook) then
    begin
      FStore.MarkCommitUncertain(LReq.ActionId, NowUtc);
      Exit(Fail(LReq, @LBundle, LEnvHash, gvCommitUncertain,
        'post-verify hook missing after destructive dispatch',
        Llocated.LocatedPoint, Llocated.LocatedRect, gdsPostVerifyFailedAfterDispatch, True));
    end;
    try
      LVerdict := LPostHook(LBundle, LControl, LEnv, Llocated.LocatedPoint, LMsg);
    except
      on E: Exception do
      begin
        LVerdict := gvCommitUncertain;
        LMsg := 'post-verify exception: ' + E.Message;
      end;
    end;
    if LVerdict <> gvOk then
    begin
      FStore.MarkCommitUncertain(LReq.ActionId, NowUtc);
      Exit(Fail(LReq, @LBundle, LEnvHash, LVerdict, LMsg,
        Llocated.LocatedPoint, Llocated.LocatedRect, gdsPostVerifyFailedAfterDispatch, True));
    end;
    if not FStore.MarkCommitConfirmed(LReq.ActionId, NowUtc) then
    begin
      FStore.MarkCommitUncertain(LReq.ActionId, NowUtc);
      Exit(Fail(LReq, @LBundle, LEnvHash, gvCommitUncertain,
        'destructive commit outcome uncertain',
        Llocated.LocatedPoint, Llocated.LocatedRect, gdsDispatchUncertain, True));
    end;
    Result := Succeed(LReq, LBundle, LEnvHash, Llocated.LocatedPoint,
      Llocated.LocatedRect, True, gdsDispatched);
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
  LSpec: TWindowSearchSpec;
  LCands: TArray<TWindowTripleIdentity>;
  LBindVerdict: TWindowBindVerdict;
  LId: TWindowTripleIdentity;
  LOuter, LCli, LVis: TRect;
  LScope: TScreenScopeInfo;
  LScopeErr: string;
  LDpi: Cardinal;
begin
  AEnv := Default(TGuiEnvFingerprint);
  AMessage := '';
  if (Trim(ABundle.WindowClass) = '') and (Trim(ABundle.ProcessExeName) = '') then
  begin
    AMessage := 'window class and process name empty';
    Exit(gvWindowNotFound);
  end;
  LSpec := Default(TWindowSearchSpec);
  LSpec.WindowClass := ABundle.WindowClass;
  LSpec.ProcessExeName := ABundle.ProcessExeName;
  LSpec.ClassMatchMode := wcmmExact;
  LSpec.ExcludePid := GetCurrentProcessId;
  LBindVerdict := FindWindowCandidates(LSpec, LCands);
  if LBindVerdict = wbvAmbiguousMultiMatch then
  begin
    AMessage := 'ambiguous multiple matching windows';
    Exit(gvWindowNotFound);
  end;
  if (LBindVerdict <> wbvOk) or (Length(LCands) <> 1) then
  begin
    AMessage := 'window not found';
    Exit(gvWindowNotFound);
  end;
  LId := LCands[0];
  if LId.IsUwpSuspended then
  begin
    AMessage := 'uwp window suspended';
    Exit(gvWindowNotFound);
  end;
  if not CaptureWindowGeometry(LId.Geometry.Hwnd, LId.FrameRoot.Hwnd, LOuter, LCli, LVis, AMessage) then
    Exit(gvDpiAwarenessInvalid);
  AEnv.WindowHandle := LId.FrameRoot.Hwnd; AEnv.FrameRootHwnd := LId.FrameRoot.Hwnd; AEnv.GeometryHwnd := LId.Geometry.Hwnd;
  AEnv.WindowClass := LId.FrameRoot.RealClass; AEnv.WindowRect := LOuter; AEnv.OuterWindowRectPx := LOuter;
  AEnv.ClientScreenRectPx := LCli; AEnv.VisibleFrameRectPx := LVis; AEnv.ScreenOrigin := LCli.TopLeft;
  AEnv.ForegroundHwnd := GetForegroundWindow;
  AEnv.Title := LId.Title;
  AEnv.ProcessExeName := LId.ProcessExeName;
  AEnv.DpiScalePct := 100;
  LDpi := GetDpiForWindow(LId.FrameRoot.Hwnd);
  if LDpi > 0 then
    AEnv.DpiScalePct := LDpi * 100 div 96;
  if CaptureScreenScope(LId.FrameRoot.Hwnd, LScope, LScopeErr) then
  begin
    AEnv.ScreenScopeKey := LScope.ScreenScopeKey;
    AEnv.MonitorDpiPct := LScope.MonitorDpiPct;
  end;
  Result := gvOk;
end;

end.
