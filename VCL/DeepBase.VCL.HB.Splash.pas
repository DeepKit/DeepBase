unit DeepBase.VCL.HB.Splash;

{ ============================================================================
  DeepBase.VCL.HB.Splash - Lightweight Theme-Synced Splash & Wait Floating Card

  Version: 1.1 (Delphi 13.1 on Win64)
  Description: Zero-child-HWND, lightweight, non-modal, HB-themed waiting /
               startup / long-task splash window. Separate component from modal
               THbDialog:
               - Configurable & live-updatable 3 fields:
                   Title (标题) | Highlight (要点) | Description (描述)
               - Self-painted GDI+ pill "隐藏" button (zero child HWND overhead
                 and flawless compositing/PrintWindow rendering) that hides the
                 splash without canceling background work.
               - Syncs automatically with THbTheme (Light/Dark) and Monitor DPI.
               - Lightweight indeterminate pulse bar driven by shared
                 THbAnimationScheduler (zero dedicated TTimer).
               - Auto-yields when any modal THbDialog opens (via decoupled hook).
  Thread Safety: Main UI thread (Show/Update/Hide safe to call from worker
                 threads via automatic TThread.Queue marshal).
  ============================================================================ }

interface

uses
  System.SysUtils,
  System.Classes,
  System.Types,
  System.UITypes,
  System.Math,
  Winapi.Windows,
  Winapi.Messages,
  Winapi.GDIPAPI,
  Winapi.GDIPOBJ,
  Vcl.Controls,
  Vcl.Graphics,
  Vcl.Forms,
  DeepBase.HB.Core,
  DeepBase.HB.PerfTier,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.RenderInfra,
  DeepBase.VCL.HB.Controls;

type
  THbSplashOptions = record
    Title: string;
    Highlight: string;
    Description: string;
    HideCaption: string;
    OwnerForm: TCustomForm;
    ShowProgress: Boolean;
    MinWidthDip: Integer;
    class function Create(const ATitle, AHighlight, ADescription: string;
      AOwnerForm: TCustomForm = nil): THbSplashOptions; static;
  end;

  /// <summary>
  /// Lightweight zero-child-HWND non-modal splash card form. Consumers should
  /// prefer the THbSplash static facade unless managing an explicit instance.
  /// </summary>
  THbSplashForm = class(TCustomForm)
  private
    FTitle: string;
    FHighlight: string;
    FDescription: string;
    FHideCaption: string;
    FOwnerForm: TCustomForm;
    FShowProgress: Boolean;
    FMinWidthDip: Integer;
    FHiddenByUser: Boolean;
    FActiveSession: Boolean;
    FUserMoved: Boolean;
    FUsesDwmCorners: Boolean;
    FAnimId: Integer;
    FAnimPhase: Single;
    FSpinnerAngleDeg: Single;
    FHideBtnRect: TRect;
    FSpinnerRect: TRect;
    FHideBtnHover: Boolean;
    FHideBtnPressed: Boolean;
    FOnUserHide: TNotifyEvent;

    procedure TriggerUserHide;
    procedure OnAnimTick(ADeltaMs: Double);
    procedure AdvanceAnimState(ADeltaMs: Double);
    procedure OnThemeChanged(Sender: TObject);
    procedure WMEraseBkgnd(var Message: TWMEraseBkgnd); message WM_ERASEBKGND;
    procedure WMHbThemeChanged(var Message: TMessage); message WM_HB_THEME_CHANGED;
    procedure WMDpiChanged(var Message: TMessage); message WM_DPICHANGED;
    procedure WMNCHitTest(var Message: TWMNCHitTest); message WM_NCHITTEST;
    procedure WMExitSizeMove(var Message: TMessage); message WM_EXITSIZEMOVE;
    procedure CMMouseLeave(var Message: TMessage); message CM_MOUSELEAVE;
    procedure StartAnim;
    procedure StopAnim;
    procedure ApplyWindowChrome(ARadiusPx: Integer);
    function EffectivePPI: Integer;
    function GetIsAnimating: Boolean;
    function GetOuterBorderWidthPx: Single;
    procedure RecalcBoundsAndPosition(AReposition: Boolean);
  protected
    procedure CreateParams(var Params: TCreateParams); override;
    procedure Paint; override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  public
    constructor CreateNew(AOwner: TComponent; Dummy: Integer = 0); override;
    destructor Destroy; override;

    procedure ShowSplash(const AOptions: THbSplashOptions);
    procedure UpdateContent(const ATitle, AHighlight, ADescription: string);
    procedure DismissSplash;
    procedure YieldForModal;

    /// <summary>Compute high-contrast outer border color that separates the splash card from same-theme background windows.</summary>
    class function ComputeOuterBorderColor(const ATokens: THbTokens; AIsDark: Boolean): TAlphaColor; static;
    /// <summary>Prepare layout and hit-test rects without showing a desktop window (for headless/offscreen tests).</summary>
    procedure PrepareLayoutForTest(const AOptions: THbSplashOptions);
    /// <summary>Advance spinner angle and progress phase deterministically for offscreen testing.</summary>
    procedure AdvanceAnimationForTest(ADeltaMs: Double);

    property TitleText: string read FTitle;
    property HighlightText: string read FHighlight;
    property DescriptionText: string read FDescription;
    property HideButtonRect: TRect read FHideBtnRect;
    property SpinnerRect: TRect read FSpinnerRect;
    property HiddenByUser: Boolean read FHiddenByUser;
    property ActiveSession: Boolean read FActiveSession;
    property UserMoved: Boolean read FUserMoved;
    property AnimPhase: Single read FAnimPhase;
    property SpinnerAngleDeg: Single read FSpinnerAngleDeg;
    property IsAnimating: Boolean read GetIsAnimating;
    property OuterBorderWidthPx: Single read GetOuterBorderWidthPx;
    property OnUserHide: TNotifyEvent read FOnUserHide write FOnUserHide;
  end;

  /// <summary>
  /// Application-wide singleton facade for the lightweight HB Splash window.
  /// </summary>
  THbSplash = class
  private
    class var FInstance: THbSplashForm;
    class function EnsureInstance: THbSplashForm; static;
  public
    class procedure Show(const ATitle, AHighlight, ADescription: string;
      AOwnerForm: TCustomForm = nil); static;
    class procedure ShowOptions(const AOptions: THbSplashOptions); static;
    class procedure Update(const ATitle, AHighlight, ADescription: string); static;
    class procedure UpdateProgress(const AHighlight: string; const ADescription: string = ''); static;
    class procedure Hide; static;
    class procedure Dismiss; static;
    class procedure YieldForModal; static;
    class procedure ReleaseInstance; static;

    class function IsVisible: Boolean; static;
    class function IsActive: Boolean; static;
    class function HiddenByUser: Boolean; static;
    class function InstanceOrNil: THbSplashForm; static;
  end;

