{ ============================================================================
  DeepBase.VCL.HB.Filmstrip - Director Story Filmstrip (VCL, Zero Child-HWND)

  Version: 1.0 (Delphi 13.1 on Win64)
  Description: THbFilmstrip wraps THbFilmstripModel (Core pure logic):
               horizontal shot cards with kind icons, branch pill (xN),
               blind-spot red badge; keyboard Left/Right/Home/End,
               mouse wheel scrolling, click-to-select. All DIP metrics via
               ScaleDIP/GetControlPPI (Per-Monitor v2); no sub-HWND,
               GDI+ sub-pixel AA painting (WO-20261213-038 WP2).
  Thread Safety: Main UI thread.
  ============================================================================ }

unit DeepBase.VCL.HB.Filmstrip;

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
  DeepBase.HB.Filmstrip.Types,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.RenderInfra,
  DeepBase.VCL.HB.GraphicControl,
  DeepBase.VCL.HB.Controls;

type
  THbFilmstripSelectEvent = procedure(Sender: TObject; AIndex: Integer;
    const AItem: THbFilmstripItem) of object;

  THbFilmstrip = class(THbCustomControl)
  private
    FModel: THbFilmstripModel;
    FCardHeightDip: Single;
    FOnSelect: THbFilmstripSelectEvent;
    FOnItemClick: THbFilmstripSelectEvent;
    FHovIndex: Integer;
    procedure SyncViewport;
    procedure FireSelect;
  protected
    procedure Paint; override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure WMMouseWheel(var Message: TWMMouseWheel); message WM_MOUSEWHEEL;
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;
    procedure Resize; override;
    procedure UpdateDpiMetrics(ANewPPI: Integer); override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    /// <summary>底层纯模型（供宿主无头读写、单测断言）。</summary>
    function Model: THbFilmstripModel;
    procedure AddItem(const AItem: THbFilmstripItem);
    procedure ClearItems;
    function SelectedIndex: Integer;
    function SelectIndex(AIndex: Integer): Boolean;
    procedure RefreshModel;
  published
    property Align;
    property Anchors;
    property CardHeightDip: Single read FCardHeightDip write FCardHeightDip;
    property Enabled;
    property Visible;
    property OnSelect: THbFilmstripSelectEvent read FOnSelect write FOnSelect;
    property OnItemClick: THbFilmstripSelectEvent read FOnItemClick write FOnItemClick;
    property OnClick;
    property OnDblClick;
    property OnMouseDown;
    property OnMouseUp;
    property OnMouseMove;
  end;

implementation

{ THbFilmstrip }

constructor THbFilmstrip.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FModel := THbFilmstripModel.Create(148.0, 10.0);
  FCardHeightDip := 84.0;
  FHovIndex := -1;
  Height := ScalePixels(96);
  DoubleBuffered := True;
end;

destructor THbFilmstrip.Destroy;
begin
  FModel.Free;
  inherited Destroy;
end;

function THbFilmstrip.Model: THbFilmstripModel;
begin
  Result := FModel;
end;

procedure THbFilmstrip.AddItem(const AItem: THbFilmstripItem);
begin
  FModel.Add(AItem);
  SyncViewport;
  Invalidate;
end;

procedure THbFilmstrip.ClearItems;
begin
  FModel.Clear;
  FHovIndex := -1;
  Invalidate;
end;

function THbFilmstrip.SelectedIndex: Integer;
begin
  Result := FModel.SelectedIndex;
end;

function THbFilmstrip.SelectIndex(AIndex: Integer): Boolean;
begin
  Result := FModel.SelectByIndex(AIndex);
  if Result then FireSelect;
  Invalidate;
end;

procedure THbFilmstrip.RefreshModel;
begin
  SyncViewport;
  Invalidate;
end;

procedure THbFilmstrip.SyncViewport;
var
  Wdip: Single;
begin
  Wdip := Width / (GetControlPPI / 96.0);
  FModel.SetViewportDip(Wdip);
end;

procedure THbFilmstrip.FireSelect;
begin
  if (FModel.SelectedIndex >= 0) and Assigned(FOnSelect) then
    FOnSelect(Self, FModel.SelectedIndex, FModel.Items[FModel.SelectedIndex]);
end;

procedure THbFilmstrip.Resize;
begin
  inherited Resize;
  SyncViewport;
end;

procedure THbFilmstrip.UpdateDpiMetrics(ANewPPI: Integer);
begin
  inherited UpdateDpiMetrics(ANewPPI);
  SyncViewport;
  Invalidate;
end;

procedure THbFilmstrip.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  Idx: Integer;
  Xdip: Single;
