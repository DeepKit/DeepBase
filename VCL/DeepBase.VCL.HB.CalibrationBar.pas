unit DeepBase.VCL.HB.CalibrationBar;

{ ============================================================================
  DeepBase.VCL.HB.CalibrationBar - VCL 现场校准浮条与 Spy++ 拖拽准星
  约束：<= 700 行；零业务执行器单元依赖；零全屏透明捕鼠浮层；
       零原生旧版容器控件；全几何走 PMv2 与 96-DPI DIP。
  ============================================================================ }

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  System.SysUtils, System.Classes, System.Types, System.UITypes, System.Math,
  Winapi.Windows, Winapi.Messages, Winapi.DwmApi, Winapi.GDIPAPI, Winapi.GDIPOBJ,
  Vcl.Controls, Vcl.Graphics, Vcl.Forms, Vcl.ExtCtrls,
  DeepBase.HB.Core, DeepBase.Platform.Win32.WindowFinder,
  DeepBase.VCL.HB.Theme, DeepBase.VCL.HB.Controls;

const
  HB_CAL_MOD_NOREPEAT = $4000;
  HB_CALIBRATION_HOTKEY_VK = VK_F8;
  HB_CALIBRATION_HOTKEY_MODS = MOD_CONTROL or MOD_SHIFT or HB_CAL_MOD_NOREPEAT;

type
  THbCalibrationBarState = (cbsIdle, cbsDraggingBind, cbsReady, cbsProbing, cbsPausedTableEdit);
  THbCalibrationMode = (cmInSitu, cmAuthoring);

  THbCalibrationItemVm = record
    ControlKey, LabelText, RiskText, LocatorText, LastVerdictText: string;
    EligibleForCalibration, LockedReadOnly: Boolean;
    OffsetDx, OffsetDy: Integer;
  end;

  THbCalibrationSnapshotVm = record
    SessionActive: Boolean;
    ProfileKey, ScreenScopeKey, BoundTitle, BoundExeName: string;
    BoundFrameRootHwnd: HWND;
    Items: TArray<THbCalibrationItemVm>;
  end;

  IHbCalibrationController = interface
    ['{6E4B9D12-8A3F-4C21-B5E7-2D90A1F4C303}']
    function GetSnapshot: THbCalibrationSnapshotVm;
    function OnWindowBound(const AIdentity: TWindowTripleIdentity): Boolean;
    function OnProbeHoverRequested(const AControlKey: string; out AVerdictText: string): Boolean;
    function OnOffsetChanged(const AControlKey: string; ADx, ADy: Integer; out AErr: string): Boolean;
    function OnOperationBegin(const AOperationId: string): Boolean;
    procedure OnOperationEnd(const AOperationId: string);
  end;

  THbTargetHighlightForm = class(TCustomForm)
  private
    FBorderColor: TAlphaColor;
    FBorderPx: Integer;
    function EffectivePPI: Integer;
  protected
    procedure CreateParams(var Params: TCreateParams); override;
    procedure Paint; override;
    procedure WMEraseBkgnd(var Message: TWMEraseBkgnd); message WM_ERASEBKGND;
  public
    constructor CreateNew(AOwner: TComponent; Dummy: Integer = 0); override;
    procedure ShowAtRectPx(const ARectPx: TRect; AAccent: TAlphaColor = $FF2563EB);
    procedure HideAndFlush;
  end;

  THbCalibrationTableForm = class(TCustomForm)
  private
    FController: IHbCalibrationController; FSnapshot: THbCalibrationSnapshotVm;
    FBaseRowHeightDip: Single; FRowHeightPx, FPadPx, FSelectedIndex, FScrollOffset: Integer;
    FEditStatusText: string; FCloseBtn, FBtnDxDec, FBtnDxInc, FBtnDyDec, FBtnDyInc, FBtnScrollUp, FBtnScrollDown: THbButton;
    FOnClosedNotify: TNotifyEvent;
    function EffectivePPI: Integer;
    function MaxScrollOffset: Integer;
    function IsRowVisible(AIndex: Integer): Boolean;
    procedure ClampScrollOffset;
    procedure UpdateDpiMetrics(ANewPPI: Integer);
    procedure UpdateEditButtons;
    procedure CloseBtnClick(Sender: TObject);
    procedure NudgeClick(Sender: TObject);
  protected
    procedure ChangeScale(M, D: Integer; isDpiChange: Boolean); override;
    procedure DoClose(var Action: TCloseAction); override;
    function DoMouseWheel(Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint): Boolean; override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure Paint; override;
    procedure WMDpiChanged(var Message: TMessage); message WM_DPICHANGED;
    procedure WMEraseBkgnd(var Message: TWMEraseBkgnd); message WM_ERASEBKGND;
  public
    constructor CreateWithController(AOwner: TComponent; const AController: IHbCalibrationController; const AOnClosed: TNotifyEvent);
    function ListViewportRectPx: TRect;
    function VisibleRowCount: Integer;
    procedure ScrollBy(ADelta: Integer);
    procedure ReloadSnapshot;
    procedure SelectRow(AIndex: Integer);
    function TryApplyOffsetEdit(const AControlKey: string; ANewDx, ANewDy: Integer; out AErr: string): Boolean;
    function NudgeSelectedOffset(ADeltaX, ADeltaY: Integer): Boolean;
    function CanEditSelected: Boolean;
    property RowHeightPx: Integer read FRowHeightPx;
    property SelectedIndex: Integer read FSelectedIndex;
    property ScrollOffset: Integer read FScrollOffset;
    property VisibleRows: Integer read VisibleRowCount;
    property ListViewportPx: TRect read ListViewportRectPx;
    property EditStatusText: string read FEditStatusText;
    property BtnDxInc: THbButton read FBtnDxInc;
  end;

  THbCalibrationBarForm = class(TCustomForm)
  private
    FController: IHbCalibrationController;
    FState, FStateBeforePause: THbCalibrationBarState;
    FCalibrationMode: THbCalibrationMode;
    FSessionActive, FDragActive, FHotkeyOnlyFallback, FHotkeyRegistered, FHotkeyAlertActive: Boolean;
    FOperationHidden, FOperationTransitioning, FHasBoundIdentity, FHasSavedExStyle: Boolean;
    FHotkeyId, FAbortCount: Integer; FLastHotkeyError: DWORD; FPickExcludePid: Cardinal;
    FLastHotkeyPickPointPx: TPoint; FHasLastHotkeyPick: Boolean;
    FActiveOperationId, FStatusText, FHotkeyAlertText, FSelectedControlKey: string;
    FBoundIdentity: TWindowTripleIdentity;
    FHighlightForm: THbTargetHighlightForm;
    FTableForm: THbCalibrationTableForm;
    FDragTimer: TTimer;
    FBarWidthDip, FBarHeightDip, FCornerRadiusDip: Single;
    FCrosshairRectPx, FProbeRectPx, FTableRectPx, FCloseRectPx: TRect;
    FSavedExStyle: LONG_PTR;
    function EffectivePPI: Integer;
    function GetStatusTextColor: TAlphaColor;
    procedure UpdateDpiMetrics(ANewPPI: Integer);
    procedure SetBarTransparentDuringDrag(AEnable: Boolean);
    procedure OnDragTimeout(Sender: TObject);
    procedure OnTableFormClosed(Sender: TObject);
    function ReadVisibleFramePx(AWnd: HWND; out ARect: TRect): Boolean;
    procedure HandleHotKey(var Message: TWMHotKey); message WM_HOTKEY;
    procedure WMCaptureChanged(var Message: TMessage); message WM_CAPTURECHANGED;
    procedure WMCancelMode(var Message: TMessage); message WM_CANCELMODE;
    procedure WMActivate(var Message: TWMActivate); message WM_ACTIVATE;
    procedure WMRButtonDown(var Message: TWMRButtonDown); message WM_RBUTTONDOWN;
    procedure WMDpiChanged(var Message: TMessage); message WM_DPICHANGED;
    procedure WMEraseBkgnd(var Message: TWMEraseBkgnd); message WM_ERASEBKGND;
  protected
    procedure CreateParams(var Params: TCreateParams); override;
    procedure ChangeScale(M, D: Integer; isDpiChange: Boolean); override;
    function TryAcquireDragCapture: Boolean; virtual;
    function TryRegisterSystemHotKey(AHotkeyId: Integer; AMods, AVk: UINT; out AWinErr: DWORD): Boolean; virtual;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure Paint; override;
  public
    constructor CreateWithController(AOwner: TComponent; const AController: IHbCalibrationController);
    destructor Destroy; override;
    function StartSession: Boolean;
    procedure StopSession;
    function RegisterHoverHotkey: Boolean;
    procedure UnregisterHoverHotkey;
    function BeginDragBind: Boolean;
    procedure AbortDragIdempotent(const AReason: string = '');
    function UpdateDragPreviewAtPoint(const AScreenPtPx: TPoint; AIncludeSubControl: Boolean): TWindowBindVerdict;
    function CompleteDragAtPoint(const AScreenPtPx, AClientUpPt: TPoint; AIncludeSubControl: Boolean; AExcludePid: Cardinal = 0): TWindowBindVerdict;
    procedure TriggerHoverProbe(const AControlKey: string = '');
    function TriggerHotkeyPick(AIncludeSubControl: Boolean = False): TWindowBindVerdict;
    function OpenTableEditor: Boolean;
    procedure CloseTableEditor(ARestoreForeground: Boolean = False);
    function BeginOperationHide(const AOperationId: string): Boolean;
    procedure EndOperationRestore(const AOperationId: string);

    property BarState: THbCalibrationBarState read FState;
    property CalibrationMode: THbCalibrationMode read FCalibrationMode write FCalibrationMode;
    property SessionActive: Boolean read FSessionActive;
    property IsDragActive: Boolean read FDragActive;
    property HotkeyOnlyFallback: Boolean read FHotkeyOnlyFallback;
    property HotkeyRegistered: Boolean read FHotkeyRegistered;
    property HotkeyAlertActive: Boolean read FHotkeyAlertActive;
    property HotkeyAlertText: string read FHotkeyAlertText;
    property StatusTextColor: TAlphaColor read GetStatusTextColor;
    property HotkeyId: Integer read FHotkeyId;
    property PickExcludePid: Cardinal read FPickExcludePid write FPickExcludePid;
    property LastHotkeyPickPointPx: TPoint read FLastHotkeyPickPointPx;
    property HasLastHotkeyPick: Boolean read FHasLastHotkeyPick;
    property LastHotkeyError: DWORD read FLastHotkeyError;
    property OperationHidden: Boolean read FOperationHidden;
    property ActiveOperationId: string read FActiveOperationId;
    property AbortCount: Integer read FAbortCount;
    property HasBoundIdentity: Boolean read FHasBoundIdentity;
    property BoundIdentity: TWindowTripleIdentity read FBoundIdentity;
    property StatusText: string read FStatusText;
    property SelectedControlKey: string read FSelectedControlKey write FSelectedControlKey;
    property HighlightForm: THbTargetHighlightForm read FHighlightForm;
    property TableForm: THbCalibrationTableForm read FTableForm;
    property CrosshairRectPx: TRect read FCrosshairRectPx;
  end;

