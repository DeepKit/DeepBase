unit DeepBase.Desktop.Actor.CandidateProbe;

{ ============================================================================
  DeepBase.Desktop.Actor.CandidateProbe - 默认四零内存候选探测与预览/悬停剥离单元
  V3.1 不变量 #1/#5：
  - ProbeSingle / ProbeAllControls 在类型签名上不含 IDesktopInputDevice 或
    IClipboardGuard，构造层确保零移鼠、零输入、零剪贴板、零写库（四零）。
  - HoverMove 须经 ExecuteExplicitSinglePointHover 且显式置
    AllowExplicitSinglePointHover=True。
  - authoring_hints.json 永不生成可执行校准租约。
  约束：零 FireDAC / Vcl.Forms / FMX / Browser / LLM 依赖。
  ============================================================================ }

interface

uses
  System.SysUtils,
  System.Types,
  System.Classes,
  System.JSON,
  Winapi.Windows,
  DeepBase.EHAI.Types,
  DeepBase.ICS.Contracts,
  DeepBase.Platform.Win32.WindowFinder,
  DeepBase.Desktop.Perception.Readback,
  DeepBase.Desktop.Actor.Types,
  DeepBase.Desktop.Actor.Binding,
  DeepBase.Desktop.Actor.ProfileStore,
  DeepBase.Desktop.Actor.Calibration,
  DeepBase.Desktop.Actor.Locators,
  DeepBase.Desktop.Actor.InputWin32;

type
  TCandidateProbeOptions = record
    AllowExplicitSinglePointHover: Boolean;
    IncludeReadback: Boolean;
    RequirePositiveSemanticMatch: Boolean;
    ExpectedPositiveSemanticTokens: TArray<string>;
    class function DefaultFourZero: TCandidateProbeOptions; static;
  end;

  TCandidateProbeItem = record
    ControlKey: string;
    RiskLevel: TGuiRiskLevel;
    Verdict: TGuiGateVerdict;
    DriftDiagnose: TGuiDriftDiagnose;
    LocatedPoint: TPoint;
    LocatedRect: TRect;
    EnvHash: string;
    Readback: TReadbackResult;
    SemanticVerified: Boolean;
    Message: string;
  end;

  TCandidateProbeReport = record
    ProfileKey: string;
    PublisherNs: string;
    SlotKey: string;
    ProfileGen: Int64;
    ProfileSha256: string;
    Items: TArray<TCandidateProbeItem>;
    AllOk: Boolean;
  end;

  TAuthoringHintEntry = record
    ControlKey: string;
    DpiX: Integer;
    DpiY: Integer;
    AnchorCorner: TGuiAnchorCorner;
    AnchorDistanceDipX: Double;
    AnchorDistanceDipY: Double;
    NormalizedRect: TRectF;
    LayoutKind: string;
  end;

  TProbeLocateCallback = reference to function(const ARequest: TGuiActionRequest;
    const AFrozenLease: IBoundWindowLease; AFrozenSeq: Int64;
    out ABundle: TGuiProfileBundle; out AControl: TGuiControlSpec;
    out AEnv: TGuiEnvFingerprint; out ASnap: TEffectiveActionSnapshot;
    out AHasLease: Boolean; out ALease: TGuiCalibrationLease): TGuiActionResult;

  { 四零候选探测器：不持有任何 IDesktopInputDevice / IClipboardGuard 引用。 }
  TActorCandidateProbe = class
  private
    FReadback: TDesktopReadbackService;
  public
    constructor Create(AReadback: TDesktopReadbackService = nil);
    function ProbeSingle(const ALocate: TProbeLocateCallback;
      const ARequest: TGuiActionRequest;
      const AFrozenLease: IBoundWindowLease; AFrozenSeq: Int64;
      const AOptions: TCandidateProbeOptions): TCandidateProbeItem;
    function ProbeAllControls(const ABundle: TGuiProfileBundle;
      const ALocate: TProbeLocateCallback; const AActionIdPrefix: string;
      const AFrozenLease: IBoundWindowLease; AFrozenSeq: Int64;
      const AOptions: TCandidateProbeOptions;
      ABindingGen: Int64 = 1): TCandidateProbeReport;
  end;

