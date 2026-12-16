{ ============================================================================
  DeepBase.VCL.HB.MorphShell - Four-Morph Companion Shell Form Base

  Description: Domain-agnostic VCL companion main shell inheriting directly
               from THbFloatingForm (no legacy dkDock). Supports 4 morph modes
               (mmHorizontalBar, mmVerticalBar, mmCompactBar, mmCapsule),
               built-in Clock/Timer + Signal dot slot, Row 1 PinnedTools with
               drag-drop pinning + DB1 persistence, Row 2 MRU ToolHistory +
               History overlay toggle, and Footer identity/Explore/Morph slots.
               100% GDI+ anti-aliased rendering and 96-DPI float DIP scaling.
  ============================================================================ }

unit DeepBase.VCL.HB.MorphShell;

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
  System.Generics.Collections,
  Vcl.Forms,
  Vcl.Controls,
  Vcl.Graphics,
  Vcl.ExtCtrls,
  DeepBase.Interfaces,
  DeepBase.HB.Core,
  DeepBase.HB.Dock.Types,
  DeepBase.HB.Floating.Types,
  DeepBase.HB.MorphShell.Types,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.Controls,
  DeepBase.VCL.HB.RenderInfra,
  DeepBase.VCL.HB.Floating;

type
  THbMorphHitKind = (
    mhkNone,
    mhkClockSlot,
    mhkPinnedTool,
    mhkHistoryTool,
    mhkHistoryToggle,
    mhkExploreButton,
    mhkMorphButton,
    mhkDragChrome
  );

  THbMorphSlotRect = record
    Kind: THbMorphHitKind;
    Id: string;
    ModeVal: THbMorphMode;
    Bounds: TRect;
  end;

  /// <summary>
  /// Lightweight GDI+ vector overlay listing recent tool activation trajectory.
  /// </summary>
  THbMorphHistoryOverlayForm = class(THbFloatingForm)
  private
    FItems: TArray<THbMorphToolItem>;
    FItemRects: TArray<TRect>;
    FHoverIdx: Integer;
    FOnPickTool: THbMorphToolEvent;
    function HitTestIndex(X, Y: Integer): Integer;
  protected
    procedure Paint; override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure CMMouseLeave(var Message: TMessage); message CM_MOUSELEAVE;
  public
    constructor CreateNew(AOwner: TComponent; Dummy: Integer = 0); override;
    procedure ShowHistoryItems(const AAnchorBounds: TRect;
      const AItems: TArray<THbMorphToolItem>);
    property OnPickTool: THbMorphToolEvent read FOnPickTool write FOnPickTool;
  end;

  /// <summary>
  /// Four-morph companion main shell form inheriting THbFloatingForm.
  /// </summary>
  THbMorphShellForm = class(THbFloatingForm)
  private
    FModel: THbMorphShellModel;
    FClockTimer: TTimer;
    FAnimHandleId: Integer;
    FPulsePhase: Single;
    FCurrentPPI: Integer;

    FExplicitClockText: string;
    FCountdownText: string;
    FFooterText: string;
    FExploreButtonText: string;
    FHistoryButtonText: string;
    FEdgeSnapEnabled: Boolean;
    FAutoVerticalOnSideEdge: Boolean;
    FSwitchInProgress: Boolean;

    // 96-DPI float DIP metrics
    FPaddingDip: Single;
    FCornerRadiusDip: Single;
    FRowGapDip: Single;
    FChipHeightDip: Single;
    FChipGapDip: Single;
    FFooterHeightDip: Single;
    FClockSlotWidthDip: Single;
    FEdgeSnapThresholdDip: Single;

    FSlots: TList<THbMorphSlotRect>;
    FHoverSlotIdx: Integer;
    FPressSlotIdx: Integer;
    FDragStartScreen: TPoint;
    FPointerDownForDrag: Boolean;
    FDraggingWindow: Boolean;
    FHistoryOverlay: THbMorphHistoryOverlayForm;

    FOnPinnedToolClick: THbMorphToolEvent;
    FOnToolDropPin: THbMorphToolDropPinEvent;
    FOnHistoryToolClick: THbMorphToolEvent;
    FOnHistoryOverlayRequest: TNotifyEvent;
    FOnExploreClick: TNotifyEvent;
    FOnMorphModeChanged: THbMorphModeChangedEvent;

    function GetMorphMode: THbMorphMode;
    function GetSignalState: THbMorphSignalState;
    procedure SetSignalState(Value: THbMorphSignalState);
    procedure SetExplicitClockText(const Value: string);
    procedure SetCountdownText(const Value: string);
    procedure SetFooterText(const Value: string);
    procedure SetExploreButtonText(const Value: string);
    procedure SetHistoryButtonText(const Value: string);
    function GetAlwaysOnTop: Boolean;
    procedure SetAlwaysOnTop(Value: Boolean);

    procedure OnClockTimerTick(Sender: TObject);
    procedure OnPulseAnimTick(ADeltaMs: Double);
    procedure OnOverlayPickTool(Sender: TObject; const AToolID: string);

    function CurrentScale: Single;
    function ScaledPx(ADip: Single): Integer;
    function EffectiveClockDisplay: string;
    function SignalDotColor(const ATokens: THbTokens): TAlphaColor;
    function ModeShortLabel(AMode: THbMorphMode): string;

    procedure SaveCurrentGeometryToModel;
    procedure RebuildSlots;
    function HitTestSlot(X, Y: Integer): Integer;
    procedure AddSlot(AKind: THbMorphHitKind; const AId: string;
      AModeVal: THbMorphMode; const ARect: TRect);
    procedure DrawTextGdip(G: TGPGraphics; const AText: string;
      const ARect: TGPRectF; AColor: TAlphaColor; AFontSizePx: Single;
      ABold: Boolean; AHAlign: TAlignment);
    procedure PaintCapsule(G: TGPGraphics; const ATokens: THbTokens);
    procedure PaintCompactBar(G: TGPGraphics; const ATokens: THbTokens);
    procedure PaintFullBar(G: TGPGraphics; const ATokens: THbTokens);
  protected
    procedure CreateParams(var Params: TCreateParams); override;
    procedure CreateWnd; override;
    procedure Paint; override;
    procedure Resize; override;
    procedure ChangeScale(M, D: Integer; isDpiChange: Boolean); override;
    procedure UpdateDpiMetrics(ANewPPI: Integer); virtual;
    procedure WMDpiChanged(var Message: TMessage); message WM_DPICHANGED;
    procedure WMDisplayChange(var Message: TMessage); message WM_DISPLAYCHANGE;
    procedure WMExitSizeMove(var Message: TMessage); message WM_EXITSIZEMOVE;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure CMMouseLeave(var Message: TMessage); message CM_MOUSELEAVE;
    procedure DoEdgeSnapIfNeeded;
  public
    constructor CreateNew(AOwner: TComponent; Dummy: Integer = 0); override;
    destructor Destroy; override;

    procedure BindShellConfig(const AShellId: string; const AConfig: IDeepBaseConfig);
    procedure LoadPersistedState;
    procedure SavePersistedState;

    procedure SwitchMorphMode(AMode: THbMorphMode);
    procedure SetModeDefaultSizeDip(AMode: THbMorphMode; AWidthDip, AHeightDip: Single);
    function GetModeGeometryDip(AMode: THbMorphMode): THbMorphModeGeometryDip;

    procedure SetDefaultTools(const AItems: array of THbMorphToolItem);
    procedure PinTool(const AToolID: string; const ACaption: string = '';
      const AIconName: string = ''; AInsertIndex: Integer = -1);
    procedure UnpinTool(const AToolID: string);
    procedure MovePinnedTool(const AToolID: string; ANewIndex: Integer);
    function TriggerToolDropPin(const AToolID: string; const ACaption: string = '';
      AInsertIndex: Integer = -1): Boolean;

    procedure RecordToolActivation(const AToolID: string; const ACaption: string = '');
    function GetPinnedToolIds: TArray<string>;
    function GetToolHistoryIds: TArray<string>;

    function GetSlotRects: TArray<THbMorphSlotRect>;
    function ClickHistoryTool(const AToolID: string): Boolean;
    procedure ClickExplore;
    procedure ClickHistoryToggle;
    procedure ClickMorphButton(AMode: THbMorphMode);

    property Model: THbMorphShellModel read FModel;
    property MorphMode: THbMorphMode read GetMorphMode write SwitchMorphMode;
    property SignalState: THbMorphSignalState read GetSignalState write SetSignalState;
    property ClockText: string read FExplicitClockText write SetExplicitClockText;
    property CountdownText: string read FCountdownText write SetCountdownText;
    property FooterText: string read FFooterText write SetFooterText;
    property ExploreButtonText: string read FExploreButtonText write SetExploreButtonText;
    property HistoryButtonText: string read FHistoryButtonText write SetHistoryButtonText;
    property AlwaysOnTop: Boolean read GetAlwaysOnTop write SetAlwaysOnTop;
    property EdgeSnapEnabled: Boolean read FEdgeSnapEnabled write FEdgeSnapEnabled;
    property AutoVerticalOnSideEdge: Boolean read FAutoVerticalOnSideEdge write FAutoVerticalOnSideEdge;
    property CurrentPPI: Integer read FCurrentPPI;

    property OnPinnedToolClick: THbMorphToolEvent read FOnPinnedToolClick write FOnPinnedToolClick;
    property OnToolDropPin: THbMorphToolDropPinEvent read FOnToolDropPin write FOnToolDropPin;
    property OnHistoryToolClick: THbMorphToolEvent read FOnHistoryToolClick write FOnHistoryToolClick;
    property OnHistoryOverlayRequest: TNotifyEvent read FOnHistoryOverlayRequest write FOnHistoryOverlayRequest;
    property OnExploreClick: TNotifyEvent read FOnExploreClick write FOnExploreClick;
    property OnMorphModeChanged: THbMorphModeChangedEvent read FOnMorphModeChanged write FOnMorphModeChanged;
  end;

