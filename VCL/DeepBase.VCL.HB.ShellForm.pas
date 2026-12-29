{ ============================================================================
  DeepBase.VCL.HB.ShellForm - Borderless Mica Form, Clock & Legacy Host (v3.1)

  Gate 0:
  1. 复用检查：现有最近邻是 VCL/DeepBase.VCL.HB.Floating.pas（仅适用工具浮窗，
     仍走 GDI+ 与 TTimer，不含 WM_NCCALCSIZE/Snap Layouts/高精度线程节拍器）。
  2. 不复用理由：主窗无白边融合、自管三键、防拖边黑边、单帧原子换肤、托盘
     隐身恢复及混合旧子页分层容器属于独立主窗壳职责。
  3. 落位：DeepBase/VCL/DeepBase.VCL.HB.ShellForm.pas（已登记入 DeepBaseVCL.dpk）。
  ============================================================================ }

unit DeepBase.VCL.HB.ShellForm;

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  Winapi.Windows,
  Winapi.Messages,
  Winapi.MultiMon,
  System.SysUtils,
  System.Classes,
  System.Types,
  System.UITypes,
  System.Math,
  System.SyncObjs,
  Vcl.Forms,
  Vcl.Controls,
  Vcl.Graphics,
  Vcl.ExtCtrls,
  DeepBase.HB.Core,
  DeepBase.HB.VisualDerive,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.Gpu.Api,
  DeepBase.VCL.HB.Gpu;

