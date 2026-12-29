{ ============================================================================
  DeepBase.VCL.HB.VirtualList.Painter - GDI Resource Cache, Row/Scrollbar
  Geometry, Status Shape & Multi-Pass Painter, Filter/Staging Validation, and
  State Persistence Helpers for THbVirtualList.

  Belongs to: DeepBaseVCL (sibling unit of DeepBase.VCL.HB.VirtualList).
  Extracted verbatim to keep DeepBase.VCL.HB.VirtualList.pas below 2,000 lines.
  ============================================================================ }

unit DeepBase.VCL.HB.VirtualList.Painter;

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
  Vcl.Controls,
  Vcl.Graphics,
  DeepBase.HB.Core,
  DeepBase.HB.VirtualList.Types,
  DeepBase.HB.Selection.Types,
  DeepBase.HB.DataState.Types,
  DeepBase.HB.State.Storage,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.RenderInfra,
  DeepBase.VCL.HB.Controls;

type
  THbVirtualListGdiCache = record
    HFontNorm: HFONT;
    HFontBold: HFONT;
    HFontSmall: HFONT;
    HFontSmallBold: HFONT;
    HBrSurface: HBRUSH;
    HBrRowAlt: HBRUSH;
    HBrSoft: HBRUSH;
    HPnBorder: HPEN;
    HPnPrimary: HPEN;
    HPnFocus: HPEN;
    HPnWhite: HPEN;
    HBrTone: array[THbBadgeTone] of HBRUSH;
    HPnTone: array[THbBadgeTone] of HPEN;
    GdiPPI: Integer;
    GdiTokenRevision: Int64;
    procedure Init;
    procedure Release;
    procedure Ensure(ACurrentPPI: Integer);
  end;

  THbVisRow = record
    Idx: Integer;
    ItemIdx: Integer;
    RowRect: TRect;
    CheckRect: TRect;
    ShapeRect: TRect;
    TextRect: TRect;
    ActionsRect: TRect;
    StatusTone: THbBadgeTone;
    StatusShape: THbStatusShape;
    IsSel: Boolean;
    IsFoc: Boolean;
    Title: string;
    StatusText: string;
    SummaryLine1: string;
    Tags: TArray<string>;
    EffectiveActions: TArray<THbVirtualListAction>;
    ActionSlotRects: TArray<TRect>;
  end;

  THbVirtualListDrawRowSlotCallback = procedure(AItemIdx: Integer;
    const ARowRect: TRect; AIsSel, AIsFoc: Boolean) of object;

function HbVirtualListItemMatchesFilter(const AItem: THbVirtualListItem;
  const ASearchFilterLower: string): Boolean;
procedure HbVirtualListValidateStaging(const AStaging: TList<THbVirtualListItem>);
function HbVirtualListGetScrollbarGeometry(ACtrlWidth, ACtrlHeight, ATopOffset,
  ATotalCount, ARowHeight, AScrollOffset, APpi: Integer;
  out ATrackRect, AThumbRect: TRect; out AMaxOffset: Integer): Boolean;
procedure HbVirtualListComputeRowGeometry(ACtrlWidth, ARowHeight, APpi, ATopY: Integer;
  AHasShape: Boolean; const AActions: TArray<THbVirtualListAction>;
  AHasScrollbar: Boolean; ADC: HDC; AHandle: HWND; var ACache: THbVirtualListGdiCache;
  out ARowRect, ACheckRect, AShapeRect, ATextRect, AActionsRect: TRect;
  out ASlotRects: TArray<TRect>);
procedure HbVirtualListDrawStatusShapeDC(DC: HDC; APpi: Integer;
  var ACache: THbVirtualListGdiCache; AShape: THbStatusShape;
  ATone: THbBadgeTone; const ARect: TRect);
procedure HbVirtualListPaintEmptyState(DC: HDC; ACtrlWidth, ATopOffset, APpi: Integer;
  const ACache: THbVirtualListGdiCache; const ADataState: THbDataState;
  out AEmptyTitleRect, AEmptyHintRect, AEmptyActionRect: TRect);
procedure HbVirtualListPaintRows(DC: HDC; ACtrlWidth, ACtrlHeight, ATopOffset,
  ARowHeight, APpi: Integer; ADensity: THbListDensity;
  const ACache: THbVirtualListGdiCache; const AVisRows: array of THbVisRow;
  AVisCount: Integer; AHasCheckedItems, AIsCtrlFocused, AHasScrollbar: Boolean;
  const AThumbR: TRect; AScrollDragging, AScrollHovered: Boolean;
  AOnDrawRowSlot: THbVirtualListDrawRowSlotCallback);
procedure HbVirtualListSaveState(AManager: THbDisplayStateManager; const AListId: string;
  AScrollOffset: Integer; ADensity: THbListDensity);
procedure HbVirtualListLoadState(AManager: THbDisplayStateManager; const AListId: string;
  out AHasScroll: Boolean; out AScrollOffset: Integer;
  out AHasDensity: Boolean; out ADensity: THbListDensity);

implementation

function ScalePxForPpi(AValue: Single; APpi: Integer): Integer; inline;
begin
  Result := THbTheme.GetScaledPixels(AValue, Max(96, APpi));
end;

{ THbVirtualListGdiCache }

procedure THbVirtualListGdiCache.Init;
var
  T: THbBadgeTone;
begin
  HFontNorm := 0;
  HFontBold := 0;
  HFontSmall := 0;
  HFontSmallBold := 0;
  HBrSurface := 0;
  HBrRowAlt := 0;
  HBrSoft := 0;
  HPnBorder := 0;
  HPnPrimary := 0;
  HPnFocus := 0;
  HPnWhite := 0;
  for T := Low(THbBadgeTone) to High(THbBadgeTone) do
  begin
    HBrTone[T] := 0;
    HPnTone[T] := 0;
  end;
  GdiPPI := 0;
  GdiTokenRevision := 0;
end;

procedure THbVirtualListGdiCache.Release;
var
  T: THbBadgeTone;
