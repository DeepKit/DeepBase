{ ============================================================================
  DeepBase.VCL.HB.AI - Dual-Pane AI Console & Collaboration Workspace for VCL

  Version: 1.0 (Delphi 13.1 on Win64)
  Description: THbAIConsole:
               - Dual-Pane layout: Left master orchestration + Right closable scratchpad
               - Model switcher (aimLocal8B, aimCloudPro, aimCloudFlash)
               - Thought fold (Chain-of-Thought with time & evidence counts)
               - Diff review propose cards with Ctrl+Enter one-click adoption
  ============================================================================ }

unit DeepBase.VCL.HB.AI;

interface

uses
  Winapi.Windows,
  Winapi.Messages,
  System.SysUtils,
  System.Classes,
  System.Types,
  System.UITypes,
  System.Math,
  System.Generics.Collections,
  Vcl.Controls,
  Vcl.Graphics,
  Vcl.Forms,
  Vcl.StdCtrls,
  Winapi.GDIPAPI,
  Winapi.GDIPOBJ,
  DeepBase.HB.Core,
  DeepBase.HB.AI.Types,
  DeepBase.HB.Semantics.Types,
  DeepBase.HB.DiffBasket.Types,
  DeepBase.ICS.Protection,
  DeepBase.Gate.Verdict,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.RenderInfra,
  DeepBase.VCL.HB.Controls,
  DeepBase.VCL.HB.Cards,
  DeepBase.VCL.HB.DiffBasket;

type
  THbSurfaceContainer = class(THbCustomControl)
  private
    FSurfaceColor: TAlphaColor;
    procedure SetSurfaceColor(Value: TAlphaColor);
  protected
    procedure Paint; override;
  public
    constructor Create(AOwner: TComponent); override;
    property SurfaceColor: TAlphaColor read FSurfaceColor write SetSurfaceColor;
  end;

  THbPromptSubmitEvent = procedure(Sender: TObject; const APrompt: string; AModel: THbAIModelKind) of object;
  THbDiffDecisionEvent = procedure(Sender: TObject; const AProposeId: string; AAccepted: Boolean) of object;

  /// <summary>
  /// THbAIConsole: Dual-Pane AI Collaboration Console for VCL.
  /// </summary>
  THbAIConsole = class(TCustomControl)
  private
    FSelectedModel: THbAIModelKind;
    FTokenCount: Int64;
    FEstimatedCost: Double;
    FThoughts: TList<THbThoughtStep>;
    FProposals: TList<THbProposeDiffItem>;
    FIsAuxDrawerOpen: Boolean;
    FAuxDrawerWidth: Integer;
    FScratchpadText: string;
    FOnPromptSubmit: THbPromptSubmitEvent;
    FOnDiffDecision: THbDiffDecisionEvent;

    // Sub-controls (zero legacy TPanel chrome)
    FPnlTopToolbar: THbSurfaceContainer;
    FPnlTopDivider: THbSurfaceContainer;
    FPnlSplitHost: THbSurfaceContainer;
    FPnlLeftMain: THbSurfaceContainer;
    FPnlRightAux: THbSurfaceContainer;
    FPnlAuxDivider: THbSurfaceContainer;
    FPnlScratchFrame: THbSurfaceContainer;
    FPnlScratchInner: THbSurfaceContainer;
    FBtnModel: THbButton;
    FLblTokenStats: TLabel;
    FBtnToggleAux: THbButton;
    FScrollMain: TScrollBox;
    FPnlPromptBar: THbSurfaceContainer;
    FPnlPromptDivider: THbSurfaceContainer;
    FPnlPromptFrame: THbSurfaceContainer;
    FPnlPromptInner: THbSurfaceContainer;
    FEdtPrompt: TEdit;
    FBtnSend: THbButton;
    FMmoScratchpad: TMemo;
    FDiffBasket: THbDiffReviewBasket;

    procedure HandleBasketDisposition(Sender: TObject; const AItemId: string;
      ADisposition: THbDiffDisposition; const AVerdict: TGateVerdict);
    procedure SetSelectedModel(Value: THbAIModelKind);
    procedure SetIsAuxDrawerOpen(Value: Boolean);
    procedure SetTokenCount(Value: Int64);
    function GetScratchpadText: string;
    procedure SetScratchpadText(const Value: string);
    procedure OnModelBtnClick(Sender: TObject);
    procedure OnToggleAuxClick(Sender: TObject);
    procedure OnSendClick(Sender: TObject);
    procedure OnAdoptBtnClick(Sender: TObject);
    procedure OnPromptKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure UpdateModelButtonCaption;
    procedure OnThemeChangedNotification(Sender: TObject);
    procedure ApplyThemeColors;
    function ScalePx(ADip: Integer): Integer;
  protected
    procedure Resize; override;
    procedure CreateHandle; override;
    procedure ChangeScale(M, D: Integer; isDpiChange: Boolean); override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    procedure AddThoughtStep(const ASummary: string; const ADetails: string = '';
      ADurationMs: Integer = 0; AEvidenceCount: Integer = 0);
    procedure AddDiffProposal(const AId, ATargetKey, ATargetLabel, AOldVal, ANewVal, AReason: string);
    procedure Clear;

    property Thoughts: TList<THbThoughtStep> read FThoughts;
    property Proposals: TList<THbProposeDiffItem> read FProposals;
    property DiffBasket: THbDiffReviewBasket read FDiffBasket;
    property ScratchpadText: string read GetScratchpadText write SetScratchpadText;
  published
    property Align;
    property Anchors;
    property SelectedModel: THbAIModelKind read FSelectedModel write SetSelectedModel default aimCloudPro;
    property TokenCount: Int64 read FTokenCount write SetTokenCount default 0;
    property IsAuxDrawerOpen: Boolean read FIsAuxDrawerOpen write SetIsAuxDrawerOpen default True;
    property AuxDrawerWidth: Integer read FAuxDrawerWidth write FAuxDrawerWidth default 320;
    property OnPromptSubmit: THbPromptSubmitEvent read FOnPromptSubmit write FOnPromptSubmit;
    property OnDiffDecision: THbDiffDecisionEvent read FOnDiffDecision write FOnDiffDecision;
  end;

