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
  DeepBase.Desktop.Actor.Binding,
  DeepBase.Desktop.Actor.Calibration,
  DeepBase.Desktop.Actor.DispatchLedger,
  DeepBase.Desktop.Actor.CandidateProbe,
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

  { 复用 Actor.Binding 中的共享遮挡契约（保既有引用兼容）。 }
  TWindowOcclusionInfo = DeepBase.Desktop.Actor.Binding.TWindowOcclusionInfo;
  TGuiOcclusionProvider = DeepBase.Desktop.Actor.Binding.TGuiOcclusionProvider;

  TEnumWindowsProc = function(Wnd: HWND; LParam: LPARAM): BOOL stdcall;

  { 桌面操作引擎：定位→校验→执行→复核管线。 }
  TGuiActionEngine = class
private
  FStore: TGuiProfileStore;
  FCalibrationStore: TGuiCalibrationStore;
  FDispatchLedger: TCuDispatchLedger;
  FCancellationGuard: TUnifiedCancellationGuard;
  FConsumerId: string;
  FBoundLease: IBoundWindowLease;
  FBoundLeaseSwitchSeq: Int64;
  FLogonLuidProvider: TFunc<string>;
  FCurrentUserSidProvider: TFunc<string>;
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
  function CurrentUserSid: string;
  function CircuitThreshold(AVerdict: TGuiGateVerdict): Integer;
  function TryBuildIntentKey(const AReq: TGuiActionRequest;
    const ABundle: TGuiProfileBundle; out AIntent: TDispatchIntentKey;
    out AEvidence: TDispatchEvidence; const AEnvHash: string): Boolean;
  function RecordHighRiskDriftPending(const AReq: TGuiActionRequest;
    const ABundle: TGuiProfileBundle; const AControl: TGuiControlSpec;
    const AEnvHash, AReason: string): Boolean;
  function EvaluateCancellation(out AVerdict: TGuiGateVerdict;
    out AReason: string): Boolean;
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
    AClickDispatched: Boolean = False;
    ADriftDiagnose: TGuiDriftDiagnose = gddNone): TGuiActionResult;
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
  procedure SetDispatchLedger(ALedger: TCuDispatchLedger);
  procedure SetCancellationGuard(AGuard: TUnifiedCancellationGuard);
  procedure SetCurrentUserSidProvider(const AProvider: TFunc<string>);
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
begin Result := OcclusionVerdictCore(AInfos, ATargetRect); end;

function GatherWindowOcclusion(AHandle: HWND;
  const ATargetRect: TRect): TArray<TWindowOcclusionInfo>;
begin Result := GatherWindowOcclusionCore(AHandle, ATargetRect); end;

function TGuiActionEngine.NowUtc: TDateTime;
begin
  if Assigned(FClock) then Result := FClock()
  else Result := TTimeZone.Local.ToUniversalTime(Now);
end;

function TGuiActionEngine.CurrentLogonLuid: string;
begin
  if Assigned(FLogonLuidProvider) then Result := FLogonLuidProvider()
  else Result := GetNormalizedLogonLuidHex;
end;

function TGuiActionEngine.CurrentUserSid: string;
begin
  if Assigned(FCurrentUserSidProvider) then Result := FCurrentUserSidProvider()
  else Result := GetCurrentLogonUserSidString;
end;

function TGuiActionEngine.EvaluateCancellation(out AVerdict: TGuiGateVerdict;
  out AReason: string): Boolean;
var LEmerg: Boolean;
begin
  AVerdict := gvOk; AReason := ''; Result := False;
  if (FCancellationGuard <> nil) and FCancellationGuard.IsCancelled(AReason, LEmerg) then
  begin
    if LEmerg then AVerdict := gvEmergencyStopTriggered else AVerdict := gvUserInterrupted;
    Result := True;
  end;
end;

function TGuiActionEngine.TryBuildIntentKey(const AReq: TGuiActionRequest;
  const ABundle: TGuiProfileBundle; out AIntent: TDispatchIntentKey;
  out AEvidence: TDispatchEvidence; const AEnvHash: string): Boolean;
var LRel: TReleaseBinding; LObj: TJSONObject;
begin
  AIntent := Default(TDispatchIntentKey); AEvidence := Default(TDispatchEvidence);
  if AReq.HasIntentKey then
  begin
    AIntent.Domain := AReq.IntentDomain; AIntent.TenantOrAccount := AReq.IntentTenantOrAccount;
    AIntent.EntityId := AReq.IntentEntityId; AIntent.ActionVerb := AReq.IntentActionVerb;
    AIntent.IntentInstanceId := AReq.IntentInstanceId;
  end
  else
  begin
    AIntent.Domain := 'desktop_actor'; AIntent.TenantOrAccount := FConsumerId;
    LObj := TJSONObject.Create;
    try
      LObj.AddPair('control_key', AReq.ControlKey);
      LObj.AddPair('profile_key', ABundle.ProfileKey);
      AIntent.EntityId := ComputeJcsObjectSha256(LObj);
    finally LObj.Free; end;
    AIntent.ActionVerb := 'dispatch'; AIntent.IntentInstanceId := AReq.ActionId;
  end;
  LRel := Default(TReleaseBinding);
  LRel.PublisherNs := ABundle.EffectivePublisherNs; LRel.SlotKey := ABundle.SlotKey;
  LRel.ProfileKey := ABundle.ProfileKey; LRel.ProfileGen := ABundle.Generation;
  LRel.ProfileSha256 := ABundle.ProfileSha256;
  if AReq.BindingGen > 0 then LRel.BindingGen := AReq.BindingGen else LRel.BindingGen := 1;
  LRel.TrustTier := ABundle.TrustTier;
  AEvidence.BindingSha256 := LRel.CanonicalSha256; AEvidence.StepKey := AReq.ControlKey;
  LObj := TJSONObject.Create;
  try
    LObj.AddPair('ocr_expected_text', AReq.OcrExpectedText);
    LObj.AddPair('text', AReq.Text);
    LObj.AddPair('use_clipboard_paste', TJSONBool.Create(AReq.UseClipboardPaste));
    AEvidence.PayloadSha256 := ComputeJcsObjectSha256(LObj);
  finally LObj.Free; end;
  AEvidence.PublisherNs := ABundle.EffectivePublisherNs; AEvidence.SlotKey := ABundle.SlotKey;
  AEvidence.ProfileKey := ABundle.ProfileKey; AEvidence.ProfileGen := ABundle.Generation;
  AEvidence.ProfileSha256 := ABundle.ProfileSha256; AEvidence.EnvHash := AEnvHash;
  Result := AIntent.IsValid;
end;

function TGuiActionEngine.RecordHighRiskDriftPending(const AReq: TGuiActionRequest;
  const ABundle: TGuiProfileBundle; const AControl: TGuiControlSpec;
  const AEnvHash, AReason: string): Boolean;
