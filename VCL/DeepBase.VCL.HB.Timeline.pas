{ ============================================================================
  DeepBase.VCL.HB.Timeline - Three-Layer Explicit Drill-Down Timeline Strip

  License: Apache-2.0
  Version: 1.0 (Delphi 13.1 on Win64)
  Description: WP7 THbTimelineStrip (co-built with AsWish v0.3.2 & DeepRW):
               - Top 3.0 DIP 3-color semantic band (Indigo / Cyan / Amber)
               - Compact header: 3-state layer pills + breadcrumb + Up/Drill/Play/Lock/Collapse
               - Anti-misdrill: click selects only; double-click/Enter drills down; Esc returns
               - LockedLayer interception with OnLockedBlocked callback
               - Playback stepping cursor & one-click Collapsed focus mode
  ============================================================================ }

unit DeepBase.VCL.HB.Timeline;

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
  DeepBase.HB.PerfTier,
  DeepBase.HB.Timeline.Types,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.RenderInfra,
  DeepBase.VCL.HB.Controls;

type
  THbTimelineStrip = class(THbCustomControl)
  private
    FModel: THbTimelineModel;
    FExpandedHeightDip: Single;
    FCollapsedHeightDip: Single;
    FBandHeightDip: Single;
    FHeaderHeightDip: Single;
    FPlayAnimId: Integer;
    FLayerPillRects: array[THbTimelineLayer] of TRect;
    FBtnUpRect: TRect;
    FBtnDrillRect: TRect;
    FBtnPlayRect: TRect;
    FBtnLockRect: TRect;
    FBtnCollapseRect: TRect;
    FNodeRects: TList<TRect>;
    FHoveredNode: Integer;
    FOnNodeSelect: THbTimelineNodeSelectEvent;
    FOnLayerChanged: THbTimelineLayerChangedEvent;
    FOnLockedBlocked: THbTimelineLockedBlockedEvent;
    FOnCollapsedChanged: TNotifyEvent;
    function GetLayer: THbTimelineLayer;
    function GetSelectedIndex: Integer;
    function GetLockedLayer: Boolean;
    procedure SetLockedLayer(AValue: Boolean);
    function GetCollapsed: Boolean;
    procedure SetCollapsed(AValue: Boolean);
    function GetIsPlaying: Boolean;
    function GetPlayIntervalMs: Integer;
    procedure SetPlayIntervalMs(AValue: Integer);
    function GetBreadcrumbText: string;
    procedure UpdateHeightForState;
    procedure RecalcRects;
    procedure EmitNodeSelect;
    procedure OnPlayTick(ADeltaMs: Double);
    procedure UpdatePlaySubscription;
    function HitTestNode(X, Y: Integer): Integer;
  protected
    procedure Paint; override;
    procedure Resize; override;
    procedure ChangeScale(M, D: Integer; isDpiChange: Boolean); override;
    procedure UpdateDpiMetrics(ANewPPI: Integer); override;
    procedure ThemeChanged; override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure DblClick; override;
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;
    procedure CMMouseLeave(var Message: TMessage); message CM_MOUSELEAVE;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    procedure SetRoots(const ARoots: TArray<THbTimelineNode>);
    function SelectNode(AIndex: Integer): Boolean;
    function DrillDown: Boolean;
    function DrillUp: Boolean;
    function SwitchLayer(ATargetLayer: THbTimelineLayer): Boolean;
    procedure StartPlay;
    procedure StopPlay;
    function StepNext: Boolean;
    function HandleKeyForTest(AKey: Word): Boolean;
    function CurrentLayerAccentColor: TAlphaColor;

    property Model: THbTimelineModel read FModel;
    property Layer: THbTimelineLayer read GetLayer;
    property SelectedIndex: Integer read GetSelectedIndex;
    property BreadcrumbText: string read GetBreadcrumbText;
    property IsPlaying: Boolean read GetIsPlaying;
  published
    property Align;
    property Anchors;
    property Enabled;
    property Visible;
    property TabStop default True;
    property LockedLayer: Boolean read GetLockedLayer write SetLockedLayer default False;
    property Collapsed: Boolean read GetCollapsed write SetCollapsed default False;
    property PlayIntervalMs: Integer read GetPlayIntervalMs write SetPlayIntervalMs default 900;
    property OnNodeSelect: THbTimelineNodeSelectEvent read FOnNodeSelect write FOnNodeSelect;
    property OnLayerChanged: THbTimelineLayerChangedEvent read FOnLayerChanged write FOnLayerChanged;
    property OnLockedBlocked: THbTimelineLockedBlockedEvent read FOnLockedBlocked write FOnLockedBlocked;
    property OnCollapsedChanged: TNotifyEvent read FOnCollapsedChanged write FOnCollapsedChanged;
  end;