implementation

{ THbSurfaceContainer }

constructor THbSurfaceContainer.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  ControlStyle := ControlStyle + [csAcceptsControls, csOpaque];
  DoubleBuffered := True;
  FSurfaceColor := THbTheme.Tokens.Surface;
end;

procedure THbSurfaceContainer.SetSurfaceColor(Value: TAlphaColor);
begin
  if FSurfaceColor <> Value then
  begin
    FSurfaceColor := Value;
    Invalidate;
  end;
end;

procedure THbSurfaceContainer.Paint;
var
  G: TGPGraphics;
begin
  G := TGPGraphics.Create(Canvas.Handle);
  try
    G.FillRectangle(
      THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(FSurfaceColor)),
      0.0, 0.0, Single(Width), Single(Height));
  finally
    G.Free;
  end;
end;

{ THbAIConsole }

constructor THbAIConsole.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  Width := 800;
  Height := 550;
  FSelectedModel := aimCloudPro;
  FTokenCount := 0;
  FEstimatedCost := 0.0;
  FIsAuxDrawerOpen := True;
  FAuxDrawerWidth := 300;
  FScratchpadText := '// 旁路证据与临时草稿记事区 (不污染主会话上下文)...';
  FThoughts := TList<THbThoughtStep>.Create;
  FProposals := TList<THbProposeDiffItem>.Create;

  DoubleBuffered := True;

  // 1. Top Toolbar (Model & Pricing Switcher)
  FPnlTopToolbar := THbSurfaceContainer.Create(Self);
  FPnlTopToolbar.Align := alTop;
  FPnlTopToolbar.Height := ScalePx(44);
  FPnlTopToolbar.Parent := Self;

  FBtnModel := THbButton.Create(FPnlTopToolbar);
  FBtnModel.Align := alLeft;
  FBtnModel.AlignWithMargins := True;
  FBtnModel.Margins.SetBounds(ScalePx(8), ScalePx(6), ScalePx(8), ScalePx(6));
  FBtnModel.Width := ScalePx(280);
  FBtnModel.Kind := bkSoft;
  FBtnModel.OnClick := OnModelBtnClick;
  FBtnModel.Parent := FPnlTopToolbar;
  UpdateModelButtonCaption;

  FLblTokenStats := TLabel.Create(FPnlTopToolbar);
  FLblTokenStats.Align := alLeft;
  FLblTokenStats.Layout := tlCenter;
  FLblTokenStats.Transparent := True;
  FLblTokenStats.Caption := '  消耗: 0 Tokens (预估: ¥0.00)';
  FLblTokenStats.Parent := FPnlTopToolbar;

  FBtnToggleAux := THbButton.Create(FPnlTopToolbar);
  FBtnToggleAux.Align := alRight;
  FBtnToggleAux.AlignWithMargins := True;
  FBtnToggleAux.Margins.SetBounds(ScalePx(6), ScalePx(6), ScalePx(8), ScalePx(6));
  FBtnToggleAux.Width := ScalePx(132);
  FBtnToggleAux.Caption := '▶ 旁路推演抽屉';
  FBtnToggleAux.Kind := bkSoft;
  FBtnToggleAux.OnClick := OnToggleAuxClick;
  FBtnToggleAux.Parent := FPnlTopToolbar;

  FPnlTopDivider := THbSurfaceContainer.Create(FPnlTopToolbar);
  FPnlTopDivider.Align := alBottom;
  FPnlTopDivider.Height := 1;
  FPnlTopDivider.Parent := FPnlTopToolbar;

  // 2. Split Host Container
  FPnlSplitHost := THbSurfaceContainer.Create(Self);
  FPnlSplitHost.Align := alClient;
  FPnlSplitHost.Parent := Self;

  // 3. Right Aux Drawer (border divider + dark borderless wrapped TMemo)
  FPnlRightAux := THbSurfaceContainer.Create(FPnlSplitHost);
  FPnlRightAux.Align := alRight;
  FPnlRightAux.Width := ScalePx(FAuxDrawerWidth);
  FPnlRightAux.Padding.SetBounds(ScalePx(8), ScalePx(8), ScalePx(8), ScalePx(8));
  FPnlRightAux.Parent := FPnlSplitHost;

  FPnlAuxDivider := THbSurfaceContainer.Create(FPnlRightAux);
  FPnlAuxDivider.Align := alLeft;
  FPnlAuxDivider.Width := 1;
  FPnlAuxDivider.Parent := FPnlRightAux;

  FPnlScratchFrame := THbSurfaceContainer.Create(FPnlRightAux);
  FPnlScratchFrame.Align := alClient;
  FPnlScratchFrame.AlignWithMargins := True;
  FPnlScratchFrame.Margins.SetBounds(ScalePx(8), 0, 0, 0);
  FPnlScratchFrame.Padding.SetBounds(1, 1, 1, 1);
  FPnlScratchFrame.Parent := FPnlRightAux;

  FPnlScratchInner := THbSurfaceContainer.Create(FPnlScratchFrame);
  FPnlScratchInner.Align := alClient;
  FPnlScratchInner.Padding.SetBounds(ScalePx(6), ScalePx(6), ScalePx(6), ScalePx(6));
  FPnlScratchInner.Parent := FPnlScratchFrame;

  FMmoScratchpad := TMemo.Create(FPnlScratchInner);
  FMmoScratchpad.Align := alClient;
  FMmoScratchpad.BorderStyle := bsNone;
  FMmoScratchpad.BevelKind := bkNone;
  FMmoScratchpad.Ctl3D := False;
  // ssNone eliminates Win32 non-client light-grey scrollbar across unmanifested hosts while preserving ES_AUTOVSCROLL keyboard/wheel scrolling
  FMmoScratchpad.ScrollBars := ssNone;
  FMmoScratchpad.WordWrap := True;
  FMmoScratchpad.Parent := FPnlScratchInner;

  // 4. Left Main Workspace
  FPnlLeftMain := THbSurfaceContainer.Create(FPnlSplitHost);
  FPnlLeftMain.Align := alClient;
  FPnlLeftMain.Parent := FPnlSplitHost;

  // 5. Prompt Bar (border divider + dark borderless wrapped TEdit)
  FPnlPromptBar := THbSurfaceContainer.Create(FPnlLeftMain);
  FPnlPromptBar.Align := alBottom;
  FPnlPromptBar.Height := ScalePx(44);
  FPnlPromptBar.Padding.SetBounds(ScalePx(8), ScalePx(6), ScalePx(8), ScalePx(6));
  FPnlPromptBar.Parent := FPnlLeftMain;

  FPnlPromptDivider := THbSurfaceContainer.Create(FPnlPromptBar);
  FPnlPromptDivider.Align := alTop;
  FPnlPromptDivider.Height := 1;
  FPnlPromptDivider.Parent := FPnlPromptBar;

  FBtnSend := THbButton.Create(FPnlPromptBar);
  FBtnSend.Align := alRight;
  FBtnSend.AlignWithMargins := True;
  FBtnSend.Margins.SetBounds(ScalePx(8), ScalePx(2), 0, 0);
  FBtnSend.Width := ScalePx(88);
  FBtnSend.Caption := '发送 ▶';
  FBtnSend.Kind := bkPrimary;
  FBtnSend.OnClick := OnSendClick;
  FBtnSend.Parent := FPnlPromptBar;

  FPnlPromptFrame := THbSurfaceContainer.Create(FPnlPromptBar);
  FPnlPromptFrame.Align := alClient;
  FPnlPromptFrame.AlignWithMargins := True;
  FPnlPromptFrame.Margins.SetBounds(0, ScalePx(2), 0, 0);
  FPnlPromptFrame.Padding.SetBounds(1, 1, 1, 1);
  FPnlPromptFrame.Parent := FPnlPromptBar;

  FPnlPromptInner := THbSurfaceContainer.Create(FPnlPromptFrame);
  FPnlPromptInner.Align := alClient;
  FPnlPromptInner.Padding.SetBounds(ScalePx(8), ScalePx(4), ScalePx(8), ScalePx(2));
  FPnlPromptInner.Parent := FPnlPromptFrame;

  FEdtPrompt := TEdit.Create(FPnlPromptInner);
  FEdtPrompt.Align := alClient;
  FEdtPrompt.BorderStyle := bsNone;
  FEdtPrompt.BevelKind := bkNone;
  FEdtPrompt.Ctl3D := False;
  FEdtPrompt.OnKeyDown := OnPromptKeyDown;
  FEdtPrompt.Parent := FPnlPromptInner;

  // 6. Main Scrollbox (Thoughts + Diff cards) & embedded standalone DiffReviewBasket
  FDiffBasket := THbDiffReviewBasket.Create(FPnlLeftMain);
  FDiffBasket.Parent := FPnlLeftMain;
  FDiffBasket.Align := alTop;
  FDiffBasket.Height := ScalePx(196);
  FDiffBasket.Visible := False;
  FDiffBasket.OnDispositionChanged := HandleBasketDisposition;

  FScrollMain := TScrollBox.Create(FPnlLeftMain);
  FScrollMain.Align := alClient;
  FScrollMain.BorderStyle := bsNone;
  FScrollMain.Parent := FPnlLeftMain;

  THbTheme.AddListener(OnThemeChangedNotification);
  ApplyThemeColors;