type
  THbCaptionButtonHit = (cbhNone, cbhMin, cbhMax, cbhClose);

  { 过渡期旧 VCL 子页托管容器：
    主窗开启 WS_EX_NOREDIRECTIONBITMAP 时，所有旧式 GDI+ 子页统一收进本分层容器
    （CreateParams 写入 WS_EX_LAYERED，CreateWnd 设置 alpha=255），保证 100% 可见、
    非激活页 Visible=False、句柄重建不丢分层标志。 }
  THbLegacyPageHost = class(TCustomControl)
  private
    FUseLayered: Boolean;
    FBgColor: TColor;
    procedure ApplyLayeredAlpha;
  protected
    procedure CreateParams(var Params: TCreateParams); override;
    procedure CreateWnd; override;
    procedure WMEraseBkgnd(var Message: TWMEraseBkgnd); message WM_ERASEBKGND;
    procedure Paint; override;
  public
    constructor Create(AOwner: TComponent; AUseLayered: Boolean = True); reintroduce;
    procedure ApplyVisualColor(ABgColor: TAlphaColor);
    property UseLayered: Boolean read FUseLayered;
    property BgColor: TColor read FBgColor;
  end;

  { 后台高精度等待节拍线程：
    - 无动画时睡眠在内核事件上（CPU 0%）
    - 动画期按显示器刷新率触发，用原子标志合并为单条 WM_HB_SHELL_FRAME
    - 模态拖边/菜单循环期间 PostMessage 仍照常派发不冻结 }
  THbFrameClockThread = class(TThread)
  private
    FTargetWnd: HWND;
    FWakeEvent: TEvent;
    FActiveCount: Integer;
    FInFlight: Integer;
    FIntervalUs: Int64;
    FStopFlag: Integer;
    FIsHighRes: Boolean;
  protected
    procedure Execute; override;
  public
    constructor Create(ATargetWnd: HWND);
    destructor Destroy; override;
    procedure SetTargetRefreshHz(AHz: Integer);
    procedure SetActive(AActive: Boolean);
    procedure NotifyFrameConsumed;
    procedure RequestStop;
    property IsHighResTimer: Boolean read FIsHighRes;
  end;

  THbShellRenderEvent = procedure(Sender: TObject; AWidthPx, AHeightPx, ADpi: Integer;
    const AVisual: THbDerivedVisual; out AFrame: THbPremulBitmap) of object;
  THbShellHitTestEvent = procedure(Sender: TObject; AX, AY: Integer;
    out AIsDragCaption: Boolean; out ACapBtn: THbCaptionButtonHit) of object;
  THbShellFrameTickEvent = procedure(Sender: TObject; ADtSec: Double;
    out AKeepRunning: Boolean) of object;

  { 无白边一体化主窗外壳（实现 Round 1-4 全部窗口/时钟/防闪/原子换肤铁律） }
  THbShellForm = class(TCustomForm)
  private
    FBackend: IHbRenderBackend;
    FClock: THbFrameClockThread;
    FVisual: THbDerivedVisual;
    FAppliedRev: Int64;
    FCurrentDpi: Integer;
    FHeaderHeightDip: Integer;
    FUseNoRedirection: Boolean;
    FMinimizeToTray: Boolean;
    FFallbackToRedirected: Boolean;
    FCloakPending: Boolean;
    FCloakWatchdog: TTimer;
    FTrayTrimTimer: TTimer;
    FInSizeMove: Boolean;
    FDragStartWidth: Integer;
    FLastMidReflowTick: UInt64;
    FLastFrameQpc: Int64;
    FQpcFreq: Int64;
    FHoverBtn: THbCaptionButtonHit;
    FPressedBtn: THbCaptionButtonHit;
    FTrackingNcMouse: Boolean;
    FSceneDirty: Boolean;

    FOnRenderScene: THbShellRenderEvent;
    FOnShellHitTest: THbShellHitTestEvent;
    FOnFrameTick: THbShellFrameTickEvent;
    FOnCaptionBtnChanged: TNotifyEvent;
    FOnVisualApplied: TNotifyEvent;
    FOnTrayTrim: TNotifyEvent;
    FOnMidDragReflow: TNotifyEvent;
    FOnSizeMoveTrim: TNotifyEvent;
    procedure SyncLegacyHosts(ABgColor: TAlphaColor);
    procedure FallbackToRedirectedIfUnsafe;

    procedure EnsureVisualDerived;
    procedure OnCloakWatchdog(Sender: TObject);
    procedure OnTrayTrimTimer(Sender: TObject);
    procedure SafeUncloak;
    procedure RenderAndPresentNow(AWaitVSync: Boolean; AWaitCommit: Boolean);
    procedure ExecuteCaptionAction(ABtn: THbCaptionButtonHit);
    procedure ShowSystemMenuAt(AScreenX, AScreenY: Integer);
    function DefaultCaptionHit(AClientX, AClientY: Integer;
      out AIsDrag: Boolean; out ABtn: THbCaptionButtonHit): Boolean;

    procedure WMEraseBkgnd(var Message: TWMEraseBkgnd); message WM_ERASEBKGND;
    procedure WMPaint(var Message: TWMPaint); message WM_PAINT;
    procedure WMNCCalcSize(var Message: TWMNCCalcSize); message WM_NCCALCSIZE;
    procedure WMNCHitTest(var Message: TWMNCHitTest); message WM_NCHITTEST;
    procedure WMNCActivate(var Message: TWMNCActivate); message WM_NCACTIVATE;
    procedure WMNCMouseMove(var Message: TMessage); message WM_NCMOUSEMOVE;
    procedure WMNCMouseLeave(var Message: TMessage); message WM_NCMOUSELEAVE;
    procedure WMNCLButtonDown(var Message: TMessage); message WM_NCLBUTTONDOWN;
    procedure WMNCLButtonUp(var Message: TMessage); message WM_NCLBUTTONUP;
    procedure WMNCRButtonUp(var Message: TMessage); message WM_NCRBUTTONUP;
    procedure WMDpiChanged(var Message: TMessage); message WM_DPICHANGED;
    procedure WMEnterSizeMove(var Message: TMessage); message WM_ENTERSIZEMOVE;
    procedure WMExitSizeMove(var Message: TMessage); message WM_EXITSIZEMOVE;
    procedure WMSize(var Message: TWMSize); message WM_SIZE;
    procedure WMParentNotify(var Message: TWMParentNotify); message WM_PARENTNOTIFY;
    procedure WMSysCommand(var Message: TWMSysCommand); message WM_SYSCOMMAND;
    procedure WMSettingChange(var Message: TMessage); message WM_SETTINGCHANGE;
    procedure WMDwmCompositionChanged(var Message: TMessage); message WM_DWMCOMPOSITIONCHANGED;
    procedure WMHbShellFrame(var Message: TMessage); message WM_HB_SHELL_FRAME;
    procedure WMHbThemeChanged(var Message: TMessage); message WM_HB_THEME_CHANGED;
  protected
    procedure CreateParams(var Params: TCreateParams); override;
    procedure CreateWnd; override;
    procedure DestroyWnd; override;
  public
    constructor CreateNew(AOwner: TComponent; AUseNoRedirection: Boolean = True); reintroduce;
    destructor Destroy; override;

    procedure MarkSceneDirty;
    procedure SetAnimationActive(AActive: Boolean);
    procedure ApplyVisualThemeAtomic(AForce: Boolean = False);
    procedure HideToTray;
    procedure ShowFromTray;
    procedure AuditDirectChildren;

    property Visual: THbDerivedVisual read FVisual;
    property CurrentDpi: Integer read FCurrentDpi;
    property UseNoRedirection: Boolean read FUseNoRedirection;
    property FallbackToRedirected: Boolean read FFallbackToRedirected;
    property MinimizeToTray: Boolean read FMinimizeToTray write FMinimizeToTray;
    property HeaderHeightDip: Integer read FHeaderHeightDip write FHeaderHeightDip;
    property HoverCaptionButton: THbCaptionButtonHit read FHoverBtn;
    property PressedCaptionButton: THbCaptionButtonHit read FPressedBtn;
    property Backend: IHbRenderBackend read FBackend;
    property OnRenderScene: THbShellRenderEvent read FOnRenderScene write FOnRenderScene;
    property OnShellHitTest: THbShellHitTestEvent read FOnShellHitTest write FOnShellHitTest;
    property OnFrameTick: THbShellFrameTickEvent read FOnFrameTick write FOnFrameTick;
    property OnCaptionBtnChanged: TNotifyEvent read FOnCaptionBtnChanged write FOnCaptionBtnChanged;
    property OnVisualApplied: TNotifyEvent read FOnVisualApplied write FOnVisualApplied;
    property OnTrayTrim: TNotifyEvent read FOnTrayTrim write FOnTrayTrim;
    property OnMidDragReflow: TNotifyEvent read FOnMidDragReflow write FOnMidDragReflow;
    property OnSizeMoveTrim: TNotifyEvent read FOnSizeMoveTrim write FOnSizeMoveTrim;
  end;

{ 纯检查函数：审计主窗直接子窗口是否存在非 WS_EX_LAYERED 子窗 }
function HbAuditDirectChildWindows(AMainWnd: HWND; ARequireLayered: Boolean;
  out AOffendingCount: Integer): Boolean;

implementation

const
  HB_WM_NCMOUSELEAVE = $02A2;
  HB_TME_NONCLIENT = $00000010;
  HB_TME_LEAVE = $00000002;
  HB_HTMINBUTTON = 8;
  HB_HTMAXBUTTON = 9;
  HB_HTCLOSE = 20;

function HbAuditDirectChildWindows(AMainWnd: HWND; ARequireLayered: Boolean;
  out AOffendingCount: Integer): Boolean;
var
  Child: HWND;
  ExStyle: LONG_PTR;
