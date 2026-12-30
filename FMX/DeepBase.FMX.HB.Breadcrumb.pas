{ 1. 复用检查：现有最近邻是 DeepBase/VCL/DeepBase.VCL.HB.Breadcrumb.pas:THbBreadcrumbBar 与 DeepBase/Core/DeepBase.HB.Breadcrumb.Types.pas:THbBreadcrumbLayoutMath（实际读取）。
  2. 不复用理由：VCL 版本依赖 Winapi.GDIPOBJ / THbPopupMenu，无法用于 FireMonkey 跨平台界面；核心数学模型不含矢量渲染与键盘焦点态。
  3. 落位：DeepBase/FMX/ 既有 Layout 条目（同级 DeepBase.FMX.HB.Controls.pas / Choice.pas）。 }

unit DeepBase.FMX.HB.Breadcrumb;

interface

uses
  System.SysUtils,
  System.Classes,
  System.Types,
  System.UITypes,
  System.Math,
  System.Generics.Collections,
  FMX.Types,
  FMX.Controls,
  FMX.Graphics,
  DeepBase.HB.Core,
  DeepBase.HB.Breadcrumb.Types,
  DeepBase.FMX.HB.Theme,
  DeepBase.FMX.HB.Controls,
  DeepBase.FMX.HB.Controls.Primitives;

type
  THbFmxBreadcrumbOverflowEvent = procedure(Sender: TObject;
    const ACollapsedIndices: TArray<Integer>;
    const ACollapsedSegments: TArray<THbBreadcrumbSegment>) of object;

  /// <summary>
  /// Cross-platform FMX vector breadcrumb bar consuming THbBreadcrumbLayoutMath:
  /// middle-ellipsis collapsing, 1.5px vector chevron separators, 5-state pill
  /// capsules, Left/Right/Enter/Space keyboard nav, and 2px Tokens.FocusRing.
  /// </summary>
  THbFmxBreadcrumbBar = class(THbFmxControl)
  private
    FSegments: TList<THbBreadcrumbSegment>;
    FLayout: THbBreadcrumbLayoutResult;
    FHeightDip: Single;
    FHoveredEntry: Integer;
    FPressedEntry: Integer;
    FFocusedEntry: Integer;
    FOnSegmentClick: THbBreadcrumbClickEvent;
    FOnOverflowSelect: THbFmxBreadcrumbOverflowEvent;

    procedure RecalcLayout;
    function MeasureSegmentWidthPx(const ASeg: THbBreadcrumbSegment): Integer;
    function HitTestEntry(X, Y: Single): Integer;
    procedure ActivateEntry(AEntryIdx: Integer);
    procedure MoveFocusEntry(ADelta: Integer);
    procedure DrawChevron(const Canvas: TCanvas; AX, ACenterY: Single;
      AColor: TAlphaColor);
  protected
    procedure Resize; override;
    procedure DrawHbControl(const Canvas: TCanvas; const ARect: TRectF;
      const Tokens: THbTokens); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Single); override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState;
      X, Y: Single); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState;
      X, Y: Single); override;
    procedure DoMouseLeave; override;
    procedure KeyDown(var Key: Word; var KeyChar: WideChar;
      Shift: TShiftState); override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    procedure SetSegments(const ASegments: TArray<THbBreadcrumbSegment>);
    function AddSegment(const ASegment: THbBreadcrumbSegment): Integer;
    procedure RemoveSegment(AIndex: Integer);
    procedure ClearSegments;
    function SegmentCount: Integer;
    function GetSegment(AIndex: Integer): THbBreadcrumbSegment;
    function GetLayoutResult: THbBreadcrumbLayoutResult;
    function GetAccessiblePathText: string;
    function HandleNavigationKey(AKey: Word): Boolean;
    function SimulateEntryClick(AEntryIdx: Integer): Boolean;

    property FocusedEntryIndex: Integer read FFocusedEntry write FFocusedEntry;
    property HeightDip: Single read FHeightDip;
  published
    property Align;
    property Anchors;
    property Enabled;
    property TabOrder;
    property TabStop;
    property Visible;
    property OnSegmentClick: THbBreadcrumbClickEvent
      read FOnSegmentClick write FOnSegmentClick;
    property OnOverflowSelect: THbFmxBreadcrumbOverflowEvent
      read FOnOverflowSelect write FOnOverflowSelect;
  end;

  THbBreadcrumbBar = THbFmxBreadcrumbBar;

implementation