implementation
const CColorKeyRgb = $00FF00FF; CDragTimeoutMs = 15000;
var GHbCalHotkeySeq: Integer = 0;
function QueryWindowPpi(AWnd: HWND): Integer;
var LPpi: UINT;
begin Result := 96; if (AWnd <> 0) and IsWindow(AWnd) then begin LPpi := GetDpiForWindow(AWnd); if LPpi > 0 then Result := Integer(LPpi); end; end;
procedure ShowFormNoActivate(AForm: TCustomForm);
var LEx: LONG_PTR;
begin
  if not AForm.HandleAllocated then AForm.HandleNeeded;
  LEx := GetWindowLongPtr(AForm.Handle, GWL_EXSTYLE);
  if (LEx and LONG_PTR(WS_EX_NOACTIVATE)) = 0 then SetWindowLongPtr(AForm.Handle, GWL_EXSTYLE, LEx or LONG_PTR(WS_EX_NOACTIVATE));
  AForm.Visible := True; ShowWindow(AForm.Handle, SW_SHOWNOACTIVATE);
  SetWindowPos(AForm.Handle, HWND_TOPMOST, AForm.Left, AForm.Top, AForm.Width, AForm.Height, SWP_NOMOVE or SWP_NOSIZE or SWP_NOACTIVATE or SWP_SHOWWINDOW);
end;
{ THbTargetHighlightForm }
constructor THbTargetHighlightForm.CreateNew(AOwner: TComponent; Dummy: Integer);
begin inherited CreateNew(AOwner, Dummy); BorderStyle := bsNone; FormStyle := fsStayOnTop; Color := TColor(CColorKeyRgb); FBorderColor := $FF2563EB; FBorderPx := 3; Position := poDesigned; SetBounds(0, 0, 120, 60); end;
function THbTargetHighlightForm.EffectivePPI: Integer;
begin if HandleAllocated then Result := QueryWindowPpi(Handle) else Result := 96; end;
procedure THbTargetHighlightForm.CreateParams(var Params: TCreateParams);
begin inherited CreateParams(Params); Params.Style := WS_POPUP; Params.WndParent := 0; Params.ExStyle := (Params.ExStyle and not WS_EX_APPWINDOW) or WS_EX_TOPMOST or WS_EX_TOOLWINDOW or WS_EX_NOACTIVATE or WS_EX_TRANSPARENT or WS_EX_LAYERED; end;
procedure THbTargetHighlightForm.WMEraseBkgnd(var Message: TWMEraseBkgnd);
begin Message.Result := 1; end;
procedure THbTargetHighlightForm.Paint;
var LBrush: HBRUSH; LPen, LOldPen: HPEN; LOldBrush: HGDIOBJ; LR: TRect;
begin
  LR := ClientRect; LBrush := CreateSolidBrush(CColorKeyRgb);
  try FillRect(Canvas.Handle, LR, LBrush); finally DeleteObject(LBrush); end;
  LPen := CreatePen(PS_SOLID, FBorderPx, AlphaColorToColor(FBorderColor));
  try
    LOldPen := SelectObject(Canvas.Handle, LPen); LOldBrush := SelectObject(Canvas.Handle, GetStockObject(NULL_BRUSH));
    try Rectangle(Canvas.Handle, FBorderPx div 2, FBorderPx div 2, LR.Right - (FBorderPx div 2), LR.Bottom - (FBorderPx div 2));
    finally SelectObject(Canvas.Handle, LOldBrush); SelectObject(Canvas.Handle, LOldPen); end;
  finally DeleteObject(LPen); end;
