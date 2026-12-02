{ ============================================================================
  DeepBase.VCL.HB.Waterfall.Card - Waterfall Card & Containment Surface Unit

  Version: 1.0 (Delphi 13.1 on Win64)
  Description: Extracted card renderer and flicker-free subcontainers for
               THbFacetWaterfall:
               - Nested L0/L1/L2 containment painting (outer wraps inner)
               - Single-pixel horizontal hairline row separation
               - Compact vs expanded high-contrast layout and DPI scaling
  ============================================================================ }

unit DeepBase.VCL.HB.Waterfall.Card;

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  Winapi.Windows,
  Winapi.Messages,
  System.SysUtils,
  System.Classes,
  System.Types,
  System.UITypes,
  System.Math,
  Vcl.Controls,
  Vcl.Graphics,
  Vcl.Forms,
  Vcl.ExtCtrls,
  Vcl.StdCtrls,
  DeepBase.HB.Core,
  DeepBase.HB.Waterfall.Types,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.Controls,
  DeepBase.VCL.HB.Cards;

const
  HB_WF_COMPACT_HEIGHT_DIP = 38;
  HB_WF_EXPANDED_MIN_HEIGHT_DIP = 164;
  HB_WF_NEST_LEFT_DIP = 14;
  HB_WF_NEST_RIGHT_DIP = 8;
  HB_WF_CLOSE_PAD_DIP = 6;
  HB_WF_ROOT_GAP_DIP = 6;
  HB_WF_ACCENT_BAR_DIP = 4;

type
  /// <summary>
  /// Internal high-performance flicker-free subpanel with clipped children.
  /// </summary>
  THbWaterfallSubPanel = class(THbCustomControl, IHbSurfaceProvider)
  private
    FUseCustomBg: Boolean;
    FCustomBg: TAlphaColor;
    FCornerRadiusDip: Integer;
  protected
    procedure CreateParams(var Params: TCreateParams); override;
    procedure WMEraseBkgnd(var Message: TWMEraseBkgnd); message WM_ERASEBKGND;
    procedure Paint; override;
  public
    constructor Create(AOwner: TComponent); override;
    procedure SetBadgeSurface(AColor: TAlphaColor; ARadiusDip: Integer = 6);
    function GetSurfaceColor: TAlphaColor; override;
    property UseCustomBg: Boolean read FUseCustomBg;
    property CustomBg: TAlphaColor read FCustomBg;
  end;

  /// <summary>
  /// Internal high-performance flicker-free scrollbox with clipped children.
  /// </summary>
  THbWaterfallScrollBox = class(TScrollBox, IHbSurfaceProvider)
  private
    FOnViewportScroll: TNotifyEvent;
    FOnViewportResize: TNotifyEvent;
    FLastResizeWidth: Integer;
  protected
    procedure CreateParams(var Params: TCreateParams); override;
    procedure Resize; override;
    procedure WMEraseBkgnd(var Message: TWMEraseBkgnd); message WM_ERASEBKGND;
    procedure WMVScroll(var Message: TWMVScroll); message WM_VSCROLL;
    function DoMouseWheel(Shift: TShiftState; WheelDelta: Integer;
      MousePos: TPoint): Boolean; override;
    procedure PaintWindow(DC: HDC); override;
  public
    constructor Create(AOwner: TComponent); override;
    function GetSurfaceColor: TAlphaColor;
    property OnViewportScroll: TNotifyEvent read FOnViewportScroll write FOnViewportScroll;
    property OnViewportResize: TNotifyEvent read FOnViewportResize write FOnViewportResize;
  end;

  /// <summary>
  /// Strongly-typed child card widget inside THbFacetWaterfall.
  /// </summary>
  THbWaterfallRowVisual = record
    ShowLevelBadge: Boolean;
    ReserveCustomActions: Boolean;
    IsFirstVisible: Boolean;
    IsLastVisible: Boolean;
    PrevDepth: Integer;
    NextDepth: Integer;
    TopGapPx: Integer;
    BottomNestPadPx: Integer;
    class function DefaultFor(ADepth: Integer; AShowLevelBadge: Boolean): THbWaterfallRowVisual; static;
  end;

  THbWaterfallCard = class(THbCard)
  private
    FPnlBadge: THbWaterfallSubPanel;
    FLblBadge: TLabel;
    FBtnFold: THbButton;
    FBtnDetail: THbButton;
    FBtnActions: array[0..HB_WF_CUSTOM_ACTION_COUNT - 1] of THbButton;
    FReserveCustomActions: Boolean;
    FLblTitle: TLabel;
    FLblSummary: TLabel;
    FLblDetails: TLabel;
    FLblStateBadge: TLabel;
    FStateText: string;
    FStateColor: TColor;
    FStateWidth, FStateTextWidth, FStateRight: Integer;
    FLastPPI: Integer;
    FLastIsExpanded: Boolean;
    FDepth: Integer;
    FShowLevelBadge: Boolean;
    FHasSummaryText: Boolean;
    FRowVisual: THbWaterfallRowVisual;
    FTextLeft: Integer;
    FDividerY: Integer;
    FDetailWellRect: TRect;
    FAccentColor: TAlphaColor;
    FContainmentRect: TRect;
  protected
    procedure Paint; override;
    procedure Resize; override;
  public
    constructor Create(AOwner: TComponent); override;
    function GetStateSignal(out AText: string; out AColor: TColor;
      out AWidth, ATextWidth, ARight: Integer): Boolean;
    function GetLevelBadgeVisual(out ABgColor: TAlphaColor; out AFgColor: TColor): Boolean;
    function IsLevelBadgeVisible: Boolean;
    function TextLeft: Integer;
    function BadgeLeft: Integer;
    function ContainmentRect: TRect;
    function TryGetCustomActionMetrics(ASlotIndex: Integer; out AVisible, AEnabled: Boolean;
      out ACaption, AIconName, AHint: string; out ABounds: TRect): Boolean;
    function TriggerCustomAction(ASlotIndex: Integer): Boolean;
    procedure UpdateCustomActions(const AActions: THbWaterfallCardActions; AIndex: Integer;
      AOnAction0, AOnAction1: TNotifyEvent; AReserveSlots: Boolean);
    procedure RelayoutInnerControls;
    class function EstimateSlotHeight(const AItem: THbWaterfallCardData;
      ACardWidth, APPI: Integer; const AVisual: THbWaterfallRowVisual;
      const ATokens: THbTokens): Integer; static;
    procedure UpdateCard(const AItem: THbWaterfallCardData; AMode: THbWaterfallMode;
      const ATokens: THbTokens; APPI: Integer; AIndex: Integer;
      AOnFold, AOnDetail: TNotifyEvent; AShowLevelBadge: Boolean = True); overload;
    procedure UpdateCard(const AItem: THbWaterfallCardData; AMode: THbWaterfallMode;
      const ATokens: THbTokens; APPI: Integer; AIndex: Integer;
      AOnFold, AOnDetail: TNotifyEvent; const AVisual: THbWaterfallRowVisual); overload;
  end;


