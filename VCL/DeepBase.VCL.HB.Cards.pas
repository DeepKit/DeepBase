{ ============================================================================
  DeepBase.VCL.HB.Cards - HB Visual Infrastructure Business Cards & Containers

  Version: 1.0 (Delphi 13.1 on Win64)
  Description: Modern vector-rendered VCL container & business card components:
               - THbCard (ckSurface / ckSunken / ckHero / ckOutline container)
               - THbStatBig (Hero KPI metric number with trend)
               - THbListRow (High-density customer/task contact row)
               - THbEmptyState (Guidance empty state with illustration/action)
  Thread Safety: Main UI thread.
  ============================================================================ }

unit DeepBase.VCL.HB.Cards;

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  System.SysUtils,
  System.Classes,
  System.UITypes,
  System.UIConsts,
  System.Math,
  System.Types,
  Winapi.Windows,
  Winapi.Messages,
  Winapi.GDIPAPI,
  Winapi.GDIPOBJ,
  Vcl.Controls,
  Vcl.Graphics,
  Vcl.Forms,
  DeepBase.HB.Core,
  DeepBase.HB.DataState.Types,
  DeepBase.HB.Command.Router,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.Controls;

type
  THbCardKind = (ckSurface, ckSunken, ckHero, ckOutline, ckGhost, ckQuiet);
  THbCardRadius = (rsS, rsM, rsL);

  THbStatEmphasis = (peNormal, peHero);
  THbStatTrend = (trNone, trUp, trDown);

  THbEmptyStateMode = (esmNoData, esmAllClear, esmFilteredEmpty, esmOffline);

  { --------------------------------------------------------------------------
    THbCard - Modern container card with gradient/elevation/sunken support
    -------------------------------------------------------------------------- }
  THbCard = class(TCustomControl, IHbSurfaceProvider)
  private
    FKind: THbCardKind;
    FRadius: THbCardRadius;
    FElevation: Integer;
    procedure SetKind(Value: THbCardKind);
    procedure SetRadius(Value: THbCardRadius);
    procedure SetElevation(Value: Integer);
    procedure WMHbThemeChanged(var Message: TMessage); message WM_HB_THEME_CHANGED;
    procedure WMEraseBkgnd(var Message: TWMEraseBkgnd); message WM_ERASEBKGND;
    procedure OnThemeChangedNotification(Sender: TObject);
  protected
    procedure CreateParams(var Params: TCreateParams); override;
    procedure ChangeScale(M, D: Integer; isDpiChange: Boolean); override;
    procedure Paint; override;
    function CreateRoundRectPath(const ARect: TGPRectF; ARadius: Single): TGPGraphicsPath;
    function GetParentSurfaceColor: TAlphaColor;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    function GetSurfaceColor: TAlphaColor;
  published
    property Kind: THbCardKind read FKind write SetKind default ckSurface;
    property Radius: THbCardRadius read FRadius write SetRadius default rsM;
    property Elevation: Integer read FElevation write SetElevation default 0;
    property Align;
    property Anchors;
    property Color;
    property Enabled;
    property Padding;
    property Visible;
    property OnClick;
  end;

  { --------------------------------------------------------------------------
    THbStatBig - KPI Metric Hero Stat Component
    -------------------------------------------------------------------------- }
  THbStatBig = class(THbCustomControl)
  private
    FValue: string;
    FCaption: string;
    FEmphasis: THbStatEmphasis;
    FTrend: THbStatTrend;
    FTrendText: string;
    procedure SetValue(const Value: string);
    procedure SetCaption(const Value: string);
    procedure SetEmphasis(Value: THbStatEmphasis);
    procedure SetTrend(Value: THbStatTrend);
    procedure SetTrendText(const Value: string);
  protected
    procedure Paint; override;
  public
    constructor Create(AOwner: TComponent); override;
  published
    property Value: string read FValue write SetValue;
    property Caption: string read FCaption write SetCaption;
    property Emphasis: THbStatEmphasis read FEmphasis write SetEmphasis default peHero;
    property Trend: THbStatTrend read FTrend write SetTrend default trNone;
    property TrendText: string read FTrendText write SetTrendText;
    property Enabled;
    property Visible;
  end;

  { --------------------------------------------------------------------------
    THbListRow - High-density Customer / Task List Row Component
    -------------------------------------------------------------------------- }
  THbListRow = class(THbCustomControl)
  private
    FAvatarSeed: string;
    FTitle: string;
    FBadge1Text: string;
    FBadge1Tone: THbBadgeTone;
    FBadge2Text: string;
    FBadge2Tone: THbBadgeTone;
    FContextText: string;
    FFreeButtonText: string;
    FPointsButtonText: string;
    FPointsCost: Integer;
    FDimmed: Boolean;
    FActionHoverPart: Integer; // 1=free, 2=points
    FActionPressPart: Integer;
    FOnFreeClick: TNotifyEvent;
    FOnPointsClick: TNotifyEvent;

    procedure SetAvatarSeed(const Value: string);
    procedure SetTitle(const Value: string);
    procedure SetBadge1Text(const Value: string);
    procedure SetBadge1Tone(Value: THbBadgeTone);
    procedure SetBadge2Text(const Value: string);
    procedure SetBadge2Tone(Value: THbBadgeTone);
    procedure SetContextText(const Value: string);
    procedure SetFreeButtonText(const Value: string);
    procedure SetPointsButtonText(const Value: string);
    procedure SetPointsCost(Value: Integer);
    procedure SetDimmed(Value: Boolean);
  protected
    procedure Paint; override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure CMMouseLeave(var Message: TMessage); message CM_MOUSELEAVE;
    function GetSeedColor(const ASeed: string): TAlphaColor;
  public
    constructor Create(AOwner: TComponent); override;
  published
    property AvatarSeed: string read FAvatarSeed write SetAvatarSeed;
    property Title: string read FTitle write SetTitle;
    property Badge1Text: string read FBadge1Text write SetBadge1Text;
    property Badge1Tone: THbBadgeTone read FBadge1Tone write SetBadge1Tone default btDanger;
    property Badge2Text: string read FBadge2Text write SetBadge2Text;
    property Badge2Tone: THbBadgeTone read FBadge2Tone write SetBadge2Tone default btBrand;
    property ContextText: string read FContextText write SetContextText;
    property FreeButtonText: string read FFreeButtonText write SetFreeButtonText;
    property PointsButtonText: string read FPointsButtonText write SetPointsButtonText;
    property PointsCost: Integer read FPointsCost write SetPointsCost default 5;
    property Dimmed: Boolean read FDimmed write SetDimmed default False;
    property OnFreeClick: TNotifyEvent read FOnFreeClick write FOnFreeClick;
    property OnPointsClick: TNotifyEvent read FOnPointsClick write FOnPointsClick;
    property Enabled;
    property Visible;
  end;

  { --------------------------------------------------------------------------
    THbEmptyState - Guidance Empty State Component
    -------------------------------------------------------------------------- }
  THbEmptyState = class(THbCustomControl)
  private
    FMode: THbEmptyStateMode;
    FGlyph: string;
    FTitle: string;
    FHint: string;
    FActionCaption: string;
    FOnActionClick: TNotifyEvent;
    FActionHovered: Boolean;
    FActionPressed: Boolean;
    FDataState: THbDataState;
    FCommandRouter: THbCommandRouter;
    procedure SetMode(Value: THbEmptyStateMode);
    procedure SetGlyph(const Value: string);
    procedure SetTitle(const Value: string);
    procedure SetHint(const Value: string);
    procedure SetActionCaption(const Value: string);
    procedure SetDataState(const Value: THbDataState);
  protected
    procedure Paint; override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;
    procedure CMMouseLeave(var Message: TMessage); message CM_MOUSELEAVE;
    function GetActionBtnRect: TGPRectF;
  public
    constructor Create(AOwner: TComponent); override;
    procedure TriggerAction;
    property DataState: THbDataState read FDataState write SetDataState;
    property CommandRouter: THbCommandRouter read FCommandRouter write FCommandRouter;
  published
    property Mode: THbEmptyStateMode read FMode write SetMode default esmNoData;
    property Glyph: string read FGlyph write SetGlyph;
    property Title: string read FTitle write SetTitle;
    property Hint: string read FHint write SetHint;
    property ActionCaption: string read FActionCaption write SetActionCaption;
    property OnActionClick: TNotifyEvent read FOnActionClick write FOnActionClick;
    property Enabled;
    property Visible;
    property TabStop default True;
  end;

