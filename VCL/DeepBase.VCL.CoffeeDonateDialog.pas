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
  Winapi.Messages,
  Winapi.MultiMon,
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

    FBody: TScrollBox;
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
    FPPI: Integer;
    FInRelayout: Boolean;
    FTestWorkW: Integer;
    FTestWorkH: Integer;

    function S(APx: Integer): Integer;
    function ResolveMonitorWorkRect: TRect;
    function MeasureWrappedTextHeight(const AText: string; AFont: TFont; AWidth: Integer): Integer;
    procedure ApplyDpiFonts(APPI: Integer);
    procedure RelayoutUi(APPI: Integer);
    procedure WMDpiChanged(var Msg: TMessage); message WM_DPICHANGED;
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
  protected
    procedure ChangeScale(M, D: Integer; isDpiChange: Boolean); override;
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
    procedure ApplyDpiForTest(ADpi: Integer; AWorkW: Integer = 0; AWorkH: Integer = 0);
    function ValidateLayoutNoClipForTest(out AReport: string): Boolean;

    property QrMatrixSize: Integer read GetQrMatrixSize;
    property CurrentConfig: TCoffeeDonateConfig read FDonateCfg;
    property SelectedAmountMinor: Int64 read FSelectedAmountMinor;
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
  DEFAULT_COFFEE_AMOUNT_MINOR = 1680;

function CoffeeRgb(AColor: TAlphaColor): TColor;
begin
  Result := RGB(TAlphaColorRec(AColor).R, TAlphaColorRec(AColor).G, TAlphaColorRec(AColor).B);
end;

function HasPresetMinor(const APresets: TArray<Int64>; ATarget: Int64): Boolean;
var
  I: Integer;
begin
  Result := False;
  for I := 0 to High(APresets) do
    if APresets[I] = ATarget then
      Exit(True);
end;

function TCoffeeDonateDialog.S(APx: Integer): Integer;
var
  Ppi: Integer;
begin
  if FPPI >= 96 then
    Ppi := FPPI
  else
    Ppi := Max(96, CurrentPPI);
  Result := MulDiv(APx, Ppi, 96);
end;

function TCoffeeDonateDialog.ResolveMonitorWorkRect: TRect;
var
  Mon: HMONITOR;
  Info: TMonitorInfo;
begin
  if (FTestWorkW > 0) and (FTestWorkH > 0) then
  begin
    Result := Rect(0, 0, FTestWorkW, FTestWorkH);
    Exit;
  end;
  if HandleAllocated then
    Mon := MonitorFromWindow(Handle, MONITOR_DEFAULTTONEAREST)
  else
    Mon := MonitorFromPoint(Point(0, 0), MONITOR_DEFAULTTOPRIMARY);
  FillChar(Info, SizeOf(Info), 0);
  Info.cbSize := SizeOf(Info);
  if GetMonitorInfo(Mon, @Info) then
    Result := Info.rcWork
  else
    Result := Rect(0, 0, 1920, 1040);
end;

function TCoffeeDonateDialog.MeasureWrappedTextHeight(const AText: string;
  AFont: TFont; AWidth: Integer): Integer;
var
  DC: HDC;
  OldFont: HFONT;
  R: TRect;
begin
  if AWidth < 40 then AWidth := 40;
  DC := GetDC(0);
  try
    OldFont := SelectObject(DC, AFont.Handle);
    try
      R := Rect(0, 0, AWidth, 0);
      DrawTextW(DC, PWideChar(AText), Length(AText), R,
        DT_CALCRECT or DT_WORDBREAK or DT_NOPREFIX);
      Result := Max(S(18), R.Bottom - R.Top);
    finally
      SelectObject(DC, OldFont);
    end;
  finally
    ReleaseDC(0, DC);
  end;
end;

type
  TCoffeeControlFontAccess = class(TControl)
  public
    property Font;
  end;

procedure TCoffeeDonateDialog.ApplyDpiFonts(APPI: Integer);
  procedure SetPt(AFont: TFont; APt: Integer);
  begin
    if AFont <> nil then
      AFont.Height := -MulDiv(APt, APPI, 72);
  end;
  procedure SetCtrlPt(ACtrl: TControl; APt: Integer);
  begin
    if ACtrl <> nil then
      SetPt(TCoffeeControlFontAccess(ACtrl).Font, APt);
  end;
var
  I: Integer;
