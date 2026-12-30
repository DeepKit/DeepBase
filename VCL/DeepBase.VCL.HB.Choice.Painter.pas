{ 1. 复用检查：现有最近邻是 DeepBase/VCL/DeepBase.VCL.HB.VirtualList.Painter.pas:THbVirtualListGdiCache 与 DeepBase/VCL/DeepBase.VCL.HB.Splash.Painter.pas:HbSplashPaintCard（实际读取）。
  2. 不复用理由：ChoiceDeck 的 0-9 多布局（Deck/Row/NumberedList/Inline/VariantStrip）、前提徽章、推荐标签与状态遮罩属于 Choice 专属渲染与命中几何边界，并入 VirtualList/Splash Painter 会造成跨控件耦合；新建同级 Painter 单元以将 DeepBase.VCL.HB.Choice.pas 压回 2000 行红线内。
  3. 落位：DeepBase/VCL/ 既有 Layout 条目（同级 sibling DeepBase.VCL.HB.VirtualList.Painter.pas / Splash.Painter.pas）。 }

unit DeepBase.VCL.HB.Choice.Painter;

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  Winapi.Windows,
  Winapi.GDIPAPI,
  Winapi.GDIPOBJ,
  System.SysUtils,
  System.Types,
  System.UITypes,
  System.Math,
  System.Generics.Collections,
  DeepBase.HB.Core,
  DeepBase.EHAI.Types,
  DeepBase.HB.Semantics.Types,
  DeepBase.HB.Choice.Types,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.RenderInfra,
  DeepBase.VCL.HB.Controls;

type
  THbChoiceLayoutContext = record
    Items: TList<THbChoiceItem>;
    Width: Integer;
    Height: Integer;
    Ppi: Integer;
    HeaderHeight: Integer;
    ItemHeight: Integer;
    ItemSpacing: Integer;
    LayoutMode: THbChoiceLayoutMode;
    State: THbChoiceState;
    Cardinality: TEhaiCardinality;
    HoverIndex: Integer;
    PressedIndex: Integer;
    SelectedIndex: Integer;
    PreviewIndex: Integer;
    Focused: Boolean;
    IsActiveChoiceSurface: Boolean;
    AssumptionsExpanded: Boolean;
    ContextTitle: string;
    StepInfo: string;
    StatusMessage: string;
  end;

function HbChoiceCreateRoundRectPath(const ARect: TGPRectF; ARadius: Single): TGPGraphicsPath;
function HbChoiceHasAnyAssumptions(AItems: TList<THbChoiceItem>): Boolean;
function HbChoiceComputeItemRect(const ACtx: THbChoiceLayoutContext; AIndex: Integer): TRect;
function HbChoiceHitTestIndex(const ACtx: THbChoiceLayoutContext; AX, AY: Integer): Integer;

procedure HbChoicePaintSurface(AGraphics: TGPGraphics; const ATokens: THbTokens;
  const ACtx: THbChoiceLayoutContext);
procedure HbChoicePaintDeckLayout(AGraphics: TGPGraphics; const ATokens: THbTokens;
  const ACtx: THbChoiceLayoutContext; ATopOffset: Integer);
procedure HbChoicePaintRowLayout(AGraphics: TGPGraphics; const ATokens: THbTokens;
  const ACtx: THbChoiceLayoutContext; ATopOffset: Integer);
procedure HbChoicePaintNumberedListLayout(AGraphics: TGPGraphics; const ATokens: THbTokens;
  const ACtx: THbChoiceLayoutContext; ATopOffset: Integer);
procedure HbChoicePaintInlineLayout(AGraphics: TGPGraphics; const ATokens: THbTokens;
  const ACtx: THbChoiceLayoutContext; ATopOffset: Integer);
procedure HbChoicePaintVariantStripLayout(AGraphics: TGPGraphics; const ATokens: THbTokens;
  const ACtx: THbChoiceLayoutContext; ATopOffset: Integer);
procedure HbChoicePaintStatusOverlay(AGraphics: TGPGraphics; const ATokens: THbTokens;
  const ACtx: THbChoiceLayoutContext; ATopOffset: Integer);

implementation

function DipToSingle(ADip: Single; APpi: Integer): Single; inline;
begin
  Result := ADip * (Max(96, APpi) / 96.0);
end;

function DipToPx(ADip: Integer; APpi: Integer): Integer; inline;
begin
  Result := Round(ADip * (Max(96, APpi) / 96.0));
end;

function HbChoiceCreateRoundRectPath(const ARect: TGPRectF; ARadius: Single): TGPGraphicsPath;
var
  D: Single;
begin
  Result := TGPGraphicsPath.Create;
  D := ARadius * 2.0;

  if (D > ARect.Width) or (D > ARect.Height) then
    D := Min(ARect.Width, ARect.Height);

  if D <= 0 then
  begin
    Result.AddRectangle(ARect);
    Exit;
  end;

  Result.AddArc(ARect.X, ARect.Y, D, D, 180, 90);
  Result.AddArc(ARect.X + ARect.Width - D, ARect.Y, D, D, 270, 90);
  Result.AddArc(ARect.X + ARect.Width - D, ARect.Y + ARect.Height - D, D, D, 0, 90);
  Result.AddArc(ARect.X, ARect.Y + ARect.Height - D, D, D, 90, 90);
  Result.CloseFigure;
