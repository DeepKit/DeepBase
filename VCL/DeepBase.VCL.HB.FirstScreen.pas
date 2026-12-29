{ ============================================================================
  DeepBase.VCL.HB.FirstScreen - 15-Second Ultra-Clean First Screen Skeleton

  FINAL-SPEC §五 Guarantees:
  - Single <= 40 DIP top bar: [纯工具态：关/开], vault count chip, [百宝箱],
    optional [缩为胶囊], [更多 ▾] (housing independent usage counter toggle).
  - Top-20%-anchored 600-640 DIP focal stage, zero-shift optional greeting,
    primary input with embedded [...] 2-level example picker (Alt+Down/F4,
    fill + preview only, zero side effects), zero-hover-dependent 请AI来帮忙
    with visible subtitle "生成提示词，不含内置大模型" (Alt+A / click modal),
    3-line plain-Chinese preview card, single solid primary CTA button,
    completion Gentle Partner Strip, Treasure Box catalog drawer.
  - [纯工具态：开] invariant: 100% instant hide of greeting / partner strip /
    treasure recommendations, ZERO pixel shift on primary input & CTA button!
  Gate 0:
  1. 复用检查：现有最近邻是 VCL/DeepBase.VCL.HB.GuidedFlow.pas（向导进度容器），
     不含 40 DIP 顶栏、纯工具态零位移契约、两级示例弹出框或温和搭档互推条。
  2. 不复用理由：标准件四是跨第 2/3 线所有软件复用的统一首屏骨架控件。
  3. 落位：DeepBase/VCL/DeepBase.VCL.HB.FirstScreen.pas（登记入 DeepBaseVCL.dpk）。
  ============================================================================ }

unit DeepBase.VCL.HB.FirstScreen;

interface

uses
  Winapi.Windows,
  System.SysUtils,
  System.Classes,
  System.Types,
  System.UITypes,
  Vcl.Controls,
  Vcl.Forms,
  Vcl.StdCtrls,
  Vcl.ExtCtrls,
  Vcl.Graphics,
  Vcl.Menus,
  Vcl.Clipbrd,
  DeepBase.HB.Core,
  DeepBase.HB.FirstScreen.Types,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.Controls;

type
  THbFirstScreenPanel = class(TPanel)
  private
    FTopBar: TPanel;
    FBtnPureMode: THbButton;
    FLblVaultChip: TLabel;
    FBtnTreasure: THbButton;
    FBtnMore: THbButton;
    FMoreMenu: TPopupMenu;
    FMiTelemetryToggle: TMenuItem;

    FStage: TPanel;
    FLblGreeting: TLabel;
    FEdtInput: TEdit;
    FBtnExamples: THbButton;
    FExamplesMenu: TPopupMenu;

    FBtnAiHelp: THbButton;
    FLblAiSubtitle: TLabel;
    FPreviewCard: TPanel;
    FLblPreview1: TLabel;
    FLblPreview2: TLabel;
    FLblPreview3: TLabel;
    FBtnPrimaryCta: THbButton;

    FPartnerStrip: TPanel;
    FLblPartnerText: TLabel;
    FBtnPartnerTry: THbButton;
    FBtnPartnerDismiss: THbButton;

    FPureToolMode: Boolean;
    FTelemetryEnabled: Boolean;
    FPartnerDismissed: Boolean;
    FShowCompletionStrip: Boolean;
    FExamples: TArray<THbExamplePresetItem>;
    FCatalog: TArray<THbTreasureCatalogItem>;
    FOnPrimaryAction: TNotifyEvent;
    FOnPureModeChanged: TNotifyEvent;
    FOnTelemetryToggled: TNotifyEvent;
    FOnExamplePicked: TNotifyEvent;

    procedure BuildUi;
    procedure ReflowStage;
    procedure OnPureModeClick(Sender: TObject);
    procedure OnExamplesClick(Sender: TObject);
    procedure OnExampleMenuItemClick(Sender: TObject);
    procedure OnAiHelpClick(Sender: TObject);
    procedure OnTreasureClick(Sender: TObject);
    procedure OnMoreClick(Sender: TObject);
    procedure OnTelemetryMenuClick(Sender: TObject);
    procedure OnPartnerDismissClick(Sender: TObject);
    procedure OnPrimaryBtnClick(Sender: TObject);
    procedure ApplyPureToolVisibility;
  protected
    procedure Resize; override;
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;
  public
    constructor Create(AOwner: TComponent); override;

    procedure ApplyThemeTokens;
    procedure SetPureToolMode(AEnabled: Boolean);
    procedure SetVaultCount(ACount: Integer);
    procedure SetGreetingText(const AText: string);
    procedure SetPreviewLines(const AData: THbPreviewCardData);
    procedure SetExamples(const AItems: TArray<THbExamplePresetItem>);
    procedure SetTreasureCatalog(const AItems: TArray<THbTreasureCatalogItem>);
    procedure SetPartnerRecommendation(const ARec: THbPartnerRecommendation; AVisible: Boolean);

    function PrimaryInputBounds: TRect;
    function PrimaryCtaBounds: TRect;
    function IsPartnerGreetingVisible: Boolean;
    function IsPartnerStripVisible: Boolean;
    function IsTreasureButtonVisible: Boolean;

    property PureToolMode: Boolean read FPureToolMode write SetPureToolMode;
    property TelemetryEnabled: Boolean read FTelemetryEnabled;
    property InputControl: TEdit read FEdtInput;
    property PrimaryCtaButton: THbButton read FBtnPrimaryCta;
    property AiSubtitleLabel: TLabel read FLblAiSubtitle;
    property OnPrimaryAction: TNotifyEvent read FOnPrimaryAction write FOnPrimaryAction;
    property OnPureModeChanged: TNotifyEvent read FOnPureModeChanged write FOnPureModeChanged;
    property OnTelemetryToggled: TNotifyEvent read FOnTelemetryToggled write FOnTelemetryToggled;
    property OnExamplePicked: TNotifyEvent read FOnExamplePicked write FOnExamplePicked;
  end;