implementation

constructor THbTimelineStrip.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  ControlStyle := ControlStyle + [csOpaque];
  DoubleBuffered := True;
  TabStop := True;
  FModel := THbTimelineModel.Create;
  FNodeRects := TList<TRect>.Create;
  FExpandedHeightDip := 104.0;
  FCollapsedHeightDip := 31.0;
  FBandHeightDip := 3.0;
  FHeaderHeightDip := 28.0;
  FHoveredNode := -1;
  FPlayAnimId := 0;
  UpdateHeightForState;
end;

destructor THbTimelineStrip.Destroy;
begin
  StopPlay;
  FreeAndNil(FNodeRects);
  FreeAndNil(FModel);
  inherited Destroy;
end;

function THbTimelineStrip.GetLayer: THbTimelineLayer; begin Result := FModel.Layer; end;
function THbTimelineStrip.GetSelectedIndex: Integer; begin Result := FModel.SelectedIndex; end;
function THbTimelineStrip.GetLockedLayer: Boolean; begin Result := FModel.LockedLayer; end;
function THbTimelineStrip.GetCollapsed: Boolean; begin Result := FModel.Collapsed; end;
function THbTimelineStrip.GetIsPlaying: Boolean; begin Result := FModel.IsPlaying; end;
function THbTimelineStrip.GetPlayIntervalMs: Integer; begin Result := FModel.PlayIntervalMs; end;
function THbTimelineStrip.GetBreadcrumbText: string; begin Result := FModel.BreadcrumbText; end;

procedure THbTimelineStrip.SetLockedLayer(AValue: Boolean);
begin
  if FModel.LockedLayer <> AValue then
  begin
    FModel.LockedLayer := AValue;
    Invalidate;
  end;
end;

procedure THbTimelineStrip.SetCollapsed(AValue: Boolean);
begin
  if FModel.Collapsed <> AValue then
  begin
    FModel.Collapsed := AValue;
    if AValue then StopPlay;
    UpdateHeightForState;
    RecalcRects;
    if Assigned(FOnCollapsedChanged) then FOnCollapsedChanged(Self);
    Invalidate;
  end;
end;

procedure THbTimelineStrip.SetPlayIntervalMs(AValue: Integer);
begin
  FModel.PlayIntervalMs := Max(150, AValue);
  if FModel.IsPlaying then
    UpdatePlaySubscription;
end;

procedure THbTimelineStrip.UpdateHeightForState;
var
  LTargetDip: Single;
begin
  if FModel.Collapsed then LTargetDip := FCollapsedHeightDip else LTargetDip := FExpandedHeightDip;
  Height := Max(24, Round(LTargetDip * Max(96, GetControlPPI) / 96.0));
end;

procedure THbTimelineStrip.SetRoots(const ARoots: TArray<THbTimelineNode>);
begin
  StopPlay;
  FModel.SetRoots(ARoots);
  RecalcRects;
  Invalidate;
end;

procedure THbTimelineStrip.EmitNodeSelect;
var
  LNode: THbTimelineNode;
begin
  if FModel.GetSelectedNode(LNode) and Assigned(FOnNodeSelect) then
    FOnNodeSelect(Self, FModel.Layer, FModel.SelectedIndex, LNode);
end;

function THbTimelineStrip.SelectNode(AIndex: Integer): Boolean;
begin
  Result := FModel.SelectIndex(AIndex);
  if Result then
  begin
    EmitNodeSelect;
    Invalidate;
  end;
end;

function THbTimelineStrip.DrillDown: Boolean;
var
  LOldLayer: THbTimelineLayer;
  LBlocked: Boolean;
