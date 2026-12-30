{ ============================================================================
  DeepBase.VCL.HB.Splash.Painter - Shared Splash Types, Static Geometry/Queue
  Math, Desktop Partner Hooks, Layout/Chrome Helpers, and Offscreen Card Painter.

  Belongs to: DeepBaseVCL (sibling unit of DeepBase.VCL.HB.Splash).
  Extracted verbatim to keep DeepBase.VCL.HB.Splash.pas below 2,000 lines.
  ============================================================================ }

unit DeepBase.VCL.HB.Splash.Painter;

interface

uses
  System.SysUtils,
  System.Classes,
  System.Types,
  System.UITypes,
  System.Math,
  Winapi.Windows,
  Winapi.MultiMon,
  Winapi.GDIPAPI,
  Winapi.GDIPOBJ,
  Vcl.Graphics,
  Vcl.Forms,
  DeepBase.HB.Core,
  DeepBase.HB.Dock.Types,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.RenderInfra,
  DeepBase.VCL.HB.Controls;

type
  THbSplashSeverity = (ssInfo, ssSuccess, ssWarn, ssDanger);

  THbSplashAnchor = (
    saCenter,
    saBottomRight,
    saTopCenter,
    saTopLeft,
    saTopRight,
    saMiddleLeft,
    saMiddleRight,
    saBottomLeft,
    saBottomCenter
  );

  THbSplashSizePreset = (ssSmall, ssMedium, ssLarge, ssCustom);
  THbSplashSize = THbSplashSizePreset;

  THbSplashOpenMainEvent = procedure(Sender: TObject) of object;
  THbSplashQueueNavEvent = procedure(Sender: TObject; ADirection: Integer) of object;

  THbSplashAction = record
    ActionId: string;
    Caption: string;
    IsPrimary: Boolean;
    CloseOnClick: Boolean;
    OnClick: TNotifyEvent;
    class function Create(const AActionId, ACaption: string;
      AIsPrimary: Boolean = False; ACloseOnClick: Boolean = True;
      AOnClick: TNotifyEvent = nil): THbSplashAction; static;
  end;

  THbSplashActionEvent = procedure(Sender: TObject; const AActionId: string) of object;
  THbSplashObstacleQueryFunc = reference to function: TArray<TRect>;

  THbSplashOptions = record
    Title: string;
    Highlight: string;
    Description: string;
    HideCaption: string;
    OwnerForm: TCustomForm;
    ShowProgress: Boolean;
    MinWidthDip: Integer;
    Severity: THbSplashSeverity;
    Actions: TArray<THbSplashAction>;
    AutoCloseSec: Integer;
    AllowActivate: Boolean;
    Anchor: THbSplashAnchor;
    OnActionClick: THbSplashActionEvent;
    OnAutoClosed: TNotifyEvent;
    SizePreset: THbSplashSizePreset;
    ShowLiveClock: Boolean;
    OnOpenMainClick: THbSplashOpenMainEvent;
    OpenMainHint: string;
    FollowActiveMonitor: Boolean;
    MultiScroll: Boolean;
    QueueHint: string;
    QueueItems: TArray<THbSplashOptions>;
    TopMost: Boolean;
    AvoidRects: TArray<TRect>;
    class function Create(const ATitle, AHighlight, ADescription: string;
      AOwnerForm: TCustomForm = nil): THbSplashOptions; static;
  end;

  THbSplashLayoutInput = record
    Title: string;
    Highlight: string;
    Description: string;
    SizePreset: THbSplashSizePreset;
    MinWidthDip: Integer;
    ShowProgress: Boolean;
    ShowLiveClock: Boolean;
    HasOpenMain: Boolean;
    CountdownTotalMs: Double;
    Anchor: THbSplashAnchor;
    AnchorOffsetYDip: Single;
    OwnerForm: TCustomForm;
    AvoidRects: TArray<TRect>;
    EffectiveActions: TArray<THbSplashAction>;
    QueueTotal: Integer;
    QueueItems: TArray<THbSplashOptions>;
    Workarea: TRect;
    Ppi: Integer;
    Reposition: Boolean;
    CurrentLeft: Integer;
    CurrentTop: Integer;
  end;

  THbSplashLayoutResult = record
    Bounds: TRect;
    WidthDip: Single;
    HeightDip: Single;
    TitleRowH: Integer;
    QueueViewport: TRect;
    ActionRects: TArray<TRect>;
    HideBtnRect: TRect;
    SpinnerRect: TRect;
    ClockRect: TRect;
    OpenMainRect: TRect;
    QueuePrevRect: TRect;
    QueueNextRect: TRect;
    QueueDismissRect: TRect;
    QueueDismissAllRect: TRect;
    RadiusPx: Integer;
  end;

  THbSplashPaintInput = record
    Title: string;
    Highlight: string;
    Description: string;
    Severity: THbSplashSeverity;
    ShowProgress: Boolean;
    ShowLiveClock: Boolean;
    LastClockText: string;
    EffectiveActions: TArray<THbSplashAction>;
    ActionRects: TArray<TRect>;
    HoveredActionIdx: Integer;
    PressedActionIdx: Integer;
    OpenMainRect: TRect;
    OpenMainPressed: Boolean;
    ClockRect: TRect;
    SpinnerRect: TRect;
    SpinnerAngleDeg: Single;
    AnimPhase: Single;
    CountdownTotalMs: Double;
    CountdownRemainingMs: Double;
    QueueTotal: Integer;
    QueueIndex: Integer;
    QueueTargetIndex: Integer;
    QueueCursor: Double;
    QueueDir: Integer;
    QueueViewport: TRect;
    TitleRowH: Integer;
    QueueItems: TArray<THbSplashOptions>;
    QueueDismissRect: TRect;
    QueueDismissAllRect: TRect;
    QueuePrevRect: TRect;
    QueueNextRect: TRect;
    Ppi: Integer;
  end;

function HbSplashComputeOuterBorderColor(const ATokens: THbTokens; AIsDark: Boolean): TAlphaColor;
function HbSplashComputeAccentColor(const ATokens: THbTokens; ASeverity: THbSplashSeverity): TAlphaColor;
function HbSplashStepCountdownMs(ARemainingMs, ADeltaMs: Double; AIsHovered: Boolean): Double;
function HbSplashQueueAutoAdvanceStepMs(ACursor, ATargetIndex, AElapsedMs, AIntervalMs: Double): Double;
function HbSplashQueueEaseInOut(AT: Double): Double;
function HbSplashQueueArrivalIndex(ACursor, ATargetIndex: Double): Integer;
function HbSplashAnchorGrowsUpward(AAnchor: THbSplashAnchor): Boolean;
function HbSplashPresetWidthDip(APreset: THbSplashSizePreset; AMinWidthDip: Integer): Integer;
function HbSplashQueueSlideDurationMs: Double;
function HbSplashResolveAnchorRect(const AWorkarea: TRect; AAnchor: THbSplashAnchor;
  AWidthPx, AHeightPx, AMarginPx: Integer): TRect;
function HbSplashClampAnchorToWorkarea(const ACandidateRect, AWorkarea: TRect;
  ATargetDPI: Integer; AMarginDip: Single): TRect;
procedure HbSplashRegisterDesktopPartner(const AId: string;
  const AQuery: THbSplashObstacleQueryFunc; const AYieldHook: TProc);
procedure HbSplashUnregisterDesktopPartner(const AId: string);
function HbSplashCollectRegisteredObstacles: TArray<TRect>;
procedure HbSplashYieldRegisteredPartners;
procedure HbSplashClearDesktopPartners;
function HbSplashResolveOverlapFreeRect(const ACandidate, AWorkarea: TRect;
  AAnchor: THbSplashAnchor; const AObstacles: TArray<TRect>;
  ADPI: Integer; AGapDip: Single = 10.0; AMarginDip: Single = 8.0): TRect;
function HbSplashMeasureHighlightHeight(const AText: string; const ATokens: THbTokens;
  AScale: Single; AContentW: Integer): Integer;
function HbSplashMeasureDescriptionHeight(const AText: string; const ATokens: THbTokens;
  AScale: Single; AContentW: Integer): Integer;
function HbSplashComputeLayout(const AIn: THbSplashLayoutInput): THbSplashLayoutResult;
procedure HbSplashApplyWindowChrome(AHandle: HWND; AWidth, AHeight, ARadiusPx: Integer;
  var AUsesDwmCorners, AOwnsWindowRgn: Boolean;
  var ALastRgnW, ALastRgnH, ALastRgnRadius, ARgnCreateCount, ARgnCacheHitCount: Integer);
type
  THbSplashClickTarget = (sctNone, sctOpenMain, sctQueuePrev, sctQueueNext,
    sctQueueDismissAll, sctQueueDismiss, sctHide);

function HbSplashEnsureBackBuffer(var ABackBuffer: TBitmap; var AWidth, AHeight,
  AResizeCount: Integer; ANewWidth, ANewHeight: Integer): TCanvas;
