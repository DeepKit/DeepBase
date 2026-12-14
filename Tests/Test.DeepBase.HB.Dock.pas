unit Test.DeepBase.HB.Dock;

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
  System.Generics.Collections,
  Vcl.Forms,
  Vcl.Controls,
  Vcl.StdCtrls,
  Vcl.ExtCtrls,
  Vcl.Graphics,
  DeepBase.HB.Core,
  DeepBase.HB.Dock.Types,
  DeepBase.HB.Dock.Model,
  DeepBase.HB.Layout.Types,
  DeepBase.HB.State.Storage,
  DeepBase.HB.Floating.Types,
  DeepBase.Persistence.HB.DisplayState.FileJson,
  DeepBase.HB.Tray.Types,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.RenderInfra,
  DeepBase.VCL.HB.Floating,
  DeepBase.VCL.HB.PageControl,
  DeepBase.VCL.HB.Dock,
  DeepBase.VCL.HB.Tray,
  DeepBase.VCL.HB.TrayFlyout,
  DeepBase.VCL.HB.Splash,
  DeepBase.VCL.HB.ToastStack;

type
  [TestFixture]
  TTestHbMonitorGuardMath = class
  public
    [Test]
    procedure Test_TitleBarOffscreenTop_Rejected_And_ClampedInsideWorkarea;
    [Test]
    procedure Test_NegativeCoordinateSecondaryMonitor_Supported;
    [Test]
    procedure Test_MonitorDisconnected_FallbackToPrimary_And_92PercentClamp;
  end;

  [TestFixture]
  TTestHbTrayFlyout = class
  public
    [Test]
    procedure Test_ComputeTrayFlyoutBounds_AllFourEdges_And_NegativeMonitor;
    [Test]
    procedure Test_InferTaskbarEdgeFromMonitor_FourEdges;
    [Test]
    procedure Test_ShouldDismissTrayFlyout_SelfChildOwnedChain;
    [Test]
    procedure Test_ResolveTrayFlyoutToggle_DebounceRace;
    [Test]
    procedure Test_TrayMenu_ChildFocus_Preserved_ExternalDismissed;
    [Test]
    procedure Test_TrayFlyout_CallerOwned_Lifecycle_Safe;
    [Test]
    procedure Test_TrayIcon_SeverityColors_And_MultiLineToolTip;
  end;

  [TestFixture]
  TTestHbToastAndSplashD4b = class
  strict private
    FOpenMainCount: Integer;
    procedure HandleOpenMain(Sender: TObject);
  public
    [Test]
    procedure Test_Splash_StepCountdownMs_HoverPauses;
    [Test]
    procedure Test_Splash_FiveIncrements_ZeroChildHwnd_And_DefaultNonActivate;
    [Test]
    procedure Test_ToastStackModel_BurstCoalescing_And_HighSeverityProtection;
    [Test]
    procedure Test_ToastStack_ComputeStackSlots_And_3RoundResourceReturn;
    // WO-20261210-022 WP1-WP3 dedicated coverage.
    [Test]
    procedure Test_Splash_NineGrid_AnchorOrdinals_GrowAndClamp;
    [Test]
    procedure Test_Splash_SizePresetLiveClock_OpenMainIcon;
    [Test]
    procedure Test_Splash_QueueScroll_HoverPause_DismissAndHideAll;
    [Test]
    procedure Test_ToastStack_NineGridAnchor_SizeClockAndOpenMainDefaults;
    // WO-20261214-046 / WO-20261215-047 WP-B dedicated coverage.
    [Test]
    procedure Test_Splash_BackBuffer_Reused_AndNeverTorn;
    [Test]
    procedure Test_ToastStack_UnchangedSlot_Skipped_And_NewToast_KeepsSiblingsStable;
  end;

  [TestFixture]
  TTestHbDockLayoutModel = class
  public
    [Test]
    procedure Test_TreeMutations_And_Invariants;
    [Test]
    procedure Test_JsonRoundTrip_UnknownPlaceholderRetention_And_MonitorGuard;
    [Test]
    procedure Test_Limits_And_BadJson_RejectedSafely;
    [Test]
    procedure Test_DisplayStateManager_ftLayoutJson_And_PiiGuard;
    [Test]
    procedure Test_CollapseToSingleGroup_KeepsTreeOrder_And_InstanceIdsInJson;
  end;

  [TestFixture]
  TTestHbFloatingAndMonitorGuard = class
  public
    [Test]
    procedure Test_FloatingOptions_PercentToAlpha_And_CapacityPolicies;
    [Test]
    procedure Test_FloatingForm_Topmost_Alpha_ClickThrough_NoActivate_UpdateBounds;
    [Test]
    procedure Test_MonitorGuard_EnsureVisible_And_CaptureRestorePlacement;
    [Test]
    procedure Test_FloatingForm_Escape_And_DoClose_SingleNotification_And_SelfFree;
    [Test]
    procedure Test_FloatingForm_ShowNoActivate_PreservesTopmost_And_WMDisplayChange_Clamps;
    [Test]
    procedure Test_FloatingWindowManager_CloseAll_SafeSnapshot;
  end;

  [TestFixture]
  TTestHbDockSiteAndLifecycle = class
  public
    [Test]
    procedure Test_DockSite_ModelDriven_SplitDepth2_GuideOverlay_HitTest;
    [Test]
    procedure Test_DockPanel_TearOff_DockBack_SiteFree_NoEInvalidPointer;
    [Test]
    procedure Test_DockPanel_OnClosingVeto_Ownership_And_Dispose;
    [Test]
    procedure Test_DockPanel_FaultCircuitBreaker_ForceQueue;
    [Test]
    procedure Test_DockSite_20Panels_3Rounds_ResourceReturn;
    [Test]
    procedure Test_DockSite_ReorderTabInGroup_And_HeaderDragGuideZone;
    [Test]
    procedure Test_DockSite_HideSinglePanelHeader_DefaultToggleSplitAndFloat;
    [Test]
    procedure Test_DockPanel_TearOff_DockBack_PreserveDescendantHwnd;
    [Test]
    procedure Test_DockSite_TabDrag_Split_Reorder_And_FloatOut;
    [Test]
    procedure Test_DockSite_TabDragSplit_And_FloatDragBack_PreserveDescendantHwnd;
    [Test]
    procedure Test_DockSite_FloatMove_OutsideSite_StaysFloating;
    [Test]
    procedure Test_DockSite_SplitPanel_Command_FourDirections_AndLimits;
    [Test]
    procedure Test_DockSite_LayoutJson_RoundTrip_RestoresTreeRatioTabsAndFloat;
    [Test]
    procedure Test_DockSite_LayoutJson_UnknownDropped_NewPanelsKeptVisible;
    [Test]
    procedure Test_DockSite_TabClose_Click_DefersDestructionOutOfTabBarHandler;
    [Test]
    procedure Test_PageControl_TabDrag_Events_Threshold_And_Cancel;
    [Test]
    procedure Test_PageControl_TabDrag_RealButtonUpMessage_Drops_Not_Cancels;
    [Test]
    procedure Test_DockSite_TabDrag_RealMessages_Reorder_Tab;
    [Test]
    procedure Test_DockSite_ResetLayout_DocksFloatsBack_AndClearsSplits;
    [Test]
    procedure Test_DockSite_ResetLayout_DocksEveryFloatBack_WhenSeveralFloating;
    [Test]
    procedure Test_DockSite_TabStripDrop_InsertMarker_And_FloatJoinsTabBar;
  end;

implementation

{
  CreateNew 默认 Position = poDefaultPosOnly：系统会把窗口层叠摆放，SetBounds 的坐标根本不生效。
  停靠测试全部依赖确定的屏幕几何，所以统一用 poDesigned 。
}
function NewHostForm(ALeft, ATop, AWidth, AHeight: Integer): TCustomForm;
begin
  Result := TForm.CreateNew(nil);
  TForm(Result).Position := poDesigned;
  Result.SetBounds(ALeft, ATop, AWidth, AHeight);
end;

function MakeMon(const AId: string; const ABounds, AWork: TRect;
  ADPI: Integer; APrimary: Boolean): THbMonitorWorkareaInfo;
begin
  Result.MonitorId := AId;
  Result.BoundsRect := ABounds;
  Result.WorkareaRect := AWork;
  Result.DPI := ADPI;
  Result.IsPrimary := APrimary;
end;

function MakePlacement(const AMonId: string; ALeftDip, ATopDip, AWdip, AHdip: Single;
  ADPI: Integer): THbMonitorPlacement;
begin
  Result := THbMonitorPlacement.DefaultPlacement;
  Result.MonitorId := AMonId;
  Result.RelLeftDip := ALeftDip;
  Result.RelTopDip := ATopDip;
  Result.WidthDip := AWdip;
  Result.HeightDip := AHdip;
  Result.SavedDPI := ADPI;
end;

{ TTestHbMonitorGuardMath }

procedure TTestHbMonitorGuardMath.Test_TitleBarOffscreenTop_Rejected_And_ClampedInsideWorkarea;
var
  Mons: TArray<THbMonitorWorkareaInfo>;
  WinR, Clamped: TRect;
begin
  Mons := [MakeMon('MON1', Rect(0, 0, 1920, 1080), Rect(0, 46, 1920, 1080), 96, True)];
  WinR := Rect(200, -34, 600, 366);
  Assert.AreEqual(0, THbMonitorGuardMath.TitleBarVisibleArea(WinR, Mons[0].WorkareaRect, 32));
  Assert.IsFalse(THbMonitorGuardMath.IsTitleBarSufficientlyVisible(WinR, Mons, 32),
    'Window with titlebar above Workarea.Top must be reported off-screen');

  Clamped := THbMonitorGuardMath.ClampWindowToWorkarea(WinR, Mons[0].WorkareaRect, 96);
  Assert.IsTrue(Clamped.Top >= Mons[0].WorkareaRect.Top, 'Clamped Top must be inside WorkareaRect');
  Assert.IsTrue(THbMonitorGuardMath.IsTitleBarSufficientlyVisible(Clamped, Mons, 32));
end;

procedure TTestHbMonitorGuardMath.Test_NegativeCoordinateSecondaryMonitor_Supported;
var
  Mons: TArray<THbMonitorWorkareaInfo>;
  WinR, Clamped: TRect;
  Idx: Integer;
  Place: THbMonitorPlacement;
begin
  Mons := [
    MakeMon('MON_PRIMARY', Rect(0, 0, 1920, 1080), Rect(0, 0, 1920, 1040), 96, True),
    MakeMon('MON_LEFT', Rect(-1920, 0, 0, 1080), Rect(-1920, 0, 0, 1040), 144, False)
  ];
  WinR := Rect(-1600, 120, -1000, 560);
  Idx := THbMonitorGuardMath.SelectTargetMonitor(WinR, Mons);
  Assert.AreEqual(1, Idx, 'Window on negative-X monitor must select MON_LEFT');
  Assert.IsTrue(THbMonitorGuardMath.IsTitleBarSufficientlyVisible(WinR, Mons, 48));

  Place := THbMonitorGuardMath.CaptureRelativePlacement(WinR, Mons[1]);
  Assert.AreEqual('MON_LEFT', Place.MonitorId);
  Assert.AreEqual(144, Place.SavedDPI);

  Clamped := THbMonitorGuardMath.ResolveRelativePlacement(Place, Mons);
  Assert.IsTrue(Clamped.Left >= -1920);
  Assert.IsTrue(Clamped.Right <= 0);
end;

procedure TTestHbMonitorGuardMath.Test_MonitorDisconnected_FallbackToPrimary_And_92PercentClamp;
var
  DualMons, SingleMon: TArray<THbMonitorWorkareaInfo>;
  Place: THbMonitorPlacement;
  Resolved: TRect;
begin
  DualMons := [
    MakeMon('MON_PRIMARY', Rect(0, 0, 1280, 720), Rect(0, 0, 1280, 680), 96, True),
    MakeMon('MON_4K', Rect(1280, 0, 5120, 2160), Rect(1280, 0, 5120, 2100), 144, False)
  ];
  // Captured huge 4K window (2400x1500 physical -> 1600x1000 DIP at 144 DPI)
  Place := THbMonitorGuardMath.CaptureRelativePlacement(
    Rect(1400, 100, 3800, 1600), DualMons[1]);

  // Now MON_4K is unplugged; only 1280x680 primary workarea remains
  SingleMon := [DualMons[0]];
  Resolved := THbMonitorGuardMath.ResolveRelativePlacement(Place, SingleMon, 0.92);
  Assert.IsTrue(Resolved.Width <= Round(1280 * 0.92) + 1, 'Width must clamp to <=92% workarea');
  Assert.IsTrue(Resolved.Height <= Round(680 * 0.92) + 1, 'Height must clamp to <=92% workarea');
  Assert.IsTrue(Resolved.Left >= 0);
  Assert.IsTrue(Resolved.Top >= 0);
  Assert.IsTrue(Resolved.Right <= 1280);
  Assert.IsTrue(Resolved.Bottom <= 680);
end;

{ TTestHbTrayFlyout }

procedure TTestHbTrayFlyout.Test_ComputeTrayFlyoutBounds_AllFourEdges_And_NegativeMonitor;
var
  Info: THbTrayTaskbarInfo;
  R: TRect;
  Edges: array[0..3] of THbTaskbarEdge;
  Edge: THbTaskbarEdge;
begin
  Edges[0] := tbeBottom;
  Edges[1] := tbeTop;
  Edges[2] := tbeLeft;
  Edges[3] := tbeRight;

  Info.WorkareaRect := Rect(-1920, 40, 0, 1040);
  Info.DPI := 144;
  for Edge in Edges do
  begin
    Info.Edge := Edge;
    R := ComputeTrayFlyoutBounds(Point(-200, 1020), TSize.Create(360, 400), Info, 8.0);
    Assert.IsTrue(R.Left >= Info.WorkareaRect.Left, 'Flyout Left inside negative monitor workarea');
    Assert.IsTrue(R.Top >= Info.WorkareaRect.Top, 'Flyout Top inside negative monitor workarea');
    Assert.IsTrue(R.Right <= Info.WorkareaRect.Right, 'Flyout Right inside negative monitor workarea');
    Assert.IsTrue(R.Bottom <= Info.WorkareaRect.Bottom, 'Flyout Bottom inside negative monitor workarea');
  end;

  // Verify edge anchoring direction
  Info.WorkareaRect := Rect(0, 0, 1920, 1040);
  Info.DPI := 96;
  Info.Edge := tbeTop;
  R := ComputeTrayFlyoutBounds(Point(1700, 20), TSize.Create(320, 300), Info, 8.0);
  Assert.AreEqual(8, R.Top, 'Top taskbar must place flyout near top margin');

  Info.Edge := tbeLeft;
  R := ComputeTrayFlyoutBounds(Point(30, 800), TSize.Create(320, 300), Info, 8.0);
  Assert.AreEqual(8, R.Left, 'Left taskbar must place flyout near left margin');

  Info.Edge := tbeRight;
  R := ComputeTrayFlyoutBounds(Point(1880, 800), TSize.Create(320, 300), Info, 8.0);
  Assert.AreEqual(1920 - 320 - 8, R.Left, 'Right taskbar must place flyout near right margin');
end;

procedure TTestHbTrayFlyout.Test_InferTaskbarEdgeFromMonitor_FourEdges;
begin
  Assert.AreEqual(Ord(tbeBottom), Ord(InferTaskbarEdgeFromMonitor(Rect(0, 0, 1920, 1032), Rect(0, 0, 1920, 1080))));
  Assert.AreEqual(Ord(tbeTop), Ord(InferTaskbarEdgeFromMonitor(Rect(0, 48, 1920, 1080), Rect(0, 0, 1920, 1080))));
  Assert.AreEqual(Ord(tbeLeft), Ord(InferTaskbarEdgeFromMonitor(Rect(64, 0, 1920, 1080), Rect(0, 0, 1920, 1080))));
  Assert.AreEqual(Ord(tbeRight), Ord(InferTaskbarEdgeFromMonitor(Rect(0, 0, 1856, 1080), Rect(0, 0, 1920, 1080))));
  Assert.AreEqual(Ord(tbeUnknown), Ord(InferTaskbarEdgeFromMonitor(Rect(0, 0, 1920, 1080), Rect(0, 0, 1920, 1080))));
end;

procedure TTestHbTrayFlyout.Test_ShouldDismissTrayFlyout_SelfChildOwnedChain;
begin
  Assert.IsFalse(ShouldDismissTrayFlyout(100, 100, False, False), 'Self window must not dismiss');
  Assert.IsFalse(ShouldDismissTrayFlyout(200, 100, True, False), 'Child control must not dismiss');
  Assert.IsFalse(ShouldDismissTrayFlyout(300, 100, False, True), 'Owned popup must not dismiss');
  Assert.IsTrue(ShouldDismissTrayFlyout(400, 100, False, False), 'External window must dismiss');
  Assert.IsTrue(ShouldDismissTrayFlyout(0, 100, False, False), 'Deactivating to desktop/null must dismiss');
end;

procedure TTestHbTrayFlyout.Test_ResolveTrayFlyoutToggle_DebounceRace;
begin
  Assert.AreEqual(Ord(ttdClose), Ord(ResolveTrayFlyoutToggle(True, 500, 200)));
  Assert.AreEqual(Ord(ttdSuppressAfterDismiss), Ord(ResolveTrayFlyoutToggle(False, 50, 200)));
  Assert.AreEqual(Ord(ttdOpen), Ord(ResolveTrayFlyoutToggle(False, 250, 200)));
  Assert.AreEqual(Ord(ttdOpen), Ord(ResolveTrayFlyoutToggle(False, -1, 200)));
end;

procedure TTestHbTrayFlyout.Test_TrayMenu_ChildFocus_Preserved_ExternalDismissed;
var
  Menu: THbTrayMenu;
  MenuForm: THbTrayMenuForm;
  ChildBtn: TButton;
  ExtForm: TCustomForm;
  I: Integer;
begin
  THbTheme.Initialize;
  Menu := THbTrayMenu.Create(nil);
  ExtForm := TCustomForm.CreateNew(nil);
  try
    ExtForm.HandleNeeded;
    Menu.AddItem('Action');
    Menu.Popup(100, 100);
    MenuForm := nil;
    for I := 0 to Screen.CustomFormCount - 1 do
      if Screen.CustomForms[I] is THbTrayMenuForm then
      begin
        MenuForm := THbTrayMenuForm(Screen.CustomForms[I]);
        Break;
      end;
    Assert.IsNotNull(MenuForm);

    ChildBtn := TButton.Create(MenuForm);
    ChildBtn.Parent := MenuForm;
    ChildBtn.HandleNeeded;

    SendMessage(MenuForm.Handle, WM_KILLFOCUS, WPARAM(ChildBtn.Handle), 0);
    Assert.IsTrue(MenuForm.Visible, 'Child focus WM_KILLFOCUS must not hide menu');

    SendMessage(MenuForm.Handle, WM_ACTIVATE, MAKEWPARAM(WA_INACTIVE, 0), LPARAM(ChildBtn.Handle));
    Assert.IsTrue(MenuForm.Visible, 'Child activation WA_INACTIVE must not hide menu');

    SendMessage(MenuForm.Handle, WM_ACTIVATE, MAKEWPARAM(WA_INACTIVE, 0), LPARAM(ExtForm.Handle));
    Assert.IsFalse(MenuForm.Visible, 'External window activation must hide menu');
  finally
    ExtForm.Free;
    Menu.Free;
  end;
end;

