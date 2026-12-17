{ ============================================================================
  Test.DeepBase.HB.WorkspacePreset - Unit Tests for WP5 (Presets/Float/Grid)

  License: Apache-2.0
  Version: 1.0 (Delphi 13.1 on Win64)
  ============================================================================ }

unit Test.DeepBase.HB.WorkspacePreset;

interface

uses
  DUnitX.TestFramework,
  System.SysUtils,
  System.Classes,
  System.Types,
  Winapi.GDIPOBJ,
  Vcl.Forms,
  Vcl.Controls,
  Vcl.ExtCtrls,
  Vcl.StdCtrls,
  DeepBase.HB.Core,
  DeepBase.HB.Dock.Types,
  DeepBase.HB.Grid.Types,
  DeepBase.HB.PageControl.Types,
  DeepBase.HB.WorkspacePreset.Types,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.Dock,
  DeepBase.VCL.HB.PageControl,
  DeepBase.VCL.HB.PageHost,
  DeepBase.VCL.HB.Grid,
  DeepBase.VCL.HB.WorkspacePreset;

type
  [TestFixture]
  TTestHbWorkspacePreset = class
  private
    FDrawCellCalls: Integer;
    FLastDrawCtx: THbDrawCellContext;
    FForceHandled: Boolean;
    FPopOutTabId: string;
    procedure HandleDrawCell(Sender: TObject; AGraphics: TGPGraphics;
      const ACtx: THbDrawCellContext; var AHandled: Boolean);
    procedure HandleGetCellText(Sender: TObject; ARow, ACol: Integer; var AValue: string);
    procedure HandleTabPopOut(Sender: TObject; ATabIndex: Integer; const ATabId: string;
      const AScreenPt: TPoint);
  public
    [Setup]
    procedure Setup;

    [Test]
    procedure Test_Preset_VisibilityWhitelistAndDensitySync;

    [Test]
    procedure Test_Preset_UserOverrideJsonRoundtripAndReset;

    [Test]
    procedure Test_Preset_InvalidOverrideJsonRejectedSafely;

    [Test]
    procedure Test_TabFloatBridge_TabToDockAndBack_ZeroDestroyZeroStateLoss;

    [Test]
    procedure Test_PageControl_PopOutButtonRectAndCallback;

    [Test]
    procedure Test_DataGrid_OnDrawCell_HandledTrueAndFalsePaths;
  end;

implementation

procedure TTestHbWorkspacePreset.Setup;
begin
  FDrawCellCalls := 0;
  FForceHandled := False;
  FPopOutTabId := '';
end;

procedure TTestHbWorkspacePreset.HandleDrawCell(Sender: TObject; AGraphics: TGPGraphics;
  const ACtx: THbDrawCellContext; var AHandled: Boolean);
begin
  Inc(FDrawCellCalls);
  FLastDrawCtx := ACtx;
  AHandled := FForceHandled;
end;

procedure TTestHbWorkspacePreset.HandleGetCellText(Sender: TObject; ARow, ACol: Integer;
  var AValue: string);
begin
  AValue := Format('R%dC%d', [ARow, ACol]);
end;

procedure TTestHbWorkspacePreset.HandleTabPopOut(Sender: TObject; ATabIndex: Integer;
  const ATabId: string; const AScreenPt: TPoint);
begin
  FPopOutTabId := ATabId;
end;

procedure TTestHbWorkspacePreset.Test_Preset_VisibilityWhitelistAndDensitySync;
var
  LForm: TCustomForm;
  LSite: THbDockSite;
  P1, P2, P3: THbDockPanel;
  LMgr: THbWorkspacePresetManager;
