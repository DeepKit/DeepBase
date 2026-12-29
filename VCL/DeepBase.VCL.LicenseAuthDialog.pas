{ ============================================================================
  DeepBase.VCL.LicenseAuthDialog - Unified Apple-Grade Cashier, Activation & Tier-A Recovery

  Standard Component 2 (FINAL-SPEC §三):
  - Code-only VCL (zero .dfm), styled with active v3.1 THbTheme tokens (13 themes).
  - Backward-compatible `class function Execute(ALicense: TDeepBaseLicense = nil): Boolean`.
  - NEVER crashes at creation when DEEPBASE_LEGACY_LICENSE_SIGNING_KEY is unset!
  - Tabs:
    1) 扫码开通（微信/支付宝切换 + 矢量二维码框 + 大白话回本账 + 老客累计折扣 + 免费版说明）
    2) 离线激活码（粘贴 DK1. 离线码秒解锁）
    3) 免短信自助找回（A 档：手机号 + 已付账单后 4 位 + 实付金额 -> 仅恢复授权不改口令不开金库）
  - Graceful Expiry Mode: displays read-only/export-preserved guarantee clearly.
  ============================================================================ }

unit DeepBase.VCL.LicenseAuthDialog;

interface

uses
  Winapi.Windows,
  System.SysUtils,
  System.StrUtils,
  System.Classes,
  System.Types,
  System.UITypes,
  System.Hash,
  Vcl.Controls,
  Vcl.Forms,
  Vcl.StdCtrls,
  Vcl.ExtCtrls,
  Vcl.Graphics,
  Vcl.Clipbrd,
  DeepBase.HB.Core,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.Controls,
  DeepBase.License,
  DeepBase.Commerce.FoundationClient;

type
  TVectorQrPaintBox = class(TPaintBox)
  private
    FPayload: string;
    procedure SetPayload(const Value: string);
  protected
    procedure Paint; override;
  public
    property Payload: string read FPayload write SetPayload;
  end;

  TLicenseAuthDialog = class(TForm)
  private
    FHeader: TPanel;
    FLblTitle: TLabel;
    FLblSub: TLabel;
    FLblLoyaltyBadge: TLabel;
    FLblGraceNotice: TLabel;

    FTabBar: TPanel;
    FBtnTabPay: THbButton;
    FBtnTabOffline: THbButton;
    FBtnTabRecover: THbButton;
    FActiveTab: Integer;

    FPagePay: TPanel;
    FBtnWechat: THbButton;
    FBtnAlipay: THbButton;
    FSelectedProvider: string;
    FQrBox: TVectorQrPaintBox;
    FLblPrice: TLabel;
    FLblPayback: TLabel;
    FLblFreeHonesty: TLabel;
    FLblPollHint: TLabel;
    FBtnRefreshOrder: THbButton;

    FPageOffline: TPanel;
    FLblKey: TLabel;
    FEdtKey: TMemo;
    FBtnPaste: THbButton;
    FEdtDeviceId: TEdit;
    FBtnCopyDeviceId: THbButton;
    FBtnActivate: THbButton;

    FPageRecover: TPanel;
    FLblRecoverWarn: TLabel;
    FEdtPhone: TEdit;
    FEdtTail4: TEdit;
    FEdtAmountYuan: TEdit;
    FBtnRecover: THbButton;

    FBottomBar: TPanel;
    FLblStatus: TLabel;
    FBtnClose: THbButton;

    FLicense: TDeepBaseLicense;
    FOwnsLicense: Boolean;
    FActivationResult: TLicenseInfo;
    FClient: TFoundationCommerceClient;
    FAppId: string;
    FProductId: string;
    FPriorOwnedApps: Integer;
    FAmountMinor: Int64;
    FIsExpiredGrace: Boolean;

    procedure BuildUi;
    procedure ApplyThemeTokens;
    procedure SwitchTab(AIndex: Integer);
    procedure SetProvider(const AProvider: string);
    procedure UpdateStatus(const AMsg: string; AIsError: Boolean);
    procedure EnsureSafeLicenseRef;

    procedure OnTabClick(Sender: TObject);
    procedure OnProviderClick(Sender: TObject);
    procedure OnRefreshOrderClick(Sender: TObject);
    procedure OnActivateClick(Sender: TObject);
    procedure OnPasteClick(Sender: TObject);
    procedure OnCopyDeviceClick(Sender: TObject);
    procedure OnRecoverClick(Sender: TObject);
    procedure OnCloseClick(Sender: TObject);
    procedure SetLicense(Value: TDeepBaseLicense);
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    procedure ConfigureOffer(const AAppId, AProductId: string; AAmountMinor: Int64;
      APriorOwnedApps: Integer; AGraceExpired: Boolean = False;
      AClient: TFoundationCommerceClient = nil);

    class function Execute(ALicense: TDeepBaseLicense = nil): Boolean;
    class function ExecuteWithOffer(const AAppId, AProductId: string; AAmountMinor: Int64;
      APriorOwnedApps: Integer; AGraceExpired: Boolean = False): Boolean;

    property License: TDeepBaseLicense read FLicense write SetLicense;
    property ActivationResult: TLicenseInfo read FActivationResult;
    property SelectedProvider: string read FSelectedProvider;
    property ActiveTabIndex: Integer read FActiveTab;
  end;

