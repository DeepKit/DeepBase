{ ============================================================================
  DeepBase.VCL.HB.TrayFlyout - Arbitrary-Content Tray Flyout Host for VCL

  Version: 1.0 (Delphi 13.1 on Win64)
  Description: Lightweight tray flyout popup hosting any caller/host-owned
               TControl with 4-edge taskbar detection, THbMonitorGuardMath
               clamping, child/owned-popup-safe WA_INACTIVE auto-dismiss, and
               tray-click vs focus-loss toggle debounce.
  ============================================================================ }

unit DeepBase.VCL.HB.TrayFlyout;

interface

uses
  Winapi.Windows,
  Winapi.Messages,
  Winapi.ShellAPI,
  Winapi.GDIPAPI,
  Winapi.GDIPOBJ,
  System.SysUtils,
  System.Classes,
  System.Types,
  System.UITypes,
  System.Math,
  Vcl.Controls,
  Vcl.Graphics,
  Vcl.Forms,
  DeepBase.HB.Core,
  DeepBase.HB.Dock.Types,
  DeepBase.HB.Tray.Types,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.RenderInfra;

type
  THbTrayFlyout = class;

  /// <summary>
  /// Popup host form for THbTrayFlyout. Dismisses on WA_INACTIVE only when
  /// the newly activated window is outside self, child controls, and owned popups.
  /// </summary>
  THbTrayFlyoutForm = class(TCustomForm)
  private
    FOwnerFlyout: THbTrayFlyout;
    procedure WMActivate(var Msg: TWMActivate); message WM_ACTIVATE;
    procedure WMActivateApp(var Msg: TWMActivateApp); message WM_ACTIVATEAPP;
    procedure WMDpiChanged(var Msg: TMessage); message WM_DPICHANGED;
    procedure WMEraseBkgnd(var Msg: TWMEraseBkgnd); message WM_ERASEBKGND;
  protected
    procedure CreateParams(var Params: TCreateParams); override;
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;
    procedure Paint; override;
  public
    constructor CreateNew(AOwner: TComponent; Dummy: Integer = 0); override;
    property OwnerFlyout: THbTrayFlyout read FOwnerFlyout write FOwnerFlyout;
  end;

  /// <summary>
  /// Tray flyout component hosting arbitrary content near the system notification area.
  /// </summary>
  THbTrayFlyout = class(TComponent)
  private
    FForm: THbTrayFlyoutForm;
    FContent: TControl;
    FOwnership: THbDockPanelOwnership;
    FFlyoutWidthDip: Single;
    FFlyoutHeightDip: Single;
    FDismissToggleDebounceMs: Integer;
    FLastDismissTick: UInt64;
    FHasDismissedOnce: Boolean;
    FOnShow: TNotifyEvent;
    FOnDismiss: TNotifyEvent;
    procedure EnsureForm;
    procedure DetachContent(AFreeIfHostOwned: Boolean);
    function EffectivePPIForForm: Integer;
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    procedure SetContent(AContent: TControl; AOwnership: THbDockPanelOwnership = dpoCallerOwned);
    procedure PopupAtTray;
    procedure PopupAt(X, Y: Integer);
    procedure ToggleAtTray;
    procedure Dismiss;
    function IsVisible: Boolean;
    class function QueryTaskbarInfoForPoint(const APt: TPoint): THbTrayTaskbarInfo; static;

    property Content: TControl read FContent;
    property Ownership: THbDockPanelOwnership read FOwnership;
    property FlyoutWidthDip: Single read FFlyoutWidthDip write FFlyoutWidthDip;
    property FlyoutHeightDip: Single read FFlyoutHeightDip write FFlyoutHeightDip;
    property DismissToggleDebounceMs: Integer read FDismissToggleDebounceMs write FDismissToggleDebounceMs default 200;
    property OnShow: TNotifyEvent read FOnShow write FOnShow;
    property OnDismiss: TNotifyEvent read FOnDismiss write FOnDismiss;
  end;

