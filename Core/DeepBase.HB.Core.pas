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
  System.Messaging,
  DeepBase.HB.Theme.Types;

type
  THbDensity = DeepBase.HB.Theme.Types.THbDensity;
  THbGranularity = DeepBase.HB.Theme.Types.THbGranularity;
  THbEaseMode = DeepBase.HB.Theme.Types.THbEaseMode;
  THbBadgeTone = DeepBase.HB.Theme.Types.THbBadgeTone;
  THbMorphMode = DeepBase.HB.Theme.Types.THbMorphMode;
  THbMorphSignalState = DeepBase.HB.Theme.Types.THbMorphSignalState;

  IHbSurfaceProvider = DeepBase.HB.Theme.Types.IHbSurfaceProvider;
  IHbThemeSettingsBridge = DeepBase.HB.Theme.Types.IHbThemeSettingsBridge;
  THbTokens = DeepBase.HB.Theme.Types.THbTokens;
  THbThemeMetadata = DeepBase.HB.Theme.Types.THbThemeMetadata;
  THbThemeDefinition = DeepBase.HB.Theme.Types.THbThemeDefinition;
  THbThemeChangeEvent = DeepBase.HB.Theme.Types.THbThemeChangeEvent;
  THbThemeChangedMessage = DeepBase.HB.Theme.Types.THbThemeChangedMessage;
  THbGranularityChangedMessage = DeepBase.HB.Theme.Types.THbGranularityChangedMessage;
  THbOverrideHook = DeepBase.HB.Theme.Types.THbOverrideHook;
  THbWindowRefreshHook = DeepBase.HB.Theme.Types.THbWindowRefreshHook;
  THbSystemAppearanceHook = DeepBase.HB.Theme.Types.THbSystemAppearanceHook;
  THbFirstUseHook = DeepBase.HB.Theme.Types.THbFirstUseHook;
  THbFontProbeFunc = DeepBase.HB.Theme.Types.THbFontProbeFunc;

const
  hdComfortable = DeepBase.HB.Theme.Types.hdComfortable;
  hdCompact = DeepBase.HB.Theme.Types.hdCompact;

  gCoarsest = DeepBase.HB.Theme.Types.gCoarsest;
  gCoarse = DeepBase.HB.Theme.Types.gCoarse;
  gMedium = DeepBase.HB.Theme.Types.gMedium;
  gFine = DeepBase.HB.Theme.Types.gFine;
  gFiner = DeepBase.HB.Theme.Types.gFiner;
  gFinest = DeepBase.HB.Theme.Types.gFinest;

  emLinear = DeepBase.HB.Theme.Types.emLinear;
  emEaseIn = DeepBase.HB.Theme.Types.emEaseIn;
  emEaseOut = DeepBase.HB.Theme.Types.emEaseOut;
  emEaseInOut = DeepBase.HB.Theme.Types.emEaseInOut;

  btNeutral = DeepBase.HB.Theme.Types.btNeutral;
  btBrand = DeepBase.HB.Theme.Types.btBrand;
  btSuccess = DeepBase.HB.Theme.Types.btSuccess;
  btWarning = DeepBase.HB.Theme.Types.btWarning;
  btDanger = DeepBase.HB.Theme.Types.btDanger;
  btChange = DeepBase.HB.Theme.Types.btChange;
  btNotice = DeepBase.HB.Theme.Types.btNotice;
  btUnresolved = DeepBase.HB.Theme.Types.btUnresolved;

  mmHorizontalBar = DeepBase.HB.Theme.Types.mmHorizontalBar;
  mmVerticalBar = DeepBase.HB.Theme.Types.mmVerticalBar;
  mmCompactBar = DeepBase.HB.Theme.Types.mmCompactBar;
  mmCapsule = DeepBase.HB.Theme.Types.mmCapsule;

  msCalm = DeepBase.HB.Theme.Types.msCalm;
  msActiveTimer = DeepBase.HB.Theme.Types.msActiveTimer;
  msGentleHint = DeepBase.HB.Theme.Types.msGentleHint;
  msAlert = DeepBase.HB.Theme.Types.msAlert;
  msSuccess = DeepBase.HB.Theme.Types.msSuccess;

  HB_DEFAULT_THEME_ID = DeepBase.HB.Theme.Types.HB_DEFAULT_THEME_ID;
  HB_DEFAULT_FONT_FAMILY = DeepBase.HB.Theme.Types.HB_DEFAULT_FONT_FAMILY;
  HB_FONT_FALLBACK_CANDIDATES: array[0..2] of string = (
    'Microsoft YaHei UI',
    'Microsoft YaHei',
    'Segoe UI'
  );

