{ ============================================================================
  DeepBase.HB.Theme.Types - Framework-Agnostic HB Design Token Types & Color Math

  Description: Pure RTL token structures, WCAG 2.1 AA validation, contrast
               blending, and system font probing shared across HB theme modules.
  ============================================================================ }

unit DeepBase.HB.Theme.Types;

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  System.SysUtils,
  System.Classes,
  System.UITypes,
  System.Math,
  System.SyncObjs,
  System.Messaging;

type
  THbDensity = (hdComfortable, hdCompact);
  THbGranularity = (gCoarsest, gCoarse, gMedium, gFine, gFiner, gFinest);
  THbEaseMode = (emLinear, emEaseIn, emEaseOut, emEaseInOut);

  /// <summary>
  /// Semantic badge tones.
  /// </summary>
  THbBadgeTone = (btNeutral, btBrand, btSuccess, btWarning, btDanger, btChange, btNotice, btUnresolved);

  /// <summary>
  /// Pure UI-shell morph modes moved here from MorphShell.Types so pure RTL
  /// units (Reconcile, ICS.Contracts) never transitively depend on DB/Config.
  /// </summary>
  THbMorphMode = (
    mmHorizontalBar,
    mmVerticalBar,
    mmCompactBar,
    mmCapsule
  );

  /// <summary>
  /// Ambient companion shell signal states.
  /// </summary>
  THbMorphSignalState = (
    msCalm,
    msActiveTimer,
    msGentleHint,
    msAlert,
    msSuccess
  );

  /// <summary>
  /// Surface provider interface for container controls (cards, panels, dialogs)
  /// providing background token resolution to child controls.
  /// </summary>
  IHbSurfaceProvider = interface
    ['{69611684-5658-4FE2-895C-6EF54C532001}']
    function GetSurfaceColor: TAlphaColor;
  end;

  /// <summary>
  /// Optional settings bridge interface passed via THbTheme.AttachSettings to
  /// persist and restore user-selected theme identifiers across app launches.
  /// </summary>
  IHbThemeSettingsBridge = interface
    ['{69611684-5658-4FE2-895C-6EF54C532002}']
    function LoadThemeId: string;
    procedure SaveThemeId(const AThemeId: string);
  end;

  /// <summary>
  /// Comprehensive Design Tokens structure for HB Visual Infrastructure.
  /// All dimensions in DIP (96 DPI base), all colors in TAlphaColor (ARGB).
  /// </summary>
  THbTokens = record
    // Surface Group
    Surface: TAlphaColor;
    SurfaceAlt: TAlphaColor;
    Border: TAlphaColor;
    Soft: TAlphaColor;
    Sunken: TAlphaColor;
    Elevation1: TAlphaColor;
    Elevation2: TAlphaColor;
    Elevation3: TAlphaColor;
    SurfaceQuiet: TAlphaColor;

    // Choice Group
    ChoiceOption: TAlphaColor;
    ChoiceRegenerate: TAlphaColor;
    ChoiceInput: TAlphaColor;
    ChoiceBack: TAlphaColor;
    ChoiceRecommended: TAlphaColor;

    // Ink (Typography color) Group
    Ink: TAlphaColor;
    InkMuted: TAlphaColor;
    FontScale: Single;

    // Brand Group
    Primary: TAlphaColor;
    PrimaryHover: TAlphaColor;
    PrimaryPressed: TAlphaColor;
    OnPrimary: TAlphaColor;
    HeroGradFrom: TAlphaColor;
    HeroGradTo: TAlphaColor;
    FocusRing: TAlphaColor;

    // Status Group
    Success: TAlphaColor;
    SuccessSoft: TAlphaColor;
    Warning: TAlphaColor;
    WarningSoft: TAlphaColor;
    Danger: TAlphaColor;
    DangerSoft: TAlphaColor;
    Info: TAlphaColor;
    InfoSoft: TAlphaColor;
    Change: TAlphaColor;
    ChangeSoft: TAlphaColor;
    Notice: TAlphaColor;
    NoticeSoft: TAlphaColor;
    Unresolved: TAlphaColor;
    UnresolvedSoft: TAlphaColor;

    // Shape Group
    RadiusS: Single;
    RadiusM: Single;
    RadiusL: Single;
    PillRatio: Single;
    BorderWidth: Single;

    // Typography Group
    FontFamily: string;
    SizeXS: Single;
    SizeS: Single;
    SizeM: Single;
    SizeL: Single;
    SizeXL: Single;
    SizeXXL: Single;
    WeightBold: Integer;

    // Space Group
    SpaceXS: Single;
    SpaceS: Single;
    SpaceM: Single;
    SpaceL: Single;
    SpaceXL: Single;

    // Motion Group
    DurFast: Integer; // ms
    DurNorm: Integer; // ms
    DurSlow: Integer; // ms
    EaseMode: THbEaseMode;

    // Level / Depth Group (L0..L5)
    Level0: TAlphaColor;
    Level1: TAlphaColor;
    Level2: TAlphaColor;
    Level3: TAlphaColor;
    Level4: TAlphaColor;
    Level5: TAlphaColor;

    // Density Group
    RowHeightScale: Single;
    SpaceScale: Single;
    PadScale: Single;
    ControlHeightScale: Single;

    class function DefaultWarmGold: THbTokens; static;
    class function DefaultIOSLight: THbTokens; static;
    function ScaleForDPI(APPI: Integer): THbTokens;
    function CalculateContrastRatio(AColor1, AColor2: TAlphaColor): Double;
    function ValidateWcagAA(out AReason: string): Boolean;
    function GetLevelColor(ADepth: Integer): TAlphaColor;
  end;

  THbThemeMetadata = record
    Id: string;
    Name: string;
    NameEn: string;
    Description: string;
    InheritsId: string;
    IsDark: Boolean;
    DefaultDensity: THbDensity;
  end;

  THbThemeDefinition = record
    Meta: THbThemeMetadata;
    RawJson: string;
    Tokens: THbTokens;
  end;

  THbThemeChangeEvent = procedure(Sender: TObject; const AThemeId: string; ADensity: THbDensity) of object;

  /// <summary>
  /// Cross-framework RTL Message broadcast on theme or density changes.
  /// </summary>
  THbThemeChangedMessage = class(TMessage<string>)
  private
    FThemeId: string;
    FDensity: THbDensity;
  public
    constructor Create(const AThemeId: string; ADensity: THbDensity);
    property ThemeId: string read FThemeId;
    property Density: THbDensity read FDensity;
  end;

  /// <summary>
  /// Cross-framework RTL Message broadcast on information granularity changes.
  /// </summary>
  THbGranularityChangedMessage = class(TMessage<THbGranularity>)
  private
    FGranularity: THbGranularity;
  public
    constructor Create(AGranularity: THbGranularity);
    property Granularity: THbGranularity read FGranularity;
  end;

  THbOverrideHook = reference to procedure(const AThemeId: string; var ATokens: THbTokens);
  THbWindowRefreshHook = procedure;
  /// <summary>
  /// 系统外观覆盖钩子。与 THbOverrideHook 分开占位：业务侧的按主题覆盖由
  /// RegisterOverride/RegisterOverrideHook 承担，操作系统强制的外观（当前即系统高对比）
  /// 由 RegisterSystemAppearanceHook 的唯一占位者承担，两者互不覆盖。
  /// 钩子在令牌解析末端执行，因此系统外观永远压过用户主题与业务覆盖。
  /// </summary>
  THbSystemAppearanceHook = reference to procedure(var ATokens: THbTokens);
  /// <summary>
  /// 主题系统首次被使用时触发一次的钩子。平台层用它把"需要随主题生命周期的协调器"
  /// 挂到主题首次取用上，避免在单元 initialization 里启动而拖慢进程启动并干扰
  /// 随后的计时类验收。用 reference to 以便注册点可以直接写匿名过程。
  /// </summary>
  THbFirstUseHook = reference to procedure;

