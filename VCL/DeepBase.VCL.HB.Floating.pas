{ ============================================================================
  DeepBase.VCL.HB.Floating - Floating Window Management for VCL (US-06)
  
  Version: 1.0 (Delphi 13.1 on Win64)
  Description: VCL floating forms, multi-instance window reuse, non-focus-stealing
               activation (SW_SHOWNOACTIVATE), monitor clamping, and main form sync.
  ============================================================================ }

unit DeepBase.VCL.HB.Floating;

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
  DeepBase.HB.Core,
  DeepBase.HB.Dock.Types,
  DeepBase.HB.Floating.Types,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.Controls,
  DeepBase.VCL.HB.RenderInfra;

const
  WM_HB_DEFERRED_FLOAT_CLOSE = WM_APP + 141;

type
  THbFloatingForm = class;

  /// <summary>
  /// Event fired when a floating window is closed by user or evicted by manager.
  /// </summary>
  THbFloatingFormCloseEvent = procedure(Sender: TObject; const AKey: THbFloatingScopeKey) of object;

  /// <summary>
  /// 悬浮窗正在被移动：ADragPt 为系统移动循环给出的窗口矩形上、标题栏中部的屏幕坐标，
  /// 即用户"抓着"的点。停靠站点用它做引导区命中。
  /// </summary>
  THbFloatingMoveEvent = procedure(Sender: TObject; const ADragPt: TPoint) of object;

  /// <summary>
  /// VCL Form base for managed floating windows with multi-monitor clamping,
  /// Topmost/Alpha/ClickThrough/NoActivate behavior, and Per-Monitor v2 DPI scaling.
  /// </summary>
  THbFloatingForm = class(TCustomForm)
  private
    FScopeKey: THbFloatingScopeKey;
    FIsPinned: Boolean;
    FOptions: THbFloatingOptions;
    FOnFloatingClose: THbFloatingFormCloseEvent;
    FOnBoundsChanged: TNotifyEvent;
    FClosingNotified: Boolean;
    FDeferredClosePending: Boolean;
    FCloseGeneration: NativeUInt;
    FIsMoving: Boolean;
    FOnMoving: THbFloatingMoveEvent;
    FOnMoveFinished: TNotifyEvent;
    // WP5：宿主绑定弹层跟随状态
    FOwnerForm: TCustomForm;
    FOwnerSyncTimer: TTimer;
    FOwnerOffsetPx: TPoint;
    // WP5：无边框自绘标题栏命中（WM_NCHITTEST）
    FTitleStripPx: Integer;
    FResizeBandPx: Integer;
    FCloseHitPx: Integer;
    procedure SetIsPinned(Value: Boolean);
    procedure OnThemeChanged(Sender: TObject);
    function EffectivePPI: Integer;
    procedure ApplyExStylesFromOptions;
    procedure ApplyBorderlessChrome;
    procedure ApplyOwnerBoundPopup;
    procedure AttachOwnerForm(AOwner: TCustomForm);
    procedure OwnerSyncTimerTick(Sender: TObject);
    function HitTestBorderless(AClientPt: TPoint): Integer;
    function ResolveDragRect(const ADragRect: TRect): TRect;
    procedure NotifyBoundsChanged;
    procedure NotifyClosingOnce;
  protected
    procedure CreateParams(var Params: TCreateParams); override;
    procedure CreateWnd; override;
    procedure DoClose(var Action: TCloseAction); override;
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;
    procedure Paint; override;
    procedure Resize; override;
    procedure CMShowingChanged(var Message: TMessage); message CM_SHOWINGCHANGED;
    procedure WMActivate(var Message: TWMActivate); message WM_ACTIVATE;
    procedure WMMouseActivate(var Message: TWMMouseActivate); message WM_MOUSEACTIVATE;
    procedure WMWindowPosChanged(var Message: TWMWindowPosChanged); message WM_WINDOWPOSCHANGED;
    procedure WMDpiChanged(var Message: TMessage); message WM_DPICHANGED;
    procedure WMDisplayChange(var Message: TMessage); message WM_DISPLAYCHANGE;
    procedure WMEnterSizeMove(var Message: TMessage); message WM_ENTERSIZEMOVE;
    procedure WMMoving(var Message: TWMMoving); message WM_MOVING;
    procedure WMNCHitTest(var Message: TWMNCHitTest); message WM_NCHITTEST;
    procedure WMExitSizeMove(var Message: TMessage); message WM_EXITSIZEMOVE;
    procedure WMHbDeferredFloatClose(var Message: TMessage); message WM_HB_DEFERRED_FLOAT_CLOSE;
    procedure WMEraseBkgnd(var Message: TWMEraseBkgnd); message WM_ERASEBKGND;
  public
    constructor CreateNew(AOwner: TComponent; Dummy: Integer = 0); override;
    destructor Destroy; override;
    procedure ClampToMonitor;
    procedure ShowNoActivate;
    procedure ApplyOptions(const AOptions: THbFloatingOptions);
    procedure SetTopmost(ATopmost: Boolean);
    procedure SetOpacity(AAlpha: Byte);
    procedure SetClickThrough(AClickThrough: Boolean);
    procedure ResetInteractive;
    procedure SetNoActivate(ANoActivate: Boolean);
    procedure SnapToAnchor(AAnchor: THbFloatingAnchor; const AOffsetDip: TPoint);
    /// <summary>WP5：绑定宿主窗体（OwnerBoundPopup 跟随源）；nil 解绑。
    /// 赋值时记录相对偏移，随后 ApplyOptions(OwnerBoundPopup=True) 启动跟随。</summary>
    procedure SetOwnerForm(AOwnerForm: TCustomForm);
    property OwnerForm: TCustomForm read FOwnerForm write SetOwnerForm;

    property ScopeKey: THbFloatingScopeKey read FScopeKey write FScopeKey;
    property IsPinned: Boolean read FIsPinned write SetIsPinned;
    property Options: THbFloatingOptions read FOptions;
    property OnFloatingClose: THbFloatingFormCloseEvent read FOnFloatingClose write FOnFloatingClose;
    property OnBoundsChanged: TNotifyEvent read FOnBoundsChanged write FOnBoundsChanged;
    /// <summary>处于系统"移动"循环中（纯缩放为 False），仅在 OnMoving 首次触发后为真。</summary>
    property IsMoving: Boolean read FIsMoving;
    /// <summary>移动过程中每次 WM_MOVING 触发；OnMoveFinished 在移动循环结束时触发，缩放循环不触发。</summary>
    property OnMoving: THbFloatingMoveEvent read FOnMoving write FOnMoving;
    property OnMoveFinished: TNotifyEvent read FOnMoveFinished write FOnMoveFinished;
  published
    property OnCloseQuery;
  end;

  /// <summary>
  /// VCL Floating Window Manager orchestrating window reuse, capacity limits,
  /// pinning, non-stealing focus, bounds synchronization, and main window lifecycle events.
  /// </summary>
  THbFloatingWindowManager = class
  private
    FRegistry: THbFloatingScopeRegistry;
    FForms: TDictionary<string, THbFloatingForm>;
    FMainForm: TCustomForm;
    procedure OnFormClosed(Sender: TObject; const AKey: THbFloatingScopeKey);
    procedure OnFormBoundsChanged(Sender: TObject);
  public
    constructor Create(AMainForm: TCustomForm = nil); overload;
    constructor Create(AMainForm: TCustomForm;
      const APolicy: THbFloatingCapacityPolicy); overload;
    destructor Destroy; override;

    function OpenOrShow(const AKey: THbFloatingScopeKey; const ATitle: string = '';
      AStealFocus: Boolean = False): THbFloatingForm;
    procedure CloseForm(const AKey: THbFloatingScopeKey);
    procedure CloseAll;
    procedure SetPinned(const AKey: THbFloatingScopeKey; APinned: Boolean);
    procedure RebindFollowTarget(const AOldKey, ANewKey: THbFloatingScopeKey; const ANewTitle: string = '');
    procedure ResetAllClickThroughInteractive;

    // Main window lifecycle synchronization
    procedure SyncMainFormMinimize;
    procedure SyncMainFormRestore;
    procedure SyncMainFormClose;

    // Display configuration changes
    procedure ClampAllToMonitors;

    function GetOpenFormCount: Integer;
    function TryGetForm(const AKey: THbFloatingScopeKey; out AForm: THbFloatingForm): Boolean;

    property Registry: THbFloatingScopeRegistry read FRegistry;
    property MainForm: TCustomForm read FMainForm write FMainForm;
  end;

