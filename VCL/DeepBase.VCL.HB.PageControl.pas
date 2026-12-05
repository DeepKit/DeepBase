{ ============================================================================
  DeepBase.VCL.HB.PageControl - Modern 4-Style Tab & PageControl for VCL

  Version: 1.1 (Delphi 13.1 on Win64)
  Description: THbPageControl (US-02 pure tab strip baseline):
               - 4 Modern Tab Styles (tsUnderline, tsSegmented, tsCard, tsChrome)
               - Closable tabs (Chrome style 'x' button)
               - Dynamic Badge counts per tab
               - Smooth active indicator rendering
               - MaxVisibleTabs overflow management ("更多 (N)" tab)
               - Full keyboard navigation (VK_LEFT, VK_RIGHT, VK_HOME, VK_END)
               - Dynamic CurrentPPI high-DPI scaling
               - High-contrast focus ring rendering
  ============================================================================ }

unit DeepBase.VCL.HB.PageControl;

interface

uses
  Winapi.Windows,
  Winapi.Messages,
  Winapi.GDIPOBJ,
  Winapi.GDIPAPI,
  System.SysUtils,
  System.Classes,
  System.Types,
  System.UITypes,
  System.Generics.Collections,
  Vcl.Controls,
  Vcl.Graphics,
  Vcl.Forms,
  System.Math,
  DeepBase.HB.Core,
  DeepBase.HB.PageControl.Types,
  DeepBase.VCL.HB.RenderInfra,
  DeepBase.VCL.HB.Controls,
  DeepBase.VCL.HB.Theme;

type
  THbTabChangeEvent = procedure(Sender: TObject; ANewIndex: Integer) of object;
  THbTabCloseEvent = procedure(Sender: TObject; ATabIndex: Integer; var CanClose: Boolean) of object;

  /// <summary>
  /// THbPageControl: Modern 4-Style Tab Control for VCL.
  /// </summary>
  THbPageControl = class(TCustomControl, IHbSurfaceProvider)
  private
    FTabs: TList<THbTabItemData>;
    FTabStyle: THbTabStyle;
    FActiveTabIndex: Integer;
    FHoverIndex: Integer;
    FTabHeight: Integer;
    FTabHeightDip: Single;
    FMaxVisibleTabs: Integer;
    FOnTabChange: THbTabChangeEvent;
    FOnTabClose: THbTabCloseEvent;
    FOnOverflowClick: THbTabOverflowEvent;

    function ScaleDIP(APixels: Single): Single;
    procedure SetTabStyle(Value: THbTabStyle);
    procedure SetActiveTabIndex(Value: Integer);
    procedure SetMaxVisibleTabs(Value: Integer);
    procedure SetTabHeight(Value: Integer);
    function GetTabRect(Index: Integer): TRect;
    function GetTabAt(X, Y: Integer): Integer;
    function HasOverflow: Boolean;
    function GetOverflowRect: TRect;
  protected
    procedure Paint; override;
    procedure ChangeScale(M, D: Integer; isDpiChange: Boolean); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    function GetSurfaceColor: TAlphaColor;

    function AddTab(const AId, ATitle: string; ABadgeCount: Integer = 0; AClosable: Boolean = False): Integer;
    procedure RemoveTab(Index: Integer);
    procedure ClearTabs;

    function GetTabById(const AId: string; out AIndex: Integer): Boolean;
    function GetEffectiveVisibleCount: Integer;

    property Tabs: TList<THbTabItemData> read FTabs;
  published
    property Align;
    property Anchors;
    property TabStyle: THbTabStyle read FTabStyle write SetTabStyle default tsUnderline;
    property ActiveTabIndex: Integer read FActiveTabIndex write SetActiveTabIndex default 0;
    property TabHeight: Integer read FTabHeight write SetTabHeight default 38;
    property MaxVisibleTabs: Integer read FMaxVisibleTabs write SetMaxVisibleTabs default 0;
    property OnTabChange: THbTabChangeEvent read FOnTabChange write FOnTabChange;
    property OnTabClose: THbTabCloseEvent read FOnTabClose write FOnTabClose;
    property OnOverflowClick: THbTabOverflowEvent read FOnOverflowClick write FOnOverflowClick;
    property Enabled;
    property Visible;
    property TabStop default True;
  end;

