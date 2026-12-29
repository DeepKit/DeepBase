{ ============================================================================
  DeepBase.VCL.PluginManagerPanel - Reusable HB Settings Panel for All Plugins

  Drop-in VCL panel that any DeepBase host (DeepLaunch, DeepSync, DeepDsh, etc.)
  can embed in its Settings window to list all registered plugins (Builtin,
  External C-ABI DLL, Signed Data JSON), toggle enable/disable, hot-reload,
  run commands, configure declared hotkeys, and edit plugin-scoped settings.
  ============================================================================ }

unit DeepBase.VCL.PluginManagerPanel;

interface

uses
  Winapi.Windows,
  System.SysUtils,
  System.Classes,
  System.Types,
  System.UITypes,
  System.Generics.Collections,
  Vcl.Controls,
  Vcl.Graphics,
  Vcl.Forms,
  Vcl.StdCtrls,
  Vcl.ExtCtrls,
  DeepBase.Plugin,
  DeepBase.Plugin.UI.Types,
  DeepBase.PluginManager,
  DeepBase.HB.Core,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.Controls,
  DeepBase.VCL.HB.Inputs,
  DeepBase.VCL.PluginUI;

type
  TPluginSettingReadFunc = reference to function(const APluginID: TGUID;
    const AKey, ADefault: string): string;
  TPluginSettingWriteProc = reference to procedure(const APluginID: TGUID;
    const AKey, AValue: string);
  TPluginHotkeyChangedProc = reference to procedure(const APluginID: TGUID;
    const ACommandId, ANewHotkey: string);

  TPluginManagerPanel = class(TWinControl, IHbSurfaceProvider)
  private
    FManager: TDeepBasePluginManager;
    FUiHost: TPluginUiHost;
    FPlugins: TArray<TPluginDescriptor>;
    FSelectedIndex: Integer;
    FListBox: TListBox;
    FDetailScroll: TScrollBox;
    FLblTitle: TLabel;
    FLblMeta: TLabel;
    FLblDesc: TLabel;
    FLblError: THbPluginStatusBanner;
    FToggleEnable: THbToggleSwitch;
    FBtnReload: THbButton;
    FBtnRun: THbButton;
    FBtnCheckUpdates: THbButton;
    FSyncBanner: THbPluginStatusBanner;
    FSettingControls: TObjectList<TControl>;
    FUpdatingUi: Boolean;
    FThemeDirty: Boolean;

    FOnReadSetting: TPluginSettingReadFunc;
    FOnWriteSetting: TPluginSettingWriteProc;
    FOnHotkeyChanged: TPluginHotkeyChangedProc;
    FOnPluginToggled: TProc<TGUID, Boolean>;
    FOnCheckUpdatesClick: TNotifyEvent;

    procedure BuildLayout;
    procedure OnListClick(Sender: TObject);
    procedure OnListDrawItem(Control: TWinControl; Index: Integer; Rect: TRect;
      State: TOwnerDrawState);
    procedure OnToggleChanged(Sender: TObject);
    procedure OnReloadClick(Sender: TObject);
    procedure OnRunCommandClick(Sender: TObject);
    procedure OnCheckUpdatesBtnClick(Sender: TObject);
    procedure SetOnCheckUpdatesClick(const Value: TNotifyEvent);
    procedure OnSettingEditExit(Sender: TObject);
    procedure OnHotkeyEditExit(Sender: TObject);
    procedure OnHbThemeChanged(Sender: TObject);
    procedure RenderSelectedDetails;
    function LoadKindDisplayName(AKind: TPluginLoadKind): string;
    function StateDisplayName(AState: TPluginState): string;
  protected
    procedure Resize; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    procedure Bind(AManager: TDeepBasePluginManager; AUiHost: TPluginUiHost = nil);
    procedure RefreshTheme;
    procedure FlushPendingTheme;
    property ThemeDirty: Boolean read FThemeDirty;
    procedure RefreshPluginList;
    procedure SetSyncStatusBanner(ATone: TPluginUiTone; const AText: string;
      AVisible: Boolean = True);
    function GetSurfaceColor: TAlphaColor;

    property OnReadSetting: TPluginSettingReadFunc read FOnReadSetting write FOnReadSetting;
    property OnWriteSetting: TPluginSettingWriteProc read FOnWriteSetting write FOnWriteSetting;
    property OnHotkeyChanged: TPluginHotkeyChangedProc read FOnHotkeyChanged write FOnHotkeyChanged;
    property OnPluginToggled: TProc<TGUID, Boolean> read FOnPluginToggled write FOnPluginToggled;
    property OnCheckUpdatesClick: TNotifyEvent read FOnCheckUpdatesClick write SetOnCheckUpdatesClick;
  end;