begin
  AOffendingCount := 0;
  if (not ARequireLayered) or (AMainWnd = 0) then
    Exit(True);
  Child := GetWindow(AMainWnd, GW_CHILD);
  while Child <> 0 do
  begin
    ExStyle := GetWindowLongPtrW(Child, GWL_EXSTYLE);
    if (ExStyle and HB_WS_EX_LAYERED) = 0 then
      Inc(AOffendingCount);
    Child := GetWindow(Child, GW_HWNDNEXT);
  end;
  Result := AOffendingCount = 0;
end;

{ THbLegacyPageHost }

constructor THbLegacyPageHost.Create(AOwner: TComponent; AUseLayered: Boolean);
begin
  inherited Create(AOwner);
  FUseLayered := AUseLayered and HbProcessSupportsChildLayeredWindows;
  FBgColor := RGB(TAlphaColorRec(THbTheme.Tokens.Surface).R,
    TAlphaColorRec(THbTheme.Tokens.Surface).G, TAlphaColorRec(THbTheme.Tokens.Surface).B);
  Color := FBgColor;
  ControlStyle := ControlStyle + [csAcceptsControls, csOpaque] - [csParentBackground];
  DoubleBuffered := True;
end;

procedure THbLegacyPageHost.CreateParams(var Params: TCreateParams);
begin
  inherited CreateParams(Params);
  if FUseLayered then
    Params.ExStyle := Params.ExStyle or HB_WS_EX_LAYERED;
  Params.Style := Params.Style or WS_CLIPCHILDREN or WS_CLIPSIBLINGS;
end;

procedure THbLegacyPageHost.ApplyLayeredAlpha;
begin
  if HandleAllocated and FUseLayered then
    SetLayeredWindowAttributes(Handle, 0, 255, LWA_ALPHA);
end;

procedure THbLegacyPageHost.CreateWnd;
begin
  inherited CreateWnd;
  ApplyLayeredAlpha;
end;

procedure THbLegacyPageHost.WMEraseBkgnd(var Message: TWMEraseBkgnd);
var
  LBrush: HBRUSH;
  LR: TRect;
begin
  if (Message.DC <> 0) and Winapi.Windows.GetClientRect(Handle, LR) then
  begin
    LBrush := CreateSolidBrush(ColorToRGB(FBgColor));
    if LBrush <> 0 then
    try
      FillRect(Message.DC, LR, LBrush);
    finally
      DeleteObject(LBrush);
    end;
  end;
  Message.Result := 1;
end;

procedure THbLegacyPageHost.Paint;
begin
  Canvas.Brush.Color := FBgColor;
  Canvas.FillRect(ClientRect);
end;

procedure THbLegacyPageHost.ApplyVisualColor(ABgColor: TAlphaColor);
begin
  FBgColor := TColor(RGB(TAlphaColorRec(ABgColor).R, TAlphaColorRec(ABgColor).G,
    TAlphaColorRec(ABgColor).B));
  Color := FBgColor;
  ApplyLayeredAlpha;
  if HandleAllocated then
    Invalidate;
end;

{ THbFrameClockThread }

constructor THbFrameClockThread.Create(ATargetWnd: HWND);
begin
  // Create(False) 在 Delphi RTL 中会在 AfterConstruction 完成后安全唤醒线程，
  // 严禁在 Create(True) 构造函数体内直接调用 Start（会触发 EThread 异常）。
  FreeOnTerminate := False;
  FTargetWnd := ATargetWnd;
  FWakeEvent := TEvent.Create(nil, False, False, '');
  FIntervalUs := 16667;
  FActiveCount := 0;
  FInFlight := 0;
  FStopFlag := 0;
  inherited Create(False);
end;

destructor THbFrameClockThread.Destroy;
begin
  RequestStop;
  WaitFor;
  FreeAndNil(FWakeEvent);
  inherited Destroy;
end;

procedure THbFrameClockThread.RequestStop;
begin
  AtomicExchange(FStopFlag, 1);
  if FWakeEvent <> nil then
    FWakeEvent.SetEvent;
end;

procedure THbFrameClockThread.SetTargetRefreshHz(AHz: Integer);
begin
  if AHz < 30 then
    AHz := 60;
  AtomicExchange(FIntervalUs, Int64(Round(1000000.0 / AHz)));
end;

procedure THbFrameClockThread.SetActive(AActive: Boolean);
begin
  if AActive then
  begin
    if AtomicIncrement(FActiveCount) = 1 then
      FWakeEvent.SetEvent;
  end
  else
  begin
    if AtomicDecrement(FActiveCount) < 0 then
      AtomicExchange(FActiveCount, 0);
  end;
end;

procedure THbFrameClockThread.NotifyFrameConsumed;
begin
  AtomicExchange(FInFlight, 0);
end;

procedure THbFrameClockThread.Execute;
var
  TimerH: THandle;
  Handles: array[0..1] of THandle;
  DueTime: Int64;
  WaitRes: DWORD;