type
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
    class var FLastWarning: string;

    class procedure EnsureInitialized;
    class procedure ApplyThemeInternal(const AThemeId: string; ADensity: THbDensity;
      ASaveToSettings, AMarkExplicit: Boolean); static;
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
    class function LastWarning: string; static;
    class procedure ResetToDefaultForTest; static;
  end;

function CalculateContrastRatio(AColor1, AColor2: TAlphaColor): Double;
function RelativeLuminance(AColor: TAlphaColor): Double;
function GetHbSeedColor(const ASeed: string; const ATokens: THbTokens): TAlphaColor;
function BlendAlphaColor(AColor1, AColor2: TAlphaColor; ARatio: Single): TAlphaColor;
// HB 面统一的透明度覆盖：AAlphaOverride=0 表示沿用原色 alpha（调用面大量依赖此语义）
function HbColorWithAlpha(AColor: TAlphaColor; AAlphaOverride: Byte = 0): TAlphaColor;
// 在保留前景色相的同时，按背景与回退墨色保证 WCAG 对比度（默认正文 >= 4.5:1）
function HbEnsureContrastColor(AForeground, ABackground, AFallbackInk: TAlphaColor;
  AMinRatio: Double = 4.5): TAlphaColor;
function ResolveHbThemeAlias(const AThemeId: string): string;

implementation

uses
  {$IFDEF MSWINDOWS}
  Winapi.Windows,
  {$ENDIF}
  DeepBase.HB.Theme.Parser;

{ THbTheme.TListenerComparer / TListenerEqualityComparer }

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

{$IFOPT Q+}{$DEFINE HB_HASH_RESTORE_Q}{$Q-}{$ENDIF}
{$IFOPT R+}{$DEFINE HB_HASH_RESTORE_R}{$R-}{$ENDIF}
function THbTheme.TListenerEqualityComparer.GetHashCode(const Value: TNotifyEvent): Integer;
var
  M: TMethod;
  H: NativeUInt;
begin
  M := TMethod(Value);
  // 乘法散列依赖无符号模回绕；在下游开启 {$Q+}/{$R+} 的 Debug 构建中必须显式关闭溢出检查。
  H := (NativeUInt(M.Code) shr 3) xor (NativeUInt(M.Data) * NativeUInt(2654435761));
  Result := Integer(H xor (UInt64(H) shr 32));
end;
{$IFDEF HB_HASH_RESTORE_R}{$R+}{$UNDEF HB_HASH_RESTORE_R}{$ENDIF}
{$IFDEF HB_HASH_RESTORE_Q}{$Q+}{$UNDEF HB_HASH_RESTORE_Q}{$ENDIF}

{ THbTheme }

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
end;

class function THbTheme.ResolveFontFamily(const ACandidates: array of string; AProbeFunc: THbFontProbeFunc): string;
begin
  Result := HbResolveFontFamily(ACandidates, AProbeFunc);
end;

class function THbTheme.GetDefaultFontFamily: string;
begin
  Result := HbGetDefaultFontFamily;
end;

class procedure THbTheme.ResetDefaultFontCache;
begin
  HbResetDefaultFontCache;
  FLock.Enter;
  try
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
  Def: THbThemeDefinition;
begin
  Result := '';
  if not THbThemeJsonParser.ParseThemeFromJson(
    AJson,
    function(const AThemeId: string; out AParentDef: THbThemeDefinition): Boolean
    begin
      Result := GetTheme(AThemeId, AParentDef);
    end,
    Def) then
    Exit;

  RegisterTheme(Def);
  Result := Def.Meta.Id;
end;

class function THbTheme.GetTheme(const AThemeId: string; out ADef: THbThemeDefinition): Boolean;
var
  LResolved: string;
begin
  LResolved := ResolveHbThemeAlias(AThemeId);
  FLock.Enter;
  try
    EnsureInitialized;
    NotifyFirstUse;
    Result := FRegistry.TryGetValue(LResolved, ADef);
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
  LResolved: string;