end;

destructor THbAIConsole.Destroy;
begin
  THbTheme.RemoveListener(OnThemeChangedNotification);
  FThoughts.Free;
  FProposals.Free;
  inherited;
end;

function THbAIConsole.ScalePx(ADip: Integer): Integer;
begin
  Result := MulDiv(ADip, Max(96, CurrentPPI), 96);
end;

procedure THbAIConsole.OnThemeChangedNotification(Sender: TObject);
begin
  ApplyThemeColors;
  Invalidate;
end;

procedure THbAIConsole.ApplyThemeColors;
var
  Tokens: THbTokens;
  LSurf, LAlt, LSunken, LInk, LMuted, LBorder: TColor;
  I, J: Integer;
  CardCtrl, SubCtrl: TControl;
  PPI: Integer;
  IsDark: Boolean;
begin
  Tokens := THbTheme.Tokens;
  LSurf := AlphaColorToColor(Tokens.Surface);
  LAlt := AlphaColorToColor(Tokens.SurfaceAlt);
  LSunken := AlphaColorToColor(Tokens.Sunken);
  LInk := AlphaColorToColor(Tokens.Ink);
  LMuted := AlphaColorToColor(Tokens.InkMuted);
  LBorder := AlphaColorToColor(Tokens.Border);
  IsDark := RelativeLuminance(Tokens.Surface) < 0.2;
  PPI := Max(96, CurrentPPI);

  Color := LSurf;
  if Assigned(FPnlTopToolbar) then FPnlTopToolbar.SurfaceColor := Tokens.SurfaceAlt;
  if Assigned(FPnlTopDivider) then FPnlTopDivider.SurfaceColor := Tokens.Border;
  if Assigned(FPnlSplitHost) then FPnlSplitHost.SurfaceColor := Tokens.Surface;
  if Assigned(FPnlLeftMain) then FPnlLeftMain.SurfaceColor := Tokens.Surface;
  if Assigned(FPnlRightAux) then FPnlRightAux.SurfaceColor := Tokens.SurfaceAlt;
  if Assigned(FPnlAuxDivider) then FPnlAuxDivider.SurfaceColor := Tokens.Border;
  if Assigned(FPnlScratchFrame) then FPnlScratchFrame.SurfaceColor := Tokens.Border;
  if Assigned(FPnlScratchInner) then FPnlScratchInner.SurfaceColor := Tokens.Sunken;
  if Assigned(FPnlPromptBar) then FPnlPromptBar.SurfaceColor := Tokens.SurfaceAlt;
  if Assigned(FPnlPromptDivider) then FPnlPromptDivider.SurfaceColor := Tokens.Border;
  if Assigned(FPnlPromptFrame) then FPnlPromptFrame.SurfaceColor := Tokens.Border;
  if Assigned(FPnlPromptInner) then FPnlPromptInner.SurfaceColor := Tokens.Sunken;
  if Assigned(FScrollMain) then
  begin
    FScrollMain.Color := LSurf;
    if HandleAllocated then
      FScrollMain.HandleNeeded;
    if FScrollMain.HandleAllocated then
      HbApplyDarkWin32Theme(FScrollMain.Handle, IsDark);
  end;

  if Assigned(FLblTokenStats) then
  begin
    FLblTokenStats.Font.Name := Tokens.FontFamily;
    FLblTokenStats.Font.Height := -MulDiv(9, PPI, 72);
    FLblTokenStats.Font.Color := LMuted;
  end;
  if Assigned(FMmoScratchpad) then
  begin
    FMmoScratchpad.Color := LSunken;
    FMmoScratchpad.Font.Name := Tokens.FontFamily;
    FMmoScratchpad.Font.Height := -MulDiv(9, PPI, 72);
    FMmoScratchpad.Font.Color := LInk;
    if HandleAllocated then
      FMmoScratchpad.HandleNeeded;
    if FMmoScratchpad.HandleAllocated then
      HbApplyDarkWin32Theme(FMmoScratchpad.Handle, IsDark);
  end;
  if Assigned(FEdtPrompt) then
  begin
    FEdtPrompt.Color := LSunken;
    FEdtPrompt.Font.Name := Tokens.FontFamily;
    FEdtPrompt.Font.Height := -MulDiv(9, PPI, 72);
    FEdtPrompt.Font.Color := LInk;
    if HandleAllocated then
      FEdtPrompt.HandleNeeded;
    if FEdtPrompt.HandleAllocated then
      HbApplyDarkWin32Theme(FEdtPrompt.Handle, IsDark);
  end;

  if Assigned(FScrollMain) then
  begin
    for I := 0 to FScrollMain.ControlCount - 1 do
    begin
      CardCtrl := FScrollMain.Controls[I];
      if CardCtrl is TWinControl then
      begin
        for J := 0 to TWinControl(CardCtrl).ControlCount - 1 do
        begin
          SubCtrl := TWinControl(CardCtrl).Controls[J];
          if SubCtrl is TLabel then
          begin
            TLabel(SubCtrl).Font.Name := Tokens.FontFamily;
            if SubCtrl.Tag = 2 then
              TLabel(SubCtrl).Font.Color := LMuted
            else
              TLabel(SubCtrl).Font.Color := LInk;
          end;
        end;
        CardCtrl.Invalidate;
      end;
    end;
  end;