begin
  HbMaskFpuExceptions;
  TimerH := HbCreateHighResWaitableTimer(FIsHighRes);
  try
    Handles[0] := FWakeEvent.Handle;
    Handles[1] := TimerH;
    while AtomicCmpExchange(FStopFlag, 0, 0) = 0 do
    begin
      if AtomicCmpExchange(FActiveCount, 0, 0) <= 0 then
      begin
        if TimerH <> 0 then
          CancelWaitableTimer(TimerH);
        WaitForSingleObject(FWakeEvent.Handle, INFINITE);
        Continue;
      end;

      if TimerH <> 0 then
      begin
        DueTime := -AtomicCmpExchange(FIntervalUs, 0, 0) * 10; // 100ns units, relative
        SetWaitableTimer(TimerH, DueTime, 0, nil, nil, False);
        WaitRes := WaitForMultipleObjects(2, @Handles[0], False, INFINITE);
        if AtomicCmpExchange(FStopFlag, 0, 0) <> 0 then
          Break;
        if WaitRes = WAIT_OBJECT_0 + 1 then
        begin
          if (FTargetWnd <> 0) and (AtomicCmpExchange(FInFlight, 1, 0) = 0) then
            PostMessageW(FTargetWnd, WM_HB_SHELL_FRAME, 0, 0);
        end;
      end
      else
      begin
        Sleep(16);
        if (FTargetWnd <> 0) and (AtomicCmpExchange(FInFlight, 1, 0) = 0) then
          PostMessageW(FTargetWnd, WM_HB_SHELL_FRAME, 0, 0);
      end;
    end;
  finally
    if TimerH <> 0 then
      CloseHandle(TimerH);
  end;
end;

{ THbShellForm }

constructor THbShellForm.CreateNew(AOwner: TComponent; AUseNoRedirection: Boolean);
begin
  inherited CreateNew(AOwner, 0);
  HbMaskFpuExceptions;
  FUseNoRedirection := AUseNoRedirection;
  FAppliedRev := -1;
  FHeaderHeightDip := 52;
  FCurrentDpi := 96;
  FHoverBtn := cbhNone;
  FPressedBtn := cbhNone;
  FSceneDirty := True;
  DoubleBuffered := False;
  StyleElements := [];
  BorderStyle := bsSizeable;
  ShowInTaskBar := True;
  QueryPerformanceFrequency(FQpcFreq);
  QueryPerformanceCounter(FLastFrameQpc);

  FBackend := THbGpuBackend.Create;

  FCloakWatchdog := TTimer.Create(Self);
  FCloakWatchdog.Enabled := False;
  FCloakWatchdog.Interval := 500;
  FCloakWatchdog.OnTimer := OnCloakWatchdog;

  FTrayTrimTimer := TTimer.Create(Self);
  FTrayTrimTimer.Enabled := False;
  FTrayTrimTimer.Interval := 30000;
  FTrayTrimTimer.OnTimer := OnTrayTrimTimer;

  EnsureVisualDerived;
end;

destructor THbShellForm.Destroy;
begin
  if FClock <> nil then
  begin
    FClock.RequestStop;
    FreeAndNil(FClock);
  end;
  if FBackend <> nil then
  begin
    FBackend.Shutdown;
    FBackend := nil;
  end;
  inherited Destroy;
end;

function HbColorRefToAlphaColor(C: COLORREF): TAlphaColor; inline;
begin
  Result := TAlphaColor($FF000000) or
    (TAlphaColor(C and $000000FF) shl 16) or
    (TAlphaColor(C and $0000FF00)) or
    (TAlphaColor(C and $00FF0000) shr 16);
end;

procedure THbShellForm.EnsureVisualDerived;
var
  Flags: THbSystemVisualFlags;
begin
  Flags := THbSystemVisualFlags.DefaultStandard(
    HbIsWin11MicaCapable, HbIsSystemTransparencyEnabled);
  Flags.IsHighContrast := HbIsSystemHighContrastEnabled;
  Flags.ReduceMotion := HbIsReduceMotionEnabled;
  Flags.PowerSaver := HbIsPowerSaverOrBattery;
  if Flags.IsHighContrast then
  begin
    Flags.HcWindowColor := HbColorRefToAlphaColor(GetSysColor(COLOR_WINDOW));
    Flags.HcWindowTextColor := HbColorRefToAlphaColor(GetSysColor(COLOR_WINDOWTEXT));
    Flags.HcGrayTextColor := HbColorRefToAlphaColor(GetSysColor(COLOR_GRAYTEXT));
    Flags.HcHighlightColor := HbColorRefToAlphaColor(GetSysColor(COLOR_HIGHLIGHT));
    Flags.HcHighlightTextColor := HbColorRefToAlphaColor(GetSysColor(COLOR_HIGHLIGHTTEXT));
    Flags.HcBtnFaceColor := HbColorRefToAlphaColor(GetSysColor(COLOR_BTNFACE));
    Flags.HcBtnTextColor := HbColorRefToAlphaColor(GetSysColor(COLOR_BTNTEXT));
  end;
  FVisual := HbDeriveVisual(THbTheme.CurrentId, THbTheme.Tokens,
    THbTheme.CurrentDensity, Flags, FCurrentDpi);
end;

procedure THbShellForm.CreateParams(var Params: TCreateParams);
begin
  inherited CreateParams(Params);
  Params.Style := Params.Style or WS_OVERLAPPEDWINDOW or WS_SYSMENU or WS_CLIPCHILDREN;
  FUseNoRedirection := FUseNoRedirection and THbGpuBackend.CanUseDirectComposition and
    HbProcessSupportsChildLayeredWindows;
  if FUseNoRedirection then
    Params.ExStyle := Params.ExStyle or HB_WS_EX_NOREDIRECTIONBITMAP;
  // 去掉改尺寸整窗重画标记，消除拖边闪烁
  Params.WindowClass.style := Params.WindowClass.style and not (CS_HREDRAW or CS_VREDRAW);
end;

procedure THbShellForm.CreateWnd;
var
  R: TRect;