implementation

{ THbMorphHistoryOverlayForm }

constructor THbMorphHistoryOverlayForm.CreateNew(AOwner: TComponent; Dummy: Integer);
var
  Opts: THbFloatingOptions;
begin
  inherited CreateNew(AOwner, Dummy);
  BorderStyle := bsNone;
  FHoverIdx := -1;
  Opts := THbFloatingOptions.DefaultOptions;
  Opts.Topmost := True;
  Opts.NoActivate := True;
  ApplyOptions(Opts);
end;

procedure THbMorphHistoryOverlayForm.ShowHistoryItems(const AAnchorBounds: TRect;
  const AItems: TArray<THbMorphToolItem>);
var
  Mon: TMonitor;
  WorkR, CandR, Clamped: TRect;
  Ppi: Integer;
  Scale: Single;
  W, H, LeftPos, TopPos, Count: Integer;
begin
  FItems := Copy(AItems);
  FHoverIdx := -1;
  if HandleAllocated then
    Mon := Screen.MonitorFromRect(AAnchorBounds, mdNearest)
  else
    Mon := Screen.PrimaryMonitor;
  if Mon <> nil then
    WorkR := Mon.WorkareaRect
  else
    WorkR := Rect(0, 0, 1280, 720);

  Ppi := Max(96, HbGetDpiForWindow(Handle));
  Scale := Ppi / 96.0;
  Count := Max(1, Min(8, Length(FItems)));
  W := Round(240.0 * Scale);
  H := Round((24.0 + Count * 30.0) * Scale);
  LeftPos := AAnchorBounds.Left;
  TopPos := AAnchorBounds.Bottom + Round(6.0 * Scale);
  if TopPos + H > WorkR.Bottom then
    TopPos := AAnchorBounds.Top - H - Round(6.0 * Scale);

  CandR := Rect(LeftPos, TopPos, LeftPos + W, TopPos + H);
  Clamped := THbMonitorGuardMath.ClampWindowToWorkarea(
    CandR, WorkR, Ppi, 32.0, 0.92, 48.0, True);
  SetBounds(Clamped.Left, Clamped.Top, Clamped.Width, Clamped.Height);
  ShowNoActivate;
  Invalidate;
end;

function THbMorphHistoryOverlayForm.HitTestIndex(X, Y: Integer): Integer;
var
  I: Integer;
begin
  Result := -1;
  for I := 0 to High(FItemRects) do
    if PtInRect(FItemRects[I], Point(X, Y)) then
      Exit(I);
end;

procedure THbMorphHistoryOverlayForm.Paint;
var
  Tokens: THbTokens;
  Scope: THbPaintScope;
  Ppi, I, RowH, Pad: Integer;
  Scale: Single;
  BgR, RowR: TGPRectF;
  Path: TGPGraphicsPath;
  Font: TGPFont;
  TextColor, BgRow: TAlphaColor;
begin
  Tokens := THbTheme.Tokens;
  Ppi := Max(96, HbGetDpiForWindow(Handle));
  Scale := Ppi / 96.0;
  Pad := Round(8.0 * Scale);
  RowH := Round(26.0 * Scale);

  Scope := THbPaintScope.BeginPaint(Canvas, ClientRect);
  try
    BgR := MakeRect(0.5, 0.5, Max(2.0, ClientWidth - 1.0), Max(2.0, ClientHeight - 1.0));
    Path := HbCreateRoundRectPath(BgR, 10.0 * Scale);
    try
      Scope.Graphics.FillPath(
        THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(Tokens.Surface)), Path);
      Scope.Graphics.DrawPath(
        THbGdiPlusScratchpad.Pen(HbColorToARGB(Tokens.Border), 1.0), Path);
    finally
      Path.Free;
    end;

    SetLength(FItemRects, Length(FItems));
    Font := GetCachedFont(Tokens.FontFamily, 12.0 * Scale, FontStyleRegular);
    for I := 0 to High(FItems) do
    begin
      FItemRects[I] := Rect(Pad, Pad + I * (RowH + Round(3.0 * Scale)),
        ClientWidth - Pad, Pad + I * (RowH + Round(3.0 * Scale)) + RowH);
      RowR := MakeRect(Single(FItemRects[I].Left), Single(FItemRects[I].Top),
        Single(FItemRects[I].Width), Single(FItemRects[I].Height));
      if I = FHoverIdx then
        BgRow := Tokens.Soft
      else
        BgRow := Tokens.SurfaceAlt;
      Path := HbCreateRoundRectPath(RowR, 6.0 * Scale);
      try
        Scope.Graphics.FillPath(THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(BgRow)), Path);
      finally
        Path.Free;
      end;
      TextColor := Tokens.Ink;
      Scope.Graphics.DrawString(FItems[I].Caption, Length(FItems[I].Caption),
        Font, MakeRect(RowR.X + 8.0 * Scale, RowR.Y, RowR.Width - 16.0 * Scale, RowR.Height),
        THbGdiPlusScratchpad.StringFormatNear,
        THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(TextColor)));
    end;
  finally
    Scope.EndPaint;
  end;