procedure HbSplashResolveTargetSurface(AHandle: HWND; AOwnerForm: TCustomForm;
  AFollowActiveMonitor: Boolean; AFallbackPpi: Integer;
  out AWorkarea: TRect; out APpi: Integer);
procedure HbSplashApplyWindowShow(AForm: TCustomForm; AHandle: HWND;
  ALeft, ATop, AWidth, AHeight: Integer;
  AAllowActivate, ATopMost, AWasVisible: Boolean;
  LOldLeft, LOldTop, LOldWidth, LOldHeight: Integer; LOldTopMost: Boolean);
function HbSplashHitTestClickPoint(AX, AY: Integer; const AOpenMainRect, APrevRect,
  ANextRect, ADismissAllRect, ADismissRect, AHideRect: TRect): THbSplashClickTarget;
procedure HbSplashPaintCard(ADrawCanvas: TCanvas; const AClientRect: TRect;
  const AIn: THbSplashPaintInput);

implementation

type
  THbSplashHookEntry = record
    Id: string;
    Query: THbSplashObstacleQueryFunc;
    YieldHook: TProc;
  end;

var
  GSplashHooks: array of THbSplashHookEntry;

{ THbSplashAction }

class function THbSplashAction.Create(const AActionId, ACaption: string;
  AIsPrimary, ACloseOnClick: Boolean; AOnClick: TNotifyEvent): THbSplashAction;
begin
  Result := Default(THbSplashAction);
  Result.ActionId := AActionId;
  Result.Caption := ACaption;
  Result.IsPrimary := AIsPrimary;
  Result.CloseOnClick := ACloseOnClick;
  Result.OnClick := AOnClick;
end;

{ THbSplashOptions }

class function THbSplashOptions.Create(const ATitle, AHighlight, ADescription: string;
  AOwnerForm: TCustomForm): THbSplashOptions;
begin
  Result := Default(THbSplashOptions);
  Result.Title := ATitle;
  Result.Highlight := AHighlight;
  Result.Description := ADescription;
  Result.HideCaption := '隐藏';
  Result.OwnerForm := AOwnerForm;
  Result.ShowProgress := True;
  Result.MinWidthDip := 0;
  Result.Severity := ssInfo;
  Result.AllowActivate := False;
  Result.Anchor := saCenter;
  Result.SizePreset := ssMedium;
  Result.ShowLiveClock := False;
  Result.FollowActiveMonitor := True;
  Result.MultiScroll := False;
  Result.OpenMainHint := '打开主窗口';
  Result.QueueHint := '全部隐藏';
  Result.TopMost := (AOwnerForm = nil);
  Result.AvoidRects := nil;
end;

function HbSplashComputeOuterBorderColor(const ATokens: THbTokens; AIsDark: Boolean): TAlphaColor;
begin
  if AIsDark then
    Result := BlendAlphaColor(ATokens.Primary, TAlphaColor($FFFFFFFF), 0.30)
  else
    Result := BlendAlphaColor(ATokens.Ink, ATokens.Primary, 0.45);
end;

function HbSplashComputeAccentColor(const ATokens: THbTokens; ASeverity: THbSplashSeverity): TAlphaColor;
begin
  case ASeverity of
    ssSuccess: Result := ATokens.Success;
    ssWarn:    Result := ATokens.Warning;
    ssDanger:  Result := ATokens.Danger;
  else
    Result := ATokens.Primary;
  end;
end;

function HbSplashStepCountdownMs(ARemainingMs, ADeltaMs: Double; AIsHovered: Boolean): Double;
begin
  if ARemainingMs <= 0.0 then
    Exit(0.0);
  if AIsHovered or (ADeltaMs <= 0.0) then
    Exit(ARemainingMs);
  Result := Max(0.0, ARemainingMs - ADeltaMs);
end;

function HbSplashQueueAutoAdvanceStepMs(ACursor, ATargetIndex, AElapsedMs, AIntervalMs: Double): Double;
begin
  Result := ATargetIndex;
  if AIntervalMs <= 0.0 then
    Exit;
  if AElapsedMs <= 0.0 then
    Exit(ACursor);
  if AElapsedMs < AIntervalMs then
    Result := ACursor + (ATargetIndex - ACursor) * HbSplashQueueEaseInOut(AElapsedMs / AIntervalMs);
end;

function HbSplashQueueEaseInOut(AT: Double): Double;
begin
  if AT <= 0.0 then
    Exit(0.0);
  if AT >= 1.0 then
    Exit(1.0);
  if AT < 0.5 then
    Result := 4.0 * AT * AT * AT
  else
    Result := 1.0 - IntPower(-2.0 * AT + 2.0, 3) / 2.0;
end;

function HbSplashQueueArrivalIndex(ACursor, ATargetIndex: Double): Integer;
begin
  Result := Trunc(IfThen(ACursor >= ATargetIndex - 0.5, ATargetIndex, ACursor));
end;

function HbSplashAnchorGrowsUpward(AAnchor: THbSplashAnchor): Boolean;
begin
  Result := AAnchor in [saBottomRight, saBottomLeft, saBottomCenter];
end;

function HbSplashPresetWidthDip(APreset: THbSplashSizePreset; AMinWidthDip: Integer): Integer;
begin
  if AMinWidthDip > 0 then
    Exit(AMinWidthDip);
  case APreset of
    ssSmall: Result := 300;
    ssMedium: Result := 400;
    ssLarge: Result := 540;
  else
    Result := 440;
  end;
end;

function HbSplashQueueSlideDurationMs: Double;
begin
  Result := 260.0;
end;

function HbSplashResolveAnchorRect(const AWorkarea: TRect; AAnchor: THbSplashAnchor;
  AWidthPx, AHeightPx, AMarginPx: Integer): TRect;
const
  HAligns: array [THbSplashAnchor] of Integer = (0, 1, 0, -1, 1, -1, 1, -1, 0);
  VAligns: array [THbSplashAnchor] of Integer = (0, 1, -1, -1, -1, 0, 0, 1, 1);
begin
  Result := THbMonitorGuardMath.ResolveGridAnchorRect(
    AWorkarea, HAligns[AAnchor], VAligns[AAnchor], AWidthPx, AHeightPx, AMarginPx);
end;

function HbSplashClampAnchorToWorkarea(const ACandidateRect, AWorkarea: TRect;
  ATargetDPI: Integer; AMarginDip: Single): TRect;
begin
  Result := THbMonitorGuardMath.ClampOverlayToWorkarea(ACandidateRect, AWorkarea, ATargetDPI, AMarginDip);
end;

procedure HbSplashRegisterDesktopPartner(const AId: string;
  const AQuery: THbSplashObstacleQueryFunc; const AYieldHook: TProc);
var
  I: Integer;
begin
  for I := 0 to High(GSplashHooks) do
    if SameText(GSplashHooks[I].Id, AId) then
    begin
      GSplashHooks[I].Query := AQuery;
      GSplashHooks[I].YieldHook := AYieldHook;
      Exit;
    end;
  I := Length(GSplashHooks);
  SetLength(GSplashHooks, I + 1);
  GSplashHooks[I].Id := AId;
  GSplashHooks[I].Query := AQuery;
  GSplashHooks[I].YieldHook := AYieldHook;
end;

procedure HbSplashUnregisterDesktopPartner(const AId: string);
var
  I: Integer;
begin
  for I := 0 to High(GSplashHooks) do
    if SameText(GSplashHooks[I].Id, AId) then
    begin
      GSplashHooks[I].Query := nil;
      GSplashHooks[I].YieldHook := nil;
    end;
end;

function HbSplashCollectRegisteredObstacles: TArray<TRect>;
var
  I, J, K: Integer;
  LPart: TArray<TRect>;
begin
  Result := nil;
  for I := 0 to High(GSplashHooks) do
    if Assigned(GSplashHooks[I].Query) then
    begin
      LPart := GSplashHooks[I].Query();
      if Length(LPart) = 0 then Continue;
      K := Length(Result);
      SetLength(Result, K + Length(LPart));
      for J := 0 to High(LPart) do
        Result[K + J] := LPart[J];
    end;
end;

procedure HbSplashYieldRegisteredPartners;
var
  I: Integer;
begin
  for I := 0 to High(GSplashHooks) do
    if Assigned(GSplashHooks[I].YieldHook) then
      GSplashHooks[I].YieldHook();
end;

procedure HbSplashClearDesktopPartners;
begin
  GSplashHooks := nil;
end;

function HbSplashResolveOverlapFreeRect(const ACandidate, AWorkarea: TRect;
  AAnchor: THbSplashAnchor; const AObstacles: TArray<TRect>;
  ADPI: Integer; AGapDip, AMarginDip: Single): TRect;
var
  Scale: Single;
  BaseRect: TRect;