begin
  if HFontNorm <> 0 then begin DeleteObject(HFontNorm); HFontNorm := 0; end;
  if HFontBold <> 0 then begin DeleteObject(HFontBold); HFontBold := 0; end;
  if HFontSmall <> 0 then begin DeleteObject(HFontSmall); HFontSmall := 0; end;
  if HFontSmallBold <> 0 then begin DeleteObject(HFontSmallBold); HFontSmallBold := 0; end;
  if HBrSurface <> 0 then begin DeleteObject(HBrSurface); HBrSurface := 0; end;
  if HBrRowAlt <> 0 then begin DeleteObject(HBrRowAlt); HBrRowAlt := 0; end;
  if HBrSoft <> 0 then begin DeleteObject(HBrSoft); HBrSoft := 0; end;
  if HPnBorder <> 0 then begin DeleteObject(HPnBorder); HPnBorder := 0; end;
  if HPnPrimary <> 0 then begin DeleteObject(HPnPrimary); HPnPrimary := 0; end;
  if HPnFocus <> 0 then begin DeleteObject(HPnFocus); HPnFocus := 0; end;
  if HPnWhite <> 0 then begin DeleteObject(HPnWhite); HPnWhite := 0; end;
  for T := Low(THbBadgeTone) to High(THbBadgeTone) do
  begin
    if HBrTone[T] <> 0 then begin DeleteObject(HBrTone[T]); HBrTone[T] := 0; end;
    if HPnTone[T] <> 0 then begin DeleteObject(HPnTone[T]); HPnTone[T] := 0; end;
  end;
  GdiTokenRevision := 0;
end;

procedure THbVirtualListGdiCache.Ensure(ACurrentPPI: Integer);
var
  LF: TLogFontW;
  Tokens: THbTokens;
  T: THbBadgeTone;
  ToneColor: COLORREF;
  Revision: Int64;
  I, FaceLen, LPpi: Integer;
begin
  LPpi := Max(96, ACurrentPPI);
  Revision := THbTheme.TokenRevision;
  if (HFontNorm <> 0) and (GdiTokenRevision = Revision) and (GdiPPI = LPpi) then
    Exit;
  Release;
  Tokens := THbTheme.Tokens;
  GdiPPI := LPpi;
  GdiTokenRevision := Revision;

  LF := Default(TLogFontW);
  LF.lfCharSet := DEFAULT_CHARSET;
  LF.lfHeight := -MulDiv(9, GdiPPI, 72);
  LF.lfWeight := FW_NORMAL;
  FaceLen := Min(Length(Tokens.FontFamily), 31);
  for I := 1 to FaceLen do
    LF.lfFaceName[I - 1] := Tokens.FontFamily[I];
  HFontNorm := CreateFontIndirectW(LF);

  LF.lfWeight := FW_BOLD;
  HFontBold := CreateFontIndirectW(LF);

  LF.lfHeight := -MulDiv(8, GdiPPI, 72);
  LF.lfWeight := FW_NORMAL;
  HFontSmall := CreateFontIndirectW(LF);

  LF.lfWeight := FW_BOLD;
  HFontSmallBold := CreateFontIndirectW(LF);

  HBrSurface := CreateSolidBrush(ColorToRGB(AlphaColorToColor(Tokens.Surface)));
  HBrRowAlt := CreateSolidBrush(ColorToRGB(AlphaColorToColor(Tokens.SurfaceAlt)));
  HBrSoft := CreateSolidBrush(ColorToRGB(AlphaColorToColor(Tokens.Soft)));
  HPnBorder := CreatePen(PS_SOLID, 1, ColorToRGB(AlphaColorToColor(Tokens.Border)));
  HPnPrimary := CreatePen(PS_SOLID, 1, ColorToRGB(AlphaColorToColor(Tokens.Primary)));
  HPnFocus := CreatePen(PS_SOLID, 2, ColorToRGB(AlphaColorToColor(Tokens.FocusRing)));
  HPnWhite := CreatePen(PS_SOLID, 2, RGB(255, 255, 255));

  for T := Low(THbBadgeTone) to High(THbBadgeTone) do
  begin
    case T of
      btBrand, btChange: ToneColor := ColorToRGB(AlphaColorToColor(Tokens.Primary));
      btSuccess:         ToneColor := ColorToRGB(AlphaColorToColor(Tokens.Success));
      btWarning, btUnresolved: ToneColor := ColorToRGB(AlphaColorToColor(Tokens.Warning));
      btDanger:          ToneColor := ColorToRGB(AlphaColorToColor(Tokens.Danger));
      btNotice:          ToneColor := ColorToRGB(AlphaColorToColor(Tokens.Info));
    else
      ToneColor := ColorToRGB(AlphaColorToColor(Tokens.InkMuted));
    end;
    HBrTone[T] := CreateSolidBrush(ToneColor);
    HPnTone[T] := CreatePen(PS_SOLID, 1, ToneColor);
  end;
end;

function HbVirtualListItemMatchesFilter(const AItem: THbVirtualListItem;
  const ASearchFilterLower: string): Boolean;
begin
  if ASearchFilterLower = '' then
    Exit(True);
  Result := (Pos(ASearchFilterLower, LowerCase(AItem.Title)) > 0) or
            (Pos(ASearchFilterLower, LowerCase(AItem.SummaryLine1)) > 0) or
            (Pos(ASearchFilterLower, LowerCase(AItem.GroupTitle)) > 0);
end;

procedure HbVirtualListValidateStaging(const AStaging: TList<THbVirtualListItem>);
var
  I: Integer;
  Seen: TDictionary<string, Integer>;
  It: THbVirtualListItem;
