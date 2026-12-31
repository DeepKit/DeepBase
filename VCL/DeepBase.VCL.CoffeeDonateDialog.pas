{ ============================================================================
  DeepBase.VCL.CoffeeDonateDialog - Unified Anonymous Coffee Donation Dialog

  Gate 0:
  1. 复用检查：现有最近邻是 VCL/DeepBase.VCL.LicenseAuthDialog.pas:TLicenseAuthDialog。
  2. 不复用理由：TLicenseAuthDialog 对全部 6 款永久免费工具硬拦截拒绝挂载，承载签名授权
     与 1710 行商业收银逻辑，且下游测试明文禁止其界面出现咖啡文案；本单元面向匿名自愿打赏
     （matrix.coffee_donation_v1），同时服务永久免费工具与商业软件，与订单、授权码、权益零耦合。
  3. 落位：DeepBase/VCL/DeepBase.VCL.CoffeeDonateDialog.pas（登记入 DeepBaseVCL.dpk）。
  ============================================================================ }

unit DeepBase.VCL.CoffeeDonateDialog;

interface

uses
  Winapi.Windows,
  Winapi.ShellAPI,
  System.SysUtils,
  System.StrUtils,
  System.Classes,
  System.Types,
  System.UITypes,
  System.Math,
  Vcl.Controls,
  Vcl.Forms,
  Vcl.StdCtrls,
  Vcl.ExtCtrls,
  Vcl.Graphics,
  Vcl.Imaging.pngimage,
  DeepBase.QrCode,
  DeepBase.HB.Core,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.Controls,
  DeepBase.VCL.LicenseAuthDialog,
  DeepBase.Commerce.FoundationClient;

type
  TCoffeeDonateDialog = class(TForm)
  private
    FHeader: TPanel;
    FLblTitle: TLabel;
    FLblSub: TLabel;

    FBody: TPanel;
    FLeftPanel: TPanel;
    FLblTargetCap: TLabel;
    FCmbTarget: TComboBox;
    FMicroBox: TPanel;
    FLblMicroTitle: TLabel;
    FLblMicroDesc: TLabel;
    FLblAmountCap: TLabel;
    FPresetButtons: array of THbButton;
    FBtnCustom: THbButton;
    FCustomRow: TPanel;
    FEdtCustomYuan: TEdit;
    FLblCustomHint: TLabel;
    FLblNoteCap: TLabel;
    FEdtNote: TEdit;
    FLblPayCap: TLabel;
    FBtnWechat: THbButton;
    FBtnAlipay: THbButton;
    FBtnCreateDonation: THbButton;

    FRightPanel: TPanel;
    FQrBox: TVectorQrPaintBox;
    FLblPayAmount: TLabel;
    FLblPayStatus: TLabel;
    FLblTradeNo: TLabel;
    FBtnAgain: THbButton;
    FBtnOpenWeb: THbButton;

    FBottomBar: TPanel;
    FLblDisclaimer: TLabel;
    FLblStatus: TLabel;
    FBtnClose: THbButton;

    FPollTimer: TTimer;
    FPollAttempts: Integer;
    FDialogCfg: TCoffeeDonateDialogConfig;
    FDonateCfg: TCoffeeDonateConfig;
    FLastOrder: TCoffeeDonateOrderInfo;
    FClient: TFoundationCommerceClient;
    FTargetIds: TArray<string>;
    FSelectedAmountMinor: Int64;
    FIsCustomAmount: Boolean;
    FSelectedProvider: string;
    FCurrentDonationId: string;
    FPaidThankYou: Boolean;
    FLastWebCoffeeUrl: string;

    function S(APx: Integer): Integer;
    procedure BuildUi;
    procedure ApplyThemeColors;
    procedure RebuildTargetCombo;
    procedure RebuildPresetButtons;
    procedure SetProvider(const AProvider: string);
    procedure RefreshCta;
    procedure UpdateStatus(const AMsg: string; AIsError: Boolean);
    procedure StopPolling;
    function SelectedTargetAppId: string;
    function ResolveActiveAmountMinor(out AErrMsg: string): Int64;
    procedure DoReadOnlyPollOnce;
    procedure CollectCaptionsFrom(AParent: TWinControl; var AOut: string);

    procedure OnPresetClick(Sender: TObject);
    procedure OnCustomClick(Sender: TObject);
    procedure OnCustomChanged(Sender: TObject);
    procedure OnProviderClick(Sender: TObject);
    procedure OnCreateDonationClick(Sender: TObject);
    procedure OnAgainClick(Sender: TObject);
    procedure OnOpenWebClick(Sender: TObject);
    procedure OnCloseClick(Sender: TObject);
    procedure OnFormClose(Sender: TObject; var Action: TCloseAction);
    procedure OnPollTimerTick(Sender: TObject);

    function GetQrMatrixSize: Integer;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    procedure ConfigureCoffeeDonate(const AConfig: TCoffeeDonateDialogConfig);

    function SelectPresetMinorForTest(AAmountMinor: Int64): Boolean;
    procedure SetCustomYuanForTest(const AYuanText: string);
    function SetTargetAppForTest(const AAppId: string): Boolean;
    procedure SetNoteForTest(const ANote: string);
    function TriggerCreateDonationForTest: Boolean;
    function TriggerPollOnceForTest: Boolean;
    function TriggerOpenWebCoffeeForTest: Boolean;
    function CollectVisibleCaptions: string;
    procedure SaveShowcasePng(const AFilePath: string);

    property QrMatrixSize: Integer read GetQrMatrixSize;
    property CurrentConfig: TCoffeeDonateConfig read FDonateCfg;
    property LastOrder: TCoffeeDonateOrderInfo read FLastOrder;
    property LastWebCoffeeUrl: string read FLastWebCoffeeUrl;
    property IsPaidThankYou: Boolean read FPaidThankYou;

    class function ExecuteCoffeeDonate(AOwner: TComponent;
      const AConfig: TCoffeeDonateDialogConfig): Boolean; static;
    class function ExecuteForApp(AOwner: TComponent; const AHostAppId: string;
      const AHostDisplayName: string = '';
      const ABaseUrl: string = 'https://deepkit.top'): Boolean; static;
  end;

