{ ============================================================================
  Test.DeepBase.HB.ShellV31 - Formal DUnitX Regression Suite for Shell v3.1

  Covers GAP S-3/S-4/S-6:
  - 13 built-in themes registered (including distinct 'warm-gold')
  - 13 x 6 = 78 derived visual contrast checks
  - Spring step convergence & squircle contour validity
  - 100-round derive + theme switch loop stability
  ============================================================================ }

unit Test.DeepBase.HB.ShellV31;

interface

uses
  DUnitX.TestFramework,
  System.SysUtils,
  System.Types,
  System.UITypes,
  System.Math,
  DeepBase.HB.Core,
  DeepBase.HB.Palettes,
  DeepBase.HB.VisualDerive,
  DeepBase.HB.Spring,
  DeepBase.HB.Squircle;

type
  [TestFixture]
  THbShellV31Tests = class
  public
    [Test]
    procedure BuiltInThemes_CountAtLeast13_ContainsWarmGold;
    [Test]
    procedure All13Themes_78ContrastMatrix_Passes;
    [Test]
    procedure SpringAndSquircle_ConvergeCleanly;
    [Test]
    procedure Derive100Rounds_StableAndZeroCrash;
  end;

implementation

const
  THEME_IDS_13: array[0..12] of string = (
    'huanjin-gold', 'warm-gold', 'huanjin-night', 'deeparw-indigo', 'admin-graphite',
    'jade-emerald', 'rose-clay', 'frost-contrast', 'ocean-deep', 'violet-dusk',
    'tea-green', 'ios-light', 'ios-dark'
  );

procedure THbShellV31Tests.BuiltInThemes_CountAtLeast13_ContainsWarmGold;
var
  I: Integer;
  Def, DefWarm, DefGold: THbThemeDefinition;
begin
  RegisterBuiltInThemes;
  for I := 0 to High(THEME_IDS_13) do
    Assert.IsTrue(THbTheme.GetTheme(THEME_IDS_13[I], Def),
      'Missing built-in theme: ' + THEME_IDS_13[I]);
  Assert.IsTrue(THbTheme.GetTheme('huanjin-gold', DefGold));
  Assert.IsTrue(THbTheme.GetTheme('warm-gold', DefWarm));
  Assert.AreNotEqual<Cardinal>(
    Cardinal(DefGold.Tokens.Primary),
    Cardinal(DefWarm.Tokens.Primary),
    'warm-gold must be distinct from huanjin-gold');
end;

procedure THbShellV31Tests.All13Themes_78ContrastMatrix_Passes;
var
  I, CheckedPairs: Integer;
  Flags: THbSystemVisualFlags;
  Def: THbThemeDefinition;
  Tok: THbTokens;
  V: THbDerivedVisual;
  C1, C2, C3, C4, C5, C6: Double;
begin
  RegisterBuiltInThemes;
  Flags := THbSystemVisualFlags.DefaultStandard(True, True);
  CheckedPairs := 0;
  for I := 0 to High(THEME_IDS_13) do
  begin
    Assert.IsTrue(THbTheme.GetTheme(THEME_IDS_13[I], Def));
    Tok := Def.Tokens;
    V := HbDeriveVisual(THEME_IDS_13[I], Tok, hdComfortable, Flags, 96);
    C1 := CalculateContrastRatio(V.Ink, V.S0);
    C2 := CalculateContrastRatio(V.Ink, V.S1);
    C3 := CalculateContrastRatio(V.InkMuted, V.S1);
    C4 := CalculateContrastRatio(V.OnPrimaryInk, V.PrimaryFill);
    C5 := CalculateContrastRatio(V.CapsuleInk, V.CapsuleBodyColor);
    C6 := CalculateContrastRatio(V.Ink, V.S2);
    Inc(CheckedPairs, 6);
    Assert.IsTrue(C1 >= 4.5, Format('%s Ink/S0 %.2f', [THEME_IDS_13[I], C1]));
    Assert.IsTrue(C2 >= 4.5, Format('%s Ink/S1 %.2f', [THEME_IDS_13[I], C2]));
    Assert.IsTrue(C3 >= 3.0, Format('%s InkMuted/S1 %.2f', [THEME_IDS_13[I], C3]));
    Assert.IsTrue(C4 >= 3.0, Format('%s OnPrimary/Primary %.2f', [THEME_IDS_13[I], C4]));
    Assert.IsTrue(C5 >= 4.5, Format('%s Capsule %.2f', [THEME_IDS_13[I], C5]));
    Assert.IsTrue(C6 >= 4.0, Format('%s Ink/S2 %.2f', [THEME_IDS_13[I], C6]));
  end;
  Assert.AreEqual(78, CheckedPairs);
end;

procedure THbShellV31Tests.SpringAndSquircle_ConvergeCleanly;
var
  Sp: THbSpring1D;
  I: Integer;
  Cmds: TArray<THbPathCmd>;
begin
  Sp.Reset(0.0);
  Sp.SetTarget(100.0, THbSpringParams.PresetPress, False);
  for I := 1 to 180 do
    Sp.Step(1.0 / 60.0, False);
  Assert.IsTrue(Abs(Sp.Position - 100.0) < 0.5, Format('Spring did not settle: %.3f', [Sp.Position]));

  Cmds := HbBuildSquircleCommands(RectF(0, 0, 200, 120), 20.0);
  Assert.IsTrue(Length(Cmds) >= 8, 'Squircle path must contain curve commands');
end;

procedure THbShellV31Tests.Derive100Rounds_StableAndZeroCrash;
var
  RoundIdx: Integer;
  Flags: THbSystemVisualFlags;
  Def: THbThemeDefinition;
  Tok: THbTokens;
  V: THbDerivedVisual;
  LastFp: UInt64;
begin
  RegisterBuiltInThemes;
  Flags := THbSystemVisualFlags.DefaultStandard(True, True);
  LastFp := 0;
  for RoundIdx := 1 to 100 do
  begin
    Assert.IsTrue(THbTheme.GetTheme(THEME_IDS_13[RoundIdx mod Length(THEME_IDS_13)], Def));
    Tok := Def.Tokens;
    V := HbDeriveVisual(THEME_IDS_13[RoundIdx mod Length(THEME_IDS_13)], Tok, hdComfortable, Flags, 96);
    Assert.IsTrue(V.Fingerprint <> 0);
    if RoundIdx > 1 then
      Assert.AreNotEqual(LastFp, V.Fingerprint);
    LastFp := V.Fingerprint;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(THbShellV31Tests);

end.