implementation

{ THbTrayFlyoutForm }

constructor THbTrayFlyoutForm.CreateNew(AOwner: TComponent; Dummy: Integer);
begin
  inherited CreateNew(AOwner, Dummy);
  BorderStyle := bsNone;
  Position := poDesigned;
  DoubleBuffered := True;
  KeyPreview := True;
  ControlStyle := ControlStyle + [csOpaque] - [csParentBackground];
end;

procedure THbTrayFlyoutForm.CreateParams(var Params: TCreateParams);
begin
  inherited CreateParams(Params);
  Params.Style := WS_POPUP;
  Params.ExStyle := (Params.ExStyle or WS_EX_TOOLWINDOW or WS_EX_TOPMOST) and not WS_EX_APPWINDOW;
  Params.WindowClass.Style := Params.WindowClass.Style or CS_DROPSHADOW;
end;

procedure THbTrayFlyoutForm.WMEraseBkgnd(var Msg: TWMEraseBkgnd);
begin
  Msg.Result := 1;
end;

procedure THbTrayFlyoutForm.WMActivate(var Msg: TWMActivate);
var
  IsChildWnd, IsOwnedWnd: Boolean;
begin
  inherited;
  if (Msg.Active = WA_INACTIVE) and Visible and Assigned(FOwnerFlyout) then
  begin
    HbQueryWindowRelation(Handle, Msg.ActiveWindow, IsChildWnd, IsOwnedWnd);
    if ShouldDismissTrayFlyout(NativeUInt(Msg.ActiveWindow), NativeUInt(Handle), IsChildWnd, IsOwnedWnd) then
      FOwnerFlyout.Dismiss;
  end;
end;

procedure THbTrayFlyoutForm.WMActivateApp(var Msg: TWMActivateApp);
begin
  inherited;
  if (not Msg.Active) and Visible and Assigned(FOwnerFlyout) then
    FOwnerFlyout.Dismiss;
end;

procedure THbTrayFlyoutForm.WMDpiChanged(var Msg: TMessage);
var
  Mon: TMonitor;
  Work: TRect;
  Clamped: TRect;
  Suggested: PRect;
begin
  inherited;
  Suggested := PRect(Msg.LParam);
  if (Suggested <> nil) and HandleAllocated then
  begin
    Mon := Screen.MonitorFromWindow(Handle, mdNearest);
    if Mon <> nil then
      Work := Mon.WorkareaRect
    else
      Work := Screen.WorkAreaRect;
    Clamped := THbMonitorGuardMath.ClampOverlayToWorkarea(Suggested^, Work, LoWord(Msg.WParam), 8.0);
    SetWindowPos(Handle, 0, Clamped.Left, Clamped.Top, Clamped.Width, Clamped.Height,
      SWP_NOZORDER or SWP_NOACTIVATE);
    Invalidate;
  end;
end;

procedure THbTrayFlyoutForm.KeyDown(var Key: Word; Shift: TShiftState);
begin
  inherited;
  if (Key = VK_ESCAPE) and (Shift = []) and Assigned(FOwnerFlyout) then
  begin
    Key := 0;
    FOwnerFlyout.Dismiss;
  end;
end;

procedure THbTrayFlyoutForm.Paint;
var
  Graphics: TGPGraphics;
  Tokens: THbTokens;
  PenBorder: TGPPen;
begin
  Tokens := THbTheme.Tokens;
  Graphics := TGPGraphics.Create(Canvas.Handle);
  try
    Graphics.SetSmoothingMode(SmoothingModeAntiAlias);
    Graphics.FillRectangle(
      THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(Tokens.Surface)),
      MakeRect(0.0, 0.0, Single(ClientWidth), Single(ClientHeight))
    );
    PenBorder := TGPPen.Create(HbColorToARGB(Tokens.Border), 1.0);
    try
      Graphics.DrawRectangle(PenBorder, 0.5, 0.5,
        Max(1.0, Single(ClientWidth) - 1.0),
        Max(1.0, Single(ClientHeight) - 1.0));
    finally
      PenBorder.Free;
    end;
  finally
    Graphics.Free;
  end;
