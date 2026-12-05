{ ============================================================================
  DeepBase.VCL.HB.Display - Lightweight Zero-HWND Display Controls

  Version: 1.0 (Delphi 13.1 on Win64)
  Description: Zero-HWND THbGraphicControl display controls:
               - THbBadge (Compact status badge)
               - THbAvatar (Hash-seeded initials avatar with status dot)
               - THbSectionHeader (Section title with count badge & trailing link)
  Thread Safety: Main UI thread.
  ============================================================================ }

unit DeepBase.VCL.HB.Display;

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
  Vcl.Forms,
  DeepBase.HB.Core,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.RenderInfra,
  DeepBase.VCL.HB.GraphicControl;

type
  THbBadgeShape = (hpPill, hpSquare);
  THbAvatarSize = (avsS, avsM, avsL, avsXL);
  THbAvatarStatus = (sdNone, sdOnline, sdAway, sdOffline);

  { --------------------------------------------------------------------------
    THbBadge - Compact Status Badge (Zero-HWND)
    -------------------------------------------------------------------------- }
  THbBadge = class(THbGraphicControl)
  private
    FTone: THbBadgeTone;
    FShape: THbBadgeShape;
    FCaption: string;
    procedure SetTone(Value: THbBadgeTone);
    procedure SetShape(Value: THbBadgeShape);
    procedure SetCaption(const Value: string);
  protected
    procedure Paint; override;
  public
    constructor Create(AOwner: TComponent); override;
  published
    property Align;
    property Anchors;
    property Tone: THbBadgeTone read FTone write SetTone default btNeutral;
    property Shape: THbBadgeShape read FShape write SetShape default hpSquare;
    property Caption: string read FCaption write SetCaption;
    property Enabled;
    property Visible;
    property OnClick;
    property OnDblClick;
    property OnMouseDown;
    property OnMouseUp;
    property OnMouseMove;
  end;

  { --------------------------------------------------------------------------
    THbAvatar - Hash Seeded Initials Avatar with Online Dot (Zero-HWND)
    -------------------------------------------------------------------------- }
  THbAvatar = class(THbGraphicControl)
  private
    FInitials: string;
    FSeed: string;
    FSize: THbAvatarSize;
    FStatusDot: THbAvatarStatus;
    procedure SetInitials(const Value: string);
    procedure SetSeed(const Value: string);
    procedure SetSize(Value: THbAvatarSize);
    procedure SetStatusDot(Value: THbAvatarStatus);
  protected
    procedure Paint; override;
    function GetSeedColor(const ASeed: string): TAlphaColor;
  public
    constructor Create(AOwner: TComponent); override;
  published
    property Align;
    property Anchors;
    property Initials: string read FInitials write SetInitials;
    property Seed: string read FSeed write SetSeed;
    property Size: THbAvatarSize read FSize write SetSize default avsM;
    property StatusDot: THbAvatarStatus read FStatusDot write SetStatusDot default sdNone;
    property Enabled;
    property Visible;
    property OnClick;
    property OnDblClick;
    property OnMouseDown;
    property OnMouseUp;
    property OnMouseMove;
  end;

  { --------------------------------------------------------------------------
    THbSectionHeader - Section Header with Count Badge & Trailing Action (Zero-HWND)
    -------------------------------------------------------------------------- }
  THbSectionHeader = class(THbGraphicControl)
  private
    FTitle: string;
    FCount: Integer;
    FTrailingLink: string;
    FOnTrailingClick: TNotifyEvent;
    FTrailingPressed: Boolean;
    function GetTrailingRect: TGPRectF;
    procedure SetTitle(const Value: string);
    procedure SetCount(Value: Integer);
    procedure SetTrailingLink(const Value: string);
  protected
    procedure Paint; override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
  public
    constructor Create(AOwner: TComponent); override;
  published
    property Align;
    property Anchors;
    property Title: string read FTitle write SetTitle;
    property Count: Integer read FCount write SetCount default -1;
    property TrailingLink: string read FTrailingLink write SetTrailingLink;
    property OnTrailingClick: TNotifyEvent read FOnTrailingClick write FOnTrailingClick;
    property Enabled;
    property Visible;
    property OnClick;
    property OnDblClick;
    property OnMouseDown;
    property OnMouseUp;
    property OnMouseMove;
  end;

implementation

{ --------------------------------------------------------------------------
  THbBadge Implementation
  -------------------------------------------------------------------------- }

constructor THbBadge.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FTone := btNeutral;
  FShape := hpSquare;
  FCaption := 'Badge';
  SetBounds(0, 0, ScalePixels(56), ScalePixels(20));