implementation

const
  MAX_COFFEE_POLL_ATTEMPTS = 150;

function CoffeeRgb(AColor: TAlphaColor): TColor;
begin
  Result := RGB(TAlphaColorRec(AColor).R, TAlphaColorRec(AColor).G, TAlphaColorRec(AColor).B);
end;

function TCoffeeDonateDialog.S(APx: Integer): Integer;
var
  Ppi: Integer;
begin
  Ppi := CurrentPPI;
  if Ppi <= 0 then Ppi := 96;
  Result := MulDiv(APx, Ppi, 96);
end;

constructor TCoffeeDonateDialog.Create(AOwner: TComponent);
begin
  inherited CreateNew(AOwner);
  Caption := '请开发人员喝一杯咖啡 — DeepKit 深工坊';
  Width := 740;
  Height := 560;
  Position := poScreenCenter;
  BorderStyle := bsDialog;
  DoubleBuffered := True;
  StyleElements := [];
  OnClose := OnFormClose;

  FSelectedProvider := 'wechat_pay';
  FSelectedAmountMinor := 498;
  FIsCustomAmount := False;
  FPaidThankYou := False;
  FClient := nil;

  FPollTimer := TTimer.Create(Self);
  FPollTimer.Enabled := False;
  FPollTimer.Interval := 2000;
  FPollTimer.OnTimer := OnPollTimerTick;

  BuildUi;
  ApplyThemeColors;
end;

destructor TCoffeeDonateDialog.Destroy;
begin
  StopPolling;
  FreeAndNil(FClient);
  inherited Destroy;
end;

