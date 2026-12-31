{ ============================================================================
  DeepBase.VCL.VoiceInput.Overlay - Non-Activating 4K Skia Floating Voice Capsule

  Gate 0:
  1. 复用检查：现有最近邻是 DeepLaunch/src/UI/FormVoiceOverlay.pas:TfrmVoiceOverlay 与
     Core/DeepBase.HB.Squircle.pas:HbBuildSquircleCommands。
  2. 不复用理由：原 FormVoiceOverlay.pas 驻留于 DeepLaunch 单品仓并引用 ClipPopupRenderer；
     需下沉为 DeepBase 通用 VCL 薄适配层，直接基于 DeepBase.HB.Squircle 与 HB.Theme 渲染，
     零宿主私有单元依赖。
  3. 落位：DeepBase/VCL/DeepBase.VCL.VoiceInput.Overlay.pas（纯 VCL 适配层）。
  ============================================================================ }

unit DeepBase.VCL.VoiceInput.Overlay;

interface

uses
  System.SysUtils,
  System.Classes,
  System.Types,
  System.UITypes,
  System.Math,
  Winapi.Windows,
  Winapi.Messages,
  Winapi.MultiMon,
  Vcl.Graphics,
  Vcl.Controls,
  Vcl.Forms,
  Vcl.ExtCtrls,
  System.Skia,
  DeepBase.HB.Core,
  DeepBase.HB.Palettes,
  DeepBase.HB.Theme.Types,
  DeepBase.HB.VisualDerive,
  DeepBase.HB.Squircle,
  DeepBase.VCL.HB.Theme;

type
  TVoiceOverlayState = (
    vosHidden,
    vosRecording,
    vosRecognizing,
    vosToastSuccess,
    vosToastInfo,
    vosToastError
  );

  /// <summary>
  /// Non-activating (WS_EX_NOACTIVATE / MA_NOACTIVATE) 4K Skia floating capsule
  /// rendered with an atomic 32-bit DIB back buffer so updates never flicker or
  /// steal keyboard focus from the user's active editor.
  /// </summary>
  TDeepBaseVoiceOverlay = class(TForm)
  private
    FState: TVoiceOverlayState;
    FMessage: string;
    FEngineBadge: string;
    FElapsedSec: Integer;
    FLevel: Single;
    FPhase: Single;
    FBars: array[0..15] of Single;
    FHoverBtn: Integer; // 0=none, 1=stop, 2=cancel
    FTargetWnd: HWND;
    FThemeOverride: string;
    FActiveThemeId: string;
    FVisual: THbDerivedVisual;
    FLastThemeFp: UInt64;
    FUiRegular: ISkTypeface;
    FUiSemiBold: ISkTypeface;
    FMonoFont: ISkTypeface;
    FStopRect: TRectF;
    FCancelRect: TRectF;
    FAnimTimer: TTimer;
    FToastTimer: TTimer;
    FBackDC: HDC;
    FBackBitmap: HBITMAP;
    FBackOldObj: HGDIOBJ;
    FBackBits: Pointer;
    FBackW: Integer;
    FBackH: Integer;
    FBackDirty: Boolean;
    FLastDwmHandle: HWND;
    FLastDwmDark: Integer;
    FOnStopClick: TNotifyEvent;
    FOnCancelClick: TNotifyEvent;

    procedure EnsureTypefaces;
    procedure SyncVisual(APPI: Integer);
    procedure EnsureBackBuffer(AW, AH: Integer);
    procedure FreeBackBuffer;
    procedure RenderBackBuffer(APPI: Integer = 0);
    procedure CommitLayeredFrame(APPI: Integer = 0);
    procedure RequestRepaint;
    procedure ApplyDwmRoundedCorners;
    procedure PositionForTarget(ATargetWnd: HWND);
    procedure AnimTimerTick(Sender: TObject);
    procedure ToastTimerTick(Sender: TObject);
    procedure HitTestButtons(AX, AY: Single; out ABtn: Integer);
    procedure WMEraseBkgnd(var Msg: TMessage); message WM_ERASEBKGND;
    procedure WMPaint(var Msg: TWMPaint); message WM_PAINT;
    procedure WMMouseActivate(var Msg: TWMMouseActivate); message WM_MOUSEACTIVATE;
    procedure WMDpiChanged(var Msg: TMessage); message WM_DPICHANGED;
    procedure WMSize(var Msg: TWMSize); message WM_SIZE;
  protected
    procedure CreateParams(var Params: TCreateParams); override;
    procedure CreateWnd; override;
    procedure ChangeScale(M, D: Integer; isDpiChange: Boolean); override;
    procedure DestroyWnd; override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
  public
    constructor Create(AOwner: TComponent); reintroduce;
    destructor Destroy; override;

    function GetOverlaySize(APPI: Integer): TSize;
    function ComputeOverlayRectForWorkarea(const ATargetRect, AWork: TRect;
      APPI: Integer): TRect;
    procedure PaintOverlay(const ACanvas: ISkCanvas; const AViewRect: TRectF; APPI: Integer);

    procedure SetEngineBadge(const AText: string);
    procedure ShowRecording(ATargetWnd: HWND);
    procedure ShowRecognizing(const AEngineBadge: string = '');
    procedure ShowSuccessToast(ACharCount: Integer);
    procedure ShowInfoToast(const AText: string);
    procedure ShowErrorToast(const AText: string);
    procedure HideOverlay;
    procedure UpdateAudio(ALevel: Single; AElapsedSec: Integer);
    procedure SetThemeOverride(const AThemeId: string);

    function RenderShowcaseToPng(const AFilePath, AThemeId: string; ADpi: Integer;
      AState: TVoiceOverlayState; const AMessage: string; AElapsedSec: Integer;
      ALevel: Single): Boolean;
    function SampleBackBufferPixel(AX, AY: Integer; APPI: Integer = 96): TAlphaColor;

    property State: TVoiceOverlayState read FState;
    property Visual: THbDerivedVisual read FVisual;
    property EngineBadge: string read FEngineBadge write FEngineBadge;
    property StopButtonRect: TRectF read FStopRect;
    property CancelButtonRect: TRectF read FCancelRect;
    property OnStopClick: TNotifyEvent read FOnStopClick write FOnStopClick;
    property OnCancelClick: TNotifyEvent read FOnCancelClick write FOnCancelClick;
  end;

