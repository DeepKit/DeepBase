{ ============================================================================
  DeepBase.VCL.LicenseAuthDialog - Unified Apple-Grade Cashier, Activation & Tier-A Recovery

  Standard Component 2 (FINAL-SPEC §三 + Unified Cashier D2=A / D3=A):
  - Code-only VCL (zero .dfm), styled with active v3.1 THbTheme tokens (13 themes).
  - Real ISO/IEC 18004 QR code rendering via DeepBase.QrCode (4-module quiet zone).
  - Backward-compatible Execute / ExecuteWithOffer signatures preserved 100%.
  - Unified ExecuteHostCashier:
    1) Top bar: license status, optional non-mandatory Passport login/bind, loyalty badge,
       and permanent honesty guarantee (never locks local user data).
    2) Left multi-select catalog: base plans, on-demand plugins/templates (with <1 RMB hint),
       host-branded cloud backup & sync capacity tiers (zero DeepSync branding), and 1-click
       isolated ticket / template-card redeem bar.
    3) Right quote & scan-to-pay: server-authoritative breakdown, WeChat/Alipay toggle,
       real scannable QR code, gentle read-only polling + crash-resilient pending-order
       resume, and single-use SSO handoff to deepkit.top for bundles/group/invoices >= 20 RMB.
    4) Top fallback tabs: DK1. offline activation + Tier-A SMS-free bill recovery.
  - Free-forever apps (DeepInput + 6 vanguard apps) fail closed and never mount this dialog.
  ============================================================================ }

unit DeepBase.VCL.LicenseAuthDialog;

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
  System.Generics.Collections,
  Vcl.Controls,
  Vcl.Forms,
  Vcl.StdCtrls,
  Vcl.ExtCtrls,
  Vcl.Graphics,
  Vcl.Clipbrd,
  Vcl.Imaging.pngimage,
  DeepBase.QrCode,
  DeepBase.HB.Core,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.Controls,
  DeepBase.License,
  DeepBase.Commerce.FoundationClient;

type
  TVectorQrPaintBox = class(TPaintBox)
  private
    FPayload: string;
    FLastMatrixSize: Integer;
    procedure SetPayload(const Value: string);
  protected
    procedure Paint; override;
  public
    property Payload: string read FPayload write SetPayload;
    property LastMatrixSize: Integer read FLastMatrixSize;
  end;

  TSkuRowBinding = class
  public
    Sku: TCashierCatalogSku;
    Radio: TRadioButton;
    Check: TCheckBox;
  end;

  TLicenseAuthDialog = class(TForm)
  private
    FHeader: TPanel;
    FLblTitle: TLabel;
    FLblSub: TLabel;
    FLblLoyaltyBadge: TLabel;
    FLblGraceNotice: TLabel;
    FLblHonestyPromise: TLabel;

    FPassportBar: TPanel;
    FEdtPassportPhone: TEdit;
    FEdtPassportPin: TEdit;
    FBtnPassportLogin: THbButton;
    FLblPassportNote: TLabel;

    FTabBar: TPanel;
    FBtnTabPay: THbButton;
    FBtnTabOffline: THbButton;
    FBtnTabRecover: THbButton;
    FActiveTab: Integer;

    FPagePay: TPanel;
    FCatalogScroll: TScrollBox;
    FBaseNoneRadio: TRadioButton;
    FRightPayPanel: TPanel;
    FBtnWechat: THbButton;
    FBtnAlipay: THbButton;
    FBtnCreateOrder: THbButton;
    FSelectedProvider: string;
    FQrBox: TVectorQrPaintBox;
    FLblPrice: TLabel;
    FLblBreakdown: TLabel;
    FLblTwoChoice: TLabel;
    FLblPayback: TLabel;
    FLblFreeHonesty: TLabel;
    FLblPollHint: TLabel;
    FBtnRefreshOrder: THbButton;
    FBtnWebHandoff: THbButton;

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

    FPollTimer: TTimer;
    FPollAttempts: Integer;
    FCurrentOrderId: string;
    FCurrentBearerToken: string;
    FLastWebHandoffUrl: string;
    FHostMode: Boolean;
    FHostConfig: THostCashierConfig;
    FCatalog: TCashierHostCatalog;
    FCurrentQuote: TCashierMultiQuoteInfo;
    FSkuBindings: TObjectList<TSkuRowBinding>;
    FUpdatingSelection: Boolean;

    FLicense: TDeepBaseLicense;
    FOwnsLicense: Boolean;
    FActivationResult: TLicenseInfo;
    FClient: TFoundationCommerceClient;
    FOwnsClient: Boolean;
    FAppId: string;
    FProductId: string;
    FPriorOwnedApps: Integer;
    FAmountMinor: Int64;
    FIsExpiredGrace: Boolean;

    function S(APx: Integer): Integer;
    procedure BuildUi;
    procedure ApplyThemeTokens;
    procedure SwitchTab(AIndex: Integer);
    procedure SetProvider(const AProvider: string);
    procedure UpdateStatus(const AMsg: string; AIsError: Boolean);
    procedure EnsureSafeLicenseRef;
    procedure ClearCatalogUi;
    procedure PopulateCatalogUi;
    procedure RefreshQuoteAndUi;
    procedure UpdateQrForLegacyOffer;
    procedure ResumePendingOrderIfAny;
    procedure DoReadOnlyPollOnce;
    function ApplyReturnedEnvelope(const ACodeOrJson: string; const AAppId: string; out AMsg: string): Boolean;
    function BuildSelectedCartItems: TArray<TCashierCartItem>;
    procedure CollectCaptionsFrom(AParent: TWinControl; var AOut: string);

    procedure OnTabClick(Sender: TObject);
    procedure OnProviderClick(Sender: TObject);
    procedure OnCatalogItemChanged(Sender: TObject);
    procedure OnPassportLoginClick(Sender: TObject);
    procedure OnTicketRedeemClick(Sender: TObject);
    procedure OnCreateOrderClick(Sender: TObject);
    procedure OnRefreshOrderClick(Sender: TObject);
    procedure OnPollTimerTick(Sender: TObject);
    procedure OnWebHandoffClick(Sender: TObject);
    procedure OnActivateClick(Sender: TObject);
    procedure OnPasteClick(Sender: TObject);
    procedure OnCopyDeviceClick(Sender: TObject);
    procedure OnRecoverClick(Sender: TObject);
    procedure OnCloseClick(Sender: TObject);
    procedure SetLicense(Value: TDeepBaseLicense);
    function GetQrMatrixSize: Integer;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    procedure ConfigureOffer(const AAppId, AProductId: string; AAmountMinor: Int64;
      APriorOwnedApps: Integer; AGraceExpired: Boolean = False;
      AClient: TFoundationCommerceClient = nil);
    procedure ConfigureHostCashier(const AConfig: THostCashierConfig);
    procedure SaveShowcasePng(const AFilePath: string);
    function SelectedCartItems: TArray<TCashierCartItem>;
    function TriggerCreateOrderForTest: Boolean;
    function TriggerPollOnceForTest: Boolean;
    function TriggerTicketRedeemForTest(const ATemplateId: string = ''): Boolean;
    function TriggerWebHandoffForTest(const AIntent: string = 'bundle'): Boolean;
    function TriggerOfflineActivateForTest(const ACode: string): Boolean;
    function CollectVisibleCaptions: string;

    class function Execute(ALicense: TDeepBaseLicense = nil): Boolean;
    class function ExecuteWithOffer(const AAppId, AProductId: string; AAmountMinor: Int64;
      APriorOwnedApps: Integer; AGraceExpired: Boolean = False): Boolean;
    class function ExecuteHostCashier(AOwner: TComponent;
      const AConfig: THostCashierConfig): Boolean;

    property License: TDeepBaseLicense read FLicense write SetLicense;
    property ActivationResult: TLicenseInfo read FActivationResult;
    property SelectedProvider: string read FSelectedProvider;
    property ActiveTabIndex: Integer read FActiveTab;
    property CurrentQuote: TCashierMultiQuoteInfo read FCurrentQuote;
    property CurrentCatalog: TCashierHostCatalog read FCatalog;
    property LastWebHandoffUrl: string read FLastWebHandoffUrl;
    property QrMatrixSize: Integer read GetQrMatrixSize;
  end;

