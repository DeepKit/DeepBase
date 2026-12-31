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
  Winapi.Messages,
  Winapi.MultiMon,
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
    FLblPassportCaption: TLabel;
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
    FRightPayScroll: TScrollBox;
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
    FLblRecoverPhone: TLabel;
    FLblRecoverTail4: TLabel;
    FLblRecoverAmount: TLabel;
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
    FPPI: Integer;
    FInRelayout: Boolean;

    function S(APx: Integer): Integer;
    function ResolveMonitorWorkRect: TRect;
    function MeasureWrappedHeight(ALabel: TLabel; AWidth, AMinHeight: Integer): Integer;
    procedure SetFontPt(AFont: TFont; APt, APPI: Integer);
    procedure ApplyDpiFonts(APPI: Integer);
    procedure RelayoutRightPayPane;
    procedure RelayoutUi(APPI: Integer);
    procedure WMDpiChanged(var Msg: TMessage); message WM_DPICHANGED;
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
  protected
    procedure ChangeScale(M, D: Integer; isDpiChange: Boolean); override;
    procedure Resize; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    procedure ConfigureOffer(const AAppId, AProductId: string; AAmountMinor: Int64;
      APriorOwnedApps: Integer; AGraceExpired: Boolean = False;
      AClient: TFoundationCommerceClient = nil);
    procedure ConfigureHostCashier(const AConfig: THostCashierConfig);
    procedure SaveShowcasePng(const AFilePath: string);
    procedure ApplyDpiForTest(APPI: Integer);
    function VerifyRightPaneLayoutForTest(out AReport: string): Boolean;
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
  if FPPI >= 96 then
    Ppi := FPPI
  else
    Ppi := Max(96, CurrentPPI);
  Result := MulDiv(APx, Ppi, 96);
end;

function TLicenseAuthDialog.ResolveMonitorWorkRect: TRect;
var
  Mon: HMONITOR;
  Info: TMonitorInfo;
begin
  if HandleAllocated then
    Mon := MonitorFromWindow(Handle, MONITOR_DEFAULTTONEAREST)
  else
    Mon := MonitorFromPoint(Point(0, 0), MONITOR_DEFAULTTONEAREST);
  FillChar(Info, SizeOf(Info), 0);
  Info.cbSize := SizeOf(Info);
  if GetMonitorInfo(Mon, @Info) then
    Result := Info.rcWork
  else
    Result := Rect(0, 0, S(1280), S(800));
end;

procedure TLicenseAuthDialog.SetFontPt(AFont: TFont; APt, APPI: Integer);
begin
  if AFont <> nil then
    AFont.Height := -MulDiv(APt, Max(96, APPI), 72);
end;

function TLicenseAuthDialog.MeasureWrappedHeight(ALabel: TLabel;
  AWidth, AMinHeight: Integer): Integer;
var
  R: TRect;
  LDc: HDC;
  OldFont: HGDIOBJ;
  Txt: string;
begin
  Result := AMinHeight;
  if (ALabel = nil) or (AWidth <= 0) then
    Exit;
  Txt := ALabel.Caption;
  if Txt = '' then
    Exit;
  LDc := GetDC(0);
  try
    OldFont := SelectObject(LDc, ALabel.Font.Handle);
    try
      R := Rect(0, 0, AWidth, 0);
      DrawTextW(LDc, PChar(Txt), Length(Txt), R,
        DT_CALCRECT or DT_WORDBREAK or DT_NOPREFIX);
      Result := Max(AMinHeight, R.Bottom - R.Top + S(4));
    finally
      SelectObject(LDc, OldFont);
    end;
  finally
    ReleaseDC(0, LDc);
  end;
end;

procedure TLicenseAuthDialog.ApplyDpiFonts(APPI: Integer);
var
  I: Integer;
  C: TComponent;
begin
  for I := 0 to ComponentCount - 1 do
  begin
    C := Components[I];
    if C is TLabel then SetFontPt(TLabel(C).Font, 9, APPI)
    else if C is TEdit then SetFontPt(TEdit(C).Font, 9, APPI)
    else if C is TMemo then SetFontPt(TMemo(C).Font, 9, APPI);
  end;
  SetFontPt(FLblTitle.Font, 14, APPI);
  SetFontPt(FLblLoyaltyBadge.Font, 10, APPI);
  SetFontPt(FLblPrice.Font, 15, APPI);
  SetFontPt(FLblPassportNote.Font, 8, APPI);
  SetFontPt(FLblTwoChoice.Font, 8, APPI);
  SetFontPt(FLblPollHint.Font, 8, APPI);
end;