implementation

uses
  Winapi.GDIPAPI,
  Winapi.GDIPOBJ,
  DeepBase.VCL.HB.RenderInfra;

function HbBlendColor(ABase, AOverlay: TAlphaColor; AWeight: Double): TAlphaColor;
var
  W, Inv: Double;
  R, G, B: Byte;
begin
  W := EnsureRange(AWeight, 0.0, 1.0);
  Inv := 1.0 - W;
  R := Round(((ABase shr 16) and $FF) * Inv + ((AOverlay shr 16) and $FF) * W);
  G := Round(((ABase shr 8) and $FF) * Inv + ((AOverlay shr 8) and $FF) * W);
  B := Round((ABase and $FF) * Inv + (AOverlay and $FF) * W);
  // Why: W1024 — `$FF shl 24` is signed Integer shift; widen to Cardinal first.
  Result := (Cardinal($FF) shl 24) or (Cardinal(R) shl 16) or
    (Cardinal(G) shl 8) or Cardinal(B);
end;

class function THbWaterfallRowVisual.DefaultFor(ADepth: Integer;
  AShowLevelBadge: Boolean): THbWaterfallRowVisual;
begin
  Result.ShowLevelBadge := AShowLevelBadge;
  Result.ReserveCustomActions := False;
  Result.IsFirstVisible := True;
  Result.IsLastVisible := True;
  Result.PrevDepth := -1;
  Result.NextDepth := -1;
  Result.TopGapPx := 0;
  Result.BottomNestPadPx := 0;
end;

{ THbWaterfallSubPanel }

constructor THbWaterfallSubPanel.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  // Parent THbFacetWaterfall is already DoubleBuffered; nested DB bitmaps
  // realloc on every resize and dominate Gate #5 Form.Update cost.
  DoubleBuffered := False;
  ControlStyle := [csAcceptsControls, csCaptureMouse, csOpaque];
end;

procedure THbWaterfallSubPanel.CreateParams(var Params: TCreateParams);
begin
  inherited CreateParams(Params);
  Params.Style := Params.Style or WS_CLIPCHILDREN or WS_CLIPSIBLINGS;
  Params.WindowClass.Style := Params.WindowClass.Style and not (CS_HREDRAW or CS_VREDRAW);
end;

procedure THbWaterfallSubPanel.WMEraseBkgnd(var Message: TWMEraseBkgnd);
begin
  Message.Result := 1;
end;

procedure THbWaterfallSubPanel.SetBadgeSurface(AColor: TAlphaColor; ARadiusDip: Integer);
begin
  FUseCustomBg := True;
  FCustomBg := AColor;
  FCornerRadiusDip := Max(0, ARadiusDip);
  Color := AlphaColorToColor(AColor);
  Invalidate;
end;

procedure THbWaterfallSubPanel.Paint;
var
  DC: HDC;
  Scope: THbPaintScope;
  ParentBg: TAlphaColor;
begin
  DC := Canvas.Handle;
  SelectObject(DC, GetStockObject(DC_BRUSH));
  if not FUseCustomBg then
  begin
    SetDCBrushColor(DC, ColorToRGB(AlphaColorToColor(THbTheme.Tokens.Surface)));
    Winapi.Windows.FillRect(DC, ClientRect, GetStockObject(DC_BRUSH));
    Exit;
  end;

  // Fill parent card surface first so rounded badge corners have zero rectangular bleed.
  ParentBg := GetContainerBgColor;
  SetDCBrushColor(DC, ColorToRGB(AlphaColorToColor(ParentBg)));
  Winapi.Windows.FillRect(DC, ClientRect, GetStockObject(DC_BRUSH));

  Scope := THbPaintScope.BeginPaint(Canvas, ClientRect);
  try
    HbDrawWebRoundedSurface(Scope.Graphics,
      MakeRect(0.5, 0.5, Max(1.0, Width - 1.0), Max(1.0, Height - 1.0)),
      ScaleDIP(FCornerRadiusDip), FCustomBg, TAlphaColors.Null, 0, THbTheme.IsDarkSurface);
  finally
    Scope.EndPaint;
  end;
end;

function THbWaterfallSubPanel.GetSurfaceColor: TAlphaColor;
begin
  if FUseCustomBg then
    Result := FCustomBg
  else
    Result := THbTheme.Tokens.Surface;
end;

{ THbWaterfallScrollBox }

constructor THbWaterfallScrollBox.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  // Nested double-buffer bitmaps realloc on resize; parent waterfall owns DB.
  DoubleBuffered := False;
  ControlStyle := ControlStyle + [csOpaque] - [csParentBackground];
  BorderStyle := bsNone;
end;

procedure THbWaterfallScrollBox.CreateParams(var Params: TCreateParams);
begin
  inherited CreateParams(Params);
  Params.Style := Params.Style or WS_CLIPCHILDREN or WS_CLIPSIBLINGS;
  Params.WindowClass.Style := Params.WindowClass.Style and not (CS_HREDRAW or CS_VREDRAW);
end;

procedure THbWaterfallScrollBox.Resize;
begin
  inherited;
  if (Width > 0) and (Width <> FLastResizeWidth) then
  begin
    FLastResizeWidth := Width;
    if Assigned(FOnViewportResize) then
      FOnViewportResize(Self);
  end;
end;

procedure THbWaterfallScrollBox.WMEraseBkgnd(var Message: TWMEraseBkgnd);
begin
  Message.Result := 1;
end;

procedure THbWaterfallScrollBox.WMVScroll(var Message: TWMVScroll);
begin
  inherited;
  if Assigned(FOnViewportScroll) then
    FOnViewportScroll(Self);
end;

function THbWaterfallScrollBox.DoMouseWheel(Shift: TShiftState; WheelDelta: Integer;
  MousePos: TPoint): Boolean;
var
  NewPos: Integer;
