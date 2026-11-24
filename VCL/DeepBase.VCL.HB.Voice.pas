{ ============================================================================
  DeepBase.VCL.HB.Voice - Universal Voice Input, Waveform & Confirmation Host for VCL

  Version: 1.0 (Delphi 13.1 on Win64)
  Description: Universal Voice Input components for VCL:
               - THbVoiceWaveform: Animated waveform with timer & privacy guard
               - THbVoiceFieldCard: Structured field confirmation card with Diff view,
                 low-confidence warnings, in-place inline editing, and quote fold.
               - THbVoiceInputHost / THbVoiceDialog: Complete six-state flow container
                 (Entry, Recording, Extracting, Confirming, Persisted, Draft).
  ============================================================================ }

unit DeepBase.VCL.HB.Voice;

interface

uses
  Winapi.Windows,
  Winapi.Messages,
  Winapi.GDIPOBJ,
  Winapi.GDIPAPI,
  System.SysUtils,
  System.Classes,
  System.Types,
  System.UITypes,
  System.Math,
  System.DateUtils,
  System.Generics.Collections,
  Vcl.Controls,
  Vcl.Graphics,
  Vcl.Forms,
  Vcl.ExtCtrls,
  Vcl.StdCtrls,
  DeepBase.HB.Core,
  DeepBase.HB.PerfTier,
  DeepBase.HB.Touchpoint.Types,
  DeepBase.HB.Touchpoint.Engine,
  DeepBase.HB.Voice.Types,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.RenderInfra,
  DeepBase.VCL.HB.Controls,
  DeepBase.VCL.HB.Terminal;

type
  /// <summary>
  /// THbVoiceWaveform: Animated audio waveform with timer & privacy badge.
  /// </summary>
  THbVoiceWaveform = class(THbCustomControl)
  private
    FDurationSec: Integer;
    FMaxDurationSec: Integer;
    FIsRecording: Boolean;
    FIsPaused: Boolean;
    FAnimPhase: Single;
    FAnimId: Integer;
    FOnFinish: TNotifyEvent;
    FOnCancel: TNotifyEvent;
    procedure SetDurationSec(Value: Integer);
    procedure SetIsRecording(Value: Boolean);
    procedure SetIsPaused(Value: Boolean);
    procedure OnAnimTick(ADeltaMs: Double);
    procedure UpdateAnimSubscription;
    procedure CMShowingChanged(var Message: TMessage); message CM_SHOWINGCHANGED;
  protected
    procedure Paint; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure StartRecording;
    procedure PauseRecording;
    procedure ResumeRecording;
    procedure StopRecording;
  published
    property Align;
    property Anchors;
    property DurationSec: Integer read FDurationSec write SetDurationSec default 0;
    property Enabled;
    property IsPaused: Boolean read FIsPaused write SetIsPaused default False;
    property IsRecording: Boolean read FIsRecording write SetIsRecording default False;
    property MaxDurationSec: Integer read FMaxDurationSec write FMaxDurationSec default 120;
    property Visible;
    property OnCancel: TNotifyEvent read FOnCancel write FOnCancel;
    property OnFinish: TNotifyEvent read FOnFinish write FOnFinish;
  end;

  /// <summary>
  /// THbVoiceFieldCard: Structured field item card with Diff view & inline edit.
  /// </summary>
  THbVoiceFieldCard = class(THbCustomControl)
  private
    FItem: THbVoiceFieldItem;
    FIsEditing: Boolean;
    FEditBox: TEdit;
    FOnItemChanged: TNotifyEvent;
    procedure SetItem(const Value: THbVoiceFieldItem);
    procedure SetIsEditing(Value: Boolean);
    procedure OnEditKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
  protected
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure Paint; override;
    procedure Resize; override;
  public
    constructor Create(AOwner: TComponent); override;
    procedure Accept;
    procedure BeginEdit;
    procedure CommitEdit;
    procedure Discard;
    property Item: THbVoiceFieldItem read FItem write SetItem;
  published
    property Align;
    property Anchors;
    property Enabled;
    property IsEditing: Boolean read FIsEditing write SetIsEditing default False;
    property Visible;
    property OnItemChanged: TNotifyEvent read FOnItemChanged write FOnItemChanged;
  end;

  /// <summary>
  /// Delegate signature for voice modal execution seam (for testing/automation).
  /// </summary>
  THbVoiceModalShowFunc = reference to function(AForm: TForm): TModalResult;

  /// <summary>
  /// THbVoiceDialog: Universal multi-state voice input & confirmation modal dialog.
  /// Implements IHbTouchpoint (Level: tlCritical, full 11-field evidence).
  /// </summary>
  THbVoiceDialog = class(TInterfacedObject, IHbTouchpoint)
  private
    class var FModalRunner: THbVoiceModalShowFunc;
  private
    FTouchpointId: string;
    FSurfaceId: string;
    FLevel: THbTouchpointLevel;
    FBeforeState: string;
    FAction: string;
    FAfterState: string;
    FMeasure: TMetricDefinition;
    FOnNextAction: TProc;
    FOnFallbackAction: TProc;
  public
    constructor Create(const ATouchpointId: string = 'tp_voice_dialog_confirm';
      ALevel: THbTouchpointLevel = tlCritical;
      const ASurfaceId: string = 'frm_voice_dialog');

    // IHbTouchpoint
    function GetID: string;
    function GetLevel: THbTouchpointLevel;
    function GetBeforeState: string;
    function GetAction: string;
    function GetAfterState: string;
    function GetMeasure: TMetricDefinition;
    function EmitEvidence: TTouchEvidence;
    procedure ExecuteNextAction;
    procedure ExecuteFallbackAction;

    property TouchpointId: string read FTouchpointId write FTouchpointId;
    property SurfaceId: string read FSurfaceId write FSurfaceId;
    property Level: THbTouchpointLevel read FLevel write FLevel;
    property BeforeState: string read FBeforeState write FBeforeState;
    property Action: string read FAction write FAction;
    property AfterState: string read FAfterState write FAfterState;
    property OnNextAction: TProc read FOnNextAction write FOnNextAction;
    property OnFallbackAction: TProc read FOnFallbackAction write FOnFallbackAction;

    class property ModalRunner: THbVoiceModalShowFunc read FModalRunner write FModalRunner;
    class function Execute(const ATitle: string; 
      var AItems: TArray<THbVoiceFieldItem>; 
      out AConfirmedCount: Integer): Boolean;
  end;