implementation

{ --------------------------------------------------------------------------
  THbCard Implementation
  -------------------------------------------------------------------------- }

constructor THbCard.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  DoubleBuffered := True;
  ControlStyle := ControlStyle + [csAcceptsControls, csOpaque] - [csParentBackground];
  FKind := ckSurface;
  FRadius := rsM;
  FElevation := 0;
  SetBounds(0, 0, 240, 160);
  Color := AlphaColorToColor(GetSurfaceColor);
  THbTheme.AddListener(OnThemeChangedNotification);
end;

procedure THbCard.CreateParams(var Params: TCreateParams);
begin
  inherited CreateParams(Params);
  Params.Style := Params.Style or WS_CLIPCHILDREN or WS_CLIPSIBLINGS;
  Params.WindowClass.Style := Params.WindowClass.Style and not (CS_HREDRAW or CS_VREDRAW);
end;

procedure THbCard.ChangeScale(M, D: Integer; isDpiChange: Boolean);
begin
  inherited ChangeScale(M, D, isDpiChange);
  if isDpiChange then
    Invalidate;
end;

destructor THbCard.Destroy;
begin
  THbTheme.RemoveListener(OnThemeChangedNotification);
  inherited;
end;

function THbCard.GetSurfaceColor: TAlphaColor;
var
  Tokens: THbTokens;
begin
  Tokens := THbTheme.Tokens;
  case FKind of
    ckSurface: Result := Tokens.SurfaceAlt;
    ckSunken:  Result := Tokens.Sunken;
    ckHero:    Result := Tokens.HeroGradFrom;
    ckOutline: Result := Tokens.Surface;
    ckGhost:   Result := TAlphaColors.Null;
    ckQuiet:   Result := Tokens.SurfaceQuiet;
  else
    Result := Tokens.SurfaceAlt;
  end;
end;

type
  TControlCracker = class(TControl);

function THbCard.GetParentSurfaceColor: TAlphaColor;
var
  P: TControl;
  Provider: IHbSurfaceProvider;
  RGBVal: Longint;
begin
  P := Parent;
  while P <> nil do
  begin
    if Supports(P, IHbSurfaceProvider, Provider) then
      Exit(Provider.GetSurfaceColor);

    if (P is TWinControl) and (TControlCracker(P).Color <> clBtnFace) and (TControlCracker(P).Color <> clDefault) then
    begin
      RGBVal := ColorToRGB(TControlCracker(P).Color);
      Exit((ARGB(255) shl 24) or
           (ARGB(GetRValue(RGBVal)) shl 16) or
           (ARGB(GetGValue(RGBVal)) shl 8) or
           ARGB(GetBValue(RGBVal)));
    end;

    P := P.Parent;
  end;

  Result := THbTheme.Tokens.Surface;
end;

procedure THbCard.OnThemeChangedNotification(Sender: TObject);
begin
  Color := AlphaColorToColor(GetSurfaceColor);
  Invalidate;
end;

procedure THbCard.WMEraseBkgnd(var Message: TWMEraseBkgnd);
begin
  Message.Result := 1;
end;

procedure THbCard.WMHbThemeChanged(var Message: TMessage);
begin
  Color := AlphaColorToColor(GetSurfaceColor);
  Invalidate;
end;

procedure THbCard.SetKind(Value: THbCardKind);
begin
  if FKind <> Value then
  begin
    FKind := Value;
    Color := AlphaColorToColor(GetSurfaceColor);
    Invalidate;
  end;
end;

procedure THbCard.SetRadius(Value: THbCardRadius);
begin
  if FRadius <> Value then
  begin
    FRadius := Value;
    Invalidate;
  end;
end;

procedure THbCard.SetElevation(Value: Integer);
begin
  if FElevation <> Value then
  begin
    FElevation := EnsureRange(Value, 0, 3);
    Invalidate;
  end;
