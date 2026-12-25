{ ============================================================================
  DeepBase.VCL.HB.CommitmentGate - Risk-Tiered Commitment Gate Bar & Dialog

  Description: Pure GDI+ anti-aliased 96-DPI float-DIP VCL commitment gate
               consuming THbRiskLevel + THbConfirmRequirement + THbValidityGuard
               and returning fail-closed DeepBase.Gate.Verdict.TGateVerdict:
               - ZERO Win95 TPanel / TStatusBar / TStringGrid
               - ZERO Screen.PixelsPerInch (MonitorFromWindow / CurrentPPI)
               - High / Critical risk forces non-empty reason, blocks bare
                 Enter/Space confirmation, and never defaults focus to Confirm
  ============================================================================ }

unit DeepBase.VCL.HB.CommitmentGate;

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  Winapi.Windows,
  Winapi.MultiMon,
  Winapi.Messages,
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
  DeepBase.EHAI.Types,
  DeepBase.Gate.Verdict,
  DeepBase.HB.Core,
  DeepBase.HB.Semantics.Types,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.RenderInfra,
  DeepBase.VCL.HB.Controls,
  DeepBase.VCL.HB.Inputs;

type
  THbRiskConfirmBar = class;

  THbCommitmentContextResolver = reference to procedure(
    out ASessionId: string; out ARevision: Int64;
    out AObservableHash: string; out AMinRequestGen: Int64);

  THbCommitmentVerdictEvent = procedure(Sender: TObject;
    const AVerdict: TGateVerdict; const AReasonText: string) of object;

  THbCommitmentModalRunner = reference to function(AForm: TForm;
    ABar: THbRiskConfirmBar): TModalResult;

  /// <summary>
  /// Embeddable risk-tiered confirmation bar with anti-aliased GDI+ card
  /// rendering, inline reason validation, stale ObservableHash rejection, and
  /// bare-hotkey blocking for high/critical commitments.
  /// </summary>
  THbRiskConfirmBar = class(THbCustomControl)
  private
    FRequest: THbCommitmentRequest;
    FHasLiveContext: Boolean;
    FLiveSessionId: string;
    FLiveRevision: Int64;
    FLiveObservableHash: string;
    FLiveMinRequestGen: Int64;
    FContextResolver: THbCommitmentContextResolver;
    FUtcNowProvider: TFunc<TEhaiUtc>;
    FLastVerdict: TGateVerdict;
    FInlineFeedbackText: string;
    FOnVerdict: THbCommitmentVerdictEvent;

    FReasonEdit: THbEdit;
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
    procedure LayoutChildrenForPPI(ANewPPI: Integer);
    procedure ResolveLiveContext(out ASessionId: string; out ARevision: Int64;
      out AObservableHash: string; out AMinRequestGen: Int64);
    function ResolveNowUtc: TEhaiUtc;
    function ComputeDesiredHeightPx(ANewPPI: Integer): Integer;
    function RiskAccentColor(const ATokens: THbTokens): TAlphaColor;
    function FormatFeedbackMessage(const AVerdict: TGateVerdict): string;
    procedure SyncControlsFromRequest;
  protected
    procedure Resize; override;
    procedure UpdateDpiMetrics(ANewPPI: Integer); override;
    procedure ThemeChanged; override;
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;
    procedure Paint; override;
  public
    constructor Create(AOwner: TComponent); override;

    procedure Configure(const ARequest: THbCommitmentRequest);
    procedure SetLiveContext(const ASessionId: string; ARevision: Int64;
      const AObservableHash: string; AMinRequestGen: Int64 = 1);
    function EvaluateSubmission(AUserConfirmed,
      ATriggeredByBareHotkey: Boolean): TGateVerdict;

    function SimulateConfirmClick(const AReasonOverride: string = ''): TGateVerdict;
    function SimulateBareHotkeyConfirm(AKey: Word = VK_RETURN): TGateVerdict;
    function SimulateCancelClick: TGateVerdict;

    function IsReasonInputVisible: Boolean;
    function IsBareHotkeyBlocked: Boolean;
    function DesiredHeightPx: Integer;
    function CurrentReasonText: string;
    function ReasonPromptText: string;

    property Request: THbCommitmentRequest read FRequest;
    property LastVerdict: TGateVerdict read FLastVerdict;
    property InlineFeedbackText: string read FInlineFeedbackText;
    property ConfirmButton: THbButton read FBtnConfirm;
    property CancelButton: THbButton read FBtnCancel;
    property ReasonEdit: THbEdit read FReasonEdit;
    property ContextResolver: THbCommitmentContextResolver read FContextResolver write FContextResolver;
    property UtcNowProvider: TFunc<TEhaiUtc> read FUtcNowProvider write FUtcNowProvider;
  published
    property Align;
    property Anchors;
    property Enabled;
    property Visible;
    property TabStop default True;
    property OnVerdict: THbCommitmentVerdictEvent read FOnVerdict write FOnVerdict;
  end;

  /// <summary>
  /// Modal risk-tiered commitment gate dialog hosting THbRiskConfirmBar directly
  /// (zero TPanel). Never places initial focus on Confirm for high/critical risk
  /// and never returns Approved unless modal closed via validated confirmation.
  /// </summary>
  THbCommitmentGateDialog = class
  private
    class var FModalRunner: THbCommitmentModalRunner;
  public
    class property ModalRunner: THbCommitmentModalRunner read FModalRunner write FModalRunner;
    class function Execute(const ARequest: THbCommitmentRequest;
      const AContextResolver: THbCommitmentContextResolver;
      out AReasonText: string;
      const AUtcNowProvider: TFunc<TEhaiUtc> = nil): TGateVerdict; static;
  end;

