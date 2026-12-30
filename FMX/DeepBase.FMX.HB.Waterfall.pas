{ ============================================================================
  DeepBase.FMX.HB.Waterfall - Faceted Waterfall Component for FMX

  Version: 2.0 (Delphi 13.1 on Win64 / Cross-Platform FMX)
  Description: Upgraded THbFmxFacetWaterfall inheriting THbFmxControl with:
               - Interactive facet chip bar click/keyboard toggle (ExcludeFacet,
                 FocusFacet, ResetFilter)
               - Vector sectioned / timeline / masonry layouts (wmSectioned,
                 wmTimeline, plus FMX MasonryColumns/UseMasonry without mutating
                 Core THbWaterfallMode)
               - Hover / focus card states with 2px Tokens.FocusRing & crHandPoint
               - THbDataState honest empty/loading/error/unloaded rendering
  ============================================================================ }

unit DeepBase.FMX.HB.Waterfall;

interface

uses
  System.SysUtils,
  System.Classes,
  System.Types,
  System.UITypes,
  System.Math,
  System.DateUtils,
  System.Generics.Collections,
  FMX.Types,
  FMX.Controls,
  FMX.Graphics,
  DeepBase.HB.Core,
  DeepBase.HB.DataState.Types,
  DeepBase.HB.Touchpoint.Types,
  DeepBase.HB.Touchpoint.Engine,
  DeepBase.HB.Waterfall.Types,
  DeepBase.FMX.HB.Theme,
  DeepBase.FMX.HB.Controls,
  DeepBase.FMX.HB.Controls.Primitives;

type
  THbFmxWaterfallVisualLayout = (wvlSectioned, wvlTimeline, wvlMasonry);

  /// <summary>
  /// THbFmxFacetWaterfall: Interactive Faceted Waterfall Container for FMX.
  /// </summary>
  THbFmxFacetWaterfall = class(THbFmxControl)
  private
    FFacets: TList<THbFacetCategory>;
    FItems: TList<THbWaterfallCardData>;
    FMode: THbWaterfallMode;
    FVisualLayout: THbFmxWaterfallVisualLayout;
    FMasonryColumns: Integer;
    FFocusedCategoryId: string;
    FDataState: THbDataState;
    FFacetChipRects: TArray<TRectF>;
    FHoverChipIndex: Integer;
    FFocusedChipIndex: Integer;
    FHoverCardIndex: Integer;
    FFocusedCardIndex: Integer;
    FCardRects: TArray<TRectF>;

    procedure SetMode(Value: THbWaterfallMode);
    procedure SetVisualLayout(Value: THbFmxWaterfallVisualLayout);
    procedure SetMasonryColumns(Value: Integer);
    procedure SetDataState(const Value: THbDataState);
    procedure DrawFacetBar(const Canvas: TCanvas; const ARect: TRectF;
      const Tokens: THbTokens; out ABodyTop: Single);
    procedure DrawCard(const Canvas: TCanvas; const R: TRectF;
      const C: THbWaterfallCardData; const Tokens: THbTokens;
      AHovered, AFocused: Boolean);
  protected
    procedure DrawHbControl(const Canvas: TCanvas; const ARect: TRectF;
      const Tokens: THbTokens); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Single); override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState;
      X, Y: Single); override;
    procedure DoMouseLeave; override;
    procedure KeyDown(var Key: Word; var KeyChar: WideChar;
      Shift: TShiftState); override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    procedure AddFacet(const AId, ATitle: string; ACount: Integer = 0);
    procedure AddCard(const AId, ACatId, ACatTitle, ATitle, ASummary: string);
    procedure ExcludeFacet(const ACategoryId: string; AExclude: Boolean = True);
    procedure FocusFacet(const ACategoryId: string);
    procedure ResetFilter;

    function IsCategoryVisible(const ACategoryId: string): Boolean;
    function GetVisibleCardCount: Integer;
    function HandleNavigationKey(AKey: Word; AShift: TShiftState = []): Boolean;

    // IHbTouchpoint
    function GetID: string; override;
    function GetLevel: THbTouchpointLevel; override;
    function GetBeforeState: string; override;
    function GetAction: string; override;
    function GetAfterState: string; override;
    function GetMeasure: TMetricDefinition; override;
    function EmitEvidence: TTouchEvidence; override;
    procedure ExecuteNextAction; override;
    procedure ExecuteFallbackAction; override;

    property Facets: TList<THbFacetCategory> read FFacets;
    property Items: TList<THbWaterfallCardData> read FItems;
    property DataState: THbDataState read FDataState write SetDataState;
    property FocusedCategoryId: string read FFocusedCategoryId;
    property FocusedChipIndex: Integer read FFocusedChipIndex write FFocusedChipIndex;
    property FocusedCardIndex: Integer read FFocusedCardIndex write FFocusedCardIndex;
    property VisualLayout: THbFmxWaterfallVisualLayout read FVisualLayout write SetVisualLayout default wvlSectioned;
    property MasonryColumns: Integer read FMasonryColumns write SetMasonryColumns default 2;
  published
    property Align;
    property Anchors;
    property Enabled;
    property TabOrder;
    property TabStop;
    property Visible;
    property Mode: THbWaterfallMode read FMode write SetMode default wmSectioned;
  end;

  THbFacetWaterfall = THbFmxFacetWaterfall;

