{ ============================================================================
  DeepBase.HB.Core - Framework-Agnostic HB Design Tokens & Theme Engine Core

  Version: 1.0 (Delphi 13.1 on Win64 / Cross-Platform RTL)
  Description: Framework-agnostic Design Token theme system for HB Visual
               Infrastructure. Shared across VCL and FMX without any UI
               framework dependencies.
               Supports 3-axis matrix (Hue x Lightness x Density), WCAG 2.1 AA
               contrast validator, JSON diff inheritance (inherits), and
               dual-track event broadcasting (callbacks + TMessageManager).
  ============================================================================ }

unit DeepBase.HB.Core;

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  System.SysUtils,
  System.Classes,
  System.UITypes,
  System.Math,
  System.JSON,
  System.Generics.Collections,
  System.Generics.Defaults,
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

  /// <summary>
  /// Singleton Theme Engine for HB Visual Infrastructure (Shared Core).
  /// </summary>
  THbTheme = class
  private type
    /// <summary>A2-10: TNotifyEvent 判等必须同时比对 TMethod 的 Code（方法地址）
    /// 与 Data（实例 Self）。默认 comparer 只看 Code，多实例注册同名方法时
    /// 第二个实例会被误判「已存在」，Remove 也会摘错实例。</summary>
    TListenerComparer = class(TComparer<TNotifyEvent>)
    public
      function Compare(const Left, Right: TNotifyEvent): Integer; override;
    end;
    TListenerEqualityComparer = class(TEqualityComparer<TNotifyEvent>)
    public
      function Equals(const Left, Right: TNotifyEvent): Boolean; override;
      function GetHashCode(const Value: TNotifyEvent): Integer; override;
    end;

    class var FLock: TCriticalSection;
    class var FRegistry: TDictionary<string, THbThemeDefinition>;
    class var FCurrentThemeId: string;
    class var FCurrentDensity: THbDensity;
    class var FGranularity: THbGranularity;
    class var FListeners: TList<TNotifyEvent>;
    class var FListenerSet: TDictionary<TNotifyEvent, Boolean>;
    class var FSettingsBridge: TObject;
    class var FSettingsBridgeIntf: IHbThemeSettingsBridge;
    class var FCachedDefaultFontFamily: string;
    /// 令牌代次：任何会影响已缓存 GDI/画刷/字体令牌的变更都会递增它。
    /// 缓存方以 (TokenRevision, PPI) 为键，而不是挑几个颜色字段做特例比较。
    class var FTokenRevision: Int64;
    class var FCachedTokens: THbTokens;
    class var FCachedTokensRevision: Int64;
    class var FCachedIsDarkSurface: Boolean;

    class var FOverrides: TDictionary<string, THbTokens>;
    class var FOverrideHook: THbOverrideHook;
    class var FSystemAppearanceHook: THbSystemAppearanceHook;
    class var FFirstUseHook: THbFirstUseHook;
    class var FFirstUseFired: Boolean;
    class var FWindowRefreshHook: THbWindowRefreshHook;

    class var FThemePairs: TDictionary<string, string>;
    class var FHasExplicitTheme: Boolean;
    class var FApplyingFromSettingsBridge: Boolean;
    class var FApplyingSystemPreference: Boolean;

    class procedure EnsureInitialized;
    class procedure ApplyThemeInternal(const AThemeId: string; ADensity: THbDensity;
      ASaveToSettings, AMarkExplicit: Boolean); static;
    class procedure ParseTokensFromJson(AObj: TJSONObject; var ATokens: THbTokens); static;
    class function ParseColor(const AHex: string; ADefault: TAlphaColor = TAlphaColors.Null): TAlphaColor; static;
  public
    class constructor Create;
    class destructor Destroy;

    class procedure Initialize;
    class procedure RegisterTheme(const ADef: THbThemeDefinition); static;
    class procedure UnregisterTheme(const AThemeId: string); static;
    class function RegisterThemeFromJson(const AJson: string): string; static;
    class function GetTheme(const AThemeId: string; out ADef: THbThemeDefinition): Boolean; static;
    class function GetAvailableThemes: TArray<THbThemeMetadata>; static;

    class procedure RegisterOverride(const AThemeId: string; const AOverrideTokens: THbTokens); static;
    class procedure RegisterOverrideHook(AHook: THbOverrideHook); static;
    class procedure RegisterSystemAppearanceHook(AHook: THbSystemAppearanceHook); static;
    /// <summary>注册主题首次使用钩子；只接受一个注册者，重复注册以最后一次为准。</summary>
    class procedure RegisterFirstUseHook(AHook: THbFirstUseHook); static;
    /// <summary>主题系统首次被真正取用时触发一次；内部使用，业务不应调用。</summary>
    class procedure NotifyFirstUse; static;
    class procedure ClearOverrides; static;
    class procedure RegisterWindowRefreshHook(AHook: THbWindowRefreshHook); static;

    class function ResolveFontFamily(const ACandidates: array of string; AProbeFunc: THbFontProbeFunc = nil): string; static;
    class function GetDefaultFontFamily: string; static;
    class procedure ResetDefaultFontCache; static;

    class procedure ApplyTheme(const AThemeId: string); overload; static;
    class procedure ApplyTheme(const AThemeId: string; ADensity: THbDensity); overload; static;
    class procedure SetDensity(ADensity: THbDensity); static;
    class procedure SetGranularity(AGranularity: THbGranularity); static;
    class function CurrentId: string; static;
    class function CurrentDensity: THbDensity; static;
    class function CurrentGranularity: THbGranularity; static;
    class function Current: THbThemeDefinition; static;
    class function Tokens: THbTokens; static;
    class function IsDark: Boolean; static;
    class function IsDarkSurface: Boolean; static;

    class function GetScaledDIP(AValue: Single; APPI: Integer = 96): Single; static;
    class function GetScaledPixels(AValue: Single; APPI: Integer = 96): Integer; static;
    class function GetDensityScaledDIP(AValue: Single; APPI: Integer = 96): Single; static;
    class function GetDensityScaledPixels(AValue: Single; APPI: Integer = 96): Integer; static;

    class procedure AddListener(AListener: TNotifyEvent); static;
    class procedure RemoveListener(AListener: TNotifyEvent); static;
    class procedure BroadcastChange; static;
    class function TokenRevision: Int64; static;

    class function DefaultThemeId: string; static;
    class procedure RegisterThemePair(const ALightThemeId, ADarkThemeId: string); static;
    class function PairedThemeId(const AThemeId: string): string; static;
    class function ApplySystemDarkPreference(AIsSystemDark: Boolean): Boolean; static;
    /// <summary>
    /// 挂接主题持久化桥接对象（实现 IHbThemeSettingsBridge）。
    /// 若传入非引用计数对象（如 TNoRefCountObject/普通 TObject），调用方必须在释放该对象前调用 AttachSettings(nil) 解除挂接，避免悬空指针；传入引用计数对象时由接口字段持有生命周期。
    /// </summary>
    class procedure AttachSettings(ASettings: TObject); static;
    class procedure ResetToDefaultForTest; static;
  end;