implementation

function LocalColorToARGB(AColor: TAlphaColor; AAlpha: Byte = 255): ARGB;
var
  LEffAlpha: Byte;
begin
  LEffAlpha := Byte(Round(((AColor shr 24) and $FF) * (AAlpha / 255.0)));
  Result := (ARGB(LEffAlpha) shl 24) or (AColor and $00FFFFFF);
end;

function ResolveMonitorPPI(AForm: TCustomForm): Integer;
var
  LMon: HMONITOR;
  LMonitorInfo: TMonitor;
begin
  Result := 0;
  if Assigned(AForm) and AForm.HandleAllocated then
  begin
    LMon := MonitorFromWindow(AForm.Handle, MONITOR_DEFAULTTONEAREST);
    if (LMon <> 0) and (AForm.Monitor <> nil) and (AForm.Monitor.PixelsPerInch > 0) then
      Result := AForm.Monitor.PixelsPerInch
    else
      Result := AForm.CurrentPPI;
  end;
  if (Result <= 0) and Assigned(AForm) and (AForm.CurrentPPI > 0) then
    Result := AForm.CurrentPPI;
  if (Result <= 0) and Assigned(AForm) and (AForm.Monitor <> nil) and
     (AForm.Monitor.PixelsPerInch > 0) then
    Result := AForm.Monitor.PixelsPerInch;
  if (Result <= 0) and Assigned(Screen) and (Screen.ActiveForm <> nil) then
  begin
    LMonitorInfo := Screen.ActiveForm.Monitor;
    if (LMonitorInfo <> nil) and (LMonitorInfo.PixelsPerInch > 0) then
      Result := LMonitorInfo.PixelsPerInch;
  end;
  if Result <= 0 then
    Result := 96;
end;

{ THbRiskConfirmBar }