procedure TTestHbTrayFlyout.Test_TrayFlyout_CallerOwned_Lifecycle_Safe;
var
  Flyout: THbTrayFlyout;
  CallerHost: TPanel;
begin
  THbTheme.Initialize;
  CallerHost := TPanel.Create(nil);
  Flyout := THbTrayFlyout.Create(nil);
  try
    Flyout.SetContent(CallerHost, dpoCallerOwned);
    Flyout.PopupAt(200, 200);
    Assert.IsTrue(Flyout.IsVisible);
    Flyout.Dismiss;
    Assert.IsFalse(Flyout.IsVisible);
  finally
    Flyout.Free;
    // CallerHost MUST still be alive and safely freeable after Flyout.Free!
    Assert.IsNull(CallerHost.Parent);
    CallerHost.Free;
  end;
end;

procedure TTestHbTrayFlyout.Test_TrayIcon_SeverityColors_And_MultiLineToolTip;
var
  Tray: THbTrayIcon;
  BmpWarn, BmpInfo, BmpErr: TBitmap;
begin
  THbTheme.Initialize;
  Tray := THbTrayIcon.Create(nil);
  try
    Tray.ToolTip := 'DeepBase Tray';
    Tray.ToolTipLines.Add('Line 1: 2 pending');
    Tray.ToolTipLines.Add('Line 2: healthy');
    Tray.BadgeCount := 2;
    Tray.BadgeSeverity := tbsWarn;
    Assert.IsTrue(Pos('2 条新通知', Tray.ToolTip) > 0);
    Assert.IsTrue(Pos('Line 1: 2 pending', Tray.ToolTip) > 0);

    BmpWarn := THbTrayIcon.RenderOverlayBitmap(nil, 2, tbsWarn, False, 0, 96);
    BmpInfo := THbTrayIcon.RenderOverlayBitmap(nil, 2, tbsInfo, False, 0, 96);
    BmpErr := THbTrayIcon.RenderOverlayBitmap(nil, 2, tbsError, False, 0, 96);
    try
      Assert.IsTrue(THbTrayIcon.CountAccentPixels(BmpErr) >= 8);
      Assert.AreNotEqual(BmpWarn.Canvas.Pixels[12, 3], BmpInfo.Canvas.Pixels[12, 3]);
    finally
      BmpErr.Free;
      BmpInfo.Free;
      BmpWarn.Free;
    end;
  finally
    Tray.Free;
  end;
end;

{ TTestHbToastAndSplashD4b }

procedure TTestHbToastAndSplashD4b.Test_Splash_StepCountdownMs_HoverPauses;
begin
  Assert.AreEqual<Double>(4500.0, THbSplashForm.StepCountdownMs(5000.0, 500.0, False));
  Assert.AreEqual<Double>(4500.0, THbSplashForm.StepCountdownMs(4500.0, 500.0, True),
    'Countdown must pause while mouse hovers inside splash card');
  Assert.AreEqual<Double>(0.0, THbSplashForm.StepCountdownMs(200.0, 500.0, False));
end;

procedure TTestHbToastAndSplashD4b.Test_Splash_FiveIncrements_ZeroChildHwnd_And_DefaultNonActivate;
var
  Splash: THbSplashForm;
  Opts: THbSplashOptions;
  I: Integer;
  Pt: TPoint;
  Hit: LRESULT;
begin
  THbTheme.Initialize;
  Opts := THbSplashOptions.Create('高危告警', '检测到异常', '请确认是否继续');
  Assert.IsFalse(Opts.AllowActivate, 'Default AllowActivate must be False (no focus stealing)');

  Opts.Severity := ssDanger;
  Opts.AutoCloseSec := 10;
  Opts.Anchor := saBottomRight;
  Opts.Actions := [
    THbSplashAction.Create('approve', '批准', True, True),
    THbSplashAction.Create('reject', '拒绝', False, True),
    THbSplashAction.Create('later', '稍后', False, True)
  ];

  Splash := THbSplashForm.CreateNew(nil);
  try
    Splash.PrepareLayoutForTest(Opts);
    Assert.AreEqual(0, Splash.ControlCount, 'THbSplashForm must keep zero child HWNDs');
    Assert.AreEqual<Integer>(3, Length(Splash.ActionRects));
    Assert.AreEqual<Double>(10000.0, Splash.CountdownRemainingMs);
    for I := 0 to 2 do
    begin
      Pt := Splash.ClientToScreen(Splash.ActionRects[I].CenterPoint);
      Hit := SendMessage(Splash.Handle, WM_NCHITTEST, 0, MakeLParam(Pt.X, Pt.Y));
      Assert.AreEqual<NativeInt>(HTCLIENT, Hit, 'Action button must return HTCLIENT');
    end;
    Pt := Splash.ClientToScreen(Point(Splash.ClientWidth div 2, 12));
    Hit := SendMessage(Splash.Handle, WM_NCHITTEST, 0, MakeLParam(Pt.X, Pt.Y));
    Assert.AreEqual<NativeInt>(HTCAPTION, Hit, 'Card body must return HTCAPTION');
  finally
    Splash.Free;
  end;
end;

procedure TTestHbToastAndSplashD4b.Test_ToastStackModel_BurstCoalescing_And_HighSeverityProtection;
var
  Model: THbToastStackModel;
  I: Integer;
  Items: TArray<THbToastItem>;
  HasDanger: Boolean;
begin
  Model := THbToastStackModel.Create(3, 1500);
  try
    // 1. High-frequency burst (>= 10 items) must cap visible at 3 and coalesce
    for I := 1 to 12 do
      Model.Push(THbToastItem.Create('Sync', Format('Item %d', [I]), ssInfo, 5, 'sync'), 1000 + I * 50);
    Assert.IsTrue(Model.VisibleCount <= 3, 'Visible toast count must never exceed 3');
    Assert.IsTrue(Model.CoalescedOverflowCount >= 9, '12 similar items in 1500ms must coalesce >= 9');
    Assert.IsTrue(Pos('条相似通知', THbToastStackModel.CoalescedSummaryText(Model.CoalescedOverflowCount)) > 0,
      'CoalescedSummaryText must format Chinese summary text');

    // 2. High-severity protection: low-severity pushes must NEVER evict active ssDanger
    Model.Clear;
    Model.Push(THbToastItem.Create('Critical', 'Disk full', ssDanger, 0, ''), 100);
    Model.Push(THbToastItem.Create('Info1', 'msg1', ssInfo, 5, ''), 110);
    Model.Push(THbToastItem.Create('Info2', 'msg2', ssInfo, 5, ''), 120);
    for I := 1 to 8 do
      Model.Push(THbToastItem.Create('Noise', Format('n%d', [I]), ssWarn, 5, ''), 130 + I * 10);

    Items := Model.VisibleItems;
    Assert.AreEqual<Integer>(3, Length(Items));
    HasDanger := False;
    for I := 0 to High(Items) do
      if (Items[I].Severity = ssDanger) and (Items[I].Title = 'Critical') then
        HasDanger := True;
    Assert.IsTrue(HasDanger, 'Low-severity burst must never evict active ssDanger toast');

    // 3. Incoming ssDanger preferentially replaces oldest low-severity slot
    Model.Clear;
    Model.Push(THbToastItem.Create('OldInfo', 'i1', ssInfo, 5, ''), 100);
    Model.Push(THbToastItem.Create('Warn2', 'w2', ssWarn, 5, ''), 200);
    Model.Push(THbToastItem.Create('Info3', 'i3', ssInfo, 5, ''), 300);
    Model.Push(THbToastItem.Create('Urgent', 'danger', ssDanger, 0, ''), 400);
    Items := Model.VisibleItems;
    Assert.AreEqual<Integer>(3, Length(Items));
    Assert.AreEqual(Ord(ssDanger), Ord(Items[0].Severity),
      'New ssDanger must replace oldest low-severity slot (index 0)');
  finally
    Model.Free;
  end;
end;

procedure TTestHbToastAndSplashD4b.HandleOpenMain(Sender: TObject);
begin
  Inc(FOpenMainCount);
end;

procedure TTestHbToastAndSplashD4b.Test_Splash_NineGrid_AnchorOrdinals_GrowAndClamp;
var
  Work: TRect;
  R: TRect;
  Clamped: TRect;
begin
  Work := Rect(0, 0, 1920, 1040);
  // WP1: original three ordinals are frozen; six append values complete the 3x3 grid.
  Assert.AreEqual(0, Ord(saCenter));
  Assert.AreEqual(1, Ord(saBottomRight));
  Assert.AreEqual(2, Ord(saTopCenter));
  Assert.AreEqual(3, Ord(saTopLeft));
  Assert.AreEqual(4, Ord(saTopRight));
  Assert.AreEqual(5, Ord(saMiddleLeft));
  Assert.AreEqual(6, Ord(saMiddleRight));
  Assert.AreEqual(7, Ord(saBottomLeft));
  Assert.AreEqual(8, Ord(saBottomCenter));
  // Bottom row grows upward; top and middle rows grow downward.
  Assert.IsTrue(THbSplashForm.AnchorGrowsUpward(saBottomRight));
  Assert.IsTrue(THbSplashForm.AnchorGrowsUpward(saBottomLeft));
  Assert.IsTrue(THbSplashForm.AnchorGrowsUpward(saBottomCenter));
  Assert.IsFalse(THbSplashForm.AnchorGrowsUpward(saTopLeft));
  Assert.IsFalse(THbSplashForm.AnchorGrowsUpward(saMiddleRight));
  Assert.IsFalse(THbSplashForm.AnchorGrowsUpward(saCenter));
  // Nine-grid candidate positions inside the workarea (+ margin rules).
  R := THbSplashForm.ResolveAnchorRect(Work, saTopLeft, 400, 140, 16);
  Assert.AreEqual(16, R.Left);
  Assert.AreEqual(16, R.Top);
  R := THbSplashForm.ResolveAnchorRect(Work, saTopRight, 400, 140, 16);
  Assert.AreEqual(Work.Right - 16 - 400, R.Left);
  Assert.AreEqual(16, R.Top);
  R := THbSplashForm.ResolveAnchorRect(Work, saMiddleLeft, 400, 140, 16);
  Assert.AreEqual(16, R.Left);
  Assert.AreEqual((Work.Top + Work.Height div 2) - 140 div 2, R.Top);
  R := THbSplashForm.ResolveAnchorRect(Work, saCenter, 400, 140, 16);
  Assert.AreEqual((Work.Width - 400) div 2, R.Left);
  Assert.AreEqual((Work.Height - 140) div 2, R.Top);
  R := THbSplashForm.ResolveAnchorRect(Work, saBottomCenter, 400, 140, 16);
  Assert.AreEqual((Work.Width - 400) div 2, R.Left);
  Assert.AreEqual(Work.Bottom - 16 - 140, R.Top);
  // Oversized candidates are clamped inside the workarea (negative-coordinate aware).
  Clamped := THbSplashForm.ClampAnchorToWorkarea(Rect(1800, 900, 2600, 1400),
    Work, 96, 16.0);
  Assert.IsTrue(Clamped.Left >= Work.Left);
  Assert.IsTrue(Clamped.Top >= Work.Top);
  Assert.IsTrue(Clamped.Right <= Work.Right);
  Assert.IsTrue(Clamped.Bottom <= Work.Bottom);
  Assert.IsTrue(THbToastStackModel.AnchorGrowsUpward(saBottomLeft));
  Assert.IsFalse(THbToastStackModel.AnchorGrowsUpward(saTopCenter));
end;

procedure TTestHbToastAndSplashD4b.Test_Splash_SizePresetLiveClock_OpenMainIcon;
var
  Splash: THbSplashForm;
  Opts: THbSplashOptions;
  Item: THbToastItem;
  ManualCursor: Double;
begin
  THbTheme.Initialize;
  // WP2: preset widths are DIP single-source-of-truth (ssMedium ~400).
  Assert.AreEqual(300, THbSplashForm.PresetWidthDip(ssSmall, 0));
  Assert.AreEqual(400, THbSplashForm.PresetWidthDip(ssMedium, 0));
  Assert.AreEqual(540, THbSplashForm.PresetWidthDip(ssLarge, 0));
  Assert.AreEqual(360, THbSplashForm.PresetWidthDip(ssCustom, 360));
  Opts := THbSplashOptions.Create('尺寸时钟', '实时时钟与打开主窗', '验证命中区');
  Assert.AreEqual(Ord(ssMedium), Ord(Opts.SizePreset), 'default preset must stay ssMedium');
  Assert.IsFalse(Opts.ShowLiveClock, 'live clock defaults off for backward compatibility');
  Assert.IsTrue(Opts.FollowActiveMonitor, 'WP1 default follows the active monitor');
  Opts.SizePreset := ssLarge;
  Opts.ShowLiveClock := True;
  Opts.OnOpenMainClick := HandleOpenMain;
  Opts.OpenMainHint := '打开主窗口';
  Item := THbToastItem.Create('轻提示时钟', '同步字段', ssInfo, 5);
  Item.SizePreset := ssSmall;
  Item.ShowLiveClock := True;
  Item.OnOpenMainClick := HandleOpenMain;
  Item.OpenMainHint := '打开主窗口';
  Assert.AreEqual(Ord(ssSmall), Ord(Item.SizePreset));
  Assert.IsTrue(Item.ShowLiveClock);
  Assert.IsTrue(Item.FollowActiveMonitor);
  Assert.AreEqual(Ord(saBottomRight), Ord(Item.Anchor));

  FOpenMainCount := 0;
  Splash := THbSplashForm.CreateNew(nil);
  try
    Splash.PrepareLayoutForTest(Opts);
    Assert.AreEqual(0, Splash.ControlCount, 'open-main icon must keep zero child HWNDs');
    Assert.IsFalse(Splash.OpenMainRect.IsEmpty, 'assigned OnOpenMainClick reserves a title-bar hit rect');
    Assert.IsFalse(Splash.ClockRect.IsEmpty, 'ShowLiveClock reserves a title-row clock rect');
    Assert.AreEqual(Ord(ssLarge), Ord(Splash.SizePreset));
    Splash.ClickAtPointForTest(Splash.OpenMainRect.CenterPoint.X,
      Splash.OpenMainRect.CenterPoint.Y);
    Assert.AreEqual(1, FOpenMainCount, 'title-bar open-main vector button must fire once');
    // Live clock: refresh is visible-only; a headless form keeps its last text.
    Splash.AdvanceAnimationForTest(1100.0);
    Assert.AreEqual('', Splash.LastClockText,
      'hidden/offscreen form must not refresh the live clock');
    ManualCursor := Splash.QueueCursor;
    Splash.AdvanceQueueForTest(600.0);
    Assert.AreEqual(ManualCursor, Splash.QueueCursor,
      'queue cursor helper must stay deterministic without a queue');
  finally
    Splash.Free;
  end;
end;

procedure TTestHbToastAndSplashD4b.Test_Splash_QueueScroll_HoverPause_DismissAndHideAll;
var
  Splash: THbSplashForm;
  Opts: THbSplashOptions;
  CursorBefore: Double;
  Center: TPoint;
begin
  THbTheme.Initialize;
  Opts := THbSplashOptions.Create('队列提醒', '多条同时提醒', '平滑滚动');
  Opts.Severity := ssInfo;
  Opts.AutoCloseSec := 0;
  Splash := THbSplashForm.CreateNew(nil);
  try
    Splash.PrepareLayoutForTest(Opts);
    Splash.PrepareQueueForTest(3, 0);
    Assert.AreEqual(3, Splash.QueueTotal);
    Assert.AreEqual(0, Splash.QueueIndex);
    Assert.IsFalse(Splash.QueuePrevRect.IsEmpty);
    Assert.IsFalse(Splash.QueueNextRect.IsEmpty);
    Assert.IsFalse(Splash.QueueDismissRect.IsEmpty);
    Assert.IsFalse(Splash.QueueDismissAllRect.IsEmpty);
    // Hover pauses auto-advance: cursor and index stay put.
    Splash.IsMouseHovering := True;
    CursorBefore := Splash.QueueCursor;
    Splash.AdvanceQueueForTest(5000.0);
    Assert.AreEqual(CursorBefore, Splash.QueueCursor,
      'hovering must pause the multi-item scroll queue');
    Assert.AreEqual(0, Splash.QueueIndex);
    // Leaving hover resumes: dwell (3.5s) then a ~260ms roll; index changes only on arrival.
    Splash.IsMouseHovering := False;
    Splash.AdvanceQueueForTest(3500.0);
    Assert.AreEqual(0, Splash.QueueIndex);
    Assert.AreEqual(1, Splash.QueueTargetIndex);
    Splash.AdvanceQueueForTest(130.0);
    Assert.IsTrue(Splash.QueueCursor > 0.05);
    Assert.IsTrue(Splash.QueueCursor < 0.95);
    Assert.AreEqual(0, Splash.QueueIndex, 'outgoing card stays displayed mid-roll');
    Splash.AdvanceQueueForTest(130.0);
    Assert.AreEqual(1, Splash.QueueIndex);
    Assert.AreEqual(1.0, Splash.QueueCursor, 0.000001);
    Assert.AreEqual(-1, Splash.QueueTargetIndex);
    // A single oversized tick consumes dwell + roll and lands on item 2.
    Splash.AdvanceQueueForTest(5000.0);
    Assert.AreEqual(2, Splash.QueueIndex);
    Assert.AreEqual(2.0, Splash.QueueCursor, 0.000001);
    Assert.AreEqual(-1, Splash.QueueTargetIndex);
    // Queue arrival rule never overshoots the target.
    Assert.IsTrue(THbSplashForm.QueueAutoAdvanceStepMs(0.0, 1.0, 200.0, 4000.0) < 1.0);
    Assert.IsTrue(THbSplashForm.QueueAutoAdvanceStepMs(0.0, 1.0, 999999.0, 4000.0) <= 1.0);
    Assert.AreEqual(1, THbSplashForm.QueueArrivalIndex(0.75, 1.0));
    Assert.AreEqual(0, THbSplashForm.QueueArrivalIndex(0.25, 1.0));
    // Prev/next hit rects start a roll toward the neighbor; the displayed index
    // changes only when the roll lands (zero child HWNDs stay intact).
    Splash.ClickAtPointForTest(Splash.QueuePrevRect.CenterPoint.X,
      Splash.QueuePrevRect.CenterPoint.Y);
    Assert.AreEqual(2, Splash.QueueIndex);
    Assert.AreEqual(1, Splash.QueueTargetIndex);
    Assert.AreEqual(0, Splash.ControlCount);
    Splash.AdvanceQueueForTest(260.0);
    Assert.AreEqual(1, Splash.QueueIndex);
    Center := Splash.QueueNextRect.CenterPoint;
    Splash.ClickAtPointForTest(Center.X, Center.Y);
    Assert.AreEqual(1, Splash.QueueIndex);
    Assert.AreEqual(2, Splash.QueueTargetIndex);
    Splash.AdvanceQueueForTest(260.0);
    Assert.AreEqual(2, Splash.QueueIndex);
    Assert.AreEqual(0, Splash.ControlCount);
    // Dismiss current shrinks the queue; dismiss-all empties and hides.
    Splash.ClickAtPointForTest(Splash.QueueDismissRect.CenterPoint.X,
      Splash.QueueDismissRect.CenterPoint.Y);
    Assert.IsTrue(Splash.QueueAllDismissed or (Splash.QueueTotal < 3),
      'dismiss-current must mutate the queue state');
    if Splash.QueueTotal > 0 then
      Splash.ClickAtPointForTest(Splash.QueueDismissAllRect.CenterPoint.X,
        Splash.QueueDismissAllRect.CenterPoint.Y);
    Assert.AreEqual(0, Splash.QueueTotal);
    Assert.IsTrue(Splash.QueueAllDismissed);
    Assert.IsFalse(Opts.AllowActivate, 'queue mode must preserve AllowActivate=False');
  finally
    Splash.Free;
  end;