end;
procedure THbTargetHighlightForm.ShowAtRectPx(const ARectPx: TRect; AAccent: TAlphaColor);
var LPrevCtx: DPI_AWARENESS_CONTEXT;
begin
  if (ARectPx.Width <= 1) or (ARectPx.Height <= 1) then Exit;
  FBorderColor := AAccent; if not HandleAllocated then HandleNeeded;
  SetLayeredWindowAttributes(Handle, CColorKeyRgb, 255, LWA_COLORKEY); FBorderPx := Max(2, MulDiv(3, EffectivePPI, 96));
  LPrevCtx := SetThreadDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
  try Visible := True; ShowWindow(Handle, SW_SHOWNOACTIVATE); SetWindowPos(Handle, HWND_TOPMOST, ARectPx.Left, ARectPx.Top, ARectPx.Width, ARectPx.Height, SWP_NOACTIVATE or SWP_SHOWWINDOW);
  finally if NativeUInt(LPrevCtx) <> 0 then SetThreadDpiAwarenessContext(LPrevCtx); end;
  Invalidate;
end;
procedure THbTargetHighlightForm.HideAndFlush;
begin if HandleAllocated then begin ShowWindow(Handle, SW_HIDE); Visible := False; DwmFlush; end; end;

{ THbCalibrationTableForm }
constructor THbCalibrationTableForm.CreateWithController(AOwner: TComponent;
  const AController: IHbCalibrationController; const AOnClosed: TNotifyEvent);
  function MakeNudgeBtn(const ACap: string; ATag: Integer): THbButton;
  begin Result := THbButton.Create(Self); Result.Parent := Self; Result.Kind := bkSoft; Result.Size := bsS; Result.Caption := ACap; Result.Tag := ATag; Result.Cursor := crHandPoint; Result.OnClick := NudgeClick; end;
begin
  inherited CreateNew(AOwner, 0);
  FController := AController; FOnClosedNotify := AOnClosed; FSelectedIndex := 0; FScrollOffset := 0;
  BorderStyle := bsToolWindow; Caption := '校准参数表（高危控件只读锁定）';
  Position := poScreenCenter; DoubleBuffered := True; FBaseRowHeightDip := 32.0;
  FBtnDxDec := MakeNudgeBtn('X-1', 1); FBtnDxInc := MakeNudgeBtn('X+1', 2); FBtnDyDec := MakeNudgeBtn('Y-1', 3); FBtnDyInc := MakeNudgeBtn('Y+1', 4);
  FBtnScrollUp := MakeNudgeBtn('▲', 5); FBtnScrollDown := MakeNudgeBtn('▼', 6);
  FCloseBtn := THbButton.Create(Self); FCloseBtn.Parent := Self; FCloseBtn.Kind := bkPrimary; FCloseBtn.Size := bsS; FCloseBtn.Caption := '返回走查'; FCloseBtn.Cursor := crHandPoint; FCloseBtn.OnClick := CloseBtnClick;
  UpdateDpiMetrics(EffectivePPI); ReloadSnapshot;
end;

function THbCalibrationTableForm.EffectivePPI: Integer;
begin if HandleAllocated then Result := QueryWindowPpi(Handle) else Result := 96; end;
function THbCalibrationTableForm.ListViewportRectPx: TRect;
var LScale: Single; LFooterH: Integer;
begin
  LScale := EffectivePPI / 96.0; LFooterH := Round(30.0 * LScale);
  Result := Rect(FPadPx + Round(6.0 * LScale), FPadPx + Round(10.0 * LScale), ClientWidth - FPadPx - Round(6.0 * LScale), ClientHeight - FPadPx * 2 - LFooterH - Round(18.0 * LScale));
  if Result.Bottom < Result.Top then Result.Bottom := Result.Top;
end;
function THbCalibrationTableForm.VisibleRowCount: Integer;
begin if FRowHeightPx <= 0 then Result := 0 else Result := Max(0, ListViewportRectPx.Height div FRowHeightPx); end;
function THbCalibrationTableForm.MaxScrollOffset: Integer;
begin Result := Max(0, Length(FSnapshot.Items) - VisibleRowCount); end;
procedure THbCalibrationTableForm.ClampScrollOffset;
begin if FScrollOffset < 0 then FScrollOffset := 0 else if FScrollOffset > MaxScrollOffset then FScrollOffset := MaxScrollOffset; end;
procedure THbCalibrationTableForm.ScrollBy(ADelta: Integer);
begin FScrollOffset := FScrollOffset + ADelta; ClampScrollOffset; UpdateEditButtons; Invalidate; end;
function THbCalibrationTableForm.DoMouseWheel(Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint): Boolean;
begin if WheelDelta <> 0 then begin if WheelDelta > 0 then ScrollBy(-1) else ScrollBy(1); Exit(True); end; Result := inherited DoMouseWheel(Shift, WheelDelta, MousePos); end;

procedure THbCalibrationTableForm.UpdateDpiMetrics(ANewPPI: Integer);
var LScale: Single; LW, LH, LBtnW, LBtnH, LGap, LTop, LSbW, LSbX: Integer;
begin
  LScale := ANewPPI / 96.0; FRowHeightPx := Max(24, Round(FBaseRowHeightDip * LScale)); FPadPx := Max(10, Round(14.0 * LScale));
  LW := Round(520.0 * LScale); LH := Round(320.0 * LScale); ClientWidth := LW; ClientHeight := LH;
  LBtnW := Round(52.0 * LScale); LBtnH := Round(30.0 * LScale); LGap := Round(6.0 * LScale); LTop := LH - FPadPx - LBtnH; LSbW := Round(34.0 * LScale);
  if FBtnDxDec <> nil then FBtnDxDec.SetBounds(FPadPx, LTop, LBtnW, LBtnH);
  if FBtnDxInc <> nil then FBtnDxInc.SetBounds(FPadPx + (LBtnW + LGap), LTop, LBtnW, LBtnH);
  if FBtnDyDec <> nil then FBtnDyDec.SetBounds(FPadPx + (LBtnW + LGap) * 2, LTop, LBtnW, LBtnH);
  if FBtnDyInc <> nil then FBtnDyInc.SetBounds(FPadPx + (LBtnW + LGap) * 3, LTop, LBtnW, LBtnH);
  LSbX := FPadPx + (LBtnW + LGap) * 4 + LGap;
  if FBtnScrollUp <> nil then FBtnScrollUp.SetBounds(LSbX, LTop, LSbW, LBtnH);
  if FBtnScrollDown <> nil then FBtnScrollDown.SetBounds(LSbX + LSbW + LGap, LTop, LSbW, LBtnH);
  if FCloseBtn <> nil then FCloseBtn.SetBounds(LW - FPadPx - Round(96.0 * LScale), LTop, Round(96.0 * LScale), LBtnH);
  ClampScrollOffset;
end;