implementation

{ TVectorQrPaintBox }

procedure TVectorQrPaintBox.SetPayload(const Value: string);
begin
  if FPayload <> Value then
  begin
    FPayload := Value;
    FLastMatrixSize := 0;
    Invalidate;
  end
  else
    Invalidate;
end;

procedure TVectorQrPaintBox.Paint;
const
  QUIET_MODULES = 4;
var
  Matrix: TQrMatrix;
  TotalModules, Cell, GridPx, Ox, Oy, X, Y: Integer;
  R: TRect;
  Placeholder: string;
begin
  Canvas.Brush.Color := clWhite;
  Canvas.FillRect(ClientRect);
  Canvas.Pen.Color := RGB(214, 219, 228);
  Canvas.Rectangle(0, 0, Width, Height);

  if Trim(FPayload) = '' then
  begin
    FLastMatrixSize := 0;
    Placeholder := '选好项目后' + sLineBreak + '生成收款码';
    Canvas.Font.Color := RGB(110, 118, 130);
    Canvas.Font.Size := 9;
    R := Rect(12, (Height - 40) div 2, Width - 12, (Height + 40) div 2);
    DrawText(Canvas.Handle, PChar(Placeholder), Length(Placeholder), R,
      DT_CENTER or DT_VCENTER or DT_WORDBREAK);
    Exit;
  end;

  try
    Matrix := EncodeQrMatrix(FPayload);
  except
    on E: TQrEncodeError do
    begin
      FLastMatrixSize := 0;
      Placeholder := '二维码内容超长，请使用官网收银台';
      Canvas.Font.Color := RGB(180, 60, 50);
      Canvas.Font.Size := 9;
      R := Rect(12, (Height - 40) div 2, Width - 12, (Height + 40) div 2);
      DrawText(Canvas.Handle, PChar(Placeholder), Length(Placeholder), R,
        DT_CENTER or DT_VCENTER or DT_WORDBREAK);
      Exit;
    end;
  end;

  FLastMatrixSize := Matrix.Size;
  TotalModules := Matrix.Size + QUIET_MODULES * 2;
  Cell := Min(ClientWidth - 8, ClientHeight - 8) div TotalModules;
  if Cell < 1 then Cell := 1;
  GridPx := Cell * TotalModules;
  Ox := (ClientWidth - GridPx) div 2 + QUIET_MODULES * Cell;
  Oy := (ClientHeight - GridPx) div 2 + QUIET_MODULES * Cell;

  Canvas.Brush.Color := RGB(20, 20, 22);
  for Y := 0 to Matrix.Size - 1 do
    for X := 0 to Matrix.Size - 1 do
      if Matrix.At(X, Y) then
        Canvas.FillRect(Rect(Ox + X * Cell, Oy + Y * Cell,
          Ox + (X + 1) * Cell, Oy + (Y + 1) * Cell));
end;

{ TLicenseAuthDialog }

function TLicenseAuthDialog.S(APx: Integer): Integer;
var
  Ppi: Integer;
begin
  Ppi := CurrentPPI;
  if Ppi <= 0 then Ppi := 96;
  Result := MulDiv(APx, Ppi, 96);
end;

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
  FOwnsClient := False;
  FHostMode := False;
  FLicense := nil;
  FClient := nil;
  FSkuBindings := TObjectList<TSkuRowBinding>.Create(True);

  FPollTimer := TTimer.Create(Self);
  FPollTimer.Enabled := False;
  FPollTimer.Interval := 2000;
  FPollTimer.OnTimer := OnPollTimerTick;

  BuildUi;
  ApplyThemeTokens;
  SwitchTab(0);
end;

destructor TLicenseAuthDialog.Destroy;
begin
  if FPollTimer <> nil then
    FPollTimer.Enabled := False;
  FreeAndNil(FSkuBindings);
  if FOwnsClient then
    FreeAndNil(FClient);
  if FOwnsLicense then
    FreeAndNil(FLicense);
  inherited Destroy;
end;