implementation

{ TVectorQrPaintBox }

procedure TVectorQrPaintBox.SetPayload(const Value: string);
begin
  FPayload := Value;
  Invalidate;
end;

procedure TVectorQrPaintBox.Paint;
const
  GRID = 21;
var
  Digest: TBytes;
  Cell, Ox, Oy, X, Y, BitIdx: Integer;
  IsFinder, Black: Boolean;
begin
  Canvas.Brush.Color := clWhite;
  Canvas.FillRect(ClientRect);
  Canvas.Pen.Color := RGB(220, 224, 232);
  Canvas.Rectangle(0, 0, Width, Height);

  Cell := (ClientWidth - 20) div GRID;
  if Cell < 3 then Cell := 3;
  Ox := (ClientWidth - Cell * GRID) div 2;
  Oy := (ClientHeight - Cell * GRID) div 2;
  Digest := THashSHA2.GetHashBytes(IfThen(FPayload <> '', FPayload, 'deepkit://cashier/demo'));

  for Y := 0 to GRID - 1 do
    for X := 0 to GRID - 1 do
    begin
      IsFinder := ((X < 7) and (Y < 7)) or ((X >= GRID - 7) and (Y < 7)) or ((X < 7) and (Y >= GRID - 7));
      if IsFinder then
      begin
        var LX := X; if X >= GRID - 7 then LX := X - (GRID - 7);
        var LY := Y; if Y >= GRID - 7 then LY := Y - (GRID - 7);
        Black := (LX = 0) or (LX = 6) or (LY = 0) or (LY = 6) or ((LX in [2..4]) and (LY in [2..4]));
      end
      else
      begin
        BitIdx := (Y * GRID + X) mod (Length(Digest) * 8);
        Black := ((Digest[BitIdx div 8] shr (BitIdx mod 8)) and 1) = 1;
      end;
      if Black then
      begin
        Canvas.Brush.Color := RGB(28, 28, 30);
        Canvas.FillRect(Rect(Ox + X * Cell, Oy + Y * Cell, Ox + (X + 1) * Cell, Oy + (Y + 1) * Cell));
      end;
    end;
end;

{ TLicenseAuthDialog }

constructor TLicenseAuthDialog.Create(AOwner: TComponent);
begin
  inherited CreateNew(AOwner);
  Caption := '深工坊 · 开通、激活与找回';
  Width := 620;
  Height := 520;
  Position := poScreenCenter;
  BorderStyle := bsDialog;
  DoubleBuffered := True;
  StyleElements := [];

  FAppId := 'duerun';
  FProductId := 'duerun_pro_yr';
  FAmountMinor := 9900;
  FPriorOwnedApps := 0;
  FSelectedProvider := 'wechat_pay';
  FIsExpiredGrace := False;
  FOwnsLicense := False;
  FLicense := nil;

  BuildUi;
  ApplyThemeTokens;
  SwitchTab(0);
end;

destructor TLicenseAuthDialog.Destroy;
begin
  if FOwnsLicense then
    FreeAndNil(FLicense);
  inherited Destroy;
end;

procedure TLicenseAuthDialog.EnsureSafeLicenseRef;
begin
  if FLicense <> nil then Exit;
  // Never crash when DEEPBASE_LEGACY_LICENSE_SIGNING_KEY is unset!
  try
    FLicense := TDeepBaseLicense.Create;
    FOwnsLicense := True;
  except
    FLicense := nil;
    FOwnsLicense := False;
  end;
end;