end;

function HbChoiceHasAnyAssumptions(AItems: TList<THbChoiceItem>): Boolean;
var
  I: Integer;
begin
  Result := False;
  if AItems = nil then Exit;
  for I := 0 to AItems.Count - 1 do
    if AItems[I].HasAssumptions then
      Exit(True);
end;

function HbChoiceComputeItemRect(const ACtx: THbChoiceLayoutContext; AIndex: Integer): TRect;
var
  HdrH, Y, X, ItemW, Col, Row, ColCount, RowH, AccY, J, RowHDeck: Integer;
begin
  if (ACtx.Items = nil) or (AIndex < 0) or (AIndex >= ACtx.Items.Count) then
    Exit(Rect(0, 0, 0, 0));

  HdrH := ACtx.HeaderHeight;
  if ACtx.State = csFreeInput then
    Inc(HdrH, DipToPx(40, ACtx.Ppi));

  case ACtx.LayoutMode of
    clmDeck:
    begin
      AccY := HdrH + DipToPx(6, ACtx.Ppi);
      for J := 0 to AIndex do
      begin
        RowHDeck := ACtx.ItemHeight;
        if (ACtx.Items[J].Description <> '') or ACtx.Items[J].HasAssumptions then
          RowHDeck := Max(ACtx.ItemHeight, DipToPx(52, ACtx.Ppi));
        if ACtx.AssumptionsExpanded and ACtx.Items[J].HasAssumptions then
          RowHDeck := Max(RowHDeck, DipToPx(64, ACtx.Ppi));
        if J = AIndex then
          Exit(Rect(DipToPx(8, ACtx.Ppi), AccY, ACtx.Width - DipToPx(8, ACtx.Ppi), AccY + RowHDeck));
        Inc(AccY, RowHDeck + ACtx.ItemSpacing);
      end;
      Result := Rect(0, 0, 0, 0);
    end;

    clmRow, clmVariantStrip:
    begin
      ColCount := Max(1, (ACtx.Width - DipToPx(16, ACtx.Ppi)) div DipToPx(96, ACtx.Ppi));
      Col := AIndex mod ColCount;
      Row := AIndex div ColCount;
      ItemW := (ACtx.Width - DipToPx(16, ACtx.Ppi) - (ColCount - 1) * ACtx.ItemSpacing) div ColCount;
      RowH := DipToPx(38, ACtx.Ppi);
      if ACtx.AssumptionsExpanded and HbChoiceHasAnyAssumptions(ACtx.Items) then
        RowH := DipToPx(50, ACtx.Ppi);
      X := DipToPx(8, ACtx.Ppi) + Col * (ItemW + ACtx.ItemSpacing);
      Y := HdrH + DipToPx(6, ACtx.Ppi) + Row * (RowH + ACtx.ItemSpacing);
      Result := Rect(X, Y, X + ItemW, Y + RowH);
    end;

    clmNumberedList:
    begin
      RowH := DipToPx(32, ACtx.Ppi);
      if ACtx.AssumptionsExpanded and HbChoiceHasAnyAssumptions(ACtx.Items) then
        RowH := DipToPx(48, ACtx.Ppi);
      Y := HdrH + DipToPx(4, ACtx.Ppi) + AIndex * (RowH + DipToPx(4, ACtx.Ppi));
      Result := Rect(DipToPx(6, ACtx.Ppi), Y, ACtx.Width - DipToPx(6, ACtx.Ppi), Y + RowH);
    end;

    clmInline:
    begin
      ItemW := DipToPx(80, ACtx.Ppi);
      X := DipToPx(6, ACtx.Ppi) + AIndex * (ItemW + DipToPx(6, ACtx.Ppi));
      Y := HdrH + DipToPx(4, ACtx.Ppi);
      Result := Rect(X, Y, X + ItemW, Y + DipToPx(30, ACtx.Ppi));
    end;
  else
    Result := Rect(0, 0, 0, 0);
  end;
end;

function HbChoiceHitTestIndex(const ACtx: THbChoiceLayoutContext; AX, AY: Integer): Integer;
var
  I: Integer;
begin
  Result := -1;
  if ACtx.Items = nil then Exit;
  for I := 0 to ACtx.Items.Count - 1 do
    if PtInRect(HbChoiceComputeItemRect(ACtx, I), Point(AX, AY)) then
      Exit(I);
end;

procedure HbChoicePaintSurface(AGraphics: TGPGraphics; const ATokens: THbTokens;
  const ACtx: THbChoiceLayoutContext);
var
  HdrH: Integer;
  FontFam: TGPFontFamily;
  TitleFont, StepFont: TGPFont;
  TitleR, StepR: TGPRectF;