constructor THbRiskConfirmBar.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  ControlStyle := ControlStyle + [csOpaque];
  DoubleBuffered := True;
  TabStop := True;

  FPadDip := 18.0;
  FHeaderDip := 34.0;
  FBadgeHDip := 22.0;
  FReasonLabelDip := 20.0;
  FReasonEditDip := 34.0;
  FFeedbackDip := 28.0;
  FFooterDip := 44.0;
  FBtnHDip := 32.0;
  FBtnWDip := 104.0;
  FGapDip := 10.0;

  FRequest := Default(THbCommitmentRequest);
  FLastVerdict := Default(TGateVerdict);
  FHasLiveContext := False;
  FInlineFeedbackText := '';

  FReasonEdit := THbEdit.Create(Self);
  FReasonEdit.Parent := Self;
  FReasonEdit.PlaceholderText := '请填写本次承诺操作的具体理由（必填）';
  FReasonEdit.ClearButton := True;
  FReasonEdit.Visible := False;
  FReasonEdit.TabStop := True;

  FBtnCancel := THbButton.Create(Self);
  FBtnCancel.Parent := Self;
  FBtnCancel.Kind := bkGhost;
  FBtnCancel.Pill := True;
  FBtnCancel.Caption := '取消';
  FBtnCancel.TabStop := True;
  FBtnCancel.OnClick := HandleCancelClick;

  FBtnConfirm := THbButton.Create(Self);
  FBtnConfirm.Parent := Self;
  FBtnConfirm.Kind := bkDanger;
  FBtnConfirm.Pill := True;
  FBtnConfirm.Caption := '确认执行';
  FBtnConfirm.TabStop := True;
  FBtnConfirm.OnClick := HandleConfirmClick;

  Width := ScalePixels(520.0);
  Height := ComputeDesiredHeightPx(GetControlPPI);
  LayoutChildren;
end;

procedure THbRiskConfirmBar.Configure(const ARequest: THbCommitmentRequest);
begin
  FRequest := ARequest;
  FLastVerdict := Default(TGateVerdict);
  FInlineFeedbackText := '';
  if Assigned(FReasonEdit) then
    FReasonEdit.Clear;
  SyncControlsFromRequest;
  Height := ComputeDesiredHeightPx(GetControlPPI);
  LayoutChildren;
  Invalidate;
end;

procedure THbRiskConfirmBar.SetLiveContext(const ASessionId: string;
  ARevision: Int64; const AObservableHash: string; AMinRequestGen: Int64);
begin
  FHasLiveContext := True;
  FLiveSessionId := ASessionId;
  FLiveRevision := ARevision;
  FLiveObservableHash := AObservableHash;
  FLiveMinRequestGen := AMinRequestGen;
  FLastVerdict := Default(TGateVerdict);
  FInlineFeedbackText := '';
  Height := ComputeDesiredHeightPx(GetControlPPI);
  LayoutChildren;
  Invalidate;
end;

procedure THbRiskConfirmBar.SyncControlsFromRequest;
var
  LNeedReason: Boolean;
  LHighOrCrit: Boolean;
begin
  LNeedReason := HbRequiresReason(FRequest.RiskLevel, FRequest.ConfirmRequirement);
  LHighOrCrit := FRequest.RiskLevel in [hrlUnspecified, hrlHigh, hrlCritical];
  if Assigned(FReasonEdit) then
    FReasonEdit.Visible := LNeedReason;
  if Assigned(FBtnConfirm) then
  begin
    if LHighOrCrit then
      FBtnConfirm.Kind := bkDanger
    else
      FBtnConfirm.Kind := bkPrimary;
    if Trim(FRequest.ConfirmButtonCaption) <> '' then
      FBtnConfirm.Caption := FRequest.ConfirmButtonCaption
    else if LHighOrCrit then
      FBtnConfirm.Caption := '确认高危操作'
    else
      FBtnConfirm.Caption := '确认执行';
  end;
  if Assigned(FBtnCancel) then
  begin
    if Trim(FRequest.CancelButtonCaption) <> '' then
      FBtnCancel.Caption := FRequest.CancelButtonCaption
    else
      FBtnCancel.Caption := '取消';
  end;
end;

function THbRiskConfirmBar.ComputeDesiredHeightPx(ANewPPI: Integer): Integer;
var
  LScale: Double;
  LDipTotal: Single;
begin
  LScale := Max(96, ANewPPI) / 96.0;
  LDipTotal := (FPadDip * 2.0) + FHeaderDip + 62.0 + FGapDip + FFooterDip;
  if Trim(FRequest.BoundaryNotice) <> '' then
    LDipTotal := LDipTotal + 36.0;
  if HbRequiresReason(FRequest.RiskLevel, FRequest.ConfirmRequirement) then
    LDipTotal := LDipTotal + FReasonLabelDip + FReasonEditDip + 8.0;
  if Trim(FInlineFeedbackText) <> '' then
    LDipTotal := LDipTotal + FFeedbackDip + 6.0;
  Result := Max(180, Round(LDipTotal * LScale));