procedure THbCalibrationTableForm.ChangeScale(M, D: Integer; isDpiChange: Boolean);
begin inherited ChangeScale(M, D, isDpiChange); if isDpiChange and (D > 0) then UpdateDpiMetrics(EffectivePPI); end;
procedure THbCalibrationTableForm.WMDpiChanged(var Message: TMessage);
begin inherited; UpdateDpiMetrics(HiWord(Message.WParam)); end;
procedure THbCalibrationTableForm.WMEraseBkgnd(var Message: TWMEraseBkgnd);
begin Message.Result := 1; end;
procedure THbCalibrationTableForm.CloseBtnClick(Sender: TObject);
begin Close; end;
procedure THbCalibrationTableForm.DoClose(var Action: TCloseAction);
begin Action := caHide; inherited DoClose(Action); if Assigned(FOnClosedNotify) then FOnClosedNotify(Self); end;
function THbCalibrationTableForm.IsRowVisible(AIndex: Integer): Boolean;
var LVis: Integer;
begin LVis := VisibleRowCount; Result := (LVis > 0) and (AIndex >= FScrollOffset) and (AIndex < FScrollOffset + LVis) and (AIndex < Length(FSnapshot.Items)); end;
function THbCalibrationTableForm.CanEditSelected: Boolean;
begin Result := IsRowVisible(FSelectedIndex) and FSnapshot.Items[FSelectedIndex].EligibleForCalibration and (not FSnapshot.Items[FSelectedIndex].LockedReadOnly); end;
procedure THbCalibrationTableForm.UpdateEditButtons;
var LEn: Boolean;
begin
  LEn := CanEditSelected;
  if FBtnDxDec <> nil then FBtnDxDec.Enabled := LEn; if FBtnDxInc <> nil then FBtnDxInc.Enabled := LEn;
  if FBtnDyDec <> nil then FBtnDyDec.Enabled := LEn; if FBtnDyInc <> nil then FBtnDyInc.Enabled := LEn;
  if FBtnScrollUp <> nil then FBtnScrollUp.Enabled := FScrollOffset > 0;
  if FBtnScrollDown <> nil then FBtnScrollDown.Enabled := FScrollOffset < MaxScrollOffset;
end;
procedure THbCalibrationTableForm.SelectRow(AIndex: Integer);
var LVis: Integer;
begin
  if (AIndex >= 0) and (AIndex < Length(FSnapshot.Items)) then
  begin
    FSelectedIndex := AIndex; LVis := VisibleRowCount;
    if LVis > 0 then begin if FSelectedIndex < FScrollOffset then FScrollOffset := FSelectedIndex else if FSelectedIndex >= FScrollOffset + LVis then FScrollOffset := FSelectedIndex - LVis + 1; end;
    ClampScrollOffset;
  end else FSelectedIndex := -1;
  UpdateEditButtons; Invalidate;
end;
procedure THbCalibrationTableForm.ReloadSnapshot;
begin
  if FController <> nil then FSnapshot := FController.GetSnapshot else FSnapshot := Default(THbCalibrationSnapshotVm);
  if (FSelectedIndex < 0) or (FSelectedIndex >= Length(FSnapshot.Items)) then if Length(FSnapshot.Items) > 0 then FSelectedIndex := 0 else FSelectedIndex := -1;
  ClampScrollOffset; UpdateEditButtons; Invalidate;
end;
function THbCalibrationTableForm.TryApplyOffsetEdit(const AControlKey: string; ANewDx, ANewDy: Integer; out AErr: string): Boolean;
var I, LIdx: Integer;
begin
  AErr := ''; LIdx := -1;
  for I := 0 to High(FSnapshot.Items) do if FSnapshot.Items[I].ControlKey = AControlKey then begin LIdx := I; Break; end;
  if LIdx < 0 then begin AErr := 'CONTROL_NOT_FOUND'; Exit(False); end;
  if FSnapshot.Items[LIdx].LockedReadOnly or (not FSnapshot.Items[LIdx].EligibleForCalibration) then
  begin AErr := 'READONLY_HIGH_RISK_CONTROL'; FEditStatusText := '高危控件只读锁定'; Invalidate; Exit(False); end;
  if FController = nil then begin AErr := 'CONTROLLER_MISSING'; Exit(False); end;
  Result := FController.OnOffsetChanged(AControlKey, ANewDx, ANewDy, AErr);
  if Result then begin FEditStatusText := Format('已更新 %s dx=%d dy=%d', [AControlKey, ANewDx, ANewDy]); ReloadSnapshot; end
  else begin FEditStatusText := '修改被拒绝：' + AErr; Invalidate; end;
end;
function THbCalibrationTableForm.NudgeSelectedOffset(ADeltaX, ADeltaY: Integer): Boolean;
var LErr: string;
begin if not CanEditSelected then Exit(False); Result := TryApplyOffsetEdit(FSnapshot.Items[FSelectedIndex].ControlKey, FSnapshot.Items[FSelectedIndex].OffsetDx + ADeltaX, FSnapshot.Items[FSelectedIndex].OffsetDy + ADeltaY, LErr); end;
procedure THbCalibrationTableForm.NudgeClick(Sender: TObject);
begin
  case (Sender as TComponent).Tag of
    1: NudgeSelectedOffset(-1, 0); 2: NudgeSelectedOffset(1, 0); 3: NudgeSelectedOffset(0, -1); 4: NudgeSelectedOffset(0, 1);
    5: ScrollBy(-1); 6: ScrollBy(1);
  end;
end;
procedure THbCalibrationTableForm.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var LView: TRect; LVis, LRel, LIdx: Integer;
begin
  inherited;
  if (Button <> mbLeft) or (FRowHeightPx <= 0) then Exit;
  LView := ListViewportRectPx; LVis := VisibleRowCount;
  if (LVis <= 0) or (not PtInRect(LView, Point(X, Y))) then Exit;
  LRel := (Y - LView.Top) div FRowHeightPx;
  if (LRel >= 0) and (LRel < LVis) then
  begin LIdx := FScrollOffset + LRel; if (LIdx >= 0) and (LIdx < Length(FSnapshot.Items)) then SelectRow(LIdx); end;
end;