begin
  Result := inherited DoMouseWheel(Shift, WheelDelta, MousePos);
  if not Result then
  begin
    NewPos := VertScrollBar.Position - (WheelDelta div 2);
    if NewPos < 0 then
      NewPos := 0
    else if NewPos > VertScrollBar.Range - ClientHeight then
      NewPos := Max(0, VertScrollBar.Range - ClientHeight);
    if NewPos <> VertScrollBar.Position then
    begin
      VertScrollBar.Position := NewPos;
      Result := True;
    end;
  end;
  if Assigned(FOnViewportScroll) then
    FOnViewportScroll(Self);
end;

procedure THbWaterfallScrollBox.PaintWindow(DC: HDC);
var
  R: TRect;
begin
  SelectObject(DC, GetStockObject(DC_BRUSH));
  SetDCBrushColor(DC, ColorToRGB(AlphaColorToColor(THbTheme.Tokens.Surface)));
  R := ClientRect;
  Winapi.Windows.FillRect(DC, R, GetStockObject(DC_BRUSH));
end;

function THbWaterfallScrollBox.GetSurfaceColor: TAlphaColor;
begin
  Result := THbTheme.Tokens.Surface;
end;

{ THbWaterfallCard }

constructor THbWaterfallCard.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  // Card base already DoubleBuffered; keep a single buffer layer under scroll host.
  DoubleBuffered := False;
  Align := alTop;
  AlignWithMargins := True;

  FPnlBadge := THbWaterfallSubPanel.Create(Self);
  FPnlBadge.Parent := Self;

  FLblBadge := TLabel.Create(FPnlBadge);
  FLblBadge.Parent := FPnlBadge;
  FLblBadge.Align := alClient;
  FLblBadge.Alignment := taCenter;
  FLblBadge.Layout := tlCenter;
  FLblBadge.Font.Style := [fsBold];
  FLblBadge.Transparent := True;

  FBtnFold := THbButton.Create(Self);
  FBtnFold.Parent := Self;
  FBtnFold.Kind := bkGhost;

  ShowHint := True;
  // Fixed compact top-right toggle button (never stretches vertically when card expands)
  FBtnDetail := THbButton.Create(Self);
  FBtnDetail.Parent := Self;
  FBtnDetail.Kind := bkSoft;
  FBtnDetail.Pill := True;
  FBtnDetail.Anchors := [akTop, akRight];
  FBtnDetail.ShowHint := True;

  for var S := 0 to HB_WF_CUSTOM_ACTION_COUNT - 1 do
  begin
    FBtnActions[S] := THbButton.Create(Self);
    FBtnActions[S].Parent := Self;
    FBtnActions[S].Kind := bkGhost;
    FBtnActions[S].Size := bsS;
    FBtnActions[S].Pill := True;
    FBtnActions[S].Anchors := [akTop, akRight];
    FBtnActions[S].Visible := False;
    FBtnActions[S].Enabled := False;
    FBtnActions[S].TabStop := False;
    FBtnActions[S].ShowHint := False;
    FBtnActions[S].Hint := '';
  end;
  FReserveCustomActions := False;

  FLblTitle := TLabel.Create(Self);
  FLblTitle.Parent := Self;
  FLblTitle.AutoSize := False;
  FLblTitle.Transparent := True;
  FLblTitle.EllipsisPosition := epEndEllipsis;
  FLblTitle.Font.Style := [fsBold];

  FLblSummary := TLabel.Create(Self);
  FLblSummary.Parent := Self;
  FLblSummary.AutoSize := False;
  FLblSummary.Transparent := True;
  FLblSummary.EllipsisPosition := epEndEllipsis;

  FLblDetails := TLabel.Create(Self);
  FLblDetails.Parent := Self;
  FLblDetails.AutoSize := False;
  FLblDetails.Transparent := True;
  FLblDetails.WordWrap := True;

  FLblStateBadge := TLabel.Create(Self);
  FLblStateBadge.Parent := Self;
  FLblStateBadge.AutoSize := False;
  FLblStateBadge.Alignment := taCenter;
  FLblStateBadge.Layout := tlCenter;
  FLblStateBadge.Font.Style := [fsBold];
  FLblStateBadge.Transparent := False;
  FLblStateBadge.Visible := False;
  FLastPPI := 96;
  FLastIsExpanded := False;
  FShowLevelBadge := True;
  FHasSummaryText := False;
  FTextLeft := 0;
  FDividerY := 0;
  FDetailWellRect := TRect.Empty;
  FAccentColor := TAlphaColors.Null;
  FContainmentRect := TRect.Empty;
end;

function THbWaterfallCard.GetLevelBadgeVisual(out ABgColor: TAlphaColor; out AFgColor: TColor): Boolean;
begin
  Result := Assigned(FPnlBadge) and FPnlBadge.Visible and Assigned(FLblBadge) and FPnlBadge.UseCustomBg;
  if Result then
  begin
    ABgColor := FPnlBadge.CustomBg;
    AFgColor := FLblBadge.Font.Color;
  end
  else
  begin
    ABgColor := TAlphaColors.Null;
    AFgColor := clNone;
  end;
end;

function THbWaterfallCard.IsLevelBadgeVisible: Boolean;
begin
  Result := Assigned(FPnlBadge) and FPnlBadge.Visible;
end;

function THbWaterfallCard.TextLeft: Integer;
begin
  Result := FTextLeft;
end;

function THbWaterfallCard.BadgeLeft: Integer;
begin
  if Assigned(FPnlBadge) and FPnlBadge.Visible then
    Result := FPnlBadge.Left
  else
    Result := FTextLeft;
end;

function THbWaterfallCard.ContainmentRect: TRect;
begin
  Result := FContainmentRect;
end;

function THbWaterfallCard.TryGetCustomActionMetrics(ASlotIndex: Integer;
  out AVisible, AEnabled: Boolean; out ACaption, AIconName, AHint: string;
  out ABounds: TRect): Boolean;
var
  Btn: THbButton;
begin
  AVisible := False;
  AEnabled := False;
  ACaption := '';
  AIconName := '';
  AHint := '';
  ABounds := TRect.Empty;
  if (ASlotIndex < 0) or (ASlotIndex >= HB_WF_CUSTOM_ACTION_COUNT) then
    Exit(False);
  Btn := FBtnActions[ASlotIndex];
  if not Assigned(Btn) then
    Exit(False);
  AVisible := Btn.Visible;
  AEnabled := Btn.Enabled;
  ACaption := Btn.Caption;
  AIconName := Btn.IconName;
  AHint := Btn.Hint;
  ABounds := Btn.BoundsRect;
  Result := True;
end;

function THbWaterfallCard.TriggerCustomAction(ASlotIndex: Integer): Boolean;
var
  Btn: THbButton;