begin
  if AStaging = nil then
    raise EHbVirtualListReplaceException.Create(
      'THbVirtualList: replacement transaction has no staged items.');
  Seen := TDictionary<string, Integer>.Create;
  try
    for I := 0 to AStaging.Count - 1 do
    begin
      It := AStaging[I];
      if Trim(It.Id) = '' then
        raise EHbVirtualListReplaceException.CreateFmt(
          'THbVirtualList: staged item %d has an empty Id. Item.Id is the stable identity that ' +
          'selection, focus and scroll state migrate by; an item without one cannot take part ' +
          'in a bulk replacement.', [I]);
      if Seen.ContainsKey(It.Id) then
        raise EHbVirtualListReplaceException.CreateFmt(
          'THbVirtualList: staged item %d repeats Id [%s] (first seen at staged index %d). ' +
          'Ids must be unique within one replacement.', [I, It.Id, Seen[It.Id]]);
      Seen.Add(It.Id, I);
    end;
  finally
    Seen.Free;
  end;
end;

function HbVirtualListGetScrollbarGeometry(ACtrlWidth, ACtrlHeight, ATopOffset,
  ATotalCount, ARowHeight, AScrollOffset, APpi: Integer;
  out ATrackRect, AThumbRect: TRect; out AMaxOffset: Integer): Boolean;
var
  VisH, TotalH: Integer;
  ThumbW, RightMargin, TrackH, MinThumbH, ThumbH, Travel, ThumbY: Integer;
begin
  ATrackRect := TRect.Empty;
  AThumbRect := TRect.Empty;
  VisH := ACtrlHeight - ATopOffset;
  TotalH := ATotalCount * ARowHeight;
  AMaxOffset := Max(0, TotalH - Max(1, VisH));
  if (ATotalCount <= 0) or (VisH <= 0) or (AMaxOffset <= 0) or (ACtrlWidth <= 0) then
    Exit(False);

  ThumbW := Max(4, ScalePxForPpi(6, APpi));
  RightMargin := Max(2, ScalePxForPpi(3, APpi));
  ATrackRect := Rect(ACtrlWidth - RightMargin - ThumbW, ATopOffset + ScalePxForPpi(4, APpi),
    ACtrlWidth - RightMargin, ACtrlHeight - ScalePxForPpi(4, APpi));
  TrackH := ATrackRect.Height;
  if TrackH < ScalePxForPpi(12, APpi) then
  begin
    ATrackRect := TRect.Empty;
    Exit(False);
  end;

  MinThumbH := Min(TrackH, Max(ScalePxForPpi(24, APpi), ThumbW * 3));
  ThumbH := EnsureRange(MulDiv(VisH, TrackH, TotalH), MinThumbH, TrackH);
  Travel := Max(0, TrackH - ThumbH);
  ThumbY := ATrackRect.Top + MulDiv(EnsureRange(AScrollOffset, 0, AMaxOffset), Travel, AMaxOffset);
  AThumbRect := Rect(ATrackRect.Left, ThumbY, ATrackRect.Right, ThumbY + ThumbH);
  Result := True;
end;

procedure HbVirtualListComputeRowGeometry(ACtrlWidth, ARowHeight, APpi, ATopY: Integer;
  AHasShape: Boolean; const AActions: TArray<THbVirtualListAction>;
  AHasScrollbar: Boolean; ADC: HDC; AHandle: HWND; var ACache: THbVirtualListGdiCache;
  out ARowRect, ACheckRect, AShapeRect, ATextRect, AActionsRect: TRect;
  out ASlotRects: TArray<TRect>);
var
  PadX, GapY, RightInset, RowInnerH, ChkSz, ShpSz, TextLeft, TextRight: Integer;
  ActRightPad, ActGap, SafeGap, CurRight, I, SlotW: Integer;
  TempDC, MeasureDC: HDC;
  OldFont: HFONT;
  Sz: TSize;
begin
  PadX := ScalePxForPpi(6, APpi);
  GapY := Max(2, ScalePxForPpi(3, APpi));
  RightInset := PadX;
  if AHasScrollbar then
    RightInset := Max(PadX, Max(2, ScalePxForPpi(3, APpi)) + Max(4, ScalePxForPpi(6, APpi)) + ScalePxForPpi(5, APpi));

  ARowRect := Rect(PadX, ATopY, Max(PadX + 1, ACtrlWidth - RightInset), ATopY + ARowHeight - GapY);
  RowInnerH := Max(1, ARowRect.Height);
  ChkSz := ScalePxForPpi(15, APpi);
  ShpSz := ScalePxForPpi(10, APpi);

  ACheckRect := Rect(ARowRect.Left + ScalePxForPpi(10, APpi), ARowRect.Top + (RowInnerH - ChkSz) div 2,
    ARowRect.Left + ScalePxForPpi(10, APpi) + ChkSz, ARowRect.Top + (RowInnerH - ChkSz) div 2 + ChkSz);
  if AHasShape then
  begin
    AShapeRect := Rect(ACheckRect.Right + ScalePxForPpi(8, APpi), ARowRect.Top + (RowInnerH - ShpSz) div 2,
      ACheckRect.Right + ScalePxForPpi(8, APpi) + ShpSz, ARowRect.Top + (RowInnerH - ShpSz) div 2 + ShpSz);
    TextLeft := AShapeRect.Right + ScalePxForPpi(10, APpi);
  end
  else
  begin
    AShapeRect := TRect.Empty;
    TextLeft := ACheckRect.Right + ScalePxForPpi(10, APpi);
  end;

  SafeGap := ScalePxForPpi(12, APpi);
  if Length(AActions) > 0 then
  begin
    ActRightPad := ScalePxForPpi(8, APpi);
    ActGap := ScalePxForPpi(6, APpi);
    SetLength(ASlotRects, Length(AActions));
    TempDC := 0;
    MeasureDC := ADC;
    OldFont := 0;
    try
      if (MeasureDC = 0) and (AHandle <> 0) then
      begin
        ACache.Ensure(APpi);
        TempDC := GetDC(AHandle);
        MeasureDC := TempDC;
      end;
      if (MeasureDC <> 0) and (ACache.HFontSmallBold <> 0) then
        OldFont := SelectObject(MeasureDC, ACache.HFontSmallBold);

      CurRight := ARowRect.Right - ActRightPad;
      for I := High(AActions) downto 0 do
      begin
        if MeasureDC <> 0 then
        begin
          Sz.cx := 0;
          GetTextExtentPoint32W(MeasureDC, PWideChar(AActions[I].Caption), Length(AActions[I].Caption), Sz);
          SlotW := Max(ScalePxForPpi(36, APpi), Sz.cx + ScalePxForPpi(10, APpi));
        end
        else
          SlotW := Max(ScalePxForPpi(36, APpi), Length(AActions[I].Caption) * ScalePxForPpi(11, APpi) + ScalePxForPpi(12, APpi));
        ASlotRects[I] := Rect(CurRight - SlotW, ARowRect.Top + ScalePxForPpi(4, APpi),
          CurRight, ARowRect.Bottom - ScalePxForPpi(4, APpi));
        CurRight := ASlotRects[I].Left - ActGap;
      end;
    finally
      if OldFont <> 0 then
        SelectObject(MeasureDC, OldFont);
      if TempDC <> 0 then
        ReleaseDC(AHandle, TempDC);
    end;
    AActionsRect := Rect(ASlotRects[0].Left, ARowRect.Top + ScalePxForPpi(4, APpi),
      ARowRect.Right - ActRightPad, ARowRect.Bottom - ScalePxForPpi(4, APpi));
    TextRight := Max(TextLeft, AActionsRect.Left - SafeGap);
  end
  else
  begin
    SetLength(ASlotRects, 0);
    AActionsRect := TRect.Empty;
    TextRight := Max(TextLeft, ARowRect.Right - SafeGap);
  end;

  ATextRect := Rect(TextLeft, ARowRect.Top + ScalePxForPpi(2, APpi), TextRight, ARowRect.Bottom - ScalePxForPpi(2, APpi));