procedure THbCalibrationTableForm.Paint;
var LG: TGPGraphics; LTokens: THbTokens; LFont: TGPFont; LBrush, LSelBrush: TGPSolidBrush; LR, LRowR: TGPRectF; LView: TRect; I, LVis, LLast: Integer; LY, LScale: Single; LLine, LFoot: string;
begin
  LTokens := THbTheme.Tokens; LScale := EffectivePPI / 96.0; LView := ListViewportRectPx; LVis := VisibleRowCount;
  LG := TGPGraphics.Create(Canvas.Handle);
  try
    LG.SetSmoothingMode(SmoothingModeAntiAlias); LG.Clear(ARGB(LTokens.SurfaceAlt));
    LR.X := FPadPx + 0.5; LR.Y := FPadPx + 0.5; LR.Width := ClientWidth - FPadPx * 2 - 1; LR.Height := ClientHeight - FPadPx * 3 - Round(30.0 * LScale);
    HbDrawWebRoundedSurface(LG, LR, 8.0 * LScale, LTokens.Surface, LTokens.Border, 1, THbTheme.IsDark);
    LFont := GetCachedFont('Segoe UI', 9.0 * LScale, FontStyleRegular); LBrush := TGPSolidBrush.Create(ARGB(LTokens.Ink)); LSelBrush := TGPSolidBrush.Create(ARGB(LTokens.Soft));
    try
      if (Length(FSnapshot.Items) = 0) or (LVis <= 0) then
        LG.DrawString('暂无可展示的校准条目', -1, LFont, MakePoint(LView.Left + 6.0 * LScale, LView.Top), LBrush)
      else begin
        LLast := Min(High(FSnapshot.Items), FScrollOffset + LVis - 1);
        for I := FScrollOffset to LLast do
        begin
          LY := LView.Top + (I - FScrollOffset) * FRowHeightPx;
          if I = FSelectedIndex then begin LRowR.X := LView.Left; LRowR.Y := LY; LRowR.Width := LView.Width; LRowR.Height := FRowHeightPx - 2; LG.FillRectangle(LSelBrush, LRowR); end;
          if FSnapshot.Items[I].LockedReadOnly then LLine := Format('[锁定只读] %s (%s/%s)', [FSnapshot.Items[I].ControlKey, FSnapshot.Items[I].RiskText, FSnapshot.Items[I].LocatorText])
          else LLine := Format('[可校准] %s dx=%d dy=%d %s', [FSnapshot.Items[I].ControlKey, FSnapshot.Items[I].OffsetDx, FSnapshot.Items[I].OffsetDy, FSnapshot.Items[I].LastVerdictText]);
          if I = FSelectedIndex then LLine := '> ' + LLine;
          LG.DrawString(LLine, -1, LFont, MakePoint(LView.Left + 6.0 * LScale, LY + 5.0 * LScale), LBrush);
        end;
        LFoot := Format('显示 %d-%d/%d  %s', [FScrollOffset + 1, LLast + 1, Length(FSnapshot.Items), FEditStatusText]);
        LG.DrawString(LFoot, -1, LFont, MakePoint(LView.Left + 6.0 * LScale, LR.Y + LR.Height - 19.0 * LScale), LBrush);
      end;
    finally LSelBrush.Free; LBrush.Free; end;
  finally LG.Free; end;
end;

{ THbCalibrationBarForm }
constructor THbCalibrationBarForm.CreateWithController(AOwner: TComponent; const AController: IHbCalibrationController);
begin
  inherited CreateNew(AOwner, 0);
  FController := AController; FState := cbsIdle; FStateBeforePause := cbsIdle; FCalibrationMode := cmInSitu;
  FStatusText := '拖动准星绑窗或按 Ctrl+Shift+F8';
  FBarWidthDip := 420.0; FBarHeightDip := 48.0; FCornerRadiusDip := 12.0;
  BorderStyle := bsNone; FormStyle := fsStayOnTop; DoubleBuffered := True; Cursor := crHandPoint; Position := poDesigned;
  FHighlightForm := THbTargetHighlightForm.CreateNew(Self, 0);
  FDragTimer := TTimer.Create(Self); FDragTimer.Enabled := False; FDragTimer.Interval := CDragTimeoutMs; FDragTimer.OnTimer := OnDragTimeout;
  UpdateDpiMetrics(EffectivePPI);
end;

destructor THbCalibrationBarForm.Destroy;
begin StopSession; FreeAndNil(FTableForm); FreeAndNil(FHighlightForm); FreeAndNil(FDragTimer); FController := nil; inherited Destroy; end;

function THbCalibrationBarForm.EffectivePPI: Integer;
begin if HandleAllocated then Result := QueryWindowPpi(Handle) else Result := 96; end;

procedure THbCalibrationBarForm.UpdateDpiMetrics(ANewPPI: Integer);
var LScale: Single; LW, LH, LBtnH, LTop, LPad: Integer;
begin
  LScale := ANewPPI / 96.0; LW := Round(FBarWidthDip * LScale); LH := Round(FBarHeightDip * LScale);
  LPad := Round(8.0 * LScale); LBtnH := Round(30.0 * LScale); LTop := (LH - LBtnH) div 2;
  ClientWidth := LW; ClientHeight := LH;
  FCrosshairRectPx := Rect(LPad, LTop, LPad + Round(34.0 * LScale), LTop + LBtnH);
  FCloseRectPx := Rect(LW - LPad - Round(28.0 * LScale), LTop, LW - LPad, LTop + LBtnH);
  FTableRectPx := Rect(FCloseRectPx.Left - Round(82.0 * LScale), LTop, FCloseRectPx.Left - Round(6.0 * LScale), LTop + LBtnH);
  FProbeRectPx := Rect(FTableRectPx.Left - Round(72.0 * LScale), LTop, FTableRectPx.Left - Round(6.0 * LScale), LTop + LBtnH);
end;

procedure THbCalibrationBarForm.CreateParams(var Params: TCreateParams);
begin inherited CreateParams(Params); Params.Style := WS_POPUP; Params.WndParent := 0; Params.ExStyle := (Params.ExStyle and not WS_EX_APPWINDOW) or WS_EX_TOPMOST or WS_EX_TOOLWINDOW or WS_EX_NOACTIVATE; end;
procedure THbCalibrationBarForm.ChangeScale(M, D: Integer; isDpiChange: Boolean);
begin inherited ChangeScale(M, D, isDpiChange); if isDpiChange and (D > 0) then UpdateDpiMetrics(EffectivePPI); end;
procedure THbCalibrationBarForm.WMDpiChanged(var Message: TMessage);
begin inherited; UpdateDpiMetrics(HiWord(Message.WParam)); Invalidate; end;
procedure THbCalibrationBarForm.WMEraseBkgnd(var Message: TWMEraseBkgnd);
begin Message.Result := 1; end;
procedure THbCalibrationBarForm.SetBarTransparentDuringDrag(AEnable: Boolean);
begin
  if not HandleAllocated then Exit;
  if AEnable then begin if not FHasSavedExStyle then begin FSavedExStyle := GetWindowLongPtr(Handle, GWL_EXSTYLE); FHasSavedExStyle := True; end; SetWindowLongPtr(Handle, GWL_EXSTYLE, GetWindowLongPtr(Handle, GWL_EXSTYLE) or WS_EX_TRANSPARENT); end
  else if FHasSavedExStyle then begin SetWindowLongPtr(Handle, GWL_EXSTYLE, FSavedExStyle); FHasSavedExStyle := False; end;
end;
function THbCalibrationBarForm.ReadVisibleFramePx(AWnd: HWND; out ARect: TRect): Boolean;
begin ARect := Default(TRect); Result := DwmGetWindowAttribute(AWnd, DWMWA_EXTENDED_FRAME_BOUNDS, @ARect, SizeOf(ARect)) = S_OK; if not Result then Result := GetWindowRect(AWnd, ARect); end;
function THbCalibrationBarForm.GetStatusTextColor: TAlphaColor;
var LTokens: THbTokens;
begin
  LTokens := THbTheme.Tokens;
  if FHotkeyAlertActive then begin if LTokens.Danger <> 0 then Result := LTokens.Danger else Result := $FFDC2626; end
  else Result := LTokens.Ink;