implementation

{ THbFmxFacetWaterfall }

constructor THbFmxFacetWaterfall.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  Width := 700;
  Height := 400;
  CanFocus := True;
  TabStop := True;
  Cursor := crHandPoint;
  FMode := wmSectioned;
  FVisualLayout := wvlSectioned;
  FMasonryColumns := 2;
  FFacets := TList<THbFacetCategory>.Create;
  FItems := TList<THbWaterfallCardData>.Create;
  FDataState := THbDataState.CreateUnloaded('waterfall');
  FHoverChipIndex := -1;
  FFocusedChipIndex := -1;
  FHoverCardIndex := -1;
  FFocusedCardIndex := -1;
end;

destructor THbFmxFacetWaterfall.Destroy;
begin
  FreeAndNil(FFacets);
  FreeAndNil(FItems);
  inherited Destroy;
end;

procedure THbFmxFacetWaterfall.SetMode(Value: THbWaterfallMode);
begin
  FMode := Value;
  if Value = wmTimeline then
    FVisualLayout := wvlTimeline
  else if FVisualLayout <> wvlMasonry then
    FVisualLayout := wvlSectioned;
  Repaint;
end;

procedure THbFmxFacetWaterfall.SetVisualLayout(Value: THbFmxWaterfallVisualLayout);
begin
  FVisualLayout := Value;
  if Value = wvlTimeline then
    FMode := wmTimeline
  else
    FMode := wmSectioned;
  Repaint;
end;

procedure THbFmxFacetWaterfall.SetMasonryColumns(Value: Integer);
begin
  FMasonryColumns := EnsureRange(Value, 1, 4);
  Repaint;
end;

procedure THbFmxFacetWaterfall.SetDataState(const Value: THbDataState);
begin
  Value.Validate;
  FDataState := Value;
  Repaint;
end;

procedure THbFmxFacetWaterfall.AddFacet(const AId, ATitle: string; ACount: Integer);
var
  F: THbFacetCategory;
begin
  F := Default(THbFacetCategory);
  F.Id := AId;
  F.Title := ATitle;
  F.Count := ACount;
  FFacets.Add(F);
  Repaint;
end;

procedure THbFmxFacetWaterfall.AddCard(const AId, ACatId, ACatTitle, ATitle,
  ASummary: string);
var
  C: THbWaterfallCardData;
begin
  C := Default(THbWaterfallCardData);
  C.Id := AId;
  C.CategoryId := ACatId;
  C.CategoryTitle := ACatTitle;
  C.Title := ATitle;
  C.SummaryText := ASummary;
  C.TimestampStr := FormatDateTime('hh:nn:ss', Now);
  C.State := wisNormal;
  C.BadgeTone := btBrand;
  FItems.Add(C);
  FDataState := THbDataState.CreateHasData(THbQualifiedCount.Exact(FItems.Count), 'waterfall');
  Repaint;
