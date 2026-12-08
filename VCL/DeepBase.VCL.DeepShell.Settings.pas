unit DeepBase.VCL.DeepShell.Settings;

interface

uses
  System.SysUtils,
  System.Classes,
  System.SyncObjs,
  System.Generics.Collections,
  System.Generics.Defaults,
  Vcl.Controls,
  Vcl.Forms,
  Vcl.StdCtrls,
  Vcl.ExtCtrls,
  DeepBase.VCL.DeepShell.Intf;

type
  TShellInMemorySettingsStore = class(TInterfacedObject, IShellSettingsStore)
  private
    FLock: TCriticalSection;
    FValues: TDictionary<string, string>;
  public
    constructor Create;
    destructor Destroy; override;
    function ReadString(const AKey, ADefault: string): string;
    procedure WriteString(const AKey, AValue: string);
    function ReadBool(const AKey: string; ADefault: Boolean): Boolean;
    procedure WriteBool(const AKey: string; AValue: Boolean);
    function ReadInteger(const AKey: string; ADefault: Integer): Integer;
    procedure WriteInteger(const AKey: string; AValue: Integer);
    procedure RemoveKey(const AKey: string);
  end;

  TDeepShellSettingsForm = class(TForm)
  private
    FProviders: TList<ISettingsPageProvider>;
    FLocalization: IShellLocalizationService;
    FCommands: IShellCommandManager;
    FResetAction: TFunc<ISettingsPageProvider, Boolean>;
    FHost: TPanel;
    FButtons: TPanel;
    /// 创建成功的页面，键为 PageId。创建失败的页面不进来（见 FErrorLabel）
    FPages: TDictionary<string, TControl>;
    /// 最近一次创建失败的提示标签：只提示不缓存，再次点开该页会重试 CreatePage
    FErrorLabel: TLabel;
    // 页列表行号 -> Provider 序号；分组标题行为 -1。唯一真相源，列表项不再携带对象数据
    FItemProviders: TList<Integer>;
    function L(const AKey, ADefault: string): string;
    function ProviderAt(AItem: Integer): Integer;
    procedure CreateLayout;
    procedure RebuildList;
    procedure ShowProvider(AIndex: Integer);
    procedure DoOK(Sender: TObject);
    procedure DoApply(Sender: TObject);
    /// 对所有创建成功的页面逐个 Apply（单个失败只汇报，不中断其余页面）
    procedure ApplyCreatedPages;
    procedure DoCancel(Sender: TObject);
    procedure DoDefaults(Sender: TObject);
    procedure DoListClick(Sender: TObject);
  public
    constructor CreateNew(AOwner: TComponent; Dummy: Integer = 0); override;
    destructor Destroy; override;
    procedure SetProviders(const AProviders: TArray<ISettingsPageProvider>);
    procedure SetLocalization(const ALocalization: IShellLocalizationService);
    procedure SetCommands(const ACommands: IShellCommandManager);
    procedure SetResetAction(const AAction: TFunc<ISettingsPageProvider, Boolean>);
    function Run: Boolean;
  protected
    // 供回归测试以子类探针读取/点击（私有字段跨单元不可达），不构成宿主 API
    FList: TListBox;
    FBtnDefaults: TButton;
    FBtnApply: TButton;
    FBtnOK: TButton;
    FBtnCancel: TButton;
    FCurrent: TControl;
  end;

implementation

uses
  Vcl.Dialogs;

constructor TShellInMemorySettingsStore.Create;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FValues := TDictionary<string, string>.Create;
end;

destructor TShellInMemorySettingsStore.Destroy;
begin
  FreeAndNil(FValues);
  FreeAndNil(FLock);
  inherited;
end;

function TShellInMemorySettingsStore.ReadString(const AKey, ADefault: string): string;
begin
  FLock.Enter;
  try
    if not FValues.TryGetValue(AKey, Result) then
      Result := ADefault;
  finally
    FLock.Leave;
  end;
end;