begin
  HdrH := ACtx.HeaderHeight;
  if HdrH > 0 then
  begin
    FontFam := TGPFontFamily.Create(PWideChar(ATokens.FontFamily));
    try
      TitleFont := TGPFont.Create(FontFam, DipToSingle(ATokens.SizeM, ACtx.Ppi), FontStyleBold, UnitPixel);
      StepFont := TGPFont.Create(FontFam, DipToSingle(ATokens.SizeXS, ACtx.Ppi), FontStyleRegular, UnitPixel);
      try
        if ACtx.ContextTitle <> '' then
        begin
          TitleR := MakeRect(DipToSingle(8, ACtx.Ppi), DipToSingle(4, ACtx.Ppi),
            Single(ACtx.Width) - DipToSingle(80, ACtx.Ppi), DipToSingle(28, ACtx.Ppi));
          AGraphics.DrawString(PWideChar(ACtx.ContextTitle), Length(ACtx.ContextTitle), TitleFont, TitleR,
            THbGdiPlusScratchpad.StringFormatNear, THbGdiPlusScratchpad.SolidBrush(ColorToARGB(ATokens.Ink)));
        end;

        if ACtx.StepInfo <> '' then
        begin
          StepR := MakeRect(Single(ACtx.Width) - DipToSingle(80, ACtx.Ppi), DipToSingle(4, ACtx.Ppi),
            DipToSingle(72, ACtx.Ppi), DipToSingle(28, ACtx.Ppi));
          AGraphics.DrawString(PWideChar(ACtx.StepInfo), Length(ACtx.StepInfo), StepFont, StepR,
            THbGdiPlusScratchpad.StringFormatFar, THbGdiPlusScratchpad.SolidBrush(ColorToARGB(ATokens.InkMuted)));
        end;
      finally
        TitleFont.Free;
        StepFont.Free;
      end;
    finally
      FontFam.Free;
    end;
  end;

  case ACtx.LayoutMode of
    clmDeck:         HbChoicePaintDeckLayout(AGraphics, ATokens, ACtx, HdrH);
    clmRow:          HbChoicePaintRowLayout(AGraphics, ATokens, ACtx, HdrH);
    clmNumberedList: HbChoicePaintNumberedListLayout(AGraphics, ATokens, ACtx, HdrH);
    clmInline:       HbChoicePaintInlineLayout(AGraphics, ATokens, ACtx, HdrH);
    clmVariantStrip: HbChoicePaintVariantStripLayout(AGraphics, ATokens, ACtx, HdrH);
  end;

  if ACtx.State in [csRegenerating, csNoReliableCandidates, csError, csLoading] then
    HbChoicePaintStatusOverlay(AGraphics, ATokens, ACtx, HdrH);
end;

procedure HbChoicePaintDeckLayout(AGraphics: TGPGraphics; const ATokens: THbTokens;
  const ACtx: THbChoiceLayoutContext; ATopOffset: Integer);
var
  I: Integer;
  Item: THbChoiceItem;
  R: TRect;
  ItemBox, BadgeBox, RecBadgeBox, TextRect, TitleR, DescR, KindBox: TGPRectF;
  ItemPath, BadgePath, RecBadgePath, KindPath: TGPGraphicsPath;
  FontFam: TGPFontFamily;
  MainFont, KeyFont, DescFont, BadgeFont: TGPFont;
  FormatLeft: TGPStringFormat;
  KeyStr, RecStr, SubText, AssumptionNote, KindStr: string;
  AccentColor, BorderColor, FillColor, BadgeBgEffective, BadgeTextColor: TAlphaColor;
  RecBgEffective, RecTextColor: TAlphaColor;
  IsItemHover, IsItemPressed, IsItemFocused: Boolean;
  Rad, DimAlphaFactor, TextLeft, TextRight, PadTop, PadGap, InnerH, TitleH, DescH: Single;
  KindRightOffset: Single;