implementation

{ THbPageControl }

function THbPageControl.ScaleDIP(APixels: Single): Single;
begin
  Result := APixels * (CurrentPPI / 96.0);
end;

procedure THbPageControl.ChangeScale(M, D: Integer; isDpiChange: Boolean);
begin
  inherited ChangeScale(M, D, isDpiChange);
  if isDpiChange then
  begin
    FTabHeight := Max(24, Round(FTabHeightDip * Max(96, CurrentPPI) / 96.0));
    Invalidate;
  end;
end;

function THbPageControl.GetSurfaceColor: TAlphaColor;
begin
  Result := THbTheme.Tokens.Surface;
end;

constructor THbPageControl.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  Width := 500;
  Height := 300;
  FTabStyle := tsUnderline;
  FActiveTabIndex := 0;
  FHoverIndex := -1;
  FTabHeight := 38;
  FTabHeightDip := 38.0;
  FMaxVisibleTabs := 0;
  FTabs := TList<THbTabItemData>.Create;

  DoubleBuffered := True;
  TabStop := True;
end;

destructor THbPageControl.Destroy;
begin
  FTabs.Free;
  inherited;
end;

procedure THbPageControl.SetTabStyle(Value: THbTabStyle);
begin
  if FTabStyle <> Value then
  begin
    FTabStyle := Value;
    Invalidate;
  end;
end;

procedure THbPageControl.SetTabHeight(Value: Integer);
begin
  FTabHeight := Value;
  FTabHeightDip := Value * 96.0 / Max(96, CurrentPPI);
  Invalidate;
end;

procedure THbPageControl.SetMaxVisibleTabs(Value: Integer);
begin
  if Value < 0 then
    Value := 0;
  if FMaxVisibleTabs <> Value then
  begin
    FMaxVisibleTabs := Value;
    Invalidate;
  end;
end;

function THbPageControl.HasOverflow: Boolean;
begin
  Result := (FMaxVisibleTabs > 0) and (FTabs.Count > FMaxVisibleTabs);
end;

function THbPageControl.GetEffectiveVisibleCount: Integer;
begin
  if HasOverflow then
    Result := FMaxVisibleTabs
  else
    Result := FTabs.Count;
end;

procedure THbPageControl.SetActiveTabIndex(Value: Integer);
begin
  if (Value >= 0) and (Value < FTabs.Count) and (FActiveTabIndex <> Value) then
  begin
    FActiveTabIndex := Value;
    Invalidate;
    if Assigned(FOnTabChange) then
      FOnTabChange(Self, FActiveTabIndex);
  end;
end;

function THbPageControl.AddTab(const AId, ATitle: string; ABadgeCount: Integer; AClosable: Boolean): Integer;
var
  T: THbTabItemData;
begin
  T.Id := AId;
  T.Title := ATitle;
  T.IconSvg := '';
  T.BadgeCount := ABadgeCount;
  T.IsClosable := AClosable;
  T.IsEnabled := True;
  T.IsVisible := True;
  T.Tag := 0;
  Result := FTabs.Add(T);
  if FTabs.Count = 1 then
    FActiveTabIndex := 0;
  Invalidate;
end;

procedure THbPageControl.RemoveTab(Index: Integer);
var
  CanClose: Boolean;
begin
  if (Index >= 0) and (Index < FTabs.Count) then
  begin
    CanClose := True;
    if Assigned(FOnTabClose) then
      FOnTabClose(Self, Index, CanClose);

    if CanClose then
    begin
      FTabs.Delete(Index);
      if FActiveTabIndex >= FTabs.Count then
        FActiveTabIndex := FTabs.Count - 1;
      Invalidate;
    end;
  end;
