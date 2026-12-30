{ ============================================================================
  DeepBase.FMX.VoiceInput.Overlay - Pure FMX Voice Capsule Floating Adapter

  Gate 0:
  1. 复用检查：现有最近邻是 FMX/DeepBase.FMX.HB.Voice.pas:THbVoiceWaveform
     与 VCL/DeepBase.VCL.VoiceInput.Overlay.pas:TDeepBaseVoiceOverlay。
  2. 不复用理由：THbVoiceWaveform 为内嵌表单控件（带结构化确认卡片），而全局语音快捷键
     需要独立无边框置顶声波胶囊；为严守 FMX 工程禁挂 VCL/Win32 路径铁律，须提供零 VCL、
     零 Winapi.Windows 的纯 FMX 薄适配层。
  3. 落位：DeepBase/FMX/DeepBase.FMX.VoiceInput.Overlay.pas（纯 FMX 适配层）。
  ============================================================================ }

unit DeepBase.FMX.VoiceInput.Overlay;

interface

uses
  System.SysUtils,
  System.Classes,
  System.Types,
  System.UITypes,
  System.Math,
  FMX.Types,
  FMX.Controls,
  FMX.Forms,
  FMX.Graphics,
  FMX.Objects,
  DeepBase.HB.Core,
  DeepBase.HB.Theme.Types,
  DeepBase.HB.VisualDerive,
  DeepBase.FMX.HB.Theme;

type
  TVoiceFmxOverlayState = (
    vfosHidden,
    vfosRecording,
    vfosRecognizing,
    vfosToastSuccess,
    vfosToastInfo,
    vfosToastError
  );

  /// <summary>
  /// Pure FMX floating voice capsule overlay (zero VCL, zero Winapi.Windows).
  /// Mirrors TDeepBaseVoiceOverlay states so FMX hosts attach the same Core engine.
  /// </summary>
  TDeepBaseFmxVoiceOverlay = class(TForm)
  private
    FState: TVoiceFmxOverlayState;
    FMessage: string;
    FEngineBadge: string;
    FElapsedSec: Integer;
    FLevel: Single;
    FPhase: Single;
    FBars: array[0..15] of Single;
    FStopRect: TRectF;
    FCancelRect: TRectF;
    FPaintBox: TPaintBox;
    FAnimTimer: TTimer;
    FToastTimer: TTimer;
    FVisual: THbDerivedVisual;
    FOnStopClick: TNotifyEvent;
    FOnCancelClick: TNotifyEvent;

    procedure SyncVisual;
    procedure AnimTimerTick(Sender: TObject);
    procedure ToastTimerTick(Sender: TObject);
    procedure HandlePaint(Sender: TObject; Canvas: TCanvas);
    procedure HandleMouseDown(Sender: TObject; Button: TMouseButton;
      Shift: TShiftState; X, Y: Single);
    procedure PlaceBottomCenter;
  public
    constructor Create(AOwner: TComponent); reintroduce;
    destructor Destroy; override;

    class function ComputeOverlayRectForWorkarea(const ATargetRect, AWork: TRectF;
      AScale: Single): TRectF; static;

    procedure SetEngineBadge(const AText: string);
    procedure ShowRecording;
    procedure ShowRecognizing(const AEngineBadge: string = '');
    procedure ShowSuccessToast(ACharCount: Integer);
    procedure ShowInfoToast(const AText: string);
    procedure ShowErrorToast(const AText: string);
    procedure HideOverlay;
    procedure UpdateAudio(ALevel: Single; AElapsedSec: Integer);

    property State: TVoiceFmxOverlayState read FState;
    property EngineBadge: string read FEngineBadge write FEngineBadge;
    property OnStopClick: TNotifyEvent read FOnStopClick write FOnStopClick;
    property OnCancelClick: TNotifyEvent read FOnCancelClick write FOnCancelClick;
  end;

implementation

const
  FMX_OVERLAY_W_DIP = 312.0;
  FMX_OVERLAY_H_DIP = 46.0;
  FMX_OVERLAY_BOTTOM_GAP_DIP = 44.0;
  FMX_OVERLAY_MARGIN_DIP = 12.0;

function WithAlpha(AColor: TAlphaColor; AAlpha: Byte): TAlphaColor;
var
  R: TAlphaColorRec;
begin
  R.Color := AColor;
  R.A := AAlpha;
  Result := R.Color;
end;

{ TDeepBaseFmxVoiceOverlay }

constructor TDeepBaseFmxVoiceOverlay.Create(AOwner: TComponent);
var
  I: Integer;