end;

procedure THbFmxFacetWaterfall.ExcludeFacet(const ACategoryId: string;
  AExclude: Boolean);
var
  I: Integer;
  F: THbFacetCategory;
begin
  for I := 0 to FFacets.Count - 1 do
    if FFacets[I].Id = ACategoryId then
    begin
      F := FFacets[I];
      F.IsExcluded := AExclude;
      FFacets[I] := F;
      Break;
    end;
  Repaint;
end;

procedure THbFmxFacetWaterfall.FocusFacet(const ACategoryId: string);
var
  I: Integer;
  F: THbFacetCategory;
begin
  if FFocusedCategoryId = ACategoryId then
    FFocusedCategoryId := ''
  else
    FFocusedCategoryId := ACategoryId;

  for I := 0 to FFacets.Count - 1 do
  begin
    F := FFacets[I];
    F.IsFocused := (F.Id = FFocusedCategoryId);
    FFacets[I] := F;
  end;
  Repaint;
end;

procedure THbFmxFacetWaterfall.ResetFilter;
var
  I: Integer;
  F: THbFacetCategory;
begin
  FFocusedCategoryId := '';
  for I := 0 to FFacets.Count - 1 do
  begin
    F := FFacets[I];
    F.IsExcluded := False;
    F.IsFocused := False;
    FFacets[I] := F;
  end;
  Repaint;
end;

function THbFmxFacetWaterfall.IsCategoryVisible(const ACategoryId: string): Boolean;
var
  I: Integer;
begin
  Result := True;
  if (FFocusedCategoryId <> '') and (FFocusedCategoryId <> ACategoryId) then
    Exit(False);
  for I := 0 to FFacets.Count - 1 do
    if FFacets[I].Id = ACategoryId then
    begin
      if FFacets[I].IsExcluded then
        Exit(False);
      Break;
    end;
end;

function THbFmxFacetWaterfall.GetVisibleCardCount: Integer;
var
  I: Integer;
begin
  Result := 0;
  for I := 0 to FItems.Count - 1 do
    if IsCategoryVisible(FItems[I].CategoryId) then
      Inc(Result);
end;

function THbFmxFacetWaterfall.HandleNavigationKey(AKey: Word;
  AShift: TShiftState): Boolean;
begin
  Result := False;
  if FFacets.Count = 0 then
    Exit;
  case AKey of
    vkLeft:
      begin
        if FFocusedChipIndex <= 0 then
          FFocusedChipIndex := 0
        else
          Dec(FFocusedChipIndex);
        Repaint;
        Result := True;
      end;
    vkRight:
      begin
        if FFocusedChipIndex < 0 then
          FFocusedChipIndex := 0
        else if FFocusedChipIndex < FFacets.Count - 1 then
          Inc(FFocusedChipIndex);
        Repaint;
        Result := True;
      end;
    vkSpace, vkReturn:
      if (FFocusedChipIndex >= 0) and (FFocusedChipIndex < FFacets.Count) then
      begin
        if ssShift in AShift then
          ExcludeFacet(FFacets[FFocusedChipIndex].Id,
            not FFacets[FFocusedChipIndex].IsExcluded)
        else
          FocusFacet(FFacets[FFocusedChipIndex].Id);
        Result := True;
      end;
    vkEscape:
      begin
        ResetFilter;
        Result := True;
      end;
  end;
end;

procedure THbFmxFacetWaterfall.KeyDown(var Key: Word; var KeyChar: WideChar;
  Shift: TShiftState);
begin
  if Enabled and HandleNavigationKey(Key, Shift) then
    Key := 0
  else
    inherited;
end;

procedure THbFmxFacetWaterfall.MouseMove(Shift: TShiftState; X, Y: Single);
var
  I, LChip, LCard: Integer;
  LPt: TPointF;
