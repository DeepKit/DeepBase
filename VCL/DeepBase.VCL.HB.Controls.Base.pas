{ ============================================================================
  DeepBase.VCL.HB.Controls.Base - Shared HB VCL Base Control, Font Cache &
  Vector Surface/Icon Helpers.

  Belongs to: DeepBaseVCL (sibling unit of DeepBase.VCL.HB.Controls).
  Extracted verbatim to keep DeepBase.VCL.HB.Controls.pas below 2,000 lines.
  Thread Safety: Main UI thread (font cache protected by critical section).
  ============================================================================ }

unit DeepBase.VCL.HB.Controls.Base;

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  System.SysUtils,
  System.Classes,
  System.UITypes,
  System.UIConsts,
  System.Math,
  System.DateUtils,
  System.Types,
  System.Generics.Collections,
  Winapi.Windows,
  Winapi.Messages,
  Winapi.GDIPAPI,
  Winapi.GDIPOBJ,
  Vcl.Controls,
  Vcl.Graphics,
  Vcl.ExtCtrls,
  Vcl.Forms,
  Vcl.Themes,
  DeepBase.HB.Core,
  DeepBase.HB.StateSlot.Types,
  DeepBase.HB.Touchpoint.Types,
  DeepBase.HB.Touchpoint.Engine,
  DeepBase.HB.Runtime,
  DeepBase.HB.Lifecycle,
  DeepBase.HB.PerfTier,
  DeepBase.VCL.HB.Theme,
  DeepBase.HB.StyleResolver,
  DeepBase.VCL.HB.RenderInfra,
  DeepBase.VCL.HB.GraphicControl;

function GetCachedFontFamily(const AName: string): TGPFontFamily;
function GetCachedFont(const AName: string; ASize: Single; AStyle: Integer): TGPFont;
function GetCachedStringFormatCenter: TGPStringFormat;
function ColorToARGB(AColor: TAlphaColor; AAlphaOverride: Byte = 0): ARGB;
function HbCreateRoundRectPath(const ARect: TGPRectF; ARadius: Single): TGPGraphicsPath;
procedure HbDrawWebRoundedSurface(AGraphics: TGPGraphics; const ARect: TGPRectF;
  ARadius: Single; ABgColor, ABorderColor: TAlphaColor; AElevation: Integer; AIsDark: Boolean);
procedure HbDrawVectorIcon(AGraphics: TGPGraphics; const ARect: TGPRectF;
  const AIconName: string; AColor: TAlphaColor; AStrokeWidth: Single);