end;
function THbCalibrationBarForm.TryRegisterSystemHotKey(AHotkeyId: Integer; AMods, AVk: UINT; out AWinErr: DWORD): Boolean;
begin SetLastError(0); Result := RegisterHotKey(Handle, AHotkeyId, AMods, AVk); if Result then AWinErr := 0 else AWinErr := GetLastError; end;
function THbCalibrationBarForm.RegisterHoverHotkey: Boolean;
var LWinErr: DWORD;
begin
  if FHotkeyRegistered then Exit(True); if not HandleAllocated then HandleNeeded;
  // Win32 RegisterHotKey app IDs must stay within $0000..$BFFF (GlobalAddAtom returns $C000..$FFFF).
  if FHotkeyId = 0 then FHotkeyId := $4800 + (InterlockedIncrement(GHbCalHotkeySeq) and $0FFF);
  FHotkeyRegistered := TryRegisterSystemHotKey(FHotkeyId, HB_CALIBRATION_HOTKEY_MODS, HB_CALIBRATION_HOTKEY_VK, LWinErr);
  if FHotkeyRegistered then begin FLastHotkeyError := 0; FHotkeyAlertActive := False; FHotkeyAlertText := ''; end
  else begin FLastHotkeyError := LWinErr; FHotkeyAlertActive := True; FHotkeyAlertText := Format('热键注册失败(err=%u)：Ctrl+Shift+F8 不可用', [FLastHotkeyError]); FStatusText := FHotkeyAlertText; Invalidate; end;
  Result := FHotkeyRegistered;
end;
procedure THbCalibrationBarForm.UnregisterHoverHotkey;
begin if FHotkeyRegistered and HandleAllocated then UnregisterHotKey(Handle, FHotkeyId); FHotkeyRegistered := False; FHotkeyId := 0; end;
function THbCalibrationBarForm.StartSession: Boolean;
begin if not HandleAllocated then HandleNeeded; FSessionActive := True; if FHasBoundIdentity then FState := cbsReady else FState := cbsIdle; FHotkeyOnlyFallback := False; if RegisterHoverHotkey then begin if not FHasBoundIdentity then FStatusText := '拖动准星绑窗或按 Ctrl+Shift+F8'; end; ShowFormNoActivate(Self); Invalidate; Result := True; end;
procedure THbCalibrationBarForm.StopSession;
begin
  try AbortDragIdempotent('session_stop'); CloseTableEditor(False); if FOperationHidden then begin FOperationHidden := False; FActiveOperationId := ''; end;
  finally UnregisterHoverHotkey; FHotkeyAlertActive := False; FHotkeyAlertText := ''; if FHighlightForm <> nil then FHighlightForm.HideAndFlush; if HandleAllocated then begin ShowWindow(Handle, SW_HIDE); Visible := False; DwmFlush; end; FSessionActive := False; FState := cbsIdle; end;
end;
function THbCalibrationBarForm.TryAcquireDragCapture: Boolean;
begin SetForegroundWindow(Handle); SetCapture(Handle); Result := GetCapture = Handle; end;
function THbCalibrationBarForm.BeginDragBind: Boolean;
begin
  if (not FSessionActive) or (FState = cbsPausedTableEdit) then Exit(False); if FDragActive then Exit(True); if not HandleAllocated then HandleNeeded;
  // 显式激活准星小胶囊并校验捕获成功，否则退回仅热键取点（零全屏透明浮层）。
  if not TryAcquireDragCapture then begin
    if not FHotkeyRegistered then RegisterHoverHotkey;
    if FHotkeyRegistered then begin FHotkeyOnlyFallback := True; FStatusText := '捕获不可用，已退回 Ctrl+Shift+F8'; end
    else begin FHotkeyOnlyFallback := False; FHotkeyAlertActive := True; FHotkeyAlertText := Format('捕获与热键均不可用(err=%u)', [FLastHotkeyError]); FStatusText := FHotkeyAlertText; end;
    Invalidate; Exit(False);
  end;
  FDragActive := True; FState := cbsDraggingBind; FHotkeyOnlyFallback := False; SetBarTransparentDuringDrag(True); FDragTimer.Enabled := True; FStatusText := '拖动到目标窗口松手（右键或回原点取消）'; Invalidate; Result := True;
end;
procedure THbCalibrationBarForm.AbortDragIdempotent(const AReason: string);
begin
  if not FDragActive then Exit;
  // 先清 FDragActive 再 ReleaseCapture，保证 WM_CAPTURECHANGED 重入幂等。
  FDragActive := False; if AReason <> 'completed' then Inc(FAbortCount); if FDragTimer <> nil then FDragTimer.Enabled := False;
  if HandleAllocated and (GetCapture = Handle) then ReleaseCapture; SetBarTransparentDuringDrag(False); if FHighlightForm <> nil then FHighlightForm.HideAndFlush;
  if FHasBoundIdentity then FState := cbsReady else FState := cbsIdle; if (AReason <> '') and (AReason <> 'completed') then FStatusText := '已取消绑窗：' + AReason; Invalidate;
end;
function THbCalibrationBarForm.UpdateDragPreviewAtPoint(const AScreenPtPx: TPoint; AIncludeSubControl: Boolean): TWindowBindVerdict;
var LId: TWindowTripleIdentity; LPrevCtx: DPI_AWARENESS_CONTEXT; LFrameRect: TRect;
begin
  Result := wbvNotFound; LPrevCtx := SetThreadDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
  try
    if ResolveWindowAtPoint(AScreenPtPx, AIncludeSubControl, GetCurrentProcessId, LId, Result) then
    begin if ReadVisibleFramePx(LId.FrameRoot.Hwnd, LFrameRect) then FHighlightForm.ShowAtRectPx(LFrameRect, $FF2563EB); end else FHighlightForm.HideAndFlush;
  finally if NativeUInt(LPrevCtx) <> 0 then SetThreadDpiAwarenessContext(LPrevCtx); end;
end;
function THbCalibrationBarForm.CompleteDragAtPoint(const AScreenPtPx, AClientUpPt: TPoint; AIncludeSubControl: Boolean; AExcludePid: Cardinal): TWindowBindVerdict;
var LId: TWindowTripleIdentity; LPrevCtx: DPI_AWARENESS_CONTEXT; LExcludePid: Cardinal;
begin
  if PtInRect(FCrosshairRectPx, AClientUpPt) then begin AbortDragIdempotent('return_to_origin'); Exit(wbvInvalidWindow); end;
  LExcludePid := AExcludePid; if LExcludePid = 0 then LExcludePid := GetCurrentProcessId;
  LPrevCtx := SetThreadDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
  try
    if ResolveWindowAtPoint(AScreenPtPx, AIncludeSubControl, LExcludePid, LId, Result) then
      if (FController = nil) or FController.OnWindowBound(LId) then begin FBoundIdentity := LId; FHasBoundIdentity := True; FStatusText := Format('已绑定：%s', [LId.ProcessExeName]); end
      else begin Result := wbvNeedsRebind; FStatusText := '控制器拒绝绑定该窗口'; end
    else FStatusText := '未命中可用目标窗';
  finally if NativeUInt(LPrevCtx) <> 0 then SetThreadDpiAwarenessContext(LPrevCtx); end;
  AbortDragIdempotent('completed');
end;