implementation

uses
  System.Math;

{ TPluginManagerPanel }

constructor TPluginManagerPanel.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FSelectedIndex := -1;
  FUpdatingUi := False;
  FSettingControls := TObjectList<TControl>.Create(False);
  Width := 620;
  Height := 420;
  BuildLayout;
  THbTheme.AddListener(OnHbThemeChanged);
end;

destructor TPluginManagerPanel.Destroy;
begin
  THbTheme.RemoveListener(OnHbThemeChanged);
  FSettingControls.Free;
  inherited Destroy;
end;

procedure TPluginManagerPanel.OnHbThemeChanged(Sender: TObject);
begin
  // S-5: 仅标脏，交由外壳原子换肤 WM_SETREDRAW(0..1) 窗口内统一刷新，零瀑布闪烁。
  FThemeDirty := True;
end;

procedure TPluginManagerPanel.FlushPendingTheme;
begin
  if FThemeDirty then
  begin
    FThemeDirty := False;
    RefreshTheme;
  end;
end;

procedure TPluginManagerPanel.RefreshTheme;
var
  LTokens: THbTokens;
begin
  FThemeDirty := False;
  LTokens := THbTheme.Tokens;
  Color := AlphaColorToColor(LTokens.Surface);
  if FListBox <> nil then
  begin
    FListBox.Color := AlphaColorToColor(LTokens.SurfaceAlt);
    FListBox.Invalidate;
  end;
  if FDetailScroll <> nil then
    FDetailScroll.Color := AlphaColorToColor(LTokens.Surface);
  if FLblTitle <> nil then
  begin
    FLblTitle.Font.Name := LTokens.FontFamily;
    FLblTitle.Font.Color := AlphaColorToColor(LTokens.Ink);
  end;
  if FLblMeta <> nil then
  begin
    FLblMeta.Font.Name := LTokens.FontFamily;
    FLblMeta.Font.Color := AlphaColorToColor(LTokens.InkMuted);
  end;
  if FLblDesc <> nil then
  begin
    FLblDesc.Font.Name := LTokens.FontFamily;
    FLblDesc.Font.Color := AlphaColorToColor(LTokens.Ink);
  end;
  RenderSelectedDetails;
  if HandleAllocated then
    Invalidate;
end;

procedure TPluginManagerPanel.BuildLayout;
var
  LTokens: THbTokens;