end;

procedure THbMorphHistoryOverlayForm.MouseMove(Shift: TShiftState; X, Y: Integer);
var
  Idx: Integer;
begin
  inherited;
  Idx := HitTestIndex(X, Y);
  if Idx <> FHoverIdx then
  begin
    FHoverIdx := Idx;
    if FHoverIdx >= 0 then
      Cursor := crHandPoint
    else
      Cursor := crDefault;
    Invalidate;
  end;
end;

procedure THbMorphHistoryOverlayForm.MouseUp(Button: TMouseButton;
  Shift: TShiftState; X, Y: Integer);
var
  Idx: Integer;
begin
  inherited;
  if Button = mbLeft then
  begin
    Idx := HitTestIndex(X, Y);
    if (Idx >= 0) and (Idx < Length(FItems)) then
    begin
      Hide;
      if Assigned(FOnPickTool) then
        FOnPickTool(Self, FItems[Idx].ToolID);
    end;
  end;
end;

procedure THbMorphHistoryOverlayForm.CMMouseLeave(var Message: TMessage);
begin
  inherited;
  if FHoverIdx <> -1 then
  begin
    FHoverIdx := -1;
    Cursor := crDefault;
    Invalidate;
  end;
end;

{ THbMorphShellForm }

constructor THbMorphShellForm.CreateNew(AOwner: TComponent; Dummy: Integer);
var
  Opts: THbFloatingOptions;
begin
  inherited CreateNew(AOwner, Dummy);
  BorderStyle := bsNone;
  FCurrentPPI := 96;
  FPaddingDip := 10.0;
  FCornerRadiusDip := 12.0;
  FRowGapDip := 6.0;
  FChipHeightDip := 28.0;
  FChipGapDip := 6.0;
  FFooterHeightDip := 24.0;
  FClockSlotWidthDip := 112.0;
  FEdgeSnapThresholdDip := 20.0;

  FEdgeSnapEnabled := True;
  FAutoVerticalOnSideEdge := True;
  FExploreButtonText := '探索';
  FHistoryButtonText := '切换历史';
  FHoverSlotIdx := -1;
  FPressSlotIdx := -1;
  FPulsePhase := 0.0;

  FModel := THbMorphShellModel.Create('DefaultShell', nil);
  FSlots := TList<THbMorphSlotRect>.Create;

  Opts := THbFloatingOptions.DefaultOptions;
  Opts.Topmost := True;
  Opts.NoActivate := True;
  ApplyOptions(Opts);

  FClockTimer := TTimer.Create(Self);
  FClockTimer.Interval := 1000;
  FClockTimer.OnTimer := OnClockTimerTick;
  FClockTimer.Enabled := True;

  FAnimHandleId := THbAnimationScheduler.Instance.Subscribe(OnPulseAnimTick, 50.0);

  Width := Round(FModel.GetGeometry(mmHorizontalBar).WidthDip);
  Height := Round(FModel.GetGeometry(mmHorizontalBar).HeightDip);
  RebuildSlots;
end;

destructor THbMorphShellForm.Destroy;
begin
  if FAnimHandleId > 0 then
  begin
    try
      THbAnimationScheduler.Instance.Unsubscribe(FAnimHandleId);
    except
    end;
    FAnimHandleId := 0;
  end;
  FreeAndNil(FHistoryOverlay);
  FSlots.Free;
  FModel.Free;
  inherited Destroy;
end;

procedure THbMorphShellForm.CreateParams(var Params: TCreateParams);
begin
  inherited CreateParams(Params);
  Params.Style := (Params.Style and (not WS_CAPTION) and (not WS_THICKFRAME)) or WS_POPUP;
end;

procedure THbMorphShellForm.CreateWnd;
var
  Ppi: Integer;
begin
  inherited CreateWnd;
  Ppi := HbGetDpiForWindow(Handle);
  if Ppi > 0 then
    UpdateDpiMetrics(Ppi);
  HbTrySetDwmRoundedCorners(Handle);
  HbApplyWindowChrome(Handle, THbTheme.Tokens);
end;

procedure THbMorphShellForm.BindShellConfig(const AShellId: string;
  const AConfig: IDeepBaseConfig);
var
  OldTools: TArray<THbMorphToolItem>;
  M: THbMorphMode;
  OldGeoms: array[THbMorphMode] of THbMorphModeGeometryDip;
begin
  OldTools := FModel.GetPinnedTools;
  for M := Low(THbMorphMode) to High(THbMorphMode) do
    OldGeoms[M] := FModel.GetGeometry(M);

  FreeAndNil(FModel);
  FModel := THbMorphShellModel.Create(AShellId, AConfig);
  for M := Low(THbMorphMode) to High(THbMorphMode) do
    FModel.SetGeometry(M, OldGeoms[M]);
  FModel.SetDefaultTools(OldTools);
  RebuildSlots;
  Invalidate;
end;

procedure THbMorphShellForm.LoadPersistedState;
begin
  if FModel.LoadFromConfig then
  begin
    SwitchMorphMode(FModel.CurrentMode);
    RebuildSlots;
    Invalidate;
  end;
end;

procedure THbMorphShellForm.SavePersistedState;
begin
  SaveCurrentGeometryToModel;
  FModel.SaveToConfig;
end;

function THbMorphShellForm.CurrentScale: Single;
begin
  Result := Max(96, FCurrentPPI) / 96.0;
end;

function THbMorphShellForm.ScaledPx(ADip: Single): Integer;
begin
  Result := Round(ADip * CurrentScale);
end;

procedure THbMorphShellForm.UpdateDpiMetrics(ANewPPI: Integer);
var
  Scale: Single;
  Geom: THbMorphModeGeometryDip;
  TargetW, TargetH: Integer;
  Mon: TMonitor;
  WorkR, CandR, Clamped: TRect;
begin
  if ANewPPI > 0 then
    FCurrentPPI := Max(96, ANewPPI)
  else
    FCurrentPPI := 96;

  if not FSwitchInProgress then
  begin
    FSwitchInProgress := True;
    try
      Scale := FCurrentPPI / 96.0;
      Geom := FModel.GetGeometry(FModel.CurrentMode);
      TargetW := Max(80, Round(Geom.WidthDip * Scale));
      TargetH := Max(28, Round(Geom.HeightDip * Scale));

      if HandleAllocated then
        Mon := Screen.MonitorFromWindow(Handle, mdNearest)
      else
        Mon := Screen.MonitorFromRect(BoundsRect, mdNearest);
      if Mon = nil then
        Mon := Screen.PrimaryMonitor;
      if Mon <> nil then
        WorkR := Mon.WorkareaRect
      else
        WorkR := Rect(0, 0, 1280, 720);

      CandR := Rect(Left, Top, Left + TargetW, Top + TargetH);
      Clamped := THbMonitorGuardMath.ClampWindowToWorkarea(
        CandR, WorkR, FCurrentPPI, 32.0, 0.92, 48.0, True);
      SetBounds(Clamped.Left, Clamped.Top, Clamped.Width, Clamped.Height);
    finally
      FSwitchInProgress := False;
    end;
  end;

  RebuildSlots;
  Invalidate;