begin
  inherited;
  if not Enabled then
    Exit;
  LPt := PointF(X, Y);
  LChip := -1;
  for I := 0 to High(FFacetChipRects) do
    if FFacetChipRects[I].Contains(LPt) then
    begin
      LChip := I;
      Break;
    end;
  LCard := -1;
  for I := 0 to High(FCardRects) do
    if FCardRects[I].Contains(LPt) then
    begin
      LCard := I;
      Break;
    end;
  if (LChip <> FHoverChipIndex) or (LCard <> FHoverCardIndex) then
  begin
    FHoverChipIndex := LChip;
    FHoverCardIndex := LCard;
    Repaint;
  end;
end;

procedure THbFmxFacetWaterfall.MouseDown(Button: TMouseButton;
  Shift: TShiftState; X, Y: Single);
var
  I: Integer;
  LPt: TPointF;
begin
  inherited;
  if (not Enabled) or (Button <> TMouseButton.mbLeft) then
    Exit;
  if CanFocus then
    SetFocus;
  LPt := PointF(X, Y);
  for I := 0 to High(FFacetChipRects) do
    if (I < FFacets.Count) and FFacetChipRects[I].Contains(LPt) then
    begin
      FFocusedChipIndex := I;
      if ssShift in Shift then
        ExcludeFacet(FFacets[I].Id, not FFacets[I].IsExcluded)
      else
        FocusFacet(FFacets[I].Id);
      Exit;
    end;
  for I := 0 to High(FCardRects) do
    if FCardRects[I].Contains(LPt) then
    begin
      FFocusedCardIndex := I;
      Repaint;
      Exit;
    end;
end;

procedure THbFmxFacetWaterfall.DoMouseLeave;
begin
  inherited;
  if (FHoverChipIndex <> -1) or (FHoverCardIndex <> -1) then
  begin
    FHoverChipIndex := -1;
    FHoverCardIndex := -1;
    Repaint;
  end;
end;

procedure THbFmxFacetWaterfall.DrawFacetBar(const Canvas: TCanvas;
  const ARect: TRectF; const Tokens: THbTokens; out ABodyTop: Single);
var
  I: Integer;
  LX, LW: Single;
  F: THbFacetCategory;
  R: TRectF;
  LFill, LStroke, LInk: TAlphaColor;
begin
  SetLength(FFacetChipRects, FFacets.Count);
  if FFacets.Count = 0 then
  begin
    ABodyTop := ARect.Top + 8.0;
    Exit;
  end;
  LX := ARect.Left + 10.0;
  for I := 0 to FFacets.Count - 1 do
  begin
    F := FFacets[I];
    LW := Max(62.0, Length(F.Title) * 11.0 + 30.0);
    R := RectF(LX, ARect.Top + 8.0, LX + LW, ARect.Top + 34.0);
    FFacetChipRects[I] := R;

    if F.IsExcluded then
    begin
      LFill := Tokens.DangerSoft;
      LStroke := Tokens.Danger;
      LInk := Tokens.Danger;
    end
    else if F.IsFocused then
    begin
      LFill := Tokens.Soft;
      LStroke := Tokens.Primary;
      LInk := Tokens.Primary;
    end
    else if I = FHoverChipIndex then
    begin
      LFill := HbScaleAlpha(Tokens.Primary, 0.10);
      LStroke := Tokens.Primary;
      LInk := Tokens.Ink;
    end
    else
    begin
      LFill := Tokens.SurfaceAlt;
      LStroke := Tokens.Border;
      LInk := Tokens.InkMuted;
    end;

    Canvas.Fill.Color := LFill;
    Canvas.FillRect(R, 12, 12, AllCorners, 1.0);
    if (I = FFocusedChipIndex) and (GetEffectiveState = stFocused) then
    begin
      Canvas.Stroke.Color := Tokens.FocusRing;
      Canvas.Stroke.Thickness := 2.0;
    end
    else
    begin
      Canvas.Stroke.Color := LStroke;
      Canvas.Stroke.Thickness := 1.0;
    end;
    Canvas.DrawRect(R, 12, 12, AllCorners, 1.0);
    Canvas.Fill.Color := LInk;
    Canvas.Font.Size := 11.0;
    Canvas.Font.Style := [TFontStyle.fsBold];
    Canvas.FillText(R, Format('%s (%d)', [F.Title, F.Count]), False, 1.0, [],
      TTextAlign.Center, TTextAlign.Center);
    LX := R.Right + 8.0;
  end;
  ABodyTop := ARect.Top + 44.0;
