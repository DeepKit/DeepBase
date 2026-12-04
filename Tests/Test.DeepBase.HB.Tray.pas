{ ============================================================================
  Test.DeepBase.HB.Tray - Unit Tests for Tray Icon and Token Menu

  Version: 1.0 (Delphi 13.1 on Win64)
  Description: Tests for THbTrayMenu item structures, header formatting,
               check state toggling, destructive items, and badge counts.
  ============================================================================ }

unit Test.DeepBase.HB.Tray;

interface

uses
  DUnitX.TestFramework,
  System.SysUtils,
  System.Classes,
  System.Types,
  System.UITypes,
  Winapi.Windows,
  Winapi.Messages,
  Vcl.Graphics,
  DeepBase.HB.Core,
  DeepBase.HB.Tray.Types,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.Tray,
  DeepBase.VCL.HB.Splash;

type
  [TestFixture]
  TTestHbTrayMenu = class
  public
    [Test]
    procedure Test_TrayMenu_Creation_And_ItemCount;

    [Test]
    procedure Test_TrayMenu_CheckItem_Toggle;

    [Test]
    procedure Test_TrayMenu_HeaderData;

    [Test]
    procedure Test_TrayIcon_BadgeCount_Formatting;

    [Test]
    procedure Test_TrayIcon_BadgeOverlay_DrawsAccentPixels;

    [Test]
    procedure Test_TrayIcon_BreathingDot_DrawsAccentPixels;
  end;

  [TestFixture]
  TTestHbSplash = class
  public
    [Test]
    procedure Test_Splash_HitTest_BodyIsMovableCaption_HideButtonIsClient;
    [Test]
    procedure Test_Splash_OuterBorder_HighContrastAndVisibleOnOffscreenRender;
    [Test]
    procedure Test_Splash_WorkingAnimation_AdvancesAndChangesRenderedFrames;
  end;

implementation

{ TTestHbTrayMenu }

procedure TTestHbTrayMenu.Test_TrayMenu_Creation_And_ItemCount;
var
  Menu: THbTrayMenu;
  Item1, Item2, Item3: THbTrayMenuItem;
begin
  Menu := THbTrayMenu.Create(nil);
  try
    Item1 := Menu.AddItem('打开主控制台', nil, 'Enter', True);
    Item2 := Menu.AddSeparator;
    Item3 := Menu.AddDestructiveItem('退出应用', nil);

    Assert.AreEqual(Integer(3), Integer(Menu.Items.Count));
    Assert.AreEqual(Ord(tikItem), Ord(Item1.Kind));
    Assert.IsTrue(Item1.IsDefault);
    Assert.IsFalse(Item1.IsDestructive);

    Assert.AreEqual(Ord(tikSeparator), Ord(Item2.Kind));

    Assert.AreEqual(Ord(tikItem), Ord(Item3.Kind));
    Assert.IsTrue(Item3.IsDestructive);
  finally
    Menu.Free;
  end;
end;

procedure TTestHbTrayMenu.Test_TrayMenu_CheckItem_Toggle;
var
  Menu: THbTrayMenu;
  CheckItem: THbTrayMenuItem;
begin
  Menu := THbTrayMenu.Create(nil);
  try
    CheckItem := Menu.AddCheckItem('开机自动启动', nil, True);
    Assert.AreEqual(Ord(tikCheck), Ord(CheckItem.Kind));
    Assert.IsTrue(CheckItem.IsChecked);

    CheckItem.IsChecked := False;
    Assert.IsFalse(CheckItem.IsChecked);
  finally
    Menu.Free;
  end;
end;

procedure TTestHbTrayMenu.Test_TrayMenu_HeaderData;
var
  Menu: THbTrayMenu;
begin
  Menu := THbTrayMenu.Create(nil);
  try
    Menu.SetHeader('DeepCommerce 唤金', '● 在线服务中', 'v1.2.0', btSuccess, True);
    Assert.IsTrue(Menu.Header.Visible);
    Assert.AreEqual(string('DeepCommerce 唤金'), Menu.Header.Title);
    Assert.AreEqual(string('● 在线服务中'), Menu.Header.Subtitle);
    Assert.AreEqual(string('v1.2.0'), Menu.Header.VersionText);
    Assert.AreEqual(Ord(btSuccess), Ord(Menu.Header.Tone));
    Assert.IsTrue(Menu.Header.HasBreathingDot);
  finally
    Menu.Free;
  end;
end;