end;

procedure THbAIConsole.ChangeScale(M, D: Integer; isDpiChange: Boolean);
begin
  inherited;
  if isDpiChange then
  begin
    if Assigned(FPnlTopToolbar) then FPnlTopToolbar.Height := ScalePx(44);
    if Assigned(FBtnModel) then FBtnModel.Width := ScalePx(280);
    if Assigned(FBtnToggleAux) then FBtnToggleAux.Width := ScalePx(132);
    if Assigned(FPnlPromptBar) then FPnlPromptBar.Height := ScalePx(44);
    if Assigned(FBtnSend) then FBtnSend.Width := ScalePx(88);
    if Assigned(FPnlRightAux) then FPnlRightAux.Width := ScalePx(FAuxDrawerWidth);
    ApplyThemeColors;
  end;
end;

procedure THbAIConsole.Resize;
begin
  inherited;
  if Assigned(FPnlRightAux) then
    FPnlRightAux.Width := Min(Width div 2, ScalePx(FAuxDrawerWidth));
end;

procedure THbAIConsole.CreateHandle;
begin
  inherited;
  if Assigned(FMmoScratchpad) and (FScratchpadText <> '') then
    FMmoScratchpad.Lines.Text := FScratchpadText;
  if Assigned(FEdtPrompt) then
    FEdtPrompt.TextHint := '输入指令或输入 / 呼出 Slash 快捷指令 (Enter 发送)...';
  ApplyThemeColors;