end;

function THbCard.CreateRoundRectPath(const ARect: TGPRectF; ARadius: Single): TGPGraphicsPath;
var
  R2: Single;
begin
  Result := TGPGraphicsPath.Create;
  R2 := ARadius * 2;
  if R2 > ARect.Width then R2 := ARect.Width;
  if R2 > ARect.Height then R2 := ARect.Height;

  if R2 <= 0.1 then
  begin
    Result.AddRectangle(ARect);
    Exit;
  end;

  Result.AddArc(ARect.X, ARect.Y, R2, R2, 180, 90);
  Result.AddArc(ARect.X + ARect.Width - R2, ARect.Y, R2, R2, 270, 90);
  Result.AddArc(ARect.X + ARect.Width - R2, ARect.Y + ARect.Height - R2, R2, R2, 0, 90);
  Result.AddArc(ARect.X, ARect.Y + ARect.Height - R2, R2, R2, 90, 90);
  Result.CloseFigure;
end;

procedure THbCard.Paint;
var
  Tokens: THbTokens;
  RadiusVal: Integer;
  BgColor, BorderColor: TAlphaColor;
  Graphics: TGPGraphics;
  RectF: TGPRectF;
  Path: TGPGraphicsPath;
  GradBrush: TGPLinearGradientBrush;
  ParentBg: TAlphaColor;
  IsDark: Boolean;
  Pad: Single;
begin
  Tokens := THbTheme.Tokens;

  case FRadius of
    rsS: RadiusVal := Round(THbTheme.GetScaledDIP(Tokens.RadiusS, CurrentPPI));
    rsL: RadiusVal := Round(THbTheme.GetScaledDIP(Tokens.RadiusL, CurrentPPI));
    else RadiusVal := Round(THbTheme.GetScaledDIP(Tokens.RadiusM, CurrentPPI));
  end;

  if FKind = ckHero then
  begin
    // Paint outer corners with parent surface color so rounded corners blend cleanly
    ParentBg := GetParentSurfaceColor;
    Canvas.Brush.Color := AlphaColorToColor(ParentBg);
    Canvas.FillRect(ClientRect);

    Graphics := TGPGraphics.Create(Canvas.Handle);
    try
      Graphics.SetSmoothingMode(SmoothingModeAntiAlias);
      RectF := MakeRect(0.5, 0.5, Max(Single(2.0), Single(Width) - 1.0), Max(Single(2.0), Single(Height) - 1.0));
      Path := CreateRoundRectPath(RectF, RadiusVal);
      try
        GradBrush := TGPLinearGradientBrush.Create(
          MakeRect(0.0, 0.0, Single(Width), Single(Height)),
          ColorToARGB(Tokens.HeroGradFrom),
          ColorToARGB(Tokens.HeroGradTo),
          LinearGradientModeForwardDiagonal
        );
        try
          Graphics.FillPath(GradBrush, Path);
        finally
          GradBrush.Free;
        end;
      finally
        Path.Free;
      end;
    finally
      Graphics.Free;
    end;
  end
  else
  begin
    case FKind of
      ckSunken:
      begin
        BgColor := Tokens.Sunken;
        BorderColor := Tokens.Border;
      end;
      ckOutline:
      begin
        BgColor := Tokens.Surface;
        BorderColor := Tokens.Border;
      end;
      ckGhost:
      begin
        BgColor := TAlphaColors.Null;
        BorderColor := Tokens.Border;
      end;
      ckQuiet:
      begin
        BgColor := Tokens.SurfaceQuiet;
        BorderColor := Tokens.Border;
      end;
      else // ckSurface
      begin
        BgColor := Tokens.SurfaceAlt;
        BorderColor := Tokens.Border;
      end;
    end;

    ParentBg := GetParentSurfaceColor;

    Canvas.Brush.Color := AlphaColorToColor(ParentBg);
    Canvas.FillRect(ClientRect);

    IsDark := RelativeLuminance(Tokens.Surface) < 0.2;
    Pad := IfThen(FElevation > 0, Min(Single(FElevation) * 2.0, 6.0) * (Max(96, CurrentPPI) / 96.0), 0.0);

    Graphics := TGPGraphics.Create(Canvas.Handle);
    try
      Graphics.SetSmoothingMode(SmoothingModeAntiAlias);
      HbDrawWebRoundedSurface(
        Graphics,
        MakeRect(Pad, Pad, Max(Single(2.0), Single(Width) - Pad * 2.0), Max(Single(2.0), Single(Height) - Pad * 2.0)),
        Single(RadiusVal),
        BgColor,
        BorderColor,
        FElevation,
        IsDark);
    finally
      Graphics.Free;
    end;
  end;
end;

{ --------------------------------------------------------------------------
  THbStatBig Implementation
  -------------------------------------------------------------------------- }

constructor THbStatBig.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FValue := '43';
  FCaption := '沉睡高价值客户';
  FEmphasis := peHero;
  FTrend := trNone;
  FTrendText := '';
  SetBounds(0, 0, ScalePixels(140), ScalePixels(64));
end;

procedure THbStatBig.SetValue(const Value: string);
begin
  if FValue <> Value then
  begin
    FValue := Value;
    Invalidate;
  end;
end;

procedure THbStatBig.SetCaption(const Value: string);
begin
  if FCaption <> Value then
  begin
    FCaption := Value;
    Invalidate;
  end;
end;

procedure THbStatBig.SetEmphasis(Value: THbStatEmphasis);
begin
  if FEmphasis <> Value then
  begin
    FEmphasis := Value;
    Invalidate;
  end;
end;

procedure THbStatBig.SetTrend(Value: THbStatTrend);
begin
  if FTrend <> Value then
  begin
    FTrend := Value;
    Invalidate;
  end;
end;

procedure THbStatBig.SetTrendText(const Value: string);
begin
  if FTrendText <> Value then
  begin
    FTrendText := Value;
    Invalidate;
  end;
end;

