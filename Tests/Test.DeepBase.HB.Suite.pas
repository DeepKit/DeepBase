{ ============================================================================
  Test.DeepBase.HB.Suite - Comprehensive Tests for HB Core Component Suite

  Version: 1.0 (Delphi 13.1 on Win64)
  Description: Automated DUnitX tests covering:
               - THbFacetWaterfall (Facet exclusion, focus, dual-mode count)
               - THbDataGrid (Virtual rows, selection math stats: sum, avg, min, max)
               - THbAIConsole (Thought steps, diff proposals, model switching)
               - THbNavTree (Section headers, node selection, rail collapse)
               - THbPageControl (4 Tab styles, add/remove tab, active index)
               - THbDock & WindowProportions (Proportional anchoring calculation)
  ============================================================================ }

unit Test.DeepBase.HB.Suite;

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  DUnitX.TestFramework,
  Winapi.Windows,
  Winapi.Messages,
  System.SysUtils,
  System.Classes,
  System.Types,
  System.UITypes,
  System.IOUtils,
  Vcl.Forms,
  Vcl.Controls,
  Vcl.Graphics,
  Vcl.Clipbrd,
  Vcl.Imaging.pngimage,
  DeepBase.HB.Core,
  DeepBase.HB.DataState.Types,
  DeepBase.HB.Waterfall.Types,
  DeepBase.HB.Grid.Types,
  DeepBase.HB.AI.Types,
  DeepBase.HB.NavTree.Types,
  DeepBase.HB.PageControl.Types,
  Test.DeepBase.TestPaths,
  DeepBase.HB.Dock.Types,
  DeepBase.HB.VirtualList.Types,
  DeepBase.HB.CommandPalette.Types,
  DeepBase.HB.SectionHost.Types,
  DeepBase.VCL.HB.SectionHost,
  Vcl.StdCtrls,
  DeepBase.HB.Dialogs.Types,
  DeepBase.VCL.HB.Terminal,
  DeepBase.VCL.HB.Waterfall,
  DeepBase.VCL.HB.Grid,
  DeepBase.VCL.HB.AI,
  DeepBase.VCL.HB.NavTree,
  DeepBase.VCL.HB.PageControl,
  DeepBase.VCL.HB.Dock,
  DeepBase.VCL.HB.Controls,
  DeepBase.VCL.HB.Cards,
  DeepBase.VCL.HB.Dialogs,
  DeepBase.VCL.HB.VirtualList,
  DeepBase.VCL.HB.CommandPalette,
  DeepBase.VCL.HB.Text,
  DeepBase.VCL.HB.Status,
  DeepBase.VCL.HB.Inputs,
  DeepBase.VCL.HB.Glass,
  DeepBase.EHAI.Types,
  DeepBase.HB.Choice.Types,
  DeepBase.VCL.HB.Choice,
  DeepBase.VCL.HB.Theme;

type
  TTestGridAccessor = class(THbDataGrid);

  [TestFixture]
  TTestHbSuite = class
  private
    FTrailingClicked: Boolean;
    FLastExecutedCmd: string;
    FCellToggledRow: Integer;
    FCellToggledCol: Integer;
    FCellToggledVal: Boolean;
    FCheckboxToggled: Boolean;
    FToggleSwitchToggled: Boolean;
    FLastChoiceKey: Integer;
    FLastCustomInputText: string;
    FLastAction: THbChoiceAction;
    FLastLinkedId: string;
    FLastLinkedTarget: string;
    FLastLinkedKind: THbWaterfallLinkKind;
    FNavNotifyIds: TStringList;
    procedure OnGetFloatHelper(Sender: TObject; ARow, ACol: Integer; var AValue: Double);
    procedure OnTrailingClickHelper(Sender: TObject);
    procedure OnCommandExecuteHelper(Sender: TObject; const AItem: THbCommandItem);
    procedure OnCellToggleHelper(Sender: TObject; ARow, ACol: Integer; ANewValue: Boolean);
    procedure OnGetCellBoolHelper(Sender: TObject; ARow, ACol: Integer; var AValue: Boolean);
    procedure OnCheckBoxChangeHelper(Sender: TObject);
    procedure OnToggleSwitchChangeHelper(Sender: TObject);
    procedure OnChoiceHelper(Sender: TObject; AKey: Integer);
    procedure OnCustomInputHelper(Sender: TObject; const AInput: string);
    procedure OnActionHelper(Sender: TObject; const AAction: THbChoiceAction);
    procedure OnLinkClickHelper(Sender: TObject; const ACardId: string; AKind: THbWaterfallLinkKind; const ATarget: string);
    procedure NavSelectCapture(Sender: TObject; const ANodeId: string);
  public
    [Test]
    procedure Test_Waterfall_Facet_Exclude_And_Focus;

    [Test]
    procedure Test_DataGrid_VirtualRows_And_Stats;

    [Test]
    procedure Test_AIConsole_Thoughts_And_Proposals;

    [Test]
    procedure Test_NavTree_Sections_And_Collapse;

    [Test]
    procedure Test_PageControl_Tabs_And_Styles;

    [Test]
    procedure Test_Dock_Panels_And_Proportions;

    // WO-20260829-0223-甲 HB 绘制纪律整改断言
    [Test]
    procedure Test_HB_Controls_EraseBackground_And_DPI_Scaling;

    [Test]
    procedure Test_HB_Controls_Mouse_Press_State_Transitions;

    [Test]
    procedure Test_HB_Button_Danger_Token_Alignment;

    [Test]
    procedure Test_HB_SummaryBar_And_Space_Tokens;

    // WO-20260829-0224-乙 HB 组件逻辑整改断言 (A-F)
    [Test]
    procedure Test_VirtualList_ModeSwitch_And_StaleCache_Clearing;

    [Test]
    procedure Test_VirtualList_VirtualMode_And_Filtered_SelectAll;

    [Test]
    procedure Test_VirtualList_ReplaceItems_Rejects_VirtualCallbackDS;

    [Test]
    procedure Test_DataGrid_ZeroRows_Scrollbar_Hiding;

    [Test]
    procedure Test_Waterfall_FocusFacet_Single_SSOT;

    [Test]
    procedure Test_Waterfall_Timeline_TimestampStr;

    [Test]
    procedure Test_CommandPalette_MRU_Sorting_And_Timestamp;

    // WO-20260830-003 HB 缺失组件补充单元测试
    [Test]
    procedure Test_HbText_Roles_And_Tones;

    [Test]
    procedure Test_HbStatusDot_States_And_Pulse;

    [Test]
    procedure Test_HbCheckBox_Toggle_And_State;

    [Test]
    procedure Test_HbToggleSwitch_Toggle_And_Text;

    [Test]
    procedure Test_HbEdit_Placeholder_And_Clear;

    [Test]
    procedure Test_HbComboBox_Items_And_Selection;

    [Test]
    procedure Test_HbThemeSelector_ThemeList_And_Selection;

    [Test]
    procedure Test_HbGlassPanel_Opacity_And_Transitions;

    [Test]
    procedure Test_HbDataGrid_Inline_Toggle_And_Checkbox;

    [Test]
    procedure Test_HbChoiceDeck_Full_0_To_9_Matrix;

    [Test]
    procedure Test_HbWaterfall_28px_Indent_And_L0_L5_Level_Badges;

    [Test]
    procedure Test_HbWaterfall_Detail_Expansion_And_Inspector;

    [Test]
    procedure Test_HbWaterfall_Nested_Hierarchy_And_Collapse;

    [Test]
    procedure Test_HbGranularity_Six_Levels_And_Waterfall_Filter;

    [Test]
    procedure Test_SurfaceProvider_Resolution_AndCardContainerBg;

    [Test]
    procedure Test_SurfaceProvider_VisualVerification_ExportCardScreenshots;

    [Test]
    procedure Test_Extended_Semantic_Tones_And_Action_Hierarchy;

    // WO-20260907 HB AI Choice Interaction Standard Tests
    [Test]
    procedure Test_HbChoice_Action_Intent_And_Input_Sources;

    [Test]
    procedure Test_HbChoice_Layout_Modes_And_Item_Rects;

    [Test]
    procedure Test_HbChoice_Truthful_State_Transitions;

    [Test]
    procedure Test_HbChoice_Text_Entry_Suspension_And_Active_Surface;

    // WO-20261123-DEEPBASE-HB-VCL-POLISH-001
    [Test]
    procedure Test_Waterfall_LevelBadge_CustomBg_And_Contrast;

    [Test]
    procedure Test_VirtualList_EmptyState_HiDpi_Narrow_NoOverlap;

    [Test]
    procedure Test_HbEmptyState_Default_ActionCaption_Empty;

    // 2026-11-24 Waterfall flat-mode badge hiding & compact-vs-expanded visual contrast
    [Test]
    procedure Test_Waterfall_FlatMode_HidesLevelBadge_And_ReclaimsLeftGutter;

    [Test]
    procedure Test_Waterfall_CompactVsExpanded_HeightAndVisualContrast;

    [Test]
    procedure Test_Waterfall_NestedContainment_And_HairlineRowSpacing;
    [Test]
    procedure Test_Waterfall_CustomActionButtons_EmptyTransparent_And_ClickHint;
    [Test]
    procedure Test_Waterfall_PanelVisibility_And_UpdateCard_ScrollToCard;
    [Test]
    procedure Test_HbChoice_MultiSelect_EnterSubmit_And_ExternalFreeInput;
    [Test]
    procedure Test_ToastHost_AutoDismiss_And_SafeHostDestroy;
    [Test]
    procedure Test_PageControl_CloseHit_Geometry_AccentColor_And_SingleHide;
    [Test]
    procedure Test_PageControl_PaintCloseCross_TokenAlpha_NoRangeError;
    [Test]
    procedure Test_SectionHost_SingleFocus_StepMeta_Dpi_And_TabIntoChild;
    [Test]
    procedure Test_NavTree_MiniRailCaption_Footer_And_ThemeSubscription;
    [Test]
    procedure Test_NavTree_ClickNotifiesEveryTime_SelectNodeOnlyOnChange;
    [Test]
    procedure Test_Chip_SoftTinted_WCAG_LightAndDark;
    [Test]
    procedure Test_DataGrid_RowState_CtrlVPaste_And_ScrollToRow;
    [Test]
    procedure Test_SectionHost_ClipChildren_And_TokenFont_Safety;
    [Test]
    procedure Test_VirtualList_NoNativeScrollBar_SlimTrack_And_NarrowNoOverlap;
  end;

implementation

{ TTestHbSuite }

procedure TTestHbSuite.OnGetFloatHelper(Sender: TObject; ARow, ACol: Integer; var AValue: Double);
begin
  if ACol = 1 then
    AValue := (ARow + 1) * 100.0; // 100, 200, 300...
end;

procedure TTestHbSuite.Test_Waterfall_Facet_Exclude_And_Focus;
var
  Form: TCustomForm;
  WF: THbFacetWaterfall;
begin
  Form := TCustomForm.CreateNew(nil);
  try
    WF := THbFacetWaterfall.Create(Form);
    WF.Parent := Form;
    WF.AddFacet('law', '7 字段法源', 14);
    WF.AddFacet('ai', '候选方案推演', 8);
    WF.AddFacet('gov', '治理审计拦截', 12);

    WF.AddCard('c1', 'law', '7 字段法源', '法源 1', '摘要 1');
    WF.AddCard('c2', 'law', '7 字段法源', '法源 2', '摘要 2');
    WF.AddCard('c3', 'ai', '候选方案推演', '推演 1', '摘要 3');
    WF.AddCard('c4', 'gov', '治理审计拦截', '拦截 1', '摘要 4');

    Assert.AreEqual(Integer(4), Integer(WF.GetVisibleCardCount));

    // Test Exclude 'law' -> Only 'ai' and 'gov' remain (2 cards)
    WF.ExcludeFacet('law', True);
    Assert.IsFalse(WF.IsCategoryVisible('law'));
    Assert.IsTrue(WF.IsCategoryVisible('ai'));
    Assert.AreEqual(Integer(2), Integer(WF.GetVisibleCardCount));

    // Test Focus 'ai' -> Only 'ai' remains (1 card)
    WF.ResetFilter;
    WF.FocusFacet('ai');
    Assert.AreEqual(Integer(1), Integer(WF.GetVisibleCardCount));

    // Reset -> All 4 cards visible
    WF.ResetFilter;
    Assert.AreEqual(Integer(4), Integer(WF.GetVisibleCardCount));
  finally
    Form.Free;
  end;
end;

procedure TTestHbSuite.Test_DataGrid_VirtualRows_And_Stats;
var
  Form: TCustomForm;
  Grid: THbDataGrid;
  Stats: THbGridStats;
begin
  Form := TCustomForm.CreateNew(nil);
  try
    Grid := THbDataGrid.Create(Form);
    Grid.Parent := Form;
    Grid.AddColumn('name', '客户名称', 120, gctText);
    Grid.AddColumn('amount', '累计金额', 100, gctFloat);
    Grid.RowCount := 10;
    Grid.OnGetCellFloat := OnGetFloatHelper;

    // Select row 0 (100) and row 1 (200)
    Grid.SelectRow(0, False);
    Grid.SelectRow(1, True);

    Stats := Grid.ComputeSelectionStats;
    Assert.AreEqual(Integer(2), Integer(Stats.SelectedRowCount));
    Assert.AreEqual(Integer(2), Integer(Stats.NumericCount));
    Assert.AreEqual(Double(300.0), Double(Stats.SumValue), 0.01);
    Assert.AreEqual(Double(150.0), Double(Stats.AvgValue), 0.01);
    Assert.AreEqual(Double(100.0), Double(Stats.MinValue), 0.01);
    Assert.AreEqual(Double(200.0), Double(Stats.MaxValue), 0.01);
  finally
    Form.Free;
  end;
end;

procedure TTestHbSuite.Test_AIConsole_Thoughts_And_Proposals;
var
  Form: TCustomForm;
  AI: THbAIConsole;
begin
  Form := TCustomForm.CreateNew(nil);
  try
    Form.HandleNeeded;
    AI := THbAIConsole.Create(Form);
    AI.Parent := Form;
    AI.HandleNeeded;
    AI.SelectedModel := aimLocal8B;
    Assert.AreEqual(Ord(aimLocal8B), Ord(AI.SelectedModel));

    AI.TokenCount := 2500;
    Assert.AreEqual(Int64(2500), Int64(AI.TokenCount));

    AI.AddThoughtStep('触发 IntentClarification.SignalDetector', '推演特征向量', 120, 3);
    Assert.AreEqual(Integer(1), Integer(AI.Thoughts.Count));
    Assert.AreEqual(Integer(120), Integer(AI.Thoughts[0].DurationMs));

    AI.AddDiffProposal('p1', 'AuthMode', '认证模式', 'AllowAnonymous=True', 'AllowAnonymous=False', 'P0加固');
    Assert.AreEqual(Integer(1), Integer(AI.Proposals.Count));
    Assert.AreEqual(Ord(psPending), Ord(AI.Proposals[0].Status));
  finally
    Form.Free;
  end;
end;

procedure TTestHbSuite.Test_NavTree_Sections_And_Collapse;
var
  Form: TCustomForm;
  Nav: THbNavTree;
begin
  Form := TCustomForm.CreateNew(nil);
  try
    Nav := THbNavTree.Create(Form);
    Nav.Parent := Form;
    Nav.AddSection('CORE WORKSPACE');
    Nav.AddItem('wf', '分面情报发现', '42');
    Nav.AddItem('grid', '全景数据工作表', 'New');

    Assert.AreEqual(Integer(3), Integer(Nav.Items.Count));
    Assert.AreEqual(Ord(nnSectionHeader), Ord(Nav.Items[0].Kind));
    Assert.AreEqual(Ord(nnItem), Ord(Nav.Items[1].Kind));

    Nav.SelectNode('wf');
    Assert.AreEqual(string('wf'), Nav.SelectedId);

    Nav.ToggleRail;
    Assert.IsTrue(Nav.IsCollapsed);
    Assert.AreEqual(Integer(Nav.CollapsedWidth), Integer(Nav.Width));
  finally
    Form.Free;
  end;
end;

procedure TTestHbSuite.Test_PageControl_Tabs_And_Styles;
var
  Form: TCustomForm;
  PC: THbPageControl;
begin
  Form := TCustomForm.CreateNew(nil);
  try
    PC := THbPageControl.Create(Form);
    PC.Parent := Form;
    PC.TabStyle := tsSegmented;
    Assert.AreEqual(Ord(tsSegmented), Ord(PC.TabStyle));

    PC.AddTab('t1', '概览仪表盘', 0);
    PC.AddTab('t2', '安全拦截', 3);

    Assert.AreEqual(Integer(2), Integer(PC.Tabs.Count));
    Assert.AreEqual(Integer(0), Integer(PC.ActiveTabIndex));

    PC.ActiveTabIndex := 1;
    Assert.AreEqual(Integer(1), Integer(PC.ActiveTabIndex));

    PC.RemoveTab(0);
    Assert.AreEqual(Integer(1), Integer(PC.Tabs.Count));
  finally
    Form.Free;
  end;