end;

{ THbTrayFlyout }

constructor THbTrayFlyout.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FFlyoutWidthDip := 360.0;
  FFlyoutHeightDip := 420.0;
  FDismissToggleDebounceMs := 200;
  FLastDismissTick := 0;
  FHasDismissedOnce := False;
  FOwnership := dpoCallerOwned;
end;

destructor THbTrayFlyout.Destroy;
begin
  DetachContent(True);
  FreeAndNil(FForm);
  inherited Destroy;
end;

procedure THbTrayFlyout.Notification(AComponent: TComponent; Operation: TOperation);
begin
  inherited Notification(AComponent, Operation);
  if (Operation = opRemove) and (AComponent = FContent) then
    FContent := nil;
end;

procedure THbTrayFlyout.DetachContent(AFreeIfHostOwned: Boolean);
var
  OldContent: TControl;
begin
  if FContent = nil then
    Exit;
  OldContent := FContent;
  FContent := nil;
  OldContent.RemoveFreeNotification(Self);
  // Always unparent before freeing host form so caller-owned controls are never double-freed.
  OldContent.Parent := nil;
  if AFreeIfHostOwned and (FOwnership = dpoHostOwned) then
    OldContent.Free;
end;

procedure THbTrayFlyout.EnsureForm;
begin
  if FForm = nil then
  begin
    FForm := THbTrayFlyoutForm.CreateNew(nil);
    FForm.OwnerFlyout := Self;
  end;
end;

function THbTrayFlyout.EffectivePPIForForm: Integer;
begin
  Result := 96;
  if (FForm <> nil) and FForm.HandleAllocated then
  begin
    Result := HbGetDpiForWindow(FForm.Handle);
    if Result >= 96 then
      Exit;
  end;
  if (Screen <> nil) and (Screen.PrimaryMonitor <> nil) and (Screen.PrimaryMonitor.PixelsPerInch > 0) then
    Result := Screen.PrimaryMonitor.PixelsPerInch;
end;

procedure THbTrayFlyout.SetContent(AContent: TControl; AOwnership: THbDockPanelOwnership);
var
  PadPx: Integer;
begin
  if (AContent = FContent) and (AOwnership = FOwnership) then
    Exit;
  DetachContent(True);
  FContent := AContent;
  FOwnership := AOwnership;
  if FContent <> nil then
  begin
    EnsureForm;
    FContent.FreeNotification(Self);
    PadPx := Max(1, Round(2.0 * (EffectivePPIForForm / 96.0)));
    FForm.Padding.SetBounds(PadPx, PadPx, PadPx, PadPx);
    FContent.Parent := FForm;
    FContent.Align := alClient;
  end;
end;

class function THbTrayFlyout.QueryTaskbarInfoForPoint(const APt: TPoint): THbTrayTaskbarInfo;
var
  Mon: TMonitor;
  AppBarData: TAppBarData;
  HasTaskbar: Boolean;
  TaskbarRect: TRect;
  Inter: TRect;