end;

procedure TTestHbToastAndSplashD4b.Test_ToastStack_NineGridAnchor_SizeClockAndOpenMainDefaults;
var
  Item: THbToastItem;
  Sizes: TArray<TSize>;
  TopSlots: TArray<TRect>;
  BottomSlots: TArray<TRect>;
begin
  Item := THbToastItem.Create('九宫格', '默认右下', ssInfo, 5);
  Assert.AreEqual(Ord(saBottomRight), Ord(Item.Anchor), 'toast default anchor is bottom-right');
  Assert.AreEqual(Ord(ssMedium), Ord(Item.SizePreset));
  Assert.IsFalse(Item.ShowLiveClock);
  Assert.IsTrue(Item.FollowActiveMonitor);
  Assert.AreEqual('打开主窗口', Item.OpenMainHint);
  Sizes := [TSize.Create(360, 110), TSize.Create(360, 110), TSize.Create(360, 110)];
  TopSlots := THbToastStackModel.ComputeStackSlotsForAnchor(
    Sizes, Rect(0, 0, 1920, 1040), 144, saTopRight);
  Assert.AreEqual<Integer>(3, Length(TopSlots));
  Assert.IsTrue(TopSlots[1].Top > TopSlots[0].Top, 'top row must grow downward');
  Assert.IsTrue(TopSlots[2].Top > TopSlots[1].Top, 'top row must grow downward');
  BottomSlots := THbToastStackModel.ComputeStackSlotsForAnchor(
    Sizes, Rect(0, 0, 1920, 1040), 144, saBottomRight);
  Assert.AreEqual<Integer>(3, Length(BottomSlots));
  Assert.IsTrue(BottomSlots[1].Bottom < BottomSlots[0].Bottom, 'bottom row must grow upward');
  Assert.IsTrue(BottomSlots[2].Bottom < BottomSlots[1].Bottom, 'bottom row must grow upward');
  Assert.IsTrue(TopSlots[0].Top <= 64, 'top-anchored first slot hugs the top workarea margin');
  Assert.IsTrue(BottomSlots[0].Bottom >= 1040 - 64, 'bottom-anchored first slot hugs the bottom margin');
end;

procedure TTestHbToastAndSplashD4b.Test_Splash_BackBuffer_Reused_AndNeverTorn;
var
  Splash: THbSplashForm;
  Opts: THbSplashOptions;
  Bmp: TBitmap;
  I: Integer;
  FirstSize, LargeSize: TSize;
  FirstBuf: TObject;
begin
  // WO-20261214-046 / WO-20261215-047 WP-B.1: backbuffer allocates once on first Paint,
  // preserves exact TBitmap instance & dimensions across repeated repaints, and rebuilds
  // only once when size changes.
  THbTheme.Initialize;
  Opts := THbSplashOptions.Create('绘制稳定性', '动画重绘', '后备缓冲复用');
  Opts.Severity := ssInfo;
  Opts.AutoCloseSec := 0;
  Splash := THbSplashForm.CreateNew(nil);
  Bmp := TBitmap.Create;
  try
    Bmp.PixelFormat := pf32bit;
    Splash.PrepareLayoutForTest(Opts);
    Bmp.SetSize(Splash.ClientWidth, Splash.ClientHeight);
    Splash.PaintTo(Bmp.Canvas.Handle, 0, 0);

    FirstSize := Splash.BackBufferSizeForTest;
    FirstBuf := Splash.BackBufferObjectForTest;
    Assert.IsNotNull(FirstBuf, 'backbuffer object must exist after first Paint');
    Assert.IsFalse((FirstSize.cx <= 0) or (FirstSize.cy <= 0), 'backbuffer size must be positive after first Paint');
    Assert.AreEqual(1, Splash.BackBufferResizeCountForTest, 'first Paint allocates backbuffer once');

    Splash.ResetFlickerCountersForTest;
    for I := 1 to 8 do
    begin
      Splash.PrepareLayoutForTest(Opts);
      Splash.TickForTest(33.0);
      Splash.PaintTo(Bmp.Canvas.Handle, 0, 0);
    end;
    Assert.AreSame(FirstBuf, Splash.BackBufferObjectForTest,
      'same-size repaints must reuse exact same FBackBuffer TBitmap instance');
    Assert.AreEqual(FirstSize, Splash.BackBufferSizeForTest,
      'same-size repaints must not resize the backbuffer');
    Assert.AreEqual(0, Splash.BackBufferResizeCountForTest,
      'same-size repaints must trigger 0 backbuffer resizes');
    Assert.AreEqual(0, Splash.RegionCreateCountForTest,
      'steady-state repaints must not recreate HRGN');
    Assert.IsTrue(Splash.RegionCacheHitCountForTest > 0,
      'same-size layout calls must hit cached region');

    // Resize once: backbuffer resizes exactly once while reusing container instance.
    Opts.SizePreset := ssLarge;
    Splash.PrepareLayoutForTest(Opts);
    Bmp.SetSize(Splash.ClientWidth, Splash.ClientHeight);
    Splash.PaintTo(Bmp.Canvas.Handle, 0, 0);
    LargeSize := Splash.BackBufferSizeForTest;
    Assert.AreNotEqual(FirstSize.cx, LargeSize.cx, 'ssLarge preset must enlarge backbuffer width');
    Assert.AreEqual(1, Splash.BackBufferResizeCountForTest, 'size change must resize backbuffer exactly once');
    Assert.AreSame(FirstBuf, Splash.BackBufferObjectForTest, 'FBackBuffer TBitmap instance stays reused across resize');
  finally
    Bmp.Free;
    Splash.Free;
  end;
end;

procedure TTestHbToastAndSplashD4b.Test_ToastStack_UnchangedSlot_Skipped_And_NewToast_KeepsSiblingsStable;
var
  Inst: THbToastStack;
  CallsAfterFirst: Integer;
  CallsAfterRepush: Integer;
  CallsAfterSecond: Integer;
  CallsAfterThird: Integer;
  Slot0, Slot1, Slot2: THbSplashForm;
begin
  // WO-20261214-046 / WO-20261215-047 WP-B.2: an unchanged slot is skipped, and pushing a
  // third toast while two are visible must not re-show the two existing slots.
  THbTheme.Initialize;
  Inst := THbToastStack.InstanceForTest;
  try
    THbToastStack.DismissAll;
    Application.ProcessMessages;

    THbToastStack.Push('Stable', '第一条第1次', ssInfo, 10, 'stable-1');
    Application.ProcessMessages;
    CallsAfterFirst := Inst.ShowSplashCallCountForTest;
    Assert.IsTrue(CallsAfterFirst >= 1, 'first push must show a slot');

    // Re-pushing an identical item coalesces (increments CoalescedCount once).
    THbToastStack.Push('Stable', '第一条第1次', ssInfo, 10, 'stable-1');
    Application.ProcessMessages;
    CallsAfterRepush := Inst.ShowSplashCallCountForTest;

    // Push 2nd distinct toast: slot 0 unchanged (skipped), slot 1 shown once.
    THbToastStack.Push('Second', '第二条第1次', ssWarn, 10, 'stable-2');
    Application.ProcessMessages;
    CallsAfterSecond := Inst.ShowSplashCallCountForTest;
    Assert.AreEqual(1, CallsAfterSecond - CallsAfterRepush,
      'adding 2nd toast must skip slot 0 and call ShowSplash exactly once for slot 1');

    // Push 3rd distinct toast with 2 already visible: slots 0 & 1 skipped, only slot 2 shown.
    THbToastStack.Push('Third', '第三条第1次', ssInfo, 10, 'stable-3');
    Application.ProcessMessages;
    CallsAfterThird := Inst.ShowSplashCallCountForTest;
    Assert.AreEqual(1, CallsAfterThird - CallsAfterSecond,
      'adding 3rd toast while 2 are on screen must keep both siblings untouched (1 ShowSplash call)');

    Slot0 := Inst.SlotFormForTest(0);
    Slot1 := Inst.SlotFormForTest(1);
    Slot2 := Inst.SlotFormForTest(2);
    Assert.IsNotNull(Slot0);
    Assert.IsNotNull(Slot1);
    Assert.IsNotNull(Slot2);
    Assert.IsTrue(Slot0.Visible and Slot1.Visible and Slot2.Visible,
      'all 3 toast slots must remain visible after 3rd push');
  finally
    THbToastStack.DismissAll;
    Application.ProcessMessages;
  end;
end;

procedure TTestHbToastAndSplashD4b.Test_ToastStack_ComputeStackSlots_And_3RoundResourceReturn;
var
  Slots: TArray<TRect>;
  Sizes: TArray<TSize>;
  I, Rnd, BaseGdi, BaseUser, Rnd1Gdi, Rnd1User, EndGdi, EndUser: Integer;
begin
  THbTheme.Initialize;
  Sizes := [TSize.Create(360, 110), TSize.Create(360, 110), TSize.Create(360, 110)];
  Slots := THbToastStackModel.ComputeStackSlots(Sizes, Rect(-1920, 0, 0, 1040), 144);
  Assert.AreEqual<Integer>(3, Length(Slots));
  for I := 0 to 2 do
  begin
    Assert.IsTrue(Slots[I].Left >= -1920);
    Assert.IsTrue(Slots[I].Right <= 0);
    Assert.IsTrue(Slots[I].Top >= 0);
    Assert.IsTrue(Slots[I].Bottom <= 1040);
  end;
  Assert.IsTrue(Slots[1].Bottom < Slots[0].Top, 'Slot 1 must stack cleanly above Slot 0');
  Assert.IsTrue(Slots[2].Bottom < Slots[1].Top, 'Slot 2 must stack cleanly above Slot 1');

  // Warmup all 3 slots including burst coalescing + 1 animation tick so GDI+/DWM/CJK caches settle
  for I := 1 to 10 do
    THbToastStack.Push('Warmup1', Format('init %d', [I]), ssInfo, 5, 'w1');
  THbToastStack.Push('Warmup2', 'init2', ssWarn, 5, 'w2');
  THbToastStack.Push('Warmup3', 'init3', ssDanger, 5, 'w3');
  Sleep(45);
  Application.ProcessMessages;
  THbToastStack.DismissAll;
  Application.ProcessMessages;
  GdiFlush;
  BaseGdi := GetGuiResources(GetCurrentProcess, GR_GDIOBJECTS);
  BaseUser := GetGuiResources(GetCurrentProcess, GR_USEROBJECTS);
  Rnd1Gdi := BaseGdi;
  Rnd1User := BaseUser;

  for Rnd := 1 to 3 do
  begin
    for I := 1 to 10 do
      THbToastStack.Push('Burst', Format('msg %d', [I]), ssInfo, 5, 'burst');
    Assert.IsTrue(THbToastStack.ActiveWindowCount <= 3, 'Active toast windows must cap at 3');
    Application.ProcessMessages;
    THbToastStack.DismissAll;
    Application.ProcessMessages;
    GdiFlush;
    Assert.AreEqual(0, THbToastStack.ActiveWindowCount);
    if Rnd = 1 then
    begin
      Rnd1Gdi := GetGuiResources(GetCurrentProcess, GR_GDIOBJECTS);
      Rnd1User := GetGuiResources(GetCurrentProcess, GR_USEROBJECTS);
    end;
  end;
  EndGdi := GetGuiResources(GetCurrentProcess, GR_GDIOBJECTS);
  EndUser := GetGuiResources(GetCurrentProcess, GR_USEROBJECTS);
  THbToastStack.ReleaseInstance;

  Assert.IsTrue(EndGdi <= Rnd1Gdi + 2,
    Format('GDI objects grew across rounds (base=%d rnd1=%d rnd3=%d)', [BaseGdi, Rnd1Gdi, EndGdi]));
  Assert.IsTrue(EndUser <= Rnd1User + 2,
    Format('USER objects grew across rounds (base=%d rnd1=%d rnd3=%d)', [BaseUser, Rnd1User, EndUser]));
end;

{ TTestHbDockLayoutModel }

procedure TTestHbDockLayoutModel.Test_TreeMutations_And_Invariants;
var
  Model: THbDockLayoutModel;
  Grp: THbDockTabGroupNode;
  Flt: THbDockFloatNode;
  Err: string;
begin
  Model := THbDockLayoutModel.Create;
  try
    Assert.IsTrue(Model.Dock('nav', dpLeft, '', 0.25));
    Assert.IsTrue(Model.Dock('editor', dpCenterTab, 'nav'));
    Assert.IsTrue(Model.Dock('inspector', dpRight, 'nav', 0.30));
    Assert.IsTrue(Model.ValidateTree(Err), Err);
    Assert.IsTrue(Model.Root is THbDockSplitNode);

    Assert.IsTrue(Model.FindGroupByInstance('nav', Grp));
    Assert.AreEqual<Integer>(2, Grp.InstanceIds.Count);
    Assert.IsTrue(Model.ReorderTab(Grp.NodeId, 'editor', 0));
    Assert.AreEqual('editor', Grp.InstanceIds[0]);

    Assert.IsTrue(Model.MoveToTab('inspector', 'editor'));
    // Removing last panel from right split must collapse split automatically
    Assert.IsTrue(Model.Root is THbDockTabGroupNode, 'Single-child split must collapse back to TabGroup');
    Assert.IsTrue(Model.ValidateTree(Err), Err);

    Assert.IsTrue(Model.Float('inspector', MakePlacement('MON1', -5000, -5000, 420, 320, 96)));
    Assert.IsTrue(Model.FindFloatByInstance('inspector', Flt));
    Assert.IsTrue(Model.Undock('inspector'));
    Assert.IsFalse(Model.ContainsInstance('inspector'));
    Assert.IsTrue(Model.Close('editor'));
    Assert.IsTrue(Model.ValidateTree(Err), Err);
  finally
    Model.Free;
  end;
end;

procedure TTestHbDockLayoutModel.Test_JsonRoundTrip_UnknownPlaceholderRetention_And_MonitorGuard;
var
  M1, M2, M3: THbDockLayoutModel;
  Json: string;
  Mons: TArray<THbMonitorWorkareaInfo>;
  Res: THbDockLayoutImportResult;
  Err: string;
  Flt: THbDockFloatNode;
  MonBounds: TRect;
begin
  Mons := [MakeMon('MON1', Rect(0, 0, 1920, 1080), Rect(0, 0, 1920, 1040), 96, True)];
  M1 := THbDockLayoutModel.Create;
  M2 := THbDockLayoutModel.Create;
  M3 := THbDockLayoutModel.Create;
  try
    M1.Dock('p1', dpLeft, '', 0.3);
    M1.Dock('p2', dpCenterTab, 'p1');
    M1.Dock('p3', dpRight, 'p1', 0.4);
    M1.Float('f1', MakePlacement('MON1', -4000, -4000, 500, 360, 96));
    Json := M1.ExportToJson;

    // Import with p2 and f1 temporarily unknown -> dropped into DroppedUnknownInstanceIds
    // and retained as PlaceholderIds
    Assert.IsTrue(M2.TryImportFromJson(Json, ['p1', 'p3'], Mons, Res), Res.ErrorMessage);
    Assert.AreEqual<Integer>(2, Length(Res.DroppedUnknownInstanceIds));
    Assert.IsFalse(M2.ContainsInstance('p2'));
    Assert.IsTrue(M2.FindFloatByInstance('f1', Flt) = False);
    Assert.AreEqual<Integer>(1, M2.FloatNodes.Count);
    Assert.IsTrue(M2.FloatNodes[0].PlaceholderIds.IndexOf('f1') >= 0);

    // Coordinate sanitization via THbMonitorGuardMath keeps float visible in monitor workarea
    MonBounds := THbMonitorGuardMath.ResolveRelativePlacement(M2.FloatNodes[0].Placement, Mons, 0.92);
    Assert.IsTrue(THbMonitorGuardMath.IsTitleBarSufficientlyVisible(MonBounds, Mons, 32));

    // Re-export and re-import when all plugins return -> restores p2 and f1 cleanly
    Assert.IsTrue(M3.TryImportFromJson(M2.ExportToJson, ['p1', 'p2', 'p3', 'f1'], Mons, Res), Res.ErrorMessage);
    Assert.IsTrue(M3.ContainsInstance('p2'));
    Assert.IsTrue(M3.ContainsInstance('f1'));
    Assert.IsTrue(M3.ValidateTree(Err), Err);
  finally
    M3.Free;
    M2.Free;
    M1.Free;
  end;
end;

procedure TTestHbDockLayoutModel.Test_Limits_And_BadJson_RejectedSafely;
var
  Model: THbDockLayoutModel;
  Mons: TArray<THbMonitorWorkareaInfo>;
  Res: THbDockLayoutImportResult;
  BigJson, DeepJson, NodeJson: string;
  I: Integer;
