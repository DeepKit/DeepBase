{ ============================================================================
  DeepBase.VCL.HB.IcsWidgets - Token-Driven ICS Surface Micro-Widgets for VCL

  Version: 1.0 (DEEPBASE-ICS-HB-V1, Delphi 13.1 on Win64)
  Description: Zero-TPanel, zero-TTimer, GDI+ anti-aliased 96-DPI float-DIP
               THbCustomControl widgets implementing the shared ICS UI contracts:
               - THbIcsPreviewBanner: Exploratory / Staged dry-run barrier
               - THbIcsResumeStrip: Cross-session resume anchor with live
                 TIcsPresentationGuard PII redaction observer
               - THbIcsBufferLedgerBar: Journal-backed reversible buffer timer
                 (scheduler-unsubscribed at idle) + 4-state conservation RetryAll lock
  ============================================================================ }

unit DeepBase.VCL.HB.IcsWidgets;

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  Winapi.Windows,
  Winapi.Messages,
  Winapi.GDIPAPI,
  Winapi.GDIPOBJ,
  System.SysUtils,
  System.Classes,
  System.Types,
  System.UITypes,
  System.Math,
  Vcl.Controls,
  Vcl.Graphics,
  DeepBase.EHAI.Types,
  DeepBase.HB.Core,
  DeepBase.ICS.Contracts,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.RenderInfra,
  DeepBase.VCL.HB.Controls;