end;

procedure THbMorphShellForm.ChangeScale(M, D: Integer; isDpiChange: Boolean);
var
  NewPpi: Integer;
begin
  inherited ChangeScale(M, D, isDpiChange);
  if isDpiChange and (D > 0) then
  begin
    if M <> D then
      NewPpi := Max(96, Round(Max(96, FCurrentPPI) * (M / D)))
    else if HandleAllocated then
      NewPpi := Max(96, HbGetDpiForWindow(Handle))
    else
      NewPpi := Max(96, FCurrentPPI);
    UpdateDpiMetrics(NewPpi);
  end;
end;

procedure THbMorphShellForm.WMDpiChanged(var Message: TMessage);
var
  NewPpi: Integer;
begin
  inherited;
  NewPpi := LoWord(Message.WParam);
  if NewPpi <= 0 then
    NewPpi := HbGetDpiForWindow(Handle);
  UpdateDpiMetrics(NewPpi);
end;

procedure THbMorphShellForm.WMDisplayChange(var Message: TMessage);
begin
  inherited;
  ClampToMonitor;
  RebuildSlots;
  Invalidate;
end;

procedure THbMorphShellForm.SaveCurrentGeometryToModel;
var
  Scale: Single;
  Geom: THbMorphModeGeometryDip;
  Mon: TMonitor;
begin
  if FSwitchInProgress then
    Exit;
  Scale := CurrentScale;
  Geom := FModel.GetGeometry(FModel.CurrentMode);
  Geom.LeftDip := Left / Scale;
  Geom.TopDip := Top / Scale;
  Geom.WidthDip := Max(48.0, Width / Scale);
  Geom.HeightDip := Max(28.0, Height / Scale);
  Geom.HasPosition := True;
  if HandleAllocated then
    Mon := Screen.MonitorFromWindow(Handle, mdNearest)
  else
    Mon := Screen.MonitorFromRect(BoundsRect, mdNearest);
  if Mon <> nil then
    Geom.MonitorIndex := Mon.MonitorNum;
  FModel.SetGeometry(FModel.CurrentMode, Geom);
end;

procedure THbMorphShellForm.SwitchMorphMode(AMode: THbMorphMode);
var
  PrevMode: THbMorphMode;
  Geom: THbMorphModeGeometryDip;
  Mon: TMonitor;
  WorkR, CandR, Clamped: TRect;
  Ppi, TargetW, TargetH, TargetL, TargetT: Integer;
  Scale: Single;
begin
  PrevMode := FModel.CurrentMode;
  if PrevMode <> mmCapsule then
    FModel.LastExpandedMode := PrevMode;
  SaveCurrentGeometryToModel;

  FSwitchInProgress := True;
  try
    FModel.CurrentMode := AMode;
    if AMode <> mmCapsule then
      FModel.LastExpandedMode := AMode;

    Geom := FModel.GetGeometry(AMode);
    Mon := nil;
    if (Geom.MonitorIndex >= 0) and (Geom.MonitorIndex < Screen.MonitorCount) then
      Mon := Screen.Monitors[Geom.MonitorIndex];
    if Mon = nil then
    begin
      if HandleAllocated then
        Mon := Screen.MonitorFromWindow(Handle, mdNearest)
      else
        Mon := Screen.MonitorFromRect(BoundsRect, mdNearest);
    end;
    if Mon = nil then
      Mon := Screen.PrimaryMonitor;

    Ppi := Max(96, FCurrentPPI);
    if (FCurrentPPI <= 0) and HandleAllocated and (HbGetDpiForWindow(Handle) > 0) then
      Ppi := HbGetDpiForWindow(Handle);
    FCurrentPPI := Ppi;
    Scale := Ppi / 96.0;

    TargetW := Max(80, Round(Geom.WidthDip * Scale));
    TargetH := Max(28, Round(Geom.HeightDip * Scale));
    if Mon <> nil then
      WorkR := Mon.WorkareaRect
    else
      WorkR := Rect(0, 0, 1280, 720);

    if Geom.HasPosition then
    begin
      TargetL := Round(Geom.LeftDip * Scale);
      TargetT := Round(Geom.TopDip * Scale);
    end
    else
    begin
      TargetL := WorkR.Left + Max(0, (WorkR.Width - TargetW) div 2);
      TargetT := WorkR.Top + Round(24.0 * Scale);
    end;

    CandR := Rect(TargetL, TargetT, TargetL + TargetW, TargetT + TargetH);
    Clamped := THbMonitorGuardMath.ClampWindowToWorkarea(
      CandR, WorkR, Ppi, 32.0, 0.92, 48.0, True);
    SetBounds(Clamped.Left, Clamped.Top, Clamped.Width, Clamped.Height);

    Geom.LeftDip := Clamped.Left / Scale;
    Geom.TopDip := Clamped.Top / Scale;
    Geom.HasPosition := True;
    if Mon <> nil then
      Geom.MonitorIndex := Mon.MonitorNum;
    FModel.SetGeometry(AMode, Geom);
  finally
    FSwitchInProgress := False;
  end;

  RebuildSlots;
  Invalidate;
  if Assigned(FOnMorphModeChanged) then
    FOnMorphModeChanged(Self, AMode);
end;

procedure THbMorphShellForm.SetModeDefaultSizeDip(AMode: THbMorphMode;
  AWidthDip, AHeightDip: Single);
begin
  FModel.SetModeDefaultSizeDip(AMode, AWidthDip, AHeightDip);
  if FModel.CurrentMode = AMode then
    SwitchMorphMode(AMode);
end;

function THbMorphShellForm.GetModeGeometryDip(
  AMode: THbMorphMode): THbMorphModeGeometryDip;
begin
  if AMode = FModel.CurrentMode then
    SaveCurrentGeometryToModel;
  Result := FModel.GetGeometry(AMode);
end;

procedure THbMorphShellForm.DoEdgeSnapIfNeeded;
var
  Mon: TMonitor;
  WorkR: TRect;
  ThreshPx, NewL, NewT: Integer;