begin
  if ADPI <= 0 then ADPI := 96;
  Scale := ADPI / 96.0;
  BaseRect := HbSplashResolveAnchorRect(AWorkarea, AAnchor, Max(1, ACandidate.Width),
    Max(1, ACandidate.Height), Max(Round(16 * Scale), Max(0, Round(AMarginDip * Scale))));
  Result := THbMonitorGuardMath.ResolveNonOverlappingRect(ACandidate, BaseRect, AWorkarea,
    HbSplashAnchorGrowsUpward(AAnchor), AAnchor in [saTopRight, saMiddleRight, saBottomRight],
    AObstacles, ADPI, AGapDip, AMarginDip);
end;

function HbSplashMeasureHighlightHeight(const AText: string; const ATokens: THbTokens;
  AScale: Single; AContentW: Integer): Integer;
var
  LSz: TSize;
begin
  if Trim(AText) = '' then
    Exit(0);
  LSz := THbTextMeasureCache.MeasureText(0, AText, ATokens.FontFamily,
    ATokens.SizeM * AScale, 1, Max(80, AContentW - Round(24 * AScale)), True);
  Result := Max(Round(34 * AScale), LSz.cy + Round(16 * AScale));
end;

function HbSplashMeasureDescriptionHeight(const AText: string; const ATokens: THbTokens;
  AScale: Single; AContentW: Integer): Integer;
var
  LSz: TSize;
begin
  if Trim(AText) = '' then
    Exit(0);
  LSz := THbTextMeasureCache.MeasureText(0, AText, ATokens.FontFamily,
    ATokens.SizeS * AScale, 0, AContentW, True);
  Result := Max(Round(20 * AScale), LSz.cy + Round(6 * AScale));
end;

function HbSplashComputeLayout(const AIn: THbSplashLayoutInput): THbSplashLayoutResult;
var
  LPpi: Integer;
  LScale: Single;
  LTok: THbTokens;
  LW, LH, LPadX, LPadY, LTitleH, LHighlightH, LDescH, LBarH, LActionsH, LCountdownH, LQueueTop: Integer;
  LBtnW, LBtnH, LBtnGap: Integer;
  LContentW: Integer;
  LSz: TSize;
  LHostRect, LBounds: TRect;
  LLeft, LTop, LBtnTop, LBtnX, LBtnY: Integer;
  I, LActionRowStartY: Integer;
  LWidths: TArray<Integer>;
begin
  Result := Default(THbSplashLayoutResult);
  LPpi := Max(96, AIn.Ppi);
  LScale := LPpi / 96.0;
  LTok := THbTheme.Tokens;

  LPadX := Round(24 * LScale);
  LPadY := Round(20 * LScale);

  LW := Round(HbSplashPresetWidthDip(AIn.SizePreset, AIn.MinWidthDip) * LScale);
  LW := EnsureRange(LW, Round(256 * LScale),
    Max(Round(320 * LScale), Round(AIn.Workarea.Width * 0.55)));
  LContentW := Max(Round(200 * LScale), LW - LPadX * 2);

  LBtnH := Round(28 * LScale);
  LBtnGap := Round(8 * LScale);
  SetLength(LWidths, Length(AIn.EffectiveActions));
  for I := 0 to High(AIn.EffectiveActions) do
  begin
    LSz := THbTextMeasureCache.MeasureText(0, AIn.EffectiveActions[I].Caption, LTok.FontFamily,
      LTok.SizeS * LScale, 1, LContentW, False);
    LWidths[I] := Max(Round(62 * LScale), LSz.cx + Round(24 * LScale));
  end;

  if Length(AIn.EffectiveActions) = 1 then
    LBtnW := LWidths[0]
  else
    LBtnW := 0;

  LSz := THbTextMeasureCache.MeasureText(0, AIn.Title, LTok.FontFamily,
    LTok.SizeL * LScale, 1,
    Max(80, LContentW - LBtnW - Round(42 * LScale)), True);
  LTitleH := Max(LBtnH, LSz.cy + Round(4 * LScale));

  LHighlightH := HbSplashMeasureHighlightHeight(AIn.Highlight, LTok, LScale, LContentW);
  LDescH := HbSplashMeasureDescriptionHeight(AIn.Description, LTok, LScale, LContentW);

  if (AIn.QueueTotal > 1) and (Length(AIn.QueueItems) > 0) then
    for I := 0 to High(AIn.QueueItems) do
    begin
      LSz := THbTextMeasureCache.MeasureText(0, AIn.QueueItems[I].Title, LTok.FontFamily,
        LTok.SizeL * LScale, 1, Max(80, LContentW - LBtnW - Round(42 * LScale)), True);
      LTitleH := Max(LTitleH, Max(LBtnH, LSz.cy + Round(4 * LScale)));
      LHighlightH := Max(LHighlightH,
        HbSplashMeasureHighlightHeight(AIn.QueueItems[I].Highlight, LTok, LScale, LContentW));
      LDescH := Max(LDescH,
        HbSplashMeasureDescriptionHeight(AIn.QueueItems[I].Description, LTok, LScale, LContentW));
    end;

  if AIn.ShowProgress then
    LBarH := Round(7 * LScale)
  else
    LBarH := 0;

  if Length(AIn.EffectiveActions) > 1 then
    LActionsH := LBtnH
  else
    LActionsH := 0;

  if AIn.CountdownTotalMs > 0 then
    LCountdownH := Round(6 * LScale)
  else
    LCountdownH := 0;

  LH := LPadY + LTitleH;
  if LHighlightH > 0 then
    Inc(LH, Round(12 * LScale) + LHighlightH);
  if LDescH > 0 then
    Inc(LH, Round(10 * LScale) + LDescH);
  Result.TitleRowH := LTitleH;
  Result.QueueViewport := Rect(LPadX, LPadY + LTitleH, LPadX + LContentW, LH);
  if LBarH > 0 then
    Inc(LH, Round(16 * LScale) + LBarH);
  if LActionsH > 0 then
    Inc(LH, Round(14 * LScale) + LActionsH);
  Inc(LH, LPadY + LCountdownH);
  if AIn.QueueTotal > 1 then
    Inc(LH, Round(10 * LScale) + Round(26 * LScale));
  LH := EnsureRange(LH, Round(116 * LScale), Max(Round(240 * LScale), Round(AIn.Workarea.Height * 0.6)));

  if AIn.Reposition then
  begin
    if AIn.Anchor = saCenter then
    begin
      if (AIn.AnchorOffsetYDip = 0.0) and (AIn.OwnerForm <> nil) and AIn.OwnerForm.Visible and
         AIn.OwnerForm.HandleAllocated and (not IsIconic(AIn.OwnerForm.Handle)) then
      begin
        GetWindowRect(AIn.OwnerForm.Handle, LHostRect);
        LLeft := LHostRect.Left + (LHostRect.Width - LW) div 2;
        LTop := LHostRect.Top + (LHostRect.Height - LH) div 2;
      end
      else
      begin
        LBounds := HbSplashResolveAnchorRect(AIn.Workarea, AIn.Anchor, LW, LH, Round(16 * LScale));
        if AIn.AnchorOffsetYDip <> 0.0 then
          LBounds.Top := LBounds.Top + Round(AIn.AnchorOffsetYDip * LScale);
        LLeft := LBounds.Left;
        LTop := LBounds.Top;
      end;
    end
    else
    begin
      LBounds := HbSplashResolveAnchorRect(AIn.Workarea, AIn.Anchor, LW, LH, Round(16 * LScale));
      if AIn.AnchorOffsetYDip <> 0.0 then
      begin
        if HbSplashAnchorGrowsUpward(AIn.Anchor) then
          LBounds.Top := LBounds.Top - Round(AIn.AnchorOffsetYDip * LScale)
        else
          LBounds.Top := LBounds.Top + Round(AIn.AnchorOffsetYDip * LScale);
      end;
      LLeft := LBounds.Left;
      LTop := LBounds.Top;
    end;
    if Length(AIn.AvoidRects) > 0 then
      LBounds := HbSplashResolveOverlapFreeRect(Rect(LLeft, LTop, LLeft + LW, LTop + LH),
        AIn.Workarea, AIn.Anchor, AIn.AvoidRects, LPpi, 10.0, 8.0)
    else
      LBounds := THbMonitorGuardMath.ClampOverlayToWorkarea(
        Rect(LLeft, LTop, LLeft + LW, LTop + LH), AIn.Workarea, LPpi, 8.0);
    Result.Bounds := LBounds;
  end
  else
    Result.Bounds := Rect(AIn.CurrentLeft, AIn.CurrentTop, AIn.CurrentLeft + LW, AIn.CurrentTop + LH);

  Result.WidthDip := Result.Bounds.Width / Max(1.0, LScale);
  Result.HeightDip := Result.Bounds.Height / Max(1.0, LScale);

  SetLength(Result.ActionRects, Length(AIn.EffectiveActions));
  if Length(AIn.EffectiveActions) = 1 then
  begin
    LBtnTop := LPadY + Max(0, (LTitleH - LBtnH) div 2);
    Result.ActionRects[0] := Rect(LW - LPadX - LWidths[0], LBtnTop, LW - LPadX, LBtnTop + LBtnH);
    Result.HideBtnRect := Result.ActionRects[0];
  end
  else if Length(AIn.EffectiveActions) > 1 then
  begin
    LActionRowStartY := LH - LPadY - LCountdownH - LBtnH;
    LBtnX := LW - LPadX;
    for I := High(AIn.EffectiveActions) downto 0 do
    begin
      LBtnY := LActionRowStartY;
      Result.ActionRects[I] := Rect(LBtnX - LWidths[I], LBtnY, LBtnX, LBtnY + LBtnH);
      LBtnX := Result.ActionRects[I].Left - LBtnGap;
    end;
    Result.HideBtnRect := Result.ActionRects[High(Result.ActionRects)];
  end
  else
    Result.HideBtnRect := TRect.Empty;

  Result.SpinnerRect := Rect(LPadX, LPadY + Max(0, (LTitleH - Round(20 * LScale)) div 2),
    LPadX + Round(20 * LScale),
    LPadY + Max(0, (LTitleH - Round(20 * LScale)) div 2) + Round(20 * LScale));

  Result.ClockRect := TRect.Empty;
  Result.OpenMainRect := TRect.Empty;
  Result.QueuePrevRect := TRect.Empty;
  Result.QueueNextRect := TRect.Empty;
  Result.QueueDismissRect := TRect.Empty;
  Result.QueueDismissAllRect := TRect.Empty;
  if AIn.ShowLiveClock or AIn.HasOpenMain then
  begin
    if AIn.HasOpenMain then
    begin
      if (Length(AIn.EffectiveActions) = 1) and (Length(Result.ActionRects) = 1) then
        Result.OpenMainRect := Rect(Result.ActionRects[0].Left - Round(8 * LScale) - Round(28 * LScale), LPadY,
          Result.ActionRects[0].Left - Round(8 * LScale), LPadY + Round(28 * LScale))
      else
        Result.OpenMainRect := Rect(LW - LPadX - Round(28 * LScale), LPadY,
          LW - LPadX, LPadY + Round(28 * LScale));
    end;
    if AIn.ShowLiveClock then
    begin
      if Result.OpenMainRect.IsEmpty then
        Result.ClockRect := Rect(LW - LPadX - Round(72 * LScale), LPadY,
          LW - LPadX, LPadY + Round(28 * LScale))
      else
        Result.ClockRect := Rect(Result.OpenMainRect.Left - Round(6 * LScale) - Round(72 * LScale), LPadY,
          Result.OpenMainRect.Left - Round(6 * LScale), LPadY + Round(28 * LScale));
    end;
  end;
  if AIn.QueueTotal > 1 then
  begin
    LQueueTop := LH - LPadY - LCountdownH - Round(26 * LScale);
    if Length(AIn.EffectiveActions) > 1 then
      Dec(LQueueTop, LBtnH + Round(10 * LScale));
    Result.QueueDismissRect := Rect(LPadX, LQueueTop, LPadX + Round(72 * LScale),
      LQueueTop + Round(26 * LScale));
    Result.QueueDismissAllRect := Rect(Result.QueueDismissRect.Right + Round(8 * LScale), LQueueTop,
      Result.QueueDismissRect.Right + Round(8 * LScale) + Round(84 * LScale),
      LQueueTop + Round(26 * LScale));
    Result.QueueNextRect := Rect(LW - LPadX - Round(28 * LScale), LQueueTop,
      LW - LPadX, LQueueTop + Round(26 * LScale));
    Result.QueuePrevRect := Rect(Result.QueueNextRect.Left - Round(6 * LScale) - Round(28 * LScale), LQueueTop,
      Result.QueueNextRect.Left - Round(6 * LScale), LQueueTop + Round(26 * LScale));
  end;

  Result.RadiusPx := Round(LTok.RadiusL * LScale);