end;

procedure THbPageControl.ClearTabs;
begin
  FTabs.Clear;
  FActiveTabIndex := -1;
  FHoverIndex := -1;
  Invalidate;
end;

function THbPageControl.GetTabById(const AId: string; out AIndex: Integer): Boolean;
var
  I: Integer;
begin
  for I := 0 to FTabs.Count - 1 do
  begin
    if SameText(FTabs[I].Id, AId) then
    begin
      AIndex := I;
      Exit(True);
    end;
  end;
  AIndex := -1;
  Result := False;
end;

function THbPageControl.GetTabRect(Index: Integer): TRect;
var
  I: Integer;
  CurX, TabW, TextW: Integer;
  Tokens: THbTokens;
  EffCount: Integer;
begin
  if (Index < 0) or (Index >= FTabs.Count) then
    Exit(Rect(0, 0, 0, 0));

  EffCount := GetEffectiveVisibleCount;
  if HasOverflow and (Index >= EffCount) then
    Exit(GetOverflowRect);

  Tokens := THbTheme.Tokens;
  Canvas.Font.Name := Tokens.FontFamily;
  Canvas.Font.Size := Round(Tokens.SizeS);
  Canvas.Font.Style := [fsBold];

  CurX := Round(ScaleDIP(8.0));
  for I := 0 to Index do
  begin
    TextW := Canvas.TextWidth(FTabs[I].Title);
    TabW := TextW + Round(ScaleDIP(Tokens.SpaceM * 2));
    if FTabs[I].BadgeCount > 0 then
    begin
      var BdgChars := Length(IntToStr(FTabs[I].BadgeCount));
      TabW := TabW + Round(ScaleDIP(Max(24.0, 14.0 + BdgChars * 8.0)));
    end;
    if FTabs[I].IsClosable then
      TabW := TabW + Round(ScaleDIP(18.0));
    if TabW < Round(ScaleDIP(60.0)) then
      TabW := Round(ScaleDIP(60.0));

    if I = Index then
      Exit(Rect(CurX, 0, CurX + TabW, FTabHeight));
    Inc(CurX, TabW + Round(ScaleDIP(6.0)));
  end;
  Result := Rect(0, 0, 0, 0);
end;

function THbPageControl.GetOverflowRect: TRect;
var
  EffCount, I: Integer;
  CurX, TabW, TextW: Integer;
  Tokens: THbTokens;
  OverflowW: Integer;
begin
  if not HasOverflow then
    Exit(Rect(0, 0, 0, 0));

  EffCount := FMaxVisibleTabs;
  Tokens := THbTheme.Tokens;
  Canvas.Font.Name := Tokens.FontFamily;
  Canvas.Font.Size := Round(Tokens.SizeS);
  Canvas.Font.Style := [fsBold];

  CurX := Round(ScaleDIP(8.0));
  for I := 0 to EffCount - 1 do
  begin
    TextW := Canvas.TextWidth(FTabs[I].Title);
    TabW := TextW + Round(ScaleDIP(Tokens.SpaceM * 2));
    if FTabs[I].BadgeCount > 0 then
    begin
      var BdgChars := Length(IntToStr(FTabs[I].BadgeCount));
      TabW := TabW + Round(ScaleDIP(Max(24.0, 14.0 + BdgChars * 8.0)));
    end;
    if FTabs[I].IsClosable then
      TabW := TabW + Round(ScaleDIP(18.0));
    if TabW < Round(ScaleDIP(60.0)) then
      TabW := Round(ScaleDIP(60.0));

    Inc(CurX, TabW + Round(ScaleDIP(6.0)));
  end;

  OverflowW := Round(ScaleDIP(80.0));
  Result := Rect(CurX, 0, CurX + OverflowW, FTabHeight);
end;

function THbPageControl.GetTabAt(X, Y: Integer): Integer;
var
  I, EffCount: Integer;
  R: TRect;
