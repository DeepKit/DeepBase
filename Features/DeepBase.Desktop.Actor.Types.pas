unit DeepBase.Desktop.Actor.Types;
{ ============================================================================
  DeepBase.Desktop.Actor.Types - DA 强类型契约（枚举裁决码 / 图纸内存模型 /
  JSON 映射 / IDesktopInputDevice）。设计真相源：WO-20261215-DA-001-甲 §3.4
  与 V3.1 CU-WP1（穷举枚举、7 态漂移诊断、RFC 8785 JCS slot_key）。
  零业务语义：本单元严禁出现任何具体产品/业务词。
  ============================================================================ }

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections, System.JSON,
  System.Types,
  Winapi.Windows,
  DeepBase.Desktop.Perception.ColorMatch, DeepBase.ClipboardGuard;

type
  TGuiLocatorKind = (glkUia, glkWebDom, glkVisualMap);
  { WO-20261216-DA-003 D5：destructive 为最高风险级，追加于末尾保既有 ord 兼容。 }
  TGuiRiskLevel = (grlRead, grlWrite, grlCommit, grlDestructive);
  { CU-WP1：追加 gttUserSelf / gttUnknown，严禁未知值默认落 gttProd。 }
  TGuiPromotionStage = (gpsLocalApproved, gpsCanary, gpsProd, gpsRevoked, gpsUnknown);
  TGuiTrustTier = (gttLocalDev, gttProd, gttUserSelf, gttUnknown);
  TGuiVisualMatch = (gvmOcrLabel, gvmEdgeZncc, gvmColorMulti);

  TGuiWebTargetMatch = (gwtmFirstUnique, gwtmFirstVisible);
  TGuiActionMode = (gamScreenCoordClick, gamCdpDomDispatch);
  TCommitGuardMode = (cgmHumanConfirm, cgmScopedToken, cgmDryRunStop);
  TGuiGeometryOrigin = (ggoUnknownLegacy, ggoLegacyWindowOuter, ggoClientPhysicalPx);
  TGuiDispatchState = (gdsNotDispatched, gdsDispatchUncertain, gdsDispatched, gdsPostVerifyFailedAfterDispatch);

  { V3.1 不变量 #5：7 态结构化漂移诊断枚举。 }
  TGuiDriftDiagnose = (
    gddNone,
    gddProcessMismatch,
    gddDpiMismatch,
    gddSizeMismatch,
    gddAnchorMissing,
    gddLayoutShifted,
    gddGuardOrSemanticChanged
  );

  { 严格保序：0..33 不得重排（Da004.WebSnapshotNegativeTests 锁死 0..31）。 }
  TGuiGateVerdict = (
    gvOk,
    gvSignatureInvalid,
    gvTrustTierRejected,
    gvKeyRevoked,
    gvProfileRevoked,
    gvProfileExpired,
    gvClockRollbackDetected,
    gvGenerationRollback,
    gvAbiIncompatible,
    gvGeometryOutOfBounds,
    gvDpiAwarenessInvalid,
    gvNoMatchingProfile,
    gvWindowNotFound,
    gvWindowSizeOrDpiMismatch,
    gvWindowOccluded,
    gvUipiBlocked,
    gvInputDispatchFailed,
    gvAnchorMismatch,
    gvAnchorAmbiguous,
    gvLayoutDrifted,
    gvContextChangedAfterConfirm,
    gvPostMismatch,
    gvGuardRoiCorrupted,
    gvCircuitOpen,
    gvHumanConfirmRequired,
    gvCommitGrantInvalid,
    gvCommitDuplicateBlocked,
    gvCommitUncertain,
    gvDomEpochStale,
    gvDomRefNotFound,
    gvDomElementOccluded,
    gvHumanHandoffRequired,
    gvCalibrationRejected,
    gvUserInterrupted,
    gvBindingMismatch,
    gvRevocationSnapshotExpired,
    gvEmergencyStopTriggered
  );

  { 单出口输入抽象：返回精确裁决码，测试注入 TFakeInputDevice 固化 ClickCount = 0 }
  IDesktopInputDevice = interface
    ['{D1B4A8C2-5E12-4F90-9A3B-8C71E02F4101}']
    function MoveAndLeftClick(const AScreenPt: TPoint; AHoverSettleMs: Cardinal;
      const AAbortCheck: TFunc<Boolean>): TGuiGateVerdict;
    function HoverMove(const AScreenPt: TPoint): TGuiGateVerdict;
    function SendUnicodeText(const AText: string): TGuiGateVerdict;
    function PasteWithGuard(const AText: string; const AGuard: IClipboardGuard;
      ARestoreDelayMs: Cardinal = 200): TGuiGateVerdict;
    function SendShortcut(const AVkModifiers: TArray<Word>; AKey: Word): TGuiGateVerdict;
  end;

  { 可选扩展接口：带 LEFTDOWN 前真实光标终检与四态派发真相上报，保持旧替身兼容。 }
  IDesktopInputDeviceEx = interface
    ['{D1B4A8C2-5E12-4F90-9A3B-8C71E02F4106}']
    function MoveAndLeftClickEx(const AScreenPt: TPoint; AHoverSettleMs: Cardinal;
      const AAbortCheck: TFunc<Boolean>; AFrameRootHwnd: HWND;
      const AClientScreenRectPx, ALocatedRectPx: TRect;
      out ADispatchState: TGuiDispatchState): TGuiGateVerdict;
    function GetLastDispatchState: TGuiDispatchState;
  end;

  TGuiRectRel = record
    X: Integer;
    Y: Integer;
    W: Integer;
    H: Integer;
    function IsSet: Boolean;
    function ToRect: TRect;
  end;

  TGuiGuardRoiSpec = record
    Name: string;
    RectRel: TGuiRectRel;
    ExcludeRects: TArray<TGuiRectRel>;
    BaselineSha256: string;
    VerifyMode: string; // 'edge_zncc' | 'exact_hash'
    AnchorMode: string; // 'window_fixed' | 'follow_control'
  end;

  TGuiControlSpec = record
    ControlKey: string;
    RiskLevel: TGuiRiskLevel;
    LocatorKind: TGuiLocatorKind;
    VisualMatch: TGuiVisualMatch;
    ExpectedLabels: TArray<string>;
    TemplateName: string;
    ColorPointSpecText: string;
    HoverSettleMs: Cardinal;
    CommitGuardMode: TCommitGuardMode;
    CommitScopeTitleRegex: string;
    CommitScopeRoiRegex: string;
    ExpectedRectRel: TGuiRectRel;
    LayoutTolerancePx: Integer;
    GuardRois: TArray<TGuiGuardRoiSpec>;
    UiaAutomationId: string;
    UiaClassName: string;
    UiaName: string;
    UiaControlType: string;
    WebSelector: string;
    WebFramePath: TArray<string>;
    WebShadowHosts: TArray<string>;
    WebUrlRegex: string;
    WebTargetMatch: TGuiWebTargetMatch;
    WebRowSelector: string;
    WebActionMode: TGuiActionMode;
  end;

  TGuiProfileBundle = record
    PublisherNs: string;
    ProfileKey: string;
    AppId: string;
    AppVersionMin: string;
    AppVersionMax: string;
    OsMajor: Integer;
    Version: string;
    Generation: Int64;
    LocatorStrategy: TGuiLocatorKind;
    ProcessExeName: string;
    WindowClass: string;
    DpiScalePct: Integer;
    ExpectedW: Integer;
    ExpectedH: Integer;
    TrustTier: TGuiTrustTier;
    PromotionStage: TGuiPromotionStage;
    RawTrustTier: string;
    RawPromotionStage: string;
    CalibratorId: string;
    ApproverId: string;
    SigningKeyId: string;
    ProfileSha256: string;
    AppVerBand: string;
    AbiMajor: Integer;
    AbiMinor: Integer;
    GeometryOrigin: TGuiGeometryOrigin;
    MaxCalibrationShiftPx: Integer;
    Controls: TArray<TGuiControlSpec>;
    Templates: TDictionary<string, TBytes>;
    function FindControl(const AKey: string; out AControl: TGuiControlSpec): Boolean;
    function EffectivePublisherNs: string;
    function SlotKey: string;
  end;
  PGuiProfileBundle = ^TGuiProfileBundle;

  TGuiEnvFingerprint = record
    WindowHandle: HWND;
    WindowRect: TRect;
    ForegroundHwnd: HWND;
    ProcessExeName: string;
    WindowClass: string;
    Title: string;
    DpiScalePct: Integer;
    ScreenOrigin: TPoint;
    OuterWindowRectPx, ClientScreenRectPx, VisibleFrameRectPx: TRect;
    FrameRootHwnd: HWND;
    GeometryHwnd: HWND;
    ScreenScopeKey: string;
    MonitorDpiPct: Integer;
    function ComputeHash: string;
    // Excludes volatile window Title (e.g. unread badge counters) while keeping
    // legacy ComputeHash untouched for existing callers and contract tests.
    function ComputeStableIdentityHash: string;
  end;

  TCommitGrant = record
    ActionId: string;
    ProfileKey: string;
    Generation: Int64;
    ControlKey: string;
    ScopeHash: string;
    ExpiresAtUtc: TDateTime;
    Nonce: string;
    GrantSchemaVer: Integer;
  end;

  TGuiActionRequest = record
    ActionId: string;
    ProfileKey: string;
    ControlKey: string;
    Text: string;
    UseClipboardPaste: Boolean;
    OcrExpectedText: string;
    HasGrant: Boolean;
    Grant: TCommitGrant;
    { V3.1 可选结构化发布绑定（HasReleaseBinding=True 时强制精确匹配）。 }
    HasReleaseBinding: Boolean;
    PublisherNs: string;
    SlotKey: string;
    ExpectedProfileGen: Int64;
    ExpectedProfileSha256: string;
    BindingGen: Int64;
    ExpectedTrustTier: TGuiTrustTier;
    { V3.1 可选业务意图键（HasIntentKey=True 时入 cu_dispatch_ledger.db）。 }
    HasIntentKey: Boolean;
    IntentDomain: string;
    IntentTenantOrAccount: string;
    IntentEntityId: string;
    IntentActionVerb: string;
    IntentInstanceId: string;
  end;

  TGuiActionResult = record
    Verdict: TGuiGateVerdict;
    Message: string;
    ClickDispatched: Boolean;
    LocatedPoint: TPoint;
    LocatedRect: TRect;
    EnvHash: string;
    DispatchState: TGuiDispatchState;
    DriftDiagnose: TGuiDriftDiagnose;
  end;

  ILocatorStrategy = interface
    ['{D1B4A8C2-5E12-4F90-9A3B-8C71E02F4102}']
    function GetKind: TGuiLocatorKind;
    function Locate(const AProfile: TGuiProfileBundle;
      const AControl: TGuiControlSpec; const AEnv: TGuiEnvFingerprint;
      out APoint: TPoint; out ARect: TRect; out AMessage: string): TGuiGateVerdict;
  end;

function GuiLocatorKindToStr(AKind: TGuiLocatorKind): string;
function StrToGuiLocatorKind(const AValue: string; ADefault: TGuiLocatorKind): TGuiLocatorKind;
function GuiRiskLevelToStr(ALevel: TGuiRiskLevel): string;
function StrToGuiRiskLevel(const AValue: string; ADefault: TGuiRiskLevel): TGuiRiskLevel;
function GuiTrustTierToStr(ATier: TGuiTrustTier): string;
function TryStrToGuiTrustTier(const AValue: string; out ATier: TGuiTrustTier): Boolean;
function StrToGuiTrustTier(const AValue: string; ADefault: TGuiTrustTier = gttUnknown): TGuiTrustTier;
function GuiPromotionStageToStr(AStage: TGuiPromotionStage): string;
function TryStrToGuiPromotionStage(const AValue: string; out AStage: TGuiPromotionStage): Boolean;
function StrToGuiPromotionStage(const AValue: string; ADefault: TGuiPromotionStage = gpsUnknown): TGuiPromotionStage;
function GuiVisualMatchToStr(AMatch: TGuiVisualMatch): string;
function StrToGuiVisualMatch(const AValue: string; ADefault: TGuiVisualMatch): TGuiVisualMatch;
function GuiWebTargetMatchToStr(AMatch: TGuiWebTargetMatch): string;
function StrToGuiWebTargetMatch(const AValue: string; ADefault: TGuiWebTargetMatch): TGuiWebTargetMatch;
function GuiActionModeToStr(AMode: TGuiActionMode): string;
function StrToGuiActionMode(const AValue: string; ADefault: TGuiActionMode): TGuiActionMode;
function CommitGuardModeToStr(AMode: TCommitGuardMode): string;
function StrToCommitGuardMode(const AValue: string; ADefault: TCommitGuardMode): TCommitGuardMode;
function GuiGeometryOriginToStr(AOrigin: TGuiGeometryOrigin): string;
function StrToGuiGeometryOrigin(const AValue: string; ADefault: TGuiGeometryOrigin): TGuiGeometryOrigin;
function GuiDriftDiagnoseToStr(ADiagnose: TGuiDriftDiagnose): string;
function GuiGateVerdictToStr(AVerdict: TGuiGateVerdict): string;

function ComputeSlotKey(const AProfileKey, AAppVerBand: string;
  ADpiScalePct, AExpectedW, AExpectedH: Integer;
  const APublisherNs: string = 'official'): string;
function RectRelFromJson(AObj: TJSONObject): TGuiRectRel;
function BundleFromJsonObject(AObj: TJSONObject): TGuiProfileBundle;
function ComputeGuardRoiHash(const ABuf: TPixelBuffer; const ARoi: TGuiRectRel;
  const AExcludes: TArray<TGuiRectRel>): string;

implementation

uses
  System.Math,
  DeepBase.Crypto.Hash,
  DeepBase.Crypto.JCS;

function GuiLocatorKindToStr(AKind: TGuiLocatorKind): string;
begin
  case AKind of
    glkUia: Result := 'uia';
    glkWebDom: Result := 'web_dom';
  else
    Result := 'visual_map';
  end;
end;

function StrToGuiLocatorKind(const AValue: string; ADefault: TGuiLocatorKind): TGuiLocatorKind;
begin
  if AValue = 'uia' then Result := glkUia
  else if AValue = 'web_dom' then Result := glkWebDom
  else if AValue = 'visual_map' then Result := glkVisualMap
  else Result := ADefault;
end;

function GuiRiskLevelToStr(ALevel: TGuiRiskLevel): string;
begin
  case ALevel of
    grlRead: Result := 'read';
    grlWrite: Result := 'write';
    grlDestructive: Result := 'destructive';
  else
    Result := 'commit';
  end;
end;

function StrToGuiRiskLevel(const AValue: string; ADefault: TGuiRiskLevel): TGuiRiskLevel;
begin
  if AValue = 'read' then Result := grlRead
  else if AValue = 'write' then Result := grlWrite
  else if AValue = 'commit' then Result := grlCommit
  else if AValue = 'destructive' then Result := grlDestructive
  else Result := ADefault;
end;

function GuiTrustTierToStr(ATier: TGuiTrustTier): string;
begin
  case ATier of
    gttLocalDev: Result := 'local_dev';
    gttProd: Result := 'prod';
    gttUserSelf: Result := 'user_self';
    gttUnknown: Result := '';
  else
    Result := '';
  end;
end;

function TryStrToGuiTrustTier(const AValue: string; out ATier: TGuiTrustTier): Boolean;
begin
  if AValue = 'local_dev' then
  begin
    ATier := gttLocalDev;
    Result := True;
  end
  else if (AValue = 'prod') or (AValue = 'official_public') then
  begin
    ATier := gttProd;
    Result := True;
  end
  else if AValue = 'user_self' then
  begin
    ATier := gttUserSelf;
    Result := True;
  end
  else
  begin
    ATier := gttUnknown;
    Result := False;
  end;
end;

function StrToGuiTrustTier(const AValue: string; ADefault: TGuiTrustTier): TGuiTrustTier;
begin
  // 穷举映射 fail-closed：未知/空字符串一律返回 gttUnknown，忽略误传的 gttProd 兜底。
  if not TryStrToGuiTrustTier(AValue, Result) then
  begin
    if ADefault = gttProd then
      Result := gttUnknown
    else
      Result := ADefault;
  end;
end;

function GuiPromotionStageToStr(AStage: TGuiPromotionStage): string;
begin
  case AStage of
    gpsLocalApproved: Result := 'local_approved';
    gpsCanary: Result := 'canary';
    gpsProd: Result := 'prod';
    gpsRevoked: Result := 'revoked';
    gpsUnknown: Result := '';
  else
    Result := '';
  end;
end;

function TryStrToGuiPromotionStage(const AValue: string; out AStage: TGuiPromotionStage): Boolean;
begin
  if AValue = 'local_approved' then
  begin
    AStage := gpsLocalApproved;
    Result := True;
  end
  else if AValue = 'canary' then
  begin
    AStage := gpsCanary;
    Result := True;
  end
  else if AValue = 'prod' then
  begin
    AStage := gpsProd;
    Result := True;
  end
  else if AValue = 'revoked' then
  begin
    AStage := gpsRevoked;
    Result := True;
  end
  else
  begin
    AStage := gpsUnknown;
    Result := False;
  end;
end;

function StrToGuiPromotionStage(const AValue: string; ADefault: TGuiPromotionStage): TGuiPromotionStage;
begin
  if not TryStrToGuiPromotionStage(AValue, Result) then
  begin
    if ADefault = gpsProd then
      Result := gpsUnknown
    else
      Result := ADefault;
  end;
end;

function GuiVisualMatchToStr(AMatch: TGuiVisualMatch): string;
begin
  case AMatch of
    gvmOcrLabel: Result := 'ocr_label';
    gvmColorMulti: Result := 'color_multi';
  else
    Result := 'edge_zncc';
  end;
end;

function StrToGuiVisualMatch(const AValue: string; ADefault: TGuiVisualMatch): TGuiVisualMatch;
begin
  if AValue = 'ocr_label' then Result := gvmOcrLabel
  else if AValue = 'color_multi' then Result := gvmColorMulti
  else if AValue = 'edge_zncc' then Result := gvmEdgeZncc
  else Result := ADefault;
end;

function GuiWebTargetMatchToStr(AMatch: TGuiWebTargetMatch): string;
begin
  if AMatch = gwtmFirstVisible then
    Result := 'first_visible'
  else
    Result := 'first_unique';
end;

function StrToGuiWebTargetMatch(const AValue: string; ADefault: TGuiWebTargetMatch): TGuiWebTargetMatch;
begin
  if AValue = 'first_visible' then Result := gwtmFirstVisible
  else if AValue = 'first_unique' then Result := gwtmFirstUnique
  else Result := ADefault;
end;

function GuiActionModeToStr(AMode: TGuiActionMode): string;
begin
  if AMode = gamCdpDomDispatch then
    Result := 'cdp_dom_dispatch'
  else
    Result := 'screen_coord_click';
end;

function StrToGuiActionMode(const AValue: string; ADefault: TGuiActionMode): TGuiActionMode;
begin
  if AValue = 'cdp_dom_dispatch' then Result := gamCdpDomDispatch
  else if AValue = 'screen_coord_click' then Result := gamScreenCoordClick
  else Result := ADefault;
end;

function CommitGuardModeToStr(AMode: TCommitGuardMode): string;
begin
  case AMode of
    cgmHumanConfirm: Result := 'human_confirm';
    cgmScopedToken: Result := 'scoped_token';
  else
    Result := 'dry_run_stop';
  end;
end;

function StrToCommitGuardMode(const AValue: string; ADefault: TCommitGuardMode): TCommitGuardMode;
begin
  if AValue = 'human_confirm' then Result := cgmHumanConfirm
  else if AValue = 'scoped_token' then Result := cgmScopedToken
  else if AValue = 'dry_run_stop' then Result := cgmDryRunStop
  else Result := ADefault;
end;

function GuiGeometryOriginToStr(AOrigin: TGuiGeometryOrigin): string;
begin
  case AOrigin of
    ggoLegacyWindowOuter: Result := 'window_outer_px';
    ggoClientPhysicalPx: Result := 'client_physical_px';
  else
    Result := '';
  end;
end;

function StrToGuiGeometryOrigin(const AValue: string; ADefault: TGuiGeometryOrigin): TGuiGeometryOrigin;
begin
  if AValue = 'client_physical_px' then Result := ggoClientPhysicalPx
  else if AValue = 'window_outer_px' then Result := ggoLegacyWindowOuter
  else Result := ADefault;
end;

function GuiDriftDiagnoseToStr(ADiagnose: TGuiDriftDiagnose): string;
const
  Names: array [TGuiDriftDiagnose] of string = (
    'gddNone',
    'gddProcessMismatch',
    'gddDpiMismatch',
    'gddSizeMismatch',
    'gddAnchorMissing',
    'gddLayoutShifted',
    'gddGuardOrSemanticChanged'
  );
begin
  Result := Names[ADiagnose];
end;

function GuiGateVerdictToStr(AVerdict: TGuiGateVerdict): string;
const
  Names: array [TGuiGateVerdict] of string = (
    'gvOk', 'gvSignatureInvalid', 'gvTrustTierRejected', 'gvKeyRevoked',
    'gvProfileRevoked', 'gvProfileExpired', 'gvClockRollbackDetected',
    'gvGenerationRollback', 'gvAbiIncompatible', 'gvGeometryOutOfBounds',
    'gvDpiAwarenessInvalid', 'gvNoMatchingProfile', 'gvWindowNotFound',
    'gvWindowSizeOrDpiMismatch', 'gvWindowOccluded', 'gvUipiBlocked',
    'gvInputDispatchFailed', 'gvAnchorMismatch', 'gvAnchorAmbiguous',
    'gvLayoutDrifted', 'gvContextChangedAfterConfirm', 'gvPostMismatch',
    'gvGuardRoiCorrupted', 'gvCircuitOpen', 'gvHumanConfirmRequired',
    'gvCommitGrantInvalid', 'gvCommitDuplicateBlocked', 'gvCommitUncertain',
    'gvDomEpochStale', 'gvDomRefNotFound', 'gvDomElementOccluded',
    'gvHumanHandoffRequired', 'gvCalibrationRejected', 'gvUserInterrupted',
    'gvBindingMismatch', 'gvRevocationSnapshotExpired', 'gvEmergencyStopTriggered');
begin
  Result := Names[AVerdict];
end;

function TGuiRectRel.IsSet: Boolean;
begin
  Result := (W > 0) and (H > 0);
end;

function TGuiRectRel.ToRect: TRect;
begin
  Result := Rect(X, Y, X + W, Y + H);
end;

function ComputeSlotKey(const AProfileKey, AAppVerBand: string;
  ADpiScalePct, AExpectedW, AExpectedH: Integer;
  const APublisherNs: string): string;
var
  LObj: TJSONObject;
  LNs, LBand: string;
begin
  // 规范化 RFC 8785 JCS 编码，禁止 '|' 拼接产生跨字段碰撞。
  LNs := Trim(APublisherNs);
  if LNs = '' then
    LNs := 'official';
  LBand := AAppVerBand;
  if LBand = '' then
    LBand := '*';
  LObj := TJSONObject.Create;
  try
    LObj.AddPair('app_ver_band', LBand);
    LObj.AddPair('dpi_scale_pct', TJSONNumber.Create(ADpiScalePct));
    LObj.AddPair('expected_h', TJSONNumber.Create(AExpectedH));
    LObj.AddPair('expected_w', TJSONNumber.Create(AExpectedW));
    LObj.AddPair('profile_key', AProfileKey);
    LObj.AddPair('publisher_ns', LNs);
    Result := TJsonCanonicalizer.Canonicalize(LObj);
  finally
    LObj.Free;
  end;
end;

function TGuiProfileBundle.EffectivePublisherNs: string;
begin
  Result := Trim(PublisherNs);
  if (Result = '') and (TrustTier in [gttProd, gttLocalDev]) then
    Result := 'official';
end;

function TGuiProfileBundle.SlotKey: string;
begin
  Result := ComputeSlotKey(ProfileKey, AppVerBand, DpiScalePct, ExpectedW,
    ExpectedH, EffectivePublisherNs);
end;

function TGuiProfileBundle.FindControl(const AKey: string;
  out AControl: TGuiControlSpec): Boolean;
var
  LControl: TGuiControlSpec;
begin
  Result := False;
  for LControl in Controls do
    if LControl.ControlKey = AKey then
    begin
      AControl := LControl;
      Exit(True);
    end;
end;

function TGuiEnvFingerprint.ComputeHash: string;
var
  LText: string;
begin
  LText := Format('%d|%d,%d,%d,%d|%d|%s|%s|%s|%d|%d,%d',
    [NativeUInt(WindowHandle), WindowRect.Left, WindowRect.Top,
     WindowRect.Right, WindowRect.Bottom, NativeUInt(ForegroundHwnd),
     ProcessExeName, WindowClass, Title, DpiScalePct,
     ScreenOrigin.X, ScreenOrigin.Y]);
  Result := THashUtils.HashToHex(TEncoding.UTF8.GetBytes(LText));
end;

function TGuiEnvFingerprint.ComputeStableIdentityHash: string;
var
  LText: string;
begin
  LText := Format('%d|%d,%d,%d,%d|%d|%s|%s|%d|%d,%d',
    [NativeUInt(WindowHandle), WindowRect.Left, WindowRect.Top,
     WindowRect.Right, WindowRect.Bottom, NativeUInt(ForegroundHwnd),
     ProcessExeName, WindowClass, DpiScalePct,
     ScreenOrigin.X, ScreenOrigin.Y]);
  Result := THashUtils.HashToHex(TEncoding.UTF8.GetBytes(LText));
end;

function JsonStr(AObj: TJSONObject; const AName, ADefault: string): string;
var
  LValue: TJSONValue;
begin
  Result := ADefault;
  if AObj = nil then Exit;
  LValue := AObj.GetValue(AName);
  if LValue is TJSONString then
    Result := TJSONString(LValue).Value;
end;

function JsonInt(AObj: TJSONObject; const AName: string; ADefault: Integer): Integer;
var
  LValue: TJSONValue;
begin
  Result := ADefault;
  if AObj = nil then Exit;
  LValue := AObj.GetValue(AName);
  if LValue is TJSONNumber then
    Result := TJSONNumber(LValue).AsInt;
end;

function JsonInt64(AObj: TJSONObject; const AName: string; ADefault: Int64): Int64;
var
  LValue: TJSONValue;
begin
  Result := ADefault;
  if AObj = nil then Exit;
  LValue := AObj.GetValue(AName);
  if LValue is TJSONNumber then
    Result := TJSONNumber(LValue).AsInt64;
end;

function JsonStrArray(AObj: TJSONObject; const AName: string): TArray<string>;
var
  LValue: TJSONValue;
  LArr: TJSONArray;
  I: Integer;
begin
  Result := nil;
  if AObj = nil then Exit;
  LValue := AObj.GetValue(AName);
  if LValue is TJSONArray then
  begin
    LArr := TJSONArray(LValue);
    SetLength(Result, LArr.Count);
    for I := 0 to LArr.Count - 1 do
      if LArr.Items[I] is TJSONString then
        Result[I] := TJSONString(LArr.Items[I]).Value;
  end;
end;

function RectRelFromJson(AObj: TJSONObject): TGuiRectRel;
begin
  Result.X := 0;
  Result.Y := 0;
  Result.W := 0;
  Result.H := 0;
  if AObj = nil then Exit;
  Result.X := JsonInt(AObj, 'x', 0);
  Result.Y := JsonInt(AObj, 'y', 0);
  Result.W := JsonInt(AObj, 'w', 0);
  Result.H := JsonInt(AObj, 'h', 0);
end;

function ParseGuardRoi(AObj: TJSONObject): TGuiGuardRoiSpec;
var
  LValue: TJSONValue;
  LArr: TJSONArray;
  I: Integer;
begin
  Result.Name := JsonStr(AObj, 'name', '');
  Result.BaselineSha256 := JsonStr(AObj, 'baseline_sha256', '');
  Result.VerifyMode := JsonStr(AObj, 'verify_mode', 'edge_zncc');
  Result.AnchorMode := JsonStr(AObj, 'anchor_mode', 'window_fixed');
  Result.RectRel := RectRelFromJson(AObj.GetValue('rect') as TJSONObject);
  Result.ExcludeRects := nil;
  LValue := AObj.GetValue('exclude_rects');
  if LValue is TJSONArray then
  begin
    LArr := TJSONArray(LValue);
    SetLength(Result.ExcludeRects, LArr.Count);
    for I := 0 to LArr.Count - 1 do
      if LArr.Items[I] is TJSONObject then
        Result.ExcludeRects[I] := RectRelFromJson(TJSONObject(LArr.Items[I]));
  end;
end;

function ParseControl(AObj: TJSONObject): TGuiControlSpec;
var
  LValue: TJSONValue;
  LArr: TJSONArray;
  I: Integer;
begin
  Result.ControlKey := JsonStr(AObj, 'control_key', '');
  Result.RiskLevel := StrToGuiRiskLevel(JsonStr(AObj, 'risk_level', 'read'), grlRead);
  Result.LocatorKind := StrToGuiLocatorKind(JsonStr(AObj, 'locator_kind', 'visual_map'), glkVisualMap);
  Result.VisualMatch := StrToGuiVisualMatch(JsonStr(AObj, 'visual_match', 'edge_zncc'), gvmEdgeZncc);
  Result.ExpectedLabels := JsonStrArray(AObj, 'expected_labels');
  Result.TemplateName := JsonStr(AObj, 'template_name', '');
  Result.ColorPointSpecText := JsonStr(AObj, 'color_points', '');
  Result.HoverSettleMs := Cardinal(JsonInt(AObj, 'hover_settle_ms', 0));
  Result.CommitGuardMode := StrToCommitGuardMode(JsonStr(AObj, 'commit_guard_mode', 'human_confirm'), cgmHumanConfirm);
  Result.CommitScopeTitleRegex := JsonStr(AObj, 'commit_scope_title_regex', '');
  Result.CommitScopeRoiRegex := JsonStr(AObj, 'commit_scope_roi_regex', '');
  Result.ExpectedRectRel := RectRelFromJson(AObj.GetValue('expected_rect_rel') as TJSONObject);
  Result.LayoutTolerancePx := JsonInt(AObj, 'layout_tolerance_px', 4);
  Result.UiaAutomationId := JsonStr(AObj, 'uia_automation_id', '');
  Result.UiaClassName := JsonStr(AObj, 'uia_class_name', '');
  Result.UiaName := JsonStr(AObj, 'uia_name', '');
  Result.UiaControlType := JsonStr(AObj, 'uia_control_type', '');
  Result.WebSelector := JsonStr(AObj, 'web_selector', '');
  Result.WebFramePath := JsonStrArray(AObj, 'web_frame_path');
  Result.WebShadowHosts := JsonStrArray(AObj, 'web_shadow_hosts');
  Result.WebUrlRegex := JsonStr(AObj, 'web_url_regex', '');
  Result.WebTargetMatch := StrToGuiWebTargetMatch(JsonStr(AObj, 'target_match', ''), gwtmFirstUnique);
  Result.WebRowSelector := JsonStr(AObj, 'row_selector', '');
  Result.WebActionMode := StrToGuiActionMode(JsonStr(AObj, 'action_mode', ''), gamScreenCoordClick);
  Result.GuardRois := nil;
  LValue := AObj.GetValue('guard_rois');
  if LValue is TJSONArray then
  begin
    LArr := TJSONArray(LValue);
    SetLength(Result.GuardRois, LArr.Count);
    for I := 0 to LArr.Count - 1 do
      if LArr.Items[I] is TJSONObject then
        Result.GuardRois[I] := ParseGuardRoi(TJSONObject(LArr.Items[I]));
  end;
end;

function BundleFromJsonObject(AObj: TJSONObject): TGuiProfileBundle;
var
  LAbi: TJSONObject;
  LValue: TJSONValue;
  LArr: TJSONArray;
  I: Integer;
begin
  FillChar(Result, SizeOf(Result), 0);
  Result.Templates := TDictionary<string, TBytes>.Create;
  Result.ProfileKey := JsonStr(AObj, 'profile_key', '');
  Result.AppId := JsonStr(AObj, 'app_id', '');
  Result.AppVersionMin := JsonStr(AObj, 'app_version_min', '');
  Result.AppVersionMax := JsonStr(AObj, 'app_version_max', '');
  Result.OsMajor := JsonInt(AObj, 'os_major', 0);
  Result.Version := JsonStr(AObj, 'version', '');
  Result.Generation := JsonInt64(AObj, 'generation', 0);
  Result.LocatorStrategy := StrToGuiLocatorKind(JsonStr(AObj, 'locator_strategy', 'visual_map'), glkVisualMap);
  Result.ProcessExeName := JsonStr(AObj, 'process_exe_name', '');
  Result.WindowClass := JsonStr(AObj, 'window_class', '');
  Result.DpiScalePct := JsonInt(AObj, 'dpi_scale_pct', 0);
  Result.ExpectedW := JsonInt(AObj, 'expected_w', 0);
  Result.ExpectedH := JsonInt(AObj, 'expected_h', 0);
  Result.RawTrustTier := JsonStr(AObj, 'trust_tier', '');
  Result.RawPromotionStage := JsonStr(AObj, 'promotion_stage', '');
  // 穷举映射 fail-closed：未知/缺失字段一律保持 gttUnknown / gpsUnknown，绝不落 prod。
  TryStrToGuiTrustTier(Result.RawTrustTier, Result.TrustTier);
  TryStrToGuiPromotionStage(Result.RawPromotionStage, Result.PromotionStage);
  Result.PublisherNs := JsonStr(AObj, 'publisher_ns', '');
  if (Trim(Result.PublisherNs) = '') and (Result.TrustTier in [gttProd, gttLocalDev]) then
    Result.PublisherNs := 'official';
  Result.CalibratorId := JsonStr(AObj, 'calibrator_id', '');
  Result.ApproverId := JsonStr(AObj, 'approver_id', '');
  Result.SigningKeyId := JsonStr(AObj, 'signing_key_id', '');
  Result.AppVerBand := JsonStr(AObj, 'app_ver_band', '*');
  Result.GeometryOrigin := StrToGuiGeometryOrigin(JsonStr(AObj, 'geometry_origin', ''), ggoUnknownLegacy);
  Result.MaxCalibrationShiftPx := JsonInt(AObj, 'max_calibration_shift_px', 0);
  Result.AbiMajor := JsonInt(AObj, 'abi_major', 0);
  Result.AbiMinor := JsonInt(AObj, 'abi_minor', 0);
  LValue := AObj.GetValue('abi');
  if LValue is TJSONObject then
  begin
    LAbi := TJSONObject(LValue);
    Result.AbiMajor := JsonInt(LAbi, 'major', Result.AbiMajor);
    Result.AbiMinor := JsonInt(LAbi, 'minor', Result.AbiMinor);
  end;
  Result.Controls := nil;
  LValue := AObj.GetValue('controls');
  if LValue is TJSONArray then
  begin
    LArr := TJSONArray(LValue);
    SetLength(Result.Controls, LArr.Count);
    for I := 0 to LArr.Count - 1 do
      if LArr.Items[I] is TJSONObject then
        Result.Controls[I] := ParseControl(TJSONObject(LArr.Items[I]));
  end;
end;

function ComputeGuardRoiHash(const ABuf: TPixelBuffer; const ARoi: TGuiRectRel;
  const AExcludes: TArray<TGuiRectRel>): string;
var
  LBytes: TBytes;
  LX, LY, I: Integer;
  LExcluded: Boolean;
  LColor: TColor32;
  LRect: TRect;
begin
  LBytes := nil;
  if not ABuf.IsValid or not ARoi.IsSet then
    Exit(THashUtils.HashToHex(LBytes));
  for LY := ARoi.Y to ARoi.Y + ARoi.H - 1 do
    for LX := ARoi.X to ARoi.X + ARoi.W - 1 do
    begin
      LExcluded := False;
      for I := 0 to Length(AExcludes) - 1 do
      begin
        LRect := AExcludes[I].ToRect;
        if PtInRect(LRect, Point(LX, LY)) then
        begin
          LExcluded := True;
          Break;
        end;
      end;
      if LExcluded then
        Continue;
      LColor := ABuf.PixelAt(LX, LY);
      SetLength(LBytes, Length(LBytes) + 3);
      LBytes[Length(LBytes) - 3] := Byte((LColor shr 16) and $FF);
      LBytes[Length(LBytes) - 2] := Byte((LColor shr 8) and $FF);
      LBytes[Length(LBytes) - 1] := Byte(LColor and $FF);
    end;
  Result := THashUtils.HashToHex(LBytes);
end;

end.