implementation

const
  OVERLAY_W_DIP = 312;
  OVERLAY_H_DIP = 46;
  OVERLAY_SHADOW_PAD_DIP = 8;
  OVERLAY_MARGIN_BOTTOM_DIP = 44;
  OVERLAY_CLAMP_MARGIN_DIP = 12;

type
  TDwmSetAttrProc = function(hwnd: HWND; dwAttribute: DWORD;
    pvAttribute: Pointer; cbAttribute: DWORD): HRESULT; stdcall;

function NormalizeVoiceThemeId(const AThemeId: string): string;
var
  S: string;
begin
  S := LowerCase(Trim(AThemeId));
  if (S = 'admin-graphite') or (S = 'graphite') or (S = 'dark') then
    Exit('admin-graphite');
  if (S = 'ink-gold') or (S = 'huanjin-night') then
    Exit('huanjin-night');
  if (S = 'deeparw-indigo') or (S = 'indigo') or (S = 'light') or (S = '') then
    Exit('deeparw-indigo');
  Result := S;
end;

function VoiceColorAlpha(AColor: TAlphaColor; AAlpha: Byte): TAlphaColor;
var
  R: TAlphaColorRec;
begin
  R.Color := AColor;
  R.A := AAlpha;
  Result := R.Color;
end;

function VoiceMixColor(AColorA, AColorB: TAlphaColor; AT: Single): TAlphaColor;
var
  T: Single;
  A, B, OutC: TAlphaColorRec;
begin
  T := EnsureRange(AT, 0.0, 1.0);
  A.Color := AColorA;
  B.Color := AColorB;
  OutC.A := Byte(EnsureRange(Round(A.A + (B.A - A.A) * T), 0, 255));
  OutC.R := Byte(EnsureRange(Round(A.R + (B.R - A.R) * T), 0, 255));
  OutC.G := Byte(EnsureRange(Round(A.G + (B.G - A.G) * T), 0, 255));
  OutC.B := Byte(EnsureRange(Round(A.B + (B.B - A.B) * T), 0, 255));
  Result := OutC.Color;
end;

function BuildVoiceSquirclePath(const ARect: TRectF; ARadius: Single): ISkPath;
var
  LCmds: TArray<THbPathCmd>;
  LBuilder: ISkPathBuilder;
  I: Integer;
begin
  LCmds := HbBuildSquircleCommands(ARect, ARadius);
  LBuilder := TSkPathBuilder.Create;
  for I := 0 to High(LCmds) do
    case LCmds[I].Kind of
      pcMoveTo: LBuilder.MoveTo(LCmds[I].P1);
      pcLineTo: LBuilder.LineTo(LCmds[I].P1);
      pcCubicTo: LBuilder.CubicTo(LCmds[I].P1, LCmds[I].P2, LCmds[I].P3);
      pcClose: LBuilder.Close;
    end;
  Result := LBuilder.Detach;
end;

function FitVoiceText(const AText: string; const AFont: ISkFont;
  const APaint: ISkPaint; AMaxWidth: Single): string;
var
  LLo, LHi, LMid: Integer;
  LCand: string;
begin
  Result := AText;
  if (AText = '') or (AMaxWidth <= 0) then
    Exit('');
  if AFont.MeasureText(AText, APaint) <= AMaxWidth then
    Exit(AText);
  LLo := 1;
  LHi := Length(AText);
  Result := '...';
  while LLo <= LHi do
  begin
    LMid := (LLo + LHi) div 2;
    LCand := Copy(AText, 1, LMid) + '...';
    if AFont.MeasureText(LCand, APaint) <= AMaxWidth then
    begin
      Result := LCand;
      LLo := LMid + 1;
    end
    else
      LHi := LMid - 1;
  end;
end;

{ TDeepBaseVoiceOverlay }

constructor TDeepBaseVoiceOverlay.Create(AOwner: TComponent);
var
  I: Integer;
begin
  inherited CreateNew(AOwner, 0);
  BorderStyle := bsNone;
  FormStyle := fsStayOnTop;
  Position := poDesigned;
  StyleElements := [];
  ControlStyle := ControlStyle - [csOpaque];
  DoubleBuffered := False;
  FState := vosHidden;
  FEngineBadge := '本地 · SenseVoice';
  FLastDwmDark := -1;
  FBackDirty := True;
  for I := 0 to High(FBars) do
    FBars[I] := 0.16;

  FAnimTimer := TTimer.Create(Self);
  FAnimTimer.Enabled := False;
  FAnimTimer.Interval := 40;
  FAnimTimer.OnTimer := AnimTimerTick;

  FToastTimer := TTimer.Create(Self);
  FToastTimer.Enabled := False;
  FToastTimer.Interval := 1600;
  FToastTimer.OnTimer := ToastTimerTick;

  THbTheme.Initialize;
  SyncVisual(96);
end;

destructor TDeepBaseVoiceOverlay.Destroy;
begin
  FAnimTimer.Enabled := False;
  FToastTimer.Enabled := False;
  FreeBackBuffer;
  inherited Destroy;
end;

procedure TDeepBaseVoiceOverlay.DestroyWnd;
begin
  FreeBackBuffer;
  FLastDwmHandle := 0;
  inherited DestroyWnd;
end;

procedure TDeepBaseVoiceOverlay.CreateParams(var Params: TCreateParams);
begin
  inherited CreateParams(Params);
  Params.Style := WS_POPUP;
  Params.ExStyle := (Params.ExStyle or WS_EX_LAYERED or WS_EX_NOACTIVATE or WS_EX_TOPMOST or WS_EX_TOOLWINDOW)
    and (not WS_EX_APPWINDOW);
  Params.WindowClass.Style := Params.WindowClass.Style and (not CS_DROPSHADOW);
end;

procedure TDeepBaseVoiceOverlay.CreateWnd;
var
  LExStyle: LONG_PTR;