procedure TTestHbTrayMenu.Test_TrayIcon_BadgeCount_Formatting;
var
  Tray: THbTrayIcon;
begin
  Tray := THbTrayIcon.Create(nil);
  try
    Tray.ToolTip := 'DeepCommerce 唤金';
    Tray.BadgeCount := 3;
    Assert.AreEqual(Integer(3), Integer(Tray.BadgeCount));
    Assert.IsTrue(Pos('3 条新通知', Tray.ToolTip) > 0);
  finally
    Tray.Free;
  end;
end;

procedure TTestHbTrayMenu.Test_TrayIcon_BadgeOverlay_DrawsAccentPixels;
var
  Base: TIcon;
  Bmp, Baseline: TBitmap;
  WithBadge, Without: Integer;
begin
  Base := TIcon.Create;
  try
    Baseline := THbTrayIcon.RenderOverlayBitmap(nil, 0, False, 0, 96);
    try
      Without := THbTrayIcon.CountAccentPixels(Baseline);
    finally
      Baseline.Free;
    end;
    Bmp := THbTrayIcon.RenderOverlayBitmap(Base, 3, False, 0, 96);
    try
      WithBadge := THbTrayIcon.CountAccentPixels(Bmp);
      Assert.IsTrue(WithBadge > Without,
        Format('badge overlay must paint accent pixels (with=%d without=%d)', [WithBadge, Without]));
      Assert.IsTrue(WithBadge >= 8, 'badge overlay accent pixel count too low');
    finally
      Bmp.Free;
    end;
  finally
    Base.Free;
  end;
end;

procedure TTestHbTrayMenu.Test_TrayIcon_BreathingDot_DrawsAccentPixels;
var
  Bmp: TBitmap;
  Count: Integer;
begin
  Bmp := THbTrayIcon.RenderOverlayBitmap(nil, 0, True, 1.2, 96);
  try
    Count := THbTrayIcon.CountAccentPixels(Bmp);
    Assert.IsTrue(Count >= 4,
      Format('breathing dot must paint accent pixels (count=%d)', [Count]));
  finally
    Bmp.Free;
  end;
end;

{ TTestHbSplash }

function ColorChannelDist(A, B: TAlphaColor): Integer;
var
  RA, GA, BA, RB, GB, BB: Integer;
begin
  RA := (A shr 16) and $FF;
  GA := (A shr 8) and $FF;
  BA := A and $FF;
  RB := (B shr 16) and $FF;
  GB := (B shr 8) and $FF;
  BB := B and $FF;
  Result := Abs(RA - RB) + Abs(GA - GB) + Abs(BA - BB);
end;

procedure TTestHbSplash.Test_Splash_HitTest_BodyIsMovableCaption_HideButtonIsClient;
var
  Splash: THbSplashForm;
  Opts: THbSplashOptions;
  BodyPt, BtnPt: TPoint;
  BodyHit, BtnHit: LRESULT;
begin
  Splash := THbSplashForm.CreateNew(nil);
  try
    Opts := THbSplashOptions.Create('正在初始化引擎', '加载核心模块', '后台处理中，可拖动此窗口');
    Splash.PrepareLayoutForTest(Opts);
    Assert.IsFalse(Splash.Visible, 'Headless layout prep must not flash a desktop window');

    // Body/title area must return HTCAPTION so users can drag the splash card.
    BodyPt := Splash.ClientToScreen(Point(Splash.ClientWidth div 2, 16));
    BodyHit := SendMessage(Splash.Handle, WM_NCHITTEST, 0, MakeLParam(BodyPt.X, BodyPt.Y));
    Assert.AreEqual<NativeInt>(HTCAPTION, BodyHit,
      'Splash card body must return HTCAPTION for native dragging');

    // Hide pill button must return HTCLIENT so clicking it triggers hide instead of drag.
    Assert.IsFalse(Splash.HideButtonRect.IsEmpty, 'HideButtonRect must be laid out');
    BtnPt := Splash.ClientToScreen(Splash.HideButtonRect.CenterPoint);
    BtnHit := SendMessage(Splash.Handle, WM_NCHITTEST, 0, MakeLParam(BtnPt.X, BtnPt.Y));
    Assert.AreEqual<NativeInt>(HTCLIENT, BtnHit,
      'Splash hide button must return HTCLIENT so click interactions work');
  finally
    Splash.Free;
  end;
end;

procedure TTestHbSplash.Test_Splash_OuterBorder_HighContrastAndVisibleOnOffscreenRender;
var
  Splash: THbSplashForm;
  Opts: THbSplashOptions;
  Tok: THbTokens;
  LightBorder, DarkBorder: TAlphaColor;
  Bmp: TBitmap;
  EdgePixel, CenterPixel: TColor;