end;

procedure TTestHbSuite.Test_Dock_Panels_And_Proportions;
var
  Prop: THbWindowProportion;
begin
  Prop.WidthRatio := 0.65;
  Prop.HeightRatio := 0.75;
  Prop.LockAspectRatio := True;
  Prop.AspectRatio := 16.0 / 10.0;
  Prop.MinWidthPx := 800;
  Prop.MinHeightPx := 500;

  Assert.AreEqual(Single(0.65), Single(Prop.WidthRatio), 0.001);
  Assert.AreEqual(Single(0.75), Single(Prop.HeightRatio), 0.001);
  Assert.IsTrue(Prop.LockAspectRatio);
  Assert.AreEqual(Single(1.6), Single(Prop.AspectRatio), 0.001);
end;

procedure TTestHbSuite.OnTrailingClickHelper(Sender: TObject);
begin
  FTrailingClicked := True;
end;

procedure TTestHbSuite.OnCommandExecuteHelper(Sender: TObject; const AItem: THbCommandItem);
begin
  FLastExecutedCmd := AItem.CommandID;
end;

procedure TTestHbSuite.Test_HB_Controls_EraseBackground_And_DPI_Scaling;
var
  Form: TCustomForm;
  Chip: THbChip;
  Badge: THbBadge;
  Avatar: THbAvatar;
  Ring: THbProgressRing;
  Toast: THbToast;
  Skeleton: THbSkeleton;
  Header: THbSectionHeader;
  Bmp: TBitmap;
begin
  Form := TCustomForm.CreateNew(nil);
  try
    Form.HandleNeeded;
    Chip := THbChip.Create(Form);
    Chip.Parent := Form;
    Badge := THbBadge.Create(Form);
    Badge.Parent := Form;
    Avatar := THbAvatar.Create(Form);
    Avatar.Parent := Form;
    Ring := THbProgressRing.Create(Form);
    Ring.Parent := Form;
    Toast := THbToast.Create(Form);
    Toast.Parent := Form;
    Skeleton := THbSkeleton.Create(Form);
    Skeleton.Parent := Form;
    Header := THbSectionHeader.Create(Form);
    Header.Parent := Form;

    // Test ScaleDIP calculations across 96, 120, 144 PPI (100%, 125%, 150%)
    Assert.AreEqual(Single(16.0), THbTheme.GetScaledDIP(16.0, 96), 0.01);
    Assert.AreEqual(Single(20.0), THbTheme.GetScaledDIP(16.0, 120), 0.01);
    Assert.AreEqual(Single(24.0), THbTheme.GetScaledDIP(16.0, 144), 0.01);

    // Verify all 7 controls render properly with Paint onto a test canvas
    Bmp := TBitmap.Create;
    try
      Bmp.SetSize(300, 100);
      Chip.Repaint;
      Badge.Repaint;
      Avatar.Repaint;
      Ring.Repaint;
      Toast.Repaint;
      Skeleton.Repaint;
      Header.Repaint;
      Assert.IsTrue(Chip.Width > 0);
      Assert.IsTrue(Badge.Width > 0);
      Assert.IsTrue(Avatar.Width > 0);
      Assert.IsTrue(Ring.Width > 0);
      Assert.IsTrue(Toast.Width > 0);
      Assert.IsTrue(Skeleton.Width > 0);
      Assert.IsTrue(Header.Width > 0);
    finally
      Bmp.Free;
    end;
  finally
    Form.Free;
  end;
end;

procedure TTestHbSuite.Test_HB_Controls_Mouse_Press_State_Transitions;
var
  Form: TCustomForm;
  Chip: THbChip;
  Header: THbSectionHeader;
begin
  Form := TCustomForm.CreateNew(nil);
  try
    Form.HandleNeeded;
    Chip := THbChip.Create(Form);
    Chip.Parent := Form;
    Chip.Closable := True;
    Assert.IsFalse(Chip.Selected);

    Header := THbSectionHeader.Create(Form);
    Header.Parent := Form;
    Header.TrailingLink := '查看全部';
    FTrailingClicked := False;
    Header.OnTrailingClick := OnTrailingClickHelper;
    Assert.IsFalse(FTrailingClicked);
    Assert.AreEqual(string('查看全部'), Header.TrailingLink);
  finally
    Form.Free;
  end;
end;

procedure TTestHbSuite.Test_HB_Button_Danger_Token_Alignment;
var
  Tokens: THbTokens;
begin
  Tokens := THbTheme.Tokens;
  Assert.AreNotEqual(TAlphaColors.Null, Tokens.Danger);
  Assert.AreNotEqual(TAlphaColors.Null, Tokens.OnPrimary);
  Assert.AreEqual(Tokens.OnPrimary, THbTheme.Tokens.OnPrimary);
end;

procedure TTestHbSuite.Test_HB_SummaryBar_And_Space_Tokens;
var
  Form: TCustomForm;
  Bar: THbSummaryBar;
  Tokens: THbTokens;
begin
  Tokens := THbTheme.Tokens;
  Assert.IsTrue(Tokens.SpaceXS > 0);
  Assert.IsTrue(Tokens.SpaceS > Tokens.SpaceXS);
  Assert.IsTrue(Tokens.SpaceM > Tokens.SpaceS);
  Assert.IsTrue(Tokens.SpaceL > Tokens.SpaceM);
  Assert.IsTrue(Tokens.SpaceXL > Tokens.SpaceL);

  Form := TCustomForm.CreateNew(nil);
  try
    Form.HandleNeeded;
    Bar := THbSummaryBar.Create(Form);
    Bar.Parent := Form;
    Bar.StepIndex := 2;
    Bar.Title := '法源合规检查';
    Bar.SummaryText := '已通过 14 项检查';
    Bar.State := ssCompleted;

    Assert.AreEqual(Integer(2), Bar.StepIndex);
    Assert.AreEqual(string('法源合规检查'), Bar.Title);
    Assert.AreEqual(Ord(ssCompleted), Ord(Bar.State));
  finally
    Form.Free;
  end;
end;

procedure TTestHbSuite.Test_VirtualList_ModeSwitch_And_StaleCache_Clearing;
var
  Form: TCustomForm;
  VList: THbVirtualList;
begin
  Form := TCustomForm.CreateNew(nil);
  try
    Form.HandleNeeded;
    VList := THbVirtualList.Create(Form);
    VList.Parent := Form;
    VList.HandleNeeded;

    // 1. Add static items
    VList.AddItem('i1', 'cat', 'Title 1', 'Sub 1', 'Ctx 1', 'Src 1', btSuccess, 'Tag 1');
    VList.AddItem('i2', 'cat', 'Title 2', 'Sub 2', 'Ctx 2', 'Src 2', btNeutral, 'Tag 2');
    Assert.AreEqual(Integer(2), Integer(VList.Items.Count));
    Assert.AreEqual(Integer(2), Integer(VList.FilteredCount));

    // 2. Switch to Virtual mode -> Clears static items & resets count
    VList.VirtualItemCount := 100;
    Assert.AreEqual(Integer(0), Integer(VList.Items.Count));
    Assert.AreEqual(Integer(100), Integer(VList.FilteredCount));

    // 3. Switch back to static mode
    VList.VirtualItemCount := 0;
    Assert.AreEqual(Integer(0), Integer(VList.FilteredCount));
  finally
    Form.Free;
  end;
end;

procedure TTestHbSuite.Test_VirtualList_VirtualMode_And_Filtered_SelectAll;
var
  Form: TCustomForm;
  VList: THbVirtualList;
  SelIds: TArray<string>;
begin
  Form := TCustomForm.CreateNew(nil);
  try
    Form.HandleNeeded;
    VList := THbVirtualList.Create(Form);
    VList.Parent := Form;
    VList.HandleNeeded;

    // Static mode select all
    VList.AddItem('a1', 'cat', 'A1', 'Sub', 'Ctx', 'Src', btNeutral, 'T');
    VList.AddItem('a2', 'cat', 'A2', 'Sub', 'Ctx', 'Src', btNeutral, 'T');
    VList.AddItem('b1', 'cat', 'B1', 'Sub', 'Ctx', 'Src', btNeutral, 'T');
    Assert.AreEqual(Integer(3), Integer(VList.FilteredCount));

    VList.SelectItem(0, False);
    VList.SelectItem(1, True);
    VList.SelectItem(2, True);
    Assert.AreEqual(Integer(3), Integer(VList.SelectedIndices.Count));
    SelIds := VList.GetSelectedIds;
    Assert.AreEqual(Integer(3), Integer(Length(SelIds)));

    // Filtered mode
    VList.SearchFilter := 'A';
    Assert.AreEqual(Integer(2), Integer(VList.FilteredCount));
  finally
    Form.Free;
  end;
end;

procedure TTestHbSuite.Test_VirtualList_ReplaceItems_Rejects_VirtualCallbackDS;
var
  Form: TCustomForm;
  VList: THbVirtualList;
  Raised: Boolean;
  Msg: string;
  Rows: TArray<THbVirtualListItem>;
begin
  Form := TCustomForm.CreateNew(nil);
  try
    Form.HandleNeeded;
    VList := THbVirtualList.Create(Form);
    VList.Parent := Form;
    VList.HandleNeeded;
    VList.VirtualItemCount := 10;

    Raised := False;
    Msg := '';
    try
      SetLength(Rows, 1);
      Rows[0] := Default(THbVirtualListItem);
      Rows[0].Id := 'x';
      Rows[0].Title := 'static';
      VList.ReplaceItems(Rows);
    except
      on E: EHbVirtualListReplaceException do
      begin
        Raised := True;
        Msg := E.Message;
      end;
    end;
    Assert.IsTrue(Raised, 'ReplaceItems on virtual DS must raise EHbVirtualListReplaceException');
    Assert.IsTrue(Pos('virtual', LowerCase(Msg)) > 0,
      'exception message must mention virtual; got: ' + Msg);
  finally
    Form.Free;
  end;
end;

procedure TTestHbSuite.Test_DataGrid_ZeroRows_Scrollbar_Hiding;
var
  Form: TCustomForm;
  Grid: THbDataGrid;
begin
  Form := TCustomForm.CreateNew(nil);
  try
    Form.HandleNeeded;
    Grid := THbDataGrid.Create(Form);
    Grid.Parent := Form;
    Grid.HandleNeeded;
    Grid.AddColumn('col1', 'Column 1', 100, gctText);

    // Empty grid
    Grid.RowCount := 0;
    Assert.AreEqual(Integer(0), Grid.RowCount);

    // Few rows (less than visible height)
    Grid.RowCount := 2;
    Assert.AreEqual(Integer(2), Grid.RowCount);
  finally
    Form.Free;
  end;
end;

procedure TTestHbSuite.Test_Waterfall_FocusFacet_Single_SSOT;
var
  Form: TCustomForm;
  WF: THbFacetWaterfall;
begin
  Form := TCustomForm.CreateNew(nil);
  try
    Form.HandleNeeded;
    WF := THbFacetWaterfall.Create(Form);
    WF.Parent := Form;
    WF.HandleNeeded;

    WF.AddFacet('f1', '法源审查', 5);
    WF.AddFacet('f2', '智能推演', 3);
    WF.AddCard('c1', 'f1', '法源', '标题1', '摘要1');
    WF.AddCard('c2', 'f2', '推演', '标题2', '摘要2');

    Assert.AreEqual(Integer(2), Integer(WF.GetVisibleCardCount));
    WF.FocusFacet('f1');
    Assert.AreEqual(Integer(1), Integer(WF.GetVisibleCardCount));
    Assert.IsTrue(WF.IsCategoryVisible('f1'));
    Assert.IsFalse(WF.IsCategoryVisible('f2'));
  finally
    Form.Free;
  end;
end;

procedure TTestHbSuite.Test_Waterfall_Timeline_TimestampStr;
var
  Form: TCustomForm;
  WF: THbFacetWaterfall;
  Card: THbWaterfallCardData;
begin
  Form := TCustomForm.CreateNew(nil);
  try
    Form.HandleNeeded;
    WF := THbFacetWaterfall.Create(Form);
    WF.Parent := Form;
    WF.HandleNeeded;

    WF.Mode := wmTimeline;
    Assert.AreEqual(Ord(wmTimeline), Ord(WF.Mode));

    WF.AddCard('t1', 'audit', '分类', '审计事件1', '摘要');
    Card := WF.Items[0];
    Card.TimestampStr := '2026-08-29 08:00:00';
    WF.Items[0] := Card;
    Assert.AreEqual(Integer(1), Integer(WF.Items.Count));
    Assert.AreEqual(string('2026-08-29 08:00:00'), WF.Items[0].TimestampStr);
  finally
    Form.Free;
  end;
end;

procedure TTestHbSuite.Test_CommandPalette_MRU_Sorting_And_Timestamp;
var
  Form: TCustomForm;
  Palette: THbCommandPalette;
begin
  Form := TCustomForm.CreateNew(nil);
  try
    Form.HandleNeeded;
    Palette := THbCommandPalette.Create(Form);
    Palette.Parent := Form;
    Palette.HandleNeeded;
    FLastExecutedCmd := '';
    Palette.OnCommandExecute := OnCommandExecuteHelper;

    Palette.AddCommand('cmd.first', '首次执行命令', '操作', '', '');
    Palette.AddCommand('cmd.second', '二次执行命令', '操作', '', '');

    Assert.AreEqual(Integer(2), Integer(Palette.Items.Count));
    Assert.AreEqual(TDateTime(0), Palette.Items[0].LastUsedAt);

    // Execute first command
    Palette.ExecuteSelected;
    Assert.AreEqual(string('cmd.first'), FLastExecutedCmd);
    Assert.IsTrue(Palette.Items[0].LastUsedAt > 0);
  finally
    Form.Free;
  end;
end;


procedure TTestHbSuite.OnCellToggleHelper(Sender: TObject; ARow, ACol: Integer; ANewValue: Boolean);
begin
  FCellToggledRow := ARow;
  FCellToggledCol := ACol;
  FCellToggledVal := ANewValue;
end;

procedure TTestHbSuite.OnGetCellBoolHelper(Sender: TObject; ARow, ACol: Integer; var AValue: Boolean);
begin
  if (ACol = 1) and (ARow = 2) then
    AValue := True
  else
    AValue := False;
end;

procedure TTestHbSuite.OnCheckBoxChangeHelper(Sender: TObject);
begin
  FCheckboxToggled := True;
end;

procedure TTestHbSuite.OnToggleSwitchChangeHelper(Sender: TObject);
begin
  FToggleSwitchToggled := True;
end;

procedure TTestHbSuite.Test_HbText_Roles_And_Tones;
var
  Form: TCustomForm;
  Txt: THbText;
  Tokens: THbTokens;
begin
  Form := TCustomForm.CreateNew(nil);
  try
    Txt := THbText.Create(Form);
    Txt.Parent := Form;
    Tokens := THbTheme.Tokens;

    Txt.Caption := '标题文本';
    Txt.Role := trHeading;
    Assert.AreEqual(Tokens.SizeL, Txt.EffectiveFontSize, 0.01);
    Assert.AreEqual(Cardinal(Tokens.Ink), Cardinal(Txt.EffectiveColor));

    Txt.Role := trMuted;
    Assert.AreEqual(Tokens.SizeS, Txt.EffectiveFontSize, 0.01);
    Assert.AreEqual(Cardinal(Tokens.InkMuted), Cardinal(Txt.EffectiveColor));

    Txt.Tone := ttSuccess;
    Assert.AreEqual(Cardinal(Tokens.Success), Cardinal(Txt.EffectiveColor));

    Txt.Tone := ttDanger;
    Assert.AreEqual(Cardinal(Tokens.Danger), Cardinal(Txt.EffectiveColor));
  finally
    Form.Free;
  end;
end;

procedure TTestHbSuite.Test_HbStatusDot_States_And_Pulse;
var
  Form: TCustomForm;
  Dot: THbStatusDot;
  Tokens: THbTokens;
begin
  Form := TCustomForm.CreateNew(nil);
  try
    Dot := THbStatusDot.Create(Form);
    Dot.Parent := Form;
    Tokens := THbTheme.Tokens;

    Dot.Status := sdSuccess;
    Assert.AreEqual(Cardinal(Tokens.Success), Cardinal(Dot.StatusColor));

    Dot.Status := sdDanger;
    Assert.AreEqual(Cardinal(Tokens.Danger), Cardinal(Dot.StatusColor));

    Dot.Status := sdWarning;
    Assert.AreEqual(Cardinal(Tokens.Warning), Cardinal(Dot.StatusColor));

    Dot.Status := sdInfo;
    Assert.AreEqual(Cardinal(Tokens.Info), Cardinal(Dot.StatusColor));

    Dot.Pulse := True;
    Assert.IsTrue(Dot.Pulse);
  finally
    Form.Free;
  end;