begin
  LTokens := THbTheme.Tokens;
  StyleElements := [];
  Color := AlphaColorToColor(LTokens.Surface);

  FListBox := TListBox.Create(Self);
  FListBox.Parent := Self;
  FListBox.StyleElements := [];
  FListBox.Style := lbOwnerDrawFixed;
  FListBox.ItemHeight := 48;
  FListBox.BorderStyle := bsSingle;
  FListBox.Color := AlphaColorToColor(LTokens.SurfaceAlt);
  FListBox.OnClick := OnListClick;
  FListBox.OnDrawItem := OnListDrawItem;

  FDetailScroll := TScrollBox.Create(Self);
  FDetailScroll.Parent := Self;
  FDetailScroll.StyleElements := [];
  FDetailScroll.BorderStyle := bsNone;
  FDetailScroll.Color := AlphaColorToColor(LTokens.Surface);

  FLblTitle := TLabel.Create(Self);
  FLblTitle.Parent := FDetailScroll;
  FLblTitle.StyleElements := [];
  FLblTitle.Transparent := True;
  FLblTitle.Font.Name := LTokens.FontFamily;
  FLblTitle.Font.Size := 12;
  FLblTitle.Font.Style := [fsBold];
  FLblTitle.Font.Color := AlphaColorToColor(LTokens.Ink);

  FLblMeta := TLabel.Create(Self);
  FLblMeta.Parent := FDetailScroll;
  FLblMeta.StyleElements := [];
  FLblMeta.Transparent := True;
  FLblMeta.Font.Name := LTokens.FontFamily;
  FLblMeta.Font.Size := 9;
  FLblMeta.Font.Color := AlphaColorToColor(LTokens.InkMuted);

  FLblDesc := TLabel.Create(Self);
  FLblDesc.Parent := FDetailScroll;
  FLblDesc.StyleElements := [];
  FLblDesc.Transparent := True;
  FLblDesc.WordWrap := True;
  FLblDesc.Font.Name := LTokens.FontFamily;
  FLblDesc.Font.Size := 9;
  FLblDesc.Font.Color := AlphaColorToColor(LTokens.Ink);

  FLblError := THbPluginStatusBanner.Create(Self);
  FLblError.Parent := FDetailScroll;
  FLblError.Tone := putDanger;
  FLblError.Visible := False;

  FToggleEnable := THbToggleSwitch.Create(Self);
  FToggleEnable.Parent := FDetailScroll;
  FToggleEnable.OnText := '已启用';
  FToggleEnable.OffText := '已停用';
  FToggleEnable.OnChange := OnToggleChanged;

  FBtnReload := THbButton.Create(Self);
  FBtnReload.Parent := FDetailScroll;
  FBtnReload.Kind := bkGhost;
  FBtnReload.Caption := '热重载';
  FBtnReload.OnClick := OnReloadClick;

  FBtnRun := THbButton.Create(Self);
  FBtnRun.Parent := FDetailScroll;
  FBtnRun.Kind := bkPrimary;
  FBtnRun.Caption := '打开插件';
  FBtnRun.OnClick := OnRunCommandClick;

  FBtnCheckUpdates := THbButton.Create(Self);
  FBtnCheckUpdates.Parent := Self;
  FBtnCheckUpdates.Kind := bkGhost;
  FBtnCheckUpdates.Caption := '检查插件更新';
  FBtnCheckUpdates.Visible := False;
  FBtnCheckUpdates.OnClick := OnCheckUpdatesBtnClick;

  FSyncBanner := THbPluginStatusBanner.Create(Self);
  FSyncBanner.Parent := Self;
  FSyncBanner.Tone := putInfo;
  FSyncBanner.Visible := False;
end;

procedure TPluginManagerPanel.Resize;
var
  LLeftW, LPad, LTopOffset: Integer;
begin
  inherited Resize;
  LPad := 8;
  LTopOffset := LPad;
  LLeftW := Max(180, Min(240, Width div 3));
  if (FBtnCheckUpdates <> nil) and FBtnCheckUpdates.Visible then
  begin
    FBtnCheckUpdates.SetBounds(LPad, LTopOffset, LLeftW, 30);
    Inc(LTopOffset, 36);
  end;
  if (FSyncBanner <> nil) and FSyncBanner.Visible then
  begin
    FSyncBanner.SetBounds(LLeftW + LPad * 2, LPad, Max(120, Width - LLeftW - LPad * 3), 30);
    if FDetailScroll <> nil then
      FDetailScroll.SetBounds(LLeftW + LPad * 2, LPad + 36,
        Max(120, Width - LLeftW - LPad * 3), Max(40, Height - LPad * 2 - 36));
  end
  else if FDetailScroll <> nil then
    FDetailScroll.SetBounds(LLeftW + LPad * 2, LPad,
      Max(120, Width - LLeftW - LPad * 3), Max(40, Height - LPad * 2));
  if FListBox <> nil then
    FListBox.SetBounds(LPad, LTopOffset, LLeftW, Max(40, Height - LTopOffset - LPad));
  if (FSelectedIndex >= 0) and (FSelectedIndex <= High(FPlugins)) then
    RenderSelectedDetails;