var LIntent: TDispatchIntentKey; LEv: TDispatchEvidence; LRec: TDispatchRecord; LErr: string;
begin
  Result := False;
  if (FDispatchLedger = nil) or (not (AControl.RiskLevel in [grlCommit, grlDestructive])) then Exit;
  if TryBuildIntentKey(AReq, ABundle, LIntent, LEv, AEnvHash) then
    Result := FDispatchLedger.TryEnterHumanPending(LIntent, LEv, '', 0, AReason, NowUtc, LRec, LErr);
end;

constructor TGuiActionEngine.Create(AStore: TGuiProfileStore;
  const ADevice: IDesktopInputDevice);
begin
  inherited Create;
  FStore := AStore;
  FCalibrationStore := nil;
  FDispatchLedger := nil;
  FCancellationGuard := nil;
  FConsumerId := 'default';
  FBoundLease := nil;
  FBoundLeaseSwitchSeq := 0;
  FLogonLuidProvider := nil;
  FCurrentUserSidProvider := nil;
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
  FCurrentUserSidProvider := nil;
  FDispatchLedger := nil;
  FCancellationGuard := nil;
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

procedure TGuiActionEngine.SetDispatchLedger(ALedger: TCuDispatchLedger);
begin FDispatchLedger := ALedger; end;

procedure TGuiActionEngine.SetCancellationGuard(AGuard: TUnifiedCancellationGuard);
begin FCancellationGuard := AGuard; end;

procedure TGuiActionEngine.SetCurrentUserSidProvider(const AProvider: TFunc<string>);
begin FCurrentUserSidProvider := AProvider; end;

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
  ADispatchState: TGuiDispatchState; AClickDispatched: Boolean;
  ADriftDiagnose: TGuiDriftDiagnose): TGuiActionResult;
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
  Result.DriftDiagnose := ADriftDiagnose;
  if (ABundle <> nil) and (FStore <> nil) then
  begin
    LThreshold := CircuitThreshold(AVerdict);
    FStore.RecordGateFailure(ABundle.ProfileKey, ARequest.ControlKey,
      ABundle.Generation, LThreshold > 0, LThreshold, NowUtc, ABundle.SlotKey);
    FStore.RecordAudit(ARequest.ActionId, ABundle.ProfileKey,
      ARequest.ControlKey, GuiGateVerdictToStr(AVerdict), AEnvHash, NowUtc,
      ABundle.EffectivePublisherNs, ABundle.SlotKey, ABundle.Generation,
      ABundle.ProfileSha256, ARequest.BindingGen);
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
  Result.DriftDiagnose := gddNone;
  if FStore <> nil then
  begin
    FStore.ClearConsecutiveFailures(ABundle.ProfileKey, ARequest.ControlKey,
      ABundle.Generation, ABundle.SlotKey);
    FStore.RecordAudit(ARequest.ActionId, ABundle.ProfileKey,
      ARequest.ControlKey, GuiGateVerdictToStr(gvOk), AEnvHash, NowUtc,
      ABundle.EffectivePublisherNs, ABundle.SlotKey, ABundle.Generation,
      ABundle.ProfileSha256, ARequest.BindingGen);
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
  LCheckVerdict, LCancelV: TGuiGateVerdict;
begin
  ADispatchState := gdsNotDispatched; ADispatchErr := '';
  if EvaluateCancellation(LCancelV, ADispatchErr) then Exit(LCancelV);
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
      LAbortV, LCancelV: TGuiGateVerdict;
      LCheckErr: string;
      LScan: TWindowOcclusionScanResult;
    begin
      Result := False;
      if EvaluateCancellation(LCancelV, LCheckErr) then Exit(True);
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
      else if Result in [gvWindowOccluded, gvUserInterrupted, gvEmergencyStopTriggered, gvUipiBlocked, gvGeometryOutOfBounds] then
        ADispatchState := gdsNotDispatched
      else
        ADispatchState := gdsDispatchUncertain;
    end;
    if (Result <> gvOk) and (ADispatchState = gdsNotDispatched) and EvaluateCancellation(LCancelV, ADispatchErr) then
      Result := LCancelV;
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
    const APoint: TPoint; const ARect: TRect;
    ADriftDiagnose: TGuiDriftDiagnose = gddNone): TGuiActionResult;
  begin
    if AMode = glmCalibrationProbe then
    begin
      Result := Default(TGuiActionResult);
      Result.Verdict := AVerdict; Result.Message := AMessage;
      Result.LocatedPoint := APoint; Result.LocatedRect := ARect;
      Result.EnvHash := AEnvHash; Result.DispatchState := gdsNotDispatched;
      Result.DriftDiagnose := ADriftDiagnose;
    end
    else
      Result := Fail(ARequest, APBundle, AEnvHash, AVerdict, AMessage, APoint, ARect,
        gdsNotDispatched, False, ADriftDiagnose);
  end;