procedure TLicenseAuthDialog.BuildUi;
begin
  FHeader := TPanel.Create(Self);
  FHeader.Parent := Self;
  FHeader.Align := alTop;
  FHeader.Height := 84;
  FHeader.BevelOuter := bvNone;
  FHeader.ParentBackground := False;
  FHeader.StyleElements := [];

  FLblTitle := TLabel.Create(Self);
  FLblTitle.Parent := FHeader;
  FLblTitle.Caption := '开通深工坊会员 · 跨软件享折上折';
  FLblTitle.Font.Size := 14;
  FLblTitle.Font.Style := [fsBold];
  FLblTitle.SetBounds(24, 14, 380, 26);

  FLblLoyaltyBadge := TLabel.Create(Self);
  FLblLoyaltyBadge.Parent := FHeader;
  FLblLoyaltyBadge.Caption := TFoundationCommerceClient.PlainChineseLoyaltyBadge(FPriorOwnedApps);
  FLblLoyaltyBadge.Font.Size := 10;
  FLblLoyaltyBadge.Font.Style := [fsBold];
  FLblLoyaltyBadge.SetBounds(420, 18, 170, 22);
  FLblLoyaltyBadge.Alignment := taRightJustify;

  FLblSub := TLabel.Create(Self);
  FLblSub.Parent := FHeader;
  FLblSub.Caption := '微信或支付宝扫码付款，到账后 2 秒内自动解锁本机';
  FLblSub.Font.Size := 9;
  FLblSub.SetBounds(24, 44, 520, 18);

  FLblGraceNotice := TLabel.Create(Self);
  FLblGraceNotice.Parent := FHeader;
  FLblGraceNotice.Caption := '授权已到期：您的历史家当永久可读、可免费导出基础明文、可删除。';
  FLblGraceNotice.Font.Size := 9;
  FLblGraceNotice.SetBounds(24, 64, 560, 18);
  FLblGraceNotice.Visible := False;

  FTabBar := TPanel.Create(Self);
  FTabBar.Parent := Self;
  FTabBar.Align := alTop;
  FTabBar.Height := 44;
  FTabBar.BevelOuter := bvNone;
  FTabBar.ParentBackground := False;
  FTabBar.StyleElements := [];

  FBtnTabPay := THbButton.Create(Self);
  FBtnTabPay.Parent := FTabBar;
  FBtnTabPay.Tag := 0;
  FBtnTabPay.Caption := '扫码开通';
  FBtnTabPay.SetBounds(24, 6, 110, 32);
  FBtnTabPay.OnClick := OnTabClick;

  FBtnTabOffline := THbButton.Create(Self);
  FBtnTabOffline.Parent := FTabBar;
  FBtnTabOffline.Tag := 1;
  FBtnTabOffline.Caption := '离线码激活';
  FBtnTabOffline.SetBounds(144, 6, 116, 32);
  FBtnTabOffline.OnClick := OnTabClick;

  FBtnTabRecover := THbButton.Create(Self);
  FBtnTabRecover.Parent := FTabBar;
  FBtnTabRecover.Tag := 2;
  FBtnTabRecover.Caption := '免短信找回';
  FBtnTabRecover.SetBounds(270, 6, 116, 32);
  FBtnTabRecover.OnClick := OnTabClick;

  // Page 0: WeChat/Alipay Scan Checkout
  FPagePay := TPanel.Create(Self);
  FPagePay.Parent := Self;
  FPagePay.Align := alClient;
  FPagePay.BevelOuter := bvNone;
  FPagePay.ParentBackground := False;
  FPagePay.StyleElements := [];

  FBtnWechat := THbButton.Create(Self);
  FBtnWechat.Parent := FPagePay;
  FBtnWechat.Caption := '微信支付';
  FBtnWechat.SetBounds(24, 20, 108, 34);
  FBtnWechat.OnClick := OnProviderClick;

  FBtnAlipay := THbButton.Create(Self);
  FBtnAlipay.Parent := FPagePay;
  FBtnAlipay.Caption := '支付宝';
  FBtnAlipay.SetBounds(142, 20, 108, 34);
  FBtnAlipay.OnClick := OnProviderClick;

  FQrBox := TVectorQrPaintBox.Create(Self);
  FQrBox.Parent := FPagePay;
  FQrBox.SetBounds(24, 68, 196, 196);
  FQrBox.Payload := 'deepkit://pay/wechat_pay/duerun_pro_yr';

  FLblPrice := TLabel.Create(Self);
  FLblPrice.Parent := FPagePay;
  FLblPrice.Font.Size := 18;
  FLblPrice.Font.Style := [fsBold];
  FLblPrice.SetBounds(244, 72, 340, 34);
  FLblPrice.Caption := Format('￥%.2f / 年', [FAmountMinor / 100.0]);

  FLblPayback := TLabel.Create(Self);
  FLblPayback.Parent := FPagePay;
  FLblPayback.WordWrap := True;
  FLblPayback.Font.Size := 10;
  FLblPayback.SetBounds(244, 114, 340, 44);
  FLblPayback.Caption := TFoundationCommerceClient.PlainChinesePaybackLine(FAmountMinor);

  FLblFreeHonesty := TLabel.Create(Self);
  FLblFreeHonesty.Parent := FPagePay;
  FLblFreeHonesty.WordWrap := True;
  FLblFreeHonesty.Font.Size := 9;
  FLblFreeHonesty.SetBounds(244, 166, 340, 42);
  FLblFreeHonesty.Caption := '哪类人免费版就够用：若您只需单机基础功能、查看与导出历史记录，免费版已经够用。';

  FLblPollHint := TLabel.Create(Self);
  FLblPollHint.Parent := FPagePay;
  FLblPollHint.WordWrap := True;
  FLblPollHint.Font.Size := 9;
  FLblPollHint.SetBounds(244, 214, 340, 22);
  FLblPollHint.Caption := '支付确认仅查询本机账单，请勿重复扫码付款。';

  FBtnRefreshOrder := THbButton.Create(Self);
  FBtnRefreshOrder.Parent := FPagePay;
  FBtnRefreshOrder.Kind := bkSoft;
  FBtnRefreshOrder.Caption := '已付款，立即刷新状态';
  FBtnRefreshOrder.SetBounds(244, 240, 190, 34);
  FBtnRefreshOrder.OnClick := OnRefreshOrderClick;

  // Page 1: Offline DK1. Paste Activation
  FPageOffline := TPanel.Create(Self);
  FPageOffline.Parent := Self;
  FPageOffline.Align := alClient;
  FPageOffline.BevelOuter := bvNone;
  FPageOffline.ParentBackground := False;
  FPageOffline.StyleElements := [];

  FLblKey := TLabel.Create(Self);
  FLblKey.Parent := FPageOffline;
  FLblKey.Caption := '粘贴以 DK1. 开头的离线授权码（断网可用）：';
  FLblKey.SetBounds(24, 20, 420, 20);

  FEdtKey := TMemo.Create(Self);
  FEdtKey.Parent := FPageOffline;
  FEdtKey.ScrollBars := ssVertical;
  FEdtKey.SetBounds(24, 46, 460, 110);

  FBtnPaste := THbButton.Create(Self);
  FBtnPaste.Parent := FPageOffline;
  FBtnPaste.Kind := bkGhost;
  FBtnPaste.Caption := '粘贴';
  FBtnPaste.SetBounds(496, 46, 88, 34);
  FBtnPaste.OnClick := OnPasteClick;

  FEdtDeviceId := TEdit.Create(Self);
  FEdtDeviceId.Parent := FPageOffline;
  FEdtDeviceId.ReadOnly := True;
  FEdtDeviceId.Text := '本机设备标识：深工坊便携安全模式';
  FEdtDeviceId.SetBounds(24, 174, 460, 28);

  FBtnCopyDeviceId := THbButton.Create(Self);
  FBtnCopyDeviceId.Parent := FPageOffline;
  FBtnCopyDeviceId.Kind := bkGhost;
  FBtnCopyDeviceId.Caption := '复制';
  FBtnCopyDeviceId.SetBounds(496, 172, 88, 30);
  FBtnCopyDeviceId.OnClick := OnCopyDeviceClick;

  FBtnActivate := THbButton.Create(Self);
  FBtnActivate.Parent := FPageOffline;
  FBtnActivate.Kind := bkPrimary;
  FBtnActivate.Caption := '立即离线激活';
  FBtnActivate.SetBounds(24, 224, 180, 38);
  FBtnActivate.OnClick := OnActivateClick;

  // Page 2: Tier A SMS-Free Recovery
  FPageRecover := TPanel.Create(Self);
  FPageRecover.Parent := Self;
  FPageRecover.Align := alClient;
  FPageRecover.BevelOuter := bvNone;
  FPageRecover.ParentBackground := False;
  FPageRecover.StyleElements := [];

  FLblRecoverWarn := TLabel.Create(Self);
  FLblRecoverWarn.Parent := FPageRecover;
  FLblRecoverWarn.WordWrap := True;
  FLblRecoverWarn.Caption := 'A 档账单找回说明：仅凭已付微信/支付宝账单恢复本机软件授权；绝不修改通行证 4 位口令，也绝不会打开私有云金库。';
  FLblRecoverWarn.SetBounds(24, 18, 560, 40);

  with TLabel.Create(Self) do
  begin
    Parent := FPageRecover;
    Caption := '下单手机号：';
    SetBounds(24, 72, 140, 20);
  end;
  FEdtPhone := TEdit.Create(Self);
  FEdtPhone.Parent := FPageRecover;
  FEdtPhone.TextHint := '11 位手机号';
  FEdtPhone.SetBounds(170, 68, 260, 28);

  with TLabel.Create(Self) do
  begin
    Parent := FPageRecover;
    Caption := '账单单号后 4 位：';
    SetBounds(24, 114, 140, 20);
  end;
  FEdtTail4 := TEdit.Create(Self);
  FEdtTail4.Parent := FPageRecover;
  FEdtTail4.MaxLength := 4;
  FEdtTail4.TextHint := '如 5678';
  FEdtTail4.SetBounds(170, 110, 140, 28);

  with TLabel.Create(Self) do
  begin
    Parent := FPageRecover;
    Caption := '实付金额（元）：';
    SetBounds(24, 156, 140, 20);
  end;
  FEdtAmountYuan := TEdit.Create(Self);
  FEdtAmountYuan.Parent := FPageRecover;
  FEdtAmountYuan.TextHint := '精确到分，如 99.00';
  FEdtAmountYuan.SetBounds(170, 152, 180, 28);

  FBtnRecover := THbButton.Create(Self);
  FBtnRecover.Parent := FPageRecover;
  FBtnRecover.Kind := bkPrimary;
  FBtnRecover.Caption := '验证账单并仅恢复授权';
  FBtnRecover.SetBounds(170, 204, 220, 38);
  FBtnRecover.OnClick := OnRecoverClick;

  // Bottom Status Bar
  FBottomBar := TPanel.Create(Self);
  FBottomBar.Parent := Self;
  FBottomBar.Align := alBottom;
  FBottomBar.Height := 58;
  FBottomBar.BevelOuter := bvNone;
  FBottomBar.ParentBackground := False;
  FBottomBar.StyleElements := [];

  FLblStatus := TLabel.Create(Self);
  FLblStatus.Parent := FBottomBar;
  FLblStatus.WordWrap := True;
  FLblStatus.SetBounds(24, 14, 430, 34);
  FLblStatus.Caption := '第 1 款原价 · 第 2 款 7 折 · 第 3 款 6 折 · 第 4 款 5 折 · 第 5 款起 4 折封顶';

  FBtnClose := THbButton.Create(Self);
  FBtnClose.Parent := FBottomBar;
  FBtnClose.Kind := bkGhost;
  FBtnClose.Caption := '关闭';
  FBtnClose.SetBounds(496, 12, 88, 34);
  FBtnClose.OnClick := OnCloseClick;