end;

procedure HbVirtualListDrawStatusShapeDC(DC: HDC; APpi: Integer;
  var ACache: THbVirtualListGdiCache; AShape: THbStatusShape;
  ATone: THbBadgeTone; const ARect: TRect);
var
  MidX, MidY, R: Integer;
  Tokens: THbTokens;
  ToneColor: TColor;
  Graphics: TGPGraphics;
  Brush: TGPSolidBrush;
begin
  if AShape = ssNone then
    Exit;

  if ACache.HFontNorm = 0 then
    ACache.Ensure(APpi);
  Tokens := THbTheme.Tokens;
  case ATone of
    btNeutral: ToneColor := AlphaColorToColor(Tokens.InkMuted);
    btBrand: ToneColor := AlphaColorToColor(Tokens.Primary);
    btSuccess: ToneColor := AlphaColorToColor(Tokens.Success);
    btWarning: ToneColor := AlphaColorToColor(Tokens.Warning);
    btDanger: ToneColor := AlphaColorToColor(Tokens.Danger);
    btChange: ToneColor := AlphaColorToColor(Tokens.Change);
    btNotice: ToneColor := AlphaColorToColor(Tokens.Notice);
    btUnresolved: ToneColor := AlphaColorToColor(Tokens.Unresolved);
  else
    ToneColor := AlphaColorToColor(Tokens.InkMuted);
  end;
  SelectObject(DC, ACache.HBrTone[ATone]);
  SelectObject(DC, ACache.HPnTone[ATone]);

  MidX := (ARect.Left + ARect.Right) div 2;
  MidY := (ARect.Top + ARect.Bottom) div 2;
  R := Min(ARect.Width, ARect.Height) div 2;

  case AShape of
    ssCircle:
    begin
      Graphics := TGPGraphics.Create(DC);
      try
        Graphics.SetSmoothingMode(SmoothingModeAntiAlias);
        Graphics.SetPixelOffsetMode(PixelOffsetModeHalf);
        Brush := TGPSolidBrush.Create(ColorToARGB(ToneColor));
        try
          Graphics.FillEllipse(Brush, Single(MidX - R), Single(MidY - R),
            Single(R * 2), Single(R * 2));
        finally
          Brush.Free;
        end;
      finally
        Graphics.Free;
      end;
    end;

    ssSquare:
      Winapi.Windows.Rectangle(DC, MidX - R, MidY - R, MidX + R, MidY + R);

    ssTriangle:
    begin
      var Pts: array[0..2] of TPoint;
      Pts[0] := Point(MidX, MidY - R);
      Pts[1] := Point(MidX + R, MidY + R);
      Pts[2] := Point(MidX - R, MidY + R);
      Winapi.Windows.Polygon(DC, Pts[0], 3);
    end;

    ssDiamond:
    begin
      var Pts: array[0..3] of TPoint;
      Pts[0] := Point(MidX, MidY - R);
      Pts[1] := Point(MidX + R, MidY);
      Pts[2] := Point(MidX, MidY + R);
      Pts[3] := Point(MidX - R, MidY);
      Winapi.Windows.Polygon(DC, Pts[0], 4);
    end;
  end;
end;

procedure HbVirtualListPaintEmptyState(DC: HDC; ACtrlWidth, ATopOffset, APpi: Integer;
  const ACache: THbVirtualListGdiCache; const ADataState: THbDataState;
  out AEmptyTitleRect, AEmptyHintRect, AEmptyActionRect: TRect);
var
  Tokens: THbTokens;
  ColInk, ColInkMuted, ColPrimary: COLORREF;
  LPadX, LGapY, LRight, LEmptyY: Integer;
  RTitle, RHint, RAct: TRect;
  ActCaption: string;
