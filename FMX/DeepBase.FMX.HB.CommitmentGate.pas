{ 1. 复用检查：现有最近邻是 DeepBase/VCL/DeepBase.VCL.HB.CommitmentGate.pas:THbRiskConfirmBar 与 DeepBase/Core/DeepBase.HB.Semantics.Types.pas:EvaluateCommitmentGate（实际读取）。
  2. 不复用理由：VCL 版本依赖 Winapi.GDIPOBJ / Vcl.Forms / THbEdit，无法跨平台用于 FMX；纯 RTL 函数不含风险分级可视化与理由输入框交互。
  3. 落位：DeepBase/FMX/ 既有 Layout 条目（同级 DeepBase.FMX.HB.Gate.pas / Dialogs.pas）。 }

unit DeepBase.FMX.HB.CommitmentGate;

interface

uses
  System.SysUtils,
  System.Classes,
  System.Types,
  System.UITypes,
  System.Math,
  System.DateUtils,
  FMX.Types,
  FMX.Controls,
  FMX.Graphics,
  FMX.Edit,
  FMX.Forms,
  DeepBase.EHAI.Types,
  DeepBase.Gate.Verdict,
  DeepBase.HB.Core,
  DeepBase.HB.Semantics.Types,
  DeepBase.FMX.HB.Theme,
  DeepBase.FMX.HB.Controls,
  DeepBase.FMX.HB.Controls.Primitives;

type
  THbFmxRiskConfirmBar = class;

  THbFmxCommitmentContextResolver = reference to procedure(
    out ASessionId: string; out ARevision: Int64;
    out AObservableHash: string; out AMinRequestGen: Int64);

  THbFmxCommitmentVerdictEvent = procedure(Sender: TObject;
    const AVerdict: TGateVerdict; const AReasonText: string) of object;

  THbFmxCommitmentModalRunner = reference to function(AForm: TForm;
    ABar: THbFmxRiskConfirmBar): TModalResult;

  /// <summary>
  /// Embeddable FMX risk-tiered confirmation bar consuming THbRiskLevel,
  /// THbConfirmRequirement, THbValidityGuard, and fail-closed TGateVerdict.
  /// High/Critical risk forces non-empty reason, blocks bare Enter/Space confirm,
  /// and never defaults focus to Confirm.
  /// </summary>
  THbFmxRiskConfirmBar = class(THbFmxControl)
  private
    FRequest: THbCommitmentRequest;
    FHasLiveContext: Boolean;
    FLiveSessionId: string;
    FLiveRevision: Int64;
    FLiveObservableHash: string;
    FLiveMinRequestGen: Int64;
    FContextResolver: THbFmxCommitmentContextResolver;
    FUtcNowProvider: TFunc<TEhaiUtc>;
    FLastVerdict: TGateVerdict;
    FInlineFeedbackText: string;
    FOnVerdict: THbFmxCommitmentVerdictEvent;

    FReasonEdit: TEdit;
    FBtnCancel: THbButton;
    FBtnConfirm: THbButton;

    FPadDip: Single;
    FHeaderDip: Single;
    FBadgeHDip: Single;
    FReasonLabelDip: Single;
    FReasonEditDip: Single;
    FFeedbackDip: Single;
    FFooterDip: Single;
    FBtnHDip: Single;
    FBtnWDip: Single;
    FGapDip: Single;

    procedure HandleConfirmClick(Sender: TObject);
    procedure HandleCancelClick(Sender: TObject);
    procedure LayoutChildren;
    procedure ResolveLiveContext(out ASessionId: string; out ARevision: Int64;
      out AObservableHash: string; out AMinRequestGen: Int64);
    function ResolveNowUtc: TEhaiUtc;
    function RiskAccentColor(const Tokens: THbTokens): TAlphaColor;
    function FormatFeedbackMessage(const AVerdict: TGateVerdict): string;
    procedure SyncControlsFromRequest;
  protected
    procedure Resize; override;
    procedure DrawHbControl(const Canvas: TCanvas; const ARect: TRectF;
      const Tokens: THbTokens); override;
    procedure KeyDown(var Key: Word; var KeyChar: WideChar;
      Shift: TShiftState); override;
  public
    constructor Create(AOwner: TComponent); override;

    procedure Configure(const ARequest: THbCommitmentRequest);
    procedure SetLiveContext(const ASessionId: string; ARevision: Int64;
      const AObservableHash: string; AMinRequestGen: Int64 = 1);
    function EvaluateSubmission(AUserConfirmed,
      ATriggeredByBareHotkey: Boolean): TGateVerdict;

    function SimulateConfirmClick(const AReasonOverride: string = ''): TGateVerdict;
    function SimulateBareHotkeyConfirm(AKey: Word = vkReturn): TGateVerdict;
    function SimulateCancelClick: TGateVerdict;

    function IsReasonInputVisible: Boolean;
    function IsBareHotkeyBlocked: Boolean;
    function DesiredHeightDip: Single;
    function CurrentReasonText: string;
    function ReasonPromptText: string;

    property Request: THbCommitmentRequest read FRequest;
    property LastVerdict: TGateVerdict read FLastVerdict;
    property InlineFeedbackText: string read FInlineFeedbackText;
    property ConfirmButton: THbButton read FBtnConfirm;
    property CancelButton: THbButton read FBtnCancel;
    property ReasonEdit: TEdit read FReasonEdit;
    property ContextResolver: THbFmxCommitmentContextResolver
      read FContextResolver write FContextResolver;
    property UtcNowProvider: TFunc<TEhaiUtc>
      read FUtcNowProvider write FUtcNowProvider;
  published
    property Align;
    property Anchors;
    property Enabled;
    property TabOrder;
    property TabStop;
    property Visible;
    property OnVerdict: THbFmxCommitmentVerdictEvent
      read FOnVerdict write FOnVerdict;
  end;

  THbRiskConfirmBar = THbFmxRiskConfirmBar;