function VerifyPositiveSemanticIdentity(const AControl: TGuiControlSpec;
  const AMatchedOcrLabel: string; const AReadback: TReadbackResult;
  const AExpectedTokens: TArray<string>; out AReason: string): Boolean;

function BuildAuthoringHintJson(const AHint: TAuthoringHintEntry): string;

function BuildPreviewFrameCore(const ARequest: TGuiActionRequest;
  const AFrozenLease: IBoundWindowLease; AFrozenSeq: Int64;
  const AGetCurrentLease: TFunc<IBoundWindowLease>;
  const AGetCurrentSeq: TFunc<Int64>;
  const ALocate: TProbeLocateCallback;
  out AFrame: TIcsPreviewEnvFrame; out AResult: TGuiActionResult): Boolean;

function ExecuteExplicitSinglePointHover(const ARequest: TGuiActionRequest;
  const AOptions: TCandidateProbeOptions;
  const ADevice: IDesktopInputDevice; FLiveWindowGate: Boolean;
  const AFrozenLease: IBoundWindowLease; AFrozenSeq: Int64;
  const AGetCurrentLease: TFunc<IBoundWindowLease>;
  const AGetCurrentSeq: TFunc<Int64>;
  const ALocate: TProbeLocateCallback;
  const AVerifyFrozenLease: TFunc<IBoundWindowLease, Int64, Boolean>;
  out AFrame: TIcsPreviewEnvFrame; out AResult: TGuiActionResult;
  out AActiveWindowTrackingWarning: Boolean): Boolean;

implementation

{ TCandidateProbeOptions }

class function TCandidateProbeOptions.DefaultFourZero: TCandidateProbeOptions;
begin
  Result := Default(TCandidateProbeOptions);
  Result.AllowExplicitSinglePointHover := False;
  Result.IncludeReadback := False;
  Result.RequirePositiveSemanticMatch := False;
end;

function TokenFoundIn(const AHaystack, AToken: string): Boolean;
begin
  Result := (Trim(AToken) <> '') and
    (Pos(LowerCase(Trim(AToken)), LowerCase(AHaystack)) > 0);
end;

function VerifyPositiveSemanticIdentity(const AControl: TGuiControlSpec;
  const AMatchedOcrLabel: string; const AReadback: TReadbackResult;
  const AExpectedTokens: TArray<string>; out AReason: string): Boolean;
var
  LObserved, LReadbackText, LTok: string;
  I: Integer;
  LHasAnyAnchor: Boolean;
begin
  // 正向语义身份校验：要求至少命中一个正向声明锚点/令牌，绝不单靠动词黑名单放行。
  Result := False;
  AReason := '';
  LReadbackText := '';
  if AReadback.Outcome = rboOk then
    LReadbackText := Trim(AReadback.Text);
  LObserved := Trim(AMatchedOcrLabel + ' ' + LReadbackText);
  LHasAnyAnchor := (Length(AExpectedTokens) > 0) or
    (Length(AControl.ExpectedLabels) > 0) or
    (Trim(AControl.UiaAutomationId) <> '') or
    (Trim(AControl.UiaName) <> '');
  if not LHasAnyAnchor then
  begin
    AReason := 'missing positive semantic identity anchor';
    Exit(False);
  end;
  if Length(AExpectedTokens) > 0 then
  begin
    for I := 0 to High(AExpectedTokens) do
    begin
      LTok := AExpectedTokens[I];
      if TokenFoundIn(LObserved, LTok) then
        Exit(True);
    end;
    AReason := 'none of expected positive semantic tokens matched';
    Exit(False);
  end;
  if Length(AControl.ExpectedLabels) > 0 then
  begin
    for I := 0 to High(AControl.ExpectedLabels) do
      if TokenFoundIn(LObserved, AControl.ExpectedLabels[I]) then
        Exit(True);
    AReason := 'expected label not confirmed by positive readback/ocr';
    Exit(False);
  end;
  if (Trim(AControl.UiaAutomationId) <> '') or (Trim(AControl.UiaName) <> '') then
  begin
    // Fail-closed: 正向语义校验不得在回读为空或不可用时静默放行。
    if (AReadback.Outcome = rboOk) and (LReadbackText <> '') then
    begin
      if (Trim(AControl.UiaName) <> '') and TokenFoundIn(LObserved, AControl.UiaName) then
        Exit(True);
      if (Trim(AControl.UiaAutomationId) <> '') and TokenFoundIn(LObserved, AControl.UiaAutomationId) then
        Exit(True);
      AReason := 'uia semantic identity mismatch with readback';
      Exit(False);
    end;
    AReason := 'uia positive semantic verification requires verified non-empty readback';
    Exit(False);
  end;
  AReason := 'positive semantic verification failed';