implementation

{ THbFloatingForm }

constructor THbFloatingForm.CreateNew(AOwner: TComponent; Dummy: Integer);
begin
  inherited CreateNew(AOwner, Dummy);
  BorderStyle := bsSizeToolWin;
  Position := poDesigned;
  Width := 460;
  Height := 340;
  DoubleBuffered := True;
  KeyPreview := True;
  FOptions := THbFloatingOptions.DefaultOptions;
  ControlStyle := ControlStyle + [csOpaque] - [csParentBackground];
  FTitleStripPx := 36;
  FResizeBandPx := 8;
  FCloseHitPx := 48;
  FOwnerOffsetPx := Point(0, 0);
  THbTheme.AddListener(OnThemeChanged);
end;

destructor THbFloatingForm.Destroy;
begin
  FDeferredClosePending := False;
  FreeAndNil(FOwnerSyncTimer);
  try
    THbTheme.RemoveListener(OnThemeChanged);
  except
  end;
  inherited Destroy;
end;

procedure THbFloatingForm.OnThemeChanged(Sender: TObject);
begin
  if csDestroying in ComponentState then
    Exit;
  Color := AlphaColorToColor(THbTheme.Tokens.Surface);
  if Visible then
    Invalidate;
end;

function THbFloatingForm.EffectivePPI: Integer;
var
  Mon: TMonitor;
begin
  Result := 96;
  if HandleAllocated then
  begin
    Result := HbGetDpiForWindow(Handle);
    if Result > 0 then
      Exit;
  end;
  if Screen <> nil then
  begin
    if HandleAllocated then
      Mon := Screen.MonitorFromWindow(Handle, mdNearest)
    else
      Mon := Screen.PrimaryMonitor;
    if (Mon <> nil) and (Mon.PixelsPerInch > 0) then
      Exit(Mon.PixelsPerInch);
  end;
end;

procedure THbFloatingForm.CreateParams(var Params: TCreateParams);
begin
  inherited CreateParams(Params);
  Params.ExStyle := Params.ExStyle or WS_EX_TOOLWINDOW;
  if FOptions.NoActivate then
    Params.ExStyle := Params.ExStyle or WS_EX_NOACTIVATE;
end;

procedure THbFloatingForm.CreateWnd;
begin
  inherited CreateWnd;
  ApplyExStylesFromOptions;
  ApplyBorderlessChrome;
  ApplyOwnerBoundPopup;
  if FOptions.OwnerBoundPopup then
    SetTopmost(False)
  else
    SetTopmost(FOptions.Topmost);
end;

procedure THbFloatingForm.ApplyBorderlessChrome;
var
  Scale: Single;
  Ppi: Integer;