var
  LMsg, LDriftMsg: string;
  LVerdict, LEnvVerdict, LOccluded, LDriftVerdict: TGuiGateVerdict;
  LDriftDiag: TGuiDriftDiagnose;
  LRelBinding: TReleaseBinding;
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
  LPayObj: TJSONObject;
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
    Exit(EmitFail(nil, '', gvAnchorMismatch, 'invalid action request', LPoint, LRect, gddAnchorMissing));
  LRelBinding := Default(TReleaseBinding);
  if ARequest.HasReleaseBinding then
  begin
    LRelBinding.PublisherNs := ARequest.PublisherNs;
    LRelBinding.SlotKey := ARequest.SlotKey;
    LRelBinding.ProfileKey := ARequest.ProfileKey;
    LRelBinding.ProfileGen := ARequest.ExpectedProfileGen;
    LRelBinding.ProfileSha256 := ARequest.ExpectedProfileSha256;
    LRelBinding.BindingGen := ARequest.BindingGen;
    LRelBinding.TrustTier := ARequest.ExpectedTrustTier;
    if AMode = glmCalibrationProbe then
      LVerdict := FStore.VerifyProfileByBindingReadOnly(LRelBinding, NowUtc, ABundle, LMsg)
    else
      LVerdict := FStore.LoadVerifiedProfileByBinding(LRelBinding, NowUtc, ABundle, LVerdict, LMsg);
  end
  else if AMode = glmCalibrationProbe then
    LVerdict := FStore.VerifyProfileReadOnly(ARequest.ProfileKey, NowUtc, ABundle, LMsg)
  else
    LVerdict := FStore.LoadVerifiedProfile(ARequest.ProfileKey, NowUtc, ABundle, LVerdict, LMsg);
  if LVerdict <> gvOk then
    Exit(EmitFail(nil, '', LVerdict, LMsg, LPoint, LRect));
  if FStore.IsCircuitOpen(ABundle.ProfileKey, ABundle.Generation,
      ARequest.ControlKey, NowUtc, ABundle.SlotKey) then
    Exit(EmitFail(@ABundle, '', gvCircuitOpen,
      'circuit open for control: ' + ARequest.ControlKey, LPoint, LRect));
  if not ABundle.FindControl(ARequest.ControlKey, LRawControl) then
    Exit(EmitFail(@ABundle, '', gvAnchorMismatch,
      'control not in profile: ' + ARequest.ControlKey, LPoint, LRect, gddAnchorMissing));
  AControl := LRawControl;
  LEnvVerdict := CaptureEnv(ABundle, AFrozenLease, AFrozenSeq, AEnv, LMsg);
  if LEnvVerdict <> gvOk then
    Exit(EmitFail(@ABundle, '', LEnvVerdict, LMsg, LPoint, LRect));
  LEnvHash := AEnv.ComputeHash;
  LFrameRoot := ResolveEffectiveFrameRoot(AEnv);
  if not DiagnoseEnvDrift(ABundle, AEnv, True, LDriftDiag, LDriftVerdict, LDriftMsg) then
    Exit(EmitFail(@ABundle, LEnvHash, LDriftVerdict, LDriftMsg, LPoint, LRect, LDriftDiag));
  // Load calibration lease after FindControl so size/DPI exemption is strictly per-control.
  if FCalibrationStore <> nil then
  begin
    LLuid := CurrentLogonLuid;
    if ARequest.HasReleaseBinding then
      LScopeKey := MakeCalibrationScopeKeyEx(FConsumerId, ABundle.EffectivePublisherNs,
        ABundle.SlotKey, ABundle.ProfileKey, ABundle.Generation, ABundle.ProfileSha256,
        ARequest.ControlKey, AEnv.ScreenScopeKey)
    else
      LScopeKey := MakeCalibrationScopeKey(FConsumerId, ABundle.ProfileKey,
        ABundle.Generation, ARequest.ControlKey, AEnv.ScreenScopeKey);
    LCalStatus := FCalibrationStore.TryLoadActiveLease(
      LScopeKey, LLuid, NowUtc, ALease, LTombMaxRev, LMsg);
    if LCalStatus = clsErrorFailClosed then
      Exit(EmitFail(@ABundle, LEnvHash, gvCalibrationRejected,
        'calibration store fail-closed: ' + LMsg, LPoint, LRect));
    AHasLease := (LCalStatus = clsActive);
  end;
  if not DiagnoseEnvDrift(ABundle, AEnv,
      IsSizeOrDpiLeaseExemptionAllowed(ABundle, LRawControl, ALease, AHasLease),
      LDriftDiag, LDriftVerdict, LDriftMsg) then
    Exit(EmitFail(@ABundle, LEnvHash, LDriftVerdict, LDriftMsg, LPoint, LRect, LDriftDiag));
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
  begin
    if LVerdict in [gvAnchorMismatch, gvAnchorAmbiguous] then
      Exit(EmitFail(@ABundle, LEnvHash, LVerdict, LMsg, LPoint, LRect, gddAnchorMissing));
    Exit(EmitFail(@ABundle, LEnvHash, LVerdict, LMsg, LPoint, LRect));
  end;
  LMatchedOcrLabel := '';
  if (ARequest.OcrExpectedText <> '') or
     ((AControl.LocatorKind = glkVisualMap) and (AControl.VisualMatch = gvmOcrLabel)) then
  begin
    if (not Supports(LLocator, IOcrMatchLabelReporter, LOcrRep)) or
       (Trim(LOcrRep.GetLastMatchedOcrLabel) = '') then
      Exit(EmitFail(@ABundle, LEnvHash, gvAnchorMismatch,
        'ocr locator missing verified matched label proof', LPoint, LRect, gddGuardOrSemanticChanged));
    LMatchedOcrLabel := LOcrRep.GetLastMatchedOcrLabel;
    if (ARequest.OcrExpectedText <> '') and
       (NormalizeOcrText(LMatchedOcrLabel) <> NormalizeOcrText(ARequest.OcrExpectedText)) then
      Exit(EmitFail(@ABundle, LEnvHash, gvAnchorMismatch,
        'ocr locator matched label mismatch: ' + ARequest.OcrExpectedText, LPoint, LRect, gddGuardOrSemanticChanged));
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
    LDx := Integer(FloorDiv2(Int64(LDriftRect.Left - LOrigin.X) + Int64(LDriftRect.Right - LOrigin.X)) -
      FloorDiv2(Int64(LExpected.Left) + Int64(LExpected.Right)));
    LDy := Integer(FloorDiv2(Int64(LDriftRect.Top - LOrigin.Y) + Int64(LDriftRect.Bottom - LOrigin.Y)) -
      FloorDiv2(Int64(LExpected.Top) + Int64(LExpected.Bottom)));
    if (Abs(LDx) > AControl.LayoutTolerancePx) or
       (Abs(LDy) > AControl.LayoutTolerancePx) then
      Exit(EmitFail(@ABundle, LEnvHash, gvLayoutDrifted,
        Format('layout drift dx=%d dy=%d tol=%d', [LDx, LDy,
          AControl.LayoutTolerancePx]), LPoint, LRect, gddLayoutShifted));
  end;
  LVerdict := VerifyGuards(ABundle, AControl, AEnv, LMsg);
  if LVerdict <> gvOk then
  begin
    if LVerdict = gvGuardRoiCorrupted then
      Exit(EmitFail(@ABundle, LEnvHash, LVerdict, LMsg, LPoint, LRect, gddGuardOrSemanticChanged));
    Exit(EmitFail(@ABundle, LEnvHash, LVerdict, LMsg, LPoint, LRect));
  end;
  ASnap.ConsumerId := FConsumerId; ASnap.ActionId := ARequest.ActionId;
  ASnap.PublisherNs := ABundle.EffectivePublisherNs; ASnap.SlotKey := ABundle.SlotKey;
  ASnap.ProfileKey := ABundle.ProfileKey; ASnap.BindingGen := ARequest.BindingGen;
  if ARequest.HasReleaseBinding then ASnap.ReleaseBindingSha256 := LRelBinding.CanonicalSha256;
  if ABundle.ProfileSha256 = '' then
    Exit(EmitFail(@ABundle, LEnvHash, gvSignatureInvalid,
      'verified profile sha256 missing', LPoint, LRect));
  ASnap.ProfileSha256 := ABundle.ProfileSha256; ASnap.ProfileGen := ABundle.Generation;
  ASnap.ControlKey := ARequest.ControlKey; ASnap.HasCalibrationLease := AHasLease;
  if AHasLease then
  begin
    ASnap.DbInstanceGuid := ALease.DbInstanceGuid; ASnap.LeaseId := ALease.LeaseId;
    ASnap.LeaseRev := ALease.LeaseRev; ASnap.LeaseRowSha256 := ALease.RowSha256;
    ASnap.TombstoneMaxRev := LTombMaxRev;
  end;
  ASnap.ScreenScopeKey := AEnv.ScreenScopeKey; ASnap.GeometryOrigin := ABundle.GeometryOrigin;
  ASnap.ExpectedRectEffective := AControl.ExpectedRectRel;
  ASnap.GuardSpecSha256 := ComputeGuardSpecSha256(AControl.GuardRois);
  ASnap.ActionMode := GuiActionModeToStr(AControl.WebActionMode);
  if ARequest.UseClipboardPaste then ASnap.InputMethod := 'paste' else ASnap.InputMethod := 'unicode';
  LPayObj := TJSONObject.Create;
  try
    LPayObj.AddPair('text', ARequest.Text);
    if (ARequest.OcrExpectedText <> '') or
       ((AControl.LocatorKind = glkVisualMap) and (AControl.VisualMatch = gvmOcrLabel)) then
    begin
      LPayObj.AddPair('matched_ocr_label', NormalizeOcrText(LMatchedOcrLabel));
      LPayObj.AddPair('ocr_expected_text', NormalizeOcrText(ARequest.OcrExpectedText));
    end;
    ASnap.PayloadSha256 := ComputeJcsObjectSha256(LPayObj);
  finally LPayObj.Free; end;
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
  LVerdict, LRevVerdict, LCancelV, LSelfVerdict: TGuiGateVerdict;
  LRevMode: TRevocationSnapshotMode;
  LSelfPol: TUserSelfPolicyRecord;
  LNeedsPopup, LLedgerAcquired, LIsHighRisk: Boolean;
  LIntent: TDispatchIntentKey;
  LEvidence: TDispatchEvidence;
  LDispRec: TDispatchRecord;
  LAcqRes: TDispatchAcquireResult;
  LDispErr, LSelfErr, LPolErr: string;
  LDispatchState: TGuiDispatchState;
  LPostHook: TGuiPostVerifyHook;
  LBindable: IDesktopInputTargetBindable;
  LGeoBindable: IDesktopInputGeometryBindable;
  LTextTarget: HWND;
  LBoundLease: IBoundWindowLease;
  LBoundSeq: Int64;
  LDispatchErr, LTextErr: string;