begin
  Result := False;
  if (ASlotIndex < 0) or (ASlotIndex >= HB_WF_CUSTOM_ACTION_COUNT) then
    Exit;
  Btn := FBtnActions[ASlotIndex];
  if Assigned(Btn) and Btn.Visible and Btn.Enabled then
  begin
    Btn.Click;
    Result := True;
  end;
end;

procedure THbWaterfallCard.UpdateCustomActions(const AActions: THbWaterfallCardActions;
  AIndex: Integer; AOnAction0, AOnAction1: TNotifyEvent; AReserveSlots: Boolean);
var
  S: Integer;
  Btn: THbButton;
  AnyVis: Boolean;
begin
  AnyVis := False;
  for S := 0 to HB_WF_CUSTOM_ACTION_COUNT - 1 do
  begin
    Btn := FBtnActions[S];
    if not Assigned(Btn) then
      Continue;
    Btn.Tag := AIndex;
    if S = 0 then
      Btn.OnClick := AOnAction0
    else
      Btn.OnClick := AOnAction1;

    if AActions[S].HasVisualContent then
    begin
      Btn.Caption := AActions[S].Caption;
      Btn.IconName := AActions[S].IconName;
      Btn.Hint := AActions[S].Hint;
      Btn.ShowHint := Trim(AActions[S].Hint) <> '';
      Btn.Enabled := not AActions[S].Disabled;
      Btn.TabStop := Btn.Enabled;
      Btn.Kind := bkGhost;
      Btn.Visible := True;
      AnyVis := True;
    end
    else
    begin
      // No bound content -> completely blank, transparent, invisible, and non-clickable.
      Btn.Visible := False;
      Btn.Enabled := False;
      Btn.TabStop := False;
      Btn.Caption := '';
      Btn.IconName := '';
      Btn.Hint := '';
      Btn.ShowHint := False;
    end;
  end;
  FReserveCustomActions := AReserveSlots or AnyVis;
  RelayoutInnerControls;
end;

class function THbWaterfallCard.EstimateSlotHeight(const AItem: THbWaterfallCardData;
  ACardWidth, APPI: Integer; const AVisual: THbWaterfallRowVisual;
  const ATokens: THbTokens): Integer;
var
  DpiScale: Double;
  CardW, SelfLeft, SelfRight, SelfTop, LeftX, RightX, WellW, InnerPad, DetailFontH: Integer;
  DetailH, WellTop, WellH, BodyH: Integer;
  DetailTextStr: string;
  LMeasured: TSize;
begin
  DpiScale := Max(96, APPI) / 96.0;
  SelfTop := IfThen(AVisual.ShowLevelBadge and (AItem.Depth > 0) and (AVisual.PrevDepth <> AItem.Depth),
    Round(3 * DpiScale), 0);
  if not AItem.IsExpanded then
  begin
    Result := AVisual.TopGapPx + SelfTop + Round(HB_WF_COMPACT_HEIGHT_DIP * DpiScale) + AVisual.BottomNestPadPx;
    Exit;
  end;

  CardW := Max(Round(240 * DpiScale), ACardWidth);
  if AVisual.ShowLevelBadge then
  begin
    SelfLeft := AItem.Depth * Round(HB_WF_NEST_LEFT_DIP * DpiScale);
    SelfRight := CardW - AItem.Depth * Round(HB_WF_NEST_RIGHT_DIP * DpiScale);
  end
  else
  begin
    SelfLeft := 0;
    SelfRight := CardW;
  end;

  LeftX := SelfLeft + Round(16 * DpiScale);
  if AVisual.ShowLevelBadge then
    LeftX := LeftX + Round(32 * DpiScale);
  if AItem.HasChildren then
    LeftX := LeftX + Round(28 * DpiScale);
  RightX := SelfRight - Round(14 * DpiScale);
  InnerPad := Round(10 * DpiScale);
  WellW := Max(Round(100 * DpiScale), RightX - LeftX);

  DetailTextStr := '详情：' + AItem.DetailText;
  if AItem.QuoteSource <> '' then
    DetailTextStr := DetailTextStr + sLineBreak + sLineBreak + '引用：' + AItem.QuoteSource;
  DetailFontH := MulDiv(9, Max(96, APPI), 72);
  LMeasured := THbTextMeasureCache.MeasureText(0, DetailTextStr,
    ATokens.FontFamily, DetailFontH, 0, Max(Round(80 * DpiScale), WellW - InnerPad * 2), True);
  DetailH := Max(Round(44 * DpiScale), LMeasured.cy + Round(6 * DpiScale));
  WellTop := SelfTop + Round(76 * DpiScale);
  WellH := DetailH + InnerPad * 2;
  BodyH := Max(SelfTop + Round(HB_WF_EXPANDED_MIN_HEIGHT_DIP * DpiScale),
    WellTop + WellH + Round(14 * DpiScale));
  Result := AVisual.TopGapPx + BodyH + AVisual.BottomNestPadPx;
end;

procedure THbWaterfallCard.Paint;
var
  Scope: THbPaintScope;
  Tokens: THbTokens;
  DpiScale, WellRad: Single;
  IsDark: Boolean;
  L, NestL, NestR, ClosePad, LayerLeft, LayerRight, LayerBottom, OuterClosers, K: Integer;
  SelfLeft, SelfRight, SelfTop, SelfBottom, RailW: Integer;
  OpensTop, ClosesBottom: Boolean;
  LevelCol, TintBg, BorderCol, FillCol: TAlphaColor;
  Pen: TGPPen;
  Brush: TGPSolidBrush;
  WellRect: TGPRectF;
  procedure FillBox(AL, AT, AR, AB: Integer; ACol: TAlphaColor);
  begin
    if (AR <= AL) or (AB <= AT) then Exit;
    Brush := TGPSolidBrush.Create(ACol);
    try
      Scope.Graphics.FillRectangle(Brush, Single(AL), Single(AT), Single(AR - AL), Single(AB - AT));
    finally
      Brush.Free;
    end;
  end;
  procedure DrawLinePx(AX1, AY1, AX2, AY2: Integer; ACol: TAlphaColor; AThick: Single = 1.0);
  begin
    Pen := TGPPen.Create(ACol, AThick);
    try
      Scope.Graphics.DrawLine(Pen, Single(AX1), Single(AY1), Single(AX2), Single(AY2));
    finally
      Pen.Free;
    end;
  end;