type
  THbIcsBufferItemEvent = procedure(Sender: TObject; const AItemId: string) of object;

  /// <summary>
  /// Shared base control for two-button right-aligned ICS status/action bars,
  /// centralizing DPI height scaling, hover/press tracking, and GDI+ frame setup.
  /// </summary>
  THbIcsTwoActionBar = class(THbCustomControl)
  private
    FHeightDip: Single;
    FMinHeightPx, FPadX, FBtnH, FRightW, FLeftW, FGapX: Integer;
    FHoverBtn, FPressedBtn: Integer;
    procedure CMMouseLeave(var Message: TMessage); message CM_MOUSELEAVE;
  protected
    procedure InitBarMetrics(AHeightDip: Single; AMinHeightPx, APadX, ABtnH,
      ARightW, ALeftW, AGap: Integer; ADefaultWidth: Integer = 680);
    function HitTestButton(X, Y: Integer): Integer; virtual; abstract;
    procedure HandleButtonClick(AButtonIndex: Integer); virtual; abstract;
    procedure ButtonRects(out ALeftRect, ARightRect: TRect);
    function HitTestPair(ACanLeft, ACanRight: Boolean; X, Y, ALeftIdx,
      ARightIdx: Integer): Integer;
    function RightLimitPx(AShowButtons: Boolean; const ALeftR: TRect): Integer;
    procedure BeginCardPaint(out G: TGPGraphics; out Tokens: THbTokens;
      out FontReg, FontBold, FontSmall: TGPFont; out BoxR: TGPRectF;
      out IsDark: Boolean);
    procedure DrawBarText(G: TGPGraphics; const AText: string; AFont: TGPFont;
      const ARect: TGPRectF; AColor: TAlphaColor; ACenter: Boolean = False);
    procedure DrawBarButton(G: TGPGraphics; const AR: TRect; ARadius: Single;
      ABg, ABorder, AText: TAlphaColor; const ACaption: string; AFont: TGPFont;
      AEnabled, AFocused: Boolean; ABtnIdx: Integer; AFocusRing: TAlphaColor);
    procedure UpdateDpiMetrics(ANewPPI: Integer); override;
    procedure ThemeChanged; override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    property HoverBtn: Integer read FHoverBtn;
    property PressedBtn: Integer read FPressedBtn;
  public
    constructor Create(AOwner: TComponent); override;
    property HeightDip: Single read FHeightDip;
  end;

  /// <summary>
  /// Dry-run exploratory preview banner separating tentative staged diffs from
  /// canonical writes until explicit human commit click.
  /// </summary>
  THbIcsPreviewBanner = class(THbIcsTwoActionBar)
  private
    FFrame: TIcsPreviewEnvFrame;
    FHasFrame: Boolean;
    FOnCommitClick, FOnDiscardClick: TNotifyEvent;
  protected
    function HitTestButton(X, Y: Integer): Integer; override;
    procedure HandleButtonClick(AButtonIndex: Integer); override;
    procedure Paint; override;
  public
    constructor Create(AOwner: TComponent); override;
    procedure SetPreviewFrame(const AFrame: TIcsPreviewEnvFrame);
    procedure ClearPreview;
    function TryCommitByHuman(const AAction: TEhaiInteractionAction;
      out ARejectReason: string): Boolean;
    procedure DiscardPreview;
    function SimulateCommitClick: Boolean;
    function SimulateDiscardClick: Boolean;
    function IsCanonicalCommitted: Boolean;
    property Frame: TIcsPreviewEnvFrame read FFrame;
    property HasFrame: Boolean read FHasFrame;
  published
    property Align; property Anchors; property Enabled; property Visible;
    property OnCommitClick: TNotifyEvent read FOnCommitClick write FOnCommitClick;
    property OnDiscardClick: TNotifyEvent read FOnDiscardClick write FOnDiscardClick;
  end;

  /// <summary>
  /// Resume anchor strip subscribing live to TIcsPresentationGuard so PII details
  /// redact and collapse synchronously on screen-share/presentation toggle.
  /// </summary>
  THbIcsResumeStrip = class(THbIcsTwoActionBar)
  private
    FAnchor: TIcsResumeAnchor;
    FHasAnchor, FPresentationActive: Boolean;
    FGuard: TIcsPresentationGuard;
    FGuardSubId: Integer;
    FOnResumeClick, FOnDismissClick: TNotifyEvent;
    procedure UnbindPresentationGuard;
  protected
    function HitTestButton(X, Y: Integer): Integer; override;
    procedure HandleButtonClick(AButtonIndex: Integer); override;
    procedure Paint; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure SetAnchor(const AAnchor: TIcsResumeAnchor);
    procedure ClearAnchor;
    procedure BindPresentationGuard(AGuard: TIcsPresentationGuard);
    procedure SetPresentationActive(AActive: Boolean);
    function VisibleSummaryText: string;
    function IsRedacted: Boolean;
    function SimulateResumeClick: Boolean;
    function SimulateDismissClick: Boolean;
    property Anchor: TIcsResumeAnchor read FAnchor;
    property HasAnchor: Boolean read FHasAnchor;
    property PresentationActive: Boolean read FPresentationActive;
  published
    property Align; property Anchors; property Enabled; property Visible;
    property OnResumeClick: TNotifyEvent read FOnResumeClick write FOnResumeClick;
    property OnDismissClick: TNotifyEvent read FOnDismissClick write FOnDismissClick;
  end;

  /// <summary>
  /// Outbox countdown & 4-state outcome conservation bar.
  /// Subscribes to THbAnimationScheduler ONLY while queued items exist (0% idle CPU)
  /// and physically disables blind RetryAll whenever OutcomeUnknownCount > 0.
  /// </summary>
  THbIcsBufferLedgerBar = class(THbIcsTwoActionBar)
  private
    FStateMachine: TIcsOutboxBufferStateMachine;
    FAnimHandle: Integer;
    FLastTickMs: UInt64;
    FOnItemCancelled: THbIcsBufferItemEvent;
    FOnRetryDeterministicFailed: TNotifyEvent;
    procedure SyncSchedulerSubscription;
    procedure StopScheduler;
    procedure OnBufferAnimTick(ADeltaMs: Double);
  protected
    function HitTestButton(X, Y: Integer): Integer; override;
    procedure HandleButtonClick(AButtonIndex: Integer); override;
    procedure Paint; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure BindStateMachine(AMachine: TIcsOutboxBufferStateMachine);
    procedure RefreshFromMachine(ANowTickMs: UInt64 = 0);
    function CancelFirstQueued(ANowTickMs: UInt64 = 0): Boolean;
    function CancelItem(const AItemId: string; ANowTickMs: UInt64 = 0): Boolean;
    function CurrentLedger: TIcsBatchOutcomeLedger;
    function CanRetryFailed: Boolean;
    function IsSchedulerActive: Boolean;
    function SimulateCancelClick(ANowTickMs: UInt64 = 0): Boolean;
    function SimulateRetryFailedClick: Boolean;
  published
    property Align; property Anchors; property Enabled; property Visible;
    property OnItemCancelled: THbIcsBufferItemEvent read FOnItemCancelled write FOnItemCancelled;
    property OnRetryDeterministicFailed: TNotifyEvent read FOnRetryDeterministicFailed write FOnRetryDeterministicFailed;
  end;

implementation

procedure DrawRoundedButton(AG: TGPGraphics; const AR: TRect; ARadius: Single;
  ABgColor, ABorderColor, ATextColor: TAlphaColor; const ACaption: string;
  AFont: TGPFont; AEnabled, AHovered, APressed, AFocused: Boolean;
  AFocusRingColor: TAlphaColor);