begin
  if ACtx.Items = nil then Exit;
  FontFam := TGPFontFamily.Create(PWideChar(ATokens.FontFamily));
  try
    MainFont := TGPFont.Create(FontFam, DipToSingle(ATokens.SizeS, ACtx.Ppi), FontStyleRegular, UnitPixel);
    KeyFont := TGPFont.Create(FontFam, DipToSingle(ATokens.SizeS, ACtx.Ppi), FontStyleBold, UnitPixel);
    DescFont := TGPFont.Create(FontFam, DipToSingle(ATokens.SizeXS * 0.92, ACtx.Ppi), FontStyleRegular, UnitPixel);
    BadgeFont := TGPFont.Create(FontFam, DipToSingle(ATokens.SizeXS * 0.9, ACtx.Ppi), FontStyleBold, UnitPixel);
    FormatLeft := TGPStringFormat.Create;
    FormatLeft.SetAlignment(StringAlignmentNear);
    FormatLeft.SetLineAlignment(StringAlignmentCenter);
    FormatLeft.SetFormatFlags(StringFormatFlagsNoWrap);
    FormatLeft.SetTrimming(StringTrimmingEllipsisCharacter);
    try
      Rad := DipToSingle(ATokens.RadiusM, ACtx.Ppi);
      if ACtx.State = csRegenerating then
        DimAlphaFactor := 0.45
      else
        DimAlphaFactor := 1.0;

      for I := 0 to ACtx.Items.Count - 1 do
      begin
        Item := ACtx.Items[I];
        R := HbChoiceComputeItemRect(ACtx, I);
        ItemBox := MakeRect(Single(R.Left), Single(R.Top), Single(R.Width), Single(R.Height));

        IsItemHover := (ACtx.HoverIndex = I) and (ACtx.State = csReady);
        IsItemPressed := (ACtx.PressedIndex = I) and (ACtx.State = csReady);
        IsItemFocused := (ACtx.SelectedIndex = I) and ACtx.Focused and ACtx.IsActiveChoiceSurface;

        case Item.Kind of
          ckOption:
          begin
            AccentColor := ATokens.ChoiceOption;
            BorderColor := ATokens.Border;
            if Item.IsRecommended then
              BorderColor := ATokens.ChoiceRecommended;
            if Item.IsSelected then
              BorderColor := ATokens.Primary;
          end;
          ckRegenerate:
          begin
            AccentColor := ATokens.ChoiceRegenerate;
            BorderColor := ATokens.ChoiceRegenerate;
          end;
          ckInput:
          begin
            AccentColor := ATokens.ChoiceInput;
            BorderColor := ATokens.ChoiceInput;
          end;
          ckBack:
          begin
            AccentColor := ATokens.ChoiceBack;
            BorderColor := ATokens.ChoiceBack;
          end;
        else
          AccentColor := ATokens.ChoiceOption;
          BorderColor := ATokens.Border;
        end;

        if not Item.Enabled then
        begin
          FillColor := ColorToARGB(ATokens.Sunken, Round(160 * DimAlphaFactor));
          BorderColor := ColorToARGB(ATokens.Border, Round(100 * DimAlphaFactor));
        end
        else if IsItemPressed then
          FillColor := ColorToARGB(AccentColor, Round(60 * DimAlphaFactor))
        else if IsItemHover then
          FillColor := ColorToARGB(AccentColor, Round(35 * DimAlphaFactor))
        else if Item.IsSelected and (Item.Kind = ckOption) then
          FillColor := ColorToARGB(AccentColor, Round(25 * DimAlphaFactor))
        else
          FillColor := ColorToARGB(ATokens.Surface, Round(255 * DimAlphaFactor));

        ItemPath := HbChoiceCreateRoundRectPath(ItemBox, Rad);
        try
          AGraphics.FillPath(THbGdiPlusScratchpad.SolidBrush(FillColor), ItemPath);
          if IsItemFocused then
            AGraphics.DrawPath(THbGdiPlusScratchpad.Pen(ColorToARGB(ATokens.FocusRing), 2.0), ItemPath)
          else if Item.IsSelected and (Item.Kind = ckOption) then
            AGraphics.DrawPath(THbGdiPlusScratchpad.Pen(ColorToARGB(ATokens.Primary, Round(220 * DimAlphaFactor)), 2.0), ItemPath)
          else
            AGraphics.DrawPath(THbGdiPlusScratchpad.Pen(ColorToARGB(BorderColor, Round(180 * DimAlphaFactor)), 1.0), ItemPath);
        finally
          ItemPath.Free;
        end;

        BadgeBgEffective := BlendAlphaColor(ATokens.Surface, AccentColor, 35.0 / 255.0);
        BadgeTextColor := HbEnsureContrastColor(AccentColor, BadgeBgEffective, ATokens.Ink, 4.5);

        BadgeBox := MakeRect(ItemBox.X + DipToSingle(8, ACtx.Ppi),
                             ItemBox.Y + (ItemBox.Height - DipToSingle(26, ACtx.Ppi)) * 0.5,
                             DipToSingle(28, ACtx.Ppi), DipToSingle(26, ACtx.Ppi));
        BadgePath := HbChoiceCreateRoundRectPath(BadgeBox, DipToSingle(ATokens.RadiusS, ACtx.Ppi));
        try
          if (ACtx.Cardinality = ecMultiple) and (Item.Kind = ckOption) and Item.IsSelected then
          begin
            AGraphics.FillPath(THbGdiPlusScratchpad.SolidBrush(ColorToARGB(AccentColor, Round(220 * DimAlphaFactor))), BadgePath);
            KeyStr := '✓ ' + IntToStr(Item.Key);
            AGraphics.DrawString(PWideChar(KeyStr), Length(KeyStr), KeyFont, BadgeBox,
              THbGdiPlusScratchpad.StringFormatCenter,
              THbGdiPlusScratchpad.SolidBrush(ColorToARGB(ATokens.Surface, Round(255 * DimAlphaFactor))));
          end
          else
          begin
            AGraphics.FillPath(THbGdiPlusScratchpad.SolidBrush(ColorToARGB(AccentColor, Round(35 * DimAlphaFactor))), BadgePath);
            AGraphics.DrawPath(THbGdiPlusScratchpad.Pen(ColorToARGB(BorderColor, Round(160 * DimAlphaFactor)), 1.0), BadgePath);
            KeyStr := IntToStr(Item.Key);
            AGraphics.DrawString(PWideChar(KeyStr), Length(KeyStr), KeyFont, BadgeBox,
              THbGdiPlusScratchpad.StringFormatCenter,
              THbGdiPlusScratchpad.SolidBrush(ColorToARGB(BadgeTextColor, Round(255 * DimAlphaFactor))));
          end;
        finally
          BadgePath.Free;
        end;

        TextLeft := ItemBox.X + DipToSingle(46, ACtx.Ppi);
        TextRight := ItemBox.Width - DipToSingle(56, ACtx.Ppi);
        if Item.IsRecommended then
          TextRight := TextRight - DipToSingle(58, ACtx.Ppi);
        if Item.ContentKind <> hckUnspecified then
          TextRight := TextRight - DipToSingle(58, ACtx.Ppi);
        if TextRight < DipToSingle(60, ACtx.Ppi) then
          TextRight := DipToSingle(60, ACtx.Ppi);

        SubText := Item.FormatDisplaySubText;
        if Item.HasAssumptions then
        begin
          if ACtx.AssumptionsExpanded then
            AssumptionNote := '前提: ' + Item.FormatAssumptionsSummary
          else
            AssumptionNote := Format('前提(%d)', [Length(Item.Assumptions)]);
          if SubText <> '' then
            SubText := SubText + ' · ' + AssumptionNote
          else
            SubText := AssumptionNote;
        end;
        TextRect := MakeRect(TextLeft, ItemBox.Y + DipToSingle(4, ACtx.Ppi),
          TextRight, ItemBox.Height - DipToSingle(8, ACtx.Ppi));
        if SubText <> '' then
        begin
          PadTop := DipToSingle(5.0, ACtx.Ppi);
          PadGap := DipToSingle(3.0, ACtx.Ppi);
          InnerH := Max(DipToSingle(26.0, ACtx.Ppi), ItemBox.Height - PadTop * 2.0);
          TitleH := (InnerH - PadGap) * 0.50;
          DescH := InnerH - PadGap - TitleH;
          TitleR := MakeRect(TextLeft, ItemBox.Y + PadTop, TextRight, TitleH);
          DescR := MakeRect(TextLeft, ItemBox.Y + PadTop + TitleH + PadGap, TextRight, DescH);

          AGraphics.DrawString(PWideChar(Item.Text), Length(Item.Text), MainFont, TitleR, FormatLeft,
            THbGdiPlusScratchpad.SolidBrush(ColorToARGB(ATokens.Ink, Round(255 * DimAlphaFactor))));
          AGraphics.DrawString(PWideChar(SubText), Length(SubText), DescFont, DescR, FormatLeft,
            THbGdiPlusScratchpad.SolidBrush(ColorToARGB(ATokens.InkMuted, Round(255 * DimAlphaFactor))));
        end
        else
          AGraphics.DrawString(PWideChar(Item.Text), Length(Item.Text), MainFont, TextRect, FormatLeft,
            THbGdiPlusScratchpad.SolidBrush(ColorToARGB(ATokens.Ink, Round(255 * DimAlphaFactor))));

        if Item.ContentKind <> hckUnspecified then
        begin
          KindRightOffset := DipToSingle(54, ACtx.Ppi);
          if Item.IsRecommended then
            KindRightOffset := KindRightOffset + DipToSingle(54, ACtx.Ppi);
          KindBox := MakeRect(ItemBox.X + ItemBox.Width - KindRightOffset,
            ItemBox.Y + (ItemBox.Height - DipToSingle(20, ACtx.Ppi)) * 0.5,
            DipToSingle(48, ACtx.Ppi), DipToSingle(20, ACtx.Ppi));
          KindPath := HbChoiceCreateRoundRectPath(KindBox, DipToSingle(ATokens.RadiusS, ACtx.Ppi));
          try
            AGraphics.FillPath(THbGdiPlusScratchpad.SolidBrush(ColorToARGB(ATokens.Primary, Round(24 * DimAlphaFactor))), KindPath);
            AGraphics.DrawPath(THbGdiPlusScratchpad.Pen(ColorToARGB(ATokens.Primary, Round(120 * DimAlphaFactor)), 1.0), KindPath);
            KindStr := HbContentKindToLabel(Item.ContentKind);
            AGraphics.DrawString(PWideChar(KindStr), Length(KindStr), BadgeFont, KindBox,
              THbGdiPlusScratchpad.StringFormatCenter,
              THbGdiPlusScratchpad.SolidBrush(ColorToARGB(ATokens.Ink, Round(255 * DimAlphaFactor))));
          finally
            KindPath.Free;
          end;
        end;

        if Item.IsRecommended then
        begin
          RecBadgeBox := MakeRect(ItemBox.X + ItemBox.Width - DipToSingle(66, ACtx.Ppi),
                                  ItemBox.Y + (ItemBox.Height - DipToSingle(20, ACtx.Ppi)) * 0.5,
                                  DipToSingle(58, ACtx.Ppi), DipToSingle(20, ACtx.Ppi));
          RecBadgePath := HbChoiceCreateRoundRectPath(RecBadgeBox, DipToSingle(ATokens.RadiusS, ACtx.Ppi));
          try
            AGraphics.FillPath(THbGdiPlusScratchpad.SolidBrush(ColorToARGB(ATokens.ChoiceRecommended, Round(30 * DimAlphaFactor))), RecBadgePath);
            AGraphics.DrawPath(THbGdiPlusScratchpad.Pen(ColorToARGB(ATokens.ChoiceRecommended, Round(160 * DimAlphaFactor)), 1.0), RecBadgePath);
            RecStr := HbUiTr('hb.choice.rec', '推荐');
            RecBgEffective := BlendAlphaColor(ATokens.Surface, ATokens.ChoiceRecommended, 30.0 / 255.0);
            RecTextColor := HbEnsureContrastColor(ATokens.ChoiceRecommended, RecBgEffective, ATokens.Ink, 4.5);
            AGraphics.DrawString(PWideChar(RecStr), Length(RecStr), BadgeFont, RecBadgeBox,
              THbGdiPlusScratchpad.StringFormatCenter,
              THbGdiPlusScratchpad.SolidBrush(ColorToARGB(RecTextColor, Round(255 * DimAlphaFactor))));
          finally
            RecBadgePath.Free;
          end;
        end;
      end;
    finally
      FormatLeft.Free;
      MainFont.Free;
      KeyFont.Free;
      DescFont.Free;
      BadgeFont.Free;
    end;
  finally
    FontFam.Free;
  end;