begin
  SetPt(Font, 9);
  SetPt(FLblTitle.Font, 15);
  SetPt(FLblSub.Font, 9);
  SetPt(FLblDisclaimer.Font, 8);
  SetPt(FLblStatus.Font, 9);
  SetPt(FLblTargetCap.Font, 9);
  SetPt(FCmbTarget.Font, 9);
  SetPt(FLblMicroTitle.Font, 9);
  SetPt(FLblMicroDesc.Font, 8);
  SetPt(FLblAmountCap.Font, 9);
  SetPt(FEdtCustomYuan.Font, 9);
  SetPt(FLblCustomHint.Font, 8);
  SetPt(FLblNoteCap.Font, 9);
  SetPt(FEdtNote.Font, 9);
  SetPt(FLblPayCap.Font, 9);
  SetPt(FLblPayAmount.Font, 16);
  SetPt(FLblPayStatus.Font, 9);
  SetPt(FLblTradeNo.Font, 8);
  SetCtrlPt(FBtnClose, 9);
  SetCtrlPt(FBtnWechat, 9);
  SetCtrlPt(FBtnAlipay, 9);
  SetCtrlPt(FBtnCreateDonation, 9);
  SetCtrlPt(FBtnAgain, 9);
  SetCtrlPt(FBtnOpenWeb, 9);
  for I := 0 to High(FPresetButtons) do
    if FPresetButtons[I] <> nil then
      SetCtrlPt(FPresetButtons[I], 9);
  if FBtnCustom <> nil then
    SetCtrlPt(FBtnCustom, 9);
end;

procedure TCoffeeDonateDialog.RelayoutUi(APPI: Integer);
var
  Pad, Gap, LeftW, RightW, InnerL, InnerR, DesClientW, DesClientH: Integer;
  Y, RY, MicroDescH, MicroH, BtnW, BtnH, GapX, GapY, TotalBtns, Rows, Col, Row, I: Integer;
  HeaderH, BottomH, StatusW, PayStatusH, TradeNoH, PanelH: Integer;
  WorkR: TRect;
  WorkW, WorkH, MaxFormW, MaxFormH, FrameW, FrameH, TargetCW, TargetCH: Integer;