var
  LAlpha: Byte;
  LR: TGPRectF;
  LPath: TGPGraphicsPath;
  LEffBg, LEffBorder: TAlphaColor;
begin
  if AR.Width <= 2 then
    Exit;
  if AEnabled then
    LAlpha := 255
  else
    LAlpha := 102; // 40% alpha noise reduction for disabled controls

  LEffBg := ABgColor;
  if AEnabled and APressed then
    LEffBg := BlendAlphaColor(ABgColor, ATextColor, 0.14)
  else if AEnabled and AHovered then
    LEffBg := BlendAlphaColor(ABgColor, ATextColor, 0.08);

  LEffBorder := ABorderColor;
  if AEnabled and AFocused then
    LEffBorder := AFocusRingColor;

  LR := MakeRect(Single(AR.Left) + 0.5, Single(AR.Top) + 0.5,
    Max(1.0, Single(AR.Width) - 1.0), Max(1.0, Single(AR.Height) - 1.0));
  LPath := HbCreateRoundRectPath(LR, ARadius);
  try
    AG.FillPath(THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(LEffBg, LAlpha)), LPath);
    AG.DrawPath(THbGdiPlusScratchpad.Pen(HbColorToARGB(LEffBorder, LAlpha), 1.0), LPath);
  finally
    LPath.Free;
  end;

  AG.DrawString(PWideChar(ACaption), Length(ACaption), AFont, LR,
    THbGdiPlusScratchpad.StringFormatCenter,
    THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(ATextColor, LAlpha)));
end;

{ THbIcsTwoActionBar }

constructor THbIcsTwoActionBar.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  ControlStyle := ControlStyle + [csOpaque];
  DoubleBuffered := True;
  FHeightDip := 48.0;
  FMinHeightPx := 32;
  FHoverBtn := 0;
  FPressedBtn := 0;
end;

procedure THbIcsTwoActionBar.InitBarMetrics(AHeightDip: Single; AMinHeightPx,
  APadX, ABtnH, ARightW, ALeftW, AGap, ADefaultWidth: Integer);
begin
  FHeightDip := AHeightDip; FMinHeightPx := AMinHeightPx;
  FPadX := APadX; FBtnH := ABtnH; FRightW := ARightW; FLeftW := ALeftW; FGapX := AGap;
  Width := ADefaultWidth;
  Height := ScalePixels(FHeightDip);
end;

procedure THbIcsTwoActionBar.UpdateDpiMetrics(ANewPPI: Integer);
begin
  inherited UpdateDpiMetrics(ANewPPI);
  Height := Max(FMinHeightPx, Round(FHeightDip * (Max(96, ANewPPI) / 96.0)));
  Invalidate;
end;

procedure THbIcsTwoActionBar.ThemeChanged;
begin
  inherited ThemeChanged;
  Invalidate;
end;

procedure THbIcsTwoActionBar.ButtonRects(out ALeftRect, ARightRect: TRect);
var
  PadPx, H, RightW, LeftW, GapPx, TopPx: Integer;
begin
  PadPx := ScalePixels(FPadX); H := ScalePixels(FBtnH);
  RightW := ScalePixels(FRightW); LeftW := ScalePixels(FLeftW); GapPx := ScalePixels(FGapX);
  TopPx := (Height - H) div 2;
  ARightRect := Rect(Width - PadPx - RightW, TopPx, Width - PadPx, TopPx + H);
  ALeftRect := Rect(ARightRect.Left - GapPx - LeftW, TopPx, ARightRect.Left - GapPx, TopPx + H);
end;

function THbIcsTwoActionBar.HitTestPair(ACanLeft, ACanRight: Boolean;
  X, Y, ALeftIdx, ARightIdx: Integer): Integer;
var
  Pt: TPoint;
  LeftR, RightR: TRect;
begin
  Result := 0;
  if (not ACanLeft) and (not ACanRight) then Exit;
  ButtonRects(LeftR, RightR);
  Pt := Point(X, Y);
  if ACanLeft and PtInRect(LeftR, Pt) then Exit(ALeftIdx);
  if ACanRight and PtInRect(RightR, Pt) then Exit(ARightIdx);
end;

function THbIcsTwoActionBar.RightLimitPx(AShowButtons: Boolean; const ALeftR: TRect): Integer;
begin
  if AShowButtons then
    Result := ALeftR.Left - ScalePixels(10)
  else
    Result := Width - ScalePixels(12);
end;