implementation

uses
  DeepBase.VCL.HB.Dialogs;

const
  DWMWA_WINDOW_CORNER_PREFERENCE = 33;
  DWMWCP_ROUND = 2;

type
  TDwmSetWindowAttributeFunc = function(hwnd: HWND; dwAttribute: DWORD;
    pvAttribute: Pointer; cbAttribute: DWORD): HRESULT; stdcall;

function TrySetDwmRoundedCorners(AWnd: HWND): Boolean;
var
  LHMod: HMODULE;
  LFn: TDwmSetWindowAttributeFunc;
  LPref: Cardinal;
begin
  Result := False;
  if AWnd = 0 then Exit;
  LHMod := GetModuleHandle('dwmapi.dll');
  if LHMod = 0 then
    LHMod := LoadLibrary('dwmapi.dll');
  if LHMod = 0 then Exit;
  @LFn := GetProcAddress(LHMod, 'DwmSetWindowAttribute');
  if Assigned(LFn) then
  begin
    LPref := DWMWCP_ROUND;
    Result := Succeeded(LFn(AWnd, DWMWA_WINDOW_CORNER_PREFERENCE, @LPref, SizeOf(LPref)));
  end;
end;

{ THbSplashOptions }

class function THbSplashOptions.Create(const ATitle, AHighlight, ADescription: string;
  AOwnerForm: TCustomForm): THbSplashOptions;
begin
  Result := Default(THbSplashOptions);
  Result.Title := ATitle;
  Result.Highlight := AHighlight;
  Result.Description := ADescription;
  Result.HideCaption := '隐藏';
  Result.OwnerForm := AOwnerForm;
  Result.ShowProgress := True;
  Result.MinWidthDip := 440;
end;

{ THbSplashForm }

constructor THbSplashForm.CreateNew(AOwner: TComponent; Dummy: Integer);
begin
  inherited CreateNew(AOwner, Dummy);
  BorderStyle := bsNone;
  Position := poDesigned;
  FormStyle := fsNormal;
  DoubleBuffered := True;
  Color := AlphaColorToColor(THbTheme.Tokens.SurfaceAlt);
  ControlStyle := ControlStyle + [csOpaque] - [csParentBackground];
  FHideCaption := '隐藏';
  FShowProgress := True;
  FMinWidthDip := 440;
  FHiddenByUser := False;
  FActiveSession := False;
  FUserMoved := False;
  FUsesDwmCorners := False;
  FAnimId := 0;
  FAnimPhase := 0.0;
  FSpinnerAngleDeg := 0.0;
  FHideBtnRect := TRect.Empty;
  FSpinnerRect := TRect.Empty;
  FHideBtnHover := False;
  FHideBtnPressed := False;

  THbTheme.AddListener(OnThemeChanged);
end;

destructor THbSplashForm.Destroy;
begin
  StopAnim;
  try
    THbTheme.RemoveListener(OnThemeChanged);
  except
  end;
  if FOwnerForm <> nil then
  begin
    FOwnerForm.RemoveFreeNotification(Self);
    FOwnerForm := nil;
  end;
  inherited Destroy;
end;

procedure THbSplashForm.CreateParams(var Params: TCreateParams);
begin
  inherited CreateParams(Params);
  Params.Style := (Params.Style and not WS_CAPTION and not WS_THICKFRAME) or WS_POPUP;
  Params.ExStyle := (Params.ExStyle or WS_EX_TOOLWINDOW) and not WS_EX_APPWINDOW;
  // System drop shadow separates the floating splash card from same-theme host windows.
  Params.WindowClass.Style := Params.WindowClass.Style or CS_DROPSHADOW;
  if (FOwnerForm <> nil) and FOwnerForm.HandleAllocated then
    Params.WndParent := FOwnerForm.Handle
  else if (Application <> nil) and (Application.MainForm <> nil) and
          Application.MainForm.HandleAllocated then
    Params.WndParent := Application.MainForm.Handle;
end;

procedure THbSplashForm.Notification(AComponent: TComponent; Operation: TOperation);
begin
  inherited Notification(AComponent, Operation);
  if (Operation = opRemove) and (AComponent = FOwnerForm) then
    FOwnerForm := nil;
end;

function THbSplashForm.EffectivePPI: Integer;
var
  LMon: TMonitor;
begin
  Result := 96;
  if HandleAllocated then
  begin
    Result := GetDpiForWindow(Handle);
    if Result > 0 then Exit;
  end;
  if (FOwnerForm <> nil) and FOwnerForm.HandleAllocated then
  begin
    Result := GetDpiForWindow(FOwnerForm.Handle);
    if Result > 0 then Exit;
  end;
  if (Application <> nil) and (Application.MainForm <> nil) and
     Application.MainForm.HandleAllocated then
  begin
    Result := GetDpiForWindow(Application.MainForm.Handle);
    if Result > 0 then Exit;
  end;
  if (Screen <> nil) and (Screen.PrimaryMonitor <> nil) then
  begin
    LMon := Screen.PrimaryMonitor;
    if LMon.PixelsPerInch > 0 then
      Exit(LMon.PixelsPerInch);
  end;
end;

procedure THbSplashForm.RecalcBoundsAndPosition(AReposition: Boolean);
var
  LPpi: Integer;
  LScale: Single;
  LTok: THbTokens;
  LW, LH, LPadX, LPadY, LTitleH, LHighlightH, LDescH, LBarH, LBtnW, LBtnH: Integer;
  LContentW: Integer;
  LSz: TSize;
  LWork, LHostRect: TRect;
  LMon: TMonitor;
  LLeft, LTop, LBtnTop: Integer;
  LRadius: Integer;