end;

procedure THbAIConsole.UpdateModelButtonCaption;
begin
  if not Assigned(FBtnModel) then
    Exit;

  case FSelectedModel of
    aimLocal8B:    FBtnModel.Caption := '● 本地离线 8B (SenseVoice/0延迟) ▼';
    aimCloudPro:   FBtnModel.Caption := '◆ 云端深度推理 (DeepSeek-R1) ▼';
    aimCloudFlash: FBtnModel.Caption := '▸ 云端快速轻量 (Claude 3.5) ▼';
  end;
end;

function THbAIConsole.GetScratchpadText: string;
begin
  if Assigned(FMmoScratchpad) and FMmoScratchpad.HandleAllocated then
    Result := FMmoScratchpad.Lines.Text
  else
    Result := FScratchpadText;
end;

procedure THbAIConsole.SetScratchpadText(const Value: string);
begin
  FScratchpadText := Value;
  if Assigned(FMmoScratchpad) and FMmoScratchpad.HandleAllocated then
    FMmoScratchpad.Lines.Text := Value;
end;

procedure THbAIConsole.SetSelectedModel(Value: THbAIModelKind);
begin
  FSelectedModel := Value;
  UpdateModelButtonCaption;
end;

procedure THbAIConsole.SetIsAuxDrawerOpen(Value: Boolean);
begin
  if FIsAuxDrawerOpen <> Value then
  begin
    FIsAuxDrawerOpen := Value;
    if Assigned(FPnlRightAux) then
      FPnlRightAux.Visible := FIsAuxDrawerOpen;
    if Assigned(FBtnToggleAux) then
    begin
      if FIsAuxDrawerOpen then
        FBtnToggleAux.Caption := '▶ 旁路推演抽屉'
      else
        FBtnToggleAux.Caption := '◀ 展开推演抽屉';
    end;
  end;