begin
  Tokens := THbTheme.Tokens;
  ColInk := ColorToRGB(AlphaColorToColor(Tokens.Ink));
  ColInkMuted := ColorToRGB(AlphaColorToColor(Tokens.InkMuted));
  ColPrimary := ColorToRGB(AlphaColorToColor(Tokens.Primary));

  LPadX := ScalePxForPpi(24, APpi);
  LGapY := ScalePxForPpi(8, APpi);
  LRight := Max(LPadX + ScalePxForPpi(100, APpi), ACtrlWidth - LPadX);
  LEmptyY := ATopOffset + ScalePxForPpi(28, APpi);
  AEmptyTitleRect := TRect.Empty;
  AEmptyHintRect := TRect.Empty;
  AEmptyActionRect := TRect.Empty;

  if ADataState.Title <> '' then
  begin
    SelectObject(DC, ACache.HFontBold);
    SetTextColor(DC, ColInk);
    RTitle := Rect(LPadX, LEmptyY, LRight, LEmptyY);
    DrawTextW(DC, PWideChar(ADataState.Title), Length(ADataState.Title), RTitle,
      DT_LEFT or DT_WORDBREAK or DT_NOPREFIX or DT_CALCRECT);
    RTitle.Right := LRight;
    DrawTextW(DC, PWideChar(ADataState.Title), Length(ADataState.Title), RTitle,
      DT_LEFT or DT_WORDBREAK or DT_NOPREFIX);
    AEmptyTitleRect := RTitle;
    LEmptyY := RTitle.Bottom + LGapY;
  end;

  if ADataState.Hint <> '' then
  begin
    SelectObject(DC, ACache.HFontNorm);
    SetTextColor(DC, ColInkMuted);
    RHint := Rect(LPadX, LEmptyY, LRight, LEmptyY);
    DrawTextW(DC, PWideChar(ADataState.Hint), Length(ADataState.Hint), RHint,
      DT_LEFT or DT_WORDBREAK or DT_NOPREFIX or DT_CALCRECT);
    RHint.Right := LRight;
    DrawTextW(DC, PWideChar(ADataState.Hint), Length(ADataState.Hint), RHint,
      DT_LEFT or DT_WORDBREAK or DT_NOPREFIX);
    AEmptyHintRect := RHint;
    LEmptyY := RHint.Bottom + LGapY;
  end;

  if ADataState.ActionCaption <> '' then
  begin
    ActCaption := '[' + ADataState.ActionCaption + ']';
    SelectObject(DC, ACache.HFontNorm);
    SetTextColor(DC, ColPrimary);
    RAct := Rect(LPadX, LEmptyY, LRight, LEmptyY);
    DrawTextW(DC, PWideChar(ActCaption), Length(ActCaption), RAct,
      DT_LEFT or DT_WORDBREAK or DT_NOPREFIX or DT_CALCRECT);
    RAct.Right := LRight;
    DrawTextW(DC, PWideChar(ActCaption), Length(ActCaption), RAct,
      DT_LEFT or DT_WORDBREAK or DT_NOPREFIX);
    AEmptyActionRect := RAct;
  end;
end;

procedure HbVirtualListPaintRows(DC: HDC; ACtrlWidth, ACtrlHeight, ATopOffset,
  ARowHeight, APpi: Integer; ADensity: THbListDensity;
  const ACache: THbVirtualListGdiCache; const AVisRows: array of THbVisRow;
  AVisCount: Integer; AHasCheckedItems, AIsCtrlFocused, AHasScrollbar: Boolean;
  const AThumbR: TRect; AScrollDragging, AScrollHovered: Boolean;
  AOnDrawRowSlot: THbVirtualListDrawRowSlotCallback);
var
  Tokens: THbTokens;
  K, TagX, TIdx, ActIdx, CurTone, MidX, MidY, Rad: Integer;
  DipRowH, TitleYOffset, SummaryYOffset, TagsYOffset, PairH: Integer;
  ShowSummary, ShowTags, IsDark, ShowBadge: Boolean;
  BgColor, BorderColor, ToneColor: ARGB;
  StatusColor, BaseRGB: COLORREF;
  ColInk, ColInkMuted, ColPrimary, ColSuccess, ColDanger, ColWarning, ColInfo: COLORREF;
  Graphics: TGPGraphics;
  Brush, ThumbBrush: TGPSolidBrush;
  ThumbPath: TGPGraphicsPath;
  ThumbAlpha: Byte;
  BoldTm, SmallTm: TTextMetricW;
  LastBadgeRaw, CachedBadgeStr, StatusStr, TagStr, ActCaption: string;
  BadgeGap, BadgeW, TitleAvailW, TitleY, BadgeX: Integer;
  Sz, BadgeSz: TSize;
  ClipR, TitleR, BadgeR, SumR, TagR, SlotR, CR: TRect;