begin
  inherited CreateNew(AOwner);
  BorderStyle := TFmxFormBorderStyle.None;
  FormStyle := TFormStyle.StayOnTop;
  Position := TFormPosition.Designed;
  Transparency := True;
  ClientWidth := Round(FMX_OVERLAY_W_DIP);
  ClientHeight := Round(FMX_OVERLAY_H_DIP);
  FState := vfosHidden;
  FEngineBadge := '本地 · SenseVoice';
  for I := 0 to High(FBars) do
    FBars[I] := 0.16;

  FPaintBox := TPaintBox.Create(Self);
  FPaintBox.Parent := Self;
  FPaintBox.Align := TAlignLayout.Client;
  FPaintBox.OnPaint := HandlePaint;
  FPaintBox.OnMouseDown := HandleMouseDown;

  FAnimTimer := TTimer.Create(Self);
  FAnimTimer.Enabled := False;
  FAnimTimer.Interval := 40;
  FAnimTimer.OnTimer := AnimTimerTick;

  FToastTimer := TTimer.Create(Self);
  FToastTimer.Enabled := False;
  FToastTimer.Interval := 1800;
  FToastTimer.OnTimer := ToastTimerTick;

  THbTheme.Initialize;
  SyncVisual;
end;

destructor TDeepBaseFmxVoiceOverlay.Destroy;
begin
  FAnimTimer.Enabled := False;
  FToastTimer.Enabled := False;
  inherited Destroy;
end;

procedure TDeepBaseFmxVoiceOverlay.SyncVisual;
var
  LFlags: THbSystemVisualFlags;
begin
  LFlags := THbSystemVisualFlags.DefaultStandard(False, False);
  FVisual := HbDeriveVisual(THbTheme.CurrentId, THbTheme.Tokens, hdComfortable, LFlags, 96);
end;

class function TDeepBaseFmxVoiceOverlay.ComputeOverlayRectForWorkarea(
  const ATargetRect, AWork: TRectF; AScale: Single): TRectF;
var
  LS, LW, LH, LM, LGap, LX, LY: Single;
begin
  LS := Max(1.0, AScale);
  LW := FMX_OVERLAY_W_DIP * LS;
  LH := FMX_OVERLAY_H_DIP * LS;
  LM := FMX_OVERLAY_MARGIN_DIP * LS;
  LGap := FMX_OVERLAY_BOTTOM_GAP_DIP * LS;

  if (ATargetRect.Width > 0) and (ATargetRect.Height > 0) then
    LX := (ATargetRect.Left + ATargetRect.Right - LW) * 0.5
  else
    LX := (AWork.Left + AWork.Right - LW) * 0.5;
  LY := AWork.Bottom - LGap - LH;

  LX := EnsureRange(LX, AWork.Left + LM, Max(AWork.Left + LM, AWork.Right - LM - LW));
  LY := EnsureRange(LY, AWork.Top + LM, Max(AWork.Top + LM, AWork.Bottom - LM - LH));
  Result := RectF(LX, LY, LX + LW, LY + LH);
end;

procedure TDeepBaseFmxVoiceOverlay.PlaceBottomCenter;
var
  LWork, LBounds: TRectF;
begin
  LWork := RectF(Screen.WorkAreaRect.Left, Screen.WorkAreaRect.Top,
    Screen.WorkAreaRect.Right, Screen.WorkAreaRect.Bottom);
  LBounds := ComputeOverlayRectForWorkarea(RectF(0, 0, 0, 0), LWork, 1.0);
  SetBounds(Round(LBounds.Left), Round(LBounds.Top), Round(LBounds.Width), Round(LBounds.Height));
end;

procedure TDeepBaseFmxVoiceOverlay.SetEngineBadge(const AText: string);
begin
  if Trim(AText) <> '' then
    FEngineBadge := Trim(AText);
end;

procedure TDeepBaseFmxVoiceOverlay.ShowRecording;
var
  I: Integer;
begin
  SyncVisual;
  FToastTimer.Enabled := False;
  FState := vfosRecording;
  FMessage := '';
  FElapsedSec := 0;
  FLevel := 0;
  for I := 0 to High(FBars) do
    FBars[I] := 0.14;
  PlaceBottomCenter;
  Show;
  FAnimTimer.Enabled := True;
  FPaintBox.Repaint;
end;

procedure TDeepBaseFmxVoiceOverlay.ShowRecognizing(const AEngineBadge: string);
begin
  SyncVisual;
  FToastTimer.Enabled := False;
  FState := vfosRecognizing;
  if Trim(AEngineBadge) <> '' then
    FEngineBadge := Trim(AEngineBadge);
  if not Visible then
  begin
    PlaceBottomCenter;
    Show;
  end;
  FAnimTimer.Enabled := True;
  FPaintBox.Repaint;
end;