function ExecuteHbFmxCommitmentDialog(const ARequest: THbCommitmentRequest;
  const AContextResolver: THbFmxCommitmentContextResolver;
  out AReasonText: string;
  const AUtcNowProvider: TFunc<TEhaiUtc> = nil;
  const AModalRunner: THbFmxCommitmentModalRunner = nil): TGateVerdict;

implementation

function CurrentUtcSnapshot: TEhaiUtc;
begin
  Result := TEhaiUtc.CaptureSystemUtcNow;
end;

{ THbFmxRiskConfirmBar }

constructor THbFmxRiskConfirmBar.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FRequest := Default(THbCommitmentRequest);
  FHasLiveContext := False;
  FLastVerdict := TGateVerdict.Rejected('COMMITMENT_NOT_EVALUATED');
  FInlineFeedbackText := '';
  FPadDip := 14.0;
  FHeaderDip := 32.0;
  FBadgeHDip := 22.0;
  FReasonLabelDip := 20.0;
  FReasonEditDip := 30.0;
  FFeedbackDip := 22.0;
  FFooterDip := 40.0;
  FBtnHDip := 30.0;
  FBtnWDip := 96.0;
  FGapDip := 8.0;
  CanFocus := True;
  TabStop := True;
  Cursor := crHandPoint;

  FReasonEdit := TEdit.Create(Self);
  FReasonEdit.Parent := Self;
  FReasonEdit.Stored := False;
  FReasonEdit.TextPrompt := '请填写执行该高风险操作的理由…';
  FReasonEdit.Visible := False;
  FReasonEdit.TabOrder := 0;

  FBtnCancel := THbButton.Create(Self);
  FBtnCancel.Parent := Self;
  FBtnCancel.Stored := False;
  FBtnCancel.Kind := bkGhost;
  FBtnCancel.Caption := '取消';
  FBtnCancel.TabOrder := 1;
  FBtnCancel.OnClick := HandleCancelClick;

  FBtnConfirm := THbButton.Create(Self);
  FBtnConfirm.Parent := Self;
  FBtnConfirm.Stored := False;
  FBtnConfirm.Kind := bkPrimary;
  FBtnConfirm.Caption := '确认';
  FBtnConfirm.TabOrder := 2;
  FBtnConfirm.OnClick := HandleConfirmClick;

  Width := 560;
  Height := 160;
  SyncControlsFromRequest;