begin
  if not FOptions.BorderlessChrome then Exit;
  Ppi := Max(96, EffectivePPI);
  Scale := Ppi / 96.0;
  FTitleStripPx := Round(36.0 * Scale);
  FResizeBandPx := Max(4, Round(8.0 * Scale));
  FCloseHitPx := Round(48.0 * Scale);
  if BorderStyle <> bsNone then
  begin
    BorderStyle := bsNone;
    if HandleAllocated then
      SetWindowPos(Handle, 0, 0, 0, 0, 0,
        SWP_NOACTIVATE or SWP_NOMOVE or SWP_NOSIZE or SWP_FRAMECHANGED);
  end;
end;

procedure THbFloatingForm.ApplyOwnerBoundPopup;
begin
  if not FOptions.OwnerBoundPopup then Exit;
  // 037 WP5: 强制 PopupMode := pmExplicit、PopupParent := 宿主窗（硬禁 HWND_TOPMOST）。
  if FOwnerForm <> nil then
  begin
    PopupMode := pmExplicit;
    PopupParent := FOwnerForm;
  end;
  FOptions.Topmost := False;
  if HandleAllocated then
    SetWindowPos(Handle, HWND_NOTOPMOST, 0, 0, 0, 0,
      SWP_NOMOVE or SWP_NOSIZE or SWP_NOACTIVATE);
  if FOptions.NoActivate = False then
  begin
    FOptions.NoActivate := True;
    ApplyExStylesFromOptions;
  end;
  if (FOwnerForm <> nil) and (FOwnerSyncTimer = nil) then
  begin
    FOwnerSyncTimer := TTimer.Create(Self);
    FOwnerSyncTimer.Interval := 80;
    FOwnerSyncTimer.OnTimer := OwnerSyncTimerTick;
  end;
  if FOwnerSyncTimer <> nil then
    FOwnerSyncTimer.Enabled := True;
end;

procedure THbFloatingForm.AttachOwnerForm(AOwner: TCustomForm);
begin
  FOwnerForm := AOwner;
  if Assigned(AOwner) then
    FOwnerOffsetPx := Point(Left - AOwner.Left, Top - AOwner.Top);
  if FOptions.OwnerBoundPopup then
    ApplyOwnerBoundPopup;
end;

procedure THbFloatingForm.SetOwnerForm(AOwnerForm: TCustomForm);
begin
  AttachOwnerForm(AOwnerForm);
end;

procedure THbFloatingForm.OwnerSyncTimerTick(Sender: TObject);
begin
  if (csDestroying in ComponentState) or (FOwnerForm = nil) or
     (not FOwnerForm.HandleAllocated) then Exit;
  if not Visible then Exit;
  SetBounds(FOwnerForm.Left + FOwnerOffsetPx.X, FOwnerForm.Top + FOwnerOffsetPx.Y,
    Width, Height);
end;

function THbFloatingForm.HitTestBorderless(AClientPt: TPoint): Integer;
begin
  Result := HTNOWHERE;
  if not FOptions.BorderlessChrome then Exit;
  if (AClientPt.Y < FTitleStripPx) and (AClientPt.X >= ClientWidth - FCloseHitPx) then
    Exit(HTTRANSPARENT);
  if (AClientPt.X < FResizeBandPx) and (AClientPt.Y < FResizeBandPx) then
    Exit(HTTOPLEFT)
  else if (AClientPt.X >= ClientWidth - FResizeBandPx) and (AClientPt.Y < FResizeBandPx) then
    Exit(HTTOPRIGHT)
  else if (AClientPt.X < FResizeBandPx) and (AClientPt.Y >= ClientHeight - FResizeBandPx) then
    Exit(HTBOTTOMLEFT)
  else if (AClientPt.X >= ClientWidth - FResizeBandPx) and (AClientPt.Y >= ClientHeight - FResizeBandPx) then
    Exit(HTBOTTOMRIGHT)
  else if AClientPt.Y < FResizeBandPx then
    Exit(HTTOP)
  else if AClientPt.Y >= ClientHeight - FResizeBandPx then
    Exit(HTBOTTOM)
  else if AClientPt.X < FResizeBandPx then
    Exit(HTLEFT)
  else if AClientPt.X >= ClientWidth - FResizeBandPx then
    Exit(HTRIGHT)
  else if AClientPt.Y < FTitleStripPx then
    Exit(HTCAPTION);
end;

function THbFloatingForm.ResolveDragRect(const ADragRect: TRect): TRect;
var
  Mon: TMonitor;
  WorkR: TRect;
  OwnerR: TRect;
  Ppi: Integer;
  ThreshPx: Integer;
  Snapped: TRect;
  Clamped: TRect;
  Edges: THbSnapEdges;
begin
  Result := ADragRect;
  if (FOptions.SnapThresholdDip <= 0) then Exit;
  Mon := Screen.MonitorFromRect(ADragRect, mdNearest);
  if Mon = nil then Mon := Screen.PrimaryMonitor;
  if Mon = nil then Exit;
  WorkR := Mon.WorkareaRect;
  Ppi := Max(96, EffectivePPI);
  // 037 WP5: 阈值按当前窗口真实 DPI 换算像素；留 1px 滞回防抖。
  ThreshPx := Max(0, Round(Single(FOptions.SnapThresholdDip) * Ppi / 96.0)) - 1;
  if ThreshPx < 0 then ThreshPx := 0;
  OwnerR := Rect(0, 0, 0, 0);
  if (FOwnerForm <> nil) and FOwnerForm.HandleAllocated then
  begin
    if GetWindowRect(FOwnerForm.Handle, OwnerR) then
      ; // 宿主外缘作磁吸目标（规格：PopupParent 主窗外边缘）
  end;
  Snapped := SnapRectToTargets(Result, WorkR, OwnerR, ThreshPx, Edges);
  Clamped := THbMonitorGuardMath.ClampWindowToWorkarea(
    Snapped, WorkR, Ppi, 32.0, 0.92, 64.0, False);
  if Clamped.Width <> ADragRect.Width then
    Clamped.Width := ADragRect.Width;
  if Clamped.Height <> ADragRect.Height then
    Clamped.Height := ADragRect.Height;
  Result := Clamped;