procedure TCoffeeDonateDialog.BuildUi;
begin
  FHeader := TPanel.Create(Self);
  FHeader.Parent := Self;
  FHeader.Align := alTop;
  FHeader.Height := S(74);
  FHeader.BevelOuter := bvNone;
  FHeader.ParentBackground := False;

  FLblTitle := TLabel.Create(FHeader);
  FLblTitle.Parent := FHeader;
  FLblTitle.SetBounds(S(24), S(14), S(680), S(28));
  FLblTitle.Font.Size := 15;
  FLblTitle.Font.Style := [fsBold];
  FLblTitle.Transparent := True;
  FLblTitle.Caption := '请开发人员喝一杯咖啡';

  FLblSub := TLabel.Create(FHeader);
  FLblSub.Parent := FHeader;
  FLblSub.SetBounds(S(24), S(44), S(680), S(22));
  FLblSub.Font.Size := 9;
  FLblSub.Transparent := True;
  FLblSub.Caption := '纯属心意，不解锁隐藏功能、不绑定任何软件授权、没有自动续费。';

  FBottomBar := TPanel.Create(Self);
  FBottomBar.Parent := Self;
  FBottomBar.Align := alBottom;
  FBottomBar.Height := S(58);
  FBottomBar.BevelOuter := bvNone;
  FBottomBar.ParentBackground := False;

  FLblDisclaimer := TLabel.Create(FBottomBar);
  FLblDisclaimer.Parent := FBottomBar;
  FLblDisclaimer.SetBounds(S(20), S(8), S(590), S(18));
  FLblDisclaimer.Font.Size := 8;
  FLblDisclaimer.Transparent := True;
  FLblDisclaimer.Caption := '打赏不走商品订单系统、不产生软件权益。支付由官方渠道完成，本机与本站均不保存支付信息。';

  FLblStatus := TLabel.Create(FBottomBar);
  FLblStatus.Parent := FBottomBar;
  FLblStatus.SetBounds(S(20), S(29), S(590), S(20));
  FLblStatus.Font.Size := 9;
  FLblStatus.Transparent := True;
  FLblStatus.Caption := '感谢支持免费桌面工具与 AI 额度重置实时看板';

  FBtnClose := THbButton.Create(FBottomBar);
  FBtnClose.Parent := FBottomBar;
  FBtnClose.Kind := bkGhost;
  FBtnClose.Size := bsS;
  FBtnClose.Caption := '关闭';
  FBtnClose.SetBounds(S(636), S(15), S(82), S(28));
  FBtnClose.OnClick := OnCloseClick;

  FBody := TPanel.Create(Self);
  FBody.Parent := Self;
  FBody.Align := alClient;
  FBody.BevelOuter := bvNone;
  FBody.ParentBackground := False;

  FLeftPanel := TPanel.Create(FBody);
  FLeftPanel.Parent := FBody;
  FLeftPanel.SetBounds(S(16), S(12), S(412), S(396));
  FLeftPanel.BevelOuter := bvNone;
  FLeftPanel.ParentBackground := False;

  FLblTargetCap := TLabel.Create(FLeftPanel);
  FLblTargetCap.Parent := FLeftPanel;
  FLblTargetCap.SetBounds(S(12), S(10), S(200), S(18));
  FLblTargetCap.Font.Size := 9;
  FLblTargetCap.Font.Style := [fsBold];
  FLblTargetCap.Transparent := True;
  FLblTargetCap.Caption := '这杯咖啡请给';

  FCmbTarget := TComboBox.Create(FLeftPanel);
  FCmbTarget.Parent := FLeftPanel;
  FCmbTarget.Style := csDropDownList;
  FCmbTarget.SetBounds(S(12), S(30), S(388), S(26));

  FMicroBox := TPanel.Create(FLeftPanel);
  FMicroBox.Parent := FLeftPanel;
  FMicroBox.SetBounds(S(12), S(64), S(388), S(54));
  FMicroBox.BevelOuter := bvNone;
  FMicroBox.ParentBackground := False;

  FLblMicroTitle := TLabel.Create(FMicroBox);
  FLblMicroTitle.Parent := FMicroBox;
  FLblMicroTitle.SetBounds(S(10), S(6), S(368), S(18));
  FLblMicroTitle.Font.Size := 9;
  FLblMicroTitle.Font.Style := [fsBold];
  FLblMicroTitle.Transparent := True;
  FLblMicroTitle.Caption := '纯粹支持者轻量档 · 0.98 元挂耳 / 4.98 元美式';

  FLblMicroDesc := TLabel.Create(FMicroBox);
  FLblMicroDesc.Parent := FMicroBox;
  FLblMicroDesc.SetBounds(S(10), S(25), S(368), S(24));
  FLblMicroDesc.Font.Size := 8;
  FLblMicroDesc.WordWrap := True;
  FLblMicroDesc.Transparent := True;
  FLblMicroDesc.Caption := '纯粹感谢与支持作者持续独立维护免费工具与 AI 额度重置实时看板。';

  FLblAmountCap := TLabel.Create(FLeftPanel);
  FLblAmountCap.Parent := FLeftPanel;
  FLblAmountCap.SetBounds(S(12), S(128), S(200), S(18));
  FLblAmountCap.Font.Size := 9;
  FLblAmountCap.Font.Style := [fsBold];
  FLblAmountCap.Transparent := True;
  FLblAmountCap.Caption := '选一档金额';

  FCustomRow := TPanel.Create(FLeftPanel);
  FCustomRow.Parent := FLeftPanel;
  FCustomRow.SetBounds(S(12), S(222), S(388), S(30));
  FCustomRow.BevelOuter := bvNone;
  FCustomRow.ParentBackground := False;
  FCustomRow.Visible := False;

  FEdtCustomYuan := TEdit.Create(FCustomRow);
  FEdtCustomYuan.Parent := FCustomRow;
  FEdtCustomYuan.SetBounds(0, S(2), S(160), S(24));
  FEdtCustomYuan.TextHint := '输入金额（元）';
  FEdtCustomYuan.OnChange := OnCustomChanged;

  FLblCustomHint := TLabel.Create(FCustomRow);
  FLblCustomHint.Parent := FCustomRow;
  FLblCustomHint.SetBounds(S(170), S(6), S(210), S(18));
  FLblCustomHint.Font.Size := 8;
  FLblCustomHint.Transparent := True;
  FLblCustomHint.Caption := '范围：0.98 元 – 9999.00 元';

  FLblNoteCap := TLabel.Create(FLeftPanel);
  FLblNoteCap.Parent := FLeftPanel;
  FLblNoteCap.SetBounds(S(12), S(258), S(200), S(18));
  FLblNoteCap.Font.Size := 9;
  FLblNoteCap.Font.Style := [fsBold];
  FLblNoteCap.Transparent := True;
  FLblNoteCap.Caption := '留句话（可选）';

  FEdtNote := TEdit.Create(FLeftPanel);
  FEdtNote.Parent := FLeftPanel;
  FEdtNote.MaxLength := 200;
  FEdtNote.SetBounds(S(12), S(278), S(388), S(24));
  FEdtNote.TextHint := '例如：工具很顺手，继续加油！';

  FLblPayCap := TLabel.Create(FLeftPanel);
  FLblPayCap.Parent := FLeftPanel;
  FLblPayCap.SetBounds(S(12), S(310), S(120), S(18));
  FLblPayCap.Font.Size := 9;
  FLblPayCap.Font.Style := [fsBold];
  FLblPayCap.Transparent := True;
  FLblPayCap.Caption := '支付方式';

  FBtnWechat := THbButton.Create(FLeftPanel);
  FBtnWechat.Parent := FLeftPanel;
  FBtnWechat.Kind := bkPrimary;
  FBtnWechat.Size := bsS;
  FBtnWechat.Caption := '微信支付';
  FBtnWechat.SetBounds(S(12), S(330), S(112), S(28));
  FBtnWechat.OnClick := OnProviderClick;

  FBtnAlipay := THbButton.Create(FLeftPanel);
  FBtnAlipay.Parent := FLeftPanel;
  FBtnAlipay.Kind := bkSoft;
  FBtnAlipay.Size := bsS;
  FBtnAlipay.Caption := '支付宝（即将上线）';
  FBtnAlipay.Enabled := False;
  FBtnAlipay.SetBounds(S(132), S(330), S(148), S(28));
  FBtnAlipay.OnClick := OnProviderClick;

  FBtnCreateDonation := THbButton.Create(FLeftPanel);
  FBtnCreateDonation.Parent := FLeftPanel;
  FBtnCreateDonation.Kind := bkPrimary;
  FBtnCreateDonation.Size := bsS;
  FBtnCreateDonation.Caption := '请这一杯 · 4.98 元';
  FBtnCreateDonation.SetBounds(S(12), S(364), S(388), S(30));
  FBtnCreateDonation.OnClick := OnCreateDonationClick;

  FRightPanel := TPanel.Create(FBody);
  FRightPanel.Parent := FBody;
  FRightPanel.SetBounds(S(444), S(12), S(278), S(396));
  FRightPanel.BevelOuter := bvNone;
  FRightPanel.ParentBackground := False;

  FQrBox := TVectorQrPaintBox.Create(FRightPanel);
  FQrBox.Parent := FRightPanel;
  FQrBox.SetBounds(S(42), S(24), S(194), S(194));

  FLblPayAmount := TLabel.Create(FRightPanel);
  FLblPayAmount.Parent := FRightPanel;
  FLblPayAmount.Alignment := taCenter;
  FLblPayAmount.AutoSize := False;
  FLblPayAmount.SetBounds(S(14), S(226), S(250), S(32));
  FLblPayAmount.Font.Size := 16;
  FLblPayAmount.Font.Style := [fsBold];
  FLblPayAmount.Transparent := True;
  FLblPayAmount.Caption := '4.98 元';

  FLblPayStatus := TLabel.Create(FRightPanel);
  FLblPayStatus.Parent := FRightPanel;
  FLblPayStatus.Alignment := taCenter;
  FLblPayStatus.AutoSize := False;
  FLblPayStatus.WordWrap := True;
  FLblPayStatus.SetBounds(S(14), S(260), S(250), S(36));
  FLblPayStatus.Font.Size := 9;
  FLblPayStatus.Transparent := True;
  FLblPayStatus.Caption := '点左侧「请这一杯」生成收款码';

  FLblTradeNo := TLabel.Create(FRightPanel);
  FLblTradeNo.Parent := FRightPanel;
  FLblTradeNo.Alignment := taCenter;
  FLblTradeNo.AutoSize := False;
  FLblTradeNo.WordWrap := True;
  FLblTradeNo.SetBounds(S(14), S(298), S(250), S(24));
  FLblTradeNo.Font.Size := 8;
  FLblTradeNo.Transparent := True;
  FLblTradeNo.Caption := '';

  FBtnAgain := THbButton.Create(FRightPanel);
  FBtnAgain.Parent := FRightPanel;
  FBtnAgain.Kind := bkSoft;
  FBtnAgain.Size := bsS;
  FBtnAgain.Caption := '再来一杯';
  FBtnAgain.Visible := False;
  FBtnAgain.SetBounds(S(24), S(328), S(230), S(28));
  FBtnAgain.OnClick := OnAgainClick;

  FBtnOpenWeb := THbButton.Create(FRightPanel);
  FBtnOpenWeb.Parent := FRightPanel;
  FBtnOpenWeb.Kind := bkGhost;
  FBtnOpenWeb.Size := bsS;
  FBtnOpenWeb.Caption := '在浏览器打开官网咖啡页';
  FBtnOpenWeb.SetBounds(S(24), S(362), S(230), S(26));
  FBtnOpenWeb.OnClick := OnOpenWebClick;