procedure TShellInMemorySettingsStore.WriteString(const AKey, AValue: string);
begin
  if AKey = '' then Exit;
  FLock.Enter;
  try
    FValues.AddOrSetValue(AKey, AValue);
  finally
    FLock.Leave;
  end;
end;

function TShellInMemorySettingsStore.ReadBool(const AKey: string; ADefault: Boolean): Boolean;
var
  LRaw: string;
begin
  LRaw := ReadString(AKey, '');
  if LRaw = '' then Exit(ADefault);
  Result := SameText(LRaw, 'true') or (LRaw = '1');
end;

procedure TShellInMemorySettingsStore.WriteBool(const AKey: string; AValue: Boolean);
begin
  WriteString(AKey, if AValue then 'true' else 'false');
end;

function TShellInMemorySettingsStore.ReadInteger(const AKey: string; ADefault: Integer): Integer;
var
  LRaw: string;
begin
  LRaw := ReadString(AKey, '');
  if LRaw = '' then Exit(ADefault);
  if not TryStrToInt(LRaw, Result) then
    Result := ADefault;
end;

procedure TShellInMemorySettingsStore.WriteInteger(const AKey: string; AValue: Integer);
begin
  WriteString(AKey, IntToStr(AValue));
end;

procedure TShellInMemorySettingsStore.RemoveKey(const AKey: string);
begin
  FLock.Enter;
  try
    FValues.Remove(AKey);
  finally
    FLock.Leave;
  end;
end;

constructor TDeepShellSettingsForm.CreateNew(AOwner: TComponent; Dummy: Integer);
begin
  inherited CreateNew(AOwner, Dummy);
  // Caption assigned in SetLocalization; falls back to default via L() if no service.
  Caption := L('shell.settings.title', 'Settings');
  Width := 720;
  Height := 480;
  Position := poOwnerFormCenter;
  BorderStyle := bsSizeable;
  FProviders := TList<ISettingsPageProvider>.Create;
  FPages := TDictionary<string, TControl>.Create;
  FItemProviders := TList<Integer>.Create;
  CreateLayout;
end;

destructor TDeepShellSettingsForm.Destroy;
begin
  FCurrent := nil;
  FLocalization := nil;
  FCommands := nil;
  FResetAction := nil;
  FreeAndNil(FPages);
  FreeAndNil(FProviders);
  FreeAndNil(FItemProviders);
  inherited;
end;

function TDeepShellSettingsForm.L(const AKey, ADefault: string): string;
begin
  if FLocalization <> nil then
    Result := FLocalization.Text(AKey, ADefault)
  else
    Result := ADefault;
end;

procedure TDeepShellSettingsForm.SetLocalization(const ALocalization: IShellLocalizationService);
begin
  FLocalization := ALocalization;
  Caption := L('shell.settings.title', 'Settings');
  if FBtnOK <> nil then FBtnOK.Caption := L('shell.btn.ok', 'OK');
  if FBtnApply <> nil then FBtnApply.Caption := L('shell.btn.apply', 'Apply');
  if FBtnCancel <> nil then FBtnCancel.Caption := L('shell.btn.cancel', 'Cancel');
  if FBtnDefaults <> nil then FBtnDefaults.Caption := L('shell.btn.restoreDefaults', 'Restore Defaults');
end;

procedure TDeepShellSettingsForm.SetCommands(const ACommands: IShellCommandManager);
begin
  FCommands := ACommands;
end;

procedure TDeepShellSettingsForm.SetResetAction(const AAction: TFunc<ISettingsPageProvider, Boolean>);
begin
  FResetAction := AAction;
end;