begin
  if AVisCount <= 0 then
    Exit;

  Tokens := THbTheme.Tokens;
  ColInk := ColorToRGB(AlphaColorToColor(Tokens.Ink));
  ColInkMuted := ColorToRGB(AlphaColorToColor(Tokens.InkMuted));
  ColPrimary := ColorToRGB(AlphaColorToColor(Tokens.Primary));
  ColSuccess := ColorToRGB(AlphaColorToColor(Tokens.Success));
  ColDanger := ColorToRGB(AlphaColorToColor(Tokens.Danger));
  ColWarning := ColorToRGB(AlphaColorToColor(Tokens.Warning));
  ColInfo := ColorToRGB(AlphaColorToColor(Tokens.Info));

  // Pass A (GDI): outer background and unselected / unfocused row backgrounds only.
  SelectObject(DC, ACache.HBrRowAlt);
  SelectObject(DC, ACache.HPnBorder);
  for K := 0 to AVisCount - 1 do
    if (not AVisRows[K].IsSel) and (not (AVisRows[K].IsFoc and AIsCtrlFocused)) then
      Winapi.Windows.Rectangle(DC, AVisRows[K].RowRect.Left, AVisRows[K].RowRect.Top,
        AVisRows[K].RowRect.Right, AVisRows[K].RowRect.Bottom);

  // Pass B (GDI+): highlighted backgrounds, checked boxes and circle status dots.
  IsDark := THbTheme.IsDarkSurface;
  Graphics := TGPGraphics.Create(DC);
  try
    Graphics.SetSmoothingMode(SmoothingModeAntiAlias);
    Graphics.SetPixelOffsetMode(PixelOffsetModeHalf);

    for K := 0 to AVisCount - 1 do
    begin
      if AVisRows[K].IsSel then
      begin
        BgColor := ColorToARGB(AlphaColorToColor(Tokens.Soft));
        if AVisRows[K].IsFoc and AIsCtrlFocused then
          BorderColor := ColorToARGB(AlphaColorToColor(Tokens.FocusRing))
        else
          BorderColor := ColorToARGB(AlphaColorToColor(Tokens.Primary));
      end
      else if AVisRows[K].IsFoc and AIsCtrlFocused then
      begin
        BgColor := ColorToARGB(AlphaColorToColor(Tokens.SurfaceAlt));
        BorderColor := ColorToARGB(AlphaColorToColor(Tokens.FocusRing));
      end
      else
        Continue;

      HbDrawWebRoundedSurface(Graphics,
        MakeRect(Single(AVisRows[K].RowRect.Left), Single(AVisRows[K].RowRect.Top),
          Single(AVisRows[K].RowRect.Width), Single(AVisRows[K].RowRect.Height)),
        6.0, BgColor, BorderColor, 0, IsDark);
    end;

    if AHasCheckedItems then
    begin
      for K := 0 to AVisCount - 1 do
        if AVisRows[K].IsSel then
          HbDrawWebRoundedSurface(Graphics,
            MakeRect(Single(AVisRows[K].CheckRect.Left), Single(AVisRows[K].CheckRect.Top),
              Single(AVisRows[K].CheckRect.Width), Single(AVisRows[K].CheckRect.Height)),
            3.0, ColorToARGB(AlphaColorToColor(Tokens.Primary)),
            ColorToARGB(AlphaColorToColor(Tokens.Primary)), 0, IsDark);
    end;

    Brush := nil;
    try
      for K := 0 to AVisCount - 1 do
      begin
        if AVisRows[K].StatusShape <> ssCircle then
          Continue;

        ToneColor := AlphaColorToColor(Tokens.InkMuted);
        case AVisRows[K].StatusTone of
          btBrand, btChange: ToneColor := AlphaColorToColor(Tokens.Primary);
          btSuccess: ToneColor := AlphaColorToColor(Tokens.Success);
          btWarning: ToneColor := AlphaColorToColor(Tokens.Warning);
          btDanger: ToneColor := AlphaColorToColor(Tokens.Danger);
          btNotice: ToneColor := AlphaColorToColor(Tokens.Notice);
          btUnresolved: ToneColor := AlphaColorToColor(Tokens.Unresolved);
        end;
        if Brush = nil then
          Brush := TGPSolidBrush.Create(ColorToARGB(ToneColor))
        else
          Brush.SetColor(ColorToARGB(ToneColor));
        Graphics.FillEllipse(Brush,
          Single(AVisRows[K].ShapeRect.Left), Single(AVisRows[K].ShapeRect.Top),
          Single(AVisRows[K].ShapeRect.Width), Single(AVisRows[K].ShapeRect.Height));
      end;
    finally
      Brush.Free;
    end;
  finally
    Graphics.Free;
  end;

  // Pass C (GDI, after GDI+): unchecked boxes, checkmarks and non-circle status shapes.
  SelectObject(DC, ACache.HBrSurface);
  SelectObject(DC, ACache.HPnBorder);
  for K := 0 to AVisCount - 1 do
    if not AVisRows[K].IsSel then
      Winapi.Windows.Rectangle(DC, AVisRows[K].CheckRect.Left, AVisRows[K].CheckRect.Top,
        AVisRows[K].CheckRect.Right, AVisRows[K].CheckRect.Bottom);

  if AHasCheckedItems then
  begin
    SelectObject(DC, ACache.HPnWhite);
    for K := 0 to AVisCount - 1 do
    begin
      if AVisRows[K].IsSel then
      begin
        CR := AVisRows[K].CheckRect;
        var Pts: array[0..2] of TPoint;
        Pts[0] := Point(CR.Left + MulDiv(CR.Width, 22, 100), CR.Top + MulDiv(CR.Height, 50, 100));
        Pts[1] := Point(CR.Left + MulDiv(CR.Width, 44, 100), CR.Top + MulDiv(CR.Height, 72, 100));
        Pts[2] := Point(CR.Left + MulDiv(CR.Width, 80, 100), CR.Top + MulDiv(CR.Height, 28, 100));
        Polyline(DC, Pts[0], 3);
      end;
    end;
  end;

  CurTone := -1;
  for K := 0 to AVisCount - 1 do
  begin
    if (AVisRows[K].StatusShape <> ssNone) and (AVisRows[K].StatusShape <> ssCircle) then
    begin
      if Ord(AVisRows[K].StatusTone) <> CurTone then
      begin
        CurTone := Ord(AVisRows[K].StatusTone);
        SelectObject(DC, ACache.HBrTone[AVisRows[K].StatusTone]);
        SelectObject(DC, ACache.HPnTone[AVisRows[K].StatusTone]);
      end;
      MidX := (AVisRows[K].ShapeRect.Left + AVisRows[K].ShapeRect.Right) div 2;
      MidY := (AVisRows[K].ShapeRect.Top + AVisRows[K].ShapeRect.Bottom) div 2;
      Rad := Min(AVisRows[K].ShapeRect.Right - AVisRows[K].ShapeRect.Left,
                 AVisRows[K].ShapeRect.Bottom - AVisRows[K].ShapeRect.Top) div 2;
      case AVisRows[K].StatusShape of
        ssSquare:
          Winapi.Windows.Rectangle(DC, MidX - Rad, MidY - Rad, MidX + Rad, MidY + Rad);
        ssTriangle:
        begin
          var Pts: array[0..2] of TPoint;
          Pts[0] := Point(MidX, MidY - Rad);
          Pts[1] := Point(MidX + Rad, MidY + Rad);
          Pts[2] := Point(MidX - Rad, MidY + Rad);
          Winapi.Windows.Polygon(DC, Pts[0], 3);
        end;
        ssDiamond:
        begin
          var Pts: array[0..3] of TPoint;
          Pts[0] := Point(MidX, MidY - Rad);
          Pts[1] := Point(MidX + Rad, MidY);
          Pts[2] := Point(MidX, MidY + Rad);
          Pts[3] := Point(MidX - Rad, MidY);
          Winapi.Windows.Polygon(DC, Pts[0], 4);
        end;
      end;
    end;
  end;

  DipRowH := MulDiv(ARowHeight, 96, Max(96, APpi));
  SelectObject(DC, ACache.HFontBold);
  GetTextMetricsW(DC, BoldTm);
  SelectObject(DC, ACache.HFontSmall);
  GetTextMetricsW(DC, SmallTm);

  if (ADensity = ldComfort) or (DipRowH >= 60) then
  begin
    ShowSummary := True;
    ShowTags := True;
    TitleYOffset := ScalePxForPpi(5, APpi);
    SummaryYOffset := TitleYOffset + BoldTm.tmHeight + ScalePxForPpi(3, APpi);
    TagsYOffset := SummaryYOffset + SmallTm.tmHeight + ScalePxForPpi(3, APpi);
  end
  else if (ADensity = ldStandard) or (DipRowH >= 34) then
  begin
    ShowSummary := True;
    ShowTags := False;
    PairH := BoldTm.tmHeight + SmallTm.tmHeight + ScalePxForPpi(1, APpi);
    TitleYOffset := Max(ScalePxForPpi(1, APpi), (ARowHeight - ScalePxForPpi(4, APpi) - PairH) div 2);
    SummaryYOffset := TitleYOffset + BoldTm.tmHeight + ScalePxForPpi(1, APpi);
    TagsYOffset := 0;
  end
  else
  begin
    ShowSummary := False;
    ShowTags := False;
    TitleYOffset := Max(0, (ARowHeight - ScalePxForPpi(4, APpi) - BoldTm.tmHeight) div 2);
    SummaryYOffset := 0;
    TagsYOffset := 0;
  end;

  LastBadgeRaw := '';
  CachedBadgeStr := '';
  BadgeGap := ScalePxForPpi(8, APpi);
  for K := 0 to AVisCount - 1 do
  begin
    ClipR := AVisRows[K].TextRect;
    if ClipR.Right <= ClipR.Left + ScalePxForPpi(4, APpi) then
      Continue;
    TitleY := AVisRows[K].TextRect.Top + TitleYOffset;
    BadgeW := 0;
    StatusStr := '';
    if AVisRows[K].StatusText <> '' then
    begin
      if AVisRows[K].StatusText = LastBadgeRaw then
        StatusStr := CachedBadgeStr
      else
      begin
        LastBadgeRaw := AVisRows[K].StatusText;
        CachedBadgeStr := '[' + LastBadgeRaw + ']';
        StatusStr := CachedBadgeStr;
      end;
      SelectObject(DC, ACache.HFontSmallBold);
      BadgeSz.cx := 0;
      GetTextExtentPoint32W(DC, PWideChar(StatusStr), Length(StatusStr), BadgeSz);
      BadgeW := BadgeSz.cx;
    end;

    ShowBadge := (BadgeW > 0) and (ClipR.Width > BadgeW + BadgeGap + ScalePxForPpi(36, APpi));
    if ShowBadge then
      TitleAvailW := ClipR.Width - BadgeGap - BadgeW
    else
      TitleAvailW := ClipR.Width;

    SelectObject(DC, ACache.HFontBold);
    SetTextColor(DC, ColInk);
    TitleR := Rect(ClipR.Left, TitleY, ClipR.Left + TitleAvailW, TitleY + BoldTm.tmHeight + ScalePxForPpi(2, APpi));
    DrawTextW(DC, PWideChar(AVisRows[K].Title), Length(AVisRows[K].Title), TitleR,
      DT_LEFT or DT_SINGLELINE or DT_END_ELLIPSIS or DT_NOPREFIX);

    if ShowBadge then
    begin
      Sz.cx := 0;
      GetTextExtentPoint32W(DC, PWideChar(AVisRows[K].Title), Length(AVisRows[K].Title), Sz);
      case AVisRows[K].StatusTone of
        btSuccess: StatusColor := ColSuccess;
        btDanger:  StatusColor := ColDanger;
        btWarning: StatusColor := ColWarning;
      else
        StatusColor := ColPrimary;
      end;
      BadgeX := ClipR.Left + Min(Sz.cx, TitleAvailW) + BadgeGap;
      BadgeR := Rect(BadgeX, TitleY + Max(0, (BoldTm.tmHeight - SmallTm.tmHeight) div 2),
        Min(ClipR.Right, BadgeX + BadgeW + ScalePxForPpi(2, APpi)), TitleY + BoldTm.tmHeight + ScalePxForPpi(2, APpi));
      if BadgeR.Right > BadgeR.Left then
      begin
        SelectObject(DC, ACache.HFontSmallBold);
        SetTextColor(DC, StatusColor);
        DrawTextW(DC, PWideChar(StatusStr), Length(StatusStr), BadgeR,
          DT_LEFT or DT_SINGLELINE or DT_NOPREFIX);
      end;
    end;
  end;

  if ShowSummary then
  begin
    SelectObject(DC, ACache.HFontSmall);
    for K := 0 to AVisCount - 1 do
    begin
      ClipR := AVisRows[K].TextRect;
      if ClipR.Right <= ClipR.Left + ScalePxForPpi(4, APpi) then
        Continue;
      if AVisRows[K].SummaryLine1 <> '' then
      begin
        SetTextColor(DC, ColInkMuted);
        SumR := Rect(ClipR.Left, AVisRows[K].TextRect.Top + SummaryYOffset,
          ClipR.Right, AVisRows[K].TextRect.Top + SummaryYOffset + SmallTm.tmHeight + ScalePxForPpi(2, APpi));
        DrawTextW(DC, PWideChar(AVisRows[K].SummaryLine1), Length(AVisRows[K].SummaryLine1), SumR,
          DT_LEFT or DT_SINGLELINE or DT_END_ELLIPSIS or DT_NOPREFIX);
      end;

      if ShowTags and (Length(AVisRows[K].Tags) > 0) then
      begin
        TagX := ClipR.Left;
        SetTextColor(DC, ColInfo);
        for TIdx := 0 to High(AVisRows[K].Tags) do
        begin
          if TagX > ClipR.Right - ScalePxForPpi(28, APpi) then
            Break;
          TagStr := '#' + AVisRows[K].Tags[TIdx];
          Sz.cx := 0;
          GetTextExtentPoint32W(DC, PWideChar(TagStr), Length(TagStr), Sz);
          TagR := Rect(TagX, AVisRows[K].TextRect.Top + TagsYOffset,
            Min(ClipR.Right, TagX + Sz.cx + ScalePxForPpi(2, APpi)),
            AVisRows[K].TextRect.Top + TagsYOffset + SmallTm.tmHeight + ScalePxForPpi(2, APpi));
          DrawTextW(DC, PWideChar(TagStr), Length(TagStr), TagR,
            DT_LEFT or DT_SINGLELINE or DT_END_ELLIPSIS or DT_NOPREFIX);
          Inc(TagX, Sz.cx + ScalePxForPpi(10, APpi));
        end;
      end;
    end;
  end;

  for K := 0 to AVisCount - 1 do
  begin
    if Length(AVisRows[K].EffectiveActions) > 0 then
    begin
      SelectObject(DC, ACache.HFontSmallBold);
      for ActIdx := 0 to High(AVisRows[K].EffectiveActions) do
      begin
        case AVisRows[K].EffectiveActions[ActIdx].Tone of
          btDanger:  SetTextColor(DC, ColDanger);
          btSuccess: SetTextColor(DC, ColSuccess);
          btWarning: SetTextColor(DC, ColWarning);
        else
          SetTextColor(DC, ColPrimary);
        end;
        ActCaption := AVisRows[K].EffectiveActions[ActIdx].Caption;
        SlotR := AVisRows[K].ActionSlotRects[ActIdx];
        DrawTextW(DC, PWideChar(ActCaption), Length(ActCaption), SlotR,
          DT_CENTER or DT_VCENTER or DT_SINGLELINE or DT_END_ELLIPSIS or DT_NOPREFIX);
      end;
    end;

    if Assigned(AOnDrawRowSlot) then
      AOnDrawRowSlot(AVisRows[K].ItemIdx, AVisRows[K].RowRect,
        AVisRows[K].IsSel, AVisRows[K].IsFoc and AIsCtrlFocused);
  end;

  if AHasScrollbar and (AThumbR.Width > 0) and (AThumbR.Height > 0) then
  begin
    BaseRGB := ColorToRGB(AlphaColorToColor(Tokens.InkMuted));
    if AScrollDragging then
      ThumbAlpha := 172
    else if AScrollHovered then
      ThumbAlpha := 124
    else
      ThumbAlpha := 68;
    Graphics := TGPGraphics.Create(DC);
    ThumbBrush := nil;
    ThumbPath := nil;
    try
      Graphics.SetSmoothingMode(SmoothingModeAntiAlias);
      Graphics.SetPixelOffsetMode(PixelOffsetModeHalf);
      ThumbPath := HbCreateRoundRectPath(
        MakeRect(Single(AThumbR.Left), Single(AThumbR.Top),
          Single(AThumbR.Width), Single(AThumbR.Height)),
        Single(AThumbR.Width) * 0.5);
      ThumbBrush := TGPSolidBrush.Create(
        MakeColor(ThumbAlpha, GetRValue(BaseRGB), GetGValue(BaseRGB), GetBValue(BaseRGB)));
      Graphics.FillPath(ThumbBrush, ThumbPath);
    finally
      ThumbPath.Free;
      ThumbBrush.Free;
      Graphics.Free;
    end;
  end;