begin
  inherited CreateWnd;
  if HandleAllocated then
  begin
    LExStyle := GetWindowLongPtrW(Handle, GWL_EXSTYLE);
    LExStyle := (LExStyle or WS_EX_LAYERED or WS_EX_NOACTIVATE or WS_EX_TOPMOST or WS_EX_TOOLWINDOW)
      and (not WS_EX_APPWINDOW);
    SetWindowLongPtrW(Handle, GWL_EXSTYLE, LExStyle);
  end;
end;

procedure TDeepBaseVoiceOverlay.ChangeScale(M, D: Integer; isDpiChange: Boolean);
begin
  inherited ChangeScale(M, D, isDpiChange);
  if isDpiChange and (D > 0) then
  begin
    FBackDirty := True;
    PositionForTarget(FTargetWnd);
    if Visible and HandleAllocated then
      CommitLayeredFrame;
  end;
end;

procedure TDeepBaseVoiceOverlay.EnsureTypefaces;
begin
  if not Assigned(FUiRegular) then
    FUiRegular := TSkTypeface.MakeFromName('Microsoft YaHei UI', TSkFontStyle.Normal);
  if not Assigned(FUiRegular) then
    FUiRegular := TSkTypeface.MakeFromName('Segoe UI', TSkFontStyle.Normal);
  if not Assigned(FUiSemiBold) then
    FUiSemiBold := TSkTypeface.MakeFromName('Microsoft YaHei UI',
      TSkFontStyle.Create(TSkFontWeight.SemiBold, TSkFontWidth.Normal, TSkFontSlant.Upright));
  if not Assigned(FUiSemiBold) then
    FUiSemiBold := FUiRegular;
  if not Assigned(FMonoFont) then
    FMonoFont := TSkTypeface.MakeFromName('JetBrains Mono NL', TSkFontStyle.Normal);
  if not Assigned(FMonoFont) then
    FMonoFont := TSkTypeface.MakeFromName('Consolas', TSkFontStyle.Normal);
end;

procedure TDeepBaseVoiceOverlay.SyncVisual(APPI: Integer);
var
  LDef: THbThemeDefinition;
  LTokens: THbTokens;
  LTargetId: string;
  LFlags: THbSystemVisualFlags;
  LFp: UInt64;
  LPPI: Integer;
begin
  LPPI := Max(96, APPI);
  if FThemeOverride <> '' then
    LTargetId := NormalizeVoiceThemeId(FThemeOverride)
  else
    LTargetId := NormalizeVoiceThemeId(THbTheme.CurrentId);

  if THbTheme.GetTheme(LTargetId, LDef) then
    LTokens := LDef.Tokens
  else
    LTokens := THbTheme.Tokens;

  LFlags := THbSystemVisualFlags.DefaultStandard(False, False);
  LFp := HbComputeThemeFingerprint(LTargetId, LTokens, hdComfortable, LFlags, LPPI);
  if (LFp <> FLastThemeFp) or (not SameText(FActiveThemeId, LTargetId)) then
  begin
    FActiveThemeId := LTargetId;
    FVisual := HbDeriveVisual(LTargetId, LTokens, hdComfortable, LFlags, LPPI);
    FLastThemeFp := LFp;
  end;
end;

procedure TDeepBaseVoiceOverlay.SetThemeOverride(const AThemeId: string);
begin
  FThemeOverride := Trim(AThemeId);
  FLastThemeFp := 0;
  FBackDirty := True;
  SyncVisual(CurrentPPI);
end;

procedure TDeepBaseVoiceOverlay.SetEngineBadge(const AText: string);
begin
  if Trim(AText) <> '' then
    FEngineBadge := Trim(AText);
end;

function TDeepBaseVoiceOverlay.GetOverlaySize(APPI: Integer): TSize;
var
  LPPI: Integer;
begin
  LPPI := Max(96, APPI);
  Result.cx := MulDiv(OVERLAY_W_DIP + OVERLAY_SHADOW_PAD_DIP * 2, LPPI, 96);
  Result.cy := MulDiv(OVERLAY_H_DIP + OVERLAY_SHADOW_PAD_DIP * 2, LPPI, 96);
end;

function TDeepBaseVoiceOverlay.ComputeOverlayRectForWorkarea(const ATargetRect, AWork: TRect;
  APPI: Integer): TRect;
var
  LPPI, LMargin, LBottomGap, LX, LY: Integer;
  LSize: TSize;
begin
  LPPI := Max(96, APPI);
  LSize := GetOverlaySize(LPPI);
  LMargin := MulDiv(OVERLAY_CLAMP_MARGIN_DIP, LPPI, 96);
  LBottomGap := MulDiv(OVERLAY_MARGIN_BOTTOM_DIP, LPPI, 96);

  if (ATargetRect.Right > ATargetRect.Left) and (ATargetRect.Bottom > ATargetRect.Top) then
    LX := ((ATargetRect.Left + ATargetRect.Right) div 2) - (LSize.cx div 2)
  else
    LX := ((AWork.Left + AWork.Right) div 2) - (LSize.cx div 2);

  LY := AWork.Bottom - LBottomGap - LSize.cy;

  if LX < AWork.Left + LMargin then
    LX := AWork.Left + LMargin;
  if LX + LSize.cx > AWork.Right - LMargin then
    LX := AWork.Right - LMargin - LSize.cx;
  if LY < AWork.Top + LMargin then
    LY := AWork.Top + LMargin;
  if LY + LSize.cy > AWork.Bottom - LMargin then
    LY := AWork.Bottom - LMargin - LSize.cy;

  Result := Rect(LX, LY, LX + LSize.cx, LY + LSize.cy);
end;

procedure TDeepBaseVoiceOverlay.PositionForTarget(ATargetWnd: HWND);
var
  LMon: HMONITOR;
  LMonInfo: TMonitorInfo;
  LTargetRect, LWork, LBounds: TRect;
  LPt: TPoint;
  LPPI: Integer;