procedure TLicenseAuthDialog.RelayoutRightPayPane;
var
  PadR, ScrollPad, AvailW, ContentW, Gap, BtnW3, BtnW2, RY, QrSide, H, InfoX, InfoW: Integer;
  procedure PlaceLbl(Lbl: TLabel; MinH, XPos, WPos: Integer; var YPos: Integer);
  begin
    if (Lbl <> nil) and Lbl.Visible then
    begin
      Lbl.WordWrap := True;
      H := MeasureWrappedHeight(Lbl, WPos, MinH);
      Lbl.SetBounds(XPos, YPos, WPos, H);
      Inc(YPos, H + S(6));
    end;
  end;
begin
  if (FRightPayScroll = nil) or (FRightPayPanel = nil) then Exit;
  AvailW := FRightPayPanel.Width;
  if FRightPayScroll.HandleAllocated and (FRightPayScroll.ClientWidth > 0) then
    AvailW := Min(AvailW, FRightPayScroll.ClientWidth);
  PadR := Min(S(16), Max(8, AvailW div 24));
  ScrollPad := Max(18, GetSystemMetrics(SM_CXVSCROLL) + 4);
  ContentW := Max(80, AvailW - PadR * 2 - ScrollPad);
  Gap := Min(S(8), Max(4, ContentW div 32));
  RY := S(12);
  if FHostMode then
  begin
    if ((ContentW - Gap * 2) div 3) >= S(88) then
    begin
      BtnW3 := (ContentW - Gap * 2) div 3;
      FBtnWechat.SetBounds(PadR, RY, BtnW3, S(32));
      FBtnAlipay.SetBounds(PadR + BtnW3 + Gap, RY, BtnW3, S(32));
      FBtnCreateOrder.SetBounds(PadR + (BtnW3 + Gap) * 2, RY, ContentW - (BtnW3 + Gap) * 2, S(32));
    end
    else
    begin
      BtnW2 := (ContentW - Gap) div 2;
      FBtnWechat.SetBounds(PadR, RY, BtnW2, S(32));
      FBtnAlipay.SetBounds(PadR + BtnW2 + Gap, RY, ContentW - BtnW2 - Gap, S(32));
      Inc(RY, S(38));
      FBtnCreateOrder.SetBounds(PadR, RY, ContentW, S(32));
    end;
    Inc(RY, S(42));
    QrSide := Max(64, Min(S(168), ContentW - S(12)));
    FQrBox.SetBounds(PadR + (ContentW - QrSide) div 2, RY, QrSide, QrSide);
    Inc(RY, QrSide + S(10));
    PlaceLbl(FLblPrice, S(28), PadR, ContentW, RY);
    PlaceLbl(FLblBreakdown, S(20), PadR, ContentW, RY);
    PlaceLbl(FLblTwoChoice, S(20), PadR, ContentW, RY);
    PlaceLbl(FLblPayback, S(20), PadR, ContentW, RY);
    PlaceLbl(FLblFreeHonesty, S(20), PadR, ContentW, RY);
    PlaceLbl(FLblPollHint, S(18), PadR, ContentW, RY);
    FBtnRefreshOrder.SetBounds(PadR, RY, Min(ContentW, S(210)), S(32)); Inc(RY, S(38));
    FBtnWebHandoff.SetBounds(PadR, RY, ContentW, S(34)); Inc(RY, S(44));
    FRightPayScroll.VertScrollBar.Range := RY;
  end
  else
  begin
    FBtnWechat.SetBounds(PadR, RY, Min(S(108), ContentW div 2 - Gap), S(32));
    FBtnAlipay.SetBounds(PadR + FBtnWechat.Width + Gap, RY, Min(S(108), ContentW div 2 - Gap), S(32));
    Inc(RY, S(44));
    QrSide := Min(S(196), Max(S(96), ContentW div 3));
    FQrBox.SetBounds(PadR, RY, QrSide, QrSide);
    InfoX := PadR + QrSide + S(20);
    InfoW := Max(80, ContentW - QrSide - S(20));
    PlaceLbl(FLblPrice, S(28), InfoX, InfoW, RY);
    PlaceLbl(FLblBreakdown, S(20), InfoX, InfoW, RY);
    PlaceLbl(FLblTwoChoice, S(20), InfoX, InfoW, RY);
    PlaceLbl(FLblPayback, S(20), InfoX, InfoW, RY);
    PlaceLbl(FLblFreeHonesty, S(20), InfoX, InfoW, RY);
    PlaceLbl(FLblPollHint, S(18), InfoX, InfoW, RY);
    FBtnRefreshOrder.SetBounds(InfoX, RY, Min(InfoW, S(200)), S(32)); Inc(RY, S(40));
    FRightPayScroll.VertScrollBar.Range := Max(RY, PadR + S(44) + QrSide + S(16));
  end;
end;

procedure TLicenseAuthDialog.RelayoutUi(APPI: Integer);
var
  CW, Pad, BadgeW, TitleW, FullW, HY, CloseW, StatusW, StatusH, NoteX, FieldW, BtnX: Integer;