end;

procedure THbFloatingForm.WMNCHitTest(var Message: TWMNCHitTest);
var
  Pt: TPoint;
  Hit: Integer;
begin
  inherited;
  if not FOptions.BorderlessChrome then Exit;
  Pt := ScreenToClient(Point(Message.XPos, Message.YPos));
  Hit := HitTestBorderless(Pt);
  if Hit <> HTNOWHERE then
    Message.Result := Hit;
end;

procedure THbFloatingForm.ApplyExStylesFromOptions;
var
  ExStyle: NativeInt;
  NormAlpha: Byte;
  NeedsLayered: Boolean;
begin
  if not HandleAllocated then
    Exit;
  NormAlpha := THbFloatingOptions.NormalizeAlpha(FOptions.Opacity);
  FOptions.Opacity := NormAlpha;
  NeedsLayered := FOptions.ClickThrough or (NormAlpha < 255);

  ExStyle := GetWindowLongPtr(Handle, GWL_EXSTYLE);
  if FOptions.NoActivate then
    ExStyle := ExStyle or NativeInt(WS_EX_NOACTIVATE)
  else
    ExStyle := ExStyle and not NativeInt(WS_EX_NOACTIVATE);

  if FOptions.ClickThrough then
    ExStyle := ExStyle or NativeInt(WS_EX_TRANSPARENT)
  else
    ExStyle := ExStyle and not NativeInt(WS_EX_TRANSPARENT);

  if NeedsLayered then
    ExStyle := ExStyle or NativeInt(WS_EX_LAYERED)
  else
    ExStyle := ExStyle and not NativeInt(WS_EX_LAYERED);

  SetWindowLongPtr(Handle, GWL_EXSTYLE, ExStyle);
  if NeedsLayered then
    SetLayeredWindowAttributes(Handle, 0, NormAlpha, LWA_ALPHA);
end;

procedure THbFloatingForm.NotifyBoundsChanged;
begin
  if (csDestroying in ComponentState) or (not HandleAllocated) then
    Exit;
  if Assigned(FOnBoundsChanged) then
    FOnBoundsChanged(Self);
end;

procedure THbFloatingForm.SetIsPinned(Value: Boolean);
begin
  if FIsPinned <> Value then
  begin
    FIsPinned := Value;
    Invalidate;
  end;
end;

procedure THbFloatingForm.NotifyClosingOnce;
begin
  if FClosingNotified then
    Exit;
  FClosingNotified := True;
  if not Assigned(FOnFloatingClose) then
    Exit;
  if HandleAllocated and (not (csDestroying in ComponentState)) and (not FDeferredClosePending) then
  begin
    FDeferredClosePending := True;
    // Post callback outside Close/DoClose stack so handlers freeing Self cannot cause UAF.
    if PostMessage(Handle, WM_HB_DEFERRED_FLOAT_CLOSE, WPARAM(FCloseGeneration), 0) then
      Exit;
    FDeferredClosePending := False;
  end;
  FOnFloatingClose(Self, FScopeKey);
end;

procedure THbFloatingForm.DoClose(var Action: TCloseAction);
begin
  inherited DoClose(Action);
  if Action = caNone then
    Exit;
  NotifyClosingOnce;
end;

procedure THbFloatingForm.CMShowingChanged(var Message: TMessage);
begin
  inherited;
  if Showing then
  begin
    Inc(FCloseGeneration);
    FClosingNotified := False;
    FDeferredClosePending := False;
  end;
end;

procedure THbFloatingForm.WMHbDeferredFloatClose(var Message: TMessage);
var
  IsStale: Boolean;
begin
  IsStale := (not FDeferredClosePending) or
    (NativeUInt(Message.WParam) <> FCloseGeneration) or Showing;
  FDeferredClosePending := False;
  if IsStale then
    Exit;
  if not (csDestroying in ComponentState) and Assigned(FOnFloatingClose) then
    FOnFloatingClose(Self, FScopeKey);
end;

procedure THbFloatingForm.WMDisplayChange(var Message: TMessage);
begin
  inherited;
  if not (csDestroying in ComponentState) then
    ClampToMonitor;
end;

procedure THbFloatingForm.KeyDown(var Key: Word; Shift: TShiftState);
begin
  inherited;
  // Only the focused floating window closes on Escape; notification is emitted once via DoClose.
  if (Key = VK_ESCAPE) and (Shift = []) then
  begin
    Key := 0;
    Close;
  end;
end;

procedure THbFloatingForm.WMActivate(var Message: TWMActivate);
begin
  inherited;
  Invalidate;
end;

procedure THbFloatingForm.WMMouseActivate(var Message: TWMMouseActivate);
begin
  if FOptions.NoActivate then
    Message.Result := MA_NOACTIVATE
  else
    inherited;
end;

procedure THbFloatingForm.WMWindowPosChanged(var Message: TWMWindowPosChanged);
begin
  inherited;
  NotifyBoundsChanged;
end;

procedure THbFloatingForm.WMDpiChanged(var Message: TMessage);
var
  Suggested: PRect;
  Mon: TMonitor;
  WorkR, Clamped: TRect;
  NewPpi: Integer;