begin
  LPpi := Max(96, EffectivePPI);
  LScale := LPpi / 96.0;
  LTok := THbTheme.Tokens;

  LPadX := Round(24 * LScale);
  LPadY := Round(20 * LScale);
  LW := Round(Max(360, FMinWidthDip) * LScale);

  LMon := nil;
  if (FOwnerForm <> nil) and FOwnerForm.HandleAllocated then
    LMon := Screen.MonitorFromWindow(FOwnerForm.Handle, mdNearest)
  else if HandleAllocated then
    LMon := Screen.MonitorFromWindow(Handle, mdNearest)
  else if Screen <> nil then
    LMon := Screen.PrimaryMonitor;

  if LMon <> nil then
    LWork := LMon.WorkareaRect
  else
    LWork := Rect(0, 0, Screen.Width, Screen.Height);

  LW := Min(LW, Max(Round(320 * LScale), Round(LWork.Width * 0.55)));
  LContentW := Max(Round(200 * LScale), LW - LPadX * 2);

  LBtnW := Round(62 * LScale);
  LBtnH := Round(28 * LScale);

  // Reserve space on the left of the title row for the animated activity spinner.
  LSz := THbTextMeasureCache.MeasureText(0, FTitle, LTok.FontFamily,
    LTok.SizeL * LScale, 1,
    Max(80, LContentW - LBtnW - Round(42 * LScale)), True);
  LTitleH := Max(LBtnH, LSz.cy + Round(4 * LScale));

  if Trim(FHighlight) <> '' then
  begin
    LSz := THbTextMeasureCache.MeasureText(0, FHighlight, LTok.FontFamily,
      LTok.SizeM * LScale, 1, Max(80, LContentW - Round(24 * LScale)), True);
    LHighlightH := Max(Round(34 * LScale), LSz.cy + Round(16 * LScale));
  end
  else
    LHighlightH := 0;

  if Trim(FDescription) <> '' then
  begin
    LSz := THbTextMeasureCache.MeasureText(0, FDescription, LTok.FontFamily,
      LTok.SizeS * LScale, 0, LContentW, True);
    LDescH := Max(Round(20 * LScale), LSz.cy + Round(6 * LScale));
  end
  else
    LDescH := 0;

  if FShowProgress then
    LBarH := Round(7 * LScale)
  else
    LBarH := 0;

  LH := LPadY + LTitleH;
  if LHighlightH > 0 then
    Inc(LH, Round(12 * LScale) + LHighlightH);
  if LDescH > 0 then
    Inc(LH, Round(10 * LScale) + LDescH);
  if LBarH > 0 then
    Inc(LH, Round(16 * LScale) + LBarH);
  Inc(LH, LPadY);
  LH := EnsureRange(LH, Round(124 * LScale), Max(Round(240 * LScale), Round(LWork.Height * 0.6)));

  if AReposition then
  begin
    if (FOwnerForm <> nil) and FOwnerForm.Visible and FOwnerForm.HandleAllocated and
       (not IsIconic(FOwnerForm.Handle)) then
    begin
      GetWindowRect(FOwnerForm.Handle, LHostRect);
      LLeft := LHostRect.Left + (LHostRect.Width - LW) div 2;
      LTop := LHostRect.Top + (LHostRect.Height - LH) div 2;
    end
    else
    begin
      LLeft := LWork.Left + (LWork.Width - LW) div 2;
      LTop := LWork.Top + (LWork.Height - LH) div 2;
    end;
    LLeft := EnsureRange(LLeft, LWork.Left + 8, Max(LWork.Left + 8, LWork.Right - LW - 8));
    LTop := EnsureRange(LTop, LWork.Top + 8, Max(LWork.Top + 8, LWork.Bottom - LH - 8));
    SetBounds(LLeft, LTop, LW, LH);
  end
  else
    SetBounds(Left, Top, LW, LH);

  LBtnTop := LPadY + Max(0, (LTitleH - LBtnH) div 2);
  FHideBtnRect := Rect(LW - LPadX - LBtnW, LBtnTop, LW - LPadX, LBtnTop + LBtnH);
  FSpinnerRect := Rect(LPadX, LPadY + Max(0, (LTitleH - Round(20 * LScale)) div 2),
    LPadX + Round(20 * LScale),
    LPadY + Max(0, (LTitleH - Round(20 * LScale)) div 2) + Round(20 * LScale));

  if HandleAllocated then
  begin
    LRadius := Round(LTok.RadiusL * LScale);
    ApplyWindowChrome(LRadius);
  end;
end;

procedure THbSplashForm.ApplyWindowChrome(ARadiusPx: Integer);
var
  LRgn: HRGN;
begin
  if not HandleAllocated then Exit;
  // Prefer native Win11 DWM rounded corners + shadow so the border stays crisp;
  // fall back to a Win32 rounded region on older Windows builds.
  if TrySetDwmRoundedCorners(Handle) then
  begin
    if not FUsesDwmCorners then
    begin
      SetWindowRgn(Handle, 0, True);
      FUsesDwmCorners := True;
    end;
  end
  else
  begin
    FUsesDwmCorners := False;
    LRgn := CreateRoundRectRgn(0, 0, Width + 1, Height + 1, ARadiusPx * 2, ARadiusPx * 2);
    if LRgn <> 0 then
    begin
      if SetWindowRgn(Handle, LRgn, True) = 0 then
        DeleteObject(LRgn);
    end;
  end;
end;

function THbSplashForm.GetIsAnimating: Boolean;
begin
  Result := FAnimId <> 0;
end;

function THbSplashForm.GetOuterBorderWidthPx: Single;
var
  LScale: Single;
begin
  LScale := Max(96, EffectivePPI) / 96.0;
  Result := Max(2.0, 2.0 * LScale);
end;

class function THbSplashForm.ComputeOuterBorderColor(const ATokens: THbTokens;
  AIsDark: Boolean): TAlphaColor;
begin
  // Deliberately high-contrast accent border so the floating splash never blends
  // into a same-theme host window underneath it.
  if AIsDark then
    Result := BlendAlphaColor(ATokens.Primary, TAlphaColor($FFFFFFFF), 0.30)
  else
    Result := BlendAlphaColor(ATokens.Ink, ATokens.Primary, 0.45);
end;

procedure THbSplashForm.StartAnim;
var
  LIntervalMs: Double;
begin
  if not FShowProgress then
  begin
    StopAnim;
    Exit;
  end;
  // A splash window's primary job is proving background work is alive: never
  // freeze into a static image when PerfTier degrades (e.g. RDP); step down to
  // a lightweight 120ms cadence instead.
  if THbPerfTier.CanAnimate then
    LIntervalMs := 33.0
  else
    LIntervalMs := 120.0;
  if FAnimId = 0 then
    FAnimId := THbAnimationScheduler.Instance.Subscribe(OnAnimTick, LIntervalMs);
end;

