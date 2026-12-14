{ ============================================================================
  Test.DeepBase.SplashScreen - Unit Tests for Splash Screen Module
  
  Test Coverage:
    - TSplashOptions record defaults
    - TSplashScreen static helper methods
  Note: GUI tests are limited due to VCL form dependency
  ============================================================================ }

unit Test.DeepBase.SplashScreen;

interface

uses
  DUnitX.TestFramework,
  System.SysUtils,
  System.Classes,
  System.UITypes,
  DeepBase.SplashScreen,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.RenderInfra,
  DeepBase.VCL.HB.Splash;

type
  [TestFixture]
  TTestSplashOptions = class
  public
    [Test]
    procedure Test_Default_ShowProgress;
    [Test]
    procedure Test_Default_ShowStatus;
    [Test]
    procedure Test_Default_FadeIn;
    [Test]
    procedure Test_Default_FadeOut;
    [Test]
    procedure Test_Default_FadeDuration;
    [Test]
    procedure Test_Default_StayOnTop;
    [Test]
    procedure Test_Default_AutoClose;
    [Test]
    procedure Test_Default_AutoCloseDelay;
    [Test]
    procedure Test_Default_StatusFont;
    [Test]
    procedure Test_Default_ProgressHeight;
    [Test]
    procedure Test_CustomOptions;
  end;

  [TestFixture]
  TTestSplashScreenStatic = class
  public
    [Test]
    procedure Test_IsVisible_InitiallyFalse;
    [Test]
    procedure Test_Hide_WhenNotShown;
    [Test]
    procedure Test_SetProgress_WhenNotShown;
    [Test]
    procedure Test_SetStatus_WhenNotShown;
    [Test]
    procedure Test_ProcessMessages;
  end;

  [TestFixture]
  TTestSplashOptionsCustomization = class
  public
    [Test]
    procedure Test_DisableFade;
    [Test]
    procedure Test_LongFadeDuration;
    [Test]
    procedure Test_NoProgress;
    [Test]
    procedure Test_NoStatus;
    [Test]
    procedure Test_AutoClose_WithDelay;
    [Test]
    procedure Test_NotStayOnTop;
    [Test]
    procedure Test_CustomProgressHeight;
  end;

  [TestFixture]
  TTestHbSplashFlicker = class
  public
    [Test]
    procedure Test_Splash_StaticAndHover_10Ticks_ZeroRepaint;
    [Test]
    procedure Test_Splash_LiveClock_SameSecond_ZeroRepaint_CrossSecond_Once;
    [Test]
    procedure Test_Splash_ApplyWindowChrome_SameSize_CachesHRGN;
  end;

implementation

{ TTestSplashOptions }

procedure TTestSplashOptions.Test_Default_ShowProgress;
var
  Options: TSplashOptions;
begin
  Options := TSplashOptions.Default;
  Assert.IsTrue(Options.ShowProgress);
end;

procedure TTestSplashOptions.Test_Default_ShowStatus;
var
  Options: TSplashOptions;
begin
  Options := TSplashOptions.Default;
  Assert.IsTrue(Options.ShowStatus);
end;

procedure TTestSplashOptions.Test_Default_FadeIn;
var
  Options: TSplashOptions;
begin
  Options := TSplashOptions.Default;
  Assert.IsTrue(Options.FadeIn);
end;

procedure TTestSplashOptions.Test_Default_FadeOut;
var
  Options: TSplashOptions;
begin
  Options := TSplashOptions.Default;
  Assert.IsTrue(Options.FadeOut);
end;

procedure TTestSplashOptions.Test_Default_FadeDuration;
var
  Options: TSplashOptions;
begin
  Options := TSplashOptions.Default;
  Assert.AreEqual(300, Options.FadeDuration);
end;

procedure TTestSplashOptions.Test_Default_StayOnTop;
var
  Options: TSplashOptions;
begin
  Options := TSplashOptions.Default;
  Assert.IsTrue(Options.StayOnTop);
end;

procedure TTestSplashOptions.Test_Default_AutoClose;
var
  Options: TSplashOptions;
begin
  Options := TSplashOptions.Default;
  Assert.IsFalse(Options.AutoClose);
end;

procedure TTestSplashOptions.Test_Default_AutoCloseDelay;
var
  Options: TSplashOptions;
begin
  Options := TSplashOptions.Default;
  Assert.AreEqual(3000, Options.AutoCloseDelay);
end;

procedure TTestSplashOptions.Test_Default_StatusFont;
var
  Options: TSplashOptions;
begin
  Options := TSplashOptions.Default;
  Assert.IsNull(Options.StatusFont);
end;

procedure TTestSplashOptions.Test_Default_ProgressHeight;
var
  Options: TSplashOptions;
begin
  Options := TSplashOptions.Default;
  Assert.AreEqual(6, Options.ProgressHeight);
end;

procedure TTestSplashOptions.Test_CustomOptions;
var
  Options: TSplashOptions;