end;

procedure TPluginManagerPanel.SetOnCheckUpdatesClick(const Value: TNotifyEvent);
begin
  FOnCheckUpdatesClick := Value;
  if FBtnCheckUpdates <> nil then
    FBtnCheckUpdates.Visible := Assigned(FOnCheckUpdatesClick);
  Resize;
end;

procedure TPluginManagerPanel.SetSyncStatusBanner(ATone: TPluginUiTone;
  const AText: string; AVisible: Boolean);
begin
  if FSyncBanner = nil then
    Exit;
  FSyncBanner.Tone := ATone;
  FSyncBanner.Text := AText;
  FSyncBanner.Visible := AVisible and (AText <> '');
  Resize;
end;

procedure TPluginManagerPanel.OnCheckUpdatesBtnClick(Sender: TObject);
begin
  if Assigned(FOnCheckUpdatesClick) then
    FOnCheckUpdatesClick(Self);
end;

function TPluginManagerPanel.GetSurfaceColor: TAlphaColor;
begin
  Result := THbTheme.Tokens.Surface;
end;

procedure TPluginManagerPanel.Bind(AManager: TDeepBasePluginManager;
  AUiHost: TPluginUiHost);
begin
  FManager := AManager;
  FUiHost := AUiHost;
  RefreshPluginList;
end;

function TPluginManagerPanel.LoadKindDisplayName(AKind: TPluginLoadKind): string;
begin
  case AKind of
    plkBuiltin:     Result := '内置插件';
    plkExternalDll: Result := '外部动态库';
    plkDataJson:    Result := '纯数据插件';
    plkExternalBpl: Result := '外部扩展包';
  else
    Result := '未知';
  end;
end;

function TPluginManagerPanel.StateDisplayName(AState: TPluginState): string;
begin
  case AState of
    psActive:    Result := '运行中';
    psUnloaded:  Result := '已停用';
    psError:     Result := '异常';
    psLoading:   Result := '加载中';
    psUnloading: Result := '卸载中';
  else
    Result := '已加载';
  end;
end;

procedure TPluginManagerPanel.RefreshPluginList;
var
  LPrevId: TGUID;
  I, LNewIdx: Integer;
begin
  LPrevId := TGUID.Empty;
  if (FSelectedIndex >= 0) and (FSelectedIndex <= High(FPlugins)) then
    LPrevId := FPlugins[FSelectedIndex].Info.ID;

  if FManager <> nil then
    FPlugins := FManager.GetAllPlugins
  else
    SetLength(FPlugins, 0);

  FListBox.Items.BeginUpdate;
  try
    FListBox.Items.Clear;
    LNewIdx := -1;
    for I := 0 to High(FPlugins) do
    begin
      FListBox.Items.Add(FPlugins[I].Info.Name);
      if (LPrevId <> TGUID.Empty) and (FPlugins[I].Info.ID = LPrevId) then
        LNewIdx := I;
    end;
    if (LNewIdx < 0) and (Length(FPlugins) > 0) then
      LNewIdx := 0;
    FSelectedIndex := LNewIdx;
    FListBox.ItemIndex := FSelectedIndex;
  finally
    FListBox.Items.EndUpdate;
  end;
  RenderSelectedDetails;
end;

procedure TPluginManagerPanel.OnListClick(Sender: TObject);
begin
  FSelectedIndex := FListBox.ItemIndex;
  RenderSelectedDetails;