end;

function AnchorCornerToStr(ACorner: TGuiAnchorCorner): string;
begin
  case ACorner of
    acTopLeft: Result := 'top_left';
    acTopRight: Result := 'top_right';
    acBottomLeft: Result := 'bottom_left';
    acBottomRight: Result := 'bottom_right';
  else
    Result := 'top_left';
  end;
end;

function BuildAuthoringHintJson(const AHint: TAuthoringHintEntry): string;
var
  LObj, LDpi, LDist, LNorm: TJSONObject;
begin
  LObj := TJSONObject.Create;
  try
    LObj.AddPair('anchor_corner', AnchorCornerToStr(AHint.AnchorCorner));
    LDist := TJSONObject.Create;
    LDist.AddPair('x', TJSONNumber.Create(AHint.AnchorDistanceDipX));
    LDist.AddPair('y', TJSONNumber.Create(AHint.AnchorDistanceDipY));
    LObj.AddPair('anchor_distance_dip', LDist);
    LObj.AddPair('control_key', AHint.ControlKey);
    LDpi := TJSONObject.Create;
    LDpi.AddPair('x', TJSONNumber.Create(AHint.DpiX));
    LDpi.AddPair('y', TJSONNumber.Create(AHint.DpiY));
    LObj.AddPair('dpi_xy', LDpi);
    // 铁律：authoring_hints.json 永不自动生成可执行租约。
    LObj.AddPair('executable_lease_generated', TJSONBool.Create(False));
    LObj.AddPair('layout_kind', AHint.LayoutKind);
    LNorm := TJSONObject.Create;
    LNorm.AddPair('bottom', TJSONNumber.Create(AHint.NormalizedRect.Bottom));
    LNorm.AddPair('left', TJSONNumber.Create(AHint.NormalizedRect.Left));
    LNorm.AddPair('right', TJSONNumber.Create(AHint.NormalizedRect.Right));
    LNorm.AddPair('top', TJSONNumber.Create(AHint.NormalizedRect.Top));
    LObj.AddPair('normalized_rect', LNorm);
    Result := LObj.ToJSON;
  finally
    LObj.Free;
  end;
end;

{ TActorCandidateProbe }

constructor TActorCandidateProbe.Create(AReadback: TDesktopReadbackService);
begin
  inherited Create;
  FReadback := AReadback;
end;

function TActorCandidateProbe.ProbeSingle(const ALocate: TProbeLocateCallback;
  const ARequest: TGuiActionRequest;
  const AFrozenLease: IBoundWindowLease; AFrozenSeq: Int64;
  const AOptions: TCandidateProbeOptions): TCandidateProbeItem;
var
  LBundle: TGuiProfileBundle;
  LControl: TGuiControlSpec;
  LEnv: TGuiEnvFingerprint;
  LSnap: TEffectiveActionSnapshot;
  LHasLease: Boolean;
  LLease: TGuiCalibrationLease;
  LRes: TGuiActionResult;
  LRbReq: TReadbackRequest;
  LReason: string;