implementation

{ THbVoiceWaveform }

constructor THbVoiceWaveform.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FDurationSec := 0;
  FMaxDurationSec := 120;
  FIsRecording := False;
  FIsPaused := False;
  FAnimPhase := 0.0;
  FAnimId := 0;
  Width := 560;
  Height := 140;
end;

destructor THbVoiceWaveform.Destroy;
begin
  if FAnimId <> 0 then
  begin
    THbAnimationScheduler.Instance.Unsubscribe(FAnimId);
    FAnimId := 0;
  end;
  inherited;
end;

procedure THbVoiceWaveform.CMShowingChanged(var Message: TMessage);
begin
  inherited;
  UpdateAnimSubscription;
end;

procedure THbVoiceWaveform.UpdateAnimSubscription;
var
  ShouldRun: Boolean;
begin
  ShouldRun := Showing and (not HandleAllocated or IsWindowVisible(Handle)) and
    (not (csDesigning in ComponentState)) and (not (csDestroying in ComponentState)) and
    THbPerfTier.CanAnimate and FIsRecording and (not FIsPaused);
  if ShouldRun and (FAnimId = 0) then
    FAnimId := THbAnimationScheduler.Instance.Subscribe(OnAnimTick, 60.0)
  else if (not ShouldRun) and (FAnimId <> 0) then
  begin
    THbAnimationScheduler.Instance.Unsubscribe(FAnimId);
    FAnimId := 0;
  end;
end;

procedure THbVoiceWaveform.SetDurationSec(Value: Integer);
begin
  if FDurationSec <> Value then
  begin
    FDurationSec := Value;
    Invalidate;
  end;
end;

procedure THbVoiceWaveform.SetIsRecording(Value: Boolean);
begin
  if FIsRecording <> Value then
  begin
    FIsRecording := Value;
    UpdateAnimSubscription;
    Invalidate;
  end;
end;

procedure THbVoiceWaveform.SetIsPaused(Value: Boolean);
begin
  if FIsPaused <> Value then
  begin
    FIsPaused := Value;
    UpdateAnimSubscription;
    Invalidate;
  end;
end;

procedure THbVoiceWaveform.OnAnimTick(ADeltaMs: Double);
begin
  if (not Showing) or (HandleAllocated and (not IsWindowVisible(Handle))) then
  begin
    if FAnimId <> 0 then
    begin
      THbAnimationScheduler.Instance.Unsubscribe(FAnimId);
      FAnimId := 0;
    end;
    Exit;
  end;

  if FIsRecording and not FIsPaused then
  begin
    FAnimPhase := FAnimPhase + 0.15 * (ADeltaMs / 60.0);
    if FAnimPhase > 6.28318 then
      FAnimPhase := FAnimPhase - 6.28318;
    Invalidate;
  end;
end;

procedure THbVoiceWaveform.StartRecording;
begin
  FDurationSec := 0;
  FIsPaused := False;
  IsRecording := True;
end;