end;

procedure THbAIConsole.SetTokenCount(Value: Int64);
begin
  FTokenCount := Value;
  FEstimatedCost := (FTokenCount / 1000.0) * 0.002;
  if Assigned(FLblTokenStats) then
    FLblTokenStats.Caption := Format('  消耗: %d Tokens (预估: ¥%.4f)', [FTokenCount, FEstimatedCost]);
end;

procedure THbAIConsole.OnModelBtnClick(Sender: TObject);
begin
  // Cycle through models or show popup menu
  case FSelectedModel of
    aimLocal8B:    SetSelectedModel(aimCloudPro);
    aimCloudPro:   SetSelectedModel(aimCloudFlash);
    aimCloudFlash: SetSelectedModel(aimLocal8B);
  end;
end;

procedure THbAIConsole.OnToggleAuxClick(Sender: TObject);
begin
  SetIsAuxDrawerOpen(not FIsAuxDrawerOpen);
end;

procedure THbAIConsole.OnSendClick(Sender: TObject);
var
  P: string;
begin
  P := Trim(FEdtPrompt.Text);
  if P <> '' then
  begin
    FEdtPrompt.Text := '';
    if Assigned(FOnPromptSubmit) then
      FOnPromptSubmit(Self, P, FSelectedModel);
  end;