begin
  Result := Default(TCandidateProbeItem);
  Result.ControlKey := ARequest.ControlKey;
  Result.Verdict := gvAnchorMismatch;
  Result.DriftDiagnose := gddAnchorMissing;
  if not Assigned(ALocate) then
  begin
    Result.Message := 'locate callback missing';
    Exit;
  end;
  LBundle.Templates := nil;
  try
    LRes := ALocate(ARequest, AFrozenLease, AFrozenSeq, LBundle, LControl,
      LEnv, LSnap, LHasLease, LLease);
    Result.RiskLevel := LControl.RiskLevel;
    Result.Verdict := LRes.Verdict;
    Result.DriftDiagnose := LRes.DriftDiagnose;
    Result.LocatedPoint := LRes.LocatedPoint;
    Result.LocatedRect := LRes.LocatedRect;
    Result.EnvHash := LRes.EnvHash;
    Result.Message := LRes.Message;
    Result.SemanticVerified := LRes.Verdict = gvOk;
    if LRes.Verdict <> gvOk then
      Exit;
    if AOptions.IncludeReadback and (FReadback <> nil) then
    begin
      LRbReq := TReadbackRequest.CreateDefault(
        ResolveEffectiveFrameRoot(LEnv), LRes.LocatedRect);
      LRbReq.AutomationId := LControl.UiaAutomationId;
      LRbReq.ControlClassName := LControl.UiaClassName;
      Result.Readback := FReadback.ReadText(LRbReq);
    end;
    if AOptions.RequirePositiveSemanticMatch then
    begin
      Result.SemanticVerified := VerifyPositiveSemanticIdentity(
        LControl, LSnap.MatchedOcrLabel, Result.Readback,
        AOptions.ExpectedPositiveSemanticTokens, LReason);
      if not Result.SemanticVerified then
      begin
        Result.Verdict := gvCalibrationRejected;
        Result.DriftDiagnose := gddGuardOrSemanticChanged;
        Result.Message := LReason;
      end;
    end;
  finally
    FreeAndNil(LBundle.Templates);
  end;
end;

function TActorCandidateProbe.ProbeAllControls(const ABundle: TGuiProfileBundle;
  const ALocate: TProbeLocateCallback; const AActionIdPrefix: string;
  const AFrozenLease: IBoundWindowLease; AFrozenSeq: Int64;
  const AOptions: TCandidateProbeOptions;
  ABindingGen: Int64): TCandidateProbeReport;
var
  I: Integer;
  LReq: TGuiActionRequest;
begin
  Result := Default(TCandidateProbeReport);
  Result.ProfileKey := ABundle.ProfileKey;
  Result.PublisherNs := ABundle.EffectivePublisherNs;
  Result.SlotKey := ABundle.SlotKey;
  Result.ProfileGen := ABundle.Generation;
  Result.ProfileSha256 := ABundle.ProfileSha256;
  Result.AllOk := True;
  SetLength(Result.Items, Length(ABundle.Controls));
  for I := 0 to High(ABundle.Controls) do
  begin
    LReq := Default(TGuiActionRequest);
    LReq.ActionId := Format('%s-%d', [AActionIdPrefix, I]);
    LReq.ProfileKey := ABundle.ProfileKey;
    LReq.ControlKey := ABundle.Controls[I].ControlKey;
    LReq.HasReleaseBinding := (ABundle.Generation > 0) and (ABundle.ProfileSha256 <> '');
    LReq.PublisherNs := ABundle.EffectivePublisherNs;
    LReq.SlotKey := ABundle.SlotKey;
    LReq.ExpectedProfileGen := ABundle.Generation;
    LReq.ExpectedProfileSha256 := ABundle.ProfileSha256;
    if LReq.HasReleaseBinding then
    begin
      if ABindingGen > 0 then LReq.BindingGen := ABindingGen else LReq.BindingGen := 1;
      LReq.ExpectedTrustTier := ABundle.TrustTier;
    end;
    Result.Items[I] := ProbeSingle(ALocate, LReq, AFrozenLease, AFrozenSeq, AOptions);
    if Result.Items[I].Verdict <> gvOk then
      Result.AllOk := False;
  end;