type
  THbControlState = (csNormal, csHover, csPressed, csDisabled);
  THbLifecyclePhase = DeepBase.HB.Runtime.THbLifecyclePhase;
  EHbLifecycleViolation = DeepBase.HB.Runtime.EHbLifecycleViolation;
  THbLifecycleErrorEvent = procedure(Sender: TObject; const AStep: string; AException: Exception) of object;

  { --------------------------------------------------------------------------
    THbCustomControl - Base class for all HB vector-rendered controls
    -------------------------------------------------------------------------- }
  THbCustomControl = class(TCustomControl, IHbSurfaceProvider, IHbTouchpoint)
  private
    FLife: THbLifecycleState;
    FOnLifecycleError: THbLifecycleErrorEvent;
    FTargetHover: Single;
    FHoverAnimId: Integer;
    procedure OnHoverAnimTick(ADeltaMs: Double);
    procedure StartHoverTransition(ATarget: Single);
    procedure CMMouseEnter(var Message: TMessage); message CM_MOUSEENTER;
    procedure CMMouseLeave(var Message: TMessage); message CM_MOUSELEAVE;
    procedure WMSetFocus(var Message: TWMSetFocus); message WM_SETFOCUS;
    procedure WMKillFocus(var Message: TWMKillFocus); message WM_KILLFOCUS;
    procedure WMHbThemeChanged(var Message: TMessage); message WM_HB_THEME_CHANGED;
    procedure WMEraseBkgnd(var Message: TWMEraseBkgnd); message WM_ERASEBKGND;
    procedure WMPaint(var Message: TWMPaint); message WM_PAINT;
    procedure OnThemeChangedNotification(Sender: TObject);
    function GetLifecyclePhase: THbLifecyclePhase;
    procedure SetLifecyclePhase(Value: THbLifecyclePhase);
    function GetTouchpointId: string;
    procedure SetTouchpointId(const Value: string);
    function GetSurfaceId: string;
    procedure SetSurfaceId(const Value: string);
    function GetTargetState: string;
    procedure SetTargetState(const Value: string);
    function GetIsDisposed: Boolean;
  protected
    FTouchpoint: IHbTouchpoint;
    FIsHovered: Boolean;
    FIsPressed: Boolean;
    FHasFocus: Boolean;
    FHoverProgress: Single;

    // 7-Step Lifecycle Pipeline
    procedure BindToken; virtual;
    procedure BindState; virtual;
    procedure AttachTouchpoint(const ATouchpoint: IHbTouchpoint); virtual;
    procedure Render; virtual;
    procedure EmitTelemetry; virtual;
    procedure HandleLifecycleError(const AStep: string; AException: Exception); virtual;

    function GetCurrentState: THbControlState; virtual;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure Paint; override;
    function GetTokens: THbTokens; virtual;
    function ScaleDIP(AValue: Single): Single; virtual;
    function ScalePixels(AValue: Single): Integer; virtual;
    procedure ChangeScale(M, D: Integer; isDpiChange: Boolean); override;
    procedure UpdateDpiMetrics(ANewPPI: Integer); virtual;
    procedure ThemeChanged; virtual;
    function GetControlPPI: Integer; virtual;
    property HoverProgress: Single read FHoverProgress;

    // GDI+ Drawing Helpers
    procedure CreateParams(var Params: TCreateParams); override;
    procedure EraseBackground(AGraphics: TGPGraphics); virtual;
    procedure DrawFocusRing(AGraphics: TGPGraphics; const ARect: TGPRectF; ARadius: Single);
    function CreateRoundRectPath(const ARect: TGPRectF; ARadius: Single): TGPGraphicsPath;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure DoDispose; virtual;

    // Surface Provider & Background Resolution
    function GetContainerBgColor: TAlphaColor; virtual;
    function GetSurfaceColor: TAlphaColor; virtual;
    procedure DrawWebRoundedSurface(AGraphics: TGPGraphics; const ARect: TGPRectF;
      ARadius: Single; ABgColor, ABorderColor: TAlphaColor; AElevation: Integer; AIsDark: Boolean);
    procedure DrawHbVectorIcon(AGraphics: TGPGraphics; const ARect: TGPRectF;
      const AIconName: string; AColor: TAlphaColor; AStrokeWidth: Single);

    // IHbTouchpoint
    function GetID: string; virtual;
    function GetLevel: THbTouchpointLevel; virtual;
    function GetBeforeState: string; virtual;
    function GetAction: string; reintroduce; virtual;
    function GetAfterState: string; virtual;
    function GetMeasure: TMetricDefinition; virtual;
    function EmitEvidence: TTouchEvidence; virtual;
    procedure ExecuteNextAction; virtual;
    procedure ExecuteFallbackAction; virtual;
    procedure RecordTouchpoint(const AAction: string; ASuccess: Boolean;
      const AAfterState: string = ''; const AExitPos: string = ''; AErrorCode: Integer = 0); virtual;

    property LifecyclePhase: THbLifecyclePhase read GetLifecyclePhase write SetLifecyclePhase;
    property Touchpoint: IHbTouchpoint read FTouchpoint write FTouchpoint;
    property TouchpointId: string read GetTouchpointId write SetTouchpointId;
    property SurfaceId: string read GetSurfaceId write SetSurfaceId;
    property TargetState: string read GetTargetState write SetTargetState;
    property CurrentState: THbControlState read GetCurrentState;
    property IsDisposed: Boolean read GetIsDisposed;
    property OnLifecycleError: THbLifecycleErrorEvent read FOnLifecycleError write FOnLifecycleError;
  end;

implementation

var
  GFontFamilyCache: TDictionary<string, TGPFontFamily>;
  GFontCache: TDictionary<string, TGPFont>;
  GFontCacheLock: TRTLCriticalSection;
  GStringFormatCenter: TGPStringFormat;

function GetCachedStringFormatCenter: TGPStringFormat;
begin
  Result := GStringFormatCenter;
end;

function GetCachedFontFamily(const AName: string): TGPFontFamily;
var
  FontName: string;
begin
  if AName <> '' then
    FontName := AName
  else
    FontName := THbTheme.Tokens.FontFamily;

  EnterCriticalSection(GFontCacheLock);
  try
    if not GFontFamilyCache.TryGetValue(FontName, Result) then
    begin
      Result := TGPFontFamily.Create(FontName);
      GFontFamilyCache.Add(FontName, Result);
    end;
  finally
    LeaveCriticalSection(GFontCacheLock);
  end;
end;

function GetCachedFont(const AName: string; ASize: Single; AStyle: Integer): TGPFont;
var
  FontName, Key: string;
  Family: TGPFontFamily;
  IntSize: Integer;
