{ ============================================================================
  HB.UIShellGallery.MainForm - Unified Component Showcase & Acceptance Fixture
  
  Version: 1.0 (Delphi 13.1 on Win64 / VCL)
  Description: Integrated runnable UI showcase satisfying US-12 requirements:
               - THbSectionHost (US-01): Collapsible external frame hosting
               - THbPageViewHost (US-02): Tab strip with overflow & per-page view states
               - THbVirtualList (US-03): Virtual list with 3 densities & selection
               - THbSplitter (US-04): 4 DIP bar, 8 DIP hit-zone, 4.5:1 contrast focus
               - THbDisplayStateManager (US-05): Cross-process display state persistence
               - THbFloatingWindowManager (US-06): LRU 2-3 window capacity management
               - THbDataState / EmptyState (US-07): Structured state presentation
               - THbSelectionManager (US-08): Focus cursor / checked state separation
               - THbCommandRouter (US-09): Non-aliased hotkey routing
               - UI Automation (US-10): UIA providers with safe Disconnect teardown
               - THbDataGrid (US-11): Virtual data grid with AutoFit & inline edit
  ============================================================================ }

unit HB.UIShellGallery.MainForm;

interface

uses
  Winapi.Windows,
  Winapi.Messages,
  System.SysUtils,
  System.Classes,
  System.Types,
  System.UITypes,
  System.IOUtils,
  System.Math,
  System.Generics.Collections,
  Vcl.Controls,
  Vcl.Forms,
  Vcl.Graphics,
  Vcl.StdCtrls,
  Vcl.ExtCtrls,
  DeepBase.HB.Core,
  DeepBase.HB.Palettes,
  DeepBase.HB.Layout.Types,
  DeepBase.HB.State.Storage,
  DeepBase.HB.Command.Router,
  DeepBase.HB.DataState.Types,
  DeepBase.HB.Selection.Types,
  DeepBase.HB.Floating.Types,
  DeepBase.HB.VirtualList.Types,
  DeepBase.HB.Grid.Types,
  DeepBase.HB.SectionHost.Types,
  DeepBase.HB.PageControl.Types,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.Controls,
  DeepBase.VCL.HB.Cards,
  DeepBase.VCL.HB.Splitter,
  DeepBase.VCL.HB.Floating,
  DeepBase.VCL.HB.VirtualList,
  DeepBase.VCL.HB.SectionHost,
  DeepBase.VCL.HB.PageControl,
  DeepBase.VCL.HB.PageHost,
  DeepBase.VCL.HB.Grid;

type
  THbUIShellGalleryForm = class(TForm)
  private
    FTopBar: TPanel;
    FLblTheme: TLabel;
    FCmbTheme: TComboBox;
    FLblDensity: TLabel;
    FCmbDensity: TComboBox;
    FBtnSaveState: THbButton;
    FBtnLoadState: THbButton;
    FBtnResetDefaults: THbButton;
    FLblStatus: TLabel;

    FLeftPanel: TPanel;
    FMainSplitter: THbSplitter;
    FRightPanel: TPanel;

    // Left Panel Host
    FSectionHost: THbSectionHost;
    FSimulatedEditorFrame: TPanel;
    FEdtSample1: TEdit;
    FEdtSample2: TEdit;
    FChkOption1: TCheckBox;
    FCardMetrics: THbStatBig;

    // Right Panel Host
    FPageViewHost: THbPageViewHost;
    FDataGrid: THbDataGrid;
    FVirtualList: THbVirtualList;
    FFloatingPanel: TPanel;
    FFloatManager: THbFloatingWindowManager;

    // Sample Data
    FGridData: TDictionary<Int64, string>;
    FThemes: TArray<THbThemeMetadata>;

    // Infrastructure
    FStateManager: THbDisplayStateManager;
    FCommandRouter: THbCommandRouter;
    FSelectionManager: THbSelectionManager;

    procedure BuildUI;
    procedure InitThemes;
    procedure InitData;
    procedure OnThemeChange(Sender: TObject);
    procedure OnDensityChange(Sender: TObject);
    procedure OnSaveStateClick(Sender: TObject);
    procedure OnLoadStateClick(Sender: TObject);
    procedure OnResetDefaultsClick(Sender: TObject);
    procedure OnGridGetCellText(Sender: TObject; ARow, ACol: Integer; var AValue: string);
    procedure OnGridCellCommit(Sender: TObject; ARow, ACol: Integer; const AOldValue, ANewValue: string);
    procedure OnGridGetRowIdentity(Sender: TObject; ARow: Integer; var AObjectRef: string);
    procedure OnOpenFloatClick(Sender: TObject);
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    property SectionHost: THbSectionHost read FSectionHost;
    property MainSplitter: THbSplitter read FMainSplitter;
    property PageViewHost: THbPageViewHost read FPageViewHost;
    property DataGrid: THbDataGrid read FDataGrid;
    property VirtualList: THbVirtualList read FVirtualList;
    property FloatManager: THbFloatingWindowManager read FFloatManager;
    property StateManager: THbDisplayStateManager read FStateManager;
    property CommandRouter: THbCommandRouter read FCommandRouter;
    property SelectionManager: THbSelectionManager read FSelectionManager;
  end;