end;

procedure HbChoicePaintRowLayout(AGraphics: TGPGraphics; const ATokens: THbTokens;
  const ACtx: THbChoiceLayoutContext; ATopOffset: Integer);
var
  I: Integer;
  Item: THbChoiceItem;
  R: TRect;
  ItemBox: TGPRectF;
  ItemPath: TGPGraphicsPath;
  FontFam: TGPFontFamily;
  MainFont: TGPFont;
  LabelStr: string;
  AccentColor, BorderColor, FillColor: TAlphaColor;
  IsItemHover, IsItemFocused: Boolean;
begin
  if ACtx.Items = nil then Exit;
  FontFam := TGPFontFamily.Create(PWideChar(ATokens.FontFamily));
  try
    MainFont := TGPFont.Create(FontFam, DipToSingle(ATokens.SizeS, ACtx.Ppi), FontStyleBold, UnitPixel);
    try
      for I := 0 to ACtx.Items.Count - 1 do
      begin
        Item := ACtx.Items[I];
        R := HbChoiceComputeItemRect(ACtx, I);
        ItemBox := MakeRect(Single(R.Left), Single(R.Top), Single(R.Width), Single(R.Height));

        IsItemHover := (ACtx.HoverIndex = I) and (ACtx.State = csReady);
        IsItemFocused := (ACtx.SelectedIndex = I) and ACtx.Focused and ACtx.IsActiveChoiceSurface;

        case Item.Kind of
          ckRegenerate: AccentColor := ATokens.ChoiceRegenerate;
          ckInput:      AccentColor := ATokens.ChoiceInput;
          ckBack:       AccentColor := ATokens.ChoiceBack;
        else
          if Item.IsRecommended then
            AccentColor := ATokens.ChoiceRecommended
          else
            AccentColor := ATokens.ChoiceOption;
        end;

        BorderColor := AccentColor;
        if IsItemHover then
          FillColor := ColorToARGB(AccentColor, 40)
        else if Item.IsSelected and (Item.Kind = ckOption) then
          FillColor := ColorToARGB(AccentColor, 60)
        else
          FillColor := ATokens.Surface;

        ItemPath := HbChoiceCreateRoundRectPath(ItemBox, DipToSingle(ATokens.RadiusS, ACtx.Ppi));
        try
          AGraphics.FillPath(THbGdiPlusScratchpad.SolidBrush(FillColor), ItemPath);
          if IsItemFocused then
            AGraphics.DrawPath(THbGdiPlusScratchpad.Pen(ColorToARGB(ATokens.FocusRing), 2.0), ItemPath)
          else
            AGraphics.DrawPath(THbGdiPlusScratchpad.Pen(ColorToARGB(BorderColor, 180), 1.0), ItemPath);
          if (ACtx.Cardinality = ecMultiple) and (Item.Kind = ckOption) and Item.IsSelected then
            LabelStr := '✓ ' + IntToStr(Item.Key) + ' ' + Item.Text
          else
            LabelStr := IntToStr(Item.Key) + ' ' + Item.Text;
          if Item.ContentKind <> hckUnspecified then
            LabelStr := '[' + HbContentKindToLabel(Item.ContentKind) + '] ' + LabelStr;
          if Item.HasAssumptions then
          begin
            if ACtx.AssumptionsExpanded then
              LabelStr := LabelStr + ' · 前提: ' + Item.FormatAssumptionsSummary
            else
              LabelStr := LabelStr + Format(' · 前提(%d)', [Length(Item.Assumptions)]);
          end;
          AGraphics.DrawString(PWideChar(LabelStr), Length(LabelStr), MainFont, ItemBox,
            THbGdiPlusScratchpad.StringFormatCenter,
            THbGdiPlusScratchpad.SolidBrush(ColorToARGB(ATokens.Ink)));
        finally
          ItemPath.Free;
        end;
      end;
    finally
      MainFont.Free;
    end;
  finally
    FontFam.Free;
  end;