begin
  if AName <> '' then
    FontName := AName
  else
    FontName := THbTheme.Tokens.FontFamily;
  IntSize := Round(ASize * 10);
  Key := FontName + '#' + IntToStr(IntSize) + '#' + IntToStr(AStyle);
  EnterCriticalSection(GFontCacheLock);
  try
    if not GFontCache.TryGetValue(Key, Result) then
    begin
      Family := GetCachedFontFamily(FontName);
      Result := TGPFont.Create(Family, ASize, AStyle, UnitPixel);
      GFontCache.Add(Key, Result);
    end;
  finally
    LeaveCriticalSection(GFontCacheLock);
  end;
end;

{ THbCustomControl }

constructor THbCustomControl.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FLife.ResetCreated;
  DoubleBuffered := True;
  ControlStyle := ControlStyle + [csCaptureMouse, csOpaque] - [csParentBackground];
  FIsHovered := False;
  FIsPressed := False;
  FHasFocus := False;
  FHoverProgress := 0.0;
  FTargetHover := 0.0;
  FHoverAnimId := 0;
  FTouchpoint := nil;

  try
    BindToken;
    BindState;
  except
    on E: Exception do
    begin
      HandleLifecycleError('Create/Binding', E);
      raise;
    end;
  end;

  THbTheme.AddListener(OnThemeChangedNotification);
end;

function THbCustomControl.GetLifecyclePhase: THbLifecyclePhase;
begin
  Result := FLife.Phase;
end;

procedure THbCustomControl.SetLifecyclePhase(Value: THbLifecyclePhase);
begin
  FLife.Phase := Value;
end;

function THbCustomControl.GetTouchpointId: string;
begin
  Result := FLife.TouchpointId;
end;

procedure THbCustomControl.SetTouchpointId(const Value: string);
begin
  FLife.TouchpointId := Value;
end;

function THbCustomControl.GetSurfaceId: string;
begin
  Result := FLife.SurfaceId;
end;

procedure THbCustomControl.SetSurfaceId(const Value: string);
begin
  FLife.SurfaceId := Value;
end;

function THbCustomControl.GetTargetState: string;
begin
  Result := FLife.TargetState;
end;

procedure THbCustomControl.SetTargetState(const Value: string);
begin
  FLife.TargetState := Value;
end;

function THbCustomControl.GetIsDisposed: Boolean;
begin
  Result := FLife.IsDisposed;
end;

procedure THbCustomControl.BindToken;
begin
  FLife.BindToken;
end;

procedure THbCustomControl.BindState;
begin
  FLife.BindState;
end;

procedure THbCustomControl.AttachTouchpoint(const ATouchpoint: IHbTouchpoint);
begin
  FTouchpoint := ATouchpoint;
  FLife.AttachTouchpoint(ATouchpoint, FLife.SurfaceId);
end;

procedure THbCustomControl.Render;
begin
  // Base vector render pipeline hook
end;

procedure THbCustomControl.EmitTelemetry;
begin
  FLife.EmitTelemetry(FTouchpoint, 'Render');
end;

procedure THbCustomControl.HandleLifecycleError(const AStep: string; AException: Exception);
begin
  try
    if Assigned(FOnLifecycleError) then
      FOnLifecycleError(Self, AStep, AException);
  finally
    try
      THbTouchpointEngine.Instance.FlushSink;
    except
    end;
    DoDispose;
  end;
end;

function THbCustomControl.GetID: string;
begin
  if FTouchpoint <> nil then
    Result := FTouchpoint.GetID
  else if TouchpointId <> '' then
    Result := TouchpointId
  else
    Result := 'tp_' + LowerCase(ClassName);
end;

function THbCustomControl.GetLevel: THbTouchpointLevel;
begin
  if FTouchpoint <> nil then
    Result := FTouchpoint.GetLevel
  else
    Result := tlStandard;
end;

function THbCustomControl.GetBeforeState: string;
begin
  if FTouchpoint <> nil then
    Result := FTouchpoint.GetBeforeState
  else
    Result := 'Ready';
end;

function THbCustomControl.GetAction: string;
begin
  if FTouchpoint <> nil then
    Result := FTouchpoint.GetAction
  else
    Result := 'Interact';
end;

function THbCustomControl.GetAfterState: string;
begin
  if FTouchpoint <> nil then
    Result := FTouchpoint.GetAfterState
  else if TargetState <> '' then
    Result := TargetState
  else
    Result := 'Completed';
end;

function THbCustomControl.GetMeasure: TMetricDefinition;
begin
  if FTouchpoint <> nil then
    Result := FTouchpoint.GetMeasure
  else
  begin
    FillChar(Result, SizeOf(Result), 0);
    Result.MetricKey := GetID;
    Result.TargetValue := 1.0;
  end;
end;