procedure TLicenseAuthDialog.EnsureSafeLicenseRef;
begin
  if FLicense <> nil then Exit;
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
  FHeader.Height := 96;
  FHeader.BevelOuter := bvNone;
  FHeader.ParentBackground := False;
  FHeader.StyleElements := [];

  FLblTitle := TLabel.Create(Self);
  FLblTitle.Parent := FHeader;
  FLblTitle.Caption := '开通深工坊会员 · 跨软件享折上折';
  FLblTitle.Font.Size := 14;
  FLblTitle.Font.Style := [fsBold];
  FLblTitle.SetBounds(24, 12, 390, 26);

  FLblLoyaltyBadge := TLabel.Create(Self);
  FLblLoyaltyBadge.Parent := FHeader;
  FLblLoyaltyBadge.Caption := TFoundationCommerceClient.PlainChineseLoyaltyBadge(FPriorOwnedApps);
  FLblLoyaltyBadge.Font.Size := 10;
  FLblLoyaltyBadge.Font.Style := [fsBold];
  FLblLoyaltyBadge.Anchors := [akTop, akRight];
  FLblLoyaltyBadge.SetBounds(400, 16, 196, 22);
  FLblLoyaltyBadge.Alignment := taRightJustify;

  FLblSub := TLabel.Create(Self);
  FLblSub.Parent := FHeader;
  FLblSub.Caption := '微信或支付宝扫码付款，到账后 2 秒内自动解锁本机';
  FLblSub.Font.Size := 9;
  FLblSub.SetBounds(24, 40, 560, 18);

  FLblHonestyPromise := TLabel.Create(Self);
  FLblHonestyPromise.Parent := FHeader;
  FLblHonestyPromise.Caption := TFoundationCommerceClient.DefaultExpiryHonestyPromise;
  FLblHonestyPromise.Font.Size := 9;
  FLblHonestyPromise.SetBounds(24, 60, 570, 18);

  FLblGraceNotice := TLabel.Create(Self);
  FLblGraceNotice.Parent := FHeader;
  FLblGraceNotice.Caption := '授权已到期：历史家当永久可读、可免费导出基础明文、可删除。';
  FLblGraceNotice.Font.Size := 9;
  FLblGraceNotice.SetBounds(24, 78, 570, 18);
  FLblGraceNotice.Visible := False;

  FPassportBar := TPanel.Create(Self);
  FPassportBar.Parent := Self;
  FPassportBar.Align := alTop;
  FPassportBar.Height := 38;
  FPassportBar.BevelOuter := bvNone;
  FPassportBar.ParentBackground := False;
  FPassportBar.StyleElements := [];
  FPassportBar.Visible := False;

  with TLabel.Create(Self) do
  begin
    Parent := FPassportBar;
    Caption := '通行证（可选）：';
    SetBounds(24, 10, 104, 18);
  end;
  FEdtPassportPhone := TEdit.Create(Self);
  FEdtPassportPhone.Parent := FPassportBar;
  FEdtPassportPhone.TextHint := '手机号（免注册也能直接买）';
  FEdtPassportPhone.SetBounds(130, 6, 170, 26);

  FEdtPassportPin := TEdit.Create(Self);
  FEdtPassportPin.Parent := FPassportBar;
  FEdtPassportPin.PasswordChar := '*';
  FEdtPassportPin.MaxLength := 4;
  FEdtPassportPin.TextHint := '4 位口令';
  FEdtPassportPin.SetBounds(308, 6, 86, 26);

  FBtnPassportLogin := THbButton.Create(Self);
  FBtnPassportLogin.Parent := FPassportBar;
  FBtnPassportLogin.Kind := bkSoft;
  FBtnPassportLogin.Caption := '登录享老客折上折';
  FBtnPassportLogin.SetBounds(402, 5, 132, 28);
  FBtnPassportLogin.OnClick := OnPassportLoginClick;

  FLblPassportNote := TLabel.Create(Self);
  FLblPassportNote.Parent := FPassportBar;
  FLblPassportNote.Caption := '仅用于老客折扣，绝不解密云金库';
  FLblPassportNote.Font.Size := 8;
  FLblPassportNote.SetBounds(544, 11, 340, 18);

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
  FBtnTabOffline.Caption := '粘贴激活码';
  FBtnTabOffline.SetBounds(144, 6, 116, 32);
  FBtnTabOffline.OnClick := OnTabClick;

  FBtnTabRecover := THbButton.Create(Self);
  FBtnTabRecover.Parent := FTabBar;
  FBtnTabRecover.Tag := 2;
  FBtnTabRecover.Caption := '免短信找回';
  FBtnTabRecover.SetBounds(270, 6, 116, 32);
  FBtnTabRecover.OnClick := OnTabClick;

  // Page 0: Checkout
  FPagePay := TPanel.Create(Self);
  FPagePay.Parent := Self;
  FPagePay.Align := alClient;
  FPagePay.BevelOuter := bvNone;
  FPagePay.ParentBackground := False;
  FPagePay.StyleElements := [];

  FCatalogScroll := TScrollBox.Create(Self);
  FCatalogScroll.Parent := FPagePay;
  FCatalogScroll.Align := alClient;
  FCatalogScroll.BorderStyle := bsNone;
  FCatalogScroll.HorzScrollBar.Visible := False;
  FCatalogScroll.Visible := False;

  FRightPayPanel := TPanel.Create(Self);
  FRightPayPanel.Parent := FPagePay;
  FRightPayPanel.Align := alClient;
  FRightPayPanel.BevelOuter := bvNone;
  FRightPayPanel.ParentBackground := False;
  FRightPayPanel.StyleElements := [];

  FBtnWechat := THbButton.Create(Self);
  FBtnWechat.Parent := FRightPayPanel;
  FBtnWechat.Caption := '微信支付';
  FBtnWechat.SetBounds(24, 16, 108, 32);
  FBtnWechat.OnClick := OnProviderClick;

  FBtnAlipay := THbButton.Create(Self);
  FBtnAlipay.Parent := FRightPayPanel;
  FBtnAlipay.Caption := '支付宝';
  FBtnAlipay.SetBounds(142, 16, 108, 32);
  FBtnAlipay.OnClick := OnProviderClick;

  FBtnCreateOrder := THbButton.Create(Self);
  FBtnCreateOrder.Parent := FRightPayPanel;
  FBtnCreateOrder.Kind := bkPrimary;
  FBtnCreateOrder.Caption := '生成收款码';
  FBtnCreateOrder.SetBounds(260, 16, 108, 32);
  FBtnCreateOrder.OnClick := OnCreateOrderClick;
  FBtnCreateOrder.Visible := False;

  FQrBox := TVectorQrPaintBox.Create(Self);
  FQrBox.Parent := FRightPayPanel;
  FQrBox.SetBounds(24, 60, 196, 196);
  FQrBox.Payload := '';

  FLblPrice := TLabel.Create(Self);
  FLblPrice.Parent := FRightPayPanel;
  FLblPrice.Font.Size := 16;
  FLblPrice.Font.Style := [fsBold];
  FLblPrice.SetBounds(240, 62, 340, 30);
  FLblPrice.Caption := Format('实付 %.2f 元 / 年', [FAmountMinor / 100.0]);

  FLblBreakdown := TLabel.Create(Self);
  FLblBreakdown.Parent := FRightPayPanel;
  FLblBreakdown.WordWrap := True;
  FLblBreakdown.Font.Size := 9;
  FLblBreakdown.SetBounds(240, 96, 340, 34);
  FLblBreakdown.Caption := '';

  FLblTwoChoice := TLabel.Create(Self);
  FLblTwoChoice.Parent := FRightPayPanel;
  FLblTwoChoice.WordWrap := True;
  FLblTwoChoice.Font.Size := 8;
  FLblTwoChoice.SetBounds(240, 130, 340, 30);
  FLblTwoChoice.Caption := '';
  FLblTwoChoice.Visible := False;

  FLblPayback := TLabel.Create(Self);
  FLblPayback.Parent := FRightPayPanel;
  FLblPayback.WordWrap := True;
  FLblPayback.Font.Size := 9;
  FLblPayback.SetBounds(240, 162, 340, 36);
  FLblPayback.Caption := TFoundationCommerceClient.PlainChinesePaybackLine(FAmountMinor);

  FLblFreeHonesty := TLabel.Create(Self);
  FLblFreeHonesty.Parent := FRightPayPanel;
  FLblFreeHonesty.WordWrap := True;
  FLblFreeHonesty.Font.Size := 9;
  FLblFreeHonesty.SetBounds(240, 200, 340, 34);
  FLblFreeHonesty.Caption := '免费版说明：若您只需单机基础功能、查看与导出历史记录，免费版已经够用。';

  FLblPollHint := TLabel.Create(Self);
  FLblPollHint.Parent := FRightPayPanel;
  FLblPollHint.WordWrap := True;
  FLblPollHint.Font.Size := 9;
  FLblPollHint.SetBounds(240, 236, 340, 22);
  FLblPollHint.Caption := '支付确认仅查询本机账单，请勿重复扫码付款。';

  FBtnRefreshOrder := THbButton.Create(Self);
  FBtnRefreshOrder.Parent := FRightPayPanel;
  FBtnRefreshOrder.Kind := bkSoft;
  FBtnRefreshOrder.Caption := '已付款，立即核实状态';
  FBtnRefreshOrder.SetBounds(240, 260, 190, 32);
  FBtnRefreshOrder.OnClick := OnRefreshOrderClick;

  FBtnWebHandoff := THbButton.Create(Self);
  FBtnWebHandoff.Parent := FRightPayPanel;
  FBtnWebHandoff.Kind := bkGhost;
  FBtnWebHandoff.Caption := '去 deepkit.top 官网跨软件组合凑单 / 团购 / 满 20 元申请发票';
  FBtnWebHandoff.SetBounds(20, 312, 340, 30);
  FBtnWebHandoff.OnClick := OnWebHandoffClick;
  FBtnWebHandoff.Visible := False;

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
  FLblKey.SetBounds(24, 20, 460, 20);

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
  FLblRecoverWarn.Caption := '免短信账单找回说明：仅凭已付微信/支付宝账单恢复本机软件授权；绝不修改通行证 4 位口令，也绝不会打开私有云金库。';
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
  FBottomBar.Height := 54;
  FBottomBar.BevelOuter := bvNone;
  FBottomBar.ParentBackground := False;
  FBottomBar.StyleElements := [];

  FLblStatus := TLabel.Create(Self);
  FLblStatus.Parent := FBottomBar;
  FLblStatus.WordWrap := True;
  FLblStatus.Anchors := [akLeft, akTop, akRight];
  FLblStatus.SetBounds(24, 14, 456, 30);
  FLblStatus.Caption := '第 1 款原价 · 第 2 款 7 折 · 第 3 款 6 折 · 第 4 款 5 折 · 第 5 款起 4 折封顶';

  FBtnClose := THbButton.Create(Self);
  FBtnClose.Parent := FBottomBar;
  FBtnClose.Kind := bkGhost;
  FBtnClose.Caption := '关闭';
  FBtnClose.Anchors := [akTop, akRight];
  FBtnClose.SetBounds(504, 10, 88, 34);
  FBtnClose.OnClick := OnCloseClick;