begin
  Tokens := THbTheme.Tokens;
  DpiScale := Max(96, FLastPPI) / 96.0;
  IsDark := RelativeLuminance(Tokens.Surface) < 0.2;

  // Fill base with scrollbox surface so closing nested bottom steps blend cleanly.
  Canvas.Brush.Color := AlphaColorToColor(Tokens.Surface);
  Canvas.FillRect(ClientRect);

  Scope := THbPaintScope.BeginPaint(Canvas, ClientRect);
  try
    if not FShowLevelBadge then
    begin
      // Flat list mode: flush hairline-separated rows; expanded card stands out starkly.
      if FLastIsExpanded then
        FillCol := Tokens.SurfaceAlt
      else
        FillCol := Tokens.SurfaceQuiet;
      FillBox(0, 0, Width, Height, FillCol);

      // Outer left/right framing edges
      DrawLinePx(0, 0, 0, Height, Tokens.Border);
      DrawLinePx(Width - 1, 0, Width - 1, Height, Tokens.Border);
      if FRowVisual.IsFirstVisible then
        DrawLinePx(0, 0, Width, 0, Tokens.Border);

      if FLastIsExpanded then
      begin
        RailW := Max(3, Round(HB_WF_ACCENT_BAR_DIP * DpiScale));
        FillBox(0, 0, RailW, Height, Tokens.Primary);
        BorderCol := HbBlendColor(Tokens.Border, Tokens.Primary, IfThen(IsDark, 0.45, 0.35));
        DrawLinePx(0, 0, Width, 0, BorderCol);
        DrawLinePx(0, Height - 1, Width, Height - 1, BorderCol);
      end
      else
      begin
        // Single crisp horizontal hairline between rows to maximize information density.
        DrawLinePx(0, Height - 1, Width, Height - 1, Tokens.Border);
      end;
    end
    else
    begin
      // Nested containment mode: outer L0 wraps L1 which wraps L2 seamlessly across virtualized rows.
      NestL := Round(HB_WF_NEST_LEFT_DIP * DpiScale);
      NestR := Round(HB_WF_NEST_RIGHT_DIP * DpiScale);
      ClosePad := Round(HB_WF_CLOSE_PAD_DIP * DpiScale);

      // 1. Paint enclosing ancestor frames from outer depth 0 inward to FDepth - 1
      for L := 0 to FDepth - 1 do
      begin
        LayerLeft := L * NestL;
        LayerRight := Width - L * NestR;
        ClosesBottom := (FRowVisual.NextDepth <= L);
        if ClosesBottom then
        begin
          OuterClosers := 0;
          for K := 0 to L - 1 do
            if FRowVisual.NextDepth <= K then
              Inc(OuterClosers);
          LayerBottom := Height - OuterClosers * ClosePad;
        end
        else
          LayerBottom := Height;

        LevelCol := Tokens.GetLevelColor(L);
        TintBg := HbBlendColor(Tokens.Surface, LevelCol, IfThen(IsDark, 0.10, 0.055));
        BorderCol := HbBlendColor(Tokens.Border, LevelCol, IfThen(IsDark, 0.48, 0.40));
        FillBox(LayerLeft, 0, LayerRight, LayerBottom, TintBg);
        FillBox(LayerLeft, 0, LayerLeft + Max(3, Round(3 * DpiScale)), LayerBottom, LevelCol);
        DrawLinePx(LayerRight - 1, 0, LayerRight - 1, LayerBottom, BorderCol);
        if ClosesBottom then
          DrawLinePx(LayerLeft, LayerBottom - 1, LayerRight, LayerBottom - 1, BorderCol);
      end;

      // 2. Paint self containment frame at FDepth nested inside ancestors
      SelfLeft := FDepth * NestL;
      SelfRight := Width - FDepth * NestR;
      SelfTop := IfThen((FDepth > 0) and (FRowVisual.PrevDepth <> FDepth), Round(3 * DpiScale), 0);
      SelfBottom := Height - FRowVisual.BottomNestPadPx;
      OpensTop := FRowVisual.IsFirstVisible or (FRowVisual.PrevDepth <> FDepth) or
                  ((FDepth = 0) and (FRowVisual.TopGapPx > 0));
      if FDepth = 0 then
        ClosesBottom := (FRowVisual.NextDepth <= 0)
      else
        ClosesBottom := (FRowVisual.NextDepth < FDepth);

      LevelCol := Tokens.GetLevelColor(FDepth);
      BorderCol := HbBlendColor(Tokens.Border, LevelCol, IfThen(IsDark, 0.50, 0.42));
      if FLastIsExpanded then
        FillCol := HbBlendColor(Tokens.SurfaceAlt, LevelCol, IfThen(IsDark, 0.14, 0.045))
      else
        FillCol := HbBlendColor(Tokens.Surface, LevelCol, IfThen(IsDark, 0.11, 0.06));
      FillBox(SelfLeft, SelfTop, SelfRight, SelfBottom, FillCol);

      RailW := Max(3, Round(IfThen(FLastIsExpanded, HB_WF_ACCENT_BAR_DIP, 3) * DpiScale));
      FillBox(SelfLeft, SelfTop, SelfLeft + RailW, SelfBottom, LevelCol);
      DrawLinePx(SelfRight - 1, SelfTop, SelfRight - 1, SelfBottom, BorderCol);

      if OpensTop then
        DrawLinePx(SelfLeft, SelfTop, SelfRight, SelfTop, BorderCol);

      if ClosesBottom then
        DrawLinePx(SelfLeft, SelfBottom - 1, SelfRight, SelfBottom - 1, BorderCol)
      else
        // Hairline divider separating parent row from first child / sibling inside same box
        DrawLinePx(SelfLeft + RailW, SelfBottom - 1, SelfRight - 1, SelfBottom - 1, Tokens.Border);
    end;

    // 3. Expanded detail divider + sunken detail well (shared by flat and nested modes)
    if FLastIsExpanded then
    begin
      if FDividerY > 0 then
        DrawLinePx(FTextLeft, FDividerY,
          Max(FTextLeft + 16, FDetailWellRect.Right), FDividerY, Tokens.Border);
      if (FDetailWellRect.Width > 8) and (FDetailWellRect.Height > 8) then
      begin
        WellRect := MakeRect(Single(FDetailWellRect.Left), Single(FDetailWellRect.Top),
          Single(FDetailWellRect.Width), Single(FDetailWellRect.Height));
        WellRad := Max(4.0, THbTheme.GetScaledDIP(Tokens.RadiusS, FLastPPI));
        HbDrawWebRoundedSurface(Scope.Graphics, WellRect, WellRad,
          Tokens.Sunken, Tokens.Border, 0, IsDark);
      end;
    end;
  finally
    Scope.EndPaint;
  end;