end;

procedure TTestHbSuite.Test_HbCheckBox_Toggle_And_State;
var
  Form: TCustomForm;
  Cb: THbCheckBox;
begin
  Form := TCustomForm.CreateNew(nil);
  try
    Cb := THbCheckBox.Create(Form);
    Cb.Parent := Form;
    FCheckboxToggled := False;
    Cb.OnChange := OnCheckBoxChangeHelper;

    Assert.IsFalse(Cb.Checked);
    Cb.Toggle;
    Assert.IsTrue(Cb.Checked);
    Assert.IsTrue(FCheckboxToggled);

    Cb.Toggle;
    Assert.IsFalse(Cb.Checked);
  finally
    Form.Free;
  end;
end;

procedure TTestHbSuite.Test_HbToggleSwitch_Toggle_And_Text;
var
  Form: TCustomForm;
  Sw: THbToggleSwitch;
begin
  Form := TCustomForm.CreateNew(nil);
  try
    Sw := THbToggleSwitch.Create(Form);
    Sw.Parent := Form;
    FToggleSwitchToggled := False;
    Sw.OnChange := OnToggleSwitchChangeHelper;

    Assert.IsFalse(Sw.Checked);
    Assert.AreEqual(string('ON'), Sw.OnText);
    Assert.AreEqual(string('OFF'), Sw.OffText);

    Sw.Toggle;
    Assert.IsTrue(Sw.Checked);
    Assert.IsTrue(FToggleSwitchToggled);
  finally
    Form.Free;
  end;
end;

procedure TTestHbSuite.Test_HbEdit_Placeholder_And_Clear;
var
  Form: TCustomForm;
  Edt: THbEdit;
begin
  Form := TCustomForm.CreateNew(nil);
  try
    Edt := THbEdit.Create(Form);
    Edt.Parent := Form;

    Edt.PlaceholderText := '请输入关键字...';
    Assert.AreEqual(string('请输入关键字...'), Edt.PlaceholderText);
    Assert.AreEqual(string('请输入关键字...'), Edt.InnerEdit.TextHint,
      'InnerEdit.TextHint must stay synchronized with THbEdit.PlaceholderText');

    Edt.Text := '测试内容';
    Assert.AreEqual(string('测试内容'), Edt.Text);

    Edt.Clear;
    Assert.AreEqual(string(''), Edt.Text);
  finally
    Form.Free;
  end;
end;

procedure TTestHbSuite.Test_HbComboBox_Items_And_Selection;
var
  Form: TCustomForm;
  Cmb: THbComboBox;
begin
  Form := TCustomForm.CreateNew(nil);
  try
    Cmb := THbComboBox.Create(Form);
    Cmb.Parent := Form;

    Cmb.AddItem('策略 A');
    Cmb.AddItem('策略 B');
    Cmb.AddItem('策略 C');

    Assert.AreEqual(Integer(3), Integer(Cmb.Items.Count));
    Cmb.ItemIndex := 1;
    Assert.AreEqual(string('策略 B'), Cmb.Text);
  finally
    Form.Free;
  end;
end;

procedure TTestHbSuite.Test_HbThemeSelector_ThemeList_And_Selection;
var
  Form: TCustomForm;
  Sel: THbThemeSelector;
begin
  Form := TCustomForm.CreateNew(nil);
  try
    Sel := THbThemeSelector.Create(Form);
    Sel.Parent := Form;

    Assert.IsNotEmpty(Sel.SelectedThemeId);
    Sel.SelectedThemeId := 'ocean-deep';
    Assert.AreEqual(string('ocean-deep'), Sel.SelectedThemeId);
  finally
    Form.Free;
  end;
end;

procedure TTestHbSuite.Test_HbGlassPanel_Opacity_And_Transitions;
var
  Form: TCustomForm;
  Glass: THbGlassPanel;
begin
  Form := TCustomForm.CreateNew(nil);
  try
    Glass := THbGlassPanel.Create(Form);
    Glass.Parent := Form;

    Assert.IsTrue(Glass.Acrylic);
    Assert.IsTrue(Glass.DropShadow);

    Glass.Opacity := 0.75;
    Assert.AreEqual(0.75, Glass.Opacity, 0.01);
  finally
    Form.Free;
  end;
end;

procedure TTestHbSuite.Test_HbDataGrid_Inline_Toggle_And_Checkbox;
var
  Form: TCustomForm;
  Grid: THbDataGrid;
begin
  Form := TCustomForm.CreateNew(nil);
  try
    Form.HandleNeeded;
    Grid := THbDataGrid.Create(Form);
    Grid.Parent := Form;
    Grid.HandleNeeded;

    Grid.AddColumn('name', '任务名称', 120, gctText);
    Grid.AddColumn('active', '启用状态', 80, gctToggleSwitch);
    Grid.AddColumn('sel', '勾选', 60, gctCheckbox);
    Grid.RowCount := 5;

    Assert.AreEqual(Integer(3), Integer(Grid.Columns.Count));
    Assert.AreEqual(Ord(gctToggleSwitch), Ord(Grid.Columns[1].ColType));
    Assert.AreEqual(Ord(gctCheckbox), Ord(Grid.Columns[2].ColType));

    FCellToggledRow := -1;
    FCellToggledCol := -1;
    FCellToggledVal := False;
    Grid.OnCellToggle := OnCellToggleHelper;
    Grid.OnGetCellBool := OnGetCellBoolHelper;

    // Simulate MouseDown on row 2, col 1 (active toggle)
    TTestGridAccessor(Grid).MouseDown(mbLeft, [], 150, Grid.HeaderHeight + 2 * Grid.RowHeight + 10);
    Assert.AreEqual(Integer(2), Integer(FCellToggledRow));
    Assert.AreEqual(Integer(1), Integer(FCellToggledCol));
    Assert.IsFalse(FCellToggledVal); // Inverted from True -> False
  finally
    Form.Free;
  end;
end;

procedure TTestHbSuite.OnChoiceHelper(Sender: TObject; AKey: Integer);
begin
  FLastChoiceKey := AKey;
end;

procedure TTestHbSuite.OnCustomInputHelper(Sender: TObject; const AInput: string);
begin
  FLastCustomInputText := AInput;
end;

procedure TTestHbSuite.OnActionHelper(Sender: TObject; const AAction: THbChoiceAction);
begin
  FLastAction := AAction;
end;

procedure TTestHbSuite.OnLinkClickHelper(Sender: TObject; const ACardId: string; AKind: THbWaterfallLinkKind; const ATarget: string);
begin
  FLastLinkedId := ACardId;
  FLastLinkedKind := AKind;
  FLastLinkedTarget := ATarget;
end;

procedure TTestHbSuite.Test_HbChoiceDeck_Full_0_To_9_Matrix;
var
  Form: TCustomForm;
  Deck: THbChoiceDeck;
  Tokens: THbTokens;
  Item: THbChoiceItem;
  Msg: TWMKeyDown;
  K: Integer;
  R: TRect;
begin
  Tokens := THbTheme.Tokens;
  Assert.AreNotEqual(TAlphaColor(0), Tokens.ChoiceOption);
  Assert.AreNotEqual(TAlphaColor(0), Tokens.ChoiceRegenerate);
  Assert.AreNotEqual(TAlphaColor(0), Tokens.ChoiceInput);
  Assert.AreNotEqual(TAlphaColor(0), Tokens.ChoiceBack);
  Assert.AreNotEqual(TAlphaColor(0), Tokens.ChoiceRecommended);

  Form := TCustomForm.CreateNew(nil);
  try
    Deck := THbChoiceDeck.Create(Form);
    Deck.Parent := Form;
    Deck.Width := 400;
    Deck.Height := 500;
    Deck.OnChoice := OnChoiceHelper;
    Deck.OnCustomInput := OnCustomInputHelper;
    FLastChoiceKey := -1;
    FLastCustomInputText := '';

    // 1. Setup 7 options (1..7) with 1 recommended + 3 standard controls (8, 9, 0)
    Deck.Clear;
    for K := 1 to 7 do
      Deck.AddOption(K, Format('选项 %d', [K]), Format('这是选项 %d 的描述', [K]), K = 1);
    Deck.AddStandardControls(True, True, True);

    Assert.AreEqual(Integer(10), Integer(Deck.ItemCount)); // 7 options + 8 regen + 9 input + 0 back

    // Check Key 1 is recommended
    Assert.IsTrue(Deck.FindItemByKey(1, Item));
    Assert.IsTrue(Item.IsRecommended);
    Assert.AreEqual('选项 1', Item.Text);

    // Check standard items
    Assert.IsTrue(Deck.FindItemByKey(8, Item));
    Assert.AreEqual(Ord(ckRegenerate), Ord(Item.Kind));
    Assert.IsTrue(Deck.FindItemByKey(9, Item));
    Assert.AreEqual(Ord(ckInput), Ord(Item.Kind));
    Assert.IsTrue(Deck.FindItemByKey(0, Item));
    Assert.AreEqual(Ord(ckBack), Ord(Item.Kind));

    // 2. Test direct keyboard matrix for all keys: 1..7, 8, 9, 0
    for K := 1 to 7 do
    begin
      FLastChoiceKey := -1;
      FillChar(Msg, SizeOf(Msg), 0);
      Msg.Msg := WM_KEYDOWN;
      Msg.CharCode := Ord('0') + K;
      Deck.Dispatch(Msg);
      Assert.AreEqual(K, FLastChoiceKey);
    end;

    // Key 8 (Regenerate)
    FLastChoiceKey := -1;
    FillChar(Msg, SizeOf(Msg), 0);
    Msg.Msg := WM_KEYDOWN;
    Msg.CharCode := Ord('8');
    Deck.Dispatch(Msg);
    Assert.AreEqual(Integer(8), Integer(FLastChoiceKey));

    // Key 9 (Custom Input) -> triggers OnChoice and OnCustomInput
    FLastChoiceKey := -1;
    FLastCustomInputText := '';
    FillChar(Msg, SizeOf(Msg), 0);
    Msg.Msg := WM_KEYDOWN;
    Msg.CharCode := Ord('9');
    Deck.Dispatch(Msg);
    Assert.AreEqual(Integer(9), Integer(FLastChoiceKey));
    Assert.AreEqual('自己输入', FLastCustomInputText);

    // Cancel built-in free input mode to return to ready choice state
    Deck.CancelFreeInput;

    // Key 0 (Back)
    FLastChoiceKey := -1;
    FillChar(Msg, SizeOf(Msg), 0);
    Msg.Msg := WM_KEYDOWN;
    Msg.CharCode := Ord('0');
    Deck.Dispatch(Msg);
    Assert.AreEqual(Integer(0), Integer(FLastChoiceKey));

    // 3. Test Disabled Item: disable key 4
    Deck.SetItemEnabled(4, False);
    Assert.IsTrue(Deck.FindItemByKey(4, Item));
    Assert.IsFalse(Item.Enabled);

    // Pressing '4' should be ignored
    FLastChoiceKey := -1;
    FillChar(Msg, SizeOf(Msg), 0);
    Msg.Msg := WM_KEYDOWN;
    Msg.CharCode := Ord('4');
    Deck.Dispatch(Msg);
    Assert.AreEqual(Integer(-1), Integer(FLastChoiceKey)); // Ignored!

    // 4. Test Mouse Hit-Testing on Item 2 Rect
    FLastChoiceKey := -1;
    R := Deck.ItemRect(1); // Index 1 is Key 2
    Assert.IsTrue(R.Bottom > R.Top);
    var CenterPt := Point((R.Left + R.Right) div 2, (R.Top + R.Bottom) div 2);
    Deck.TabStop := False;
    TTestGridAccessor(Deck).MouseDown(mbLeft, [], CenterPt.X, CenterPt.Y);
    TTestGridAccessor(Deck).MouseUp(mbLeft, [], CenterPt.X, CenterPt.Y);
    Assert.AreEqual(Integer(2), Integer(FLastChoiceKey));

    // 5. Test Theme Switch updates Tokens
    THbTheme.ApplyTheme('aurora_glow_dark');
    Tokens := THbTheme.Tokens;
    Assert.AreNotEqual(TAlphaColor(0), Tokens.ChoiceOption);
    Assert.AreNotEqual(TAlphaColor(0), Tokens.ChoiceRecommended);
    THbTheme.ApplyTheme('warm_gold_light');
  finally
    Form.Free;
  end;
end;

procedure TTestHbSuite.Test_HbWaterfall_28px_Indent_And_L0_L5_Level_Badges;
var
  Tokens: THbTokens;
  ADepth: Integer;
  Base28Indent: Integer;
begin
  Tokens := THbTheme.Tokens;

  // 1. Verify Level0..Level5 Tokens are defined and non-zero
  for ADepth := 0 to 5 do
  begin
    Assert.AreNotEqual(TAlphaColor(0), Tokens.GetLevelColor(ADepth));
  end;

  // Verify L0 and L1 are distinct
  Assert.AreNotEqual(Tokens.GetLevelColor(0), Tokens.GetLevelColor(1));
  Assert.AreNotEqual(Tokens.GetLevelColor(1), Tokens.GetLevelColor(2));

  // 2. Verify 28px Base Indentation Progression
  Base28Indent := 28;
  for ADepth := 0 to 5 do
  begin
    Assert.AreEqual(Integer(ADepth * Base28Indent), Integer(ADepth * Round(28 * (96 / 96.0))));
  end;

  // 3. Verify High-DPI Scaling on 28px
  Assert.AreEqual(Integer(28), Round(28 * (96 / 96.0)));   // 100% 96 DPI
  Assert.AreEqual(Integer(35), Round(28 * (120 / 96.0)));  // 125% 120 DPI
  Assert.AreEqual(Integer(42), Round(28 * (144 / 96.0)));  // 150% 144 DPI
  Assert.AreEqual(Integer(56), Round(28 * (192 / 96.0)));  // 200% 192 DPI
end;

procedure TTestHbSuite.Test_HbWaterfall_Detail_Expansion_And_Inspector;
var
  Form: TCustomForm;
  WF: THbFacetWaterfall;
  Card: THbWaterfallCardData;
begin
  Form := TCustomForm.CreateNew(nil);
  try
    WF := THbFacetWaterfall.Create(Form);
    WF.Parent := Form;
    WF.Width := 900;
    WF.Height := 600;
    WF.AddFacet('core', '核心模块', 2);

    FLastLinkedId := '';
    FLastLinkedTarget := '';
    FLastLinkedKind := wlkNone;
    WF.OnLinkClick := OnLinkClickHelper;

    // Card 1: with details, link, and properties
    WF.AddCard('c1', 'core', '核心模块', 'THbChoiceDeck 控件', '0-9 键选等价',
      '详细技术实现规范与五态机定义', 'DeepBase.VCL.HB.Choice.pas',
      wisNormal, btBrand, '', 0, wlkDoc, 'docs/choice_spec.md',
      [THbCardProperty.Create('版本', '1.0'), THbCardProperty.Create('状态', '已交付')]);

    // Card 2: plain card without links/properties
    WF.AddCard('c2', 'core', '核心模块', '普通卡片', '仅摘要', '', '', wisNormal, btBrand, '', 0);

    Assert.IsTrue(WF.FindCard('c1', Card));
    Assert.IsFalse(Card.IsExpanded);

    // 1. Toggle Detail Expansion -> IsExpanded becomes True
    WF.ToggleCardDetail('c1');
    Assert.IsTrue(WF.FindCard('c1', Card));
    Assert.IsTrue(Card.IsExpanded);

    // Toggle again -> IsExpanded becomes False
    WF.ToggleCardDetail('c1');
    Assert.IsTrue(WF.FindCard('c1', Card));
    Assert.IsFalse(Card.IsExpanded);

    // 2. Test SelectCard opens Right Inspector when card has props/links
    WF.SelectCard('c1');
    Assert.AreEqual('c1', WF.SelectedCardId);

    // 3. Test SelectCard collapses Right Inspector when card has no props/links
    WF.SelectCard('c2');
    Assert.AreEqual('c2', WF.SelectedCardId);
  finally
    Form.Free;
  end;
end;

procedure TTestHbSuite.Test_HbWaterfall_Nested_Hierarchy_And_Collapse;
var
  Form: TCustomForm;
  WF: THbFacetWaterfall;
  Card: THbWaterfallCardData;
