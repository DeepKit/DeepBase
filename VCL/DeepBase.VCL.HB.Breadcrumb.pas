{ ============================================================================
  DeepBase.VCL.HB.Breadcrumb - Vector Breadcrumb Navigation Bar

  License: Apache-2.0
  Version: 1.0 (Delphi 13.1 on Win64)
  Description: WP3 THbBreadcrumbBar:
               - Middle-overflow ellipsis collapsing into WP6 THbPopupMenu
               - 1.5px anti-aliased vector chevron separators & SemiBold active tail
               - Five-state pill capsules, Left/Right/Enter/Space keyboard navigation,
                 2px BorderFocus ring, Per-Monitor v2 DIP scaling
  ============================================================================ }

unit DeepBase.VCL.HB.Breadcrumb;

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  System.SysUtils,
  System.Classes,
  System.Types,
  System.UITypes,
  System.Math,
  System.Generics.Collections,
  {$IFDEF MSWINDOWS}
  Winapi.Windows,
  Winapi.Messages,
  Winapi.GDIPAPI,
  Winapi.GDIPOBJ,
  {$ENDIF}
  Vcl.Controls,
  Vcl.Graphics,
  Vcl.Forms,
  DeepBase.HB.Core,
  DeepBase.HB.Breadcrumb.Types,
  DeepBase.HB.Menu.Types,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.RenderInfra,
  DeepBase.VCL.HB.Controls,
  DeepBase.VCL.HB.Menu;

type
  THbBreadcrumbBar = class(THbCustomControl)
  private
    FSegments: TList<THbBreadcrumbSegment>;
    FLayout: THbBreadcrumbLayoutResult;
    FHeightDip: Single;
    FHoveredEntry: Integer;
    FPressedEntry: Integer;
    FFocusedEntry: Integer;
    FOverflowMenu: THbPopupMenu;
    FOnSegmentClick: THbBreadcrumbClickEvent;
    procedure RecalcLayout;
    function MeasureSegmentWidthPx(const ASeg: THbBreadcrumbSegment): Integer;
    function HitTestEntry(X, Y: Integer): Integer;
    procedure ActivateEntry(AEntryIdx: Integer);
    procedure ShowOverflowDropdown(const AEntryRect: TRect);
    procedure HandleOverflowExecute(Sender: TObject; AItem: THbMenuItem);
    procedure MoveFocusEntry(ADelta: Integer);
  protected
    procedure Paint; override;
    procedure Resize; override;
    procedure ChangeScale(M, D: Integer; isDpiChange: Boolean); override;
    procedure UpdateDpiMetrics(ANewPPI: Integer); override;
    procedure ThemeChanged; override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;
    procedure CMMouseLeave(var Message: TMessage); message CM_MOUSELEAVE;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure SetBounds(ALeft, ATop, AWidth, AHeight: Integer); override;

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
    property Visible;
    property TabStop default True;
    property OnSegmentClick: THbBreadcrumbClickEvent read FOnSegmentClick write FOnSegmentClick;
  end;

implementation

constructor THbBreadcrumbBar.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  ControlStyle := ControlStyle + [csOpaque];
  DoubleBuffered := True;
  TabStop := True;
  FHeightDip := 32.0;
  FSegments := TList<THbBreadcrumbSegment>.Create;
  FOverflowMenu := THbPopupMenu.Create(Self);
  FOverflowMenu.OnItemExecute := HandleOverflowExecute;
  FHoveredEntry := -1;
  FPressedEntry := -1;
  FFocusedEntry := -1;
  Height := ScalePixels(FHeightDip);
end;

destructor THbBreadcrumbBar.Destroy;
begin
  FreeAndNil(FSegments);
  inherited Destroy;
end;

procedure THbBreadcrumbBar.SetSegments(const ASegments: TArray<THbBreadcrumbSegment>);
var
  LSeg: THbBreadcrumbSegment;
begin
  FSegments.Clear;
  for LSeg in ASegments do
    FSegments.Add(LSeg);
  FFocusedEntry := -1;
  RecalcLayout;
  Invalidate;
end;

function THbBreadcrumbBar.AddSegment(const ASegment: THbBreadcrumbSegment): Integer;
begin
  Result := FSegments.Add(ASegment);
  RecalcLayout;
  Invalidate;
end;

procedure THbBreadcrumbBar.RemoveSegment(AIndex: Integer);
begin
  if (AIndex < 0) or (AIndex >= FSegments.Count) then Exit;
  FSegments.Delete(AIndex);
  FFocusedEntry := -1;
  RecalcLayout;
  Invalidate;
end;

procedure THbBreadcrumbBar.ClearSegments;
begin
  FSegments.Clear;
  FFocusedEntry := -1;
  RecalcLayout;
  Invalidate;