procedure THbIcsTwoActionBar.BeginCardPaint(out G: TGPGraphics; out Tokens: THbTokens;
  out FontReg, FontBold, FontSmall: TGPFont; out BoxR: TGPRectF; out IsDark: Boolean);
begin
  Tokens := GetTokens;
  G := TGPGraphics.Create(Canvas.Handle);
  G.SetSmoothingMode(SmoothingModeAntiAlias);
  G.SetPixelOffsetMode(PixelOffsetModeHighQuality);
  G.SetTextRenderingHint(TextRenderingHintClearTypeGridFit);
  IsDark := RelativeLuminance(Tokens.Surface) < 0.25;
  G.FillRectangle(THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(GetContainerBgColor)),
    0.0, 0.0, Single(Width), Single(Height));
  BoxR := MakeRect(0.5, 0.5, Max(1.0, Single(Width) - 1.0), Max(1.0, Single(Height) - 1.0));
  FontReg := GetCachedFont(Tokens.FontFamily, ScaleDIP(Tokens.SizeS), FontStyleRegular);
  FontBold := GetCachedFont(Tokens.FontFamily, ScaleDIP(Tokens.SizeS), FontStyleBold);
  FontSmall := GetCachedFont(Tokens.FontFamily, ScaleDIP(Tokens.SizeXS), FontStyleRegular);
end;

procedure THbIcsTwoActionBar.DrawBarText(G: TGPGraphics; const AText: string;
  AFont: TGPFont; const ARect: TGPRectF; AColor: TAlphaColor; ACenter: Boolean);
var
  Fmt: TGPStringFormat;
begin
  if ACenter then Fmt := THbGdiPlusScratchpad.StringFormatCenter
  else Fmt := THbGdiPlusScratchpad.StringFormatNear;
  G.DrawString(PWideChar(AText), Length(AText), AFont, ARect, Fmt,
    THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(AColor)));
end;

procedure THbIcsTwoActionBar.DrawBarButton(G: TGPGraphics; const AR: TRect;
  ARadius: Single; ABg, ABorder, AText: TAlphaColor; const ACaption: string;
  AFont: TGPFont; AEnabled, AFocused: Boolean; ABtnIdx: Integer; AFocusRing: TAlphaColor);
begin
  DrawRoundedButton(G, AR, ARadius, ABg, ABorder, AText, ACaption, AFont,
    AEnabled, FHoverBtn = ABtnIdx, FPressedBtn = ABtnIdx, AFocused, AFocusRing);
end;

procedure THbIcsTwoActionBar.CMMouseLeave(var Message: TMessage);
begin
  inherited;
  if FHoverBtn <> 0 then
  begin
    FHoverBtn := 0; Cursor := crDefault; Invalidate;
  end;
end;

procedure THbIcsTwoActionBar.MouseMove(Shift: TShiftState; X, Y: Integer);
var Hit: Integer;
begin
  inherited;
  Hit := HitTestButton(X, Y);
  if Hit <> 0 then Cursor := crHandPoint else Cursor := crDefault;
  if Hit <> FHoverBtn then begin FHoverBtn := Hit; Invalidate; end;
end;

procedure THbIcsTwoActionBar.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  inherited;
  if Button <> mbLeft then Exit;
  FPressedBtn := HitTestButton(X, Y);
  Invalidate;
end;

procedure THbIcsTwoActionBar.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var Hit: Integer;
begin
  inherited;
  if Button <> mbLeft then Exit;
  Hit := HitTestButton(X, Y);
  if (Hit > 0) and (Hit = FPressedBtn) then HandleButtonClick(Hit);
  FPressedBtn := 0;
  Invalidate;
end;

{ THbIcsPreviewBanner }

constructor THbIcsPreviewBanner.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FHasFrame := False;
  InitBarMetrics(72.0, 48, 12, 28, 92, 84, 8);
end;

procedure THbIcsPreviewBanner.SetPreviewFrame(const AFrame: TIcsPreviewEnvFrame);
begin
  FFrame := AFrame; FHasFrame := True; Invalidate;
end;

procedure THbIcsPreviewBanner.ClearPreview;
begin
  FFrame := Default(TIcsPreviewEnvFrame); FHasFrame := False; Invalidate;
end;

function THbIcsPreviewBanner.TryCommitByHuman(const AAction: TEhaiInteractionAction;
  out ARejectReason: string): Boolean;
begin
  if not FHasFrame then begin ARejectReason := 'No active preview frame.'; Exit(False); end;
  Result := FFrame.TryCommitByHuman(AAction, ARejectReason);
  Invalidate;