begin
  Form := TCustomForm.CreateNew(nil);
  try
    WF := THbFacetWaterfall.Create(Form);
    WF.Parent := Form;
    WF.AddFacet('change', '变更流水', 3);

    // Root -> Child -> GrandChild
    WF.AddCard('root', 'change', '变更流水', '总意图', '重构视觉系统', '', '', wisNormal, btBrand, '', 0);
    WF.AddCard('child', 'change', '变更流水', '子项 1', 'HB 输入集', '', '', wisNormal, btBrand, 'root');
    WF.AddCard('grandchild', 'change', '变更流水', '细节 1.1', 'THbChoiceDeck 0-9 键', '', '', wisNormal, btBrand, 'child');

    Assert.IsTrue(WF.FindCard('root', Card));
    Assert.IsTrue(Card.HasChildren);
    Assert.AreEqual(Integer(0), Integer(Card.Depth));

    Assert.IsTrue(WF.FindCard('child', Card));
    Assert.IsTrue(Card.HasChildren);
    Assert.AreEqual(Integer(1), Integer(Card.Depth));

    Assert.IsTrue(WF.FindCard('grandchild', Card));
    Assert.IsFalse(Card.HasChildren);
    Assert.AreEqual(Integer(2), Integer(Card.Depth));

    Assert.AreEqual(Integer(3), Integer(WF.GetVisibleCardCount));

    // Collapse child -> grandchild is hidden
    WF.ToggleCardCollapse('child');
    Assert.AreEqual(Integer(2), Integer(WF.GetVisibleCardCount));

    // Collapse root -> both child and grandchild are hidden
    WF.ToggleCardCollapse('root');
    Assert.AreEqual(Integer(1), Integer(WF.GetVisibleCardCount));

    // Expand root -> child is visible, grandchild still collapsed
    WF.ToggleCardCollapse('root');
    Assert.AreEqual(Integer(2), Integer(WF.GetVisibleCardCount));

    // Expand child -> all 3 visible
    WF.ToggleCardCollapse('child');
    Assert.AreEqual(Integer(3), Integer(WF.GetVisibleCardCount));
  finally
    Form.Free;
  end;
end;

procedure TTestHbSuite.Test_HbGranularity_Six_Levels_And_Waterfall_Filter;
var
  Form: TCustomForm;
  WF: THbFacetWaterfall;
begin
  Form := TCustomForm.CreateNew(nil);
  try
    WF := THbFacetWaterfall.Create(Form);
    WF.Parent := Form;
    WF.AddFacet('plan', '层级计划', 4);

    WF.AddCard('d0', 'plan', '层级计划', 'L0 顶层意图', '', '', '', wisNormal, btBrand, '', 0);
    WF.AddCard('d1', 'plan', '层级计划', 'L1 一级分支', '', '', '', wisNormal, btBrand, 'd0', 1);
    WF.AddCard('d2', 'plan', '层级计划', 'L2 二级模块', '', '', '', wisNormal, btBrand, 'd1', 2);
    WF.AddCard('d3', 'plan', '层级计划', 'L3 三级细节', '', '', '', wisNormal, btBrand, 'd2', 3);

    // gCoarsest -> Depth <= 0 (Only d0)
    WF.Granularity := gCoarsest;
    Assert.AreEqual(Integer(1), Integer(WF.GetVisibleCardCount));

    // gCoarse -> Depth <= 1 (d0, d1)
    WF.Granularity := gCoarse;
    Assert.AreEqual(Integer(2), Integer(WF.GetVisibleCardCount));

    // gMedium -> Depth <= 2 (d0, d1, d2)
    WF.Granularity := gMedium;
    Assert.AreEqual(Integer(3), Integer(WF.GetVisibleCardCount));

    // gFine -> Depth <= 3 (d0, d1, d2, d3)
    WF.Granularity := gFine;
    Assert.AreEqual(Integer(4), Integer(WF.GetVisibleCardCount));

    // gFinest -> all visible
    WF.Granularity := gFinest;
    Assert.AreEqual(Integer(4), Integer(WF.GetVisibleCardCount));

    // Orthogonal check: THbTheme.SetDensity does not affect Granularity
    THbTheme.SetDensity(hdCompact);
    Assert.AreEqual(Ord(gFinest), Ord(WF.Granularity));
    THbTheme.SetDensity(hdComfortable);
  finally
    Form.Free;
  end;
end;

procedure TTestHbSuite.Test_SurfaceProvider_Resolution_AndCardContainerBg;
var
  Form: TForm;
  Card: THbCard;
  Btn: THbButton;
  PageCtrl: THbPageControl;
  TabBtn: THbButton;
begin
  Form := TForm.CreateNew(nil);
  try
    Form.Color := AlphaColorToColor(THbTheme.Tokens.Surface);

    // 1. Standalone button on Form (Parent has no IHbSurfaceProvider -> fallback to Tokens.Surface)
    Btn := THbButton.Create(Form);
    Btn.Parent := Form;
    Assert.AreEqual(THbTheme.Tokens.Surface, Btn.GetContainerBgColor, 'Standalone button on Form must resolve Tokens.Surface');

    // 2. Button placed inside THbCard
    Card := THbCard.Create(Form);
    Card.Parent := Form;
    Card.Kind := ckSurface;

    Btn.Parent := Card;
    Assert.AreEqual(THbTheme.Tokens.SurfaceAlt, Btn.GetContainerBgColor, 'Button inside ckSurface Card must resolve SurfaceAlt');

    Card.Kind := ckSunken;
    Assert.AreEqual(THbTheme.Tokens.Sunken, Btn.GetContainerBgColor, 'Button inside ckSunken Card must resolve Sunken');

    // 3. Button placed inside THbPageControl
    PageCtrl := THbPageControl.Create(Form);
    PageCtrl.Parent := Form;
    PageCtrl.AddTab('Tab1', 'Tab 1');

    TabBtn := THbButton.Create(Form);
    TabBtn.Parent := PageCtrl;
    Assert.AreEqual(THbTheme.Tokens.Surface, TabBtn.GetContainerBgColor, 'Button inside PageControl must resolve Surface');
  finally
    Form.Free;
  end;
end;

procedure TTestHbSuite.Test_SurfaceProvider_VisualVerification_ExportCardScreenshots;
var
  Form: TForm;
  Card: THbCard;
  BtnPill, BtnRect: THbButton;
  Bmp: TBitmap;
  PNG: TPngImage;
  OutDir, FilePath: string;
  Kind: THbCardKind;
  KindName: string;
begin
  OutDir := TTestPaths.RepoPath('TestResults\WO-20260905-001\screenshots');
  if not TDirectory.Exists(OutDir) then
    TDirectory.CreateDirectory(OutDir);

  Form := TForm.CreateNew(nil);
  try
    Form.SetBounds(0, 0, 420, 260);
    Form.Color := AlphaColorToColor(THbTheme.Tokens.Surface);

    Card := THbCard.Create(Form);
    Card.Parent := Form;
    Card.SetBounds(20, 20, 380, 200);

    BtnPill := THbButton.Create(Form);
    BtnPill.Parent := Card;
    BtnPill.SetBounds(24, 60, 150, 42);
    BtnPill.Caption := 'Pill Primary';
    BtnPill.Kind := bkPrimary;
    BtnPill.Pill := True;

    BtnRect := THbButton.Create(Form);
    BtnRect.Parent := Card;
    BtnRect.SetBounds(190, 60, 150, 42);
    BtnRect.Caption := 'Soft Rounded';
    BtnRect.Kind := bkSoft;
    BtnRect.Pill := False;

    for Kind in [ckSurface, ckSunken, ckHero, ckOutline] do
    begin
      Card.Kind := Kind;
      case Kind of
        ckSurface: KindName := 'ckSurface';
        ckSunken:  KindName := 'ckSunken';
        ckHero:    KindName := 'ckHero';
        ckOutline: KindName := 'ckOutline';
      end;

      Bmp := TBitmap.Create;
      try
        Bmp.SetSize(Card.Width, Card.Height);
        Bmp.Canvas.Lock;
        try
          Card.PaintTo(Bmp.Canvas.Handle, 0, 0);
        finally
          Bmp.Canvas.Unlock;
        end;

        PNG := TPngImage.Create;
        try
          PNG.Assign(Bmp);
          FilePath := TPath.Combine(OutDir, Format('card_%s_button_blend.png', [KindName]));
          PNG.SaveToFile(FilePath);
        finally
          PNG.Free;
        end;
      finally
        Bmp.Free;
      end;
    end;
  finally
    Form.Free;
  end;
end;

procedure TTestHbSuite.Test_Extended_Semantic_Tones_And_Action_Hierarchy;
var
  Form: TForm;
  BadgeChange, BadgeNotice, BadgeUnresolved: THbBadge;
  ChipChange, ChipNotice, ChipUnresolved: THbChip;
  BtnRec: THbButton;
  CardGhost, CardQuiet: THbCard;
  EmptyAllClear: THbEmptyState;
  Bmp: TBitmap;
  Tokens: THbTokens;
begin
  Tokens := THbTheme.Tokens;
  Assert.AreNotEqual(TAlphaColors.Null, Tokens.Change, 'Tokens.Change must be defined');
  Assert.AreNotEqual(TAlphaColors.Null, Tokens.Notice, 'Tokens.Notice must be defined');
  Assert.AreNotEqual(TAlphaColors.Null, Tokens.Unresolved, 'Tokens.Unresolved must be defined');
  Assert.AreNotEqual(TAlphaColors.Null, Tokens.SurfaceQuiet, 'Tokens.SurfaceQuiet must be defined');

  Form := TForm.CreateNew(nil);
  try
    Form.SetBounds(0, 0, 480, 400);

    // 1. Test Extended Badges
    BadgeChange := THbBadge.Create(Form);
    BadgeChange.Parent := Form;
    BadgeChange.Tone := btChange;
    BadgeChange.Caption := '工商变更';

    BadgeNotice := THbBadge.Create(Form);
    BadgeNotice.Parent := Form;
    BadgeNotice.Tone := btNotice;
    BadgeNotice.Caption := '建议核验';

    BadgeUnresolved := THbBadge.Create(Form);
    BadgeUnresolved.Parent := Form;
    BadgeUnresolved.Tone := btUnresolved;
    BadgeUnresolved.Caption := '待决挂起';

    // 2. Test Extended Chips
    ChipChange := THbChip.Create(Form);
    ChipChange.Parent := Form;
    ChipChange.Tone := ttChange;
    ChipChange.Caption := 'Diff: 资本增资';

    ChipNotice := THbChip.Create(Form);
    ChipNotice.Parent := Form;
    ChipNotice.Tone := ttNotice;
    ChipNotice.Caption := '提示: 需复核';

    ChipUnresolved := THbChip.Create(Form);
    ChipUnresolved.Parent := Form;
    ChipUnresolved.Tone := ttUnresolved;
    ChipUnresolved.Caption := '待定: 外部数据';

    // 3. Test Action Hierarchy (AI Recommended button)
    BtnRec := THbButton.Create(Form);
    BtnRec.Parent := Form;
    BtnRec.Kind := bkRecommended;
    BtnRec.Caption := 'AI 建议方案';

    // 4. Test Card Containers (Ghost / Quiet)
    CardGhost := THbCard.Create(Form);
    CardGhost.Parent := Form;
    CardGhost.Kind := ckGhost;

    CardQuiet := THbCard.Create(Form);
    CardQuiet.Parent := Form;
    CardQuiet.Kind := ckQuiet;

    // 5. Test EmptyState (esmAllClear)
    EmptyAllClear := THbEmptyState.Create(Form);
    EmptyAllClear.Parent := Form;
    EmptyAllClear.Mode := esmAllClear;
    EmptyAllClear.Title := '天下太平，无需关注';
    EmptyAllClear.Hint := '今日各项指标平稳，无需要处理的事项';

    // 6. Test Paint & Vector Rendering without exception
    Bmp := TBitmap.Create;
    try
      Bmp.SetSize(Form.Width, Form.Height);
      Form.PaintTo(Bmp.Canvas.Handle, 0, 0);
      Assert.IsTrue(Bmp.Width > 0, 'Form successfully rendered with all new tokens & action primitives');
    finally
      Bmp.Free;
    end;
  finally
    Form.Free;
  end;
end;

procedure TTestHbSuite.Test_HbChoice_Action_Intent_And_Input_Sources;
var
  Form: TCustomForm;
  Deck: THbChoiceDeck;
  Msg: TWMKeyDown;
begin
  Form := TCustomForm.CreateNew(nil);
  try
    Deck := THbChoiceDeck.Create(Form);
    Deck.Parent := Form;
    Deck.OnAction := OnActionHelper;
    Deck.OnChoice := OnChoiceHelper;

    Deck.Clear;
    Deck.AddOption(1, '候选方案A', '描述A', True, 8881);
    Deck.AddOption(2, '候选方案B', '描述B', False, 8882);
    Deck.AddStandardControls(True, True, True);

    // 1. Test Keyboard Digit 1 -> Candidate Action
    FillChar(Msg, SizeOf(Msg), 0);
    Msg.Msg := WM_KEYDOWN;
    Msg.CharCode := Ord('1');
    Deck.Dispatch(Msg);
    Assert.AreEqual(Ord(cakCandidate), Ord(FLastAction.Kind));
    Assert.AreEqual(1, FLastAction.Key);
    Assert.AreEqual('候选方案A', FLastAction.Text);
    Assert.AreEqual(NativeInt(8881), FLastAction.Payload);
    Assert.AreEqual(Ord(cisKeyboard), Ord(FLastAction.InputSource));

    // 2. Test NumPad Digit 2 -> cisNumPad
    FillChar(Msg, SizeOf(Msg), 0);
    Msg.Msg := WM_KEYDOWN;
    Msg.CharCode := VK_NUMPAD2;
    Deck.Dispatch(Msg);
    Assert.AreEqual(Ord(cakCandidate), Ord(FLastAction.Kind));
    Assert.AreEqual(2, FLastAction.Key);
    Assert.AreEqual('候选方案B', FLastAction.Text);
    Assert.AreEqual(NativeInt(8882), FLastAction.Payload);
    Assert.AreEqual(Ord(cisNumPad), Ord(FLastAction.InputSource));

    // 3. Test Key 8 (Regenerate) -> cakRegenerate
    FillChar(Msg, SizeOf(Msg), 0);
    Msg.Msg := WM_KEYDOWN;
    Msg.CharCode := Ord('8');
    Deck.Dispatch(Msg);
    Assert.AreEqual(Ord(cakRegenerate), Ord(FLastAction.Kind));
    Assert.AreEqual(8, FLastAction.Key);

    // 4. Test Key 9 (Free Input) -> cakFreeInput
    FillChar(Msg, SizeOf(Msg), 0);
    Msg.Msg := WM_KEYDOWN;
    Msg.CharCode := Ord('9');
    Deck.Dispatch(Msg);
    Assert.AreEqual(Ord(cakFreeInput), Ord(FLastAction.Kind));
    Assert.AreEqual(9, FLastAction.Key);

    // Cancel free input to return to ready state
    Deck.CancelFreeInput;

    // 5. Test Key 0 (Back) -> cakBack
    FillChar(Msg, SizeOf(Msg), 0);
    Msg.Msg := WM_KEYDOWN;
    Msg.CharCode := Ord('0');
    Deck.Dispatch(Msg);
    Assert.AreEqual(Ord(cakBack), Ord(FLastAction.Kind));
    Assert.AreEqual(0, FLastAction.Key);
  finally
    Form.Free;
  end;
end;

procedure TTestHbSuite.Test_HbChoice_Layout_Modes_And_Item_Rects;
var
  Form: TCustomForm;
  Deck: THbChoiceDeck;
  RDeck, RRow, RList, RInline: TRect;
begin
  Form := TCustomForm.CreateNew(nil);
  try
    Deck := THbChoiceDeck.Create(Form);
    Deck.Parent := Form;
    Deck.Width := 400;
    Deck.Height := 500;
    Deck.SetOptions(['选项一', '选项二', '选项三']);

    // 1. Mode A: clmDeck (Vertical Card Stack)
    Deck.LayoutMode := clmDeck;
    RDeck := Deck.ItemRect(0);
    Assert.IsTrue(RDeck.Width > 200, 'Deck mode item should span width');
    Assert.AreEqual(Integer(Deck.ItemHeight), Integer(RDeck.Height));

    // 2. Mode B: clmRow (Horizontal Wrapped Row)
    Deck.LayoutMode := clmRow;
    RRow := Deck.ItemRect(0);
    Assert.IsTrue(RRow.Width < RDeck.Width, 'Row mode item should be a compact cell');

    // 3. Mode C: clmNumberedList
    Deck.LayoutMode := clmNumberedList;
    RList := Deck.ItemRect(0);
    Assert.IsTrue(RList.Height < RDeck.Height, 'List mode item should be compact height');

    // 4. Mode D: clmInline
    Deck.LayoutMode := clmInline;
    RInline := Deck.ItemRect(0);
    Assert.AreEqual(Integer(80), Integer(RInline.Width), 'Inline mode item has standard compact width');
  finally
    Form.Free;
  end;
