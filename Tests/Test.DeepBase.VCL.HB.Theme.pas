{ ============================================================================
  Test.DeepBase.VCL.HB.Theme - DUnitX Unit Tests for HB Visual Infrastructure

  Version: 1.1 (Delphi 13.1 on Win64)
  Description: Tests for theme token engine, 12 built-in themes, JSON parsing,
               inherits diff merging, default ios-light, saved settings bridge,
               light/dark pairing, 3-axis scaling, and WCAG AA contrast.
  ============================================================================ }

unit Test.DeepBase.VCL.HB.Theme;

interface

uses
  DUnitX.TestFramework,
  System.SysUtils,
  System.Classes,
  System.UITypes,
  DeepBase.HB.Core,
  DeepBase.HB.Palettes,
  DeepBase.HB.StyleResolver,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.Controls,
  DeepBase.VCL.HB.Palettes,
  DeepBase.VCL.HB.SystemAppearance;

type
  [TestFixture]
  TTestHbTheme = class
  private
    FCalled: Boolean;
    procedure OnThemeChanged(Sender: TObject);
  public
    [Setup]
    procedure Setup;

    [Test]
    procedure Test_BuiltInThemes_Count_AtLeast12;

    [Test]
    procedure Test_BuiltInThemes_All12_Present;

    [Test]
    procedure Test_Inheritance_HuanjinNight_Inherits_HuanjinGold;

    [Test]
    procedure Test_Inheritance_IOSDark_Inherits_IOSLight;

    [Test]
    procedure Test_DefaultTheme_IOSLight_And_DefaultIOSLight;

    [Test]
    procedure Test_SavedSelection_Priority_Via_SettingsBridge;

    [Test]
    procedure Test_SystemDarkMode_IOSPair_And_NonPairedIsolation;

    [Test]
    procedure Test_Density_Scaling_Comfortable_And_Compact;

    [Test]
    procedure Test_Density_Default_From_ThemeJson;

    [Test]
    procedure Test_DPI_Scaling_Calculations;

    [Test]
    procedure Test_WCAG_AA_Contrast_All_BuiltInThemes;

    [Test]
    procedure Test_WCAG_AA_Counterexample_IOSMutedGray8E8E93_Fails;

    [Test]
    procedure Test_Custom_Theme_Registration_And_Inherits;

    [Test]
    procedure Test_Theme_Change_Broadcast_Listener;

    [Test]
    procedure Test_Soft_Surface_Contrast_All_BuiltInThemes;

    [Test]
    procedure Test_ApplyTheme_UnregisteredId_LogsWarningAndKeepsCurrent;
  end;

implementation

type
  TTestThemeSettingsBridge = class(TNoRefCountObject, IHbThemeSettingsBridge)
  private
    FSavedId: string;
  public
    constructor Create(const AInitialThemeId: string);
    function LoadThemeId: string;
    procedure SaveThemeId(const AThemeId: string);
    property SavedId: string read FSavedId;
  end;

constructor TTestThemeSettingsBridge.Create(const AInitialThemeId: string);
begin
  inherited Create;
  FSavedId := AInitialThemeId;
end;

function TTestThemeSettingsBridge.LoadThemeId: string;
begin
  Result := FSavedId;
end;

procedure TTestThemeSettingsBridge.SaveThemeId(const AThemeId: string);
begin
  FSavedId := AThemeId;
end;

{ TTestHbTheme }

procedure TTestHbTheme.Setup;
begin
  RegisterBuiltInThemes;
  THbTheme.ResetToDefaultForTest;
end;

procedure TTestHbTheme.Test_BuiltInThemes_Count_AtLeast12;
var
  Themes: TArray<THbThemeMetadata>;
begin
  Themes := THbTheme.GetAvailableThemes;
  Assert.IsTrue(Length(Themes) >= 12,
    Format('Expected at least 12 built-in themes registered, got %d', [Length(Themes)]));
end;

procedure TTestHbTheme.Test_BuiltInThemes_All12_Present;
var
  ExpectedIds: TArray<string>;
  Id: string;
  Def: THbThemeDefinition;