begin
  inherited CreateWnd;
  FCurrentDpi := HbGetWindowDpiSafe(Handle);
  EnsureVisualDerived;

  // 先隐身再画首帧，配 500ms 超时保险防卡在不可见状态
  FCloakPending := True;
  HbDwmCloakWindow(Handle, True);
  FCloakWatchdog.Enabled := True;

  HbDwmExtendFrameAllClient(Handle);
  HbDwmConfigureBackdrop(Handle, FVisual.ImmersiveDarkMode, FVisual.UseMica, HB_DWMWCP_ROUND);
  // 立即通知系统重跑 WM_NCCALCSIZE，彻底去掉顶部系统白底标题栏再初始化渲染尺寸
  SetWindowPos(Handle, 0, 0, 0, 0, 0,
    SWP_NOMOVE or SWP_NOSIZE or SWP_NOZORDER or SWP_NOACTIVATE or SWP_FRAMECHANGED);

  Winapi.Windows.GetClientRect(Handle, R);
  FBackend.InitializeForWindow(Handle, Max(8, R.Width), Max(8, R.Height), FCurrentDpi, FVisual, False);

  if FClock = nil then
  begin
    FClock := THbFrameClockThread.Create(Handle);
    FClock.SetTargetRefreshHz(FBackend.TargetRefreshCapHz);
  end;

  try
    FSceneDirty := True;
    FallbackToRedirectedIfUnsafe;
    RenderAndPresentNow(False, True);
  finally
    SafeUncloak;
  end;
end;

procedure THbShellForm.SyncLegacyHosts(ABgColor: TAlphaColor);
var
  I: Integer;
begin
  for I := 0 to ControlCount - 1 do
    if Controls[I] is THbLegacyPageHost then
      THbLegacyPageHost(Controls[I]).ApplyVisualColor(ABgColor);
end;

procedure THbShellForm.FallbackToRedirectedIfUnsafe;
var
  OffCount: Integer;
  ExStyle: LONG_PTR;
begin
  if (not HandleAllocated) or (not FUseNoRedirection) then
    Exit;
  if not HbAuditDirectChildWindows(Handle, True, OffCount) then
  begin
    // S-1: Runtime guard strips WS_EX_NOREDIRECTIONBITMAP cleanly when a non-layered child appears.
    ExStyle := GetWindowLongPtrW(Handle, GWL_EXSTYLE);
    SetWindowLongPtrW(Handle, GWL_EXSTYLE, ExStyle and (not HB_WS_EX_NOREDIRECTIONBITMAP));
    FUseNoRedirection := False;
    FFallbackToRedirected := True;
    SetWindowPos(Handle, 0, 0, 0, 0, 0,
      SWP_NOMOVE or SWP_NOSIZE or SWP_NOZORDER or SWP_NOACTIVATE or SWP_FRAMECHANGED);
  end;
end;

procedure THbShellForm.DestroyWnd;
begin
  if FClock <> nil then
  begin
    FClock.RequestStop;
    FreeAndNil(FClock);
  end;
  if FBackend <> nil then
    FBackend.Shutdown;
  inherited DestroyWnd;
end;

procedure THbShellForm.SafeUncloak;
begin
  if FCloakWatchdog <> nil then
    FCloakWatchdog.Enabled := False;
  if FCloakPending and HandleAllocated then
  begin
    FCloakPending := False;
    HbDwmCloakWindow(Handle, False);
  end;
end;

procedure THbShellForm.OnCloakWatchdog(Sender: TObject);
begin
  SafeUncloak;
end;

procedure THbShellForm.OnTrayTrimTimer(Sender: TObject);
begin
  FTrayTrimTimer.Enabled := False;
  if Visible then
    Exit;
  if FBackend <> nil then
    FBackend.TrimForTrayHide;
  if Assigned(FOnTrayTrim) then
    FOnTrayTrim(Self);
end;

procedure THbShellForm.MarkSceneDirty;
begin
  FSceneDirty := True;
  if HandleAllocated and Visible and (not FInSizeMove) then
    RenderAndPresentNow(False, False);
end;

procedure THbShellForm.SetAnimationActive(AActive: Boolean);
begin
  if FClock <> nil then
    FClock.SetActive(AActive);
end;

procedure THbShellForm.RenderAndPresentNow(AWaitVSync, AWaitCommit: Boolean);
var
  R: TRect;
  Frame: THbPremulBitmap;
begin
  if (not HandleAllocated) or (FBackend = nil) then
    Exit;
  Winapi.Windows.GetClientRect(Handle, R);
  if (R.Width <= 0) or (R.Height <= 0) then
    Exit;

  FBackend.EnsureSize(R.Width, R.Height, FCurrentDpi, FInSizeMove, FVisual);
  if Assigned(FOnRenderScene) then
  begin
    FOnRenderScene(Self, R.Width, R.Height, FCurrentDpi, FVisual, Frame);
    if Frame.IsValid then
    begin
      if not FBackend.PresentPremulFrame(Frame, R.Width, R.Height, FVisual, AWaitVSync) then
      begin
        if FBackend.RecoverIfNeeded(Handle, R.Width, R.Height, FCurrentDpi, FVisual) then
          FBackend.PresentPremulFrame(Frame, R.Width, R.Height, FVisual, False);
      end;
      if AWaitCommit then
        FBackend.WaitForCommit;
    end;
  end;
  FSceneDirty := False;
end;

procedure THbShellForm.ApplyVisualThemeAtomic(AForce: Boolean);
var
  CurRev: Int64;
begin
  CurRev := THbTheme.TokenRevision;
  if (not AForce) and (FAppliedRev = CurRev) then
    Exit;
  FAppliedRev := CurRev;
  EnsureVisualDerived;

  if HandleAllocated and IsWindowVisible(Handle) then
    SendMessageW(Handle, WM_SETREDRAW, 0, 0);
  try
    if HandleAllocated then
      HbDwmConfigureBackdrop(Handle, FVisual.ImmersiveDarkMode, FVisual.UseMica, HB_DWMWCP_ROUND);
    SyncLegacyHosts(FVisual.S0);
    if Assigned(FOnVisualApplied) then
      FOnVisualApplied(Self);
    FSceneDirty := True;
    if HandleAllocated and Visible then
      RenderAndPresentNow(False, False);
  finally
    if HandleAllocated and IsWindowVisible(Handle) then
    begin
      SendMessageW(Handle, WM_SETREDRAW, 1, 0);
      RedrawWindow(Handle, nil, 0, RDW_INVALIDATE or RDW_ALLCHILDREN or RDW_UPDATENOW or RDW_FRAME);
    end;
  end;