begin
  if FInRelayout or (FHeader = nil) or (FBody = nil) or (FLeftPanel = nil) or
     (FRightPanel = nil) or (FBottomBar = nil) then
    Exit;
  FInRelayout := True;
  try
    if APPI >= 96 then
      FPPI := APPI
    else if FPPI < 96 then
      FPPI := Max(96, CurrentPPI);

    ApplyDpiFonts(FPPI);

    Pad := S(16);
    Gap := S(16);
    LeftW := S(448);
    RightW := S(288);
    InnerL := LeftW - S(24);
    InnerR := RightW - S(28);
    DesClientW := Pad + LeftW + Gap + RightW + Pad;

    // Header
    HeaderH := S(78);
    FHeader.Height := HeaderH;
    FLblTitle.SetBounds(S(24), S(14), DesClientW - S(48), S(28));
    FLblSub.SetBounds(S(24), S(46), DesClientW - S(48), S(22));

    // Left panel top-down DIP layout
    Y := S(12);
    FLblTargetCap.SetBounds(S(12), Y, InnerL, S(20));
    Inc(Y, S(22));

    FCmbTarget.SetBounds(S(12), Y, InnerL, S(28));
    Inc(Y, Max(S(30), FCmbTarget.Height) + S(10));

    // Micro-tier info box with measured wrapped height (zero clipping at any DPI)
    FLblMicroTitle.SetBounds(S(10), S(8), InnerL - S(20), S(20));
    MicroDescH := MeasureWrappedTextHeight(FLblMicroDesc.Caption, FLblMicroDesc.Font, InnerL - S(20));
    FLblMicroDesc.AutoSize := False;
    FLblMicroDesc.SetBounds(S(10), S(30), InnerL - S(20), MicroDescH + S(4));
    MicroH := Max(S(68), S(30) + MicroDescH + S(12));
    FMicroBox.SetBounds(S(12), Y, InnerL, MicroH);
    Inc(Y, MicroH + S(12));

    // Preset amount grid (4 columns)
    FLblAmountCap.SetBounds(S(12), Y, InnerL, S(20));
    Inc(Y, S(24));

    GapX := S(6);
    GapY := S(8);
    BtnW := (InnerL - 3 * GapX) div 4;
    BtnH := S(32);
    for I := 0 to High(FPresetButtons) do
    begin
      Col := I mod 4;
      Row := I div 4;
      if FPresetButtons[I] <> nil then
        FPresetButtons[I].SetBounds(S(12) + Col * (BtnW + GapX), Y + Row * (BtnH + GapY), BtnW, BtnH);
    end;
    TotalBtns := Length(FPresetButtons);
    if (FBtnCustom <> nil) and FBtnCustom.Visible then
    begin
      Col := TotalBtns mod 4;
      Row := TotalBtns div 4;
      FBtnCustom.SetBounds(S(12) + Col * (BtnW + GapX), Y + Row * (BtnH + GapY), BtnW, BtnH);
      Inc(TotalBtns);
    end;
    Rows := Max(1, (TotalBtns + 3) div 4);
    Inc(Y, Rows * BtnH + Max(0, Rows - 1) * GapY + S(10));

    // Optional custom amount row dynamically pushes lower controls
    FCustomRow.Visible := FIsCustomAmount and FDonateCfg.AllowCustomAmount;
    if FCustomRow.Visible then
    begin
      FCustomRow.SetBounds(S(12), Y, InnerL, S(34));
      FEdtCustomYuan.SetBounds(0, S(3), S(168), S(28));
      FLblCustomHint.SetBounds(S(178), S(7), InnerL - S(178), S(20));
      Inc(Y, S(34) + S(10));
    end;

    // Optional note
    FLblNoteCap.SetBounds(S(12), Y, InnerL, S(20));
    Inc(Y, S(22));
    FEdtNote.SetBounds(S(12), Y, InnerL, S(28));
    Inc(Y, Max(S(28), FEdtNote.Height) + S(10));

    // Payment provider row
    FLblPayCap.SetBounds(S(12), Y, InnerL, S(20));
    Inc(Y, S(22));
    FBtnWechat.SetBounds(S(12), Y, S(118), S(32));
    FBtnAlipay.SetBounds(S(138), Y, S(162), S(32));
    Inc(Y, S(32) + S(12));

    // Primary CTA button
    FBtnCreateDonation.SetBounds(S(12), Y, InnerL, S(36));
    Inc(Y, S(36) + S(14));

    // Right panel top-down DIP layout
    RY := S(20);
    FQrBox.SetBounds((RightW - S(196)) div 2, RY, S(196), S(196));
    Inc(RY, S(196) + S(12));

    FLblPayAmount.SetBounds(S(14), RY, InnerR, S(34));
    Inc(RY, S(38));

    PayStatusH := Max(S(40), MeasureWrappedTextHeight(FLblPayStatus.Caption, FLblPayStatus.Font, InnerR) + S(4));
    FLblPayStatus.SetBounds(S(14), RY, InnerR, PayStatusH);
    Inc(RY, PayStatusH + S(6));

    TradeNoH := Max(S(24), MeasureWrappedTextHeight(IfThen(FLblTradeNo.Caption <> '', FLblTradeNo.Caption, ' '), FLblTradeNo.Font, InnerR) + S(4));
    FLblTradeNo.SetBounds(S(14), RY, InnerR, TradeNoH);
    Inc(RY, TradeNoH + S(10));

    FBtnAgain.SetBounds(S(24), RY, RightW - S(48), S(32));
    if FBtnAgain.Visible then
      Inc(RY, S(32) + S(8));

    FBtnOpenWeb.SetBounds(S(24), RY, RightW - S(48), S(32));
    Inc(RY, S(32) + S(14));

    PanelH := Max(Y, RY);
    FLeftPanel.SetBounds(Pad, S(12), LeftW, PanelH);
    FRightPanel.SetBounds(Pad + LeftW + Gap, S(12), RightW, PanelH);

    // Bottom bar
    BottomH := S(64);
    FBottomBar.Height := BottomH;
    StatusW := DesClientW - S(20) - S(96) - S(20);
    FLblDisclaimer.AutoSize := False;
    FLblDisclaimer.SetBounds(S(20), S(10), StatusW, S(20));
    FLblStatus.AutoSize := False;
    FLblStatus.SetBounds(S(20), S(34), StatusW, S(22));
    FBtnClose.SetBounds(DesClientW - S(20) - S(84), S(16), S(84), S(32));

    // Clamp window size to <= 92% of current monitor workarea; FBody scrolls if clamped
    DesClientH := HeaderH + S(12) + PanelH + S(14) + BottomH;
    WorkR := ResolveMonitorWorkRect;
    WorkW := Max(640, WorkR.Right - WorkR.Left);
    WorkH := Max(480, WorkR.Bottom - WorkR.Top);
    MaxFormW := MulDiv(WorkW, 92, 100);
    MaxFormH := MulDiv(WorkH, 92, 100);
    if HandleAllocated and (Width > ClientWidth) and (Height > ClientHeight) then
    begin
      FrameW := Width - ClientWidth;
      FrameH := Height - ClientHeight;
    end
    else
    begin
      FrameW := S(16);
      FrameH := S(39);
    end;
    TargetCW := Min(DesClientW, Max(S(460), MaxFormW - FrameW));
    TargetCH := Min(DesClientH, Max(S(380), MaxFormH - FrameH));

    ClientWidth := TargetCW;
    ClientHeight := TargetCH;
    FBtnClose.Left := Max(S(20), ClientWidth - S(20) - FBtnClose.Width);
    FLblDisclaimer.Width := Max(S(160), FBtnClose.Left - S(32));
    FLblStatus.Width := FLblDisclaimer.Width;
    FLblTitle.Width := Max(S(160), ClientWidth - S(48));
    FLblSub.Width := FLblTitle.Width;
    FBody.VertScrollBar.Position := 0;
  finally
    FInRelayout := False;
  end;