function CalculateContrastRatio(AColor1, AColor2: TAlphaColor): Double;
function RelativeLuminance(AColor: TAlphaColor): Double;
function GetHbSeedColor(const ASeed: string; const ATokens: THbTokens): TAlphaColor;
function BlendAlphaColor(AColor1, AColor2: TAlphaColor; ARatio: Single): TAlphaColor;
// HB 面统一的透明度覆盖：AAlphaOverride=0 表示沿用原色 alpha（调用面大量依赖此语义）
function HbColorWithAlpha(AColor: TAlphaColor; AAlphaOverride: Byte = 0): TAlphaColor;

implementation

{$IFDEF MSWINDOWS}
uses
  Winapi.Windows;
{$ENDIF}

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
  Result.FontFamily := THbTheme.GetDefaultFontFamily;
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
  Result.FontFamily := THbTheme.ResolveFontFamily([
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
  Result := DeepBase.HB.Core.CalculateContrastRatio(AColor1, AColor2);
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

{$IFDEF MSWINDOWS}
function EnumFontFamExProc(var lpelfe: ENUMLOGFONTEXW; var lpntme: NEWTEXTMETRICEXW;
  FontType: DWORD; lParam: LPARAM): Integer; stdcall;
begin
  PBoolean(lParam)^ := True;
  Result := 0; // stop enumeration on first match
end;

function SystemFontExists(const AFontName: string): Boolean;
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
function SystemFontExists(const AFontName: string): Boolean;
begin
  Result := True;
end;
{$ENDIF}

{ THbTheme }

function THbTheme.TListenerComparer.Compare(const Left, Right: TNotifyEvent): Integer;
var
  LM, RM: TMethod;
begin
  LM := TMethod(Left);
  RM := TMethod(Right);
  if LM.Code <> RM.Code then
  begin
    if NativeUInt(LM.Code) < NativeUInt(RM.Code) then
      Exit(-1);
    Exit(1);
  end;
  if LM.Data <> RM.Data then
  begin
    if NativeUInt(LM.Data) < NativeUInt(RM.Data) then
      Exit(-1);
    Exit(1);
  end;
  Result := 0;
end;

function THbTheme.TListenerEqualityComparer.Equals(const Left, Right: TNotifyEvent): Boolean;
var
  LM, RM: TMethod;
begin
  LM := TMethod(Left);
  RM := TMethod(Right);
  Result := (LM.Code = RM.Code) and (LM.Data = RM.Data);
end;

function THbTheme.TListenerEqualityComparer.GetHashCode(const Value: TNotifyEvent): Integer;
var
  M: TMethod;
  H: NativeUInt;
begin
  M := TMethod(Value);
  H := (NativeUInt(M.Code) shr 3) xor (NativeUInt(M.Data) * NativeUInt(2654435761));
  Result := Integer(H xor (H shr 32));
end;

class constructor THbTheme.Create;
var
  Comparer: IComparer<TNotifyEvent>;
  EqComparer: IEqualityComparer<TNotifyEvent>;
begin
  FLock := TCriticalSection.Create;
  FRegistry := TDictionary<string, THbThemeDefinition>.Create;
  FOverrides := TDictionary<string, THbTokens>.Create;
  FOverrideHook := nil;
  // 显式接口变量：TList<T>.Create 多重载下嵌套类实例的隐式接口转换会报
  // E2250（重载解析不识别），先绑定 IComparer<TNotifyEvent>。
  Comparer := TListenerComparer.Create;
  EqComparer := TListenerEqualityComparer.Create;
  FListeners := TList<TNotifyEvent>.Create(Comparer);
  FListenerSet := TDictionary<TNotifyEvent, Boolean>.Create(EqComparer);
  FThemePairs := TDictionary<string, string>.Create(TIStringComparer.Ordinal);
  FCurrentThemeId := HB_DEFAULT_THEME_ID;
  FCurrentDensity := hdComfortable;
  FGranularity := gMedium;
  FSettingsBridge := nil;
  FSettingsBridgeIntf := nil;
  FHasExplicitTheme := False;
  FApplyingFromSettingsBridge := False;
  FApplyingSystemPreference := False;
  FCachedDefaultFontFamily := '';
  FCachedTokensRevision := -1;
  FCachedIsDarkSurface := False;
end;

class destructor THbTheme.Destroy;
begin
  FSettingsBridgeIntf := nil;
  FSettingsBridge := nil;
  FThemePairs.Free;
  FListenerSet.Free;
  FListeners.Free;
  FOverrides.Free;
  FRegistry.Free;
  FLock.Free;
  FCachedDefaultFontFamily := '';
end;

class function THbTheme.ResolveFontFamily(const ACandidates: array of string; AProbeFunc: THbFontProbeFunc): string;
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
      if SystemFontExists(Candidate) then
        Exit(Candidate);
    end;
  end;
  if Length(ACandidates) > 0 then
    Result := ACandidates[High(ACandidates)]
  else
    Result := HB_DEFAULT_FONT_FAMILY;
end;

class function THbTheme.GetDefaultFontFamily: string;
begin
  FLock.Enter;
  try
    if FCachedDefaultFontFamily = '' then
      FCachedDefaultFontFamily := ResolveFontFamily(HB_FONT_FALLBACK_CANDIDATES);
    Result := FCachedDefaultFontFamily;
  finally
    FLock.Leave;
  end;
end;

class procedure THbTheme.ResetDefaultFontCache;
begin
  FLock.Enter;
  try
    FCachedDefaultFontFamily := '';
    Inc(FTokenRevision);
  finally
    FLock.Leave;
  end;
end;

// 主题系统首次被真正取用时触发一次。所有取令牌的公开入口都经 EnsureInitialized +
// NotifyFirstUse，因此业务应用无论从哪个入口进来都会挂上协调器，不需要各自监听。
class procedure THbTheme.NotifyFirstUse;
begin
  if FFirstUseFired then
    Exit;
  FFirstUseFired := True;
  if Assigned(FFirstUseHook) then
    FFirstUseHook;
end;

class procedure THbTheme.EnsureInitialized;
var
  Def: THbThemeDefinition;
  SavedId: string;
begin
  if FRegistry.Count = 0 then
  begin
    Def.Meta.Id := HB_DEFAULT_THEME_ID;
    Def.Meta.Name := 'iOS·浅';
    Def.Meta.NameEn := 'iOS Light';
    Def.Meta.Description := 'Apple Human Interface Guidelines Light Mode';
    Def.Meta.InheritsId := '';
    Def.Meta.IsDark := False;
    Def.RawJson := '';
    Def.Tokens := THbTokens.DefaultIOSLight;
    FRegistry.AddOrSetValue(Def.Meta.Id, Def);
  end;

  if (not FHasExplicitTheme) and Assigned(FSettingsBridgeIntf) then
  begin
    SavedId := Trim(FSettingsBridgeIntf.LoadThemeId);
    if (SavedId <> '') and FRegistry.ContainsKey(SavedId) then
      FCurrentThemeId := SavedId;
  end;
end;

class procedure THbTheme.Initialize;
begin
  FLock.Enter;
  try
    EnsureInitialized;
    NotifyFirstUse;
  finally
    FLock.Leave;
  end;
end;

class function THbTheme.ParseColor(const AHex: string; ADefault: TAlphaColor): TAlphaColor;
var
  S: string;
  R, G, B, A: Byte;
  Val: UInt32;
begin
  S := Trim(AHex);
  if S.StartsWith('#') then
    S := S.Substring(1);

  if Length(S) = 6 then
  begin
    if TryStrToUInt('$' + S, Val) then
    begin
      R := Byte((Val shr 16) and $FF);
      G := Byte((Val shr 8) and $FF);
      B := Byte(Val and $FF);
      A := $FF;
      Exit((A shl 24) or (R shl 16) or (G shl 8) or B);
    end;
  end
  else if Length(S) = 8 then
  begin
    if TryStrToUInt('$' + S, Val) then
    begin
      A := Byte((Val shr 24) and $FF);
      R := Byte((Val shr 16) and $FF);
      G := Byte((Val shr 8) and $FF);
      B := Byte(Val and $FF);
      Exit((A shl 24) or (R shl 16) or (G shl 8) or B);
    end;
  end;

  Result := ADefault;
end;

class procedure THbTheme.ParseTokensFromJson(AObj: TJSONObject; var ATokens: THbTokens);
var
  Val: TJSONValue;
  SubObj: TJSONObject;
begin
  if not Assigned(AObj) then Exit;

  // Surface
  Val := AObj.Values['surface'];
  if Val is TJSONObject then
  begin
    SubObj := TJSONObject(Val);
    if SubObj.Values['surface'] <> nil then
      ATokens.Surface := ParseColor(SubObj.Values['surface'].Value, ATokens.Surface);
    if SubObj.Values['surfaceAlt'] <> nil then
      ATokens.SurfaceAlt := ParseColor(SubObj.Values['surfaceAlt'].Value, ATokens.SurfaceAlt);
    if SubObj.Values['border'] <> nil then
      ATokens.Border := ParseColor(SubObj.Values['border'].Value, ATokens.Border);
    if SubObj.Values['soft'] <> nil then
      ATokens.Soft := ParseColor(SubObj.Values['soft'].Value, ATokens.Soft);
    if SubObj.Values['sunken'] <> nil then
      ATokens.Sunken := ParseColor(SubObj.Values['sunken'].Value, ATokens.Sunken);
    if SubObj.Values['elevation1'] <> nil then
      ATokens.Elevation1 := ParseColor(SubObj.Values['elevation1'].Value, ATokens.Elevation1);
    if SubObj.Values['elevation2'] <> nil then
      ATokens.Elevation2 := ParseColor(SubObj.Values['elevation2'].Value, ATokens.Elevation2);
    if SubObj.Values['elevation3'] <> nil then
      ATokens.Elevation3 := ParseColor(SubObj.Values['elevation3'].Value, ATokens.Elevation3);
    if SubObj.Values['surfaceQuiet'] <> nil then
      ATokens.SurfaceQuiet := ParseColor(SubObj.Values['surfaceQuiet'].Value, ATokens.SurfaceQuiet)
    else
      // Derive quiet surface from active theme surface so dark themes never inherit light default white.
      ATokens.SurfaceQuiet := ATokens.Surface;
  end;

  // Ink
  Val := AObj.Values['ink'];
  if Val is TJSONObject then
  begin
    SubObj := TJSONObject(Val);
    if SubObj.Values['ink'] <> nil then
      ATokens.Ink := ParseColor(SubObj.Values['ink'].Value, ATokens.Ink);
    if SubObj.Values['inkMuted'] <> nil then
      ATokens.InkMuted := ParseColor(SubObj.Values['inkMuted'].Value, ATokens.InkMuted);
    if SubObj.Values['fontScale'] is TJSONNumber then
      ATokens.FontScale := TJSONNumber(SubObj.Values['fontScale']).AsDouble;
  end;

  // Brand
  Val := AObj.Values['brand'];
  if Val is TJSONObject then
  begin
    SubObj := TJSONObject(Val);
    if SubObj.Values['primary'] <> nil then
      ATokens.Primary := ParseColor(SubObj.Values['primary'].Value, ATokens.Primary);
    if SubObj.Values['primaryHover'] <> nil then
      ATokens.PrimaryHover := ParseColor(SubObj.Values['primaryHover'].Value, ATokens.PrimaryHover);
    if SubObj.Values['primaryPressed'] <> nil then
      ATokens.PrimaryPressed := ParseColor(SubObj.Values['primaryPressed'].Value, ATokens.PrimaryPressed);
    if SubObj.Values['onPrimary'] <> nil then
      ATokens.OnPrimary := ParseColor(SubObj.Values['onPrimary'].Value, ATokens.OnPrimary);
    if SubObj.Values['heroGradFrom'] <> nil then
      ATokens.HeroGradFrom := ParseColor(SubObj.Values['heroGradFrom'].Value, ATokens.HeroGradFrom);
    if SubObj.Values['heroGradTo'] <> nil then
      ATokens.HeroGradTo := ParseColor(SubObj.Values['heroGradTo'].Value, ATokens.HeroGradTo);
    if SubObj.Values['focusRing'] <> nil then
      ATokens.FocusRing := ParseColor(SubObj.Values['focusRing'].Value, ATokens.FocusRing);
  end;

  // Status
  Val := AObj.Values['status'];
  if Val is TJSONObject then
  begin
    SubObj := TJSONObject(Val);
    if SubObj.Values['success'] <> nil then
      ATokens.Success := ParseColor(SubObj.Values['success'].Value, ATokens.Success);
    if SubObj.Values['successSoft'] <> nil then
      ATokens.SuccessSoft := ParseColor(SubObj.Values['successSoft'].Value, ATokens.SuccessSoft);
    if SubObj.Values['warning'] <> nil then
      ATokens.Warning := ParseColor(SubObj.Values['warning'].Value, ATokens.Warning);
    if SubObj.Values['warningSoft'] <> nil then
      ATokens.WarningSoft := ParseColor(SubObj.Values['warningSoft'].Value, ATokens.WarningSoft);
    if SubObj.Values['danger'] <> nil then
      ATokens.Danger := ParseColor(SubObj.Values['danger'].Value, ATokens.Danger);
    if SubObj.Values['dangerSoft'] <> nil then
      ATokens.DangerSoft := ParseColor(SubObj.Values['dangerSoft'].Value, ATokens.DangerSoft);
    if SubObj.Values['info'] <> nil then
      ATokens.Info := ParseColor(SubObj.Values['info'].Value, ATokens.Info);
    if SubObj.Values['infoSoft'] <> nil then
      ATokens.InfoSoft := ParseColor(SubObj.Values['infoSoft'].Value, ATokens.InfoSoft);
    if SubObj.Values['change'] <> nil then
      ATokens.Change := ParseColor(SubObj.Values['change'].Value, ATokens.Change);
    if SubObj.Values['changeSoft'] <> nil then
      ATokens.ChangeSoft := ParseColor(SubObj.Values['changeSoft'].Value, ATokens.ChangeSoft);
    if SubObj.Values['notice'] <> nil then
      ATokens.Notice := ParseColor(SubObj.Values['notice'].Value, ATokens.Notice);
    if SubObj.Values['noticeSoft'] <> nil then
      ATokens.NoticeSoft := ParseColor(SubObj.Values['noticeSoft'].Value, ATokens.NoticeSoft);
    if SubObj.Values['unresolved'] <> nil then
      ATokens.Unresolved := ParseColor(SubObj.Values['unresolved'].Value, ATokens.Unresolved);
    if SubObj.Values['unresolvedSoft'] <> nil then
      ATokens.UnresolvedSoft := ParseColor(SubObj.Values['unresolvedSoft'].Value, ATokens.UnresolvedSoft);
  end;

  // Choice
  Val := AObj.Values['choice'];
  if Val is TJSONObject then
  begin
    SubObj := TJSONObject(Val);
    if SubObj.Values['option'] <> nil then
      ATokens.ChoiceOption := ParseColor(SubObj.Values['option'].Value, ATokens.ChoiceOption);
    if SubObj.Values['regenerate'] <> nil then
      ATokens.ChoiceRegenerate := ParseColor(SubObj.Values['regenerate'].Value, ATokens.ChoiceRegenerate);
    if SubObj.Values['input'] <> nil then
      ATokens.ChoiceInput := ParseColor(SubObj.Values['input'].Value, ATokens.ChoiceInput);
    if SubObj.Values['back'] <> nil then
      ATokens.ChoiceBack := ParseColor(SubObj.Values['back'].Value, ATokens.ChoiceBack);
    if SubObj.Values['recommended'] <> nil then
      ATokens.ChoiceRecommended := ParseColor(SubObj.Values['recommended'].Value, ATokens.ChoiceRecommended);
  end;

  // Level / Depth Group
  Val := AObj.Values['level'];
  if Val is TJSONObject then
  begin
    SubObj := TJSONObject(Val);
    if SubObj.Values['level0'] <> nil then
      ATokens.Level0 := ParseColor(SubObj.Values['level0'].Value, ATokens.Level0);
    if SubObj.Values['level1'] <> nil then
      ATokens.Level1 := ParseColor(SubObj.Values['level1'].Value, ATokens.Level1);
    if SubObj.Values['level2'] <> nil then
      ATokens.Level2 := ParseColor(SubObj.Values['level2'].Value, ATokens.Level2);
    if SubObj.Values['level3'] <> nil then
      ATokens.Level3 := ParseColor(SubObj.Values['level3'].Value, ATokens.Level3);
    if SubObj.Values['level4'] <> nil then
      ATokens.Level4 := ParseColor(SubObj.Values['level4'].Value, ATokens.Level4);
    if SubObj.Values['level5'] <> nil then
      ATokens.Level5 := ParseColor(SubObj.Values['level5'].Value, ATokens.Level5);
  end;

  // Shape
  Val := AObj.Values['shape'];
  if Val is TJSONObject then
  begin
    SubObj := TJSONObject(Val);
    if SubObj.Values['radiusS'] is TJSONNumber then
      ATokens.RadiusS := TJSONNumber(SubObj.Values['radiusS']).AsDouble;
    if SubObj.Values['radiusM'] is TJSONNumber then
      ATokens.RadiusM := TJSONNumber(SubObj.Values['radiusM']).AsDouble;
    if SubObj.Values['radiusL'] is TJSONNumber then
      ATokens.RadiusL := TJSONNumber(SubObj.Values['radiusL']).AsDouble;
    if SubObj.Values['pillRatio'] is TJSONNumber then
      ATokens.PillRatio := TJSONNumber(SubObj.Values['pillRatio']).AsDouble
    else if SubObj.Values['pill'] is TJSONNumber then
      ATokens.PillRatio := TJSONNumber(SubObj.Values['pill']).AsDouble;
    if SubObj.Values['borderWidth'] is TJSONNumber then
      ATokens.BorderWidth := TJSONNumber(SubObj.Values['borderWidth']).AsDouble;
  end;

  // Typography
  Val := AObj.Values['typography'];
  if Val is TJSONObject then
  begin
    SubObj := TJSONObject(Val);
    if SubObj.Values['fontFamily'] <> nil then
    begin
      var FontCandidate := Trim(SubObj.Values['fontFamily'].Value);
      if (FontCandidate <> '') and SystemFontExists(FontCandidate) then
        ATokens.FontFamily := FontCandidate
      else
        ATokens.FontFamily := THbTheme.GetDefaultFontFamily;
    end;
    if SubObj.Values['weightBold'] is TJSONNumber then
      ATokens.WeightBold := TJSONNumber(SubObj.Values['weightBold']).AsInt;
    if SubObj.Values['sizeXS'] is TJSONNumber then
      ATokens.SizeXS := TJSONNumber(SubObj.Values['sizeXS']).AsDouble;
    if SubObj.Values['sizeS'] is TJSONNumber then
      ATokens.SizeS := TJSONNumber(SubObj.Values['sizeS']).AsDouble;
    if SubObj.Values['sizeM'] is TJSONNumber then
      ATokens.SizeM := TJSONNumber(SubObj.Values['sizeM']).AsDouble;
    if SubObj.Values['sizeL'] is TJSONNumber then
      ATokens.SizeL := TJSONNumber(SubObj.Values['sizeL']).AsDouble;
    if SubObj.Values['sizeXL'] is TJSONNumber then
      ATokens.SizeXL := TJSONNumber(SubObj.Values['sizeXL']).AsDouble;
    if SubObj.Values['sizeXXL'] is TJSONNumber then
      ATokens.SizeXXL := TJSONNumber(SubObj.Values['sizeXXL']).AsDouble;
  end;

  // Space
  Val := AObj.Values['space'];
  if Val is TJSONObject then
  begin
    SubObj := TJSONObject(Val);
    if SubObj.Values['spaceXS'] is TJSONNumber then
      ATokens.SpaceXS := TJSONNumber(SubObj.Values['spaceXS']).AsDouble
    else if SubObj.Values['xs'] is TJSONNumber then
      ATokens.SpaceXS := TJSONNumber(SubObj.Values['xs']).AsDouble;

    if SubObj.Values['spaceS'] is TJSONNumber then
      ATokens.SpaceS := TJSONNumber(SubObj.Values['spaceS']).AsDouble
    else if SubObj.Values['s'] is TJSONNumber then
      ATokens.SpaceS := TJSONNumber(SubObj.Values['s']).AsDouble;

    if SubObj.Values['spaceM'] is TJSONNumber then
      ATokens.SpaceM := TJSONNumber(SubObj.Values['spaceM']).AsDouble
    else if SubObj.Values['m'] is TJSONNumber then
      ATokens.SpaceM := TJSONNumber(SubObj.Values['m']).AsDouble;

    if SubObj.Values['spaceL'] is TJSONNumber then
      ATokens.SpaceL := TJSONNumber(SubObj.Values['spaceL']).AsDouble
    else if SubObj.Values['l'] is TJSONNumber then
      ATokens.SpaceL := TJSONNumber(SubObj.Values['l']).AsDouble;

    if SubObj.Values['spaceXL'] is TJSONNumber then
      ATokens.SpaceXL := TJSONNumber(SubObj.Values['spaceXL']).AsDouble
    else if SubObj.Values['xl'] is TJSONNumber then
      ATokens.SpaceXL := TJSONNumber(SubObj.Values['xl']).AsDouble;
  end;

  // Motion
  Val := AObj.Values['motion'];
  if Val is TJSONObject then
  begin
    SubObj := TJSONObject(Val);
    if SubObj.Values['durFast'] is TJSONNumber then
      ATokens.DurFast := TJSONNumber(SubObj.Values['durFast']).AsInt
    else if SubObj.Values['fast'] is TJSONNumber then
      ATokens.DurFast := TJSONNumber(SubObj.Values['fast']).AsInt;

    if SubObj.Values['durNorm'] is TJSONNumber then
      ATokens.DurNorm := TJSONNumber(SubObj.Values['durNorm']).AsInt
    else if SubObj.Values['normal'] is TJSONNumber then
      ATokens.DurNorm := TJSONNumber(SubObj.Values['normal']).AsInt;

    if SubObj.Values['durSlow'] is TJSONNumber then
      ATokens.DurSlow := TJSONNumber(SubObj.Values['durSlow']).AsInt
    else if SubObj.Values['slow'] is TJSONNumber then
      ATokens.DurSlow := TJSONNumber(SubObj.Values['slow']).AsInt;

    if SubObj.Values['easeMode'] <> nil then
    begin
      var EaseStr := SubObj.Values['easeMode'].Value;
      if SameText(EaseStr, 'Linear') then ATokens.EaseMode := emLinear
      else if SameText(EaseStr, 'EaseIn') then ATokens.EaseMode := emEaseIn
      else if SameText(EaseStr, 'EaseOut') then ATokens.EaseMode := emEaseOut
      else if SameText(EaseStr, 'EaseInOut') then ATokens.EaseMode := emEaseInOut;
    end;
  end;

  // Density
  Val := AObj.Values['density'];
  if Val is TJSONObject then
  begin
    SubObj := TJSONObject(Val);
    if SubObj.Values['rowHeightScale'] is TJSONNumber then
      ATokens.RowHeightScale := TJSONNumber(SubObj.Values['rowHeightScale']).AsDouble;
    if SubObj.Values['spaceScale'] is TJSONNumber then
      ATokens.SpaceScale := TJSONNumber(SubObj.Values['spaceScale']).AsDouble;
    if SubObj.Values['padScale'] is TJSONNumber then
      ATokens.PadScale := TJSONNumber(SubObj.Values['padScale']).AsDouble;
    if SubObj.Values['controlHeightScale'] is TJSONNumber then
      ATokens.ControlHeightScale := TJSONNumber(SubObj.Values['controlHeightScale']).AsDouble;
  end;
end;

class procedure THbTheme.RegisterTheme(const ADef: THbThemeDefinition);
var
  SavedId: string;
begin
  FLock.Enter;
  try
    FRegistry.AddOrSetValue(ADef.Meta.Id, ADef);
    if (not FHasExplicitTheme) and Assigned(FSettingsBridgeIntf) then
    begin
      SavedId := Trim(FSettingsBridgeIntf.LoadThemeId);
      if (SavedId <> '') and SameText(SavedId, ADef.Meta.Id) then
        FCurrentThemeId := ADef.Meta.Id;
    end;
    Inc(FTokenRevision);
  finally
    FLock.Leave;
  end;
end;

class procedure THbTheme.UnregisterTheme(const AThemeId: string);
begin
  if AThemeId = '' then
    Exit;
  FLock.Enter;
  try
    FRegistry.Remove(AThemeId);
    if SameText(FCurrentThemeId, AThemeId) then
      FCurrentThemeId := '';
    Inc(FTokenRevision);
  finally
    FLock.Leave;
  end;
end;

class function THbTheme.RegisterThemeFromJson(const AJson: string): string;
var
  JsonVal: TJSONValue;
  Obj, MetaObj: TJSONObject;
  Def, ParentDef: THbThemeDefinition;
  InheritsId: string;
begin
  Result := '';
  JsonVal := TJSONObject.ParseJSONValue(AJson);
  if not (JsonVal is TJSONObject) then
  begin
    JsonVal.Free;
    Exit;
  end;

  Obj := TJSONObject(JsonVal);
  try
    if Obj.Values['meta'] is TJSONObject then
    begin
      MetaObj := TJSONObject(Obj.Values['meta']);
      Def.Meta.Id := MetaObj.GetValue<string>('id', Obj.GetValue<string>('id', ''));
      Def.Meta.Name := MetaObj.GetValue<string>('name', Def.Meta.Id);
      Def.Meta.NameEn := MetaObj.GetValue<string>('nameEn', Def.Meta.Name);
      Def.Meta.Description := MetaObj.GetValue<string>('description', '');
      Def.Meta.InheritsId := MetaObj.GetValue<string>('inherits', '');
      Def.Meta.IsDark := MetaObj.GetValue<Boolean>('isDark', False);
    end
    else
    begin
      MetaObj := nil;
      Def.Meta.Id := Obj.GetValue<string>('id', '');
      Def.Meta.Name := Obj.GetValue<string>('name', Def.Meta.Id);
      Def.Meta.NameEn := Obj.GetValue<string>('nameEn', Def.Meta.Name);
      Def.Meta.Description := Obj.GetValue<string>('description', '');
      Def.Meta.InheritsId := Obj.GetValue<string>('inherits', '');
      Def.Meta.IsDark := Obj.GetValue<Boolean>('isDark', False);
    end;

    Def.Meta.DefaultDensity := hdComfortable;
    if Obj.Values['density'] is TJSONObject then
    begin
      var DenVal := TJSONObject(Obj.Values['density']).Values['default'];
      if DenVal is TJSONString then
      begin
        var DenStr := DenVal.Value;
        if SameText(DenStr, 'Compact') or SameText(DenStr, 'hdCompact') then
          Def.Meta.DefaultDensity := hdCompact
        else if SameText(DenStr, 'Comfortable') or SameText(DenStr, 'hdComfortable') or SameText(DenStr, 'Cozy') then
          Def.Meta.DefaultDensity := hdComfortable;
      end;
    end;
    if (MetaObj <> nil) and (MetaObj.Values['defaultDensity'] is TJSONString) then
    begin
      var DenStr := MetaObj.Values['defaultDensity'].Value;
      if SameText(DenStr, 'Compact') or SameText(DenStr, 'hdCompact') then
        Def.Meta.DefaultDensity := hdCompact;
    end;

    if Def.Meta.Id = '' then
      Exit;

    Def.RawJson := AJson;

    // 1. Initialize tokens: from parent if inherits is set, otherwise default
    InheritsId := Def.Meta.InheritsId;
    if (InheritsId <> '') and GetTheme(InheritsId, ParentDef) then
      Def.Tokens := ParentDef.Tokens
    else
      Def.Tokens := THbTokens.DefaultIOSLight;

    // 2. Parse overrides
    ParseTokensFromJson(Obj, Def.Tokens);

    // 3. Register
    RegisterTheme(Def);
    Result := Def.Meta.Id;
  finally
    Obj.Free;
  end;
end;

class function THbTheme.GetTheme(const AThemeId: string; out ADef: THbThemeDefinition): Boolean;
begin
  FLock.Enter;
  try
    EnsureInitialized;
    NotifyFirstUse;
    Result := FRegistry.TryGetValue(AThemeId, ADef);
  finally
    FLock.Leave;
  end;
end;

class function THbTheme.GetAvailableThemes: TArray<THbThemeMetadata>;
var
  List: TList<THbThemeMetadata>;
  Pair: TPair<string, THbThemeDefinition>;
begin
  FLock.Enter;
  try
    EnsureInitialized;
    NotifyFirstUse;
    List := TList<THbThemeMetadata>.Create;
    try
      for Pair in FRegistry do
        List.Add(Pair.Value.Meta);
      Result := List.ToArray;
    finally
      List.Free;
    end;
  finally
    FLock.Leave;
  end;
end;

class procedure THbTheme.RegisterWindowRefreshHook(AHook: THbWindowRefreshHook);
begin
  FLock.Enter;
  try
    FWindowRefreshHook := AHook;
  finally
    FLock.Leave;
  end;
end;

class procedure THbTheme.ApplyTheme(const AThemeId: string);
var
  Def: THbThemeDefinition;
  TargetDensity: THbDensity;
begin
  TargetDensity := hdComfortable;
  FLock.Enter;
  try
    EnsureInitialized;
    NotifyFirstUse;
    if FRegistry.TryGetValue(AThemeId, Def) then
      TargetDensity := Def.Meta.DefaultDensity;
  finally
    FLock.Leave;
  end;
  ApplyTheme(AThemeId, TargetDensity);
end;

class procedure THbTheme.ApplyThemeInternal(const AThemeId: string; ADensity: THbDensity;
  ASaveToSettings, AMarkExplicit: Boolean);
var
  Bridge: IHbThemeSettingsBridge;
  AppliedId: string;
begin
  AppliedId := '';
  Bridge := nil;
  FLock.Enter;
  try
    EnsureInitialized;
    NotifyFirstUse;
    if FRegistry.ContainsKey(AThemeId) then
    begin
      FCurrentThemeId := AThemeId;
      AppliedId := AThemeId;
      if AMarkExplicit then
        FHasExplicitTheme := True;
      if ASaveToSettings and (not FApplyingFromSettingsBridge) then
        Bridge := FSettingsBridgeIntf;
    end;
    FCurrentDensity := ADensity;
  finally
    FLock.Leave;
  end;

  if Assigned(Bridge) and (AppliedId <> '') then
    Bridge.SaveThemeId(AppliedId);

  BroadcastChange;
end;

class procedure THbTheme.ApplyTheme(const AThemeId: string; ADensity: THbDensity);
begin
  ApplyThemeInternal(AThemeId, ADensity, True, True);
end;

class procedure THbTheme.SetDensity(ADensity: THbDensity);
begin
  FLock.Enter;
  try
    FCurrentDensity := ADensity;
  finally
    FLock.Leave;
  end;

  BroadcastChange;
end;

class procedure THbTheme.SetGranularity(AGranularity: THbGranularity);
begin
  FLock.Enter;
  try
    FGranularity := AGranularity;
  finally
    FLock.Leave;
  end;

  TMessageManager.DefaultManager.SendMessage(nil, THbGranularityChangedMessage.Create(AGranularity), True);
  BroadcastChange;
end;

class function THbTheme.CurrentGranularity: THbGranularity;
begin
  FLock.Enter;
  try
    Result := FGranularity;
  finally
    FLock.Leave;
  end;
end;

class function THbTheme.CurrentId: string;
begin
  FLock.Enter;
  try
    EnsureInitialized;
    NotifyFirstUse;
    Result := FCurrentThemeId;
  finally
    FLock.Leave;
  end;
end;

class function THbTheme.CurrentDensity: THbDensity;
begin
  FLock.Enter;
  try
    Result := FCurrentDensity;
  finally
    FLock.Leave;
  end;
end;

class function THbTheme.Current: THbThemeDefinition;
begin
  FLock.Enter;
  try
    EnsureInitialized;
    NotifyFirstUse;
    if not FRegistry.TryGetValue(FCurrentThemeId, Result) then
      Result.Tokens := THbTokens.DefaultIOSLight;
  finally
    FLock.Leave;
  end;
end;

class procedure THbTheme.RegisterOverride(const AThemeId: string; const AOverrideTokens: THbTokens);
begin
  FLock.Enter;
  try
    EnsureInitialized;
    NotifyFirstUse;
    FOverrides.AddOrSetValue(AThemeId, AOverrideTokens);
  finally
    FLock.Leave;
  end;
  BroadcastChange;
end;

class procedure THbTheme.RegisterOverrideHook(AHook: THbOverrideHook);
begin
  FLock.Enter;
  try
    FOverrideHook := AHook;
  finally
    FLock.Leave;
  end;
  BroadcastChange;
end;

// 系统外观钩子只应由 HB 主题基础层的系统外观协调入口注册（见
// DeepBase.VCL.HB.SystemAppearance）。业务应用不得自行注册，否则会出现第二套系统
// 外观适配，正是本机制要消除的分叉。
class procedure THbTheme.RegisterFirstUseHook(AHook: THbFirstUseHook);
begin
  FLock.Enter;
  try
    FFirstUseHook := AHook;
  finally
    FLock.Leave;
  end;
end;

class procedure THbTheme.RegisterSystemAppearanceHook(AHook: THbSystemAppearanceHook);
begin
  FLock.Enter;
  try
    FSystemAppearanceHook := AHook;
  finally
    FLock.Leave;
  end;
  BroadcastChange;
end;

class procedure THbTheme.ClearOverrides;
begin
  FLock.Enter;
  try
    FOverrides.Clear;
    FOverrideHook := nil;
  finally
    FLock.Leave;
  end;
  BroadcastChange;
end;

class function THbTheme.Tokens: THbTokens;
var
  Def: THbThemeDefinition;
  OverrideTokens: THbTokens;
  CurrentDen: THbDensity;
  CanCache: Boolean;
begin
  FLock.Enter;
  try
    EnsureInitialized;
    NotifyFirstUse;
    CanCache := (not Assigned(FOverrideHook)) and (not Assigned(FSystemAppearanceHook));
    if CanCache and (FCachedTokensRevision = FTokenRevision) then
      Exit(FCachedTokens);

    if not FRegistry.TryGetValue(FCurrentThemeId, Def) then
      Def.Tokens := THbTokens.DefaultIOSLight;
    Result := Def.Tokens;

    if FOverrides.TryGetValue(FCurrentThemeId, OverrideTokens) then
      Result := OverrideTokens;
    if Assigned(FOverrideHook) then
      FOverrideHook(FCurrentThemeId, Result);
    // 系统外观最后执行：它压过用户主题与业务覆盖，且关闭时只需摘掉钩子即可还原。
    if Assigned(FSystemAppearanceHook) then
      FSystemAppearanceHook(Result);

    CurrentDen := FCurrentDensity;
    if CurrentDen = hdCompact then
    begin
      Result.RowHeightScale := 0.85;
      Result.SpaceScale := 0.85;
      Result.PadScale := 0.85;
      Result.ControlHeightScale := 0.85;
      Result.RadiusS := 0.0;
      Result.SpaceXS := Result.SpaceXS * 0.85;
      Result.SpaceS := Result.SpaceS * 0.85;
      Result.SpaceM := Result.SpaceM * 0.85;
      Result.SpaceL := Result.SpaceL * 0.85;
      Result.SpaceXL := Result.SpaceXL * 0.85;
    end
    else
    begin
      Result.RowHeightScale := 1.0;
      Result.SpaceScale := 1.0;
      Result.PadScale := 1.0;
      Result.ControlHeightScale := 1.0;
    end;

    if CanCache then
    begin
      FCachedTokens := Result;
      FCachedIsDarkSurface := RelativeLuminance(Result.Surface) < 0.2;
      FCachedTokensRevision := FTokenRevision;
    end;
  finally
    FLock.Leave;
  end;
end;

class function THbTheme.IsDark: Boolean;
begin
  Result := Current.Meta.IsDark;
end;

class function THbTheme.IsDarkSurface: Boolean;
var
  T: THbTokens;
begin
  FLock.Enter;
  try
    if (not Assigned(FOverrideHook)) and (not Assigned(FSystemAppearanceHook)) and
       (FCachedTokensRevision = FTokenRevision) and (FRegistry.Count > 0) then
      Exit(FCachedIsDarkSurface);
  finally
    FLock.Leave;
  end;
  T := Tokens;
  Result := RelativeLuminance(T.Surface) < 0.2;
end;

class function THbTheme.GetScaledDIP(AValue: Single; APPI: Integer): Single;
begin
  // Pure physical DPI conversion: value in DIP (96 DPI baseline) to physical pixels at APPI.
  // Density scaling is strictly decoupled from physical DPI scaling to avoid double-scaling
  // and layout misalignments across controls.
  if APPI <= 0 then
    APPI := 96;
  Result := AValue * (APPI / 96.0);
end;

class function THbTheme.GetScaledPixels(AValue: Single; APPI: Integer): Integer;
begin
  Result := Integer(Round(GetScaledDIP(AValue, APPI)));
end;

class function THbTheme.GetDensityScaledDIP(AValue: Single; APPI: Integer): Single;
begin
  // Sequence: First physical DPI scaling, then layout density token scaling.
  // Physical scaling maps DIP to physical display resolution.
  // Density scaling subsequently adjusts touch/compact density according to current theme density tokens.
  Result := GetScaledDIP(AValue, APPI) * Tokens.RowHeightScale;
end;

class function THbTheme.GetDensityScaledPixels(AValue: Single; APPI: Integer): Integer;
begin
  Result := Integer(Round(GetDensityScaledDIP(AValue, APPI)));
end;

class procedure THbTheme.AddListener(AListener: TNotifyEvent);
begin
  FLock.Enter;
  try
    if not FListenerSet.ContainsKey(AListener) then
    begin
      FListenerSet.Add(AListener, True);
      FListeners.Add(AListener);
    end;
  finally
    FLock.Leave;
  end;
end;

class procedure THbTheme.RemoveListener(AListener: TNotifyEvent);
begin
  FLock.Enter;
  try
    if FListenerSet.ContainsKey(AListener) then
    begin
      FListenerSet.Remove(AListener);
      FListeners.Remove(AListener);
    end;
  finally
    FLock.Leave;
  end;
end;

class procedure THbTheme.BroadcastChange;
var
  ListenersCopy: TArray<TNotifyEvent>;
  Listener: TNotifyEvent;
  CurId: string;
  CurDen: THbDensity;
  RefreshHook: THbWindowRefreshHook;
begin
  FLock.Enter;
  try
    Inc(FTokenRevision);
    ListenersCopy := FListeners.ToArray;
    CurId := FCurrentThemeId;
    CurDen := FCurrentDensity;
    RefreshHook := FWindowRefreshHook;
  finally
    FLock.Leave;
  end;

  // 1. Direct callback listeners (verify listener was not unregistered during earlier callback)
  for Listener in ListenersCopy do
  begin
    var StillRegistered := False;
    FLock.Enter;
    try
      if Assigned(FListenerSet) then
        StillRegistered := FListenerSet.ContainsKey(Listener);
    finally
      FLock.Leave;
    end;
    if StillRegistered then
    begin
      try
        Listener(nil);
      except
        // Keep broadcasting to others
      end;
    end;
  end;

  // 2. Cross-framework RTL message dispatch
  try
    TMessageManager.DefaultManager.SendMessage(nil, THbThemeChangedMessage.Create(CurId, CurDen), True);
  except
  end;

  // 3. UI Window refresh hook dispatched asynchronously on UI queue
  if Assigned(RefreshHook) then
  begin
    if TThread.Current.ThreadID = MainThreadID then
    begin
      try
        RefreshHook();
      except
      end;
    end
    else
    begin
      TThread.ForceQueue(nil,
        procedure
        begin
          try
            var Hook: THbWindowRefreshHook;
            FLock.Enter;
            try
              Hook := FWindowRefreshHook;
            finally
              FLock.Leave;
            end;
            if Assigned(Hook) then
              Hook();
          except
          end;
        end);
    end;
  end;
end;

class function THbTheme.TokenRevision: Int64;
begin
  FLock.Enter;
  try
    Result := FTokenRevision;
  finally
    FLock.Leave;
  end;
end;

class function THbTheme.DefaultThemeId: string;
begin
  Result := HB_DEFAULT_THEME_ID;
end;

class procedure THbTheme.RegisterThemePair(const ALightThemeId, ADarkThemeId: string);
begin
  if (ALightThemeId = '') or (ADarkThemeId = '') then
    Exit;
  FLock.Enter;
  try
    FThemePairs.AddOrSetValue(ALightThemeId, ADarkThemeId);
    FThemePairs.AddOrSetValue(ADarkThemeId, ALightThemeId);
  finally
    FLock.Leave;
  end;
end;

class function THbTheme.PairedThemeId(const AThemeId: string): string;
begin
  Result := '';
  if AThemeId = '' then
    Exit;
  FLock.Enter;
  try
    if not FThemePairs.TryGetValue(AThemeId, Result) then
      Result := '';
  finally
    FLock.Leave;
  end;
end;

class function THbTheme.ApplySystemDarkPreference(AIsSystemDark: Boolean): Boolean;
var
  CurDef, TargetDef: THbThemeDefinition;
  TargetId: string;
  Density: THbDensity;
begin
  TargetId := '';
  FLock.Enter;
  try
    EnsureInitialized;
    NotifyFirstUse;
    if not FRegistry.TryGetValue(FCurrentThemeId, CurDef) then
      Exit(False);
    if CurDef.Meta.IsDark = AIsSystemDark then
      Exit(False);
    if not FThemePairs.TryGetValue(FCurrentThemeId, TargetId) then
      Exit(False);
    if (TargetId = '') or (not FRegistry.TryGetValue(TargetId, TargetDef)) then
      Exit(False);
    if TargetDef.Meta.IsDark <> AIsSystemDark then
      Exit(False);
    Density := FCurrentDensity;
  finally
    FLock.Leave;
  end;

  FApplyingSystemPreference := True;
  try
    ApplyThemeInternal(TargetId, Density, False, False);
    Result := True;
  finally
    FApplyingSystemPreference := False;
  end;
end;

class procedure THbTheme.AttachSettings(ASettings: TObject);
var
  Bridge: IHbThemeSettingsBridge;
  SavedId: string;
  NeedApplySaved: Boolean;
  NeedResetDefault: Boolean;
  Density: THbDensity;
begin
  SavedId := '';
  NeedApplySaved := False;
  NeedResetDefault := False;
  FLock.Enter;
  try
    EnsureInitialized;
    FSettingsBridge := ASettings;
    FSettingsBridgeIntf := nil;
    if Assigned(ASettings) and Supports(ASettings, IHbThemeSettingsBridge, Bridge) then
      FSettingsBridgeIntf := Bridge;
    Density := FCurrentDensity;
    if Assigned(FSettingsBridgeIntf) then
    begin
      SavedId := Trim(FSettingsBridgeIntf.LoadThemeId);
      if (SavedId <> '') and FRegistry.ContainsKey(SavedId) then
        NeedApplySaved := not SameText(FCurrentThemeId, SavedId)
      else if (SavedId = '') and (not FHasExplicitTheme) and (not SameText(FCurrentThemeId, HB_DEFAULT_THEME_ID)) then
        NeedResetDefault := True;
    end;
  finally
    FLock.Leave;
  end;

  if NeedApplySaved then
  begin
    FApplyingFromSettingsBridge := True;
    try
      ApplyThemeInternal(SavedId, Density, False, False);
    finally
      FApplyingFromSettingsBridge := False;
    end;
  end
  else if NeedResetDefault then
  begin
    FApplyingFromSettingsBridge := True;
    try
      ApplyThemeInternal(HB_DEFAULT_THEME_ID, Density, False, False);
    finally
      FApplyingFromSettingsBridge := False;
    end;
  end;
end;

class procedure THbTheme.ResetToDefaultForTest;
var
  Density: THbDensity;
begin
  FLock.Enter;
  try
    EnsureInitialized;
    FSettingsBridgeIntf := nil;
    FSettingsBridge := nil;
    FHasExplicitTheme := False;
    FCurrentThemeId := HB_DEFAULT_THEME_ID;
    Density := hdComfortable;
  finally
    FLock.Leave;
  end;
  ApplyThemeInternal(HB_DEFAULT_THEME_ID, Density, False, False);
  FLock.Enter;
  try
    FHasExplicitTheme := False;
  finally
    FLock.Leave;
  end;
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

end.