implementation

uses
  System.Math,
  System.Generics.Collections;

constructor THbFirstScreenPanel.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  BevelOuter := bvNone;
  ParentBackground := False;
  StyleElements := [];
  Width := 900;
  Height := 620;
  FPureToolMode := False;
  FTelemetryEnabled := False;
  FPartnerDismissed := False;
  FShowCompletionStrip := False;
  FCatalog := BuiltInTreasureCatalog;
  BuildUi;
  ApplyThemeTokens;
  ReflowStage;
  ApplyPureToolVisibility;
end;

procedure THbFirstScreenPanel.BuildUi;
begin
  // Single <= 40 DIP top bar
  FTopBar := TPanel.Create(Self);
  FTopBar.Parent := Self;
  FTopBar.Align := alTop;
  FTopBar.Height := 40;
  FTopBar.BevelOuter := bvNone;
  FTopBar.ParentBackground := False;
  FTopBar.StyleElements := [];

  FBtnPureMode := THbButton.Create(Self);
  FBtnPureMode.Parent := FTopBar;
  FBtnPureMode.Kind := bkGhost;
  FBtnPureMode.Caption := '纯工具态：关';
  FBtnPureMode.SetBounds(12, 4, 118, 32);
  FBtnPureMode.OnClick := OnPureModeClick;

  FLblVaultChip := TLabel.Create(Self);
  FLblVaultChip.Parent := FTopBar;
  FLblVaultChip.Caption := '已妥善保管 0 份家当';
  FLblVaultChip.Font.Size := 9;
  FLblVaultChip.SetBounds(142, 12, 180, 18);

  FBtnTreasure := THbButton.Create(Self);
  FBtnTreasure.Parent := FTopBar;
  FBtnTreasure.Kind := bkSoft;
  FBtnTreasure.Caption := '百宝箱';
  FBtnTreasure.SetBounds(710, 4, 86, 32);
  FBtnTreasure.OnClick := OnTreasureClick;

  FBtnMore := THbButton.Create(Self);
  FBtnMore.Parent := FTopBar;
  FBtnMore.Kind := bkGhost;
  FBtnMore.Caption := '更多 ▾';
  FBtnMore.SetBounds(804, 4, 82, 32);
  FBtnMore.OnClick := OnMoreClick;

  FMoreMenu := TPopupMenu.Create(Self);
  FMiTelemetryToggle := TMenuItem.Create(FMoreMenu);
  FMiTelemetryToggle.Caption := '开启匿名 5 步使用计数（默认关，零隐私）';
  FMiTelemetryToggle.AutoCheck := False;
  FMiTelemetryToggle.OnClick := OnTelemetryMenuClick;
  FMoreMenu.Items.Add(FMiTelemetryToggle);

  // Top-20%-anchored 620 DIP focal stage
  FStage := TPanel.Create(Self);
  FStage.Parent := Self;
  FStage.BevelOuter := bvNone;
  FStage.ParentBackground := False;
  FStage.StyleElements := [];
  FStage.Width := 620;
  FStage.Height := 390;

  // Reserved greeting slot (hiding never shifts controls below!)
  FLblGreeting := TLabel.Create(Self);
  FLblGreeting.Parent := FStage;
  FLblGreeting.Caption := '早上好，把今天要办的事放进这里，先预览再动手。';
  FLblGreeting.Font.Size := 13;
  FLblGreeting.Font.Style := [fsBold];
  FLblGreeting.SetBounds(0, 8, 620, 28);

  // Primary input + embedded [...] 2-level example button
  FEdtInput := TEdit.Create(Self);
  FEdtInput.Parent := FStage;
  FEdtInput.Font.Size := 11;
  FEdtInput.TextHint := '直接输入任务，或点右侧 [...] 挑一份示例预览';
  FEdtInput.SetBounds(0, 48, 560, 38);

  FBtnExamples := THbButton.Create(Self);
  FBtnExamples.Parent := FStage;
  FBtnExamples.Kind := bkGhost;
  FBtnExamples.Caption := '...';
  FBtnExamples.SetBounds(568, 48, 52, 38);
  FBtnExamples.OnClick := OnExamplesClick;
  FExamplesMenu := TPopupMenu.Create(Self);

  // Zero-hover-dependent 请AI来帮忙 with visible non-AI subtitle
  FBtnAiHelp := THbButton.Create(Self);
  FBtnAiHelp.Parent := FStage;
  FBtnAiHelp.Kind := bkGhost;
  FBtnAiHelp.Caption := '请AI来帮忙 (Alt+A)';
  FBtnAiHelp.SetBounds(0, 98, 160, 30);
  FBtnAiHelp.OnClick := OnAiHelpClick;

  FLblAiSubtitle := TLabel.Create(Self);
  FLblAiSubtitle.Parent := FStage;
  FLblAiSubtitle.Caption := '生成提示词，不含内置大模型';
  FLblAiSubtitle.Font.Size := 9;
  FLblAiSubtitle.SetBounds(172, 105, 260, 18);

  // 3-line plain-Chinese preview card
  FPreviewCard := TPanel.Create(Self);
  FPreviewCard.Parent := FStage;
  FPreviewCard.BevelOuter := bvNone;
  FPreviewCard.ParentBackground := False;
  FPreviewCard.StyleElements := [];
  FPreviewCard.SetBounds(0, 144, 620, 106);

  FLblPreview1 := TLabel.Create(Self); FLblPreview1.Parent := FPreviewCard;
  FLblPreview1.Caption := '即将做什么：先在本机生成结果预览'; FLblPreview1.SetBounds(16, 16, 588, 22);
  FLblPreview2 := TLabel.Create(Self); FLblPreview2.Parent := FPreviewCard;
  FLblPreview2.Caption := '放到哪里去：仅保存至本机个人家当文件夹'; FLblPreview2.SetBounds(16, 44, 588, 22);
  FLblPreview3 := TLabel.Create(Self); FLblPreview3.Parent := FPreviewCard;
  FLblPreview3.Caption := '能否撤回：确认前不会改写原文件，随时可撤回'; FLblPreview3.SetBounds(16, 72, 588, 22);

  // Single solid primary CTA button (anchored fixed inside stage -> 0px shift!)
  FBtnPrimaryCta := THbButton.Create(Self);
  FBtnPrimaryCta.Parent := FStage;
  FBtnPrimaryCta.Kind := bkPrimary;
  FBtnPrimaryCta.Caption := '生成预览并开始';
  FBtnPrimaryCta.SetBounds(0, 270, 200, 42);
  FBtnPrimaryCta.OnClick := OnPrimaryBtnClick;

  // Completion Gentle Partner Strip (outside primary vertical axis)
  FPartnerStrip := TPanel.Create(Self);
  FPartnerStrip.Parent := FStage;
  FPartnerStrip.BevelOuter := bvNone;
  FPartnerStrip.ParentBackground := False;
  FPartnerStrip.StyleElements := [];
  FPartnerStrip.SetBounds(0, 330, 620, 46);
  FPartnerStrip.Visible := False;

  FLblPartnerText := TLabel.Create(Self);
  FLblPartnerText.Parent := FPartnerStrip;
  FLblPartnerText.Caption := '顺手推荐搭档：PrintEmo 打印易 · 票据一次排版不再试打废纸';
  FLblPartnerText.SetBounds(14, 14, 410, 20);

  FBtnPartnerTry := THbButton.Create(Self);
  FBtnPartnerTry.Parent := FPartnerStrip;
  FBtnPartnerTry.Kind := bkSoft;
  FBtnPartnerTry.Caption := '试试看';
  FBtnPartnerTry.SetBounds(430, 8, 76, 30);

  FBtnPartnerDismiss := THbButton.Create(Self);
  FBtnPartnerDismiss.Parent := FPartnerStrip;
  FBtnPartnerDismiss.Kind := bkGhost;
  FBtnPartnerDismiss.Caption := '不再提示';
  FBtnPartnerDismiss.SetBounds(514, 8, 92, 30);
  FBtnPartnerDismiss.OnClick := OnPartnerDismissClick;