end;

procedure THbFmxRiskConfirmBar.Configure(const ARequest: THbCommitmentRequest);
begin
  FRequest := ARequest;
  FInlineFeedbackText := '';
  FLastVerdict := TGateVerdict.Rejected('COMMITMENT_NOT_EVALUATED');
  if FReasonEdit <> nil then
    FReasonEdit.Text := '';
  SyncControlsFromRequest;
  Repaint;
end;

procedure THbFmxRiskConfirmBar.SetLiveContext(const ASessionId: string;
  ARevision: Int64; const AObservableHash: string; AMinRequestGen: Int64);
begin
  FHasLiveContext := True;
  FLiveSessionId := ASessionId;
  FLiveRevision := ARevision;
  FLiveObservableHash := AObservableHash;
  FLiveMinRequestGen := AMinRequestGen;
end;

procedure THbFmxRiskConfirmBar.ResolveLiveContext(out ASessionId: string;
  out ARevision: Int64; out AObservableHash: string; out AMinRequestGen: Int64);
begin
  if Assigned(FContextResolver) then
    FContextResolver(ASessionId, ARevision, AObservableHash, AMinRequestGen)
  else if FHasLiveContext then
  begin
    ASessionId := FLiveSessionId;
    ARevision := FLiveRevision;
    AObservableHash := FLiveObservableHash;
    AMinRequestGen := FLiveMinRequestGen;
  end
  else
  begin
    ASessionId := '';
    ARevision := -1;
    AObservableHash := '';
    AMinRequestGen := 1;
  end;
end;

function THbFmxRiskConfirmBar.ResolveNowUtc: TEhaiUtc;
begin
  if Assigned(FUtcNowProvider) then
    Result := FUtcNowProvider()
  else
    Result := CurrentUtcSnapshot;
end;

function THbFmxRiskConfirmBar.IsReasonInputVisible: Boolean;
begin
  Result := HbRequiresReason(FRequest.RiskLevel, FRequest.ConfirmRequirement);
end;

function THbFmxRiskConfirmBar.IsBareHotkeyBlocked: Boolean;
begin
  Result := HbForbidsBareHotkey(FRequest.RiskLevel, FRequest.ConfirmRequirement);
end;

function THbFmxRiskConfirmBar.CurrentReasonText: string;
begin
  if FReasonEdit <> nil then
    Result := FReasonEdit.Text
  else
    Result := '';
end;

function THbFmxRiskConfirmBar.ReasonPromptText: string;
begin
  if FRequest.MinReasonLength > 1 then
    Result := Format('须填写至少 %d 字的理由方可放行：', [FRequest.MinReasonLength])
  else
    Result := '须填写非空理由方可放行：';
end;

function THbFmxRiskConfirmBar.DesiredHeightDip: Single;
begin
  Result := FPadDip * 2.0 + FHeaderDip + FBadgeHDip + FGapDip + FFooterDip;
  if FRequest.Summary <> '' then
    Result := Result + 22.0;
  if FRequest.BoundaryNotice <> '' then
    Result := Result + 20.0;
  if IsReasonInputVisible then
    Result := Result + FReasonLabelDip + FReasonEditDip + FGapDip;
  if FInlineFeedbackText <> '' then
    Result := Result + FFeedbackDip;
end;

procedure THbFmxRiskConfirmBar.SyncControlsFromRequest;
var
  LConfirmCap, LCancelCap: string;