begin
  ExpectedIds := [
    'huanjin-gold',
    'huanjin-night',
    'deeparw-indigo',
    'admin-graphite',
    'jade-emerald',
    'rose-clay',
    'frost-contrast',
    'ocean-deep',
    'violet-dusk',
    'tea-green',
    'ios-light',
    'ios-dark'
  ];

  for Id in ExpectedIds do
  begin
    Assert.IsTrue(THbTheme.GetTheme(Id, Def), Format('Theme "%s" must be registered', [Id]));
    Assert.AreEqual(Id, Def.Meta.Id);
  end;
end;

procedure TTestHbTheme.Test_Inheritance_HuanjinNight_Inherits_HuanjinGold;
var
  GoldDef, NightDef: THbThemeDefinition;
begin
  Assert.IsTrue(THbTheme.GetTheme('huanjin-gold', GoldDef));
  Assert.IsTrue(THbTheme.GetTheme('huanjin-night', NightDef));

  Assert.IsFalse(GoldDef.Meta.IsDark, 'Gold theme should be light');
  Assert.IsTrue(NightDef.Meta.IsDark, 'Night theme should be dark');
  Assert.AreEqual('huanjin-gold', NightDef.Meta.InheritsId);

  // Night overrides primary and surface
  Assert.AreNotEqual(GoldDef.Tokens.Surface, NightDef.Tokens.Surface);
  Assert.AreNotEqual(GoldDef.Tokens.Primary, NightDef.Tokens.Primary);

  // Night inherits typography and radius from Gold
  Assert.AreEqual(GoldDef.Tokens.FontFamily, NightDef.Tokens.FontFamily);
  Assert.AreEqual(GoldDef.Tokens.RadiusM, NightDef.Tokens.RadiusM);
end;

procedure TTestHbTheme.Test_Inheritance_IOSDark_Inherits_IOSLight;
var
  LightDef, DarkDef: THbThemeDefinition;
begin
  Assert.IsTrue(THbTheme.GetTheme('ios-light', LightDef));
  Assert.IsTrue(THbTheme.GetTheme('ios-dark', DarkDef));

  Assert.IsFalse(LightDef.Meta.IsDark, 'ios-light should be light');
  Assert.IsTrue(DarkDef.Meta.IsDark, 'ios-dark should be dark');
  Assert.AreEqual('ios-light', DarkDef.Meta.InheritsId);
  Assert.AreEqual('iOS·浅', LightDef.Meta.Name);
  Assert.AreEqual('iOS·深', DarkDef.Meta.Name);

  Assert.AreEqual(TAlphaColor($FFFFFFFF), LightDef.Tokens.Surface);
  Assert.AreEqual(TAlphaColor($FFD1D1D6), LightDef.Tokens.Border);
  Assert.AreEqual(TAlphaColor($FFE5E5EA), LightDef.Tokens.Soft);
  Assert.AreEqual(TAlphaColor($FFEBEBF0), LightDef.Tokens.Sunken);
  Assert.AreEqual(TAlphaColor($FF007AFF), LightDef.Tokens.Primary);
  Assert.AreEqual(TAlphaColor($FF0066D6), LightDef.Tokens.PrimaryHover);
  Assert.AreEqual(TAlphaColor($FF0055B3), LightDef.Tokens.PrimaryPressed);
  Assert.AreEqual(TAlphaColor($FF5856D6), LightDef.Tokens.HeroGradFrom);
  Assert.AreEqual(TAlphaColor($FF007AFF), LightDef.Tokens.HeroGradTo);
  Assert.AreEqual(TAlphaColor($FF007AFF), LightDef.Tokens.FocusRing);
  Assert.AreEqual(TAlphaColor($FF6C6C70), LightDef.Tokens.InkMuted);

  Assert.AreEqual(TAlphaColor($FF1C1C1E), DarkDef.Tokens.Surface);
  Assert.AreEqual(TAlphaColor($FF38383A), DarkDef.Tokens.Border);
  Assert.AreEqual(TAlphaColor($FF3A3A3C), DarkDef.Tokens.Soft);
  Assert.AreEqual(TAlphaColor($FF0A84FF), DarkDef.Tokens.Primary);
  Assert.AreEqual(TAlphaColor($FF0071E3), DarkDef.Tokens.PrimaryPressed);
  Assert.AreEqual(TAlphaColor($FF5E5CE6), DarkDef.Tokens.HeroGradFrom);
  Assert.AreEqual(TAlphaColor($FF0A84FF), DarkDef.Tokens.HeroGradTo);
  Assert.AreEqual(TAlphaColor($FF0A84FF), DarkDef.Tokens.FocusRing);
  Assert.AreEqual(TAlphaColor($FFAEAEB2), DarkDef.Tokens.InkMuted);

  // Shape, typography, space, motion strictly match WO-20261205-015 P0-1 and inherit cleanly
  Assert.AreEqual(Single(8.0), LightDef.Tokens.RadiusS, 0.001);
  Assert.AreEqual(Single(12.0), LightDef.Tokens.RadiusM, 0.001);
  Assert.AreEqual(Single(20.0), LightDef.Tokens.RadiusL, 0.001);
  Assert.AreEqual(Single(12.0), LightDef.Tokens.SizeS, 0.001);
  Assert.AreEqual(Single(13.0), LightDef.Tokens.SizeM, 0.001);
  Assert.AreEqual(Integer(200), LightDef.Tokens.DurNorm);
  Assert.AreEqual(LightDef.Tokens.FontFamily, DarkDef.Tokens.FontFamily);
  Assert.AreEqual(LightDef.Tokens.RadiusM, DarkDef.Tokens.RadiusM, 0.001);
  Assert.AreEqual(LightDef.Tokens.SizeM, DarkDef.Tokens.SizeM, 0.001);
  Assert.AreEqual(LightDef.Tokens.SpaceM, DarkDef.Tokens.SpaceM, 0.001);
  Assert.AreEqual(LightDef.Tokens.WeightBold, DarkDef.Tokens.WeightBold);