begin
  if not FEdgeSnapEnabled then
    Exit;
  if HandleAllocated then
    Mon := Screen.MonitorFromWindow(Handle, mdNearest)
  else
    Mon := Screen.MonitorFromRect(BoundsRect, mdNearest);
  if Mon = nil then
    Exit;

  WorkR := Mon.WorkareaRect;
  ThreshPx := Max(6, ScaledPx(FEdgeSnapThresholdDip));
  NewL := Left;
  NewT := Top;

  if FAutoVerticalOnSideEdge and
     ((FModel.CurrentMode = mmHorizontalBar) or (FModel.CurrentMode = mmCompactBar)) and
     ((Abs(Left - WorkR.Left) <= ThreshPx) or (Abs((Left + Width) - WorkR.Right) <= ThreshPx)) then
  begin
    if Abs(Left - WorkR.Left) <= ThreshPx then
      Left := WorkR.Left
    else
      Left := WorkR.Right - Width;
    SwitchMorphMode(mmVerticalBar);
    Exit;
  end;

  if Abs(Left - WorkR.Left) <= ThreshPx then
    NewL := WorkR.Left
  else if Abs((Left + Width) - WorkR.Right) <= ThreshPx then
    NewL := WorkR.Right - Width;

  if Abs(Top - WorkR.Top) <= ThreshPx then
    NewT := WorkR.Top
  else if Abs((Top + Height) - WorkR.Bottom) <= ThreshPx then
    NewT := WorkR.Bottom - Height;

  if (NewL <> Left) or (NewT <> Top) then
    SetBounds(NewL, NewT, Width, Height);
  SaveCurrentGeometryToModel;
end;

procedure THbMorphShellForm.WMExitSizeMove(var Message: TMessage);
begin
  inherited;
  DoEdgeSnapIfNeeded;
  RebuildSlots;
end;

function THbMorphShellForm.GetMorphMode: THbMorphMode;
begin
  Result := FModel.CurrentMode;
end;

function THbMorphShellForm.GetSignalState: THbMorphSignalState;
begin
  Result := FModel.SignalState;
end;

procedure THbMorphShellForm.SetSignalState(Value: THbMorphSignalState);
begin
  if FModel.SignalState <> Value then
  begin
    FModel.SignalState := Value;
    Invalidate;
  end;
end;

procedure THbMorphShellForm.SetExplicitClockText(const Value: string);
begin
  if FExplicitClockText <> Value then
  begin
    FExplicitClockText := Value;
    Invalidate;
  end;
end;

procedure THbMorphShellForm.SetCountdownText(const Value: string);
begin
  if FCountdownText <> Value then
  begin
    FCountdownText := Value;
    Invalidate;
  end;
end;

procedure THbMorphShellForm.SetFooterText(const Value: string);
begin
  if FFooterText <> Value then
  begin
    FFooterText := Value;
    Invalidate;
  end;
end;

procedure THbMorphShellForm.SetExploreButtonText(const Value: string);
begin
  if FExploreButtonText <> Value then
  begin
    FExploreButtonText := Value;
    RebuildSlots;
    Invalidate;
  end;
end;

procedure THbMorphShellForm.SetHistoryButtonText(const Value: string);
begin
  if FHistoryButtonText <> Value then
  begin
    FHistoryButtonText := Value;
    RebuildSlots;
    Invalidate;
  end;
end;

function THbMorphShellForm.GetAlwaysOnTop: Boolean;
begin
  Result := Options.Topmost;
end;

procedure THbMorphShellForm.SetAlwaysOnTop(Value: Boolean);
begin
  SetTopmost(Value);
end;

procedure THbMorphShellForm.SetDefaultTools(const AItems: array of THbMorphToolItem);
begin
  FModel.SetDefaultTools(AItems);
  RebuildSlots;
  Invalidate;
end;

procedure THbMorphShellForm.PinTool(const AToolID, ACaption, AIconName: string;
  AInsertIndex: Integer);
begin
  if Trim(ACaption) <> '' then
    FModel.RegisterOrUpdateTool(THbMorphToolItem.Create(AToolID, ACaption, AIconName, '', True));
  FModel.PinTool(AToolID, AInsertIndex);
  FModel.SaveToConfig;
  RebuildSlots;
  Invalidate;
end;

procedure THbMorphShellForm.UnpinTool(const AToolID: string);
begin
  FModel.UnpinTool(AToolID);
  FModel.SaveToConfig;
  RebuildSlots;
  Invalidate;
end;

procedure THbMorphShellForm.MovePinnedTool(const AToolID: string; ANewIndex: Integer);
begin
  FModel.MovePinnedTool(AToolID, ANewIndex);
  FModel.SaveToConfig;
  RebuildSlots;
  Invalidate;
end;

function THbMorphShellForm.TriggerToolDropPin(const AToolID, ACaption: string;
  AInsertIndex: Integer): Boolean;
var
  CleanId: string;
begin
  CleanId := Trim(AToolID);
  if CleanId = '' then
    Exit(False);
  PinTool(CleanId, ACaption, '', AInsertIndex);
  if Assigned(FOnToolDropPin) then
    FOnToolDropPin(Self, CleanId, AInsertIndex);
  Result := True;
end;

procedure THbMorphShellForm.RecordToolActivation(const AToolID, ACaption: string);
begin
  FModel.RecordToolActivation(AToolID, ACaption);
  FModel.SaveToConfig;
  RebuildSlots;
  Invalidate;
end;

function THbMorphShellForm.GetPinnedToolIds: TArray<string>;
begin
  Result := FModel.GetPinnedToolIds;
end;

function THbMorphShellForm.GetToolHistoryIds: TArray<string>;
begin
  Result := FModel.GetToolHistoryIds;
end;

procedure THbMorphShellForm.OnClockTimerTick(Sender: TObject);
begin
  if (FExplicitClockText = '') and Visible then
    Invalidate;
end;

procedure THbMorphShellForm.OnPulseAnimTick(ADeltaMs: Double);
begin
  FPulsePhase := FPulsePhase + (ADeltaMs / 1200.0);
  if FPulsePhase > 1.0 then
    FPulsePhase := FPulsePhase - Trunc(FPulsePhase);
  if Visible then
    Invalidate;
end;

procedure THbMorphShellForm.OnOverlayPickTool(Sender: TObject; const AToolID: string);
begin
  if Assigned(FOnHistoryToolClick) then
    FOnHistoryToolClick(Self, AToolID);
end;

function THbMorphShellForm.EffectiveClockDisplay: string;
begin
  if Trim(FExplicitClockText) <> '' then
    Result := FExplicitClockText
  else
    Result := FormatDateTime('hh:nn', Now);
  if Trim(FCountdownText) <> '' then
    Result := Result + '  ' + FCountdownText;
end;

function THbMorphShellForm.SignalDotColor(const ATokens: THbTokens): TAlphaColor;
begin
  case FModel.SignalState of
    msCalm: Result := ATokens.InkMuted;
    msActiveTimer: Result := ATokens.Primary;
    msGentleHint: Result := ATokens.Notice;
    msAlert: Result := ATokens.Danger;
    msSuccess: Result := ATokens.Success;
  else
    Result := ATokens.Primary;
  end;
end;

function THbMorphShellForm.ModeShortLabel(AMode: THbMorphMode): string;
begin
  case AMode of
    mmHorizontalBar: Result := 'H';
    mmVerticalBar: Result := 'V';
    mmCompactBar: Result := 'C';
    mmCapsule: Result := 'O';
  else
    Result := 'H';
  end;
end;

procedure THbMorphShellForm.AddSlot(AKind: THbMorphHitKind; const AId: string;
  AModeVal: THbMorphMode; const ARect: TRect);
var
  R: THbMorphSlotRect;
begin
  R.Kind := AKind;
  R.Id := AId;
  R.ModeVal := AModeVal;
  R.Bounds := ARect;
  FSlots.Add(R);
end;