procedure TDeepShellSettingsForm.CreateLayout;
begin
  FList := TListBox.Create(Self);
  FList.Parent := Self;
  FList.Align := alLeft;
  FList.Width := 200;
  FList.OnClick := DoListClick;

  FButtons := TPanel.Create(Self);
  FButtons.Parent := Self;
  FButtons.Align := alBottom;
  FButtons.Height := 44;
  FButtons.BevelOuter := bvNone;
  FButtons.Padding.SetBounds(8, 8, 8, 8);

  FBtnDefaults := TButton.Create(Self);
  FBtnDefaults.Parent := FButtons;
  FBtnDefaults.Caption := L('shell.btn.restoreDefaults', 'Restore Defaults');
  FBtnDefaults.Width := 120;
  FBtnDefaults.Align := alLeft;
  FBtnDefaults.OnClick := DoDefaults;

  FBtnCancel := TButton.Create(Self);
  FBtnCancel.Parent := FButtons;
  FBtnCancel.Caption := L('shell.btn.cancel', 'Cancel');
  FBtnCancel.Width := 88;
  FBtnCancel.Align := alRight;
  FBtnCancel.OnClick := DoCancel;
  FBtnCancel.Cancel := True;

  FBtnApply := TButton.Create(Self);
  FBtnApply.Parent := FButtons;
  FBtnApply.Caption := L('shell.btn.apply', 'Apply');
  FBtnApply.Width := 88;
  FBtnApply.Align := alRight;
  FBtnApply.OnClick := DoApply;

  FBtnOK := TButton.Create(Self);
  FBtnOK.Parent := FButtons;
  FBtnOK.Caption := L('shell.btn.ok', 'OK');
  FBtnOK.Width := 88;
  FBtnOK.Align := alRight;
  FBtnOK.OnClick := DoOK;
  FBtnOK.Default := True;

  FHost := TPanel.Create(Self);
  FHost.Parent := Self;
  FHost.Align := alClient;
  FHost.BevelOuter := bvNone;
  FHost.Padding.SetBounds(8, 8, 8, 8);
end;

procedure TDeepShellSettingsForm.SetProviders(const AProviders: TArray<ISettingsPageProvider>);
var
  I: Integer;
  LFirst: Integer;
begin
  FProviders.Clear;
  for I := 0 to High(AProviders) do
    if AProviders[I] <> nil then
      FProviders.Add(AProviders[I]);
  RebuildList;
  LFirst := -1;
  for I := 0 to FList.Items.Count - 1 do
    if ProviderAt(I) >= 0 then
    begin
      LFirst := I;
      Break;
    end;
  if LFirst >= 0 then
  begin
    FList.ItemIndex := LFirst;
    ShowProvider(ProviderAt(LFirst));
  end;
end;

function TDeepShellSettingsForm.ProviderAt(AItem: Integer): Integer;
begin
  if (AItem >= 0) and (AItem < FItemProviders.Count) then
    Result := FItemProviders[AItem]
  else
    Result := -1;
end;

procedure TDeepShellSettingsForm.RebuildList;
var
  I: Integer;
  LGroup, LPrevGroup: string;
  LSorted: TList<Integer>;
begin
  FItemProviders.Clear;

  LSorted := TList<Integer>.Create;
  try
    for I := 0 to FProviders.Count - 1 do
      LSorted.Add(I);
    LSorted.Sort(TComparer<Integer>.Construct(
      function(const A, B: Integer): Integer
      var
        GA, GB: string;
      begin
        GA := FProviders[A].GroupName;
        GB := FProviders[B].GroupName;
        Result := CompareText(GA, GB);
        if Result = 0 then
          Result := CompareText(FProviders[A].Caption, FProviders[B].Caption);
      end));

    FList.Items.BeginUpdate;
    try
      FList.Items.Clear;
      LPrevGroup := '';
      for I := 0 to LSorted.Count - 1 do
      begin
        LGroup := FProviders[LSorted[I]].GroupName;
        if (LGroup <> '') and not SameText(LGroup, LPrevGroup) then
        begin
          FItemProviders.Add(-1);
          FList.Items.Add(Format('--- %s ---', [LGroup]));
          LPrevGroup := LGroup;
        end;
        FItemProviders.Add(LSorted[I]);
        FList.Items.Add('  ' + FProviders[LSorted[I]].Caption);
      end;
    finally
      FList.Items.EndUpdate;
    end;
  finally
    LSorted.Free;
  end;
end;

procedure TDeepShellSettingsForm.ShowProvider(AIndex: Integer);
var
  LProvider: ISettingsPageProvider;
  LCtl: TControl;