end;

procedure TTestHbTheme.Test_DefaultTheme_IOSLight_And_DefaultIOSLight;
var
  GoldTokens, IosTokens: THbTokens;
begin
  THbTheme.ResetToDefaultForTest;
  Assert.AreEqual('ios-light', THbTheme.DefaultThemeId);
  Assert.AreEqual('ios-light', THbTheme.CurrentId);
  Assert.IsFalse(THbTheme.IsDark);
  Assert.AreEqual(TAlphaColor($FFFFFFFF), THbTheme.Tokens.Surface);
  Assert.AreEqual(TAlphaColor($FF007AFF), THbTheme.Tokens.Primary);

  GoldTokens := THbTokens.DefaultWarmGold;
  Assert.AreEqual(TAlphaColor($FFFFFDF8), GoldTokens.Surface);
  Assert.AreEqual(TAlphaColor($FFD97706), GoldTokens.Primary);

  IosTokens := THbTokens.DefaultIOSLight;
  Assert.AreEqual(TAlphaColor($FFFFFFFF), IosTokens.Surface);
  Assert.AreEqual(TAlphaColor($FFE5E5EA), IosTokens.Soft);
  Assert.AreEqual(TAlphaColor($FFD1D1D6), IosTokens.Border);
  Assert.AreEqual(TAlphaColor($FF007AFF), IosTokens.Primary);
  Assert.AreEqual(TAlphaColor($FF0066D6), IosTokens.PrimaryHover);
  Assert.AreEqual(TAlphaColor($FF0055B3), IosTokens.PrimaryPressed);
  Assert.AreEqual(TAlphaColor($FF5856D6), IosTokens.HeroGradFrom);
  Assert.AreEqual(TAlphaColor($FF007AFF), IosTokens.HeroGradTo);
  Assert.AreEqual(TAlphaColor($FF007AFF), IosTokens.FocusRing);
  Assert.AreEqual(TAlphaColor($FF6C6C70), IosTokens.InkMuted);
  Assert.AreEqual(Single(8.0), IosTokens.RadiusS, 0.001);
  Assert.AreEqual(Single(12.0), IosTokens.RadiusM, 0.001);
  Assert.AreEqual(Single(20.0), IosTokens.RadiusL, 0.001);
  Assert.AreEqual(Single(13.0), IosTokens.SizeM, 0.001);
  Assert.AreEqual(Integer(200), IosTokens.DurNorm);
end;

procedure TTestHbTheme.Test_SavedSelection_Priority_Via_SettingsBridge;
var
  EmptyBridge, SavedBridge: TTestThemeSettingsBridge;
