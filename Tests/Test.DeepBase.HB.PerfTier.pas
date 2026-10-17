{ ============================================================================
  Test.DeepBase.HB.PerfTier - Unit Tests for Visual Performance Degradation
  
  Version: 1.0 (Delphi 13.1 on Win64)
  Description: Validates sliding window sampling, synthetic frame sequences
               (120/60/30/15 fps), hysteresis upgrade rules, instant downgrade,
               and VCL component degradation (Glass/Status/Skeleton).
  ============================================================================ }

unit Test.DeepBase.HB.PerfTier;

interface

uses
  System.SysUtils,
  System.Classes,
  Vcl.Forms,
  Vcl.Graphics,
  DUnitX.TestFramework,
  DeepBase.HB.Core,
  DeepBase.HB.PerfTier,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.Glass,
  DeepBase.VCL.HB.Status,
  DeepBase.VCL.HB.Controls;

type
  [TestFixture]
  TTestHbPerfTier = class
  public
    [Setup]
    procedure Setup;

    [TearDown]
    procedure TearDown;

    [Test]
    procedure Test_FrameInterval_Synthetic_120fps_Sets_pfFull;

    [Test]
    procedure Test_FrameInterval_Synthetic_60fps_Sets_pfFull;

    [Test]
    procedure Test_FrameInterval_Synthetic_30fps_Instant_Downgrade_To_pfReduced;

    [Test]
    procedure Test_FrameInterval_Synthetic_15fps_Instant_Downgrade_To_pfStatic;

    [Test]
    procedure Test_Upgrade_Hysteresis_Requires_3_Consecutive_Windows;

    [Test]
    procedure Test_Sampling_Insufficient_Does_Not_Speculate;

    [Test]
    procedure Test_Manual_Override;

    [Test]
    procedure Test_THbGlassPanel_Paint_Probes_And_Degrade_Paths;

    [Test]
    procedure Test_THbStatusDot_And_Skeleton_PerfDegrade;
  end;

implementation

{ TTestHbPerfTier }

procedure TTestHbPerfTier.Setup;
begin
  THbPerfTier.Reset;
end;

procedure TTestHbPerfTier.TearDown;
begin
  THbPerfTier.Reset;
end;

procedure TTestHbPerfTier.Test_FrameInterval_Synthetic_120fps_Sets_pfFull;
var
  I: Integer;
begin
  // 120 fps = ~8.33 ms per frame
  for I := 1 to 10 do
    THbPerfTier.RecordFrameInterval(8.33);

  Assert.AreEqual(Ord(pfFull), Ord(THbPerfTier.Current));
  Assert.IsTrue(THbPerfTier.CanAnimate);
  Assert.IsTrue(THbPerfTier.CanBlur);
  Assert.IsTrue(THbPerfTier.CanMultiShadow);
  Assert.AreEqual(3, THbPerfTier.ShadowPassCount);
end;

procedure TTestHbPerfTier.Test_FrameInterval_Synthetic_60fps_Sets_pfFull;
var
  I: Integer;
begin
  // 60 fps = ~16.66 ms per frame
  for I := 1 to 10 do
    THbPerfTier.RecordFrameInterval(16.66);

  Assert.AreEqual(Ord(pfFull), Ord(THbPerfTier.Current));
  Assert.IsTrue(THbPerfTier.CanAnimate);
  Assert.IsTrue(THbPerfTier.CanBlur);
  Assert.IsTrue(THbPerfTier.CanMultiShadow);
end;

procedure TTestHbPerfTier.Test_FrameInterval_Synthetic_30fps_Instant_Downgrade_To_pfReduced;
var
  I: Integer;
begin
  // Start in Full
  for I := 1 to 10 do
    THbPerfTier.RecordFrameInterval(16.0);
  Assert.AreEqual(Ord(pfFull), Ord(THbPerfTier.Current));

  // Sudden drop to 30 fps (~33.33 ms per frame)
  for I := 1 to 10 do
    THbPerfTier.RecordFrameInterval(33.33);

  Assert.AreEqual(Ord(pfReduced), Ord(THbPerfTier.Current));
  Assert.IsTrue(THbPerfTier.CanAnimate);
  Assert.IsFalse(THbPerfTier.CanBlur);
  Assert.IsFalse(THbPerfTier.CanMultiShadow);
  Assert.AreEqual(0, THbPerfTier.ShadowPassCount);
end;

procedure TTestHbPerfTier.Test_FrameInterval_Synthetic_15fps_Instant_Downgrade_To_pfStatic;
var
  I: Integer;
begin
  // Start in Full
  for I := 1 to 10 do
    THbPerfTier.RecordFrameInterval(16.0);
  Assert.AreEqual(Ord(pfFull), Ord(THbPerfTier.Current));

  // Severe drop to 15 fps (~66.66 ms per frame)
  for I := 1 to 10 do
    THbPerfTier.RecordFrameInterval(66.66);

  Assert.AreEqual(Ord(pfStatic), Ord(THbPerfTier.Current));
  Assert.IsFalse(THbPerfTier.CanAnimate);
  Assert.IsFalse(THbPerfTier.CanBlur);
  Assert.IsFalse(THbPerfTier.CanMultiShadow);
end;

procedure TTestHbPerfTier.Test_Upgrade_Hysteresis_Requires_3_Consecutive_Windows;
var
  I: Integer;