begin
  inherited;
  NewPpi := LoWord(Message.WParam);
  if NewPpi <= 0 then
    NewPpi := EffectivePPI;

  if Message.LParam <> 0 then
  begin
    Suggested := PRect(Message.LParam);
    Mon := Screen.MonitorFromRect(Suggested^, mdNearest);
    if Mon <> nil then
      WorkR := Mon.WorkareaRect
    else
      WorkR := Suggested^;
    Clamped := THbMonitorGuardMath.ClampWindowToWorkarea(
      Suggested^, WorkR, NewPpi, 32.0, 0.92, 48.0, False);
    SetWindowPos(Handle, 0, Clamped.Left, Clamped.Top, Clamped.Width, Clamped.Height,
      SWP_NOZORDER or SWP_NOACTIVATE);
  end
  else
    ClampToMonitor;

  NotifyBoundsChanged;
  Invalidate;
end;

procedure THbFloatingForm.WMEnterSizeMove(var Message: TMessage);
begin
  inherited;
  // 系统移动/缩放循环开始：是移动还是缩放由随后是否收到 WM_MOVING 判定
  FIsMoving := False;
end;

procedure THbFloatingForm.WMMoving(var Message: TWMMoving);
var
  R: TRect;
  Resolved: TRect;
begin
  inherited;
  FIsMoving := True;
  if Message.DragRect <> nil then
  begin
    Resolved := ResolveDragRect(Message.DragRect^);
    Message.DragRect^ := Resolved;
  end;
  if Assigned(FOnMoving) and (Message.DragRect <> nil) then
  begin
    R := Message.DragRect^;
    FOnMoving(Self, Point((R.Left + R.Right) div 2,
      R.Top + (GetSystemMetrics(SM_CYCAPTION) div 2)));
  end;
end;

procedure THbFloatingForm.WMExitSizeMove(var Message: TMessage);
var
  WasMoving: Boolean;
begin
  inherited;
  ClampToMonitor;
  NotifyBoundsChanged;
  WasMoving := FIsMoving;
  FIsMoving := False;
  if WasMoving and Assigned(FOnMoveFinished) then
    FOnMoveFinished(Self);
end;

procedure THbFloatingForm.WMEraseBkgnd(var Message: TWMEraseBkgnd);
begin
  Message.Result := 1;
end;

procedure THbFloatingForm.Resize;
begin
  inherited;
  NotifyBoundsChanged;
  Invalidate;
end;

procedure THbFloatingForm.Paint;
var
  Tokens: THbTokens;
  Scope: THbPaintScope;
  Ppi: Integer;
  Scale: Single;
  CardR, PillR: TGPRectF;
  Path: TGPGraphicsPath;
  Brush: TGPSolidBrush;
  Pen: TGPPen;
  LDC: HDC;
  LFont, LOldFont: HFONT;
  LPrevBk: Integer;
  PillRectPx: TRect;
begin
  Tokens := THbTheme.Tokens;
  Ppi := Max(96, EffectivePPI);
  Scale := Ppi / 96.0;

  Canvas.Brush.Style := bsSolid;
  Canvas.Brush.Color := AlphaColorToColor(Tokens.Surface);
  Canvas.FillRect(ClientRect);

  Scope := THbPaintScope.BeginPaint(Canvas, ClientRect);
  try
    CardR := MakeRect(0.5, 0.5, Max(2.0, ClientWidth - 1.0), Max(2.0, ClientHeight - 1.0));
    Brush := THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.Surface));
    Scope.Graphics.FillRectangle(Brush, CardR);
    Pen := THbGdiPlusScratchpad.Pen(ColorToARGB(Tokens.Border), Max(1.0, Scale));
    Scope.Graphics.DrawRectangle(Pen, CardR);

    if FOptions.BorderlessChrome then
    begin
      // WP5 无边框自绘标题栏：底部 1px 分隔线 + 标题文字（36 DIP 带内）
      Pen := THbGdiPlusScratchpad.Pen(ColorToARGB(Tokens.Border), Max(1.0, Scale));
      Scope.Graphics.DrawLine(Pen, MakePoint(0.5, FTitleStripPx + 0.5),
        MakePoint(ClientWidth - 0.5, FTitleStripPx + 0.5));
    end;

    if FIsPinned then
    begin
      PillR := MakeRect(Max(8.0, ClientWidth - 58.0 * Scale), 8.0 * Scale,
        46.0 * Scale, 20.0 * Scale);
      Path := HbCreateRoundRectPath(PillR, PillR.Height * 0.5);
      try
        Brush := THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.Soft));
        Scope.Graphics.FillPath(Brush, Path);
        Pen := THbGdiPlusScratchpad.Pen(ColorToARGB(Tokens.Primary), 1.0);
        Scope.Graphics.DrawPath(Pen, Path);
      finally
        Path.Free;
      end;
    end;
  finally
    Scope.EndPaint;
  end;

  if FIsPinned then
  begin
    LDC := Canvas.Handle;
    LPrevBk := SetBkMode(LDC, TRANSPARENT);
    try
      LFont := CreateFontW(-Max(1, Round(11.0 * Scale)), 0, 0, 0, FW_SEMIBOLD,
        0, 0, 0, DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS,
        CLEARTYPE_QUALITY, DEFAULT_PITCH or FF_DONTCARE, PChar(Tokens.FontFamily));
      LOldFont := SelectObject(LDC, LFont);
      try
        SetTextColor(LDC, ColorToRGB(AlphaColorToColor(Tokens.Primary)));
        PillRectPx := Rect(Max(8, ClientWidth - Round(58.0 * Scale)), Round(8.0 * Scale),
          ClientWidth - Round(12.0 * Scale), Round(28.0 * Scale));
        DrawTextW(LDC, 'PIN', 3, PillRectPx, DT_CENTER or DT_VCENTER or DT_SINGLELINE);
      finally
        SelectObject(LDC, LOldFont);
        DeleteObject(LFont);
      end;
    finally
      SetBkMode(LDC, LPrevBk);
    end;
  end;

  if FOptions.BorderlessChrome and (Caption <> '') then
  begin
    LDC := Canvas.Handle;
    LPrevBk := SetBkMode(LDC, TRANSPARENT);
    try
      LFont := CreateFontW(-Max(1, Round(13.0 * Scale)), 0, 0, 0, FW_SEMIBOLD,
        0, 0, 0, DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS,
        CLEARTYPE_QUALITY, DEFAULT_PITCH or FF_DONTCARE, PChar(Tokens.FontFamily));
      LOldFont := SelectObject(LDC, LFont);
      try
        SetTextColor(LDC, ColorToRGB(AlphaColorToColor(Tokens.Ink)));
        PillRectPx := Rect(Round(12.0 * Scale),
          Round((FTitleStripPx - 20.0 * Scale) / 2.0),
          Max(Round(12.0 * Scale), ClientWidth - Round(56.0 * Scale)),
          Round((FTitleStripPx - 20.0 * Scale) / 2.0) + Round(20.0 * Scale));
        DrawTextW(LDC, PChar(Caption), -1, PillRectPx,
          DT_LEFT or DT_VCENTER or DT_SINGLELINE or DT_END_ELLIPSIS);
      finally
        SelectObject(LDC, LOldFont);
        DeleteObject(LFont);
      end;
    finally
      SetBkMode(LDC, LPrevBk);
    end;
  end;