end;

procedure HbSplashApplyWindowChrome(AHandle: HWND; AWidth, AHeight, ARadiusPx: Integer;
  var AUsesDwmCorners, AOwnsWindowRgn: Boolean;
  var ALastRgnW, ALastRgnH, ALastRgnRadius, ARgnCreateCount, ARgnCacheHitCount: Integer);
var
  LRgn: HRGN;
begin
  if AHandle = 0 then Exit;
  if HbTrySetDwmRoundedCorners(AHandle) then
  begin
    if AUsesDwmCorners and (ALastRgnW = AWidth) and (ALastRgnH = AHeight) and
       (ALastRgnRadius = ARadiusPx) then
      Inc(ARgnCacheHitCount)
    else
    begin
      SetWindowRgn(AHandle, 0, True);
      AUsesDwmCorners := True;
      AOwnsWindowRgn := False;
      ALastRgnW := AWidth;
      ALastRgnH := AHeight;
      ALastRgnRadius := ARadiusPx;
    end;
  end
  else
  begin
    AUsesDwmCorners := False;
    if (ALastRgnW = AWidth) and (ALastRgnH = AHeight) and
       (ALastRgnRadius = ARadiusPx) and AOwnsWindowRgn then
    begin
      Inc(ARgnCacheHitCount);
      Exit;
    end;
    LRgn := CreateRoundRectRgn(0, 0, AWidth + 1, AHeight + 1, ARadiusPx * 2, ARadiusPx * 2);
    Inc(ARgnCreateCount);
    if LRgn <> 0 then
    begin
      if SetWindowRgn(AHandle, LRgn, True) <> 0 then
      begin
        AOwnsWindowRgn := True;
        ALastRgnW := AWidth;
        ALastRgnH := AHeight;
        ALastRgnRadius := ARadiusPx;
      end
      else
        DeleteObject(LRgn);
    end;
  end;
end;

procedure HbSplashPaintCard(ADrawCanvas: TCanvas; const AClientRect: TRect;
  const AIn: THbSplashPaintInput);
var
  LTok: THbTokens;
  LPpi, LClientW, LClientH: Integer;
  LScale: Single;
  LScope: THbPaintScope;
  LIsDark: Boolean;
  LPadX, LPadY, LContentW, LCurY, LBtnW, LBtnH, LTitleH, LTitleRight, LTitleLeft: Integer;
  LRadius, LOuterBorderW, LInset, LInnerInset: Single;
  LCardRect, LInnerRect, LPillRect, LBtnRectF, LTrackRect, LThumbRect, LSpinnerRectF, LGripRect, LCountdownRect: TGPRectF;
  LPath: TGPGraphicsPath;
  LBrush: TGPSolidBrush;
  LPen: TGPPen;
  LTextRect: TRect;
  LDC: HDC;
  LFont, LOldFont: HFONT;
  LPrevBk: Integer;
  LThumbW, LThumbX, LPhase2, LEased, LPulse, LDotSz, LHaloSz, LDotCX, LDotCY, LCountRatio: Single;
  LSz: TSize;
  LBorderColor, LInnerBorderColor, LGripColor, LPillBg, LPillBorder, LTrackBg, LHaloColor, LAccentColor: TAlphaColor;
  LBtnFill, LBtnBorder, LBtnInk: TAlphaColor;
  I: Integer;
  LIsPrimary, LIsHover, LIsPress: Boolean;
  LQueueText, LSlideTitle, LSlideHighlight, LSlideDescription: string;
  LQueueShift, LQueueStep, LQueueSlideCount, LQueueI, LQueueDcSave: Integer;
  LSlideIdx, LSlideDy: array [0 .. 1] of Integer;
  LQueueState: GraphicsState;

  procedure ResolveSlideTexts(AIdx: Integer; out ATitle, AHighlight, ADescription: string);
  begin
    ATitle := AIn.Title;
    AHighlight := AIn.Highlight;
    ADescription := AIn.Description;
    if (AIdx >= 0) and (AIdx < Length(AIn.QueueItems)) and (AIdx <> AIn.QueueIndex) then
    begin
      ATitle := AIn.QueueItems[AIdx].Title;
      AHighlight := AIn.QueueItems[AIdx].Highlight;
      ADescription := AIn.QueueItems[AIdx].Description;
    end;
  end;