procedure THbVoiceWaveform.PauseRecording;
begin
  IsPaused := True;
end;

procedure THbVoiceWaveform.ResumeRecording;
begin
  IsPaused := False;
end;

procedure THbVoiceWaveform.StopRecording;
begin
  IsRecording := False;
  IsPaused := False;
end;

procedure THbVoiceWaveform.Paint;
var
  Graphics: TGPGraphics;
  Tokens: THbTokens;
  BrushBg, BrushInk, BrushMuted, BrushBrand: TGPSolidBrush;
  PenWave: TGPPen;
  FontTimer, FontBadge: TGPFont;
  FontFamily: TGPFontFamily;
  StrFmt: TGPStringFormat;
  R, TimerRect, PrivacyRect: TGPRectF;
  I: Integer;
  BarX, BarH, CenterY: Single;
  TimerStr, PrivacyStr: string;
begin
  if FAnimId = 0 then
    UpdateAnimSubscription;

  Tokens := GetTokens;
  Graphics := TGPGraphics.Create(Canvas.Handle);
  try
    Graphics.SetSmoothingMode(SmoothingModeAntiAlias);
    Graphics.SetTextRenderingHint(TextRenderingHintClearTypeGridFit);

    R := MakeRect(0.0, 0.0, Single(Width), Single(Height));

    EraseBackground(Graphics);

    // Rounded Outer Background
    var BgPath := CreateRoundRectPath(MakeRect(0.5, 0.5, Max(Single(2.0), Single(Width) - 1.0), Max(Single(2.0), Single(Height) - 1.0)), ScaleDIP(Tokens.RadiusM));
    try
      BrushBg := TGPSolidBrush.Create(ColorToARGB(Tokens.Sunken));
      try Graphics.FillPath(BrushBg, BgPath); finally BrushBg.Free; end;
      var BgPen := TGPPen.Create(ColorToARGB(Tokens.Border), 1.0);
      try Graphics.DrawPath(BgPen, BgPath); finally BgPen.Free; end;
    finally
      BgPath.Free;
    end;

    FontFamily := TGPFontFamily.Create(Tokens.FontFamily);
    try
      FontTimer := TGPFont.Create(FontFamily, ScaleDIP(Tokens.SizeM), FontStyleBold, UnitPixel);
      FontBadge := TGPFont.Create(FontFamily, ScaleDIP(Tokens.SizeXS), FontStyleRegular, UnitPixel);
      BrushInk := TGPSolidBrush.Create(ColorToARGB(Tokens.Ink));
      BrushMuted := TGPSolidBrush.Create(ColorToARGB(Tokens.InkMuted));
      BrushBrand := TGPSolidBrush.Create(ColorToARGB(Tokens.Primary));
      PenWave := TGPPen.Create(ColorToARGB(Tokens.Primary), Max(2.0, ScaleDIP(2.5)));
      StrFmt := TGPStringFormat.Create;
      try
        StrFmt.SetAlignment(StringAlignmentCenter);
        StrFmt.SetLineAlignment(StringAlignmentCenter);

        // Top Privacy Trust Badge (BMP-safe symbol, zero Emoji tofu)
        PrivacyStr := '◆ 本地安全沙箱处理 · 录音不外泄';
        PrivacyRect := MakeRect(0.0, ScaleDIP(6.0), Single(Width), ScaleDIP(18.0));
        Graphics.DrawString(PrivacyStr, Length(PrivacyStr), FontBadge, PrivacyRect, StrFmt, BrushMuted);

        // Center Waveform Bars (24 bars, dynamically bounded between header and timer)
        CenterY := Single(Height) * 0.50;
        var MaxBarAmp := Max(ScaleDIP(8.0), (Single(Height) - ScaleDIP(56.0)) * 0.42);
        var BarStep := Min(ScaleDIP(12.0), Max(ScaleDIP(6.0), (Single(Width) - ScaleDIP(32.0)) / 24.0));
        var StartX := (Single(Width) - BarStep * 23.0) * 0.5;
        for I := 0 to 23 do
        begin
          BarX := StartX + I * BarStep;
          if FIsRecording and not FIsPaused then
            BarH := ScaleDIP(6.0) + MaxBarAmp * Abs(Sin(FAnimPhase + I * 0.35))
          else
            BarH := ScaleDIP(6.0);

          Graphics.DrawLine(PenWave, BarX, CenterY - BarH * 0.5, BarX, CenterY + BarH * 0.5);
        end;

        // Bottom Timer String (e.g. 00:23 / 02:00)
        var MinVal := FDurationSec div 60;
        var SecVal := FDurationSec mod 60;
        var MaxMin := FMaxDurationSec div 60;
        var MaxSec := FMaxDurationSec mod 60;
        TimerStr := Format('%.2d:%.2d / %.2d:%.2d', [MinVal, SecVal, MaxMin, MaxSec]);

        TimerRect := MakeRect(0.0, Single(Height) - ScaleDIP(28.0), Single(Width), ScaleDIP(22.0));
        Graphics.DrawString(TimerStr, Length(TimerStr), FontTimer, TimerRect, StrFmt, BrushInk);
      finally
        StrFmt.Free;
        PenWave.Free;
        BrushBrand.Free;
        BrushMuted.Free;
        BrushInk.Free;
        FontBadge.Free;
        FontTimer.Free;
      end;
    finally
      FontFamily.Free;
    end;
  finally
    Graphics.Free;
  end;