begin
  LOldLayer := FModel.Layer;
  Result := FModel.TryDrillDown(LBlocked);
  if LBlocked then
  begin
    if Assigned(FOnLockedBlocked) then
      FOnLockedBlocked(Self, 'drill_down', FModel.Layer);
    Exit(False);
  end;
  if Result then
  begin
    RecalcRects;
    if Assigned(FOnLayerChanged) then
      FOnLayerChanged(Self, LOldLayer, FModel.Layer, FModel.BreadcrumbText);
    EmitNodeSelect;
    Invalidate;
  end;
end;

function THbTimelineStrip.DrillUp: Boolean;
var
  LOldLayer: THbTimelineLayer;
  LBlocked: Boolean;
begin
  LOldLayer := FModel.Layer;
  Result := FModel.TryDrillUp(LBlocked);
  if LBlocked then
  begin
    if Assigned(FOnLockedBlocked) then
      FOnLockedBlocked(Self, 'drill_up', FModel.Layer);
    Exit(False);
  end;
  if Result then
  begin
    RecalcRects;
    if Assigned(FOnLayerChanged) then
      FOnLayerChanged(Self, LOldLayer, FModel.Layer, FModel.BreadcrumbText);
    EmitNodeSelect;
    Invalidate;
  end;
end;

function THbTimelineStrip.SwitchLayer(ATargetLayer: THbTimelineLayer): Boolean;
var
  LOldLayer: THbTimelineLayer;
  LBlocked: Boolean;
begin
  LOldLayer := FModel.Layer;
  Result := FModel.TrySwitchLayer(ATargetLayer, LBlocked);
  if LBlocked then
  begin
    if Assigned(FOnLockedBlocked) then
      FOnLockedBlocked(Self, 'switch_layer', FModel.Layer);
    Exit(False);
  end;
  if Result and (LOldLayer <> FModel.Layer) then
  begin
    RecalcRects;
    if Assigned(FOnLayerChanged) then
      FOnLayerChanged(Self, LOldLayer, FModel.Layer, FModel.BreadcrumbText);
    EmitNodeSelect;
    Invalidate;
  end;
end;

procedure THbTimelineStrip.UpdatePlaySubscription;
begin
  if FPlayAnimId <> 0 then
  begin
    THbAnimationScheduler.Instance.Unsubscribe(FPlayAnimId);
    FPlayAnimId := 0;
  end;
  if FModel.IsPlaying and Showing and (not (csDestroying in ComponentState)) and THbPerfTier.CanAnimate then
    FPlayAnimId := THbAnimationScheduler.Instance.Subscribe(OnPlayTick, FModel.PlayIntervalMs);
end;

procedure THbTimelineStrip.OnPlayTick(ADeltaMs: Double);
begin
  if (not FModel.IsPlaying) or (not Showing) then
  begin
    StopPlay;
    Exit;
  end;
  StepNext;
end;

procedure THbTimelineStrip.StartPlay;
begin
  if FModel.Collapsed then SetCollapsed(False);
  FModel.IsPlaying := True;
  UpdatePlaySubscription;
  Invalidate;
end;

procedure THbTimelineStrip.StopPlay;
begin
  FModel.IsPlaying := False;
  if FPlayAnimId <> 0 then
  begin
    THbAnimationScheduler.Instance.Unsubscribe(FPlayAnimId);
    FPlayAnimId := 0;
  end;
  Invalidate;
end;

function THbTimelineStrip.StepNext: Boolean;
begin
  Result := FModel.StepNext;
  if Result then
  begin
    EmitNodeSelect;
    Invalidate;
  end;
end;

function THbTimelineStrip.CurrentLayerAccentColor: TAlphaColor;
begin
  Result := THbTimelineModel.LayerAccentColor(FModel.Layer, RelativeLuminance(GetTokens.Surface) < 0.25);
end;

procedure THbTimelineStrip.RecalcRects;
var
  LBandH, LHdrTop, LHdrH, LPillW, LPillH, LX, LBtnW, LGap, LRightX: Integer;
  LTrackTop, LTrackH, LCardW, I: Integer;
  LNodes: TArray<THbTimelineNode>;
  LLayer: THbTimelineLayer;