procedure THbMorphShellForm.RebuildSlots;
var
  Pad, Gap, RowGap, ChipH, FooterH, ClockW, X, Y, RightEdge, ChipW, MaxChips: Integer;
  Pinned, History: TArray<THbMorphToolItem>;
  I, BtnW, ToggleW, ExploreW: Integer;
  M: THbMorphMode;
begin
  if FSlots = nil then
    Exit;
  FSlots.Clear;

  Pad := Max(4, ScaledPx(FPaddingDip));
  Gap := Max(4, ScaledPx(FChipGapDip));
  RowGap := Max(4, ScaledPx(FRowGapDip));
  ChipH := Max(20, ScaledPx(FChipHeightDip));
  FooterH := Max(18, ScaledPx(FFooterHeightDip));
  ClockW := Max(64, ScaledPx(FClockSlotWidthDip));

  Pinned := FModel.GetPinnedTools;
  History := FModel.GetToolHistoryItems;

  if FModel.CurrentMode = mmCapsule then
  begin
    AddSlot(mhkClockSlot, 'clock', mmCapsule,
      Rect(Pad, Pad, Max(Pad + 40, ClientWidth - Pad), Max(Pad + 16, ClientHeight - Pad)));
    Exit;
  end;

  if FModel.CurrentMode = mmCompactBar then
  begin
    AddSlot(mhkClockSlot, 'clock', mmCompactBar,
      Rect(Pad, Pad, Pad + ClockW, ClientHeight - Pad));
    X := Pad + ClockW + Gap;
    BtnW := Max(20, ScaledPx(22.0));
    RightEdge := ClientWidth - Pad;
    for M := High(THbMorphMode) downto Low(THbMorphMode) do
    begin
      Dec(RightEdge, BtnW);
      AddSlot(mhkMorphButton, MorphModeToStr(M), M,
        Rect(RightEdge, Pad + 4, RightEdge + BtnW, ClientHeight - Pad - 4));
      Dec(RightEdge, Gap div 2);
    end;
    ToggleW := Max(56, ScaledPx(68.0));
    Dec(RightEdge, ToggleW + Gap);
    AddSlot(mhkHistoryToggle, 'history_toggle', mmCompactBar,
      Rect(RightEdge, Pad + 4, RightEdge + ToggleW, ClientHeight - Pad - 4));

    ExploreW := Max(40, ScaledPx(52.0));
    Dec(RightEdge, ExploreW + Gap);
    AddSlot(mhkExploreButton, 'explore', mmCompactBar,
      Rect(RightEdge, Pad + 4, RightEdge + ExploreW, ClientHeight - Pad - 4));

    ChipW := Max(52, ScaledPx(74.0));
    I := 0;
    while (I < Length(Pinned)) and (X + ChipW <= RightEdge - Gap) do
    begin
      AddSlot(mhkPinnedTool, Pinned[I].ToolID, mmCompactBar,
        Rect(X, Pad + 2, X + ChipW, ClientHeight - Pad - 2));
      Inc(X, ChipW + Gap);
      Inc(I);
    end;
    Exit;
  end;

  if FModel.CurrentMode = mmVerticalBar then
  begin
    Y := Pad;
    AddSlot(mhkClockSlot, 'clock', mmVerticalBar,
      Rect(Pad, Y, ClientWidth - Pad, Y + ChipH));
    Inc(Y, ChipH + RowGap);

    MaxChips := Min(Length(Pinned), 6);
    for I := 0 to MaxChips - 1 do
    begin
      if Y + ChipH > ClientHeight - FooterH - Pad - ChipH * 2 then
        Break;
      AddSlot(mhkPinnedTool, Pinned[I].ToolID, mmVerticalBar,
        Rect(Pad, Y, ClientWidth - Pad, Y + ChipH));
      Inc(Y, ChipH + Gap);
    end;

    Inc(Y, RowGap);
    ToggleW := ClientWidth - Pad * 2;
    if Y + ChipH <= ClientHeight - FooterH - Pad then
    begin
      AddSlot(mhkHistoryToggle, 'history_toggle', mmVerticalBar,
        Rect(Pad, Y, Pad + ToggleW, Y + ChipH));
      Inc(Y, ChipH + Gap);
    end;

    for I := 0 to Min(High(History), 4) do
    begin
      if Y + ChipH > ClientHeight - FooterH - Pad - RowGap then
        Break;
      AddSlot(mhkHistoryTool, History[I].ToolID, mmVerticalBar,
        Rect(Pad, Y, ClientWidth - Pad, Y + ChipH));
      Inc(Y, ChipH + Gap);
    end;

    Y := ClientHeight - Pad - FooterH;
    ExploreW := Max(44, ScaledPx(56.0));
    AddSlot(mhkExploreButton, 'explore', mmVerticalBar,
      Rect(Pad, Y, Pad + ExploreW, Y + FooterH));
    BtnW := Max(18, ScaledPx(22.0));
    RightEdge := ClientWidth - Pad;
    for M := High(THbMorphMode) downto Low(THbMorphMode) do
    begin
      Dec(RightEdge, BtnW);
      AddSlot(mhkMorphButton, MorphModeToStr(M), M,
        Rect(RightEdge, Y, RightEdge + BtnW, Y + FooterH));
      Dec(RightEdge, 3);
    end;
    Exit;
  end;

  // mmHorizontalBar: Clock left + Row 1 PinnedTools + Row 2 History + Toggle + Footer
  AddSlot(mhkClockSlot, 'clock', mmHorizontalBar,
    Rect(Pad, Pad, Pad + ClockW, Pad + ChipH * 2 + RowGap));

  X := Pad + ClockW + Gap;
  Y := Pad;
  ChipW := Max(64, ScaledPx(88.0));
  for I := 0 to High(Pinned) do
  begin
    if X + ChipW > ClientWidth - Pad then
      Break;
    AddSlot(mhkPinnedTool, Pinned[I].ToolID, mmHorizontalBar,
      Rect(X, Y, X + ChipW, Y + ChipH));
    Inc(X, ChipW + Gap);
  end;

  Y := Pad + ChipH + RowGap;
  ToggleW := Max(64, ScaledPx(78.0));
  AddSlot(mhkHistoryToggle, 'history_toggle', mmHorizontalBar,
    Rect(ClientWidth - Pad - ToggleW, Y, ClientWidth - Pad, Y + ChipH));

  X := Pad + ClockW + Gap;
  RightEdge := ClientWidth - Pad - ToggleW - Gap;
  for I := 0 to High(History) do
  begin
    if X + ChipW > RightEdge then
      Break;
    AddSlot(mhkHistoryTool, History[I].ToolID, mmHorizontalBar,
      Rect(X, Y, X + ChipW, Y + ChipH));
    Inc(X, ChipW + Gap);
  end;

  Y := ClientHeight - Pad - FooterH;
  RightEdge := ClientWidth - Pad;
  BtnW := Max(20, ScaledPx(24.0));
  for M := High(THbMorphMode) downto Low(THbMorphMode) do
  begin
    Dec(RightEdge, BtnW);
    AddSlot(mhkMorphButton, MorphModeToStr(M), M,
      Rect(RightEdge, Y, RightEdge + BtnW, Y + FooterH));
    Dec(RightEdge, 4);
  end;
  ExploreW := Max(48, ScaledPx(60.0));
  Dec(RightEdge, ExploreW + Gap);
  AddSlot(mhkExploreButton, 'explore', mmHorizontalBar,
    Rect(RightEdge, Y, RightEdge + ExploreW, Y + FooterH));