end;

procedure TCoffeeDonateDialog.ApplyThemeColors;
var
  T: THbTokens;
begin
  T := THbTheme.Tokens;
  Color := CoffeeRgb(T.SurfaceAlt);
  FHeader.Color := CoffeeRgb(T.Surface);
  FBody.Color := CoffeeRgb(T.SurfaceAlt);
  FLeftPanel.Color := CoffeeRgb(T.Surface);
  FMicroBox.Color := CoffeeRgb(T.SurfaceAlt);
  FCustomRow.Color := CoffeeRgb(T.Surface);
  FRightPanel.Color := CoffeeRgb(T.Surface);
  FBottomBar.Color := CoffeeRgb(T.Surface);

  FLblTitle.Font.Color := CoffeeRgb(T.Ink);
  FLblSub.Font.Color := CoffeeRgb(T.InkMuted);
  FLblTargetCap.Font.Color := CoffeeRgb(T.Ink);
  FLblMicroTitle.Font.Color := CoffeeRgb(T.Primary);
  FLblMicroDesc.Font.Color := CoffeeRgb(T.InkMuted);
  FLblAmountCap.Font.Color := CoffeeRgb(T.Ink);
  FLblCustomHint.Font.Color := CoffeeRgb(T.InkMuted);
  FLblNoteCap.Font.Color := CoffeeRgb(T.Ink);
  FLblPayCap.Font.Color := CoffeeRgb(T.Ink);
  FLblPayAmount.Font.Color := CoffeeRgb(T.Primary);
  FLblPayStatus.Font.Color := CoffeeRgb(T.InkMuted);
  FLblTradeNo.Font.Color := CoffeeRgb(T.InkMuted);
  FLblDisclaimer.Font.Color := CoffeeRgb(T.InkMuted);
  FLblStatus.Font.Color := CoffeeRgb(T.Success);
end;

procedure TCoffeeDonateDialog.RebuildTargetCombo;
var
  I, SelIdx: Integer;
  DefId, AppId: string;