const
  HB_DEFAULT_THEME_ID = 'ios-light';
  HB_DEFAULT_FONT_FAMILY = 'Microsoft YaHei UI';
  HB_FONT_FALLBACK_CANDIDATES: array[0..2] of string = (
    'Microsoft YaHei UI',
    'Microsoft YaHei',
    'Segoe UI'
  );

type
  THbFontProbeFunc = reference to function(const AFontName: string): Boolean;

function HbSystemFontExists(const AFontName: string): Boolean;
function HbResolveFontFamily(const ACandidates: array of string; AProbeFunc: THbFontProbeFunc = nil): string;
function HbGetDefaultFontFamily: string;
procedure HbResetDefaultFontCache;

function CalculateContrastRatio(AColor1, AColor2: TAlphaColor): Double;
function RelativeLuminance(AColor: TAlphaColor): Double;
function GetHbSeedColor(const ASeed: string; const ATokens: THbTokens): TAlphaColor;
function BlendAlphaColor(AColor1, AColor2: TAlphaColor; ARatio: Single): TAlphaColor;
// HB 面统一的透明度覆盖：AAlphaOverride=0 表示沿用原色 alpha（调用面大量依赖此语义）
function HbColorWithAlpha(AColor: TAlphaColor; AAlphaOverride: Byte = 0): TAlphaColor;
// 在保留前景色相的同时，按背景与回退墨色保证 WCAG 对比度（默认正文 >= 4.5:1）
function HbEnsureContrastColor(AForeground, ABackground, AFallbackInk: TAlphaColor;
  AMinRatio: Double = 4.5): TAlphaColor;