procedure THbCalibrationBarForm.TriggerHoverProbe(const AControlKey: string);
var LKey, LVerdict: string; LSnap: THbCalibrationSnapshotVm;
begin
  if (not FSessionActive) or (FState = cbsPausedTableEdit) then Exit;
  LKey := Trim(AControlKey); if LKey = '' then LKey := Trim(FSelectedControlKey);
  if (LKey = '') and (FCalibrationMode = cmAuthoring) and (FController <> nil) then begin LSnap := FController.GetSnapshot; if Length(LSnap.Items) > 0 then LKey := LSnap.Items[0].ControlKey; end;
  if (FController = nil) or (LKey = '') then begin if FCalibrationMode = cmInSitu then FStatusText := '事中校准：请先明确选择目标条目（禁回退首项）' else FStatusText := '请先绑定窗口并选择条目'; Invalidate; Exit; end;
  FState := cbsProbing;
  try
    if not BeginOperationHide('probe:' + LKey) then begin FStatusText := '隐藏自遮挡失败，已中止悬停探测'; Exit; end;
    try FController.OnProbeHoverRequested(LKey, LVerdict); FStatusText := '悬停探测：' + LVerdict;
    finally EndOperationRestore('probe:' + LKey); end;
  finally if FHasBoundIdentity then FState := cbsReady else FState := cbsIdle; Invalidate; end;
end;
function THbCalibrationBarForm.TriggerHotkeyPick(AIncludeSubControl: Boolean): TWindowBindVerdict;
var LPt: TPoint; LPrevCtx: DPI_AWARENESS_CONTEXT; LId: TWindowTripleIdentity; LExcludePid: Cardinal;
begin
  if (not FSessionActive) or (FState = cbsPausedTableEdit) or FOperationHidden or FOperationTransitioning then Exit(wbvInvalidWindow);
  LExcludePid := FPickExcludePid; if LExcludePid = 0 then LExcludePid := GetCurrentProcessId;
  LPrevCtx := SetThreadDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
  try
    if FHighlightForm <> nil then FHighlightForm.HideAndFlush;
    if not GetCursorPos(LPt) then begin FStatusText := '热键取点失败：光标不可用'; Invalidate; Exit(wbvInvalidWindow); end;
    FLastHotkeyPickPointPx := LPt; FHasLastHotkeyPick := True;
    if ResolveWindowAtPoint(LPt, AIncludeSubControl, LExcludePid, LId, Result) then
      if (FController = nil) or FController.OnWindowBound(LId) then begin FBoundIdentity := LId; FHasBoundIdentity := True; FState := cbsReady; FStatusText := Format('热键已绑定：%s (%d,%d)', [LId.ProcessExeName, LPt.X, LPt.Y]); end
      else begin Result := wbvNeedsRebind; FStatusText := '控制器拒绝热键绑定该窗口'; end
    else FStatusText := Format('热键取点未命中目标窗 (%d,%d)', [LPt.X, LPt.Y]);
  finally if NativeUInt(LPrevCtx) <> 0 then SetThreadDpiAwarenessContext(LPrevCtx); end;
  Invalidate;
end;
function THbCalibrationBarForm.OpenTableEditor: Boolean;
begin
  if FState = cbsPausedTableEdit then Exit(True);
  if FOperationHidden or FOperationTransitioning or (FState = cbsProbing) then Exit(False);
  AbortDragIdempotent('open_table'); FStateBeforePause := FState; FState := cbsPausedTableEdit;
  UnregisterHoverHotkey; if FHighlightForm <> nil then FHighlightForm.HideAndFlush;
  if FTableForm = nil then FTableForm := THbCalibrationTableForm.CreateWithController(Self, FController, OnTableFormClosed) else FTableForm.ReloadSnapshot;
  FTableForm.Show; SetForegroundWindow(FTableForm.Handle); FStatusText := '暂停态：参数表编辑中'; Invalidate; Result := True;
end;
procedure THbCalibrationBarForm.OnTableFormClosed(Sender: TObject);
begin if FState = cbsPausedTableEdit then begin FState := FStateBeforePause; if (not FSessionActive) or RegisterHoverHotkey then FStatusText := '已返回走查'; Invalidate; end; end;
procedure THbCalibrationBarForm.CloseTableEditor(ARestoreForeground: Boolean);
begin
  if (FTableForm <> nil) and FTableForm.Visible then FTableForm.Hide;
  if FState = cbsPausedTableEdit then begin FState := FStateBeforePause; if FSessionActive then RegisterHoverHotkey; end;
  if ARestoreForeground and FHasBoundIdentity and IsWindow(FBoundIdentity.FrameRoot.Hwnd) then SetForegroundWindow(FBoundIdentity.FrameRoot.Hwnd);
end;
function THbCalibrationBarForm.BeginOperationHide(const AOperationId: string): Boolean;
var LControllerBegan: Boolean;
begin
  Result := False; LControllerBegan := False;
  if (not FSessionActive) or (AOperationId = '') or FOperationHidden or FOperationTransitioning or (FState = cbsPausedTableEdit) or ((FTableForm <> nil) and FTableForm.Visible) then Exit;
  FOperationTransitioning := True;
  try
    if FHighlightForm <> nil then FHighlightForm.HideAndFlush;
    if HandleAllocated then begin ShowWindow(Handle, SW_HIDE); Visible := False; DwmFlush; end;
    Result := (not HandleAllocated or not IsWindowVisible(Handle)) and ((FHighlightForm = nil) or (not FHighlightForm.HandleAllocated) or (not IsWindowVisible(FHighlightForm.Handle)));
    if Result then begin
      // Latch hidden state before invoking callback so re-entrant Begin/End cannot break outer op.
      FActiveOperationId := AOperationId; FOperationHidden := True;
      if FController <> nil then
      try Result := FController.OnOperationBegin(AOperationId); LControllerBegan := Result;
      except FActiveOperationId := ''; FOperationHidden := False; if FHighlightForm <> nil then FHighlightForm.HideAndFlush; if FSessionActive and (FState <> cbsPausedTableEdit) and HandleAllocated then ShowFormNoActivate(Self); raise; end;
      if Result and ((not FSessionActive) or (not FOperationHidden) or (FActiveOperationId <> AOperationId) or (FState = cbsPausedTableEdit) or
         ((FTableForm <> nil) and FTableForm.Visible) or (HandleAllocated and IsWindowVisible(Handle)) or ((FHighlightForm <> nil) and FHighlightForm.HandleAllocated and IsWindowVisible(FHighlightForm.Handle))) then
      begin
        Result := False; FActiveOperationId := ''; FOperationHidden := False;
        if FHighlightForm <> nil then FHighlightForm.HideAndFlush;
        if LControllerBegan and (FController <> nil) then try FController.OnOperationEnd(AOperationId); except end;
        if FSessionActive and (FState <> cbsPausedTableEdit) and HandleAllocated then ShowFormNoActivate(Self);
      end
      else if not Result then begin FActiveOperationId := ''; FOperationHidden := False; if FHighlightForm <> nil then FHighlightForm.HideAndFlush; if FSessionActive and (FState <> cbsPausedTableEdit) and HandleAllocated then ShowFormNoActivate(Self); end;
    end else begin if FHighlightForm <> nil then FHighlightForm.HideAndFlush; if FSessionActive and (FState <> cbsPausedTableEdit) and HandleAllocated then ShowFormNoActivate(Self); end;
  finally FOperationTransitioning := False; end;