begin
  FCmbTarget.Items.Clear;
  DefId := IfThen(FDonateCfg.DefaultTarget <> '', FDonateCfg.DefaultTarget, 'deep_team');
  SetLength(FTargetIds, 1 + Length(FDonateCfg.SelectableApps));
  FTargetIds[0] := DefId;
  FCmbTarget.Items.Add(IfThen(FDonateCfg.DefaultTargetLabel <> '',
    FDonateCfg.DefaultTargetLabel, 'Deep 全家桶团队'));
  SelIdx := 0;
  for I := 0 to High(FDonateCfg.SelectableApps) do
  begin
    AppId := FDonateCfg.SelectableApps[I];
    FTargetIds[I + 1] := AppId;
    FCmbTarget.Items.Add(TFoundationCommerceClient.OfficialProductDisplayName(AppId));
    if AppId = FDonateCfg.SelectedTarget then
      SelIdx := I + 1;
  end;
  FCmbTarget.ItemIndex := SelIdx;
end;

procedure TCoffeeDonateDialog.RebuildPresetButtons;
var
  I, Col, Row, BtnW, BtnH, GapX, GapY: Integer;
  Btn: THbButton;
begin
  for I := 0 to High(FPresetButtons) do
    FreeAndNil(FPresetButtons[I]);
  SetLength(FPresetButtons, 0);
  FreeAndNil(FBtnCustom);

  BtnW := S(92);
  BtnH := S(30);
  GapX := S(6);
  GapY := S(6);
  SetLength(FPresetButtons, Length(FDonateCfg.PresetAmountsMinor));
  for I := 0 to High(FDonateCfg.PresetAmountsMinor) do
  begin
    Col := I mod 4;
    Row := I div 4;
    Btn := THbButton.Create(FLeftPanel);
    Btn.Parent := FLeftPanel;
    Btn.Size := bsS;
    if (not FIsCustomAmount) and (FDonateCfg.PresetAmountsMinor[I] = FSelectedAmountMinor) then
      Btn.Kind := bkPrimary
    else
      Btn.Kind := bkSoft;
    Btn.Caption := TFoundationCommerceClient.CoffeePresetTierLabel(FDonateCfg.PresetAmountsMinor[I]);
    Btn.Tag := I;
    Btn.SetBounds(S(12) + Col * (BtnW + GapX), S(148) + Row * (BtnH + GapY), BtnW, BtnH);
    Btn.OnClick := OnPresetClick;
    FPresetButtons[I] := Btn;
  end;

  I := Length(FDonateCfg.PresetAmountsMinor);
  Col := I mod 4;
  Row := I div 4;
  FBtnCustom := THbButton.Create(FLeftPanel);
  FBtnCustom.Parent := FLeftPanel;
  FBtnCustom.Size := bsS;
  if FIsCustomAmount then FBtnCustom.Kind := bkPrimary else FBtnCustom.Kind := bkSoft;
  FBtnCustom.Caption := '其它金额';
  FBtnCustom.Visible := FDonateCfg.AllowCustomAmount;
  FBtnCustom.SetBounds(S(12) + Col * (BtnW + GapX), S(148) + Row * (BtnH + GapY), BtnW, BtnH);
  FBtnCustom.OnClick := OnCustomClick;

  FLblCustomHint.Caption := Format('范围：%.2f 元 – %.2f 元',
    [Max(1, FDonateCfg.MinMinor) / 100.0,
     IfThen(FDonateCfg.MaxMinor > 0, FDonateCfg.MaxMinor, 999900) / 100.0]);
end;

procedure TCoffeeDonateDialog.SetProvider(const AProvider: string);
var
  WantAli: Boolean;
begin
  WantAli := SameText(AProvider, 'alipay') and FDonateCfg.AlipayEnabled;
  if WantAli then FSelectedProvider := 'alipay' else FSelectedProvider := 'wechat_pay';
  if FSelectedProvider = 'wechat_pay' then
  begin
    FBtnWechat.Kind := bkPrimary;
    FBtnAlipay.Kind := bkSoft;
  end
  else
  begin
    FBtnWechat.Kind := bkSoft;
    FBtnAlipay.Kind := bkPrimary;
  end;
  FBtnWechat.Enabled := FDonateCfg.WechatEnabled or FDonateCfg.IsOfflineFallback;
  FBtnAlipay.Enabled := FDonateCfg.AlipayEnabled;
  if FDonateCfg.AlipayEnabled then
    FBtnAlipay.Caption := '支付宝'
  else
    FBtnAlipay.Caption := '支付宝（即将上线）';
end;

function TCoffeeDonateDialog.SelectedTargetAppId: string;
var
  Idx: Integer;
begin
  Idx := FCmbTarget.ItemIndex;
  if (Idx >= 0) and (Idx <= High(FTargetIds)) then
    Result := FTargetIds[Idx]
  else
    Result := IfThen(FDonateCfg.DefaultTarget <> '', FDonateCfg.DefaultTarget, 'deep_team');
end;

function TCoffeeDonateDialog.ResolveActiveAmountMinor(out AErrMsg: string): Int64;
var
  YuanVal: Double;
  FS: TFormatSettings;
  EffMin, EffMax: Int64;