end;

function THbBreadcrumbBar.SegmentCount: Integer; begin Result := FSegments.Count; end;

function THbBreadcrumbBar.GetSegment(AIndex: Integer): THbBreadcrumbSegment;
begin
  if (AIndex < 0) or (AIndex >= FSegments.Count) then
    raise EHbBreadcrumbException.CreateFmt('面包屑段索引越界: %d', [AIndex]);
  Result := FSegments[AIndex];
end;

function THbBreadcrumbBar.GetLayoutResult: THbBreadcrumbLayoutResult;
begin
  Result := FLayout;
end;

function THbBreadcrumbBar.GetAccessiblePathText: string;
var
  I: Integer;
begin
  Result := '';
  for I := 0 to FSegments.Count - 1 do
  begin
    if I > 0 then Result := Result + ' / ';
    Result := Result + FSegments[I].Caption;
  end;
end;

function THbBreadcrumbBar.MeasureSegmentWidthPx(const ASeg: THbBreadcrumbSegment): Integer;
var
  LPPI, I: Integer;
  LTextDip, LExtra: Single;
begin
  LPPI := Max(96, GetControlPPI);
  LExtra := 20.0;
  if ASeg.IconName <> '' then
    LExtra := LExtra + 18.0;
  LTextDip := 0.0;
  for I := 1 to Length(ASeg.Caption) do
    if Ord(ASeg.Caption[I]) > 255 then
      LTextDip := LTextDip + 14.5
    else
      LTextDip := LTextDip + 8.2;
  Result := Max(THbBreadcrumbLayoutMath.ScaleDipToPx(32.0, LPPI),
    THbBreadcrumbLayoutMath.ScaleDipToPx(LTextDip + LExtra, LPPI));
end;

procedure THbBreadcrumbBar.RecalcLayout;
var
  LArr: TArray<THbBreadcrumbSegment>;
  LWidths: TArray<Integer>;
  I: Integer;
begin
  LArr := FSegments.ToArray;
  SetLength(LWidths, Length(LArr));
  for I := 0 to High(LArr) do
    LWidths[I] := MeasureSegmentWidthPx(LArr[I]);
  FLayout := THbBreadcrumbLayoutMath.ComputeLayout(LArr, LWidths, Width, Height, GetControlPPI);
  if FFocusedEntry >= Length(FLayout.Entries) then
    FFocusedEntry := High(FLayout.Entries);
end;

function THbBreadcrumbBar.HitTestEntry(X, Y: Integer): Integer;
var
  I: Integer;
  Pt: TPoint;
begin
  Result := -1;
  Pt := Point(X, Y);
  for I := 0 to High(FLayout.Entries) do
    if PtInRect(FLayout.Entries[I].BoundsPx, Pt) then
      Exit(I);
end;

procedure THbBreadcrumbBar.HandleOverflowExecute(Sender: TObject; AItem: THbMenuItem);
var
  LSegIdx: Integer;
begin
  if Assigned(AItem) then
  begin
    LSegIdx := Integer(AItem.Tag);
    if (LSegIdx >= 0) and (LSegIdx < FSegments.Count) and FSegments[LSegIdx].Enabled then
      if Assigned(FOnSegmentClick) then
        FOnSegmentClick(Self, LSegIdx, FSegments[LSegIdx]);
  end;
end;

procedure THbBreadcrumbBar.ShowOverflowDropdown(const AEntryRect: TRect);
var
  LIdx: Integer;
  LMItem: THbMenuItem;
  LPt: TPoint;
begin
  if Length(FLayout.CollapsedIndices) = 0 then Exit;
  FOverflowMenu.Clear;
  for LIdx in FLayout.CollapsedIndices do
  begin
    if (LIdx < 0) or (LIdx >= FSegments.Count) then Continue;
    LMItem := FOverflowMenu.AddItem(FSegments[LIdx].Id, FSegments[LIdx].Caption);
    LMItem.IconName := FSegments[LIdx].IconName;
    LMItem.Enabled := FSegments[LIdx].Enabled;
    LMItem.Tag := LIdx;
  end;
  LPt := ClientToScreen(Point(AEntryRect.Left, Height));
  FOverflowMenu.Popup(LPt.X, LPt.Y);
end;

procedure THbBreadcrumbBar.ActivateEntry(AEntryIdx: Integer);
var
  LE: THbBreadcrumbDisplayEntry;
begin
  if (AEntryIdx < 0) or (AEntryIdx >= Length(FLayout.Entries)) then Exit;
  LE := FLayout.Entries[AEntryIdx];
  if not LE.Enabled then Exit;
  if LE.IsEllipsis then
    ShowOverflowDropdown(LE.BoundsPx)
  else if (LE.SegmentIndex >= 0) and (LE.SegmentIndex < FSegments.Count) then
    if Assigned(FOnSegmentClick) then
      FOnSegmentClick(Self, LE.SegmentIndex, FSegments[LE.SegmentIndex]);