{ THbFmxBreadcrumbBar }

constructor THbFmxBreadcrumbBar.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FSegments := TList<THbBreadcrumbSegment>.Create;
  FHeightDip := 32.0;
  FHoveredEntry := -1;
  FPressedEntry := -1;
  FFocusedEntry := -1;
  CanFocus := True;
  TabStop := True;
  Cursor := crHandPoint;
  Width := 480;
  Height := FHeightDip;
end;

destructor THbFmxBreadcrumbBar.Destroy;
begin
  FreeAndNil(FSegments);
  inherited Destroy;
end;

function THbFmxBreadcrumbBar.MeasureSegmentWidthPx(
  const ASeg: THbBreadcrumbSegment): Integer;
var
  LPad: Integer;
begin
  LPad := 18;
  if ASeg.IconName <> '' then
    Inc(LPad, 16);
  Result := Max(36, Round(Length(ASeg.Caption) * 8.4 + LPad));
end;

procedure THbFmxBreadcrumbBar.RecalcLayout;
var
  LSegs: TArray<THbBreadcrumbSegment>;
  LWidths: TArray<Integer>;
  I: Integer;
begin
  LSegs := FSegments.ToArray;
  SetLength(LWidths, Length(LSegs));
  for I := 0 to High(LSegs) do
    LWidths[I] := MeasureSegmentWidthPx(LSegs[I]);
  FLayout := THbBreadcrumbLayoutMath.ComputeLayout(LSegs, LWidths,
    Max(60, Round(Width)), Max(24, Round(Height)), 96);
  if (FFocusedEntry >= Length(FLayout.Entries)) then
    FFocusedEntry := High(FLayout.Entries);
end;

procedure THbFmxBreadcrumbBar.Resize;
begin
  inherited Resize;
  RecalcLayout;
end;

procedure THbFmxBreadcrumbBar.SetSegments(
  const ASegments: TArray<THbBreadcrumbSegment>);
var
  LSeg: THbBreadcrumbSegment;
begin
  FSegments.Clear;
  for LSeg in ASegments do
    FSegments.Add(LSeg);
  FFocusedEntry := -1;
  RecalcLayout;
  Repaint;
end;

function THbFmxBreadcrumbBar.AddSegment(
  const ASegment: THbBreadcrumbSegment): Integer;
begin
  Result := FSegments.Add(ASegment);
  RecalcLayout;
  Repaint;
end;

procedure THbFmxBreadcrumbBar.RemoveSegment(AIndex: Integer);
begin
  if (AIndex < 0) or (AIndex >= FSegments.Count) then
    Exit;
  FSegments.Delete(AIndex);
  FFocusedEntry := -1;
  RecalcLayout;
  Repaint;
end;

procedure THbFmxBreadcrumbBar.ClearSegments;
begin
  FSegments.Clear;
  FFocusedEntry := -1;
  RecalcLayout;
  Repaint;
end;

function THbFmxBreadcrumbBar.SegmentCount: Integer;
begin
  Result := FSegments.Count;
end;

function THbFmxBreadcrumbBar.GetSegment(AIndex: Integer): THbBreadcrumbSegment;
begin
  if (AIndex >= 0) and (AIndex < FSegments.Count) then
    Result := FSegments[AIndex]
  else
    Result := Default(THbBreadcrumbSegment);
end;

function THbFmxBreadcrumbBar.GetLayoutResult: THbBreadcrumbLayoutResult;
begin
  RecalcLayout;
  Result := FLayout;
end;

function THbFmxBreadcrumbBar.GetAccessiblePathText: string;
var
  I: Integer;
begin
  Result := '';
  for I := 0 to FSegments.Count - 1 do
  begin
    if I > 0 then
      Result := Result + ' / ';
    Result := Result + FSegments[I].Caption;
  end;
end;

function THbFmxBreadcrumbBar.HitTestEntry(X, Y: Single): Integer;
var
  I: Integer;
  LR: TRect;
begin
  Result := -1;
  for I := 0 to High(FLayout.Entries) do
  begin
    LR := FLayout.Entries[I].BoundsPx;
    if RectF(LR.Left, LR.Top, LR.Right, LR.Bottom).Contains(PointF(X, Y)) then
      Exit(I);
  end;
end;

procedure THbFmxBreadcrumbBar.ActivateEntry(AEntryIdx: Integer);
var
  LEntry: THbBreadcrumbDisplayEntry;
  LCollapsedSegs: TArray<THbBreadcrumbSegment>;
  I, LSegIdx: Integer;