begin
  Mons := [MakeMon('MON1', Rect(0, 0, 1920, 1080), Rect(0, 0, 1920, 1040), 96, True)];
  Model := THbDockLayoutModel.Create;
  try
    Model.Dock('keep', dpLeft, '', 0.3);

    // 1. Malformed JSON must not throw or clobber existing state
    Assert.IsFalse(Model.TryImportFromJson('{broken json', ['keep'], Mons, Res));
    Assert.AreEqual('INVALID_JSON', Res.ErrorCode);
    Assert.IsTrue(Model.ContainsInstance('keep'));

    // 2. Oversized >64KB JSON
    BigJson := '{"schema":"hb.dock.layout.v1","root":{"kind":"tab_group","instance_ids":["' +
      StringOfChar('a', 70000) + '"]},"floats":[]}';
    Assert.IsFalse(Model.TryImportFromJson(BigJson, ['keep'], Mons, Res));
    Assert.AreEqual('PAYLOAD_TOO_LARGE', Res.ErrorCode);

    // 3. Invalid split ratio (=1.0)
    Assert.IsFalse(Model.TryImportFromJson(
      '{"schema":"hb.dock.layout.v1","root":{"kind":"split","orientation":"vertical","ratio":1.0,' +
      '"first":{"kind":"tab_group","instance_ids":["keep"]},' +
      '"second":{"kind":"tab_group","instance_ids":["other"]}},"floats":[]}',
      ['keep', 'other'], Mons, Res));
    Assert.AreEqual('INVALID_RATIO', Res.ErrorCode);

    // 4. Depth > 8 rejected cleanly
    DeepJson := '{"kind":"tab_group","instance_ids":["leaf0"]}';
    for I := 1 to 10 do
      DeepJson := '{"kind":"split","orientation":"vertical","ratio":0.5,"first":' + DeepJson +
        ',"second":{"kind":"tab_group","instance_ids":["n' + IntToStr(I) + '"]}}';
    DeepJson := '{"schema":"hb.dock.layout.v1","root":' + DeepJson + ',"floats":[]}';
    Assert.IsFalse(Model.TryImportFromJson(DeepJson, ['leaf0'], Mons, Res));
    Assert.AreEqual('MAX_DEPTH_EXCEEDED', Res.ErrorCode);

    // 5. Nodes > 32 rejected cleanly (16 splits + 17 unique leaves = 33 nodes within depth <= 6)
    NodeJson := Format(
      '{"schema":"hb.dock.layout.v1","root":{' +
      '"kind":"split","orientation":"vertical","ratio":0.5,' +
      '"first":{"kind":"split","orientation":"vertical","ratio":0.5,' +
        '"first":{"kind":"split","orientation":"vertical","ratio":0.5,' +
          '"first":{"kind":"split","orientation":"vertical","ratio":0.5,"first":{"kind":"tab_group","instance_ids":["u1"]},"second":{"kind":"tab_group","instance_ids":["u2"]}},' +
          '"second":{"kind":"split","orientation":"vertical","ratio":0.5,"first":{"kind":"tab_group","instance_ids":["u3"]},"second":{"kind":"tab_group","instance_ids":["u4"]}}},' +
        '"second":{"kind":"split","orientation":"vertical","ratio":0.5,' +
          '"first":{"kind":"split","orientation":"vertical","ratio":0.5,"first":{"kind":"tab_group","instance_ids":["u5"]},"second":{"kind":"tab_group","instance_ids":["u6"]}},' +
          '"second":{"kind":"split","orientation":"vertical","ratio":0.5,"first":{"kind":"tab_group","instance_ids":["u7"]},"second":{"kind":"tab_group","instance_ids":["u8"]}}}},' +
      '"second":{"kind":"split","orientation":"vertical","ratio":0.5,' +
        '"first":{"kind":"split","orientation":"vertical","ratio":0.5,' +
          '"first":{"kind":"split","orientation":"vertical","ratio":0.5,"first":{"kind":"tab_group","instance_ids":["u9"]},"second":{"kind":"tab_group","instance_ids":["u10"]}},' +
          '"second":{"kind":"split","orientation":"vertical","ratio":0.5,"first":{"kind":"tab_group","instance_ids":["u11"]},"second":{"kind":"tab_group","instance_ids":["u12"]}}},' +
        '"second":{"kind":"split","orientation":"vertical","ratio":0.5,' +
          '"first":{"kind":"split","orientation":"vertical","ratio":0.5,"first":{"kind":"tab_group","instance_ids":["u13"]},"second":{"kind":"tab_group","instance_ids":["u14"]}},' +
          '"second":{"kind":"split","orientation":"vertical","ratio":0.5,"first":{"kind":"tab_group","instance_ids":["u15"]},"second":{"kind":"split","orientation":"vertical","ratio":0.5,"first":{"kind":"tab_group","instance_ids":["u16"]},"second":{"kind":"tab_group","instance_ids":["u17"]}}}}}' +
      '},"floats":[]}', []);
    Assert.IsFalse(Model.TryImportFromJson(NodeJson, ['u1','u2','u3','u4','u5','u6','u7','u8','u9','u10','u11','u12','u13','u14','u15','u16','u17'], Mons, Res));
    Assert.AreEqual('MAX_NODES_EXCEEDED', Res.ErrorCode);
  finally
    Model.Free;
  end;
end;

procedure TTestHbDockLayoutModel.Test_DisplayStateManager_ftLayoutJson_And_PiiGuard;
var
  Mgr: THbDisplayStateManager;
  M1, M2: THbDockLayoutModel;
  Ctx: THbLayoutContextKey;
  Mons: TArray<THbMonitorWorkareaInfo>;
  Res: THbDockLayoutImportResult;
  Logs: TArray<THbSecurityRejectLog>;
  StateDir: string;
begin
  Mons := [MakeMon('MON1', Rect(0, 0, 1920, 1080), Rect(0, 0, 1920, 1040), 96, True)];
  StateDir := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) + 'hb_dock_state_test';
  Mgr := THbDisplayStateManager.Create('app1', 'user1', StateDir, nil);
  M1 := THbDockLayoutModel.Create;
  M2 := THbDockLayoutModel.Create;
  try
    Ctx := THbLayoutContextKey.Create('app1', 'user1', 'WorkSurface', 'MON1', 96);
    M1.Dock('nav', dpLeft, '', 0.28);
    M1.Dock('main', dpRight, 'nav', 0.72);
    Assert.IsTrue(M1.SaveToStateManager(Mgr, Ctx));

    Assert.IsTrue(M2.LoadFromStateManager(Mgr, Ctx, ['nav', 'main'], Mons, Res), Res.ErrorMessage);
    Assert.IsTrue(M2.ContainsInstance('nav'));
    Assert.IsTrue(M2.ContainsInstance('main'));

    // ftLayoutJson validates JSON syntax & object structure & PII guard
    Assert.IsFalse(Mgr.SetValue(Ctx.SurfaceId, Ctx.ToString, 'dock_layout_json', 'not json'));
    Assert.IsFalse(Mgr.SetValue(Ctx.SurfaceId, Ctx.ToString, 'dock_layout_json', '[1,2,3]'));
    Logs := Mgr.GetSecurityLogs;
    Assert.AreEqual<Integer>(2, Length(Logs));
    Assert.AreEqual('INVALID_LAYOUT_JSON_SYNTAX', Logs[0].Reason);
    Assert.AreEqual('LAYOUT_JSON_MUST_BE_OBJECT', Logs[1].Reason);
  finally
    M2.Free;
    M1.Free;
    Mgr.Free;
    if TDirectory.Exists(StateDir) then
      TDirectory.Delete(StateDir, True);
  end;
end;

{ TTestHbFloatingAndMonitorGuard }

procedure TTestHbDockLayoutModel.Test_CollapseToSingleGroup_KeepsTreeOrder_And_InstanceIdsInJson;
var
  Model: THbDockLayoutModel;
  Grp: THbDockTabGroupNode;
  Flt: THbDockFloatNode;
  Ids: TArray<string>;
  Err: string;
begin
  Model := THbDockLayoutModel.Create;
  try
    Assert.IsTrue(Model.Dock('a', dpCenterTab));
    Assert.IsTrue(Model.Dock('b', dpRight, 'a', 0.4));
    Assert.IsTrue(Model.Dock('c', dpBottom, 'b'));
    Assert.IsTrue(Model.Float('f', MakePlacement('MON1', 100, 100, 420, 320, 96)));

    // 导出的 JSON 能原样读回实例号：树的阅读顺序在前，悬浮节点在后
    Ids := THbDockLayoutModel.InstanceIdsInJson(Model.ExportToJson);
    Assert.AreEqual<Integer>(4, Length(Ids), 'every instance in the layout must be reported');
    Assert.AreEqual<string>('a', Ids[0]);
    Assert.AreEqual<string>('b', Ids[1]);
    Assert.AreEqual<string>('c', Ids[2]);
    Assert.AreEqual<string>('f', Ids[3]);
    SetLength(Ids, 0);
    Ids := THbDockLayoutModel.InstanceIdsInJson('not json at all');
    Assert.AreEqual<Integer>(0, Length(Ids), 'a broken payload must report no instances instead of raising');

    Assert.IsTrue(Model.CollapseToSingleGroup, 'collapsing a split tree must report success');
    Assert.IsTrue(Model.Root is THbDockTabGroupNode, 'all splits must be gone');
    Grp := Model.FindFirstGroup;
    Assert.IsNotNull(Grp);
    Assert.AreEqual<Integer>(3, Grp.InstanceIds.Count, 'every docked instance must land in the first group');
    Assert.AreEqual<string>('a', Grp.InstanceIds[0], 'tree reading order must be kept');
    Assert.AreEqual<string>('a', Grp.ActiveInstanceId, 'the first group must keep its active tab');
    Assert.AreEqual<string>('b', Grp.InstanceIds[1]);
    Assert.AreEqual<string>('c', Grp.InstanceIds[2]);
    Assert.IsTrue(Model.FindFloatByInstance('f', Flt), 'floating nodes must not be touched');
    Assert.IsTrue(Model.ValidateTree(Err), Err);
    Model.CollapseToSingleGroup;
    Assert.AreEqual<Integer>(3, Grp.InstanceIds.Count, 'collapsing an already flat tree must be a harmless no-op');
    Assert.IsTrue(Model.ValidateTree(Err), Err);
  finally
    Model.Free;
  end;
end;

procedure TTestHbFloatingAndMonitorGuard.Test_FloatingOptions_PercentToAlpha_And_CapacityPolicies;
var
  Opts: THbFloatingOptions;
  Pol: THbFloatingCapacityPolicy;
  Mgr: THbFloatingWindowManager;
  I: Integer;
  F: THbFloatingForm;
  K: THbFloatingScopeKey;
  Raised: Boolean;
begin
  Opts := THbFloatingOptions.DefaultOptions;
  Assert.AreEqual<Byte>(255, Opts.Opacity);
  Assert.IsFalse(Opts.Topmost);
  Assert.IsFalse(Opts.ClickThrough);
  Assert.IsFalse(Opts.NoActivate);

  Assert.AreEqual<Byte>(102, THbFloatingOptions.PercentToAlpha(0));
  Assert.AreEqual<Byte>(102, THbFloatingOptions.PercentToAlpha(40));
  Assert.AreEqual<Byte>(204, THbFloatingOptions.PercentToAlpha(80));
  Assert.AreEqual<Byte>(255, THbFloatingOptions.PercentToAlpha(100));
  Assert.AreEqual<Byte>(255, THbFloatingOptions.PercentToAlpha(150));

  // DefaultPolicy: RaiseOnExceeded = False -> returns nil gracefully when all pinned
  Pol := THbFloatingCapacityPolicy.DefaultPolicy;
  Assert.IsFalse(Pol.RaiseOnExceeded);
  Pol.NormalCapacity := 2;
  Pol.SmallScreenCapacity := 2;
  Mgr := THbFloatingWindowManager.Create(nil, Pol);
  try
    for I := 1 to 2 do
    begin
      K := THbFloatingScopeKey.Create('app', 'acc', 'src', Format('obj%d', [I]));
      F := Mgr.OpenOrShow(K, Format('F%d', [I]));
      Assert.IsNotNull(F);
      Mgr.SetPinned(K, True);
    end;
    F := Mgr.OpenOrShow(THbFloatingScopeKey.Create('app', 'acc', 'src', 'obj3'), 'F3');
    Assert.IsNull(F, 'Capacity overflow without RaiseOnExceeded must return nil');
  finally
    Mgr.Free;
  end;

  // RaiseOnExceeded = True preserves legacy exception
  Pol.RaiseOnExceeded := True;
  Mgr := THbFloatingWindowManager.Create(nil, Pol);
  try
    for I := 1 to 2 do
    begin
      K := THbFloatingScopeKey.Create('app', 'acc', 'src', Format('ex%d', [I]));
      Mgr.OpenOrShow(K, Format('EX%d', [I]));
      Mgr.SetPinned(K, True);
    end;
    Raised := False;
    try
      Mgr.OpenOrShow(THbFloatingScopeKey.Create('app', 'acc', 'src', 'ex3'), 'EX3');
    except
      on E: EHbFloatingCapacityException do
        Raised := True;
    end;
    Assert.IsTrue(Raised, 'RaiseOnExceeded=True must raise EHbFloatingCapacityException');
  finally
    Mgr.Free;
  end;

  // UnlimitedPolicy keeps Unlimited = True (not reset by Create constructor)
  Mgr := THbFloatingWindowManager.Create(nil, THbFloatingCapacityPolicy.UnlimitedPolicy);
  try
    Assert.IsTrue(Mgr.Registry.Policy.Unlimited);
    for I := 1 to 5 do
    begin
      F := Mgr.OpenOrShow(THbFloatingScopeKey.Create('app', 'acc', 'src', Format('u%d', [I])), Format('U%d', [I]));
      Assert.IsNotNull(F);
    end;
    Assert.AreEqual(5, Mgr.GetOpenFormCount);
  finally
    Mgr.Free;
  end;
end;

procedure TTestHbFloatingAndMonitorGuard.Test_FloatingForm_Topmost_Alpha_ClickThrough_NoActivate_UpdateBounds;
var
  Mgr: THbFloatingWindowManager;
  K: THbFloatingScopeKey;
  Form: THbFloatingForm;
  HwndBefore, HwndAfter: HWND;
  ExStyle: NativeInt;
  Opts: THbFloatingOptions;
  State: THbFloatingWindowState;
  Hit: LRESULT;
begin
  THbTheme.Initialize;
  Mgr := THbFloatingWindowManager.Create(nil);
  try
    K := THbFloatingScopeKey.Create('app', 'acc', 'src', 'item1');
    Form := Mgr.OpenOrShow(K, 'FloatTest');
    Assert.IsNotNull(Form);
    Form.HandleNeeded;
    HwndBefore := Form.Handle;

    Opts := THbFloatingOptions.DefaultOptions;
    Opts.Topmost := True;
    Opts.Opacity := THbFloatingOptions.PercentToAlpha(70);
    Opts.ClickThrough := True;
    Opts.NoActivate := True;
    Opts.Anchor := faTopRight;
    Opts.AnchorOffsetDip := Point(16, 16);
    Form.ApplyOptions(Opts);

    HwndAfter := Form.Handle;
    Assert.AreEqual<NativeUInt>(HwndBefore, HwndAfter, 'Topmost/Alpha/ClickThrough must NOT recreate HWND');

    ExStyle := GetWindowLongPtr(Form.Handle, GWL_EXSTYLE);
    Assert.AreNotEqual<NativeInt>(0, ExStyle and NativeInt(WS_EX_TOPMOST));
    Assert.AreNotEqual<NativeInt>(0, ExStyle and NativeInt(WS_EX_LAYERED));
    Assert.AreNotEqual<NativeInt>(0, ExStyle and NativeInt(WS_EX_TRANSPARENT));
    Assert.AreNotEqual<NativeInt>(0, ExStyle and NativeInt(WS_EX_NOACTIVATE));

    Hit := SendMessage(Form.Handle, WM_MOUSEACTIVATE, 0, MakeLParam(HTCLIENT, WM_LBUTTONDOWN));
    Assert.AreEqual<NativeInt>(MA_NOACTIVATE, Hit);

    Mgr.ResetAllClickThroughInteractive;
    ExStyle := GetWindowLongPtr(Form.Handle, GWL_EXSTYLE);
    Assert.AreEqual<NativeInt>(0, ExStyle and NativeInt(WS_EX_TRANSPARENT),
      'ResetAllClickThroughInteractive must remove WS_EX_TRANSPARENT');

    Form.SetBounds(Form.Left + 25, Form.Top + 30, 520, 380);
    Assert.IsTrue(Mgr.Registry.TryGetWindow(K, State));
    Assert.AreEqual(Form.Left, State.Left);
    Assert.AreEqual(Form.Top, State.Top);
    Assert.AreEqual(520, State.Width);
    Assert.AreEqual(380, State.Height);
  finally
    Mgr.Free;
  end;
end;

procedure TTestHbFloatingAndMonitorGuard.Test_MonitorGuard_EnsureVisible_And_CaptureRestorePlacement;
var
  Frm: TCustomForm;
  Place: THbMonitorPlacement;
begin
  Frm := THbFloatingForm.CreateNew(nil);
  try
    Frm.SetBounds(-99999, -99999, 420, 320);
    Assert.IsTrue(THbMonitorGuard.EnsureWindowVisible(Frm, 32));
    Assert.IsTrue(Frm.Left > -99999, 'Offscreen window must be rescued');
    Assert.IsTrue(THbMonitorGuardMath.IsTitleBarSufficientlyVisible(
      Frm.BoundsRect, THbMonitorGuard.GetAllMonitorWorkareas, 32));

    Place := THbMonitorGuard.CapturePlacement(Frm);
    Frm.SetBounds(0, 0, 100, 100);
    Assert.IsTrue(THbMonitorGuard.RestorePlacement(Frm, Place));
    Assert.AreEqual(420, Frm.Width);
  finally
    Frm.Free;
  end;
end;

type
  THbFloatingFormCracker = class(THbFloatingForm);
  THbDockPanelCracker = class(THbDockPanel);

  THbPageControlCracker = class(THbPageControl);

  TRemovalTracker = class(TComponent)
  public
    Removed: Boolean;
    procedure Watch(AComponent: TComponent);
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  end;

  TChangeCounter = class
  public
    Count: Integer;
    procedure Changed(Sender: TObject);
  end;

  TTabDragRecorder = class
  public
    Phases: string;
    LastIndex: Integer;
    LastPt: TPoint;
    procedure Drag(Sender: TObject; ATabIndex: Integer; APhase: THbTabDragPhase; const AScreenPt: TPoint);
  end;

  TFloatCloseTracker = class
  public
    Count: Integer;
    FreeOnClose: Boolean;
    RefForm: THbFloatingForm;
    procedure HandleClose(Sender: TObject; const AKey: THbFloatingScopeKey);
  end;

procedure TFloatCloseTracker.HandleClose(Sender: TObject; const AKey: THbFloatingScopeKey);
begin
  Inc(Count);
  if FreeOnClose and (Sender is THbFloatingForm) then
  begin
    RefForm := nil;
    THbFloatingForm(Sender).Free;
  end;
end;

procedure TTestHbFloatingAndMonitorGuard.Test_FloatingForm_Escape_And_DoClose_SingleNotification_And_SelfFree;
var
  Frm: THbFloatingForm;
  Tracker: TFloatCloseTracker;
  Key: Word;
begin
  Tracker := TFloatCloseTracker.Create;
  Frm := THbFloatingForm.CreateNew(nil);
  try
    Tracker.RefForm := Frm;
    Frm.OnFloatingClose := Tracker.HandleClose;
    Frm.SetBounds(120, 120, 320, 220);
    Frm.ShowNoActivate;

    Key := VK_ESCAPE;
    THbFloatingFormCracker(Frm).KeyDown(Key, []);
    Application.ProcessMessages;
    Assert.AreEqual<Word>(0, Key, 'VK_ESCAPE must be consumed');
    Assert.AreEqual<Integer>(1, Tracker.Count, 'ESC close must emit OnFloatingClose exactly once (no double trigger)');

    // Re-show must reset FClosingNotified so a second close notifies again
    Frm.ShowNoActivate;
    Key := VK_ESCAPE;
    THbFloatingFormCracker(Frm).KeyDown(Key, []);
    Application.ProcessMessages;
    Assert.AreEqual<Integer>(2, Tracker.Count, 'Re-shown floating form must notify once on subsequent close');

    // Re-showing BEFORE queued deferred close runs must invalidate the stale close notification
    Frm.ShowNoActivate;
    Key := VK_ESCAPE;
    THbFloatingFormCracker(Frm).KeyDown(Key, []);
    Frm.ShowNoActivate;
    Application.ProcessMessages;
    Assert.AreEqual<Integer>(2, Tracker.Count, 'Stale deferred close message must be ignored after re-show');
    Assert.IsTrue(Frm.Visible, 'Re-shown floating form must remain visible');

    // Handler freeing Sender inside OnFloatingClose must not cause Use-After-Free
    Tracker.Count := 0;
    Tracker.FreeOnClose := True;
    Frm.ShowNoActivate;
    Key := VK_ESCAPE;
    THbFloatingFormCracker(Frm).KeyDown(Key, []);
    Application.ProcessMessages;
    Frm := Tracker.RefForm;
    Assert.AreEqual<Integer>(1, Tracker.Count, 'Deferred OnFloatingClose freeing Self must execute once cleanly');
    Assert.IsNull(Frm, 'Form pointer should have been freed cleanly inside callback');
  finally
    Frm.Free;
    Tracker.Free;
  end;
end;

procedure TTestHbFloatingAndMonitorGuard.Test_FloatingForm_ShowNoActivate_PreservesTopmost_And_WMDisplayChange_Clamps;
var
  Frm: THbFloatingForm;
  Opts: THbFloatingOptions;
  ExStyle, Hit: NativeInt;
  Areas: TArray<THbMonitorWorkareaInfo>;