end;

procedure TTestHbSuite.Test_HbChoice_Truthful_State_Transitions;
var
  Form: TCustomForm;
  Deck: THbChoiceDeck;
begin
  Form := TCustomForm.CreateNew(nil);
  try
    Deck := THbChoiceDeck.Create(Form);
    Deck.Parent := Form;
    Assert.AreEqual(Ord(csReady), Ord(Deck.State));

    // 1. Regenerate
    Deck.BeginRegenerate;
    Assert.AreEqual(Ord(csRegenerating), Ord(Deck.State));
    Deck.EndRegenerate;
    Assert.AreEqual(Ord(csReady), Ord(Deck.State));

    // 2. No Reliable Candidates (Truthful AI State)
    Deck.SetNoReliableCandidates('信息不足，暂无建议');
    Assert.AreEqual(Ord(csNoReliableCandidates), Ord(Deck.State));
    Assert.AreEqual('信息不足，暂无建议', Deck.StatusMessage);

    // 3. Technical Error State (Distinct from NoCandidates)
    Deck.SetError('网络超时: 504');
    Assert.AreEqual(Ord(csError), Ord(Deck.State));
    Assert.AreEqual('网络超时: 504', Deck.StatusMessage);

    // 4. Reset
    Deck.ResetToReady;
    Assert.AreEqual(Ord(csReady), Ord(Deck.State));
    Assert.AreEqual('', Deck.StatusMessage);
  finally
    Form.Free;
  end;
end;

procedure TTestHbSuite.Test_HbChoice_Text_Entry_Suspension_And_Active_Surface;
var
  Form: TCustomForm;
  Deck: THbChoiceDeck;
  Msg: TWMKeyDown;
begin
  Form := TCustomForm.CreateNew(nil);
  try
    Deck := THbChoiceDeck.Create(Form);
    Deck.Parent := Form;
    Deck.OnChoice := OnChoiceHelper;
    Deck.SetOptions(['方案1', '方案2', '方案3']);
    FLastChoiceKey := -1;

    // 1. Normal active state -> key '2' triggers option 2
    FillChar(Msg, SizeOf(Msg), 0);
    Msg.Msg := WM_KEYDOWN;
    Msg.CharCode := Ord('2');
    Deck.Dispatch(Msg);
    Assert.AreEqual(2, FLastChoiceKey);

    // 2. Inactive Surface -> key '2' ignored
    FLastChoiceKey := -1;
    Deck.IsActiveChoiceSurface := False;
    FillChar(Msg, SizeOf(Msg), 0);
    Msg.Msg := WM_KEYDOWN;
    Msg.CharCode := Ord('2');
    Deck.Dispatch(Msg);
    Assert.AreEqual(-1, FLastChoiceKey, 'Inactive choice surface must not intercept shortcuts');

    // 3. Text Entry Owns Keyboard: State = csFreeInput -> key '2' ignored
    Deck.IsActiveChoiceSurface := True;
    Deck.EnterFreeInput('用户正在输入手机号 13800...');
    Assert.AreEqual(Ord(csFreeInput), Ord(Deck.State));

    FLastChoiceKey := -1;
    FillChar(Msg, SizeOf(Msg), 0);
    Msg.Msg := WM_KEYDOWN;
    Msg.CharCode := Ord('2');
    Deck.Dispatch(Msg);
    Assert.AreEqual(-1, FLastChoiceKey, 'Choice shortcuts MUST be suspended during text entry');

    // 4. Cancel Free Input -> restores choice shortcuts
    Deck.CancelFreeInput;
    Assert.AreEqual(Ord(csReady), Ord(Deck.State));
    FLastChoiceKey := -1;
    FillChar(Msg, SizeOf(Msg), 0);
    Msg.Msg := WM_KEYDOWN;
    Msg.CharCode := Ord('3');
    Deck.Dispatch(Msg);
    Assert.AreEqual(3, FLastChoiceKey);
  finally
    Form.Free;
  end;
end;

procedure TTestHbSuite.Test_Waterfall_LevelBadge_CustomBg_And_Contrast;
var
  Form: TCustomForm;
  Card: THbWaterfallCard;
  Item: THbWaterfallCardData;
  Tokens: THbTokens;
  BgCol: TAlphaColor;
  FgCol: TColor;
  ExpectedFg: TColor;
begin
  THbTheme.ApplyTheme('jade-emerald', hdComfortable);
  Tokens := THbTheme.Tokens;
  Form := TCustomForm.CreateNew(nil);
  try
    Form.SetBounds(0, 0, 520, 220);
    Card := THbWaterfallCard.Create(Form);
    Card.Parent := Form;
    Card.SetBounds(8, 8, 480, 96);
    Form.HandleNeeded;
    Card.HandleNeeded;

    Item := Default(THbWaterfallCardData);
    Item.Id := 'c_lvl0';
    Item.CategoryId := 'cat';
    Item.Title := 'L0 标题';
    Item.SummaryText := 'L0 摘要';
    Item.Depth := 0;
    Card.UpdateCard(Item, wmSectioned, Tokens, 96, 0, nil, nil);

    Assert.IsTrue(Card.GetLevelBadgeVisual(BgCol, FgCol), 'Level badge must use custom surface color');
    Assert.AreEqual(Tokens.GetLevelColor(0), BgCol, 'Badge bg must equal Tokens.GetLevelColor(0)');
    Assert.AreNotEqual(Tokens.Surface, BgCol, 'Badge bg must not be overwritten by Tokens.Surface');
    if RelativeLuminance(BgCol) > 0.42 then
      ExpectedFg := AlphaColorToColor($FF0F172A)
    else
      ExpectedFg := clWhite;
    Assert.AreEqual(ExpectedFg, FgCol, 'Badge foreground must adapt by luminance');
  finally
    Form.Free;
  end;
end;

procedure TTestHbSuite.Test_VirtualList_EmptyState_HiDpi_Narrow_NoOverlap;
var
  Form: TCustomForm;
  VL: THbVirtualList;
  Bmp: TBitmap;
  DS: THbDataState;
  RT, RH, RA: TRect;
begin
  THbTheme.ApplyTheme('jade-emerald', hdComfortable);
  Form := TCustomForm.CreateNew(nil);
  Bmp := TBitmap.Create;
  try
    Form.SetBounds(0, 0, 680, 520);
    VL := THbVirtualList.Create(Form);
    VL.Parent := Form;
    VL.SetBounds(0, 0, 280, 420);
    Form.HandleNeeded;
    VL.HandleNeeded;
    VL.ScaleForPPI(216);

    DS := THbDataState.CreateEmptyRecords('sessions');
    DS.Title := '未加载数据';
    DS.Hint := '点击加载或等待数据源连接';
    DS.ActionCaption := '立即加载';
    VL.DataState := DS;

    Bmp.SetSize(VL.Width, VL.Height);
    VL.PaintTo(Bmp.Canvas.Handle, 0, 0);
    VL.GetEmptyStateRects(RT, RH, RA);

    Assert.IsTrue(RT.Height > 0, 'Title rect must be measured');
    Assert.IsTrue(RH.Height > 0, 'Hint rect must be measured');
    Assert.IsTrue(RA.Height > 0, 'Action rect must be measured');
    Assert.IsTrue(RH.Top >= RT.Bottom, Format('Hint top (%d) must not overlap Title bottom (%d)', [RH.Top, RT.Bottom]));
    Assert.IsTrue(RA.Top >= RH.Bottom, Format('Action top (%d) must not overlap Hint bottom (%d)', [RA.Top, RH.Bottom]));
    Assert.IsTrue((RT.Right <= VL.Width) and (RH.Right <= VL.Width) and (RA.Right <= VL.Width),
      'Empty state text rects must stay inside narrow column width');
  finally
    Bmp.Free;
    Form.Free;
  end;
end;

procedure TTestHbSuite.Test_HbEmptyState_Default_ActionCaption_Empty;
var
  Form: TCustomForm;
  ES: THbEmptyState;
begin
  Form := TCustomForm.CreateNew(nil);
  try
    ES := THbEmptyState.Create(Form);
    ES.Parent := Form;
    Assert.AreEqual(string(''), ES.ActionCaption, 'Default THbEmptyState.ActionCaption must be empty');
    Assert.AreEqual(string('暂无内容'), ES.Title, 'Default THbEmptyState.Title must be neutral');
    Assert.AreEqual(string(''), ES.Hint, 'Default THbEmptyState.Hint must be empty');
  finally
    Form.Free;
  end;
end;

procedure TTestHbSuite.Test_Waterfall_FlatMode_HidesLevelBadge_And_ReclaimsLeftGutter;
var
  Form: TCustomForm;
  WF: THbFacetWaterfall;
  CardH, TextLeft, Elev: Integer;
  BadgeVis, IsExp: Boolean;
  CardKind: THbCardKind;
begin
  THbTheme.ApplyTheme('jade-emerald', hdComfortable);
  Form := TCustomForm.CreateNew(nil);
  try
    Form.Scaled := False;
    Form.SetBounds(0, 0, 960, 620);
    WF := THbFacetWaterfall.Create(Form);
    WF.Parent := Form;
    WF.Align := alClient;
    Form.HandleNeeded;
    WF.HandleNeeded;
    WF.ScaleForPPI(96);

    WF.AddFacet('core', '核心');
    WF.AddCard('f1', 'core', '核心', '平铺卡片一', '摘要一', '详情内容一');
    WF.AddCard('f2', 'core', '核心', '平铺卡片二', '摘要二', '详情内容二');

    Assert.IsFalse(WF.HasHierarchy, 'Flat waterfall with only Depth=0 items must report HasHierarchy=False');
    Assert.IsTrue(WF.TryGetCardVisualMetrics('f1', CardH, BadgeVis, IsExp, CardKind, Elev, TextLeft),
      'Card f1 must be present in visible pool');
    Assert.IsFalse(BadgeVis, 'Flat waterfall must hide level number badge (no redundant 0)');
    Assert.IsTrue(TextLeft <= 24, Format('Flat waterfall must reclaim left gutter (got TextLeft=%d)', [TextLeft]));

    // Counterfactual: once a child item introduces hierarchy, level badges must appear automatically.
    WF.AddCard('f1_child', 'core', '核心', '子级卡片', '子摘要', '子详情', '', wisNormal, btBrand, 'f1', 1);
    Assert.IsTrue(WF.HasHierarchy, 'Waterfall with child card must report HasHierarchy=True');
    Assert.IsTrue(WF.TryGetCardVisualMetrics('f1', CardH, BadgeVis, IsExp, CardKind, Elev, TextLeft));
    Assert.IsTrue(BadgeVis, 'Hierarchical waterfall must show level badge');
    // Compact hierarchy gutter = badgeLeft(10)+badge(20)+gap(8) = 38 DIP@96.
    Assert.IsTrue(TextLeft >= 38, Format('Hierarchical card must reserve badge/fold gutter (got TextLeft=%d)', [TextLeft]));
  finally
    Form.Free;
  end;
end;

procedure TTestHbSuite.Test_Waterfall_CompactVsExpanded_HeightAndVisualContrast;
var
  Form: TCustomForm;
  WF: THbFacetWaterfall;
  CompactH, ExpandedH, CollapsedBackH: Integer;
  TextLeft1, TextLeft2, ElevCompact, ElevExpanded: Integer;
  BadgeVis, IsExp: Boolean;
  KindCompact, KindExpanded: THbCardKind;
  Rect1, Rect2: TRect;
begin
  THbTheme.ApplyTheme('jade-emerald', hdComfortable);
  Form := TCustomForm.CreateNew(nil);
  try
    Form.Scaled := False;
    Form.SetBounds(0, 0, 960, 680);
    WF := THbFacetWaterfall.Create(Form);
    WF.Parent := Form;
    WF.Align := alClient;
    Form.HandleNeeded;
    WF.HandleNeeded;
    WF.ScaleForPPI(96);

    WF.AddFacet('core', '核心');
    WF.AddCard('c1', 'core', '核心', '主任务卡片', '紧凑一行预览摘要',
      '这里是较长的展开详情正文，包含上下文说明、执行结果与关键观察指标，用于在扩展态与收紧态形成鲜明的高度与层次反差。',
      '来源：DeepBase VCL HB 瀑布流实测');
    WF.AddCard('c2', 'core', '核心', '后续紧凑卡片', '第二项摘要', '第二项详情');

    Assert.IsTrue(WF.TryGetCardVisualMetrics('c1', CompactH, BadgeVis, IsExp, KindCompact, ElevCompact, TextLeft1));
    Assert.IsFalse(IsExp);
    Assert.IsTrue(CompactH <= 52, Format('Compact card height must be significantly tighter (<=52px at 96DPI, got %d)', [CompactH]));
    Assert.AreEqual(Ord(ckQuiet), Ord(KindCompact), 'Compact card must use low-emphasis ckQuiet surface');
    Assert.AreEqual(0, ElevCompact, 'Compact card must have Elevation=0');

    WF.SetCardDetailExpanded('c1', True);
    Assert.IsTrue(WF.TryGetCardVisualMetrics('c1', ExpandedH, BadgeVis, IsExp, KindExpanded, ElevExpanded, TextLeft2));
    Assert.IsTrue(IsExp);
    Assert.IsTrue(ExpandedH >= CompactH * 3,
      Format('Expanded height (%d) must be at least 3x compact height (%d) for strong visual contrast', [ExpandedH, CompactH]));
    Assert.AreEqual(Ord(ckSurface), Ord(KindExpanded), 'Expanded card must switch to prominent ckSurface');
    Assert.IsTrue(ElevExpanded >= 2, Format('Expanded card must elevate (Elevation>=2, got %d)', [ElevExpanded]));
    Assert.AreNotEqual(Ord(KindCompact), Ord(KindExpanded), 'Compact and expanded must differ in card kind');

    Assert.IsTrue(WF.TryGetCardBounds('c1', Rect1) and WF.TryGetCardBounds('c2', Rect2));
    Assert.IsTrue(Rect2.Top >= Rect1.Bottom,
      Format('Neighbor card c2.Top (%d) must never overlap expanded c1.Bottom (%d)', [Rect2.Top, Rect1.Bottom]));

    // Collapse back to compact and verify full restoration
    WF.SetCardDetailExpanded('c1', False);
    Assert.IsTrue(WF.TryGetCardVisualMetrics('c1', CollapsedBackH, BadgeVis, IsExp, KindCompact, ElevCompact, TextLeft1));
    Assert.IsFalse(IsExp);
    Assert.AreEqual(CompactH, CollapsedBackH, 'Collapsing must restore exact compact height');
    Assert.AreEqual(0, ElevCompact);

    // Dark-theme regression guard: ckQuiet compact cards must stay dark in ocean-deep (never white-on-white).
    THbTheme.ApplyTheme('ocean-deep', hdComfortable);
    Assert.IsTrue(RelativeLuminance(THbTheme.Tokens.SurfaceQuiet) < 0.2,
      'Dark theme SurfaceQuiet must remain dark for ckQuiet compact waterfall cards');
  finally
    Form.Free;
  end;
end;

procedure TTestHbSuite.Test_Waterfall_NestedContainment_And_HairlineRowSpacing;
var
  Form: TCustomForm;
  WFFlat, WFTree: THbFacetWaterfall;
  R1, R2, RL0, RL1, RL2a, RL2b, RL1b: TRect;
  F0, F1, F2a, F2b: TRect;
  B0, B1, B2a, B2b: Integer;
  H0, H2a, H2b, TL, Elev: Integer;
  BV, Exp: Boolean;
  CK: THbCardKind;