end;

procedure HbChoicePaintVariantStripLayout(AGraphics: TGPGraphics; const ATokens: THbTokens;
  const ACtx: THbChoiceLayoutContext; ATopOffset: Integer);
var
  PreviewCtx: THbChoiceLayoutContext;
begin
  PreviewCtx := ACtx;
  if PreviewCtx.PreviewIndex >= 0 then
    PreviewCtx.HoverIndex := PreviewCtx.PreviewIndex;
  HbChoicePaintRowLayout(AGraphics, ATokens, PreviewCtx, ATopOffset);
end;

procedure HbChoicePaintNumberedListLayout(AGraphics: TGPGraphics; const ATokens: THbTokens;
  const ACtx: THbChoiceLayoutContext; ATopOffset: Integer);
var
  I: Integer;
  Item: THbChoiceItem;
  R: TRect;
  ItemBox, TextR, KeyR, TitleR, SubR: TGPRectF;
  FontFam: TGPFontFamily;
  MainFont, KeyFont: TGPFont;
  LabelStr, DisplayTitle, AssumptionLine: string;
begin
  if ACtx.Items = nil then Exit;
  FontFam := TGPFontFamily.Create(PWideChar(ATokens.FontFamily));
  try
    MainFont := TGPFont.Create(FontFam, DipToSingle(ATokens.SizeS, ACtx.Ppi), FontStyleRegular, UnitPixel);
    KeyFont := TGPFont.Create(FontFam, DipToSingle(ATokens.SizeS, ACtx.Ppi), FontStyleBold, UnitPixel);
    try
      for I := 0 to ACtx.Items.Count - 1 do
      begin
        Item := ACtx.Items[I];
        R := HbChoiceComputeItemRect(ACtx, I);
        ItemBox := MakeRect(Single(R.Left), Single(R.Top), Single(R.Width), Single(R.Height));

        if (ACtx.HoverIndex = I) or (ACtx.SelectedIndex = I) then
          AGraphics.FillRectangle(THbGdiPlusScratchpad.SolidBrush(ColorToARGB(ATokens.Primary, 30)), ItemBox);

        KeyR := MakeRect(ItemBox.X, ItemBox.Y, DipToSingle(32, ACtx.Ppi), ItemBox.Height);
        if (ACtx.Cardinality = ecMultiple) and (Item.Kind = ckOption) and Item.IsSelected then
          LabelStr := '✓' + IntToStr(Item.Key) + '.'
        else
          LabelStr := IntToStr(Item.Key) + '.';

        AGraphics.DrawString(PWideChar(LabelStr), Length(LabelStr), KeyFont, KeyR,
          THbGdiPlusScratchpad.StringFormatCenter,
          THbGdiPlusScratchpad.SolidBrush(ColorToARGB(ATokens.Primary)));

        DisplayTitle := Item.Text;
        if Item.ContentKind <> hckUnspecified then
          DisplayTitle := '[' + HbContentKindToLabel(Item.ContentKind) + '] ' + DisplayTitle;
        if Item.HasAssumptions then
        begin
          if ACtx.AssumptionsExpanded then
            AssumptionLine := '前提: ' + Item.FormatAssumptionsSummary
          else
            AssumptionLine := Format('前提(%d)', [Length(Item.Assumptions)]);
          TitleR := MakeRect(ItemBox.X + DipToSingle(36, ACtx.Ppi), ItemBox.Y + DipToSingle(2, ACtx.Ppi),
            ItemBox.Width - DipToSingle(40, ACtx.Ppi), (ItemBox.Height - DipToSingle(4, ACtx.Ppi)) * 0.54);
          SubR := MakeRect(ItemBox.X + DipToSingle(36, ACtx.Ppi), TitleR.Y + TitleR.Height,
            ItemBox.Width - DipToSingle(40, ACtx.Ppi), (ItemBox.Height - DipToSingle(4, ACtx.Ppi)) * 0.46);
          AGraphics.DrawString(PWideChar(DisplayTitle), Length(DisplayTitle), MainFont, TitleR,
            THbGdiPlusScratchpad.StringFormatNear, THbGdiPlusScratchpad.SolidBrush(ColorToARGB(ATokens.Ink)));
          AGraphics.DrawString(PWideChar(AssumptionLine), Length(AssumptionLine), MainFont, SubR,
            THbGdiPlusScratchpad.StringFormatNear, THbGdiPlusScratchpad.SolidBrush(ColorToARGB(ATokens.InkMuted)));
        end
        else
        begin
          TextR := MakeRect(ItemBox.X + DipToSingle(36, ACtx.Ppi), ItemBox.Y,
            ItemBox.Width - DipToSingle(40, ACtx.Ppi), ItemBox.Height);
          AGraphics.DrawString(PWideChar(DisplayTitle), Length(DisplayTitle), MainFont, TextR,
            THbGdiPlusScratchpad.StringFormatNear, THbGdiPlusScratchpad.SolidBrush(ColorToARGB(ATokens.Ink)));
        end;
      end;
    finally
      MainFont.Free;
      KeyFont.Free;
    end;
  finally
    FontFam.Free;
  end;