begin
  Tok := THbTheme.Tokens;
  LightBorder := THbSplashForm.ComputeOuterBorderColor(Tok, False);
  DarkBorder := THbSplashForm.ComputeOuterBorderColor(Tok, True);

  Assert.IsTrue(ColorChannelDist(LightBorder, Tok.SurfaceAlt) > ColorChannelDist(Tok.Border, Tok.SurfaceAlt),
    'Light splash outer border must stand out more strongly than subtle Tokens.Border');
  Assert.IsTrue(ColorChannelDist(DarkBorder, Tok.SurfaceAlt) >= 80,
    'Dark splash outer border must have clear visual separation from SurfaceAlt');

  Splash := THbSplashForm.CreateNew(nil);
  try
    Opts := THbSplashOptions.Create('后台同步中', '正在校验索引', '请稍候');
    Splash.PrepareLayoutForTest(Opts);
    Assert.IsTrue(Splash.OuterBorderWidthPx >= 2.0,
      'Splash outer border must be at least 2 DIP wide');

    Bmp := TBitmap.Create;
    try
      Bmp.PixelFormat := pf32bit;
      Bmp.SetSize(Splash.ClientWidth, Splash.ClientHeight);
      Splash.PaintTo(Bmp.Canvas.Handle, 0, 0);
      // Mid-bottom edge pixel lies on the prominent outer border; interior pixel lies on card background.
      EdgePixel := Bmp.Canvas.Pixels[Splash.ClientWidth div 2, Splash.ClientHeight - 1];
      CenterPixel := Bmp.Canvas.Pixels[Splash.ClientWidth div 2, Splash.ClientHeight - 8];
      Assert.AreNotEqual(EdgePixel, CenterPixel,
        'Rendered splash border edge must visually contrast against interior card fill');
    finally
      Bmp.Free;
    end;
  finally
    Splash.Free;
  end;
end;

procedure TTestHbSplash.Test_Splash_WorkingAnimation_AdvancesAndChangesRenderedFrames;
var
  Splash: THbSplashForm;
  Opts: THbSplashOptions;
  Bmp1, Bmp2: TBitmap;
  X, Y, DiffPixels: Integer;
begin
  Splash := THbSplashForm.CreateNew(nil);
  try
    Opts := THbSplashOptions.Create('正在后台构建', '处理中...', '请稍候');
    Splash.PrepareLayoutForTest(Opts);
    Assert.IsFalse(Splash.SpinnerRect.IsEmpty, 'Animated spinner rect must be laid out');
    Assert.AreEqual<Single>(0.0, Splash.SpinnerAngleDeg);
    Assert.AreEqual<Single>(0.0, Splash.AnimPhase);

    Bmp1 := TBitmap.Create;
    Bmp2 := TBitmap.Create;
    try
      Bmp1.PixelFormat := pf32bit;
      Bmp1.SetSize(Splash.ClientWidth, Splash.ClientHeight);
      Splash.PaintTo(Bmp1.Canvas.Handle, 0, 0);

      Splash.AdvanceAnimationForTest(300.0);
      Assert.IsTrue(Splash.SpinnerAngleDeg > 50.0, 'Spinner angle must advance on tick');
      Assert.IsTrue(Splash.AnimPhase > 0.1, 'Progress sweep phase must advance on tick');

      Bmp2.PixelFormat := pf32bit;
      Bmp2.SetSize(Splash.ClientWidth, Splash.ClientHeight);
      Splash.PaintTo(Bmp2.Canvas.Handle, 0, 0);

      DiffPixels := 0;
      for Y := 0 to Bmp1.Height - 1 do
        for X := 0 to Bmp1.Width - 1 do
          if Bmp1.Canvas.Pixels[X, Y] <> Bmp2.Canvas.Pixels[X, Y] then
            Inc(DiffPixels);

      Assert.IsTrue(DiffPixels >= 30,
        Format('Working animation frames must visibly change rendered pixels (diff=%d)', [DiffPixels]));
    finally
      Bmp2.Free;
      Bmp1.Free;
    end;

    Splash.DismissSplash;
    Assert.IsFalse(Splash.IsAnimating, 'DismissSplash must stop animation scheduler subscription');
  finally
    Splash.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestHbTrayMenu);
  TDUnitX.RegisterTestFixture(TTestHbSplash);

end.