begin
  Frm := THbFloatingForm.CreateNew(nil);
  try
    Opts := THbFloatingOptions.DefaultOptions;
    Opts.Topmost := True;
    Opts.NoActivate := True;
    Frm.ApplyOptions(Opts);
    Frm.SetBounds(100, 100, 320, 220);
    Frm.ShowNoActivate;

    ExStyle := GetWindowLongPtr(Frm.Handle, GWL_EXSTYLE);
    Assert.AreNotEqual<NativeInt>(0, ExStyle and NativeInt(WS_EX_TOPMOST),
      'ShowNoActivate must preserve WS_EX_TOPMOST when Options.Topmost = True');
    Assert.AreNotEqual<NativeInt>(0, ExStyle and NativeInt(WS_EX_NOACTIVATE),
      'ShowNoActivate must keep WS_EX_NOACTIVATE when Options.NoActivate = True');
    Assert.AreNotEqual<HWND>(Frm.Handle, GetForegroundWindow,
      'ShowNoActivate must not steal OS foreground focus');
    Hit := SendMessage(Frm.Handle, WM_MOUSEACTIVATE, 0, MakeLParam(HTCLIENT, WM_LBUTTONDOWN));
    Assert.AreEqual<NativeInt>(MA_NOACTIVATE, Hit);

    // Counterfactual offscreen move via SetWindowPos (within signed 16-bit coordinate range)
    Areas := THbMonitorGuard.GetAllMonitorWorkareas;
    SetWindowPos(Frm.Handle, 0, 25000, 25000, 320, 220, SWP_NOZORDER or SWP_NOACTIVATE);
    Assert.IsFalse(THbMonitorGuardMath.IsTitleBarSufficientlyVisible(Frm.BoundsRect, Areas, 32),
      'Precondition: window placed at (25000,25000) must be offscreen before WM_DISPLAYCHANGE');

    Frm.Perform(WM_DISPLAYCHANGE, 0, 0);
    Assert.IsTrue(THbMonitorGuardMath.IsTitleBarSufficientlyVisible(Frm.BoundsRect, Areas, 32),
      'WM_DISPLAYCHANGE must clamp floating form back into visible monitor workarea');
  finally
    Frm.Free;
  end;
end;

procedure TTestHbFloatingAndMonitorGuard.Test_FloatingWindowManager_CloseAll_SafeSnapshot;
var
  Mgr: THbFloatingWindowManager;
  I: Integer;
begin
  Mgr := THbFloatingWindowManager.Create;
  try
    for I := 1 to 3 do
      Assert.IsNotNull(Mgr.OpenOrShow(THbFloatingScopeKey.Create('app', 'acc', 'src', Format('m%d', [I])), Format('M%d', [I])));
    Assert.AreEqual<Integer>(3, Mgr.GetOpenFormCount);
    Mgr.CloseAll;
    Assert.AreEqual<Integer>(0, Mgr.GetOpenFormCount);
    Assert.AreEqual<Integer>(0, Length(Mgr.Registry.GetOpenWindows));
  finally
    Mgr.Free;
  end;
end;

{ Helper content mocks for D2/D5 tests }

type
  TMockDockContent = class(TCustomControl, IHbDockPanelContent)
  private
    FId: string;
    FTitle: string;
    FAttachedCount: Integer;
    FBeforeReparentCount: Integer;
    FAfterReparentCount: Integer;
    FClosedCount: Integer;
    FDisposeCount: Integer;
    FDisposeOnMainThread: Boolean;
    FAllowClose: Boolean;
    FRaiseOnBeforeReparent: Boolean;
    FLastSurface: THbDockPosition;
    FUnsubscribed: Boolean;
    FLogicalData: string;
  public
    constructor CreateContent(AOwner: TComponent; const AId, ATitle: string);
    function GetInstanceId: string;
    function GetTitle: string;
    procedure OnAttached(const ASiteOrForm: TObject; const ASubscriptions: IHbDockSubscriptionBag);
    procedure OnBeforeReparent(ANewSurface: THbDockPosition);
    procedure OnAfterReparent(ANewSurface: THbDockPosition);
    procedure OnBeforeClose(var ACanClose: Boolean);
    procedure OnClosed;
    procedure OnDispose;
  end;

constructor TMockDockContent.CreateContent(AOwner: TComponent; const AId, ATitle: string);
begin
  inherited Create(AOwner);
  FId := AId;
  FTitle := ATitle;
  FAllowClose := True;
  FLogicalData := 'state_' + AId;
end;

function TMockDockContent.GetInstanceId: string;
begin
  Result := FId;
end;

function TMockDockContent.GetTitle: string;
begin
  Result := FTitle;
end;

procedure TMockDockContent.OnAttached(const ASiteOrForm: TObject;
  const ASubscriptions: IHbDockSubscriptionBag);
begin
  Inc(FAttachedCount);
  if ASubscriptions <> nil then
    ASubscriptions.Add(
      procedure
      begin
        FUnsubscribed := True;
      end);
end;

procedure TMockDockContent.OnBeforeReparent(ANewSurface: THbDockPosition);
begin
  Inc(FBeforeReparentCount);
  if FRaiseOnBeforeReparent then
    raise Exception.Create('Simulated plugin reparent fault');
end;

procedure TMockDockContent.OnAfterReparent(ANewSurface: THbDockPosition);
begin
  Inc(FAfterReparentCount);
  FLastSurface := ANewSurface;
end;

procedure TMockDockContent.OnBeforeClose(var ACanClose: Boolean);
begin
  ACanClose := FAllowClose;
end;

procedure TMockDockContent.OnClosed;
begin
  Inc(FClosedCount);
end;

procedure TMockDockContent.OnDispose;
begin
  Inc(FDisposeCount);
  FDisposeOnMainThread := (TThread.CurrentThread.ThreadID = MainThreadID);
end;

{ TTestHbDockSiteAndLifecycle }

procedure TTestHbDockSiteAndLifecycle.Test_DockSite_ModelDriven_SplitDepth2_GuideOverlay_HitTest;
var
  HostForm: TCustomForm;
  Site: THbDockSite;
  P1, P2, P3, P4, PBlocked: THbDockPanel;
begin
  THbTheme.Initialize;
  HostForm := NewHostForm(100, 100, 900, 600);
  try
    Site := THbDockSite.Create(HostForm);
    Site.Parent := HostForm;
    Site.Align := alClient;
    Assert.AreEqual(2, Site.MaxInteractiveSplitDepth, 'Default interactive split depth must be 2');

    P1 := THbDockPanel.Create(Site);
    P1.InstanceId := 'p1';
    P1.Title := 'Panel 1';
    P2 := THbDockPanel.Create(Site);
    P2.InstanceId := 'p2';
    P2.Title := 'Panel 2';
    P3 := THbDockPanel.Create(Site);
    P3.InstanceId := 'p3';
    P3.Title := 'Panel 3';
    P4 := THbDockPanel.Create(Site);
    P4.InstanceId := 'p4';
    P4.Title := 'Panel 4';

    Assert.IsTrue(Site.DockPanel(P1, dpLeft, '', 0.30, True));
    Assert.IsTrue(Site.DockPanel(P2, dpRight, 'p1', 0.35, True));
    // Interactive split on P2 (depth=1 -> split creates depth=2)
    Assert.IsTrue(Site.DockPanel(P3, dpBottom, 'p2', 0.40, True));
    Assert.IsFalse(Site.CanSplitInteractive('p3'), 'Depth 2 leaf must block further interactive split');

    // Interactive attempt to split P3 again degrades to CenterTab in P3 group
    Assert.IsTrue(Site.DockPanel(P4, dpRight, 'p3', 0.35, True));
    Assert.AreEqual<Integer>(2, Site.Model.GetSplitDepthForInstance('p4'));

    // AllowedAreas check
    PBlocked := THbDockPanel.Create(Site);
    PBlocked.InstanceId := 'blocked';
    PBlocked.AllowedAreas := [dpLeft, dpCenterTab];
    Assert.IsFalse(Site.DockPanel(PBlocked, dpRight, 'p1', 0.35, False));

    // Guide zone hit-testing & preview rect geometry
    Assert.AreEqual(Ord(dgzLeft), Ord(Site.HitTestGuideZone(Point(10, Site.Height div 2))));
    Assert.AreEqual(Ord(dgzRight), Ord(Site.HitTestGuideZone(Point(Site.Width - 10, Site.Height div 2))));
    Assert.AreEqual(Ord(dgzCenterTab), Ord(Site.HitTestGuideZone(Point(Site.Width div 2, Site.Height div 2))));
    Assert.IsTrue(Site.ComputeGuideZoneRect(dgzLeft).Width > 0);
    Site.ActiveGuideZone := dgzLeft;
    Site.ActiveGuideZone := dgzNone;
  finally
    HostForm.Free;
  end;
end;

procedure TTestHbDockSiteAndLifecycle.Test_DockPanel_TearOff_DockBack_SiteFree_NoEInvalidPointer;
var
  HostForm: TCustomForm;
  Site: THbDockSite;
  Panel: THbDockPanel;
  Content: TMockDockContent;
  OriginalPtr: Pointer;
begin
  THbTheme.Initialize;
  HostForm := NewHostForm(100, 100, 800, 500);
  Site := THbDockSite.Create(HostForm);
  Site.Parent := HostForm;
  Site.Align := alClient;

  Panel := THbDockPanel.Create(Site);
  Panel.InstanceId := 'tear_panel';
  Panel.Title := 'Tearable';
  Content := TMockDockContent.CreateContent(nil, 'tear_panel', 'Tearable');
  OriginalPtr := Pointer(Content);
  try
    Panel.AttachContent(Content, dpoCallerOwned);
    Site.DockPanel(Panel, dpLeft, '', 0.35);

    // TearOff -> uses THbFloatingForm with Owner <> Parent and preserves business object
    Panel.TearOffToFloat;
    Assert.IsTrue(Panel.IsFloating);
    Assert.IsNotNull(Panel.FloatForm);
    Assert.IsTrue(Panel.Owner <> Panel.FloatForm, 'Owner <> Parent invariant must hold');
    Assert.AreEqual<Pointer>(OriginalPtr, Pointer(Panel.ContentObject),
      'Business object pointer must stay intact across TearOffToFloat');
    Assert.AreEqual('state_tear_panel', Content.FLogicalData);
    Assert.IsTrue(Content.FBeforeReparentCount >= 1);
    Assert.IsTrue(Content.FAfterReparentCount >= 1);

    // DockBack -> restores cleanly while keeping exact same Content object
    Panel.DockBackTo(Site, dpCenterTab);
    Assert.IsFalse(Panel.IsFloating);
    Assert.IsNull(Panel.FloatForm);
    Assert.AreEqual<Pointer>(OriginalPtr, Pointer(Panel.ContentObject));

    // Re-tear off and destroy HostForm/Site directly (D0 EInvalidPointer regression guard!)
    Panel.TearOffToFloat;
    Assert.IsTrue(Panel.IsFloating);
    HostForm.Free;
    HostForm := nil;

    Assert.AreEqual(1, Content.FClosedCount);
    Assert.AreEqual(1, Content.FDisposeCount);
    Assert.IsTrue(Content.FUnsubscribed);
    Assert.IsTrue(Content.FDisposeOnMainThread);
  finally
    HostForm.Free;
    Content.Free;
  end;
end;

/// 撕离/回停只允许挪窗口，不允许重建后代句柄：嵌入的外部进程子窗口（Worker 宿主）
/// 挂在后代 HWND 下，父句柄一重建它们就被系统连带销毁，浏览器当场消失。

procedure TRemovalTracker.Watch(AComponent: TComponent);
begin
  AComponent.FreeNotification(Self);
end;

procedure TRemovalTracker.Notification(AComponent: TComponent; Operation: TOperation);
begin
  inherited;
  if Operation = opRemove then
    Removed := True;
end;

procedure TChangeCounter.Changed(Sender: TObject);
begin
  Inc(Count);
end;

procedure TTabDragRecorder.Drag(Sender: TObject; ATabIndex: Integer; APhase: THbTabDragPhase;
  const AScreenPt: TPoint);
const
  PhaseNames: array[THbTabDragPhase] of string = ('Press', 'Begin', 'Move', 'Drop', 'Cancel');
begin
  if Phases <> '' then
    Phases := Phases + ',';
  Phases := Phases + PhaseNames[APhase];
  LastIndex := ATabIndex;
  LastPt := AScreenPt;
end;
procedure TTestHbDockSiteAndLifecycle.Test_DockPanel_TearOff_DockBack_PreserveDescendantHwnd;
var
  HostForm: TCustomForm;
  Site: THbDockSite;
  Panel: THbDockPanel;
  Child, GrandChild: TPanel;
  ChildWnd, GrandWnd: HWND;
begin
  THbTheme.Initialize;
  HostForm := NewHostForm(100, 100, 800, 500);
  try
    Site := THbDockSite.Create(HostForm);
    Site.Parent := HostForm;
    Site.Align := alClient;
    Panel := THbDockPanel.Create(Site);
    Panel.InstanceId := 'hwnd_panel';
    Panel.Title := 'HwndKeeper';
    Site.DockPanel(Panel, dpLeft, '', 0.35);
    Child := TPanel.Create(Panel);
    Child.Parent := Panel;
    Child.Align := alClient;
    GrandChild := TPanel.Create(Child);
    GrandChild.Parent := Child;
    ChildWnd := Child.Handle;
    GrandWnd := GrandChild.Handle;

    // 换面（RebuildFromModel）是撕离/回停的共同路径，先单独钉住它不重建后代句柄
    Site.RebuildFromModel;
    Assert.AreEqual<NativeUInt>(NativeUInt(ChildWnd), NativeUInt(Child.Handle),
      'RebuildFromModel recreated the child HWND');
    Assert.AreEqual<NativeUInt>(NativeUInt(GrandWnd), NativeUInt(GrandChild.Handle),
      'RebuildFromModel recreated the grandchild HWND');

    Panel.TearOffToFloat;
    Assert.IsTrue(Panel.IsFloating, 'tear-off should float');
    Assert.AreEqual<NativeUInt>(NativeUInt(ChildWnd), NativeUInt(Child.Handle),
      'TearOffToFloat recreated the child HWND');
    Assert.AreEqual<NativeUInt>(NativeUInt(GrandWnd), NativeUInt(GrandChild.Handle),
      'TearOffToFloat recreated the grandchild HWND');

    Panel.DockBackTo(Site, dpLeft);
    Assert.IsFalse(Panel.IsFloating, 'dock back should re-dock');
    Assert.AreEqual<NativeUInt>(NativeUInt(ChildWnd), NativeUInt(Child.Handle),
      'DockBackTo recreated the child HWND');
    Assert.AreEqual<NativeUInt>(NativeUInt(GrandWnd), NativeUInt(GrandChild.Handle),
      'DockBackTo recreated the grandchild HWND');
  finally
    HostForm.Free;
  end;
end;

procedure TTestHbDockSiteAndLifecycle.Test_DockPanel_OnClosingVeto_Ownership_And_Dispose;
var
  Panel: THbDockPanel;
  HostOwnedObj, CallerOwnedObj: TMockDockContent;
begin
  THbTheme.Initialize;

  // 1. OnBeforeClose veto prevents closing
  Panel := THbDockPanel.Create(nil);
  CallerOwnedObj := TMockDockContent.CreateContent(nil, 'c1', 'Caller');
  try
    CallerOwnedObj.FAllowClose := False;
    Panel.AttachContent(CallerOwnedObj, dpoCallerOwned);
    Assert.IsFalse(Panel.RequestClose, 'Vetoed OnBeforeClose must abort close');
    Assert.AreEqual(0, CallerOwnedObj.FClosedCount);

    CallerOwnedObj.FAllowClose := True;
    Assert.IsTrue(Panel.RequestClose);
    Assert.AreEqual(1, CallerOwnedObj.FClosedCount);
    Assert.AreEqual(1, CallerOwnedObj.FDisposeCount);
    Assert.IsTrue(CallerOwnedObj.FUnsubscribed);
  finally
    Panel.Free;
    CallerOwnedObj.Free;
  end;

  // 2. dpoHostOwned frees attached object once cleanly on close
  Panel := THbDockPanel.Create(nil);
  HostOwnedObj := TMockDockContent.CreateContent(nil, 'h1', 'HostOwned');
  try
    Panel.AttachContent(HostOwnedObj, dpoHostOwned);
    Assert.IsTrue(Panel.RequestClose);
    Assert.IsNull(Panel.ContentObject);
  finally
    Panel.Free;
  end;
end;

procedure TTestHbDockSiteAndLifecycle.Test_DockPanel_FaultCircuitBreaker_ForceQueue;
var
  HostForm: TCustomForm;
  Site: THbDockSite;
  Panel: THbDockPanel;
  FaultContent: TMockDockContent;
begin
  THbTheme.Initialize;
  HostForm := TForm.CreateNew(nil);
  try
    Site := THbDockSite.Create(HostForm);
    Site.Parent := HostForm;
    Site.Align := alClient;
    Panel := THbDockPanel.Create(Site);
    Panel.InstanceId := 'fault_p';
    FaultContent := TMockDockContent.CreateContent(nil, 'fault_p', 'Fault');
    try
      FaultContent.FRaiseOnBeforeReparent := True;
      Panel.AttachContent(FaultContent, dpoCallerOwned);
      Assert.IsFalse(FaultContent.FUnsubscribed);

      // Should isolate exception without crashing test runner / host
      Site.DockPanel(Panel, dpLeft, '', 0.35);
      Assert.AreEqual(Ord(dplsFaulted), Ord(Panel.LifecycleState));
      Assert.AreEqual('OnBeforeReparent', Panel.LastFaultStep);
      Assert.IsTrue(FaultContent.FUnsubscribed, 'Subscriptions must be disposed on fault');

      // Pump queued TThread.ForceQueue async circuit breaker
      CheckSynchronize(50);
      Application.ProcessMessages;
      Assert.IsTrue(Panel.CircuitTripped, 'Async ForceQueue must trip self-destruct circuit breaker');
    finally
      HostForm.Free;
      FaultContent.Free;
    end;
  except
    raise;
  end;
end;

procedure TTestHbDockSiteAndLifecycle.Test_DockSite_20Panels_3Rounds_ResourceReturn;
var
  HostForm: TCustomForm;
  Site: THbDockSite;
  RoundIdx, I, BaseGdi, BaseUser, Rnd1Gdi, Rnd1User, Rnd3Gdi, Rnd3User, EndGdi, EndUser: Integer;
  Rnd3Handles, EndHandles: DWORD;
  Created: TList<THbDockPanel>;
  P: THbDockPanel;