end;

procedure HbChoicePaintInlineLayout(AGraphics: TGPGraphics; const ATokens: THbTokens;
  const ACtx: THbChoiceLayoutContext; ATopOffset: Integer);
var
  I: Integer;
  Item: THbChoiceItem;
  R: TRect;
  ItemBox: TGPRectF;
  ItemPath: TGPGraphicsPath;
  FontFam: TGPFontFamily;
  MainFont: TGPFont;
  LabelStr: string;
begin
  if ACtx.Items = nil then Exit;
  FontFam := TGPFontFamily.Create(PWideChar(ATokens.FontFamily));
  try
    MainFont := TGPFont.Create(FontFam, DipToSingle(ATokens.SizeS, ACtx.Ppi), FontStyleBold, UnitPixel);
    try
      for I := 0 to ACtx.Items.Count - 1 do
      begin
        Item := ACtx.Items[I];
        R := HbChoiceComputeItemRect(ACtx, I);
        ItemBox := MakeRect(Single(R.Left), Single(R.Top), Single(R.Width), Single(R.Height));

        ItemPath := HbChoiceCreateRoundRectPath(ItemBox, DipToSingle(ATokens.RadiusS, ACtx.Ppi));
        try
          if (ACtx.HoverIndex = I) or (ACtx.SelectedIndex = I) or (Item.IsSelected and (Item.Kind = ckOption)) then
            AGraphics.FillPath(THbGdiPlusScratchpad.SolidBrush(ColorToARGB(ATokens.ChoiceOption, 40)), ItemPath)
          else
            AGraphics.FillPath(THbGdiPlusScratchpad.SolidBrush(ATokens.Surface), ItemPath);

          AGraphics.DrawPath(THbGdiPlusScratchpad.Pen(ColorToARGB(ATokens.ChoiceOption, 160), 1.0), ItemPath);

          if (ACtx.Cardinality = ecMultiple) and (Item.Kind = ckOption) and Item.IsSelected then
            LabelStr := '✓' + IntToStr(Item.Key) + ':' + Item.Text
          else
            LabelStr := IntToStr(Item.Key) + ':' + Item.Text;
          if Item.ContentKind <> hckUnspecified then
            LabelStr := '[' + HbContentKindToLabel(Item.ContentKind) + '] ' + LabelStr;

          AGraphics.DrawString(PWideChar(LabelStr), Length(LabelStr), MainFont, ItemBox,
            THbGdiPlusScratchpad.StringFormatCenter,
            THbGdiPlusScratchpad.SolidBrush(ColorToARGB(ATokens.Ink)));
        finally
          ItemPath.Free;
        end;
      end;
    finally
      MainFont.Free;
    end;
  finally
    FontFam.Free;
  end;