function THbCustomControl.EmitEvidence: TTouchEvidence;
begin
  if FTouchpoint <> nil then
    Result := FTouchpoint.EmitEvidence
  else
  begin
    FillChar(Result, SizeOf(Result), 0);
    Result.TouchpointId := GetID;
    Result.SurfaceId := SurfaceId;
    Result.TimestampUtc := DateTimeToUnix(TTimeZone.Local.ToUniversalTime(Now), False) * 1000;
    Result.DwellTimeMs := 0;
    Result.Success := True;
    Result.BeforeState := GetBeforeState;
    Result.AfterState := GetAfterState;
    Result.ActionType := GetAction;
    Result.ExitPosition := '';
    Result.ErrorCode := 0;
    Result.SupportDeflected := True;
  end;
end;

procedure THbCustomControl.ExecuteNextAction;
begin
  if FTouchpoint <> nil then
    FTouchpoint.ExecuteNextAction;
end;

procedure THbCustomControl.ExecuteFallbackAction;
begin
  if FTouchpoint <> nil then
    FTouchpoint.ExecuteFallbackAction;
end;

procedure THbCustomControl.RecordTouchpoint(const AAction: string; ASuccess: Boolean;
  const AAfterState, AExitPos: string; AErrorCode: Integer);
var
  Ev: TTouchEvidence;
begin
  Ev := EmitEvidence;
  Ev.ActionType := AAction;
  Ev.Success := ASuccess;
  if AAfterState <> '' then
    Ev.AfterState := AAfterState;
  Ev.ExitPosition := AExitPos;
  Ev.ErrorCode := AErrorCode;
  THbTouchpointEngine.RecordEvidence(Ev);
end;

procedure THbCustomControl.CreateParams(var Params: TCreateParams);
begin
  inherited CreateParams(Params);
  Params.Style := Params.Style or WS_CLIPCHILDREN or WS_CLIPSIBLINGS;
  Params.WindowClass.Style := Params.WindowClass.Style and not (CS_HREDRAW or CS_VREDRAW);
end;

procedure THbCustomControl.Paint;
begin
  FLife.AssertPaintAllowed(ClassName);
  Render;
end;

procedure THbCustomControl.WMPaint(var Message: TWMPaint);
begin
  FLife.AssertPaintAllowed(ClassName);

  try
    inherited;
    EmitTelemetry;
    FLife.MarkRendered;
  except
    on E: Exception do
      HandleLifecycleError('Paint/Render', E);
  end;
end;

procedure THbCustomControl.DoDispose;
begin
  if FLife.IsDisposed then
    Exit;
  FLife.Dispose;
  THbTheme.RemoveListener(OnThemeChangedNotification);
  if FHoverAnimId <> 0 then
  begin
    THbAnimationScheduler.Instance.Unsubscribe(FHoverAnimId);
    FHoverAnimId := 0;
  end;
  FTouchpoint := nil;
end;

destructor THbCustomControl.Destroy;
begin
  DoDispose;
  inherited Destroy;
end;

procedure THbCustomControl.ThemeChanged;
begin
  Invalidate;
end;

procedure THbCustomControl.OnThemeChangedNotification(Sender: TObject);
begin
  ThemeChanged;
end;

procedure THbCustomControl.WMEraseBkgnd(var Message: TWMEraseBkgnd);
begin
  Message.Result := 1; // Prevent background erase flicker
end;

procedure THbCustomControl.WMHbThemeChanged(var Message: TMessage);
begin
  ThemeChanged;
end;

procedure THbCustomControl.CMMouseEnter(var Message: TMessage);
begin
  inherited;
  FIsHovered := True;
  StartHoverTransition(1.0);
  Invalidate;
end;

procedure THbCustomControl.CMMouseLeave(var Message: TMessage);
begin
  inherited;
  FIsHovered := False;
  FIsPressed := False;
  StartHoverTransition(0.0);
  Invalidate;
end;

procedure THbCustomControl.StartHoverTransition(ATarget: Single);
begin
  FTargetHover := ATarget;
  if (not THbPerfTier.CanAnimate) or (csDesigning in ComponentState) or (not HandleAllocated) then
  begin
    if FHoverAnimId <> 0 then
    begin
      THbAnimationScheduler.Instance.Unsubscribe(FHoverAnimId);
      FHoverAnimId := 0;
    end;
    FHoverProgress := ATarget;
    Invalidate;
    Exit;
  end;
  if FHoverAnimId = 0 then
    FHoverAnimId := THbAnimationScheduler.Instance.Subscribe(OnHoverAnimTick);
end;

procedure THbCustomControl.OnHoverAnimTick(ADeltaMs: Double);
var
  Step: Single;