end;

procedure TPluginManagerPanel.OnListDrawItem(Control: TWinControl; Index: Integer;
  Rect: TRect; State: TOwnerDrawState);
var
  LTokens: THbTokens;
  LDesc: TPluginDescriptor;
  LBg: TColor;
begin
  if (Index < 0) or (Index > High(FPlugins)) then
    Exit;
  LTokens := THbTheme.Tokens;
  LDesc := FPlugins[Index];
  if odSelected in State then
    LBg := AlphaColorToColor(BlendAlphaColor(LTokens.Primary, LTokens.SurfaceAlt, 0.22))
  else
    LBg := AlphaColorToColor(LTokens.SurfaceAlt);

  FListBox.Canvas.Brush.Color := LBg;
  FListBox.Canvas.FillRect(Rect);
  FListBox.Canvas.Font.Name := LTokens.FontFamily;
  FListBox.Canvas.Font.Size := 10;
  FListBox.Canvas.Font.Style := [fsBold];
  FListBox.Canvas.Font.Color := AlphaColorToColor(LTokens.Ink);
  FListBox.Canvas.TextOut(Rect.Left + 8, Rect.Top + 6, LDesc.Info.Name);

  FListBox.Canvas.Font.Size := 8;
  FListBox.Canvas.Font.Style := [];
  FListBox.Canvas.Font.Color := AlphaColorToColor(LTokens.InkMuted);
  FListBox.Canvas.TextOut(Rect.Left + 8, Rect.Top + 26,
    Format('%s · %s', [LoadKindDisplayName(LDesc.LoadKind), StateDisplayName(LDesc.State)]));
end;

procedure TPluginManagerPanel.RenderSelectedDetails;
var
  LTokens: THbTokens;
  LDesc: TPluginDescriptor;
  LMeta: TPluginUiMetaSnapshot;
  LY, LW, I: Integer;
  LCtrl: TControl;
  LLbl: TLabel;
  LEdt: THbEdit;
  LVal: string;