begin
  AErrMsg := '';
  EffMin := Max(1, FDonateCfg.MinMinor);
  if FDonateCfg.MaxMinor > 0 then EffMax := FDonateCfg.MaxMinor else EffMax := 999900;
  if FIsCustomAmount then
  begin
    FS := TFormatSettings.Create('en-US');
    if not TryStrToFloat(Trim(FEdtCustomYuan.Text), YuanVal, FS) then
    begin
      AErrMsg := '请输入有效的自定义金额';
      Exit(0);
    end;
    Result := Round(YuanVal * 100.0);
  end
  else
    Result := FSelectedAmountMinor;

  if (Result < EffMin) or (Result > EffMax) then
  begin
    AErrMsg := Format('金额须在 %.2f 元至 %.2f 元之间', [EffMin / 100.0, EffMax / 100.0]);
    Exit(0);
  end;
end;

procedure TCoffeeDonateDialog.RefreshCta;
var
  Amt: Int64;
  Err: string;
  I: Integer;
begin
  for I := 0 to High(FPresetButtons) do
    if (not FIsCustomAmount) and (I <= High(FDonateCfg.PresetAmountsMinor)) and
       (FDonateCfg.PresetAmountsMinor[I] = FSelectedAmountMinor) then
      FPresetButtons[I].Kind := bkPrimary
    else
      FPresetButtons[I].Kind := bkSoft;
  if FBtnCustom <> nil then
    if FIsCustomAmount then FBtnCustom.Kind := bkPrimary else FBtnCustom.Kind := bkSoft;
  FCustomRow.Visible := FIsCustomAmount and FDonateCfg.AllowCustomAmount;

  Amt := ResolveActiveAmountMinor(Err);
  if Amt > 0 then
  begin
    FLblPayAmount.Caption := Format('%.2f 元', [Amt / 100.0]);
    if FDonateCfg.IsOfflineFallback then
    begin
      FBtnCreateDonation.Enabled := False;
      FBtnCreateDonation.Caption := Format('当前离线（参考 %.2f 元）', [Amt / 100.0]);
    end
    else
    begin
      FBtnCreateDonation.Enabled := FDonateCfg.WechatEnabled or FDonateCfg.AlipayEnabled;
      FBtnCreateDonation.Caption := Format('请这一杯 · %.2f 元', [Amt / 100.0]);
    end;
  end
  else
  begin
    FLblPayAmount.Caption := '请输入有效金额';
    FBtnCreateDonation.Enabled := False;
    FBtnCreateDonation.Caption := '请这一杯';
  end;
end;

procedure TCoffeeDonateDialog.UpdateStatus(const AMsg: string; AIsError: Boolean);
var
  T: THbTokens;
begin
  T := THbTheme.Tokens;
  FLblStatus.Caption := AMsg;
  if AIsError then
    FLblStatus.Font.Color := CoffeeRgb(T.Danger)
  else
    FLblStatus.Font.Color := CoffeeRgb(T.Success);
end;

procedure TCoffeeDonateDialog.StopPolling;
begin
  if FPollTimer <> nil then
    FPollTimer.Enabled := False;
end;

procedure TCoffeeDonateDialog.ConfigureCoffeeDonate(const AConfig: TCoffeeDonateDialogConfig);
var
  BaseUrl: string;
begin
  StopPolling;
  FDialogCfg := AConfig;
  FCurrentDonationId := '';
  FPaidThankYou := False;
  FLastOrder := Default(TCoffeeDonateOrderInfo);
  FLastWebCoffeeUrl := '';
  FQrBox.Payload := '';
  FLblTradeNo.Caption := '';
  FBtnAgain.Visible := False;

  BaseUrl := Trim(AConfig.BaseUrl);
  if BaseUrl = '' then BaseUrl := 'https://deepkit.top';
  FreeAndNil(FClient);
  FClient := TFoundationCommerceClient.Create(BaseUrl, AConfig.Transport);

  FDonateCfg := FClient.FetchCoffeeDonateConfig(AConfig.HostAppId);
  if Trim(FDonateCfg.Title) <> '' then
  begin
    FLblTitle.Caption := FDonateCfg.Title;
    if Trim(AConfig.HostDisplayName) <> '' then
      Caption := FDonateCfg.Title + ' — ' + Trim(AConfig.HostDisplayName)
    else
      Caption := FDonateCfg.Title + ' — DeepKit 深工坊';
  end;

  FIsCustomAmount := False;
  if AConfig.DefaultAmountMinor > 0 then
    FSelectedAmountMinor := AConfig.DefaultAmountMinor
  else
    FSelectedAmountMinor := 498;
  FEdtCustomYuan.Text := '';
  FEdtNote.Text := '';

  RebuildTargetCombo;
  RebuildPresetButtons;
  SetProvider('wechat_pay');
  RefreshCta;

  if FDonateCfg.IsOfflineFallback then
  begin
    FLblPayStatus.Caption := '当前离线，档位仅供参考；联网后即可扫码支持';
    UpdateStatus('当前离线，无法生成收款码，您也可稍后联网或在浏览器打开官网咖啡页。', True);
  end
  else
  begin
    FLblPayStatus.Caption := '点左侧「请这一杯」生成收款码';
    UpdateStatus('无需登录，纯属自愿支持；本页面与软件授权完全隔离。', False);
  end;
end;

procedure TCoffeeDonateDialog.OnPresetClick(Sender: TObject);
var
  Idx: Integer;