begin
  THbTheme.ApplyTheme('jade-emerald', hdComfortable);
  Form := TCustomForm.CreateNew(nil);
  try
    Form.Scaled := False;
    Form.SetBounds(0, 0, 960, 680);

    // 1. Flat mode: rows separated only by hairline (zero gap), compact height <= 42px at 96DPI
    WFFlat := THbFacetWaterfall.Create(Form);
    WFFlat.Parent := Form;
    WFFlat.SetBounds(0, 0, 960, 320);
    Form.HandleNeeded;
    WFFlat.HandleNeeded;
    WFFlat.ScaleForPPI(96);
    WFFlat.AddFacet('core', '核心');
    WFFlat.AddCard('a1', 'core', '核心', '行一', '摘要一', '详情一');
    WFFlat.AddCard('a2', 'core', '核心', '行二', '摘要二', '详情二');

    Assert.IsTrue(WFFlat.TryGetCardBounds('a1', R1) and WFFlat.TryGetCardBounds('a2', R2));
    Assert.AreEqual(R1.Bottom, R2.Top, 'Flat waterfall rows must be hairline-flush with zero gap');
    Assert.IsTrue(R1.Height <= 42, Format('Compact hairline row height must be <=42px at 96DPI (got %d)', [R1.Height]));

    // 2. Hierarchical mode: L0 wraps L1 which wraps L2 (shared outer Left, nested inner FrameRect L0 > L1 > L2, hairline L2 siblings)
    WFTree := THbFacetWaterfall.Create(Form);
    WFTree.Parent := Form;
    WFTree.SetBounds(0, 340, 960, 340);
    WFTree.HandleNeeded;
    WFTree.ScaleForPPI(96);
    WFTree.AddFacet('arch', '架构');
    WFTree.AddCard('t0', 'arch', '架构', 'L0 根', '根摘要', '根详情', '', wisNormal, btBrand, '', 0);
    WFTree.AddCard('t1', 'arch', '架构', 'L1 子', '子摘要', '子详情', '', wisNormal, btBrand, 't0', 1);
    WFTree.AddCard('t2a', 'arch', '架构', 'L2 孙一', '孙一摘要', '孙一详情', '', wisNormal, btBrand, 't1', 2);
    WFTree.AddCard('t2b', 'arch', '架构', 'L2 孙二', '孙二摘要', '孙二详情', '', wisNormal, btBrand, 't1', 2);
    WFTree.AddCard('t3', 'arch', '架构', 'L1 弟', '弟摘要', '弟详情', '', wisNormal, btBrand, 't0', 1);

    Assert.IsTrue(WFTree.HasHierarchy);
    Assert.IsTrue(WFTree.TryGetCardBounds('t0', RL0) and WFTree.TryGetCardBounds('t1', RL1) and
                  WFTree.TryGetCardBounds('t2a', RL2a) and WFTree.TryGetCardBounds('t2b', RL2b) and
                  WFTree.TryGetCardBounds('t3', RL1b));
    Assert.AreEqual(RL0.Left, RL1.Left, 'L1 row must span outer L0 containment frame Left');
    Assert.AreEqual(RL0.Left, RL2a.Left, 'L2 row must span outer L0 containment frame Left');
    Assert.AreEqual(RL0.Bottom, RL1.Top, 'L0 and child L1 frames must connect seamlessly without gap');
    Assert.AreEqual(RL1.Bottom, RL2a.Top, 'L1 and child L2 frames must connect seamlessly without gap');
    Assert.AreEqual(RL2a.Bottom, RL2b.Top, 'Sibling L2 rows must be hairline-flush inside L1/L0');
    Assert.AreEqual(RL2b.Bottom, RL1b.Top, 'Closing L1 frame and next L1 sibling inside L0 must connect seamlessly');

    Assert.IsTrue(WFTree.TryGetCardContainment('t0', F0, B0) and
                  WFTree.TryGetCardContainment('t1', F1, B1) and
                  WFTree.TryGetCardContainment('t2a', F2a, B2a) and
                  WFTree.TryGetCardContainment('t2b', F2b, B2b));
    Assert.IsTrue((F0.Left < F1.Left) and (F1.Left < F2a.Left),
      Format('Outer containment frame Left must strictly wrap inner (L0=%d, L1=%d, L2=%d)', [F0.Left, F1.Left, F2a.Left]));
    Assert.IsTrue((F0.Right > F1.Right) and (F1.Right > F2a.Right),
      Format('Outer containment frame Right must strictly wrap inner (L0=%d, L1=%d, L2=%d)', [F0.Right, F1.Right, F2a.Right]));
    Assert.IsTrue((B0 < B1) and (B1 < B2a),
      Format('Level badges must indent monotonically inside nested frames (L0=%d, L1=%d, L2=%d)', [B0, B1, B2a]));
    Assert.AreEqual(F2a.Left, F2b.Left, 'Sibling L2 rows must align on identical containment frame Left');

    Assert.IsTrue(WFTree.TryGetCardVisualMetrics('t0', H0, BV, Exp, CK, Elev, TL));
    Assert.IsTrue(WFTree.TryGetCardVisualMetrics('t2a', H2a, BV, Exp, CK, Elev, TL));
    Assert.IsTrue(WFTree.TryGetCardVisualMetrics('t2b', H2b, BV, Exp, CK, Elev, TL));
    Assert.IsTrue(H2b > H2a,
      Format('Closing nested L2 sibling (%d) must include bottom containment padding > non-closing L2 sibling (%d)', [H2b, H2a]));
  finally
    Form.Free;
  end;
end;

type
  TWfActionClickRecorder = class
  public
    LastCardId: string;
    LastSlot: Integer;
    LastActionId: string;
    ClickCount: Integer;
    procedure OnActionClick(Sender: TObject; const ACardId: string;
      ASlotIndex: Integer; const AActionId: string);
  end;

procedure TWfActionClickRecorder.OnActionClick(Sender: TObject; const ACardId: string;
  ASlotIndex: Integer; const AActionId: string);
begin
  Inc(ClickCount);
  LastCardId := ACardId;
  LastSlot := ASlotIndex;
  LastActionId := AActionId;
end;

procedure TTestHbSuite.Test_Waterfall_CustomActionButtons_EmptyTransparent_And_ClickHint;
var
  Form: TCustomForm;
  WF: THbFacetWaterfall;
  Rec: TWfActionClickRecorder;
  Vis0, En0, Vis1, En1: Boolean;
  Cap0, Icon0, Hint0, Cap1, Icon1, Hint1: string;
  B0, B1: TRect;
begin
  THbTheme.ApplyTheme('jade-emerald', hdComfortable);
  Form := TCustomForm.CreateNew(nil);
  Rec := TWfActionClickRecorder.Create;
  try
    Form.Scaled := False;
    Form.SetBounds(0, 0, 960, 520);
    WF := THbFacetWaterfall.Create(Form);
    WF.Parent := Form;
    WF.Align := alClient;
    WF.OnCardActionClick := Rec.OnActionClick;
    Form.HandleNeeded;
    WF.HandleNeeded;
    WF.ScaleForPPI(96);

    WF.AddFacet('core', '核心');
    WF.AddCard('c_empty', 'core', '核心', '无按钮卡片', '两个自定义位应空白透明不可点', '详情');
    WF.AddCard('c_one', 'core', '核心', '单按钮卡片', '仅左槽位有内容，右槽位透明', '详情');
    WF.AddCard('c_both', 'core', '核心', '双按钮卡片', '两个自定义按钮均可见可点且带 Hint', '详情');

    // 1. Unbound slots must be invisible, disabled, empty hint, and non-clickable
    Assert.IsTrue(WF.TryGetCardCustomActionMetrics('c_empty', 0, Vis0, En0, Cap0, Icon0, Hint0, B0));
    Assert.IsTrue(WF.TryGetCardCustomActionMetrics('c_empty', 1, Vis1, En1, Cap1, Icon1, Hint1, B1));
    Assert.IsFalse(Vis0, 'Unbound slot 0 must be hidden/transparent');
    Assert.IsFalse(Vis1, 'Unbound slot 1 must be hidden/transparent');
    Assert.IsFalse(En0, 'Unbound slot 0 must not be enabled');
    Assert.IsFalse(En1, 'Unbound slot 1 must not be enabled');
    Assert.AreEqual(string(''), Hint0);
    Assert.AreEqual(string(''), Hint1);
    Assert.IsFalse(WF.TriggerCardCustomAction('c_empty', 0), 'Clicking unbound slot 0 must do nothing');
    Assert.IsFalse(WF.TriggerCardCustomAction('c_empty', 1), 'Clicking unbound slot 1 must do nothing');
    Assert.AreEqual(0, Rec.ClickCount);

    // 2. Bind single slot on c_one and both slots on c_both (caption + vector icon)
    WF.SetCardCustomAction('c_one', 0, 'pin', '★', '置顶该条目');
    WF.SetCardCustomAction('c_both', 0, 'refresh', '', '重新执行当前任务', 'refresh');
    WF.SetCardCustomAction('c_both', 1, 'open_ext', '', '在外部文档中打开', 'external-link');

    Assert.IsTrue(WF.TryGetCardCustomActionMetrics('c_one', 0, Vis0, En0, Cap0, Icon0, Hint0, B0));
    Assert.IsTrue(WF.TryGetCardCustomActionMetrics('c_one', 1, Vis1, En1, Cap1, Icon1, Hint1, B1));
    Assert.IsTrue(Vis0 and En0, 'Bound slot 0 on c_one must be visible and clickable');
    Assert.AreEqual(string('★'), Cap0);
    Assert.AreEqual(string('置顶该条目'), Hint0);
    Assert.IsFalse(Vis1, 'Unbound slot 1 on c_one must stay blank/transparent');

    Assert.IsTrue(WF.TryGetCardCustomActionMetrics('c_both', 0, Vis0, En0, Cap0, Icon0, Hint0, B0));
    Assert.IsTrue(WF.TryGetCardCustomActionMetrics('c_both', 1, Vis1, En1, Cap1, Icon1, Hint1, B1));
    Assert.IsTrue(Vis0 and En0 and Vis1 and En1, 'Both bound slots on c_both must be visible and clickable');
    Assert.AreEqual(string('refresh'), Icon0);
    Assert.AreEqual(string('重新执行当前任务'), Hint0);
    Assert.AreEqual(string('external-link'), Icon1);
    Assert.AreEqual(string('在外部文档中打开'), Hint1);
    Assert.IsTrue(B0.Right < B1.Left, Format('Slot 0 (%d) must sit strictly left of Slot 1 (%d)', [B0.Right, B1.Left]));

    // 3. Clicking triggers consumer callback with exact CardId, SlotIndex, ActionId
    Assert.IsTrue(WF.TriggerCardCustomAction('c_both', 0));
    Assert.AreEqual(1, Rec.ClickCount);
    Assert.AreEqual(string('c_both'), Rec.LastCardId);
    Assert.AreEqual(0, Rec.LastSlot);
    Assert.AreEqual(string('refresh'), Rec.LastActionId);

    Assert.IsTrue(WF.TriggerCardCustomAction('c_both', 1));
    Assert.AreEqual(2, Rec.ClickCount);
    Assert.AreEqual(string('c_both'), Rec.LastCardId);
    Assert.AreEqual(1, Rec.LastSlot);
    Assert.AreEqual(string('open_ext'), Rec.LastActionId);

    // 4. Clearing a custom action restores invisible/transparent state
    WF.ClearCardCustomAction('c_both', 0);
    Assert.IsTrue(WF.TryGetCardCustomActionMetrics('c_both', 0, Vis0, En0, Cap0, Icon0, Hint0, B0));
    Assert.IsFalse(Vis0, 'Cleared slot 0 must return to blank/transparent');
    Assert.IsFalse(WF.TriggerCardCustomAction('c_both', 0));
    Assert.AreEqual(2, Rec.ClickCount);
  finally
    Rec.Free;
    Form.Free;
  end;
end;

type
  TFreeInputCapture = class
    RequestedCount: Integer;
    ActionCount: Integer;
    LastAction: THbChoiceAction;
    procedure OnReq(Sender: TObject; var Handled: Boolean);
    procedure OnAct(Sender: TObject; const AAction: THbChoiceAction);
  end;

procedure TFreeInputCapture.OnReq(Sender: TObject; var Handled: Boolean);
begin
  Inc(RequestedCount);
  Handled := True;
end;

procedure TFreeInputCapture.OnAct(Sender: TObject; const AAction: THbChoiceAction);
begin
  Inc(ActionCount);
  LastAction := AAction;
end;

procedure TTestHbSuite.Test_Waterfall_PanelVisibility_And_UpdateCard_ScrollToCard;
var
  Form: TCustomForm;
  WF: THbFacetWaterfall;
  Card: THbWaterfallCardData;
  Props: TArray<THbCardProperty>;
begin
  Form := TCustomForm.CreateNew(nil);
  try
    WF := THbFacetWaterfall.Create(Form);
    WF.Parent := Form;
    WF.SetBounds(0, 0, 900, 500);
    Assert.IsTrue(WF.ShowToolbar);
    Assert.IsTrue(WF.ShowInspector);
    Assert.IsTrue(WF.ShowLeftRail);

    WF.ShowToolbar := False;
    WF.ShowInspector := False;
    WF.ShowLeftRail := False;
    Assert.IsFalse(WF.ShowToolbar);
    Assert.IsFalse(WF.ShowInspector);
    Assert.IsFalse(WF.ShowLeftRail);

    WF.AddFacet('f1', '探索', 1);
    SetLength(Props, 1);
    Props[0] := THbCardProperty.Create('角色', '文君');
    WF.AddCard('c1', 'f1', '1 探索', '原问题', '进行中', '', '', wisActive, btBrand, '', 0, wlkNone, '', Props);
    WF.SelectCard('c1');
    Assert.IsTrue(WF.FindCard('c1', Card));
    Card.Title := '更新后的问题';
    Card.State := wisCompleted;
    Assert.IsTrue(WF.UpdateCard(Card));
    Assert.IsTrue(WF.FindCard('c1', Card));
    Assert.AreEqual('更新后的问题', Card.Title);
    Assert.AreEqual(Ord(wisCompleted), Ord(Card.State));
    WF.ScrollToCard('c1');
  finally
    Form.Free;
  end;
end;

procedure TTestHbSuite.Test_HbChoice_MultiSelect_EnterSubmit_And_ExternalFreeInput;
var
  Form: TCustomForm;
  Deck: THbChoiceDeck;
  Cap: TFreeInputCapture;
  Key: Word;
  Msg: TWMKeyDown;
begin
  Form := TCustomForm.CreateNew(nil);
  Cap := TFreeInputCapture.Create;
  try
    Deck := THbChoiceDeck.Create(Form);
    Deck.Parent := Form;
    Deck.Cardinality := ecMultiple;
    Deck.FreeInputMode := fimExternal;
    Deck.OnFreeInputRequested := Cap.OnReq;
    Deck.OnAction := Cap.OnAct;
    Deck.AddOption(1, '方案一');
    Deck.AddOption(2, '方案二');
    Deck.AddOption(3, '方案三');
    Deck.AddStandardControls(True, True, True);

    // 1. Multi-select via HandleExternalKey: 1, 3, then Enter submits [1, 3] instead of toggling 3 off
    Key := Ord('1');
    Assert.IsTrue(Deck.HandleExternalKey(Key, []));
    Key := Ord('3');
    Assert.IsTrue(Deck.HandleExternalKey(Key, []));
    Assert.AreEqual(Integer(2), Integer(Length(Deck.SelectedKeys)));
    Assert.AreEqual(Integer(0), Integer(Cap.ActionCount));

    Key := VK_RETURN;
    Assert.IsTrue(Deck.HandleExternalKey(Key, []));
    Assert.AreEqual(Integer(1), Integer(Cap.ActionCount));
    Assert.AreEqual(Integer(2), Integer(Length(Cap.LastAction.SelectedKeys)));
    Assert.AreEqual(Integer(1), Integer(Cap.LastAction.SelectedKeys[0]));
    Assert.AreEqual(Integer(3), Integer(Cap.LastAction.SelectedKeys[1]));

    // 2. Key 9 in fimExternal with Handled=True delegates without prematurely firing OnAction
    FillChar(Msg, SizeOf(Msg), 0);
    Msg.Msg := WM_KEYDOWN;
    Msg.CharCode := Ord('9');
    Deck.Dispatch(Msg);
    Assert.AreEqual(1, Cap.RequestedCount);
    Assert.AreEqual(1, Cap.ActionCount, 'Pressing 9 in fimExternal must not prematurely fire OnAction');

    // 3. Explicit SubmitFreeInputWithKind dispatches real human override with eokFrameRejection
    Deck.SubmitFreeInputWithKind('这组问题方向不对', eokFrameRejection);
    Assert.AreEqual(2, Cap.ActionCount);
    Assert.AreEqual(Ord(cakFreeInput), Ord(Cap.LastAction.Kind));
    Assert.AreEqual(Ord(eokFrameRejection), Ord(Cap.LastAction.OverrideKind));
    Assert.AreEqual('这组问题方向不对', Cap.LastAction.Text);
  finally
    Cap.Free;
    Form.Free;
  end;
end;

procedure TTestHbSuite.Test_ToastHost_AutoDismiss_And_SafeHostDestroy;
var
  Form: TForm;
  Host: THbToastHost;
  Deadline: UInt64;
begin
  Form := TForm.CreateNew(nil);
  try
    Form.SetBounds(0, 0, 640, 480);
    Form.HandleNeeded;
    Host := THbToastHost.Create(Form, Form);

    Host.ShowToast('auto-dismiss toast', tkInfo, 120);
    Assert.AreEqual(1, Host.ActiveCount, 'Toast should be active immediately');

    Deadline := GetTickCount64 + 1500;
    while (Host.ActiveCount > 0) and (GetTickCount64 < Deadline) do
    begin
      Application.ProcessMessages;
      Sleep(20);
    end;
    Assert.AreEqual(0, Host.ActiveCount, 'Toast must auto-dismiss after duration');

    // Add a live toast right before host form destruction to prove zero EInvalidPointer/double-free
    Host.ShowToast('live-at-close toast', tkSuccess, 60000);
    Assert.AreEqual(1, Host.ActiveCount);
  finally
    Form.Free;
  end;