end;
procedure THbCalibrationBarForm.EndOperationRestore(const AOperationId: string);
begin
  if (not FOperationHidden) or FOperationTransitioning or (AOperationId = '') or (AOperationId <> FActiveOperationId) then Exit;
  FOperationTransitioning := True;
  try
    try FOperationHidden := False; FActiveOperationId := ''; if FController <> nil then FController.OnOperationEnd(AOperationId);
    finally if (not FOperationHidden) and FSessionActive and (FState <> cbsPausedTableEdit) and HandleAllocated then ShowFormNoActivate(Self); end;
  finally FOperationTransitioning := False; end;
end;
procedure THbCalibrationBarForm.OnDragTimeout(Sender: TObject); begin AbortDragIdempotent('timeout'); end;
procedure THbCalibrationBarForm.HandleHotKey(var Message: TWMHotKey); begin if (Message.HotKey = FHotkeyId) and FSessionActive and (FState in [cbsIdle, cbsReady]) then TriggerHotkeyPick(False); end;
procedure THbCalibrationBarForm.WMCaptureChanged(var Message: TMessage); begin inherited; if FDragActive and (HWND(Message.LParam) <> Handle) then AbortDragIdempotent('capture_changed'); end;
procedure THbCalibrationBarForm.WMCancelMode(var Message: TMessage); begin inherited; if FDragActive then AbortDragIdempotent('cancel_mode'); end;
procedure THbCalibrationBarForm.WMActivate(var Message: TWMActivate); begin inherited; if FDragActive and (Message.Active = WA_INACTIVE) then AbortDragIdempotent('deactivated'); end;
procedure THbCalibrationBarForm.WMRButtonDown(var Message: TWMRButtonDown); begin if FDragActive then begin AbortDragIdempotent('right_click'); Message.Result := 0; end else inherited; end;
procedure THbCalibrationBarForm.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  inherited; if FDragActive and (Button = mbRight) then begin AbortDragIdempotent('right_click'); Exit; end;
  if Button = mbLeft then
    if PtInRect(FCloseRectPx, Point(X, Y)) then StopSession
    else if FState <> cbsPausedTableEdit then
      if PtInRect(FCrosshairRectPx, Point(X, Y)) then BeginDragBind
      else if PtInRect(FProbeRectPx, Point(X, Y)) then TriggerHoverProbe('')
      else if PtInRect(FTableRectPx, Point(X, Y)) then OpenTableEditor;
end;
procedure THbCalibrationBarForm.MouseMove(Shift: TShiftState; X, Y: Integer);
var LPt: TPoint; LPrevCtx: DPI_AWARENESS_CONTEXT;
begin
  inherited; if not FDragActive then Exit; LPrevCtx := SetThreadDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
  try if GetCursorPos(LPt) then UpdateDragPreviewAtPoint(LPt, ssShift in Shift); finally if NativeUInt(LPrevCtx) <> 0 then SetThreadDpiAwarenessContext(LPrevCtx); end;
end;
procedure THbCalibrationBarForm.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var LPt: TPoint; LPrevCtx: DPI_AWARENESS_CONTEXT;
begin
  inherited; if (not FDragActive) or (Button <> mbLeft) then Exit; LPrevCtx := SetThreadDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
  try if GetCursorPos(LPt) then CompleteDragAtPoint(LPt, Point(X, Y), ssShift in Shift) else AbortDragIdempotent('cursor_unavailable'); finally if NativeUInt(LPrevCtx) <> 0 then SetThreadDpiAwarenessContext(LPrevCtx); end;
end;
procedure THbCalibrationBarForm.Paint;
var LG: TGPGraphics; LTokens: THbTokens; LScale: Single; LR, LTextR: TGPRectF; LFont, LStatusFont: TGPFont; LInk, LStatusBrush: TGPSolidBrush; LStatusFmt: TGPStringFormat; LAlertBg, LAlertInk: TAlphaColor;
  procedure DrawPill(const AR: TRect; const ACaption: string; ABg: TAlphaColor);
  var LPr: TGPRectF; LFmt: TGPStringFormat;
  begin
    LPr.X := AR.Left + 0.5; LPr.Y := AR.Top + 0.5; LPr.Width := AR.Width - 1; LPr.Height := AR.Height - 1;
    HbDrawWebRoundedSurface(LG, LPr, 6.0 * LScale, ABg, LTokens.Border, 0, THbTheme.IsDark);
    LFmt := TGPStringFormat.Create;
    try LFmt.SetAlignment(StringAlignmentCenter); LFmt.SetLineAlignment(StringAlignmentCenter); LG.DrawString(ACaption, -1, LFont, LPr, LFmt, LInk); finally LFmt.Free; end;
  end;
begin
  LTokens := THbTheme.Tokens; LScale := EffectivePPI / 96.0; LG := TGPGraphics.Create(Canvas.Handle);
  try
    LG.SetSmoothingMode(SmoothingModeAntiAlias); LG.Clear(ARGB(LTokens.SurfaceAlt));
    LR.X := 1.5; LR.Y := 1.5; LR.Width := ClientWidth - 3; LR.Height := ClientHeight - 3;
    HbDrawWebRoundedSurface(LG, LR, FCornerRadiusDip * LScale, LTokens.Surface, LTokens.Border, 2, THbTheme.IsDark);
    LFont := GetCachedFont('Segoe UI', 8.5 * LScale, FontStyleRegular); LInk := TGPSolidBrush.Create(ARGB(LTokens.Ink));
    LStatusFmt := TGPStringFormat.Create;
    try
      LStatusFmt.SetAlignment(StringAlignmentNear); LStatusFmt.SetLineAlignment(StringAlignmentCenter);
      LStatusFmt.SetTrimming(StringTrimmingEllipsisCharacter); LStatusFmt.SetFormatFlags(StringFormatFlagsNoWrap);
      DrawPill(FCrosshairRectPx, '⌖', LTokens.Soft); DrawPill(FProbeRectPx, '悬停探测', LTokens.Soft);
      DrawPill(FTableRectPx, '参数表', LTokens.Soft); DrawPill(FCloseRectPx, '×', LTokens.Soft);
      LR.X := FCrosshairRectPx.Right + 8.0 * LScale; LR.Y := 4.0 * LScale;
      LR.Width := Max(10.0, FProbeRectPx.Left - LR.X - 6.0 * LScale); LR.Height := ClientHeight - 8.0 * LScale;
      if FHotkeyAlertActive then begin
        LAlertInk := GetStatusTextColor;
        if LTokens.DangerSoft <> 0 then LAlertBg := LTokens.DangerSoft else LAlertBg := $22DC2626;
        HbDrawWebRoundedSurface(LG, LR, 5.0 * LScale, LAlertBg, LAlertInk, 0, THbTheme.IsDark);
        LStatusFont := GetCachedFont('Segoe UI', 8.5 * LScale, FontStyleBold);
        LStatusBrush := TGPSolidBrush.Create(ARGB(LAlertInk));
        try
          LTextR.X := LR.X + 4.0 * LScale; LTextR.Y := LR.Y; LTextR.Width := Max(6.0, LR.Width - 8.0 * LScale); LTextR.Height := LR.Height;
          LG.DrawString(FStatusText, -1, LStatusFont, LTextR, LStatusFmt, LStatusBrush);
        finally LStatusBrush.Free; end;
      end else
        LG.DrawString(FStatusText, -1, LFont, LR, LStatusFmt, LInk);
    finally LStatusFmt.Free; LInk.Free; end;
  finally LG.Free; end;
end;

end.