begin
  Idx := (Sender as TComponent).Tag;
  if (Idx < 0) or (Idx > High(FDonateCfg.PresetAmountsMinor)) then Exit;
  FIsCustomAmount := False;
  FSelectedAmountMinor := FDonateCfg.PresetAmountsMinor[Idx];
  RefreshCta;
end;

procedure TCoffeeDonateDialog.OnCustomClick(Sender: TObject);
begin
  if not FDonateCfg.AllowCustomAmount then Exit;
  FIsCustomAmount := True;
  RefreshCta;
  if FEdtCustomYuan.CanFocus then FEdtCustomYuan.SetFocus;
end;

procedure TCoffeeDonateDialog.OnCustomChanged(Sender: TObject);
begin
  if FIsCustomAmount then RefreshCta;
end;

procedure TCoffeeDonateDialog.OnProviderClick(Sender: TObject);
begin
  if Sender = FBtnAlipay then SetProvider('alipay') else SetProvider('wechat_pay');
end;

procedure TCoffeeDonateDialog.OnCreateDonationClick(Sender: TObject);
begin
  TriggerCreateDonationForTest;
end;

function TCoffeeDonateDialog.TriggerCreateDonationForTest: Boolean;
var
  Amt: Int64;
  Err, Payload: string;
begin
  Result := False;
  if FClient = nil then Exit;
  if FDonateCfg.IsOfflineFallback then
  begin
    UpdateStatus('当前离线，无法生成收款码，请联网后再试。', True);
    Exit;
  end;
  Amt := ResolveActiveAmountMinor(Err);
  if Amt <= 0 then
  begin
    UpdateStatus(Err, True);
    Exit;
  end;
  StopPolling;
  FPaidThankYou := False;
  FLastOrder := FClient.CreateCoffeeDonationOrder(
    SelectedTargetAppId, FSelectedProvider, Amt, FEdtNote.Text, FDonateCfg);
  if not FLastOrder.Ok then
  begin
    UpdateStatus(FLastOrder.ErrorMessage, True);
    Exit;
  end;
  FCurrentDonationId := FLastOrder.DonationId;
  FLblPayAmount.Caption := Format('%.2f 元', [FLastOrder.AmountMinor / 100.0]);
  FLblTradeNo.Caption := FLastOrder.OutTradeNo;
  Payload := IfThen(FLastOrder.QrCodeData <> '', FLastOrder.QrCodeData, FLastOrder.PayUrl);
  FQrBox.Payload := Payload;
  FBtnAgain.Visible := True;
  if Payload <> '' then
    FLblPayStatus.Caption := '等待扫码支付'
  else
    FLblPayStatus.Caption := '未配置商户号，订单已创建（联调模式）';
  UpdateStatus('打赏单已生成，请使用手机扫码支持（不产生任何软件权益）。', False);
  FPollAttempts := 0;
  FPollTimer.Interval := 2000;
  FPollTimer.Enabled := True;
  Result := True;
end;

procedure TCoffeeDonateDialog.DoReadOnlyPollOnce;
var
  Poll: TCoffeeDonatePollInfo;
begin
  if (FClient = nil) or (FCurrentDonationId = '') then Exit;
  Inc(FPollAttempts);
  if FPollAttempts >= MAX_COFFEE_POLL_ATTEMPTS then
  begin
    StopPolling;
    FLblPayStatus.Caption := '等待超时，请勿重复支付；如需再支持可点「再来一杯」';
    Exit;
  end;
  Poll := FClient.PollCoffeeDonationReadOnly(FCurrentDonationId);
  if not Poll.Ok then
  begin
    FLblPayStatus.Caption := '查询稍后自动重试，请勿重复支付';
    Exit;
  end;
  if Poll.Status = 'paid' then
  begin
    StopPolling;
    FPaidThankYou := True;
    FLblPayStatus.Caption := '已收到咖啡，谢谢支持！';
    UpdateStatus('已收到您的咖啡支持，谢谢鼓励团队持续维护！', False);
    Exit;
  end;
  if (Poll.Status = 'failed') or (Poll.Status = 'refunded') then
  begin
    StopPolling;
    FLblPayStatus.Caption := '该笔打赏未完成或已退回';
    UpdateStatus('该笔打赏未完成或已退回。', True);
    Exit;
  end;
  FLblPayStatus.Caption := '等待扫码支付';
end;

procedure TCoffeeDonateDialog.OnPollTimerTick(Sender: TObject);
begin
  DoReadOnlyPollOnce;
end;

procedure TCoffeeDonateDialog.OnAgainClick(Sender: TObject);
begin
  StopPolling;
  FCurrentDonationId := '';
  FPaidThankYou := False;
  FLastOrder := Default(TCoffeeDonateOrderInfo);
  FQrBox.Payload := '';
  FLblTradeNo.Caption := '';
  FEdtNote.Text := '';
  FBtnAgain.Visible := False;
  FLblPayStatus.Caption := '点左侧「请这一杯」生成收款码';
  RefreshCta;
end;

procedure TCoffeeDonateDialog.OnOpenWebClick(Sender: TObject);
begin
  TriggerOpenWebCoffeeForTest;
end;

function TCoffeeDonateDialog.TriggerOpenWebCoffeeForTest: Boolean;
var
  Url: string;