begin
  THbPerfTier.RecordTick;
  Step := Max(0.02, ADeltaMs / 133.0);
  if (not THbPerfTier.CanAnimate) or (Abs(FTargetHover - FHoverProgress) < 0.001) then
  begin
    FHoverProgress := FTargetHover;
    if FHoverAnimId <> 0 then
    begin
      THbAnimationScheduler.Instance.Unsubscribe(FHoverAnimId);
      FHoverAnimId := 0;
    end;
    Invalidate;
    Exit;
  end;
  if FHoverProgress < FTargetHover then
    FHoverProgress := Min(FHoverProgress + Step, FTargetHover)
  else
    FHoverProgress := Max(FHoverProgress - Step, FTargetHover);
  if Abs(FTargetHover - FHoverProgress) < 0.001 then
  begin
    FHoverProgress := FTargetHover;
    if FHoverAnimId <> 0 then
    begin
      THbAnimationScheduler.Instance.Unsubscribe(FHoverAnimId);
      FHoverAnimId := 0;
    end;
  end;
  Invalidate;
end;

procedure THbCustomControl.WMSetFocus(var Message: TWMSetFocus);
begin
  inherited;
  FHasFocus := True;
  Invalidate;
end;

procedure THbCustomControl.WMKillFocus(var Message: TWMKillFocus);
begin
  inherited;
  FHasFocus := False;
  Invalidate;
end;

procedure THbCustomControl.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  inherited;
  if (Button = mbLeft) and Enabled then
  begin
    FIsPressed := True;
    if CanFocus and Showing and TabStop then
      SetFocus;
    Invalidate;
  end;
end;

procedure THbCustomControl.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  inherited;
  if Button = mbLeft then
  begin
    FIsPressed := False;
    Invalidate;
  end;
end;

function THbCustomControl.GetCurrentState: THbControlState;
begin
  if not Enabled then
    Result := csDisabled
  else if FIsPressed then
    Result := csPressed
  else if FIsHovered then
    Result := csHover
  else
    Result := csNormal;
end;

function THbCustomControl.GetTokens: THbTokens;
begin
  Result := THbTheme.Tokens;
end;

type
  TControlCracker = class(TControl);

function THbCustomControl.GetContainerBgColor: TAlphaColor;
var P: TControl; Provider: IHbSurfaceProvider; RGBVal: Longint; LStyleColor: TColor;
begin
  P := Parent;
  while P <> nil do
  begin
    if P is THbCustomControl then Exit(THbCustomControl(P).GetSurfaceColor);
    if Supports(P, IHbSurfaceProvider, Provider) then Exit(Provider.GetSurfaceColor);
    if P is TWinControl then
    begin
      LStyleColor := clNone;
      if StyleServices.Enabled and (seClient in P.StyleElements) then
        if P is TCustomForm then LStyleColor := StyleServices.GetStyleColor(scWindow)
        else LStyleColor := StyleServices.GetStyleColor(scPanel);
      if (LStyleColor = clNone) or (LStyleColor = clDefault) then
        if (TControlCracker(P).Color <> clBtnFace) and (TControlCracker(P).Color <> clDefault) then
          LStyleColor := TControlCracker(P).Color;
      if (LStyleColor <> clNone) and (LStyleColor <> clDefault) then
      begin
        RGBVal := ColorToRGB(LStyleColor);
        Exit((ARGB(255) shl 24) or (ARGB(GetRValue(RGBVal)) shl 16) or (ARGB(GetGValue(RGBVal)) shl 8) or ARGB(GetBValue(RGBVal)));
      end;
    end;
    P := P.Parent;
  end;
  Result := GetTokens.Surface;
end;

function THbCustomControl.GetSurfaceColor: TAlphaColor;
begin
  Result := GetContainerBgColor;
end;

procedure THbCustomControl.EraseBackground(AGraphics: TGPGraphics);
var LBg: TAlphaColor;
begin
  LBg := GetContainerBgColor;
  if AGraphics <> nil then
    AGraphics.FillRectangle(THbGdiPlusScratchpad.SolidBrush(ColorToARGB(LBg)), MakeRect(0.0, 0.0, Width * 1.0, Height * 1.0))
  else begin Canvas.Brush.Color := AlphaColorToColor(LBg); Canvas.FillRect(ClientRect); end;
end;