begin
  LTargetRect := Rect(0, 0, 0, 0);
  if (ATargetWnd <> 0) and IsWindow(ATargetWnd) and GetWindowRect(ATargetWnd, LTargetRect) then
    LMon := MonitorFromWindow(ATargetWnd, MONITOR_DEFAULTTONEAREST)
  else
  begin
    if not GetCursorPos(LPt) then
      LPt := Point(0, 0);
    LMon := MonitorFromPoint(LPt, MONITOR_DEFAULTTONEAREST);
  end;

  FillChar(LMonInfo, SizeOf(LMonInfo), 0);
  LMonInfo.cbSize := SizeOf(LMonInfo);
  if GetMonitorInfo(LMon, @LMonInfo) then
    LWork := LMonInfo.rcWork
  else
    LWork := Rect(0, 0, Screen.Width, Screen.Height);

  if HandleAllocated then
    LPPI := Max(96, Integer(GetDpiForWindow(Handle)))
  else
    LPPI := Max(96, CurrentPPI);

  LBounds := ComputeOverlayRectForWorkarea(LTargetRect, LWork, LPPI);
  SetBounds(LBounds.Left, LBounds.Top, LBounds.Width, LBounds.Height);
end;

procedure TDeepBaseVoiceOverlay.FreeBackBuffer;
begin
  if FBackDC <> 0 then
  begin
    if FBackOldObj <> 0 then
    begin
      SelectObject(FBackDC, FBackOldObj);
      FBackOldObj := 0;
    end;
    DeleteDC(FBackDC);
    FBackDC := 0;
  end;
  if FBackBitmap <> 0 then
  begin
    DeleteObject(FBackBitmap);
    FBackBitmap := 0;
  end;
  FBackBits := nil;
  FBackW := 0;
  FBackH := 0;
  FBackDirty := True;
end;

procedure TDeepBaseVoiceOverlay.EnsureBackBuffer(AW, AH: Integer);
var
  LBmi: TBitmapInfo;
begin
  if (AW <= 0) or (AH <= 0) then
    Exit;
  if (FBackBitmap <> 0) and (FBackDC <> 0) and (FBackW = AW) and (FBackH = AH) then
    Exit;
  FreeBackBuffer;
  FBackDC := CreateCompatibleDC(0);
  if FBackDC = 0 then
    Exit;
  FillChar(LBmi, SizeOf(LBmi), 0);
  LBmi.bmiHeader.biSize := SizeOf(TBitmapInfoHeader);
  LBmi.bmiHeader.biWidth := AW;
  LBmi.bmiHeader.biHeight := -AH;
  LBmi.bmiHeader.biPlanes := 1;
  LBmi.bmiHeader.biBitCount := 32;
  LBmi.bmiHeader.biCompression := BI_RGB;
  FBackBitmap := CreateDIBSection(FBackDC, LBmi, DIB_RGB_COLORS, FBackBits, 0, 0);
  if (FBackBitmap = 0) or (FBackBits = nil) then
  begin
    FreeBackBuffer;
    Exit;
  end;
  FBackOldObj := SelectObject(FBackDC, FBackBitmap);
  FBackW := AW;
  FBackH := AH;
  FBackDirty := True;
end;

procedure TDeepBaseVoiceOverlay.RenderBackBuffer(APPI: Integer);
var
  LW, LH, LPPI: Integer;
  LSurface: ISkSurface;
begin
  LW := ClientWidth;
  LH := ClientHeight;
  if (LW <= 0) or (LH <= 0) then
    Exit;
  EnsureBackBuffer(LW, LH);
  if (FBackBits = nil) or (FBackDC = 0) then
    Exit;
  if APPI >= 96 then
    LPPI := APPI
  else if HandleAllocated then
    LPPI := Max(96, Integer(GetDpiForWindow(Handle)))
  else
    LPPI := Max(96, CurrentPPI);

  LSurface := TSkSurface.MakeRasterDirect(
    TSkImageInfo.Create(LW, LH, TSkColorType.BGRA8888, TSkAlphaType.Premul),
    FBackBits, LW * 4);
  if Assigned(LSurface) then
  begin
    PaintOverlay(LSurface.Canvas, RectF(0, 0, LW, LH), LPPI);
    LSurface.Flush;
    FBackDirty := False;
  end;
end;

procedure TDeepBaseVoiceOverlay.CommitLayeredFrame(APPI: Integer);
var
  LScreenDC: HDC;
  LSrcPt, LDstPt: TPoint;
  LWndSize: TSize;
  LBlend: TBlendFunction;
  LRect: TRect;
  LExStyle: LONG_PTR;
begin
  if not HandleAllocated then
    Exit;
  LExStyle := GetWindowLongPtrW(Handle, GWL_EXSTYLE);
  if (LExStyle and WS_EX_LAYERED) = 0 then
    SetWindowLongPtrW(Handle, GWL_EXSTYLE, LExStyle or WS_EX_LAYERED);
  if FBackDirty or (FBackDC = 0) or (FBackW <> ClientWidth) or (FBackH <> ClientHeight) or (APPI >= 96) then
    RenderBackBuffer(APPI);
  if (FBackDC = 0) or (FBackW <= 0) or (FBackH <= 0) then
    Exit;
  GetWindowRect(Handle, LRect);
  LDstPt := Point(LRect.Left, LRect.Top);
  LSrcPt := Point(0, 0);
  LWndSize.cx := FBackW;
  LWndSize.cy := FBackH;
  LBlend.BlendOp := AC_SRC_OVER;
  LBlend.BlendFlags := 0;
  LBlend.SourceConstantAlpha := 255;
  LBlend.AlphaFormat := AC_SRC_ALPHA;
  LScreenDC := GetDC(0);
  try
    UpdateLayeredWindow(Handle, LScreenDC, @LDstPt, @LWndSize,
      FBackDC, @LSrcPt, 0, @LBlend, ULW_ALPHA);
  finally
    ReleaseDC(0, LScreenDC);
  end;
end;

procedure TDeepBaseVoiceOverlay.RequestRepaint;
begin
  FBackDirty := True;
  if Visible and HandleAllocated then
    CommitLayeredFrame;
end;

procedure TDeepBaseVoiceOverlay.ApplyDwmRoundedCorners;
begin
  // Layered per-pixel alpha controls capsule shape and soft shadow directly;
  // do NOT request DWM rounded corners or dark frame attributes on a layered window.
  if not HandleAllocated then
    Exit;
  FLastDwmHandle := Handle;
  FLastDwmDark := Ord(FVisual.IsDark);