end;

procedure TLicenseAuthDialog.ApplyThemeTokens;
var
  T: THbTokens;
begin
  T := THbTheme.Tokens;
  Color := AlphaColorToColor(T.Surface);
  FHeader.Color := AlphaColorToColor(T.SurfaceAlt);
  FPassportBar.Color := AlphaColorToColor(T.Surface);
  FTabBar.Color := AlphaColorToColor(T.SurfaceAlt);
  FPagePay.Color := AlphaColorToColor(T.Surface);
  FCatalogScroll.Color := AlphaColorToColor(T.Surface);
  FRightPayPanel.Color := AlphaColorToColor(T.SurfaceAlt);
  FPageOffline.Color := AlphaColorToColor(T.Surface);
  FPageRecover.Color := AlphaColorToColor(T.Surface);
  FBottomBar.Color := AlphaColorToColor(T.SurfaceAlt);
  FLblTitle.Font.Color := AlphaColorToColor(T.Ink);
  FLblTitle.Font.Name := T.FontFamily;
  FLblSub.Font.Color := AlphaColorToColor(T.InkMuted);
  FLblHonestyPromise.Font.Color := AlphaColorToColor(T.Success);
  FLblLoyaltyBadge.Font.Color := AlphaColorToColor(T.Primary);
  FLblGraceNotice.Font.Color := AlphaColorToColor(T.Warning);
  FLblPassportNote.Font.Color := AlphaColorToColor(T.InkMuted);
  FLblPrice.Font.Color := AlphaColorToColor(T.Ink);
  FLblBreakdown.Font.Color := AlphaColorToColor(T.Ink);
  FLblTwoChoice.Font.Color := AlphaColorToColor(T.Warning);
  FLblPayback.Font.Color := AlphaColorToColor(T.Ink);
  FLblFreeHonesty.Font.Color := AlphaColorToColor(T.InkMuted);
  FLblPollHint.Font.Color := AlphaColorToColor(T.InkMuted);
  FLblKey.Font.Color := AlphaColorToColor(T.Ink);
  FLblRecoverWarn.Font.Color := AlphaColorToColor(T.Warning);
  FLblStatus.Font.Color := AlphaColorToColor(T.InkMuted);
  if FSelectedProvider = 'wechat_pay' then
  begin
    FBtnWechat.Kind := bkPrimary;
    FBtnAlipay.Kind := bkGhost;
  end
  else
  begin
    FBtnWechat.Kind := bkGhost;
    FBtnAlipay.Kind := bkPrimary;
  end;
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

procedure TLicenseAuthDialog.UpdateQrForLegacyOffer;
begin
  if not FHostMode then
    FQrBox.Payload := Format('https://deepkit.top/pay/%s/%s/%d', [FSelectedProvider, FProductId, FAmountMinor]);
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
  UpdateQrForLegacyOffer;
end;

procedure TLicenseAuthDialog.ConfigureOffer(const AAppId, AProductId: string;
  AAmountMinor: Int64; APriorOwnedApps: Integer; AGraceExpired: Boolean;
  AClient: TFoundationCommerceClient);
begin
  FHostMode := False;
  FAppId := AAppId;
  FProductId := AProductId;
  FAmountMinor := AAmountMinor;
  FPriorOwnedApps := APriorOwnedApps;
  FIsExpiredGrace := AGraceExpired;
  if FOwnsClient and (FClient <> nil) then
    FreeAndNil(FClient);
  FClient := AClient;
  FOwnsClient := False;
  FLblLoyaltyBadge.Caption := TFoundationCommerceClient.PlainChineseLoyaltyBadge(APriorOwnedApps);
  FLblPrice.Caption := Format('实付 %.2f 元 / 年', [AAmountMinor / 100.0]);
  FLblPayback.Caption := TFoundationCommerceClient.PlainChinesePaybackLine(AAmountMinor);
  FLblGraceNotice.Visible := AGraceExpired;
  SetProvider(FSelectedProvider);
end;

procedure TLicenseAuthDialog.ClearCatalogUi;
var
  I: Integer;
begin
  FSkuBindings.Clear;
  FBaseNoneRadio := nil;
  for I := FCatalogScroll.ControlCount - 1 downto 0 do
    FCatalogScroll.Controls[I].Free;
end;

procedure TLicenseAuthDialog.PopulateCatalogUi;
var
  Y, W: Integer;
  HasAnyOther: Boolean;
  Highlight: string;

  procedure AddSectionTitle(const ATitle: string);
  var
    Lbl: TLabel;
  begin
    Lbl := TLabel.Create(FCatalogScroll);
    Lbl.Parent := FCatalogScroll;
    Lbl.Caption := ATitle;
    Lbl.Font.Style := [fsBold];
    Lbl.Font.Size := 10;
    Lbl.Font.Color := AlphaColorToColor(THbTheme.Tokens.Ink);
    Lbl.SetBounds(S(16), Y, W, S(22));
    Inc(Y, S(24));
  end;

  procedure AddNoteLine(const AText: string; AWarning: Boolean = False);
  var
    Lbl: TLabel;
    Lines: Integer;
  begin
    if Trim(AText) = '' then Exit;
    Lbl := TLabel.Create(FCatalogScroll);
    Lbl.Parent := FCatalogScroll;
    Lbl.WordWrap := True;
    Lbl.Caption := AText;
    Lbl.Font.Size := 8;
    if AWarning then
      Lbl.Font.Color := AlphaColorToColor(THbTheme.Tokens.Warning)
    else
      Lbl.Font.Color := AlphaColorToColor(THbTheme.Tokens.InkMuted);
    Lines := Max(1, (Length(AText) div 34) + 1);
    Lbl.SetBounds(S(18), Y, W - S(8), S(16 * Lines + 4));
    Inc(Y, S(16 * Lines + 8));
  end;

  procedure AddSkuRow(const ASku: TCashierCatalogSku; AIsRadio: Boolean; AChecked: Boolean);
  var
    Binding: TSkuRowBinding;
    Cap: string;
  begin
    Cap := Format('%s  （%.2f 元）', [ASku.Name, ASku.AmountMinor / 100.0]);
    if ASku.RequiresMinBundle then
      Cap := Cap + ' · 需满 1 元合单';
    Binding := TSkuRowBinding.Create;
    Binding.Sku := ASku;
    if AIsRadio then
    begin
      Binding.Radio := TRadioButton.Create(FCatalogScroll);
      Binding.Radio.Parent := FCatalogScroll;
      Binding.Radio.Caption := Cap;
      Binding.Radio.Checked := AChecked;
      Binding.Radio.Font.Size := 9;
      Binding.Radio.SetBounds(S(18), Y, W, S(22));
      Binding.Radio.OnClick := OnCatalogItemChanged;
    end
    else
    begin
      Binding.Check := TCheckBox.Create(FCatalogScroll);
      Binding.Check.Parent := FCatalogScroll;
      Binding.Check.Caption := Cap;
      Binding.Check.Checked := AChecked;
      Binding.Check.Font.Size := 9;
      Binding.Check.SetBounds(S(18), Y, W, S(22));
      Binding.Check.OnClick := OnCatalogItemChanged;
    end;
    FSkuBindings.Add(Binding);
    Inc(Y, S(22));
    if Trim(ASku.PerksNote) <> '' then
      AddNoteLine('  ' + ASku.PerksNote, False)
    else if Trim(ASku.Description) <> '' then
      AddNoteLine('  ' + ASku.Description, False);
    Inc(Y, S(2));
  end;

var
  I, DefaultBaseIdx: Integer;
  DoCheck: Boolean;
  WalletCard: TPanel;
  WLbl: TLabel;
  WBtn: THbButton;