end;

procedure THbShellForm.HideToTray;
begin
  SetAnimationActive(False);
  Hide;
  FTrayTrimTimer.Enabled := False;
  FTrayTrimTimer.Enabled := True;
end;

procedure THbShellForm.ShowFromTray;
begin
  FTrayTrimTimer.Enabled := False;
  if not HandleAllocated then
    HandleNeeded;
  // 先隐身 -> 显示 -> 同步画好首帧并等合成完成 -> finally 解隐激活，零白闪
  FCloakPending := True;
  HbDwmCloakWindow(Handle, True);
  FCloakWatchdog.Enabled := True;
  try
    ShowWindow(Handle, SW_SHOWNOACTIVATE);
    Visible := True;
    RenderAndPresentNow(False, True);
    RedrawWindow(Handle, nil, 0, RDW_INVALIDATE or RDW_ALLCHILDREN or RDW_UPDATENOW);
  finally
    SafeUncloak;
  end;
  SetForegroundWindow(Handle);
end;

procedure THbShellForm.AuditDirectChildren;
begin
  FallbackToRedirectedIfUnsafe;
end;

procedure THbShellForm.WMParentNotify(var Message: TWMParentNotify);
begin
  inherited;
  if (Message.Event = WM_CREATE) and FUseNoRedirection then
    FallbackToRedirectedIfUnsafe;
end;

procedure THbShellForm.WMSysCommand(var Message: TWMSysCommand);
begin
  if ((Message.CmdType and $FFF0) = SC_MINIMIZE) and FMinimizeToTray then
  begin
    HideToTray;
    if Assigned(FOnTrayTrim) then
      FOnTrayTrim(Self);
    Message.Result := 0;
    Exit;
  end;
  inherited;
end;

procedure THbShellForm.WMEraseBkgnd(var Message: TWMEraseBkgnd);
begin
  Message.Result := 1;
end;

procedure THbShellForm.WMPaint(var Message: TWMPaint);
var
  PS: TPaintStruct;
begin
  BeginPaint(Handle, PS);
  EndPaint(Handle, PS);
  if (not FInSizeMove) and
     (FSceneDirty or ((FBackend <> nil) and (FBackend.Tier in [btHwndFallback, btSoftwareDib]))) then
    RenderAndPresentNow(False, False);
end;

procedure THbShellForm.WMNCCalcSize(var Message: TWMNCCalcSize);
var
  OrigTop, FrameX, FrameY, Pad: Integer;
  Mon: HMONITOR;
  MI: TMonitorInfo;
  Mask: Cardinal;
  P: PNCCalcSizeParams;
  PR: PRect;
begin
  if not Message.CalcValidRects then
  begin
    PR := PRect(Message.CalcSize_Params);
    OrigTop := PR^.Top;
    inherited;
    PR^.Top := OrigTop;
    Message.Result := 0;
    Exit;
  end;
  if Message.CalcValidRects then
  begin
    P := Message.CalcSize_Params;
    OrigTop := P^.rgrc[0].Top;
    inherited;
    // 保留左右下原生缩放边，仅清零顶部非客户区消除刺眼白底标题栏
    P^.rgrc[0].Top := OrigTop;
    if IsZoomed(Handle) then
    begin
      Mon := MonitorFromWindow(Handle, MONITOR_DEFAULTTONEAREST);
      FillChar(MI, SizeOf(MI), 0);
      MI.cbSize := SizeOf(MI);
      if GetMonitorInfoW(Mon, @MI) then
      begin
        P^.rgrc[0] := MI.rcWork;
        Mask := HbAutoHideTaskbarEdgeMask(Handle);
        if (Mask and 1) <> 0 then Inc(P^.rgrc[0].Left, 2);
        if (Mask and 2) <> 0 then Inc(P^.rgrc[0].Top, 2);
        if (Mask and 4) <> 0 then Dec(P^.rgrc[0].Right, 2);
        if (Mask and 8) <> 0 then Dec(P^.rgrc[0].Bottom, 2);
      end
      else
      begin
        Pad := HbGetSystemMetricsForDpiSafe(SM_CXPADDEDBORDER, FCurrentDpi);
        FrameX := HbGetSystemMetricsForDpiSafe(SM_CXSIZEFRAME, FCurrentDpi) + Pad;
        FrameY := HbGetSystemMetricsForDpiSafe(SM_CYSIZEFRAME, FCurrentDpi) + Pad;
        Inc(P^.rgrc[0].Left, FrameX);
        Dec(P^.rgrc[0].Right, FrameX);
        Inc(P^.rgrc[0].Top, FrameY);
        Dec(P^.rgrc[0].Bottom, FrameY);
      end;
    end;
    Message.Result := 0;
  end
  else
    inherited;
end;

function THbShellForm.DefaultCaptionHit(AClientX, AClientY: Integer;
  out AIsDrag: Boolean; out ABtn: THbCaptionButtonHit): Boolean;
var
  BtnW, BtnH, HeaderPx: Integer;
  R: TRect;