begin
  LConfirmCap := Trim(FRequest.ConfirmButtonCaption);
  if LConfirmCap = '' then
  begin
    if FRequest.RiskLevel in [hrlHigh, hrlCritical] then
      LConfirmCap := '确认执行'
    else
      LConfirmCap := '确认';
  end;
  LCancelCap := Trim(FRequest.CancelButtonCaption);
  if LCancelCap = '' then
    LCancelCap := '取消';

  FBtnConfirm.Caption := LConfirmCap;
  if FRequest.RiskLevel in [hrlHigh, hrlCritical] then
    FBtnConfirm.Kind := bkDanger
  else
    FBtnConfirm.Kind := bkPrimary;
  FBtnCancel.Caption := LCancelCap;
  FReasonEdit.Visible := IsReasonInputVisible;
  FReasonEdit.Enabled := Enabled;
  // Never default focus to Confirm on High / Critical commitments
  if IsReasonInputVisible then
  begin
    FReasonEdit.TabOrder := 0;
    FBtnCancel.TabOrder := 1;
    FBtnConfirm.TabOrder := 2;
  end
  else
  begin
    FBtnCancel.TabOrder := 0;
    FBtnConfirm.TabOrder := 1;
  end;
  LayoutChildren;
end;

procedure THbFmxRiskConfirmBar.LayoutChildren;
var
  LBottomY, LRightX, LReasonY: Single;
begin
  if (FBtnCancel = nil) or (FBtnConfirm = nil) or (FReasonEdit = nil) then
    Exit;
  LBottomY := Max(FPadDip, Height - FPadDip - FBtnHDip);
  LRightX := Width - FPadDip;
  FBtnConfirm.SetBounds(LRightX - FBtnWDip, LBottomY, FBtnWDip, FBtnHDip);
  FBtnCancel.SetBounds(FBtnConfirm.Position.X - FGapDip - FBtnWDip, LBottomY,
    FBtnWDip, FBtnHDip);

  LReasonY := LBottomY - FGapDip - FReasonEditDip;
  if FInlineFeedbackText <> '' then
    LReasonY := LReasonY - FFeedbackDip;
  FReasonEdit.SetBounds(FPadDip, Max(FPadDip + FHeaderDip, LReasonY),
    Max(120.0, Width - FPadDip * 2.0), FReasonEditDip);
end;

procedure THbFmxRiskConfirmBar.Resize;
begin
  inherited Resize;
  LayoutChildren;
end;

function THbFmxRiskConfirmBar.FormatFeedbackMessage(
  const AVerdict: TGateVerdict): string;
begin
  if AVerdict.IsApproved then
    Exit('已通过风险门禁核验。');
  if AVerdict.Reason = 'COMMITMENT_REASON_REQUIRED' then
    Result := '必须填写有效的确认理由后才能执行。'
  else if AVerdict.Reason = 'COMMITMENT_BARE_HOTKEY_FORBIDDEN' then
    Result := '高风险操作已屏蔽裸回车/空格快捷键，请点击确认按钮。'
  else if AVerdict.Reason = 'VALIDITY_OBSERVABLE_HASH_MISMATCH' then
    Result := '当前页面状态快照已变更，确认请求已失效，请重新核对。'
  else if AVerdict.Reason = 'VALIDITY_EXPIRED' then
    Result := '确认请求已过期，请刷新后重试。'
  else if AVerdict.Reason = 'VALIDITY_REVISION_STALE' then
    Result := '版本基线已更新，当前确认已拦截。'
  else if AVerdict.Reason = 'COMMITMENT_CANCELLED' then
    Result := '已取消本次操作。'
  else
    Result := '操作被门禁拦截：' + AVerdict.Reason;
end;

function THbFmxRiskConfirmBar.EvaluateSubmission(AUserConfirmed,
  ATriggeredByBareHotkey: Boolean): TGateVerdict;
var
  LSub: THbCommitmentSubmission;