end;

procedure TDeepBaseVoiceOverlay.PaintOverlay(const ACanvas: ISkCanvas;
  const AViewRect: TRectF; APPI: Integer);
var
  LScale, LPad, LMidY, LRad, LPulse, LWaveL, LWaveR, LStep, LBarW, LBarH, LBx: Single;
  LCapsuleRect, LShadowRect, LShadowClip: TRectF;
  LOuter, LShadowPath: ISkPath;
  LPaint: ISkPaint;
  LFontLabel, LFontSmall, LFontMono: ISkFont;
  LAccent, LDotColor, LTextColor, LSubBg, LBadgeBg: TAlphaColor;
  LTimeStr, LPillStr: string;
  LPillW, LTextW, LMsgX, LMsgMaxW, LBtnR, LCx, LCy, LCheckX: Single;
  I: Integer;
begin
  SyncVisual(APPI);
  EnsureTypefaces;
  LScale := Max(96, APPI) / 96.0;
  LPad := Min(OVERLAY_SHADOW_PAD_DIP * LScale,
    Min(AViewRect.Width, AViewRect.Height) * 0.25);
  LCapsuleRect := RectF(AViewRect.Left + LPad, AViewRect.Top + LPad,
    AViewRect.Right - LPad, AViewRect.Bottom - LPad);
  LMidY := (LCapsuleRect.Top + LCapsuleRect.Bottom) * 0.5;
  LRad := LCapsuleRect.Height * 0.5;
  FStopRect := RectF(0, 0, 0, 0);
  FCancelRect := RectF(0, 0, 0, 0);

  LPaint := TSkPaint.Create;
  LPaint.AntiAlias := True;
  ACanvas.Clear(TAlphaColor($00000000));

  LOuter := BuildVoiceSquirclePath(LCapsuleRect, Min(LRad, 22 * LScale));

  // Soft drop shadow strictly inside outer 1px border so all 4 corners remain (0,0,0,0).
  if (LPad >= 2.0) and (AViewRect.Width > 4.0) and (AViewRect.Height > 4.0) then
  begin
    LShadowClip := RectF(AViewRect.Left + 1.0, AViewRect.Top + 1.0,
      AViewRect.Right - 1.0, AViewRect.Bottom - 1.0);
    LShadowRect := RectF(LCapsuleRect.Left, LCapsuleRect.Top + 1.5 * LScale,
      LCapsuleRect.Right, LCapsuleRect.Bottom + 1.5 * LScale);
    LShadowPath := BuildVoiceSquirclePath(LShadowRect, Min(LRad, 22 * LScale));
    ACanvas.Save;
    ACanvas.ClipRect(LShadowClip, TSkClipOp.Intersect, False);
    LPaint.Style := TSkPaintStyle.Fill;
    if FVisual.IsDark then
      LPaint.Color := VoiceColorAlpha(TAlphaColor($FF000000), 92)
    else
      LPaint.Color := VoiceColorAlpha(TAlphaColor($FF0F172A), 48);
    LPaint.MaskFilter := TSkMaskFilter.MakeBlur(TSkBlurStyle.Normal, 2.2 * LScale);
    ACanvas.DrawPath(LShadowPath, LPaint);
    LPaint.MaskFilter := nil;
    ACanvas.Restore;
  end;

  ACanvas.Save;
  ACanvas.ClipPath(LOuter, TSkClipOp.Intersect, True);

  LPaint.Style := TSkPaintStyle.Fill;
  LPaint.Shader := TSkShader.MakeGradientLinear(
    PointF(0, LCapsuleRect.Top), PointF(0, LCapsuleRect.Bottom),
    FVisual.GradTopColor, FVisual.GradBottomColor, TSkTileMode.Clamp);
  ACanvas.DrawRect(LCapsuleRect, LPaint);
  LPaint.Shader := nil;

  LFontLabel := TSkFont.Create(FUiSemiBold, 12.2 * LScale);
  LFontSmall := TSkFont.Create(FUiRegular, 10.6 * LScale);
  LFontMono := TSkFont.Create(FMonoFont, 11.2 * LScale);
  LTextColor := FVisual.Ink;

  case FState of
    vosRecording:
      begin
        LDotColor := TAlphaColor($FFEF4444);
        LPulse := 0.5 + 0.5 * Sin(FPhase * 2.2);
        LPaint.Style := TSkPaintStyle.Fill;
        LPaint.Color := VoiceColorAlpha(LDotColor, Round(55 + 90 * LPulse));
        ACanvas.DrawCircle(LCapsuleRect.Left + 20 * LScale, LMidY, (6.5 + 2.5 * LPulse) * LScale, LPaint);
        LPaint.Color := LDotColor;
        ACanvas.DrawCircle(LCapsuleRect.Left + 20 * LScale, LMidY, 4.2 * LScale, LPaint);

        LPaint.Color := LTextColor;
        ACanvas.DrawSimpleText('正在聆听', LCapsuleRect.Left + 34 * LScale, LMidY + 4.3 * LScale,
          LFontLabel, LPaint);

        LWaveL := LCapsuleRect.Left + 94 * LScale;
        LWaveR := LCapsuleRect.Right - 104 * LScale;
        LStep := (LWaveR - LWaveL) / 16.0;
        LBarW := Max(2.0 * LScale, LStep * 0.52);
        LAccent := FVisual.PrimaryFill;
        for I := 0 to 15 do
        begin
          LBarH := (3.5 + FBars[I] * 19.0) * LScale;
          LBx := LWaveL + I * LStep;
          LPaint.Color := VoiceMixColor(FVisual.InkMuted, LAccent, EnsureRange(0.35 + FBars[I] * 0.65, 0.0, 1.0));
          ACanvas.DrawRoundRect(
            RectF(LBx, LMidY - LBarH * 0.5, LBx + LBarW, LMidY + LBarH * 0.5),
            LBarW * 0.5, LBarW * 0.5, LPaint);
        end;

        LTimeStr := Format('%d:%0.2d', [FElapsedSec div 60, FElapsedSec mod 60]);
        LPaint.Color := FVisual.InkMuted;
        LTextW := LFontMono.MeasureText(LTimeStr, LPaint);
        ACanvas.DrawSimpleText(LTimeStr, LCapsuleRect.Right - 66 * LScale - LTextW,
          LMidY + 4.0 * LScale, LFontMono, LPaint);

        LBtnR := 12.0 * LScale;
        LCy := LMidY;
        LCheckX := LCapsuleRect.Right - 46 * LScale;
        FStopRect := RectF(LCheckX - LBtnR, LCy - LBtnR, LCheckX + LBtnR, LCy + LBtnR);
        if FHoverBtn = 1 then
          LSubBg := TAlphaColor($FF10B981)
        else
          LSubBg := VoiceColorAlpha(TAlphaColor($FF10B981), 42);
        LPaint.Color := LSubBg;
        ACanvas.DrawCircle(LCheckX, LCy, LBtnR, LPaint);
        LPaint.Style := TSkPaintStyle.Stroke;
        LPaint.StrokeWidth := 1.8 * LScale;
        LPaint.StrokeCap := TSkStrokeCap.Round;
        LPaint.StrokeJoin := TSkStrokeJoin.Round;
        if FHoverBtn = 1 then
          LPaint.Color := TAlphaColor($FFFFFFFF)
        else
          LPaint.Color := TAlphaColor($FF10B981);
        ACanvas.DrawLine(PointF(LCheckX - 4.2 * LScale, LCy + 0.2 * LScale),
          PointF(LCheckX - 1.2 * LScale, LCy + 3.2 * LScale), LPaint);
        ACanvas.DrawLine(PointF(LCheckX - 1.2 * LScale, LCy + 3.2 * LScale),
          PointF(LCheckX + 4.4 * LScale, LCy - 3.2 * LScale), LPaint);

        LCx := LCapsuleRect.Right - 19 * LScale;
        FCancelRect := RectF(LCx - LBtnR, LCy - LBtnR, LCx + LBtnR, LCy + LBtnR);
        LPaint.Style := TSkPaintStyle.Fill;
        if FHoverBtn = 2 then
          LPaint.Color := TAlphaColor($FFEF4444)
        else
          LPaint.Color := VoiceColorAlpha(FVisual.InkMuted, 34);
        ACanvas.DrawCircle(LCx, LCy, LBtnR, LPaint);
        LPaint.Style := TSkPaintStyle.Stroke;
        LPaint.StrokeWidth := 1.6 * LScale;
        if FHoverBtn = 2 then
          LPaint.Color := TAlphaColor($FFFFFFFF)
        else
          LPaint.Color := FVisual.InkMuted;
        ACanvas.DrawLine(PointF(LCx - 3.4 * LScale, LCy - 3.4 * LScale),
          PointF(LCx + 3.4 * LScale, LCy + 3.4 * LScale), LPaint);
        ACanvas.DrawLine(PointF(LCx + 3.4 * LScale, LCy - 3.4 * LScale),
          PointF(LCx - 3.4 * LScale, LCy + 3.4 * LScale), LPaint);
      end;

    vosRecognizing:
      begin
        LPaint.Style := TSkPaintStyle.Fill;
        for I := 0 to 2 do
        begin
          LPulse := 0.35 + 0.65 * Max(0.0, Sin(FPhase * 3.0 - I * 1.1));
          LPaint.Color := VoiceColorAlpha(FVisual.PrimaryFill, Round(90 + 165 * LPulse));
          ACanvas.DrawCircle(LCapsuleRect.Left + (18 + I * 10) * LScale, LMidY,
            (2.6 + 1.1 * LPulse) * LScale, LPaint);
        end;

        LPaint.Color := LTextColor;
        ACanvas.DrawSimpleText('正在离线识别...', LCapsuleRect.Left + 52 * LScale,
          LMidY + 4.3 * LScale, LFontLabel, LPaint);

        LPillStr := FEngineBadge;
        if LPillStr = '' then
          LPillStr := '本地 · SenseVoice';
        LPillW := LFontSmall.MeasureText(LPillStr, LPaint) + 16 * LScale;
        LBadgeBg := VoiceColorAlpha(FVisual.PrimaryFill, 32);
        LPaint.Color := LBadgeBg;
        ACanvas.DrawRoundRect(
          RectF(LCapsuleRect.Right - 14 * LScale - LPillW, LMidY - 11 * LScale,
            LCapsuleRect.Right - 14 * LScale, LMidY + 11 * LScale),
          11 * LScale, 11 * LScale, LPaint);
        LPaint.Color := FVisual.PrimaryFill;
        ACanvas.DrawSimpleText(LPillStr, LCapsuleRect.Right - 6 * LScale - LPillW,
          LMidY + 3.7 * LScale, LFontSmall, LPaint);
      end;

    vosToastSuccess, vosToastInfo, vosToastError:
      begin
        case FState of
          vosToastSuccess: LDotColor := TAlphaColor($FF10B981);
          vosToastError:   LDotColor := TAlphaColor($FFEF4444);
        else
          LDotColor := TAlphaColor($FFF59E0B);
        end;
        LPaint.Style := TSkPaintStyle.Fill;
        LPaint.Color := VoiceColorAlpha(LDotColor, 42);
        ACanvas.DrawCircle(LCapsuleRect.Left + 22 * LScale, LMidY, 10.5 * LScale, LPaint);
        LPaint.Style := TSkPaintStyle.Stroke;
        LPaint.StrokeWidth := 1.9 * LScale;
        LPaint.StrokeCap := TSkStrokeCap.Round;
        LPaint.StrokeJoin := TSkStrokeJoin.Round;
        LPaint.Color := LDotColor;
        if FState = vosToastSuccess then
        begin
          ACanvas.DrawLine(PointF(LCapsuleRect.Left + 17.8 * LScale, LMidY + 0.2 * LScale),
            PointF(LCapsuleRect.Left + 20.8 * LScale, LMidY + 3.2 * LScale), LPaint);
          ACanvas.DrawLine(PointF(LCapsuleRect.Left + 20.8 * LScale, LMidY + 3.2 * LScale),
            PointF(LCapsuleRect.Left + 26.4 * LScale, LMidY - 3.2 * LScale), LPaint);
        end
        else
        begin
          ACanvas.DrawLine(PointF(LCapsuleRect.Left + 22 * LScale, LMidY - 4.0 * LScale),
            PointF(LCapsuleRect.Left + 22 * LScale, LMidY + 1.0 * LScale), LPaint);
          LPaint.Style := TSkPaintStyle.Fill;
          ACanvas.DrawCircle(LCapsuleRect.Left + 22 * LScale, LMidY + 4.2 * LScale, 1.2 * LScale, LPaint);
        end;

        LPaint.Style := TSkPaintStyle.Fill;
        LPaint.Color := LTextColor;
        LMsgX := LCapsuleRect.Left + 40 * LScale;
        LMsgMaxW := LCapsuleRect.Right - LMsgX - 14 * LScale;
        ACanvas.DrawSimpleText(FitVoiceText(FMessage, LFontLabel, LPaint, LMsgMaxW),
          LMsgX, LMidY + 4.3 * LScale, LFontLabel, LPaint);
      end;
  else
    ;
  end;

  ACanvas.Restore;
  LPaint.Style := TSkPaintStyle.Stroke;
  LPaint.StrokeWidth := 1.0 * LScale;
  LPaint.Color := VoiceColorAlpha(FVisual.OuterHairlineColor, 220);
  ACanvas.DrawPath(LOuter, LPaint);