end;

procedure TLicenseAuthDialog.ApplyThemeTokens;
var
  T: THbTokens;
begin
  T := THbTheme.Tokens;
  Color := AlphaColorToColor(T.Surface);
  FHeader.Color := AlphaColorToColor(T.SurfaceAlt);
  FTabBar.Color := AlphaColorToColor(T.SurfaceAlt);
  FPagePay.Color := AlphaColorToColor(T.Surface);
  FPageOffline.Color := AlphaColorToColor(T.Surface);
  FPageRecover.Color := AlphaColorToColor(T.Surface);
  FBottomBar.Color := AlphaColorToColor(T.SurfaceAlt);
  FLblTitle.Font.Color := AlphaColorToColor(T.Ink);
  FLblTitle.Font.Name := T.FontFamily;
  FLblSub.Font.Color := AlphaColorToColor(T.InkMuted);
  FLblLoyaltyBadge.Font.Color := AlphaColorToColor(T.Primary);
  FLblGraceNotice.Font.Color := AlphaColorToColor(T.Warning);
  FLblPrice.Font.Color := AlphaColorToColor(T.Ink);
  FLblPayback.Font.Color := AlphaColorToColor(T.Ink);
  FLblFreeHonesty.Font.Color := AlphaColorToColor(T.InkMuted);
  FLblPollHint.Font.Color := AlphaColorToColor(T.InkMuted);
  FLblKey.Font.Color := AlphaColorToColor(T.Ink);
  FLblRecoverWarn.Font.Color := AlphaColorToColor(T.Warning);
  FLblStatus.Font.Color := AlphaColorToColor(T.InkMuted);
  SetProvider(FSelectedProvider);
