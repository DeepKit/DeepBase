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
  DeepBase.VCL.HB.Floating,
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
  public
    [Test]
    procedure Test_Splash_StepCountdownMs_HoverPauses;
    [Test]
    procedure Test_Splash_FiveIncrements_ZeroChildHwnd_And_DefaultNonActivate;
    [Test]
    procedure Test_ToastStackModel_BurstCoalescing_And_HighSeverityProtection;
    [Test]
    procedure Test_ToastStack_ComputeStackSlots_And_3RoundResourceReturn;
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
  end;

implementation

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
  HostForm: TForm;
  Site: THbDockSite;
  P1, P2, P3, P4, PBlocked: THbDockPanel;
begin
  THbTheme.Initialize;
  HostForm := TForm.CreateNew(nil);
  HostForm.SetBounds(100, 100, 900, 600);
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
  HostForm: TForm;
  Site: THbDockSite;
  Panel: THbDockPanel;
  Content: TMockDockContent;
  OriginalPtr: Pointer;
begin
  THbTheme.Initialize;
  HostForm := TForm.CreateNew(nil);
  HostForm.SetBounds(100, 100, 800, 500);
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
procedure TTestHbDockSiteAndLifecycle.Test_DockPanel_TearOff_DockBack_PreserveDescendantHwnd;
var
  HostForm: TForm;
  Site: THbDockSite;
  Panel: THbDockPanel;
  Child, GrandChild: TPanel;
  ChildWnd, GrandWnd: HWND;
begin
  THbTheme.Initialize;
  HostForm := TForm.CreateNew(nil);
  try
    HostForm.SetBounds(100, 100, 800, 500);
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
  HostForm: TForm;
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
  HostForm: TForm;
  Site: THbDockSite;
  RoundIdx, I, BaseGdi, BaseUser, Rnd1Gdi, Rnd1User, Rnd3Gdi, Rnd3User, EndGdi, EndUser: Integer;
  Rnd3Handles, EndHandles: DWORD;
  Created: TList<THbDockPanel>;
  P: THbDockPanel;
begin
  THbTheme.Initialize;
  HostForm := TForm.CreateNew(nil);
  HostForm.SetBounds(50, 50, 1200, 800);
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
  HostForm := TCustomForm.CreateNew(nil);
  HostForm.SetBounds(40, 40, 800, 600);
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
  HostForm := TCustomForm.CreateNew(nil);
  HostForm.SetBounds(40, 40, 800, 600);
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

initialization
  TDUnitX.RegisterTestFixture(TTestHbMonitorGuardMath);
  TDUnitX.RegisterTestFixture(TTestHbTrayFlyout);
  TDUnitX.RegisterTestFixture(TTestHbToastAndSplashD4b);
  TDUnitX.RegisterTestFixture(TTestHbDockLayoutModel);
  TDUnitX.RegisterTestFixture(TTestHbFloatingAndMonitorGuard);
  TDUnitX.RegisterTestFixture(TTestHbDockSiteAndLifecycle);

end.