end;

procedure THbFirstScreenPanel.ReflowStage;
var
  StageLeft, StageTop: Integer;
begin
  if FTopBar <> nil then
  begin
    FBtnMore.Left := Max(220, FTopBar.Width - 94);
    FBtnTreasure.Left := Max(120, FBtnMore.Left - 94);
  end;
  if FStage <> nil then
  begin
    StageLeft := Max(24, (Width - FStage.Width) div 2);
    StageTop := Max(56, Round(Height * 0.20));
    FStage.SetBounds(StageLeft, StageTop, FStage.Width, FStage.Height);
  end;
end;

procedure THbFirstScreenPanel.Resize;
begin
  inherited Resize;
  ReflowStage;
end;

procedure THbFirstScreenPanel.ApplyThemeTokens;
var
  T: THbTokens;
begin
  T := THbTheme.Tokens;
  Color := AlphaColorToColor(T.Surface);
  FTopBar.Color := AlphaColorToColor(T.SurfaceAlt);
  FStage.Color := AlphaColorToColor(T.Surface);
  FPreviewCard.Color := AlphaColorToColor(T.SurfaceAlt);
  FPartnerStrip.Color := AlphaColorToColor(T.SurfaceAlt);
  FLblVaultChip.Font.Color := AlphaColorToColor(T.InkMuted);
  FLblGreeting.Font.Color := AlphaColorToColor(T.Ink);
  FLblGreeting.Font.Name := T.FontFamily;
  FLblAiSubtitle.Font.Color := AlphaColorToColor(T.InkMuted);
  FLblPreview1.Font.Color := AlphaColorToColor(T.Ink);
  FLblPreview2.Font.Color := AlphaColorToColor(T.Ink);
  FLblPreview3.Font.Color := AlphaColorToColor(T.InkMuted);
  FLblPartnerText.Font.Color := AlphaColorToColor(T.Ink);