var
  HbUIShellGalleryForm: THbUIShellGalleryForm;

implementation

{ THbUIShellGalleryForm }

constructor THbUIShellGalleryForm.Create(AOwner: TComponent);
begin
  inherited CreateNew(AOwner);
  Caption := 'HB 视觉承载底座综合样例与验收画廊 (US-12)';
  Width := 1150;
  Height := 750;
  Position := poScreenCenter;

  RegisterBuiltInThemes;
  FGridData := TDictionary<Int64, string>.Create;

  // 1. Initialize Infrastructure
  FStateManager := THbDisplayStateManager.Create('UIShellGallery', 'User01',
    TPath.Combine(ExtractFilePath(ParamStr(0)), 'GalleryState'));
  FCommandRouter := THbCommandRouter.Create;
  FSelectionManager := THbSelectionManager.Create('GalleryScope');
  FFloatManager := THbFloatingWindowManager.Create(Self);

  BuildUI;
  InitThemes;
  InitData;
end;

destructor THbUIShellGalleryForm.Destroy;
begin
  FreeAndNil(FFloatManager);
  FreeAndNil(FSelectionManager);
  FreeAndNil(FCommandRouter);
  FreeAndNil(FStateManager);
  FreeAndNil(FGridData);
  inherited Destroy;
end;

procedure THbUIShellGalleryForm.BuildUI;
begin
  // Top Toolbar
  FTopBar := TPanel.Create(Self);
  FTopBar.Parent := Self;
  FTopBar.Align := alTop;
  FTopBar.Height := 46;
  FTopBar.BevelOuter := bvNone;

  FLblTheme := TLabel.Create(Self);
  FLblTheme.Parent := FTopBar;
  FLblTheme.Left := 16;
  FLblTheme.Top := 14;
  FLblTheme.Caption := '主题:';

  FCmbTheme := TComboBox.Create(Self);
  FCmbTheme.Parent := FTopBar;
  FCmbTheme.Left := 54;
  FCmbTheme.Top := 10;
  FCmbTheme.Width := 130;
  FCmbTheme.Style := csDropDownList;
  FCmbTheme.OnChange := OnThemeChange;

  FLblDensity := TLabel.Create(Self);
  FLblDensity.Parent := FTopBar;
  FLblDensity.Left := 200;
  FLblDensity.Top := 14;
  FLblDensity.Caption := '密度:';

  FCmbDensity := TComboBox.Create(Self);
  FCmbDensity.Parent := FTopBar;
  FCmbDensity.Left := 238;
  FCmbDensity.Top := 10;
  FCmbDensity.Width := 110;
  FCmbDensity.Style := csDropDownList;
  FCmbDensity.Items.Add('紧凑 (28 DIP)');
  FCmbDensity.Items.Add('标准 (36 DIP)');
  FCmbDensity.Items.Add('舒适 (72 DIP)');
  FCmbDensity.ItemIndex := 1;
  FCmbDensity.OnChange := OnDensityChange;

  FBtnSaveState := THbButton.Create(Self);
  FBtnSaveState.Parent := FTopBar;
  FBtnSaveState.Left := 370;
  FBtnSaveState.Top := 8;
  FBtnSaveState.Width := 110;
  FBtnSaveState.Height := 30;
  FBtnSaveState.Caption := '保存状态 (US-05)';
  FBtnSaveState.Kind := bkPrimary;
  FBtnSaveState.OnClick := OnSaveStateClick;

  FBtnLoadState := THbButton.Create(Self);
  FBtnLoadState.Parent := FTopBar;
  FBtnLoadState.Left := 490;
  FBtnLoadState.Top := 8;
  FBtnLoadState.Width := 110;
  FBtnLoadState.Height := 30;
  FBtnLoadState.Caption := '恢复状态 (US-05)';
  FBtnLoadState.Kind := bkGhost;
  FBtnLoadState.OnClick := OnLoadStateClick;

  FBtnResetDefaults := THbButton.Create(Self);
  FBtnResetDefaults.Parent := FTopBar;
  FBtnResetDefaults.Left := 610;
  FBtnResetDefaults.Top := 8;
  FBtnResetDefaults.Width := 100;
  FBtnResetDefaults.Height := 30;
  FBtnResetDefaults.Caption := '重置默认';
  FBtnResetDefaults.Kind := bkSoft;
  FBtnResetDefaults.OnClick := OnResetDefaultsClick;

  FLblStatus := TLabel.Create(Self);
  FLblStatus.Parent := FTopBar;
  FLblStatus.Left := 730;
  FLblStatus.Top := 14;
  FLblStatus.Caption := '就绪';

  // Left Panel (Section Host)
  FLeftPanel := TPanel.Create(Self);
  FLeftPanel.Parent := Self;
  FLeftPanel.Align := alLeft;
  FLeftPanel.Width := 380;
  FLeftPanel.BevelOuter := bvNone;

  FSectionHost := THbSectionHost.Create(Self);
  FSectionHost.Parent := FLeftPanel;
  FSectionHost.Align := alClient;

  // Splitter
  FMainSplitter := THbSplitter.Create(Self);
  FMainSplitter.Parent := Self;
  FMainSplitter.Left := FLeftPanel.Width;
  FMainSplitter.Align := alLeft;
  FMainSplitter.TargetControl := FLeftPanel;
  FMainSplitter.ApplyPresetIndex(0);

  // Right Panel (Page View Host)
  FRightPanel := TPanel.Create(Self);
  FRightPanel.Parent := Self;
  FRightPanel.Align := alClient;
  FRightPanel.BevelOuter := bvNone;

  FPageViewHost := THbPageViewHost.Create(Self);
  FPageViewHost.Parent := FRightPanel;
  FPageViewHost.Align := alClient;