end;

procedure THbBadge.SetTone(Value: THbBadgeTone);
begin
  if FTone <> Value then
  begin
    FTone := Value;
    Invalidate;
  end;
end;

procedure THbBadge.SetShape(Value: THbBadgeShape);
begin
  if FShape <> Value then
  begin
    FShape := Value;
    Invalidate;
  end;
end;

procedure THbBadge.SetCaption(const Value: string);
begin
  if FCaption <> Value then
  begin
    FCaption := Value;
    Invalidate;
  end;
end;

procedure THbBadge.Paint;
var
  Graphics: TGPGraphics;
  Tokens: THbTokens;
  RectF: TGPRectF;
  Radius: Single;
  Path: TGPGraphicsPath;
  Font: TGPFont;
  FontFamily: TGPFontFamily;
  StrFmt: TGPStringFormat;
  BgColor, TextColor: TAlphaColor;
begin
  inherited Paint;
  Tokens := GetTokens;
  Graphics := TGPGraphics.Create(Canvas.Handle);
  try
    Graphics.SetSmoothingMode(SmoothingModeAntiAlias);
    Graphics.SetTextRenderingHint(TextRenderingHintClearTypeGridFit);

    RectF := MakeRect(1.0, 1.0, Width - 2.0, Height - 2.0);
    if FShape = hpPill then
      Radius := RectF.Height * 0.5
    else
      Radius := ScaleDIP(Tokens.RadiusS);

    case FTone of
      btBrand:      begin BgColor := Tokens.Soft; TextColor := Tokens.Primary; end;
      btSuccess:    begin BgColor := Tokens.SuccessSoft; TextColor := Tokens.Success; end;
      btWarning:    begin BgColor := Tokens.WarningSoft; TextColor := Tokens.Warning; end;
      btDanger:     begin BgColor := Tokens.DangerSoft; TextColor := Tokens.Danger; end;
      btChange:     begin BgColor := Tokens.ChangeSoft; TextColor := Tokens.Change; end;
      btNotice:     begin BgColor := Tokens.NoticeSoft; TextColor := Tokens.Notice; end;
      btUnresolved: begin BgColor := Tokens.UnresolvedSoft; TextColor := Tokens.Unresolved; end;
      else          begin BgColor := Tokens.SurfaceAlt; TextColor := Tokens.InkMuted; end;
    end;
    TextColor := HbEnsureContrastColor(TextColor, BgColor, Tokens.Ink, 4.5);

    Path := CreateRoundRectPath(RectF, Radius);
    try
      Graphics.FillPath(THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(BgColor)), Path);
    finally
      Path.Free;
    end;

    FontFamily := TGPFontFamily.Create(Tokens.FontFamily);
    try
      Font := TGPFont.Create(FontFamily, ScaleDIP(Tokens.SizeXS * 0.95), FontStyleBold, UnitPixel);
      try
        StrFmt := TGPStringFormat.Create;
        try
          StrFmt.SetAlignment(StringAlignmentCenter);
          StrFmt.SetLineAlignment(StringAlignmentCenter);

          Graphics.DrawString(FCaption, -1, Font, RectF, StrFmt,
            THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(TextColor)));
        finally
          StrFmt.Free;
        end;
      finally
        Font.Free;
      end;
    finally
      FontFamily.Free;
    end;
  finally
    Graphics.Free;
  end;
end;

{ --------------------------------------------------------------------------
  THbAvatar Implementation
  -------------------------------------------------------------------------- }

constructor THbAvatar.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FInitials := '张';
  FSeed := '张';
  FSize := avsM;
  FStatusDot := sdNone;
  SetBounds(0, 0, ScalePixels(32), ScalePixels(32));
end;

procedure THbAvatar.SetInitials(const Value: string);
begin
  if FInitials <> Value then
  begin
    FInitials := Value;
    Invalidate;
  end;
end;

procedure THbAvatar.SetSeed(const Value: string);
begin
  if FSeed <> Value then
  begin
    FSeed := Value;
    Invalidate;
  end;
end;

procedure THbAvatar.SetSize(Value: THbAvatarSize);
var
  Dim: Integer;
begin
  if FSize <> Value then
  begin
    FSize := Value;
    Dim := ScalePixels(32);
    case FSize of
      avsS: Dim := ScalePixels(24);
      avsM: Dim := ScalePixels(32);
      avsL: Dim := ScalePixels(42);
      avsXL: Dim := ScalePixels(56);
    end;
    SetBounds(Left, Top, Dim, Dim);
    Invalidate;
  end;