procedure THbSplashForm.StopAnim;
begin
  if FAnimId <> 0 then
  begin
    THbAnimationScheduler.Instance.Unsubscribe(FAnimId);
    FAnimId := 0;
  end;
end;

procedure THbSplashForm.AdvanceAnimState(ADeltaMs: Double);
begin
  if ADeltaMs <= 0 then Exit;
  FAnimPhase := FAnimPhase + Single(ADeltaMs) / 1200.0;
  if FAnimPhase >= 1.0 then
    FAnimPhase := FAnimPhase - Floor(FAnimPhase);
  // ~320 deg/sec smooth rotation for the activity spinner
  FSpinnerAngleDeg := FSpinnerAngleDeg + Single(ADeltaMs) * 0.32;
  if FSpinnerAngleDeg >= 360.0 then
    FSpinnerAngleDeg := FSpinnerAngleDeg - Floor(FSpinnerAngleDeg / 360.0) * 360.0;
end;

procedure THbSplashForm.OnAnimTick(ADeltaMs: Double);
begin
  if (not Visible) or (not FShowProgress) or (not HandleAllocated) then
  begin
    StopAnim;
    Exit;
  end;
  AdvanceAnimState(ADeltaMs);
  Invalidate;
end;

procedure THbSplashForm.AdvanceAnimationForTest(ADeltaMs: Double);
begin
  AdvanceAnimState(ADeltaMs);
end;

procedure THbSplashForm.TriggerUserHide;
begin
  FHiddenByUser := True;
  FHideBtnHover := False;
  FHideBtnPressed := False;
  Cursor := crDefault;
  StopAnim;
  if HandleAllocated then
    ShowWindow(Handle, SW_HIDE);
  Visible := False;
  if Assigned(FOnUserHide) then
    FOnUserHide(Self);
end;

procedure THbSplashForm.MouseMove(Shift: TShiftState; X, Y: Integer);
var
  LInBtn: Boolean;
begin
  inherited;
  LInBtn := PtInRect(FHideBtnRect, Point(X, Y));
  if LInBtn <> FHideBtnHover then
  begin
    FHideBtnHover := LInBtn;
    if LInBtn then
      Cursor := crHandPoint
    else
      Cursor := crDefault;
    Invalidate;
  end;
end;

procedure THbSplashForm.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  inherited;
  if (Button = mbLeft) and PtInRect(FHideBtnRect, Point(X, Y)) then
  begin
    FHideBtnPressed := True;
    Invalidate;
  end;
end;

procedure THbSplashForm.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  LWasPressed: Boolean;
begin
  inherited;
  LWasPressed := FHideBtnPressed;
  if LWasPressed then
  begin
    FHideBtnPressed := False;
    if (Button = mbLeft) and PtInRect(FHideBtnRect, Point(X, Y)) then
      TriggerUserHide
    else
      Invalidate;
  end;
end;

procedure THbSplashForm.CMMouseLeave(var Message: TMessage);
begin
  inherited;
  if FHideBtnHover or FHideBtnPressed then
  begin
    FHideBtnHover := False;
    FHideBtnPressed := False;
    Cursor := crDefault;
    Invalidate;
  end;
end;

procedure THbSplashForm.OnThemeChanged(Sender: TObject);
begin
  if csDestroying in ComponentState then Exit;
  Color := AlphaColorToColor(THbTheme.Tokens.SurfaceAlt);
  if Visible then
    Invalidate;
end;

procedure THbSplashForm.WMEraseBkgnd(var Message: TWMEraseBkgnd);
begin
  Message.Result := 1;
end;

procedure THbSplashForm.WMHbThemeChanged(var Message: TMessage);
begin
  OnThemeChanged(Self);
end;

procedure THbSplashForm.WMDpiChanged(var Message: TMessage);
begin
  inherited;
  RecalcBoundsAndPosition(False);
  Invalidate;
end;

procedure THbSplashForm.WMNCHitTest(var Message: TWMNCHitTest);
var
  LPt: TPoint;
begin
  inherited;
  LPt := ScreenToClient(Point(Message.XPos, Message.YPos));
  if PtInRect(FHideBtnRect, LPt) then
    Message.Result := HTCLIENT
  else if PtInRect(ClientRect, LPt) then
    Message.Result := HTCAPTION;
end;

procedure THbSplashForm.WMExitSizeMove(var Message: TMessage);
var
  LMon: TMonitor;
  LWork: TRect;
  LNewLeft, LNewTop: Integer;
begin
  inherited;
  FUserMoved := True;
  if not HandleAllocated then Exit;
  LMon := Screen.MonitorFromWindow(Handle, mdNearest);
  if LMon <> nil then
  begin
    LWork := LMon.WorkareaRect;
    // Keep at least a 48px grip inside the monitor work area so the card can never be lost off-screen.
    LNewLeft := EnsureRange(Left, LWork.Left - Width + 48, LWork.Right - 48);
    LNewTop := EnsureRange(Top, LWork.Top, LWork.Bottom - 48);
    if (LNewLeft <> Left) or (LNewTop <> Top) then
      SetBounds(LNewLeft, LNewTop, Width, Height);
  end;
end;

procedure THbSplashForm.PrepareLayoutForTest(const AOptions: THbSplashOptions);
begin
  FTitle := AOptions.Title;
  FHighlight := AOptions.Highlight;
  FDescription := AOptions.Description;
  if AOptions.HideCaption <> '' then
    FHideCaption := AOptions.HideCaption
  else
    FHideCaption := '隐藏';
  FShowProgress := AOptions.ShowProgress;
  if AOptions.MinWidthDip > 0 then
    FMinWidthDip := AOptions.MinWidthDip
  else
    FMinWidthDip := 440;
  FHiddenByUser := False;
  FActiveSession := True;
  FUserMoved := False;
  FAnimPhase := 0.0;
  FSpinnerAngleDeg := 0.0;
  HandleNeeded;
  RecalcBoundsAndPosition(True);
end;

procedure THbSplashForm.ShowSplash(const AOptions: THbSplashOptions);
var
  LOldOwner: TCustomForm;