end;

procedure TDeepBaseVoiceOverlay.AnimTimerTick(Sender: TObject);
var
  I: Integer;
begin
  FPhase := FPhase + 0.14;
  if FState = vosRecording then
  begin
    for I := 0 to 14 do
      FBars[I] := FBars[I + 1];
    FBars[15] := EnsureRange(0.10 + FLevel * 0.90, 0.10, 1.0);
  end;
  RequestRepaint;
end;

procedure TDeepBaseVoiceOverlay.ToastTimerTick(Sender: TObject);
begin
  FToastTimer.Enabled := False;
  HideOverlay;
end;

procedure TDeepBaseVoiceOverlay.ShowRecording(ATargetWnd: HWND);
var
  I: Integer;
begin
  FToastTimer.Enabled := False;
  FTargetWnd := ATargetWnd;
  FState := vosRecording;
  FMessage := '';
  FElapsedSec := 0;
  FLevel := 0;
  FHoverBtn := 0;
  for I := 0 to High(FBars) do
    FBars[I] := 0.14;
  PositionForTarget(ATargetWnd);
  FBackDirty := True;
  if not Visible then
    ShowWindow(Handle, SW_SHOWNOACTIVATE);
  SetWindowPos(Handle, HWND_TOPMOST, Left, Top, Width, Height,
    SWP_NOACTIVATE or SWP_SHOWWINDOW);
  ApplyDwmRoundedCorners;
  FAnimTimer.Enabled := True;
  CommitLayeredFrame;