function THbCustomControl.GetControlPPI: Integer;
var LForm: TCustomForm; Mon: TMonitor; LTargetHwnd: HWND; LDpi: Integer;
begin
  // S42：优先复用 RenderInfra.HbGetDpiForWindow 获取实时 Win32 DPI，确保跨屏与 Scaled=False 字号准确。
  LForm := GetParentForm(Self); LTargetHwnd := 0;
  if (LForm <> nil) and LForm.HandleAllocated then LTargetHwnd := LForm.Handle
  else if HandleAllocated then LTargetHwnd := Handle;
  LDpi := HbGetDpiForWindow(LTargetHwnd);
  if LDpi >= 96 then Exit(LDpi);
  if LForm <> nil then
  begin
    if LForm.HandleAllocated and (LForm.Monitor <> nil) and (LForm.Monitor.PixelsPerInch > 0) then Exit(LForm.Monitor.PixelsPerInch);
    if LForm.CurrentPPI > 0 then Exit(LForm.CurrentPPI);
    if LForm.PixelsPerInch > 0 then Exit(LForm.PixelsPerInch);
  end;
  if CurrentPPI > 0 then Exit(CurrentPPI);
  if HandleAllocated and (Screen <> nil) then
  begin Mon := Screen.MonitorFromWindow(Handle); if (Mon <> nil) and (Mon.PixelsPerInch > 0) then Exit(Mon.PixelsPerInch); end;
  if (Screen <> nil) and (Screen.PrimaryMonitor <> nil) and (Screen.PrimaryMonitor.PixelsPerInch > 0) then
    Exit(Screen.PrimaryMonitor.PixelsPerInch);
  Result := 96;
end;

procedure THbCustomControl.ChangeScale(M, D: Integer; isDpiChange: Boolean);
begin
  inherited ChangeScale(M, D, isDpiChange);
  if isDpiChange then UpdateDpiMetrics(GetControlPPI);
end;

procedure THbCustomControl.UpdateDpiMetrics(ANewPPI: Integer);
begin
  Invalidate;
end;

function THbCustomControl.ScaleDIP(AValue: Single): Single;
begin
  Result := THbTheme.GetScaledDIP(AValue, GetControlPPI);
end;

function THbCustomControl.ScalePixels(AValue: Single): Integer;
begin
  Result := THbTheme.GetScaledPixels(AValue, GetControlPPI);
end;

function ColorToARGB(AColor: TAlphaColor; AAlphaOverride: Byte): ARGB;
begin
  Result := HbColorToARGB(AColor, AAlphaOverride);
end;

function HbCreateRoundRectPath(const ARect: TGPRectF; ARadius: Single): TGPGraphicsPath;
begin
  Result := DeepBase.VCL.HB.RenderInfra.HbCreateRoundRectPath(ARect, ARadius);
end;

procedure HbDrawWebRoundedSurface(AGraphics: TGPGraphics; const ARect: TGPRectF;
  ARadius: Single; ABgColor, ABorderColor: TAlphaColor; AElevation: Integer; AIsDark: Boolean);
var
  BR: TGPRectF; HR, X1, X2: Single; LDC: HDC; Path: TGPGraphicsPath; BC: TAlphaColor;
begin
  AGraphics.SetSmoothingMode(SmoothingModeAntiAlias); AGraphics.SetPixelOffsetMode(PixelOffsetModeHalf);
  if (ARect.Width <= 0) or (ARect.Height <= 0) then Exit;
  if (AElevation > 0) and THbPerfTier.CanMultiShadow then
  begin
    LDC := AGraphics.GetHDC;
    if LDC <> 0 then try
      THbShadowCache.DrawShadow(LDC, Rect(Floor(ARect.X) - 2, Floor(ARect.Y), Ceil(ARect.X + ARect.Width) + 2, Ceil(ARect.Y + ARect.Height) + 3), Max(2, Round(ARadius)), AElevation, AIsDark, 96);
    finally AGraphics.ReleaseHDC(LDC); end;
  end;
  BR := MakeRect(ARect.X + 0.5, ARect.Y + 0.5, ARect.Width - 1, ARect.Height - 1);
  if (BR.Width <= 0) or (BR.Height <= 0) then Exit;
  HR := Min(Max(0.5, ARadius - 0.5), Min(BR.Width, BR.Height) * 0.5);
  Path := HbCreateRoundRectPath(BR, HR);
  try
    if ABgColor <> TAlphaColors.Null then
    begin
      AGraphics.FillPath(THbGdiPlusScratchpad.SolidBrush(ColorToARGB(ABgColor)), Path);
      if AIsDark then BC := TAlphaColor($28FFFFFF) else BC := TAlphaColor($38FFFFFF);
      X1 := BR.X + HR; X2 := BR.X + BR.Width - HR;
      if X2 > X1 then AGraphics.DrawLine(THbGdiPlusScratchpad.Pen(ColorToARGB(BC), 1.0), MakePoint(X1, BR.Y + 1), MakePoint(X2, BR.Y + 1));
    end;
    if ABorderColor <> TAlphaColors.Null then BC := ABorderColor
    else if AElevation > 0 then begin if AIsDark then BC := TAlphaColor($14FFFFFF) else BC := TAlphaColor($12000000); end
    else BC := TAlphaColors.Null;
    if BC <> TAlphaColors.Null then AGraphics.DrawPath(THbGdiPlusScratchpad.Pen(ColorToARGB(BC), 1.0), Path);
  finally Path.Free; end;