begin
  LOldOwner := FOwnerForm;
  if (LOldOwner <> nil) and (LOldOwner <> AOptions.OwnerForm) then
    LOldOwner.RemoveFreeNotification(Self);
  FOwnerForm := AOptions.OwnerForm;
  if FOwnerForm <> nil then
    FOwnerForm.FreeNotification(Self);

  FTitle := AOptions.Title;
  FHighlight := AOptions.Highlight;
  FDescription := AOptions.Description;
  if AOptions.HideCaption <> '' then
    FHideCaption := AOptions.HideCaption
  else
    FHideCaption := '隐藏';
  FShowProgress := AOptions.ShowProgress;
  if AOptions.MinWidthDip > 0 then
    FMinWidthDip := AOptions.MinWidthDip
  else
    FMinWidthDip := 440;

  FHiddenByUser := False;
  FActiveSession := True;
  FUserMoved := False;
  FHideBtnHover := False;
  FHideBtnPressed := False;
  FAnimPhase := 0.0;
  FSpinnerAngleDeg := 0.0;

  if HandleAllocated and (LOldOwner <> FOwnerForm) then
    RecreateWnd;
  HandleNeeded;
  RecalcBoundsAndPosition(True);

  Visible := True;
  ShowWindow(Handle, SW_SHOWNOACTIVATE);
  SetWindowPos(Handle, HWND_TOP, Left, Top, Width, Height,
    SWP_NOACTIVATE or SWP_SHOWWINDOW);
  StartAnim;
  RedrawWindow(Handle, nil, 0, RDW_INVALIDATE or RDW_UPDATENOW);
end;

procedure THbSplashForm.UpdateContent(const ATitle, AHighlight, ADescription: string);
begin
  if ATitle <> '' then
    FTitle := ATitle;
  if AHighlight <> '' then
    FHighlight := AHighlight;
  if ADescription <> '' then
    FDescription := ADescription;

  if not FActiveSession then
    Exit;
  if FHiddenByUser or (not Visible) then
    Exit;

  RecalcBoundsAndPosition(False);
  Invalidate;
  Update;
end;

procedure THbSplashForm.DismissSplash;
begin
  FActiveSession := False;
  FHiddenByUser := False;
  FHideBtnHover := False;
  FHideBtnPressed := False;
  StopAnim;
  if HandleAllocated then
    ShowWindow(Handle, SW_HIDE);
  Visible := False;
end;

procedure THbSplashForm.YieldForModal;
begin
  if not Visible then
    Exit;
  StopAnim;
  if HandleAllocated then
    ShowWindow(Handle, SW_HIDE);
  Visible := False;
end;

procedure THbSplashForm.Paint;
var
  LTok: THbTokens;
  LPpi: Integer;
  LScale: Single;
  LScope: THbPaintScope;
  LIsDark: Boolean;
  LPadX, LPadY, LContentW, LCurY, LBtnW, LBtnH, LTitleH, LSpinnerSize, LTitleLeft: Integer;
  LRadius, LOuterBorderW, LInset, LInnerInset: Single;
  LCardRect, LInnerRect, LPillRect, LBtnRectF, LTrackRect, LThumbRect, LSpinnerRectF, LGripRect: TGPRectF;
  LPath: TGPGraphicsPath;
  LBrush: TGPSolidBrush;
  LPen: TGPPen;
  LTextRect: TRect;
  LDC: HDC;
  LFont, LOldFont: HFONT;
  LPrevBk: Integer;
  LThumbW, LThumbX, LPhase2, LEased, LPulse, LDotSz, LHaloSz, LDotCX, LDotCY: Single;
  LSz: TSize;
  LBorderColor, LInnerBorderColor, LGripColor, LPillBg, LPillBorder, LTrackBg, LHaloColor: TAlphaColor;
  LBtnFill, LBtnBorder, LBtnInk: TAlphaColor;
  LHideCap: string;