end;

procedure THbIcsPreviewBanner.DiscardPreview;
begin
  if FHasFrame then begin FFrame.DiscardPreview; Invalidate; end;
end;

function THbIcsPreviewBanner.IsCanonicalCommitted: Boolean;
begin
  Result := FHasFrame and FFrame.CanMutateCanonicalTruth;
end;

function THbIcsPreviewBanner.HitTestButton(X, Y: Integer): Integer;
var CanAct: Boolean;
begin
  CanAct := FHasFrame and (not FFrame.Discarded) and (not FFrame.CanMutateCanonicalTruth);
  Result := HitTestPair(CanAct, CanAct, X, Y, 2, 1);
end;

procedure THbIcsPreviewBanner.HandleButtonClick(AButtonIndex: Integer);
begin
  if AButtonIndex = 1 then SimulateCommitClick
  else if AButtonIndex = 2 then SimulateDiscardClick;
end;

function THbIcsPreviewBanner.SimulateCommitClick: Boolean;
begin
  if (not FHasFrame) or FFrame.Discarded or FFrame.CanMutateCanonicalTruth then Exit(False);
  if Assigned(FOnCommitClick) then FOnCommitClick(Self);
  Result := True;
end;

function THbIcsPreviewBanner.SimulateDiscardClick: Boolean;
begin
  if (not FHasFrame) or FFrame.Discarded then Exit(False);
  DiscardPreview;
  if Assigned(FOnDiscardClick) then FOnDiscardClick(Self);
  Result := True;
end;

procedure THbIcsPreviewBanner.Paint;
var
  Tokens: THbTokens;
  G: TGPGraphics;
  FontReg, FontBold, FontSmall: TGPFont;
  IsDark, CanAct: Boolean;
  BoxR, BadgeR, TitleR, SubR: TGPRectF;
  DiscardR, CommitR: TRect;
  BadgePath: TGPGraphicsPath;
  PadX: Single;
  RightLim: Integer;
  StageLabel, SubLine: string;
  AccentColor, SoftBg: TAlphaColor;
begin
  BeginCardPaint(G, Tokens, FontReg, FontBold, FontSmall, BoxR, IsDark);
  try
    if FHasFrame and FFrame.CanMutateCanonicalTruth then
    begin AccentColor := Tokens.Success; SoftBg := Tokens.SuccessSoft; StageLabel := '已采纳提交'; end
    else if FHasFrame and FFrame.Discarded then
    begin AccentColor := Tokens.InkMuted; SoftBg := Tokens.Soft; StageLabel := '已放弃预览'; end
    else
    begin AccentColor := Tokens.Change; SoftBg := Tokens.ChangeSoft; StageLabel := '试算预览 · 未落库'; end;

    DrawWebRoundedSurface(G, BoxR, ScaleDIP(Tokens.RadiusM), Tokens.SurfaceAlt, AccentColor, 1, IsDark);
    PadX := ScaleDIP(12.0);
    BadgeR := MakeRect(PadX, ScaleDIP(10.0), ScaleDIP(116.0), ScaleDIP(22.0));
    BadgePath := HbCreateRoundRectPath(BadgeR, BadgeR.Height * 0.5);
    try
      G.FillPath(THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(SoftBg)), BadgePath);
      G.DrawPath(THbGdiPlusScratchpad.Pen(HbColorToARGB(AccentColor, 140), 1.0), BadgePath);
    finally
      BadgePath.Free;
    end;
    DrawBarText(G, StageLabel, FontSmall, BadgeR, AccentColor, True);

    CanAct := FHasFrame and (not FFrame.Discarded) and (not FFrame.CanMutateCanonicalTruth);
    ButtonRects(DiscardR, CommitR);
    RightLim := RightLimitPx(CanAct, DiscardR);
    TitleR := MakeRect(BadgeR.X + BadgeR.Width + ScaleDIP(10.0), ScaleDIP(9.0),
      Max(40.0, Single(RightLim) - (BadgeR.X + BadgeR.Width + ScaleDIP(10.0))), ScaleDIP(24.0));
    if FHasFrame then
    begin
      DrawBarText(G, FFrame.PreviewTitle, FontBold, TitleR, Tokens.Ink);
      SubLine := FFrame.DiffSummary;
      if Trim(FFrame.ReversibleHint) <> '' then SubLine := SubLine + ' · ' + FFrame.ReversibleHint;
      SubR := MakeRect(PadX, ScaleDIP(38.0), Max(40.0, Single(RightLim) - PadX), ScaleDIP(24.0));
      DrawBarText(G, SubLine, FontSmall, SubR, Tokens.InkMuted);
    end
    else
      DrawBarText(G, '无待确认试算预览', FontReg, TitleR, Tokens.InkMuted);

    if CanAct then
    begin
      DrawBarButton(G, DiscardR, ScaleDIP(Tokens.RadiusS), Tokens.Soft, Tokens.Border,
        Tokens.Ink, '放弃预览', FontReg, Enabled, False, 2, Tokens.FocusRing);
      DrawBarButton(G, CommitR, ScaleDIP(Tokens.RadiusS), Tokens.Primary, Tokens.Primary,
        Tokens.OnPrimary, '确认采纳', FontBold, Enabled, Focused, 1, Tokens.FocusRing);
    end;
  finally
    G.Free;
  end;