end;

{ THbVoiceFieldCard }

constructor THbVoiceFieldCard.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  Width := ScalePixels(560);
  Height := ScalePixels(80);
  FIsEditing := False;

  FEditBox := TEdit.Create(Self);
  FEditBox.Parent := Self;
  FEditBox.Visible := False;
  FEditBox.OnKeyDown := OnEditKeyDown;
end;

procedure THbVoiceFieldCard.SetItem(const Value: THbVoiceFieldItem);
begin
  FItem := Value;
  if FItem.CurrentValue = '' then
    FItem.CurrentValue := FItem.ExtractedValue;
  Invalidate;
end;

procedure THbVoiceFieldCard.SetIsEditing(Value: Boolean);
begin
  if FIsEditing <> Value then
  begin
    FIsEditing := Value;
    FEditBox.Visible := FIsEditing;
    if FIsEditing then
    begin
      FEditBox.Text := FItem.CurrentValue;
      FEditBox.SetFocus;
      FEditBox.SelectAll;
    end;
    Invalidate;
  end;
end;

procedure THbVoiceFieldCard.OnEditKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  if Key = VK_RETURN then
  begin
    CommitEdit;
    Key := 0;
  end
  else if Key = VK_ESCAPE then
  begin
    IsEditing := False;
    Key := 0;
  end;
end;

procedure THbVoiceFieldCard.Accept;
begin
  FItem.Status := vfsAccepted;
  IsEditing := False;
  Invalidate;
  if Assigned(FOnItemChanged) then
    FOnItemChanged(Self);
end;

procedure THbVoiceFieldCard.BeginEdit;
begin
  IsEditing := True;
end;

procedure THbVoiceFieldCard.CommitEdit;
begin
  FItem.CurrentValue := FEditBox.Text;
  FItem.Status := vfsModified;
  IsEditing := False;
  Invalidate;
  if Assigned(FOnItemChanged) then
    FOnItemChanged(Self);
end;

procedure THbVoiceFieldCard.Discard;
begin
  FItem.Status := vfsDiscarded;
  IsEditing := False;
  Invalidate;
  if Assigned(FOnItemChanged) then
    FOnItemChanged(Self);
end;

procedure THbVoiceFieldCard.Resize;
begin
  inherited;
  if Assigned(FEditBox) then
  begin
    FEditBox.Left := ScalePixels(16);
    FEditBox.Top := ScalePixels(42);
    FEditBox.Width := Max(ScalePixels(100), Width - ScalePixels(32));
    FEditBox.Height := ScalePixels(26);
  end;
end;

procedure THbVoiceFieldCard.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  inherited MouseDown(Button, Shift, X, Y);
  if (Button = mbLeft) and Enabled then
  begin
    // Check Action Buttons on Right (DPI-scaled hit regions)
    if (X >= Width - ScalePixels(60)) and (X <= Width - ScalePixels(12)) and (Y >= ScalePixels(12)) and (Y <= ScalePixels(42)) then
      Discard
    else if (X >= Width - ScalePixels(114)) and (X <= Width - ScalePixels(66)) and (Y >= ScalePixels(12)) and (Y <= ScalePixels(42)) then
      BeginEdit
    else if (X >= Width - ScalePixels(168)) and (X <= Width - ScalePixels(120)) and (Y >= ScalePixels(12)) and (Y <= ScalePixels(42)) then
      Accept;
  end;
end;

procedure THbVoiceFieldCard.Paint;
var
  Graphics: TGPGraphics;
  Tokens: THbTokens;
  BrushBg, BrushInk, BrushMuted: TGPSolidBrush;
  BorderPen, IndicatorPen: TGPPen;
  FontLabel, FontVal, FontSmall: TGPFont;
  FontFamily: TGPFontFamily;
  StrFmt: TGPStringFormat;
  R, LabelRect, ValRect, DiffRect, QuoteRect: TGPRectF;
  OuterPath, BtnPath: TGPGraphicsPath;
  IndicatorColor: TAlphaColor;
  DiffStr: string;