procedure THbStatBig.Paint;
var
  Graphics: TGPGraphics;
  Tokens: THbTokens;
  FontFamily: TGPFontFamily;
  ValFont, CapFont, TrendFont: TGPFont;
  StrFmt: TGPStringFormat;
  ValBrush, CapBrush, TrendBrush: TGPSolidBrush;
  GradBrush: TGPLinearGradientBrush;
  ValColor, CapColor, TrendColor: TAlphaColor;
  ValHeight: Single;
  TrendStr: string;
  ValBoundingBox, LayoutRect: TGPRectF;
  OnHeroCard: Boolean;
begin
  Tokens := GetTokens;
  OnHeroCard := (Parent is THbCard) and (THbCard(Parent).Kind = ckHero);
  Graphics := TGPGraphics.Create(Canvas.Handle);
  try
    Graphics.SetSmoothingMode(SmoothingModeAntiAlias);
    Graphics.SetTextRenderingHint(TextRenderingHintClearTypeGridFit);

    if OnHeroCard then
    begin
      // Align gradient coordinates with parent Hero card so THbStatBig blends seamlessly
      GradBrush := TGPLinearGradientBrush.Create(
        MakeRect(-Single(Left), -Single(Top), Max(Single(1.0), Single(Parent.Width)), Max(Single(1.0), Single(Parent.Height))),
        ColorToARGB(Tokens.HeroGradFrom),
        ColorToARGB(Tokens.HeroGradTo),
        LinearGradientModeForwardDiagonal
      );
      try
        Graphics.FillRectangle(GradBrush, MakeRect(0.0, 0.0, Single(Width), Single(Height)));
      finally
        GradBrush.Free;
      end;
    end
    else
      EraseBackground(Graphics);

    if OnHeroCard then
    begin
      if RelativeLuminance(Tokens.HeroGradFrom) < 0.35 then
      begin
        ValColor := $FFFFFFFF;
        CapColor := $E6F1F5F9;
      end
      else
      begin
        ValColor := Tokens.Ink;
        CapColor := Tokens.InkMuted;
      end;
    end
    else if FEmphasis = peHero then
    begin
      ValColor := Tokens.Primary;
      CapColor := Tokens.InkMuted;
    end
    else
    begin
      ValColor := Tokens.Ink;
      CapColor := Tokens.InkMuted;
    end;

    FontFamily := TGPFontFamily.Create(Tokens.FontFamily);
    try
      ValHeight := ScaleDIP(Tokens.SizeXXL);
      ValFont := TGPFont.Create(FontFamily, ValHeight, FontStyleBold, UnitPixel);
      CapFont := TGPFont.Create(FontFamily, ScaleDIP(Tokens.SizeXS), FontStyleRegular, UnitPixel);
      TrendFont := TGPFont.Create(FontFamily, ScaleDIP(Tokens.SizeXS), FontStyleBold, UnitPixel);
      try
        StrFmt := TGPStringFormat.Create;
        try
          StrFmt.SetAlignment(StringAlignmentNear);
          StrFmt.SetLineAlignment(StringAlignmentNear);

          // 1. Draw Large Number Value
          ValBrush := TGPSolidBrush.Create(ColorToARGB(ValColor));
          try
            LayoutRect := MakeRect(0.0, 0.0, Single(Width), ValHeight * 1.2);
            Graphics.DrawString(FValue, -1, ValFont, LayoutRect, StrFmt, ValBrush);
            Graphics.MeasureString(FValue, Length(FValue), ValFont, LayoutRect, StrFmt, ValBoundingBox);
          finally
            ValBrush.Free;
          end;

          // 2. Draw Trend (▲/▼ + FTrendText)
          if (FTrend <> trNone) or (FTrendText <> '') then
          begin
            case FTrend of
              trUp:
              begin
                TrendStr := '▲ ' + FTrendText;
                TrendColor := Tokens.Success;
              end;
              trDown:
              begin
                TrendStr := '▼ ' + FTrendText;
                TrendColor := Tokens.Danger;
              end;
              else
              begin
                TrendStr := FTrendText;
                TrendColor := CapColor;
              end;
            end;

            TrendBrush := TGPSolidBrush.Create(ColorToARGB(TrendColor));
            try
              var TrendX := ValBoundingBox.Width + ScaleDIP(Tokens.SpaceS);
              var TrendY := ValHeight * 0.4;
              Graphics.DrawString(TrendStr, -1, TrendFont, MakeRect(TrendX, TrendY, Width - TrendX, ScaleDIP(20)), StrFmt, TrendBrush);
            finally
              TrendBrush.Free;
            end;
          end;

          // 3. Draw Caption
          CapBrush := TGPSolidBrush.Create(ColorToARGB(CapColor));
          try
            Graphics.DrawString(FCaption, -1, CapFont, MakeRect(0.0, ValHeight * 1.1 + ScaleDIP(Tokens.SpaceXS * 0.5), Width, Height - ValHeight * 1.1), StrFmt, CapBrush);
          finally
            CapBrush.Free;
          end;
        finally
          StrFmt.Free;
        end;
      finally
        TrendFont.Free;
        CapFont.Free;
        ValFont.Free;
      end;
    finally
      FontFamily.Free;
    end;
  finally
    Graphics.Free;
  end;
end;

{ --------------------------------------------------------------------------
  THbListRow Implementation
  -------------------------------------------------------------------------- }

constructor THbListRow.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FAvatarSeed := '张';
  FTitle := '张姐';
  FBadge1Text := '失联97天';
  FBadge1Tone := btDanger;
  FBadge2Text := '';
  FBadge2Tone := btBrand;
  FContextText := '上次：问完价格没回她 · 历史成交 2 单';
  FFreeButtonText := '开场白 · 免费';
  FPointsButtonText := 'AI 方案';
  FPointsCost := 5;
  FDimmed := False;
  FActionHoverPart := 0;
  FActionPressPart := 0;
  SetBounds(0, 0, ScalePixels(420), ScalePixels(56));
end;

procedure THbListRow.SetAvatarSeed(const Value: string);
begin
  if FAvatarSeed <> Value then
  begin
    FAvatarSeed := Value;
    Invalidate;
  end;
end;

procedure THbListRow.SetTitle(const Value: string);
begin
  if FTitle <> Value then
  begin
    FTitle := Value;
    Invalidate;
  end;
end;