begin
  LReq := ARequest; LBoundLease := FBoundLease; LBoundSeq := FBoundLeaseSwitchSeq;
  LBundle.Templates := nil; LLedgerAcquired := False; LDispRec := Default(TDispatchRecord);
  try
    Llocated := LocateCore(LReq, glmProduction, LBoundLease, LBoundSeq, LBundle, LControl, LEnv,
      LSnap, LHasLease, LLease);
    Result := Llocated;
    if Llocated.Verdict <> gvOk then
    begin
      if (LControl.RiskLevel in [grlCommit, grlDestructive]) and
         (Llocated.DriftDiagnose in [gddProcessMismatch, gddDpiMismatch, gddSizeMismatch,
           gddAnchorMissing, gddLayoutShifted, gddGuardOrSemanticChanged]) then
        RecordHighRiskDriftPending(LReq, LBundle, LControl, Llocated.EnvHash, Llocated.Message);
      Exit;
    end;
    LEnvHash := Llocated.EnvHash;
    if (not SameBoundLease(LBoundLease, FBoundLease)) or (LBoundSeq <> FBoundLeaseSwitchSeq) then
      Exit(Fail(LReq, @LBundle, LEnvHash, gvContextChangedAfterConfirm,
        'bound window lease changed during locate', Llocated.LocatedPoint, Llocated.LocatedRect));
    LRevVerdict := FStore.EvaluateActiveRevocationWindow(LBundle.TrustTier, NowUtc, LRevMode, LMsg);
    if (LRevVerdict <> gvOk) or (LRevMode = rsmOfflineDegradedPreviewOnly) then
      Exit(Fail(LReq, @LBundle, LEnvHash, LRevVerdict, LMsg, Llocated.LocatedPoint, Llocated.LocatedRect));
    if EvaluateCancellation(LCancelV, LMsg) then
      Exit(Fail(LReq, @LBundle, LEnvHash, LCancelV, LMsg, Llocated.LocatedPoint, Llocated.LocatedRect));
    if (not AActByControl) and (LControl.RiskLevel <> AExpectRisk) then
      Exit(Fail(LReq, @LBundle, LEnvHash, gvAnchorMismatch,
        'risk level mismatch: control is ' + GuiRiskLevelToStr(LControl.RiskLevel),
        Llocated.LocatedPoint, Llocated.LocatedRect));
    LNeedsPopup := True; LSelfVerdict := gvOk;
    if LBundle.TrustTier = gttUserSelf then
    begin
      if not FStore.LoadUserSelfPolicy(LBundle.SlotKey, LSelfPol, LPolErr) then
        if (LBundle.EffectivePublisherNs = '') or (not FStore.LoadUserSelfPolicy(LBundle.EffectivePublisherNs, LSelfPol, LPolErr)) then
          LSelfPol := Default(TUserSelfPolicyRecord);
      LSelfVerdict := EvaluateUserSelfExecutionGate(LBundle, LControl, LSelfPol, CurrentUserSid, LNeedsPopup, LSelfErr);
    end;
    if (LControl.RiskLevel = grlDestructive) and
       not (AActByControl and (LBundle.TrustTier = gttUserSelf) and (LSelfVerdict = gvOk) and (not LNeedsPopup)) then
      Exit(Fail(LReq, @LBundle, LEnvHash, gvHumanConfirmRequired,
        'destructive control requires explicit destructive-action API (none bound)',
        Llocated.LocatedPoint, Llocated.LocatedRect));
    if (FDevice = nil) and not ((LControl.LocatorKind = glkWebDom) and
       (LControl.WebActionMode = gamCdpDomDispatch) and (FWebDomExecutor <> nil)) then
      Exit(Fail(LReq, @LBundle, LEnvHash, gvInputDispatchFailed,
        'no input device bound', Llocated.LocatedPoint, Llocated.LocatedRect));
    LIsHighRisk := LControl.RiskLevel in [grlCommit, grlDestructive];
    if LIsHighRisk then
    begin
      if (LBundle.TrustTier = gttUserSelf) and (LSelfVerdict <> gvOk) then
        Exit(Fail(LReq, @LBundle, LEnvHash, LSelfVerdict, LSelfErr,
          Llocated.LocatedPoint, Llocated.LocatedRect));
      if LControl.CommitGuardMode = cgmDryRunStop then
        Exit(Fail(LReq, @LBundle, LEnvHash, gvHumanConfirmRequired,
          'dry run stop: dispatch suppressed', Llocated.LocatedPoint, Llocated.LocatedRect));
      if not Assigned(FPostHook) then
        Exit(Fail(LReq, @LBundle, LEnvHash, gvHumanConfirmRequired,
          'post-verify hook required for commit action', Llocated.LocatedPoint, Llocated.LocatedRect));
      if (LBundle.TrustTier = gttUserSelf) and (not LNeedsPopup) then
      begin
        if (LControl.CommitGuardMode = cgmScopedToken) and LReq.HasGrant and
           (not ValidateGrant(LReq, LBundle, LEnvHash, LSnap, LBoundLease, LBoundSeq, NowUtc, LMsg)) then
          Exit(Fail(LReq, @LBundle, LEnvHash, gvCommitGrantInvalid, LMsg,
            Llocated.LocatedPoint, Llocated.LocatedRect));
      end
      else
      begin
        if (LControl.CommitGuardMode = cgmScopedToken) and
           (not ValidateGrant(LReq, LBundle, LEnvHash, LSnap, LBoundLease, LBoundSeq, NowUtc, LMsg)) then
          Exit(Fail(LReq, @LBundle, LEnvHash, gvCommitGrantInvalid, LMsg,
            Llocated.LocatedPoint, Llocated.LocatedRect));
        if (LControl.CommitGuardMode = cgmHumanConfirm) or
           ((LBundle.TrustTier = gttUserSelf) and (LControl.CommitGuardMode = cgmScopedToken)) then
        begin
          if (not Assigned(FConfirmCallback)) or
             (not FConfirmCallback(LReq, Llocated.LocatedPoint, Llocated.LocatedRect)) then
            Exit(Fail(LReq, @LBundle, LEnvHash, gvHumanConfirmRequired,
              'human confirm denied or callback missing', Llocated.LocatedPoint, Llocated.LocatedRect));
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
          'post-verify hook cleared during confirmation', Llocated.LocatedPoint, Llocated.LocatedRect));
      if FDispatchLedger <> nil then
      begin
        if not TryBuildIntentKey(LReq, LBundle, LIntent, LEvidence, LEnvHash) then
          Exit(Fail(LReq, @LBundle, LEnvHash, gvCommitDuplicateBlocked, 'invalid dispatch intent key',
            Llocated.LocatedPoint, Llocated.LocatedRect));
        LAcqRes := FDispatchLedger.TryAcquireDispatch(LIntent, LEvidence, 30, NowUtc, LDispRec, LDispErr);
        if LAcqRes <> dlrAcquired then
        begin
          if LAcqRes = dlrUncertainBlocked then LVerdict := gvCommitUncertain
          else if LAcqRes = dlrHumanPendingBlocked then LVerdict := gvHumanHandoffRequired
          else LVerdict := gvCommitDuplicateBlocked;
          Exit(Fail(LReq, @LBundle, LEnvHash, LVerdict, LDispErr,
            Llocated.LocatedPoint, Llocated.LocatedRect));
        end;
        LLedgerAcquired := True;
      end;
      if not FStore.TryBeginCommit(LReq.ActionId, LBundle.ProfileKey,
          LReq.ControlKey, LBundle.Generation, LEnvHash, NowUtc) then
      begin
        if LLedgerAcquired then
          FDispatchLedger.TryMarkAborted(LDispRec.IntentKeySha256, LDispRec.OwnerToken,
            LDispRec.FencingEpoch, 'commit_lock_busy', NowUtc, LDispErr);
        Exit(Fail(LReq, @LBundle, LEnvHash, gvCommitDuplicateBlocked,
          'duplicate or locked commit', Llocated.LocatedPoint, Llocated.LocatedRect));
      end;
    end
    else
      LPostHook := FPostHook;
    LDispatchErr := '';
    try
      LVerdict := DispatchClickWithTruth(LBundle, LControl, LEnv, LBoundLease, LBoundSeq,
        Llocated.LocatedPoint, Llocated.LocatedRect, LDispatchState, LDispatchErr);
    except
      on E: Exception do
      begin LDispatchState := gdsDispatchUncertain; LVerdict := gvCommitUncertain; LDispatchErr := 'dispatch exception: ' + E.Message; end;
    end;
    if LVerdict <> gvOk then
    begin
      if LIsHighRisk then
      begin
        if LDispatchState = gdsNotDispatched then
        begin
          FStore.MarkCommitAborted(LReq.ActionId, GuiGateVerdictToStr(LVerdict), NowUtc);
          if LLedgerAcquired then
            FDispatchLedger.TryMarkAborted(LDispRec.IntentKeySha256, LDispRec.OwnerToken,
              LDispRec.FencingEpoch, GuiGateVerdictToStr(LVerdict), NowUtc, LDispErr);
        end
        else
        begin
          FStore.MarkCommitUncertain(LReq.ActionId, NowUtc);
          if LLedgerAcquired then
            FDispatchLedger.TryMarkUncertain(LDispRec.IntentKeySha256, LDispRec.OwnerToken,
              LDispRec.FencingEpoch, GuiGateVerdictToStr(LVerdict), NowUtc, LDispErr);
        end;
      end;
      if LDispatchErr <> '' then LMsg := LDispatchErr else LMsg := 'input dispatch failed: ' + GuiGateVerdictToStr(LVerdict);
      Exit(Fail(LReq, @LBundle, LEnvHash, LVerdict, LMsg,
        Llocated.LocatedPoint, Llocated.LocatedRect, LDispatchState, False));
    end;
    Result.ClickDispatched := True;
    if (LReq.Text <> '') and (LControl.RiskLevel <> grlRead) then
    begin
      LTextErr := ''; LTextTarget := ResolveEffectiveFrameRoot(LEnv);
      try
        if not VerifyFrozenLeaseActive(LBoundLease, LBoundSeq, LVerdict, LTextErr) then
        begin end
        else if not VerifyEnvMatchesBoundLease(LBoundLease, LEnv, LTextErr) then LVerdict := gvWindowNotFound
        else if FDevice = nil then LVerdict := gvInputDispatchFailed
        else if Supports(FDevice, IDesktopInputTargetBindable, LBindable) and (LTextTarget = 0) then LVerdict := gvWindowNotFound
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
            if LReq.UseClipboardPaste then LVerdict := FDevice.PasteWithGuard(LReq.Text, nil)
            else LVerdict := FDevice.SendUnicodeText(LReq.Text);
          end;
        end;
      except
        on E: Exception do begin LVerdict := gvCommitUncertain; LTextErr := 'text input exception: ' + E.Message; end;
      end;
      if LVerdict <> gvOk then
      begin
        if LIsHighRisk then
        begin
          FStore.MarkCommitUncertain(LReq.ActionId, NowUtc);
          if LLedgerAcquired then
            FDispatchLedger.TryMarkUncertain(LDispRec.IntentKeySha256, LDispRec.OwnerToken,
              LDispRec.FencingEpoch, GuiGateVerdictToStr(LVerdict), NowUtc, LDispErr);
        end;
        if LTextErr = '' then LTextErr := 'text input failed: ' + GuiGateVerdictToStr(LVerdict);
        Exit(Fail(LReq, @LBundle, LEnvHash, LVerdict, LTextErr,
          Llocated.LocatedPoint, Llocated.LocatedRect, gdsDispatchUncertain, True));
      end;
    end;
    if LIsHighRisk and (not Assigned(LPostHook)) then
    begin
      FStore.MarkCommitUncertain(LReq.ActionId, NowUtc);
      if LLedgerAcquired then
        FDispatchLedger.TryMarkUncertain(LDispRec.IntentKeySha256, LDispRec.OwnerToken,
          LDispRec.FencingEpoch, 'post_verify_missing', NowUtc, LDispErr);
      Exit(Fail(LReq, @LBundle, LEnvHash, gvCommitUncertain, 'post-verify hook missing after dispatch',
        Llocated.LocatedPoint, Llocated.LocatedRect, gdsPostVerifyFailedAfterDispatch, True));
    end;
    if Assigned(LPostHook) then
    begin
      try LVerdict := LPostHook(LBundle, LControl, LEnv, Llocated.LocatedPoint, LMsg);
      except on E: Exception do begin LVerdict := gvCommitUncertain; LMsg := 'post-verify exception: ' + E.Message; end; end;
      if LVerdict <> gvOk then
      begin
        if LIsHighRisk then
        begin
          FStore.MarkCommitUncertain(LReq.ActionId, NowUtc);
          if LLedgerAcquired then
            FDispatchLedger.TryMarkUncertain(LDispRec.IntentKeySha256, LDispRec.OwnerToken,
              LDispRec.FencingEpoch, LMsg, NowUtc, LDispErr);
        end;
        Exit(Fail(LReq, @LBundle, LEnvHash, LVerdict, LMsg,
          Llocated.LocatedPoint, Llocated.LocatedRect, gdsPostVerifyFailedAfterDispatch, True));
      end;
    end;
    if LIsHighRisk then
    begin
      if (not FStore.MarkCommitConfirmed(LReq.ActionId, NowUtc)) or
         (LLedgerAcquired and (not FDispatchLedger.TryMarkConfirmed(LDispRec.IntentKeySha256,
           LDispRec.OwnerToken, LDispRec.FencingEpoch, LEnvHash, 'confirmed', NowUtc, LDispErr))) then
      begin
        FStore.MarkCommitUncertain(LReq.ActionId, NowUtc);
        if LLedgerAcquired then
          FDispatchLedger.TryMarkUncertain(LDispRec.IntentKeySha256, LDispRec.OwnerToken,
            LDispRec.FencingEpoch, 'confirm_persist_failed', NowUtc, LDispErr);
        Exit(Fail(LReq, @LBundle, LEnvHash, gvCommitUncertain, 'commit outcome uncertain',
          Llocated.LocatedPoint, Llocated.LocatedRect, gdsDispatchUncertain, True));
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
begin
  Result := BuildPreviewFrameCore(ARequest, FBoundLease, FBoundLeaseSwitchSeq,
    function: IBoundWindowLease begin Result := FBoundLease; end,
    function: Int64 begin Result := FBoundLeaseSwitchSeq; end,
    function(const AR: TGuiActionRequest; const AL: IBoundWindowLease; ASq: Int64;
      out AB: TGuiProfileBundle; out AC: TGuiControlSpec; out AE: TGuiEnvFingerprint;
      out ASn: TEffectiveActionSnapshot; out AHL: Boolean; out ALe: TGuiCalibrationLease): TGuiActionResult
    begin Result := LocateCore(AR, glmCalibrationProbe, AL, ASq, AB, AC, AE, ASn, AHL, ALe); end,
    AFrame, AResult);