implementation

{$IFDEF MSWINDOWS}
uses
  Winapi.Windows;
{$ENDIF}

var
  GFontCacheLock: TCriticalSection = nil;
  GCachedDefaultFontFamily: string = '';

{ THbThemeChangedMessage }

constructor THbThemeChangedMessage.Create(const AThemeId: string; ADensity: THbDensity);
begin
  inherited Create(AThemeId);
  FThemeId := AThemeId;
  FDensity := ADensity;
end;

{ THbGranularityChangedMessage }

constructor THbGranularityChangedMessage.Create(AGranularity: THbGranularity);
begin
  inherited Create(AGranularity);
  FGranularity := AGranularity;
end;

{ Font Probing & Caching }

{$IFDEF MSWINDOWS}
function EnumFontFamExProc(var lpelfe: ENUMLOGFONTEXW; var lpntme: NEWTEXTMETRICEXW;
  FontType: DWORD; lParam: LPARAM): Integer; stdcall;
begin
  PBoolean(lParam)^ := True;
  Result := 0; // stop enumeration on first match
end;

function HbSystemFontExists(const AFontName: string): Boolean;
var
  DC: HDC;
  LFont: TLogFontW;
  Found: Boolean;
begin
  Found := False;
  if AFontName = '' then
    Exit(False);
  DC := GetDC(0);
  if DC <> 0 then
  begin
    try
      FillChar(LFont, SizeOf(LFont), 0);
      LFont.lfCharSet := DEFAULT_CHARSET;
      if Length(AFontName) < LF_FACESIZE then
        Move(PChar(AFontName)^, LFont.lfFaceName[0], Length(AFontName) * SizeOf(Char))
      else
        Move(PChar(AFontName)^, LFont.lfFaceName[0], (LF_FACESIZE - 1) * SizeOf(Char));
      EnumFontFamiliesExW(DC, LFont, @EnumFontFamExProc, LPARAM(@Found), 0);
    finally
      ReleaseDC(0, DC);
    end;
  end;
  Result := Found;
end;
{$ELSE}
function HbSystemFontExists(const AFontName: string): Boolean;
begin
  Result := True;
end;
{$ENDIF}

function HbResolveFontFamily(const ACandidates: array of string; AProbeFunc: THbFontProbeFunc): string;
var
  Candidate: string;
begin
  for Candidate in ACandidates do
  begin
    if Assigned(AProbeFunc) then
    begin
      if AProbeFunc(Candidate) then
        Exit(Candidate);
    end
    else
    begin
      if HbSystemFontExists(Candidate) then
        Exit(Candidate);
    end;
  end;
  if Length(ACandidates) > 0 then
    Result := ACandidates[High(ACandidates)]
  else
    Result := HB_DEFAULT_FONT_FAMILY;
end;

function HbGetDefaultFontFamily: string;
begin
  GFontCacheLock.Enter;
  try
    if GCachedDefaultFontFamily = '' then
      GCachedDefaultFontFamily := HbResolveFontFamily(HB_FONT_FALLBACK_CANDIDATES);
    Result := GCachedDefaultFontFamily;
  finally
    GFontCacheLock.Leave;
  end;
end;

procedure HbResetDefaultFontCache;
begin
  GFontCacheLock.Enter;
  try
    GCachedDefaultFontFamily := '';
  finally
    GFontCacheLock.Leave;
  end;
end;

{ Color & Luminance Helpers }