begin
  if FInRelayout or (FHeader = nil) then
    Exit;
  FInRelayout := True;
  try
    if APPI >= 96 then
      FPPI := APPI
    else if FPPI < 96 then
      FPPI := Max(96, CurrentPPI);
    ApplyDpiFonts(FPPI);

    CW := Max(320, ClientWidth);
    Pad := Min(S(24), Max(8, CW div 40));
    FullW := Max(200, CW - Pad * 2);

    // Header
    BadgeW := Min(S(240), CW div 3);
    TitleW := Max(120, FullW - BadgeW - S(12));
    FLblTitle.SetBounds(Pad, S(10), TitleW, MeasureWrappedHeight(FLblTitle, TitleW, S(26)));
    FLblLoyaltyBadge.SetBounds(CW - Pad - BadgeW, S(14), BadgeW, S(22));
    HY := FLblTitle.Top + FLblTitle.Height + S(4);
    FLblSub.WordWrap := True;
    FLblSub.SetBounds(Pad, HY, FullW, MeasureWrappedHeight(FLblSub, FullW, S(18)));
    Inc(HY, FLblSub.Height + S(2));
    FLblHonestyPromise.WordWrap := True;
    FLblHonestyPromise.SetBounds(Pad, HY, FullW, MeasureWrappedHeight(FLblHonestyPromise, FullW, S(18)));
    Inc(HY, FLblHonestyPromise.Height + S(2));
    if FLblGraceNotice.Visible then
    begin
      FLblGraceNotice.WordWrap := True;
      FLblGraceNotice.SetBounds(Pad, HY, FullW, MeasureWrappedHeight(FLblGraceNotice, FullW, S(18)));
      Inc(HY, FLblGraceNotice.Height + S(2));
    end;
    FHeader.Height := Max(S(92), HY + S(8));

    // Passport bar
    FPassportBar.Height := S(40);
    FLblPassportCaption.SetBounds(Pad, S(11), Min(S(108), FullW div 5), S(20));
    FEdtPassportPhone.SetBounds(Pad + FLblPassportCaption.Width + S(4), S(7), Min(S(170), FullW div 4), S(26));
    FEdtPassportPin.SetBounds(FEdtPassportPhone.Left + FEdtPassportPhone.Width + S(6), S(7), Min(S(86), FullW div 7), S(26));
    FBtnPassportLogin.SetBounds(FEdtPassportPin.Left + FEdtPassportPin.Width + S(6), S(6), Min(S(138), Max(80, CW - Pad - (FEdtPassportPin.Left + FEdtPassportPin.Width + S(6)))), S(28));
    NoteX := FBtnPassportLogin.Left + FBtnPassportLogin.Width + S(8);
    FLblPassportNote.Visible := (CW - NoteX - Pad) >= S(120);
    if FLblPassportNote.Visible then FLblPassportNote.SetBounds(NoteX, S(12), CW - NoteX - Pad, S(18));

    // Tab bar
    FTabBar.Height := S(46);
    FBtnTabPay.SetBounds(Pad, S(7), Min(S(110), FullW div 4), S(32));
    FBtnTabOffline.SetBounds(FBtnTabPay.Left + FBtnTabPay.Width + S(8), S(7), Min(S(116), FullW div 4), S(32));
    FBtnTabRecover.SetBounds(FBtnTabOffline.Left + FBtnTabOffline.Width + S(8), S(7), Min(S(116), FullW div 4), S(32));

    // Enforce deterministic top-bar stacking order: Header -> PassportBar -> TabBar
    FHeader.Top := 0;
    FPassportBar.Top := FHeader.Height;
    FTabBar.Top := FHeader.Height + IfThen(FPassportBar.Visible, FPassportBar.Height, 0);

    // Bottom status bar
    CloseW := Min(S(88), Max(64, FullW div 6));
    StatusW := Max(100, FullW - CloseW - S(16));
    StatusH := MeasureWrappedHeight(FLblStatus, StatusW, S(24));
    FBottomBar.Height := Max(S(54), StatusH + S(20));
    FLblStatus.SetBounds(Pad, (FBottomBar.Height - StatusH) div 2, StatusW, StatusH);
    FBtnClose.SetBounds(CW - Pad - CloseW, (FBottomBar.Height - S(34)) div 2, CloseW, S(34));

    // Checkout page split
    if FHostMode then
      FRightPayPanel.Width := Min(S(404), Max(220, Round(CW * 0.43)));
    RelayoutRightPayPane;

    // Offline activation page
    FieldW := Max(S(200), FullW - S(104));
    BtnX := Pad + FieldW + S(12);
    FLblKey.SetBounds(Pad, S(20), FullW, MeasureWrappedHeight(FLblKey, FullW, S(20)));
    FEdtKey.SetBounds(Pad, S(48), FieldW, S(112));
    FBtnPaste.SetBounds(BtnX, S(48), S(88), S(34));
    FEdtDeviceId.SetBounds(Pad, S(176), FieldW, S(28));
    FBtnCopyDeviceId.SetBounds(BtnX, S(174), S(88), S(30));
    FBtnActivate.SetBounds(Pad, S(224), S(180), S(38));

    // Recovery page
    HY := MeasureWrappedHeight(FLblRecoverWarn, FullW, S(38));
    FLblRecoverWarn.SetBounds(Pad, S(18), FullW, HY);
    Inc(HY, S(32));
    FLblRecoverPhone.SetBounds(Pad, HY + S(4), S(142), S(20));
    FEdtPhone.SetBounds(Pad + S(150), HY, Min(S(260), Max(S(160), FullW - S(150))), S(28));
    Inc(HY, S(42));
    FLblRecoverTail4.SetBounds(Pad, HY + S(4), S(142), S(20));
    FEdtTail4.SetBounds(Pad + S(150), HY, S(140), S(28));
    Inc(HY, S(42));
    FLblRecoverAmount.SetBounds(Pad, HY + S(4), S(142), S(20));
    FEdtAmountYuan.SetBounds(Pad + S(150), HY, S(180), S(28));
    Inc(HY, S(52));
    FBtnRecover.SetBounds(Pad + S(150), HY, Min(S(220), Max(S(160), FullW - S(150))), S(38));
  finally
    FInRelayout := False;
  end;