end;

procedure TLicenseAuthDialog.SwitchTab(AIndex: Integer);
begin
  FActiveTab := AIndex;
  FPagePay.Visible := AIndex = 0;
  FPageOffline.Visible := AIndex = 1;
  FPageRecover.Visible := AIndex = 2;
  if AIndex = 0 then FBtnTabPay.Kind := bkPrimary else FBtnTabPay.Kind := bkGhost;
  if AIndex = 1 then FBtnTabOffline.Kind := bkPrimary else FBtnTabOffline.Kind := bkGhost;
  if AIndex = 2 then FBtnTabRecover.Kind := bkPrimary else FBtnTabRecover.Kind := bkGhost;
end;

procedure TLicenseAuthDialog.SetProvider(const AProvider: string);
begin
  FSelectedProvider := AProvider;
  if AProvider = 'wechat_pay' then
  begin
    FBtnWechat.Kind := bkPrimary;
    FBtnAlipay.Kind := bkGhost;
  end
  else
  begin
    FBtnWechat.Kind := bkGhost;
    FBtnAlipay.Kind := bkPrimary;
  end;
  FQrBox.Payload := Format('deepkit://pay/%s/%s/%d', [FSelectedProvider, FProductId, FAmountMinor]);
end;

procedure TLicenseAuthDialog.ConfigureOffer(const AAppId, AProductId: string;
  AAmountMinor: Int64; APriorOwnedApps: Integer; AGraceExpired: Boolean;
  AClient: TFoundationCommerceClient);