begin
  EmptyBridge := TTestThemeSettingsBridge.Create('');
  SavedBridge := TTestThemeSettingsBridge.Create('huanjin-night');
  try
    THbTheme.ResetToDefaultForTest;
    THbTheme.AttachSettings(EmptyBridge);
    THbTheme.Initialize;
    Assert.AreEqual('ios-light', THbTheme.CurrentId, 'No saved preference must stay ios-light');

    THbTheme.ResetToDefaultForTest;
    THbTheme.AttachSettings(SavedBridge);
    THbTheme.Initialize;
    Assert.AreEqual('huanjin-night', THbTheme.CurrentId, 'Saved preference must override default');

    THbTheme.ApplyTheme('huanjin-gold', hdComfortable);
    Assert.AreEqual('huanjin-gold', SavedBridge.SavedId, 'ApplyTheme must persist to attached bridge');
  finally
    THbTheme.AttachSettings(nil);
    THbTheme.ResetToDefaultForTest;
    SavedBridge.Free;
    EmptyBridge.Free;
  end;
end;

procedure TTestHbTheme.Test_SystemDarkMode_IOSPair_And_NonPairedIsolation;
var
  IsDarkFlag: Boolean;
begin
  Assert.AreEqual('ios-dark', THbTheme.PairedThemeId('ios-light'));
  Assert.AreEqual('ios-light', THbTheme.PairedThemeId('ios-dark'));
  Assert.AreEqual('', THbTheme.PairedThemeId('huanjin-gold'));

  IsDarkFlag := True;
  THbSystemAppearance.ResetForTest;
  THbSystemAppearance.InstallDarkModeSeam(
    function: THbSystemDarkMode
    begin
      if IsDarkFlag then
        Result := sdmDark
      else
        Result := sdmLight;
    end);
  try
    THbTheme.ApplyTheme('ios-light', hdComfortable);
    THbSystemAppearance.SetFollowSystemDarkMode(True);
    Assert.AreEqual('ios-dark', THbTheme.CurrentId, 'Dark system mode must map ios-light to ios-dark');

    IsDarkFlag := False;
    THbSystemAppearance.CoordinateDarkMode;
    Assert.AreEqual('ios-light', THbTheme.CurrentId, 'Light system mode must map ios-dark back to ios-light');

    // Non-paired themes must remain untouched under FollowSystemDarkMode
    IsDarkFlag := True;
    THbTheme.ApplyTheme('huanjin-gold', hdComfortable);
    Assert.IsFalse(THbSystemAppearance.CoordinateDarkMode, 'Non-paired theme must not switch automatically');
    Assert.AreEqual('huanjin-gold', THbTheme.CurrentId);
  finally
    THbSystemAppearance.ResetForTest;
    THbTheme.ResetToDefaultForTest;
  end;
end;

procedure TTestHbTheme.Test_Density_Scaling_Comfortable_And_Compact;
begin
  THbTheme.ApplyTheme('huanjin-gold', hdComfortable);
  Assert.AreEqual(1.0, THbTheme.Tokens.RowHeightScale, 0.001);
  Assert.AreEqual(1.0, THbTheme.Tokens.SpaceScale, 0.001);
  Assert.AreEqual(1.0, THbTheme.Tokens.PadScale, 0.001);
  Assert.AreEqual(1.0, THbTheme.Tokens.ControlHeightScale, 0.001);
  Assert.AreEqual(100, THbTheme.GetScaledPixels(100, 96));
  Assert.AreEqual(100, THbTheme.GetDensityScaledPixels(100, 96));

  THbTheme.SetDensity(hdCompact);
  Assert.AreEqual(0.85, THbTheme.Tokens.RowHeightScale, 0.001);
  Assert.AreEqual(0.85, THbTheme.Tokens.SpaceScale, 0.001);
  Assert.AreEqual(0.85, THbTheme.Tokens.PadScale, 0.001);
  Assert.AreEqual(0.85, THbTheme.Tokens.ControlHeightScale, 0.001);
  Assert.AreEqual(0.0, THbTheme.Tokens.RadiusS, 0.001);
  // Pure physical DPI decoupled:
  Assert.AreEqual(100, THbTheme.GetScaledPixels(100, 96));
  // Density scaled:
  Assert.AreEqual(85, THbTheme.GetDensityScaledPixels(100, 96));
  Assert.IsTrue(THbTheme.Tokens.SpaceS < 8.0);

  // Restore
  THbTheme.SetDensity(hdComfortable);
end;