end;

function BuildPreviewFrameCore(const ARequest: TGuiActionRequest;
  const AFrozenLease: IBoundWindowLease; AFrozenSeq: Int64;
  const AGetCurrentLease: TFunc<IBoundWindowLease>;
  const AGetCurrentSeq: TFunc<Int64>;
  const ALocate: TProbeLocateCallback;
  out AFrame: TIcsPreviewEnvFrame; out AResult: TGuiActionResult): Boolean;
var
  LBundle: TGuiProfileBundle;
  LControl: TGuiControlSpec;
  LEnv: TGuiEnvFingerprint;
  LSnap: TEffectiveActionSnapshot;
  LHasLease: Boolean;
  LLease: TGuiCalibrationLease;
  LBinding: TEhaiContextBinding;
begin
  AFrame := Default(TIcsPreviewEnvFrame);
  LBundle.Templates := nil;
  try
    AResult := ALocate(ARequest, AFrozenLease, AFrozenSeq, LBundle, LControl,
      LEnv, LSnap, LHasLease, LLease);
    Result := AResult.Verdict = gvOk;
    if not Result then
      Exit;
    if Assigned(AGetCurrentLease) and Assigned(AGetCurrentSeq) and
       ((not SameBoundLease(AFrozenLease, AGetCurrentLease())) or
        (AFrozenSeq <> AGetCurrentSeq())) then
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
      FormatEhaiScopeSlotV2(EffectiveGrantScopeHash(LSnap.ScopeHashV2, AFrozenLease, AFrozenSeq)),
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