end;

procedure THbAvatar.SetStatusDot(Value: THbAvatarStatus);
begin
  if FStatusDot <> Value then
  begin
    FStatusDot := Value;
    Invalidate;
  end;
end;

function THbAvatar.GetSeedColor(const ASeed: string): TAlphaColor;
begin
  Result := GetHbSeedColor(ASeed, GetTokens);
end;

procedure THbAvatar.Paint;
var
  Graphics: TGPGraphics;
  Tokens: THbTokens;
  RectF, DotRect: TGPRectF;
  Font: TGPFont;
  FontFamily: TGPFontFamily;
  StrFmt: TGPStringFormat;
  DotPen: TGPPen;
  DotColor: TAlphaColor;
  SeedBg, TextColor: TAlphaColor;
  AvDiameter, FontPx, DotD: Single;
begin
  inherited Paint;
  Tokens := GetTokens;
  Graphics := TGPGraphics.Create(Canvas.Handle);
  try
    Graphics.SetSmoothingMode(SmoothingModeAntiAlias);
    Graphics.SetTextRenderingHint(TextRenderingHintClearTypeGridFit);

    RectF := MakeRect(1.0, 1.0, Width - 2.0, Height - 2.0);

    // Draw Circular Base
    SeedBg := GetSeedColor(FSeed);
    Graphics.FillEllipse(THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(SeedBg)), RectF);

    // Draw Initials (Width/Height are already DPI-scaled pixels; do not re-scale via ScaleDIP)
    FontFamily := TGPFontFamily.Create(Tokens.FontFamily);
    try
      AvDiameter := Single(Min(Width, Height)) - 2.0;
      FontPx := Max(9.0, AvDiameter * 0.42);
      if Length(FInitials) > 1 then
        FontPx := Max(8.0, AvDiameter * 0.34);
      Font := TGPFont.Create(FontFamily, FontPx, FontStyleBold, UnitPixel);
      try
        StrFmt := TGPStringFormat.Create;
        try
          StrFmt.SetAlignment(StringAlignmentCenter);
          StrFmt.SetLineAlignment(StringAlignmentCenter);

          TextColor := Tokens.Primary;
          if CalculateContrastRatio(TextColor, SeedBg) < 4.5 then
          begin
            if RelativeLuminance(SeedBg) > 0.5 then
              TextColor := $FF1E293B
            else
              TextColor := $FFFFFFFF;
          end;

          Graphics.DrawString(FInitials, -1, Font, RectF, StrFmt,
            THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(TextColor)));
        finally
          StrFmt.Free;
        end;
      finally
        Font.Free;
      end;
    finally
      FontFamily.Free;
    end;

    // Draw Status Dot with surface cutout ring
    if FStatusDot <> sdNone then
    begin
      DotColor := Tokens.Success;
      case FStatusDot of
        sdOnline:  DotColor := Tokens.Success;
        sdAway:    DotColor := Tokens.Warning;
        sdOffline: DotColor := Tokens.InkMuted;
      end;

      DotD := Width * 0.28;
      DotRect := MakeRect(Width - DotD - 1, Height - DotD - 1, DotD, DotD);

      // Cutout Ring
      DotPen := TGPPen.Create(HbColorToARGB(Tokens.Surface), 2.0);
      try
        Graphics.DrawEllipse(DotPen, DotRect);
      finally
        DotPen.Free;
      end;

      // Inner Dot
      Graphics.FillEllipse(THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(DotColor)), DotRect);
    end;
  finally
    Graphics.Free;
  end;
end;

{ --------------------------------------------------------------------------
  THbSectionHeader Implementation
  -------------------------------------------------------------------------- }

constructor THbSectionHeader.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FTitle := '区段标题';
  FCount := -1;
  FTrailingLink := '';
  FTrailingPressed := False;
  SetBounds(0, 0, ScalePixels(240), ScalePixels(28));
end;

procedure THbSectionHeader.SetTitle(const Value: string);
begin
  if FTitle <> Value then
  begin
    FTitle := Value;
    Invalidate;
  end;
end;

procedure THbSectionHeader.SetCount(Value: Integer);
begin
  if FCount <> Value then
  begin
    FCount := Value;
    Invalidate;
  end;
end;

procedure THbSectionHeader.SetTrailingLink(const Value: string);
begin
  if FTrailingLink <> Value then
  begin
    FTrailingLink := Value;
    Invalidate;
  end;
end;