end;

procedure THbFloatingForm.ClampToMonitor;
var
  Mon: TMonitor;
  WorkR, CurR, Clamped: TRect;
  Ppi: Integer;
begin
  if HandleAllocated then
    Mon := Screen.MonitorFromWindow(Handle, mdNearest)
  else
    Mon := Screen.MonitorFromRect(BoundsRect, mdNearest);
  if not Assigned(Mon) then
    Mon := Screen.PrimaryMonitor;

  if Assigned(Mon) then
  begin
    WorkR := Mon.WorkareaRect;
    Ppi := EffectivePPI;
    if HandleAllocated and GetWindowRect(Handle, CurR) then
    begin
    end
    else
      CurR := BoundsRect;
    Clamped := THbMonitorGuardMath.ClampWindowToWorkarea(
      CurR, WorkR, Ppi, 32.0, 0.92, 48.0, False);
    if Clamped <> CurR then
      SetBounds(Clamped.Left, Clamped.Top, Clamped.Width, Clamped.Height);
  end;
end;

procedure THbFloatingForm.ShowNoActivate;
var
  ExStyle, TempStyle, CurrentStyle: NativeInt;
  InsertAfter, PrevActive, PrevFocus: HWND;
begin
  Inc(FCloseGeneration);
  FClosingNotified := False;
  FDeferredClosePending := False;
  if not HandleAllocated then
    HandleNeeded;
  // Save the caller's active window/focus before flipping Visible := True.
  // VCL's TCustomForm.CMShowingChanged calls SetFocus on its first focusable child
  // (e.g. a nested TEdit), which synchronously activates this floating form even
  // when WS_EX_NOACTIVATE is set, stealing startup keyboard focus from the main form.
  PrevActive := GetActiveWindow;
  PrevFocus := GetFocus;
  // Temporarily set WS_EX_NOACTIVATE while flipping VCL Visible := True so VCL's
  // internal SW_SHOW never steals foreground focus.
  ExStyle := GetWindowLongPtr(Handle, GWL_EXSTYLE);
  TempStyle := ExStyle or NativeInt(WS_EX_NOACTIVATE);
  if TempStyle <> ExStyle then
    SetWindowLongPtr(Handle, GWL_EXSTYLE, TempStyle);
  Visible := True;
  ShowWindow(Handle, SW_SHOWNOACTIVATE);
  if FOptions.OwnerBoundPopup then
    InsertAfter := HWND_NOTOPMOST
  else if FOptions.Topmost then
    InsertAfter := HWND_TOPMOST
  else
    InsertAfter := HWND_TOP;
  SetWindowPos(Handle, InsertAfter, Left, Top, Width, Height,
    SWP_NOMOVE or SWP_NOSIZE or SWP_NOACTIVATE or SWP_SHOWWINDOW);
  if not FOptions.NoActivate then
  begin
    CurrentStyle := GetWindowLongPtr(Handle, GWL_EXSTYLE);
    SetWindowLongPtr(Handle, GWL_EXSTYLE, CurrentStyle and (not NativeInt(WS_EX_NOACTIVATE)));
  end;
  if (PrevActive <> 0) and (PrevActive <> Handle) and IsWindow(PrevActive) and
     (GetActiveWindow = Handle) then
  begin
    SetActiveWindow(PrevActive);
    if (PrevFocus <> 0) and IsWindow(PrevFocus) then
      Winapi.Windows.SetFocus(PrevFocus);
  end;
  NotifyBoundsChanged;
end;

procedure THbFloatingForm.SetTopmost(ATopmost: Boolean);
var
  InsertAfter: HWND;
  Effective: Boolean;
begin
  Effective := ATopmost and (not FOptions.OwnerBoundPopup);
  FOptions.Topmost := Effective;
  if not HandleAllocated then
    Exit;
  if Effective then
    InsertAfter := HWND_TOPMOST
  else
    InsertAfter := HWND_NOTOPMOST;
  SetWindowPos(Handle, InsertAfter, 0, 0, 0, 0,
    SWP_NOMOVE or SWP_NOSIZE or SWP_NOACTIVATE);