begin
  for I := FSettingControls.Count - 1 downto 0 do
  begin
    LCtrl := FSettingControls[I];
    FSettingControls.Delete(I);
    LCtrl.Free;
  end;

  if (FSelectedIndex < 0) or (FSelectedIndex > High(FPlugins)) then
  begin
    FLblTitle.Caption := '暂无已注册插件';
    FLblMeta.Caption := '';
    FLblDesc.Caption := '';
    FToggleEnable.Visible := False;
    FBtnReload.Visible := False;
    FBtnRun.Visible := False;
    FLblError.Visible := False;
    Exit;
  end;

  FUpdatingUi := True;
  try
    LTokens := THbTheme.Tokens;
    LDesc := FPlugins[FSelectedIndex];
    LW := Max(220, FDetailScroll.ClientWidth - 20);
    LY := 8;

    FLblTitle.SetBounds(8, LY, LW, 24);
    FLblTitle.Caption := Format('%s  v%s', [LDesc.Info.Name, LDesc.Info.Version]);
    Inc(LY, 28);

    FLblMeta.SetBounds(8, LY, LW, 18);
    FLblMeta.Caption := Format('形态：%s   状态：%s   作者：%s',
      [LoadKindDisplayName(LDesc.LoadKind), StateDisplayName(LDesc.State), LDesc.Info.Author]);
    Inc(LY, 22);

    FLblDesc.SetBounds(8, LY, LW, 36);
    FLblDesc.Caption := LDesc.Info.Description;
    Inc(LY, Max(28, FLblDesc.Height + 8));

    FToggleEnable.Visible := True;
    FToggleEnable.Checked := LDesc.State = psActive;
    FToggleEnable.SetBounds(8, LY, 92, 28);

    FBtnReload.Visible := LDesc.LoadKind in [plkExternalDll, plkDataJson];
    FBtnReload.SetBounds(112, LY, 84, 28);

    LMeta := Default(TPluginUiMetaSnapshot);
    if FManager <> nil then
      FManager.GetPluginUiMeta(LDesc.Info.ID, LMeta);

    FBtnRun.Visible := (FUiHost <> nil) and (LDesc.State = psActive) and (Length(LMeta.Commands) > 0);
    FBtnRun.SetBounds(206, LY, 96, 28);
    Inc(LY, 40);

    if LDesc.LastError <> '' then
    begin
      FLblError.SetBounds(8, LY, LW, 34);
      FLblError.Text := LDesc.LastError;
      FLblError.Visible := True;
      Inc(LY, 42);
    end
    else
      FLblError.Visible := False;

    // Render plugin-declared command hotkeys
    if Length(LMeta.Commands) > 0 then
    begin
      LLbl := TLabel.Create(Self);
      LLbl.Parent := FDetailScroll;
      LLbl.StyleElements := [];
      LLbl.Transparent := True;
      LLbl.SetBounds(8, LY, LW, 20);
      LLbl.Font.Name := LTokens.FontFamily;
      LLbl.Font.Style := [fsBold];
      LLbl.Font.Color := AlphaColorToColor(LTokens.Ink);
      LLbl.Caption := '插件命令与快捷键';
      FSettingControls.Add(LLbl);
      Inc(LY, 24);

      for I := 0 to High(LMeta.Commands) do
      begin
        LLbl := TLabel.Create(Self);
        LLbl.Parent := FDetailScroll;
        LLbl.StyleElements := [];
        LLbl.Transparent := True;
        LLbl.SetBounds(8, LY + 6, 150, 20);
        LLbl.Font.Name := LTokens.FontFamily;
        LLbl.Font.Color := AlphaColorToColor(LTokens.InkMuted);
        LLbl.Caption := LMeta.Commands[I].Title;
        FSettingControls.Add(LLbl);

        LEdt := THbEdit.Create(Self);
        LEdt.Parent := FDetailScroll;
        LEdt.SetBounds(164, LY, Max(120, LW - 164), 30);
        LVal := LMeta.Commands[I].DefaultHotkey;
        if Assigned(FOnReadSetting) then
          LVal := FOnReadSetting(LDesc.Info.ID, 'hotkey.' + LMeta.Commands[I].Id, LVal);
        LEdt.Text := LVal;
        LEdt.PlaceholderText := '如 Ctrl+Alt+W';
        LEdt.Hint := LMeta.Commands[I].Id;
        LEdt.OnExit := OnHotkeyEditExit;
        FSettingControls.Add(LEdt);
        Inc(LY, 38);
      end;
    end;

    // Render plugin-declared settings fields
    if Length(LMeta.Settings) > 0 then
    begin
      Inc(LY, 6);
      LLbl := TLabel.Create(Self);
      LLbl.Parent := FDetailScroll;
      LLbl.StyleElements := [];
      LLbl.Transparent := True;
      LLbl.SetBounds(8, LY, LW, 20);
      LLbl.Font.Name := LTokens.FontFamily;
      LLbl.Font.Style := [fsBold];
      LLbl.Font.Color := AlphaColorToColor(LTokens.Ink);
      LLbl.Caption := '插件参数设置';
      FSettingControls.Add(LLbl);
      Inc(LY, 24);

      for I := 0 to High(LMeta.Settings) do
      begin
        LLbl := TLabel.Create(Self);
        LLbl.Parent := FDetailScroll;
        LLbl.StyleElements := [];
        LLbl.Transparent := True;
        LLbl.SetBounds(8, LY + 6, 150, 20);
        LLbl.Font.Name := LTokens.FontFamily;
        LLbl.Font.Color := AlphaColorToColor(LTokens.InkMuted);
        LLbl.Caption := LMeta.Settings[I].LabelText;
        FSettingControls.Add(LLbl);

        LEdt := THbEdit.Create(Self);
        LEdt.Parent := FDetailScroll;
        LEdt.SetBounds(164, LY, Max(120, LW - 164), 30);
        LVal := LMeta.Settings[I].DefaultValue;
        if Assigned(FOnReadSetting) then
          LVal := FOnReadSetting(LDesc.Info.ID, LMeta.Settings[I].Key, LVal);
        LEdt.Text := LVal;
        LEdt.Hint := LMeta.Settings[I].Key;
        LEdt.OnExit := OnSettingEditExit;
        FSettingControls.Add(LEdt);
        Inc(LY, 38);
      end;
    end;
  finally
    FUpdatingUi := False;
  end;