function THbSectionHeader.GetTrailingRect: TGPRectF;
var
  Tokens: THbTokens;
  Graphics: TGPGraphics;
  FontFamily: TGPFontFamily;
  Font: TGPFont;
  LayoutRect, BoundingBox: TGPRectF;
  StrFmt: TGPStringFormat;
  LinkW: Single;
begin
  if FTrailingLink = '' then
    Exit(MakeRect(0.0, 0.0, 0.0, 0.0));
  Tokens := GetTokens;
  Graphics := TGPGraphics.Create(Canvas.Handle);
  try
    FontFamily := TGPFontFamily.Create(Tokens.FontFamily);
    try
      Font := TGPFont.Create(FontFamily, ScaleDIP(Tokens.SizeM), FontStyleBold, UnitPixel);
      try
        StrFmt := TGPStringFormat.Create;
        try
          LayoutRect := MakeRect(0.0, 0.0, Single(Width), Single(Height));
          Graphics.MeasureString(FTrailingLink, Length(FTrailingLink), Font, LayoutRect, StrFmt, BoundingBox);
          LinkW := BoundingBox.Width + ScaleDIP(Tokens.SpaceS);
          Result := MakeRect(Width - LinkW - ScaleDIP(Tokens.SpaceXS), 0.0, LinkW, Single(Height));
        finally
          StrFmt.Free;
        end;
      finally
        Font.Free;
      end;
    finally
      FontFamily.Free;
    end;
  finally
    Graphics.Free;
  end;
end;

procedure THbSectionHeader.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  R: TGPRectF;
begin
  inherited;
  if (Button = mbLeft) and (FTrailingLink <> '') then
  begin
    R := GetTrailingRect;
    FTrailingPressed := (X >= R.X) and (X <= R.X + R.Width) and (Y >= R.Y) and (Y <= R.Y + R.Height);
  end
  else
    FTrailingPressed := False;
end;

procedure THbSectionHeader.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  R: TGPRectF;
  IsHit: Boolean;
begin
  inherited;
  if (Button = mbLeft) and FTrailingPressed and (FTrailingLink <> '') then
  begin
    R := GetTrailingRect;
    IsHit := (X >= R.X) and (X <= R.X + R.Width) and (Y >= R.Y) and (Y <= R.Y + R.Height);
    if IsHit and Assigned(FOnTrailingClick) then
      FOnTrailingClick(Self);
  end;
  FTrailingPressed := False;
end;

procedure THbSectionHeader.Paint;
var
  Graphics: TGPGraphics;
  Tokens: THbTokens;
  Font: TGPFont;
  FontFamily: TGPFontFamily;
  StrFmt: TGPStringFormat;
  TitleText: string;
  TrailingR: TGPRectF;
  TitleW: Single;
begin
  inherited Paint;
  Tokens := GetTokens;
  Graphics := TGPGraphics.Create(Canvas.Handle);
  try
    Graphics.SetSmoothingMode(SmoothingModeAntiAlias);
    Graphics.SetTextRenderingHint(TextRenderingHintClearTypeGridFit);

    FontFamily := TGPFontFamily.Create(Tokens.FontFamily);
    try
      Font := TGPFont.Create(FontFamily, ScaleDIP(Tokens.SizeM), FontStyleBold, UnitPixel);
      try
        StrFmt := TGPStringFormat.Create;
        try
          StrFmt.SetLineAlignment(StringAlignmentCenter);

          // Left Title + Count
          if FCount >= 0 then
            TitleText := Format('%s (%d)', [FTitle, FCount])
          else
            TitleText := FTitle;

          StrFmt.SetFormatFlags(StrFmt.GetFormatFlags or StringFormatFlagsNoWrap);
          StrFmt.SetTrimming(StringTrimmingEllipsisCharacter);
          TitleW := Single(Width);
          if FTrailingLink <> '' then
            TitleW := Single(Width) * 0.72;
          StrFmt.SetAlignment(StringAlignmentNear);
          Graphics.DrawString(TitleText, -1, Font, MakeRect(0.0, 0.0, TitleW, Single(Height)), StrFmt,
            THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(Tokens.Ink)));

          // Trailing Link
          if FTrailingLink <> '' then
          begin
            TrailingR := GetTrailingRect;
            StrFmt.SetAlignment(StringAlignmentFar);
            Graphics.DrawString(FTrailingLink, -1, Font, TrailingR, StrFmt,
              THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(Tokens.Primary)));
          end;
        finally
          StrFmt.Free;
        end;
      finally
        Font.Free;
      end;
    finally
      FontFamily.Free;
    end;
  finally
    Graphics.Free;
  end;
end;

end.