end;

procedure THbFirstScreenPanel.ApplyPureToolVisibility;
begin
  if FPureToolMode then
    FBtnPureMode.Caption := '纯工具态：开'
  else
    FBtnPureMode.Caption := '纯工具态：关';
  // ZERO pixel shift: toggle visibility only, NEVER reposition FEdtInput or FBtnPrimaryCta!
  FLblGreeting.Visible := not FPureToolMode;
  FBtnTreasure.Visible := not FPureToolMode;
  FPartnerStrip.Visible := (not FPureToolMode) and FShowCompletionStrip and (not FPartnerDismissed);
end;

procedure THbFirstScreenPanel.SetPureToolMode(AEnabled: Boolean);
begin
  if FPureToolMode = AEnabled then Exit;
  FPureToolMode := AEnabled;
  ApplyPureToolVisibility;
  if Assigned(FOnPureModeChanged) then
    FOnPureModeChanged(Self);
end;

procedure THbFirstScreenPanel.SetVaultCount(ACount: Integer);
begin
  FLblVaultChip.Caption := Format('已妥善保管 %d 份家当', [ACount]);
end;

procedure THbFirstScreenPanel.SetGreetingText(const AText: string);
begin
  FLblGreeting.Caption := AText;
end;

procedure THbFirstScreenPanel.SetPreviewLines(const AData: THbPreviewCardData);
begin
  FLblPreview1.Caption := '即将做什么：' + AData.Line1WillDo;
  FLblPreview2.Caption := '放到哪里去：' + AData.Line2WhereSaved;
  FLblPreview3.Caption := '能否撤回：' + AData.Line3UndoSafe;