end;

function THbBreadcrumbBar.SimulateEntryClick(AEntryIdx: Integer): Boolean;
begin
  if (AEntryIdx < 0) or (AEntryIdx >= Length(FLayout.Entries)) or
     (not FLayout.Entries[AEntryIdx].Enabled) then
    Exit(False);
  ActivateEntry(AEntryIdx);
  Result := True;
end;

procedure THbBreadcrumbBar.MoveFocusEntry(ADelta: Integer);
var
  LCount, I, LIdx: Integer;
begin
  LCount := Length(FLayout.Entries);
  if LCount = 0 then Exit;
  LIdx := FFocusedEntry;
  for I := 0 to LCount - 1 do
  begin
    if LIdx < 0 then
    begin
      if ADelta > 0 then LIdx := 0 else LIdx := LCount - 1;
    end
    else
      LIdx := (LIdx + ADelta + LCount) mod LCount;
    if FLayout.Entries[LIdx].Enabled then
    begin
      FFocusedEntry := LIdx;
      Invalidate;
      Exit;
    end;
  end;
end;

function THbBreadcrumbBar.HandleNavigationKey(AKey: Word): Boolean;
begin
  Result := False;
  case AKey of
    VK_LEFT: begin MoveFocusEntry(-1); Result := True; end;
    VK_RIGHT: begin MoveFocusEntry(1); Result := True; end;
    VK_RETURN, VK_SPACE:
    begin
      if FFocusedEntry >= 0 then
      begin
        ActivateEntry(FFocusedEntry);
        Result := True;
      end;
    end;
  end;
end;

procedure THbBreadcrumbBar.SetBounds(ALeft, ATop, AWidth, AHeight: Integer);
begin
  inherited SetBounds(ALeft, ATop, AWidth, AHeight);
  if Assigned(FSegments) then
    RecalcLayout;
end;

procedure THbBreadcrumbBar.Resize;
begin
  inherited Resize;
  RecalcLayout;
  Invalidate;
end;

procedure THbBreadcrumbBar.ChangeScale(M, D: Integer; isDpiChange: Boolean);
begin
  inherited ChangeScale(M, D, isDpiChange);
  if isDpiChange then
    UpdateDpiMetrics(GetControlPPI);
end;

procedure THbBreadcrumbBar.UpdateDpiMetrics(ANewPPI: Integer);
begin
  inherited UpdateDpiMetrics(ANewPPI);
  Height := Max(24, THbBreadcrumbLayoutMath.ScaleDipToPx(FHeightDip, ANewPPI));
  RecalcLayout;
  Invalidate;
end;

procedure THbBreadcrumbBar.ThemeChanged;
begin
  inherited ThemeChanged;
  Invalidate;
end;

procedure THbBreadcrumbBar.MouseMove(Shift: TShiftState; X, Y: Integer);
var
  LIdx: Integer;
begin
  inherited MouseMove(Shift, X, Y);
  LIdx := HitTestEntry(X, Y);
  if (LIdx >= 0) and FLayout.Entries[LIdx].Enabled then
    Cursor := crHandPoint
  else
    Cursor := crDefault;
  if LIdx <> FHoveredEntry then
  begin
    FHoveredEntry := LIdx;
    Invalidate;
  end;
end;

procedure THbBreadcrumbBar.CMMouseLeave(var Message: TMessage);
begin
  inherited;
  if FHoveredEntry <> -1 then
  begin
    FHoveredEntry := -1;
    Cursor := crDefault;
    Invalidate;
  end;
end;

procedure THbBreadcrumbBar.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  LIdx: Integer;
begin
  inherited MouseDown(Button, Shift, X, Y);
  if CanFocus and Showing then SetFocus;
  if Button <> mbLeft then Exit;
  LIdx := HitTestEntry(X, Y);
  FPressedEntry := LIdx;
  if LIdx >= 0 then FFocusedEntry := LIdx;
  Invalidate;
end;

procedure THbBreadcrumbBar.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  LIdx: Integer;
begin
  inherited MouseUp(Button, Shift, X, Y);
  if Button <> mbLeft then Exit;
  LIdx := HitTestEntry(X, Y);
  if (LIdx >= 0) and (LIdx = FPressedEntry) then
    ActivateEntry(LIdx);
  FPressedEntry := -1;
  Invalidate;
end;

procedure THbBreadcrumbBar.KeyDown(var Key: Word; Shift: TShiftState);
begin
  inherited KeyDown(Key, Shift);
  if HandleNavigationKey(Key) then
    Key := 0;