end;

procedure HbDrawVectorIcon(AGraphics: TGPGraphics; const ARect: TGPRectF;
  const AIconName: string; AColor: TAlphaColor; AStrokeWidth: Single);
var Name: string; Pen: TGPPen;
  function CR(CX, CY, R: Single): TGPRectF;
  var RR: Single;
  begin RR := R * Min(ARect.Width, ARect.Height); Result := MakeRect(ARect.X + CX * ARect.Width - RR, ARect.Y + CY * ARect.Height - RR, RR * 2, RR * 2); end;
  function Pt(X, Y: Single): TGPPointF; begin Result := MakePoint(ARect.X + X * ARect.Width, ARect.Y + Y * ARect.Height); end;
  procedure L(X1, Y1, X2, Y2: Single); begin AGraphics.DrawLine(Pen, Pt(X1, Y1), Pt(X2, Y2)); end;
  procedure Star(CX, CY, R: Single); begin L(CX - R, CY, CX + R, CY); L(CX, CY - R, CX, CY + R); end;
begin
  if (ARect.Width <= 0) or (ARect.Height <= 0) then Exit;
  Name := LowerCase(AIconName); Pen := TGPPen.Create(ColorToARGB(AColor), AStrokeWidth);
  try
    Pen.SetStartCap(LineCapRound); Pen.SetEndCap(LineCapRound); Pen.SetLineJoin(LineJoinRound);
    if Name = 'search' then begin AGraphics.DrawEllipse(Pen, CR(0.42, 0.42, 0.25)); L(0.60, 0.60, 0.86, 0.86); end
    else if Name = 'check' then begin L(0.18, 0.52, 0.42, 0.76); L(0.42, 0.76, 0.84, 0.24); end
    else if Name = 'close' then begin L(0.22, 0.22, 0.78, 0.78); L(0.78, 0.22, 0.22, 0.78); end
    else if Name = 'plus' then begin L(0.50, 0.18, 0.50, 0.82); L(0.18, 0.50, 0.82, 0.50); end
    else if Name = 'refresh' then begin AGraphics.DrawArc(Pen, CR(0.50, 0.50, 0.29), -60, 300); AGraphics.DrawArc(Pen, CR(0.50, 0.50, 0.15), 120, 220); L(0.70, 0.16, 0.84, 0.22); L(0.84, 0.22, 0.81, 0.36); L(0.30, 0.84, 0.16, 0.78); L(0.16, 0.78, 0.19, 0.64); end
    else if Name = 'settings' then begin AGraphics.DrawEllipse(Pen, CR(0.50, 0.50, 0.29)); AGraphics.DrawEllipse(Pen, CR(0.50, 0.50, 0.12)); L(0.50, 0.10, 0.50, 0.21); L(0.50, 0.79, 0.50, 0.90); L(0.10, 0.50, 0.21, 0.50); L(0.79, 0.50, 0.90, 0.50); L(0.22, 0.22, 0.30, 0.30); L(0.70, 0.70, 0.78, 0.78); L(0.78, 0.22, 0.70, 0.30); L(0.30, 0.70, 0.22, 0.78); end
    else if Name = 'sparkles' then begin Star(0.36, 0.38, 0.18); Star(0.72, 0.66, 0.12); Star(0.74, 0.24, 0.07); end
    else if Name = 'alert-triangle' then begin L(0.50, 0.14, 0.88, 0.82); L(0.88, 0.82, 0.12, 0.82); L(0.12, 0.82, 0.50, 0.14); L(0.50, 0.40, 0.50, 0.63); AGraphics.DrawEllipse(Pen, CR(0.50, 0.74, 0.025)); end
    else if Name = 'info' then begin AGraphics.DrawEllipse(Pen, CR(0.50, 0.50, 0.34)); L(0.50, 0.42, 0.50, 0.72); AGraphics.DrawEllipse(Pen, CR(0.50, 0.28, 0.025)); end
    else if Name = 'chevron-right' then begin L(0.36, 0.20, 0.64, 0.50); L(0.64, 0.50, 0.36, 0.80); end
    else if Name = 'chevron-down' then begin L(0.20, 0.36, 0.50, 0.64); L(0.50, 0.64, 0.80, 0.36); end
    else if Name = 'filter' then begin L(0.16, 0.28, 0.84, 0.28); L(0.28, 0.50, 0.72, 0.50); L(0.40, 0.72, 0.60, 0.72); end
    else if Name = 'trash' then begin L(0.20, 0.28, 0.80, 0.28); L(0.38, 0.18, 0.62, 0.18); L(0.28, 0.28, 0.32, 0.86); L(0.72, 0.28, 0.68, 0.86); L(0.32, 0.86, 0.68, 0.86); L(0.44, 0.42, 0.44, 0.74); L(0.56, 0.42, 0.56, 0.74); end
    else if Name = 'external-link' then begin L(0.62, 0.18, 0.84, 0.18); L(0.84, 0.18, 0.84, 0.40); L(0.84, 0.18, 0.48, 0.54); L(0.62, 0.30, 0.22, 0.30); L(0.22, 0.30, 0.22, 0.82); L(0.22, 0.82, 0.74, 0.82); L(0.74, 0.82, 0.74, 0.50); end
    else if Name = 'user' then begin AGraphics.DrawEllipse(Pen, CR(0.50, 0.34, 0.18)); AGraphics.DrawArc(Pen, CR(0.50, 0.82, 0.32), 200, 140); end
    else if Name = 'shield' then begin L(0.50, 0.12, 0.84, 0.26); L(0.84, 0.26, 0.76, 0.62); L(0.76, 0.62, 0.50, 0.90); L(0.50, 0.90, 0.24, 0.62); L(0.24, 0.62, 0.16, 0.26); L(0.16, 0.26, 0.50, 0.12); end;
  finally Pen.Free; end;