end;

procedure THbUIShellGalleryForm.InitThemes;
var
  I: Integer;
begin
  FThemes := THbTheme.GetAvailableThemes;
  for I := 0 to Length(FThemes) - 1 do
    FCmbTheme.Items.Add(FThemes[I].Name);
  if FCmbTheme.Items.Count > 0 then
    FCmbTheme.ItemIndex := 0;
end;

procedure THbUIShellGalleryForm.InitData;
var
  I: Integer;
  LblField1, LblField2, LblFloat: TLabel;
  BtnOpenFloat: THbButton;
  Tone: THbBadgeTone;
  Shape: THbStatusShape;
begin
  // 1. Setup Section Host Content
  FSimulatedEditorFrame := TPanel.Create(Self);
  FSimulatedEditorFrame.BevelOuter := bvNone;
  FSimulatedEditorFrame.Color := clWhite;

  LblField1 := TLabel.Create(FSimulatedEditorFrame);
  LblField1.Parent := FSimulatedEditorFrame;
  LblField1.Left := 16;
  LblField1.Top := 12;
  LblField1.Caption := '判读项目名称:';

  FEdtSample1 := TEdit.Create(FSimulatedEditorFrame);
  FEdtSample1.Parent := FSimulatedEditorFrame;
  FEdtSample1.Left := 16;
  FEdtSample1.Top := 32;
  FEdtSample1.Width := 320;
  FEdtSample1.Text := 'AXIS-006 视觉判读样本';

  LblField2 := TLabel.Create(FSimulatedEditorFrame);
  LblField2.Parent := FSimulatedEditorFrame;
  LblField2.Left := 16;
  LblField2.Top := 64;
  LblField2.Caption := '目标标识符:';

  FEdtSample2 := TEdit.Create(FSimulatedEditorFrame);
  FEdtSample2.Parent := FSimulatedEditorFrame;
  FEdtSample2.Left := 16;
  FEdtSample2.Top := 84;
  FEdtSample2.Width := 320;
  FEdtSample2.Text := 'HB_TOKEN_77284';

  FChkOption1 := TCheckBox.Create(FSimulatedEditorFrame);
  FChkOption1.Parent := FSimulatedEditorFrame;
  FChkOption1.Left := 16;
  FChkOption1.Top := 118;
  FChkOption1.Width := 200;
  FChkOption1.Caption := '启用自适应高灵敏度识别';
  FChkOption1.Checked := True;

  FCardMetrics := THbStatBig.Create(Self);
  FCardMetrics.Caption := '判读引擎指标';
  FCardMetrics.Value := '99.8%';
  FCardMetrics.TrendText := '端侧推理延迟 p95 <= 12.4ms';

  FSectionHost.AddSection('sec_editor', 'AXIS 目标编辑 (US-01)', 28, 150);
  FSectionHost.AttachContent('sec_editor', FSimulatedEditorFrame, soCallerOwned);

  FSectionHost.AddSection('sec_metrics', '监控指标 (US-01)', 28, 110);
  FSectionHost.AttachContent('sec_metrics', FCardMetrics, soCallerOwned);

  FSectionHost.AddSection('sec_summary', '统计汇总 (US-01)', 28, 90);

  // 2. Setup Page 1: DataGrid (US-11)
  FDataGrid := THbDataGrid.Create(Self);
  FDataGrid.RowCount := 50;
  FDataGrid.AddColumn('id', '编号', 80, gctText, taLeftJustify, 0.6, True);
  FDataGrid.AddColumn('name', '判读对象名称', 180, gctText, taLeftJustify, 1.8, False);
  FDataGrid.AddColumn('active', '激活状态', 100, gctToggleSwitch, taCenter, 0.8, False);
  FDataGrid.AddColumn('confidence', '可信度评分', 110, gctFloat, taRightJustify, 0.8, True);
  FDataGrid.OnGetCellText := OnGridGetCellText;
  FDataGrid.OnCellCommit := OnGridCellCommit;
  FDataGrid.SelectionManager := FSelectionManager;
  FDataGrid.OnGetRowIdentity := OnGridGetRowIdentity;
  FDataGrid.RowScopeRef := 'gallery';
  FDataGrid.RowDataSourceRef := 'hb_targets';
  FDataGrid.CommandRouter := FCommandRouter;

  // Prefill some sample grid data
  for I := 0 to 49 do
  begin
    FGridData.AddOrSetValue((Int64(I) shl 32) or 0, Format('HB-%.4d', [I + 1]));
    FGridData.AddOrSetValue((Int64(I) shl 32) or 1, Format('视觉目标检测单元 #%d', [I + 1]));
    FGridData.AddOrSetValue((Int64(I) shl 32) or 2, BoolToStr(I mod 3 <> 0, True));
    FGridData.AddOrSetValue((Int64(I) shl 32) or 3, Format('%.2f', [0.85 + (I mod 15) * 0.01]));
  end;

  FPageViewHost.AddPage('tab_grid', '数据表格 (US-11)', FDataGrid, poCallerOwned);
  FDataGrid.AutoFitColumns(True);

  // 3. Setup Page 2: VirtualList (US-03)
  FVirtualList := THbVirtualList.Create(Self);
  FVirtualList.Density := ldStandard;
  FVirtualList.SelectionManager := FSelectionManager;

  for I := 1 to 100 do
  begin
    Tone := btBrand;
    Shape := ssCircle;
    if I mod 5 = 0 then
    begin
      Tone := btSuccess;
      Shape := ssSquare;
    end
    else if I mod 7 = 0 then
    begin
      Tone := btWarning;
      Shape := ssTriangle;
    end;

    FVirtualList.AddItem(
      Format('ITEM_%.3d', [I]),
      'group_a',
      '核心监控组',
      Format('队列判读任务 #%.3d', [I]),
      Format('模型输入源: CAM-STREAM-%.2d', [I mod 8 + 1]),
      '处理就绪 · 待确认',
      Tone,
      '正常',
      ['HB', 'Win64', 'VCL'],
      Shape
    );
  end;

  FPageViewHost.AddPage('tab_list', '通用列表 (US-03)', FVirtualList, poCallerOwned);

  // 4. Setup Page 3: Floating Window Host (US-06)
  FFloatingPanel := TPanel.Create(Self);
  FFloatingPanel.BevelOuter := bvNone;

  LblFloat := TLabel.Create(FFloatingPanel);
  LblFloat.Parent := FFloatingPanel;
  LblFloat.Left := 24;
  LblFloat.Top := 24;
  LblFloat.Caption := '浮窗管理演示 (US-06 · 容量2-3与LRU淘汰):';

  BtnOpenFloat := THbButton.Create(FFloatingPanel);
  BtnOpenFloat.Parent := FFloatingPanel;
  BtnOpenFloat.Left := 24;
  BtnOpenFloat.Top := 56;
  BtnOpenFloat.Width := 160;
  BtnOpenFloat.Height := 34;
  BtnOpenFloat.Caption := '打开新浮窗 (LRU)';
  BtnOpenFloat.Kind := bkPrimary;
  BtnOpenFloat.OnClick := OnOpenFloatClick;

  FPageViewHost.AddPage('tab_floating', '浮窗管理 (US-06)', FFloatingPanel, poCallerOwned);

  // Additional pages to demonstrate Tab overflow (US-02)
  FPageViewHost.AddPage('tab_review', '历史审阅', nil, poCallerOwned);
  FPageViewHost.AddPage('tab_settings', '配置中心', nil, poCallerOwned);
  FPageViewHost.AddPage('tab_logs', '审计日志', nil, poCallerOwned);

  FPageViewHost.SelectPage('tab_grid');