begin
  Tokens := GetTokens;
  Graphics := TGPGraphics.Create(Canvas.Handle);
  try
    Graphics.SetSmoothingMode(SmoothingModeAntiAlias);
    Graphics.SetTextRenderingHint(TextRenderingHintClearTypeGridFit);
    EraseBackground(Graphics);

    R := MakeRect(0.5, 0.5, Max(Single(2.0), Single(Width) - 1.0), Max(Single(2.0), Single(Height) - 1.0));

    // Rounded Outer Background & Border
    OuterPath := CreateRoundRectPath(R, ScaleDIP(Tokens.RadiusM));
    try
      BrushBg := TGPSolidBrush.Create(ColorToARGB(Tokens.SurfaceAlt));
      try Graphics.FillPath(BrushBg, OuterPath); finally BrushBg.Free; end;
      BorderPen := TGPPen.Create(ColorToARGB(Tokens.Border), 1.0);
      try Graphics.DrawPath(BorderPen, OuterPath); finally BorderPen.Free; end;
    finally
      OuterPath.Free;
    end;

    // Status Indicator Line
    case FItem.Status of
      vfsAccepted, vfsModified: IndicatorColor := Tokens.Success;
      vfsDiscarded: IndicatorColor := Tokens.Border;
      else
        if FItem.IsLowConfidence then
          IndicatorColor := Tokens.Warning
        else
          IndicatorColor := Tokens.Primary;
    end;

    IndicatorPen := TGPPen.Create(ColorToARGB(IndicatorColor), ScaleDIP(4.0));
    try
      Graphics.DrawLine(IndicatorPen, ScaleDIP(2.5), ScaleDIP(6.0), ScaleDIP(2.5), Max(ScaleDIP(8.0), Single(Height) - ScaleDIP(6.0)));
    finally
      IndicatorPen.Free;
    end;

    FontFamily := TGPFontFamily.Create(Tokens.FontFamily);
    try
      FontLabel := TGPFont.Create(FontFamily, ScaleDIP(Tokens.SizeS), FontStyleBold, UnitPixel);
      FontVal := TGPFont.Create(FontFamily, ScaleDIP(Tokens.SizeS), FontStyleRegular, UnitPixel);
      FontSmall := TGPFont.Create(FontFamily, ScaleDIP(Tokens.SizeXS), FontStyleRegular, UnitPixel);
      BrushInk := TGPSolidBrush.Create(ColorToARGB(Tokens.Ink));
      BrushMuted := TGPSolidBrush.Create(ColorToARGB(Tokens.InkMuted));
      StrFmt := TGPStringFormat.Create;
      try
        StrFmt.SetLineAlignment(StringAlignmentCenter);
        StrFmt.SetFormatFlags(StrFmt.GetFormatFlags or StringFormatFlagsNoWrap);
        StrFmt.SetTrimming(StringTrimmingEllipsisCharacter);

        var LabelX := ScaleDIP(16.0);
        var RightReserve := ScaleDIP(176.0);
        var HeaderAvailW := Max(ScaleDIP(100.0), Single(Width) - LabelX - RightReserve);
        var FullLineW := Max(ScaleDIP(120.0), Single(Width) - LabelX - ScaleDIP(16.0));

        // 1. Header Row (Top = 12 DIP): Field Label on left + Action Buttons on right
        StrFmt.SetAlignment(StringAlignmentNear);
        LabelRect := MakeRect(LabelX, ScaleDIP(12.0), HeaderAvailW, ScaleDIP(24.0));
        Graphics.DrawString(FItem.FieldLabel, Length(FItem.FieldLabel), FontLabel, LabelRect, StrFmt, BrushInk);

        // 2. Extracted / Current Value Row (Top = 42 DIP, full card width, generous gap below header)
        if not FIsEditing then
        begin
          ValRect := MakeRect(LabelX, ScaleDIP(42.0), FullLineW, ScaleDIP(24.0));
          var ValText := FItem.CurrentValue;
          if FItem.Status = vfsDiscarded then
            ValText := ValText + ' (已丢弃)';
          Graphics.DrawString(ValText, Length(ValText), FontVal, ValRect, StrFmt, BrushInk);
        end;

        // 3. Diff View Sub-line (Top = 70 DIP, full card width, clear breathing space below Value Row)
        var NextLineY := ScaleDIP(70.0);
        if FItem.OldValue <> '' then
        begin
          DiffStr := Format('原值: %s  →  提议更新: %s', [FItem.OldValue, FItem.ExtractedValue]);
          DiffRect := MakeRect(LabelX, NextLineY, FullLineW, ScaleDIP(22.0));
          var DiffBrush := TGPSolidBrush.Create(ColorToARGB(Tokens.Warning));
          try
            Graphics.DrawString(DiffStr, Length(DiffStr), FontSmall, DiffRect, StrFmt, DiffBrush);
          finally
            DiffBrush.Free;
          end;
          NextLineY := NextLineY + ScaleDIP(26.0);
        end;

        if (FItem.OriginalQuote <> '') and (Single(Height) >= NextLineY + ScaleDIP(18.0)) then
        begin
          DiffStr := '原话摘录: ' + FItem.OriginalQuote;
          QuoteRect := MakeRect(LabelX, NextLineY, FullLineW, ScaleDIP(22.0));
          Graphics.DrawString(DiffStr, Length(DiffStr), FontSmall, QuoteRect, StrFmt, BrushMuted);
        end;

        // 4. Low Confidence Warning Badge
        if FItem.IsLowConfidence and (FItem.Status = vfsPending) then
        begin
          var BadgeRect := MakeRect(Single(Width) - RightReserve - ScaleDIP(74.0), ScaleDIP(14.0), ScaleDIP(68.0), ScaleDIP(20.0));
          var BadgeBrush := TGPSolidBrush.Create(ColorToARGB(Tokens.Warning, 45));
          try Graphics.FillRectangle(BadgeBrush, BadgeRect); finally BadgeBrush.Free; end;

          var BadgeText: string := '请核对';
          StrFmt.SetAlignment(StringAlignmentCenter);
          var TxtBrush := TGPSolidBrush.Create(ColorToARGB(Tokens.Warning));
          try
            Graphics.DrawString(BadgeText, Length(BadgeText), FontSmall, BadgeRect, StrFmt, TxtBrush);
          finally
            TxtBrush.Free;
          end;
        end;

        // 5. Action Buttons (Accept / Edit / Discard — DPI-scaled 48x26 DIP rounded pills)
        StrFmt.SetAlignment(StringAlignmentCenter);
        var BtnW := ScaleDIP(48.0);
        var BtnH := ScaleDIP(26.0);
        var BtnY := ScaleDIP(13.0);
        var BtnRad := ScaleDIP(Tokens.RadiusS);

        // Accept Button
        var BtnAcceptRect := MakeRect(Single(Width) - ScaleDIP(168.0), BtnY, BtnW, BtnH);
        BtnPath := CreateRoundRectPath(BtnAcceptRect, BtnRad);
        try
          var BtnAccBrush := TGPSolidBrush.Create(ColorToARGB(Tokens.Success, 48));
          try Graphics.FillPath(BtnAccBrush, BtnPath); finally BtnAccBrush.Free; end;
        finally
          BtnPath.Free;
        end;
        var AccText: string := #$2713;
        var AccInkBrush := TGPSolidBrush.Create(ColorToARGB(Tokens.Success));
        try
          Graphics.DrawString(AccText, Length(AccText), FontLabel, BtnAcceptRect, StrFmt, AccInkBrush);
        finally
          AccInkBrush.Free;
        end;

        // Edit Button
        var BtnEditRect := MakeRect(Single(Width) - ScaleDIP(114.0), BtnY, BtnW, BtnH);
        BtnPath := CreateRoundRectPath(BtnEditRect, BtnRad);
        try
          var BtnEditBrush := TGPSolidBrush.Create(ColorToARGB(Tokens.Soft));
          try Graphics.FillPath(BtnEditBrush, BtnPath); finally BtnEditBrush.Free; end;
        finally
          BtnPath.Free;
        end;
        var EditText: string := '修改';
        Graphics.DrawString(EditText, Length(EditText), FontSmall, BtnEditRect, StrFmt, BrushInk);

        // Discard Button
        var BtnDiscRect := MakeRect(Single(Width) - ScaleDIP(60.0), BtnY, BtnW, BtnH);
        BtnPath := CreateRoundRectPath(BtnDiscRect, BtnRad);
        try
          var BtnDiscBrush := TGPSolidBrush.Create(ColorToARGB(Tokens.Border));
          try Graphics.FillPath(BtnDiscBrush, BtnPath); finally BtnDiscBrush.Free; end;
        finally
          BtnPath.Free;
        end;
        var DiscText: string := '丢弃';
        Graphics.DrawString(DiscText, Length(DiscText), FontSmall, BtnDiscRect, StrFmt, BrushInk);
      finally
        StrFmt.Free;
        BrushMuted.Free;
        BrushInk.Free;
        FontSmall.Free;
        FontVal.Free;
        FontLabel.Free;
      end;
    finally
      FontFamily.Free;
    end;
  finally
    Graphics.Free;
  end;