begin
  THbTheme.Initialize;
  HostForm := NewHostForm(50, 50, 1200, 800);
  Site := THbDockSite.Create(HostForm);
  Site.Parent := HostForm;
  Site.Align := alClient;
  Created := TList<THbDockPanel>.Create;
  try
    // Warmup 1 full 20-panel open/float/dockback/close cycle so one-shot GDI+/DWM/VCL caches settle
    for I := 1 to 20 do
    begin
      P := THbDockPanel.Create(nil);
      P.InstanceId := Format('w_%d', [I]);
      P.Title := Format('Warm %d', [I]);
      Site.DockPanel(P, THbDockPosition(I mod 5), '', 0.35);
      Created.Add(P);
    end;
    for I := 0 to 3 do
      Created[I].TearOffToFloat;
    for I := 0 to 3 do
      Created[I].DockBackTo(Site, dpCenterTab);
    for I := 0 to Created.Count - 1 do
    begin
      Created[I].RequestClose;
      Created[I].Free;
    end;
    Created.Clear;
    Sleep(20);
    Application.ProcessMessages;
    GdiFlush;

    BaseGdi := GetGuiResources(GetCurrentProcess, GR_GDIOBJECTS);
    BaseUser := GetGuiResources(GetCurrentProcess, GR_USEROBJECTS);
    Rnd1Gdi := BaseGdi;
    Rnd1User := BaseUser;
    Rnd3Gdi := BaseGdi;
    Rnd3User := BaseUser;
    Rnd3Handles := 0;
    EndHandles := 0;

    for RoundIdx := 1 to 4 do
    begin
      for I := 1 to 20 do
      begin
        P := THbDockPanel.Create(nil);
        P.InstanceId := Format('r%d_p%d', [RoundIdx, I]);
        P.Title := Format('Panel %d', [I]);
        Site.DockPanel(P, THbDockPosition(I mod 5), '', 0.35);
        Created.Add(P);
      end;
      for I := 0 to 3 do
        Created[I].TearOffToFloat;
      for I := 0 to 3 do
        Created[I].DockBackTo(Site, dpCenterTab);
      for I := 0 to Created.Count - 1 do
      begin
        Created[I].RequestClose;
        Created[I].Free;
      end;
      Created.Clear;
      Application.ProcessMessages;
      GdiFlush;

      if RoundIdx = 1 then
      begin
        Rnd1Gdi := GetGuiResources(GetCurrentProcess, GR_GDIOBJECTS);
        Rnd1User := GetGuiResources(GetCurrentProcess, GR_USEROBJECTS);
      end
      else if RoundIdx = 3 then
      begin
        Rnd3Gdi := GetGuiResources(GetCurrentProcess, GR_GDIOBJECTS);
        Rnd3User := GetGuiResources(GetCurrentProcess, GR_USEROBJECTS);
        GetProcessHandleCount(GetCurrentProcess, Rnd3Handles);
      end;
    end;

    EndGdi := GetGuiResources(GetCurrentProcess, GR_GDIOBJECTS);
    EndUser := GetGuiResources(GetCurrentProcess, GR_USEROBJECTS);
    GetProcessHandleCount(GetCurrentProcess, EndHandles);
    Assert.IsTrue(EndGdi <= Rnd3Gdi + 2,
      Format('20x3+ GDI handles leaked (base=%d rnd1=%d rnd3=%d rnd4=%d)', [BaseGdi, Rnd1Gdi, Rnd3Gdi, EndGdi]));
    Assert.IsTrue(EndUser <= Rnd3User + 2,
      Format('20x3+ USER handles leaked (base=%d rnd1=%d rnd3=%d rnd4=%d)', [BaseUser, Rnd1User, Rnd3User, EndUser]));
    Assert.IsTrue(EndHandles <= Rnd3Handles + 4,
      Format('20x3+ kernel handles leaked (rnd3=%d rnd4=%d)', [Rnd3Handles, EndHandles]));
  finally
    for I := 0 to Created.Count - 1 do
      Created[I].Free;
    Created.Free;
    HostForm.Free;
  end;
end;

procedure TTestHbDockSiteAndLifecycle.Test_DockSite_ReorderTabInGroup_And_HeaderDragGuideZone;
var
  HostForm: TCustomForm;
  Site: THbDockSite;
  P1, P2, P3: THbDockPanel;
  Grp: THbDockTabGroupNode;
  RightTargetScreen, P3Start, P3End: TPoint;
begin
  HostForm := NewHostForm(40, 40, 800, 600);
  Site := THbDockSite.Create(HostForm);
  Site.Parent := HostForm;
  Site.Align := alClient;
  HostForm.Show;

  P1 := THbDockPanel.Create(HostForm);
  P1.InstanceId := 'p1';
  P1.Title := 'One';
  P2 := THbDockPanel.Create(HostForm);
  P2.InstanceId := 'p2';
  P2.Title := 'Two';
  P3 := THbDockPanel.Create(HostForm);
  P3.InstanceId := 'p3';
  P3.Title := 'Three';
  try
    Site.DockPanel(P1, dpCenterTab, '', 0.35);
    Site.DockPanel(P2, dpCenterTab, 'p1', 0.35);
    Site.DockPanel(P3, dpCenterTab, 'p1', 0.35);

    Assert.IsTrue(Site.Model.FindGroupByInstance('p1', Grp));
    Assert.IsTrue(Site.ReorderTabInGroup(Grp.NodeId, 'p3', 0), 'ReorderTabInGroup must succeed');
    Assert.AreEqual('p3', Grp.InstanceIds[0]);

    // Controlled header drag of P3 toward Site's right edge must activate dgzRight and dock right on release
    RightTargetScreen := Site.ClientToScreen(Point(Site.Width - 16, 100));
    P3Start := Point(24, 10);
    P3End := P3.ScreenToClient(RightTargetScreen);
    THbDockPanelCracker(P3).MouseDown(mbLeft, [], P3Start.X, P3Start.Y);
    THbDockPanelCracker(P3).MouseMove([], P3End.X, P3End.Y);
    Assert.AreEqual(dgzRight, Site.ActiveGuideZone, 'Dragging dock panel header to right edge must highlight dgzRight');
    THbDockPanelCracker(P3).MouseUp(mbLeft, [], P3End.X, P3End.Y);
    Assert.AreEqual(dgzNone, Site.ActiveGuideZone, 'MouseUp must clear ActiveGuideZone');
    Assert.AreEqual(dpRight, P3.Position, 'Dropping panel on right guide zone must split-dock right');
  finally
    HostForm.Free;
  end;
end;

procedure TTestHbDockSiteAndLifecycle.Test_DockSite_HideSinglePanelHeader_DefaultToggleSplitAndFloat;
var
  HostForm: TCustomForm;
  Site: THbDockSite;
  P1, P2: THbDockPanel;
  C1: TWinControl;
begin
  HostForm := NewHostForm(40, 40, 800, 600);
  Site := THbDockSite.Create(HostForm);
  Site.Parent := HostForm;
  Site.Align := alClient;
  Assert.IsFalse(Site.HideSinglePanelHeader, 'HideSinglePanelHeader must default to False');

  P1 := THbDockPanel.Create(HostForm);
  P1.InstanceId := 'p1';
  P1.Title := 'Single Main';
  C1 := TMockDockContent.CreateContent(HostForm, 'p1', 'Single Main');
  P1.AttachContent(C1, dpoCallerOwned);

  P2 := THbDockPanel.Create(HostForm);
  P2.InstanceId := 'p2';
  P2.Title := 'Side Inspector';
  try
    HostForm.HandleNeeded;
    Site.DockPanel(P1, dpCenterTab, '', 0.35);
    Assert.IsTrue(P1.HeaderHeightPx >= 24, 'Default HideSinglePanelHeader=False must retain panel header');
    Assert.AreEqual(P1.HeaderHeightPx, C1.Top);

    // Enable HideSinglePanelHeader on single root leaf group -> header collapses to 0
    Site.HideSinglePanelHeader := True;
    Assert.AreEqual<Integer>(0, P1.HeaderHeightPx, 'Single docked panel header must collapse when HideSinglePanelHeader=True');
    Assert.AreEqual<Integer>(0, C1.Top, 'Content must start cleanly at Top=0');
    Assert.AreEqual<Integer>(P1.Height, C1.Height);

    // Splitting site with a second panel must automatically restore both headers
    Site.DockPanel(P2, dpRight, 'p1', 0.35);
    Assert.IsTrue(P1.HeaderHeightPx >= 24, 'Split site must restore P1 header');
    Assert.AreEqual(P1.HeaderHeightPx, C1.Top);
    Assert.IsTrue(P2.HeaderHeightPx >= 24, 'Split site must show P2 header');

    // Removing P2 returns to single leaf group -> hides header again
    Site.UndockPanel(P2);
    Assert.AreEqual<Integer>(0, P1.HeaderHeightPx, 'Returning to single leaf must hide header again');
    Assert.AreEqual<Integer>(0, C1.Top);

    // Tearing off to floating window restores panel header cleanly
    P1.TearOffToFloat;
    Assert.IsTrue(P1.IsFloating);
    Assert.IsTrue(P1.HeaderHeightPx >= 24, 'Floating window must restore panel header');
    Assert.AreEqual(P1.HeaderHeightPx, C1.Top);

    // Docking back and turning HideSinglePanelHeader=False restores header
    P1.DockBackTo(Site, dpCenterTab);
    Assert.AreEqual<Integer>(0, P1.HeaderHeightPx);
    Site.HideSinglePanelHeader := False;
    Assert.IsTrue(P1.HeaderHeightPx >= 24, 'Setting HideSinglePanelHeader=False must restore header');
    Assert.AreEqual(P1.HeaderHeightPx, C1.Top);
  finally
    HostForm.Free;
  end;
end;


{ ───────────────────────── R3：拖拽停靠 / 分屏 / 布局持久化 ───────────────────────── }

procedure PumpDeferred;
begin
  CheckSynchronize(50);
  Application.ProcessMessages;
end;

// 面板的 Left/Top 相对各自的分屏窗格，比较布局位置必须先换算到站点坐标系
function LeftInSite(ASite: THbDockSite; APanel: THbDockPanel): Integer;
begin
  Result := ASite.ScreenToClient(APanel.ClientToScreen(Point(0, 0))).X;
end;

function TopInSite(ASite: THbDockSite; APanel: THbDockPanel): Integer;
begin
  Result := ASite.ScreenToClient(APanel.ClientToScreen(Point(0, 0))).Y;
end;

function FindTabBarWith(const ARoot: TWinControl; const AId: string): THbPageControl;
var
  I, J: Integer;
  C: TControl;
  Bar: THbPageControl;
begin
  Result := nil;
  for I := 0 to ARoot.ControlCount - 1 do
  begin
    C := ARoot.Controls[I];
    if C is THbPageControl then
    begin
      Bar := THbPageControl(C);
      for J := 0 to Bar.Tabs.Count - 1 do
        if SameText(Bar.Tabs[J].Id, AId) then
          Exit(Bar);
    end;
    if C is TWinControl then
    begin
      Result := FindTabBarWith(TWinControl(C), AId);
      if Result <> nil then
        Exit;
    end;
  end;
end;

procedure PressTab(Bar: THbPageControl; ATabIndex: Integer; out ADownPt: TPoint);
var
  R: TRect;
begin
  R := Bar.GetTabRect(ATabIndex);
  ADownPt := Point(R.Left + (R.Width div 2), R.Top + (R.Height div 2));
  THbPageControlCracker(Bar).MouseDown(mbLeft, [], ADownPt.X, ADownPt.Y);
end;

procedure DragTabTo(Bar: THbPageControl; const ADownPt: TPoint; const AScreenPt: TPoint);
var
  P: TPoint;
begin
  P := Bar.ScreenToClient(AScreenPt);
  THbPageControlCracker(Bar).MouseMove([], P.X, P.Y);
  THbPageControlCracker(Bar).MouseUp(mbLeft, [], P.X, P.Y);
end;

procedure DragTabToSitePoint(Site: THbDockSite; Bar: THbPageControl; ATabIndex: Integer;
  const ASitePt: TPoint);
var
  DownPt: TPoint;
begin
  PressTab(Bar, ATabIndex, DownPt);
  DragTabTo(Bar, DownPt, Site.ClientToScreen(ASitePt));
end;

function MakeDockPanel(AOwner: TComponent; const AId, ATitle: string): THbDockPanel;
begin
  Result := THbDockPanel.Create(AOwner);
  Result.InstanceId := AId;
  Result.Title := ATitle;
end;

procedure TTestHbDockSiteAndLifecycle.Test_DockSite_TabDrag_Split_Reorder_And_FloatOut;
var
  HostForm: TCustomForm;
  Site: THbDockSite;
  P1, P2, P3: THbDockPanel;
  Bar: THbPageControl;
  R0: TRect;
  DownPt, MovePt: TPoint;
  Grp: THbDockTabGroupNode;
begin
  THbTheme.Initialize;
  HostForm := NewHostForm(40, 40, 900, 600);
  Site := THbDockSite.Create(HostForm);
  Site.Parent := HostForm;
  Site.Align := alClient;
  P1 := MakeDockPanel(HostForm, 'p1', 'One');
  P2 := MakeDockPanel(HostForm, 'p2', 'Two');
  P3 := MakeDockPanel(HostForm, 'p3', 'Three');
  try
    HostForm.Show;
    Site.DockPanel(P1, dpCenterTab);
    Site.DockPanel(P2, dpCenterTab, 'p1');
    Site.DockPanel(P3, dpCenterTab, 'p1');

    // ── 按下标签：只武装拖拽会话，不算拖动，引导区不亮 ──
    Bar := FindTabBarWith(Site, 'p2');
    Assert.IsNotNull(Bar, 'center tab group must expose a tab bar');
    Assert.AreEqual<Integer>(3, Bar.Tabs.Count, 'all three panels must be tabs of the center group');
    PressTab(Bar, 1, DownPt);
    Assert.IsTrue(Site.DraggingPanel = P2, 'pressing a tab must arm a drag session for its panel');
    Assert.IsFalse(Site.IsPanelDragMoved, 'a plain press must not count as a drag');
    Assert.AreEqual<THbDockGuideZone>(dgzNone, Site.ActiveGuideZone, 'pressing must not light the guide overlay');

    // ── 拖到站点左缘：左引导区实时点亮，松手落成左右分屏 ──
    MovePt := Bar.ScreenToClient(Site.ClientToScreen(Point(12, Site.Height div 2)));
    THbPageControlCracker(Bar).MouseMove([], MovePt.X, MovePt.Y);
    Assert.IsTrue(Site.IsPanelDragMoved, 'moving past the threshold must start the tab drag session');
    Assert.IsTrue(Site.DraggingPanel = P2);
    Assert.AreEqual<Integer>(1, Bar.DraggingTabIndex, 'the dragged tab must render in its dragging state');
    Assert.AreEqual<THbDockGuideZone>(dgzLeft, Site.ActiveGuideZone, 'dragging over the left edge must light the left guide zone');
    THbPageControlCracker(Bar).MouseUp(mbLeft, [], MovePt.X, MovePt.Y);
    PumpDeferred;
    Assert.IsTrue(Site.DraggingPanel = nil, 'dropping must end the drag session');
    Assert.AreEqual<THbDockGuideZone>(dgzNone, Site.ActiveGuideZone, 'dropping must clear the guide overlay');
    Assert.AreEqual<THbDockPosition>(dpLeft, P2.Position, 'dropping on the left guide zone must split-dock left');
    Assert.IsTrue(Site.Model.Root is THbDockSplitNode, 'a split docking must produce a split root');
    Assert.IsTrue(LeftInSite(Site, P2) < LeftInSite(Site, P1), 'the dropped panel must really sit left of the remaining group');

    // ── 组内拖到邻签左侧：只调换标签顺序，不产生新分屏 ──
    Bar := FindTabBarWith(Site, 'p3');
    Assert.AreEqual<Integer>(2, Bar.Tabs.Count, 'p3 must share a tab group with p1');
    R0 := Bar.GetTabRect(0);
    PressTab(Bar, 1, DownPt);
    DragTabTo(Bar, DownPt, Bar.ClientToScreen(Point(R0.Left + 12, DownPt.Y)));
    PumpDeferred;
    Assert.IsTrue(Site.Model.FindGroupByInstance('p3', Grp), 'p3 must stay in the tab tree');
    Assert.AreEqual<Integer>(0, Grp.IndexOfInstance('p3'), 'dropping a tab left of its neighbour must move it there');
    Assert.AreEqual<Integer>(1, Grp.IndexOfInstance('p1'), 'the neighbour must shift right');
    Assert.IsTrue(Site.Model.Root is THbDockSplitNode, 'reordering inside a group must not change the split tree');
    Assert.AreEqual<THbDockPosition>(dpCenterTab, P3.Position, 'reordering must keep the panel tab-docked');

    // ── 拖到站点之外：撕离为悬浮窗，模型记一条悬浮节点 ──
    Bar := FindTabBarWith(Site, 'p3');
    DragTabToSitePoint(Site, Bar, 0, Point(-80, -80));
    PumpDeferred;
    Assert.IsTrue(P3.IsFloating, 'dropping a tab outside the site must float it');
    Assert.AreEqual<Integer>(1, Site.Model.FloatNodes.Count, 'the floated panel must be recorded as a float node');
    Assert.AreEqual('p3', Site.Model.FloatNodes[0].InstanceIds[0]);
    Assert.IsFalse(Site.Model.FindGroupByInstance('p3', Grp), 'a floated panel must leave the tab tree');
    Assert.IsTrue(Site.DraggingPanel = nil);
  finally
    HostForm.Free;
  end;
end;

procedure TTestHbDockSiteAndLifecycle.Test_DockSite_TabDragSplit_And_FloatDragBack_PreserveDescendantHwnd;
var
  HostForm: TCustomForm;
  Site: THbDockSite;
  P1, P2: THbDockPanel;
  Child, GrandChild: TPanel;
  ChildWnd, GrandWnd: HWND;
  Bar: THbPageControl;
  R0: TRect;
  DownPt: TPoint;
  Form: THbFloatingForm;
  Target, SiteOrigin: TPoint;
  MoveR: TRect;