begin
  LClientW := AClientRect.Width;
  LClientH := AClientRect.Height;
  LQueueSlideCount := 1;
  LSlideIdx[0] := AIn.QueueIndex;
  LSlideDy[0] := 0;
  LQueueStep := Max(1, AIn.QueueViewport.Height);
  if (AIn.QueueTotal > 1) and (AIn.QueueTargetIndex >= 0) and (not AIn.QueueViewport.IsEmpty) then
  begin
    LQueueShift := -AIn.QueueDir * Round(Abs(AIn.QueueCursor - AIn.QueueIndex) * LQueueStep);
    LSlideDy[0] := LQueueShift;
    LSlideIdx[1] := AIn.QueueTargetIndex;
    LSlideDy[1] := LQueueShift + AIn.QueueDir * LQueueStep;
    LQueueSlideCount := 2;
  end;
  LTok := THbTheme.Tokens;
  LPpi := Max(96, AIn.Ppi);
  LScale := LPpi / 96.0;
  LIsDark := THbTheme.IsDarkSurface;
  LAccentColor := HbSplashComputeAccentColor(LTok, AIn.Severity);

  LPadX := Round(24 * LScale);
  LPadY := Round(20 * LScale);
  LContentW := Max(80, LClientW - LPadX * 2);
  LBtnH := Round(28 * LScale);
  LRadius := LTok.RadiusL * LScale;
  LOuterBorderW := Max(2.0, 2.0 * LScale);

  if (Length(AIn.EffectiveActions) = 1) and (Length(AIn.ActionRects) = 1) then
  begin
    LBtnW := AIn.ActionRects[0].Width;
    LTitleRight := AIn.ActionRects[0].Left - Round(10 * LScale);
  end
  else
  begin
    LBtnW := 0;
    LTitleRight := LClientW - LPadX;
  end;

  LBorderColor := HbSplashComputeOuterBorderColor(LTok, LIsDark);
  if LIsDark then
  begin
    LInnerBorderColor := BlendAlphaColor(LTok.SurfaceAlt, TAlphaColor($FFFFFFFF), 0.18);
    LGripColor := BlendAlphaColor(LTok.SurfaceAlt, TAlphaColor($FFFFFFFF), 0.28);
    LPillBg := BlendAlphaColor(LTok.SurfaceAlt, LAccentColor, 0.16);
    LPillBorder := BlendAlphaColor(LTok.Border, LAccentColor, 0.42);
    LTrackBg := BlendAlphaColor(LTok.Surface, LTok.Border, 0.50);
  end
  else
  begin
    LInnerBorderColor := BlendAlphaColor(LTok.SurfaceAlt, LAccentColor, 0.24);
    LGripColor := BlendAlphaColor(LTok.SurfaceAlt, LTok.Ink, 0.22);
    LPillBg := LTok.Soft;
    LPillBorder := BlendAlphaColor(LTok.Border, LAccentColor, 0.28);
    LTrackBg := BlendAlphaColor(LTok.Surface, LTok.Border, 0.65);
  end;

  ADrawCanvas.Brush.Style := bsSolid;
  ADrawCanvas.Brush.Color := AlphaColorToColor(LTok.SurfaceAlt);
  ADrawCanvas.FillRect(AClientRect);

  LScope := THbPaintScope.BeginPaint(ADrawCanvas, AClientRect);
  try
    LScope.Graphics.SetSmoothingMode(SmoothingModeAntiAlias);
    LScope.Graphics.SetPixelOffsetMode(PixelOffsetModeHalf);

    LInset := LOuterBorderW * 0.5;
    LCardRect := MakeRect(LInset, LInset, Max(4.0, LClientW - LOuterBorderW), Max(4.0, LClientH - LOuterBorderW));
    LPath := HbCreateRoundRectPath(LCardRect, Max(2.0, LRadius - LInset));
    try
      LBrush := THbGdiPlusScratchpad.SolidBrush(ColorToARGB(LTok.SurfaceAlt));
      LScope.Graphics.FillPath(LBrush, LPath);

      LScope.Graphics.SetClip(LPath);
      LBrush := THbGdiPlusScratchpad.SolidBrush(ColorToARGB(LAccentColor));
      LScope.Graphics.FillRectangle(LBrush,
        MakeRect(0.0, 0.0, Single(LClientW), Max(3.0, 3.5 * LScale)));

      if AIn.CountdownTotalMs > 0.0 then
      begin
        LCountRatio := EnsureRange(Single(AIn.CountdownRemainingMs / AIn.CountdownTotalMs), 0.0, 1.0);
        LCountdownRect := MakeRect(0.0, Single(LClientH) - Max(3.0, 3.5 * LScale),
          Single(LClientW) * LCountRatio, Max(3.0, 3.5 * LScale));
        LScope.Graphics.FillRectangle(LBrush, LCountdownRect);
      end;
      LScope.Graphics.ResetClip;

      LPen := THbGdiPlusScratchpad.Pen(ColorToARGB(LBorderColor), LOuterBorderW);
      LScope.Graphics.DrawPath(LPen, LPath);
    finally
      LPath.Free;
    end;

    LInnerInset := LOuterBorderW + Max(1.0, LScale * 0.75);
    LInnerRect := MakeRect(LInnerInset, LInnerInset,
      Max(4.0, LClientW - LInnerInset * 2.0),
      Max(4.0, LClientH - LInnerInset * 2.0));
    LPath := HbCreateRoundRectPath(LInnerRect, Max(2.0, LRadius - LInnerInset));
    try
      LPen := THbGdiPlusScratchpad.Pen(ColorToARGB(LInnerBorderColor), Max(1.0, LScale * 0.85));
      LScope.Graphics.DrawPath(LPen, LPath);
    finally
      LPath.Free;
    end;

    LGripRect := MakeRect((LClientW - 36.0 * LScale) * 0.5, Max(6.0, 7.5 * LScale),
      36.0 * LScale, Max(2.5, 3.0 * LScale));
    LPath := HbCreateRoundRectPath(LGripRect, LGripRect.Height * 0.5);
    try
      LBrush := THbGdiPlusScratchpad.SolidBrush(ColorToARGB(LGripColor));
      LScope.Graphics.FillPath(LBrush, LPath);
    finally
      LPath.Free;
    end;

    LSz := THbTextMeasureCache.MeasureText(0, AIn.Title, LTok.FontFamily,
      LTok.SizeL * LScale, 1, Max(80, LContentW - LBtnW - Round(42 * LScale)), True);
    LTitleH := Max(LBtnH, LSz.cy + Round(4 * LScale));
    if (AIn.QueueTotal > 1) and (AIn.TitleRowH > 0) then
      LTitleH := AIn.TitleRowH;

    LSpinnerRectF := MakeRect(
      Single(AIn.SpinnerRect.Left) + 1.5 * LScale,
      Single(AIn.SpinnerRect.Top) + 1.5 * LScale,
      Max(8.0, Single(AIn.SpinnerRect.Width) - 3.0 * LScale),
      Max(8.0, Single(AIn.SpinnerRect.Height) - 3.0 * LScale));
    LPen := THbGdiPlusScratchpad.Pen(ColorToARGB(LTrackBg), Max(2.0, 2.5 * LScale));
    LScope.Graphics.DrawEllipse(LPen, LSpinnerRectF);
    LPen := THbGdiPlusScratchpad.Pen(ColorToARGB(LAccentColor), Max(2.0, 2.5 * LScale));
    LPen.SetStartCap(LineCapRound);
    LPen.SetEndCap(LineCapRound);
    try
      if AIn.ShowProgress then
        LScope.Graphics.DrawArc(LPen, LSpinnerRectF, AIn.SpinnerAngleDeg, 250.0)
      else
        LScope.Graphics.DrawEllipse(LPen, LSpinnerRectF);
    finally
      LPen.SetStartCap(LineCapFlat);
      LPen.SetEndCap(LineCapFlat);
    end;

    if not AIn.OpenMainRect.IsEmpty then
    begin
      LBtnRectF := MakeRect(Single(AIn.OpenMainRect.Left), Single(AIn.OpenMainRect.Top),
        Single(AIn.OpenMainRect.Width), Single(AIn.OpenMainRect.Height));
      LPath := HbCreateRoundRectPath(LBtnRectF, Min(LBtnRectF.Width, LBtnRectF.Height) * 0.28);
      try
        if AIn.OpenMainPressed then
          LBtnFill := BlendAlphaColor(LTok.Soft, LAccentColor, 0.30)
        else
          LBtnFill := BlendAlphaColor(LTok.Surface, LTok.SurfaceAlt, 0.5);
        LBrush := THbGdiPlusScratchpad.SolidBrush(ColorToARGB(LBtnFill));
        LScope.Graphics.FillPath(LBrush, LPath);
        LPen := THbGdiPlusScratchpad.Pen(ColorToARGB(LTok.Border), Max(1.0, LScale * 0.85));
        LScope.Graphics.DrawPath(LPen, LPath);
      finally
        LPath.Free;
      end;
      HbDrawVectorIcon(LScope.Graphics,
        MakeRect(LBtnRectF.X + LBtnRectF.Width * 0.22, LBtnRectF.Y + LBtnRectF.Height * 0.22,
          LBtnRectF.Width * 0.56, LBtnRectF.Height * 0.56),
        'external-link', LTok.Ink, Max(1.2, 1.6 * LScale));
    end;

    if AIn.QueueTotal > 1 then
    begin
      for I := 0 to 3 do
      begin
        case I of
          0: LBtnRectF := MakeRect(Single(AIn.QueueDismissRect.Left), Single(AIn.QueueDismissRect.Top),
                 Single(AIn.QueueDismissRect.Width), Single(AIn.QueueDismissRect.Height));
          1: LBtnRectF := MakeRect(Single(AIn.QueueDismissAllRect.Left), Single(AIn.QueueDismissAllRect.Top),
                 Single(AIn.QueueDismissAllRect.Width), Single(AIn.QueueDismissAllRect.Height));
          2: LBtnRectF := MakeRect(Single(AIn.QueuePrevRect.Left), Single(AIn.QueuePrevRect.Top),
                 Single(AIn.QueuePrevRect.Width), Single(AIn.QueuePrevRect.Height));
        else
          LBtnRectF := MakeRect(Single(AIn.QueueNextRect.Left), Single(AIn.QueueNextRect.Top),
                 Single(AIn.QueueNextRect.Width), Single(AIn.QueueNextRect.Height));
        end;
        if LBtnRectF.Width <= 0 then
          Continue;
        LPath := HbCreateRoundRectPath(LBtnRectF, LBtnRectF.Height * 0.5);
        try
          LBrush := THbGdiPlusScratchpad.SolidBrush(ColorToARGB(BlendAlphaColor(LTok.Soft, LTok.Surface, 0.5)));
          LScope.Graphics.FillPath(LBrush, LPath);
          LPen := THbGdiPlusScratchpad.Pen(ColorToARGB(LTok.Border), Max(1.0, LScale * 0.85));
          LScope.Graphics.DrawPath(LPen, LPath);
        finally
          LPath.Free;
        end;
      end;
    end;

    for I := 0 to Min(High(AIn.ActionRects), High(AIn.EffectiveActions)) do
    begin
      LIsPrimary := AIn.EffectiveActions[I].IsPrimary;
      LIsHover := (I = AIn.HoveredActionIdx);
      LIsPress := (I = AIn.PressedActionIdx);
      if LIsPrimary then
      begin
        LBtnFill := LAccentColor;
        if LIsPress then
          LBtnFill := BlendAlphaColor(LAccentColor, TAlphaColor($FF000000), 0.18)
        else if LIsHover then
          LBtnFill := BlendAlphaColor(LAccentColor, TAlphaColor($FFFFFFFF), 0.14);
        LBtnBorder := LBtnFill;
      end
      else if LIsDark then
      begin
        if LIsPress then
          LBtnFill := BlendAlphaColor(LTok.SurfaceAlt, LAccentColor, 0.30)
        else if LIsHover then
          LBtnFill := BlendAlphaColor(LTok.SurfaceAlt, LAccentColor, 0.20)
        else
          LBtnFill := BlendAlphaColor(LTok.Surface, LTok.SurfaceAlt, 0.35);
        if LIsHover or LIsPress then LBtnBorder := LAccentColor else LBtnBorder := LTok.Border;
      end
      else
      begin
        if LIsPress then
          LBtnFill := BlendAlphaColor(LTok.Soft, LAccentColor, 0.22)
        else if LIsHover then
          LBtnFill := LTok.Soft
        else
          LBtnFill := LTok.Surface;
        if LIsHover or LIsPress then LBtnBorder := LAccentColor else LBtnBorder := LTok.Border;
      end;

      LBtnRectF := MakeRect(
        Single(AIn.ActionRects[I].Left) + 0.5,
        Single(AIn.ActionRects[I].Top) + 0.5,
        Max(4.0, Single(AIn.ActionRects[I].Width) - 1.0),
        Max(4.0, Single(AIn.ActionRects[I].Height) - 1.0));
      LPath := HbCreateRoundRectPath(LBtnRectF, LBtnRectF.Height * 0.5);
      try
        LBrush := THbGdiPlusScratchpad.SolidBrush(ColorToARGB(LBtnFill));
        LScope.Graphics.FillPath(LBrush, LPath);
        LPen := THbGdiPlusScratchpad.Pen(ColorToARGB(LBtnBorder), Max(1.0, LScale * 0.85));
        LScope.Graphics.DrawPath(LPen, LPath);
      finally
        LPath.Free;
      end;
    end;

    for LQueueI := 0 to LQueueSlideCount - 1 do
    begin
      ResolveSlideTexts(LSlideIdx[LQueueI], LSlideTitle, LSlideHighlight, LSlideDescription);
      LQueueShift := LSlideDy[LQueueI];
      LCurY := LPadY + LTitleH + LQueueShift;

      if LQueueSlideCount > 1 then
      begin
        LQueueState := LScope.Graphics.Save;
        LScope.Graphics.IntersectClip(MakeRect(Single(AIn.QueueViewport.Left),
          Single(AIn.QueueViewport.Top), Single(AIn.QueueViewport.Width), Single(AIn.QueueViewport.Height)));
      end;
      try
        if Trim(LSlideHighlight) <> '' then
        begin
          Inc(LCurY, Round(12 * LScale));
          LSz := THbTextMeasureCache.MeasureText(0, LSlideHighlight, LTok.FontFamily,
            LTok.SizeM * LScale, 1, Max(80, LContentW - Round(24 * LScale)), True);
          LPillRect := MakeRect(Single(LPadX), Single(LCurY), Single(LContentW),
            Single(Max(Round(34 * LScale), LSz.cy + Round(16 * LScale))));
          LPath := HbCreateRoundRectPath(LPillRect, LTok.RadiusM * LScale);
          try
            LBrush := THbGdiPlusScratchpad.SolidBrush(ColorToARGB(LPillBg));
            LScope.Graphics.FillPath(LBrush, LPath);
            LPen := THbGdiPlusScratchpad.Pen(ColorToARGB(LPillBorder), 1.0);
            LScope.Graphics.DrawPath(LPen, LPath);
          finally
            LPath.Free;
          end;
          LPulse := 0.5 + 0.5 * Sin(AIn.AnimPhase * 2.0 * Pi);
          LDotSz := 8.0 * LScale;
          LHaloSz := (10.0 + 5.0 * LPulse) * LScale;
          LDotCX := LPillRect.X + 14.0 * LScale;
          LDotCY := LPillRect.Y + LPillRect.Height * 0.5;
          LHaloColor := BlendAlphaColor(LPillBg, LAccentColor, 0.16 + 0.24 * (1.0 - LPulse));
          LBrush := THbGdiPlusScratchpad.SolidBrush(ColorToARGB(LHaloColor));
          LScope.Graphics.FillEllipse(LBrush,
            MakeRect(LDotCX - LHaloSz * 0.5, LDotCY - LHaloSz * 0.5, LHaloSz, LHaloSz));
          LBrush := THbGdiPlusScratchpad.SolidBrush(ColorToARGB(LAccentColor));
          LScope.Graphics.FillEllipse(LBrush,
            MakeRect(LDotCX - LDotSz * 0.5, LDotCY - LDotSz * 0.5, LDotSz, LDotSz));
        end;
      finally
        if LQueueSlideCount > 1 then
          LScope.Graphics.Restore(LQueueState);
      end;
    end;

    LCurY := AIn.QueueViewport.Bottom;

    if AIn.ShowProgress then
    begin
      Inc(LCurY, Round(14 * LScale));
      LTrackRect := MakeRect(Single(LPadX), Single(LCurY), Single(LContentW), Max(5.0, 6.0 * LScale));
      LPath := HbCreateRoundRectPath(LTrackRect, LTrackRect.Height * 0.5);
      try
        LBrush := THbGdiPlusScratchpad.SolidBrush(ColorToARGB(LTrackBg));
        LScope.Graphics.FillPath(LBrush, LPath);
      finally
        LPath.Free;
      end;

      LEased := AIn.AnimPhase * AIn.AnimPhase * (3.0 - 2.0 * AIn.AnimPhase);
      LThumbW := LContentW * 0.36;
      LThumbX := LPadX + (LContentW + LThumbW) * LEased - LThumbW;
      LThumbRect := MakeRect(
        Max(Single(LPadX), LThumbX),
        LTrackRect.Y,
        Max(0.0, Min(Single(LPadX + LContentW), LThumbX + LThumbW) - Max(Single(LPadX), LThumbX)),
        LTrackRect.Height);
      if LThumbRect.Width > 2.0 then
      begin
        LPath := HbCreateRoundRectPath(LThumbRect, LTrackRect.Height * 0.5);
        try
          LBrush := THbGdiPlusScratchpad.SolidBrush(ColorToARGB(LAccentColor));
          LScope.Graphics.FillPath(LBrush, LPath);
        finally
          LPath.Free;
        end;
      end;

      LPhase2 := AIn.AnimPhase + 0.5;
      if LPhase2 >= 1.0 then LPhase2 := LPhase2 - 1.0;
      LThumbW := LContentW * 0.20;
      LThumbX := LPadX + (LContentW + LThumbW) * LPhase2 - LThumbW;
      LThumbRect := MakeRect(
        Max(Single(LPadX), LThumbX),
        LTrackRect.Y,
        Max(0.0, Min(Single(LPadX + LContentW), LThumbX + LThumbW) - Max(Single(LPadX), LThumbX)),
        LTrackRect.Height);
      if LThumbRect.Width > 2.0 then
      begin
        LPath := HbCreateRoundRectPath(LThumbRect, LTrackRect.Height * 0.5);
        try
          LBrush := THbGdiPlusScratchpad.SolidBrush(
            ColorToARGB(BlendAlphaColor(LTrackBg, LAccentColor, 0.55)));
          LScope.Graphics.FillPath(LBrush, LPath);
        finally
          LPath.Free;
        end;
      end;
    end;
  finally
    LScope.EndPaint;
  end;

  LDC := ADrawCanvas.Handle;
  LPrevBk := SetBkMode(LDC, TRANSPARENT);
  try
    if not AIn.ClockRect.IsEmpty then
      LTitleRight := Min(LTitleRight, AIn.ClockRect.Left - Round(8 * LScale))
    else if not AIn.OpenMainRect.IsEmpty then
      LTitleRight := Min(LTitleRight, AIn.OpenMainRect.Left - Round(8 * LScale));
    LTitleLeft := AIn.SpinnerRect.Right + Round(10 * LScale);
    for LQueueI := 0 to LQueueSlideCount - 1 do
    begin
      ResolveSlideTexts(LSlideIdx[LQueueI], LSlideTitle, LSlideHighlight, LSlideDescription);
      LQueueShift := LSlideDy[LQueueI];
      LQueueDcSave := 0;
      if LQueueSlideCount > 1 then
      begin
        LQueueDcSave := SaveDC(LDC);
        IntersectClipRect(LDC, 0, LPadY, LClientW, LPadY + LTitleH);
      end;
      try
        LFont := CreateFontW(-Max(1, Round(LTok.SizeL * LScale)), 0, 0, 0, FW_BOLD,
          0, 0, 0, DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS,
          CLEARTYPE_QUALITY, DEFAULT_PITCH or FF_DONTCARE, PChar(LTok.FontFamily));
        LOldFont := SelectObject(LDC, LFont);
        try
          SetTextColor(LDC, ColorToRGB(AlphaColorToColor(LTok.Ink)));
          LTextRect := Rect(LTitleLeft, LPadY + LQueueShift, LTitleRight, LPadY + LTitleH + LQueueShift);
          DrawTextW(LDC, PChar(LSlideTitle), Length(LSlideTitle), LTextRect,
            DT_LEFT or DT_WORDBREAK or DT_VCENTER or DT_NOPREFIX);
        finally
          SelectObject(LDC, LOldFont);
          DeleteObject(LFont);
        end;
      finally
        if LQueueSlideCount > 1 then
          RestoreDC(LDC, LQueueDcSave);
      end;
    end;

    LFont := CreateFontW(-Max(1, Round(LTok.SizeS * LScale)), 0, 0, 0, FW_MEDIUM,
      0, 0, 0, DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS,
      CLEARTYPE_QUALITY, DEFAULT_PITCH or FF_DONTCARE, PChar(LTok.FontFamily));
    LOldFont := SelectObject(LDC, LFont);
    try
      for I := 0 to Min(High(AIn.ActionRects), High(AIn.EffectiveActions)) do
      begin
        if AIn.EffectiveActions[I].IsPrimary then
          LBtnInk := TAlphaColor($FFFFFFFF)
        else if LIsDark then
        begin
          if (I = AIn.HoveredActionIdx) or (I = AIn.PressedActionIdx) then
            LBtnInk := LTok.Ink
          else
            LBtnInk := LTok.InkMuted;
        end
        else
        begin
          if (I = AIn.HoveredActionIdx) or (I = AIn.PressedActionIdx) then
            LBtnInk := LAccentColor
          else
            LBtnInk := LTok.InkMuted;
        end;
        SetTextColor(LDC, ColorToRGB(AlphaColorToColor(LBtnInk)));
        LTextRect := AIn.ActionRects[I];
        DrawTextW(LDC, PChar(AIn.EffectiveActions[I].Caption), Length(AIn.EffectiveActions[I].Caption), LTextRect,
          DT_CENTER or DT_VCENTER or DT_SINGLELINE or DT_NOPREFIX);
      end;
    finally
      SelectObject(LDC, LOldFont);
      DeleteObject(LFont);
    end;

    for LQueueI := 0 to LQueueSlideCount - 1 do
    begin
      ResolveSlideTexts(LSlideIdx[LQueueI], LSlideTitle, LSlideHighlight, LSlideDescription);
      LQueueShift := LSlideDy[LQueueI];
      LQueueDcSave := 0;
      LCurY := LPadY + LTitleH + LQueueShift;
      if LQueueSlideCount > 1 then
      begin
        LQueueDcSave := SaveDC(LDC);
        IntersectClipRect(LDC, AIn.QueueViewport.Left, AIn.QueueViewport.Top,
          AIn.QueueViewport.Right, AIn.QueueViewport.Bottom);
      end;
      try
        if Trim(LSlideHighlight) <> '' then
        begin
          Inc(LCurY, Round(12 * LScale));
          LSz := THbTextMeasureCache.MeasureText(0, LSlideHighlight, LTok.FontFamily,
            LTok.SizeM * LScale, 1, Max(80, LContentW - Round(24 * LScale)), True);
          LFont := CreateFontW(-Max(1, Round(LTok.SizeM * LScale)), 0, 0, 0, FW_SEMIBOLD,
            0, 0, 0, DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS,
            CLEARTYPE_QUALITY, DEFAULT_PITCH or FF_DONTCARE, PChar(LTok.FontFamily));
          LOldFont := SelectObject(LDC, LFont);
          try
            SetTextColor(LDC, ColorToRGB(AlphaColorToColor(LAccentColor)));
            LTextRect := Rect(LPadX + Round(24 * LScale), LCurY + Round(7 * LScale),
              LClientW - LPadX - Round(10 * LScale),
              LCurY + Max(Round(34 * LScale), LSz.cy + Round(16 * LScale)) - Round(6 * LScale));
            DrawTextW(LDC, PChar(LSlideHighlight), Length(LSlideHighlight), LTextRect,
              DT_LEFT or DT_WORDBREAK or DT_NOPREFIX);
          finally
            SelectObject(LDC, LOldFont);
            DeleteObject(LFont);
          end;
          Inc(LCurY, Max(Round(34 * LScale), LSz.cy + Round(16 * LScale)));
        end;

        if Trim(LSlideDescription) <> '' then
        begin
          Inc(LCurY, Round(10 * LScale));
          LSz := THbTextMeasureCache.MeasureText(0, LSlideDescription, LTok.FontFamily,
            LTok.SizeS * LScale, 1, Max(80, LContentW), True);
          LFont := CreateFontW(-Max(1, Round(LTok.SizeS * LScale)), 0, 0, 0, FW_NORMAL,
            0, 0, 0, DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS,
            CLEARTYPE_QUALITY, DEFAULT_PITCH or FF_DONTCARE, PChar(LTok.FontFamily));
          LOldFont := SelectObject(LDC, LFont);
          try
            SetTextColor(LDC, ColorToRGB(AlphaColorToColor(LTok.InkMuted)));
            LTextRect := Rect(LPadX, LCurY, LClientW - LPadX,
              LCurY + Max(Round(20 * LScale), LSz.cy + Round(6 * LScale)));
            DrawTextW(LDC, PChar(LSlideDescription), Length(LSlideDescription), LTextRect,
              DT_LEFT or DT_WORDBREAK or DT_NOPREFIX);
          finally
            SelectObject(LDC, LOldFont);
            DeleteObject(LFont);
          end;
        end;
      finally
        if LQueueSlideCount > 1 then
          RestoreDC(LDC, LQueueDcSave);
      end;
    end;

    if AIn.ShowLiveClock and (not AIn.ClockRect.IsEmpty) then
    begin
      LFont := CreateFontW(-Max(1, Round(LTok.SizeS * LScale)), 0, 0, 0, FW_MEDIUM,
        0, 0, 0, DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS,
        CLEARTYPE_QUALITY, DEFAULT_PITCH or FF_DONTCARE, PChar(LTok.FontFamily));
      LOldFont := SelectObject(LDC, LFont);
      try
        SetTextColor(LDC, ColorToRGB(AlphaColorToColor(LTok.InkMuted)));
        LTextRect := AIn.ClockRect;
        DrawTextW(LDC, PChar(AIn.LastClockText), Length(AIn.LastClockText), LTextRect,
          DT_RIGHT or DT_VCENTER or DT_SINGLELINE or DT_NOPREFIX);
      finally
        SelectObject(LDC, LOldFont);
        DeleteObject(LFont);
      end;
    end;

    if AIn.QueueTotal > 1 then
    begin
      LFont := CreateFontW(-Max(1, Round(LTok.SizeS * LScale)), 0, 0, 0, FW_MEDIUM,
        0, 0, 0, DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS,
        CLEARTYPE_QUALITY, DEFAULT_PITCH or FF_DONTCARE, PChar(LTok.FontFamily));
      LOldFont := SelectObject(LDC, LFont);
      try
        SetTextColor(LDC, ColorToRGB(AlphaColorToColor(LTok.Ink)));
        LTextRect := AIn.QueueDismissRect;
        DrawTextW(LDC, '确认', Length('确认'), LTextRect,
          DT_CENTER or DT_VCENTER or DT_SINGLELINE or DT_NOPREFIX);
        LTextRect := AIn.QueueDismissAllRect;
        DrawTextW(LDC, '全部隐藏', Length('全部隐藏'), LTextRect,
          DT_CENTER or DT_VCENTER or DT_SINGLELINE or DT_NOPREFIX);
        LTextRect := AIn.QueuePrevRect;
        DrawTextW(LDC, '‹', Length('‹'), LTextRect,
          DT_CENTER or DT_VCENTER or DT_SINGLELINE or DT_NOPREFIX);
        LTextRect := AIn.QueueNextRect;
        DrawTextW(LDC, '›', Length('›'), LTextRect,
          DT_CENTER or DT_VCENTER or DT_SINGLELINE or DT_NOPREFIX);
        LTextRect := Rect(AIn.QueuePrevRect.Left - Round(52 * LScale), AIn.QueuePrevRect.Top,
          AIn.QueuePrevRect.Left, AIn.QueuePrevRect.Bottom);
        SetTextColor(LDC, ColorToRGB(AlphaColorToColor(LTok.InkMuted)));
        LQueueText := Format('%d / %d', [AIn.QueueIndex + 1, AIn.QueueTotal]);
        DrawTextW(LDC, PChar(LQueueText), Length(LQueueText), LTextRect,
          DT_CENTER or DT_VCENTER or DT_SINGLELINE or DT_NOPREFIX);
      finally
        SelectObject(LDC, LOldFont);
        DeleteObject(LFont);
      end;
    end;
  finally
    SetBkMode(LDC, LPrevBk);
  end;