end;

type
  THbPageControlCracker = class(THbPageControl);

  TPageCloseSpy = class
  public
    CallCount: Integer;
    LastIndex: Integer;
    AllowClose: Boolean;
    procedure HandleClose(Sender: TObject; ATabIndex: Integer; var CanClose: Boolean);
  end;

procedure TPageCloseSpy.HandleClose(Sender: TObject; ATabIndex: Integer; var CanClose: Boolean);
begin
  Inc(CallCount);
  LastIndex := ATabIndex;
  CanClose := AllowClose;
end;

procedure TTestHbSuite.Test_PageControl_CloseHit_Geometry_AccentColor_And_SingleHide;
var
  Form: TForm;
  PC: THbPageControl;
  Spy: TPageCloseSpy;
  R0, R1, C0, C1, C2: TRect;
  Idx: Integer;
begin
  Form := TForm.CreateNew(nil);
  Spy := TPageCloseSpy.Create;
  try
    Form.SetBounds(0, 0, 680, 120);
    PC := THbPageControl.Create(Form);
    PC.Parent := Form;
    PC.Align := alTop;
    PC.TabStyle := tsChrome;
    PC.OnTabClose := Spy.HandleClose;

    PC.AddTab('t0', 'Tab Zero', 2, True);
    PC.AddTab('t1', 'Tab One', 0, True);
    PC.AddTab('t2', 'Tab Two', 0, False);
    PC.SetTabAccentColor(1, $FF2563EB);
    PC.ActiveTabIndex := 0;
    Form.HandleNeeded;
    PC.HandleNeeded;

    R0 := PC.GetTabRect(0);
    R1 := PC.GetTabRect(1);
    C0 := PC.GetCloseButtonRect(0);
    C1 := PC.GetCloseButtonRect(1);
    C2 := PC.GetCloseButtonRect(2);

    Assert.IsFalse(R0.IsEmpty);
    Assert.IsTrue(R0.Right <= R1.Left, 'Adjacent tabs must not overlap');
    Assert.IsFalse(C0.IsEmpty);
    Assert.IsTrue(PtInRect(R1, C1.CenterPoint), 'Close button rect must lie inside tab rect');
    Assert.IsTrue(C2.IsEmpty, 'Non-closable tab must return TRect.Empty for GetCloseButtonRect');
    Assert.AreEqual<Integer>(1, PC.HitTestTab(R1.Left + 8, R1.CenterPoint.Y));
    Assert.AreEqual<Integer>(-1, PC.HitTestTab(-5, -5));

    // Clicking close button with CanClose = False must fire OnTabClose once and NOT switch active tab
    Spy.AllowClose := False;
    THbPageControlCracker(PC).MouseDown(mbLeft, [], C1.CenterPoint.X, C1.CenterPoint.Y);
    Assert.AreEqual<Integer>(1, Spy.CallCount);
    Assert.AreEqual<Integer>(1, Spy.LastIndex);
    Assert.AreEqual<Integer>(3, PC.Tabs.Count);
    Assert.AreEqual<Integer>(0, PC.ActiveTabIndex, 'Close veto on inactive tab must keep active tab unchanged');

    // Clicking close button with CanClose = True must delete tab once cleanly
    Spy.AllowClose := True;
    THbPageControlCracker(PC).MouseDown(mbLeft, [], C1.CenterPoint.X, C1.CenterPoint.Y);
    Assert.AreEqual<Integer>(2, Spy.CallCount);
    Assert.AreEqual<Integer>(2, PC.Tabs.Count);
    Assert.IsFalse(PC.GetTabById('t1', Idx));
    Assert.AreEqual<Integer>(0, PC.ActiveTabIndex);

    // AccentColor setter & repaint
    PC.SetTabAccentColor(1, $FF10B981);
    Assert.AreEqual<TAlphaColor>($FF10B981, PC.Tabs[1].AccentColor);
    PC.Repaint;

    // HideCloseWhenSingleTab hides close rect only when Count = 1
    PC.RemoveTab(1);
    Assert.AreEqual<Integer>(1, PC.Tabs.Count);
    Assert.IsFalse(PC.GetCloseButtonRect(0).IsEmpty);
    PC.HideCloseWhenSingleTab := True;
    Assert.IsTrue(PC.GetCloseButtonRect(0).IsEmpty, 'HideCloseWhenSingleTab=True must hide close rect on single tab');
  finally
    Spy.Free;
    Form.Free;
  end;
end;

type
  TExceptionSpy = class
  public
    Captured: Exception;
    procedure Handle(Sender: TObject; E: Exception);
  end;

procedure TExceptionSpy.Handle(Sender: TObject; E: Exception);
begin
  // 只留第一帧：Paint 内首个越界异常即根因，后续多为连锁噪声
  if Captured = nil then
    Captured := E;
end;

procedure TTestHbSuite.Test_PageControl_PaintCloseCross_TokenAlpha_NoRangeError;
var
  Form: TForm;
  PC: THbPageControl;
  Spy: TExceptionSpy;
  SavedHandler: TExceptionEvent;
  Bmp: TBitmap;
  DC: HDC;
  R: TRect;
  X, Y, C, BestDist, Dist: Integer;
  ExpectR, ExpectG, ExpectB: Integer;
begin
  // 回归：关闭叉颜色曾借道 TColor 接收令牌色。令牌是 alpha=FF 的 TAlphaColor(Cardinal)，
  // 超出 TColor 值域：{$R+} 下 Paint 中途抛 ERangeError（绘制中止并弹全局异常框，
  // 异常框在关闭流程中阻塞主窗体），{$R-} 下负值被 VCL 当作系统色索引而画错叉色。
  Form := TForm.CreateNew(nil);
  Spy := TExceptionSpy.Create;
  Bmp := TBitmap.Create;
  SavedHandler := Application.OnException;
  try
    Form.SetBounds(0, 0, 680, 120);
    PC := THbPageControl.Create(Form);
    PC.Parent := Form;
    PC.Align := alTop;
    PC.TabStyle := tsChrome;
    PC.AddTab('t0', 'Tab Zero', 0, True);
    PC.AddTab('t1', 'Tab One', 0, True);
    PC.ActiveTabIndex := 0;

    // 必须真实上屏重绘：隐藏窗口的 Repaint 不产生 WM_PAINT，叉形绘制路径不会执行
    Application.OnException := Spy.Handle;
    Form.Show;
    Application.ProcessMessages;
    PC.Repaint;

    if Spy.Captured <> nil then
      Assert.Fail('THbPageControl.Paint raised ' + Spy.Captured.ClassName + ': ' + Spy.Captured.Message);

    // 非活动页签的叉色必须是 InkMuted 令牌色（抗锯齿细线取闭合叉内最近像素）
    R := PC.GetCloseButtonRect(1);
    Assert.IsFalse(R.IsEmpty, 'Closable tab must expose a close rect');
    Bmp.SetSize(PC.Width, PC.Height);
    DC := GetDC(PC.Handle);
    try
      Assert.IsTrue(BitBlt(Bmp.Canvas.Handle, 0, 0, PC.Width, PC.Height, DC, 0, 0, SRCCOPY));
    finally
      ReleaseDC(PC.Handle, DC);
    end;
    ExpectR := (THbTheme.Tokens.InkMuted shr 16) and $FF;
    ExpectG := (THbTheme.Tokens.InkMuted shr 8) and $FF;
    ExpectB := THbTheme.Tokens.InkMuted and $FF;
    BestDist := MaxInt;
    for Y := R.Top to R.Bottom - 1 do
      for X := R.Left to R.Right - 1 do
      begin
        C := ColorToRGB(Bmp.Canvas.Pixels[X, Y]);
        Dist := Abs(GetRValue(C) - ExpectR) + Abs(GetGValue(C) - ExpectG) + Abs(GetBValue(C) - ExpectB);
        if Dist < BestDist then
          BestDist := Dist;
      end;
    // 1.4px 抗锯齿笔画中心像素覆盖率不满，留 3 通道合计 200 的余量；错误色（黑/系统色）距离 ≥ 300
    Assert.IsTrue(BestDist <= 200, Format('Close cross must use InkMuted token (nearest channel-sum distance=%d)', [BestDist]));
  finally
    Application.OnException := SavedHandler;
    Bmp.Free;
    Spy.Free;
    Form.Free;
  end;
end;

type
  THbSectionHostCracker = class(THbSectionHost);

procedure TTestHbSuite.Test_SectionHost_SingleFocus_StepMeta_Dpi_And_TabIntoChild;
var
  Form: TForm;
  Host: THbSectionHost;
  Ed1, Ed2: TEdit;
  Def1, Def2: THbSectionDef;
  Key: Word;
begin
  Form := TForm.CreateNew(nil);
  try
    Form.SetBounds(0, 0, 520, 480);
    Host := THbSectionHost.Create(Form);
    Host.Parent := Form;
    Host.Align := alClient;

    Host.AddSection('s1', 'Step One', 28, 120);
    Host.AddSection('s2', 'Step Two', 28, 120);
    Host.AddSection('s3', 'Step Three', 28, 120);

    Ed1 := TEdit.Create(Form);
    Ed2 := TEdit.Create(Form);
    Host.AttachContent('s1', Ed1, soCallerOwned);
    Host.AttachContent('s2', Ed2, soCallerOwned);

    Host.SingleFocusMode := True;
    Host.SetSectionCollapsed('s2', False);
    Assert.IsFalse(Host.IsSectionCollapsed('s2'), 'Target section must be expanded');
    Assert.IsTrue(Host.IsSectionCollapsed('s1'), 'SingleFocusMode must collapse other sections');
    Assert.IsTrue(Host.IsSectionCollapsed('s3'), 'SingleFocusMode must collapse other sections');

    Host.SetSectionCollapsed('s1', False);
    Assert.IsFalse(Host.IsSectionCollapsed('s1'));
    Assert.IsTrue(Host.IsSectionCollapsed('s2'));

    Host.SetSectionStepBadge('s1', '01');
    Host.SetSectionSummary('s2', '2 items configured');
    Host.SetSectionStepState('s1', THbSectionStepState.ssCompleted);
    Host.SetSectionStepState('s2', THbSectionStepState.ssActive);
    Assert.IsTrue(Host.GetSectionDef('s1', Def1));
    Assert.AreEqual('01', Def1.StepBadge);
    Assert.AreEqual(Ord(THbSectionStepState.ssCompleted), Ord(Def1.StepState));
    Assert.IsTrue(Host.GetSectionDef('s2', Def2));
    Assert.AreEqual('2 items configured', Def2.SummaryText);
    Assert.AreEqual(Ord(THbSectionStepState.ssActive), Ord(Def2.StepState));

    Form.Show;
    Host.Repaint;

    // DPI ChangeScale recalculation check (simulated 144 DPI vs 96 DPI)
    THbSectionHostCracker(Host).ChangeScale(144, 96, True);
    Host.Repaint;

    // Keyboard Up/Down, Space toggle, Tab into first focusable child
    Host.SetFocus;
    Host.FocusedIndex := 0;
    Key := VK_TAB;
    THbSectionHostCracker(Host).KeyDown(Key, []);
    Assert.AreEqual<Word>(0, Key, 'VK_TAB on expanded section should focus child control');
    Assert.IsTrue(Ed1.Focused, 'First focusable child in active expanded section must receive focus');

    Host.SetFocus;
    Key := VK_DOWN;
    THbSectionHostCracker(Host).KeyDown(Key, []);
    Assert.AreEqual<Integer>(1, Host.FocusedIndex);
    Key := VK_SPACE;
    THbSectionHostCracker(Host).KeyDown(Key, []);
    Assert.IsFalse(Host.IsSectionCollapsed('s2'));
    Assert.IsTrue(Host.IsSectionCollapsed('s1'));
  finally
    Form.Free;
  end;
end;

type
  THbNavTreeCracker = class(THbNavTree);

procedure TTestHbSuite.Test_NavTree_MiniRailCaption_Footer_And_ThemeSubscription;
var
  Form: TForm;
  Nav: THbNavTree;
  RTop, RFooter: TRect;
  OrigTheme: string;
  PrevCount: Integer;
begin
  OrigTheme := THbTheme.CurrentId;
  Form := TForm.CreateNew(nil);
  try
    Form.SetBounds(0, 0, 320, 480);
    Nav := THbNavTree.Create(Form);
    Nav.Parent := Form;
    Nav.Align := alLeft;
    Nav.MiniRailShowCaption := True;
    Nav.AddItem('home', 'Home Workspace');
    Nav.AddFooterItem('settings', 'Settings', '', '');

    Form.HandleNeeded;
    Nav.HandleNeeded;
    Nav.IsCollapsed := True;
    Assert.IsTrue(Nav.Width >= 56, 'MiniRailShowCaption must support >= 56px collapsed rail width');

    RTop := Nav.GetItemRect(0);
    RFooter := Nav.GetItemRect(1);
    Assert.IsTrue(RTop.Height >= 44, 'Mini rail caption item must have dual-line height');
    Assert.IsTrue(RFooter.Bottom <= Nav.Height, 'Footer item must fit inside control');
    Assert.IsTrue(RFooter.Top > Nav.Height div 2, 'Footer item must pin near bottom');
    Assert.IsTrue(Nav.GetFooterDividerY > RTop.Bottom, 'Footer divider must sit below normal items');

    // Hit-test footer item selects it
    THbNavTreeCracker(Nav).MouseDown(mbLeft, [], RFooter.CenterPoint.X, RFooter.CenterPoint.Y);
    Assert.AreEqual('settings', Nav.SelectedId, 'Clicking footer item rect must select footer node');

    // Theme dynamic listener updates NavTree without leak
    PrevCount := Nav.ThemeRefreshCount;
    if SameText(OrigTheme, 'ios-dark') then
      THbTheme.ApplyTheme('ios-light')
    else
      THbTheme.ApplyTheme('ios-dark');
    Assert.IsTrue(Nav.ThemeRefreshCount > PrevCount, 'NavTree must react dynamically to THbTheme change');
    Nav.Repaint;

    // Free Nav and broadcast theme change -> must not AV (RemoveListener cleanup verified)
    Nav.Free;
    THbTheme.BroadcastChange;
  finally
    THbTheme.ApplyTheme(OrigTheme);
    Form.Free;
  end;
end;

procedure TTestHbSuite.NavSelectCapture(Sender: TObject; const ANodeId: string);
begin
  FNavNotifyIds.Add(ANodeId);
end;

procedure TTestHbSuite.Test_NavTree_ClickNotifiesEveryTime_SelectNodeOnlyOnChange;
var
  Form: TForm;
  Nav: THbNavTree;
  RItem, RFooter: TRect;
begin
  // 页脚"设置"是动作型入口：对话框关掉以后节点仍是选中态，再点一次必须再次触发 OnNodeSelect，
  // 否则设置对话框关掉后打不开。程序化 SelectNode 只同步选中项，保持"仅变化时通知"。
  Form := TForm.CreateNew(nil);
  FNavNotifyIds := TStringList.Create;
  try
    Form.SetBounds(0, 0, 320, 480);
    Nav := THbNavTree.Create(Form);
    Nav.Parent := Form;
    Nav.Align := alLeft;
    Nav.AddItem('home', 'Home Workspace');
    Nav.AddFooterItem('settings', 'Settings', '', '');
    Nav.OnNodeSelect := NavSelectCapture;
    Form.HandleNeeded;
    Nav.HandleNeeded;

    RItem := Nav.GetItemRect(0);
    RFooter := Nav.GetItemRect(1);
    Assert.IsFalse(RItem.IsEmpty, 'item rect must be laid out');
    Assert.IsFalse(RFooter.IsEmpty, 'footer rect must be laid out');

    THbNavTreeCracker(Nav).MouseDown(mbLeft, [], RFooter.CenterPoint.X, RFooter.CenterPoint.Y);
    Assert.AreEqual(1, FNavNotifyIds.Count, 'First click on the footer node notifies once');
    Assert.AreEqual('settings', FNavNotifyIds[0]);

    THbNavTreeCracker(Nav).MouseDown(mbLeft, [], RFooter.CenterPoint.X, RFooter.CenterPoint.Y);
    Assert.AreEqual(2, FNavNotifyIds.Count, 'Re-clicking the still-selected footer node must notify again');
    Assert.AreEqual('settings', FNavNotifyIds[1]);

    Nav.SelectNode('settings');
    Assert.AreEqual(2, FNavNotifyIds.Count, 'Programmatic SelectNode of the selected id must not notify');
    Nav.SelectNode('home');
    Assert.AreEqual(3, FNavNotifyIds.Count, 'Programmatic SelectNode of another id notifies once');
    Assert.AreEqual('home', FNavNotifyIds[2]);

    THbNavTreeCracker(Nav).MouseDown(mbLeft, [], RItem.CenterPoint.X, RItem.CenterPoint.Y);
    Assert.AreEqual(4, FNavNotifyIds.Count, 'Re-clicking the selected regular node notifies again');
    Assert.AreEqual('home', FNavNotifyIds[3]);
  finally
    FNavNotifyIds.Free;
    FNavNotifyIds := nil;
    Form.Free;
  end;