function RelativeLuminance(AColor: TAlphaColor): Double;
  function ComponentToLinear(C: Byte): Double;
  var
    V: Double;
  begin
    V := C / 255.0;
    if V <= 0.03928 then
      Result := V / 12.92
    else
      Result := Power(Double((V + 0.055) / 1.055), Double(2.4));
  end;
var
  R, G, B: Double;
begin
  R := ComponentToLinear(Byte((AColor shr 16) and $FF));
  G := ComponentToLinear(Byte((AColor shr 8) and $FF));
  B := ComponentToLinear(Byte(AColor and $FF));
  Result := 0.2126 * R + 0.7152 * G + 0.0722 * B;
end;

function CalculateContrastRatio(AColor1, AColor2: TAlphaColor): Double;
var
  L1, L2, Tmp: Double;
begin
  L1 := RelativeLuminance(AColor1);
  L2 := RelativeLuminance(AColor2);
  if L1 < L2 then
  begin
    Tmp := L1;
    L1 := L2;
    L2 := Tmp;
  end;
  Result := (L1 + 0.05) / (L2 + 0.05);
end;

{ THbTokens }

class function THbTokens.DefaultWarmGold: THbTokens;
begin
  FillChar(Result, SizeOf(Result), 0);

  // Surface Group (Warm Gold Light)
  Result.Surface      := $FFFFFDF8;
  Result.SurfaceAlt   := $FFFFF6E6;
  Result.Border       := $FFEBDFC8;
  Result.Soft         := $FFFDF0DA;
  Result.Sunken       := $FFF5EFE6;
  Result.Elevation1   := $1A000000;
  Result.Elevation2   := $26000000;
  Result.Elevation3   := $33000000;
  Result.SurfaceQuiet := $FFF8FAF9;

  // Choice Group
  Result.ChoiceOption      := $FFFFF6E6; // SurfaceAlt
  Result.ChoiceRegenerate  := $FF6366F1; // Indigo / Purple
  Result.ChoiceInput       := $FF0284C7; // Sky / Blue
  Result.ChoiceBack        := $FF78716C; // Stone / Muted
  Result.ChoiceRecommended := $FFD97706; // Amber 600 (Primary)

  // Ink Group
  Result.Ink        := $FF292524;
  Result.InkMuted   := $FF8A8175;
  Result.FontScale  := 1.0;

  // Brand Group
  Result.Primary        := $FFD97706; // Amber 600
  Result.PrimaryHover   := $FFB45309;
  Result.PrimaryPressed := $FF92400E;
  Result.OnPrimary      := $FFFFFFFF;
  Result.HeroGradFrom   := $FF78350F;
  Result.HeroGradTo     := $FFF59E0B;
  Result.FocusRing      := $FF92400E;

  // Status Group
  Result.Success        := $FF059669;
  Result.SuccessSoft    := $FFECFDF5;
  Result.Warning        := $FFD97706;
  Result.WarningSoft    := $FFFEF9C3;
  Result.Danger         := $FFDC2626;
  Result.DangerSoft     := $FFFEF2F2;
  Result.Info           := $FF0284C7;
  Result.InfoSoft       := $FFF0F9FF;
  Result.Change         := $FF0F766E; // Teal 700 (Neutral Diff)
  Result.ChangeSoft     := $FFF0FDFA; // Teal 50
  Result.Notice         := $FF4F46E5; // Indigo 600 (Suggested Review)
  Result.NoticeSoft     := $FFEEF2FF; // Indigo 50
  Result.Unresolved     := $FFD97706; // Amber 600 (Pending / On Hold)
  Result.UnresolvedSoft := $FFFEF9C3; // Amber 100

  // Shape Group
  Result.RadiusS     := 6.0;
  Result.RadiusM     := 12.0;
  Result.RadiusL     := 20.0;
  Result.PillRatio   := 0.5;
  Result.BorderWidth := 1.0;

  // Typography Group
  Result.FontFamily := HbGetDefaultFontFamily;
  Result.SizeXS     := 11.0;
  Result.SizeS      := 12.5;
  Result.SizeM      := 14.0;
  Result.SizeL      := 17.0;
  Result.SizeXL     := 22.0;
  Result.SizeXXL    := 34.0;
  Result.WeightBold := 700;

  // Space Group
  Result.SpaceXS := 4.0;
  Result.SpaceS  := 8.0;
  Result.SpaceM  := 14.0;
  Result.SpaceL  := 22.0;
  Result.SpaceXL := 32.0;

  // Motion Group
  Result.DurFast  := 120;
  Result.DurNorm  := 200;
  Result.DurSlow  := 350;
  Result.EaseMode := emEaseOut;

  // Level / Depth Group (L0..L5 semantic colors)
  Result.Level0 := $FFD97706; // L0 Top Root: Warm Gold / Primary
  Result.Level1 := $FF4F46E5; // L1 First Child: Indigo / Blue
  Result.Level2 := $FF0D9488; // L2 Second Child: Teal / Cyan
  Result.Level3 := $FFEA580C; // L3 Third Child: Amber / Orange
  Result.Level4 := $FF9333EA; // L4 Fourth Child: Purple / Violet
  Result.Level5 := $FF64748B; // L5 Deep Leaf: Slate / Muted

  // Density Group
  Result.RowHeightScale := 1.0;
  Result.SpaceScale := 1.0;
  Result.PadScale := 1.0;
  Result.ControlHeightScale := 1.0;