end;

{ THbIcsResumeStrip }

constructor THbIcsResumeStrip.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FHasAnchor := False; FGuard := nil; FGuardSubId := 0; FPresentationActive := False;
  InitBarMetrics(40.0, 32, 10, 24, 62, 88, 6);
end;

destructor THbIcsResumeStrip.Destroy;
begin
  UnbindPresentationGuard;
  inherited Destroy;
end;

procedure THbIcsResumeStrip.UnbindPresentationGuard;
begin
  if Assigned(FGuard) and (FGuardSubId <> 0) then FGuard.Unsubscribe(FGuardSubId);
  FGuardSubId := 0; FGuard := nil;
end;

procedure THbIcsResumeStrip.BindPresentationGuard(AGuard: TIcsPresentationGuard);
begin
  if FGuard = AGuard then Exit;
  UnbindPresentationGuard;
  FGuard := AGuard;
  if Assigned(FGuard) then
  begin
    FPresentationActive := FGuard.IsPresentationMode;
    FGuardSubId := FGuard.Subscribe(procedure(AActive: Boolean) begin SetPresentationActive(AActive); end);
  end
  else FPresentationActive := False;
  Invalidate;
end;

procedure THbIcsResumeStrip.SetPresentationActive(AActive: Boolean);
begin
  if FPresentationActive <> AActive then begin FPresentationActive := AActive; Invalidate; end;
end;

procedure THbIcsResumeStrip.SetAnchor(const AAnchor: TIcsResumeAnchor);
begin
  FAnchor := AAnchor; FHasAnchor := True; Invalidate;
end;

procedure THbIcsResumeStrip.ClearAnchor;
begin
  FAnchor := Default(TIcsResumeAnchor); FHasAnchor := False; Invalidate;
end;

function THbIcsResumeStrip.VisibleSummaryText: string;
begin
  if not FHasAnchor then Exit('');
  Result := FAnchor.FormatVisibleText(FPresentationActive);
end;

function THbIcsResumeStrip.IsRedacted: Boolean;
begin
  Result := FHasAnchor and FPresentationActive and FAnchor.IsRedactedInPresentationMode;
end;

function THbIcsResumeStrip.HitTestButton(X, Y: Integer): Integer;
begin
  Result := HitTestPair(FHasAnchor, FHasAnchor, X, Y, 1, 2);
end;

procedure THbIcsResumeStrip.HandleButtonClick(AButtonIndex: Integer);
begin
  if AButtonIndex = 1 then SimulateResumeClick
  else if AButtonIndex = 2 then SimulateDismissClick;
end;

function THbIcsResumeStrip.SimulateResumeClick: Boolean;
begin
  if not FHasAnchor then Exit(False);
  if Assigned(FOnResumeClick) then FOnResumeClick(Self);
  Result := True;
end;

function THbIcsResumeStrip.SimulateDismissClick: Boolean;
begin
  if not FHasAnchor then Exit(False);
  ClearAnchor;
  if Assigned(FOnDismissClick) then FOnDismissClick(Self);
  Result := True;
end;

procedure THbIcsResumeStrip.Paint;
var
  Tokens: THbTokens;
  G: TGPGraphics;
  FontReg, FontBold, FontSmall: TGPFont;
  IsDark: Boolean;
  BoxR, TextR: TGPRectF;
  ResumeR, DismissR: TRect;
  BorderColor, InkColor: TAlphaColor;
  SummaryStr: string;
  RightLim: Integer;