begin
  FUpdatingSelection := True;
  try
    ClearCatalogUi;
    Y := S(12);
    W := Max(S(430), FCatalogScroll.ClientWidth - S(36));
    Highlight := LowerCase(Trim(FHostConfig.HighlightProductId));

    if Trim(FHostConfig.FreeVsPaidPlainLine) <> '' then
      AddNoteLine(FHostConfig.FreeVsPaidPlainLine, False);

    if FCatalog.IsOfflineFallback then
      AddNoteLine('当前处于离线状态，价格仅供参考；请联网扫码，或切到【粘贴激活码】离线解锁。', True);

    HasAnyOther := (Length(FCatalog.PluginsAndTemplates) > 0) or (Length(FCatalog.CloudSyncPlans) > 0);
    if Length(FCatalog.BasePlans) > 0 then
    begin
      AddSectionTitle('一、软件主方案（单选）');
      DefaultBaseIdx := -1;
      if Highlight <> '' then
      begin
        for I := 0 to High(FCatalog.BasePlans) do
          if LowerCase(FCatalog.BasePlans[I].ProductId) = Highlight then
          begin
            DefaultBaseIdx := I;
            Break;
          end;
      end;
      if (DefaultBaseIdx < 0) and (Highlight = '') then
      begin
        for I := 0 to High(FCatalog.BasePlans) do
          if FCatalog.BasePlans[I].Recommended then
          begin
            DefaultBaseIdx := I;
            Break;
          end;
        if DefaultBaseIdx < 0 then
          DefaultBaseIdx := 0;
      end;
      for I := 0 to High(FCatalog.BasePlans) do
        AddSkuRow(FCatalog.BasePlans[I], True, I = DefaultBaseIdx);
      if HasAnyOther then
      begin
        FBaseNoneRadio := TRadioButton.Create(FCatalogScroll);
        FBaseNoneRadio.Parent := FCatalogScroll;
        FBaseNoneRadio.Caption := '暂不买本体，仅勾选下方插件或云备份空间';
        FBaseNoneRadio.Checked := DefaultBaseIdx < 0;
        FBaseNoneRadio.Font.Size := 9;
        FBaseNoneRadio.SetBounds(S(18), Y, W, S(22));
        FBaseNoneRadio.OnClick := OnCatalogItemChanged;
        Inc(Y, S(26));
      end;
    end;

    if Length(FCatalog.PluginsAndTemplates) > 0 then
    begin
      AddSectionTitle('二、按需插件与精校票样（可多选）');
      for I := 0 to High(FCatalog.PluginsAndTemplates) do
      begin
        DoCheck := (Highlight <> '') and (LowerCase(FCatalog.PluginsAndTemplates[I].ProductId) = Highlight);
        AddSkuRow(FCatalog.PluginsAndTemplates[I], False, DoCheck);
      end;
    end;

    if Length(FCatalog.CloudSyncPlans) > 0 then
    begin
      AddSectionTitle('三、' + IfThen(FHostConfig.HostDisplayName <> '', FHostConfig.HostDisplayName + ' ', '') + '云备份与跨机同步空间');
      if Trim(FCatalog.SeatUpgradeHint) <> '' then
        AddNoteLine(FCatalog.SeatUpgradeHint, True);
      for I := 0 to High(FCatalog.CloudSyncPlans) do
        AddSkuRow(FCatalog.CloudSyncPlans[I], False, False);
    end;

    if FCatalog.TicketWallet.Supported then
    begin
      AddSectionTitle('四、月票 / 模板卡一键兑换');
      WalletCard := TPanel.Create(FCatalogScroll);
      WalletCard.Parent := FCatalogScroll;
      WalletCard.SetBounds(S(16), Y, W, S(76));
      WalletCard.BevelOuter := bvNone;
      WalletCard.ParentBackground := False;
      WalletCard.StyleElements := [];
      WalletCard.Color := AlphaColorToColor(THbTheme.Tokens.SurfaceAlt);

      WLbl := TLabel.Create(WalletCard);
      WLbl.Parent := WalletCard;
      WLbl.WordWrap := True;
      WLbl.Font.Size := 9;
      if FCatalog.TicketWallet.PoolName = 'printemo_template_card' then
        WLbl.Caption := Format('%s：可用 %d 张' + sLineBreak + '%s',
          [FCatalog.TicketWallet.PoolLabel, FCatalog.TicketWallet.AvailableCards,
           FCatalog.TicketWallet.CampaignDayHint])
      else
        WLbl.Caption := Format('%s：共 %d 天（赠送池 %d 天，自购池 %d 天）' + sLineBreak + '%s',
          [FCatalog.TicketWallet.PoolLabel, FCatalog.TicketWallet.TotalDays,
           FCatalog.TicketWallet.GiftDays, FCatalog.TicketWallet.PurchasedDays,
           FCatalog.TicketWallet.CampaignDayHint]);
      WLbl.SetBounds(S(12), S(10), W - S(136), S(56));

      WBtn := THbButton.Create(WalletCard);
      WBtn.Parent := WalletCard;
      WBtn.Kind := bkSoft;
      WBtn.Caption := '一键兑换';
      WBtn.Enabled := FCatalog.TicketWallet.CanRedeemNow and (not FCatalog.IsOfflineFallback);
      WBtn.SetBounds(W - S(112), S(20), S(98), S(34));
      WBtn.OnClick := OnTicketRedeemClick;
      Inc(Y, S(86));
    end;
  finally
    FUpdatingSelection := False;
  end;
end;

procedure TLicenseAuthDialog.ConfigureHostCashier(const AConfig: THostCashierConfig);
var
  ErrMsg: string;
  I: Integer;
  Sku: TCashierCatalogSku;