end;

function HbSplashEnsureBackBuffer(var ABackBuffer: TBitmap; var AWidth, AHeight,
  AResizeCount: Integer; ANewWidth, ANewHeight: Integer): TCanvas;
begin
  Result := nil;
  if (ANewWidth <= 0) or (ANewHeight <= 0) then Exit;
  if ABackBuffer = nil then
  begin
    ABackBuffer := TBitmap.Create;
    ABackBuffer.PixelFormat := pf32bit;
  end;
  if (AWidth <> ANewWidth) or (AHeight <> ANewHeight) then
  begin
    ABackBuffer.Width := ANewWidth;
    ABackBuffer.Height := ANewHeight;
    AWidth := ANewWidth;
    AHeight := ANewHeight;
    Inc(AResizeCount);
  end;
  Result := ABackBuffer.Canvas;
end;

procedure HbSplashResolveTargetSurface(AHandle: HWND; AOwnerForm: TCustomForm;
  AFollowActiveMonitor: Boolean; AFallbackPpi: Integer;
  out AWorkarea: TRect; out APpi: Integer);
var
  LInfo: TMonitorInfo;
  LFront: HWND;
  LCursorPos: TPoint;
  function TryMonitor(AMon: TMonitor): Boolean;
  begin
    if AMon = nil then Exit(False);
    LInfo.cbSize := SizeOf(LInfo);
    Result := GetMonitorInfo(AMon.Handle, @LInfo);
    if not Result then Exit;
    AWorkarea := LInfo.rcWork;
    APpi := Max(96, AMon.PixelsPerInch);
  end;