begin
  // 1. Force into pfStatic (10 samples of 65ms)
  for I := 1 to 10 do
    THbPerfTier.RecordFrameInterval(65.0);
  Assert.AreEqual(Ord(pfStatic), Ord(THbPerfTier.Current));

  // 2. Window 1 of 60 fps (16.66ms): streak = 1 -> tier remains pfStatic
  for I := 1 to 10 do
    THbPerfTier.RecordFrameInterval(16.66);
  Assert.AreEqual(Ord(pfStatic), Ord(THbPerfTier.Current), 'Single window recovery must not upgrade prematurely (hysteresis)');

  // 3. Window 2 of 60 fps: streak = 2 -> tier still remains pfStatic
  for I := 1 to 10 do
    THbPerfTier.RecordFrameInterval(16.66);
  Assert.AreEqual(Ord(pfStatic), Ord(THbPerfTier.Current), 'Two windows of recovery must still wait for 3rd confirmation');

  // 4. Window 3 of 60 fps: streak = 3 -> successfully upgraded to pfFull!
  for I := 1 to 10 do
    THbPerfTier.RecordFrameInterval(16.66);
  Assert.AreEqual(Ord(pfFull), Ord(THbPerfTier.Current), 'Three consecutive windows of recovery triggers upgrade');
end;

procedure TTestHbPerfTier.Test_Sampling_Insufficient_Does_Not_Speculate;
var
  I: Integer;
begin
  // Start at pfFull default
  Assert.AreEqual(Ord(pfFull), Ord(THbPerfTier.Current));

  // Feed only 5 samples of 80ms (window size is 10)
  for I := 1 to 5 do
    THbPerfTier.RecordFrameInterval(80.0);

  Assert.AreEqual(5, THbPerfTier.SampleCount);
  Assert.AreEqual(Ord(pfFull), Ord(THbPerfTier.Current), 'Insufficient window samples must not trigger speculative tier change');
end;

procedure TTestHbPerfTier.Test_Manual_Override;
begin
  THbPerfTier.SetManualOverride(pfStatic, True);
  Assert.AreEqual(Ord(pfStatic), Ord(THbPerfTier.Current));
  Assert.IsFalse(THbPerfTier.CanAnimate);

  THbPerfTier.SetManualOverride(pfReduced, True);
  Assert.AreEqual(Ord(pfReduced), Ord(THbPerfTier.Current));
  Assert.IsTrue(THbPerfTier.CanAnimate);
  Assert.IsFalse(THbPerfTier.CanBlur);

  THbPerfTier.SetManualOverride(pfFull, False);
  Assert.AreEqual(Ord(pfFull), Ord(THbPerfTier.Current));
end;

procedure TTestHbPerfTier.Test_THbGlassPanel_Paint_Probes_And_Degrade_Paths;
var
  Form: TForm;
  Panel: THbGlassPanel;
  Bmp: TBitmap;
begin
  Form := TForm.CreateNew(nil);
  try
    Form.SetBounds(0, 0, 400, 300);
    Panel := THbGlassPanel.Create(Form);
    Panel.Parent := Form;
    Panel.SetBounds(20, 20, 200, 100);

    Bmp := TBitmap.Create;
    try
      Bmp.SetSize(200, 100);

      // --- Tier 1: pfFull ---
      THbPerfTier.SetManualOverride(pfFull, True);
      THbGlassPanel.ResetPaintProbes;
      Panel.PaintTo(Bmp.Canvas.Handle, 0, 0);

      Assert.IsTrue(THbGlassPanel.PaintMultiShadowPassCount >= 3, 'pfFull must execute 3-pass drop shadow');
      Assert.IsTrue(THbGlassPanel.PaintAcrylicBrushCount >= 1, 'pfFull must create Acrylic translucent brush');
      Assert.AreEqual(0, THbGlassPanel.PaintSolidBrushCount, 'pfFull must not fall back to solid brush');

      // --- Tier 2: pfReduced ---
      THbPerfTier.SetManualOverride(pfReduced, True);
      THbGlassPanel.ResetPaintProbes;
      Panel.PaintTo(Bmp.Canvas.Handle, 0, 0);

      Assert.AreEqual(0, THbGlassPanel.PaintMultiShadowPassCount, 'pfReduced must skip multi-pass shadows');
      Assert.AreEqual(0, THbGlassPanel.PaintAcrylicBrushCount, 'pfReduced must skip acrylic brush');
      Assert.IsTrue(THbGlassPanel.PaintSolidBrushCount >= 1, 'pfReduced must switch to solid brush');

      // --- Tier 3: pfStatic FadeIn immediate ---
      THbPerfTier.SetManualOverride(pfStatic, True);
      Panel.Opacity := 0.2;
      Panel.FadeIn(200);
      Assert.AreEqual(1.0, Panel.Opacity, 0.001, 'pfStatic FadeIn must jump directly to 1.0 without timer');

      Panel.FadeOut(200);
      Assert.AreEqual(0.0, Panel.Opacity, 0.001, 'pfStatic FadeOut must jump directly to 0.0 without timer');
    finally
      Bmp.Free;
    end;
  finally
    Form.Free;
  end;
end;

procedure TTestHbPerfTier.Test_THbStatusDot_And_Skeleton_PerfDegrade;
var
  Form: TForm;
  Dot: THbStatusDot;
  Skel: THbSkeleton;
begin
  Form := TForm.CreateNew(nil);
  try
    Dot := THbStatusDot.Create(Form);
    Dot.Parent := Form;
    Dot.Status := sdDanger;
    Dot.Pulse := True;

    Skel := THbSkeleton.Create(Form);
    Skel.Parent := Form;

    // In pfFull: animation timers can run
    THbPerfTier.SetManualOverride(pfFull, True);
    Dot.Pulse := True;
    Skel.Animated := True;
    Assert.IsTrue(THbPerfTier.CanAnimate);

    // In pfStatic: animation timers cannot run
    THbPerfTier.SetManualOverride(pfStatic, True);
    Dot.Pulse := True;
    Skel.Animated := True;
    Assert.IsFalse(THbPerfTier.CanAnimate);
  finally
    Form.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestHbPerfTier);

end.