procedure TTestHbTheme.Test_Density_Default_From_ThemeJson;
const
  COMPACT_JSON =
    '{' +
    '  "id": "compact-theme-test",' +
    '  "meta": { "name": "Compact Test", "defaultDensity": "Compact" },' +
    '  "density": { "default": "Compact", "rowHeightScale": 0.85, "spaceScale": 0.85 }' +
    '}';
  COZY_JSON =
    '{' +
    '  "id": "cozy-theme-test",' +
    '  "meta": { "name": "Cozy Test" }' +
    '}';
var
  Def: THbThemeDefinition;
begin
  THbTheme.RegisterThemeFromJson(COMPACT_JSON);
  Assert.IsTrue(THbTheme.GetTheme('compact-theme-test', Def));
  Assert.AreEqual(Ord(hdCompact), Ord(Def.Meta.DefaultDensity));

  THbTheme.ApplyTheme('compact-theme-test');
  Assert.AreEqual(Ord(hdCompact), Ord(THbTheme.CurrentDensity));

  THbTheme.RegisterThemeFromJson(COZY_JSON);
  Assert.IsTrue(THbTheme.GetTheme('cozy-theme-test', Def));
  Assert.AreEqual(Ord(hdComfortable), Ord(Def.Meta.DefaultDensity));

  THbTheme.ApplyTheme('cozy-theme-test');
  Assert.AreEqual(Ord(hdComfortable), Ord(THbTheme.CurrentDensity));

  // Clean up
  THbTheme.UnregisterTheme('compact-theme-test');
  THbTheme.UnregisterTheme('cozy-theme-test');
  THbTheme.ApplyTheme('huanjin-gold', hdComfortable);
end;

procedure TTestHbTheme.Test_DPI_Scaling_Calculations;
var
  Tokens, Scaled: THbTokens;
begin
  Tokens := THbTokens.DefaultWarmGold;
  Scaled := Tokens.ScaleForDPI(192); // 200% scaling

  Assert.AreEqual(24.0, Scaled.RadiusM, 0.001); // 12.0 * 2
  Assert.AreEqual(28.0, Scaled.SizeM, 0.001);   // 14.0 * 2
  Assert.AreEqual(28.0, Scaled.SpaceM, 0.001);  // 14.0 * 2
end;

procedure TTestHbTheme.Test_WCAG_AA_Contrast_All_BuiltInThemes;
var
  Themes: TArray<THbThemeMetadata>;
  Meta: THbThemeMetadata;
  Def: THbThemeDefinition;
  Reason: string;
begin
  Themes := THbTheme.GetAvailableThemes;
  for Meta in Themes do
  begin
    Assert.IsTrue(THbTheme.GetTheme(Meta.Id, Def));
    var Valid := Def.Tokens.ValidateWcagAA(Reason);
    Assert.IsTrue(Valid, Format('Theme "%s" failed WCAG AA: %s', [Meta.Id, Reason]));
    Assert.IsTrue(
      Def.Tokens.CalculateContrastRatio(Def.Tokens.InkMuted, Def.Tokens.SurfaceAlt) >= 4.5,
      Format('Theme "%s" InkMuted on SurfaceAlt must be >= 4.5:1', [Meta.Id]));
  end;
end;

procedure TTestHbTheme.Test_WCAG_AA_Counterexample_IOSMutedGray8E8E93_Fails;
const
  BAD_CONTRAST_JSON =
    '{' +
    '  "id": "bad-ios-muted-8e8e93",' +
    '  "name": "iOS 灰度反例",' +
    '  "inherits": "ios-light",' +
    '  "surface": { "surface": "#FFFFFF" },' +
    '  "ink": { "ink": "#1C1C1E", "inkMuted": "#8E8E93" }' +
    '}';
var
  Id: string;
  Def: THbThemeDefinition;
  Reason: string;
begin
  Id := THbTheme.RegisterThemeFromJson(BAD_CONTRAST_JSON);
  try
    Assert.IsTrue(THbTheme.GetTheme(Id, Def));
    Assert.IsFalse(Def.Tokens.ValidateWcagAA(Reason),
      '#8E8E93 on #FFFFFF (~3.26:1) must be rejected by ValidateWcagAA');
    Assert.IsTrue(Pos('InkMuted', Reason) > 0, 'Failure reason must cite InkMuted: ' + Reason);
  finally
    THbTheme.UnregisterTheme(Id);
  end;
end;

procedure TTestHbTheme.Test_Custom_Theme_Registration_And_Inherits;
const
  CUSTOM_JSON =
    '{' +
    '  "id": "custom-brand",' +
    '  "name": "自定义企业色",' +
    '  "inherits": "huanjin-gold",' +
    '  "brand": {' +
    '    "primary": "#0284C7",' +
    '    "onPrimary": "#FFFFFF"' +
    '  }' +
    '}';