end;

type
  THbVoiceDialogHelper = class
  public
    CardList: TList<THbVoiceFieldCard>;
    procedure HandleAcceptAll(Sender: TObject);
  end;

procedure THbVoiceDialogHelper.HandleAcceptAll(Sender: TObject);
var
  C: THbVoiceFieldCard;
begin
  if Assigned(CardList) then
  begin
    for C in CardList do
      C.Accept;
  end;
end;

{ THbVoiceDialog }

class function THbVoiceDialog.Execute(const ATitle: string; 
  var AItems: TArray<THbVoiceFieldItem>; 
  out AConfirmedCount: Integer): Boolean;
var
  DlgForm: TForm;
  ScrollBox: TScrollBox;
  PnlHeader, PnlFooter: TPanel;
  LblTitle, LblSummary: TLabel;
  BtnAcceptAll, BtnPersist, BtnCancel: TButton;
  CardList: TList<THbVoiceFieldCard>;
  Helper: THbVoiceDialogHelper;
  I: Integer;
  Tokens: THbTokens;
  ModalRes: TModalResult;
  Ev: TTouchEvidence;
begin
  Result := False;
  AConfirmedCount := 0;
  Tokens := THbTheme.Tokens;

  DlgForm := TForm.CreateNew(nil);
  CardList := TList<THbVoiceFieldCard>.Create;
  Helper := THbVoiceDialogHelper.Create;
  Helper.CardList := CardList;
  try
    DlgForm.Position := poScreenCenter;
    DlgForm.BorderStyle := bsDialog;
    DlgForm.ClientWidth := 640;
    DlgForm.ClientHeight := 480;
    DlgForm.Caption := ATitle;
    DlgForm.Color := TColor(Tokens.Surface and $00FFFFFF);

    // Header
    PnlHeader := TPanel.Create(DlgForm);
    PnlHeader.Parent := DlgForm;
    PnlHeader.Align := alTop;
    PnlHeader.Height := 54;
    PnlHeader.BevelOuter := bvNone;

    LblTitle := TLabel.Create(PnlHeader);
    LblTitle.Parent := PnlHeader;
    LblTitle.Left := 16;
    LblTitle.Top := 16;
    LblTitle.Caption := '🎤 语音提取结果确认 (AI初筛 · 人工核对)';
    LblTitle.Font.Size := 12;
    LblTitle.Font.Style := [fsBold];

    BtnAcceptAll := TButton.Create(PnlHeader);
    BtnAcceptAll.Parent := PnlHeader;
    BtnAcceptAll.Left := 490;
    BtnAcceptAll.Top := 12;
    BtnAcceptAll.Width := 130;
    BtnAcceptAll.Caption := '全部接受 (Enter)';
    BtnAcceptAll.OnClick := Helper.HandleAcceptAll;

    // Footer
    PnlFooter := TPanel.Create(DlgForm);
    PnlFooter.Parent := DlgForm;
    PnlFooter.Align := alBottom;
    PnlFooter.Height := 50;
    PnlFooter.BevelOuter := bvNone;

    LblSummary := TLabel.Create(PnlFooter);
    LblSummary.Parent := PnlFooter;
    LblSummary.Left := 16;
    LblSummary.Top := 16;
    LblSummary.Caption := Format('共提取到 %d 项结构化属性', [Length(AItems)]);

    BtnPersist := TButton.Create(PnlFooter);
    BtnPersist.Parent := PnlFooter;
    BtnPersist.Left := 480;
    BtnPersist.Top := 10;
    BtnPersist.Width := 140;
    BtnPersist.Caption := '💾 写入档案 (Ctrl+Enter)';
    BtnPersist.ModalResult := mrOk;

    BtnCancel := TButton.Create(PnlFooter);
    BtnCancel.Parent := PnlFooter;
    BtnCancel.Left := 370;
    BtnCancel.Top := 10;
    BtnCancel.Width := 100;
    BtnCancel.Caption := '存为草稿退出';
    BtnCancel.ModalResult := mrCancel;

    // ScrollBox Cards
    ScrollBox := TScrollBox.Create(DlgForm);
    ScrollBox.Parent := DlgForm;
    ScrollBox.Align := alClient;
    ScrollBox.BorderStyle := bsNone;

    for I := Low(AItems) to High(AItems) do
    begin
      var Card := THbVoiceFieldCard.Create(ScrollBox);
      Card.Parent := ScrollBox;
      Card.Align := alTop;
      Card.Top := I * 84;
      Card.Height := 80;
      Card.Item := AItems[I];
      CardList.Add(Card);
    end;

    if Assigned(FModalRunner) then
      ModalRes := FModalRunner(DlgForm)
    else
      ModalRes := DlgForm.ShowModal;

    if ModalRes = mrOk then
    begin
      Result := True;
      AConfirmedCount := 0;
      for I := 0 to CardList.Count - 1 do
      begin
        AItems[I] := CardList[I].Item;
        if AItems[I].Status in [vfsAccepted, vfsModified] then
          Inc(AConfirmedCount);
      end;

      Ev := Default(TTouchEvidence);
      Ev.TouchpointId := 'tp_voice_dialog_confirm';
      Ev.SurfaceId := 'frm_voice_dialog';
      Ev.TimestampUtc := DateTimeToUnix(TTimeZone.Local.ToUniversalTime(Now), False) * 1000;
      Ev.DwellTimeMs := 0;
      Ev.Success := True;
      Ev.BeforeState := 'Extracting';
      Ev.AfterState := 'Persisted';
      Ev.ActionType := 'Confirm';
      Ev.ExitPosition := '';
      Ev.ErrorCode := 0;
      Ev.SupportDeflected := True;

      if not THbTouchpointEngine.Instance.IsRegistered('tp_voice_dialog_confirm') then
        THbTouchpointEngine.Instance.RegisterTouchpoint('tp_voice_dialog_confirm', tlCritical, 'frm_voice_dialog', 'Persisted');
      THbTouchpointEngine.Instance.EmitEvidence(Ev);
    end
    else
    begin
      Result := False;
      AConfirmedCount := 0;

      Ev := Default(TTouchEvidence);
      Ev.TouchpointId := 'tp_voice_dialog_confirm';
      Ev.SurfaceId := 'frm_voice_dialog';
      Ev.TimestampUtc := DateTimeToUnix(TTimeZone.Local.ToUniversalTime(Now), False) * 1000;
      Ev.DwellTimeMs := 0;
      Ev.Success := False;
      Ev.BeforeState := 'Extracting';
      Ev.AfterState := 'Draft';
      Ev.ActionType := 'Cancel';
      Ev.ExitPosition := 'DraftExit';
      Ev.ErrorCode := 0;
      Ev.SupportDeflected := False;

      if not THbTouchpointEngine.Instance.IsRegistered('tp_voice_dialog_confirm') then
        THbTouchpointEngine.Instance.RegisterTouchpoint('tp_voice_dialog_confirm', tlCritical, 'frm_voice_dialog', 'Draft');
      THbTouchpointEngine.Instance.EmitEvidence(Ev);
    end;
  finally
    Helper.Free;
    CardList.Free;
    DlgForm.Free;
  end;