begin
  LForm := TForm.CreateNew(nil);
  try
    LSite := THbDockSite.Create(LForm);
    LSite.Parent := LForm;
    P1 := THbDockPanel.Create(LForm); P1.InstanceId := 'nav'; P1.Title := '导航';
    P2 := THbDockPanel.Create(LForm); P2.InstanceId := 'editor'; P2.Title := '编辑';
    P3 := THbDockPanel.Create(LForm); P3.InstanceId := 'inspector'; P3.Title := '检查器';
    LSite.DockPanel(P1, dpLeft);
    LSite.DockPanel(P2, dpCenterTab);
    LSite.DockPanel(P3, dpRight);

    LMgr := THbWorkspacePresetManager.Create(LForm);
    LMgr.DockSite := LSite;
    LMgr.RegisterPreset(THbWorkspacePreset.Create('focus', '专注模式', ['editor'], '', hdCompact, True));
    LMgr.RegisterPreset(THbWorkspacePreset.Create('pro', '专家模式', ['nav', 'editor', 'inspector'], '', hdComfortable, False));

    Assert.IsTrue(LMgr.ApplyPreset('focus'));
    Assert.IsFalse(P1.Visible);
    Assert.IsTrue(P2.Visible);
    Assert.IsFalse(P3.Visible);
    Assert.IsTrue(LSite.HideSinglePanelHeader);
    Assert.IsTrue(THbTheme.CurrentDensity = hdCompact);

    Assert.IsTrue(LMgr.ApplyPreset('pro'));
    Assert.IsTrue(P1.Visible);
    Assert.IsTrue(P2.Visible);
    Assert.IsTrue(P3.Visible);
    Assert.IsFalse(LSite.HideSinglePanelHeader);
    Assert.IsTrue(THbTheme.CurrentDensity = hdComfortable);
  finally
    LForm.Free;
  end;
end;

procedure TTestHbWorkspacePreset.Test_Preset_UserOverrideJsonRoundtripAndReset;
var
  LForm: TCustomForm;
  LSite: THbDockSite;
  P1: THbDockPanel;
  LMgr1, LMgr2: THbWorkspacePresetManager;
  LDefaultJson, LExported: string;
begin
  LForm := TForm.CreateNew(nil);
  try
    LSite := THbDockSite.Create(LForm);
    LSite.Parent := LForm;
    P1 := THbDockPanel.Create(LForm); P1.InstanceId := 'main'; P1.Title := '主区';
    LSite.DockPanel(P1, dpCenterTab);
    LDefaultJson := LSite.ExportLayoutJson;

    LMgr1 := THbWorkspacePresetManager.Create(LForm);
    LMgr1.DockSite := LSite;
    LMgr1.RegisterPreset(THbWorkspacePreset.Create('grad', '研究生', ['main'], LDefaultJson));
    Assert.IsTrue(LMgr1.ApplyPreset('grad'));
    Assert.IsTrue(LMgr1.SaveUserOverride('grad'));
    Assert.IsTrue(LMgr1.Store.HasUserOverride('grad'));

    LExported := LMgr1.ExportAllOverridesJson;
    LMgr2 := THbWorkspacePresetManager.Create(LForm);
    LMgr2.RegisterPreset(THbWorkspacePreset.Create('grad', '研究生', ['main'], LDefaultJson));
    Assert.IsTrue(LMgr2.ImportAllOverridesJson(LExported));
    Assert.IsTrue(LMgr2.Store.HasUserOverride('grad'));
    Assert.AreEqual('grad', LMgr2.ActivePresetId);

    Assert.IsTrue(LMgr1.ResetCurrentPreset);
    Assert.IsFalse(LMgr1.Store.HasUserOverride('grad'));
  finally
    LForm.Free;
  end;
end;

procedure TTestHbWorkspacePreset.Test_Preset_InvalidOverrideJsonRejectedSafely;
var
  LStore: THbPresetStoreModel;
begin
  LStore := THbPresetStoreModel.Create;
  try
    LStore.RegisterPreset(THbWorkspacePreset.Create('novice', '小白', ['editor'], '{"v":1}'));
    LStore.SetUserOverride('novice', '{"custom":true}');
    Assert.IsFalse(LStore.ImportAllOverridesJson('not-valid-json'));
    Assert.IsFalse(LStore.ImportAllOverridesJson('{"wrong":123}'));
    Assert.IsTrue(LStore.HasUserOverride('novice'));
  finally
    LStore.Free;
  end;
end;

procedure TTestHbWorkspacePreset.Test_TabFloatBridge_TabToDockAndBack_ZeroDestroyZeroStateLoss;
var
  LForm: TCustomForm;
  LHost: THbPageViewHost;
  LSite: THbDockSite;
  LBridge: THbPageTabFloatBridge;
  LFramePanel: TPanel;
  LEdit: TEdit;
  LOrigPanelPtr, LOrigEditPtr: Pointer;
  LFloatedPanel: THbDockPanel;