begin
  AWorkarea := Rect(0, 0, Screen.Width, Screen.Height);
  APpi := Max(96, AFallbackPpi);
  if AFollowActiveMonitor then
  begin
    if GetCursorPos(LCursorPos) and TryMonitor(Screen.MonitorFromPoint(LCursorPos, mdNearest)) then Exit;
    LFront := GetForegroundWindow;
    if (LFront <> 0) and TryMonitor(Screen.MonitorFromWindow(LFront, mdNearest)) then Exit;
  end;
  if (AOwnerForm <> nil) and AOwnerForm.HandleAllocated and
     TryMonitor(Screen.MonitorFromWindow(AOwnerForm.Handle, mdNearest)) then Exit;
  if (AHandle <> 0) and TryMonitor(Screen.MonitorFromWindow(AHandle, mdNearest)) then Exit;
  if TryMonitor(Screen.MonitorFromPoint(Point(0, 0), mdPrimary)) then Exit;
  SystemParametersInfo(SPI_GETWORKAREA, 0, @AWorkarea, 0);
end;

procedure HbSplashApplyWindowShow(AForm: TCustomForm; AHandle: HWND;
  ALeft, ATop, AWidth, AHeight: Integer;
  AAllowActivate, ATopMost, AWasVisible: Boolean;
  LOldLeft, LOldTop, LOldWidth, LOldHeight: Integer; LOldTopMost: Boolean);