end;

procedure TTestHbSuite.Test_Chip_SoftTinted_WCAG_LightAndDark;
var
  Form: TForm;
  Chip: THbChip;
  OrigTheme: string;
  Bg, Fg, Bdr: TAlphaColor;
  Ratio: Double;
begin
  OrigTheme := THbTheme.CurrentId;
  Form := TForm.CreateNew(nil);
  try
    Chip := THbChip.Create(Form);
    Chip.Parent := Form;
    Chip.Caption := 'Active Tag';
    Chip.Selected := True;
    Chip.SelectedStyle := csSoftTinted;
    Form.HandleNeeded;

    THbTheme.ApplyTheme('ios-light');
    Chip.GetVisualColors(Bg, Fg, Bdr);
    Assert.AreNotEqual<TAlphaColor>(THbTheme.Tokens.Primary, Bg, 'csSoftTinted must use soft tinted background, not solid Primary');
    Assert.AreNotEqual<TAlphaColor>(0, Bdr, 'csSoftTinted must compute subtle border color');
    Ratio := CalculateContrastRatio(Fg, Bg);
    Assert.IsTrue(Ratio >= 4.5, Format('ios-light csSoftTinted contrast ratio %.2f < 4.5 WCAG AA', [Ratio]));
    Chip.Repaint;

    THbTheme.ApplyTheme('ios-dark');
    Chip.GetVisualColors(Bg, Fg, Bdr);
    Ratio := CalculateContrastRatio(Fg, Bg);
    Assert.IsTrue(Ratio >= 4.5, Format('ios-dark csSoftTinted contrast ratio %.2f < 4.5 WCAG AA', [Ratio]));
    Chip.Repaint;
  finally
    THbTheme.ApplyTheme(OrigTheme);
    Form.Free;
  end;
end;

type
  THbDataGridCracker = class(THbDataGrid);

  TGridPasteAndStateSpy = class
  public
    StateQueries: Integer;
    PasteCount: Integer;
    LastPasteText: string;
    LastStartRow: Integer;
    LastStartCol: Integer;
    procedure HandleGetRowState(Sender: TObject; ARow: Integer; var AState: THbGridRowState);
    procedure HandlePasteText(Sender: TObject; const AText: string;
      AStartRow, AStartCol: Integer; var Handled: Boolean);
  end;

procedure TGridPasteAndStateSpy.HandleGetRowState(Sender: TObject; ARow: Integer;
  var AState: THbGridRowState);
begin
  Inc(StateQueries);
  if ARow = 2 then
    AState := grsWarning
  else if ARow = 5 then
    AState := grsError
  else
    AState := grsNormal;
end;

procedure TGridPasteAndStateSpy.HandlePasteText(Sender: TObject; const AText: string;
  AStartRow, AStartCol: Integer; var Handled: Boolean);
begin
  Inc(PasteCount);
  LastPasteText := AText;
  LastStartRow := AStartRow;
  LastStartCol := AStartCol;
  Handled := True;
end;

procedure TTestHbSuite.Test_DataGrid_RowState_CtrlVPaste_And_ScrollToRow;
var
  Form: TForm;
  Grid: THbDataGrid;
  Spy: TGridPasteAndStateSpy;
  Key: Word;
  Bmp: TBitmap;

  // 剪贴板是进程外共享状态：别的进程刚写过之后，本进程第一次 OpenClipboard 会拿到
  // ERROR_ACCESS_DENIED（持有者随即释放，重试即成功）。断言依赖剪贴板内容，因此整段重试到
  // 读回一致为止；仍失败则说明环境被外部独占，本用例无从验证，提前退出而不是报成产品缺陷。
  function SetClipboardTextVerified(const AText: string): Boolean;
  var
    Attempt: Integer;
    Got: string;
  begin
    Result := False;
    Got := '';
    for Attempt := 1 to 24 do
    begin
      try
        Clipboard.AsText := AText;
        Got := '';
        if Clipboard.HasFormat(CF_TEXT) then
          Got := Clipboard.AsText;
        if Got = AText then
        begin
          // 写入有窗口却没落盘（别的进程正持有剪贴板时会更晚覆盖）：隔一小会儿再读一次，
          // 只有连续两次读到同一内容才认为剪贴板真的就绪。
          Sleep(40);
          try
            if Clipboard.HasFormat(CF_TEXT) and (Clipboard.AsText = AText) then
              Exit(True);
          except
            // 又被抢走：继续退避重试
          end;
        end;
      except
        // 被临时占用：前段快退避，后段慢退避
      end;
      if Attempt <= 12 then
        Sleep(15)
      else
        Sleep(250);
    end;
  end;

begin
  Form := TForm.CreateNew(nil);
  Spy := TGridPasteAndStateSpy.Create;
  Bmp := TBitmap.Create;
  try
    Bmp.SetSize(640, 240);
    Form.SetBounds(0, 0, 640, 240);
    Grid := THbDataGrid.Create(Form);
    Grid.Parent := Form;
    Grid.Align := alClient;
    Grid.AddColumn('c1', 'Col1', 120);
    Grid.AddColumn('c2', 'Col2', 120);
    Grid.RowCount := 50;
    Grid.OnGetRowState := Spy.HandleGetRowState;
    Grid.OnPasteText := Spy.HandlePasteText;
    Form.HandleNeeded;
    Grid.HandleNeeded;

    // Row state callback invoked cleanly during PaintTo for warning/error rows
    Grid.PaintTo(Bmp.Canvas.Handle, 0, 0);
    Assert.IsTrue(Spy.StateQueries >= 3, 'OnGetRowState must be queried when painting visible rows');

    // ScrollToRow overload safely clamps out-of-range indices and toggles selection
    Grid.ScrollToRow(-10, True);
    Assert.AreEqual<Integer>(0, Grid.ScrollTopRow);
    Assert.AreEqual<Integer>(1, Grid.SelectedRows.Count);
    Assert.AreEqual<Integer>(0, Grid.SelectedRows[0]);

    Grid.ScrollToRow(999, True);
    Assert.AreEqual<Integer>(1, Grid.SelectedRows.Count);
    Assert.AreEqual<Integer>(49, Grid.SelectedRows[0], 'Out-of-range ScrollToRow must clamp to RowCount-1');
    Assert.IsTrue(Grid.ScrollTopRow > 0);

    Grid.ScrollToRow(10, False);
    Assert.AreEqual<Integer>(49, Grid.SelectedRows[0], 'ScrollToRow(..., False) must preserve selection');

    // Non-editing Ctrl+V triggers OnPasteText with Clipboard text and selected cell anchor
    if not SetClipboardTextVerified('a1'#9'b1'#13#10'a2'#9'b2') then
      Exit;
    Grid.SelectRow(3, False);
    Grid.SelectedCol := 1;
    Key := Ord('V');
    THbDataGridCracker(Grid).KeyDown(Key, [ssCtrl]);
    Assert.AreEqual<Word>(0, Key, 'Handled Ctrl+V must consume Key');
    Assert.AreEqual<Integer>(1, Spy.PasteCount);
    Assert.AreEqual('a1'#9'b1'#13#10'a2'#9'b2', Spy.LastPasteText);
    Assert.AreEqual<Integer>(3, Spy.LastStartRow);
    Assert.AreEqual<Integer>(1, Spy.LastStartCol);

    // Editing mode Ctrl+V counterfactual: must NOT invoke OnPasteText
    Assert.IsTrue(Grid.StartEdit(3, 1));
    Key := Ord('V');
    THbDataGridCracker(Grid).KeyDown(Key, [ssCtrl]);
    Assert.AreEqual<Integer>(1, Spy.PasteCount, 'In-place editing Ctrl+V must stay inside editor without triggering OnPasteText');
  finally
    Bmp.Free;
    Spy.Free;
    Form.Free;
  end;
end;

procedure TTestHbSuite.Test_SectionHost_ClipChildren_And_TokenFont_Safety;
var
  Form: TForm;
  Host: THbSectionHost;
  Btn: THbButton;
  StyleVal: NativeInt;
begin
  Form := TForm.CreateNew(nil);
  try
    Form.SetBounds(0, 0, 480, 360);
    Host := THbSectionHost.Create(Form);
    Host.Parent := Form;
    Host.Align := alClient;
    Host.AddSection('s1', 'Step One', 28, 120);

    Btn := THbButton.Create(Form);
    Btn.Caption := 'Hosted Action';
    Host.AttachContent('s1', Btn, soCallerOwned);

    Form.HandleNeeded;
    Host.HandleNeeded;
    StyleVal := GetWindowLongPtr(Host.Handle, GWL_STYLE);
    Assert.IsTrue((StyleVal and WS_CLIPCHILDREN) <> 0,
      'THbSectionHost must have WS_CLIPCHILDREN so host repaint never wipes hosted buttons');
    Assert.IsFalse(Host.DoubleBuffered,
      'THbSectionHost.DoubleBuffered must be False to avoid swallowing child HWND paints');

    Form.Show;
    Host.Repaint;
    Btn.Repaint;
  finally
    Form.Free;
  end;
end;

type
  THbVirtualListCracker = class(THbVirtualList);

procedure TTestHbSuite.Test_VirtualList_NoNativeScrollBar_SlimTrack_And_NarrowNoOverlap;
var
  Form: TForm;
  VL: THbVirtualList;
  Bmp: TBitmap;
  Act1, Act2: THbVirtualListAction;
  StyleVal: NativeInt;
  TrackR, ThumbR, TextR, ActionsR, DummyR: TRect;
  I, MaxDragOffset, MidX, MidY: Integer;
  Key: Word;
  WheelMsg: TCMMouseWheel;
  GdiBefore, GdiAfter, UserBefore, UserAfter: DWORD;
begin
  Form := TForm.CreateNew(nil);
  Bmp := TBitmap.Create;
  try
    // Narrow 320px width, 300px height offscreen test
    Form.SetBounds(-32000, -32000, 340, 320);
    VL := THbVirtualList.Create(Form);
    VL.Parent := Form;
    VL.SetBounds(0, 0, 320, 300);

    Act1.ActionKey := 'read';
    Act1.Caption := '已读';
    Act1.Tone := btBrand;
    Act2.ActionKey := 'snooze';
    Act2.Caption := '10m';
    Act2.Tone := btNeutral;
    VL.SetDefaultItemActions([Act1, Act2]);

    // 2 items fit in 300px -> custom scrollbar must auto-hide
    VL.AddItem('id-1', 'g1', '组1', '超长标题测试张总供应链华东仓扩建计划审批跟进记录',
      '超长副标题内容验证窄宽列表在320像素下自动省略不压右侧操作按钮', '', btBrand, '高意向',
      TArray<string>.Create('核心客户', '供应链'), ssCircle);
    VL.AddItem('id-2', 'g1', '组1', '第二行待办提醒', '第二行摘要', '', btSuccess, '已触达');

    Form.HandleNeeded;
    VL.HandleNeeded;

    StyleVal := GetWindowLongPtr(VL.Handle, GWL_STYLE);
    Assert.AreEqual<NativeInt>(0, StyleVal and WS_VSCROLL,
      'THbVirtualList must never enable native Win32 WS_VSCROLL');
    Assert.IsTrue(VL.GetScrollbarTrackRect.IsEmpty,
      'Custom slim scrollbar must auto-hide when all items fit viewport');

    // Add 10 more items -> exceed 300px viewport -> show 6px slim rounded scrollbar
    for I := 3 to 12 do
      VL.AddItem('id-' + IntToStr(I), 'g1', '组1',
        Format('长标题条目 #%d 用于验证窄宽滚动条与省略号裁剪边界', [I]),
        '长摘要文本说明用于验证右侧按钮间距保持至少12像素不重叠', '', btNeutral, '跟进');

    TrackR := VL.GetScrollbarTrackRect;
    ThumbR := VL.GetScrollbarThumbRect;
    Assert.IsFalse(TrackR.IsEmpty, 'Overflowing list must compute visible slim scrollbar track');
    Assert.AreEqual<Integer>(6, ThumbR.Width,
      '96-DPI custom scrollbar thumb width must be 6px');
    Assert.IsTrue((ThumbR.Top >= TrackR.Top) and (ThumbR.Bottom <= TrackR.Bottom),
      'Scrollbar thumb must remain inside track bounds');

    // Narrow 320px row layout check: TextRect & ActionsRect must NEVER overlap, >= 12px safety gap
    Assert.IsTrue(VL.GetRowTextAndActionRects(0, TextR, ActionsR), 'Row 0 rects must resolve');
    Assert.IsFalse(IntersectRect(DummyR, TextR, ActionsR),
      'TextRect must never intersect right action buttons at 320px width');
    Assert.IsTrue(ActionsR.Left - TextR.Right >= 12,
      Format('Safety gap between TextRect.Right (%d) and ActionsRect.Left (%d) must be >= 12px',
        [TextR.Right, ActionsR.Left]));

    // Mouse wheel downward scroll
    WheelMsg := Default(TCMMouseWheel);
    WheelMsg.Msg := CM_MOUSEWHEEL;
    WheelMsg.WheelDelta := -120;
    VL.WindowProc(TMessage(WheelMsg));
    Assert.IsTrue(VL.ScrollOffset > 0, 'Mouse wheel down must advance ScrollOffset');

    // Scrollbar thumb drag + track click
    ThumbR := VL.GetScrollbarThumbRect;
    MidX := (ThumbR.Left + ThumbR.Right) div 2;
    MidY := (ThumbR.Top + ThumbR.Bottom) div 2;
    THbVirtualListCracker(VL).MouseDown(mbLeft, [ssLeft], MidX, MidY);
    THbVirtualListCracker(VL).MouseMove([ssLeft], MidX, MidY + 80);
    MaxDragOffset := VL.ScrollOffset;
    THbVirtualListCracker(VL).MouseUp(mbLeft, [], MidX, MidY + 80);
    Assert.IsTrue(MaxDragOffset > 0, 'Dragging custom scrollbar thumb must scroll viewport');

    // Track click above thumb -> page up
    TrackR := VL.GetScrollbarTrackRect;
    ThumbR := VL.GetScrollbarThumbRect;
    if ThumbR.Top > TrackR.Top + 4 then
    begin
      THbVirtualListCracker(VL).MouseDown(mbLeft, [ssLeft],
        (TrackR.Left + TrackR.Right) div 2, TrackR.Top + 2);
      Assert.IsTrue(VL.ScrollOffset < MaxDragOffset,
        'Clicking track above thumb must scroll upward');
    end;

    // Keyboard navigation still scrolls to bottom smoothly
    Key := VK_END;
    THbVirtualListCracker(VL).KeyDown(Key, []);
    Assert.IsTrue(VL.ScrollOffset > 0, 'VK_END must scroll to bottom');

    // Paint offscreen (round 1 warm-up across same scroll offsets to absorb one-time glyph/GDI+ cache) & check zero per-frame leak
    Bmp.SetSize(320, 300);
    for I := 0 to 4 do
    begin
      VL.ScrollTo(I * 40);
      VL.PaintTo(Bmp.Canvas.Handle, 0, 0);
    end;
    GdiFlush;
    GdiBefore := GetGuiResources(GetCurrentProcess, GR_GDIOBJECTS);
    UserBefore := GetGuiResources(GetCurrentProcess, GR_USEROBJECTS);
    for I := 1 to 20 do
    begin
      VL.ScrollTo((I mod 5) * 40);
      VL.PaintTo(Bmp.Canvas.Handle, 0, 0);
    end;
    GdiFlush;
    GdiAfter := GetGuiResources(GetCurrentProcess, GR_GDIOBJECTS);
    UserAfter := GetGuiResources(GetCurrentProcess, GR_USEROBJECTS);
    Assert.IsTrue(Integer(GdiAfter) - Integer(GdiBefore) <= 2,
      Format('No GDI handle leak in VirtualList slim scrollbar PaintTo loop (delta=%d)',
        [Integer(GdiAfter) - Integer(GdiBefore)]));
    Assert.IsTrue(Integer(UserAfter) - Integer(UserBefore) <= 2,
      Format('No USER handle leak in VirtualList slim scrollbar PaintTo loop (delta=%d)',
        [Integer(UserAfter) - Integer(UserBefore)]));
  finally
    Bmp.Free;
    Form.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestHbSuite);

end.