begin
  if (AEntryIdx < 0) or (AEntryIdx > High(FLayout.Entries)) then
    Exit;
  LEntry := FLayout.Entries[AEntryIdx];
  if not LEntry.Enabled then
    Exit;
  if LEntry.IsEllipsis then
  begin
    SetLength(LCollapsedSegs, Length(FLayout.CollapsedIndices));
    for I := 0 to High(FLayout.CollapsedIndices) do
    begin
      LSegIdx := FLayout.CollapsedIndices[I];
      if (LSegIdx >= 0) and (LSegIdx < FSegments.Count) then
        LCollapsedSegs[I] := FSegments[LSegIdx];
    end;
    if Assigned(FOnOverflowSelect) then
      FOnOverflowSelect(Self, FLayout.CollapsedIndices, LCollapsedSegs);
  end
  else if (LEntry.SegmentIndex >= 0) and (LEntry.SegmentIndex < FSegments.Count) then
  begin
    if Assigned(FOnSegmentClick) then
      FOnSegmentClick(Self, LEntry.SegmentIndex, FSegments[LEntry.SegmentIndex]);
  end;
end;

procedure THbFmxBreadcrumbBar.MoveFocusEntry(ADelta: Integer);
var
  LCount: Integer;
begin
  LCount := Length(FLayout.Entries);
  if LCount = 0 then
  begin
    FFocusedEntry := -1;
    Exit;
  end;
  if FFocusedEntry < 0 then
  begin
    if ADelta >= 0 then
      FFocusedEntry := 0
    else
      FFocusedEntry := LCount - 1;
  end
  else
    FFocusedEntry := EnsureRange(FFocusedEntry + ADelta, 0, LCount - 1);
  Repaint;
end;

function THbFmxBreadcrumbBar.HandleNavigationKey(AKey: Word): Boolean;
begin
  Result := False;
  RecalcLayout;
  case AKey of
    vkLeft:
      begin
        MoveFocusEntry(-1);
        Result := True;
      end;
    vkRight:
      begin
        MoveFocusEntry(1);
        Result := True;
      end;
    vkReturn, vkSpace:
      if (FFocusedEntry >= 0) and (FFocusedEntry <= High(FLayout.Entries)) then
      begin
        ActivateEntry(FFocusedEntry);
        Result := True;
      end;
  end;
end;

function THbFmxBreadcrumbBar.SimulateEntryClick(AEntryIdx: Integer): Boolean;
begin
  RecalcLayout;
  if (AEntryIdx < 0) or (AEntryIdx > High(FLayout.Entries)) then
    Exit(False);
  if not FLayout.Entries[AEntryIdx].Enabled then
    Exit(False);
  FFocusedEntry := AEntryIdx;
  ActivateEntry(AEntryIdx);
  Repaint;
  Result := True;
end;

procedure THbFmxBreadcrumbBar.MouseMove(Shift: TShiftState; X, Y: Single);
var
  LIdx: Integer;
begin
  inherited;
  if not Enabled then
    Exit;
  LIdx := HitTestEntry(X, Y);
  if LIdx <> FHoveredEntry then
  begin
    FHoveredEntry := LIdx;
    Repaint;
  end;
end;

procedure THbFmxBreadcrumbBar.MouseDown(Button: TMouseButton;
  Shift: TShiftState; X, Y: Single);
begin
  inherited;
  if (not Enabled) or (Button <> TMouseButton.mbLeft) then
    Exit;
  if CanFocus then
    SetFocus;
  FPressedEntry := HitTestEntry(X, Y);
  if FPressedEntry >= 0 then
    FFocusedEntry := FPressedEntry;
  Repaint;
end;

procedure THbFmxBreadcrumbBar.MouseUp(Button: TMouseButton; Shift: TShiftState;
  X, Y: Single);
var
  LIdx, LOld: Integer;
begin
  inherited;
  LOld := FPressedEntry;
  FPressedEntry := -1;
  if (not Enabled) or (Button <> TMouseButton.mbLeft) then
  begin
    Repaint;
    Exit;
  end;
  LIdx := HitTestEntry(X, Y);
  if (LIdx >= 0) and (LIdx = LOld) then
    ActivateEntry(LIdx);
  Repaint;
end;

procedure THbFmxBreadcrumbBar.DoMouseLeave;
begin
  inherited;
  if (FHoveredEntry <> -1) or (FPressedEntry <> -1) then
  begin
    FHoveredEntry := -1;
    FPressedEntry := -1;
    Repaint;
  end;
