{ ============================================================================
  DeepBase.VCL.HB.SelfHealBar - Reusable 2-Step Plain-Chinese Self-Heal Strip

  Gate 0:
  1. 复用检查：现有最近邻是 VCL/DeepBase.VCL.NotificationBar.pas（通用消息横幅），
     不承载 5 类两步自愈场景或零代码签名热更数据包。
  2. 不复用理由：需统一展现「步骤 1 + 步骤 2 + 一键动作」并复用 Active THbTheme。
  3. 落位：DeepBase/VCL/DeepBase.VCL.HB.SelfHealBar.pas（登记入 DeepBaseVCL.dpk）。
  ============================================================================ }

unit DeepBase.VCL.HB.SelfHealBar;

interface

uses
  System.SysUtils,
  System.Classes,
  Vcl.Controls,
  Vcl.StdCtrls,
  Vcl.ExtCtrls,
  Vcl.Graphics,
  DeepBase.HB.Core,
  DeepBase.SelfHeal.Tips,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.Controls;

type
  THbSelfHealBar = class(TPanel)
  private
    FTips: TArray<TSelfHealTip>;
    FActiveKind: TSelfHealTipKind;
    FLblTitle: TLabel;
    FLblSteps: TLabel;
    FBtnAction: THbButton;
    FOnActionClick: TNotifyEvent;
    procedure OnBtnClick(Sender: TObject);
  public
    constructor Create(AOwner: TComponent); override;
    procedure ApplyThemeTokens;
    procedure LoadTipsPackJson(const AJson: string);
    procedure ShowTip(AKind: TSelfHealTipKind);
    property ActiveKind: TSelfHealTipKind read FActiveKind;
    property OnActionClick: TNotifyEvent read FOnActionClick write FOnActionClick;
  end;

implementation

constructor THbSelfHealBar.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  BevelOuter := bvNone;
  ParentBackground := False;
  StyleElements := [];
  Height := 72;
  Width := 620;
  FTips := BuiltInSelfHealTips;

  FLblTitle := TLabel.Create(Self);
  FLblTitle.Parent := Self;
  FLblTitle.AutoSize := False;
  FLblTitle.Font.Size := 10;
  FLblTitle.Font.Style := [fsBold];
  FLblTitle.SetBounds(20, 10, Width - 170, 22);
  FLblTitle.Anchors := [akLeft, akTop, akRight];

  FLblSteps := TLabel.Create(Self);
  FLblSteps.Parent := Self;
  FLblSteps.AutoSize := False;
  FLblSteps.WordWrap := True;
  FLblSteps.Font.Size := 9;
  FLblSteps.SetBounds(20, 34, Width - 170, 34);
  FLblSteps.Anchors := [akLeft, akTop, akRight];

  FBtnAction := THbButton.Create(Self);
  FBtnAction.Parent := Self;
  FBtnAction.Kind := bkSoft;
  FBtnAction.SetBounds(Width - 138, 20, 118, 32);
  FBtnAction.Anchors := [akTop, akRight];
  FBtnAction.OnClick := OnBtnClick;

  ApplyThemeTokens;
  ShowTip(shSmartScreen);
end;

procedure THbSelfHealBar.ApplyThemeTokens;
var
  T: THbTokens;
begin
  T := THbTheme.Tokens;
  Color := AlphaColorToColor(T.SurfaceAlt);
  FLblTitle.Font.Color := AlphaColorToColor(T.Ink);
  FLblSteps.Font.Color := AlphaColorToColor(T.InkMuted);
end;

procedure THbSelfHealBar.LoadTipsPackJson(const AJson: string);
var
  Parsed: TArray<TSelfHealTip>;
begin
  if ParseSelfHealTipsPackJson(AJson, Parsed) then
  begin
    FTips := Parsed;
    ShowTip(FActiveKind);
  end;
end;

procedure THbSelfHealBar.ShowTip(AKind: TSelfHealTipKind);
var
  Tip: TSelfHealTip;
begin
  FActiveKind := AKind;
  if FindSelfHealTip(FTips, AKind, Tip) then
  begin
    FLblTitle.Caption := Tip.Title;
    FLblSteps.Caption := Tip.Step1 + '  |  ' + Tip.Step2;
    FBtnAction.Caption := Tip.ActionLabel;
    Visible := True;
  end;
end;

procedure THbSelfHealBar.OnBtnClick(Sender: TObject);
begin
  if Assigned(FOnActionClick) then
    FOnActionClick(Self);
end;

end.