end;

procedure TDeepBaseVoiceOverlay.ShowRecognizing(const AEngineBadge: string);
begin
  FToastTimer.Enabled := False;
  FState := vosRecognizing;
  if Trim(AEngineBadge) <> '' then
    FEngineBadge := Trim(AEngineBadge);
  FHoverBtn := 0;
  PositionForTarget(FTargetWnd);
  FBackDirty := True;
  if not Visible then
    ShowWindow(Handle, SW_SHOWNOACTIVATE);
  SetWindowPos(Handle, HWND_TOPMOST, Left, Top, Width, Height,
    SWP_NOACTIVATE or SWP_SHOWWINDOW);
  ApplyDwmRoundedCorners;
  FAnimTimer.Enabled := True;
  CommitLayeredFrame;
end;

procedure TDeepBaseVoiceOverlay.ShowSuccessToast(ACharCount: Integer);
begin
  FAnimTimer.Enabled := False;
  FState := vosToastSuccess;
  FMessage := Format('已输入 %d 字', [ACharCount]);
  FHoverBtn := 0;
  PositionForTarget(FTargetWnd);
  FBackDirty := True;
  if not Visible then
    ShowWindow(Handle, SW_SHOWNOACTIVATE);
  SetWindowPos(Handle, HWND_TOPMOST, Left, Top, Width, Height,
    SWP_NOACTIVATE or SWP_SHOWWINDOW);
  ApplyDwmRoundedCorners;
  FToastTimer.Interval := 1600;
  FToastTimer.Enabled := True;
  CommitLayeredFrame;
end;

procedure TDeepBaseVoiceOverlay.ShowInfoToast(const AText: string);
begin
  FAnimTimer.Enabled := False;
  FState := vosToastInfo;
  FMessage := AText;
  FHoverBtn := 0;
  PositionForTarget(FTargetWnd);
  FBackDirty := True;
  if not Visible then
    ShowWindow(Handle, SW_SHOWNOACTIVATE);
  SetWindowPos(Handle, HWND_TOPMOST, Left, Top, Width, Height,
    SWP_NOACTIVATE or SWP_SHOWWINDOW);
  ApplyDwmRoundedCorners;
  FToastTimer.Interval := 2400;
  FToastTimer.Enabled := True;
  CommitLayeredFrame;
end;

procedure TDeepBaseVoiceOverlay.ShowErrorToast(const AText: string);
begin
  FAnimTimer.Enabled := False;
  FState := vosToastError;
  FMessage := AText;
  FHoverBtn := 0;
  PositionForTarget(FTargetWnd);
  FBackDirty := True;
  if not Visible then
    ShowWindow(Handle, SW_SHOWNOACTIVATE);
  SetWindowPos(Handle, HWND_TOPMOST, Left, Top, Width, Height,
    SWP_NOACTIVATE or SWP_SHOWWINDOW);
  ApplyDwmRoundedCorners;
  FToastTimer.Interval := 2800;
  FToastTimer.Enabled := True;
  CommitLayeredFrame;
end;