end;

procedure THbFloatingForm.SetOpacity(AAlpha: Byte);
begin
  FOptions.Opacity := THbFloatingOptions.NormalizeAlpha(AAlpha);
  ApplyExStylesFromOptions;
end;

procedure THbFloatingForm.SetClickThrough(AClickThrough: Boolean);
begin
  FOptions.ClickThrough := AClickThrough;
  ApplyExStylesFromOptions;
end;

procedure THbFloatingForm.ResetInteractive;
begin
  SetClickThrough(False);
end;

procedure THbFloatingForm.SetNoActivate(ANoActivate: Boolean);
begin
  FOptions.NoActivate := ANoActivate;
  ApplyExStylesFromOptions;
end;

procedure THbFloatingForm.SnapToAnchor(AAnchor: THbFloatingAnchor; const AOffsetDip: TPoint);
var
  Mon: TMonitor;
  WorkR, CandR, Clamped: TRect;
  Ppi: Integer;
  Scale: Single;
  Ox, Oy, LLeft, LTop: Integer;
begin
  FOptions.Anchor := AAnchor;
  FOptions.AnchorOffsetDip := AOffsetDip;
  if AAnchor = faNone then
    Exit;

  if HandleAllocated then
    Mon := Screen.MonitorFromWindow(Handle, mdNearest)
  else
    Mon := Screen.PrimaryMonitor;
  if Mon = nil then
    Exit;

  WorkR := Mon.WorkareaRect;
  Ppi := Max(96, EffectivePPI);
  Scale := Ppi / 96.0;
  Ox := Round(AOffsetDip.X * Scale);
  Oy := Round(AOffsetDip.Y * Scale);

  case AAnchor of
    faTopLeft:
      begin
        LLeft := WorkR.Left + Ox;
        LTop := WorkR.Top + Oy;
      end;
    faTopRight:
      begin
        LLeft := WorkR.Right - Width - Ox;
        LTop := WorkR.Top + Oy;
      end;
    faBottomLeft:
      begin
        LLeft := WorkR.Left + Ox;
        LTop := WorkR.Bottom - Height - Oy;
      end;
    faBottomRight:
      begin
        LLeft := WorkR.Right - Width - Ox;
        LTop := WorkR.Bottom - Height - Oy;
      end;
  else
    // faCenter
    LLeft := WorkR.Left + (WorkR.Width - Width) div 2 + Ox;
    LTop := WorkR.Top + (WorkR.Height - Height) div 2 + Oy;
  end;

  CandR := Rect(LLeft, LTop, LLeft + Width, LTop + Height);
  Clamped := THbMonitorGuardMath.ClampWindowToWorkarea(
    CandR, WorkR, Ppi, 32.0, 0.92, 48.0, True);
  SetBounds(Clamped.Left, Clamped.Top, Clamped.Width, Clamped.Height);
  NotifyBoundsChanged;
end;

procedure THbFloatingForm.ApplyOptions(const AOptions: THbFloatingOptions);
var
  NewOwner: TCustomForm;
begin
  NewOwner := FOwnerForm;
  FOptions := AOptions;
  FOptions.Opacity := THbFloatingOptions.NormalizeAlpha(AOptions.Opacity);
  if FOptions.OwnerBoundPopup then
  begin
    FOptions.Topmost := False;
    FOptions.NoActivate := True;
  end;
  if FOptions.OwnerBoundPopup and (NewOwner <> nil) then
  begin
    PopupMode := pmExplicit;
    PopupParent := NewOwner;
  end;
  SetTopmost(FOptions.Topmost);
  ApplyExStylesFromOptions;
  ApplyBorderlessChrome;
  ApplyOwnerBoundPopup;
  if (NewOwner <> nil) and (not FOptions.OwnerBoundPopup) and Assigned(FOwnerSyncTimer) then
    FOwnerSyncTimer.Enabled := False;
  if FOptions.Anchor <> faNone then
    SnapToAnchor(FOptions.Anchor, FOptions.AnchorOffsetDip);
end;

{ THbFloatingWindowManager }

constructor THbFloatingWindowManager.Create(AMainForm: TCustomForm);
begin
  Create(AMainForm, THbFloatingCapacityPolicy.DefaultPolicy);
end;

constructor THbFloatingWindowManager.Create(AMainForm: TCustomForm;
  const APolicy: THbFloatingCapacityPolicy);
var
  Pol: THbFloatingCapacityPolicy;
begin
  inherited Create;
  FMainForm := AMainForm;
  if APolicy.Unlimited or (APolicy.NormalCapacity > 0) then
    Pol := APolicy
  else
    Pol := THbFloatingCapacityPolicy.DefaultPolicy;

  FRegistry := THbFloatingScopeRegistry.Create(Pol, Screen.Width, Screen.Height);
  FForms := TDictionary<string, THbFloatingForm>.Create;
end;

destructor THbFloatingWindowManager.Destroy;
begin
  CloseAll;
  FForms.Free;
  FRegistry.Free;
  inherited;
end;

procedure THbFloatingWindowManager.OnFormBoundsChanged(Sender: TObject);
var
  Form: THbFloatingForm;
  Ppi: Integer;
begin
  if not (Sender is THbFloatingForm) then
    Exit;
  Form := THbFloatingForm(Sender);
  if (FRegistry = nil) or (not Form.ScopeKey.IsValid) then
    Exit;
  Ppi := Form.EffectivePPI;
  FRegistry.UpdateBounds(Form.ScopeKey, Form.Left, Form.Top, Form.Width, Form.Height, Ppi);
