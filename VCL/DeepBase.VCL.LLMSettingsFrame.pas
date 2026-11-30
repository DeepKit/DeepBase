unit DeepBase.VCL.LLMSettingsFrame;

{ DeepBase VCL LLM Settings Frame — Providers / Tiers / Test 三 Tab }

interface

uses
  System.SysUtils, System.Classes, System.Math, System.JSON, System.Generics.Collections,
  System.Threading, System.DateUtils, System.UITypes, Vcl.Forms, Vcl.Controls, Vcl.StdCtrls, Vcl.ComCtrls,
  Vcl.ExtCtrls, Vcl.Graphics, Vcl.Menus,
  DeepBase.HB.Core, DeepBase.VCL.HB.Theme,
  DeepBase.LLM.Client, DeepBase.LLM.Types, DeepBase.LLM.Service;

type
  TLLMSettingsFrame = class(TFrame)
    PgSettings: TPageControl;
    // Providers Tab
    TabProviders: TTabSheet;
    LbProviders: TListBox;
    BtnAddProvider: TButton; BtnDeleteProvider: TButton;
    LblProviderName: TLabel; EdtProviderName: TEdit;
    LblEndpoint: TLabel; EdtEndpoint: TEdit;
    LblApiKey: TLabel; EdtApiKey: TEdit;
    LblApiFormat: TLabel; CmbApiFormat: TComboBox;
    BtnSaveProvider: TButton; BtnFetchModels: TButton;
    LblProviderModels: TLabel; LbProviderModels: TListBox;
    // Tiers Tab
    TabTiers: TTabSheet;
    CmbTierProvider: TComboBox; LblTierProvider: TLabel;
    LbAllModels: TListBox; LblAllModels: TLabel;
    BtnRefreshModels: TButton;
    BtnToSmart: TButton; BtnFromSmart: TButton;
    BtnToBalanced: TButton; BtnFromBalanced: TButton;
    BtnToFast: TButton; BtnFromFast: TButton;
    LblSmartTitle: TLabel; LbSmart: TListBox;
    LblBalancedTitle: TLabel; LbBalanced: TListBox;
    LblFastTitle: TLabel; LbFast: TListBox;
    BtnSmartUp: TButton; BtnSmartDown: TButton;
    BtnBalancedUp: TButton; BtnBalancedDown: TButton;
    BtnFastUp: TButton; BtnFastDown: TButton;
    PopupTier: TPopupMenu;
    MnuPrimary: TMenuItem; MnuFallback: TMenuItem; MnuDisabled: TMenuItem;
    // Test Tab
    TabTest: TTabSheet;
    LbTestProviders: TListBox;
    LbTestModels: TListBox;
    MemTestPrompt: TMemo;
    BtnTest: TButton;
    MemTestResponse: TMemo;
    LblTestProvider: TLabel; LblTestModel: TLabel;
    LblTestPrompt: TLabel; LblElapsed: TLabel;
    // Events
    procedure LbProvidersClick(Sender: TObject);
    procedure BtnAddProviderClick(Sender: TObject);
    procedure BtnDeleteProviderClick(Sender: TObject);
    procedure BtnSaveProviderClick(Sender: TObject);
    procedure BtnFetchModelsClick(Sender: TObject);
    procedure CmbTierProviderChange(Sender: TObject);
    procedure BtnRefreshModelsClick(Sender: TObject);
    procedure BtnToSmartClick(Sender: TObject); procedure BtnToBalancedClick(Sender: TObject);
    procedure BtnToFastClick(Sender: TObject);
    procedure BtnFromSmartClick(Sender: TObject); procedure BtnFromBalancedClick(Sender: TObject);
    procedure BtnFromFastClick(Sender: TObject);
    procedure BtnSmartUpClick(Sender: TObject); procedure BtnSmartDownClick(Sender: TObject);
    procedure BtnBalancedUpClick(Sender: TObject); procedure BtnBalancedDownClick(Sender: TObject);
    procedure BtnFastUpClick(Sender: TObject); procedure BtnFastDownClick(Sender: TObject);
    procedure LbTestProvidersClick(Sender: TObject);
    procedure BtnTestClick(Sender: TObject);
    procedure TierListMouseDown(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
    procedure MnuPrimaryClick(Sender: TObject); procedure MnuFallbackClick(Sender: TObject);
    procedure MnuDisabledClick(Sender: TObject);
  private
    FProviders: TList<TProviderConfig>;
    FProviderModels: TDictionary<string, TArray<string>>;
    FLastRightClickList: TListBox;
    FLastLayoutDpi: Integer;
    FInitializedUi: Boolean;
    procedure RefreshProviderListBox;
    procedure SyncFieldsToProvider;
    procedure SyncProviderToFields;
    procedure RefreshAllModelList;
    procedure RefreshTierList(AListBox: TListBox; const ATier: string);
    procedure RefreshAllTierLists;
    procedure MoveToTier(const ATier: string);
    procedure MoveFromTier(const ATier: string);
    procedure SetTierStatus(const AListBox: TListBox; const AStatus: string);
    procedure SwapTierItems(AListBox: TListBox; AIdx1, AIdx2: Integer);
    procedure RefreshTestModels;
    procedure SaveToAdmin;
    function GetFullModelKey(const AModelId, AProvider: string): string;
    function ParseModelKey(const AFullKey: string; out AModelId, AProvider: string): Boolean;
    function ParseTierItem(const AFullText: string; out AModelId, AProvider, AStatus: string): Boolean;
    procedure DoFetchModels(const AProvider: string);
    function ResolveEffectiveDpi: Integer;
    procedure EnsureInitializedUi;
    procedure LocalizeChineseUI;
    procedure HandleThemeChanged(Sender: TObject);
  protected
    procedure CreateParams(var Params: TCreateParams); override;
    procedure Loaded; override;
    procedure SetParent(AParent: TWinControl); override;
    procedure Resize; override;
    procedure ChangeScale(M, D: Integer; isDpiChange: Boolean); override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure ApplyTheme;
    procedure RelayoutForDpi(ADpi: Integer);
  end;

implementation

uses
  Winapi.Windows, Winapi.Messages, Winapi.UxTheme;

const
  API_KEY_MASK_SENTINEL = '************';

{$R *.dfm}

constructor TLLMSettingsFrame.Create(AOwner: TComponent);
begin
  inherited;
  FProviders := TList<TProviderConfig>.Create;
  FProviderModels := TDictionary<string, TArray<string>>.Create;
  FLastLayoutDpi := 0;
  FInitializedUi := False;
  DoubleBuffered := True;
  THbTheme.AddListener(HandleThemeChanged);
end;

procedure TLLMSettingsFrame.CreateParams(var Params: TCreateParams);
begin
  inherited;
  if (Params.WndParent = 0) and (not (csDestroying in ComponentState)) and
     (Owner is TWinControl) and (not (csDestroying in Owner.ComponentState)) and
     ((Owner is TCustomForm) or TWinControl(Owner).HandleAllocated) then
    Params.WndParent := TWinControl(Owner).Handle;
end;

procedure TLLMSettingsFrame.LocalizeChineseUI;
begin
  if TabProviders <> nil then TabProviders.Caption := '模型服务商';
  if TabTiers <> nil then TabTiers.Caption := '档位路由';
  if TabTest <> nil then TabTest.Caption := '连通测试';

  if BtnAddProvider <> nil then BtnAddProvider.Caption := '添加';
  if BtnDeleteProvider <> nil then BtnDeleteProvider.Caption := '删除';
  if LblProviderName <> nil then LblProviderName.Caption := '服务商名称：';
  if LblEndpoint <> nil then LblEndpoint.Caption := '接口地址：';
  if LblApiKey <> nil then LblApiKey.Caption := 'API 密钥：';
  if LblApiFormat <> nil then LblApiFormat.Caption := '接口协议：';
  if BtnSaveProvider <> nil then BtnSaveProvider.Caption := '保存配置';
  if BtnFetchModels <> nil then BtnFetchModels.Caption := '拉取模型';
  if LblProviderModels <> nil then LblProviderModels.Caption := '可用模型列表：';

  if LblTierProvider <> nil then LblTierProvider.Caption := '服务商：';
  if BtnRefreshModels <> nil then BtnRefreshModels.Caption := '刷新模型列表';
  if LblAllModels <> nil then LblAllModels.Caption := '全部可用模型';
  if LblSmartTitle <> nil then LblSmartTitle.Caption := '智能档 (Smart · 复杂推理)';
  if LblBalancedTitle <> nil then LblBalancedTitle.Caption := '均衡档 (Balanced · 日常)';
  if LblFastTitle <> nil then LblFastTitle.Caption := '极速档 (Fast · 轻量)';
  if BtnToSmart <> nil then BtnToSmart.Caption := '加入智能 >>';
  if BtnFromSmart <> nil then BtnFromSmart.Caption := '<< 移出';
  if BtnToBalanced <> nil then BtnToBalanced.Caption := '加入均衡 >>';
  if BtnFromBalanced <> nil then BtnFromBalanced.Caption := '<< 移出';
  if BtnToFast <> nil then BtnToFast.Caption := '加入极速 >>';
  if BtnFromFast <> nil then BtnFromFast.Caption := '<< 移出';
  if BtnSmartUp <> nil then BtnSmartUp.Caption := '上移';
  if BtnSmartDown <> nil then BtnSmartDown.Caption := '下移';
  if BtnBalancedUp <> nil then BtnBalancedUp.Caption := '上移';
  if BtnBalancedDown <> nil then BtnBalancedDown.Caption := '下移';
  if BtnFastUp <> nil then BtnFastUp.Caption := '上移';
  if BtnFastDown <> nil then BtnFastDown.Caption := '下移';
  if MnuPrimary <> nil then MnuPrimary.Caption := '设为主用';
  if MnuFallback <> nil then MnuFallback.Caption := '设为备用';
  if MnuDisabled <> nil then MnuDisabled.Caption := '禁用此模型';

  if LblTestProvider <> nil then LblTestProvider.Caption := '服务商';
  if LblTestModel <> nil then LblTestModel.Caption := '选择模型';
  if LblTestPrompt <> nil then LblTestPrompt.Caption := '测试提示词';
  if BtnTest <> nil then BtnTest.Caption := '开始测试';
end;

procedure TLLMSettingsFrame.HandleThemeChanged(Sender: TObject);
begin
  if not (csDestroying in ComponentState) then
    ApplyTheme;
end;

procedure TLLMSettingsFrame.ApplyTheme;
var
  LTok: THbTokens;
  LSurf, LSurfAlt, LInk: TColor;
  LIsDark: Boolean;
  LThemeName: PWideChar;

  procedure ApplyCtrl(ACtrl: TWinControl);
  var
    I: Integer;
    LC: TControl;
  begin
    if ACtrl = nil then Exit;
    for I := 0 to ACtrl.ControlCount - 1 do
    begin
      LC := ACtrl.Controls[I];
      if LC is TLabel then
      begin
        TLabel(LC).Font.Color := LInk;
        TLabel(LC).Transparent := True;
      end
      else if LC is TEdit then
      begin
        TEdit(LC).Color := LSurfAlt;
        TEdit(LC).Font.Color := LInk;
        if TEdit(LC).HandleAllocated then
          SetWindowTheme(TEdit(LC).Handle, LThemeName, nil);
      end
      else if LC is TComboBox then
      begin
        TComboBox(LC).Color := LSurfAlt;
        TComboBox(LC).Font.Color := LInk;
        if TComboBox(LC).HandleAllocated then
        begin
          if LIsDark then
            SetWindowTheme(TComboBox(LC).Handle, 'DarkMode_CFD', nil)
          else
            SetWindowTheme(TComboBox(LC).Handle, '', nil);
        end;
      end
      else if LC is TListBox then
      begin
        TListBox(LC).Color := LSurfAlt;
        TListBox(LC).Font.Color := LInk;
        if TListBox(LC).HandleAllocated then
          SetWindowTheme(TListBox(LC).Handle, LThemeName, nil);
      end
      else if LC is TMemo then
      begin
        TMemo(LC).Color := LSurfAlt;
        TMemo(LC).Font.Color := LInk;
        if TMemo(LC).HandleAllocated then
          SetWindowTheme(TMemo(LC).Handle, LThemeName, nil);
      end
      else if LC is TButton then
      begin
        if TButton(LC).HandleAllocated then
          SetWindowTheme(TButton(LC).Handle, LThemeName, nil);
      end
      else if LC is TTabSheet then
      begin
        TTabSheet(LC).Brush.Color := LSurf;
      end;
      if LC is TWinControl then
        ApplyCtrl(TWinControl(LC));
    end;
  end;
begin
  if (csDestroying in ComponentState) or (csLoading in ComponentState) or (Parent = nil) or (PgSettings = nil) then Exit;
  LTok := THbTheme.Tokens;
  LSurf := AlphaColorToColor(LTok.Surface);
  LSurfAlt := AlphaColorToColor(LTok.SurfaceAlt);
  LInk := AlphaColorToColor(LTok.Ink);
  LIsDark := THbTheme.IsDarkSurface;
  if LIsDark then LThemeName := 'DarkMode_Explorer' else LThemeName := '';

  Self.ParentBackground := False;
  Self.Color := LSurf;
  Self.Font.Color := LInk;
  if Parent is TCustomForm then
    TCustomForm(Parent).Color := LSurf;
  if PgSettings.HandleAllocated then
    SetWindowTheme(PgSettings.Handle, LThemeName, nil);
  ApplyCtrl(PgSettings);

  // 确保 API 密钥框在主题/句柄重建后始终以 '*' 号遮罩显示
  if EdtApiKey <> nil then
  begin
    EdtApiKey.PasswordChar := '*';
    if EdtApiKey.HandleAllocated then
      SendMessage(EdtApiKey.Handle, EM_SETPASSWORDCHAR, WPARAM(Ord('*')), 0);
  end;
  Invalidate;
end;

procedure TLLMSettingsFrame.EnsureInitializedUi;
begin
  if FInitializedUi or (Parent = nil) or (PgSettings = nil) or
     (csLoading in ComponentState) or (csDesigning in ComponentState) or
     (csDestroying in ComponentState) then
    Exit;
  FInitializedUi := True;
  LocalizeChineseUI;
  PgSettings.ActivePage := TabProviders;
  CmbApiFormat.Items.Clear;
  CmbApiFormat.Items.Add('openai');
  CmbApiFormat.Items.Add('anthropic');
  CmbApiFormat.ItemIndex := 0;
  EdtApiKey.PasswordChar := '*';
  MemTestPrompt.Text := '你是什么模型？';
  RefreshProviderListBox;
  if LbProviders.Items.Count > 0 then
  begin
    LbProviders.ItemIndex := 0;
    SyncProviderToFields;
  end;
  ApplyTheme;
  RelayoutForDpi(ResolveEffectiveDpi);
end;

procedure TLLMSettingsFrame.Loaded;
begin
  inherited;
  EnsureInitializedUi;
end;

procedure TLLMSettingsFrame.SetParent(AParent: TWinControl);
begin
  inherited;
  if AParent <> nil then
    EnsureInitializedUi;
end;

function TLLMSettingsFrame.ResolveEffectiveDpi: Integer;
type
  TGetDpiForWindowFn = function(hwnd: HWND): UINT; stdcall;
var
  LForm: TCustomForm;
  LTargetHwnd: HWND;
  LMod: HMODULE;
  LFn: TGetDpiForWindowFn;
  LDpi: UINT;
begin
  // S42 SPW: Scaled=False 宿主窗在跨屏后 CurrentPPI 可能滞留旧值，必须优先查实时 Win32 GetDpiForWindow
  LForm := GetParentForm(Self);
  LTargetHwnd := 0;
  if (LForm <> nil) and LForm.HandleAllocated then
    LTargetHwnd := LForm.Handle
  else if HandleAllocated then
    LTargetHwnd := Handle;
  if LTargetHwnd <> 0 then
  begin
    LMod := GetModuleHandle('user32.dll');
    if LMod <> 0 then
    begin
      @LFn := GetProcAddress(LMod, 'GetDpiForWindow');
      if Assigned(LFn) then
      begin
        LDpi := LFn(LTargetHwnd);
        if LDpi >= 96 then
          Exit(Integer(LDpi));
      end;
    end;
  end;
  if FLastLayoutDpi >= 96 then
    Exit(FLastLayoutDpi);
  if (LForm <> nil) and LForm.HandleAllocated and (LForm.Monitor <> nil) and (LForm.Monitor.PixelsPerInch > 0) then
    Exit(LForm.Monitor.PixelsPerInch);
  Result := CurrentPPI;
  if (LForm <> nil) and (LForm.CurrentPPI > 0) then
    Result := LForm.CurrentPPI;
  if Result <= 0 then
    Result := 96;
end;

procedure TLLMSettingsFrame.Resize;
begin
  inherited;
  if (not (csLoading in ComponentState)) and (not (csDestroying in ComponentState)) and (Parent <> nil) then
    RelayoutForDpi(ResolveEffectiveDpi);
end;

procedure TLLMSettingsFrame.ChangeScale(M, D: Integer; isDpiChange: Boolean);
begin
  inherited;
  if isDpiChange and (not (csLoading in ComponentState)) and (not (csDestroying in ComponentState)) and (Parent <> nil) then
    RelayoutForDpi(ResolveEffectiveDpi);
end;

procedure TLLMSettingsFrame.RelayoutForDpi(ADpi: Integer);
var
  LDpi, LPad, LGap, LEditH, LBtnH, LRowStep, LLblH, LLblW: Integer;
  LW, LH, LLeftW, LRightX, LRightW, LY, LFieldW, LBtnW: Integer;
  LMidColW, LAllW, LTierX, LTierW, LUpDownW, LTierBoxH, LTopY: Integer;
  LCol1W, LCol2W, LCol3X, LCol3W, LTopH, LRespY: Integer;

  function S(V: Integer): Integer;
  begin
    Result := Round(V * LDpi / 96.0);
  end;

  procedure ApplyFontAll(ACtrl: TWinControl; AFontH: Integer);
  var
    I: Integer;
    LC: TControl;
  begin
    if ACtrl = nil then Exit;
    for I := 0 to ACtrl.ControlCount - 1 do
    begin
      LC := ACtrl.Controls[I];
      if LC is TLabel then
      begin
        TLabel(LC).Font.Name := 'Microsoft YaHei UI';
        TLabel(LC).Font.Height := -AFontH;
        TLabel(LC).AutoSize := False;
        TLabel(LC).Layout := tlCenter;
      end
      else if LC is TEdit then
      begin
        TEdit(LC).Font.Name := 'Microsoft YaHei UI';
        TEdit(LC).Font.Height := -AFontH;
      end
      else if LC is TComboBox then
      begin
        TComboBox(LC).Font.Name := 'Microsoft YaHei UI';
        TComboBox(LC).Font.Height := -AFontH;
      end
      else if LC is TButton then
      begin
        TButton(LC).Font.Name := 'Microsoft YaHei UI';
        TButton(LC).Font.Height := -AFontH;
      end
      else if LC is TListBox then
      begin
        TListBox(LC).Font.Name := 'Microsoft YaHei UI';
        TListBox(LC).Font.Height := -AFontH;
        TListBox(LC).ItemHeight := Max(S(24), Round(AFontH * 1.55));
      end
      else if LC is TMemo then
      begin
        TMemo(LC).Font.Name := 'Microsoft YaHei UI';
        TMemo(LC).Font.Height := -AFontH;
      end;
      if LC is TWinControl then
        ApplyFontAll(TWinControl(LC), AFontH);
    end;
  end;
begin
  if (csLoading in ComponentState) or (csDestroying in ComponentState) or (Parent = nil) or (PgSettings = nil) then Exit;
  LDpi := Max(96, ADpi);
  FLastLayoutDpi := LDpi;

  // S42 #13: 适配 2/3 紧凑窗体 (786x560 DIP) 与双向 DPI 缩放，字号清晰且零挤压重叠
  PgSettings.Font.Name := 'Microsoft YaHei UI';
  PgSettings.Font.Height := -S(13);
  ApplyFontAll(PgSettings, S(13));
  LocalizeChineseUI;

  LPad := S(12);
  LGap := S(8);
  LEditH := S(28);
  LBtnH := S(30);
  LLblH := S(22);
  LRowStep := S(36);

  // ── 1. 模型服务商 Tab ──────────────────────────────────────────────
  if TabProviders <> nil then
  begin
    LW := Max(S(540), TabProviders.ClientWidth);
    LH := Max(S(360), TabProviders.ClientHeight);
    LLeftW := EnsureRange(Round(LW * 0.27), S(156), S(230));
    LbProviders.SetBounds(LPad, LPad, LLeftW, Max(S(160), LH - LPad * 2 - LBtnH - LGap));
    LBtnW := (LLeftW - LGap) div 2;
    BtnAddProvider.SetBounds(LPad, LbProviders.Top + LbProviders.Height + LGap, LBtnW, LBtnH);
    BtnDeleteProvider.SetBounds(LPad + LBtnW + LGap, BtnAddProvider.Top, LLeftW - LBtnW - LGap, LBtnH);

    LRightX := LPad + LLeftW + S(16);
    LRightW := Max(S(260), LW - LRightX - LPad);
    LLblW := S(92);
    LFieldW := Max(S(150), LRightW - LLblW - LGap);

    LY := LPad;
    LblProviderName.SetBounds(LRightX, LY + S(2), LLblW, LEditH);
    EdtProviderName.SetBounds(LRightX + LLblW + LGap, LY, LFieldW, LEditH);
    Inc(LY, LRowStep);

    LblEndpoint.SetBounds(LRightX, LY + S(2), LLblW, LEditH);
    EdtEndpoint.SetBounds(LRightX + LLblW + LGap, LY, LFieldW, LEditH);
    Inc(LY, LRowStep);

    LblApiKey.SetBounds(LRightX, LY + S(2), LLblW, LEditH);
    EdtApiKey.SetBounds(LRightX + LLblW + LGap, LY, LFieldW, LEditH);
    EdtApiKey.PasswordChar := '*';
    if EdtApiKey.HandleAllocated then
      SendMessage(EdtApiKey.Handle, EM_SETPASSWORDCHAR, WPARAM(Ord('*')), 0);
    Inc(LY, LRowStep);

    LblApiFormat.SetBounds(LRightX, LY + S(2), LLblW, LEditH);
    CmbApiFormat.SetBounds(LRightX + LLblW + LGap, LY, Min(S(180), LFieldW), LEditH);
    Inc(LY, LRowStep + S(2));

    LBtnW := Max(S(110), (Min(S(260), LFieldW) - LGap) div 2);
    BtnSaveProvider.SetBounds(LRightX + LLblW + LGap, LY, LBtnW, LBtnH);
    BtnFetchModels.SetBounds(BtnSaveProvider.Left + LBtnW + LGap, LY, LBtnW, LBtnH);
    Inc(LY, LBtnH + S(12));

    LblProviderModels.SetBounds(LRightX, LY, LRightW, LLblH);
    Inc(LY, LLblH + S(4));
    LbProviderModels.SetBounds(LRightX, LY, LRightW, Max(S(96), LH - LY - LPad));
  end;

  // ── 2. 档位路由 Tab ────────────────────────────────────────────────
  if TabTiers <> nil then
  begin
    LW := Max(S(540), TabTiers.ClientWidth);
    LH := Max(S(360), TabTiers.ClientHeight);
    LblTierProvider.SetBounds(LPad, LPad + S(2), S(64), LEditH);
    CmbTierProvider.SetBounds(LblTierProvider.Left + LblTierProvider.Width + LGap, LPad, S(190), LEditH);
    BtnRefreshModels.SetBounds(CmbTierProvider.Left + CmbTierProvider.Width + LGap, LPad - S(1), S(122), LBtnH);

    LTopY := LPad + LBtnH + S(10);
    LMidColW := S(96);
    LUpDownW := S(54);
    LAllW := EnsureRange(Round((LW - LPad * 2 - LMidColW - LUpDownW - LGap * 4) * 0.38), S(150), S(260));
    LblAllModels.SetBounds(LPad, LTopY, LAllW, LLblH);
    LbAllModels.SetBounds(LPad, LTopY + LLblH + S(4), LAllW, Max(S(180), LH - (LTopY + LLblH + S(4)) - LPad));

    LTierX := LPad + LAllW + LGap + LMidColW + LGap;
    LTierW := Max(S(160), LW - LTierX - LUpDownW - LGap - LPad);
    LTierBoxH := Max(S(62), (LH - LTopY - LPad - (LLblH + S(4)) * 3 - LGap * 2) div 3);

    LY := LTopY;
    LblSmartTitle.SetBounds(LTierX, LY, LTierW, LLblH);
    LbSmart.SetBounds(LTierX, LY + LLblH + S(3), LTierW, LTierBoxH);
    BtnToSmart.SetBounds(LPad + LAllW + LGap, LbSmart.Top + S(2), LMidColW, S(26));
    BtnFromSmart.SetBounds(LPad + LAllW + LGap, BtnToSmart.Top + S(30), LMidColW, S(26));
    BtnSmartUp.SetBounds(LTierX + LTierW + LGap, LbSmart.Top + S(2), LUpDownW, S(26));
    BtnSmartDown.SetBounds(LTierX + LTierW + LGap, BtnSmartUp.Top + S(30), LUpDownW, S(26));

    LY := LbSmart.Top + LbSmart.Height + LGap;
    LblBalancedTitle.SetBounds(LTierX, LY, LTierW, LLblH);
    LbBalanced.SetBounds(LTierX, LY + LLblH + S(3), LTierW, LTierBoxH);
    BtnToBalanced.SetBounds(LPad + LAllW + LGap, LbBalanced.Top + S(2), LMidColW, S(26));
    BtnFromBalanced.SetBounds(LPad + LAllW + LGap, BtnToBalanced.Top + S(30), LMidColW, S(26));
    BtnBalancedUp.SetBounds(LTierX + LTierW + LGap, LbBalanced.Top + S(2), LUpDownW, S(26));
    BtnBalancedDown.SetBounds(LTierX + LTierW + LGap, BtnBalancedUp.Top + S(30), LUpDownW, S(26));

    LY := LbBalanced.Top + LbBalanced.Height + LGap;
    LblFastTitle.SetBounds(LTierX, LY, LTierW, LLblH);
    LbFast.SetBounds(LTierX, LY + LLblH + S(3), LTierW, Max(S(62), LH - (LY + LLblH + S(3)) - LPad));
    BtnToFast.SetBounds(LPad + LAllW + LGap, LbFast.Top + S(2), LMidColW, S(26));
    BtnFromFast.SetBounds(LPad + LAllW + LGap, BtnToFast.Top + S(30), LMidColW, S(26));
    BtnFastUp.SetBounds(LTierX + LTierW + LGap, LbFast.Top + S(2), LUpDownW, S(26));
    BtnFastDown.SetBounds(LTierX + LTierW + LGap, BtnFastUp.Top + S(30), LUpDownW, S(26));
  end;

  // ── 3. 连通测试 Tab ────────────────────────────────────────────────
  if TabTest <> nil then
  begin
    LW := Max(S(540), TabTest.ClientWidth);
    LH := Max(S(360), TabTest.ClientHeight);
    LTopH := Max(S(150), Round((LH - LPad * 2 - LGap) * 0.46));
    LCol1W := EnsureRange(Round((LW - LPad * 2 - LGap * 2) * 0.24), S(130), S(200));
    LCol2W := EnsureRange(Round((LW - LPad * 2 - LGap * 2) * 0.32), S(160), S(250));
    LCol3X := LPad + LCol1W + LGap + LCol2W + LGap;
    LCol3W := Max(S(180), LW - LCol3X - LPad);

    LblTestProvider.SetBounds(LPad, LPad, LCol1W, LLblH);
    LbTestProviders.SetBounds(LPad, LPad + LLblH + S(3), LCol1W, LTopH - LLblH - S(3));

    LblTestModel.SetBounds(LPad + LCol1W + LGap, LPad, LCol2W, LLblH);
    LbTestModels.SetBounds(LPad + LCol1W + LGap, LPad + LLblH + S(3), LCol2W, LTopH - LLblH - S(3));

    LblTestPrompt.SetBounds(LCol3X, LPad, LCol3W, LLblH);
    MemTestPrompt.SetBounds(LCol3X, LPad + LLblH + S(3), LCol3W, Max(S(64), LTopH - LLblH - S(3) - LBtnH - LGap));
    BtnTest.SetBounds(LCol3X, MemTestPrompt.Top + MemTestPrompt.Height + LGap, S(104), LBtnH);
    LblElapsed.SetBounds(BtnTest.Left + BtnTest.Width + LGap, BtnTest.Top + S(4), Max(S(68), LCol3W - S(104) - LGap), LLblH);

    LRespY := LPad + LTopH + LGap;
    MemTestResponse.SetBounds(LPad, LRespY, LW - LPad * 2, Max(S(110), LH - LRespY - LPad));
  end;
  ApplyTheme;
end;

destructor TLLMSettingsFrame.Destroy;
begin
  try
    THbTheme.RemoveListener(HandleThemeChanged);
  except
  end;
  FreeAndNil(FProviders);
  FreeAndNil(FProviderModels);
  inherited;
end;

// ---- Provider List ----

procedure TLLMSettingsFrame.RefreshProviderListBox;
begin
  LbProviders.Items.Clear;
  CmbTierProvider.Items.Clear;
  LbTestProviders.Items.Clear;

  FProviders.Clear;
  for var P in LLMAdmin.GetProviders do
    FProviders.Add(P);

  for var P in FProviders do
  begin
    LbProviders.Items.Add(P.Name);
    CmbTierProvider.Items.Add(P.Name);
    LbTestProviders.Items.Add(P.Name);
  end;

  if CmbTierProvider.Items.Count > 0 then
    CmbTierProvider.ItemIndex := 0;
end;

procedure TLLMSettingsFrame.LbProvidersClick(Sender: TObject);
begin
  SyncProviderToFields;
end;

procedure TLLMSettingsFrame.SyncProviderToFields;
begin
  if LbProviders.ItemIndex < 0 then Exit;
  var Name := LbProviders.Items[LbProviders.ItemIndex];
  var P := FProviders[LbProviders.ItemIndex];
  if P.Name <> Name then Exit;
  EdtProviderName.Text := P.Name;
  EdtEndpoint.Text := P.Endpoint;
  EdtApiKey.PasswordChar := '*';
  if EdtApiKey.HandleAllocated then
    SendMessage(EdtApiKey.Handle, EM_SETPASSWORDCHAR, WPARAM(Ord('*')), 0);
  if P.HasApiKey then
    EdtApiKey.Text := API_KEY_MASK_SENTINEL
  else
    EdtApiKey.Text := '';
  CmbApiFormat.ItemIndex := 0;
  if P.ApiFormat = 'anthropic' then CmbApiFormat.ItemIndex := 1;

  LbProviderModels.Items.Clear;
  var Models: TArray<string>;
  if FProviderModels.TryGetValue(Name, Models) then
    for var M in Models do
      LbProviderModels.Items.Add(M);
end;

procedure TLLMSettingsFrame.SyncFieldsToProvider;
var
  LKeyInput: string;
begin
  if LbProviders.ItemIndex < 0 then Exit;
  var OldName := LbProviders.Items[LbProviders.ItemIndex];
  var NewName := Trim(EdtProviderName.Text);
  if (OldName = '') or (NewName = '') then Exit;

  var P: TProviderConfig;
  P.Name := NewName;
  P.Endpoint := Trim(EdtEndpoint.Text);
  P.ApiFormat := 'openai';
  if CmbApiFormat.ItemIndex = 1 then P.ApiFormat := 'anthropic';

  LKeyInput := Trim(EdtApiKey.Text);
  if LKeyInput = API_KEY_MASK_SENTINEL then
    LKeyInput := '';

  // Update local list — 重命名走 RenameProvider 以保留已有加密 API Key
  if OldName <> NewName then
  begin
    if FProviderModels.ContainsKey(OldName) then
    begin
      var Models := FProviderModels[OldName];
      FProviderModels.Remove(OldName);
      FProviderModels.AddOrSetValue(NewName, Models);
    end;
    LLMAdmin.RenameProvider(OldName, NewName, P.Endpoint, LKeyInput, P.ApiFormat);
  end
  else
    LLMAdmin.AddProvider(NewName, P.Endpoint, LKeyInput, P.ApiFormat);
  RefreshProviderListBox;
  var Idx := LbProviders.Items.IndexOf(NewName);
  if Idx >= 0 then LbProviders.ItemIndex := Idx;
end;

procedure TLLMSettingsFrame.BtnAddProviderClick(Sender: TObject);
begin
  LLMAdmin.AddProvider('新服务商', '', '', 'openai');
  RefreshProviderListBox;
  LbProviders.ItemIndex := LbProviders.Items.Count - 1;
  SyncProviderToFields;
  EdtProviderName.SetFocus;
end;

procedure TLLMSettingsFrame.BtnDeleteProviderClick(Sender: TObject);
begin
  if LbProviders.ItemIndex < 0 then Exit;
  var Name := LbProviders.Items[LbProviders.ItemIndex];
  LLMAdmin.RemoveProvider(Name);
  FProviderModels.Remove(Name);
  RefreshProviderListBox;
  LbProviderModels.Items.Clear;
  if LbProviders.Items.Count > 0 then
  begin
    LbProviders.ItemIndex := 0;
    SyncProviderToFields;
  end;
end;

procedure TLLMSettingsFrame.BtnSaveProviderClick(Sender: TObject);
begin
  SyncFieldsToProvider;
  LLMAdmin.Save;
end;

procedure TLLMSettingsFrame.DoFetchModels(const AProvider: string);
var
  P: TProviderConfig;
begin
  for var PP in FProviders do
    if PP.Name = AProvider then
    begin
      P := PP;
      Break;
    end;
  if P.Name = '' then Exit;

  var Models := LLMAdmin.GetAvailableModels(P.Name);
  if Length(Models) > 0 then
  begin
    FProviderModels.AddOrSetValue(P.Name, Models);
    LbProviderModels.Items.Clear;
    for var M in Models do
      LbProviderModels.Items.Add(M);
    RefreshAllModelList;
    RefreshAllTierLists;
  end;
end;

procedure TLLMSettingsFrame.BtnFetchModelsClick(Sender: TObject);
begin
  SyncFieldsToProvider;
  if LbProviders.ItemIndex < 0 then Exit;
  BtnFetchModels.Enabled := False;
  BtnFetchModels.Caption := '拉取中...';
  LbProviderModels.Items.Clear;
  Application.ProcessMessages;
  // VCL-003: Capture VCL control value before spawning the worker; control
  // members must not be touched off the UI thread.
  var LProviderName := LbProviders.Items[LbProviders.ItemIndex];
  TThread.CreateAnonymousThread(procedure
  begin
    DoFetchModels(LProviderName);
    TThread.ForceQueue(nil, procedure
    begin
      BtnFetchModels.Enabled := True;
      BtnFetchModels.Caption := '拉取模型';
    end);
  end).Start;
end;

// ---- Tier Tab ----

procedure TLLMSettingsFrame.CmbTierProviderChange(Sender: TObject);
begin
  RefreshAllModelList;
  RefreshAllTierLists;
end;

procedure TLLMSettingsFrame.BtnRefreshModelsClick(Sender: TObject);
begin
  var N := CmbTierProvider.Text;
  if N = '' then Exit;
  BtnRefreshModels.Enabled := False;
  BtnRefreshModels.Caption := '刷新中...';
  Application.ProcessMessages;
  TThread.CreateAnonymousThread(procedure
  begin
    DoFetchModels(N);
    TThread.ForceQueue(nil, procedure
    begin
      RefreshAllModelList;
      RefreshAllTierLists;
      BtnRefreshModels.Enabled := True;
      BtnRefreshModels.Caption := '刷新模型列表';
    end);
  end).Start;
end;

// ---- Model Key Parsing ----

function TLLMSettingsFrame.GetFullModelKey(const AModelId, AProvider: string): string;
begin
  Result := Format('[%s] %s', [AProvider, AModelId]);
end;

function TLLMSettingsFrame.ParseModelKey(const AFullKey: string; out AModelId, AProvider: string): Boolean;
begin
  Result := False;
  if (Length(AFullKey) < 3) or (AFullKey[1] <> '[') then Exit;
  var CB := Pos(']', AFullKey);
  if CB = 0 then Exit;
  AProvider := Copy(AFullKey, 2, CB - 2);
  AModelId := Trim(Copy(AFullKey, CB + 2, MaxInt));
  Result := True;
end;

function TLLMSettingsFrame.ParseTierItem(const AFullText: string; out AModelId, AProvider, AStatus: string): Boolean;
begin
  var S := AFullText;
  AStatus := '';
  if Pos(' [首用]', S) > 0 then begin AStatus := 'primary'; S := StringReplace(S, ' [首用]', '', []); end
  else if Pos(' [兜底]', S) > 0 then begin AStatus := 'fallback'; S := StringReplace(S, ' [兜底]', '', []); end
  else if Pos(' [不用]', S) > 0 then begin AStatus := 'disabled'; S := StringReplace(S, ' [不用]', '', []); end;
  Result := ParseModelKey(Trim(S), AModelId, AProvider);
end;

procedure TLLMSettingsFrame.RefreshAllModelList;
begin
  LbAllModels.Items.Clear;
  var N := CmbTierProvider.Text;
  if N = '' then Exit;
  var Models: TArray<string>;
  if FProviderModels.TryGetValue(N, Models) then
    for var M in Models do
      LbAllModels.Items.Add(GetFullModelKey(M, N));
end;

procedure TLLMSettingsFrame.RefreshTierList(AListBox: TListBox; const ATier: string);
begin
  AListBox.Items.Clear;
  var Models := LLMAdmin.GetTierModels(TModelTier(ATier));
  for var I := 0 to High(Models) do
  begin
    // VCL-004: Match the provider that actually owns the model rather than
    // selecting the first provider unconditionally.
    var ProvName := '';
    for var P in FProviders do
    begin
      var Found := False;
      var ProviderModels: TArray<string>;
      if FProviderModels.TryGetValue(P.Name, ProviderModels) then
        for var PM in ProviderModels do
          if SameText(PM, Models[I]) then
          begin
            Found := True;
            Break;
          end;
      if Found then
      begin
        ProvName := P.Name;
        Break;
      end;
    end;
    var Tag := if I = 0 then ' [首用]' else ' [兜底]';
    AListBox.Items.Add(GetFullModelKey(Models[I], ProvName) + Tag);
  end;
end;

procedure TLLMSettingsFrame.RefreshAllTierLists;
begin
  RefreshTierList(LbSmart, 'smart');
  RefreshTierList(LbBalanced, 'balanced');
  RefreshTierList(LbFast, 'fast');
end;

procedure TLLMSettingsFrame.MoveToTier(const ATier: string);
begin
  if LbAllModels.ItemIndex < 0 then Exit;
  var FK := LbAllModels.Items[LbAllModels.ItemIndex];
  var MId, Prov: string;
  if not ParseModelKey(FK, MId, Prov) then Exit;
  var Existing := LLMAdmin.GetTierModels(TModelTier(ATier));
  SetLength(Existing, Length(Existing) + 1);
  Existing[High(Existing)] := MId;
  LLMAdmin.SetTierModels(TModelTier(ATier), Existing);
  RefreshAllTierLists;
end;

procedure TLLMSettingsFrame.MoveFromTier(const ATier: string);
var
  LB: TListBox;
begin
  if ATier = 'smart' then LB := LbSmart
  else if ATier = 'balanced' then LB := LbBalanced
  else if ATier = 'fast' then LB := LbFast
  else Exit;
  if LB.ItemIndex < 0 then Exit;
  var FK := LB.Items[LB.ItemIndex];
  var MId, Prov, St: string;
  if not ParseTierItem(FK, MId, Prov, St) then Exit;
  var Models := LLMAdmin.GetTierModels(TModelTier(ATier));
  var NewList: TArray<string>;
  for var M in Models do
    if M <> MId then
    begin
      SetLength(NewList, Length(NewList) + 1);
      NewList[High(NewList)] := M;
    end;
  LLMAdmin.SetTierModels(TModelTier(ATier), NewList);
  RefreshAllTierLists;
end;

procedure TLLMSettingsFrame.BtnToSmartClick(Sender: TObject); begin MoveToTier('smart'); end;
procedure TLLMSettingsFrame.BtnToBalancedClick(Sender: TObject); begin MoveToTier('balanced'); end;
procedure TLLMSettingsFrame.BtnToFastClick(Sender: TObject); begin MoveToTier('fast'); end;
procedure TLLMSettingsFrame.BtnFromSmartClick(Sender: TObject); begin MoveFromTier('smart'); end;
procedure TLLMSettingsFrame.BtnFromBalancedClick(Sender: TObject); begin MoveFromTier('balanced'); end;
procedure TLLMSettingsFrame.BtnFromFastClick(Sender: TObject); begin MoveFromTier('fast'); end;

procedure TLLMSettingsFrame.SwapTierItems(AListBox: TListBox; AIdx1, AIdx2: Integer);
begin
  if (AIdx1 < 0) or (AIdx2 < 0) or (AIdx1 >= AListBox.Items.Count) or (AIdx2 >= AListBox.Items.Count) then Exit;
  AListBox.Items.Exchange(AIdx1, AIdx2);
  // VCL-005: Persist the new ordering so the in-memory swap is reflected in
  // LLMAdmin tier configuration.
  var LTier: string;
  if AListBox = LbSmart then
    LTier := 'smart'
  else if AListBox = LbBalanced then
    LTier := 'balanced'
  else if AListBox = LbFast then
    LTier := 'fast'
  else
    Exit;
  var LModels := LLMAdmin.GetTierModels(TModelTier(LTier));
  if (AIdx1 < Length(LModels)) and (AIdx2 < Length(LModels)) then
  begin
    var LTmp := LModels[AIdx1];
    LModels[AIdx1] := LModels[AIdx2];
    LModels[AIdx2] := LTmp;
    LLMAdmin.SetTierModels(TModelTier(LTier), LModels);
  end;
end;

procedure TLLMSettingsFrame.BtnSmartUpClick(Sender: TObject); begin SwapTierItems(LbSmart, LbSmart.ItemIndex, LbSmart.ItemIndex-1); end;
procedure TLLMSettingsFrame.BtnSmartDownClick(Sender: TObject); begin SwapTierItems(LbSmart, LbSmart.ItemIndex, LbSmart.ItemIndex+1); end;
procedure TLLMSettingsFrame.BtnBalancedUpClick(Sender: TObject); begin SwapTierItems(LbBalanced, LbBalanced.ItemIndex, LbBalanced.ItemIndex-1); end;
procedure TLLMSettingsFrame.BtnBalancedDownClick(Sender: TObject); begin SwapTierItems(LbBalanced, LbBalanced.ItemIndex, LbBalanced.ItemIndex+1); end;
procedure TLLMSettingsFrame.BtnFastUpClick(Sender: TObject); begin SwapTierItems(LbFast, LbFast.ItemIndex, LbFast.ItemIndex-1); end;
procedure TLLMSettingsFrame.BtnFastDownClick(Sender: TObject); begin SwapTierItems(LbFast, LbFast.ItemIndex, LbFast.ItemIndex+1); end;

procedure TLLMSettingsFrame.TierListMouseDown(Sender: TObject; Button: TMouseButton;
  Shift: TShiftState; X, Y: Integer);
begin
  if Button <> mbRight then Exit;
  var LB := Sender as TListBox;
  var I := LB.ItemAtPos(Point(X, Y), True);
  if I >= 0 then
  begin
    LB.ItemIndex := I;
    FLastRightClickList := LB;
    PopupTier.Popup(LB.ClientToScreen(Point(X, Y)).X, LB.ClientToScreen(Point(X, Y)).Y);
  end;
end;

procedure TLLMSettingsFrame.SetTierStatus(const AListBox: TListBox; const AStatus: string);
begin
  // Status change — update tier model entry
  // For simplicity, status is tracked inline with model ordering
  RefreshAllTierLists;
end;

procedure TLLMSettingsFrame.MnuPrimaryClick(Sender: TObject); begin SetTierStatus(FLastRightClickList, 'primary'); end;
procedure TLLMSettingsFrame.MnuFallbackClick(Sender: TObject); begin SetTierStatus(FLastRightClickList, 'fallback'); end;
procedure TLLMSettingsFrame.MnuDisabledClick(Sender: TObject); begin SetTierStatus(FLastRightClickList, 'disabled'); end;

// ---- Test Tab ----

procedure TLLMSettingsFrame.LbTestProvidersClick(Sender: TObject);
begin
  RefreshTestModels;
end;

procedure TLLMSettingsFrame.RefreshTestModels;
begin
  LbTestModels.Items.Clear;
  if LbTestProviders.ItemIndex < 0 then Exit;
  var N := LbTestProviders.Items[LbTestProviders.ItemIndex];
  var Models: TArray<string>;
  if FProviderModels.TryGetValue(N, Models) then
    for var M in Models do
      LbTestModels.Items.Add(Format('[%s] %s', [N, M]));
end;

procedure TLLMSettingsFrame.BtnTestClick(Sender: TObject);
begin
  if (LbTestProviders.ItemIndex < 0) or (LbTestModels.ItemIndex < 0) then Exit;
  var ProvName := LbTestProviders.Items[LbTestProviders.ItemIndex];
  var FullModel := LbTestModels.Items[LbTestModels.ItemIndex];
  var Prompt := MemTestPrompt.Text;
  if (FullModel = '') or (Prompt = '') then Exit;

  var ModelId := FullModel;
  if (Length(ModelId) > 0) and (ModelId[1] = '[') then
  begin
    var CB := Pos(']', ModelId);
    if CB > 0 then ModelId := Trim(Copy(ModelId, CB + 2, MaxInt));
  end;

  BtnTest.Enabled := False;
  BtnTest.Caption := '测试中...';
  MemTestResponse.Text := '';
  LblElapsed.Caption := '';
  Application.ProcessMessages;

  var Started := Now;
  TThread.CreateAnonymousThread(procedure
  var
    Dur: Integer; Err: string; OK: Boolean;
  begin
    OK := LLMAdmin.TestConnection(ProvName, ModelId, Dur, Err);
    TThread.ForceQueue(nil, procedure
    begin
      LblElapsed.Caption := Format('耗时 %ds', [SecondsBetween(Now, Started)]);
      if OK then
        MemTestResponse.Text := Format('连接成功 (%dms)', [Dur])
      else
        MemTestResponse.Text := '连接失败：' + Err;
      BtnTest.Enabled := True;
      BtnTest.Caption := '开始测试';
    end);
  end).Start;
end;

procedure TLLMSettingsFrame.SaveToAdmin;
begin
  LLMAdmin.Save;
end;

end.