begin
  if (AIndex < 0) or (AIndex >= FProviders.Count) then Exit;
  LProvider := FProviders[AIndex];
  if FCurrent <> nil then
    FCurrent.Visible := False;
  FCurrent := nil;
  if not FPages.TryGetValue(LProvider.PageId, LCtl) then
  begin
    // AOwner = FHost：页面可把根控件挂到它上面，再构建需要窗口句柄的子控件（宿主面板已有窗口）。
    // 创建失败只在页面上报错：不进 FPages（因此不会被 Apply/Cancel），再次点开时重试创建。
    FreeAndNil(FErrorLabel);
    try
      LCtl := LProvider.CreatePage(FHost);
    except
      on E: Exception do
      begin
        FErrorLabel := TLabel.Create(FHost);
        FErrorLabel.Caption := Format('Failed to create settings page %s: %s',
          [LProvider.PageId, E.Message]);
        LCtl := FErrorLabel;
      end;
    end;
    if LCtl <> nil then
    begin
      LCtl.Parent := FHost;
      LCtl.Align := alClient;
      if LCtl <> FErrorLabel then
        FPages.Add(LProvider.PageId, LCtl);
    end;
  end;
  if LCtl <> nil then
  begin
    LCtl.Visible := True;
    FCurrent := LCtl;
  end;
end;

procedure TDeepShellSettingsForm.DoListClick(Sender: TObject);
begin
  if ProviderAt(FList.ItemIndex) < 0 then Exit;
  ShowProvider(ProviderAt(FList.ItemIndex));
end;

procedure TDeepShellSettingsForm.DoOK(Sender: TObject);
begin
  ApplyCreatedPages;
  ModalResult := mrOk;
end;

procedure TDeepShellSettingsForm.DoApply(Sender: TObject);
begin
  ApplyCreatedPages;
end;

procedure TDeepShellSettingsForm.ApplyCreatedPages;
var
  LProvider: ISettingsPageProvider;
begin
  // 页面是点开才创建的：从未创建成功页面的 Provider 没有任何用户改动、字段也未初始化，不能 Apply。
  for LProvider in FProviders do
    if FPages.ContainsKey(LProvider.PageId) then
    try
      LProvider.Apply;
    except
      on E: Exception do
        ShowMessage(Format('Settings page "%s" failed to apply: %s',
          [LProvider.Caption, E.Message]));
    end;
end;

procedure TDeepShellSettingsForm.DoCancel(Sender: TObject);
var
  LProvider: ISettingsPageProvider;
begin
  // 同 Apply：只回滚创建成功的页面
  for LProvider in FProviders do
    if FPages.ContainsKey(LProvider.PageId) then
    try
      LProvider.Cancel;
    except
    end;
  ModalResult := mrCancel;
end;

procedure TDeepShellSettingsForm.DoDefaults(Sender: TObject);
var
  LIdx: Integer;
  LProvider: ISettingsPageProvider;
begin
  LIdx := ProviderAt(FList.ItemIndex);
  if LIdx < 0 then Exit;
  LProvider := FProviders[LIdx];
  // The dialog's Restore Defaults button is per-page (resets only the
  // currently visible settings page). Route through FResetAction so
  // TDeepMainForm can wrap the per-page reset in a governance check (with
  // page-specific evidence) before calling provider.RestoreDefaults.
  // Falls back to direct dispatch when no action is injected (unit tests
  // or non-shell hosts).
  if Assigned(FResetAction) then
  begin
    try
      FResetAction(LProvider);
      Exit;
    except
      on E: Exception do
        ShowMessage(Format('RestoreDefaults via reset action failed: %s', [E.Message]));
    end;
  end;
  try
    LProvider.RestoreDefaults;
  except
    on E: Exception do
      ShowMessage(Format('RestoreDefaults failed for "%s": %s',
        [LProvider.Caption, E.Message]));
  end;
end;

function TDeepShellSettingsForm.Run: Boolean;
begin
  Result := ShowModal = mrOk;
end;

end.