end;

procedure TLicenseAuthDialog.ChangeScale(M, D: Integer; isDpiChange: Boolean);
begin
  inherited ChangeScale(M, D, isDpiChange);
  if isDpiChange and (D > 0) then
  begin
    FPPI := Max(96, MulDiv(Max(96, FPPI), M, D));
    RelayoutUi(FPPI);
  end;
end;

procedure TLicenseAuthDialog.WMDpiChanged(var Msg: TMessage);
begin
  inherited;
  if Msg.WParamLo >= 96 then begin FPPI := Msg.WParamLo; RelayoutUi(FPPI); end;
end;

procedure TLicenseAuthDialog.Resize;
begin
  inherited Resize;
  RelayoutUi(FPPI);
end;

constructor TLicenseAuthDialog.Create(AOwner: TComponent);
begin
  inherited CreateNew(AOwner);
  FPPI := Max(96, CurrentPPI);
  Caption := '深工坊 · 开通、激活与找回';
  Width := S(620);
  Height := S(520);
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
  RelayoutUi(FPPI);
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
  FHeader.BevelOuter := bvNone;
  FHeader.ParentBackground := False;
  FHeader.StyleElements := [];

  FLblTitle := TLabel.Create(Self);
  FLblTitle.Parent := FHeader;
  FLblTitle.Caption := '开通深工坊会员 · 跨软件享折上折';
  FLblTitle.Font.Style := [fsBold];

  FLblLoyaltyBadge := TLabel.Create(Self);
  FLblLoyaltyBadge.Parent := FHeader;
  FLblLoyaltyBadge.Caption := TFoundationCommerceClient.PlainChineseLoyaltyBadge(FPriorOwnedApps);
  FLblLoyaltyBadge.Font.Style := [fsBold];
  FLblLoyaltyBadge.Alignment := taRightJustify;

  FLblSub := TLabel.Create(Self);
  FLblSub.Parent := FHeader;
  FLblSub.Caption := '微信或支付宝扫码付款，到账后 2 秒内自动解锁本机';

  FLblHonestyPromise := TLabel.Create(Self);
  FLblHonestyPromise.Parent := FHeader;
  FLblHonestyPromise.Caption := TFoundationCommerceClient.DefaultExpiryHonestyPromise;

  FLblGraceNotice := TLabel.Create(Self);
  FLblGraceNotice.Parent := FHeader;
  FLblGraceNotice.Caption := '授权已到期：历史家当永久可读、可免费导出基础明文、可删除。';
  FLblGraceNotice.Visible := False;

  FPassportBar := TPanel.Create(Self);
  FPassportBar.Parent := Self;
  FPassportBar.Align := alTop;
  FPassportBar.BevelOuter := bvNone;
  FPassportBar.ParentBackground := False;
  FPassportBar.StyleElements := [];
  FPassportBar.Visible := False;

  FLblPassportCaption := TLabel.Create(Self);
  FLblPassportCaption.Parent := FPassportBar;
  FLblPassportCaption.Caption := '通行证（可选）：';
  FEdtPassportPhone := TEdit.Create(Self);
  FEdtPassportPhone.Parent := FPassportBar;
  FEdtPassportPhone.TextHint := '手机号（免注册也能直接买）';

  FEdtPassportPin := TEdit.Create(Self);
  FEdtPassportPin.Parent := FPassportBar;
  FEdtPassportPin.PasswordChar := '*';
  FEdtPassportPin.MaxLength := 4;
  FEdtPassportPin.TextHint := '4 位口令';

  FBtnPassportLogin := THbButton.Create(Self);
  FBtnPassportLogin.Parent := FPassportBar;
  FBtnPassportLogin.Kind := bkSoft;
  FBtnPassportLogin.Caption := '登录享老客折上折';
  FBtnPassportLogin.OnClick := OnPassportLoginClick;

  FLblPassportNote := TLabel.Create(Self);
  FLblPassportNote.Parent := FPassportBar;
  FLblPassportNote.Caption := '仅用于老客折扣，绝不解密云金库';

  FTabBar := TPanel.Create(Self);
  FTabBar.Parent := Self;
  FTabBar.Align := alTop;
  FTabBar.BevelOuter := bvNone;
  FTabBar.ParentBackground := False;
  FTabBar.StyleElements := [];

  FBtnTabPay := THbButton.Create(Self);
  FBtnTabPay.Parent := FTabBar;
  FBtnTabPay.Tag := 0;
  FBtnTabPay.Caption := '扫码开通';
  FBtnTabPay.OnClick := OnTabClick;

  FBtnTabOffline := THbButton.Create(Self);
  FBtnTabOffline.Parent := FTabBar;
  FBtnTabOffline.Tag := 1;
  FBtnTabOffline.Caption := '粘贴激活码';
  FBtnTabOffline.OnClick := OnTabClick;

  FBtnTabRecover := THbButton.Create(Self);
  FBtnTabRecover.Parent := FTabBar;
  FBtnTabRecover.Tag := 2;
  FBtnTabRecover.Caption := '免短信找回';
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

  FRightPayScroll := TScrollBox.Create(Self);
  FRightPayScroll.Parent := FRightPayPanel;
  FRightPayScroll.Align := alClient;
  FRightPayScroll.BorderStyle := bsNone;
  FRightPayScroll.HorzScrollBar.Visible := False;
  FRightPayScroll.VertScrollBar.Tracking := True;
  FRightPayScroll.StyleElements := [];

  FBtnWechat := THbButton.Create(Self);
  FBtnWechat.Parent := FRightPayScroll;
  FBtnWechat.Caption := '微信支付';
  FBtnWechat.OnClick := OnProviderClick;

  FBtnAlipay := THbButton.Create(Self);
  FBtnAlipay.Parent := FRightPayScroll;
  FBtnAlipay.Caption := '支付宝';
  FBtnAlipay.OnClick := OnProviderClick;

  FBtnCreateOrder := THbButton.Create(Self);
  FBtnCreateOrder.Parent := FRightPayScroll;
  FBtnCreateOrder.Kind := bkPrimary;
  FBtnCreateOrder.Caption := '生成收款码';
  FBtnCreateOrder.OnClick := OnCreateOrderClick;
  FBtnCreateOrder.Visible := False;

  FQrBox := TVectorQrPaintBox.Create(Self);
  FQrBox.Parent := FRightPayScroll;
  FQrBox.Payload := '';

  FLblPrice := TLabel.Create(Self);
  FLblPrice.Parent := FRightPayScroll;
  FLblPrice.Font.Style := [fsBold];
  FLblPrice.Caption := Format('实付 %.2f 元 / 年', [FAmountMinor / 100.0]);

  FLblBreakdown := TLabel.Create(Self);
  FLblBreakdown.Parent := FRightPayScroll;
  FLblBreakdown.WordWrap := True;
  FLblBreakdown.Caption := '';

  FLblTwoChoice := TLabel.Create(Self);
  FLblTwoChoice.Parent := FRightPayScroll;
  FLblTwoChoice.WordWrap := True;
  FLblTwoChoice.Caption := '';
  FLblTwoChoice.Visible := False;

  FLblPayback := TLabel.Create(Self);
  FLblPayback.Parent := FRightPayScroll;
  FLblPayback.WordWrap := True;
  FLblPayback.Caption := TFoundationCommerceClient.PlainChinesePaybackLine(FAmountMinor);

  FLblFreeHonesty := TLabel.Create(Self);
  FLblFreeHonesty.Parent := FRightPayScroll;
  FLblFreeHonesty.WordWrap := True;
  FLblFreeHonesty.Caption := '免费版说明：若您只需单机基础功能、查看与导出历史记录，免费版已经够用。';

  FLblPollHint := TLabel.Create(Self);
  FLblPollHint.Parent := FRightPayScroll;
  FLblPollHint.WordWrap := True;
  FLblPollHint.Caption := '支付确认仅查询本机账单，请勿重复扫码付款。';

  FBtnRefreshOrder := THbButton.Create(Self);
  FBtnRefreshOrder.Parent := FRightPayScroll;
  FBtnRefreshOrder.Kind := bkSoft;
  FBtnRefreshOrder.Caption := '已付款，立即核实状态';
  FBtnRefreshOrder.OnClick := OnRefreshOrderClick;

  FBtnWebHandoff := THbButton.Create(Self);
  FBtnWebHandoff.Parent := FRightPayScroll;
  FBtnWebHandoff.Kind := bkGhost;
  FBtnWebHandoff.Caption := '去 deepkit.top 官网跨软件组合凑单 / 团购 / 满 20 元申请发票';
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

  FEdtKey := TMemo.Create(Self);
  FEdtKey.Parent := FPageOffline;
  FEdtKey.ScrollBars := ssVertical;

  FBtnPaste := THbButton.Create(Self);
  FBtnPaste.Parent := FPageOffline;
  FBtnPaste.Kind := bkGhost;
  FBtnPaste.Caption := '粘贴';
  FBtnPaste.OnClick := OnPasteClick;

  FEdtDeviceId := TEdit.Create(Self);
  FEdtDeviceId.Parent := FPageOffline;
  FEdtDeviceId.ReadOnly := True;
  FEdtDeviceId.Text := '本机设备标识：深工坊便携安全模式';

  FBtnCopyDeviceId := THbButton.Create(Self);
  FBtnCopyDeviceId.Parent := FPageOffline;
  FBtnCopyDeviceId.Kind := bkGhost;
  FBtnCopyDeviceId.Caption := '复制';
  FBtnCopyDeviceId.OnClick := OnCopyDeviceClick;

  FBtnActivate := THbButton.Create(Self);
  FBtnActivate.Parent := FPageOffline;
  FBtnActivate.Kind := bkPrimary;
  FBtnActivate.Caption := '立即离线激活';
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

  FLblRecoverPhone := TLabel.Create(Self);
  FLblRecoverPhone.Parent := FPageRecover;
  FLblRecoverPhone.Caption := '下单手机号：';
  FEdtPhone := TEdit.Create(Self);
  FEdtPhone.Parent := FPageRecover;
  FEdtPhone.TextHint := '11 位手机号';

  FLblRecoverTail4 := TLabel.Create(Self);
  FLblRecoverTail4.Parent := FPageRecover;
  FLblRecoverTail4.Caption := '账单单号后 4 位：';
  FEdtTail4 := TEdit.Create(Self);
  FEdtTail4.Parent := FPageRecover;
  FEdtTail4.MaxLength := 4;
  FEdtTail4.TextHint := '如 5678';

  FLblRecoverAmount := TLabel.Create(Self);
  FLblRecoverAmount.Parent := FPageRecover;
  FLblRecoverAmount.Caption := '实付金额（元）：';
  FEdtAmountYuan := TEdit.Create(Self);
  FEdtAmountYuan.Parent := FPageRecover;
  FEdtAmountYuan.TextHint := '精确到分，如 99.00';

  FBtnRecover := THbButton.Create(Self);
  FBtnRecover.Parent := FPageRecover;
  FBtnRecover.Kind := bkPrimary;
  FBtnRecover.Caption := '验证账单并仅恢复授权';
  FBtnRecover.OnClick := OnRecoverClick;

  // Bottom Status Bar
  FBottomBar := TPanel.Create(Self);
  FBottomBar.Parent := Self;
  FBottomBar.Align := alBottom;
  FBottomBar.BevelOuter := bvNone;
  FBottomBar.ParentBackground := False;
  FBottomBar.StyleElements := [];

  FLblStatus := TLabel.Create(Self);
  FLblStatus.Parent := FBottomBar;
  FLblStatus.WordWrap := True;
  FLblStatus.Caption := '第 1 款原价 · 第 2 款 7 折 · 第 3 款 6 折 · 第 4 款 5 折 · 第 5 款起 4 折封顶';

  FBtnClose := THbButton.Create(Self);
  FBtnClose.Parent := FBottomBar;
  FBtnClose.Kind := bkGhost;
  FBtnClose.Caption := '关闭';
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
  FRightPayScroll.Color := AlphaColorToColor(T.SurfaceAlt);
  FPageOffline.Color := AlphaColorToColor(T.Surface);
  FPageRecover.Color := AlphaColorToColor(T.Surface);
  FBottomBar.Color := AlphaColorToColor(T.SurfaceAlt);
  FLblTitle.Font.Color := AlphaColorToColor(T.Ink); FLblTitle.Font.Name := T.FontFamily;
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
  begin FBtnWechat.Kind := bkPrimary; FBtnAlipay.Kind := bkGhost; end
  else
  begin FBtnWechat.Kind := bkGhost; FBtnAlipay.Kind := bkPrimary; end;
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
  var Lbl: TLabel;
  begin
    Lbl := TLabel.Create(FCatalogScroll);
    Lbl.Parent := FCatalogScroll;
    Lbl.Caption := ATitle;
    Lbl.Font.Style := [fsBold];
    SetFontPt(Lbl.Font, 10, FPPI);
    Lbl.Font.Color := AlphaColorToColor(THbTheme.Tokens.Ink);
    Lbl.SetBounds(S(16), Y, W, S(22));
    Inc(Y, S(24));
  end;

  procedure AddNoteLine(const AText: string; AWarning: Boolean = False);
  var Lbl: TLabel; H: Integer;
  begin
    if Trim(AText) = '' then Exit;
    Lbl := TLabel.Create(FCatalogScroll);
    Lbl.Parent := FCatalogScroll;
    Lbl.WordWrap := True;
    Lbl.Caption := AText;
    SetFontPt(Lbl.Font, 8, FPPI);
    if AWarning then Lbl.Font.Color := AlphaColorToColor(THbTheme.Tokens.Warning)
    else Lbl.Font.Color := AlphaColorToColor(THbTheme.Tokens.InkMuted);
    H := MeasureWrappedHeight(Lbl, W - S(8), S(18));
    Lbl.SetBounds(S(18), Y, W - S(8), H);
    Inc(Y, H + S(4));
  end;

  procedure AddSkuRow(const ASku: TCashierCatalogSku; AIsRadio: Boolean; AChecked: Boolean);
  var Binding: TSkuRowBinding; Cap: string;
  begin
    Cap := Format('%s  （%.2f 元）', [ASku.Name, ASku.AmountMinor / 100.0]);
    if ASku.RequiresMinBundle then Cap := Cap + ' · 需满 1 元合单';
    Binding := TSkuRowBinding.Create;
    Binding.Sku := ASku;
    if AIsRadio then
    begin
      Binding.Radio := TRadioButton.Create(FCatalogScroll);
      Binding.Radio.Parent := FCatalogScroll;
      Binding.Radio.Caption := Cap;
      Binding.Radio.Checked := AChecked;
      SetFontPt(Binding.Radio.Font, 9, FPPI);
      Binding.Radio.SetBounds(S(18), Y, W, S(22));
      Binding.Radio.OnClick := OnCatalogItemChanged;
    end
    else
    begin
      Binding.Check := TCheckBox.Create(FCatalogScroll);
      Binding.Check.Parent := FCatalogScroll;
      Binding.Check.Caption := Cap;
      Binding.Check.Checked := AChecked;
      SetFontPt(Binding.Check.Font, 9, FPPI);
      Binding.Check.SetBounds(S(18), Y, W, S(22));
      Binding.Check.OnClick := OnCatalogItemChanged;
    end;
    FSkuBindings.Add(Binding);
    Inc(Y, S(24));
    if Trim(ASku.PerksNote) <> '' then AddNoteLine('  ' + ASku.PerksNote, False)
    else if Trim(ASku.Description) <> '' then AddNoteLine('  ' + ASku.Description, False);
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
    W := Max(80, FCatalogScroll.ClientWidth - S(28) - GetSystemMetrics(SM_CXVSCROLL));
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
        SetFontPt(FBaseNoneRadio.Font, 9, FPPI);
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
      SetFontPt(WLbl.Font, 9, FPPI);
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
  I, TargetW, TargetH, MaxW, MaxH: Integer;
  WorkRect: TRect;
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
  WorkRect := ResolveMonitorWorkRect;
  TargetW := S(960);
  TargetH := S(780);
  MaxW := Max(S(640), Round(WorkRect.Width * 0.92));
  MaxH := Max(S(480), Round(WorkRect.Height * 0.92));
  if TargetW > MaxW then TargetW := MaxW;
  if TargetH > MaxH then TargetH := MaxH;
  SetBounds(WorkRect.Left + (WorkRect.Width - TargetW) div 2,
    WorkRect.Top + (WorkRect.Height - TargetH) div 2, TargetW, TargetH);

  FLblTitle.Caption := IfThen(AConfig.HostDisplayName <> '', AConfig.HostDisplayName + ' · 统一收银台', '深工坊 · 统一收银台');
  FLblSub.Caption := IfThen(AConfig.CurrentStatusLine <> '', AConfig.CurrentStatusLine,
    '微信或支付宝扫码付款，到账后自动解锁本机');
  FLblHonestyPromise.Caption := TFoundationCommerceClient.DefaultExpiryHonestyPromise;
  FLblGraceNotice.Visible := AConfig.IsExpiredGrace;

  FPassportBar.Visible := True;
  FCatalogScroll.Visible := True;
  FCatalogScroll.Align := alClient;
  FRightPayPanel.Align := alRight;
  FBtnCreateOrder.Visible := True;
  FBtnWebHandoff.Visible := True;
  FBtnWebHandoff.Caption := '去官网跨软件凑单 / 团购 / 满 20 元开发票';
  FRightPayScroll.VertScrollBar.Position := 0;

  if Trim(AConfig.DeviceId) <> '' then
    FEdtDeviceId.Text := AConfig.DeviceId;

  // Initialize auth token (Passport if saved, else anonymous device token for zero-login purchase).
  if not FClient.EnsureDeviceAuthToken(FAppId, AConfig.DeviceId, AConfig.DeviceFingerprint,
    FCurrentBearerToken, ErrMsg) then
    FCurrentBearerToken := '';

  FCatalog := FClient.FetchHostCatalog(FCurrentBearerToken, FAppId);
  if FCatalog.Ok then
  begin
    TFoundationCommerceClient.SanitizeHostCatalogForApp(FCatalog, FAppId);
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
    TFoundationCommerceClient.SanitizeHostCatalogForApp(FCatalog, FAppId);
    UpdateStatus('当前离线，价格仅供参考；请联网扫码，或切到【粘贴激活码】离线激活。', True);
  end;

  RelayoutUi(FPPI);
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
  RelayoutRightPayPane;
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
    TFoundationCommerceClient.SanitizeHostCatalogForApp(FCatalog, FAppId);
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