begin
  LTok := THbTheme.Tokens;
  LPpi := Max(96, EffectivePPI);
  LScale := LPpi / 96.0;
  LIsDark := THbTheme.IsDarkSurface;

  LPadX := Round(24 * LScale);
  LPadY := Round(20 * LScale);
  LContentW := Max(80, ClientWidth - LPadX * 2);
  LBtnW := Round(62 * LScale);
  LBtnH := Round(28 * LScale);
  LSpinnerSize := Round(20 * LScale);
  LRadius := LTok.RadiusL * LScale;
  LOuterBorderW := Max(2.0, 2.0 * LScale);

  LBorderColor := ComputeOuterBorderColor(LTok, LIsDark);
  if LIsDark then
  begin
    LInnerBorderColor := BlendAlphaColor(LTok.SurfaceAlt, TAlphaColor($FFFFFFFF), 0.18);
    LGripColor := BlendAlphaColor(LTok.SurfaceAlt, TAlphaColor($FFFFFFFF), 0.28);
    LPillBg := BlendAlphaColor(LTok.SurfaceAlt, LTok.Primary, 0.16);
    LPillBorder := BlendAlphaColor(LTok.Border, LTok.Primary, 0.42);
    LTrackBg := BlendAlphaColor(LTok.Surface, LTok.Border, 0.50);
    if FHideBtnPressed then
    begin
      LBtnFill := BlendAlphaColor(LTok.SurfaceAlt, LTok.Primary, 0.30);
      LBtnBorder := LTok.Primary;
      LBtnInk := LTok.Ink;
    end
    else if FHideBtnHover then
    begin
      LBtnFill := BlendAlphaColor(LTok.SurfaceAlt, LTok.Primary, 0.20);
      LBtnBorder := LTok.Primary;
      LBtnInk := LTok.Ink;
    end
    else
    begin
      LBtnFill := BlendAlphaColor(LTok.Surface, LTok.SurfaceAlt, 0.35);
      LBtnBorder := LTok.Border;
      LBtnInk := LTok.InkMuted;
    end;
  end
  else
  begin
    LInnerBorderColor := BlendAlphaColor(LTok.SurfaceAlt, LTok.Primary, 0.24);
    LGripColor := BlendAlphaColor(LTok.SurfaceAlt, LTok.Ink, 0.22);
    LPillBg := LTok.Soft;
    LPillBorder := BlendAlphaColor(LTok.Border, LTok.Primary, 0.28);
    LTrackBg := BlendAlphaColor(LTok.Surface, LTok.Border, 0.65);
    if FHideBtnPressed then
    begin
      LBtnFill := BlendAlphaColor(LTok.Soft, LTok.Primary, 0.22);
      LBtnBorder := LTok.Primary;
      LBtnInk := LTok.Primary;
    end
    else if FHideBtnHover then
    begin
      LBtnFill := LTok.Soft;
      LBtnBorder := LTok.Primary;
      LBtnInk := LTok.Primary;
    end
    else
    begin
      LBtnFill := LTok.Surface;
      LBtnBorder := LTok.Border;
      LBtnInk := LTok.InkMuted;
    end;
  end;

  Canvas.Brush.Style := bsSolid;
  Canvas.Brush.Color := AlphaColorToColor(LTok.SurfaceAlt);
  Canvas.FillRect(ClientRect);

  LScope := THbPaintScope.BeginPaint(Canvas, ClientRect);
  try
    LScope.Graphics.SetSmoothingMode(SmoothingModeAntiAlias);
    LScope.Graphics.SetPixelOffsetMode(PixelOffsetModeHalf);

    // 1. Card background + prominent high-contrast double border + top brand accent + drag grip
    LInset := LOuterBorderW * 0.5;
    LCardRect := MakeRect(LInset, LInset, Max(4.0, ClientWidth - LOuterBorderW), Max(4.0, ClientHeight - LOuterBorderW));
    LPath := HbCreateRoundRectPath(LCardRect, Max(2.0, LRadius - LInset));
    try
      LBrush := THbGdiPlusScratchpad.SolidBrush(ColorToARGB(LTok.SurfaceAlt));
      LScope.Graphics.FillPath(LBrush, LPath);

      // Top brand accent ribbon clipped cleanly inside the rounded card top edge
      LScope.Graphics.SetClip(LPath);
      LBrush := THbGdiPlusScratchpad.SolidBrush(ColorToARGB(LTok.Primary));
      LScope.Graphics.FillRectangle(LBrush,
        MakeRect(0.0, 0.0, Single(ClientWidth), Max(3.5, 4.0 * LScale)));
      LScope.Graphics.ResetClip;

      // Prominent 2-DIP high-contrast outer boundary (prevents blending into background windows)
      LPen := THbGdiPlusScratchpad.Pen(ColorToARGB(LBorderColor), LOuterBorderW);
      LScope.Graphics.DrawPath(LPen, LPath);
    finally
      LPath.Free;
    end;

    // Crisp inner hairline ring inset inside the outer border for elevated card depth
    LInnerInset := LOuterBorderW + Max(1.0, LScale * 0.75);
    LInnerRect := MakeRect(LInnerInset, LInnerInset,
      Max(4.0, ClientWidth - LInnerInset * 2.0),
      Max(4.0, ClientHeight - LInnerInset * 2.0));
    LPath := HbCreateRoundRectPath(LInnerRect, Max(2.0, LRadius - LInnerInset));
    try
      LPen := THbGdiPlusScratchpad.Pen(ColorToARGB(LInnerBorderColor), Max(1.0, LScale * 0.85));
      LScope.Graphics.DrawPath(LPen, LPath);
    finally
      LPath.Free;
    end;

    // Subtle centered top drag-handle capsule indicating the splash card is movable
    LGripRect := MakeRect((ClientWidth - 36.0 * LScale) * 0.5, Max(6.0, 7.5 * LScale),
      36.0 * LScale, Max(2.5, 3.0 * LScale));
    LPath := HbCreateRoundRectPath(LGripRect, LGripRect.Height * 0.5);
    try
      LBrush := THbGdiPlusScratchpad.SolidBrush(ColorToARGB(LGripColor));
      LScope.Graphics.FillPath(LBrush, LPath);
    finally
      LPath.Free;
    end;

    // 2. Title row geometry: animated activity spinner (left) + self-painted "隐藏" button (right)
    LSz := THbTextMeasureCache.MeasureText(0, FTitle, LTok.FontFamily,
      LTok.SizeL * LScale, 1, Max(80, LContentW - LBtnW - Round(42 * LScale)), True);
    LTitleH := Max(LBtnH, LSz.cy + Round(4 * LScale));
    FHideBtnRect := Rect(ClientWidth - LPadX - LBtnW,
      LPadY + Max(0, (LTitleH - LBtnH) div 2),
      ClientWidth - LPadX,
      LPadY + Max(0, (LTitleH - LBtnH) div 2) + LBtnH);
    FSpinnerRect := Rect(LPadX,
      LPadY + Max(0, (LTitleH - LSpinnerSize) div 2),
      LPadX + LSpinnerSize,
      LPadY + Max(0, (LTitleH - LSpinnerSize) div 2) + LSpinnerSize);

    // Animated vector spinner ring proving background work is actively running
    LSpinnerRectF := MakeRect(
      Single(FSpinnerRect.Left) + 1.5 * LScale,
      Single(FSpinnerRect.Top) + 1.5 * LScale,
      Max(8.0, Single(FSpinnerRect.Width) - 3.0 * LScale),
      Max(8.0, Single(FSpinnerRect.Height) - 3.0 * LScale));
    LPen := THbGdiPlusScratchpad.Pen(ColorToARGB(LTrackBg), Max(2.0, 2.5 * LScale));
    LScope.Graphics.DrawEllipse(LPen, LSpinnerRectF);
    LPen := THbGdiPlusScratchpad.Pen(ColorToARGB(LTok.Primary), Max(2.0, 2.5 * LScale));
    LPen.SetStartCap(LineCapRound);
    LPen.SetEndCap(LineCapRound);
    try
      LScope.Graphics.DrawArc(LPen, LSpinnerRectF, FSpinnerAngleDeg, 250.0);
    finally
      LPen.SetStartCap(LineCapFlat);
      LPen.SetEndCap(LineCapFlat);
    end;

    LBtnRectF := MakeRect(
      Single(FHideBtnRect.Left) + 0.5,
      Single(FHideBtnRect.Top) + 0.5,
      Max(4.0, Single(FHideBtnRect.Width) - 1.0),
      Max(4.0, Single(FHideBtnRect.Height) - 1.0));
    LPath := HbCreateRoundRectPath(LBtnRectF, LBtnRectF.Height * 0.5);
    try
      LBrush := THbGdiPlusScratchpad.SolidBrush(ColorToARGB(LBtnFill));
      LScope.Graphics.FillPath(LBrush, LPath);
      LPen := THbGdiPlusScratchpad.Pen(ColorToARGB(LBtnBorder), Max(1.0, LScale * 0.85));
      LScope.Graphics.DrawPath(LPen, LPath);
    finally
      LPath.Free;
    end;

    // 3. Highlight pill box & pulsing active indicator dot
    LCurY := LPadY + LTitleH;

    if Trim(FHighlight) <> '' then
    begin
      Inc(LCurY, Round(12 * LScale));
      LSz := THbTextMeasureCache.MeasureText(0, FHighlight, LTok.FontFamily,
        LTok.SizeM * LScale, 1, Max(80, LContentW - Round(24 * LScale)), True);
      LPillRect := MakeRect(Single(LPadX), Single(LCurY), Single(LContentW),
        Single(Max(Round(34 * LScale), LSz.cy + Round(16 * LScale))));
      LPath := HbCreateRoundRectPath(LPillRect, LTok.RadiusM * LScale);
      try
        LBrush := THbGdiPlusScratchpad.SolidBrush(ColorToARGB(LPillBg));
        LScope.Graphics.FillPath(LBrush, LPath);
        LPen := THbGdiPlusScratchpad.Pen(ColorToARGB(LPillBorder), 1.0);
        LScope.Graphics.DrawPath(LPen, LPath);
      finally
        LPath.Free;
      end;
      LPulse := 0.5 + 0.5 * Sin(FAnimPhase * 2.0 * Pi);
      LDotSz := 8.0 * LScale;
      LHaloSz := (10.0 + 5.0 * LPulse) * LScale;
      LDotCX := LPillRect.X + 14.0 * LScale;
      LDotCY := LPillRect.Y + LPillRect.Height * 0.5;
      LHaloColor := BlendAlphaColor(LPillBg, LTok.Primary, 0.16 + 0.24 * (1.0 - LPulse));
      LBrush := THbGdiPlusScratchpad.SolidBrush(ColorToARGB(LHaloColor));
      LScope.Graphics.FillEllipse(LBrush,
        MakeRect(LDotCX - LHaloSz * 0.5, LDotCY - LHaloSz * 0.5, LHaloSz, LHaloSz));
      LBrush := THbGdiPlusScratchpad.SolidBrush(ColorToARGB(LTok.Primary));
      LScope.Graphics.FillEllipse(LBrush,
        MakeRect(LDotCX - LDotSz * 0.5, LDotCY - LDotSz * 0.5, LDotSz, LDotSz));
      LCurY := Round(LPillRect.Y + LPillRect.Height);
    end;

    if Trim(FDescription) <> '' then
    begin
      Inc(LCurY, Round(10 * LScale));
      LSz := THbTextMeasureCache.MeasureText(0, FDescription, LTok.FontFamily,
        LTok.SizeS * LScale, 0, LContentW, True);
      Inc(LCurY, Max(Round(20 * LScale), LSz.cy + Round(6 * LScale)));
    end;

    // 4. Dual-sweep eased indeterminate progress bar
    if FShowProgress then
    begin
      Inc(LCurY, Round(14 * LScale));
      LTrackRect := MakeRect(Single(LPadX), Single(LCurY), Single(LContentW), Max(5.0, 6.0 * LScale));
      LPath := HbCreateRoundRectPath(LTrackRect, LTrackRect.Height * 0.5);
      try
        LBrush := THbGdiPlusScratchpad.SolidBrush(ColorToARGB(LTrackBg));
        LScope.Graphics.FillPath(LBrush, LPath);
      finally
        LPath.Free;
      end;

      // Primary eased sweep bar
      LEased := FAnimPhase * FAnimPhase * (3.0 - 2.0 * FAnimPhase);
      LThumbW := LContentW * 0.36;
      LThumbX := LPadX + (LContentW + LThumbW) * LEased - LThumbW;
      LThumbRect := MakeRect(
        Max(Single(LPadX), LThumbX),
        LTrackRect.Y,
        Max(0.0, Min(Single(LPadX + LContentW), LThumbX + LThumbW) - Max(Single(LPadX), LThumbX)),
        LTrackRect.Height);
      if LThumbRect.Width > 2.0 then
      begin
        LPath := HbCreateRoundRectPath(LThumbRect, LTrackRect.Height * 0.5);
        try
          LBrush := THbGdiPlusScratchpad.SolidBrush(ColorToARGB(LTok.Primary));
          LScope.Graphics.FillPath(LBrush, LPath);
        finally
          LPath.Free;
        end;
      end;

      // Secondary trailing pulse bar offset by half-cycle
      LPhase2 := FAnimPhase + 0.5;
      if LPhase2 >= 1.0 then LPhase2 := LPhase2 - 1.0;
      LThumbW := LContentW * 0.20;
      LThumbX := LPadX + (LContentW + LThumbW) * LPhase2 - LThumbW;
      LThumbRect := MakeRect(
        Max(Single(LPadX), LThumbX),
        LTrackRect.Y,
        Max(0.0, Min(Single(LPadX + LContentW), LThumbX + LThumbW) - Max(Single(LPadX), LThumbX)),
        LTrackRect.Height);
      if LThumbRect.Width > 2.0 then
      begin
        LPath := HbCreateRoundRectPath(LThumbRect, LTrackRect.Height * 0.5);
        try
          LBrush := THbGdiPlusScratchpad.SolidBrush(
            ColorToARGB(BlendAlphaColor(LTrackBg, LTok.Primary, 0.55)));
          LScope.Graphics.FillPath(LBrush, LPath);
        finally
          LPath.Free;
        end;
      end;
    end;
  finally
    LScope.EndPaint;
  end;

  // 5. Crisp ClearType GDI text (Title / Hide button / Highlight / Description)
  LDC := Canvas.Handle;
  LPrevBk := SetBkMode(LDC, TRANSPARENT);
  try
    // Title (positioned to the right of the animated spinner ring)
    LTitleLeft := FSpinnerRect.Right + Round(10 * LScale);
    LFont := CreateFontW(-Max(1, Round(LTok.SizeL * LScale)), 0, 0, 0, FW_BOLD,
      0, 0, 0, DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS,
      CLEARTYPE_QUALITY, DEFAULT_PITCH or FF_DONTCARE, PChar(LTok.FontFamily));
    LOldFont := SelectObject(LDC, LFont);
    try
      SetTextColor(LDC, ColorToRGB(AlphaColorToColor(LTok.Ink)));
      LTextRect := Rect(LTitleLeft, LPadY, ClientWidth - LPadX - LBtnW - Round(10 * LScale),
        LPadY + LTitleH);
      DrawTextW(LDC, PChar(FTitle), Length(FTitle), LTextRect,
        DT_LEFT or DT_WORDBREAK or DT_VCENTER or DT_NOPREFIX);
    finally
      SelectObject(LDC, LOldFont);
      DeleteObject(LFont);
    end;

    // Hide pill label
    LHideCap := FHideCaption;
    if LHideCap = '' then LHideCap := '隐藏';
    LFont := CreateFontW(-Max(1, Round(LTok.SizeS * LScale)), 0, 0, 0, FW_MEDIUM,
      0, 0, 0, DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS,
      CLEARTYPE_QUALITY, DEFAULT_PITCH or FF_DONTCARE, PChar(LTok.FontFamily));
    LOldFont := SelectObject(LDC, LFont);
    try
      SetTextColor(LDC, ColorToRGB(AlphaColorToColor(LBtnInk)));
      LTextRect := FHideBtnRect;
      DrawTextW(LDC, PChar(LHideCap), Length(LHideCap), LTextRect,
        DT_CENTER or DT_VCENTER or DT_SINGLELINE or DT_NOPREFIX);
    finally
      SelectObject(LDC, LOldFont);
      DeleteObject(LFont);
    end;

    LCurY := LPadY + LTitleH;

    // Highlight
    if Trim(FHighlight) <> '' then
    begin
      Inc(LCurY, Round(12 * LScale));
      LSz := THbTextMeasureCache.MeasureText(0, FHighlight, LTok.FontFamily,
        LTok.SizeM * LScale, 1, Max(80, LContentW - Round(24 * LScale)), True);
      LFont := CreateFontW(-Max(1, Round(LTok.SizeM * LScale)), 0, 0, 0, FW_SEMIBOLD,
        0, 0, 0, DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS,
        CLEARTYPE_QUALITY, DEFAULT_PITCH or FF_DONTCARE, PChar(LTok.FontFamily));
      LOldFont := SelectObject(LDC, LFont);
      try
        SetTextColor(LDC, ColorToRGB(AlphaColorToColor(LTok.Primary)));
        LTextRect := Rect(LPadX + Round(24 * LScale), LCurY + Round(7 * LScale),
          ClientWidth - LPadX - Round(10 * LScale),
          LCurY + Max(Round(34 * LScale), LSz.cy + Round(16 * LScale)) - Round(6 * LScale));
        DrawTextW(LDC, PChar(FHighlight), Length(FHighlight), LTextRect,
          DT_LEFT or DT_WORDBREAK or DT_NOPREFIX);
      finally
        SelectObject(LDC, LOldFont);
        DeleteObject(LFont);
      end;
      Inc(LCurY, Max(Round(34 * LScale), LSz.cy + Round(16 * LScale)));
    end;

    // Description
    if Trim(FDescription) <> '' then
    begin
      Inc(LCurY, Round(10 * LScale));
      LFont := CreateFontW(-Max(1, Round(LTok.SizeS * LScale)), 0, 0, 0, FW_NORMAL,
        0, 0, 0, DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS,
        CLEARTYPE_QUALITY, DEFAULT_PITCH or FF_DONTCARE, PChar(LTok.FontFamily));
      LOldFont := SelectObject(LDC, LFont);
      try
        SetTextColor(LDC, ColorToRGB(AlphaColorToColor(LTok.InkMuted)));
        LTextRect := Rect(LPadX, LCurY, ClientWidth - LPadX, ClientHeight - LPadY);
        DrawTextW(LDC, PChar(FDescription), Length(FDescription), LTextRect,
          DT_LEFT or DT_WORDBREAK or DT_NOPREFIX);
      finally
        SelectObject(LDC, LOldFont);
        DeleteObject(LFont);
      end;
    end;
  finally
    SetBkMode(LDC, LPrevBk);
  end;