end;

procedure HbVirtualListSaveState(AManager: THbDisplayStateManager; const AListId: string;
  AScrollOffset: Integer; ADensity: THbListDensity);
var
  Prefix: string;
begin
  if AManager = nil then Exit;
  Prefix := AListId;
  if Prefix = '' then Prefix := 'VirtualList';
  AManager.RegisterField(THbStateFieldDef.Create(Prefix + '_scroll_row', ftInteger, '0'));
  AManager.SetValue('list', Prefix, Prefix + '_scroll_row', IntToStr(AScrollOffset));
  AManager.RegisterField(THbStateFieldDef.Create(Prefix + '_density', ftInteger, '2'));
  AManager.SetValue('list', Prefix, Prefix + '_density', IntToStr(Ord(ADensity)));
end;

procedure HbVirtualListLoadState(AManager: THbDisplayStateManager; const AListId: string;
  out AHasScroll: Boolean; out AScrollOffset: Integer;
  out AHasDensity: Boolean; out ADensity: THbListDensity);
var
  Prefix, ValStr: string;
  DVal: Integer;
begin
  AHasScroll := False;
  AScrollOffset := 0;
  AHasDensity := False;
  ADensity := ldComfort;
  if AManager = nil then Exit;
  Prefix := AListId;
  if Prefix = '' then Prefix := 'VirtualList';
  if AManager.GetValue('list', Prefix, Prefix + '_scroll_row', ValStr) then
  begin
    AScrollOffset := StrToIntDef(ValStr, 0);
    AHasScroll := True;
  end;
  if AManager.GetValue('list', Prefix, Prefix + '_density', ValStr) then
  begin
    DVal := StrToIntDef(ValStr, 2);
    if (DVal >= Ord(Low(THbListDensity))) and (DVal <= Ord(High(THbListDensity))) then
    begin
      ADensity := THbListDensity(DVal);
      AHasDensity := True;
    end;
  end;
end;

end.