procedure THbListRow.SetBadge1Text(const Value: string);
begin
  if FBadge1Text <> Value then
  begin
    FBadge1Text := Value;
    Invalidate;
  end;
end;

procedure THbListRow.SetBadge1Tone(Value: THbBadgeTone);
begin
  if FBadge1Tone <> Value then
  begin
    FBadge1Tone := Value;
    Invalidate;
  end;
end;

procedure THbListRow.SetBadge2Text(const Value: string);
begin
  if FBadge2Text <> Value then
  begin
    FBadge2Text := Value;
    Invalidate;
  end;
end;

procedure THbListRow.SetBadge2Tone(Value: THbBadgeTone);
begin
  if FBadge2Tone <> Value then
  begin
    FBadge2Tone := Value;
    Invalidate;
  end;
end;

procedure THbListRow.SetContextText(const Value: string);
begin
  if FContextText <> Value then
  begin
    FContextText := Value;
    Invalidate;
  end;
end;

procedure THbListRow.SetFreeButtonText(const Value: string);
begin
  if FFreeButtonText <> Value then
  begin
    FFreeButtonText := Value;
    Invalidate;
  end;
end;

procedure THbListRow.SetPointsButtonText(const Value: string);
begin
  if FPointsButtonText <> Value then
  begin
    FPointsButtonText := Value;
    Invalidate;
  end;
end;

procedure THbListRow.SetPointsCost(Value: Integer);
begin
  if FPointsCost <> Value then
  begin
    FPointsCost := Value;
    Invalidate;
  end;
end;

procedure THbListRow.SetDimmed(Value: Boolean);
begin
  if FDimmed <> Value then
  begin
    FDimmed := Value;
    Invalidate;
  end;
end;

function THbListRow.GetSeedColor(const ASeed: string): TAlphaColor;
begin
  Result := GetHbSeedColor(ASeed, GetTokens);
end;

procedure THbListRow.MouseMove(Shift: TShiftState; X, Y: Integer);
var
  BtnAreaStart: Single;
  NewPart: Integer;
begin
  inherited;
  BtnAreaStart := Width - ScalePixels(190);
  if (X >= BtnAreaStart) and (X <= Width - ScalePixels(10)) and
     (Y >= (Height - ScalePixels(26)) div 2) and (Y <= (Height + ScalePixels(26)) div 2) then
  begin
    if X < (BtnAreaStart + ScalePixels(90)) then
      NewPart := 1
    else
      NewPart := 2;
  end
  else
    NewPart := 0;

  if FActionHoverPart <> NewPart then
  begin
    FActionHoverPart := NewPart;
    Invalidate;
  end;
end;

procedure THbListRow.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  BtnAreaStart: Single;
begin
  inherited;
  if (Button = mbLeft) and Enabled then
  begin
    BtnAreaStart := Width - ScalePixels(190);
    if (X >= BtnAreaStart) and (X <= Width - ScalePixels(10)) and
       (Y >= (Height - ScalePixels(26)) div 2) and (Y <= (Height + ScalePixels(26)) div 2) then
    begin
      if X < (BtnAreaStart + ScalePixels(90)) then
        FActionPressPart := 1
      else
        FActionPressPart := 2;
    end
    else
      FActionPressPart := 0;
    FActionHoverPart := FActionPressPart;
    Invalidate;
  end;
end;

procedure THbListRow.CMMouseLeave(var Message: TMessage);
begin
  inherited;
  FActionHoverPart := 0;
  FActionPressPart := 0;
  Invalidate;
end;

procedure THbListRow.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  inherited;
  if Button = mbLeft then
  begin
    if (FActionPressPart = 1) and (FActionHoverPart = 1) and Assigned(FOnFreeClick) then
      FOnFreeClick(Self)
    else if (FActionPressPart = 2) and (FActionHoverPart = 2) and Assigned(FOnPointsClick) then
      FOnPointsClick(Self);
    FActionPressPart := 0;
    Invalidate;
  end;
end;

procedure THbListRow.Paint;
var
  Graphics: TGPGraphics;
  Tokens: THbTokens;
  RowRect: TGPRectF;
  Path: TGPGraphicsPath;
  Brush: TGPSolidBrush;
  Pen: TGPPen;
  FontFamily: TGPFontFamily;
  TitleFont, SubFont, BtnFont: TGPFont;
  StrFmt: TGPStringFormat;
  TextBrush: TGPSolidBrush;
  AlphaMult: Single;
