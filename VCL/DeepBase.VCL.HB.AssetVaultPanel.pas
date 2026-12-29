{ ============================================================================
  DeepBase.VCL.HB.AssetVaultPanel - Personal Vault Manager & 3-Line Confirm Card

  Gate 0:
  1. 复用检查：现有最近邻是 VCL/DeepBase.VCL.PluginManagerPanel.pas（管理插件启停），
     无个人工作资产清单、53 位恢复码纸质备份警示、5 MB 冲突提示或三行预演确认卡。
  2. 不复用理由：个人家当与私有加密云金库属于独立业务面板。
  3. 落位：DeepBase/VCL/DeepBase.VCL.HB.AssetVaultPanel.pas（登记入 DeepBaseVCL.dpk）。
  ============================================================================ }

unit DeepBase.VCL.HB.AssetVaultPanel;

interface

uses
  System.SysUtils,
  System.Classes,
  Vcl.Controls,
  Vcl.Forms,
  Vcl.StdCtrls,
  Vcl.ExtCtrls,
  Vcl.Graphics,
  Vcl.Clipbrd,
  DeepBase.HB.Core,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.Controls,
  DeepBase.AssetVault.LocalLedger,
  DeepBase.Privacy.Sanitizer;

type
  THbThreeLinePreviewForm = class(TForm)
  public
    class function Confirm(AOwner: TComponent; const ATitle, ALine1, ALine2, ALine3: string): Boolean;
  end;

  THbAssetVaultPanel = class(TPanel)
  private
    FLedger: TLocalAssetLedger;
    FLblSummary: TLabel;
    FLblRecoveryWarn: TLabel;
    FLblConflictBanner: TLabel;
    FList: TListBox;
    FEdtRecoveryCode: TEdit;
    FBtnExportPlain: THbButton;
    FBtnSubmitPool: THbButton;
    FBtnRetrySync: THbButton;
    FBtnCopyCode: THbButton;
    FOnRetryUpload: TNotifyEvent;
    procedure BuildUi;
    procedure OnExportPlainClick(Sender: TObject);
    procedure OnSubmitPoolClick(Sender: TObject);
    procedure OnCopyCodeClick(Sender: TObject);
    procedure OnRetryClick(Sender: TObject);
    function SelectedKey: string;
  public
    constructor Create(AOwner: TComponent); override;
    procedure BindLedger(ALedger: TLocalAssetLedger; const ARecoveryCode53: string = '');
    procedure RefreshAssets;
    procedure ShowQuotaFullConflictBanner(const AMsg: string);
    procedure ApplyThemeTokens;
    property OnRetryUpload: TNotifyEvent read FOnRetryUpload write FOnRetryUpload;
  end;

implementation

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

{ THbThreeLinePreviewForm }

class function THbThreeLinePreviewForm.Confirm(AOwner: TComponent;
  const ATitle, ALine1, ALine2, ALine3: string): Boolean;
var
  F: TForm;
  T: THbTokens;
  BtnOk, BtnCancel: THbButton;
  OkBridge, CancelBridge: TModalClickBridge;
  Lbl1, Lbl2, Lbl3: TLabel;
begin
  T := THbTheme.Tokens;
  F := TForm.CreateNew(AOwner);
  try
    F.Caption := ATitle;
    F.Width := 480;
    F.Height := 240;
    F.Position := poScreenCenter;
    F.BorderStyle := bsDialog;
    F.Color := AlphaColorToColor(T.Surface);
    F.StyleElements := [];

    Lbl1 := TLabel.Create(F); Lbl1.Parent := F; Lbl1.WordWrap := True;
    Lbl1.Caption := '即将做什么：' + ALine1;
    Lbl1.Font.Color := AlphaColorToColor(T.Ink); Lbl1.SetBounds(24, 24, 420, 36);

    Lbl2 := TLabel.Create(F); Lbl2.Parent := F; Lbl2.WordWrap := True;
    Lbl2.Caption := '放到哪里去：' + ALine2;
    Lbl2.Font.Color := AlphaColorToColor(T.Ink); Lbl2.SetBounds(24, 68, 420, 36);

    Lbl3 := TLabel.Create(F); Lbl3.Parent := F; Lbl3.WordWrap := True;
    Lbl3.Caption := '能否撤回：' + ALine3;
    Lbl3.Font.Color := AlphaColorToColor(T.InkMuted); Lbl3.SetBounds(24, 112, 420, 34);

    BtnOk := THbButton.Create(F); BtnOk.Parent := F; BtnOk.Kind := bkPrimary;
    BtnOk.Caption := '确认继续'; BtnOk.SetBounds(250, 158, 96, 34);
    OkBridge := TModalClickBridge.Create(F); OkBridge.TargetForm := F; OkBridge.ResultVal := mrOk;
    BtnOk.OnClick := OkBridge.DoClick;

    BtnCancel := THbButton.Create(F); BtnCancel.Parent := F; BtnCancel.Kind := bkGhost;
    BtnCancel.Caption := '再想想'; BtnCancel.SetBounds(356, 158, 88, 34);
    CancelBridge := TModalClickBridge.Create(F); CancelBridge.TargetForm := F; CancelBridge.ResultVal := mrCancel;
    BtnCancel.OnClick := CancelBridge.DoClick;

    Result := F.ShowModal = mrOk;
  finally
    F.Free;
  end;