begin
  LResolved := ResolveHbThemeAlias(AThemeId);
  TargetDensity := hdComfortable;
  FLock.Enter;
  try
    EnsureInitialized;
    NotifyFirstUse;
    if FRegistry.TryGetValue(LResolved, Def) then
      TargetDensity := Def.Meta.DefaultDensity;
  finally
    FLock.Leave;
  end;
  ApplyTheme(LResolved, TargetDensity);
end;

class procedure THbTheme.ApplyThemeInternal(const AThemeId: string; ADensity: THbDensity;
  ASaveToSettings, AMarkExplicit: Boolean);
var
  Bridge: IHbThemeSettingsBridge;
  AppliedId: string;
  LResolvedId: string;
begin
  AppliedId := '';
  Bridge := nil;
  FLock.Enter;
  try
    EnsureInitialized;
    NotifyFirstUse;
    LResolvedId := ResolveHbThemeAlias(AThemeId);
    if FRegistry.ContainsKey(LResolvedId) then
    begin
      FCurrentThemeId := LResolvedId;
      AppliedId := LResolvedId;
      FLastWarning := '';
      if AMarkExplicit then
        FHasExplicitTheme := True;
      if ASaveToSettings and (not FApplyingFromSettingsBridge) then
        Bridge := FSettingsBridgeIntf;
    end
    else
    begin
      FLastWarning := Format('[DeepBase.HB.Core] Unregistered theme id "%s" ignored; keeping "%s"',
        [AThemeId, FCurrentThemeId]);
      {$IFDEF MSWINDOWS}
      OutputDebugStringW(PWideChar(FLastWarning));
      {$ENDIF}
    end;
    FCurrentDensity := ADensity;
  finally
    FLock.Leave;
  end;

  if Assigned(Bridge) and (AppliedId <> '') then
    Bridge.SaveThemeId(AppliedId);

  BroadcastChange;
end;

class function THbTheme.LastWarning: string;
begin
  FLock.Enter;
  try
    Result := FLastWarning;
  finally
    FLock.Leave;
  end;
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
        TThreadProcedure(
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
        end));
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

function CalculateContrastRatio(AColor1, AColor2: TAlphaColor): Double;
begin
  Result := DeepBase.HB.Theme.Types.CalculateContrastRatio(AColor1, AColor2);
end;

function RelativeLuminance(AColor: TAlphaColor): Double;
begin
  Result := DeepBase.HB.Theme.Types.RelativeLuminance(AColor);
end;

function GetHbSeedColor(const ASeed: string; const ATokens: THbTokens): TAlphaColor;
begin
  Result := DeepBase.HB.Theme.Types.GetHbSeedColor(ASeed, ATokens);
end;

function BlendAlphaColor(AColor1, AColor2: TAlphaColor; ARatio: Single): TAlphaColor;
begin
  Result := DeepBase.HB.Theme.Types.BlendAlphaColor(AColor1, AColor2, ARatio);
end;

function HbColorWithAlpha(AColor: TAlphaColor; AAlphaOverride: Byte): TAlphaColor;
begin
  Result := DeepBase.HB.Theme.Types.HbColorWithAlpha(AColor, AAlphaOverride);
end;

function HbEnsureContrastColor(AForeground, ABackground, AFallbackInk: TAlphaColor;
  AMinRatio: Double): TAlphaColor;
begin
  Result := DeepBase.HB.Theme.Types.HbEnsureContrastColor(AForeground, ABackground, AFallbackInk, AMinRatio);
end;

function ResolveHbThemeAlias(const AThemeId: string): string;
var
  LKey: string;
begin
  LKey := LowerCase(Trim(AThemeId));
  if LKey = 'graphite' then Result := 'admin-graphite'
  else if (LKey = 'ink-gold') or (LKey = 'night-gold') then Result := 'huanjin-night'
  else if LKey = 'canghai-blue' then Result := 'ocean-deep'
  else if (LKey = 'indigo') or (LKey = 'light') then Result := 'deeparw-indigo'
  else if LKey = 'emerald' then Result := 'jade-emerald'
  else if LKey = 'frost' then Result := 'frost-contrast'
  else if LKey = 'rose' then Result := 'rose-clay'
  else if LKey = 'violet' then Result := 'violet-dusk'
  else Result := Trim(AThemeId);
end;

end.