begin
  Options.ShowProgress := False;
  Options.ShowStatus := False;
  Options.FadeIn := False;
  Options.FadeOut := False;
  Options.FadeDuration := 500;
  Options.StayOnTop := False;
  Options.AutoClose := True;
  Options.AutoCloseDelay := 5000;
  Options.ProgressHeight := 10;
  
  Assert.IsFalse(Options.ShowProgress);
  Assert.IsFalse(Options.ShowStatus);
  Assert.IsFalse(Options.FadeIn);
  Assert.IsFalse(Options.FadeOut);
  Assert.AreEqual(500, Options.FadeDuration);
  Assert.IsFalse(Options.StayOnTop);
  Assert.IsTrue(Options.AutoClose);
  Assert.AreEqual(5000, Options.AutoCloseDelay);
  Assert.AreEqual(10, Options.ProgressHeight);
end;

{ TTestSplashScreenStatic }

procedure TTestSplashScreenStatic.Test_IsVisible_InitiallyFalse;
begin
  // Initially, splash screen should not be visible
  Assert.IsFalse(TSplashScreen.IsVisible);
end;

procedure TTestSplashScreenStatic.Test_Hide_WhenNotShown;
begin
  // Calling Hide when not shown should not crash
  TSplashScreen.Hide;
  Assert.IsFalse(TSplashScreen.IsVisible);
end;

procedure TTestSplashScreenStatic.Test_SetProgress_WhenNotShown;
begin
  // Calling SetProgress when not shown should not crash
  TSplashScreen.SetProgress(50);
end;

procedure TTestSplashScreenStatic.Test_SetStatus_WhenNotShown;
begin
  // Calling SetStatus when not shown should not crash
  TSplashScreen.SetStatus('Loading...');
end;

procedure TTestSplashScreenStatic.Test_ProcessMessages;
begin
  // ProcessMessages should not crash even when not shown
  TSplashScreen.ProcessMessages;
end;

{ TTestSplashOptionsCustomization }

procedure TTestSplashOptionsCustomization.Test_DisableFade;
var
  Options: TSplashOptions;
begin
  Options := TSplashOptions.Default;
  Options.FadeIn := False;
  Options.FadeOut := False;
  
  Assert.IsFalse(Options.FadeIn);
  Assert.IsFalse(Options.FadeOut);
end;

procedure TTestSplashOptionsCustomization.Test_LongFadeDuration;
var
  Options: TSplashOptions;
begin
  Options := TSplashOptions.Default;
  Options.FadeDuration := 1000;
  
  Assert.AreEqual(1000, Options.FadeDuration);
end;

procedure TTestSplashOptionsCustomization.Test_NoProgress;
var
  Options: TSplashOptions;
begin
  Options := TSplashOptions.Default;
  Options.ShowProgress := False;
  
  Assert.IsFalse(Options.ShowProgress);
end;

procedure TTestSplashOptionsCustomization.Test_NoStatus;
var
  Options: TSplashOptions;
begin
  Options := TSplashOptions.Default;
  Options.ShowStatus := False;
  
  Assert.IsFalse(Options.ShowStatus);
end;

procedure TTestSplashOptionsCustomization.Test_AutoClose_WithDelay;
var
  Options: TSplashOptions;
begin
  Options := TSplashOptions.Default;
  Options.AutoClose := True;
  Options.AutoCloseDelay := 2000;
  
  Assert.IsTrue(Options.AutoClose);
  Assert.AreEqual(2000, Options.AutoCloseDelay);
end;

procedure TTestSplashOptionsCustomization.Test_NotStayOnTop;
var
  Options: TSplashOptions;
begin
  Options := TSplashOptions.Default;
  Options.StayOnTop := False;
  
  Assert.IsFalse(Options.StayOnTop);
end;

procedure TTestSplashOptionsCustomization.Test_CustomProgressHeight;
var
  Options: TSplashOptions;
begin
  Options := TSplashOptions.Default;
  Options.ProgressHeight := 12;
  
  Assert.AreEqual(12, Options.ProgressHeight);
end;

procedure TTestHbSplashFlicker.Test_Splash_StaticAndHover_10Ticks_ZeroRepaint;
var
  Splash: THbSplashForm;
  Opts: THbSplashOptions;
  I: Integer;
begin
  // WO-20261215-047 WP-B.3 (046 item 1): 10 ticks in static or hovered-countdown mode = 0 repaints.
  THbTheme.Initialize;
  Splash := THbSplashForm.CreateNew(nil);
  try
    Opts := THbSplashOptions.Create('静态零重绘', '无进度条与倒计时', '10 tick 不重绘');
    Opts.ShowProgress := False;
    Opts.AutoCloseSec := 0;
    Opts.ShowLiveClock := False;
    Splash.PrepareLayoutForTest(Opts);
    Splash.ResetFlickerCountersForTest;
    for I := 1 to 10 do
      Splash.TickForTest(33.0);
    Assert.AreEqual(0, Splash.RepaintRequestCountForTest,
      'Static splash (no progress/countdown/clock) must request 0 repaints across 10 ticks');

    // Hover-paused countdown: remaining time freezes so bar pixel width never changes => 0 repaints.
    Opts := THbSplashOptions.Create('悬停零重绘', '倒计时悬停暂停', '10 tick 不重绘');
    Opts.ShowProgress := False;
    Opts.AutoCloseSec := 10;
    Opts.ShowLiveClock := False;
    Splash.PrepareLayoutForTest(Opts);
    Splash.IsMouseHovering := True;
    Splash.ResetFlickerCountersForTest;
    for I := 1 to 10 do
      Splash.TickForTest(33.0);
    Assert.AreEqual(0, Splash.RepaintRequestCountForTest,
      'Hovered countdown splash must request 0 repaints across 10 ticks');
  finally
    Splash.Free;
  end;