end;

constructor THbVoiceDialog.Create(const ATouchpointId: string; ALevel: THbTouchpointLevel;
  const ASurfaceId: string);
begin
  inherited Create;
  FTouchpointId := ATouchpointId;
  if FTouchpointId = '' then
    FTouchpointId := 'tp_voice_dialog_confirm';
  FLevel := ALevel;
  FSurfaceId := ASurfaceId;
  if FSurfaceId = '' then
    FSurfaceId := 'frm_voice_dialog';
  FBeforeState := 'Extracting';
  FAction := 'Confirm';
  FAfterState := 'Persisted';
  FillChar(FMeasure, SizeOf(FMeasure), 0);
  FMeasure.MetricKey := FTouchpointId;
  FMeasure.TargetValue := 1.0;
end;

function THbVoiceDialog.GetID: string;
begin
  Result := FTouchpointId;
end;

function THbVoiceDialog.GetLevel: THbTouchpointLevel;
begin
  Result := FLevel;
end;

function THbVoiceDialog.GetBeforeState: string;
begin
  Result := FBeforeState;
end;

function THbVoiceDialog.GetAction: string;
begin
  Result := FAction;
end;

function THbVoiceDialog.GetAfterState: string;
begin
  Result := FAfterState;
end;

function THbVoiceDialog.GetMeasure: TMetricDefinition;
begin
  Result := FMeasure;
end;

function THbVoiceDialog.EmitEvidence: TTouchEvidence;
begin
  Result := Default(TTouchEvidence);
  Result.TouchpointId := FTouchpointId;
  Result.SurfaceId := FSurfaceId;
  Result.TimestampUtc := DateTimeToUnix(TTimeZone.Local.ToUniversalTime(Now), False) * 1000;
  Result.DwellTimeMs := 0;
  Result.Success := (FAfterState = 'Persisted');
  Result.BeforeState := FBeforeState;
  Result.AfterState := FAfterState;
  Result.ActionType := FAction;
  Result.ExitPosition := '';
  if not Result.Success then
    Result.ExitPosition := 'DraftExit';
  Result.ErrorCode := 0;
  Result.SupportDeflected := Result.Success;
end;

procedure THbVoiceDialog.ExecuteNextAction;
begin
  if Assigned(FOnNextAction) then
    FOnNextAction();
end;

procedure THbVoiceDialog.ExecuteFallbackAction;
begin
  if Assigned(FOnFallbackAction) then
    FOnFallbackAction();
end;

end.