end;

function THbFloatingWindowManager.OpenOrShow(const AKey: THbFloatingScopeKey;
  const ATitle: string; AStealFocus: Boolean): THbFloatingForm;
var
  Reused: Boolean;
  EvictedKey: THbFloatingScopeKey;
  Form: THbFloatingForm;
  OldForm: THbFloatingForm;
  TitleText: string;
begin
  if ATitle <> '' then
    TitleText := ATitle
  else
    TitleText := 'Floating - ' + AKey.ObjectId;

  // Sync screen dimensions
  FRegistry.SetScreenDimensions(Screen.Width, Screen.Height);

  // Register in registry (returns False cleanly unless RaiseOnExceeded = True)
  if not FRegistry.RegisterOrReuse(AKey, TitleText, Reused, EvictedKey) then
    Exit(nil);

  // If a window was evicted, close and free its VCL form
  if EvictedKey.IsValid then
  begin
    if FForms.TryGetValue(EvictedKey.KeyString, OldForm) then
    begin
      FForms.Remove(EvictedKey.KeyString);
      OldForm.Close;
      OldForm.Free;
    end;
  end;

  if Reused and FForms.TryGetValue(AKey.KeyString, Form) then
  begin
    Form.Caption := TitleText;
    Form.ClampToMonitor;
    if AStealFocus then
      Form.Show
    else
      Form.ShowNoActivate;
    OnFormBoundsChanged(Form);
    Result := Form;
    Exit;
  end;

  // Create new VCL form
  Form := THbFloatingForm.CreateNew(nil);
  Form.ScopeKey := AKey;
  Form.Caption := TitleText;
  Form.OnFloatingClose := OnFormClosed;
  Form.OnBoundsChanged := OnFormBoundsChanged;
  Form.ClampToMonitor;

  FForms.Add(AKey.KeyString, Form);

  if AStealFocus then
    Form.Show
  else
    Form.ShowNoActivate;

  OnFormBoundsChanged(Form);
  Result := Form;
end;

procedure THbFloatingWindowManager.OnFormClosed(Sender: TObject;
  const AKey: THbFloatingScopeKey);
begin
  FRegistry.UnregisterWindow(AKey);
  FForms.Remove(AKey.KeyString);
end;

procedure THbFloatingWindowManager.CloseForm(const AKey: THbFloatingScopeKey);
var
  Form: THbFloatingForm;
begin
  if FForms.TryGetValue(AKey.KeyString, Form) then
  begin
    FForms.Remove(AKey.KeyString);
    FRegistry.UnregisterWindow(AKey);
    Form.Close;
    Form.Free;
  end;
end;

procedure THbFloatingWindowManager.CloseAll;
var
  Snap: TArray<THbFloatingForm>;
  I: Integer;
begin
  Snap := FForms.Values.ToArray;
  FForms.Clear;
  for var W in FRegistry.GetOpenWindows do
    FRegistry.UnregisterWindow(W.Key);
  for I := 0 to High(Snap) do
  begin
    if Snap[I] <> nil then
    begin
      Snap[I].OnFloatingClose := nil;
      Snap[I].Close;
      Snap[I].Free;
    end;
  end;
end;

procedure THbFloatingWindowManager.SetPinned(const AKey: THbFloatingScopeKey;
  APinned: Boolean);
var
  Form: THbFloatingForm;
begin
  FRegistry.SetPinned(AKey, APinned);
  if FForms.TryGetValue(AKey.KeyString, Form) then
    Form.IsPinned := APinned;
end;

procedure THbFloatingWindowManager.RebindFollowTarget(const AOldKey,
  ANewKey: THbFloatingScopeKey; const ANewTitle: string);
var
  Form: THbFloatingForm;
begin
  FRegistry.RebindTarget(AOldKey, ANewKey, ANewTitle);
  if FForms.TryGetValue(AOldKey.KeyString, Form) then
  begin
    FForms.Remove(AOldKey.KeyString);
    Form.ScopeKey := ANewKey;
    if ANewTitle <> '' then
      Form.Caption := ANewTitle;
    FForms.Add(ANewKey.KeyString, Form);
  end;
end;

procedure THbFloatingWindowManager.ResetAllClickThroughInteractive;
var
  Pair: TPair<string, THbFloatingForm>;
begin
  for Pair in FForms do
    Pair.Value.ResetInteractive;
end;

procedure THbFloatingWindowManager.SyncMainFormMinimize;
var
  Pair: TPair<string, THbFloatingForm>;
begin
  for Pair in FForms do
    ShowWindow(Pair.Value.Handle, SW_HIDE);
end;

procedure THbFloatingWindowManager.SyncMainFormRestore;
var
  Pair: TPair<string, THbFloatingForm>;
begin
  for Pair in FForms do
    ShowWindow(Pair.Value.Handle, SW_SHOWNOACTIVATE);
end;

procedure THbFloatingWindowManager.SyncMainFormClose;
begin
  CloseAll;
end;

procedure THbFloatingWindowManager.ClampAllToMonitors;
var
  Pair: TPair<string, THbFloatingForm>;
begin
  for Pair in FForms do
    Pair.Value.ClampToMonitor;
end;

function THbFloatingWindowManager.GetOpenFormCount: Integer;
begin
  Result := FForms.Count;
end;

function THbFloatingWindowManager.TryGetForm(const AKey: THbFloatingScopeKey;
  out AForm: THbFloatingForm): Boolean;
begin
  Result := FForms.TryGetValue(AKey.KeyString, AForm);
end;

end.