begin
  LSub := Default(THbCommitmentSubmission);
  LSub.UserConfirmed := AUserConfirmed;
  LSub.TriggeredByBareHotkey := ATriggeredByBareHotkey;
  LSub.ReasonText := CurrentReasonText;
  ResolveLiveContext(LSub.CurrentSessionId, LSub.CurrentRevision,
    LSub.CurrentObservableHash, LSub.MinRequestGen);
  LSub.EvaluatedAtUtc := ResolveNowUtc;

  Result := EvaluateCommitmentGate(FRequest, LSub);
  FLastVerdict := Result;
  FInlineFeedbackText := FormatFeedbackMessage(Result);
  LayoutChildren;
  if Assigned(FOnVerdict) then
    FOnVerdict(Self, Result, CurrentReasonText);
  Repaint;
end;

function THbFmxRiskConfirmBar.SimulateConfirmClick(
  const AReasonOverride: string): TGateVerdict;
begin
  if (AReasonOverride <> '') and (FReasonEdit <> nil) then
    FReasonEdit.Text := AReasonOverride;
  Result := EvaluateSubmission(True, False);
end;

function THbFmxRiskConfirmBar.SimulateBareHotkeyConfirm(
  AKey: Word): TGateVerdict;
begin
  Result := EvaluateSubmission(True, (AKey = vkReturn) or (AKey = vkSpace));
end;

function THbFmxRiskConfirmBar.SimulateCancelClick: TGateVerdict;
begin
  Result := EvaluateSubmission(False, False);
end;

procedure THbFmxRiskConfirmBar.HandleConfirmClick(Sender: TObject);
begin
  EvaluateSubmission(True, False);
end;

procedure THbFmxRiskConfirmBar.HandleCancelClick(Sender: TObject);
begin
  EvaluateSubmission(False, False);
end;

procedure THbFmxRiskConfirmBar.KeyDown(var Key: Word; var KeyChar: WideChar;
  Shift: TShiftState);
begin
  if not Enabled then
  begin
    inherited;
    Exit;
  end;
  if Key = vkEscape then
  begin
    EvaluateSubmission(False, False);
    Key := 0;
  end
  else if (Key = vkReturn) or (Key = vkSpace) then
  begin
    if (Shift = []) then
    begin
      EvaluateSubmission(True, True);
      Key := 0;
    end;
  end
  else
    inherited;
end;

function THbFmxRiskConfirmBar.RiskAccentColor(
  const Tokens: THbTokens): TAlphaColor;
begin
  case FRequest.RiskLevel of
    hrlLow:      Result := Tokens.Info;
    hrlMedium:   Result := Tokens.Warning;
    hrlHigh:     Result := Tokens.Danger;
    hrlCritical: Result := Tokens.Danger;
  else
    Result := Tokens.Warning;
  end;
end;

procedure THbFmxRiskConfirmBar.DrawHbControl(const Canvas: TCanvas;
  const ARect: TRectF; const Tokens: THbTokens);
var
  LAccent, LBadgeBg: TAlphaColor;
  LState: THbControlState;
  LY: Single;
  LBadgeR: TRectF;
  LRiskLabel: string;