function ExecuteExplicitSinglePointHover(const ARequest: TGuiActionRequest;
  const AOptions: TCandidateProbeOptions;
  const ADevice: IDesktopInputDevice; FLiveWindowGate: Boolean;
  const AFrozenLease: IBoundWindowLease; AFrozenSeq: Int64;
  const AGetCurrentLease: TFunc<IBoundWindowLease>;
  const AGetCurrentSeq: TFunc<Int64>;
  const ALocate: TProbeLocateCallback;
  const AVerifyFrozenLease: TFunc<IBoundWindowLease, Int64, Boolean>;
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
  LFrameRoot, LHoverGeo, LHitWnd, LHitRoot: HWND;
  LBindable: IDesktopInputTargetBindable;
  LGeoBindable: IDesktopInputGeometryBindable;
  LHoverVerdict: TGuiGateVerdict;
  LLeaseErr: string;
  LHoverBounds: TRect;
  LPrevCtx: DPI_AWARENESS_CONTEXT;
begin
  AFrame := Default(TIcsPreviewEnvFrame);
  AResult := Default(TGuiActionResult);
  LTrackEnabled := False;
  SystemParametersInfo(SPI_GETACTIVEWINDOWTRACKING, 0, @LTrackEnabled, 0);
  AActiveWindowTrackingWarning := LTrackEnabled;
  if not AOptions.AllowExplicitSinglePointHover then
  begin
    AResult.Verdict := gvCalibrationRejected;
    AResult.Message := 'HoverMove requires explicit single-point authorization';
    Exit(False);
  end;
  LBundle.Templates := nil;
  try
    AResult := ALocate(ARequest, AFrozenLease, AFrozenSeq, LBundle, LControl,
      LEnv, LSnap, LHasLease, LLease);
    if AResult.Verdict <> gvOk then
      Exit(False);
    if Assigned(AGetCurrentLease) and Assigned(AGetCurrentSeq) and
       ((not SameBoundLease(AFrozenLease, AGetCurrentLease())) or
        (AFrozenSeq <> AGetCurrentSeq())) then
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
      FormatEhaiScopeSlotV2(EffectiveGrantScopeHash(LSnap.ScopeHashV2, AFrozenLease, AFrozenSeq)),
      LBundle.Generation);
    AFrame := TIcsPreviewEnvFrame.CreateExploratory(
      LBinding,
      Format('Calibration probe -> %s', [ARequest.ControlKey]),
      Format('profile=%s scope=%s pt=(%d,%d)',
        [LBundle.ProfileKey, Copy(LSnap.ScopeHashV2, 1, 12),
         AResult.LocatedPoint.X, AResult.LocatedPoint.Y]),
      'Read-only hover probe; zero consumer.db writes and zero clicks',
      'control=' + ARequest.ControlKey);
    if ADevice = nil then
    begin
      AResult.Verdict := gvInputDispatchFailed;
      AResult.Message := 'no input device bound for hover probe';
      Exit(False);
    end;
    LFrameRoot := ResolveEffectiveFrameRoot(LEnv);
    LHoverGeo := ResolveEffectiveGeometryHwnd(LEnv, AFrozenLease);
    if Supports(ADevice, IDesktopInputTargetBindable, LBindable) then
    begin
      LBindable.BindTargetWindow(LFrameRoot);
      if Supports(ADevice, IDesktopInputGeometryBindable, LGeoBindable) then
        LGeoBindable.BindGeometryWindow(LHoverGeo);
    end;
    if Assigned(AVerifyFrozenLease) and (not AVerifyFrozenLease(AFrozenLease, AFrozenSeq)) then
    begin
      AResult.Verdict := gvContextChangedAfterConfirm;
      AResult.Message := 'bound window lease changed before hover';
      Exit(False);
    end;
    if not VerifyEnvMatchesBoundLease(AFrozenLease, LEnv, LLeaseErr) then
    begin
      AResult.Verdict := gvContextChangedAfterConfirm;
      AResult.Message := 'bound window geometry changed before hover: ' + LLeaseErr;
      Exit(False);
    end;
    if FLiveWindowGate and ((LFrameRoot = 0) or (not IsWindowVisible(LFrameRoot)) or
       IsIconic(LFrameRoot) or (GetForegroundWindow <> LFrameRoot)) then
    begin
      AResult.Verdict := gvWindowOccluded;
      AResult.Message := 'target lost foreground before hover';
      Exit(False);
    end;
    LHoverBounds := LEnv.ClientScreenRectPx;
    if LHoverBounds.IsEmpty then
      LHoverBounds := LEnv.WindowRect;
    if (not LHoverBounds.IsEmpty) and (not PtInRect(LHoverBounds, AResult.LocatedPoint)) then
    begin
      AResult.Verdict := gvGeometryOutOfBounds;
      AResult.Message := 'hover point outside current bound geometry';
      Exit(False);
    end;
    if FLiveWindowGate or ((LFrameRoot <> 0) and IsWindow(LFrameRoot)) then
    begin
      LPrevCtx := SetThreadDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
      try
        LHitWnd := WindowFromPoint(AResult.LocatedPoint);
        LHitRoot := 0;
        if LHitWnd <> 0 then
          LHitRoot := GetAncestor(LHitWnd, GA_ROOT);
      finally
        if NativeUInt(LPrevCtx) <> 0 then
          SetThreadDpiAwarenessContext(LPrevCtx);
      end;
      if (LHitWnd = 0) or (LHitRoot <> LFrameRoot) then
      begin
        AResult.Verdict := gvWindowOccluded;
        AResult.Message := 'hover point hit different top-level window';
        Exit(False);
      end;
      if (LHoverGeo <> 0) and (LHoverGeo <> LFrameRoot) and (LHitWnd <> LHoverGeo) and
         (not (IsWindow(LHoverGeo) and IsChild(LHoverGeo, LHitWnd))) then
      begin
        AResult.Verdict := gvWindowOccluded;
        AResult.Message := 'hover point hit outside bound geometry subtree';
        Exit(False);
      end;
    end;
    LHoverVerdict := ADevice.HoverMove(AResult.LocatedPoint);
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

end.