end;

function TGuiActionEngine.ProbeAndHoverStep(const ARequest: TGuiActionRequest;
  out AFrame: TIcsPreviewEnvFrame; out AResult: TGuiActionResult;
  out AActiveWindowTrackingWarning: Boolean): Boolean;
var LOpts: TCandidateProbeOptions;
begin
  LOpts := TCandidateProbeOptions.DefaultFourZero; LOpts.AllowExplicitSinglePointHover := True;
  Result := ExecuteExplicitSinglePointHover(ARequest, LOpts, FDevice, FLiveWindowGate,
    FBoundLease, FBoundLeaseSwitchSeq,
    function: IBoundWindowLease begin Result := FBoundLease; end,
    function: Int64 begin Result := FBoundLeaseSwitchSeq; end,
    function(const AR: TGuiActionRequest; const AL: IBoundWindowLease; ASq: Int64;
      out AB: TGuiProfileBundle; out AC: TGuiControlSpec; out AE: TGuiEnvFingerprint;
      out ASn: TEffectiveActionSnapshot; out AHL: Boolean; out ALe: TGuiCalibrationLease): TGuiActionResult
    begin Result := LocateCore(AR, glmCalibrationProbe, AL, ASq, AB, AC, AE, ASn, AHL, ALe); end,
    function(AL: IBoundWindowLease; ASq: Int64): Boolean
    var LV: TGuiGateVerdict; LE: string;
    begin Result := VerifyFrozenLeaseActive(AL, ASq, LV, LE); end,
    AFrame, AResult, AActiveWindowTrackingWarning);