begin
  Result := False;
  AIsDrag := False;
  ABtn := cbhNone;
  Winapi.Windows.GetClientRect(Handle, R);
  HeaderPx := MulDiv(FHeaderHeightDip, FCurrentDpi, 96);
  if (AClientY < 0) or (AClientY >= HeaderPx) then
    Exit;

  BtnW := MulDiv(44, FCurrentDpi, 96);
  BtnH := HeaderPx;
  if AClientY <= BtnH then
  begin
    if AClientX >= R.Right - BtnW then
      ABtn := cbhClose
    else if AClientX >= R.Right - BtnW * 2 then
      ABtn := cbhMax
    else if AClientX >= R.Right - BtnW * 3 then
      ABtn := cbhMin;
  end;
  if ABtn = cbhNone then
    AIsDrag := True;
  Result := True;
end;

procedure THbShellForm.WMNCHitTest(var Message: TWMNCHitTest);
var
  DefHit: LRESULT;
  PtScreen, PtClient: TPoint;
  TopBorderPx: Integer;
  R: TRect;
  IsDrag: Boolean;
  CapBtn: THbCaptionButtonHit;
begin
  // 有符号屏幕坐标提取（防多屏负坐标溢出）
  PtScreen.X := SmallInt(Message.XPos);
  PtScreen.Y := SmallInt(Message.YPos);
  PtClient := PtScreen;
  Winapi.Windows.ScreenToClient(Handle, PtClient);

  // 先让 DefWindowProc 保留左/右/下原生缩放边，绝不调 DwmDefWindowProc（防幽灵旧按钮）
  DefHit := DefWindowProcW(Handle, WM_NCHITTEST, 0,
    MAKELPARAM(WORD(PtScreen.X), WORD(PtScreen.Y)));
  if DefHit in [HTLEFT, HTRIGHT, HTBOTTOM, HTBOTTOMLEFT, HTBOTTOMRIGHT] then
  begin
    Message.Result := DefHit;
    Exit;
  end;

  Winapi.Windows.GetClientRect(Handle, R);
  if not IsZoomed(Handle) then
  begin
    TopBorderPx := MulDiv(5, FCurrentDpi, 96);
    if (PtClient.Y >= 0) and (PtClient.Y < TopBorderPx) then
    begin
      if PtClient.X < TopBorderPx * 2 then
        Message.Result := HTTOPLEFT
      else if PtClient.X > R.Right - TopBorderPx * 2 then
        Message.Result := HTTOPRIGHT
      else
        Message.Result := HTTOP;
      Exit;
    end;
  end;

  IsDrag := False;
  CapBtn := cbhNone;
  if Assigned(FOnShellHitTest) then
    FOnShellHitTest(Self, PtClient.X, PtClient.Y, IsDrag, CapBtn)
  else
    DefaultCaptionHit(PtClient.X, PtClient.Y, IsDrag, CapBtn);

  case CapBtn of
    cbhMin:   Message.Result := HB_HTMINBUTTON;
    cbhMax:   Message.Result := HB_HTMAXBUTTON; // 触发 Win11 原生分屏浮层
    cbhClose: Message.Result := HB_HTCLOSE;
  else
    if IsDrag then
      Message.Result := HTCAPTION
    else
      Message.Result := HTCLIENT;
  end;
end;

procedure THbShellForm.WMNCActivate(var Message: TWMNCActivate);
begin
  // -1 避免 Win10 失焦时系统在顶边重画旧式白色边框残影
  Message.Result := DefWindowProcW(Handle, WM_NCACTIVATE, WPARAM(Message.Active), -1);
end;

procedure THbShellForm.WMNCMouseMove(var Message: TMessage);
var
  NewBtn: THbCaptionButtonHit;
  TME: TTrackMouseEvent;
begin
  case Message.WParam of
    HB_HTMINBUTTON: NewBtn := cbhMin;
    HB_HTMAXBUTTON: NewBtn := cbhMax;
    HB_HTCLOSE:     NewBtn := cbhClose;
  else
    NewBtn := cbhNone;
  end;
  if not FTrackingNcMouse then
  begin
    FillChar(TME, SizeOf(TME), 0);
    TME.cbSize := SizeOf(TME);
    TME.dwFlags := HB_TME_NONCLIENT or HB_TME_LEAVE;
    TME.hwndTrack := Handle;
    TrackMouseEvent(TME);
    FTrackingNcMouse := True;
  end;
  if NewBtn <> FHoverBtn then
  begin
    FHoverBtn := NewBtn;
    if Assigned(FOnCaptionBtnChanged) then
      FOnCaptionBtnChanged(Self);
    MarkSceneDirty;
  end;
  Message.Result := 0;
end;

procedure THbShellForm.WMNCMouseLeave(var Message: TMessage);
begin
  FTrackingNcMouse := False;
  if (FHoverBtn <> cbhNone) or (FPressedBtn <> cbhNone) then
  begin
    FHoverBtn := cbhNone;
    FPressedBtn := cbhNone;
    if Assigned(FOnCaptionBtnChanged) then
      FOnCaptionBtnChanged(Self);
    MarkSceneDirty;
  end;
  Message.Result := 0;
end;

procedure THbShellForm.WMNCLButtonDown(var Message: TMessage);
var
  HitBtn: THbCaptionButtonHit;
begin
  case Message.WParam of
    HB_HTMINBUTTON: HitBtn := cbhMin;
    HB_HTMAXBUTTON: HitBtn := cbhMax;
    HB_HTCLOSE:     HitBtn := cbhClose;
  else
    HitBtn := cbhNone;
  end;
  if HitBtn <> cbhNone then
  begin
    // 自己接管三键按下状态，阻止系统画出老式幽灵按钮
    FPressedBtn := HitBtn;
    if Assigned(FOnCaptionBtnChanged) then
      FOnCaptionBtnChanged(Self);
    MarkSceneDirty;
    Message.Result := 0;
    Exit;
  end;
  inherited;