begin
  THbTheme.Initialize;
  HostForm := NewHostForm(60, 60, 900, 600);
  Site := THbDockSite.Create(HostForm);
  Site.Parent := HostForm;
  Site.Align := alClient;
  P1 := MakeDockPanel(HostForm, 'h1', 'First');
  P2 := MakeDockPanel(HostForm, 'h2', 'Second');
  try
    HostForm.Show;
    Site.DockPanel(P1, dpCenterTab);
    Site.DockPanel(P2, dpCenterTab, 'h1');
    Child := TPanel.Create(P1);
    Child.Parent := P1;
    Child.Align := alClient;
    GrandChild := TPanel.Create(Child);
    GrandChild.Parent := Child;
    ChildWnd := Child.Handle;
    GrandWnd := GrandChild.Handle;

    // 标签拖到底缘 → 上下分屏
    Bar := FindTabBarWith(Site, 'h1');
    DragTabToSitePoint(Site, Bar, 0, Point(Site.Width div 2, Site.Height - 10));
    PumpDeferred;
    Assert.AreEqual<THbDockPosition>(dpBottom, P1.Position, 'dropping on the bottom guide zone must split-dock bottom');
    Assert.IsTrue(TopInSite(Site, P1) > TopInSite(Site, P2), 'the dropped panel must really sit below the remaining group');
    Assert.AreEqual<UInt64>(UInt64(ChildWnd), UInt64(Child.Handle), 'tab-drag split must keep the child HWND');
    Assert.AreEqual<UInt64>(UInt64(GrandWnd), UInt64(GrandChild.Handle), 'tab-drag split must keep the grandchild HWND');

    // 标签拖到自己的标签条上 → 原地不动
    Bar := FindTabBarWith(Site, 'h1');
    R0 := Bar.GetTabRect(0);
    PressTab(Bar, 0, DownPt);
    DragTabTo(Bar, DownPt, Bar.ClientToScreen(Point(R0.Left + 12, DownPt.Y)));
    PumpDeferred;
    Assert.AreEqual<THbDockPosition>(dpBottom, P1.Position, 'dropping on its own tab strip must not move the panel');

    // 标签拖到站点之外 → 悬浮
    DragTabToSitePoint(Site, FindTabBarWith(Site, 'h1'), 0, Point(-80, -80));
    PumpDeferred;
    Assert.IsTrue(P1.IsFloating, 'dragging a tab outside the site must float it');
    Assert.AreEqual<UInt64>(UInt64(GrandWnd), UInt64(GrandChild.Handle), 'floating by tab drag must keep the grandchild HWND');
    Form := P1.FloatForm;
    Assert.IsNotNull(Form, 'a floated panel must own a floating form');

    // 悬浮窗标题栏拖到站点右缘并松手 → 回停为右分屏
    Target := Site.ClientToScreen(Point(Site.Width - 10, Site.Height div 2));
    SiteOrigin := Site.ClientToScreen(Point(0, 0));
    Assert.IsTrue(SiteOrigin.X > 0, 'test needs the site on screen');
    MoveR := Rect(Target.X - Form.Width div 2, Target.Y - 14,
      Target.X - Form.Width div 2 + Form.Width, Target.Y - 14 + Form.Height);
    Form.Perform(WM_ENTERSIZEMOVE, 0, 0);
    Form.Perform(WM_MOVING, WMSZ_LEFT, LPARAM(@MoveR));
    Assert.IsTrue(Site.DraggingPanel = P1, 'moving a floating form over the site must drive its drag session');
    Assert.IsTrue(Site.IsPanelDragMoved);
    Assert.AreEqual<THbDockGuideZone>(dgzRight, Site.ActiveGuideZone, 'moving over the right edge must light the right guide zone');
    Form.Perform(WM_EXITSIZEMOVE, 0, 0);
    PumpDeferred;
    Assert.IsFalse(P1.IsFloating, 'releasing a floating form on a guide zone must dock it back');
    Assert.AreEqual<THbDockPosition>(dpRight, P1.Position, 'releasing on the right guide zone must dock right');
    Assert.IsTrue(P1.FloatForm = nil, 'docking back must release the floating form');
    Assert.IsTrue(LeftInSite(Site, P1) > LeftInSite(Site, P2), 'the docked-back panel must really sit right of the other group');
    Assert.AreEqual<UInt64>(UInt64(ChildWnd), UInt64(Child.Handle), 'float drag-back must keep the child HWND');
    Assert.AreEqual<UInt64>(UInt64(GrandWnd), UInt64(GrandChild.Handle), 'float drag-back must keep the grandchild HWND');
    Assert.AreEqual<THbDockGuideZone>(dgzNone, Site.ActiveGuideZone);
    Assert.IsTrue(Site.DraggingPanel = nil);
  finally
    HostForm.Free;
  end;
end;

procedure TTestHbDockSiteAndLifecycle.Test_DockSite_FloatMove_OutsideSite_StaysFloating;
var
  HostForm: TCustomForm;
  Site: THbDockSite;
  P1, P2: THbDockPanel;
  Form: THbFloatingForm;
  MoveR: TRect;
begin
  THbTheme.Initialize;
  HostForm := NewHostForm(60, 60, 900, 600);
  Site := THbDockSite.Create(HostForm);
  Site.Parent := HostForm;
  Site.Align := alClient;
  P1 := MakeDockPanel(HostForm, 'f1', 'Float One');
  P2 := MakeDockPanel(HostForm, 'f2', 'Float Two');
  try
    HostForm.Show;
    Site.DockPanel(P1, dpCenterTab);
    Site.DockPanel(P2, dpFloatWindow);
    Form := P2.FloatForm;
    Assert.IsNotNull(Form);
    // 把悬浮窗摆到宿主窗口右侧外：默认悬浮位置与宿主重叠，标题条中点压在站点里就会触发回停
    Form.SetBounds(HostForm.BoundsRect.Right + 80, Form.Top, Form.Width, Form.Height);

    // 悬浮窗在站点外移动并松手：保持悬浮，不留下拖拽会话
    MoveR := Rect(Form.Left, Form.Top, Form.Left + Form.Width, Form.Top + Form.Height);
    Form.Perform(WM_ENTERSIZEMOVE, 0, 0);
    Form.Perform(WM_MOVING, WMSZ_LEFT, LPARAM(@MoveR));
    Assert.IsTrue(Site.DraggingPanel = P2, 'moving a floating form must drive its drag session');
    Form.Perform(WM_EXITSIZEMOVE, 0, 0);
    PumpDeferred;
    Assert.IsTrue(P2.IsFloating, 'releasing a floating form outside the site must leave it floating');
    Assert.IsTrue(Site.DraggingPanel = nil, 'finishing a float move must end the drag session');
    Assert.AreEqual<THbDockGuideZone>(dgzNone, Site.ActiveGuideZone);

    // 纯缩放（没有 WM_MOVING）不得开启拖拽会话
    Form.Perform(WM_ENTERSIZEMOVE, 0, 0);
    Form.Perform(WM_EXITSIZEMOVE, 0, 0);
    PumpDeferred;
    Assert.IsTrue(Site.DraggingPanel = nil, 'a pure resize must not open a drag session');
    Assert.IsTrue(P2.IsFloating);
  finally
    HostForm.Free;
  end;
end;

procedure TTestHbDockSiteAndLifecycle.Test_DockSite_SplitPanel_Command_FourDirections_AndLimits;
var
  HostForm: TCustomForm;
  Site: THbDockSite;
  P1, P2, P3, P4, P5: THbDockPanel;
  Counter: TChangeCounter;
begin
  THbTheme.Initialize;
  HostForm := NewHostForm(40, 40, 900, 600);
  Site := THbDockSite.Create(HostForm);
  Site.Parent := HostForm;
  Site.Align := alClient;
  P1 := MakeDockPanel(HostForm, 'c1', 'One');
  P2 := MakeDockPanel(HostForm, 'c2', 'Two');
  P3 := MakeDockPanel(HostForm, 'c3', 'Three');
  P4 := MakeDockPanel(HostForm, 'c4', 'Four');
  P5 := MakeDockPanel(HostForm, 'c5', 'Five');
  Counter := nil;
  try
    HostForm.Show;
    Site.DockPanel(P1, dpCenterTab);
    Counter := TChangeCounter.Create;
    Site.OnLayoutChanged := Counter.Changed;

    Assert.IsTrue(Site.SplitPanel(P2, dpRight, 'c1', 0.5), 'command split right must succeed');
    Assert.AreEqual<THbDockPosition>(dpRight, P2.Position);
    Assert.IsTrue(LeftInSite(Site, P2) > LeftInSite(Site, P1), 'split right must put the panel right of its target');
    Assert.IsTrue(Site.Model.Root is THbDockSplitNode);
    Assert.IsTrue(Abs(THbDockSplitNode(Site.Model.Root).Ratio - 0.5) < 0.01, 'command split must use the requested ratio');
    Assert.IsTrue(Counter.Count > 0, 'a command split must raise OnLayoutChanged');

    Assert.IsTrue(Site.SplitPanel(P3, dpBottom, 'c2'), 'command split bottom must succeed');
    Assert.AreEqual<THbDockPosition>(dpBottom, P3.Position);
    Assert.IsTrue(TopInSite(Site, P3) > TopInSite(Site, P2), 'split bottom must put the panel below its target');

    Assert.IsTrue(Site.SplitPanel(P4, dpTop, 'c3'), 'command split top must succeed');
    Assert.AreEqual<THbDockPosition>(dpTop, P4.Position);
    Assert.IsTrue(TopInSite(Site, P4) < TopInSite(Site, P3), 'split top must put the panel above its target');

    Assert.IsTrue(Site.SplitPanel(P5, dpLeft, 'c4'), 'command split left must succeed');
    Assert.AreEqual<THbDockPosition>(dpLeft, P5.Position);
    Assert.IsTrue(LeftInSite(Site, P5) < LeftInSite(Site, P4), 'split left must put the panel left of its target');

    // 目标缺省 = 相对整棵树分屏
    Assert.IsTrue(Site.SplitPanel(P5, dpRight, '', 0.3), 'splitting without a target must split against the whole tree');
    Assert.AreEqual<THbDockPosition>(dpRight, P5.Position);

    // 并入标签组也是命令式入口
    Assert.IsTrue(Site.SplitPanel(P5, dpCenterTab, 'c1'), 'center-tab command must join the target tab group');
    Assert.AreEqual<THbDockPosition>(dpCenterTab, P5.Position);

    // 非法入参：悬浮位置、不存在的目标、拖动自己
    Assert.IsFalse(Site.SplitPanel(P5, dpFloatWindow, 'c1'), 'float-window is not a split command');
    Assert.IsFalse(Site.SplitPanel(P5, dpLeft, 'no-such-panel'), 'unknown target must be rejected');
    Assert.IsFalse(Site.SplitPanel(P5, dpLeft, 'c5'), 'a panel cannot be split against itself');
    Assert.IsFalse(Site.SplitPanel(nil, dpLeft, 'c1'), 'nil panel must be rejected');
    Assert.AreEqual<THbDockPosition>(dpCenterTab, P5.Position, 'rejected commands must not move the panel');
  finally
    Counter.Free;
    HostForm.Free;
  end;
end;

procedure TTestHbDockSiteAndLifecycle.Test_DockSite_LayoutJson_RoundTrip_RestoresTreeRatioTabsAndFloat;
var
  HostForm: TCustomForm;
  Site, Site2: THbDockSite;
  P1, P2, P3, P4: THbDockPanel;
  Q1, Q2, Q3, Q4: THbDockPanel;
  Json: string;
  Dropped: TArray<string>;
  SplitA, SplitB: THbDockSplitNode;
  GrpA, GrpB: THbDockTabGroupNode;
  Flt: THbDockFloatNode;
  R: TRect;
begin
  THbTheme.Initialize;
  HostForm := NewHostForm(40, 40, 1000, 700);
  Site := THbDockSite.Create(HostForm);
  Site.Parent := HostForm;
  Site.Align := alClient;
  P1 := MakeDockPanel(HostForm, 'r1', 'One');
  P2 := MakeDockPanel(HostForm, 'r2', 'Two');
  P3 := MakeDockPanel(HostForm, 'r3', 'Three');
  P4 := MakeDockPanel(HostForm, 'r4', 'Four');
  try
    HostForm.Show;
    Site.DockPanel(P1, dpCenterTab);
    Site.SplitPanel(P2, dpRight, 'r1', 0.4);
    Site.SplitPanel(P4, dpCenterTab, 'r1');
    Site.DockPanel(P3, dpFloatWindow);
    P3.FloatForm.SetBounds(260, 210, 430, 320);
    Assert.IsTrue(Site.Model.SetActiveTab('r1'), 'active tab must be settable');

    Json := Site.ExportLayoutJson;
    Assert.IsFalse(Trim(Json) = '', 'export must produce the model JSON');

    // ── 模拟重启：新站点、新面板（同样的实例号）先全部停在中央标签组，再还原 ──
    Site2 := THbDockSite.Create(HostForm);
    Site2.Parent := HostForm;
    Site2.SetBounds(0, 0, 400, 300);
    Q1 := MakeDockPanel(HostForm, 'r1', 'One');
    Q2 := MakeDockPanel(HostForm, 'r2', 'Two');
    Q3 := MakeDockPanel(HostForm, 'r3', 'Three');
    Q4 := MakeDockPanel(HostForm, 'r4', 'Four');
    Site2.DockPanel(Q1, dpCenterTab);
    Site2.DockPanel(Q2, dpCenterTab, 'r1');
    Site2.DockPanel(Q3, dpCenterTab, 'r1');
    Site2.DockPanel(Q4, dpCenterTab, 'r1');

    Assert.IsTrue(Site2.ApplyLayoutJson(Json, Dropped), 'a layout exported by the same model must import');
    Assert.AreEqual<Integer>(0, Length(Dropped), 'every panel of the saved layout is known on restart');

    // 分屏树与比例
    Assert.IsTrue(Site2.Model.Root is THbDockSplitNode, 'restore must rebuild the split root');
    SplitA := THbDockSplitNode(Site.Model.Root);
    SplitB := THbDockSplitNode(Site2.Model.Root);
    Assert.IsTrue(Abs(SplitA.Ratio - SplitB.Ratio) < 0.01, 'restore must keep the split ratio');
    Assert.AreEqual<THbDockPosition>(dpRight, Q2.Position, 'restore must put r2 in its right pane');
    Assert.IsTrue(LeftInSite(Site2, Q2) > LeftInSite(Site2, Q1), 'restored right pane must really sit right of the first pane');

    // 标签组内容、顺序、活跃标签
    Assert.IsTrue(Site2.Model.FindGroupByInstance('r1', GrpA), 'restored r1 must be in a tab group');
    Assert.IsTrue(Site2.Model.FindGroupByInstance('r4', GrpB), 'restored r4 must be in a tab group');
    Assert.IsTrue(GrpA = GrpB, 'r1 and r4 must be restored into the same tab group');
    Assert.AreEqual('r1', GrpA.ActiveInstanceId, 'restore must bring back the active tab');

    // 悬浮窗及其位置
    Assert.IsTrue(Q3.IsFloating, 'restore must re-float r3');
    Assert.IsNotNull(Q3.FloatForm);
    R := Q3.FloatForm.BoundsRect;
    Assert.IsTrue(Abs(R.Left - 260) <= 3, 'restore must bring back the float left');
    Assert.IsTrue(Abs(R.Top - 210) <= 3, 'restore must bring back the float top');
    Assert.IsTrue(Abs(R.Width - 430) <= 3, 'restore must bring back the float width');
    Assert.IsFalse(Site2.Model.FindGroupByInstance('r3', GrpA), 'a floated panel must not be in the tab tree');
    Assert.IsTrue(Site2.Model.FindFloatByInstance('r3', Flt), 'restore must record the float node');

    // ── 保存后新增的账号（不在布局里）与被移除的实例号 ──
    Site2.Free;
  finally
    HostForm.Free;
  end;
end;

procedure TTestHbDockSiteAndLifecycle.Test_DockSite_LayoutJson_UnknownDropped_NewPanelsKeptVisible;
var
  HostForm: TCustomForm;
  Site, Site2: THbDockSite;
  P1, P2: THbDockPanel;
  Q1, Q5: THbDockPanel;
  Json: string;
  Dropped: TArray<string>;
  Grp: THbDockTabGroupNode;
begin
  THbTheme.Initialize;
  HostForm := NewHostForm(40, 40, 1000, 700);
  Site := THbDockSite.Create(HostForm);
  Site.Parent := HostForm;
  Site.Align := alClient;
  P1 := MakeDockPanel(HostForm, 'k1', 'Kept');
  P2 := MakeDockPanel(HostForm, 'k2', 'Gone');
  try
    HostForm.Show;
    Site.DockPanel(P1, dpCenterTab);
    Site.SplitPanel(P2, dpRight, 'k1', 0.5);
    Json := Site.ExportLayoutJson;

    Site2 := THbDockSite.Create(HostForm);
    Site2.Parent := HostForm;
    Site2.Align := alClient;
    Q1 := MakeDockPanel(HostForm, 'k1', 'Kept');
    Q5 := MakeDockPanel(HostForm, 'k5', 'New');
    Site2.DockPanel(Q1, dpCenterTab);
    Site2.DockPanel(Q5, dpCenterTab, 'k1');

    Assert.IsTrue(Site2.ApplyLayoutJson(Json, Dropped), 'a layout with an unknown instance must still import');
    Assert.AreEqual<Integer>(1, Length(Dropped), 'the removed instance must be reported as dropped');
    Assert.AreEqual('k2', Dropped[0]);
    Assert.IsTrue(Site2.Model.FindGroupByInstance('k5', Grp), 'a panel missing from the saved layout must be docked, not hidden');
    Assert.IsTrue(Grp.IndexOfInstance('k5') >= 0);
    Assert.IsTrue(Q5.Visible, 'a panel missing from the saved layout must stay visible');
    Assert.IsTrue(Site2.Model.Root is THbDockTabGroupNode, 'a dropped pane must collapse its split');
    Assert.IsFalse(Site2.ApplyLayoutJson('', Dropped), 'an empty payload must be rejected');
    Assert.IsFalse(Site2.ApplyLayoutJson('not json', Dropped), 'garbage must be rejected');
  finally
    HostForm.Free;
  end;
end;

procedure TTestHbDockSiteAndLifecycle.Test_DockSite_TabClose_Click_DefersDestructionOutOfTabBarHandler;
var
  HostForm: TCustomForm;
  Site: THbDockSite;
  P1, P2: THbDockPanel;
  Bar: THbPageControl;
  Tracker: TRemovalTracker;
  R: TRect;
begin
  THbTheme.Initialize;
  HostForm := NewHostForm(40, 40, 900, 600);
  Site := THbDockSite.Create(HostForm);
  Site.Parent := HostForm;
  Site.Align := alClient;
  P1 := MakeDockPanel(HostForm, 'x1', 'One');
  P2 := MakeDockPanel(HostForm, 'x2', 'Two');
  Tracker := TRemovalTracker.Create(nil);
  try
    HostForm.Show;
    Site.DockPanel(P1, dpCenterTab);
    Site.DockPanel(P2, dpCenterTab, 'x1');
    Bar := FindTabBarWith(Site, 'x2');
    Assert.AreEqual<Integer>(2, Bar.Tabs.Count);
    Tracker.Watch(Bar.Parent);

    // 点第二个标签的关闭钮：处理器返回时宿主与标签条必须仍然存活，关闭在之后执行
    R := Bar.GetCloseButtonRect(1);
    THbPageControlCracker(Bar).MouseDown(mbLeft, [], R.Left + (R.Width div 2), R.Top + (R.Height div 2));
    Assert.IsFalse(Tracker.Removed, 'closing by tab click must not free the tab host inside the tab bar handler');
    Assert.IsTrue(Site.FindPanelByInstanceId('x2') <> nil, 'the panel must survive the click handler itself');
    PumpDeferred;
    Assert.IsTrue(Tracker.Removed, 'the tab host must be rebuilt once the click handler has returned');
    Assert.IsTrue(Site.FindPanelByInstanceId('x2') = nil, 'the closed panel must leave the site');
    Assert.AreEqual<Integer>(1, Site.Panels.Count);
  finally
    Tracker.Free;
    HostForm.Free;
  end;
end;

procedure TTestHbDockSiteAndLifecycle.Test_DockSite_ResetLayout_DocksFloatsBack_AndClearsSplits;
var
  HostForm: TCustomForm;
  Site: THbDockSite;
  P1, P2, P3: THbDockPanel;
  H1, H2, H3: HWND;
  Grp: THbDockTabGroupNode;