end;

procedure TCoffeeDonateDialog.ChangeScale(M, D: Integer; isDpiChange: Boolean);
begin
  inherited ChangeScale(M, D, isDpiChange);
  if isDpiChange and (D > 0) then
  begin
    FPPI := Max(96, MulDiv(Max(96, FPPI), M, D));
    RelayoutUi(FPPI);
  end;
end;

procedure TCoffeeDonateDialog.WMDpiChanged(var Msg: TMessage);
begin
  inherited;
  if Msg.WParamLo >= 96 then
  begin
    FPPI := Msg.WParamLo;
    RelayoutUi(FPPI);
  end;
end;

constructor TCoffeeDonateDialog.Create(AOwner: TComponent);
begin
  inherited CreateNew(AOwner);
  FPPI := Max(96, CurrentPPI);
  Caption := '请开发人员喝一杯咖啡 — DeepKit 深工坊';
  Position := poScreenCenter;
  BorderStyle := bsDialog;
  DoubleBuffered := True;
  StyleElements := [];
  OnClose := OnFormClose;

  FSelectedProvider := 'wechat_pay';
  FSelectedAmountMinor := DEFAULT_COFFEE_AMOUNT_MINOR;
  FIsCustomAmount := False;
  FPaidThankYou := False;
  FClient := nil;

  FPollTimer := TTimer.Create(Self);
  FPollTimer.Enabled := False;
  FPollTimer.Interval := 2000;
  FPollTimer.OnTimer := OnPollTimerTick;

  BuildUi;
  ApplyThemeColors;
  RelayoutUi(FPPI);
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

  FBody := TScrollBox.Create(Self);
  FBody.Parent := Self;
  FBody.Align := alClient;
  FBody.BorderStyle := bsNone;
  FBody.AutoScroll := True;
  FBody.HorzScrollBar.Visible := False;
  FBody.VertScrollBar.Tracking := True;
  FBody.DoubleBuffered := True;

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
  FBtnCreateDonation.Caption := '请这一杯 · 16.80 元';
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
  FLblPayAmount.Caption := '16.80 元';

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
  RelayoutUi(FPPI);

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
  else if HasPresetMinor(FDonateCfg.PresetAmountsMinor, DEFAULT_COFFEE_AMOUNT_MINOR) then
    FSelectedAmountMinor := DEFAULT_COFFEE_AMOUNT_MINOR
  else if Length(FDonateCfg.PresetAmountsMinor) > 0 then
    FSelectedAmountMinor := FDonateCfg.PresetAmountsMinor[0]
  else
    FSelectedAmountMinor := DEFAULT_COFFEE_AMOUNT_MINOR;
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
  RelayoutUi(FPPI);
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
  RelayoutUi(FPPI);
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
    Bmp.SetSize(ClientWidth, ClientHeight);
    PaintTo(Bmp.Canvas, 0, 0);
    Png.Assign(Bmp);
    Png.SaveToFile(AFilePath);
  finally
    Png.Free;
    Bmp.Free;
  end;
end;

procedure TCoffeeDonateDialog.ApplyDpiForTest(ADpi: Integer; AWorkW, AWorkH: Integer);
begin
  HandleNeeded;
  FTestWorkW := AWorkW;
  FTestWorkH := AWorkH;
  FPPI := Max(96, ADpi);
  RelayoutUi(FPPI);
  Realign;
end;