end;

procedure THbUIShellGalleryForm.OnThemeChange(Sender: TObject);
begin
  if (FCmbTheme.ItemIndex >= 0) and (FCmbTheme.ItemIndex < Length(FThemes)) then
    THbTheme.ApplyTheme(FThemes[FCmbTheme.ItemIndex].Id);
  Invalidate;
end;

procedure THbUIShellGalleryForm.OnDensityChange(Sender: TObject);
begin
  case FCmbDensity.ItemIndex of
    0: FVirtualList.Density := ldCompact;
    1: FVirtualList.Density := ldStandard;
    2: FVirtualList.Density := ldComfort;
  end;
end;

procedure THbUIShellGalleryForm.OnSaveStateClick(Sender: TObject);
begin
  FSectionHost.SaveStateToManager(FStateManager, 'Gallery_SectionHost');
  FPageViewHost.SaveStateToManager(FStateManager, 'Gallery_PageViewHost');
  FDataGrid.SaveStateToManager(FStateManager, 'Gallery_DataGrid');
  FVirtualList.SaveStateToManager(FStateManager, 'Gallery_VirtualList');
  if FStateManager.Flush then
    FLblStatus.Caption := '状态已成功持久化落盘 (US-05)'
  else
    FLblStatus.Caption := '保存失败: Flush rejected';