begin
  inherited MouseDown(Button, Shift, X, Y);
  if Button <> mbLeft then Exit;
  Xdip := X / (GetControlPPI / 96.0);
  Idx := FModel.IndexAtDip(Xdip);
  if Idx >= 0 then
  begin
    if FModel.SelectByIndex(Idx) then FireSelect;
    if Assigned(FOnItemClick) then
      FOnItemClick(Self, Idx, FModel.Items[Idx]);
    Invalidate;
  end;
end;

procedure THbFilmstrip.MouseMove(Shift: TShiftState; X, Y: Integer);
var
  Idx: Integer;
  Xdip: Single;
begin
  inherited MouseMove(Shift, X, Y);
  Xdip := X / (GetControlPPI / 96.0);
  Idx := FModel.IndexAtDip(Xdip);
  if Idx <> FHovIndex then
  begin
    FHovIndex := Idx;
    Invalidate;
  end;
end;

procedure THbFilmstrip.WMMouseWheel(var Message: TWMMouseWheel);
begin
  FModel.ScrollByWheel(Message.WheelDelta);
  Message.Result := 1;
  Invalidate;
end;

procedure THbFilmstrip.KeyDown(var Key: Word; Shift: TShiftState);
var
  K: string;
  HandledKey: Boolean;
begin
  K := '';
  HandledKey := True;
  case Key of
    VK_LEFT: K := 'left';
    VK_RIGHT: K := 'right';
    VK_HOME: K := 'home';
    VK_END: K := 'end';
  else HandledKey := False;
  end;
  if HandledKey and FModel.NavigateKey(K) then
  begin
    Key := 0;
    FireSelect;
    Invalidate;
  end;
  inherited KeyDown(Key, Shift);
end;

procedure THbFilmstrip.Paint;
var
  Graphics: TGPGraphics;
  Tokens: THbTokens;
  ScaleF: Single;
  I: Integer;
  CardW, CardH, Gap, OffDip, PadDip: Single;
  Xdip: Single;
  Item: THbFilmstripItem;
  RectF: TGPRectF;
  Path: TGPGraphicsPath;
  Font: TGPFont;
  FontFam: TGPFontFamily;
  StrFmt: TGPStringFormat;
  Bg, InkC, MutedC, Accent: TAlphaColor;
  Sel, Hov: Boolean;
  Txt: string;