end;

function TGuiActionEngine.ExecuteDestructive(const ARequest: TGuiActionRequest;
  const AHumanAction: TEhaiInteractionAction): TGuiActionResult;
var
  LReq: TGuiActionRequest; LHuman: TEhaiInteractionAction;
  LBundle: TGuiProfileBundle; LControl: TGuiControlSpec;
  LEnv, LEnv2: TGuiEnvFingerprint; LSnap: TEffectiveActionSnapshot;
  LHasLease, LNeedsPopup, LLedgerAcquired: Boolean;
  LLease: TGuiCalibrationLease; Llocated: TGuiActionResult;
  LEnvHash, LMsg, LDispatchErr, LDispErr, LSelfErr, LPolErr: string;
  LExpectedBinding: TEhaiContextBinding;
  LVerdict, LRevVerdict, LCancelV, LSelfVerdict: TGuiGateVerdict;
  LRevMode: TRevocationSnapshotMode; LSelfPol: TUserSelfPolicyRecord;
  LIntent: TDispatchIntentKey; LEvidence: TDispatchEvidence;
  LDispRec: TDispatchRecord; LAcqRes: TDispatchAcquireResult;
  LDispatchState: TGuiDispatchState; LPostHook: TGuiPostVerifyHook;
  LBoundLease: IBoundWindowLease; LBoundSeq: Int64;