end;

procedure THbFmxFacetWaterfall.DrawCard(const Canvas: TCanvas; const R: TRectF;
  const C: THbWaterfallCardData; const Tokens: THbTokens;
  AHovered, AFocused: Boolean);
begin
  if AHovered then
    Canvas.Fill.Color := Tokens.Soft
  else
    Canvas.Fill.Color := Tokens.SurfaceAlt;
  Canvas.FillRect(R, Tokens.RadiusS, Tokens.RadiusS, AllCorners, 1.0);

  if AFocused and (GetEffectiveState = stFocused) then
  begin
    Canvas.Stroke.Color := Tokens.FocusRing;
    Canvas.Stroke.Thickness := 2.0;
  end
  else
  begin
    Canvas.Stroke.Color := Tokens.Border;
    Canvas.Stroke.Thickness := 1.0;
  end;
  Canvas.DrawRect(R, Tokens.RadiusS, Tokens.RadiusS, AllCorners, 1.0);

  Canvas.Fill.Color := Tokens.Ink;
  Canvas.Font.Size := 12.5;
  Canvas.Font.Style := [TFontStyle.fsBold];
  Canvas.FillText(RectF(R.Left + 10, R.Top + 6, R.Right - 64, R.Top + 26),
    C.Title, False, 1.0, [], TTextAlign.Leading, TTextAlign.Center);

  Canvas.Fill.Color := Tokens.InkMuted;
  Canvas.Font.Size := 10.5;
  Canvas.Font.Style := [];
  Canvas.FillText(RectF(R.Right - 62, R.Top + 6, R.Right - 8, R.Top + 26),
    C.TimestampStr, False, 1.0, [], TTextAlign.Trailing, TTextAlign.Center);

  Canvas.Fill.Color := Tokens.InkMuted;
  Canvas.Font.Size := 11.0;
  Canvas.FillText(RectF(R.Left + 10, R.Top + 28, R.Right - 10, R.Bottom - 6),
    C.SummaryText, False, 1.0, [], TTextAlign.Leading, TTextAlign.Center);
end;

procedure THbFmxFacetWaterfall.DrawHbControl(const Canvas: TCanvas;
  const ARect: TRectF; const Tokens: THbTokens);
var
  LBodyTop, LY, LColW: Single;
  I, LVisIdx, LCol: Integer;
  C: THbWaterfallCardData;
  R: TRectF;
  LColY: array[0..3] of Single;