end;

procedure THbAIConsole.OnPromptKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  if (Key = VK_RETURN) and (ssCtrl in Shift) then
  begin
    Key := 0;
    if (FProposals.Count > 0) and Assigned(FOnDiffDecision) then
      FOnDiffDecision(Self, FProposals[0].Id, True);
  end
  else if (Key = VK_RETURN) and not (ssShift in Shift) then
  begin
    Key := 0;
    OnSendClick(Self);
  end;
end;

procedure THbAIConsole.AddThoughtStep(const ASummary, ADetails: string; ADurationMs, AEvidenceCount: Integer);
var
  Step: THbThoughtStep;
  Card: THbCard;
  LblTitle, LblDetail: TLabel;
begin
  Step.StepIndex := FThoughts.Count + 1;
  Step.TimestampStr := FormatDateTime('hh:nn:ss.zzz', Now);
  Step.Summary := ASummary;
  Step.DetailLog := ADetails;
  Step.DurationMs := ADurationMs;
  Step.EvidenceCount := AEvidenceCount;
  FThoughts.Add(Step);

  if Assigned(FScrollMain) then
  begin
    var Tokens := THbTheme.Tokens;
    var PPI := Max(96, CurrentPPI);
    Card := THbCard.Create(FScrollMain);
    Card.Parent := FScrollMain;
    Card.Align := alTop;
    Card.Height := ScalePx(68);
    Card.Top := FScrollMain.ControlCount * 10000;
    Card.Margins.SetBounds(ScalePx(8), ScalePx(5), ScalePx(8), ScalePx(5));
    Card.AlignWithMargins := True;
    Card.Kind := ckSurface;

    LblTitle := TLabel.Create(Card);
    LblTitle.Parent := Card;
    LblTitle.Tag := 1;
    LblTitle.Transparent := True;
    LblTitle.Left := ScalePx(14);
    LblTitle.Top := ScalePx(11);
    LblTitle.Font.Name := Tokens.FontFamily;
    LblTitle.Font.Height := -MulDiv(9, PPI, 72);
    LblTitle.Font.Style := [fsBold];
    LblTitle.Font.Color := AlphaColorToColor(Tokens.Ink);
    LblTitle.Caption := Format('● 思考节点 #%d [%dms | %d证据]: %s', [Step.StepIndex, ADurationMs, AEvidenceCount, ASummary]);

    LblDetail := TLabel.Create(Card);
    LblDetail.Parent := Card;
    LblDetail.Tag := 2;
    LblDetail.Transparent := True;
    LblDetail.Left := ScalePx(14);
    LblDetail.Top := ScalePx(40);
    LblDetail.Font.Name := Tokens.FontFamily;
    LblDetail.Font.Height := -MulDiv(9, PPI, 72);
    LblDetail.Font.Color := AlphaColorToColor(Tokens.InkMuted);
    LblDetail.Caption := ADetails;
  end;
end;

procedure THbAIConsole.HandleBasketDisposition(Sender: TObject;
  const AItemId: string; ADisposition: THbDiffDisposition;
  const AVerdict: TGateVerdict);
begin
  if AVerdict.IsApproved and Assigned(FOnDiffDecision) then
  begin
    if ADisposition = ddAccept then
      FOnDiffDecision(Self, AItemId, True)
    else if ADisposition = ddReject then
      FOnDiffDecision(Self, AItemId, False);
  end;
end;

procedure THbAIConsole.AddDiffProposal(const AId, ATargetKey, ATargetLabel, AOldVal, ANewVal, AReason: string);
var
  Prop: THbProposeDiffItem;
  Card: THbCard;
  LblTitle, LblDiff: TLabel;
  BtnAdopt: THbButton;