procedure TDeepBaseFmxVoiceOverlay.ShowSuccessToast(ACharCount: Integer);
begin
  SyncVisual;
  FAnimTimer.Enabled := False;
  FState := vfosToastSuccess;
  FMessage := Format('已输入 %d 字', [ACharCount]);
  if not Visible then
  begin
    PlaceBottomCenter;
    Show;
  end;
  FToastTimer.Interval := 1600;
  FToastTimer.Enabled := True;
  FPaintBox.Repaint;
end;

procedure TDeepBaseFmxVoiceOverlay.ShowInfoToast(const AText: string);
begin
  SyncVisual;
  FAnimTimer.Enabled := False;
  FState := vfosToastInfo;
  FMessage := AText;
  if not Visible then
  begin
    PlaceBottomCenter;
    Show;
  end;
  FToastTimer.Interval := 2400;
  FToastTimer.Enabled := True;
  FPaintBox.Repaint;
end;

procedure TDeepBaseFmxVoiceOverlay.ShowErrorToast(const AText: string);
begin
  SyncVisual;
  FAnimTimer.Enabled := False;
  FState := vfosToastError;
  FMessage := AText;
  if not Visible then
  begin
    PlaceBottomCenter;
    Show;
  end;
  FToastTimer.Interval := 2800;
  FToastTimer.Enabled := True;
  FPaintBox.Repaint;
end;

procedure TDeepBaseFmxVoiceOverlay.HideOverlay;
begin
  FAnimTimer.Enabled := False;
  FToastTimer.Enabled := False;
  FState := vfosHidden;
  Hide;
end;

procedure TDeepBaseFmxVoiceOverlay.UpdateAudio(ALevel: Single; AElapsedSec: Integer);
begin
  FLevel := EnsureRange(ALevel, 0.0, 1.0);
  FElapsedSec := Max(0, AElapsedSec);
end;

procedure TDeepBaseFmxVoiceOverlay.AnimTimerTick(Sender: TObject);
var
  I: Integer;
begin
  FPhase := FPhase + 0.14;
  if FState = vfosRecording then
  begin
    for I := 0 to 14 do
      FBars[I] := FBars[I + 1];
    FBars[15] := EnsureRange(0.10 + FLevel * 0.90, 0.10, 1.0);
  end;
  FPaintBox.Repaint;
end;

procedure TDeepBaseFmxVoiceOverlay.ToastTimerTick(Sender: TObject);
begin
  FToastTimer.Enabled := False;
  HideOverlay;
end;

procedure TDeepBaseFmxVoiceOverlay.HandleMouseDown(Sender: TObject;
  Button: TMouseButton; Shift: TShiftState; X, Y: Single);
var
  LPt: TPointF;
begin
  if (Button <> TMouseButton.mbLeft) or (FState <> vfosRecording) then
    Exit;
  LPt := PointF(X, Y);
  if (FStopRect.Width > 0) and FStopRect.Contains(LPt) and Assigned(FOnStopClick) then
    FOnStopClick(Self)
  else if (FCancelRect.Width > 0) and FCancelRect.Contains(LPt) and Assigned(FOnCancelClick) then
    FOnCancelClick(Self);
end;

procedure TDeepBaseFmxVoiceOverlay.HandlePaint(Sender: TObject; Canvas: TCanvas);
var
  LR: TRectF;
  LMidY, LRad, LWaveL, LWaveR, LStep, LBarW, LBarH, LBx, LPulse: Single;
  LTimeStr, LDisplayMsg: string;
  LDotColor: TAlphaColor;
  I: Integer;