begin
  LState := GetEffectiveState;
  LAccent := RiskAccentColor(Tokens);
  LBadgeBg := HbScaleAlpha(LAccent, 0.14);
  Canvas.Font.Family := Tokens.FontFamily;

  Canvas.Fill.Kind := TBrushKind.Solid;
  Canvas.Fill.Color := Tokens.Surface;
  Canvas.FillRect(ARect, Tokens.RadiusM, Tokens.RadiusM, AllCorners, 1.0);
  Canvas.Stroke.Kind := TBrushKind.Solid;
  if LState = stFocused then
  begin
    Canvas.Stroke.Color := Tokens.FocusRing;
    Canvas.Stroke.Thickness := 2.0;
  end
  else
  begin
    Canvas.Stroke.Color := LAccent;
    Canvas.Stroke.Thickness := 1.5;
  end;
  Canvas.DrawRect(ARect, Tokens.RadiusM, Tokens.RadiusM, AllCorners, 1.0);

  // Left accent bar
  Canvas.Fill.Color := LAccent;
  Canvas.FillRect(RectF(ARect.Left + 4, ARect.Top + 10, ARect.Left + 8,
    ARect.Bottom - 10), 2, 2, AllCorners, 1.0);

  // Risk badge + Title
  LY := ARect.Top + FPadDip;
  LRiskLabel := HbRiskLevelToLabel(FRequest.RiskLevel);
  LBadgeR := RectF(ARect.Left + FPadDip + 4, LY, ARect.Left + FPadDip + 76,
    LY + FBadgeHDip);
  Canvas.Fill.Color := LBadgeBg;
  Canvas.FillRect(LBadgeR, 6, 6, AllCorners, 1.0);
  Canvas.Stroke.Color := LAccent;
  Canvas.Stroke.Thickness := 1.0;
  Canvas.DrawRect(LBadgeR, 6, 6, AllCorners, 1.0);
  Canvas.Fill.Color := LAccent;
  Canvas.Font.Size := 11.0;
  Canvas.Font.Style := [TFontStyle.fsBold];
  Canvas.FillText(LBadgeR, LRiskLabel, False, 1.0, [],
    TTextAlign.Center, TTextAlign.Center);

  Canvas.Fill.Color := Tokens.Ink;
  Canvas.Font.Size := 13.5;
  Canvas.Font.Style := [TFontStyle.fsBold];
  Canvas.FillText(RectF(LBadgeR.Right + 10, LY - 2, ARect.Right - FPadDip,
    LY + FBadgeHDip + 2), FRequest.Title, False, 1.0, [],
    TTextAlign.Leading, TTextAlign.Center);
  LY := LY + FBadgeHDip + 8.0;

  if FRequest.Summary <> '' then
  begin
    Canvas.Fill.Color := Tokens.InkMuted;
    Canvas.Font.Size := 11.5;
    Canvas.Font.Style := [];
    Canvas.FillText(RectF(ARect.Left + FPadDip + 4, LY, ARect.Right - FPadDip,
      LY + 20), FRequest.Summary, False, 1.0, [],
      TTextAlign.Leading, TTextAlign.Center);
    LY := LY + 22.0;
  end;

  if FRequest.BoundaryNotice <> '' then
  begin
    Canvas.Fill.Color := Tokens.Warning;
    Canvas.Font.Size := 11.0;
    Canvas.Font.Style := [TFontStyle.fsBold];
    Canvas.FillText(RectF(ARect.Left + FPadDip + 4, LY, ARect.Right - FPadDip,
      LY + 18), FRequest.BoundaryNotice, False, 1.0, [],
      TTextAlign.Leading, TTextAlign.Center);
  end;

  if IsReasonInputVisible and (FReasonEdit <> nil) then
  begin
    Canvas.Fill.Color := Tokens.Ink;
    Canvas.Font.Size := 11.0;
    Canvas.Font.Style := [TFontStyle.fsBold];
    Canvas.FillText(RectF(ARect.Left + FPadDip + 4,
      FReasonEdit.Position.Y - FReasonLabelDip,
      ARect.Right - FPadDip, FReasonEdit.Position.Y - 2),
      ReasonPromptText, False, 1.0, [], TTextAlign.Leading, TTextAlign.Center);
  end;

  if FInlineFeedbackText <> '' then
  begin
    if FLastVerdict.IsApproved then
      Canvas.Fill.Color := Tokens.Success
    else
      Canvas.Fill.Color := Tokens.Danger;
    Canvas.Font.Size := 11.0;
    Canvas.Font.Style := [];
    Canvas.FillText(RectF(ARect.Left + FPadDip + 4,
      FBtnCancel.Position.Y - FFeedbackDip - 2,
      ARect.Right - FPadDip, FBtnCancel.Position.Y - 2),
      FInlineFeedbackText, False, 1.0, [], TTextAlign.Leading, TTextAlign.Center);
  end;
end;

type
  TFmxCommitmentDialogBridge = class(TComponent)
  private
    FForm: TForm;
    FBar: THbFmxRiskConfirmBar;
    procedure HandleVerdict(Sender: TObject; const AVerdict: TGateVerdict;
      const AReasonText: string);
    procedure HandleKeyDown(Sender: TObject; var Key: Word;
      var KeyChar: WideChar; Shift: TShiftState);
  end;