begin
  Prop.Id := AId;
  Prop.TargetKey := ATargetKey;
  Prop.TargetLabel := ATargetLabel;
  Prop.OldValue := AOldVal;
  Prop.NewValue := ANewVal;
  Prop.Reason := AReason;
  Prop.Status := psPending;
  Prop.TimestampStr := FormatDateTime('hh:nn:ss', Now);
  FProposals.Add(Prop);

  if Assigned(FDiffBasket) then
  begin
    var LBucket: THbDiffBucket;
    if Trim(AOldVal) = '' then
      LBucket := dbAdded
    else
      LBucket := dbModified;
    FDiffBasket.AddProposal(THbDiffBasketItem.Create(AId, ATargetKey, ATargetLabel,
      AOldVal, ANewVal, AReason, LBucket, TIcsProtectionMark.Generated,
      Default(THbValidityGuard)));
    FDiffBasket.Visible := True;
  end;

  if Assigned(FScrollMain) then
  begin
    var Tokens := THbTheme.Tokens;
    var PPI := Max(96, CurrentPPI);
    Card := THbCard.Create(FScrollMain);
    Card.Parent := FScrollMain;
    Card.Align := alTop;
    Card.Height := ScalePx(78);
    Card.Top := FScrollMain.ControlCount * 10000;
    Card.Margins.SetBounds(ScalePx(8), ScalePx(5), ScalePx(8), ScalePx(5));
    Card.AlignWithMargins := True;
    Card.Kind := ckSurface;

    var BtnW := ScalePx(104);
    var BtnH := ScalePx(30);
    BtnAdopt := THbButton.Create(Card);
    BtnAdopt.Parent := Card;
    BtnAdopt.SetBounds(Max(ScalePx(180), Card.ClientWidth - BtnW - ScalePx(14)), ScalePx(24), BtnW, BtnH);
    BtnAdopt.Anchors := [akTop, akRight];
    BtnAdopt.Caption := '✓ 一键采纳';
    BtnAdopt.Kind := bkPrimary;
    BtnAdopt.Tag := FProposals.Count - 1;
    BtnAdopt.OnClick := OnAdoptBtnClick;

    LblTitle := TLabel.Create(Card);
    LblTitle.Parent := Card;
    LblTitle.Tag := 1;
    LblTitle.Transparent := True;
    LblTitle.AutoSize := False;
    LblTitle.EllipsisPosition := epEndEllipsis;
    LblTitle.SetBounds(ScalePx(14), ScalePx(12), Max(ScalePx(160), BtnAdopt.Left - ScalePx(22)), ScalePx(22));
    LblTitle.Anchors := [akLeft, akTop, akRight];
    LblTitle.Font.Name := Tokens.FontFamily;
    LblTitle.Font.Height := -MulDiv(9, PPI, 72);
    LblTitle.Font.Style := [fsBold];
    LblTitle.Font.Color := AlphaColorToColor(Tokens.Ink);
    LblTitle.Caption := '◆ 方案建议: ' + ATargetLabel + ' (' + AReason + ')';

    LblDiff := TLabel.Create(Card);
    LblDiff.Parent := Card;
    LblDiff.Tag := 2;
    LblDiff.Transparent := True;
    LblDiff.AutoSize := False;
    LblDiff.EllipsisPosition := epEndEllipsis;
    LblDiff.SetBounds(ScalePx(14), ScalePx(44), Max(ScalePx(160), BtnAdopt.Left - ScalePx(22)), ScalePx(22));
    LblDiff.Anchors := [akLeft, akTop, akRight];
    LblDiff.Font.Name := Tokens.FontFamily;
    LblDiff.Font.Height := -MulDiv(9, PPI, 72);
    LblDiff.Font.Color := AlphaColorToColor(Tokens.InkMuted);
    LblDiff.Caption := '原值: ' + AOldVal + '  →  新值: ' + ANewVal;
  end;
end;

procedure THbAIConsole.OnAdoptBtnClick(Sender: TObject);
var
  Idx: Integer;
begin
  if Sender is TComponent then
  begin
    Idx := TComponent(Sender).Tag;
    if (Idx >= 0) and (Idx < FProposals.Count) and Assigned(FOnDiffDecision) then
      FOnDiffDecision(Self, FProposals[Idx].Id, True);
  end;
end;

procedure THbAIConsole.Clear;
begin
  FThoughts.Clear;
  FProposals.Clear;
  if Assigned(FDiffBasket) then
  begin
    FDiffBasket.Clear;
    FDiffBasket.Visible := False;
  end;
  SetTokenCount(0);
  if Assigned(FScrollMain) then
  begin
    while FScrollMain.ControlCount > 0 do
      FScrollMain.Controls[0].Free;
  end;
end;

end.