begin
  Tokens := GetTokens;
  Graphics := TGPGraphics.Create(Canvas.Handle);
  try
    Graphics.SetSmoothingMode(SmoothingModeAntiAlias);
    Graphics.SetTextRenderingHint(TextRenderingHintClearTypeGridFit);
    EraseBackground(Graphics);

    RowRect := MakeRect(1.0, 1.0, Width - 2.0, Height - 2.0);
    AlphaMult := 1.0;
    if FDimmed then
      AlphaMult := 0.6;

    // 1. Draw Row Background
    Path := CreateRoundRectPath(RowRect, ScaleDIP(Tokens.RadiusM));
    try
      Brush := TGPSolidBrush.Create(ColorToARGB(Tokens.SurfaceAlt, Round(255 * AlphaMult)));
      try Graphics.FillPath(Brush, Path); finally Brush.Free; end;

      Pen := TGPPen.Create(ColorToARGB(Tokens.Border, Round(255 * AlphaMult)), 1.0);
      try Graphics.DrawPath(Pen, Path); finally Pen.Free; end;
    finally
      Path.Free;
    end;

    // 2. Draw Avatar
    var AvSize := ScaleDIP(Tokens.SpaceXL);
    var AvRect := MakeRect(ScaleDIP(Tokens.SpaceM), (Height - AvSize) * 0.5, AvSize, AvSize);
    Brush := TGPSolidBrush.Create(ColorToARGB(GetSeedColor(FAvatarSeed), Round(255 * AlphaMult)));
    try
      Graphics.FillEllipse(Brush, AvRect);
    finally
      Brush.Free;
    end;

    FontFamily := TGPFontFamily.Create(Tokens.FontFamily);
    try
      TitleFont := TGPFont.Create(FontFamily, ScaleDIP(Tokens.SizeS), FontStyleBold, UnitPixel);
      SubFont := TGPFont.Create(FontFamily, ScaleDIP(Tokens.SizeXS * 0.95), FontStyleRegular, UnitPixel);
      BtnFont := TGPFont.Create(FontFamily, ScaleDIP(Tokens.SizeXS * 0.9), FontStyleBold, UnitPixel);
      try
        StrFmt := TGPStringFormat.Create;
        try
          StrFmt.SetAlignment(StringAlignmentCenter);
          StrFmt.SetLineAlignment(StringAlignmentCenter);

          // Avatar Initial Text (guarantee readable contrast on pastel seed circle)
          var SeedBg := GetSeedColor(FAvatarSeed);
          var AvInk: TAlphaColor := Tokens.Primary;
          if CalculateContrastRatio(AvInk, SeedBg) < 4.5 then
          begin
            if RelativeLuminance(SeedBg) > 0.5 then
              AvInk := $FF1E293B
            else
              AvInk := $FFFFFFFF;
          end;
          TextBrush := TGPSolidBrush.Create(ColorToARGB(AvInk, Round(255 * AlphaMult)));
          try
            var Initial := FTitle;
            if Initial.Length > 0 then Initial := Initial.Substring(0, 1);
            Graphics.DrawString(Initial, -1, TitleFont, AvRect, StrFmt, TextBrush);
          finally
            TextBrush.Free;
          end;

          // 3. Draw Title Text & Badge 1 dynamically measured so they never collide at any DPI
          var ContentX := AvRect.X + AvSize + ScaleDIP(Tokens.SpaceM);
          var MaxContentRight := Single(Width) - ScaleDIP(198);
          var TitleTop := ScaleDIP(Tokens.SpaceS);
          var TitleH := ScaleDIP(20);
          var BadgeW: Single := 0.0;
          var BadgeH := ScaleDIP(18);
          var BadgeBox, TitleBox: TGPRectF;

          StrFmt.SetAlignment(StringAlignmentNear);
          StrFmt.SetFormatFlags(StrFmt.GetFormatFlags or StringFormatFlagsNoWrap);
          StrFmt.SetTrimming(StringTrimmingEllipsisCharacter);

          if FBadge1Text <> '' then
          begin
            Graphics.MeasureString(FBadge1Text, Length(FBadge1Text), SubFont,
              MakeRect(0.0, 0.0, ScaleDIP(160), BadgeH), StrFmt, BadgeBox);
            BadgeW := Max(ScaleDIP(42), BadgeBox.Width + ScaleDIP(14));
          end;

          var MaxTitleW := MaxContentRight - ContentX;
          if BadgeW > 0 then
            MaxTitleW := MaxTitleW - BadgeW - ScaleDIP(10);
          if MaxTitleW < ScaleDIP(60) then
            MaxTitleW := ScaleDIP(60);

          Graphics.MeasureString(FTitle, Length(FTitle), TitleFont,
            MakeRect(0.0, 0.0, MaxTitleW, TitleH), StrFmt, TitleBox);
          var DrawTitleW := Min(MaxTitleW, TitleBox.Width + ScaleDIP(4));

          TextBrush := TGPSolidBrush.Create(ColorToARGB(Tokens.Ink, Round(255 * AlphaMult)));
          try
            Graphics.DrawString(FTitle, Length(FTitle), TitleFont,
              MakeRect(ContentX, TitleTop, DrawTitleW, TitleH), StrFmt, TextBrush);
          finally
            TextBrush.Free;
          end;

          // 4. Draw Badge 1 (positioned immediately after measured title width, honoring FBadge1Tone)
          if FBadge1Text <> '' then
          begin
            var IsDarkTheme := RelativeLuminance(Tokens.Surface) < 0.25;
            var BadgeAccent, BadgeBg: TAlphaColor;
            var BadgeBgAlpha: Byte;
            case FBadge1Tone of
              btBrand, btChange:
                begin
                  BadgeAccent := Tokens.Primary;
                  if IsDarkTheme then begin BadgeBg := Tokens.Primary; BadgeBgAlpha := 48; end
                  else begin BadgeBg := Tokens.Soft; BadgeBgAlpha := 255; end;
                end;
              btSuccess:
                begin
                  BadgeAccent := Tokens.Success;
                  if IsDarkTheme then begin BadgeBg := Tokens.Success; BadgeBgAlpha := 48; end
                  else begin BadgeBg := Tokens.SuccessSoft; BadgeBgAlpha := 255; end;
                end;
              btWarning, btUnresolved:
                begin
                  BadgeAccent := Tokens.Warning;
                  if IsDarkTheme then begin BadgeBg := Tokens.Warning; BadgeBgAlpha := 48; end
                  else begin BadgeBg := Tokens.WarningSoft; BadgeBgAlpha := 255; end;
                end;
              btDanger:
                begin
                  BadgeAccent := Tokens.Danger;
                  if IsDarkTheme then begin BadgeBg := Tokens.Danger; BadgeBgAlpha := 48; end
                  else begin BadgeBg := Tokens.DangerSoft; BadgeBgAlpha := 255; end;
                end;
            else
              BadgeAccent := Tokens.InkMuted;
              BadgeBg := Tokens.Soft;
              BadgeBgAlpha := 255;
            end;

            var BadgeX := ContentX + DrawTitleW + ScaleDIP(8);
            var BadgeRect := MakeRect(BadgeX, TitleTop + (TitleH - BadgeH) * 0.5, BadgeW, BadgeH);
            var BadgePath := CreateRoundRectPath(BadgeRect, ScaleDIP(4));
            try
              Brush := TGPSolidBrush.Create(ColorToARGB(BadgeBg, Round(BadgeBgAlpha * AlphaMult)));
              try Graphics.FillPath(Brush, BadgePath); finally Brush.Free; end;
            finally
              BadgePath.Free;
            end;

            StrFmt.SetAlignment(StringAlignmentCenter);
            TextBrush := TGPSolidBrush.Create(ColorToARGB(BadgeAccent, Round(255 * AlphaMult)));
            try
              Graphics.DrawString(FBadge1Text, Length(FBadge1Text), SubFont, BadgeRect, StrFmt, TextBrush);
            finally
              TextBrush.Free;
            end;
          end;

          // 5. Draw Context Subtitle Text
          StrFmt.SetAlignment(StringAlignmentNear);
          TextBrush := TGPSolidBrush.Create(ColorToARGB(Tokens.InkMuted, Round(255 * AlphaMult)));
          try
            var SubTop := TitleTop + TitleH + ScaleDIP(4);
            Graphics.DrawString(FContextText, Length(FContextText), SubFont,
              MakeRect(ContentX, SubTop, Max(ScaleDIP(80), MaxContentRight - ContentX), ScaleDIP(20)), StrFmt, TextBrush);
          finally
            TextBrush.Free;
          end;

          // 6. Draw Right Dual Buttons
          var BtnH := ScaleDIP(26);
          var BtnY := (Height - BtnH) * 0.5;
          var FreeBtnRect := MakeRect(Width - ScaleDIP(185), BtnY, ScaleDIP(85), BtnH);
          var PointsBtnRect := MakeRect(Width - ScaleDIP(95), BtnY, ScaleDIP(85), BtnH);

          // Free Button (Ghost Success)
          var FreePath := CreateRoundRectPath(FreeBtnRect, BtnH * 0.5);
          try
            Pen := TGPPen.Create(ColorToARGB(Tokens.Success, Round(255 * AlphaMult)), 1.0);
            try Graphics.DrawPath(Pen, FreePath); finally Pen.Free; end;
          finally
            FreePath.Free;
          end;

          StrFmt.SetAlignment(StringAlignmentCenter);
          TextBrush := TGPSolidBrush.Create(ColorToARGB(Tokens.Success, Round(255 * AlphaMult)));
          try Graphics.DrawString(FFreeButtonText, -1, BtnFont, FreeBtnRect, StrFmt, TextBrush); finally TextBrush.Free; end;

          // Points Button (Solid Gold)
          var PointsPath := CreateRoundRectPath(PointsBtnRect, BtnH * 0.5);
          try
            Brush := TGPSolidBrush.Create(ColorToARGB(Tokens.Primary, Round(255 * AlphaMult)));
            try Graphics.FillPath(Brush, PointsPath); finally Brush.Free; end;
          finally
            PointsPath.Free;
          end;

          TextBrush := TGPSolidBrush.Create(ColorToARGB(Tokens.OnPrimary, Round(255 * AlphaMult)));
          try
            var PtLabel := Format('%s · %d点', [FPointsButtonText, FPointsCost]);
            Graphics.DrawString(PtLabel, -1, BtnFont, PointsBtnRect, StrFmt, TextBrush);
          finally
            TextBrush.Free;
          end;
        finally
          StrFmt.Free;
        end;
      finally
        BtnFont.Free;
        SubFont.Free;
        TitleFont.Free;
      end;
    finally
      FontFamily.Free;
    end;
  finally
    Graphics.Free;
  end;
