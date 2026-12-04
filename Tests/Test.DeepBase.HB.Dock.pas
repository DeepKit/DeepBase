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
  DeepBase.VCL.HB.TrayFlyout;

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

initialization
  TDUnitX.RegisterTestFixture(TTestHbMonitorGuardMath);
  TDUnitX.RegisterTestFixture(TTestHbTrayFlyout);

end.