procedure TFmxCommitmentDialogBridge.HandleVerdict(Sender: TObject;
  const AVerdict: TGateVerdict; const AReasonText: string);
begin
  if FForm = nil then
    Exit;
  if AVerdict.IsApproved then
    FForm.ModalResult := mrOk
  else if AVerdict.Reason = 'COMMITMENT_CANCELLED' then
    FForm.ModalResult := mrCancel;
end;

procedure TFmxCommitmentDialogBridge.HandleKeyDown(Sender: TObject;
  var Key: Word; var KeyChar: WideChar; Shift: TShiftState);
var
  LKey: Word;
  LInReasonEdit: Boolean;
begin
  if (FForm = nil) or (FBar = nil) then
    Exit;
  if Key = vkEscape then
  begin
    Key := 0;
    FBar.SimulateCancelClick;
  end
  else if FBar.IsBareHotkeyBlocked then
  begin
    LInReasonEdit := Assigned(FBar.ReasonEdit) and (FForm.Focused <> nil) and
      (FForm.Focused.GetObject = FBar.ReasonEdit);
    if (Key = vkReturn) or ((Key = vkSpace) and (not LInReasonEdit)) then
    begin
      LKey := Key;
      Key := 0;
      FBar.SimulateBareHotkeyConfirm(LKey);
    end;
  end;
end;

function ExecuteHbFmxCommitmentDialog(const ARequest: THbCommitmentRequest;
  const AContextResolver: THbFmxCommitmentContextResolver;
  out AReasonText: string;
  const AUtcNowProvider: TFunc<TEhaiUtc>;
  const AModalRunner: THbFmxCommitmentModalRunner): TGateVerdict;
var
  LForm: TForm;
  LBar: THbFmxRiskConfirmBar;
  LBridge: TFmxCommitmentDialogBridge;
  LMR: TModalResult;
begin
  AReasonText := '';
  Result := TGateVerdict.Rejected('COMMITMENT_CANCELLED');
  LForm := TForm.CreateNew(nil);
  try
    LForm.BorderStyle := TFmxFormBorderStyle.ToolWindow;
    LForm.Position := TFormPosition.ScreenCenter;
    LForm.Caption := ARequest.Title;
    LForm.ClientWidth := 560;

    LBar := THbFmxRiskConfirmBar.Create(LForm);
    LBar.Parent := LForm;
    LBar.Align := TAlignLayout.Client;
    LBar.ContextResolver := AContextResolver;
    LBar.UtcNowProvider := AUtcNowProvider;
    LBar.Configure(ARequest);
    LForm.ClientHeight := Round(LBar.DesiredHeightDip) + 8;

    LBridge := TFmxCommitmentDialogBridge.Create(LForm);
    LBridge.FForm := LForm;
    LBridge.FBar := LBar;
    LBar.OnVerdict := LBridge.HandleVerdict;
    LForm.OnKeyDown := LBridge.HandleKeyDown;

    // Never place initial focus on Confirm button for High/Critical risk
    if LBar.IsReasonInputVisible then
      LForm.ActiveControl := LBar.ReasonEdit
    else
      LForm.ActiveControl := LBar.CancelButton;

    if Assigned(AModalRunner) then
      LMR := AModalRunner(LForm, LBar)
    else
      LMR := LForm.ShowModal;

    if (LMR = mrOk) and LBar.LastVerdict.IsApproved then
    begin
      AReasonText := Trim(LBar.CurrentReasonText);
      Result := LBar.LastVerdict;
    end
    else if (not LBar.LastVerdict.IsApproved) and (LBar.LastVerdict.Reason <> '') and
      (LBar.LastVerdict.Reason <> 'COMMITMENT_NOT_EVALUATED') then
      Result := LBar.LastVerdict
    else
      Result := TGateVerdict.Rejected('COMMITMENT_CANCELLED');
  finally
    LForm.Free;
  end;
end;

end.