end;

procedure THbWaterfallCard.Resize;
begin
  inherited;
  RelayoutInnerControls;
end;

procedure THbWaterfallCard.RelayoutInnerControls;
var
  DpiScale: Double;
  CardW, SelfLeft, SelfRight, SelfTop, SelfBottom, SelfH: Integer;
  BtnW, BtnH, PadR, ActW, ActGap, Act1Left, Act0Left, RightAnchorLeft, TitleRightLimit, BodyW, ParentW: Integer;
  BadgeW, BadgeH, BadgeLeft, LFontStyle: Integer;
  LMeasured: TSize;
  LeftInset, LvlSize, FoldSize, RowCenterY, TitleH, TitleW, InlineSummaryLeft: Integer;
  DetailWellTop, DetailInnerPad, DetailH, DesiredH: Integer;
  function RowTop(AItemH: Integer): Integer;
  begin
    if FLastIsExpanded then
      Result := SelfTop + Round(12 * DpiScale) + Max(0, (Round(26 * DpiScale) - AItemH) div 2)
    else
      Result := SelfTop + Max(Round(3 * DpiScale), ((SelfH - AItemH) div 2));
  end;
begin
  if not Assigned(FBtnDetail) then
    Exit;
  DpiScale := Max(96, FLastPPI) / 96.0;
  ParentW := 0;
  if Parent <> nil then
    if Parent.HandleAllocated then ParentW := Parent.ClientWidth else ParentW := Parent.Width;
  CardW := Width;
  if (CardW <= 0) and (ParentW > 0) then
    CardW := Max(240, ParentW - Margins.Left - Margins.Right);
  if CardW <= 0 then
    CardW := Round(480 * DpiScale);

  if FShowLevelBadge then
  begin
    SelfLeft := FDepth * Round(HB_WF_NEST_LEFT_DIP * DpiScale);
    SelfRight := CardW - FDepth * Round(HB_WF_NEST_RIGHT_DIP * DpiScale);
    SelfTop := IfThen((FDepth > 0) and (FRowVisual.PrevDepth <> FDepth), Round(3 * DpiScale), 0);
  end
  else
  begin
    SelfLeft := 0;
    SelfRight := CardW;
    SelfTop := 0;
  end;
  SelfBottom := Max(SelfTop + Round(32 * DpiScale), Height - FRowVisual.BottomNestPadPx);
  SelfH := SelfBottom - SelfTop;
  FContainmentRect := Rect(SelfLeft, SelfTop, SelfRight, SelfBottom);

  BtnW := Round(IfThen(FLastIsExpanded, 30, 26) * DpiScale);
  BtnH := Round(IfThen(FLastIsExpanded, 26, 22) * DpiScale);
  PadR := Round(IfThen(FLastIsExpanded, 14, 10) * DpiScale);
  FBtnDetail.SetBounds(Max(SelfLeft + Round(64 * DpiScale), SelfRight - BtnW - PadR), RowTop(BtnH), BtnW, BtnH);

  // Two consumer-bound custom action slots immediately to the left of the first-row expand button.
  ActGap := Round(4 * DpiScale);
  ActW := Round(IfThen(FLastIsExpanded, 28, 24) * DpiScale);
  if FBtnDetail.Visible then
    Act1Left := Max(SelfLeft + Round(40 * DpiScale), FBtnDetail.Left - ActGap - ActW)
  else
    Act1Left := Max(SelfLeft + Round(40 * DpiScale), SelfRight - PadR - ActW);
  Act0Left := Max(SelfLeft + Round(16 * DpiScale), Act1Left - ActGap - ActW);
  if Assigned(FBtnActions[1]) then
    FBtnActions[1].SetBounds(Act1Left, RowTop(BtnH), ActW, BtnH);
  if Assigned(FBtnActions[0]) then
    FBtnActions[0].SetBounds(Act0Left, RowTop(BtnH), ActW, BtnH);

  LeftInset := SelfLeft + Round(IfThen(FLastIsExpanded, 16, 12) * DpiScale);
  if FShowLevelBadge and Assigned(FPnlBadge) and FPnlBadge.Visible then
  begin
    LvlSize := Round(IfThen(FLastIsExpanded, 24, 20) * DpiScale);
    FPnlBadge.SetBounds(SelfLeft + Round(10 * DpiScale), RowTop(LvlSize), LvlSize, LvlSize);
    LeftInset := FPnlBadge.Left + FPnlBadge.Width + Round(8 * DpiScale);
  end;
  if Assigned(FBtnFold) and FBtnFold.Visible then
  begin
    FoldSize := Round(IfThen(FLastIsExpanded, 22, 20) * DpiScale);
    FBtnFold.SetBounds(LeftInset, RowTop(FoldSize), FoldSize, FoldSize);
    LeftInset := FBtnFold.Left + FBtnFold.Width + Round(6 * DpiScale);
  end;
  FTextLeft := LeftInset;

  if FReserveCustomActions then
    RightAnchorLeft := Act0Left
  else if FBtnDetail.Visible then
    RightAnchorLeft := FBtnDetail.Left
  else
    RightAnchorLeft := SelfRight - PadR;

  TitleRightLimit := RightAnchorLeft - Round(8 * DpiScale);
  if Assigned(FLblStateBadge) and FLblStateBadge.Visible then
  begin
    BadgeW := FLblStateBadge.Width;
    BadgeH := FLblStateBadge.Height;
    BadgeLeft := Max(FTextLeft, RightAnchorLeft - BadgeW - Round(8 * DpiScale));
    FLblStateBadge.SetBounds(BadgeLeft, RowTop(BadgeH), BadgeW, BadgeH);
    FStateRight := Margins.Left + FLblStateBadge.Left + FLblStateBadge.Width;
    if (ParentW > 0) and (FStateRight > ParentW) then
    begin
      FLblStateBadge.Left := Max(0, FLblStateBadge.Left - (FStateRight - ParentW));
      FStateRight := Margins.Left + FLblStateBadge.Left + FLblStateBadge.Width;
    end;
    TitleRightLimit := FLblStateBadge.Left - Round(8 * DpiScale);
  end;

  if not FLastIsExpanded then
  begin
    FDividerY := 0;
    FDetailWellRect := TRect.Empty;
    TitleH := Round(19 * DpiScale);
    RowCenterY := RowTop(TitleH);
    if Assigned(FLblTitle) then
    begin
      LMeasured := THbTextMeasureCache.MeasureText(0, FLblTitle.Caption,
        FLblTitle.Font.Name, Abs(FLblTitle.Font.Height), 1, 0, False);
      TitleW := Min(Max(Round(80 * DpiScale), TitleRightLimit - FTextLeft),
        LMeasured.cx + Round(8 * DpiScale));
      if FHasSummaryText and (TitleRightLimit - (FTextLeft + TitleW + Round(10 * DpiScale)) >= Round(80 * DpiScale)) then
      begin
        FLblTitle.SetBounds(FTextLeft, RowCenterY, TitleW, TitleH);
        InlineSummaryLeft := FTextLeft + TitleW + Round(10 * DpiScale);
        FLblSummary.Visible := True;
        FLblSummary.SetBounds(InlineSummaryLeft, RowCenterY + Round(1 * DpiScale),
          TitleRightLimit - InlineSummaryLeft, TitleH);
      end
      else
      begin
        FLblTitle.SetBounds(FTextLeft, RowCenterY, Max(Round(80 * DpiScale), TitleRightLimit - FTextLeft), TitleH);
        if Assigned(FLblSummary) then
          FLblSummary.Visible := False;
      end;
    end;
    Exit;
  end;

  if Assigned(FLblTitle) then
    FLblTitle.SetBounds(FTextLeft, SelfTop + Round(12 * DpiScale),
      Max(Round(80 * DpiScale), TitleRightLimit - FTextLeft), Round(26 * DpiScale));

  BodyW := Max(Round(100 * DpiScale), SelfRight - PadR - FTextLeft);
  if Assigned(FLblSummary) then
  begin
    FLblSummary.Visible := FHasSummaryText;
    FLblSummary.SetBounds(FTextLeft, SelfTop + Round(42 * DpiScale), BodyW, Round(22 * DpiScale));
  end;

  FDividerY := SelfTop + Round(68 * DpiScale);
  if Assigned(FLblDetails) and FLblDetails.Visible then
  begin
    DetailWellTop := SelfTop + Round(76 * DpiScale);
    DetailInnerPad := Round(10 * DpiScale);
    LFontStyle := 0;
    if fsBold in FLblDetails.Font.Style then LFontStyle := LFontStyle or 1;
    if fsItalic in FLblDetails.Font.Style then LFontStyle := LFontStyle or 2;
    LMeasured := THbTextMeasureCache.MeasureText(0, FLblDetails.Caption,
      FLblDetails.Font.Name, Abs(FLblDetails.Font.Height), LFontStyle,
      Max(Round(80 * DpiScale), BodyW - DetailInnerPad * 2), True);
    DetailH := Max(Round(44 * DpiScale), LMeasured.cy + Round(6 * DpiScale));
    FDetailWellRect := Rect(FTextLeft, DetailWellTop,
      FTextLeft + BodyW, DetailWellTop + DetailH + DetailInnerPad * 2);
    FLblDetails.SetBounds(FDetailWellRect.Left + DetailInnerPad,
      FDetailWellRect.Top + DetailInnerPad,
      Max(Round(80 * DpiScale), FDetailWellRect.Width - DetailInnerPad * 2), DetailH);
    DesiredH := Max(SelfTop + Round(HB_WF_EXPANDED_MIN_HEIGHT_DIP * DpiScale),
      FDetailWellRect.Bottom + Round(14 * DpiScale)) + FRowVisual.BottomNestPadPx;
    if Height <> DesiredH then
      Height := DesiredH;
  end
  else
    FDetailWellRect := TRect.Empty;