begin
  LBandH := Max(2, ScalePixels(FBandHeightDip));
  LHdrTop := LBandH + ScalePixels(2.0);
  LHdrH := Max(22, ScalePixels(FHeaderHeightDip) - ScalePixels(4.0));
  LPillW := ScalePixels(52.0);
  LPillH := LHdrH - ScalePixels(2.0);
  LGap := ScalePixels(4.0);

  LX := ScalePixels(8.0);
  for LLayer := Low(THbTimelineLayer) to High(THbTimelineLayer) do
  begin
    FLayerPillRects[LLayer] := Rect(LX, LHdrTop + 1, LX + LPillW, LHdrTop + 1 + LPillH);
    Inc(LX, LPillW + LGap);
  end;

  LBtnW := ScalePixels(54.0);
  LRightX := Width - ScalePixels(8.0);
  FBtnCollapseRect := Rect(LRightX - LBtnW, LHdrTop + 1, LRightX, LHdrTop + 1 + LPillH);
  Dec(LRightX, LBtnW + LGap);
  FBtnLockRect := Rect(LRightX - ScalePixels(62.0), LHdrTop + 1, LRightX, LHdrTop + 1 + LPillH);
  Dec(LRightX, ScalePixels(62.0) + LGap);
  FBtnPlayRect := Rect(LRightX - ScalePixels(62.0), LHdrTop + 1, LRightX, LHdrTop + 1 + LPillH);
  Dec(LRightX, ScalePixels(62.0) + LGap);
  FBtnDrillRect := Rect(LRightX - LBtnW, LHdrTop + 1, LRightX, LHdrTop + 1 + LPillH);
  Dec(LRightX, LBtnW + LGap);
  FBtnUpRect := Rect(LRightX - LBtnW, LHdrTop + 1, LRightX, LHdrTop + 1 + LPillH);

  FNodeRects.Clear;
  if FModel.Collapsed then Exit;
  LNodes := FModel.GetCurrentNodes;
  if Length(LNodes) = 0 then Exit;
  LTrackTop := LBandH + ScalePixels(FHeaderHeightDip) + ScalePixels(6.0);
  LTrackH := Max(36, Height - LTrackTop - ScalePixels(8.0));
  LCardW := EnsureRange((Width - ScalePixels(16.0) - (Length(LNodes) - 1) * ScalePixels(8.0)) div Length(LNodes),
    ScalePixels(110.0), ScalePixels(188.0));
  LX := ScalePixels(8.0);
  for I := 0 to High(LNodes) do
  begin
    FNodeRects.Add(Rect(LX, LTrackTop, LX + LCardW, LTrackTop + LTrackH));
    Inc(LX, LCardW + ScalePixels(8.0));
  end;
end;

function THbTimelineStrip.HitTestNode(X, Y: Integer): Integer;
var
  I: Integer;
  Pt: TPoint;
begin
  Result := -1;
  Pt := Point(X, Y);
  for I := 0 to FNodeRects.Count - 1 do
    if PtInRect(FNodeRects[I], Pt) then
      Exit(I);
end;

function THbTimelineStrip.HandleKeyForTest(AKey: Word): Boolean;
begin
  Result := False;
  case AKey of
    VK_LEFT: begin Result := FModel.StepPrev; if Result then begin EmitNodeSelect; Invalidate; end; end;
    VK_RIGHT: begin Result := StepNext; end;
    VK_RETURN: begin Result := True; DrillDown; end;
    VK_ESCAPE: begin Result := True; DrillUp; end;
  end;
end;

procedure THbTimelineStrip.Resize;
begin
  inherited Resize;
  RecalcRects;
  Invalidate;
end;

procedure THbTimelineStrip.ChangeScale(M, D: Integer; isDpiChange: Boolean);
begin
  inherited ChangeScale(M, D, isDpiChange);
  if isDpiChange then
    UpdateDpiMetrics(GetControlPPI);
end;

procedure THbTimelineStrip.UpdateDpiMetrics(ANewPPI: Integer);
begin
  inherited UpdateDpiMetrics(ANewPPI);
  UpdateHeightForState;
  RecalcRects;
  Invalidate;
end;

procedure THbTimelineStrip.ThemeChanged;
begin
  inherited ThemeChanged;
  Invalidate;
end;