procedure TDeepBaseVoiceOverlay.HideOverlay;
begin
  FAnimTimer.Enabled := False;
  FToastTimer.Enabled := False;
  FState := vosHidden;
  FHoverBtn := 0;
  if HandleAllocated and IsWindowVisible(Handle) then
    ShowWindow(Handle, SW_HIDE);
end;

procedure TDeepBaseVoiceOverlay.UpdateAudio(ALevel: Single; AElapsedSec: Integer);
begin
  FLevel := EnsureRange(ALevel, 0.0, 1.0);
  FElapsedSec := Max(0, AElapsedSec);
end;

procedure TDeepBaseVoiceOverlay.HitTestButtons(AX, AY: Single; out ABtn: Integer);
var
  LPt: TPointF;
begin
  ABtn := 0;
  if FState <> vosRecording then
    Exit;
  LPt := PointF(AX, AY);
  if (FStopRect.Width > 0) and FStopRect.Contains(LPt) then
    ABtn := 1
  else if (FCancelRect.Width > 0) and FCancelRect.Contains(LPt) then
    ABtn := 2;
end;

procedure TDeepBaseVoiceOverlay.MouseMove(Shift: TShiftState; X, Y: Integer);
var
  LBtn: Integer;
begin
  inherited;
  HitTestButtons(X, Y, LBtn);
  if LBtn <> FHoverBtn then
  begin
    FHoverBtn := LBtn;
    if FHoverBtn <> 0 then
      Cursor := crHandPoint
    else
      Cursor := crDefault;
    RequestRepaint;
  end;
end;

procedure TDeepBaseVoiceOverlay.MouseDown(Button: TMouseButton; Shift: TShiftState;
  X, Y: Integer);
var
  LBtn: Integer;
begin
  inherited;
  if Button <> mbLeft then
    Exit;
  HitTestButtons(X, Y, LBtn);
  if (LBtn = 1) and Assigned(FOnStopClick) then
    FOnStopClick(Self)
  else if (LBtn = 2) and Assigned(FOnCancelClick) then
    FOnCancelClick(Self);
end;

procedure TDeepBaseVoiceOverlay.WMEraseBkgnd(var Msg: TMessage);
begin
  Msg.Result := 1;
end;

procedure TDeepBaseVoiceOverlay.WMMouseActivate(var Msg: TWMMouseActivate);
begin
  Msg.Result := MA_NOACTIVATE;
end;

procedure TDeepBaseVoiceOverlay.WMDpiChanged(var Msg: TMessage);
begin
  inherited;
  PositionForTarget(FTargetWnd);
  RequestRepaint;
end;

procedure TDeepBaseVoiceOverlay.WMSize(var Msg: TWMSize);
begin
  inherited;
  FBackDirty := True;
end;

procedure TDeepBaseVoiceOverlay.WMPaint(var Msg: TWMPaint);
var
  LPs: TPaintStruct;
begin
  if HandleAllocated then
  begin
    BeginPaint(Handle, LPs);
    try
      CommitLayeredFrame;
    finally
      EndPaint(Handle, LPs);
    end;
    Msg.Result := 0;
  end
  else
    inherited;
end;

function TDeepBaseVoiceOverlay.SampleBackBufferPixel(AX, AY: Integer;
  APPI: Integer): TAlphaColor;
var
  LSize: TSize;
  LPix: PCardinal;
  LPPI: Integer;
  LSurface: ISkSurface;
begin
  Result := 0;
  LPPI := Max(96, APPI);
  LSize := GetOverlaySize(LPPI);
  if (FBackBits = nil) or (FBackW <> LSize.cx) or (FBackH <> LSize.cy) or FBackDirty then
  begin
    EnsureBackBuffer(LSize.cx, LSize.cy);
    if (FBackBits = nil) or (FBackDC = 0) then
      Exit;
    LSurface := TSkSurface.MakeRasterDirect(
      TSkImageInfo.Create(LSize.cx, LSize.cy, TSkColorType.BGRA8888, TSkAlphaType.Premul),
      FBackBits, LSize.cx * 4);
    if not Assigned(LSurface) then
      Exit;
    PaintOverlay(LSurface.Canvas, RectF(0, 0, LSize.cx, LSize.cy), LPPI);
    LSurface.Flush;
    FBackDirty := False;
  end;
  if (FBackBits = nil) or (AX < 0) or (AY < 0) or (AX >= FBackW) or (AY >= FBackH) then
    Exit;
  LPix := PCardinal(PByte(FBackBits) + (AY * FBackW + AX) * 4);
  Result := TAlphaColor(LPix^);
end;

function TDeepBaseVoiceOverlay.RenderShowcaseToPng(const AFilePath, AThemeId: string;
  ADpi: Integer; AState: TVoiceOverlayState; const AMessage: string;
  AElapsedSec: Integer; ALevel: Single): Boolean;
var
  LSize: TSize;
  LInfo: TSkImageInfo;
  LSurf: ISkSurface;
  LImg: ISkImage;
  LDir: string;
  I: Integer;
begin
  Result := False;
  SetThemeOverride(AThemeId);
  FState := AState;
  FMessage := AMessage;
  FElapsedSec := AElapsedSec;
  FLevel := EnsureRange(ALevel, 0.0, 1.0);
  FPhase := 0.8;
  for I := 0 to High(FBars) do
    FBars[I] := EnsureRange(0.16 + FLevel * (0.35 + 0.65 * Abs(Sin(I * 0.65))), 0.12, 1.0);

  LSize := GetOverlaySize(ADpi);
  LInfo := TSkImageInfo.Create(LSize.cx, LSize.cy, TSkColorType.BGRA8888, TSkAlphaType.Premul);
  LSurf := TSkSurface.MakeRaster(LInfo);
  if not Assigned(LSurf) then
    Exit;
  PaintOverlay(LSurf.Canvas, RectF(0, 0, LSize.cx, LSize.cy), ADpi);
  LImg := LSurf.MakeImageSnapshot;
  if not Assigned(LImg) then
    Exit;
  LDir := ExtractFileDir(AFilePath);
  if LDir <> '' then
    ForceDirectories(LDir);
  Result := LImg.EncodeToFile(AFilePath, TSkEncodedImageFormat.PNG, 95);
end;

end.