end;

{ --------------------------------------------------------------------------
  THbEmptyState Implementation
  -------------------------------------------------------------------------- }

constructor THbEmptyState.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  TabStop := True;
  FGlyph := '🪙';
  FTitle := '还没有沉睡客户';
  FHint := '你的联系人都在活跃期，这是好事';
  FActionCaption := '去邀请朋友扫描';
  FActionHovered := False;
  FActionPressed := False;
  SetBounds(0, 0, ScalePixels(300), ScalePixels(160));
end;

procedure THbEmptyState.SetMode(Value: THbEmptyStateMode);
begin
  if FMode <> Value then
  begin
    FMode := Value;
    Invalidate;
  end;
end;

procedure THbEmptyState.SetGlyph(const Value: string);
begin
  if FGlyph <> Value then
  begin
    FGlyph := Value;
    Invalidate;
  end;
end;

procedure THbEmptyState.SetTitle(const Value: string);
begin
  if FTitle <> Value then
  begin
    FTitle := Value;
    Invalidate;
  end;
end;

procedure THbEmptyState.SetHint(const Value: string);
begin
  if FHint <> Value then
  begin
    FHint := Value;
    Invalidate;
  end;
end;

procedure THbEmptyState.SetActionCaption(const Value: string);
begin
  if FActionCaption <> Value then
  begin
    FActionCaption := Value;
    Invalidate;
  end;
end;

procedure THbEmptyState.SetDataState(const Value: THbDataState);
begin
  Value.Validate;
  FDataState := Value;
  FTitle := Value.Title;
  FHint := Value.Hint;
  FActionCaption := Value.ActionCaption;
  case Value.Kind of
    dskUnloaded:          FGlyph := '⌛';
    dskEmptyRecords:       FGlyph := '📭';
    dskUnsupportedSource:  FGlyph := '!';
    dskFetchFailed:        FGlyph := '⚡';
    dskVerifiedEmpty:      FGlyph := '✓';
    dskUnknown:            FGlyph := '?';
    dskHasData:            FGlyph := '📋';
  end;
  Invalidate;
end;

procedure THbEmptyState.TriggerAction;
begin
  if Assigned(FCommandRouter) and (FDataState.ActionCommandId <> '') then
    FCommandRouter.ExecuteCommand(FDataState.ActionCommandId);
  if Assigned(FOnActionClick) then
    FOnActionClick(Self);
end;

procedure THbEmptyState.KeyDown(var Key: Word; Shift: TShiftState);
begin
  inherited;
  if (Key = VK_RETURN) or (Key = VK_SPACE) then
  begin
    Key := 0;
    TriggerAction;
  end;
end;

function THbEmptyState.GetActionBtnRect: TGPRectF;
var
  BtnW, BtnH: Single;
begin
  BtnW := ScaleDIP(130);
  BtnH := ScaleDIP(32);
  Result := MakeRect((Width - BtnW) * 0.5, Height - BtnH - ScaleDIP(12), BtnW, BtnH);
end;

procedure THbEmptyState.MouseMove(Shift: TShiftState; X, Y: Integer);
var
  BtnRect: TGPRectF;
  Hover: Boolean;