var
  LExStyle, LNewExStyle: NativeInt;
  LShowFlags: UINT;
  LInsertAfter, LPrevActive, LPrevFocus: HWND;
begin
  LExStyle := GetWindowLongPtr(AHandle, GWL_EXSTYLE);
  LNewExStyle := LExStyle;
  if AAllowActivate then LNewExStyle := LNewExStyle and not NativeInt(WS_EX_NOACTIVATE)
  else LNewExStyle := LNewExStyle or NativeInt(WS_EX_NOACTIVATE);
  if ATopMost then LNewExStyle := LNewExStyle or NativeInt(WS_EX_TOPMOST)
  else LNewExStyle := LNewExStyle and not NativeInt(WS_EX_TOPMOST);
  if LNewExStyle <> LExStyle then SetWindowLongPtr(AHandle, GWL_EXSTYLE, LNewExStyle);
  LShowFlags := SWP_SHOWWINDOW;
  if not AAllowActivate then LShowFlags := LShowFlags or SWP_NOACTIVATE;
  if ATopMost then LInsertAfter := HWND_TOPMOST
  else if (LExStyle and NativeInt(WS_EX_TOPMOST)) <> 0 then LInsertAfter := HWND_NOTOPMOST
  else LInsertAfter := HWND_TOP;
  LPrevActive := 0; LPrevFocus := 0;
  if not AAllowActivate then begin LPrevActive := GetActiveWindow; LPrevFocus := GetFocus; end;
  if (not AWasVisible) or (ALeft <> LOldLeft) or (ATop <> LOldTop) or
     (AWidth <> LOldWidth) or (AHeight <> LOldHeight) or (ATopMost <> LOldTopMost) or
     (ATopMost and ((GetWindowLongPtr(AHandle, GWL_EXSTYLE) and NativeInt(WS_EX_TOPMOST)) = 0)) then
  begin
    if not AForm.Visible then AForm.Visible := True;
    if not AAllowActivate then ShowWindow(AHandle, SW_SHOWNOACTIVATE) else ShowWindow(AHandle, SW_SHOW);
    SetWindowPos(AHandle, LInsertAfter, ALeft, ATop, AWidth, AHeight, LShowFlags);
  end
  else if ATopMost then
    SetWindowPos(AHandle, HWND_TOPMOST, 0, 0, 0, 0, SWP_NOMOVE or SWP_NOSIZE or SWP_NOACTIVATE);
  if (not AAllowActivate) and (LPrevActive <> 0) and (LPrevActive <> AHandle) and
     IsWindow(LPrevActive) and (GetActiveWindow = AHandle) then
  begin
    SetActiveWindow(LPrevActive);
    if (LPrevFocus <> 0) and IsWindow(LPrevFocus) then Winapi.Windows.SetFocus(LPrevFocus);
  end;
end;

function HbSplashHitTestClickPoint(AX, AY: Integer; const AOpenMainRect, APrevRect,
  ANextRect, ADismissAllRect, ADismissRect, AHideRect: TRect): THbSplashClickTarget;
var Pt: TPoint;
begin
  Pt := Point(AX, AY);
  if AOpenMainRect.Contains(Pt) then Exit(sctOpenMain);
  if APrevRect.Contains(Pt) then Exit(sctQueuePrev);
  if ANextRect.Contains(Pt) then Exit(sctQueueNext);
  if ADismissAllRect.Contains(Pt) then Exit(sctQueueDismissAll);
  if ADismissRect.Contains(Pt) then Exit(sctQueueDismiss);
  if AHideRect.Contains(Pt) then Exit(sctHide);
  Result := sctNone;
end;

end.