begin
  LReq := ARequest; LHuman := AHumanAction; LBoundLease := FBoundLease; LBoundSeq := FBoundLeaseSwitchSeq;
  if (LHuman.Source <> esHuman) or (LHuman.MetaAction <> emaChoose) then
    Exit(Fail(LReq, nil, '', gvHumanConfirmRequired, 'destructive action requires explicit esHuman emaChoose provenance', Point(0, 0), Rect(0, 0, 0, 0)));
  if LHuman.Profile in [eipInform, eipProvide] then
    Exit(Fail(LReq, nil, '', gvHumanConfirmRequired, 'destructive action requires committing profile (Judge/Authorize/Act)', Point(0, 0), Rect(0, 0, 0, 0)));
  if (LHuman.Key < 1) or (LHuman.Key > 7) then
    Exit(Fail(LReq, nil, '', gvHumanConfirmRequired, 'destructive action requires explicit candidate key 1..7', Point(0, 0), Rect(0, 0, 0, 0)));
  if Trim(LHuman.Text) = '' then
    Exit(Fail(LReq, nil, '', gvHumanConfirmRequired, 'destructive action requires non-empty human operator identity', Point(0, 0), Rect(0, 0, 0, 0)));
  if not LHuman.TimestampUtc.IsSet then
    Exit(Fail(LReq, nil, '', gvHumanConfirmRequired, 'destructive action requires explicit human action timestamp', Point(0, 0), Rect(0, 0, 0, 0)));
  if (not LHuman.Context.IsValid) or (not SameText(Trim(LHuman.Context.ContextTitle), Trim(LReq.ActionId))) or
     (not SameText(Trim(LHuman.Context.StepInfo), Trim(LReq.ProfileKey))) or
     (not SameText(Trim(LHuman.Context.ObservableObjectRef), Trim(LReq.ControlKey))) then
    Exit(Fail(LReq, nil, '', gvHumanConfirmRequired, 'destructive action context does not match request target', Point(0, 0), Rect(0, 0, 0, 0)));
  LBundle.Templates := nil; LLedgerAcquired := False; LDispRec := Default(TDispatchRecord);
  try
    Llocated := LocateCore(LReq, glmProduction, LBoundLease, LBoundSeq, LBundle, LControl, LEnv,
      LSnap, LHasLease, LLease);
    Result := Llocated;
    if Llocated.Verdict <> gvOk then
    begin
      if (LControl.RiskLevel in [grlCommit, grlDestructive]) and
         (Llocated.DriftDiagnose in [gddProcessMismatch, gddDpiMismatch, gddSizeMismatch,
           gddAnchorMissing, gddLayoutShifted, gddGuardOrSemanticChanged]) then
        RecordHighRiskDriftPending(LReq, LBundle, LControl, Llocated.EnvHash, Llocated.Message);
      Exit;
    end;
    LEnvHash := Llocated.EnvHash;
    if (not SameBoundLease(LBoundLease, FBoundLease)) or (LBoundSeq <> FBoundLeaseSwitchSeq) then
      Exit(Fail(LReq, @LBundle, LEnvHash, gvContextChangedAfterConfirm, 'bound window lease changed during locate', Llocated.LocatedPoint, Llocated.LocatedRect));
    LRevVerdict := FStore.EvaluateActiveRevocationWindow(LBundle.TrustTier, NowUtc, LRevMode, LMsg);
    if (LRevVerdict <> gvOk) or (LRevMode = rsmOfflineDegradedPreviewOnly) then
      Exit(Fail(LReq, @LBundle, LEnvHash, LRevVerdict, LMsg, Llocated.LocatedPoint, Llocated.LocatedRect));
    if EvaluateCancellation(LCancelV, LMsg) then
      Exit(Fail(LReq, @LBundle, LEnvHash, LCancelV, LMsg, Llocated.LocatedPoint, Llocated.LocatedRect));
    LExpectedBinding := TEhaiContextBinding.CreateVersioned('desktop', LReq.ActionId, LBundle.ProfileKey,
      LReq.ControlKey, LEnv.ProcessExeName, 'desktop.w4b',
      FormatEhaiScopeSlotV2(EffectiveGrantScopeHash(LSnap.ScopeHashV2, LBoundLease, LBoundSeq)), LBundle.Generation);
    if EhaiCheckContextDrift(LExpectedBinding, LHuman.Context) then
      Exit(Fail(LReq, @LBundle, LEnvHash, gvContextChangedAfterConfirm, 'human action context drift detected', Llocated.LocatedPoint, Llocated.LocatedRect));
    if LControl.RiskLevel <> grlDestructive then
      Exit(Fail(LReq, @LBundle, LEnvHash, gvAnchorMismatch, 'control is not destructive: ' + GuiRiskLevelToStr(LControl.RiskLevel), Llocated.LocatedPoint, Llocated.LocatedRect));
    if (FDevice = nil) and not ((LControl.LocatorKind = glkWebDom) and (LControl.WebActionMode = gamCdpDomDispatch) and (FWebDomExecutor <> nil)) then
      Exit(Fail(LReq, @LBundle, LEnvHash, gvInputDispatchFailed, 'no input device bound', Llocated.LocatedPoint, Llocated.LocatedRect));
    if not Assigned(FPostHook) then
      Exit(Fail(LReq, @LBundle, LEnvHash, gvHumanConfirmRequired, 'post-verify hook required for destructive action', Llocated.LocatedPoint, Llocated.LocatedRect));
    LNeedsPopup := True;
    if LBundle.TrustTier = gttUserSelf then
    begin
      if not FStore.LoadUserSelfPolicy(LBundle.SlotKey, LSelfPol, LPolErr) then
        if (LBundle.EffectivePublisherNs = '') or (not FStore.LoadUserSelfPolicy(LBundle.EffectivePublisherNs, LSelfPol, LPolErr)) then
          LSelfPol := Default(TUserSelfPolicyRecord);
      LSelfVerdict := EvaluateUserSelfExecutionGate(LBundle, LControl, LSelfPol, CurrentUserSid, LNeedsPopup, LSelfErr);
      if LSelfVerdict <> gvOk then
        Exit(Fail(LReq, @LBundle, LEnvHash, LSelfVerdict, LSelfErr, Llocated.LocatedPoint, Llocated.LocatedRect));
    end;
    if LNeedsPopup then
    begin
      if not Assigned(FDestructiveConfirmCallback) or not FDestructiveConfirmCallback(LReq, Llocated.LocatedPoint, Llocated.LocatedRect) then
        Exit(Fail(LReq, @LBundle, LEnvHash, gvHumanConfirmRequired, 'destructive confirmation denied or callback missing', Llocated.LocatedPoint, Llocated.LocatedRect));
      LVerdict := VerifyPostConfirmAndRelocate(LBundle, LControl, LEnvHash, LEnv, LBoundLease, LBoundSeq, LReq.OcrExpectedText, LSnap, LEnv2, LMsg);
      if LVerdict <> gvOk then
        Exit(Fail(LReq, @LBundle, LEnvHash, LVerdict, LMsg, Llocated.LocatedPoint, Llocated.LocatedRect));
    end;
    LPostHook := FPostHook;
    if not Assigned(LPostHook) then
      Exit(Fail(LReq, @LBundle, LEnvHash, gvHumanConfirmRequired, 'post-verify hook cleared during destructive confirmation', Llocated.LocatedPoint, Llocated.LocatedRect));
    if FDispatchLedger <> nil then
    begin
      if not TryBuildIntentKey(LReq, LBundle, LIntent, LEvidence, LEnvHash) then
        Exit(Fail(LReq, @LBundle, LEnvHash, gvCommitDuplicateBlocked, 'invalid dispatch intent key', Llocated.LocatedPoint, Llocated.LocatedRect));
      LAcqRes := FDispatchLedger.TryAcquireDispatch(LIntent, LEvidence, 30, NowUtc, LDispRec, LDispErr);
      if LAcqRes <> dlrAcquired then
      begin
        if LAcqRes = dlrUncertainBlocked then LVerdict := gvCommitUncertain
        else if LAcqRes = dlrHumanPendingBlocked then LVerdict := gvHumanHandoffRequired
        else LVerdict := gvCommitDuplicateBlocked;
        Exit(Fail(LReq, @LBundle, LEnvHash, LVerdict, LDispErr, Llocated.LocatedPoint, Llocated.LocatedRect));
      end;
      LLedgerAcquired := True;
    end;
    if not FStore.TryBeginCommit(LReq.ActionId, LBundle.ProfileKey, LReq.ControlKey, LBundle.Generation, LEnvHash, NowUtc) then
    begin
      if LLedgerAcquired then
        FDispatchLedger.TryMarkAborted(LDispRec.IntentKeySha256, LDispRec.OwnerToken, LDispRec.FencingEpoch, 'commit_lock_busy', NowUtc, LDispErr);
      Exit(Fail(LReq, @LBundle, LEnvHash, gvCommitDuplicateBlocked, 'duplicate or locked destructive commit', Llocated.LocatedPoint, Llocated.LocatedRect));
    end;
    LDispatchErr := '';
    try
      LVerdict := DispatchClickWithTruth(LBundle, LControl, LEnv, LBoundLease, LBoundSeq, Llocated.LocatedPoint, Llocated.LocatedRect, LDispatchState, LDispatchErr);
    except
      on E: Exception do begin LDispatchState := gdsDispatchUncertain; LVerdict := gvCommitUncertain; LDispatchErr := 'dispatch exception: ' + E.Message; end;
    end;
    if LVerdict <> gvOk then
    begin
      if LDispatchState = gdsNotDispatched then
      begin
        FStore.MarkCommitAborted(LReq.ActionId, GuiGateVerdictToStr(LVerdict), NowUtc);
        if LLedgerAcquired then FDispatchLedger.TryMarkAborted(LDispRec.IntentKeySha256, LDispRec.OwnerToken, LDispRec.FencingEpoch, GuiGateVerdictToStr(LVerdict), NowUtc, LDispErr);
      end
      else
      begin
        FStore.MarkCommitUncertain(LReq.ActionId, NowUtc);
        if LLedgerAcquired then FDispatchLedger.TryMarkUncertain(LDispRec.IntentKeySha256, LDispRec.OwnerToken, LDispRec.FencingEpoch, GuiGateVerdictToStr(LVerdict), NowUtc, LDispErr);
      end;
      if LDispatchErr <> '' then LMsg := LDispatchErr else LMsg := 'destructive dispatch failed: ' + GuiGateVerdictToStr(LVerdict);
      Exit(Fail(LReq, @LBundle, LEnvHash, LVerdict, LMsg, Llocated.LocatedPoint, Llocated.LocatedRect, LDispatchState, False));
    end;
    if not Assigned(LPostHook) then
    begin
      FStore.MarkCommitUncertain(LReq.ActionId, NowUtc);
      if LLedgerAcquired then FDispatchLedger.TryMarkUncertain(LDispRec.IntentKeySha256, LDispRec.OwnerToken, LDispRec.FencingEpoch, 'post_verify_missing', NowUtc, LDispErr);
      Exit(Fail(LReq, @LBundle, LEnvHash, gvCommitUncertain, 'post-verify hook missing after destructive dispatch', Llocated.LocatedPoint, Llocated.LocatedRect, gdsPostVerifyFailedAfterDispatch, True));
    end;
    try LVerdict := LPostHook(LBundle, LControl, LEnv, Llocated.LocatedPoint, LMsg);
    except on E: Exception do begin LVerdict := gvCommitUncertain; LMsg := 'post-verify exception: ' + E.Message; end; end;
    if LVerdict <> gvOk then
    begin
      FStore.MarkCommitUncertain(LReq.ActionId, NowUtc);
      if LLedgerAcquired then FDispatchLedger.TryMarkUncertain(LDispRec.IntentKeySha256, LDispRec.OwnerToken, LDispRec.FencingEpoch, LMsg, NowUtc, LDispErr);
      Exit(Fail(LReq, @LBundle, LEnvHash, LVerdict, LMsg, Llocated.LocatedPoint, Llocated.LocatedRect, gdsPostVerifyFailedAfterDispatch, True));
    end;
    if (not FStore.MarkCommitConfirmed(LReq.ActionId, NowUtc)) or
       (LLedgerAcquired and (not FDispatchLedger.TryMarkConfirmed(LDispRec.IntentKeySha256, LDispRec.OwnerToken, LDispRec.FencingEpoch, LEnvHash, 'confirmed', NowUtc, LDispErr))) then
    begin
      FStore.MarkCommitUncertain(LReq.ActionId, NowUtc);
      if LLedgerAcquired then FDispatchLedger.TryMarkUncertain(LDispRec.IntentKeySha256, LDispRec.OwnerToken, LDispRec.FencingEpoch, 'confirm_persist_failed', NowUtc, LDispErr);
      Exit(Fail(LReq, @LBundle, LEnvHash, gvCommitUncertain, 'destructive commit outcome uncertain', Llocated.LocatedPoint, Llocated.LocatedRect, gdsDispatchUncertain, True));
    end;
    Result := Succeed(LReq, LBundle, LEnvHash, Llocated.LocatedPoint, Llocated.LocatedRect, True, gdsDispatched);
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