end;

procedure TPluginManagerPanel.OnToggleChanged(Sender: TObject);
var
  LId: TGUID;
  LEnabled: Boolean;
begin
  if FUpdatingUi or (FManager = nil) or (FSelectedIndex < 0) or (FSelectedIndex > High(FPlugins)) then
    Exit;
  LId := FPlugins[FSelectedIndex].Info.ID;
  LEnabled := FToggleEnable.Checked;
  if LEnabled then
    FManager.EnablePlugin(LId)
  else
    FManager.DisablePlugin(LId);
  if Assigned(FOnPluginToggled) then
    FOnPluginToggled(LId, LEnabled);
  RefreshPluginList;
end;

procedure TPluginManagerPanel.OnReloadClick(Sender: TObject);
var
  LDesc: TPluginDescriptor;
begin
  if (FManager = nil) or (FSelectedIndex < 0) or (FSelectedIndex > High(FPlugins)) then
    Exit;
  LDesc := FPlugins[FSelectedIndex];
  if LDesc.LoadKind = plkExternalDll then
    FManager.ReloadDllPlugin(LDesc.Info.ID)
  else if LDesc.LoadKind = plkDataJson then
    FManager.ReloadDataJsonPlugin(LDesc.Info.ID);
  RefreshPluginList;
end;

procedure TPluginManagerPanel.OnRunCommandClick(Sender: TObject);
var
  LDesc: TPluginDescriptor;
  LMeta: TPluginUiMetaSnapshot;
begin
  if (FManager = nil) or (FUiHost = nil) or (FSelectedIndex < 0) or (FSelectedIndex > High(FPlugins)) then
    Exit;
  LDesc := FPlugins[FSelectedIndex];
  if FManager.GetPluginUiMeta(LDesc.Info.ID, LMeta) and (Length(LMeta.Commands) > 0) then
    FUiHost.RunPluginCommand(LDesc.Info.ID, LMeta.Commands[0].Id);
end;

procedure TPluginManagerPanel.OnSettingEditExit(Sender: TObject);
var
  LEdt: THbEdit;
begin
  if FUpdatingUi or (not Assigned(FOnWriteSetting)) or
     (FSelectedIndex < 0) or (FSelectedIndex > High(FPlugins)) then
    Exit;
  if Sender is THbEdit then
  begin
    LEdt := THbEdit(Sender);
    FOnWriteSetting(FPlugins[FSelectedIndex].Info.ID, LEdt.Hint, LEdt.Text);
  end;
end;

procedure TPluginManagerPanel.OnHotkeyEditExit(Sender: TObject);
var
  LEdt: THbEdit;
begin
  if FUpdatingUi or (FSelectedIndex < 0) or (FSelectedIndex > High(FPlugins)) then
    Exit;
  if Sender is THbEdit then
  begin
    LEdt := THbEdit(Sender);
    if Assigned(FOnWriteSetting) then
      FOnWriteSetting(FPlugins[FSelectedIndex].Info.ID, 'hotkey.' + LEdt.Hint, Trim(LEdt.Text));
    if Assigned(FOnHotkeyChanged) then
      FOnHotkeyChanged(FPlugins[FSelectedIndex].Info.ID, LEdt.Hint, Trim(LEdt.Text));
  end;
end;

end.