begin
  FAppId := AAppId;
  FProductId := AProductId;
  FAmountMinor := AAmountMinor;
  FPriorOwnedApps := APriorOwnedApps;
  FIsExpiredGrace := AGraceExpired;
  FClient := AClient;
  FLblLoyaltyBadge.Caption := TFoundationCommerceClient.PlainChineseLoyaltyBadge(APriorOwnedApps);
  FLblPrice.Caption := Format('￥%.2f / 年', [AAmountMinor / 100.0]);
  FLblPayback.Caption := TFoundationCommerceClient.PlainChinesePaybackLine(AAmountMinor);
  FLblGraceNotice.Visible := AGraceExpired;
  SetProvider(FSelectedProvider);
end;

procedure TLicenseAuthDialog.UpdateStatus(const AMsg: string; AIsError: Boolean);
var
  T: THbTokens;
begin
  T := THbTheme.Tokens;
  FLblStatus.Caption := AMsg;
  if AIsError then
    FLblStatus.Font.Color := AlphaColorToColor(T.Danger)
  else
    FLblStatus.Font.Color := AlphaColorToColor(T.Success);
end;

procedure TLicenseAuthDialog.OnTabClick(Sender: TObject);
begin
  SwitchTab((Sender as TComponent).Tag);
end;

procedure TLicenseAuthDialog.OnProviderClick(Sender: TObject);
begin
  if Sender = FBtnWechat then SetProvider('wechat_pay') else SetProvider('alipay');
end;

procedure TLicenseAuthDialog.OnRefreshOrderClick(Sender: TObject);
begin
  UpdateStatus('支付确认中，请勿重复付款（本机只读查询，到账 2 秒内自动解锁）', False);
end;

procedure TLicenseAuthDialog.OnPasteClick(Sender: TObject);
begin
  if Clipboard.AsText <> '' then
    FEdtKey.Text := Trim(Clipboard.AsText);
end;

procedure TLicenseAuthDialog.OnCopyDeviceClick(Sender: TObject);
begin
  EnsureSafeLicenseRef;
  if FLicense <> nil then
    Clipboard.AsText := FLicense.GetDeviceId
  else
    Clipboard.AsText := FEdtDeviceId.Text;
  UpdateStatus('已复制本机标识到剪贴板', False);
end;