end;

procedure THbFmxBreadcrumbBar.KeyDown(var Key: Word; var KeyChar: WideChar;
  Shift: TShiftState);
begin
  if Enabled and HandleNavigationKey(Key) then
    Key := 0
  else
    inherited;
end;

procedure THbFmxBreadcrumbBar.DrawChevron(const Canvas: TCanvas;
  AX, ACenterY: Single; AColor: TAlphaColor);
var
  LPath: TPathData;
begin
  LPath := TPathData.Create;
  try
    LPath.MoveTo(PointF(AX - 2.5, ACenterY - 4.0));
    LPath.LineTo(PointF(AX + 2.0, ACenterY));
    LPath.LineTo(PointF(AX - 2.5, ACenterY + 4.0));
    Canvas.Stroke.Kind := TBrushKind.Solid;
    Canvas.Stroke.Color := AColor;
    Canvas.Stroke.Thickness := 1.5;
    Canvas.Stroke.Cap := TStrokeCap.Round;
    Canvas.Stroke.Join := TStrokeJoin.Round;
    Canvas.DrawPath(LPath, 1.0);
  finally
    LPath.Free;
  end;
end;

procedure THbFmxBreadcrumbBar.DrawHbControl(const Canvas: TCanvas;
  const ARect: TRectF; const Tokens: THbTokens);
var
  I: Integer;
  LEntry: THbBreadcrumbDisplayEntry;
  LPillR: TRectF;
  LFill, LInk: TAlphaColor;
  LAlpha: Single;
  LState: THbControlState;
begin
  RecalcLayout;
  LState := GetEffectiveState;
  Canvas.Font.Family := Tokens.FontFamily;

  Canvas.Fill.Kind := TBrushKind.Solid;
  Canvas.Fill.Color := Tokens.SurfaceAlt;
  Canvas.FillRect(ARect, Tokens.RadiusS, Tokens.RadiusS, AllCorners, 1.0);
  Canvas.Stroke.Kind := TBrushKind.Solid;
  Canvas.Stroke.Color := Tokens.Border;
  Canvas.Stroke.Thickness := 1.0;
  Canvas.DrawRect(ARect, Tokens.RadiusS, Tokens.RadiusS, AllCorners, 1.0);

  for I := 0 to High(FLayout.Entries) do
  begin
    LEntry := FLayout.Entries[I];
    LPillR := RectF(ARect.Left + LEntry.BoundsPx.Left,
      ARect.Top + LEntry.BoundsPx.Top,
      ARect.Left + LEntry.BoundsPx.Right,
      ARect.Top + LEntry.BoundsPx.Bottom);

    LAlpha := IfThen(Enabled and LEntry.Enabled, 1.0, 0.45);
    LFill := TAlphaColors.Null;
    if LEntry.IsActive then
      LInk := Tokens.Ink
    else
      LInk := Tokens.InkMuted;

    if (I = FPressedEntry) and LEntry.Enabled and Enabled then
      LFill := HbScaleAlpha(Tokens.Primary, 0.16)
    else if (I = FHoveredEntry) and LEntry.Enabled and Enabled then
    begin
      LFill := Tokens.Soft;
      LInk := Tokens.Primary;
    end
    else if LEntry.IsActive then
      LFill := Tokens.Surface;

    if LFill <> TAlphaColors.Null then
    begin
      Canvas.Fill.Color := LFill;
      Canvas.FillRect(LPillR, 6, 6, AllCorners, LAlpha);
    end;

    if (I = FFocusedEntry) and (LState = stFocused) then
    begin
      Canvas.Stroke.Color := Tokens.FocusRing;
      Canvas.Stroke.Thickness := 2.0;
      Canvas.DrawRect(LPillR, 6, 6, AllCorners, 1.0);
    end;

    Canvas.Fill.Color := LInk;
    Canvas.Font.Size := 12.0;
    if LEntry.IsActive then
      Canvas.Font.Style := [TFontStyle.fsBold]
    else
      Canvas.Font.Style := [];
    Canvas.FillText(LPillR, LEntry.Caption, False, LAlpha, [],
      TTextAlign.Center, TTextAlign.Center);

    if I < High(FLayout.Entries) then
      DrawChevron(Canvas, LPillR.Right + 8.0,
        (LPillR.Top + LPillR.Bottom) * 0.5, Tokens.InkMuted);
  end;
end;

end.