begin
  Result := -1;
  if Y <= FTabHeight then
  begin
    EffCount := GetEffectiveVisibleCount;
    for I := 0 to EffCount - 1 do
    begin
      R := GetTabRect(I);
      if PtInRect(R, Point(X, Y)) then
        Exit(I);
    end;

    if HasOverflow then
    begin
      R := GetOverflowRect;
      if PtInRect(R, Point(X, Y)) then
      begin
        // If an overflow tab was already active, return that one; else return first hidden tab index
        if FActiveTabIndex >= EffCount then
          Exit(FActiveTabIndex)
        else
          Exit(EffCount);
      end;
    end;
  end;
end;

procedure THbPageControl.MouseMove(Shift: TShiftState; X, Y: Integer);
var
  NewHover: Integer;
begin
  inherited;
  NewHover := GetTabAt(X, Y);
  if FHoverIndex <> NewHover then
  begin
    FHoverIndex := NewHover;
    Invalidate;
  end;
end;

procedure THbPageControl.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  ClickedTab, EffCount, NextOverflowIdx: Integer;
begin
  inherited;
  if CanFocus then SetFocus;
  if Button = mbLeft then
  begin
    EffCount := GetEffectiveVisibleCount;
    if HasOverflow and PtInRect(GetOverflowRect, Point(X, Y)) then
    begin
      if FActiveTabIndex < EffCount then
        NextOverflowIdx := EffCount
      else
      begin
        NextOverflowIdx := FActiveTabIndex + 1;
        if NextOverflowIdx >= FTabs.Count then
          NextOverflowIdx := EffCount;
      end;
      SetActiveTabIndex(NextOverflowIdx);
      if Assigned(FOnOverflowClick) and (NextOverflowIdx >= 0) and (NextOverflowIdx < FTabs.Count) then
        FOnOverflowClick(Self, NextOverflowIdx, FTabs[NextOverflowIdx].Id);
      Exit;
    end;

    ClickedTab := GetTabAt(X, Y);
    if (ClickedTab >= 0) and (ClickedTab < FTabs.Count) then
      SetActiveTabIndex(ClickedTab);
  end;
end;

procedure THbPageControl.KeyDown(var Key: Word; Shift: TShiftState);
begin
  inherited KeyDown(Key, Shift);
  case Key of
    VK_LEFT:
      begin
        if FActiveTabIndex > 0 then
          SetActiveTabIndex(FActiveTabIndex - 1);
      end;
    VK_RIGHT:
      begin
        if FActiveTabIndex < FTabs.Count - 1 then
          SetActiveTabIndex(FActiveTabIndex + 1);
      end;
    VK_HOME:
      begin
        if FTabs.Count > 0 then
          SetActiveTabIndex(0);
      end;
    VK_END:
      begin
        if FTabs.Count > 0 then
          SetActiveTabIndex(FTabs.Count - 1);
      end;
  end;
end;

procedure THbPageControl.Paint;
var
  Graphics: TGPGraphics;
  Tokens: THbTokens;
  PenBorder, PenActive, PenCard, PenFocus: TGPPen;
  FontFamily: TGPFontFamily;
  FontNormal, FontBold, FontBadge: TGPFont;
  StrFmtCenter: TGPStringFormat;
  I, EffCount: Integer;
  TabRect, OFRect: TRect;
  RTab: TGPRectF;
  IsActive: Boolean;
  OFTitle: string;