function TCoffeeDonateDialog.ValidateLayoutNoClipForTest(out AReport: string): Boolean;
var
  Issues: TStringList;
  MicroNeedH: Integer;
  I: Integer;
  LastPresetBottom: Integer;
begin
  Issues := TStringList.Create;
  try
    MicroNeedH := MeasureWrappedTextHeight(FLblMicroDesc.Caption, FLblMicroDesc.Font, FLblMicroDesc.Width);
    if FLblMicroDesc.Height < MicroNeedH then
      Issues.Add(Format('MicroDesc clipped: h=%d < need=%d', [FLblMicroDesc.Height, MicroNeedH]));
    if (FLblMicroDesc.Top + FLblMicroDesc.Height) > FMicroBox.Height then
      Issues.Add(Format('MicroDesc exceeds MicroBox: %d > %d',
        [FLblMicroDesc.Top + FLblMicroDesc.Height, FMicroBox.Height]));
    if (FBtnCreateDonation.Top + FBtnCreateDonation.Height) > FLeftPanel.Height then
      Issues.Add(Format('CreateBtn exceeds LeftPanel: %d > %d',
        [FBtnCreateDonation.Top + FBtnCreateDonation.Height, FLeftPanel.Height]));
    if (FBtnOpenWeb.Top + FBtnOpenWeb.Height) > FRightPanel.Height then
      Issues.Add(Format('OpenWebBtn exceeds RightPanel: %d > %d',
        [FBtnOpenWeb.Top + FBtnOpenWeb.Height, FRightPanel.Height]));
    if (FLeftPanel.Top + FLeftPanel.Height) > FBody.ClientHeight then
      Issues.Add(Format('LeftPanel exceeds Body viewport (scroll needed): %d > %d',
        [FLeftPanel.Top + FLeftPanel.Height, FBody.ClientHeight]));
    if (FRightPanel.Top + FRightPanel.Height) > FBody.ClientHeight then
      Issues.Add(Format('RightPanel exceeds Body viewport (scroll needed): %d > %d',
        [FRightPanel.Top + FRightPanel.Height, FBody.ClientHeight]));

    LastPresetBottom := 0;
    for I := 0 to High(FPresetButtons) do
      if (FPresetButtons[I] <> nil) and ((FPresetButtons[I].Top + FPresetButtons[I].Height) > LastPresetBottom) then
        LastPresetBottom := FPresetButtons[I].Top + FPresetButtons[I].Height;
    if (FBtnCustom <> nil) and FBtnCustom.Visible and ((FBtnCustom.Top + FBtnCustom.Height) > LastPresetBottom) then
      LastPresetBottom := FBtnCustom.Top + FBtnCustom.Height;

    if FCustomRow.Visible then
    begin
      if FCustomRow.Top < LastPresetBottom then
        Issues.Add(Format('CustomRow overlaps presets: %d < %d', [FCustomRow.Top, LastPresetBottom]));
      if FLblNoteCap.Top < (FCustomRow.Top + FCustomRow.Height) then
        Issues.Add(Format('NoteCap overlaps CustomRow: %d < %d', [FLblNoteCap.Top, FCustomRow.Top + FCustomRow.Height]));
    end
    else
    begin
      if FLblNoteCap.Top < LastPresetBottom then
        Issues.Add(Format('NoteCap overlaps presets: %d < %d', [FLblNoteCap.Top, LastPresetBottom]));
    end;
    if FBtnCreateDonation.Top < (FBtnWechat.Top + FBtnWechat.Height) then
      Issues.Add('CreateBtn overlaps WechatBtn');
    if FBtnAgain.Visible and (FBtnOpenWeb.Top < (FBtnAgain.Top + FBtnAgain.Height)) then
      Issues.Add('OpenWebBtn overlaps AgainBtn');

    Result := Issues.Count = 0;
    if Result then
      AReport := Format('OK dpi=%d cw=%d ch=%d bodyH=%d leftH=%d microH=%d',
        [FPPI, ClientWidth, ClientHeight, FBody.ClientHeight, FLeftPanel.Height, FMicroBox.Height])
    else
      AReport := Issues.CommaText;
  finally
    Issues.Free;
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
  Cfg.DefaultAmountMinor := DEFAULT_COFFEE_AMOUNT_MINOR;
  Cfg.PureToolMode := False;
  Cfg.IsAmbientTrigger := False;
  Cfg.SuppressExternalBrowser := False;
  Result := ExecuteCoffeeDonate(AOwner, Cfg);
end;

end.