begin
  BeginCardPaint(G, Tokens, FontReg, FontBold, FontSmall, BoxR, IsDark);
  try
    if IsRedacted then BorderColor := Tokens.Warning else BorderColor := Tokens.Border;
    DrawWebRoundedSurface(G, BoxR, ScaleDIP(Tokens.RadiusS), Tokens.SurfaceAlt, BorderColor, 0, IsDark);

    ButtonRects(ResumeR, DismissR);
    RightLim := RightLimitPx(FHasAnchor, ResumeR);
    SummaryStr := VisibleSummaryText;
    if SummaryStr = '' then SummaryStr := '暂无未完成的工作锚点';

    if IsRedacted then InkColor := Tokens.Warning
    else if FHasAnchor then InkColor := Tokens.Ink
    else InkColor := Tokens.InkMuted;

    TextR := MakeRect(ScaleDIP(12.0), 0.0, Max(40.0, Single(RightLim) - ScaleDIP(12.0)), Single(Height));
    DrawBarText(G, SummaryStr, FontReg, TextR, InkColor);

    if FHasAnchor then
    begin
      DrawBarButton(G, ResumeR, ScaleDIP(Tokens.RadiusS), Tokens.Soft, Tokens.Border,
        Tokens.Primary, '继续进度', FontBold, Enabled, Focused, 1, Tokens.FocusRing);
      DrawBarButton(G, DismissR, ScaleDIP(Tokens.RadiusS), Tokens.Surface, Tokens.Border,
        Tokens.InkMuted, '忽略', FontReg, Enabled, False, 2, Tokens.FocusRing);
    end;
  finally
    G.Free;
  end;
end;

{ THbIcsBufferLedgerBar }

constructor THbIcsBufferLedgerBar.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FStateMachine := nil; FAnimHandle := 0; FLastTickMs := GetTickCount64;
  InitBarMetrics(56.0, 40, 10, 26, 96, 86, 8);
end;

destructor THbIcsBufferLedgerBar.Destroy;
begin
  StopScheduler; FStateMachine := nil;
  inherited Destroy;
end;

procedure THbIcsBufferLedgerBar.StopScheduler;
begin
  if FAnimHandle <> 0 then
  begin
    THbAnimationScheduler.Instance.Unsubscribe(FAnimHandle);
    FAnimHandle := 0;
  end;
end;

procedure THbIcsBufferLedgerBar.SyncSchedulerSubscription;
begin
  if Assigned(FStateMachine) and (FStateMachine.QueuedCount > 0) then
  begin
    if FAnimHandle = 0 then
      FAnimHandle := THbAnimationScheduler.Instance.Subscribe(OnBufferAnimTick, 50.0);
  end
  else StopScheduler;
end;

procedure THbIcsBufferLedgerBar.OnBufferAnimTick(ADeltaMs: Double);
begin
  FLastTickMs := GetTickCount64; SyncSchedulerSubscription; Invalidate;
end;

procedure THbIcsBufferLedgerBar.BindStateMachine(AMachine: TIcsOutboxBufferStateMachine);
begin
  FStateMachine := AMachine; RefreshFromMachine(0);
end;

procedure THbIcsBufferLedgerBar.RefreshFromMachine(ANowTickMs: UInt64);
begin
  if ANowTickMs > 0 then FLastTickMs := ANowTickMs else FLastTickMs := GetTickCount64;
  SyncSchedulerSubscription; Invalidate;
end;

function THbIcsBufferLedgerBar.CancelFirstQueued(ANowTickMs: UInt64): Boolean;
var Queued: TArray<TIcsBufferedItem>;
begin
  if not Assigned(FStateMachine) then Exit(False);
  Queued := FStateMachine.GetQueuedItemsSnapshot;
  if Length(Queued) = 0 then Exit(False);
  Result := CancelItem(Queued[0].ItemId, ANowTickMs);
end;

function THbIcsBufferLedgerBar.CancelItem(const AItemId: string; ANowTickMs: UInt64): Boolean;
var
  Tick: UInt64;
  Err: string;
begin
  if not Assigned(FStateMachine) then Exit(False);
  if ANowTickMs > 0 then Tick := ANowTickMs else Tick := GetTickCount64;
  FLastTickMs := Tick;
  Result := FStateMachine.TryCancelInBuffer(AItemId, Tick, Err);
  SyncSchedulerSubscription; Invalidate;
  if Result and Assigned(FOnItemCancelled) then FOnItemCancelled(Self, AItemId);
end;

function THbIcsBufferLedgerBar.CurrentLedger: TIcsBatchOutcomeLedger;
begin
  if Assigned(FStateMachine) then Result := FStateMachine.ComputeLedger
  else Result := Default(TIcsBatchOutcomeLedger);
end;