end;

{ THbAssetVaultPanel }

constructor THbAssetVaultPanel.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  BevelOuter := bvNone;
  ParentBackground := False;
  StyleElements := [];
  Width := 620;
  Height := 420;
  BuildUi;
  ApplyThemeTokens;
end;

procedure THbAssetVaultPanel.BuildUi;
begin
  FLblSummary := TLabel.Create(Self);
  FLblSummary.Parent := Self;
  FLblSummary.AutoSize := False;
  FLblSummary.Font.Size := 13;
  FLblSummary.Font.Style := [fsBold];
  FLblSummary.Caption := '已在深工坊妥善保管 0 份家当';
  FLblSummary.SetBounds(20, 14, 570, 26);

  FLblConflictBanner := TLabel.Create(Self);
  FLblConflictBanner.Parent := Self;
  FLblConflictBanner.AutoSize := False;
  FLblConflictBanner.WordWrap := True;
  FLblConflictBanner.Visible := False;
  FLblConflictBanner.SetBounds(20, 44, 460, 38);

  FBtnRetrySync := THbButton.Create(Self);
  FBtnRetrySync.Parent := Self;
  FBtnRetrySync.Kind := bkSoft;
  FBtnRetrySync.Caption := '重试上传';
  FBtnRetrySync.Visible := False;
  FBtnRetrySync.SetBounds(490, 44, 100, 32);
  FBtnRetrySync.OnClick := OnRetryClick;

  FList := TListBox.Create(Self);
  FList.Parent := Self;
  FList.ItemHeight := 26;
  FList.SetBounds(20, 86, 570, 180);

  FBtnExportPlain := THbButton.Create(Self);
  FBtnExportPlain.Parent := Self;
  FBtnExportPlain.Kind := bkGhost;
  FBtnExportPlain.Caption := '免费导出基础明文';
  FBtnExportPlain.SetBounds(20, 276, 150, 34);
  FBtnExportPlain.OnClick := OnExportPlainClick;

  FBtnSubmitPool := THbButton.Create(Self);
  FBtnSubmitPool.Parent := Self;
  FBtnSubmitPool.Kind := bkPrimary;
  FBtnSubmitPool.Caption := '脱敏投递公共经验池';
  FBtnSubmitPool.SetBounds(182, 276, 168, 34);
  FBtnSubmitPool.OnClick := OnSubmitPoolClick;

  FLblRecoveryWarn := TLabel.Create(Self);
  FLblRecoveryWarn.Parent := Self;
  FLblRecoveryWarn.AutoSize := False;
  FLblRecoveryWarn.WordWrap := True;
  FLblRecoveryWarn.Caption := '53 位云金库恢复码（若纸条与所有旧电脑同时丢失，深工坊也无法解密云端密文）：';
  FLblRecoveryWarn.SetBounds(20, 324, 570, 24);

  FEdtRecoveryCode := TEdit.Create(Self);
  FEdtRecoveryCode.Parent := Self;
  FEdtRecoveryCode.ReadOnly := True;
  FEdtRecoveryCode.SetBounds(20, 354, 470, 28);

  FBtnCopyCode := THbButton.Create(Self);
  FBtnCopyCode.Parent := Self;
  FBtnCopyCode.Kind := bkGhost;
  FBtnCopyCode.Caption := '复制备份';
  FBtnCopyCode.SetBounds(500, 352, 90, 30);
  FBtnCopyCode.OnClick := OnCopyCodeClick;
end;