begin
  HostForm := NewHostForm(40, 40, 900, 600);
  Site := THbDockSite.Create(HostForm);
  Site.Parent := HostForm;
  Site.Align := alClient;
  P1 := MakeDockPanel(HostForm, 'c1', 'One');
  P2 := MakeDockPanel(HostForm, 'c2', 'Two');
  P3 := MakeDockPanel(HostForm, 'c3', 'Three');
  try
    HostForm.Show;
    Site.DockPanel(P1, dpCenterTab);
    Site.DockPanel(P2, dpRight, 'c1');
    Site.DockPanel(P3, dpBottom, 'c1');
    Site.DockPanel(P2, dpFloatWindow);
    Assert.IsTrue(P2.IsFloating, 'the panel must be floating before the reset');
    H1 := P1.Handle;
    H2 := P2.Handle;
    H3 := P3.Handle;

    Site.ResetLayout;

    Assert.IsFalse(P2.IsFloating, 'reset must dock floating panels back');
    Assert.IsTrue(Site.Model.Root is THbDockTabGroupNode, 'reset must clear every split');
    Grp := Site.Model.FindFirstGroup;
    Assert.IsNotNull(Grp);
    Assert.AreEqual<Integer>(3, Grp.InstanceIds.Count, 'every panel must be back in the first group');
    Assert.AreEqual<string>('c1', Grp.InstanceIds[0]);
    Assert.AreEqual<string>('c2', Grp.InstanceIds[1], 'panels already docked keep their reading order');
    Assert.AreEqual<string>('c3', Grp.InstanceIds[2]);
    Assert.AreEqual(H1, P1.Handle, 'reset must not recreate a docked panel window');
    Assert.AreEqual(H2, P2.Handle, 'reset must not recreate a floated panel window');
    Assert.AreEqual(H3, P3.Handle, 'reset must not recreate a split panel window');
    // 标签组里只有活跃标签可见：三块面板都必须仍在树上，且首个标签组原本的活跃标签保持活跃
    Assert.IsTrue((P1.Parent <> nil) and (P2.Parent <> nil) and (P3.Parent <> nil),
      'every panel must stay parented into the site');
    Assert.AreEqual<string>('c2', Grp.ActiveInstanceId,
      'docking a floating panel activates it, like any other dock command');
    Assert.IsTrue(P2.Visible and (not P1.Visible) and (not P3.Visible),
      'only the active tab may be visible');
  finally
    HostForm.Free;
  end;
end;

// 两个以上浮窗时必须全部收回：ResetLayout 在 DockPanel 里改面板集合，边遍历边改会让
// 后面的浮窗漏掉，留下"重置了但还有浮窗"的状态（真机 U2.1 前置复位就是这个症状）。
procedure TTestHbDockSiteAndLifecycle.Test_DockSite_ResetLayout_DocksEveryFloatBack_WhenSeveralFloating;
var
  HostForm: TCustomForm;
  Site: THbDockSite;
  P1, P2, P3, P4: THbDockPanel;
  H3, H4: HWND;
  Grp: THbDockTabGroupNode;
begin
  HostForm := NewHostForm(40, 40, 900, 600);
  Site := THbDockSite.Create(HostForm);
  Site.Parent := HostForm;
  Site.Align := alClient;
  P1 := MakeDockPanel(HostForm, 'f1', 'One');
  P2 := MakeDockPanel(HostForm, 'f2', 'Two');
  P3 := MakeDockPanel(HostForm, 'f3', 'Three');
  P4 := MakeDockPanel(HostForm, 'f4', 'Four');
  try
    HostForm.Show;
    Site.DockPanel(P1, dpCenterTab);
    Site.DockPanel(P2, dpCenterTab);
    Site.DockPanel(P3, dpFloatWindow);
    Site.DockPanel(P4, dpFloatWindow);
    Assert.IsTrue(P3.IsFloating and P4.IsFloating, 'Precondition: two panels must be floating');
    H3 := P3.Handle;
    H4 := P4.Handle;

    Site.ResetLayout;

    Assert.IsFalse(P3.IsFloating, 'reset must dock the first floating panel back');
    Assert.IsFalse(P4.IsFloating, 'reset must dock the second floating panel back too');
    Assert.IsTrue(Site.Model.Root is THbDockTabGroupNode, 'reset must clear every split');
    Grp := Site.Model.FindFirstGroup;
    Assert.IsNotNull(Grp);
    Assert.AreEqual<Integer>(4, Grp.InstanceIds.Count, 'every panel must be back in the first group');
    Assert.AreEqual(H3, P3.Handle, 'reset must not recreate the first floating panel window');
    Assert.AreEqual(H4, P4.Handle, 'reset must not recreate the second floating panel window');
  finally
    HostForm.Free;
  end;
end;


procedure TTestHbDockSiteAndLifecycle.Test_DockSite_TabStripDrop_InsertMarker_And_FloatJoinsTabBar;
var
  HostForm: TCustomForm;
  Site: THbDockSite;
  P1, P2, P3: THbDockPanel;
  Bar: THbPageControl;
  DownPt, Target, MovePt: TPoint;
  R0, MoveR: TRect;
  H2: HWND;
  Grp: THbDockTabGroupNode;
  Form: THbFloatingForm;
begin
  HostForm := NewHostForm(40, 40, 900, 600);
  Site := THbDockSite.Create(HostForm);
  Site.Parent := HostForm;
  Site.Align := alClient;
  P1 := MakeDockPanel(HostForm, 'c1', 'One');
  P2 := MakeDockPanel(HostForm, 'c2', 'Two');
  P3 := MakeDockPanel(HostForm, 'c3', 'Three');
  try
    HostForm.Show;
    Site.DockPanel(P1, dpCenterTab);
    Site.DockPanel(P2, dpCenterTab, 'c1');
    Site.DockPanel(P3, dpCenterTab, 'c1');
    Bar := FindTabBarWith(Site, 'c1');
    Assert.AreEqual<Integer>(3, Bar.Tabs.Count);

    // 拖动期间压在标签条上：不亮边缘引导区，改画插入位
    PressTab(Bar, 2, DownPt);
    R0 := Bar.GetTabRect(0);
    Target := Bar.ClientToScreen(Point(R0.Left + 12, DownPt.Y));
    MovePt := Bar.ScreenToClient(Target);
    THbPageControlCracker(Bar).MouseMove([], MovePt.X, MovePt.Y);
    Assert.AreEqual<THbDockGuideZone>(dgzCenterTab, Site.ActiveGuideZone,
      'hovering a tab strip must light the tab guide, not an edge zone');
    Assert.AreEqual<Integer>(0, Bar.DropInsertIndex, 'the insertion marker must sit before the first tab');
    THbPageControlCracker(Bar).MouseUp(mbLeft, [], MovePt.X, MovePt.Y);
    PumpDeferred;
    Assert.AreEqual<Integer>(-1, Bar.DropInsertIndex, 'the insertion marker must be cleared after the drop');
    Grp := Site.Model.FindFirstGroup;
    Assert.AreEqual<string>('c3', Grp.InstanceIds[0], 'dropping before the first tab must move the panel there');
    Assert.AreEqual<string>('c1', Grp.InstanceIds[1]);
    Assert.AreEqual<string>('c2', Grp.InstanceIds[2]);

    // 悬浮窗拖到标签条第一个标签上：按插入位并入该标签组，面板句柄不变
    Site.DockPanel(P2, dpFloatWindow);
    H2 := P2.Handle;
    Form := P2.FloatForm;
    R0 := Bar.GetTabRect(0);
    Target := Bar.ClientToScreen(Point(R0.Left + 12, R0.Top + 8));
    MoveR := Rect(Target.X - Form.Width div 2, Target.Y - 14,
      Target.X - Form.Width div 2 + Form.Width, Target.Y - 14 + Form.Height);
    Form.Perform(WM_ENTERSIZEMOVE, 0, 0);
    Form.Perform(WM_MOVING, WMSZ_LEFT, LPARAM(@MoveR));
    Assert.AreEqual<THbDockGuideZone>(dgzCenterTab, Site.ActiveGuideZone,
      'a floating form over a tab strip must light the tab guide, not an edge zone');
    Assert.AreEqual<Integer>(0, Bar.DropInsertIndex, 'the marker must announce the insertion before the first tab');
    Form.Perform(WM_EXITSIZEMOVE, 0, 0);
    PumpDeferred;
    Assert.IsFalse(P2.IsFloating, 'a floating form released on a tab strip must join that tab group');
    Assert.AreEqual<string>('c2', Grp.InstanceIds[0], 'the floated panel must land at the announced insertion index');
    Assert.AreEqual<string>('c3', Grp.InstanceIds[1]);
    Assert.AreEqual<string>('c1', Grp.InstanceIds[2]);
    Assert.AreEqual<UInt64>(UInt64(H2), UInt64(P2.Handle), 'joining a tab group must keep the panel HWND');
    Assert.AreEqual<Integer>(-1, Bar.DropInsertIndex, 'the insertion marker must be cleared after the drop');
  finally
    HostForm.Free;
  end;
end;

procedure TTestHbDockSiteAndLifecycle.Test_PageControl_TabDrag_Events_Threshold_And_Cancel;
var
  HostForm: TCustomForm;
  Bar: THbPageControl;
  Rec: TTabDragRecorder;
  R: TRect;
  Pt: TPoint;
begin
  HostForm := NewHostForm(40, 40, 600, 300);
  Bar := THbPageControl.Create(HostForm);
  Bar.Parent := HostForm;
  Bar.SetBounds(10, 10, 500, 120);
  Rec := TTabDragRecorder.Create;
  try
    HostForm.Show;
    Bar.AddTab('a', 'Alpha', 0, False);
    Bar.AddTab('b', 'Beta', 0, True);
    Bar.OnTabDrag := Rec.Drag;
    Assert.AreEqual(-1, Bar.DraggingTabIndex);

    // 位移未过阈值：不开始拖拽
    R := Bar.GetTabRect(1);
    Pt := Point(R.Left + (R.Width div 2), R.Top + (R.Height div 2));
    THbPageControlCracker(Bar).MouseDown(mbLeft, [], Pt.X, Pt.Y);
    Assert.AreEqual('Press', Rec.Phases, 'pressing a tab must open a session without starting a drag');
    THbPageControlCracker(Bar).MouseMove([], Pt.X + 2, Pt.Y + 1);
    Assert.AreEqual('Press', Rec.Phases, 'a sub-threshold move must not start a tab drag');
    Assert.AreEqual(-1, Bar.DraggingTabIndex);

    // 过阈值：Begin 一次，之后每次 Move
    THbPageControlCracker(Bar).MouseMove([], Pt.X + 30, Pt.Y + 10);
    Assert.AreEqual('Press,Begin', Rec.Phases, 'passing the threshold must raise Begin exactly once');
    Assert.AreEqual<Integer>(1, Rec.LastIndex, 'Begin must carry the dragged tab index');
    Assert.AreEqual<Integer>(1, Bar.DraggingTabIndex);
    THbPageControlCracker(Bar).MouseMove([], Pt.X + 60, Pt.Y + 10);
    Assert.AreEqual('Press,Begin,Move', Rec.Phases, 'moving while dragging must raise Move');
    Assert.AreEqual(Bar.ClientToScreen(Point(Pt.X + 60, Pt.Y + 10)).X, Rec.LastPt.X, 'Move must carry the screen point');

    // 松手：Drop，随后回到空闲
    THbPageControlCracker(Bar).MouseUp(mbLeft, [], Pt.X + 60, Pt.Y + 10);
    Assert.AreEqual('Press,Begin,Move,Drop', Rec.Phases, 'releasing must raise Drop');
    Assert.AreEqual(-1, Bar.DraggingTabIndex, 'dropping must end the dragging state');
    Assert.IsFalse(THbPageControlCracker(Bar).MouseCapture, 'dropping must release mouse capture');
    THbPageControlCracker(Bar).MouseMove([], Pt.X + 90, Pt.Y + 10);
    Assert.AreEqual('Press,Begin,Move,Drop', Rec.Phases, 'no events may follow the drop');

    // 失去捕获：Cancel
    Rec.Phases := '';
    THbPageControlCracker(Bar).MouseDown(mbLeft, [], Pt.X, Pt.Y);
    THbPageControlCracker(Bar).MouseMove([], Pt.X + 40, Pt.Y);
    Assert.AreEqual('Press,Begin', Rec.Phases);
    Bar.Perform(WM_CAPTURECHANGED, 0, 0);
    Assert.AreEqual('Press,Begin,Cancel', Rec.Phases, 'losing capture must cancel the drag');
    Assert.AreEqual(-1, Bar.DraggingTabIndex);

    // 关闭钮与空白处不触发拖拽（第二个标签建为可关闭）
    Rec.Phases := '';
    R := Bar.GetCloseButtonRect(1);
    THbPageControlCracker(Bar).MouseDown(mbLeft, [], R.Left + (R.Width div 2), R.Top + (R.Height div 2));
    THbPageControlCracker(Bar).MouseMove([], R.Right + 200, R.Top);
    THbPageControlCracker(Bar).MouseUp(mbLeft, [], R.Right + 200, R.Top);
    Assert.AreEqual('', Rec.Phases, 'clicking a close button must not start a drag');
    Assert.AreEqual<Integer>(1, Bar.Tabs.Count, 'clicking the close button must close the tab');
    THbPageControlCracker(Bar).MouseDown(mbLeft, [], 480, 110);
    THbPageControlCracker(Bar).MouseMove([], 400, 110);
    THbPageControlCracker(Bar).MouseUp(mbLeft, [], 400, 110);
    Assert.AreEqual('', Rec.Phases, 'pressing the empty strip must not start a drag');
  finally
    Rec.Free;
    HostForm.Free;
  end;
end;


procedure TTestHbDockSiteAndLifecycle.Test_PageControl_TabDrag_RealButtonUpMessage_Drops_Not_Cancels;
var
  HostForm: TCustomForm;
  Bar: THbPageControl;
  Rec: TTabDragRecorder;
  R: TRect;
  Pt, MovePt: TPoint;
begin
  // 真实消息路径回归：VCL 基类的 WM_LBUTTONUP 先释放鼠标捕获、再调 MouseUp，ReleaseCapture 会同步送来
  // WM_CAPTURECHANGED。会话若把它当成"外部抢捕获"就提前 Cancel，真实鼠标拖放永远落不了点；
  // 直接调 MouseUp 的用例不经过这条路径，测不出来。
  HostForm := NewHostForm(40, 40, 600, 300);
  Bar := THbPageControl.Create(HostForm);
  Bar.Parent := HostForm;
  Bar.SetBounds(10, 10, 500, 120);
  Rec := TTabDragRecorder.Create;
  try
    HostForm.Show;
    Bar.AddTab('a', 'Alpha', 0, False);
    Bar.AddTab('b', 'Beta', 0, False);
    Bar.AddTab('c', 'Gamma', 0, False);
    Bar.OnTabDrag := Rec.Drag;
    R := Bar.GetTabRect(2);
    Pt := Point(R.Left + (R.Width div 2), R.Top + (R.Height div 2));
    MovePt := Point(Pt.X - 150, Pt.Y);

    Bar.Perform(WM_LBUTTONDOWN, MK_LBUTTON, MakeLParam(Pt.X, Pt.Y));
    Assert.IsTrue(THbPageControlCracker(Bar).MouseCapture, 'a real button-down must take mouse capture');
    Assert.AreEqual('Press', Rec.Phases);
    Bar.Perform(WM_MOUSEMOVE, MK_LBUTTON, MakeLParam(MovePt.X, MovePt.Y));
    Assert.AreEqual('Press,Begin', Rec.Phases);
    Assert.AreEqual<Integer>(2, Bar.DraggingTabIndex);
    Bar.Perform(WM_LBUTTONUP, 0, MakeLParam(MovePt.X, MovePt.Y));
    Assert.AreEqual('Press,Begin,Drop', Rec.Phases, 'a real button-up must end the session as Drop, not Cancel');
    Assert.AreEqual(-1, Bar.DraggingTabIndex, 'the drop must end the dragging state');
    Assert.IsFalse(THbPageControlCracker(Bar).MouseCapture, 'the drop must leave mouse capture released');

    // 按住期间捕获真被抢走：仍然 Cancel
    Rec.Phases := '';
    Bar.Perform(WM_LBUTTONDOWN, MK_LBUTTON, MakeLParam(Pt.X, Pt.Y));
    Bar.Perform(WM_MOUSEMOVE, MK_LBUTTON, MakeLParam(MovePt.X, MovePt.Y));
    Assert.AreEqual('Press,Begin', Rec.Phases);
    ReleaseCapture;
    Assert.AreEqual('Press,Begin,Cancel', Rec.Phases, 'losing capture while pressed must still cancel the drag');
    Assert.AreEqual(-1, Bar.DraggingTabIndex, 'the cancel must end the dragging state');
  finally
    Rec.Free;
    HostForm.Free;
  end;
end;

procedure TTestHbDockSiteAndLifecycle.Test_DockSite_TabDrag_RealMessages_Reorder_Tab;
var
  HostForm: TCustomForm;
  Site: THbDockSite;
  P1, P2, P3: THbDockPanel;
  Bar: THbPageControl;
  R, R0: TRect;
  DownPt, MovePt: TPoint;
  Grp: THbDockTabGroupNode;
begin
  // 端到端走真实消息：按下/移动/松手都是窗口消息，松手必须把第三个标签挪到首位。
  HostForm := NewHostForm(40, 40, 900, 600);
  Site := THbDockSite.Create(HostForm);
  Site.Parent := HostForm;
  Site.Align := alClient;
  P1 := MakeDockPanel(HostForm, 'c1', 'One');
  P2 := MakeDockPanel(HostForm, 'c2', 'Two');
  P3 := MakeDockPanel(HostForm, 'c3', 'Three');
  try
    HostForm.Show;
    Site.DockPanel(P1, dpCenterTab);
    Site.DockPanel(P2, dpCenterTab, 'c1');
    Site.DockPanel(P3, dpCenterTab, 'c1');
    Bar := FindTabBarWith(Site, 'c1');
    Assert.IsNotNull(Bar, 'center tab group must expose a tab bar');
    Assert.AreEqual<Integer>(3, Bar.Tabs.Count, 'all three panels must be tabs of the center group');
    R := Bar.GetTabRect(2);
    DownPt := Point(R.Left + (R.Width div 2), R.Top + (R.Height div 2));
    R0 := Bar.GetTabRect(0);
    MovePt := Point(R0.Left + 12, DownPt.Y);

    Bar.Perform(WM_LBUTTONDOWN, MK_LBUTTON, MakeLParam(DownPt.X, DownPt.Y));
    Assert.IsTrue(Site.DraggingPanel = P3, 'a real button-down must arm the drag session for the pressed tab');
    Bar.Perform(WM_MOUSEMOVE, MK_LBUTTON, MakeLParam(MovePt.X, MovePt.Y));
    Assert.IsTrue(Site.IsPanelDragMoved, 'a real move past the threshold must start the tab drag session');
    Assert.AreEqual<Integer>(0, Bar.DropInsertIndex, 'the insert marker must sit before the first tab');
    Bar.Perform(WM_LBUTTONUP, 0, MakeLParam(MovePt.X, MovePt.Y));
    PumpDeferred;

    Assert.IsTrue(Site.DraggingPanel = nil, 'the drop must close the drag session');
    Assert.IsTrue(Site.Model.FindGroupByInstance('c3', Grp), 'the dropped panel must stay in the tab group');
    Assert.AreEqual<Integer>(0, Grp.IndexOfInstance('c3'), 'a real mouse drop must move the tab to the first position');
    Assert.AreEqual<Integer>(1, Grp.IndexOfInstance('c1'), 'the former first tab must shift right');
    Assert.AreEqual<THbDockGuideZone>(dgzNone, Site.ActiveGuideZone, 'the drop must clear the guide overlay');
    Bar := FindTabBarWith(Site, 'c1');
    Assert.AreEqual('c3', Bar.Tabs[0].Id, 'the tab strip must show the new order');
  finally
    HostForm.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestHbMonitorGuardMath);
  TDUnitX.RegisterTestFixture(TTestHbTrayFlyout);
  TDUnitX.RegisterTestFixture(TTestHbToastAndSplashD4b);
  TDUnitX.RegisterTestFixture(TTestHbDockLayoutModel);
  TDUnitX.RegisterTestFixture(TTestHbFloatingAndMonitorGuard);
  TDUnitX.RegisterTestFixture(TTestHbDockSiteAndLifecycle);

end.