end;

procedure THbFirstScreenPanel.SetExamples(const AItems: TArray<THbExamplePresetItem>);
begin
  FExamples := AItems;
end;

procedure THbFirstScreenPanel.SetTreasureCatalog(const AItems: TArray<THbTreasureCatalogItem>);
begin
  if Length(AItems) > 0 then
    FCatalog := AItems;
end;

procedure THbFirstScreenPanel.SetPartnerRecommendation(
  const ARec: THbPartnerRecommendation; AVisible: Boolean);
begin
  FShowCompletionStrip := AVisible;
  FLblPartnerText.Caption := Format('顺手推荐搭档：%s · %s', [ARec.DisplayName, ARec.OneLineBenefit]);
  if ARec.IsInstalled then FBtnPartnerTry.Caption := '一键打开' else FBtnPartnerTry.Caption := '试试看';
  ApplyPureToolVisibility;
end;

function THbFirstScreenPanel.PrimaryInputBounds: TRect;
begin
  Result := Rect(FStage.Left + FEdtInput.Left, FStage.Top + FEdtInput.Top,
    FStage.Left + FEdtInput.Left + FEdtInput.Width, FStage.Top + FEdtInput.Top + FEdtInput.Height);
end;

function THbFirstScreenPanel.PrimaryCtaBounds: TRect;
begin
  Result := Rect(FStage.Left + FBtnPrimaryCta.Left, FStage.Top + FBtnPrimaryCta.Top,
    FStage.Left + FBtnPrimaryCta.Left + FBtnPrimaryCta.Width,
    FStage.Top + FBtnPrimaryCta.Top + FBtnPrimaryCta.Height);
end;

function THbFirstScreenPanel.IsPartnerGreetingVisible: Boolean;
begin
  Result := FLblGreeting.Visible;
end;

function THbFirstScreenPanel.IsPartnerStripVisible: Boolean;
begin
  Result := FPartnerStrip.Visible;
end;

function THbFirstScreenPanel.IsTreasureButtonVisible: Boolean;
begin
  Result := FBtnTreasure.Visible;
end;

procedure THbFirstScreenPanel.OnPureModeClick(Sender: TObject);
begin
  SetPureToolMode(not FPureToolMode);
end;

procedure THbFirstScreenPanel.OnExamplesClick(Sender: TObject);
var
  Cats: TDictionary<string, TMenuItem>;
  I: Integer;
  ParentMi, ItemMi: TMenuItem;
  Pt: TPoint;
begin
  FExamplesMenu.Items.Clear;
  Cats := TDictionary<string, TMenuItem>.Create;
  try
    for I := 0 to High(FExamples) do
    begin
      if not Cats.TryGetValue(FExamples[I].Category, ParentMi) then
      begin
        ParentMi := TMenuItem.Create(FExamplesMenu);
        ParentMi.Caption := FExamples[I].Category;
        FExamplesMenu.Items.Add(ParentMi);
        Cats.Add(FExamples[I].Category, ParentMi);
      end;
      ItemMi := TMenuItem.Create(ParentMi);
      ItemMi.Caption := FExamples[I].Title;
      ItemMi.Tag := I;
      ItemMi.OnClick := OnExampleMenuItemClick;
      ParentMi.Add(ItemMi);
    end;
  finally
    Cats.Free;
  end;
  Pt := FBtnExamples.ClientToScreen(Point(0, FBtnExamples.Height));
  FExamplesMenu.Popup(Pt.X, Pt.Y);
end;

procedure THbFirstScreenPanel.OnExampleMenuItemClick(Sender: TObject);
var
  Idx: Integer;
  D: THbPreviewCardData;
begin
  Idx := (Sender as TMenuItem).Tag;
  if (Idx < 0) or (Idx > High(FExamples)) then Exit;
  // Fill + preview ONLY, zero disk/print/registry side effects!
  FEdtInput.Text := FExamples[Idx].PayloadText;
  D.Line1WillDo := FExamples[Idx].PreviewLine1;
  D.Line2WhereSaved := FExamples[Idx].PreviewLine2;
  D.Line3UndoSafe := FExamples[Idx].PreviewLine3;
  SetPreviewLines(D);
  if Assigned(FOnExamplePicked) then
    FOnExamplePicked(Self);
end;

type
  TModalClickBridge = class(TComponent)
  public
    TargetForm: TForm;
    ResultVal: TModalResult;
    procedure DoClick(Sender: TObject);
  end;