begin
  Result := False;
  Url := TFoundationCommerceClient.BuildCoffeeWebUrl(FDialogCfg.BaseUrl, SelectedTargetAppId);
  if not TFoundationCommerceClient.IsSafeCashierExternalUrl(Url) then
  begin
    UpdateStatus('官网链接校验未通过，已拦截打开', True);
    Exit;
  end;
  FLastWebCoffeeUrl := Url;
  if not FDialogCfg.SuppressExternalBrowser then
    ShellExecuteW(Handle, 'open', PChar(Url), nil, nil, SW_SHOWNORMAL);
  UpdateStatus('已准备好官网咖啡页链接', False);
  Result := True;
end;

procedure TCoffeeDonateDialog.OnCloseClick(Sender: TObject);
begin
  StopPolling;
  if FPaidThankYou then ModalResult := mrOk else ModalResult := mrCancel;
end;

procedure TCoffeeDonateDialog.OnFormClose(Sender: TObject; var Action: TCloseAction);
begin
  StopPolling;
end;

function TCoffeeDonateDialog.SelectPresetMinorForTest(AAmountMinor: Int64): Boolean;
var
  I: Integer;
begin
  Result := False;
  for I := 0 to High(FDonateCfg.PresetAmountsMinor) do
    if FDonateCfg.PresetAmountsMinor[I] = AAmountMinor then
    begin
      FIsCustomAmount := False;
      FSelectedAmountMinor := AAmountMinor;
      RefreshCta;
      Exit(True);
    end;
end;

procedure TCoffeeDonateDialog.SetCustomYuanForTest(const AYuanText: string);
begin
  if not FDonateCfg.AllowCustomAmount then Exit;
  FIsCustomAmount := True;
  FEdtCustomYuan.Text := AYuanText;
  RefreshCta;
end;

function TCoffeeDonateDialog.SetTargetAppForTest(const AAppId: string): Boolean;
var
  I: Integer;
  Clean: string;
begin
  Result := False;
  Clean := LowerCase(Trim(AAppId));
  for I := 0 to High(FTargetIds) do
    if FTargetIds[I] = Clean then
    begin
      FCmbTarget.ItemIndex := I;
      Exit(True);
    end;
end;

procedure TCoffeeDonateDialog.SetNoteForTest(const ANote: string);
begin
  FEdtNote.Text := ANote;
end;

function TCoffeeDonateDialog.TriggerPollOnceForTest: Boolean;
begin
  DoReadOnlyPollOnce;
  Result := FPaidThankYou;
end;

function TCoffeeDonateDialog.GetQrMatrixSize: Integer;
begin
  if FQrBox <> nil then Result := FQrBox.LastMatrixSize else Result := 0;
end;

procedure TCoffeeDonateDialog.CollectCaptionsFrom(AParent: TWinControl; var AOut: string);
var
  I: Integer;
  C: TControl;
begin
  for I := 0 to AParent.ControlCount - 1 do
  begin
    C := AParent.Controls[I];
    if C is TLabel then
      AOut := AOut + ' ' + TLabel(C).Caption
    else if C is THbButton then
      AOut := AOut + ' ' + THbButton(C).Caption
    else if C is TEdit then
      AOut := AOut + ' ' + TEdit(C).TextHint
    else if C is TComboBox then
      AOut := AOut + ' ' + TComboBox(C).Items.Text;
    if C is TWinControl then
      CollectCaptionsFrom(TWinControl(C), AOut);
  end;
end;

function TCoffeeDonateDialog.CollectVisibleCaptions: string;
begin
  Result := Caption;
  CollectCaptionsFrom(Self, Result);
end;

procedure TCoffeeDonateDialog.SaveShowcasePng(const AFilePath: string);
var
  Bmp: TBitmap;
  Png: TPngImage;
begin
  HandleNeeded;
  Bmp := TBitmap.Create;
  Png := TPngImage.Create;
  try
    Bmp.PixelFormat := pf24bit;
    Bmp.SetSize(Width, Height);
    PaintTo(Bmp.Canvas, 0, 0);
    Png.Assign(Bmp);
    Png.SaveToFile(AFilePath);
  finally
    Png.Free;
    Bmp.Free;
  end;
end;

class function TCoffeeDonateDialog.ExecuteCoffeeDonate(AOwner: TComponent;
  const AConfig: TCoffeeDonateDialogConfig): Boolean;
var
  Dlg: TCoffeeDonateDialog;
begin
  if AConfig.IsAmbientTrigger and
     (not TFoundationCommerceClient.ShouldShowAmbientCoffeeEntry(
       AConfig.PureToolMode, AConfig.HostAppId)) then
    Exit(False);
  Dlg := TCoffeeDonateDialog.Create(AOwner);
  try
    Dlg.ConfigureCoffeeDonate(AConfig);
    Dlg.ShowModal;
    Result := Dlg.FPaidThankYou;
  finally
    Dlg.Free;
  end;
end;

class function TCoffeeDonateDialog.ExecuteForApp(AOwner: TComponent;
  const AHostAppId, AHostDisplayName, ABaseUrl: string): Boolean;
var
  Cfg: TCoffeeDonateDialogConfig;
begin
  Cfg := Default(TCoffeeDonateDialogConfig);
  Cfg.HostAppId := AHostAppId;
  Cfg.HostDisplayName := AHostDisplayName;
  Cfg.BaseUrl := ABaseUrl;
  Cfg.DefaultAmountMinor := 498;
  Cfg.PureToolMode := False;
  Cfg.IsAmbientTrigger := False;
  Cfg.SuppressExternalBrowser := False;
  Result := ExecuteCoffeeDonate(AOwner, Cfg);
end;

end.