function THbIcsBufferLedgerBar.CanRetryFailed: Boolean;
begin
  Result := Assigned(FStateMachine) and CurrentLedger.CanBlindRetryAll;
end;

function THbIcsBufferLedgerBar.IsSchedulerActive: Boolean;
begin
  Result := FAnimHandle <> 0;
end;

function THbIcsBufferLedgerBar.HitTestButton(X, Y: Integer): Integer;
begin
  if not Assigned(FStateMachine) then Exit(0);
  Result := HitTestPair(FStateMachine.QueuedCount > 0, CanRetryFailed, X, Y, 1, 2);
end;

procedure THbIcsBufferLedgerBar.HandleButtonClick(AButtonIndex: Integer);
begin
  if AButtonIndex = 1 then SimulateCancelClick(0)
  else if AButtonIndex = 2 then SimulateRetryFailedClick;
end;

function THbIcsBufferLedgerBar.SimulateCancelClick(ANowTickMs: UInt64): Boolean;
begin
  Result := CancelFirstQueued(ANowTickMs);
end;

function THbIcsBufferLedgerBar.SimulateRetryFailedClick: Boolean;
begin
  // Fail-Closed: Never fire RetryAll when OutcomeUnknownCount > 0
  if not CanRetryFailed then Exit(False);
  if Assigned(FOnRetryDeterministicFailed) then FOnRetryDeterministicFailed(Self);
  Result := True;
end;

procedure THbIcsBufferLedgerBar.Paint;
var
  Tokens: THbTokens;
  G: TGPGraphics;
  FontReg, FontBold, FontSmall: TGPFont;
  IsDark: Boolean;
  BoxR, TopTextR, BotTextR: TGPRectF;
  CancelR, RetryR: TRect;
  Ledger: TIcsBatchOutcomeLedger;
  Queued: TArray<TIcsBufferedItem>;
  TopStr, BotStr: string;
  BorderColor, BotColor: TAlphaColor;
  RightLim: Integer;
begin
  BeginCardPaint(G, Tokens, FontReg, FontBold, FontSmall, BoxR, IsDark);
  try
    Ledger := CurrentLedger;
    if Assigned(FStateMachine) then Queued := FStateMachine.GetQueuedItemsSnapshot else Queued := nil;

    if Ledger.OutcomeUnknownCount > 0 then
    begin BorderColor := Tokens.Danger; BotColor := Tokens.Danger; end
    else
    begin
      BotColor := Tokens.InkMuted;
      if Length(Queued) > 0 then BorderColor := Tokens.Change else BorderColor := Tokens.Border;
    end;

    DrawWebRoundedSurface(G, BoxR, ScaleDIP(Tokens.RadiusS), Tokens.SurfaceAlt, BorderColor, 0, IsDark);

    ButtonRects(CancelR, RetryR);
    RightLim := RightLimitPx(Assigned(FStateMachine), CancelR);

    if Length(Queued) > 0 then
      TopStr := Format('缓冲待发 %d 项 | 首项 %s 剩余 %.1fs 可撤回',
        [Length(Queued), Queued[0].Summary, Queued[0].RemainingMs(FLastTickMs) / 1000.0])
    else if Assigned(FStateMachine) then TopStr := '外发缓冲队列空闲'
    else TopStr := '未绑定缓冲状态机';

    BotStr := Ledger.BuildHonestSummary;
    TopTextR := MakeRect(ScaleDIP(12.0), ScaleDIP(6.0),
      Max(40.0, Single(RightLim) - ScaleDIP(12.0)), ScaleDIP(22.0));
    BotTextR := MakeRect(ScaleDIP(12.0), ScaleDIP(28.0),
      Max(40.0, Single(RightLim) - ScaleDIP(12.0)), ScaleDIP(22.0));

    DrawBarText(G, TopStr, FontBold, TopTextR, Tokens.Ink);
    DrawBarText(G, BotStr, FontSmall, BotTextR, BotColor);

    if Assigned(FStateMachine) then
    begin
      DrawBarButton(G, CancelR, ScaleDIP(Tokens.RadiusS), Tokens.Soft, Tokens.Border,
        Tokens.Ink, '立即撤回', FontReg, Enabled and (Length(Queued) > 0), False, 1, Tokens.FocusRing);
      DrawBarButton(G, RetryR, ScaleDIP(Tokens.RadiusS), Tokens.Primary, Tokens.Primary,
        Tokens.OnPrimary, '重试失败项', FontBold, Enabled and CanRetryFailed, Focused, 2, Tokens.FocusRing);
    end;
  finally
    G.Free;
  end;
end;

end.