begin
  FHostMode := True;
  FHostConfig := AConfig;
  FAppId := LowerCase(Trim(AConfig.HostAppId));
  FIsExpiredGrace := AConfig.IsExpiredGrace;
  FCurrentOrderId := '';
  FLastWebHandoffUrl := '';
  FPollAttempts := 0;
  FPollTimer.Enabled := False;

  if FOwnsClient and (FClient <> nil) then
    FreeAndNil(FClient);
  if Trim(AConfig.BaseUrl) <> '' then
    FClient := TFoundationCommerceClient.Create(AConfig.BaseUrl, AConfig.Transport)
  else
    FClient := TFoundationCommerceClient.Create('https://deepkit.top', AConfig.Transport);
  FOwnsClient := True;

  Caption := IfThen(AConfig.HostDisplayName <> '', AConfig.HostDisplayName + ' · ', '') + '开通、激活与找回';
  Width := S(920);
  Height := S(640);
  FLblTitle.Caption := IfThen(AConfig.HostDisplayName <> '', AConfig.HostDisplayName + ' · 统一收银台', '深工坊 · 统一收银台');
  FLblSub.Caption := IfThen(AConfig.CurrentStatusLine <> '', AConfig.CurrentStatusLine,
    '微信或支付宝扫码付款，到账后自动解锁本机');
  FLblHonestyPromise.Caption := TFoundationCommerceClient.DefaultExpiryHonestyPromise;
  FLblGraceNotice.Visible := AConfig.IsExpiredGrace;
  FLblTitle.SetBounds(S(24), S(12), S(620), S(26));
  FLblLoyaltyBadge.SetBounds(ClientWidth - S(260), S(16), S(236), S(22));
  FLblSub.SetBounds(S(24), S(40), S(860), S(18));
  FLblHonestyPromise.SetBounds(S(24), S(60), S(860), S(18));
  FLblGraceNotice.SetBounds(S(24), S(78), S(860), S(18));

  FPassportBar.Visible := True;
  FCatalogScroll.Visible := True;
  FCatalogScroll.Align := alClient;
  FRightPayPanel.Align := alRight;
  FRightPayPanel.Width := S(376);
  FBtnCreateOrder.Visible := True;
  FBtnWebHandoff.Visible := True;

  FBtnWechat.SetBounds(S(18), S(12), S(104), S(32));
  FBtnAlipay.SetBounds(S(130), S(12), S(104), S(32));
  FBtnCreateOrder.SetBounds(S(242), S(12), S(116), S(32));
  FQrBox.SetBounds(S(88), S(54), S(200), S(200));
  FLblPrice.SetBounds(S(18), S(262), S(340), S(28));
  FLblBreakdown.SetBounds(S(18), S(292), S(340), S(34));
  FLblTwoChoice.SetBounds(S(18), S(326), S(340), S(32));
  FLblPayback.SetBounds(S(18), S(360), S(340), S(34));
  FLblFreeHonesty.SetBounds(S(18), S(396), S(340), S(32));
  FLblPollHint.SetBounds(S(18), S(430), S(340), S(20));
  FBtnRefreshOrder.SetBounds(S(18), S(454), S(180), S(32));
  FBtnWebHandoff.SetBounds(S(18), S(494), S(340), S(30));
  FBtnWebHandoff.Caption := '去官网跨软件凑单 / 团购 / 满 20 元开发票';

  if Trim(AConfig.DeviceId) <> '' then
    FEdtDeviceId.Text := AConfig.DeviceId;

  // Initialize auth token (Passport if saved, else anonymous device token for zero-login purchase).
  if not FClient.EnsureDeviceAuthToken(FAppId, AConfig.DeviceId, AConfig.DeviceFingerprint,
    FCurrentBearerToken, ErrMsg) then
    FCurrentBearerToken := '';

  FCatalog := FClient.FetchHostCatalog(FCurrentBearerToken, FAppId);
  if FCatalog.Ok then
  begin
    FLblLoyaltyBadge.Caption := IfThen(FCatalog.DiscountBadge <> '', FCatalog.DiscountBadge,
      TFoundationCommerceClient.PlainChineseLoyaltyBadge(FCatalog.PriorOwnedApps));
    FLblHonestyPromise.Caption := FCatalog.ExpiryHonestyPromise;
    if FCatalog.FreeTierHonestyNote <> '' then
      FLblFreeHonesty.Caption := FCatalog.FreeTierHonestyNote;
  end
  else
  begin
    // Offline fallback: read-only reference snapshot, never fake offline orders.
    FCatalog := Default(TCashierHostCatalog);
    FCatalog.HostAppId := FAppId;
    FCatalog.CashierEnabled := True;
    FCatalog.IsOfflineFallback := True;
    FCatalog.ExpiryHonestyPromise := TFoundationCommerceClient.DefaultExpiryHonestyPromise;
    FCatalog.MinCheckoutMinor := 100;
    FCatalog.ManualInvoiceMinMinor := 2000;
    for I := 0 to High(AConfig.OfflineReferenceSkus) do
    begin
      Sku := AConfig.OfflineReferenceSkus[I];
      if Sku.SectionKind = 'plugin' then
        FCatalog.PluginsAndTemplates := FCatalog.PluginsAndTemplates + [Sku]
      else if Sku.SectionKind = 'cloud' then
        FCatalog.CloudSyncPlans := FCatalog.CloudSyncPlans + [Sku]
      else
        FCatalog.BasePlans := FCatalog.BasePlans + [Sku];
    end;
    UpdateStatus('当前离线，价格仅供参考；请联网扫码，或切到【粘贴激活码】离线激活。', True);
  end;

  PopulateCatalogUi;
  RefreshQuoteAndUi;
  ResumePendingOrderIfAny;
  if FCatalog.IsOfflineFallback then
    SwitchTab(1)
  else
    SwitchTab(0);
end;

function TLicenseAuthDialog.BuildSelectedCartItems: TArray<TCashierCartItem>;
var
  I, N: Integer;
  B: TSkuRowBinding;
begin
  SetLength(Result, 0);
  N := 0;
  for I := 0 to FSkuBindings.Count - 1 do
  begin
    B := FSkuBindings[I];
    if ((B.Radio <> nil) and B.Radio.Checked) or ((B.Check <> nil) and B.Check.Checked) then
    begin
      SetLength(Result, N + 1);
      Result[N] := TCashierCartItem.Create(B.Sku.AppId, B.Sku.ProductId);
      Inc(N);
    end;
  end;
end;

function TLicenseAuthDialog.SelectedCartItems: TArray<TCashierCartItem>;
begin
  Result := BuildSelectedCartItems;
end;

procedure TLicenseAuthDialog.RefreshQuoteAndUi;
var
  Items: TArray<TCashierCartItem>;
  ListTotal: Int64;
  I: Integer;
  B: TSkuRowBinding;
begin
  if not FHostMode then Exit;
  Items := BuildSelectedCartItems;
  FCurrentQuote := Default(TCashierMultiQuoteInfo);
  if Length(Items) = 0 then
  begin
    FLblPrice.Caption := '实付 0.00 元';
    FLblBreakdown.Caption := '请在左侧勾选至少一项要开通的功能或插件。';
    FLblTwoChoice.Visible := False;
    FLblPayback.Caption := '';
    FBtnCreateOrder.Enabled := False;
    FQrBox.Payload := '';
    Exit;
  end;

  if FCatalog.IsOfflineFallback then
  begin
    ListTotal := 0;
    for I := 0 to FSkuBindings.Count - 1 do
    begin
      B := FSkuBindings[I];
      if ((B.Radio <> nil) and B.Radio.Checked) or ((B.Check <> nil) and B.Check.Checked) then
        Inc(ListTotal, B.Sku.AmountMinor);
    end;
    FLblPrice.Caption := Format('参考价 %.2f 元（离线）', [ListTotal / 100.0]);
    FLblBreakdown.Caption := '价格仅供参考，实际以联网后官网实时报价为准。';
    FLblTwoChoice.Visible := False;
    FLblPayback.Caption := '';
    FBtnCreateOrder.Enabled := False;
    FQrBox.Payload := '';
    Exit;
  end;

  FCurrentQuote := FClient.QuoteCartItems(FCurrentBearerToken, FAppId, Items, True);
  if not FCurrentQuote.Ok then
  begin
    FLblPrice.Caption := '暂无法计价';
    FLblBreakdown.Caption := FCurrentQuote.ErrorMessage;
    FLblTwoChoice.Visible := False;
    FBtnCreateOrder.Enabled := False;
    Exit;
  end;

  FLblPrice.Caption := Format('实付 %.2f 元', [FCurrentQuote.AmountMinor / 100.0]);
  if FCurrentQuote.DiscountMinor > 0 then
    FLblBreakdown.Caption := Format('原价 %.2f 元，已自动减免 %.2f 元（%s）',
      [FCurrentQuote.ListAmountMinor / 100.0, FCurrentQuote.DiscountMinor / 100.0,
       FCurrentQuote.DiscountBadge])
  else
    FLblBreakdown.Caption := Format('原价 %.2f 元 · %s',
      [FCurrentQuote.ListAmountMinor / 100.0, FCurrentQuote.DiscountBadge]);

  if FCurrentQuote.BelowMinCheckout then
  begin
    FLblTwoChoice.Caption := FCurrentQuote.MinCheckoutHint;
    FLblTwoChoice.Visible := True;
    FBtnCreateOrder.Enabled := False;
    UpdateStatus(FCurrentQuote.MinCheckoutHint, True);
  end
  else if Trim(FCurrentQuote.TwoChoiceNote) <> '' then
  begin
    FLblTwoChoice.Caption := FCurrentQuote.TwoChoiceNote;
    FLblTwoChoice.Visible := True;
    FBtnCreateOrder.Enabled := True;
  end
  else
  begin
    FLblTwoChoice.Visible := False;
    FBtnCreateOrder.Enabled := True;
  end;
  FLblPayback.Caption := TFoundationCommerceClient.PlainChinesePaybackLine(FCurrentQuote.AmountMinor);
  if FCurrentQuote.DiscountBadge <> '' then
    FLblLoyaltyBadge.Caption := FCurrentQuote.DiscountBadge;