end;

function THbMorphShellForm.GetSlotRects: TArray<THbMorphSlotRect>;
begin
  Result := FSlots.ToArray;
end;

function THbMorphShellForm.HitTestSlot(X, Y: Integer): Integer;
var
  I: Integer;
begin
  Result := -1;
  for I := 0 to FSlots.Count - 1 do
    if PtInRect(FSlots[I].Bounds, Point(X, Y)) then
      Exit(I);
end;

procedure THbMorphShellForm.Resize;
begin
  inherited;
  RebuildSlots;
end;

procedure THbMorphShellForm.DrawTextGdip(G: TGPGraphics; const AText: string;
  const ARect: TGPRectF; AColor: TAlphaColor; AFontSizePx: Single;
  ABold: Boolean; AHAlign: TAlignment);
var
  Font: TGPFont;
  Fmt: TGPStringFormat;
  Style: Integer;
begin
  if AText = '' then
    Exit;
  if ABold then
    Style := FontStyleBold
  else
    Style := FontStyleRegular;
  Font := GetCachedFont(THbTheme.Tokens.FontFamily, Max(9.0, AFontSizePx), Style);
  case AHAlign of
    taCenter: Fmt := THbGdiPlusScratchpad.StringFormatCenter;
    taRightJustify: Fmt := THbGdiPlusScratchpad.StringFormatFar;
  else
    Fmt := THbGdiPlusScratchpad.StringFormatNear;
  end;
  G.DrawString(AText, Length(AText), Font, ARect, Fmt,
    THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(AColor)));
end;

procedure THbMorphShellForm.PaintCapsule(G: TGPGraphics; const ATokens: THbTokens);
var
  Scale, DotD: Single;
  DotAlpha: Byte;
  R, DotR, TextR: TGPRectF;
  Path: TGPGraphicsPath;
  DotCol: TAlphaColor;
begin
  Scale := CurrentScale;
  R := MakeRect(0.5, 0.5, Max(4.0, ClientWidth - 1.0), Max(4.0, ClientHeight - 1.0));
  Path := HbCreateRoundRectPath(R, R.Height * 0.5);
  try
    G.FillPath(THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(ATokens.Surface)), Path);
    G.DrawPath(THbGdiPlusScratchpad.Pen(HbColorToARGB(ATokens.Border), 1.0), Path);
  finally
    Path.Free;
  end;

  DotD := 10.0 * Scale;
  DotR := MakeRect(14.0 * Scale, (ClientHeight - DotD) * 0.5, DotD, DotD);
  DotAlpha := Byte(Round(150 + 105 * (0.5 + 0.5 * Sin(FPulsePhase * 2 * Pi))));
  DotCol := HbColorWithAlpha(SignalDotColor(ATokens), DotAlpha);
  G.FillEllipse(THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(DotCol)), DotR);

  TextR := MakeRect(DotR.X + DotD + 8.0 * Scale, 0.0,
    Max(20.0, ClientWidth - DotR.X - DotD - 18.0 * Scale), Single(ClientHeight));
  DrawTextGdip(G, EffectiveClockDisplay, TextR, ATokens.Ink, 12.5 * Scale, True, taLeftJustify);
end;

procedure THbMorphShellForm.PaintCompactBar(G: TGPGraphics; const ATokens: THbTokens);
begin
  PaintFullBar(G, ATokens);
end;

procedure THbMorphShellForm.PaintFullBar(G: TGPGraphics; const ATokens: THbTokens);
var
  Scale, DotD, PadPx: Single;
  I: Integer;
  S: THbMorphSlotRect;
  BgR, SlotR, DotR, FooterR: TGPRectF;
  Path: TGPGraphicsPath;
  SlotBg, SlotBorder, SlotText, DotCol: TAlphaColor;
  DotAlpha: Byte;
  ToolItem: THbMorphToolItem;
  Cap: string;
begin
  Scale := CurrentScale;
  PadPx := FPaddingDip * Scale;
  BgR := MakeRect(0.5, 0.5, Max(4.0, ClientWidth - 1.0), Max(4.0, ClientHeight - 1.0));
  Path := HbCreateRoundRectPath(BgR, FCornerRadiusDip * Scale);
  try
    G.FillPath(THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(ATokens.Surface)), Path);
    G.DrawPath(THbGdiPlusScratchpad.Pen(HbColorToARGB(ATokens.Border), 1.0), Path);
  finally
    Path.Free;
  end;

  for I := 0 to FSlots.Count - 1 do
  begin
    S := FSlots[I];
    SlotR := MakeRect(S.Bounds.Left + 0.5, S.Bounds.Top + 0.5,
      Max(4.0, S.Bounds.Width - 1.0), Max(4.0, S.Bounds.Height - 1.0));

    case S.Kind of
      mhkClockSlot:
        begin
          Path := HbCreateRoundRectPath(SlotR, 8.0 * Scale);
          try
            G.FillPath(THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(ATokens.SurfaceAlt)), Path);
            G.DrawPath(THbGdiPlusScratchpad.Pen(HbColorToARGB(ATokens.Border), 1.0), Path);
          finally
            Path.Free;
          end;
          DotD := 8.0 * Scale;
          DotR := MakeRect(SlotR.X + 8.0 * Scale, SlotR.Y + (SlotR.Height - DotD) * 0.5, DotD, DotD);
          DotAlpha := Byte(Round(155 + 100 * (0.5 + 0.5 * Sin(FPulsePhase * 2 * Pi))));
          DotCol := HbColorWithAlpha(SignalDotColor(ATokens), DotAlpha);
          G.FillEllipse(THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(DotCol)), DotR);
          DrawTextGdip(G, EffectiveClockDisplay,
            MakeRect(DotR.X + DotD + 6.0 * Scale, SlotR.Y,
              Max(12.0, SlotR.Width - DotD - 18.0 * Scale), SlotR.Height),
            ATokens.Ink, 12.0 * Scale, True, taLeftJustify);
        end;

      mhkPinnedTool, mhkHistoryTool, mhkHistoryToggle, mhkExploreButton, mhkMorphButton:
        begin
          if (S.Kind = mhkMorphButton) and (S.ModeVal = FModel.CurrentMode) then
          begin
            SlotBg := ATokens.Primary;
            SlotBorder := ATokens.Primary;
            SlotText := ATokens.OnPrimary;
          end
          else if I = FPressSlotIdx then
          begin
            SlotBg := ATokens.Soft;
            SlotBorder := ATokens.Primary;
            SlotText := ATokens.Ink;
          end
          else if I = FHoverSlotIdx then
          begin
            SlotBg := ATokens.Soft;
            SlotBorder := ATokens.Border;
            SlotText := ATokens.Ink;
          end
          else if S.Kind = mhkHistoryTool then
          begin
            SlotBg := ATokens.SurfaceQuiet;
            SlotBorder := ATokens.Border;
            SlotText := ATokens.InkMuted;
          end
          else
          begin
            SlotBg := ATokens.SurfaceAlt;
            SlotBorder := ATokens.Border;
            SlotText := ATokens.Ink;
          end;

          Path := HbCreateRoundRectPath(SlotR, 6.0 * Scale);
          try
            G.FillPath(THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(SlotBg)), Path);
            G.DrawPath(THbGdiPlusScratchpad.Pen(HbColorToARGB(SlotBorder), 1.0), Path);
          finally
            Path.Free;
          end;

          case S.Kind of
            mhkPinnedTool, mhkHistoryTool:
              begin
                if FModel.TryGetTool(S.Id, ToolItem) then
                  Cap := ToolItem.Caption
                else
                  Cap := S.Id;
                DrawTextGdip(G, Cap, SlotR, SlotText, 11.5 * Scale,
                  S.Kind = mhkPinnedTool, taCenter);
              end;
            mhkHistoryToggle:
              DrawTextGdip(G, FHistoryButtonText, SlotR, SlotText, 11.0 * Scale, False, taCenter);
            mhkExploreButton:
              DrawTextGdip(G, FExploreButtonText, SlotR, ATokens.Primary, 11.0 * Scale, True, taCenter);
            mhkMorphButton:
              DrawTextGdip(G, ModeShortLabel(S.ModeVal), SlotR, SlotText, 10.5 * Scale, True, taCenter);
          end;
        end;
    end;
  end;

  if (FModel.CurrentMode = mmHorizontalBar) and (Trim(FFooterText) <> '') then
  begin
    FooterR := MakeRect(PadPx, ClientHeight - PadPx - FFooterHeightDip * Scale,
      Max(40.0, ClientWidth - PadPx * 2.0 - 200.0 * Scale), FFooterHeightDip * Scale);
    DrawTextGdip(G, FFooterText, FooterR, ATokens.InkMuted, 11.0 * Scale, False, taLeftJustify);
  end;