end;

class function THbTokens.DefaultIOSLight: THbTokens;
begin
  Result := Default(THbTokens);

  // Surface Group (WO-20261205-015 P0-1 Apple HIG iOS Light Mode)
  Result.Surface      := $FFFFFFFF;
  Result.SurfaceAlt   := $FFF2F2F7;
  Result.Border       := $FFD1D1D6;
  Result.Soft         := $FFE5E5EA;
  Result.Sunken       := $FFEBEBF0;
  Result.Elevation1   := $14000000;
  Result.Elevation2   := $1F000000;
  Result.Elevation3   := $2E000000;
  Result.SurfaceQuiet := $FFFFFFFF;

  // Choice Group (沿用现有 10 套缺省派生基准)
  Result.ChoiceOption      := $FFF2F2F7;
  Result.ChoiceRegenerate  := $FF6366F1;
  Result.ChoiceInput       := $FF0284C7;
  Result.ChoiceBack        := $FF78716C;
  Result.ChoiceRecommended := $FF007AFF;

  // Ink Group
  Result.Ink        := $FF1C1C1E;
  Result.InkMuted   := $FF6C6C70;
  Result.FontScale  := 1.0;

  // Brand Group
  Result.Primary        := $FF007AFF;
  Result.PrimaryHover   := $FF0066D6;
  Result.PrimaryPressed := $FF0055B3;
  Result.OnPrimary      := $FFFFFFFF;
  Result.HeroGradFrom   := $FF5856D6;
  Result.HeroGradTo     := $FF007AFF;
  Result.FocusRing      := $FF007AFF;

  // Status Group
  Result.Success        := $FF34C759;
  Result.SuccessSoft    := $FFE8F9ED;
  Result.Warning        := $FFFF9500;
  Result.WarningSoft    := $FFFFF3E0;
  Result.Danger         := $FFFF3B30;
  Result.DangerSoft     := $FFFFEBEA;
  Result.Info           := $FF007AFF;
  Result.InfoSoft       := $FFE5F1FF;
  Result.Change         := $FF0F766E;
  Result.ChangeSoft     := $FFF0FDFA;
  Result.Notice         := $FF4F46E5;
  Result.NoticeSoft     := $FFEEF2FF;
  Result.Unresolved     := $FFD97706;
  Result.UnresolvedSoft := $FFFEF9C3;

  // Shape Group
  Result.RadiusS     := 8.0;
  Result.RadiusM     := 12.0;
  Result.RadiusL     := 20.0;
  Result.PillRatio   := 0.5;
  Result.BorderWidth := 1.0;

  // Typography Group
  Result.FontFamily := HbResolveFontFamily([
    'Segoe UI Variable Text',
    HB_DEFAULT_FONT_FAMILY,
    'Microsoft YaHei',
    'Segoe UI'
  ]);
  Result.SizeXS     := 11.0;
  Result.SizeS      := 12.0;
  Result.SizeM      := 13.0;
  Result.SizeL      := 17.0;
  Result.SizeXL     := 22.0;
  Result.SizeXXL    := 34.0;
  Result.WeightBold := 700;

  // Space Group (沿用现有 10 套基准)
  Result.SpaceXS := 4.0;
  Result.SpaceS  := 8.0;
  Result.SpaceM  := 14.0;
  Result.SpaceL  := 22.0;
  Result.SpaceXL := 32.0;

  // Motion Group
  Result.DurFast  := 120;
  Result.DurNorm  := 200;
  Result.DurSlow  := 320;
  Result.EaseMode := emEaseOut;

  // Level / Depth Group (沿用现有 10 套基准)
  Result.Level0 := $FFD97706;
  Result.Level1 := $FF4F46E5;
  Result.Level2 := $FF0D9488;
  Result.Level3 := $FFEA580C;
  Result.Level4 := $FF9333EA;
  Result.Level5 := $FF64748B;

  // Density Group
  Result.RowHeightScale := 1.0;
  Result.SpaceScale := 1.0;
  Result.PadScale := 1.0;
  Result.ControlHeightScale := 1.0;
