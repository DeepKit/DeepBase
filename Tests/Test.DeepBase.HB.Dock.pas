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
  Vcl.Forms,
  Vcl.Controls,
  Vcl.StdCtrls,
  Vcl.ExtCtrls,
  Vcl.Graphics,
  DeepBase.HB.Core,
  DeepBase.HB.Dock.Types,
  DeepBase.HB.Tray.Types,
  DeepBase.VCL.HB.Theme,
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

  // Warmup all 3 slots including burst coalescing so one-shot GDI+/DWM/CJK font caches settle
  for I := 1 to 10 do
    THbToastStack.Push('Warmup1', Format('init %d', [I]), ssInfo, 5, 'w1');
  THbToastStack.Push('Warmup2', 'init2', ssWarn, 5, 'w2');
  THbToastStack.Push('Warmup3', 'init3', ssDanger, 5, 'w3');
  Application.ProcessMessages;
  THbToastStack.DismissAll;
  Application.ProcessMessages;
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

initialization
  TDUnitX.RegisterTestFixture(TTestHbMonitorGuardMath);
  TDUnitX.RegisterTestFixture(TTestHbTrayFlyout);
  TDUnitX.RegisterTestFixture(TTestHbToastAndSplashD4b);

end.