end;

function THbRiskConfirmBar.DesiredHeightPx: Integer;
begin
  Result := ComputeDesiredHeightPx(GetControlPPI);
end;

procedure THbRiskConfirmBar.LayoutChildren;
begin
  LayoutChildrenForPPI(GetControlPPI);
end;

procedure THbRiskConfirmBar.LayoutChildrenForPPI(ANewPPI: Integer);
var
  LPadPx, LBtnHPx, LBtnWPx, LGapPx, LCancelWPx, LFooterTop, LEditTop, LEditHPx: Integer;
  LScale: Double;
  LNeedReason: Boolean;
begin
  if (not Assigned(FBtnConfirm)) or (not Assigned(FBtnCancel)) then
    Exit;

  LScale := Max(96, ANewPPI) / 96.0;
  LPadPx := Round(FPadDip * LScale);
  LBtnHPx := Round(FBtnHDip * LScale);
  LBtnWPx := Round(FBtnWDip * LScale);
  LGapPx := Round(FGapDip * LScale);
  LCancelWPx := Round(88.0 * LScale);
  if FRequest.RiskLevel in [hrlUnspecified, hrlHigh, hrlCritical] then
    LBtnWPx := Round(120.0 * LScale);

  LFooterTop := Max(LPadPx, Height - LPadPx - LBtnHPx);
  FBtnConfirm.SetBounds(Max(LPadPx, Width - LPadPx - LBtnWPx), LFooterTop, LBtnWPx, LBtnHPx);
  FBtnCancel.SetBounds(Max(LPadPx, FBtnConfirm.Left - LGapPx - LCancelWPx),
    LFooterTop, LCancelWPx, LBtnHPx);

  LNeedReason := HbRequiresReason(FRequest.RiskLevel, FRequest.ConfirmRequirement);
  if Assigned(FReasonEdit) then
  begin
    FReasonEdit.Visible := LNeedReason;
    if LNeedReason then
    begin
      LEditHPx := Round(FReasonEditDip * LScale);
      LEditTop := LFooterTop - Round(12.0 * LScale) - LEditHPx;
      if Trim(FInlineFeedbackText) <> '' then
        LEditTop := LEditTop - Round((FFeedbackDip + 6.0) * LScale);
      FReasonEdit.SetBounds(LPadPx, Max(LPadPx + Round(FHeaderDip * LScale), LEditTop),
        Max(120, Width - LPadPx * 2), LEditHPx);
    end;
  end;
end;

procedure THbRiskConfirmBar.Resize;
begin
  inherited Resize;
  LayoutChildren;
end;

procedure THbRiskConfirmBar.UpdateDpiMetrics(ANewPPI: Integer);
begin
  inherited UpdateDpiMetrics(ANewPPI);
  Height := ComputeDesiredHeightPx(ANewPPI);
  LayoutChildrenForPPI(ANewPPI);
  Invalidate;
end;

procedure THbRiskConfirmBar.ThemeChanged;
begin
  inherited ThemeChanged;
  Invalidate;
end;

procedure THbRiskConfirmBar.ResolveLiveContext(out ASessionId: string;
  out ARevision: Int64; out AObservableHash: string; out AMinRequestGen: Int64);
begin
  if Assigned(FContextResolver) then
  begin
    FContextResolver(ASessionId, ARevision, AObservableHash, AMinRequestGen);
    Exit;
  end;
  if FHasLiveContext then
  begin
    ASessionId := FLiveSessionId;
    ARevision := FLiveRevision;
    AObservableHash := FLiveObservableHash;
    AMinRequestGen := FLiveMinRequestGen;
    Exit;
  end;
  ASessionId := '';
  ARevision := -1;
  AObservableHash := '';
  AMinRequestGen := 1;
end;

function THbRiskConfirmBar.ResolveNowUtc: TEhaiUtc;
begin
  if Assigned(FUtcNowProvider) then
    Result := FUtcNowProvider()
  else
    Result := TEhaiUtc.CaptureSystemUtcNow;