begin
  Canvas.Font.Family := Tokens.FontFamily;
  Canvas.Fill.Kind := TBrushKind.Solid;
  Canvas.Fill.Color := Tokens.Surface;
  Canvas.FillRect(ARect, Tokens.RadiusM, Tokens.RadiusM, AllCorners, 1.0);
  Canvas.Stroke.Kind := TBrushKind.Solid;
  Canvas.Stroke.Color := Tokens.Border;
  Canvas.Stroke.Thickness := 1.0;
  Canvas.DrawRect(ARect, Tokens.RadiusM, Tokens.RadiusM, AllCorners, 1.0);

  DrawFacetBar(Canvas, ARect, Tokens, LBodyTop);

  if GetVisibleCardCount = 0 then
  begin
    SetLength(FCardRects, 0);
    Canvas.Fill.Color := Tokens.InkMuted;
    Canvas.Font.Size := 12.0;
    Canvas.Font.Style := [];
    Canvas.FillText(RectF(ARect.Left + 16, LBodyTop, ARect.Right - 16, ARect.Bottom - 16),
      FDataState.Title + ' · ' + FDataState.StatusSummary, False, 1.0, [],
      TTextAlign.Center, TTextAlign.Center);
    Exit;
  end;

  SetLength(FCardRects, FItems.Count);
  if FVisualLayout = wvlMasonry then
  begin
    LColW := (ARect.Width - 20.0 - (FMasonryColumns - 1) * 8.0) / FMasonryColumns;
    for I := 0 to FMasonryColumns - 1 do
      LColY[I] := LBodyTop;
    LVisIdx := 0;
    for I := 0 to FItems.Count - 1 do
    begin
      C := FItems[I];
      if not IsCategoryVisible(C.CategoryId) then
      begin
        FCardRects[I] := RectF(0, 0, 0, 0);
        Continue;
      end;
      LCol := LVisIdx mod FMasonryColumns;
      R := RectF(ARect.Left + 10.0 + LCol * (LColW + 8.0), LColY[LCol],
        ARect.Left + 10.0 + LCol * (LColW + 8.0) + LColW, LColY[LCol] + 58.0);
      FCardRects[I] := R;
      DrawCard(Canvas, R, C, Tokens, I = FHoverCardIndex, I = FFocusedCardIndex);
      LColY[LCol] := R.Bottom + 8.0;
      Inc(LVisIdx);
    end;
  end
  else
  begin
    LY := LBodyTop;
    for I := 0 to FItems.Count - 1 do
    begin
      C := FItems[I];
      if not IsCategoryVisible(C.CategoryId) then
      begin
        FCardRects[I] := RectF(0, 0, 0, 0);
        Continue;
      end;
      if LY > ARect.Bottom - 12.0 then
        Break;
      if FVisualLayout = wvlTimeline then
      begin
        Canvas.Fill.Color := Tokens.Primary;
        Canvas.FillEllipse(RectF(ARect.Left + 12, LY + 22, ARect.Left + 20, LY + 30), 1.0);
        Canvas.Stroke.Color := Tokens.Border;
        Canvas.Stroke.Thickness := 1.5;
        Canvas.DrawLine(PointF(ARect.Left + 16, LY + 32), PointF(ARect.Left + 16, LY + 62), 1.0);
        R := RectF(ARect.Left + 28, LY, ARect.Right - 10, LY + 54);
      end
      else
        R := RectF(ARect.Left + 10, LY, ARect.Right - 10, LY + 54);
      FCardRects[I] := R;
      DrawCard(Canvas, R, C, Tokens, I = FHoverCardIndex, I = FFocusedCardIndex);
      LY := R.Bottom + 8.0;
    end;
  end;
end;

function THbFmxFacetWaterfall.GetID: string;
begin
  Result := 'tp_facet_waterfall';
end;

function THbFmxFacetWaterfall.GetLevel: THbTouchpointLevel;
begin
  Result := tlStandard;
end;

function THbFmxFacetWaterfall.GetBeforeState: string;
begin
  Result := 'Browsing';
end;

function THbFmxFacetWaterfall.GetAction: string;
begin
  if FFocusedCategoryId <> '' then
    Result := 'FocusFacet'
  else
    Result := 'BrowseWaterfall';
end;

function THbFmxFacetWaterfall.GetAfterState: string;
begin
  Result := 'Filtered';
end;

function THbFmxFacetWaterfall.GetMeasure: TMetricDefinition;
begin
  Result := Default(TMetricDefinition);
  Result.MetricKey := GetID;
  Result.TargetValue := 1.0;
end;

function THbFmxFacetWaterfall.EmitEvidence: TTouchEvidence;
begin
  Result := Default(TTouchEvidence);
  Result.TouchpointId := GetID;
  Result.SurfaceId := 'surface_waterfall';
  Result.TimestampUtc := DateTimeToUnix(TTimeZone.Local.ToUniversalTime(Now), False) * 1000;
  Result.DwellTimeMs := 0;
  Result.Success := True;
  Result.BeforeState := GetBeforeState;
  Result.AfterState := GetAfterState;
  Result.ActionType := GetAction;
  Result.SupportDeflected := True;
end;

procedure THbFmxFacetWaterfall.ExecuteNextAction;
begin
  if FFacets.Count > 0 then
    FocusFacet(FFacets[0].Id);
end;

procedure THbFmxFacetWaterfall.ExecuteFallbackAction;
begin
  ResetFilter;
end;

end.