end;

function THbTokens.GetLevelColor(ADepth: Integer): TAlphaColor;
begin
  case ADepth of
    0: Result := Level0;
    1: Result := Level1;
    2: Result := Level2;
    3: Result := Level3;
    4: Result := Level4;
  else
    Result := Level5;
  end;
  if Result = 0 then
    Result := Primary;
end;

function THbTokens.CalculateContrastRatio(AColor1, AColor2: TAlphaColor): Double;
begin
  Result := DeepBase.HB.Theme.Types.CalculateContrastRatio(AColor1, AColor2);
end;

function THbTokens.ValidateWcagAA(out AReason: string): Boolean;
begin
  Result := True;
  AReason := '';

  // 1. Text on Surface (WCAG 2.1 AA Body Text >= 4.5:1)
  var RatioInkSur := CalculateContrastRatio(Ink, Surface);
  if RatioInkSur < 4.5 then
  begin
    AReason := Format('Ink on Surface contrast ratio (%.2f:1) is below WCAG AA 4.5:1', [RatioInkSur]);
    Exit(False);
  end;

  // 2. Muted Text on Surface (WCAG 2.1 AA Body/Secondary Text >= 4.5:1)
  var RatioMutedSur := CalculateContrastRatio(InkMuted, Surface);
  if RatioMutedSur < 4.5 then
  begin
    AReason := Format('InkMuted on Surface contrast ratio (%.2f:1) is below WCAG AA 4.5:1', [RatioMutedSur]);
    Exit(False);
  end;

  // 3. OnPrimary on Primary (WCAG 2.1 AA UI Component / Bold Button Text >= 3.0:1)
  var RatioOnPri := CalculateContrastRatio(OnPrimary, Primary);
  if RatioOnPri < 3.0 then
  begin
    AReason := Format('OnPrimary on Primary contrast ratio (%.2f:1) is below WCAG AA 3.0:1', [RatioOnPri]);
    Exit(False);
  end;
end;

function THbTokens.ScaleForDPI(APPI: Integer): THbTokens;
var
  DpiScale: Single;
begin
  Result := Self;
  if APPI <= 0 then
    APPI := 96;
  DpiScale := APPI / 96.0;

  // Scale Dimensions
  Result.RadiusS := RadiusS * DpiScale;
  Result.RadiusM := RadiusM * DpiScale;
  Result.RadiusL := RadiusL * DpiScale;
  Result.BorderWidth := Max(1.0, BorderWidth * DpiScale);

  Result.SizeXS  := SizeXS * DpiScale;
  Result.SizeS   := SizeS * DpiScale;
  Result.SizeM   := SizeM * DpiScale;
  Result.SizeL   := SizeL * DpiScale;
  Result.SizeXL  := SizeXL * DpiScale;
  Result.SizeXXL := SizeXXL * DpiScale;

  Result.SpaceXS := SpaceXS * DpiScale;
  Result.SpaceS  := SpaceS * DpiScale;
  Result.SpaceM  := SpaceM * DpiScale;
  Result.SpaceL  := SpaceL * DpiScale;
  Result.SpaceXL := SpaceXL * DpiScale;
end;

function GetHbSeedColor(const ASeed: string; const ATokens: THbTokens): TAlphaColor;
var
  Hash: Cardinal;
  C: Char;