begin
  inherited Paint;
  if Width <= 0 then Exit;
  Tokens := GetTokens;
  Graphics := TGPGraphics.Create(Canvas.Handle);
  try
    Graphics.SetSmoothingMode(SmoothingModeAntiAlias);
    Graphics.SetTextRenderingHint(TextRenderingHintClearTypeGridFit);
    ScaleF := GetControlPPI / 96.0;
    CardW := FModel.CardWidthDip;
    CardH := FCardHeightDip;
    Gap := FModel.CardGapDip;
    OffDip := FModel.ScrollOffsetDip;
    PadDip := 6.0;

    // Track background
    var Track: TGPRectF := MakeRect(0.5, 0.5, Width - 1.0, Height - 1.0);
    var TrackPath := CreateRoundRectPath(Track, ScaleDIP(Tokens.RadiusM));
    try
      Graphics.FillPath(THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(Tokens.Surface)), TrackPath);
      Graphics.DrawPath(THbGdiPlusScratchpad.Pen(HbColorToARGB(Tokens.Border), 1.0), TrackPath);
    finally
      TrackPath.Free;
    end;

    FontFam := TGPFontFamily.Create(Tokens.FontFamily);
    try
      StrFmt := TGPStringFormat.Create;
      try
        StrFmt.SetTrimming(StringTrimmingEllipsisCharacter);
        StrFmt.SetFormatFlags(StringFormatFlagsLineLimit);
        Font := TGPFont.Create(FontFam, ScaleDIP(Tokens.SizeS), FontStyleBold, UnitPixel);
        try
          for I := 0 to FModel.Count - 1 do
          begin
            Item := FModel.Items[I];
            Xdip := PadDip + FModel.CardLeftDip(I) - OffDip;
            if (Xdip + CardW) * ScaleF < 0 then Continue;
            if Xdip * ScaleF > Width then Continue;
            Sel := (I = FModel.SelectedIndex);
            Hov := (I = FHovIndex);
            if Sel then
            begin Bg := Tokens.Soft; Accent := Tokens.Primary; end
            else if Hov then
            begin Bg := Tokens.SurfaceAlt; Accent := Tokens.Primary; end
            else
            begin Bg := Tokens.Surface; Accent := Tokens.InkMuted; end;

            RectF := MakeRect(Xdip * ScaleF + 0.5, ScaleDIP(PadDip) + 0.5,
              CardW * ScaleF - 1.0, CardH * ScaleF - 1.0);
            Path := CreateRoundRectPath(RectF, ScaleDIP(Tokens.RadiusS));
            try
              Graphics.FillPath(THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(Bg)), Path);
              var BorderCol: TAlphaColor := Tokens.Border;
              if Sel then BorderCol := Tokens.Primary;
              Graphics.DrawPath(THbGdiPlusScratchpad.Pen(HbColorToARGB(BorderCol), Max(1.0, ScaleF)), Path);

              // Shot code (top-left) + branch pill (top-right)
              InkC := HbEnsureContrastColor(Tokens.Ink, Bg, Tokens.Ink, 4.5);
              MutedC := Tokens.InkMuted;
              var CodeRect: TGPRectF := MakeRect(RectF.X + ScaleDIP(8), RectF.Y + ScaleDIP(6),
                ScaleDIP(52), ScaleDIP(16));
              Graphics.DrawString(Item.ShotCode, -1, Font, CodeRect, StrFmt,
                THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(InkC)));

              if Item.BranchCount > 0 then
              begin
                Txt := 'x' + IntToStr(Item.BranchCount);
                var PillW: Single := ScaleDIP(30);
                var Pill: TGPRectF := MakeRect(RectF.X + RectF.Width - PillW - ScaleDIP(6),
                  RectF.Y + ScaleDIP(6), PillW, ScaleDIP(15));
                var PillPath := CreateRoundRectPath(Pill, Pill.Height * 0.5);
                try
                  Graphics.FillPath(THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(Tokens.SurfaceAlt)), PillPath);
                  var PFmt := TGPStringFormat.Create(TGPStringFormat.GenericTypographic);
                  try
                    PFmt.SetAlignment(StringAlignmentCenter);
                    Graphics.DrawString(Txt, -1, Font, Pill, PFmt,
                      THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(MutedC)));
                  finally PFmt.Free; end;
                finally PillPath.Free; end;
              end;

              // Alert badge (forced red dot, top-right corner offset)
              if Item.HasAlertBadge then
              begin
                var BadgeR: Single := ScaleDIP(6);
                var BX: Single := RectF.X + RectF.Width - BadgeR - ScaleDIP(4);
                var BY: Single := RectF.Y + ScaleDIP(4);
                var BadgeRect: TGPRectF := MakeRect(BX, BY, BadgeR * 2, BadgeR * 2);
                Graphics.FillEllipse(THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(Tokens.Danger)), BadgeRect);
              end;

              // Title / subtitle
              var TitleRect: TGPRectF := MakeRect(RectF.X + ScaleDIP(8), RectF.Y + ScaleDIP(26),
                RectF.Width - ScaleDIP(16), ScaleDIP(18));
              Graphics.DrawString(Item.Title, -1, Font, TitleRect, StrFmt,
                THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(InkC)));

              var SubFont: TGPFont := TGPFont.Create(FontFam, ScaleDIP(Tokens.SizeXS), FontStyleRegular, UnitPixel);
              try
                var SubRect: TGPRectF := MakeRect(RectF.X + ScaleDIP(8), RectF.Y + ScaleDIP(46),
                  RectF.Width - ScaleDIP(16), ScaleDIP(16));
                Graphics.DrawString(Item.Subtitle, -1, SubFont, SubRect, StrFmt,
                  THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(MutedC)));
              finally SubFont.Free; end;

              // Status tint line (bottom)
              var LineCol: TAlphaColor := Accent;
              case Item.Status of
                fsBlindSpotAlert: LineCol := Tokens.Danger;
                fsConfirmed: LineCol := Tokens.Success;
                fsReviewing: LineCol := Tokens.Warning;
                fsChanged: LineCol := Tokens.Change;
              end;
              var LineRect: TGPRectF := MakeRect(RectF.X + ScaleDIP(8), RectF.Y + RectF.Height - ScaleDIP(8),
                RectF.Width - ScaleDIP(16), ScaleDIP(3));
              var LinePath := CreateRoundRectPath(LineRect, ScaleDIP(1.5));
              try
                Graphics.FillPath(THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(LineCol)), LinePath);
              finally LinePath.Free; end;
            finally
              Path.Free;
            end;
          end;
        finally
          Font.Free;
        end;
      finally
        StrFmt.Free;
      end;
    finally
      FontFam.Free;
    end;
  finally
    Graphics.Free;
  end;
end;

end.