begin
  LForm := TForm.CreateNew(nil);
  try
    LHost := THbPageViewHost.Create(LForm);
    LHost.Parent := LForm;
    LSite := THbDockSite.Create(LForm);
    LSite.Parent := LForm;

    LFramePanel := TPanel.Create(nil);
    try
      LFramePanel.Name := 'FrameEvidence';
      LEdit := TEdit.Create(LFramePanel);
      LEdit.Parent := LFramePanel;
      LEdit.Text := '重要草稿内容-不可丢失';
      LOrigPanelPtr := Pointer(LFramePanel);
      LOrigEditPtr := Pointer(LEdit);

      LHost.AddPage('tab_ev', '证据源文', LFramePanel, poCallerOwned);
      LHost.SetPageViewState('tab_ev', THbPageViewState.Create('tab_ev', 240, 'keyword'));

      LBridge := THbPageTabFloatBridge.Create(LForm);
      LBridge.PageHost := LHost;
      LBridge.DockSite := LSite;

      // Headless-safe tear-out (AShowFloatForm=False validates DockPanel handoff without popping OS windows)
      LFloatedPanel := LBridge.TearOutTabToFloat('tab_ev', Point(120, 120), False);
      Assert.IsNotNull(LFloatedPanel);
      Assert.IsTrue(LBridge.IsTabFloated('tab_ev'));
      Assert.AreEqual(0, LHost.PageCount);
      Assert.AreEqual(LOrigPanelPtr, Pointer(LFloatedPanel.ContentControl));
      Assert.AreEqual('重要草稿内容-不可丢失', LEdit.Text);

      // Dock back to PageHost
      Assert.IsTrue(LBridge.ReturnTabToHost('tab_ev'));
      Assert.IsFalse(LBridge.IsTabFloated('tab_ev'));
      Assert.AreEqual(1, LHost.PageCount);
      Assert.AreEqual(LOrigPanelPtr, Pointer(LHost.GetPageContent('tab_ev')));
      Assert.AreEqual(LOrigEditPtr, Pointer(LEdit));
      Assert.AreEqual('重要草稿内容-不可丢失', LEdit.Text);
    finally
      LFramePanel.Free;
    end;
  finally
    LForm.Free;
  end;
end;

procedure TTestHbWorkspacePreset.Test_PageControl_PopOutButtonRectAndCallback;
var
  LForm: TCustomForm;
  LPc: THbPageControl;
  LR: TRect;
begin
  LForm := TForm.CreateNew(nil);
  try
    LPc := THbPageControl.Create(LForm);
    LPc.Parent := LForm;
    LPc.SetBounds(0, 0, 400, 38);
    LPc.AddTab('t1', '公式台', 0, True);
    Assert.IsTrue(LPc.GetPopOutButtonRect(0).IsEmpty);

    LPc.ShowPopOutButton := True;
    LPc.OnTabPopOut := HandleTabPopOut;
    LR := LPc.GetPopOutButtonRect(0);
    Assert.IsFalse(LR.IsEmpty);
    Assert.IsTrue(LR.Right <= LPc.GetCloseButtonRect(0).Left);
  finally
    LForm.Free;
  end;
end;

procedure TTestHbWorkspacePreset.Test_DataGrid_OnDrawCell_HandledTrueAndFalsePaths;
var
  LForm: TCustomForm;
  LGrid: THbDataGrid;
  LHandled: Boolean;
  LCtx: THbDrawCellContext;
begin
  LForm := TForm.CreateNew(nil);
  try
    LGrid := THbDataGrid.Create(LForm);
    LGrid.Parent := LForm;
    LGrid.SetBounds(0, 0, 480, 240);
    LGrid.AddColumn('status', '状态', 160);
    LGrid.RowCount := 3;
    LGrid.OnGetCellText := HandleGetCellText;
    LGrid.OnDrawCell := HandleDrawCell;

    FForceHandled := False;
    LCtx := LGrid.InvokeDrawCellForTest(1, 0, nil, LHandled);
    Assert.IsFalse(LHandled);
    Assert.AreEqual(1, FDrawCellCalls);
    Assert.AreEqual('R1C0', LCtx.Text);
    Assert.IsTrue(LCtx.DPI >= 96);

    FForceHandled := True;
    LCtx := LGrid.InvokeDrawCellForTest(2, 0, nil, LHandled);
    Assert.IsTrue(LHandled);
    Assert.AreEqual(2, FDrawCellCalls);
    Assert.AreEqual(2, LCtx.Row);
  finally
    LForm.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestHbWorkspacePreset);

end.