procedure THbAssetVaultPanel.ApplyThemeTokens;
var
  T: THbTokens;
begin
  T := THbTheme.Tokens;
  Color := AlphaColorToColor(T.Surface);
  FLblSummary.Font.Color := AlphaColorToColor(T.Ink);
  FLblSummary.Font.Name := T.FontFamily;
  FLblConflictBanner.Font.Color := AlphaColorToColor(T.Warning);
  FLblRecoveryWarn.Font.Color := AlphaColorToColor(T.InkMuted);
  FList.Color := AlphaColorToColor(T.SurfaceAlt);
  FList.Font.Color := AlphaColorToColor(T.Ink);
end;

procedure THbAssetVaultPanel.BindLedger(ALedger: TLocalAssetLedger;
  const ARecoveryCode53: string);
begin
  FLedger := ALedger;
  if ARecoveryCode53 <> '' then
    FEdtRecoveryCode.Text := ARecoveryCode53;
  RefreshAssets;
end;

procedure THbAssetVaultPanel.RefreshAssets;
var
  Arr: TArray<TVaultAssetEntry>;
  I: Integer;
  TagStr: string;
begin
  FList.Clear;
  if FLedger = nil then Exit;
  FLblSummary.Caption := FLedger.SummaryBadgeText;
  Arr := FLedger.AllAssets;
  for I := 0 to High(Arr) do
  begin
    if Arr[I].IsSeed then TagStr := '[内置示例]'
    else if Arr[I].SyncState = assPendingQuotaConflict then TagStr := '[待腾出空间上传]'
    else if Arr[I].SyncState = assPendingConflictUpload then TagStr := '[待上传冲突副本]'
    else if Arr[I].SyncState = assSynced then TagStr := '[已加密同步]'
    else TagStr := '[本机保管]';
    FList.Items.Add(Format('%s %s | %s', [TagStr, Arr[I].Title, Arr[I].ObjectKey]));
  end;
end;

procedure THbAssetVaultPanel.ShowQuotaFullConflictBanner(const AMsg: string);
begin
  FLblConflictBanner.Caption := AMsg;
  FLblConflictBanner.Visible := True;
  FBtnRetrySync.Visible := True;
end;

function THbAssetVaultPanel.SelectedKey: string;
var
  S: string;
  P: Integer;
begin
  Result := '';
  if FList.ItemIndex < 0 then Exit;
  S := FList.Items[FList.ItemIndex];
  P := LastDelimiter('|', S);
  if P > 0 then
    Result := Trim(Copy(S, P + 1, MaxInt));
end;

procedure THbAssetVaultPanel.OnExportPlainClick(Sender: TObject);
var
  Key, JsonOut: string;
begin
  if FLedger = nil then Exit;
  Key := SelectedKey;
  if Key = '' then Exit;
  if not THbThreeLinePreviewForm.Confirm(Self, '导出基础明文确认',
    '把选中家当导出为不加密的基础明文文本', '您的系统剪贴板（绝不上传）', '随时可清空剪贴板') then
    Exit;
  if FLedger.ExportPlaintextJson(Key, JsonOut) then
    Clipboard.AsText := JsonOut;
end;

procedure THbAssetVaultPanel.OnSubmitPoolClick(Sender: TObject);
var
  Key, JsonOut, ErrOut: string;
  E: TVaultAssetEntry;
begin
  if (FLedger = nil) or (SelectedKey = '') then Exit;
  Key := SelectedKey;
  if not FLedger.TryGetByKey(Key, E) then Exit;
  if not BuildSanitizedPoolTemplateJson(E.AppId, TLocalAssetLedger.KindToStr(E.Kind),
    E.Title, 'template', '已脱敏结构化空白模板', nil, nil, JsonOut, ErrOut) then
    Exit;
  THbThreeLinePreviewForm.Confirm(Self, '投稿公共经验池确认',
    '上传一份已自动剥离隐私与路径的空白结构模板', '深工坊脱敏公共经验池（不含原文件）',
    '投稿前随时取消，投稿后可申请下架');
end;

procedure THbAssetVaultPanel.OnCopyCodeClick(Sender: TObject);
begin
  if FEdtRecoveryCode.Text <> '' then
    Clipboard.AsText := FEdtRecoveryCode.Text;
end;

procedure THbAssetVaultPanel.OnRetryClick(Sender: TObject);
begin
  if Assigned(FOnRetryUpload) then
    FOnRetryUpload(Self);
end;

end.