end;

procedure THbBreadcrumbBar.Paint;
{$IFDEF MSWINDOWS}
var
  LG: TGPGraphics;
  LTokens: THbTokens;
  LFontReg, LFontBold: TGPFont;
  I: Integer;
  LE: THbBreadcrumbDisplayEntry;
  LR, LIconR, LTextR: TGPRectF;
  LPath: TGPGraphicsPath;
  LAlpha: Byte;
  LInk: TAlphaColor;
  LChevX, LChevY, LArm: Single;
  LPenChev: TGPPen;
  LFmt: TGPStringFormat;
{$ENDIF}
begin
  {$IFDEF MSWINDOWS}
  LTokens := GetTokens;
  LG := TGPGraphics.Create(Canvas.Handle);
  try
    LG.SetSmoothingMode(SmoothingModeAntiAlias);
    LG.SetPixelOffsetMode(PixelOffsetModeHighQuality);
    LG.SetTextRenderingHint(TextRenderingHintClearTypeGridFit);
    EraseBackground(LG);

    LFontReg := GetCachedFont(LTokens.FontFamily, ScaleDIP(LTokens.SizeS), FontStyleRegular);
    LFontBold := GetCachedFont(LTokens.FontFamily, ScaleDIP(LTokens.SizeS), FontStyleBold);
    LPenChev := TGPPen.Create(HbColorToARGB(LTokens.InkMuted, 175), Max(1.2, ScaleDIP(1.5)));
    LFmt := TGPStringFormat.Create(StringFormatFlagsNoWrap);
    try
      LFmt.SetAlignment(StringAlignmentCenter);
      LFmt.SetLineAlignment(StringAlignmentCenter);
      LFmt.SetTrimming(StringTrimmingEllipsisCharacter);
      LPenChev.SetStartCap(LineCapRound);
      LPenChev.SetEndCap(LineCapRound);

      for I := 0 to High(FLayout.Entries) do
      begin
        LE := FLayout.Entries[I];
        LR := MakeRect(Single(LE.BoundsPx.Left) + 0.5, Single(LE.BoundsPx.Top) + 0.5,
          Max(8.0, Single(LE.BoundsPx.Width) - 1.0), Max(8.0, Single(LE.BoundsPx.Height) - 1.0));
        if LE.Enabled then LAlpha := 255 else LAlpha := 102;

        if LE.Enabled and ((I = FHoveredEntry) or (I = FPressedEntry)) then
        begin
          LPath := HbCreateRoundRectPath(LR, ScaleDIP(6.0));
          try
            if I = FPressedEntry then
              LG.FillPath(THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(LTokens.Sunken)), LPath)
            else
              LG.FillPath(THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(LTokens.Soft)), LPath);
          finally LPath.Free; end;
        end;

        if LE.IsActive then LInk := LTokens.Ink else LInk := LTokens.InkMuted;
        LTextR := LR;
        if LE.IconName <> '' then
        begin
          LIconR := MakeRect(LR.X + ScaleDIP(6.0), LR.Y + (LR.Height - ScaleDIP(13.0)) * 0.5,
            ScaleDIP(13.0), ScaleDIP(13.0));
          HbDrawVectorIcon(LG, LIconR, LE.IconName, HbColorWithAlpha(LInk, LAlpha), ScaleDIP(1.3));
          LTextR := MakeRect(LR.X + ScaleDIP(21.0), LR.Y, Max(8.0, LR.Width - ScaleDIP(23.0)), LR.Height);
        end;

        if LE.IsActive then
          LG.DrawString(LE.Caption, Length(LE.Caption), LFontBold, LTextR,
            LFmt, THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(LInk, LAlpha)))
        else
          LG.DrawString(LE.Caption, Length(LE.Caption), LFontReg, LTextR,
            LFmt, THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(LInk, LAlpha)));

        if Focused and (I = FFocusedEntry) then
          DrawFocusRing(LG, LR, ScaleDIP(6.0));

        // 1.5px anti-aliased vector chevron separator between entries
        if I < High(FLayout.Entries) then
        begin
          LChevX := LR.X + LR.Width + ScaleDIP(8.0);
          LChevY := LR.Y + LR.Height * 0.5;
          LArm := ScaleDIP(3.2);
          LG.DrawLine(LPenChev, LChevX - LArm * 0.6, LChevY - LArm, LChevX + LArm * 0.6, LChevY);
          LG.DrawLine(LPenChev, LChevX + LArm * 0.6, LChevY, LChevX - LArm * 0.6, LChevY + LArm);
        end;
      end;
    finally
      LFmt.Free;
      LPenChev.Free;
    end;
  finally
    LG.Free;
  end;
  {$ENDIF}
end;

end.