procedure TModalClickBridge.DoClick(Sender: TObject);
begin
  if TargetForm <> nil then
    TargetForm.ModalResult := ResultVal;
end;

procedure THbFirstScreenPanel.OnAiHelpClick(Sender: TObject);
var
  F: TForm;
  Memo: TMemo;
  Chk: TCheckBox;
  BtnCopy: THbButton;
  Bridge: TModalClickBridge;
  T: THbTokens;
begin
  T := THbTheme.Tokens;
  F := TForm.CreateNew(Self);
  try
    F.Caption := '请AI来帮忙（仅生成提示词，不含内置大模型）';
    F.Width := 500; F.Height := 300; F.Position := poScreenCenter; F.BorderStyle := bsDialog;
    F.Color := AlphaColorToColor(T.Surface);
    Memo := TMemo.Create(F); Memo.Parent := F; Memo.ReadOnly := True; Memo.ScrollBars := ssVertical;
    Memo.SetBounds(20, 20, 444, 150);
    Memo.Text := BuildAiHelperPrompt(FEdtInput.Text, False, '');
    Chk := TCheckBox.Create(F); Chk.Parent := F;
    Chk.Caption := '附带当前输入框简短描述（默认不附带任何私有上下文）';
    Chk.SetBounds(20, 182, 444, 24);
    BtnCopy := THbButton.Create(F); BtnCopy.Parent := F; BtnCopy.Kind := bkPrimary;
    BtnCopy.Caption := '复制提示词到剪贴板'; BtnCopy.SetBounds(20, 214, 190, 34);
    Bridge := TModalClickBridge.Create(F);
    Bridge.TargetForm := F;
    Bridge.ResultVal := mrOk;
    BtnCopy.OnClick := Bridge.DoClick;
    if F.ShowModal = mrOk then
      Clipboard.AsText := BuildAiHelperPrompt(FEdtInput.Text, Chk.Checked, FEdtInput.Text);
  finally
    F.Free;
  end;
end;

procedure THbFirstScreenPanel.OnTreasureClick(Sender: TObject);
var
  F: TForm;
  LB: TListBox;
  I: Integer;
  T: THbTokens;
begin
  T := THbTheme.Tokens;
  F := TForm.CreateNew(Self);
  try
    F.Caption := '深工坊百宝箱';
    F.Width := 520; F.Height := 340; F.Position := poScreenCenter; F.BorderStyle := bsDialog;
    F.Color := AlphaColorToColor(T.Surface);
    LB := TListBox.Create(F); LB.Parent := F; LB.ItemHeight := 30;
    LB.SetBounds(20, 20, 464, 240);
    for I := 0 to High(FCatalog) do
      LB.Items.Add(Format('%s · %s', [FCatalog[I].DisplayName, FCatalog[I].TagLine]));
    F.ShowModal;
  finally
    F.Free;
  end;
end;

procedure THbFirstScreenPanel.OnMoreClick(Sender: TObject);
var
  Pt: TPoint;
begin
  FMiTelemetryToggle.Checked := FTelemetryEnabled;
  Pt := FBtnMore.ClientToScreen(Point(0, FBtnMore.Height));
  FMoreMenu.Popup(Pt.X, Pt.Y);
end;

procedure THbFirstScreenPanel.OnTelemetryMenuClick(Sender: TObject);
begin
  FTelemetryEnabled := not FTelemetryEnabled;
  FMiTelemetryToggle.Checked := FTelemetryEnabled;
  if Assigned(FOnTelemetryToggled) then
    FOnTelemetryToggled(Self);
end;

procedure THbFirstScreenPanel.OnPartnerDismissClick(Sender: TObject);
begin
  FPartnerDismissed := True;
  ApplyPureToolVisibility;
end;

procedure THbFirstScreenPanel.OnPrimaryBtnClick(Sender: TObject);
begin
  if Assigned(FOnPrimaryAction) then
    FOnPrimaryAction(Self);
end;

procedure THbFirstScreenPanel.KeyDown(var Key: Word; Shift: TShiftState);
begin
  inherited KeyDown(Key, Shift);
  if (Key = VK_F4) or ((Key = VK_DOWN) and (ssAlt in Shift)) then
    OnExamplesClick(Self)
  else if (Key = Ord('A')) and (ssAlt in Shift) then
    OnAiHelpClick(Self);
end;

end.