end;

{ THbSplash }

class function THbSplash.EnsureInstance: THbSplashForm;
begin
  if FInstance = nil then
    FInstance := THbSplashForm.CreateNew(nil);
  Result := FInstance;
end;

class procedure THbSplash.Show(const ATitle, AHighlight, ADescription: string;
  AOwnerForm: TCustomForm);
begin
  ShowOptions(THbSplashOptions.Create(ATitle, AHighlight, ADescription, AOwnerForm));
end;

class procedure THbSplash.ShowOptions(const AOptions: THbSplashOptions);
var
  LOpts: THbSplashOptions;
begin
  LOpts := AOptions;
  if TThread.CurrentThread.ThreadID <> MainThreadID then
  begin
    TThread.ForceQueue(nil, TThreadProcedure(
      procedure
      begin
        THbSplash.ShowOptions(LOpts);
      end));
    Exit;
  end;
  EnsureInstance.ShowSplash(LOpts);
end;

class procedure THbSplash.Update(const ATitle, AHighlight, ADescription: string);
var
  LT, LH, LD: string;
begin
  LT := ATitle;
  LH := AHighlight;
  LD := ADescription;
  if TThread.CurrentThread.ThreadID <> MainThreadID then
  begin
    TThread.ForceQueue(nil, TThreadProcedure(
      procedure
      begin
        THbSplash.Update(LT, LH, LD);
      end));
    Exit;
  end;
  if FInstance <> nil then
    FInstance.UpdateContent(LT, LH, LD);