procedure THbTimelineStrip.MouseMove(Shift: TShiftState; X, Y: Integer);
var
  LNodeIdx: Integer;
  Pt: TPoint;
  LOverAnyBtn: Boolean;
  LLayer: THbTimelineLayer;
begin
  inherited MouseMove(Shift, X, Y);
  Pt := Point(X, Y);
  LOverAnyBtn := PtInRect(FBtnUpRect, Pt) or PtInRect(FBtnDrillRect, Pt) or
    PtInRect(FBtnPlayRect, Pt) or PtInRect(FBtnLockRect, Pt) or PtInRect(FBtnCollapseRect, Pt);
  for LLayer := Low(THbTimelineLayer) to High(THbTimelineLayer) do
    if PtInRect(FLayerPillRects[LLayer], Pt) then LOverAnyBtn := True;
  LNodeIdx := HitTestNode(X, Y);
  if LOverAnyBtn or (LNodeIdx >= 0) then Cursor := crHandPoint else Cursor := crDefault;
  if LNodeIdx <> FHoveredNode then
  begin
    FHoveredNode := LNodeIdx;
    Invalidate;
  end;
end;

procedure THbTimelineStrip.CMMouseLeave(var Message: TMessage);
begin
  inherited;
  if FHoveredNode <> -1 then
  begin
    FHoveredNode := -1;
    Cursor := crDefault;
    Invalidate;
  end;
end;

procedure THbTimelineStrip.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  Pt: TPoint;
  LLayer: THbTimelineLayer;
  LNodeIdx: Integer;
begin
  inherited MouseDown(Button, Shift, X, Y);
  if CanFocus and Showing then SetFocus;
  if Button <> mbLeft then Exit;
  Pt := Point(X, Y);

  for LLayer := Low(THbTimelineLayer) to High(THbTimelineLayer) do
    if PtInRect(FLayerPillRects[LLayer], Pt) then
    begin
      SwitchLayer(LLayer);
      Exit;
    end;
  if PtInRect(FBtnUpRect, Pt) then begin DrillUp; Exit; end;
  if PtInRect(FBtnDrillRect, Pt) then begin DrillDown; Exit; end;
  if PtInRect(FBtnPlayRect, Pt) then begin if FModel.IsPlaying then StopPlay else StartPlay; Exit; end;
  if PtInRect(FBtnLockRect, Pt) then begin SetLockedLayer(not FModel.LockedLayer); Exit; end;
  if PtInRect(FBtnCollapseRect, Pt) then begin SetCollapsed(not FModel.Collapsed); Exit; end;

  // Anti-misdrill: single click ONLY selects node, NEVER changes layer.
  LNodeIdx := HitTestNode(X, Y);
  if LNodeIdx >= 0 then
    SelectNode(LNodeIdx);
end;

procedure THbTimelineStrip.DblClick;
var
  LPt: TPoint;
begin
  inherited DblClick;
  LPt := ScreenToClient(Mouse.CursorPos);
  if HitTestNode(LPt.X, LPt.Y) >= 0 then
    DrillDown;
end;

procedure THbTimelineStrip.KeyDown(var Key: Word; Shift: TShiftState);
begin
  inherited KeyDown(Key, Shift);
  if HandleKeyForTest(Key) then
    Key := 0;
end;