end;

procedure THbUIShellGalleryForm.OnLoadStateClick(Sender: TObject);
begin
  FStateManager.ReloadFromDisk;
  FSectionHost.LoadStateFromManager(FStateManager, 'Gallery_SectionHost');
  FPageViewHost.LoadStateFromManager(FStateManager, 'Gallery_PageViewHost');
  FDataGrid.LoadStateFromManager(FStateManager, 'Gallery_DataGrid');
  FVirtualList.LoadStateFromManager(FStateManager, 'Gallery_VirtualList');
  FLblStatus.Caption := '状态已从磁盘恢复并重放应用 (US-05)';
end;

procedure THbUIShellGalleryForm.OnResetDefaultsClick(Sender: TObject);
begin
  FStateManager.ResetAllDefaults;
  FLblStatus.Caption := '状态已重置为默认值 (US-05)';
end;

procedure THbUIShellGalleryForm.OnGridGetCellText(Sender: TObject; ARow, ACol: Integer; var AValue: string);
var
  Key: Int64;
begin
  Key := (Int64(ARow) shl 32) or Cardinal(ACol);
  if not FGridData.TryGetValue(Key, AValue) then
    AValue := '';
end;

// 行身份取自数据属主 id 列的真实业务编号；无 id 的行返回空身份，不可选中，禁止用行号伪造身份
procedure THbUIShellGalleryForm.OnGridGetRowIdentity(Sender: TObject; ARow: Integer; var AObjectRef: string);
begin
  AObjectRef := '';
  FGridData.TryGetValue((Int64(ARow) shl 32) or 0, AObjectRef);
end;

procedure THbUIShellGalleryForm.OnGridCellCommit(Sender: TObject; ARow, ACol: Integer; const AOldValue, ANewValue: string);
var
  Key: Int64;
begin
  Key := (Int64(ARow) shl 32) or Cardinal(ACol);
  FGridData.AddOrSetValue(Key, ANewValue);
end;

procedure THbUIShellGalleryForm.OnOpenFloatClick(Sender: TObject);
var
  Form: THbFloatingForm;
  Key: THbFloatingScopeKey;
begin
  Key := THbFloatingScopeKey.Create('Gallery', 'acc1', 'ds1', 'target_' + TGuid.NewGuid.ToString);
  Form := FFloatManager.OpenOrShow(Key, '浮窗 ' + Copy(Key.ObjectId, 1, 8));
  Form.Show;
end;

end.