begin
  inherited;
  BtnRect := GetActionBtnRect;
  Hover := (X >= BtnRect.X) and (X <= BtnRect.X + BtnRect.Width) and
           (Y >= BtnRect.Y) and (Y <= BtnRect.Y + BtnRect.Height);

  if FActionHovered <> Hover then
  begin
    FActionHovered := Hover;
    Invalidate;
  end;
end;

procedure THbEmptyState.CMMouseLeave(var Message: TMessage);
begin
  inherited;
  FActionHovered := False;
  FActionPressed := False;
  Invalidate;
end;

procedure THbEmptyState.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  inherited;
  if (Button = mbLeft) and FActionHovered then
  begin
    FActionPressed := True;
    Invalidate;
  end;
end;

procedure THbEmptyState.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  inherited;
  if (Button = mbLeft) and FActionPressed and FActionHovered then
  begin
    FActionPressed := False;
    Invalidate;
    TriggerAction;
  end
  else
  begin
    FActionPressed := False;
    Invalidate;
  end;
end;

procedure THbEmptyState.Paint;
var
  Graphics: TGPGraphics;
  Tokens: THbTokens;
  FontFamily: TGPFontFamily;
  GlyphFont, TitleFont, HintFont, BtnFont: TGPFont;
  StrFmt: TGPStringFormat;
  TextBrush: TGPSolidBrush;
  BtnRect: TGPRectF;
  BtnPath: TGPGraphicsPath;
  BtnBrush: TGPSolidBrush;
  GlyphStr: string;
  GlyphCol: TAlphaColor;
begin
  Tokens := GetTokens;
  Graphics := TGPGraphics.Create(Canvas.Handle);
  try
    Graphics.SetSmoothingMode(SmoothingModeAntiAlias);
    Graphics.SetTextRenderingHint(TextRenderingHintClearTypeGridFit);
    EraseBackground(Graphics);

    FontFamily := TGPFontFamily.Create(Tokens.FontFamily);
    try
      GlyphFont := TGPFont.Create(FontFamily, ScaleDIP(28), FontStyleRegular, UnitPixel);
      TitleFont := TGPFont.Create(FontFamily, ScaleDIP(Tokens.SizeM), FontStyleBold, UnitPixel);
      HintFont := TGPFont.Create(FontFamily, ScaleDIP(Tokens.SizeXS), FontStyleRegular, UnitPixel);
      BtnFont := TGPFont.Create(FontFamily, ScaleDIP(Tokens.SizeXS), FontStyleBold, UnitPixel);
      try
        StrFmt := TGPStringFormat.Create;
        try
          StrFmt.SetAlignment(StringAlignmentCenter);
          StrFmt.SetLineAlignment(StringAlignmentCenter);

          // 1. Draw Emoji / Symbol Glyph
          GlyphStr := FGlyph;
          if (GlyphStr = '') and (FMode = esmAllClear) then
            GlyphStr := #$2713; // Checkmark
          if FMode = esmAllClear then
            GlyphCol := Tokens.Success
          else
            GlyphCol := Tokens.Primary;

          TextBrush := TGPSolidBrush.Create(ColorToARGB(GlyphCol));
          try
            Graphics.DrawString(GlyphStr, -1, GlyphFont, MakeRect(0.0, ScaleDIP(8), Width, ScaleDIP(36)), StrFmt, TextBrush);
          finally
            TextBrush.Free;
          end;

          // 2. Draw Title
          TextBrush := TGPSolidBrush.Create(ColorToARGB(Tokens.Ink));
          try
            Graphics.DrawString(FTitle, -1, TitleFont, MakeRect(0.0, ScaleDIP(46), Width, ScaleDIP(22)), StrFmt, TextBrush);
          finally
            TextBrush.Free;
          end;

          // 3. Draw Hint
          TextBrush := TGPSolidBrush.Create(ColorToARGB(Tokens.InkMuted));
          try
            Graphics.DrawString(FHint, -1, HintFont, MakeRect(0.0, ScaleDIP(70), Width, ScaleDIP(20)), StrFmt, TextBrush);
          finally
            TextBrush.Free;
          end;

          // 4. Draw Action Button (Soft Pill)
          if FActionCaption <> '' then
          begin
            BtnRect := GetActionBtnRect;
            BtnPath := CreateRoundRectPath(BtnRect, BtnRect.Height * 0.5);
            try
              var BgCol := Tokens.Soft;
              if FActionPressed then
                BgCol := Tokens.PrimaryPressed
              else if FActionHovered then
                BgCol := Tokens.PrimaryHover;

              BtnBrush := TGPSolidBrush.Create(ColorToARGB(BgCol));
              try
                Graphics.FillPath(BtnBrush, BtnPath);
              finally
                BtnBrush.Free;
              end;
            finally
              BtnPath.Free;
            end;

            var TextCol := Tokens.Primary;
            if FActionPressed or FActionHovered then
              TextCol := Tokens.OnPrimary;

            TextBrush := TGPSolidBrush.Create(ColorToARGB(TextCol));
            try
              Graphics.DrawString(FActionCaption, -1, BtnFont, BtnRect, StrFmt, TextBrush);
            finally
              TextBrush.Free;
            end;

            // Focus ring for accessibility (US-10)
            if Focused then
            begin
              var FocusPen := TGPPen.Create(ColorToARGB(Tokens.FocusRing), ScaleDIP(2.0));
              try
                var RingRect := BtnRect;
                RingRect.X := RingRect.X - ScaleDIP(2.0);
                RingRect.Y := RingRect.Y - ScaleDIP(2.0);
                RingRect.Width := RingRect.Width + ScaleDIP(4.0);
                RingRect.Height := RingRect.Height + ScaleDIP(4.0);
                var RingPath := CreateRoundRectPath(RingRect, RingRect.Height * 0.5);
                try
                  Graphics.DrawPath(FocusPen, RingPath);
                finally
                  RingPath.Free;
                end;
              finally
                FocusPen.Free;
              end;
            end;
          end;
        finally
          StrFmt.Free;
        end;
      finally
        BtnFont.Free;
        HintFont.Free;
        TitleFont.Free;
        GlyphFont.Free;
      end;
    finally
      FontFamily.Free;
    end;
  finally
    Graphics.Free;
  end;
end;

end.