end;

procedure TLicenseAuthDialog.ResumePendingOrderIfAny;
var
  Pending: TPendingCashierOrder;
begin
  if (not FHostMode) or FCatalog.IsOfflineFallback then Exit;
  if TFoundationCommerceClient.LoadPendingOrderLocal(FAppId, Pending) then
  begin
    FCurrentOrderId := Pending.OrderId;
    FSelectedProvider := IfThen(Pending.Provider <> '', Pending.Provider, 'wechat_pay');
    FQrBox.Payload := IfThen(Pending.QrCodeData <> '', Pending.QrCodeData, Pending.PayUrl);
    FLblPollHint.Caption := '已恢复上次未完成订单，支付核实中，请勿重复付款。';
    FPollAttempts := 0;
    FPollTimer.Interval := TFoundationCommerceClient.GentleBackoffMs(1);
    FPollTimer.Enabled := True;
  end;
end;

function TLicenseAuthDialog.ApplyReturnedEnvelope(const ACodeOrJson, AAppId: string;
  out AMsg: string): Boolean;
begin
  AMsg := '';
  if Trim(ACodeOrJson) = '' then
  begin
    AMsg := '未收到有效的授权凭据';
    Exit(False);
  end;
  if not Assigned(FHostConfig.OnApplySignedEnvelope) then
  begin
    AMsg := '未配置签名校验回调，已拒绝保存未验证的授权凭据';
    Exit(False);
  end;
  Result := FHostConfig.OnApplySignedEnvelope(ACodeOrJson, AMsg);
  if not Result then
  begin
    if AMsg = '' then AMsg := '授权签名校验未通过，已拒绝写入';
    Exit(False);
  end;
  if ACodeOrJson.StartsWith('DK1.') then
    TFoundationCommerceClient.SaveOfflineCodeLocal(IfThen(AAppId <> '', AAppId, FAppId), ACodeOrJson);
end;

procedure TLicenseAuthDialog.DoReadOnlyPollOnce;
var
  Poll: TCashierPollInfo;
  ApplyMsg: string;
begin
  if (not FHostMode) or (FClient = nil) or (FCurrentOrderId = '') then Exit;
  Inc(FPollAttempts);
  Poll := FClient.PollOrderForHostReadOnly(FCurrentBearerToken, FCurrentOrderId, FAppId,
    FHostConfig.DeviceId, FHostConfig.DeviceFingerprint);
  if not Poll.Ok then
  begin
    FLblPollHint.Caption := '查询稍后自动重试，请勿重复付款';
    Exit;
  end;
  if Poll.Status = 'paid' then
  begin
    FPollTimer.Enabled := False;
    if ApplyReturnedEnvelope(Poll.OfflineCode, Poll.AppId, ApplyMsg) then
    begin
      TFoundationCommerceClient.ClearPendingOrderLocal(FAppId);
      FLblPollHint.Caption := '已到账，功能已秒开';
      UpdateStatus('已到账，功能已秒开', False);
      ModalResult := mrOk;
    end
    else
    begin
      FLblPollHint.Caption := ApplyMsg;
      UpdateStatus(ApplyMsg, True);
    end;
    Exit;
  end;
  if (Poll.Status = 'refunded') or (Poll.Status = 'closed') then
  begin
    FPollTimer.Enabled := False;
    TFoundationCommerceClient.ClearPendingOrderLocal(FAppId);
    FLblPollHint.Caption := Poll.Message;
    UpdateStatus(Poll.Message, True);
    Exit;
  end;
  FLblPollHint.Caption := '支付核实中，请勿重复付款';
  FPollTimer.Interval := TFoundationCommerceClient.GentleBackoffMs(FPollAttempts);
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

procedure TLicenseAuthDialog.OnCatalogItemChanged(Sender: TObject);
begin
  if FUpdatingSelection then Exit;
  RefreshQuoteAndUi;
end;

procedure TLicenseAuthDialog.OnPassportLoginClick(Sender: TObject);
var
  Sess: TPassportSession;
  Err: string;
begin
  if not FHostMode or (FClient = nil) then Exit;
  if FClient.BindOrLoginPassport(FEdtPassportPhone.Text, FEdtPassportPin.Text,
    FHostConfig.DeviceId, Sess, Err) then
  begin
    FCurrentBearerToken := Sess.AccessToken;
    FLblLoyaltyBadge.Caption := Sess.DiscountBadge;
    FCatalog := FClient.FetchHostCatalog(FCurrentBearerToken, FAppId);
    PopulateCatalogUi;
    RefreshQuoteAndUi;
    UpdateStatus('通行证已登录：' + Sess.DiscountBadge, False);
  end
  else
    UpdateStatus(Err, True);
end;

procedure TLicenseAuthDialog.OnTicketRedeemClick(Sender: TObject);
begin
  TriggerTicketRedeemForTest('');
end;

function TLicenseAuthDialog.TriggerTicketRedeemForTest(const ATemplateId: string): Boolean;
var
  Res: TTicketRedeemInfo;
  ApplyMsg: string;
begin
  Result := False;
  if (not FHostMode) or (FClient = nil) then Exit;
  Res := FClient.RedeemTicket(FCurrentBearerToken, FAppId, FHostConfig.DeviceId,
    FHostConfig.DeviceFingerprint, ATemplateId);
  if not Res.Ok then
  begin
    UpdateStatus(Res.ErrorMessage, True);
    Exit;
  end;
  if ApplyReturnedEnvelope(Res.OfflineCode, Res.AppId, ApplyMsg) then
  begin
    UpdateStatus(Res.Message, False);
    Result := True;
    ModalResult := mrOk;
  end
  else
    UpdateStatus(ApplyMsg, True);
end;

procedure TLicenseAuthDialog.OnCreateOrderClick(Sender: TObject);
begin
  TriggerCreateOrderForTest;
end;

function TLicenseAuthDialog.TriggerCreateOrderForTest: Boolean;
var
  Items: TArray<TCashierCartItem>;
  Chk: TCashierCheckoutInfo;
  Pending: TPendingCashierOrder;
  IdemKey: string;
begin
  Result := False;
  if (not FHostMode) or (FClient = nil) or FCatalog.IsOfflineFallback then Exit;
  Items := BuildSelectedCartItems;
  if Length(Items) = 0 then
  begin
    UpdateStatus('请先勾选至少一项要开通的项目', True);
    Exit;
  end;
  if FCurrentQuote.Ok and FCurrentQuote.BelowMinCheckout then
  begin
    UpdateStatus(FCurrentQuote.MinCheckoutHint, True);
    Exit;
  end;
  IdemKey := Format('%s-%d-%d', [FAppId, Length(Items), GetTickCount64]);
  Chk := FClient.CheckoutItems(FCurrentBearerToken, FSelectedProvider, Items, IdemKey, '', FAppId);
  if not Chk.Ok then
  begin
    UpdateStatus(Chk.ErrorMessage, True);
    Exit;
  end;
  FCurrentOrderId := Chk.OrderId;
  FQrBox.Payload := IfThen(Chk.QrCodeData <> '', Chk.QrCodeData, Chk.PayUrl);
  Pending := Default(TPendingCashierOrder);
  Pending.OrderId := Chk.OrderId;
  Pending.OutTradeNo := Chk.OutTradeNo;
  Pending.Provider := FSelectedProvider;
  Pending.QrCodeData := Chk.QrCodeData;
  Pending.PayUrl := Chk.PayUrl;
  Pending.HostAppId := FAppId;
  Pending.AmountMinor := Chk.AmountMinor;
  Pending.Items := Items;
  TFoundationCommerceClient.SavePendingOrderLocal(FAppId, Pending);
  FLblPollHint.Caption := '等待手机扫码 → 付款后将自动核实解锁';
  UpdateStatus('收款码已生成，请使用手机扫码付款（请勿重复付款）', False);
  FPollAttempts := 0;
  FPollTimer.Interval := TFoundationCommerceClient.GentleBackoffMs(1);
  FPollTimer.Enabled := True;
  Result := True;