procedure THbTimelineStrip.Paint;
{$IFDEF MSWINDOWS}
var
  LG: TGPGraphics;
  LTokens: THbTokens;
  LIsDark: Boolean;
  LAccent, LStatusCol: TAlphaColor;
  LBandH: Single;
  LFontXS, LFontS, LFontBold: TGPFont;
  LLayer: THbTimelineLayer;
  LR, LTitleR, LSubR: TGPRectF;
  LPath: TGPGraphicsPath;
  LNodes: TArray<THbTimelineNode>;
  I: Integer;
  LCap: string;

  procedure DrawMicroBtn(const ARect: TRect; const AText: string; AActive, AEnabled: Boolean);
  var
    LBR: TGPRectF;
    LP: TGPGraphicsPath;
    LAlpha: Byte;
    LFill, LInk: TAlphaColor;
  begin
    LBR := MakeRect(Single(ARect.Left) + 0.5, Single(ARect.Top) + 0.5,
      Max(10.0, Single(ARect.Width) - 1.0), Max(10.0, Single(ARect.Height) - 1.0));
    if AEnabled then LAlpha := 255 else LAlpha := 102;
    if AActive then begin LFill := HbColorWithAlpha(LAccent, 36); LInk := LAccent; end
    else begin LFill := LTokens.Surface; LInk := LTokens.Ink; end;
    LP := HbCreateRoundRectPath(LBR, ScaleDIP(5.0));
    try
      LG.FillPath(THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(LFill, LAlpha)), LP);
      LG.DrawPath(THbGdiPlusScratchpad.Pen(HbColorToARGB(LTokens.Border, LAlpha), 1.0), LP);
    finally LP.Free; end;
    LG.DrawString(AText, Length(AText), LFontXS, LBR,
      THbGdiPlusScratchpad.StringFormatCenter,
      THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(LInk, LAlpha)));
  end;
{$ENDIF}
begin
  {$IFDEF MSWINDOWS}
  LTokens := GetTokens;
  LIsDark := RelativeLuminance(LTokens.Surface) < 0.25;
  LAccent := THbTimelineModel.LayerAccentColor(FModel.Layer, LIsDark);
  LG := TGPGraphics.Create(Canvas.Handle);
  try
    LG.SetSmoothingMode(SmoothingModeAntiAlias);
    LG.SetPixelOffsetMode(PixelOffsetModeHighQuality);
    LG.SetTextRenderingHint(TextRenderingHintClearTypeGridFit);

    LG.FillRectangle(THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(LTokens.SurfaceAlt)),
      0.0, 0.0, Single(Width), Single(Height));
    // Top 3.0 DIP 3-color semantic indicator band
    LBandH := ScaleDIP(FBandHeightDip);
    LG.FillRectangle(THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(LAccent)),
      0.0, 0.0, Single(Width), LBandH);

    LFontXS := GetCachedFont(LTokens.FontFamily, ScaleDIP(LTokens.SizeXS), FontStyleBold);
    LFontS := GetCachedFont(LTokens.FontFamily, ScaleDIP(LTokens.SizeS), FontStyleRegular);
    LFontBold := GetCachedFont(LTokens.FontFamily, ScaleDIP(LTokens.SizeS), FontStyleBold);

    // 3-state layer pills
    for LLayer := Low(THbTimelineLayer) to High(THbTimelineLayer) do
    begin
      LR := MakeRect(Single(FLayerPillRects[LLayer].Left) + 0.5, Single(FLayerPillRects[LLayer].Top) + 0.5,
        Single(FLayerPillRects[LLayer].Width) - 1.0, Single(FLayerPillRects[LLayer].Height) - 1.0);
      var LPillAccent := THbTimelineModel.LayerAccentColor(LLayer, LIsDark);
      LPath := HbCreateRoundRectPath(LR, LR.Height * 0.5);
      try
        if LLayer = FModel.Layer then
          LG.FillPath(THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(LPillAccent)), LPath)
        else
        begin
          LG.FillPath(THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(LTokens.Surface)), LPath);
          LG.DrawPath(THbGdiPlusScratchpad.Pen(HbColorToARGB(LTokens.Border), 1.0), LPath);
        end;
      finally LPath.Free; end;
      LCap := THbTimelineModel.LayerCaption(LLayer);
      if LLayer = FModel.Layer then
        LG.DrawString(LCap, Length(LCap), LFontXS, LR,
          THbGdiPlusScratchpad.StringFormatCenter, THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(LTokens.OnPrimary)))
      else
        LG.DrawString(LCap, Length(LCap), LFontXS, LR,
          THbGdiPlusScratchpad.StringFormatCenter, THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(LTokens.InkMuted)));
    end;

    // Breadcrumb text in header center
    var LBreadX := Single(FLayerPillRects[tlFrame].Right) + ScaleDIP(10.0);
    var LBreadW := Max(20.0, Single(FBtnUpRect.Left) - LBreadX - ScaleDIP(8.0));
    var LBreadText := FModel.BreadcrumbText;
    LG.DrawString(LBreadText, Length(LBreadText), LFontS,
      MakeRect(LBreadX, LBandH + ScaleDIP(2.0), LBreadW, ScaleDIP(FHeaderHeightDip) - ScaleDIP(4.0)),
      THbGdiPlusScratchpad.StringFormatNear, THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(LTokens.Ink)));

    // Header action micro-buttons
    DrawMicroBtn(FBtnUpRect, '上层', False, FModel.CanDrillUp and (not FModel.LockedLayer));
    DrawMicroBtn(FBtnDrillRect, '钻入', False, FModel.CanDrillDown and (not FModel.LockedLayer));
    if FModel.IsPlaying then DrawMicroBtn(FBtnPlayRect, '暂停', True, True)
    else DrawMicroBtn(FBtnPlayRect, '演练', False, True);
    if FModel.LockedLayer then DrawMicroBtn(FBtnLockRect, '已锁定', True, True)
    else DrawMicroBtn(FBtnLockRect, '锁层', False, True);
    if FModel.Collapsed then DrawMicroBtn(FBtnCollapseRect, '展开', True, True)
    else DrawMicroBtn(FBtnCollapseRect, '收起', False, True);

    if FModel.Collapsed then Exit;

    // Node cards
    LNodes := FModel.GetCurrentNodes;
    for I := 0 to Min(High(LNodes), FNodeRects.Count - 1) do
    begin
      LR := MakeRect(Single(FNodeRects[I].Left) + 0.5, Single(FNodeRects[I].Top) + 0.5,
        Max(16.0, Single(FNodeRects[I].Width) - 1.0), Max(24.0, Single(FNodeRects[I].Height) - 1.0));
      var LSelected := (I = FModel.SelectedIndex);
      if LSelected then
        DrawWebRoundedSurface(LG, LR, ScaleDIP(8.0), LTokens.Surface, LAccent, 1, LIsDark)
      else if I = FHoveredNode then
        DrawWebRoundedSurface(LG, LR, ScaleDIP(8.0), LTokens.Soft, LTokens.Border, 0, LIsDark)
      else
        DrawWebRoundedSurface(LG, LR, ScaleDIP(8.0), LTokens.Surface, LTokens.Border, 0, LIsDark);

      if LSelected then
      begin
        LPath := HbCreateRoundRectPath(LR, ScaleDIP(8.0));
        try
          LG.DrawPath(THbGdiPlusScratchpad.Pen(HbColorToARGB(LAccent), Max(1.6, ScaleDIP(2.0))), LPath);
        finally LPath.Free; end;
      end;

      case LNodes[I].Status of
        tnsActive: LStatusCol := LAccent;
        tnsAttention: LStatusCol := LTokens.Warning;
        tnsDone: LStatusCol := LTokens.Success;
        else LStatusCol := LTokens.InkMuted;
      end;
      LG.FillEllipse(THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(LStatusCol)),
        LR.X + ScaleDIP(8.0), LR.Y + ScaleDIP(11.0), ScaleDIP(7.0), ScaleDIP(7.0));

      LTitleR := MakeRect(LR.X + ScaleDIP(20.0), LR.Y + ScaleDIP(6.0),
        Max(10.0, LR.Width - ScaleDIP(28.0)), ScaleDIP(18.0));
      LG.DrawString(LNodes[I].Title, Length(LNodes[I].Title), LFontBold, LTitleR,
        THbGdiPlusScratchpad.StringFormatNear, THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(LTokens.Ink)));

      var LSub := LNodes[I].Subtitle;
      if (LSub = '') and LNodes[I].HasChildren then
        LSub := Format('%d 子项', [Length(LNodes[I].Children)]);
      if LSub <> '' then
      begin
        LSubR := MakeRect(LR.X + ScaleDIP(20.0), LR.Y + ScaleDIP(26.0),
          Max(10.0, LR.Width - ScaleDIP(28.0)), ScaleDIP(16.0));
        LG.DrawString(LSub, Length(LSub), LFontXS, LSubR,
          THbGdiPlusScratchpad.StringFormatNear, THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(LTokens.InkMuted)));
      end;

      if Focused and LSelected then
        DrawFocusRing(LG, LR, ScaleDIP(8.0));
    end;
  finally
    LG.Free;
  end;
  {$ENDIF}
end;

end.