end;

function THbRiskConfirmBar.FormatFeedbackMessage(const AVerdict: TGateVerdict): string;
begin
  if AVerdict.IsApproved then
    Exit('');
  if AVerdict.Reason = 'COMMITMENT_BARE_HOTKEY_FORBIDDEN' then
    Exit('高/危级操作禁止通过裸回车或空格确认，请填写理由后显式点击按钮。');
  if AVerdict.Reason = 'COMMITMENT_REASON_REQUIRED' then
    Exit('请先填写满足长度要求的确认理由后再提交。');
  if AVerdict.Reason = 'VALIDITY_OBSERVABLE_HASH_MISMATCH' then
    Exit('当前画面快照已变化，本次确认已失效，请刷新后重新审阅。');
  if AVerdict.Reason = 'VALIDITY_REVISION_STALE' then
    Exit('目标版本已过期，本次确认已拒绝。');
  if AVerdict.Reason = 'VALIDITY_EXPIRED' then
    Exit('本次确认窗口已超时，请重新发起。');
  if AVerdict.Reason = 'COMMITMENT_RISK_UNSPECIFIED' then
    Exit('操作风险等级未声明，已按安全策略拒绝。');
  Result := '承诺校验未通过：' + AVerdict.Reason;
end;

function THbRiskConfirmBar.EvaluateSubmission(AUserConfirmed,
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
  if AUserConfirmed and (not Result.IsApproved) then
    FInlineFeedbackText := FormatFeedbackMessage(Result)
  else
    FInlineFeedbackText := '';
  Height := ComputeDesiredHeightPx(GetControlPPI);
  LayoutChildren;
  Invalidate;
  if Assigned(FOnVerdict) then
    FOnVerdict(Self, Result, LSub.ReasonText);
end;

procedure THbRiskConfirmBar.HandleConfirmClick(Sender: TObject);
begin
  EvaluateSubmission(True, False);
end;

procedure THbRiskConfirmBar.HandleCancelClick(Sender: TObject);
begin
  EvaluateSubmission(False, False);
end;

function THbRiskConfirmBar.SimulateConfirmClick(
  const AReasonOverride: string): TGateVerdict;
begin
  if (AReasonOverride <> '') and Assigned(FReasonEdit) then
    FReasonEdit.Text := AReasonOverride;
  Result := EvaluateSubmission(True, False);
end;

function THbRiskConfirmBar.SimulateBareHotkeyConfirm(AKey: Word): TGateVerdict;
begin
  Result := EvaluateSubmission(True, True);
end;

function THbRiskConfirmBar.SimulateCancelClick: TGateVerdict;
begin
  Result := EvaluateSubmission(False, False);
end;

procedure THbRiskConfirmBar.KeyDown(var Key: Word; Shift: TShiftState);
begin
  inherited KeyDown(Key, Shift);
  if Key = VK_ESCAPE then
  begin
    Key := 0;
    EvaluateSubmission(False, False);
  end
  else if (Key = VK_RETURN) or (Key = VK_SPACE) then
  begin
    Key := 0;
    EvaluateSubmission(True, IsBareHotkeyBlocked);
  end;
end;

function THbRiskConfirmBar.IsReasonInputVisible: Boolean;
begin
  Result := Assigned(FReasonEdit) and FReasonEdit.Visible;
end;

function THbRiskConfirmBar.IsBareHotkeyBlocked: Boolean;
begin
  Result := HbForbidsBareHotkey(FRequest.RiskLevel, FRequest.ConfirmRequirement);
end;

function THbRiskConfirmBar.CurrentReasonText: string;
begin
  if Assigned(FReasonEdit) then
    Result := FReasonEdit.Text
  else
    Result := '';
end;

function THbRiskConfirmBar.ReasonPromptText: string;
begin
  if IsBareHotkeyBlocked then
    Result := '确认理由（' + HbRiskLevelToLabel(FRequest.RiskLevel) + '，必填，禁裸回车绕过）'
  else
    Result := '请填写确认理由（必填）';
end;

function THbRiskConfirmBar.RiskAccentColor(const ATokens: THbTokens): TAlphaColor;
begin
  case FRequest.RiskLevel of
    hrlLow:      Result := ATokens.Success;
    hrlMedium:   Result := ATokens.Warning;
    hrlHigh,
    hrlCritical: Result := ATokens.Danger;
  else
    Result := ATokens.Danger;
  end;
end;

procedure THbRiskConfirmBar.Paint;
var
  G: TGPGraphics;
  Tokens: THbTokens;
  IsDark: Boolean;
  CardR, BadgeR, NoticeR, FeedbackR, TextR: TGPRectF;
  BadgePath, NoticePath, FeedbackPath: TGPGraphicsPath;
  FontFam: TGPFontFamily;
  FontTitle, FontBody, FontSmall, FontBadge: TGPFont;
  Accent: TAlphaColor;
  BadgeText: string;
  PadPx, CurY, ContentW, BottomLimit: Single;
  TitleText, SummaryText: string;
begin
  Tokens := GetTokens;
  IsDark := RelativeLuminance(Tokens.Surface) < 0.25;
  Accent := RiskAccentColor(Tokens);
  PadPx := ScaleDIP(FPadDip);
  ContentW := Max(40.0, Single(Width) - PadPx * 2.0);

  G := TGPGraphics.Create(Canvas.Handle);
  try
    G.SetSmoothingMode(SmoothingModeAntiAlias);
    G.SetPixelOffsetMode(PixelOffsetModeHighQuality);
    G.SetTextRenderingHint(TextRenderingHintClearTypeGridFit);

    EraseBackground(G);
    CardR := MakeRect(0.5, 0.5, Max(1.0, Single(Width) - 1.0), Max(1.0, Single(Height) - 1.0));
    DrawWebRoundedSurface(G, CardR, ScaleDIP(Tokens.RadiusM), Tokens.Surface, Tokens.Border, 1, IsDark);

    FontFam := TGPFontFamily.Create(Tokens.FontFamily);
    try
      FontTitle := TGPFont.Create(FontFam, ScaleDIP(Tokens.SizeL), FontStyleBold, UnitPixel);
      FontBody := TGPFont.Create(FontFam, ScaleDIP(Tokens.SizeS), FontStyleRegular, UnitPixel);
      FontSmall := TGPFont.Create(FontFam, ScaleDIP(Tokens.SizeXS), FontStyleRegular, UnitPixel);
      FontBadge := TGPFont.Create(FontFam, ScaleDIP(Tokens.SizeXS), FontStyleBold, UnitPixel);
      try
        CurY := PadPx;
        BadgeText := HbRiskLevelToLabel(FRequest.RiskLevel);
        BadgeR := MakeRect(PadPx, CurY + 2.0, ScaleDIP(64.0), ScaleDIP(FBadgeHDip));
        BadgePath := HbCreateRoundRectPath(BadgeR, ScaleDIP(FBadgeHDip * 0.5));
        try
          G.FillPath(THbGdiPlusScratchpad.SolidBrush(LocalColorToARGB(Accent, 38)), BadgePath);
          G.DrawPath(THbGdiPlusScratchpad.Pen(LocalColorToARGB(Accent, 180), 1.0), BadgePath);
        finally
          BadgePath.Free;
        end;
        G.DrawString(PWideChar(BadgeText), Length(BadgeText), FontBadge, BadgeR,
          THbGdiPlusScratchpad.StringFormatCenter,
          THbGdiPlusScratchpad.SolidBrush(LocalColorToARGB(Accent)));

        TitleText := FRequest.Title;
        if Trim(TitleText) = '' then
          TitleText := '操作承诺确认';
        TextR := MakeRect(BadgeR.X + BadgeR.Width + ScaleDIP(10.0), CurY,
          Max(40.0, ContentW - BadgeR.Width - ScaleDIP(10.0)), ScaleDIP(FHeaderDip));
        G.DrawString(PWideChar(TitleText), Length(TitleText), FontTitle, TextR,
          THbGdiPlusScratchpad.StringFormatNear,
          THbGdiPlusScratchpad.SolidBrush(LocalColorToARGB(Tokens.Ink)));
        CurY := CurY + ScaleDIP(FHeaderDip + 4.0);

        SummaryText := FRequest.Summary;
        TextR := MakeRect(PadPx, CurY, ContentW, ScaleDIP(52.0));
        G.DrawString(PWideChar(SummaryText), Length(SummaryText), FontBody, TextR,
          THbGdiPlusScratchpad.StringFormatNear,
          THbGdiPlusScratchpad.SolidBrush(LocalColorToARGB(Tokens.Ink)));
        CurY := CurY + ScaleDIP(56.0);

        if Trim(FRequest.BoundaryNotice) <> '' then
        begin
          NoticeR := MakeRect(PadPx + 0.5, CurY + 0.5, ContentW - 1.0, ScaleDIP(30.0));
          NoticePath := HbCreateRoundRectPath(NoticeR, ScaleDIP(Tokens.RadiusS));
          try
            G.FillPath(THbGdiPlusScratchpad.SolidBrush(LocalColorToARGB(Accent, 24)), NoticePath);
            G.DrawPath(THbGdiPlusScratchpad.Pen(LocalColorToARGB(Accent, 110), 1.0), NoticePath);
          finally
            NoticePath.Free;
          end;
          G.DrawString(PWideChar(FRequest.BoundaryNotice), Length(FRequest.BoundaryNotice),
            FontSmall, MakeRect(NoticeR.X + ScaleDIP(8.0), NoticeR.Y, NoticeR.Width - ScaleDIP(16.0), NoticeR.Height),
            THbGdiPlusScratchpad.StringFormatNear,
            THbGdiPlusScratchpad.SolidBrush(LocalColorToARGB(Accent)));
        end;

        if IsReasonInputVisible and Assigned(FReasonEdit) then
        begin
          TextR := MakeRect(PadPx, Single(FReasonEdit.Top) - ScaleDIP(FReasonLabelDip + 2.0),
            ContentW, ScaleDIP(FReasonLabelDip));
          TitleText := ReasonPromptText;
          G.DrawString(PWideChar(TitleText), Length(TitleText), FontSmall, TextR,
            THbGdiPlusScratchpad.StringFormatNear,
            THbGdiPlusScratchpad.SolidBrush(LocalColorToARGB(Tokens.InkMuted)));
        end;

        if Trim(FInlineFeedbackText) <> '' then
        begin
          BottomLimit := Single(FBtnCancel.Top) - ScaleDIP(8.0);
          FeedbackR := MakeRect(PadPx + 0.5, BottomLimit - ScaleDIP(FFeedbackDip) + 0.5,
            ContentW - 1.0, ScaleDIP(FFeedbackDip));
          FeedbackPath := HbCreateRoundRectPath(FeedbackR, ScaleDIP(Tokens.RadiusS));
          try
            G.FillPath(THbGdiPlusScratchpad.SolidBrush(LocalColorToARGB(Tokens.Danger, 28)), FeedbackPath);
            G.DrawPath(THbGdiPlusScratchpad.Pen(LocalColorToARGB(Tokens.Danger, 150), 1.0), FeedbackPath);
          finally
            FeedbackPath.Free;
          end;
          G.DrawString(PWideChar(FInlineFeedbackText), Length(FInlineFeedbackText),
            FontSmall, MakeRect(FeedbackR.X + ScaleDIP(8.0), FeedbackR.Y,
              FeedbackR.Width - ScaleDIP(16.0), FeedbackR.Height),
            THbGdiPlusScratchpad.StringFormatNear,
            THbGdiPlusScratchpad.SolidBrush(LocalColorToARGB(Tokens.Danger)));
        end;
      finally
        FontBadge.Free;
        FontSmall.Free;
        FontBody.Free;
        FontTitle.Free;
      end;
    finally
      FontFam.Free;
    end;
  finally
    G.Free;
  end;
end;

type
  TCommitmentDialogBridge = class(TComponent)
  private
    FForm: TForm;
    FBar: THbRiskConfirmBar;
    procedure HandleVerdict(Sender: TObject; const AVerdict: TGateVerdict;
      const AReasonText: string);
    procedure HandleKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
  end;

procedure TCommitmentDialogBridge.HandleVerdict(Sender: TObject;
  const AVerdict: TGateVerdict; const AReasonText: string);
begin
  if FForm = nil then
    Exit;
  if AVerdict.IsApproved then
    FForm.ModalResult := mrOk
  else if AVerdict.Reason = 'COMMITMENT_CANCELLED' then
    FForm.ModalResult := mrCancel;
end;

procedure TCommitmentDialogBridge.HandleKeyDown(Sender: TObject; var Key: Word;
  Shift: TShiftState);
var
  LKey: Word;
  LInReasonEdit: Boolean;
begin
  if (FForm = nil) or (FBar = nil) then
    Exit;
  if Key = VK_ESCAPE then
  begin
    Key := 0;
    FBar.SimulateCancelClick;
  end
  else if FBar.IsBareHotkeyBlocked then
  begin
    LInReasonEdit := Assigned(FBar.ReasonEdit) and
      Assigned(FBar.ReasonEdit.InnerEdit) and
      (FForm.ActiveControl = FBar.ReasonEdit.InnerEdit);
    if (Key = VK_RETURN) or ((Key = VK_SPACE) and (not LInReasonEdit)) then
    begin
      LKey := Key;
      Key := 0;
      FBar.SimulateBareHotkeyConfirm(LKey);
    end;
  end;
end;

{ THbCommitmentGateDialog }

class function THbCommitmentGateDialog.Execute(
  const ARequest: THbCommitmentRequest;
  const AContextResolver: THbCommitmentContextResolver;
  out AReasonText: string;
  const AUtcNowProvider: TFunc<TEhaiUtc>): TGateVerdict;
var
  LForm: TForm;
  LBar: THbRiskConfirmBar;
  LBridge: TCommitmentDialogBridge;
  LPPI: Integer;
  LModalRes: TModalResult;
begin
  Result := Default(TGateVerdict);
  AReasonText := '';

  LForm := TForm.CreateNew(nil);
  try
    LForm.Position := poScreenCenter;
    LForm.BorderStyle := bsDialog;
    LForm.Caption := ARequest.Title;
    if Trim(LForm.Caption) = '' then
      LForm.Caption := '承诺确认门';
    LForm.KeyPreview := True;

    LBar := THbRiskConfirmBar.Create(LForm);
    LBar.Parent := LForm;
    LBar.Align := alClient;
    LBar.ContextResolver := AContextResolver;
    LBar.UtcNowProvider := AUtcNowProvider;
    LBar.Configure(ARequest);

    LPPI := ResolveMonitorPPI(LForm);
    LForm.ClientWidth := Max(420, Round(540.0 * (LPPI / 96.0)));
    LForm.ClientHeight := Max(220, LBar.DesiredHeightPx);

    LBridge := TCommitmentDialogBridge.Create(LForm);
    LBridge.FForm := LForm;
    LBridge.FBar := LBar;
    LBar.OnVerdict := LBridge.HandleVerdict;
    LForm.OnKeyDown := LBridge.HandleKeyDown;

    // Never place initial focus on Confirm for high/critical or unspecified risk.
    if LBar.IsReasonInputVisible then
      LForm.ActiveControl := LBar.ReasonEdit.InnerEdit
    else if LBar.IsBareHotkeyBlocked then
      LForm.ActiveControl := LBar.CancelButton
    else
      LForm.ActiveControl := LBar.CancelButton;

    if Assigned(FModalRunner) then
      LModalRes := FModalRunner(LForm, LBar)
    else
      LModalRes := LForm.ShowModal;

    if (LModalRes = mrOk) and LBar.LastVerdict.IsApproved then
    begin
      AReasonText := Trim(LBar.CurrentReasonText);
      Result := LBar.LastVerdict;
    end
    else if (not LBar.LastVerdict.IsApproved) and (LBar.LastVerdict.Reason <> '') then
      Result := LBar.LastVerdict
    else
      Result := TGateVerdict.Rejected('COMMITMENT_CANCELLED');
  finally
    LForm.Free;
  end;
end;

end.