end;

procedure THbMorphShellForm.Paint;
var
  Tokens: THbTokens;
  Scope: THbPaintScope;
begin
  Tokens := THbTheme.Tokens;
  Scope := THbPaintScope.BeginPaint(Canvas, ClientRect);
  try
    if FModel.CurrentMode = mmCapsule then
      PaintCapsule(Scope.Graphics, Tokens)
    else if FModel.CurrentMode = mmCompactBar then
      PaintCompactBar(Scope.Graphics, Tokens)
    else
      PaintFullBar(Scope.Graphics, Tokens);
  finally
    Scope.EndPaint;
  end;
end;

procedure THbMorphShellForm.MouseDown(Button: TMouseButton; Shift: TShiftState;
  X, Y: Integer);
var
  Idx: Integer;
begin
  inherited;
  if Button = mbLeft then
  begin
    Idx := HitTestSlot(X, Y);
    FPressSlotIdx := Idx;
    if (Idx < 0) or (FSlots[Idx].Kind = mhkClockSlot) or (FModel.CurrentMode = mmCapsule) then
    begin
      FPointerDownForDrag := True;
      FDraggingWindow := False;
      FDragStartScreen := ClientToScreen(Point(X, Y));
    end;
    Invalidate;
  end;
end;

procedure THbMorphShellForm.MouseMove(Shift: TShiftState; X, Y: Integer);
var
  Idx: Integer;
  CurPt: TPoint;
begin
  inherited;
  if FPointerDownForDrag and (ssLeft in Shift) and (not FDraggingWindow) then
  begin
    CurPt := ClientToScreen(Point(X, Y));
    if (Abs(CurPt.X - FDragStartScreen.X) >= 4) or
       (Abs(CurPt.Y - FDragStartScreen.Y) >= 4) then
    begin
      FDraggingWindow := True;
      FPointerDownForDrag := False;
      FPressSlotIdx := -1;
      if HandleAllocated then
      begin
        ReleaseCapture;
        Perform(WM_SYSCOMMAND, $F012, 0);
      end;
      Exit;
    end;
  end;

  Idx := HitTestSlot(X, Y);
  if Idx <> FHoverSlotIdx then
  begin
    FHoverSlotIdx := Idx;
    if (FHoverSlotIdx >= 0) and (FSlots[FHoverSlotIdx].Kind <> mhkNone) then
      Cursor := crHandPoint
    else
      Cursor := crDefault;
    Invalidate;
  end;
end;

procedure THbMorphShellForm.MouseUp(Button: TMouseButton; Shift: TShiftState;
  X, Y: Integer);
var
  Idx: Integer;
  Slot: THbMorphSlotRect;
begin
  inherited;
  FPointerDownForDrag := False;
  if Button = mbLeft then
  begin
    Idx := HitTestSlot(X, Y);
    if (Idx >= 0) and (Idx = FPressSlotIdx) and (not FDraggingWindow) then
    begin
      Slot := FSlots[Idx];
      FPressSlotIdx := -1;
      Invalidate;
      case Slot.Kind of
        mhkClockSlot:
          if FModel.CurrentMode = mmCapsule then
            SwitchMorphMode(FModel.LastExpandedMode);
        mhkPinnedTool:
          begin
            RecordToolActivation(Slot.Id);
            if Assigned(FOnPinnedToolClick) then
              FOnPinnedToolClick(Self, Slot.Id);
          end;
        mhkHistoryTool:
          ClickHistoryTool(Slot.Id);
        mhkHistoryToggle:
          ClickHistoryToggle;
        mhkExploreButton:
          ClickExplore;
        mhkMorphButton:
          ClickMorphButton(Slot.ModeVal);
      end;
    end
    else
    begin
      FPressSlotIdx := -1;
      Invalidate;
    end;
  end;
  FDraggingWindow := False;
end;

procedure THbMorphShellForm.CMMouseLeave(var Message: TMessage);
begin
  inherited;
  if FHoverSlotIdx <> -1 then
  begin
    FHoverSlotIdx := -1;
    Cursor := crDefault;
    Invalidate;
  end;
end;

function THbMorphShellForm.ClickHistoryTool(const AToolID: string): Boolean;
var
  CleanId: string;
begin
  CleanId := Trim(AToolID);
  if CleanId = '' then
    Exit(False);
  RecordToolActivation(CleanId);
  if Assigned(FOnHistoryToolClick) then
    FOnHistoryToolClick(Self, CleanId);
  Result := True;
end;

procedure THbMorphShellForm.ClickExplore;
begin
  if Assigned(FOnExploreClick) then
    FOnExploreClick(Self);
end;

procedure THbMorphShellForm.ClickHistoryToggle;
var
  AnchorR: TRect;
begin
  if Assigned(FOnHistoryOverlayRequest) then
    FOnHistoryOverlayRequest(Self)
  else
  begin
    if FHistoryOverlay = nil then
    begin
      FHistoryOverlay := THbMorphHistoryOverlayForm.CreateNew(Self);
      FHistoryOverlay.OnPickTool := OnOverlayPickTool;
    end;
    if FHistoryOverlay.Visible then
      FHistoryOverlay.Hide
    else
    begin
      AnchorR := BoundsRect;
      FHistoryOverlay.ShowHistoryItems(AnchorR, FModel.GetToolHistoryItems);
    end;
  end;
end;

procedure THbMorphShellForm.ClickMorphButton(AMode: THbMorphMode);
begin
  SwitchMorphMode(AMode);
end;

end.