end;

function THbCustomControl.CreateRoundRectPath(const ARect: TGPRectF; ARadius: Single): TGPGraphicsPath;
begin
  Result := HbCreateRoundRectPath(ARect, ARadius);
end;

procedure THbCustomControl.DrawWebRoundedSurface(AGraphics: TGPGraphics; const ARect: TGPRectF;
  ARadius: Single; ABgColor, ABorderColor: TAlphaColor; AElevation: Integer; AIsDark: Boolean);
begin
  HbDrawWebRoundedSurface(AGraphics, ARect, ARadius, ABgColor, ABorderColor, AElevation, AIsDark);
end;

procedure THbCustomControl.DrawHbVectorIcon(AGraphics: TGPGraphics; const ARect: TGPRectF;
  const AIconName: string; AColor: TAlphaColor; AStrokeWidth: Single);
begin
  HbDrawVectorIcon(AGraphics, ARect, AIconName, AColor, AStrokeWidth);
end;

procedure THbCustomControl.DrawFocusRing(AGraphics: TGPGraphics; const ARect: TGPRectF; ARadius: Single);
var
  RingPen: TGPPen;
  RingRect: TGPRectF;
  Path: TGPGraphicsPath;
  Tokens: THbTokens;
begin
  if not (FHasFocus and TabStop) then
    Exit;

  Tokens := GetTokens;
  RingPen := TGPPen.Create(ColorToARGB(Tokens.FocusRing), 1.5);
  try
    RingRect := ARect;
    // 严格限制在控件自身可见矩形内（缩进 1px），防止超出边界被 Windows 窗口矩形硬切成尖锐矩形边框
    if (RingRect.Width > 4.0) and (RingRect.Height > 4.0) then
    begin
      RingRect.X := RingRect.X + 1.0;
      RingRect.Y := RingRect.Y + 1.0;
      RingRect.Width := RingRect.Width - 2.0;
      RingRect.Height := RingRect.Height - 2.0;
    end;
    Path := CreateRoundRectPath(RingRect, Max(1.0, ARadius - 1.0));
    try
      AGraphics.DrawPath(RingPen, Path);
    finally
      Path.Free;
    end;
  finally
    RingPen.Free;
  end;
end;

initialization
  InitializeCriticalSection(GFontCacheLock);
  GFontFamilyCache := TDictionary<string, TGPFontFamily>.Create;
  GFontCache := TDictionary<string, TGPFont>.Create;
  GStringFormatCenter := TGPStringFormat.Create;
  GStringFormatCenter.SetAlignment(StringAlignmentCenter);
  GStringFormatCenter.SetLineAlignment(StringAlignmentCenter);
  GStringFormatCenter.SetFormatFlags(StringFormatFlagsNoWrap);
  GStringFormatCenter.SetTrimming(StringTrimmingEllipsisCharacter);

finalization
  GStringFormatCenter.Free;
  for var F in GFontCache.Values do
    F.Free;
  GFontCache.Free;
  for var Family in GFontFamilyCache.Values do
    Family.Free;
  GFontFamilyCache.Free;
  DeleteCriticalSection(GFontCacheLock);

end.