end;

procedure THbShellForm.ExecuteCaptionAction(ABtn: THbCaptionButtonHit);
begin
  case ABtn of
    cbhMin:   HideToTray;
    cbhMax:
      if IsZoomed(Handle) then
        ShowWindow(Handle, SW_RESTORE)
      else
        ShowWindow(Handle, SW_MAXIMIZE);
    cbhClose: Close;
  end;
end;

procedure THbShellForm.WMNCLButtonUp(var Message: TMessage);
var
  HitBtn, PrevPressed: THbCaptionButtonHit;
begin
  case Message.WParam of
    HB_HTMINBUTTON: HitBtn := cbhMin;
    HB_HTMAXBUTTON: HitBtn := cbhMax;
    HB_HTCLOSE:     HitBtn := cbhClose;
  else
    HitBtn := cbhNone;
  end;
  PrevPressed := FPressedBtn;
  FPressedBtn := cbhNone;
  if PrevPressed <> cbhNone then
  begin
    if Assigned(FOnCaptionBtnChanged) then
      FOnCaptionBtnChanged(Self);
    MarkSceneDirty;
    if HitBtn = PrevPressed then
      ExecuteCaptionAction(HitBtn);
    Message.Result := 0;
    Exit;
  end;
  inherited;
end;

procedure THbShellForm.ShowSystemMenuAt(AScreenX, AScreenY: Integer);
var
  HMenu: Winapi.Windows.HMENU;
  Cmd: UINT;
begin
  HMenu := GetSystemMenu(Handle, False);
  if HMenu = 0 then
    Exit;
  Cmd := UINT(TrackPopupMenu(HMenu, TPM_RETURNCMD or TPM_LEFTALIGN or TPM_TOPALIGN,
    AScreenX, AScreenY, 0, Handle, nil));
  if Cmd <> 0 then
    PostMessageW(Handle, WM_SYSCOMMAND, Cmd, 0);
end;

procedure THbShellForm.WMNCRButtonUp(var Message: TMessage);
begin
  if Message.WParam = HTCAPTION then
  begin
    ShowSystemMenuAt(SmallInt(Message.LParam and $FFFF),
      SmallInt((Message.LParam shr 16) and $FFFF));
    Message.Result := 0;
  end
  else
    inherited;
end;

procedure THbShellForm.WMDpiChanged(var Message: TMessage);
var
  NewDpi: Integer;
  Suggested: PRect;
begin
  NewDpi := LoWord(Message.WParam);
  Suggested := PRect(Message.LParam);
  if NewDpi > 0 then
    FCurrentDpi := NewDpi;
  if Suggested <> nil then
    SetWindowPos(Handle, 0, Suggested^.Left, Suggested^.Top,
      Suggested^.Right - Suggested^.Left, Suggested^.Bottom - Suggested^.Top,
      SWP_NOZORDER or SWP_NOACTIVATE);
  EnsureVisualDerived;
  if Assigned(FOnVisualApplied) then
    FOnVisualApplied(Self);
  MarkSceneDirty;
  Message.Result := 0;
end;

procedure THbShellForm.WMEnterSizeMove(var Message: TMessage);
begin
  FInSizeMove := True;
  FDragStartWidth := ClientWidth;
  FLastMidReflowTick := GetTickCount64;
  inherited;
end;

procedure THbShellForm.WMExitSizeMove(var Message: TMessage);
begin
  FInSizeMove := False;
  // 松手后补全清晰精烘并回收超过 25% 的超额缓冲
  if Assigned(FOnSizeMoveTrim) then
    FOnSizeMoveTrim(Self);
  RenderAndPresentNow(False, True);
  inherited;
end;

procedure THbShellForm.WMSize(var Message: TWMSize);
var
  NowTick: UInt64;
begin
  inherited;
  if (Message.Width <= 0) or (Message.Height <= 0) then
    Exit;
  if FInSizeMove then
  begin
    NowTick := GetTickCount64;
    if (Abs(Message.Width - FDragStartWidth) >= MulDiv(64, FCurrentDpi, 96)) and
       (NowTick - FLastMidReflowTick >= 50) then
    begin
      FDragStartWidth := Message.Width;
      FLastMidReflowTick := NowTick;
      if Assigned(FOnMidDragReflow) then
        FOnMidDragReflow(Self);
    end;
    RenderAndPresentNow(True, False);
  end
  else
    MarkSceneDirty;
end;

procedure THbShellForm.WMSettingChange(var Message: TMessage);
begin
  inherited;
  ApplyVisualThemeAtomic(True);
end;

procedure THbShellForm.WMDwmCompositionChanged(var Message: TMessage);
begin
  inherited;
  ApplyVisualThemeAtomic(True);
end;

procedure THbShellForm.WMHbThemeChanged(var Message: TMessage);
begin
  ApplyVisualThemeAtomic(False);
end;

procedure THbShellForm.WMHbShellFrame(var Message: TMessage);
var
  NowQpc: Int64;
  DtSec: Double;
  KeepGoing: Boolean;
begin
  if FClock <> nil then
    FClock.NotifyFrameConsumed;
  QueryPerformanceCounter(NowQpc);
  if FQpcFreq > 0 then
    DtSec := (NowQpc - FLastFrameQpc) / FQpcFreq
  else
    DtSec := 1.0 / 60.0;
  FLastFrameQpc := NowQpc;

  KeepGoing := False;
  if Assigned(FOnFrameTick) then
    FOnFrameTick(Self, DtSec, KeepGoing);
  if FSceneDirty and Visible and (not FInSizeMove) then
    RenderAndPresentNow(True, False);
  if (not KeepGoing) and (FClock <> nil) then
    FClock.SetActive(False);
end;

end.