var
  Id: string;
  Def: THbThemeDefinition;
begin
  Id := THbTheme.RegisterThemeFromJson(CUSTOM_JSON);
  try
    Assert.AreEqual('custom-brand', Id);

    Assert.IsTrue(THbTheme.GetTheme('custom-brand', Def));
    Assert.AreEqual(TAlphaColor($FF0284C7), Def.Tokens.Primary);
    Assert.AreEqual(TAlphaColor($FFFFFFFF), Def.Tokens.OnPrimary);
    // Inherited from huanjin-gold
    Assert.AreEqual(TAlphaColor($FFFFFDF8), Def.Tokens.Surface);
  finally
    THbTheme.UnregisterTheme('custom-brand');
  end;
end;

procedure TTestHbTheme.OnThemeChanged(Sender: TObject);
begin
  FCalled := True;
end;

procedure TTestHbTheme.Test_Theme_Change_Broadcast_Listener;
begin
  FCalled := False;
  THbTheme.AddListener(OnThemeChanged);
  try
    THbTheme.ApplyTheme('deeparw-indigo');
    Assert.IsTrue(FCalled, 'Listener should have been invoked on theme change');
    Assert.AreEqual('deeparw-indigo', THbTheme.CurrentId);
  finally
    THbTheme.RemoveListener(OnThemeChanged);
  end;
end;

procedure TTestHbTheme.Test_Soft_Surface_Contrast_All_BuiltInThemes;
var
  Themes: TArray<THbThemeMetadata>;
  Meta: THbThemeMetadata;
  Def: THbThemeDefinition;
  BtnSoft, BtnRec: THbResolvedButtonStyle;
  Bdg: THbResolvedBadgeStyle;
  Tone: THbBadgeTone;
  Ratio: Double;
begin
  Themes := THbTheme.GetAvailableThemes;
  for Meta in Themes do
  begin
    Assert.IsTrue(THbTheme.GetTheme(Meta.Id, Def));

    BtnSoft := THbStyleResolver.ResolveButton(Def.Tokens, hbkSoft, hbsNormal, 0.0, Def.Tokens.Surface);
    Ratio := CalculateContrastRatio(BtnSoft.TextColor, BtnSoft.BgColor);
    Assert.IsTrue(Ratio >= 4.5,
      Format('Theme "%s" Soft Button contrast %.2f:1 must be >= 4.5:1', [Meta.Id, Ratio]));

    BtnRec := THbStyleResolver.ResolveButton(Def.Tokens, hbkRecommended, hbsNormal, 0.0, Def.Tokens.Surface);
    Ratio := CalculateContrastRatio(BtnRec.TextColor, BtnRec.BgColor);
    Assert.IsTrue(Ratio >= 4.5,
      Format('Theme "%s" Recommended Button contrast %.2f:1 must be >= 4.5:1', [Meta.Id, Ratio]));

    for Tone := Low(THbBadgeTone) to High(THbBadgeTone) do
    begin
      Bdg := THbStyleResolver.ResolveBadge(Def.Tokens, Tone);
      Ratio := CalculateContrastRatio(Bdg.TextColor, Bdg.BgColor);
      Assert.IsTrue(Ratio >= 4.5,
        Format('Theme "%s" Badge tone %d contrast %.2f:1 must be >= 4.5:1', [Meta.Id, Ord(Tone), Ratio]));
    end;
  end;
end;

procedure TTestHbTheme.Test_ApplyTheme_UnregisteredId_LogsWarningAndKeepsCurrent;
var
  PrevId: string;
begin
  THbTheme.ApplyTheme('ios-light', hdComfortable);
  PrevId := THbTheme.CurrentId;
  THbTheme.ApplyTheme('nonexistent-legacy-theme-id', hdComfortable);
  Assert.AreEqual(PrevId, THbTheme.CurrentId, 'Unregistered theme id must preserve active theme');
  Assert.IsTrue(Pos('nonexistent-legacy-theme-id', THbTheme.LastWarning) > 0,
    'Unregistered theme id must populate THbTheme.LastWarning diagnostic');
end;

initialization
  TDUnitX.RegisterTestFixture(TTestHbTheme);

end.