end;

procedure TLicenseAuthDialog.OnRefreshOrderClick(Sender: TObject);
begin
  if FHostMode and (FCurrentOrderId <> '') then
    DoReadOnlyPollOnce
  else
    UpdateStatus('支付核实仅查询本机账单，请先生成收款码并完成手机扫码。', False);
end;

function TLicenseAuthDialog.TriggerPollOnceForTest: Boolean;
begin
  DoReadOnlyPollOnce;
  Result := ModalResult = mrOk;
end;

procedure TLicenseAuthDialog.OnPollTimerTick(Sender: TObject);
begin
  DoReadOnlyPollOnce;
end;

procedure TLicenseAuthDialog.OnWebHandoffClick(Sender: TObject);
begin
  TriggerWebHandoffForTest('bundle');
end;

function TLicenseAuthDialog.TriggerWebHandoffForTest(const AIntent: string): Boolean;
var
  Res: TWebHandoffInfo;
begin
  Result := False;
  if (not FHostMode) or (FClient = nil) then Exit;
  Res := FClient.CreateWebHandoff(FCurrentBearerToken, FAppId, FHostConfig.DeviceId,
    AIntent, BuildSelectedCartItems);
  if not Res.Ok then
  begin
    UpdateStatus(Res.ErrorMessage, True);
    Exit;
  end;
  FLastWebHandoffUrl := Res.HandoffUrl;
  if not FHostConfig.SuppressExternalBrowser then
    ShellExecuteW(Handle, 'open', PChar(Res.HandoffUrl), nil, nil, SW_SHOWNORMAL);
  UpdateStatus('已生成一次性官网收银台链接（5 分钟内有效）', False);
  Result := True;
end;

procedure TLicenseAuthDialog.OnPasteClick(Sender: TObject);
begin
  if Clipboard.AsText <> '' then
    FEdtKey.Text := Trim(Clipboard.AsText);
end;

procedure TLicenseAuthDialog.OnCopyDeviceClick(Sender: TObject);
begin
  if FHostMode and (Trim(FHostConfig.DeviceId) <> '') then
  begin
    Clipboard.AsText := FHostConfig.DeviceId;
    UpdateStatus('已复制本机标识到剪贴板', False);
    Exit;
  end;
  EnsureSafeLicenseRef;
  if FLicense <> nil then
    Clipboard.AsText := FLicense.GetDeviceId
  else
    Clipboard.AsText := FEdtDeviceId.Text;
  UpdateStatus('已复制本机标识到剪贴板', False);
end;

procedure TLicenseAuthDialog.OnActivateClick(Sender: TObject);
begin
  TriggerOfflineActivateForTest(FEdtKey.Text);
end;

function TLicenseAuthDialog.TriggerOfflineActivateForTest(const ACode: string): Boolean;
var
  Key, EnvApp, EnvExp, Err, ApplyMsg: string;
begin
  Result := False;
  Key := Trim(ACode);
  if Key = '' then
  begin
    UpdateStatus('请先粘贴以 DK1. 开头的离线授权码', True);
    Exit;
  end;
  if Key.StartsWith('DK1.') then
  begin
    if not TFoundationCommerceClient.ValidateOfflineCodeEnvelopeSyntax(Key, EnvApp, EnvExp, Err) then
    begin
      UpdateStatus(Err, True);
      Exit;
    end;
    if not ApplyReturnedEnvelope(Key, EnvApp, ApplyMsg) then
    begin
      UpdateStatus(ApplyMsg, True);
      Exit;
    end;
    FActivationResult := TLicenseInfo.Empty;
    FActivationResult.LicenseKey := Key;
    FActivationResult.Status := lsValid;
    UpdateStatus('离线授权码校验通过，已安全保存至本机', False);
    ModalResult := mrOk;
    Exit(True);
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
    Result := True;
  end
  else
    UpdateStatus('激活失败，请核对授权码后重试', True);
end;

procedure TLicenseAuthDialog.OnRecoverClick(Sender: TObject);
var
  YuanVal: Double;
  AmtMinor: Int64;
  Res: TTierARecoverInfo;
  ApplyMsg, DevId, DevFp: string;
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
  DevId := IfThen(FHostMode and (FHostConfig.DeviceId <> ''), FHostConfig.DeviceId, 'desktop-device');
  DevFp := IfThen(FHostMode and (FHostConfig.DeviceFingerprint <> ''), FHostConfig.DeviceFingerprint, 'desktop-fp-local');
  Res := FClient.RecoverLicenseTierA(FEdtPhone.Text, FEdtTail4.Text, AmtMinor,
    FAppId, DevId, DevFp);
  if Res.Ok then
  begin
    if ApplyReturnedEnvelope(Res.OfflineCode, Res.AppId, ApplyMsg) then
    begin
      UpdateStatus('已仅恢复本机软件授权（未修改口令，未打开云金库）', False);
      ModalResult := mrOk;
    end
    else
      UpdateStatus(ApplyMsg, True);
  end
  else
    UpdateStatus(Res.ErrorMessage, True);
end;

procedure TLicenseAuthDialog.OnCloseClick(Sender: TObject);
begin
  FPollTimer.Enabled := False;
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

function TLicenseAuthDialog.GetQrMatrixSize: Integer;
begin
  if FQrBox <> nil then
    Result := FQrBox.LastMatrixSize
  else
    Result := 0;
end;

procedure TLicenseAuthDialog.CollectCaptionsFrom(AParent: TWinControl; var AOut: string);
var
  I: Integer;
  C: TControl;
begin
  for I := 0 to AParent.ControlCount - 1 do
  begin
    C := AParent.Controls[I];
    if C is TLabel then
      AOut := AOut + ' ' + TLabel(C).Caption
    else if C is TRadioButton then
      AOut := AOut + ' ' + TRadioButton(C).Caption
    else if C is TCheckBox then
      AOut := AOut + ' ' + TCheckBox(C).Caption
    else if C is THbButton then
      AOut := AOut + ' ' + THbButton(C).Caption
    else if C is TEdit then
      AOut := AOut + ' ' + TEdit(C).TextHint;
    if C is TWinControl then
      CollectCaptionsFrom(TWinControl(C), AOut);
  end;
end;

function TLicenseAuthDialog.CollectVisibleCaptions: string;
begin
  Result := Caption;
  CollectCaptionsFrom(Self, Result);
end;

procedure TLicenseAuthDialog.SaveShowcasePng(const AFilePath: string);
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

class function TLicenseAuthDialog.ExecuteHostCashier(AOwner: TComponent;
  const AConfig: THostCashierConfig): Boolean;
var
  Dlg: TLicenseAuthDialog;
begin
  // Free-forever tools NEVER mount the cashier dialog (fail-closed).
  if TFoundationCommerceClient.IsFreeForeverAppId(AConfig.HostAppId) then
    Exit(False);
  Dlg := TLicenseAuthDialog.Create(AOwner);
  try
    Dlg.ConfigureHostCashier(AConfig);
    if Dlg.FCatalog.Ok and (Dlg.FCatalog.FreeForever or (not Dlg.FCatalog.CashierEnabled)) then
      Exit(False);
    Result := Dlg.ShowModal = mrOk;
  finally
    Dlg.Free;
  end;
end;

end.