end;

procedure HbChoicePaintStatusOverlay(AGraphics: TGPGraphics; const ATokens: THbTokens;
  const ACtx: THbChoiceLayoutContext; ATopOffset: Integer);
var
  BoxR: TGPRectF;
  BoxPath: TGPGraphicsPath;
  FontFam: TGPFontFamily;
  FontMsg: TGPFont;
  DisplayMsg: string;
begin
  if ACtx.StatusMessage <> '' then
    DisplayMsg := ACtx.StatusMessage
  else if ACtx.State = csRegenerating then
    DisplayMsg := '正在换一组候选...'
  else if ACtx.State = csNoReliableCandidates then
    DisplayMsg := '当前信息不足，暂无可靠建议。'
  else if ACtx.State = csError then
    DisplayMsg := '加载失败，请重试。'
  else
    DisplayMsg := '处理中...';

  BoxR := MakeRect(DipToSingle(16, ACtx.Ppi), Single(ACtx.Height - DipToSingle(42, ACtx.Ppi)),
    Single(ACtx.Width - DipToSingle(32, ACtx.Ppi)), DipToSingle(34, ACtx.Ppi));
  BoxPath := HbChoiceCreateRoundRectPath(BoxR, DipToSingle(ATokens.RadiusM, ACtx.Ppi));
  try
    AGraphics.FillPath(THbGdiPlusScratchpad.SolidBrush(ColorToARGB(ATokens.SurfaceAlt, 240)), BoxPath);
  finally
    BoxPath.Free;
  end;

  FontFam := TGPFontFamily.Create(PWideChar(ATokens.FontFamily));
  try
    FontMsg := TGPFont.Create(FontFam, ATokens.SizeS, FontStyleBold, UnitPoint);
    try
      AGraphics.DrawString(PWideChar(DisplayMsg), Length(DisplayMsg), FontMsg, BoxR,
        THbGdiPlusScratchpad.StringFormatCenter,
        THbGdiPlusScratchpad.SolidBrush(ColorToARGB(ATokens.Primary)));
    finally
      FontMsg.Free;
    end;
  finally
    FontFam.Free;
  end;
end;

end.