begin
  LR := RectF(0.5, 0.5, FPaintBox.Width - 0.5, FPaintBox.Height - 0.5);
  LMidY := (LR.Top + LR.Bottom) * 0.5;
  LRad := LR.Height * 0.5;
  FStopRect := RectF(0, 0, 0, 0);
  FCancelRect := RectF(0, 0, 0, 0);

  Canvas.BeginScene;
  try
    Canvas.Clear(TAlphaColors.Null);
    Canvas.Fill.Kind := TBrushKind.Solid;
    Canvas.Fill.Color := FVisual.S1;
    Canvas.FillRect(LR, LRad, LRad, AllCorners, 1.0);
    Canvas.Stroke.Kind := TBrushKind.Solid;
    Canvas.Stroke.Color := WithAlpha(FVisual.OuterHairlineColor, 220);
    Canvas.Stroke.Thickness := 1.0;
    Canvas.DrawRect(LR, LRad, LRad, AllCorners, 1.0);

    Canvas.Font.Family := 'Microsoft YaHei UI';
    Canvas.Font.Size := 12.0;

    case FState of
      vfosRecording:
        begin
          LDotColor := TAlphaColor($FFEF4444);
          Canvas.Fill.Color := LDotColor;
          Canvas.FillEllipse(RectF(15, LMidY - 4.5, 24, LMidY + 4.5), 1.0);
          Canvas.Fill.Color := FVisual.Ink;
          Canvas.FillText(RectF(32, LR.Top, 92, LR.Bottom), '正在聆听', False, 1.0,
            [], TTextAlign.Leading, TTextAlign.Center);

          LWaveL := 94.0;
          LWaveR := LR.Right - 104.0;
          LStep := Max(3.0, (LWaveR - LWaveL) / 16.0);
          LBarW := Max(2.0, LStep * 0.52);
          Canvas.Fill.Color := FVisual.PrimaryFill;
          for I := 0 to 15 do
          begin
            LBarH := 3.5 + FBars[I] * 19.0;
            LBx := LWaveL + I * LStep;
            Canvas.FillRect(RectF(LBx, LMidY - LBarH * 0.5, LBx + LBarW, LMidY + LBarH * 0.5),
              LBarW * 0.5, LBarW * 0.5, AllCorners, 1.0);
          end;

          LTimeStr := Format('%d:%0.2d', [FElapsedSec div 60, FElapsedSec mod 60]);
          Canvas.Fill.Color := FVisual.InkMuted;
          Canvas.FillText(RectF(LR.Right - 104, LR.Top, LR.Right - 64, LR.Bottom),
            LTimeStr, False, 1.0, [], TTextAlign.Trailing, TTextAlign.Center);

          FStopRect := RectF(LR.Right - 58, LMidY - 12, LR.Right - 34, LMidY + 12);
          Canvas.Fill.Color := WithAlpha(TAlphaColor($FF10B981), 50);
          Canvas.FillEllipse(FStopRect, 1.0);
          Canvas.Fill.Color := TAlphaColor($FF10B981);
          Canvas.FillText(FStopRect, '✓', False, 1.0, [], TTextAlign.Center, TTextAlign.Center);

          FCancelRect := RectF(LR.Right - 31, LMidY - 12, LR.Right - 7, LMidY + 12);
          Canvas.Fill.Color := WithAlpha(FVisual.InkMuted, 40);
          Canvas.FillEllipse(FCancelRect, 1.0);
          Canvas.Fill.Color := FVisual.InkMuted;
          Canvas.FillText(FCancelRect, '×', False, 1.0, [], TTextAlign.Center, TTextAlign.Center);
        end;

      vfosRecognizing:
        begin
          for I := 0 to 2 do
          begin
            LPulse := 0.35 + 0.65 * Max(0.0, Sin(FPhase * 3.0 - I * 1.1));
            Canvas.Fill.Color := WithAlpha(FVisual.PrimaryFill, Round(90 + 165 * LPulse));
            Canvas.FillEllipse(RectF(15 + I * 10, LMidY - 3, 21 + I * 10, LMidY + 3), 1.0);
          end;
          Canvas.Fill.Color := FVisual.Ink;
          Canvas.FillText(RectF(50, LR.Top, LR.Right - 120, LR.Bottom), '正在离线识别...',
            False, 1.0, [], TTextAlign.Leading, TTextAlign.Center);
          Canvas.Fill.Color := FVisual.PrimaryFill;
          Canvas.Font.Size := 10.5;
          Canvas.FillText(RectF(LR.Right - 122, LR.Top, LR.Right - 14, LR.Bottom),
            FEngineBadge, False, 1.0, [], TTextAlign.Trailing, TTextAlign.Center);
        end;

      vfosToastSuccess, vfosToastInfo, vfosToastError:
        begin
          case FState of
            vfosToastSuccess: LDotColor := TAlphaColor($FF10B981);
            vfosToastError:   LDotColor := TAlphaColor($FFEF4444);
          else
            LDotColor := TAlphaColor($FFF59E0B);
          end;
          Canvas.Fill.Color := WithAlpha(LDotColor, 50);
          Canvas.FillEllipse(RectF(12, LMidY - 10, 32, LMidY + 10), 1.0);
          Canvas.Fill.Color := LDotColor;
          if FState = vfosToastSuccess then
            LDisplayMsg := '✓'
          else
            LDisplayMsg := '!';
          Canvas.FillText(RectF(12, LMidY - 10, 32, LMidY + 10), LDisplayMsg,
            False, 1.0, [], TTextAlign.Center, TTextAlign.Center);
          Canvas.Fill.Color := FVisual.Ink;
          Canvas.FillText(RectF(40, LR.Top, LR.Right - 14, LR.Bottom), FMessage,
            False, 1.0, [], TTextAlign.Leading, TTextAlign.Center);
        end;
    else
      ;
    end;
  finally
    Canvas.EndScene;
  end;
end;

end.