end;

procedure TTestHbSplashFlicker.Test_Splash_LiveClock_SameSecond_ZeroRepaint_CrossSecond_Once;
var
  Splash: THbSplashForm;
  Opts: THbSplashOptions;
  H, Mn, S, Ms: Word;
  I: Integer;
begin
  // WO-20261215-047 WP-B.4 (046 item 2): ShowLiveClock=True triggers 0 extra repaints within
  // the same wall-clock second and exactly 1 repaint when crossing into the next second.
  THbTheme.Initialize;
  DecodeTime(Now, H, Mn, S, Ms);
  if Ms > 700 then
    Sleep(1050 - Ms);

  Opts := THbSplashOptions.Create('实时时钟', '同秒不重绘', '跨秒仅重绘1次');
  Opts.ShowProgress := False;
  Opts.AutoCloseSec := 0;
  Opts.ShowLiveClock := True;
  Splash := THbSplashForm.CreateNew(nil);
  try
    Splash.PrepareLayoutForTest(Opts);
    Splash.ResetFlickerCountersForTest;
    // First tick resolves initial clock text -> 1 repaint.
    Splash.TickForTest(16.0);
    Assert.AreEqual(1, Splash.RepaintRequestCountForTest,
      'First live-clock tick must resolve initial hh:nn:ss and request 1 repaint');

    Splash.ResetFlickerCountersForTest;
    for I := 1 to 5 do
      Splash.TickForTest(33.0);
    // Even if clock interval elapses within the same second, identical clock text => 0 repaints.
    DecodeTime(Now, H, Mn, S, Ms);
    if Ms < 850 then
      Splash.TickForTest(1000.0);
    Assert.AreEqual(0, Splash.RepaintRequestCountForTest,
      'Multiple ticks within the same wall-clock second must request 0 repaints');

    // Cross into the next second and step past FClockIntervalMs => exactly 1 repaint.
    Sleep(1100);
    Splash.TickForTest(1050.0);
    Assert.AreEqual(1, Splash.RepaintRequestCountForTest,
      'Crossing a wall-clock second boundary must request exactly 1 repaint');
    Splash.TickForTest(33.0);
    Assert.AreEqual(1, Splash.RepaintRequestCountForTest,
      'Subsequent tick in the new second must not trigger another repaint');
  finally
    Splash.Free;
  end;
end;

procedure TTestHbSplashFlicker.Test_Splash_ApplyWindowChrome_SameSize_CachesHRGN;
var
  Splash: THbSplashForm;
  Opts: THbSplashOptions;
  IsDwm: Boolean;
begin
  // WO-20261215-047 WP-B.5 (046 item 3): repeated ApplyWindowChrome at identical size/radius
  // hits region cache without recreating HRGN.
  THbTheme.Initialize;
  Opts := THbSplashOptions.Create('区域缓存', '同尺寸零重建', 'HRGN 命中');
  Opts.ShowProgress := False;
  Opts.AutoCloseSec := 0;
  Splash := THbSplashForm.CreateNew(nil);
  try
    Splash.PrepareLayoutForTest(Opts);
    IsDwm := HbTrySetDwmRoundedCorners(Splash.Handle);
    Splash.ResetFlickerCountersForTest;

    // Second call with unchanged dimensions & radius => cache hit, 0 HRGN creations.
    Splash.PrepareLayoutForTest(Opts);
    Assert.AreEqual(0, Splash.RegionCreateCountForTest,
      'Second ApplyWindowChrome at same size must not recreate HRGN');
    Assert.AreEqual(1, Splash.RegionCacheHitCountForTest,
      'Second ApplyWindowChrome at same size must register cache hit');

    // Third call with enlarged preset => Win10 fallback recreates once; Win11 keeps DWM.
    Opts.SizePreset := ssLarge;
    Splash.PrepareLayoutForTest(Opts);
    if not IsDwm then
      Assert.AreEqual(1, Splash.RegionCreateCountForTest,
        'Win10 HRGN fallback must recreate once when window size changes')
    else
      Assert.AreEqual(0, Splash.RegionCreateCountForTest,
        'Win11 DWM mode keeps HRGN creation count at 0');

    Splash.PrepareLayoutForTest(Opts);
    Assert.AreEqual(2, Splash.RegionCacheHitCountForTest,
      'Subsequent same-size call after resize must hit cache again');
  finally
    Splash.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestSplashOptions);
  TDUnitX.RegisterTestFixture(TTestSplashScreenStatic);
  TDUnitX.RegisterTestFixture(TTestSplashOptionsCustomization);
  TDUnitX.RegisterTestFixture(TTestHbSplashFlicker);

end.