begin
  Result := Default(THbTrayTaskbarInfo);
  if Screen <> nil then
    Mon := Screen.MonitorFromPoint(APt, mdNearest)
  else
    Mon := nil;

  if Mon <> nil then
  begin
    Result.WorkareaRect := Mon.WorkareaRect;
    Result.DPI := Max(96, Mon.PixelsPerInch);
    Result.Edge := InferTaskbarEdgeFromMonitor(Mon.WorkareaRect, Mon.BoundsRect);
  end
  else
  begin
    if Screen <> nil then
      Result.WorkareaRect := Screen.WorkAreaRect
    else
      Result.WorkareaRect := Rect(0, 0, 1920, 1040);
    Result.DPI := 96;
    Result.Edge := tbeUnknown;
  end;

  FillChar(AppBarData, SizeOf(AppBarData), 0);
  AppBarData.cbSize := SizeOf(AppBarData);
  HasTaskbar := SHAppBarMessage(ABM_GETTASKBARPOS, AppBarData) <> 0;
  if HasTaskbar then
  begin
    TaskbarRect := AppBarData.rc;
    Result.TaskbarRect := TaskbarRect;
    // Only trust ABM_GETTASKBARPOS edge when this monitor has no distinct shrunk workarea
    // and the primary taskbar intersects the target monitor (or monitor is unknown).
    if (Result.Edge = tbeUnknown) and
       ((Mon = nil) or IntersectRect(Inter, TaskbarRect, Mon.BoundsRect)) then
    begin
      case AppBarData.uEdge of
        ABE_LEFT:   Result.Edge := tbeLeft;
        ABE_TOP:    Result.Edge := tbeTop;
        ABE_RIGHT:  Result.Edge := tbeRight;
        ABE_BOTTOM: Result.Edge := tbeBottom;
      end;
    end;
  end;

  if Result.Edge = tbeUnknown then
    Result.Edge := tbeBottom;
end;

procedure THbTrayFlyout.PopupAt(X, Y: Integer);
var
  Info: THbTrayTaskbarInfo;
  Bounds: TRect;
  PadPx: Integer;
begin
  EnsureForm;
  Info := QueryTaskbarInfoForPoint(Point(X, Y));
  Bounds := ComputeTrayFlyoutBounds(
    Point(X, Y),
    TSize.Create(Round(Max(120.0, FFlyoutWidthDip)), Round(Max(80.0, FFlyoutHeightDip))),
    Info,
    8.0
  );

  FForm.HandleNeeded;
  HbTrySetDwmRoundedCorners(FForm.Handle);
  PadPx := Max(1, Round(2.0 * (Max(96, Info.DPI) / 96.0)));
  FForm.Padding.SetBounds(PadPx, PadPx, PadPx, PadPx);
  FForm.SetBounds(Bounds.Left, Bounds.Top, Bounds.Width, Bounds.Height);

  // Foreground is required before Show so clicking outside produces WA_INACTIVE reliably.
  SetForegroundWindow(FForm.Handle);
  FForm.Show;
  SetWindowPos(FForm.Handle, HWND_TOPMOST, Bounds.Left, Bounds.Top, Bounds.Width, Bounds.Height,
    SWP_SHOWWINDOW);
  FForm.Invalidate;

  if Assigned(FOnShow) then
    FOnShow(Self);
end;

procedure THbTrayFlyout.PopupAtTray;
var
  P: TPoint;
begin
  if not GetCursorPos(P) then
    P := Point(0, 0);
  PopupAt(P.X, P.Y);
end;

procedure THbTrayFlyout.ToggleAtTray;
var
  Elapsed: Int64;
  Decision: THbTrayToggleDecision;
begin
  if FHasDismissedOnce then
    Elapsed := Int64(GetTickCount64 - FLastDismissTick)
  else
    Elapsed := -1;

  Decision := ResolveTrayFlyoutToggle(IsVisible, Elapsed, FDismissToggleDebounceMs);
  case Decision of
    ttdOpen:
      PopupAtTray;
    ttdClose:
      Dismiss;
    ttdSuppressAfterDismiss:
      ; // Intentionally suppressed to break click-vs-WA_INACTIVE reopen race.
  end;
end;

procedure THbTrayFlyout.Dismiss;
begin
  if (FForm <> nil) and FForm.Visible then
  begin
    FLastDismissTick := GetTickCount64;
    FHasDismissedOnce := True;
    FForm.Hide;
    if Assigned(FOnDismiss) then
      FOnDismiss(Self);
  end;
end;

function THbTrayFlyout.IsVisible: Boolean;
begin
  Result := (FForm <> nil) and FForm.Visible;
end;

end.