procedure TLicenseAuthDialog.ApplyDpiForTest(APPI: Integer);
var WorkRect: TRect; TargetW, TargetH, MaxW, MaxH: Integer;
begin
  FPPI := Max(96, APPI); WorkRect := ResolveMonitorWorkRect;
  TargetW := S(960); TargetH := S(780);
  MaxW := Round(Max(WorkRect.Width, S(1040)) * 0.92);
  MaxH := Round(Max(WorkRect.Height, S(860)) * 0.92);
  if TargetW > MaxW then TargetW := MaxW;
  if TargetH > MaxH then TargetH := MaxH;
  SetBounds(Left, Top, TargetW, TargetH);
  RelayoutUi(FPPI);
  if FHostMode then PopulateCatalogUi;
end;

function TLicenseAuthDialog.VerifyRightPaneLayoutForTest(out AReport: string): Boolean;
var Ctrls: array[0..4] of TControl; Names: array[0..4] of string; I, MaxY, ScrollW, ScrollH, ScrollRange: Integer;
begin
  Result := True; AReport := ''; HandleNeeded; RelayoutUi(FPPI);
  Ctrls[0] := FLblPayback; Names[0] := 'FLblPayback';
  Ctrls[1] := FLblFreeHonesty; Names[1] := 'FLblFreeHonesty';
  Ctrls[2] := FLblPollHint; Names[2] := 'FLblPollHint';
  Ctrls[3] := FBtnRefreshOrder; Names[3] := 'FBtnRefreshOrder';
  Ctrls[4] := FBtnWebHandoff; Names[4] := 'FBtnWebHandoff';
  ScrollW := FRightPayScroll.ClientWidth; ScrollH := FRightPayScroll.ClientHeight;
  ScrollRange := Max(ScrollH, FRightPayScroll.VertScrollBar.Range);
  for I := 0 to High(Ctrls) do
  begin
    if (Ctrls[I] = nil) or (Ctrls[I].Width <= 0) or (Ctrls[I].Height <= 0) then
    begin Result := False; AReport := AReport + Names[I] + ':zero-size; '; Continue; end;
    if (Ctrls[I].Left < 0) or (Ctrls[I].Left + Ctrls[I].Width > ScrollW) then
    begin Result := False; AReport := AReport + Format('%s:hclip(%d+%d>%d); ', [Names[I], Ctrls[I].Left, Ctrls[I].Width, ScrollW]); end;
    MaxY := Ctrls[I].Top + Ctrls[I].Height;
    if (Ctrls[I].Top < 0) or (MaxY > ScrollRange) then
    begin Result := False; AReport := AReport + Format('%s:vclip(%d..%d>%d); ', [Names[I], Ctrls[I].Top, MaxY, ScrollRange]); end;
    if (I > 0) and (Ctrls[I - 1].Top + Ctrls[I - 1].Height > Ctrls[I].Top) then
    begin Result := False; AReport := AReport + Format('%s:overlap(%s:%d>%d); ', [Names[I], Names[I - 1], Ctrls[I - 1].Top + Ctrls[I - 1].Height, Ctrls[I].Top]); end;
  end;
  if Result then AReport := Format('OK ppi=%d scroll=%dx%d range=%d lastBottom=%d', [FPPI, ScrollW, ScrollH, ScrollRange, FBtnWebHandoff.Top + FBtnWebHandoff.Height]);
end;

procedure TLicenseAuthDialog.SaveShowcasePng(const AFilePath: string);
var Bmp: TBitmap; Png: TPngImage; Dir: string;
begin
  HandleNeeded; RelayoutUi(FPPI);
  Dir := ExtractFileDir(AFilePath); if Dir <> '' then ForceDirectories(Dir);
  Bmp := TBitmap.Create; Png := TPngImage.Create;
  try
    Bmp.PixelFormat := pf24bit; Bmp.SetSize(Width, Height);
    PaintTo(Bmp.Canvas, 0, 0); Png.Assign(Bmp); Png.SaveToFile(AFilePath);
  finally Png.Free; Bmp.Free; end;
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