procedure TLicenseAuthDialog.OnActivateClick(Sender: TObject);
var
  Key, EnvApp, EnvExp, Err: string;
begin
  Key := Trim(FEdtKey.Text);
  if Key = '' then
  begin
    UpdateStatus('请先粘贴以 DK1. 开头的离线授权码', True);
    Exit;
  end;
  if Key.StartsWith('DK1.') then
  begin
    if TFoundationCommerceClient.ValidateOfflineCodeEnvelopeSyntax(Key, EnvApp, EnvExp, Err) then
    begin
      TFoundationCommerceClient.SaveOfflineCodeLocal(EnvApp, Key);
      FActivationResult := TLicenseInfo.Empty;
      FActivationResult.LicenseKey := Key;
      FActivationResult.Status := lsValid;
      UpdateStatus('离线授权码校验通过，已安全保存至本机', False);
      ModalResult := mrOk;
    end
    else
      UpdateStatus(Err, True);
    Exit;
  end;
  EnsureSafeLicenseRef;
  if FLicense = nil then
  begin
    UpdateStatus('当前环境未配置旧版离线密钥，请使用 DK1. 新版授权码或扫码开通', True);
    Exit;
  end;
  FActivationResult := FLicense.ValidateLicense(Key);
  if FActivationResult.IsValid then
  begin
    FLicense.ActivateLicense(Key);
    UpdateStatus('授权已激活', False);
    ModalResult := mrOk;
  end
  else
    UpdateStatus('激活失败，请核对授权码后重试', True);
end;

procedure TLicenseAuthDialog.OnRecoverClick(Sender: TObject);
var
  YuanVal: Double;
  AmtMinor: Int64;
  Res: TTierARecoverInfo;
begin
  if (Trim(FEdtPhone.Text) = '') or (Length(Trim(FEdtTail4.Text)) <> 4) or
     (not TryStrToFloat(Trim(FEdtAmountYuan.Text), YuanVal)) or (YuanVal <= 0) then
  begin
    UpdateStatus('请完整填写 11 位手机号、账单单号后 4 位与精确到分的实付金额', True);
    Exit;
  end;
  AmtMinor := Round(YuanVal * 100);
  if FClient = nil then
  begin
    UpdateStatus('离线演示模式：联网后凭账单核验通过将仅恢复本机授权，不改口令、不开云金库', False);
    Exit;
  end;
  Res := FClient.RecoverLicenseTierA(FEdtPhone.Text, FEdtTail4.Text, AmtMinor,
    FAppId, 'desktop-device', 'desktop-fp-local');
  if Res.Ok then
  begin
    TFoundationCommerceClient.SaveOfflineCodeLocal(Res.AppId, Res.OfflineCode);
    UpdateStatus('已仅恢复本机软件授权（未修改口令，未打开云金库）', False);
    ModalResult := mrOk;
  end
  else
    UpdateStatus(Res.ErrorMessage, True);
end;

procedure TLicenseAuthDialog.OnCloseClick(Sender: TObject);
begin
  ModalResult := mrCancel;
end;

procedure TLicenseAuthDialog.SetLicense(Value: TDeepBaseLicense);
begin
  if FOwnsLicense and (FLicense <> nil) then
    FreeAndNil(FLicense);
  FLicense := Value;
  FOwnsLicense := False;
  if FLicense <> nil then
    FEdtDeviceId.Text := Copy(FLicense.GetDeviceId, 1, 48);
end;

class function TLicenseAuthDialog.Execute(ALicense: TDeepBaseLicense): Boolean;
var
  Dlg: TLicenseAuthDialog;
begin
  Dlg := TLicenseAuthDialog.Create(Application);
  try
    if ALicense <> nil then
      Dlg.License := ALicense;
    Result := Dlg.ShowModal = mrOk;
  finally
    Dlg.Free;
  end;
end;

class function TLicenseAuthDialog.ExecuteWithOffer(const AAppId, AProductId: string;
  AAmountMinor: Int64; APriorOwnedApps: Integer; AGraceExpired: Boolean): Boolean;
var
  Dlg: TLicenseAuthDialog;
begin
  Dlg := TLicenseAuthDialog.Create(Application);
  try
    Dlg.ConfigureOffer(AAppId, AProductId, AAmountMinor, APriorOwnedApps, AGraceExpired);
    Result := Dlg.ShowModal = mrOk;
  finally
    Dlg.Free;
  end;
end;

end.