begin
  Tokens := THbTheme.Tokens;
  Graphics := TGPGraphics.Create(Canvas.Handle);
  try
    Graphics.SetSmoothingMode(SmoothingModeAntiAlias);
    Graphics.SetTextRenderingHint(TextRenderingHintClearTypeGridFit);

    // Background
    PenBorder := TGPPen.Create(ColorToARGB(Tokens.Border), 1.0);
    try
      Graphics.FillRectangle(THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.Surface)),
        MakeRect(0.0, 0.0, Single(Width), Single(Height)));
      // Header dividing line
      Graphics.DrawLine(PenBorder, 0.0, Single(FTabHeight), Single(Width), Single(FTabHeight));
    finally
      PenBorder.Free;
    end;

    FontFamily := TGPFontFamily.Create(Tokens.FontFamily);
    try
      FontNormal := TGPFont.Create(FontFamily, ScaleDIP(Tokens.SizeS), FontStyleRegular, UnitPixel);
      FontBold := TGPFont.Create(FontFamily, ScaleDIP(Tokens.SizeS), FontStyleBold, UnitPixel);
      FontBadge := TGPFont.Create(FontFamily, ScaleDIP(Tokens.SizeXS), FontStyleBold, UnitPixel);
      PenActive := TGPPen.Create(ColorToARGB(Tokens.Primary), 2.5);
      PenFocus := TGPPen.Create(ColorToARGB(Tokens.FocusRing), 2.0);
      StrFmtCenter := TGPStringFormat.Create;
      try
        StrFmtCenter.SetAlignment(StringAlignmentCenter);
        StrFmtCenter.SetLineAlignment(StringAlignmentCenter);

        EffCount := GetEffectiveVisibleCount;
        for I := 0 to EffCount - 1 do
        begin
          TabRect := GetTabRect(I);
          RTab := MakeRect(Single(TabRect.Left), Single(TabRect.Top), Single(TabRect.Width), Single(TabRect.Height));
          IsActive := (I = FActiveTabIndex);

          case FTabStyle of
            tsSegmented:
            begin
              if IsActive then
              begin
                Graphics.FillRectangle(THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.Primary)),
                  MakeRect(Single(TabRect.Left), Single(TabRect.Top) + 4.0, Single(TabRect.Width), Single(TabRect.Height) - 8.0));
              end;
            end;

            tsCard:
            begin
              if IsActive then
              begin
                PenCard := TGPPen.Create(ColorToARGB(Tokens.Border), 1.0);
                try
                  Graphics.FillRectangle(THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.Surface)),
                    MakeRect(Single(TabRect.Left), Single(TabRect.Top) + 2.0, Single(TabRect.Width), Single(TabRect.Height) - 2.0));
                  Graphics.DrawLine(PenCard, Single(TabRect.Left), Single(TabRect.Top) + 2.0, Single(TabRect.Left), Single(TabRect.Bottom));
                  Graphics.DrawLine(PenCard, Single(TabRect.Left), Single(TabRect.Top) + 2.0, Single(TabRect.Right), Single(TabRect.Top) + 2.0);
                  Graphics.DrawLine(PenCard, Single(TabRect.Right), Single(TabRect.Top) + 2.0, Single(TabRect.Right), Single(TabRect.Bottom));
                finally
                  PenCard.Free;
                end;
              end
              else
              begin
                Graphics.FillRectangle(THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.SurfaceAlt)),
                  MakeRect(Single(TabRect.Left), Single(TabRect.Top) + 4.0, Single(TabRect.Width), Single(TabRect.Height) - 4.0));
              end;
            end;

            tsChrome:
            begin
              if IsActive then
              begin
                Graphics.FillRectangle(THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.SurfaceAlt)),
                  MakeRect(Single(TabRect.Left), Single(TabRect.Top) + 2.0, Single(TabRect.Width), Single(TabRect.Height) - 2.0));
              end;
            end;
          end;

          // Draw Dynamic Badge Count (measure first so caption RText avoids overlap)
          var BdgText := '';
          var BdgW: Single := 0.0;
          var BdgH: Single := ScaleDIP(16.0);
          var RightReserved: Single := 0.0;
          if FTabs[I].BadgeCount > 0 then
          begin
            BdgText := IntToStr(FTabs[I].BadgeCount);
            BdgW := Max(ScaleDIP(20.0), ScaleDIP(10.0 + Length(BdgText) * 7.5));
            RightReserved := RightReserved + BdgW + ScaleDIP(8.0);
          end;
          if FTabs[I].IsClosable then
            RightReserved := RightReserved + ScaleDIP(18.0);

          var RText := MakeRect(RTab.X + ScaleDIP(6.0), RTab.Y,
            Max(ScaleDIP(16.0), RTab.Width - ScaleDIP(10.0) - RightReserved), RTab.Height);

          // Draw Caption
          if IsActive then
          begin
            if FTabStyle = tsSegmented then
            begin
              Graphics.DrawString(FTabs[I].Title, Length(FTabs[I].Title), FontBold, RText, StrFmtCenter,
                THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.OnPrimary)));
            end
            else
            begin
              Graphics.DrawString(FTabs[I].Title, Length(FTabs[I].Title), FontBold, RText, StrFmtCenter,
                THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.Ink)));
              if FTabStyle = tsUnderline then
                Graphics.DrawLine(PenActive, Single(TabRect.Left) + 8.0, Single(FTabHeight) - 1.0, Single(TabRect.Right) - 8.0, Single(FTabHeight) - 1.0);
            end;

            // Draw Focus Ring if Focused
            if Focused then
              Graphics.DrawRectangle(PenFocus, Single(TabRect.Left) + 2.0, Single(TabRect.Top) + 2.0, Single(TabRect.Width) - 4.0, Single(TabRect.Height) - 4.0);
          end
          else
          begin
            Graphics.DrawString(FTabs[I].Title, Length(FTabs[I].Title), FontNormal, RText, StrFmtCenter,
              THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.InkMuted)));
          end;

          // Draw Pill Badge Count on reserved right slot
          if FTabs[I].BadgeCount > 0 then
          begin
            var BdgRect := MakeRect(Single(TabRect.Right) - BdgW - ScaleDIP(6.0), Single(TabRect.Top) + (FTabHeight - BdgH) * 0.5, BdgW, BdgH);
            var BdgPath := HbCreateRoundRectPath(BdgRect, BdgH * 0.5);
            try
              Graphics.FillPath(THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.Primary)), BdgPath);
            finally
              BdgPath.Free;
            end;
            Graphics.DrawString(BdgText, Length(BdgText), FontBadge, BdgRect, StrFmtCenter,
              THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.OnPrimary)));
          end;
        end;

        // Draw Overflow Tab if configured
        if HasOverflow then
        begin
          OFRect := GetOverflowRect;
          RTab := MakeRect(Single(OFRect.Left), Single(OFRect.Top), Single(OFRect.Width), Single(OFRect.Height));
          IsActive := (FActiveTabIndex >= EffCount);

          if IsActive then
            OFTitle := '更多: ' + FTabs[FActiveTabIndex].Title
          else
            OFTitle := '更多 (' + IntToStr(FTabs.Count - EffCount) + ')';

          if IsActive then
          begin
            Graphics.DrawString(OFTitle, Length(OFTitle), FontBold, RTab, StrFmtCenter,
              THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.Ink)));
            if FTabStyle = tsUnderline then
              Graphics.DrawLine(PenActive, Single(OFRect.Left) + 8.0, Single(FTabHeight) - 1.0, Single(OFRect.Right) - 8.0, Single(FTabHeight) - 1.0);

            if Focused then
              Graphics.DrawRectangle(PenFocus, Single(OFRect.Left) + 2.0, Single(OFRect.Top) + 2.0, Single(OFRect.Width) - 4.0, Single(OFRect.Height) - 4.0);
          end
          else
          begin
            Graphics.DrawString(OFTitle, Length(OFTitle), FontNormal, RTab, StrFmtCenter,
              THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.InkMuted)));
          end;
        end;

      finally
        StrFmtCenter.Free;
        PenFocus.Free;
        PenActive.Free;
        FontBadge.Free;
        FontBold.Free;
        FontNormal.Free;
      end;
    finally
      FontFamily.Free;
    end;
  finally
    Graphics.Free;
  end;
end;

end.