const
  SeedPalettes: array[0..11] of TAlphaColor = (
    $FFE0F2FE, // Sky Soft
    $FFDCFCE7, // Green Soft
    $FFFEF3C7, // Amber Soft
    $FFFEE2E2, // Rose Soft
    $FFF3E8FF, // Purple Soft
    $FFEDE9FE, // Violet Soft
    $FFCCFBF1, // Teal Soft
    $FFFFEDD5, // Orange Soft
    $FFE0E7FF, // Indigo Soft
    $FFFCE7F3, // Pink Soft
    $FFD1FAE5, // Emerald Soft
    $FFE2E8F0  // Slate Soft
  );
begin
  if ASeed = '' then
    Exit(ATokens.Soft);
  Hash := 5381;
  for C in ASeed do
    Hash := ((Hash shl 5) + Hash) + Ord(C);
  Result := SeedPalettes[Hash mod 12];
end;

function BlendAlphaColor(AColor1, AColor2: TAlphaColor; ARatio: Single): TAlphaColor;
var
  A1, R1, G1, B1, A2, R2, G2, B2: Byte;
  A, R, G, B: Byte;
  ClampedRatio: Single;
begin
  ClampedRatio := EnsureRange(ARatio, 0.0, 1.0);
  A1 := TAlphaColorRec(AColor1).A;
  R1 := TAlphaColorRec(AColor1).R;
  G1 := TAlphaColorRec(AColor1).G;
  B1 := TAlphaColorRec(AColor1).B;

  A2 := TAlphaColorRec(AColor2).A;
  R2 := TAlphaColorRec(AColor2).R;
  G2 := TAlphaColorRec(AColor2).G;
  B2 := TAlphaColorRec(AColor2).B;

  A := Round(A1 + (A2 - A1) * ClampedRatio);
  R := Round(R1 + (R2 - R1) * ClampedRatio);
  G := Round(G1 + (G2 - G1) * ClampedRatio);
  B := Round(B1 + (B2 - B1) * ClampedRatio);

  Result := (TAlphaColor(A) shl 24) or (TAlphaColor(R) shl 16) or (TAlphaColor(G) shl 8) or TAlphaColor(B);
end;

function HbColorWithAlpha(AColor: TAlphaColor; AAlphaOverride: Byte): TAlphaColor;
var
  R, G, B: Byte;
begin
  R := TAlphaColorRec(AColor).R;
  G := TAlphaColorRec(AColor).G;
  B := TAlphaColorRec(AColor).B;
  if AAlphaOverride = 0 then
    Result := (TAlphaColor(TAlphaColorRec(AColor).A) shl 24) or
      (TAlphaColor(R) shl 16) or (TAlphaColor(G) shl 8) or TAlphaColor(B)
  else
    Result := (TAlphaColor(AAlphaOverride) shl 24) or
      (TAlphaColor(R) shl 16) or (TAlphaColor(G) shl 8) or TAlphaColor(B);
end;

function HbEnsureContrastColor(AForeground, ABackground, AFallbackInk: TAlphaColor;
  AMinRatio: Double): TAlphaColor;
var
  Target, Candidate: TAlphaColor;
  LowR, HighR, MidR: Single;
  I: Integer;
begin
  if CalculateContrastRatio(AForeground, ABackground) >= AMinRatio then
    Exit(AForeground);

  Target := AFallbackInk;
  if CalculateContrastRatio(Target, ABackground) < AMinRatio then
  begin
    if CalculateContrastRatio(TAlphaColor($FFFFFFFF), ABackground) >=
       CalculateContrastRatio(TAlphaColor($FF000000), ABackground) then
      Target := TAlphaColor($FFFFFFFF)
    else
      Target := TAlphaColor($FF000000);
  end;

  if CalculateContrastRatio(Target, ABackground) < AMinRatio then
    Exit(Target);

  LowR := 0.0;
  HighR := 1.0;
  Result := Target;
  for I := 0 to 15 do
  begin
    MidR := (LowR + HighR) * 0.5;
    Candidate := BlendAlphaColor(AForeground, Target, MidR);
    if CalculateContrastRatio(Candidate, ABackground) >= AMinRatio then
    begin
      Result := Candidate;
      HighR := MidR;
    end
    else
      LowR := MidR;
  end;
  // Preserve source alpha if non-zero
  if TAlphaColorRec(AForeground).A <> 0 then
    Result := HbColorWithAlpha(Result, TAlphaColorRec(AForeground).A);
end;

initialization
  GFontCacheLock := TCriticalSection.Create;

finalization
  GFontCacheLock.Free;
  GFontCacheLock := nil;

end.