end;

procedure THbWaterfallCard.UpdateCard(const AItem: THbWaterfallCardData;
  AMode: THbWaterfallMode; const ATokens: THbTokens; APPI: Integer; AIndex: Integer;
  AOnFold, AOnDetail: TNotifyEvent; AShowLevelBadge: Boolean);
begin
  UpdateCard(AItem, AMode, ATokens, APPI, AIndex, AOnFold, AOnDetail,
    THbWaterfallRowVisual.DefaultFor(AItem.Depth, AShowLevelBadge));
end;

procedure THbWaterfallCard.UpdateCard(const AItem: THbWaterfallCardData;
  AMode: THbWaterfallMode; const ATokens: THbTokens; APPI: Integer; AIndex: Integer;
  AOnFold, AOnDetail: TNotifyEvent; const AVisual: THbWaterfallRowVisual);
var
  DpiScale: Double;
  SelfTop, OuterPadX, CardHeightPx: Integer;
  TitleStr, DetailTextStr, LStateText: string;
  LStateColor, LStateFg: TColor;
  LStateAlpha, LBadgeAlpha: TAlphaColor;
  LTextW, LBadgeW, LBadgeH, LFontStyle: Integer;
  LMeasured: TSize;
begin
  FLastPPI := Max(96, APPI);
  FLastIsExpanded := AItem.IsExpanded;
  FDepth := Max(0, AItem.Depth);
  FRowVisual := AVisual;
  FShowLevelBadge := AVisual.ShowLevelBadge;
  FHasSummaryText := Trim(AItem.SummaryText) <> '';
  DpiScale := FLastPPI / 96.0;
  Tag := AIndex;

  OuterPadX := Round(10 * DpiScale);
  SelfTop := IfThen(FShowLevelBadge and (FDepth > 0) and (AVisual.PrevDepth <> FDepth), Round(3 * DpiScale), 0);
  if AItem.IsExpanded then
    CardHeightPx := SelfTop + Round(HB_WF_EXPANDED_MIN_HEIGHT_DIP * DpiScale) + AVisual.BottomNestPadPx
  else
    CardHeightPx := SelfTop + Round(HB_WF_COMPACT_HEIGHT_DIP * DpiScale) + AVisual.BottomNestPadPx;

  Height := CardHeightPx;
  Margins.SetBounds(OuterPadX, AVisual.TopGapPx, OuterPadX, 0);

  LBadgeAlpha := ATokens.GetLevelColor(FDepth);
  if FShowLevelBadge then
  begin
    FAccentColor := LBadgeAlpha;
    FPnlBadge.Visible := True;
    FPnlBadge.SetBadgeSurface(LBadgeAlpha, 5);
    FLblBadge.Caption := IntToStr(FDepth);
    FLblBadge.Font.Name := ATokens.FontFamily;
    FLblBadge.Font.Height := -MulDiv(IfThen(AItem.IsExpanded, 9, 8), FLastPPI, 72);
    if RelativeLuminance(LBadgeAlpha) > 0.42 then
      FLblBadge.Font.Color := AlphaColorToColor($FF0F172A)
    else
      FLblBadge.Font.Color := clWhite;
  end
  else
  begin
    FAccentColor := ATokens.Primary;
    FPnlBadge.Visible := False;
  end;

  FBtnFold.Tag := AIndex;
  FBtnFold.OnClick := AOnFold;
  FBtnDetail.Tag := AIndex;
  if AItem.HasChildren then
  begin
    // S31 #4: 有子步骤时把右侧按钮直接统一为“展开/收起子步骤”，隐藏左侧重复三角，避免展开空白详情区。
    FBtnFold.Visible := False;
    FBtnDetail.Visible := True;
    FBtnDetail.OnClick := AOnFold;
    if AItem.Collapsed then
    begin
      FBtnDetail.Kind := bkGhost;
      FBtnDetail.Caption := '▾';
      FBtnDetail.Hint := '展开子步骤';
    end
    else
    begin
      FBtnDetail.Kind := bkSoft;
      FBtnDetail.Caption := '▴';
      FBtnDetail.Hint := '收起子步骤';
    end;
  end
  else
  begin
    FBtnFold.Visible := False;
    FBtnDetail.OnClick := AOnDetail;
    if (Trim(AItem.DetailText) <> '') or (Trim(AItem.QuoteSource) <> '') or AItem.IsExpanded then
    begin
      FBtnDetail.Visible := True;
      if AItem.IsExpanded then
      begin
        FBtnDetail.Kind := bkPrimary;
        FBtnDetail.Caption := '▴';
        FBtnDetail.Hint := '收起详情';
      end
      else
      begin
        FBtnDetail.Kind := bkGhost;
        FBtnDetail.Caption := '▾';
        FBtnDetail.Hint := '展开详情';
      end;
    end
    else
      FBtnDetail.Visible := False;
  end;
  FReserveCustomActions := AVisual.ReserveCustomActions;

  LStateAlpha := ATokens.Primary;
  LStateText := '';
  case AItem.State of
    wisActive:    begin LStateText := '当前'; LStateAlpha := ATokens.Primary; end;
    wisCompleted: begin LStateText := '完成'; LStateAlpha := ATokens.Success; end;
    wisWarning:   begin LStateText := '警告'; LStateAlpha := ATokens.Warning; end;
    wisBlocked:   begin LStateText := '堵住'; LStateAlpha := ATokens.Danger; end;
    wisDiscarded: begin LStateText := '丢弃'; LStateAlpha := ATokens.InkMuted; end;
    wisNormal:    begin FStateText := ''; FLblStateBadge.Visible := False; end;
  end;

  if LStateText <> '' then
  begin
    LStateColor := AlphaColorToColor(LStateAlpha);
    if RelativeLuminance(LStateAlpha) > 0.42 then
      LStateFg := AlphaColorToColor($FF0F172A)
    else
      LStateFg := clWhite;

    FLblStateBadge.Caption := LStateText;
    FLblStateBadge.Color := LStateColor;
    FLblStateBadge.Font.Name := ATokens.FontFamily;
    FLblStateBadge.Font.Color := LStateFg;
    FLblStateBadge.Font.Height := -MulDiv(8, FLastPPI, 72);

    LFontStyle := 0;
    if fsBold in FLblStateBadge.Font.Style then LFontStyle := LFontStyle or 1;
    if fsItalic in FLblStateBadge.Font.Style then LFontStyle := LFontStyle or 2;
    LMeasured := THbTextMeasureCache.MeasureText(0, LStateText,
      FLblStateBadge.Font.Name, Abs(FLblStateBadge.Font.Height), LFontStyle, 0, False);
    LTextW := LMeasured.cx;

    LBadgeW := Max(Round(42 * DpiScale), LTextW + Round(14 * DpiScale));
    LBadgeH := Round(20 * DpiScale);
    FLblStateBadge.SetBounds(0, 0, LBadgeW, LBadgeH);
    FLblStateBadge.Visible := True;
    FStateText := LStateText;
    FStateColor := LStateColor;
    FStateWidth := LBadgeW;
    FStateTextWidth := LTextW;
  end;

  if AMode = wmTimeline then
  begin
    if AItem.TimestampStr <> '' then
      TitleStr := '• [' + AItem.TimestampStr + '] ' + AItem.Title
    else
      TitleStr := '• ' + AItem.Title;
  end
  else
    TitleStr := '[' + AItem.CategoryTitle + '] ' + AItem.Title;

  if AItem.IsExpanded then
  begin
    Kind := ckSurface;
    Radius := rsM;
    Elevation := 2;
    FLblTitle.Font.Height := -MulDiv(11, FLastPPI, 72);
  end
  else
  begin
    if AMode = wmTimeline then Kind := ckOutline else Kind := ckQuiet;
    Radius := rsS;
    Elevation := 0;
    FLblTitle.Font.Height := -MulDiv(9, FLastPPI, 72);
  end;

  FLblTitle.Font.Name := ATokens.FontFamily;
  FLblTitle.Font.Style := [fsBold];
  FLblTitle.Font.Color := AlphaColorToColor(ATokens.Ink);
  FLblTitle.Caption := TitleStr;

  FLblSummary.Font.Name := ATokens.FontFamily;
  FLblSummary.Font.Height := -MulDiv(IfThen(AItem.IsExpanded, 9, 8), FLastPPI, 72);
  FLblSummary.Font.Style := [];
  FLblSummary.Font.Color := AlphaColorToColor(ATokens.InkMuted);
  FLblSummary.Caption := AItem.SummaryText;

  if AItem.IsExpanded then
  begin
    FLblDetails.Visible := True;
    FLblDetails.Font.Name := ATokens.FontFamily;
    FLblDetails.Font.Height := -MulDiv(9, FLastPPI, 72);
    FLblDetails.Font.Style := [];
    FLblDetails.Font.Color := AlphaColorToColor(ATokens.Ink);
    DetailTextStr := '详情：' + AItem.DetailText;
    if AItem.QuoteSource <> '' then
      DetailTextStr := DetailTextStr + sLineBreak + sLineBreak + '引用：' + AItem.QuoteSource;
    FLblDetails.Caption := DetailTextStr;
  end
  else
    FLblDetails.Visible := False;

  RelayoutInnerControls;
  Invalidate;
end;

function THbWaterfallCard.GetStateSignal(out AText: string; out AColor: TColor;
  out AWidth, ATextWidth, ARight: Integer): Boolean;
begin
  Result := FStateText <> '';
  AText := FStateText;
  AColor := FStateColor;
  AWidth := FStateWidth;
  ATextWidth := FStateTextWidth;
  ARight := FStateRight;
end;

end.