end;

class procedure THbSplash.UpdateProgress(const AHighlight, ADescription: string);
begin
  Update('', AHighlight, ADescription);
end;

class procedure THbSplash.Hide;
begin
  Dismiss;
end;

class procedure THbSplash.Dismiss;
begin
  if TThread.CurrentThread.ThreadID <> MainThreadID then
  begin
    TThread.ForceQueue(nil, TThreadProcedure(
      procedure
      begin
        THbSplash.Dismiss;
      end));
    Exit;
  end;
  if FInstance <> nil then
    FInstance.DismissSplash;
end;

class procedure THbSplash.YieldForModal;
begin
  if TThread.CurrentThread.ThreadID <> MainThreadID then
    Exit;
  if FInstance <> nil then
    FInstance.YieldForModal;
end;

class procedure THbSplash.ReleaseInstance;
begin
  FreeAndNil(FInstance);
end;

class function THbSplash.IsVisible: Boolean;
begin
  Result := (FInstance <> nil) and FInstance.Visible;
end;

class function THbSplash.IsActive: Boolean;
begin
  Result := (FInstance <> nil) and FInstance.ActiveSession;
end;

class function THbSplash.HiddenByUser: Boolean;
begin
  Result := (FInstance <> nil) and FInstance.HiddenByUser;
end;

class function THbSplash.InstanceOrNil: THbSplashForm;
begin
  Result := FInstance;
end;

initialization
  THbDialog.RegisterBeforeShowModalHook(
    procedure
    begin
      THbSplash.YieldForModal;
    end);

finalization
  THbDialog.RegisterBeforeShowModalHook(nil);
  THbSplash.ReleaseInstance;

end.
