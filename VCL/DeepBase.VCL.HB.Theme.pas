{ ============================================================================
  DeepBase.VCL.HB.Theme - VCL Adapter for HB Visual Infrastructure Theme Engine

  Version: 1.0 (Delphi 13.1 on Win64)
  Description: Re-exports shared framework-agnostic DeepBase.HB.Core tokens and
               singleton engine, with Windows-specific WM_HB_THEME_CHANGED
               message constant for VCL backward compatibility.
  ============================================================================ }

unit DeepBase.VCL.HB.Theme;

interface

uses
  System.SysUtils,
  System.Classes,
  System.UITypes,
  Winapi.Windows,
  Winapi.Messages,
  DeepBase.HB.Core,
  DeepBase.VCL.HB.SystemAppearance;

const
  WM_HB_THEME_CHANGED = WM_USER + $07B1;

type
  THbDensity = DeepBase.HB.Core.THbDensity;
  THbGranularity = DeepBase.HB.Core.THbGranularity;
  THbEaseMode = DeepBase.HB.Core.THbEaseMode;
  THbTokens = DeepBase.HB.Core.THbTokens;
  THbThemeMetadata = DeepBase.HB.Core.THbThemeMetadata;
  THbThemeDefinition = DeepBase.HB.Core.THbThemeDefinition;
  THbThemeChangeEvent = DeepBase.HB.Core.THbThemeChangeEvent;
  THbThemeChangedMessage = DeepBase.HB.Core.THbThemeChangedMessage;
  THbGranularityChangedMessage = DeepBase.HB.Core.THbGranularityChangedMessage;
  THbOverrideHook = DeepBase.HB.Core.THbOverrideHook;
  THbTheme = DeepBase.HB.Core.THbTheme;

function CalculateContrastRatio(AColor1, AColor2: TAlphaColor): Double; inline;
function RelativeLuminance(AColor: TAlphaColor): Double; inline;
function AlphaColorToColor(AColor: TAlphaColor): TColor; inline;
function GetHbSeedColor(const ASeed: string; const ATokens: THbTokens): TAlphaColor; inline;
function BlendAlphaColor(AColor1, AColor2: TAlphaColor; ARatio: Single): TAlphaColor; inline;
function HbEnsureContrastColor(AForeground, ABackground, AFallbackInk: TAlphaColor;
  AMinRatio: Double = 4.5): TAlphaColor; inline;
procedure HbApplyDarkWin32Theme(AWnd: HWND; AIsDark: Boolean; AIsTopLevel: Boolean = False);
procedure HbApplyWindowChrome(AWnd: HWND; const ATokens: THbTokens);
procedure RegisterThemeOverride(const AThemeId: string; const AOverrideTokens: THbTokens); inline;
procedure RegisterThemeOverrideHook(AHook: THbOverrideHook); inline;
procedure ClearThemeOverrides; inline;
procedure RefreshOpenVclForms;

implementation

uses
  Vcl.Forms;

function AlphaColorToColor(AColor: TAlphaColor): TColor;
begin
  Result := RGB(TAlphaColorRec(AColor).R, TAlphaColorRec(AColor).G, TAlphaColorRec(AColor).B);
end;

function CalculateContrastRatio(AColor1, AColor2: TAlphaColor): Double;
begin
  Result := DeepBase.HB.Core.CalculateContrastRatio(AColor1, AColor2);
end;

function RelativeLuminance(AColor: TAlphaColor): Double;
begin
  Result := DeepBase.HB.Core.RelativeLuminance(AColor);
end;

function GetHbSeedColor(const ASeed: string; const ATokens: THbTokens): TAlphaColor;
begin
  Result := DeepBase.HB.Core.GetHbSeedColor(ASeed, ATokens);
end;

function BlendAlphaColor(AColor1, AColor2: TAlphaColor; ARatio: Single): TAlphaColor;
begin
  Result := DeepBase.HB.Core.BlendAlphaColor(AColor1, AColor2, ARatio);
end;

function HbEnsureContrastColor(AForeground, ABackground, AFallbackInk: TAlphaColor;
  AMinRatio: Double): TAlphaColor;
begin
  Result := DeepBase.HB.Core.HbEnsureContrastColor(AForeground, ABackground, AFallbackInk, AMinRatio);
end;

type
  TSetWindowThemeProc = function(hwnd: HWND; pszSubAppName: PWideChar; pszSubIdList: PWideChar): HRESULT; stdcall;
  TDwmSetWindowAttributeProc = function(hwnd: HWND; dwAttribute: DWORD; pvAttribute: Pointer; cbAttribute: DWORD): HRESULT; stdcall;
  TAllowDarkModeForWindowProc = function(hwnd: HWND; allow: BOOL): BOOL; stdcall;
  TSetPreferredAppModeProc = function(appMode: Integer): Integer; stdcall;
  TFlushMenuThemesProc = procedure; stdcall;

var
  GUxThemeTried: Boolean = False;
  GSetWindowTheme: TSetWindowThemeProc = nil;
  GAllowDarkModeForWindow: TAllowDarkModeForWindowProc = nil;
  GSetPreferredAppMode: TSetPreferredAppModeProc = nil;
  GFlushMenuThemes: TFlushMenuThemesProc = nil;
  GDwmAttrLoaded: Boolean = False;
  GDwmSetWindowAttribute: TDwmSetWindowAttributeProc = nil;

procedure EnsureDwmAttributeLoaded;
var
  ModDwm: HMODULE;
begin
  if not GDwmAttrLoaded then
  begin
    GDwmAttrLoaded := True;
    ModDwm := LoadLibraryW('dwmapi.dll');
    if ModDwm <> 0 then
      @GDwmSetWindowAttribute := GetProcAddress(ModDwm, 'DwmSetWindowAttribute');
  end;
end;

procedure HbApplyDarkWin32Theme(AWnd: HWND; AIsDark: Boolean; AIsTopLevel: Boolean);
const
  DWMWA_USE_IMMERSIVE_DARK_MODE = 20;
  APPMODE_ALLOW_DARK = 1;
  APPMODE_FORCE_LIGHT = 3;
var
  ModUx: HMODULE;
  DarkVal: BOOL;
begin
  if AWnd = 0 then
    Exit;

  if not GUxThemeTried then
  begin
    GUxThemeTried := True;
    ModUx := LoadLibraryW('uxtheme.dll');
    if ModUx <> 0 then
    begin
      @GSetWindowTheme := GetProcAddress(ModUx, 'SetWindowTheme');
      // Windows 10 1903+ undocumented ordinals required for Win32 Edit/Memo/ScrollBox dark scrollbars
      @GAllowDarkModeForWindow := GetProcAddress(ModUx, PAnsiChar(133));
      @GSetPreferredAppMode := GetProcAddress(ModUx, PAnsiChar(135));
      @GFlushMenuThemes := GetProcAddress(ModUx, PAnsiChar(136));
    end;
  end;

  if Assigned(GSetPreferredAppMode) then
  begin
    if AIsDark then
      GSetPreferredAppMode(APPMODE_ALLOW_DARK)
    else
      GSetPreferredAppMode(APPMODE_FORCE_LIGHT);
  end;
  if Assigned(GAllowDarkModeForWindow) then
    GAllowDarkModeForWindow(AWnd, AIsDark);
  if Assigned(GSetWindowTheme) then
  begin
    if AIsDark then
      GSetWindowTheme(AWnd, 'DarkMode_Explorer', nil)
    else
      GSetWindowTheme(AWnd, 'Explorer', nil);
  end;
  if Assigned(GFlushMenuThemes) then
    GFlushMenuThemes;
  SendMessageW(AWnd, WM_THEMECHANGED, 0, 0);

  if AIsTopLevel then
  begin
    EnsureDwmAttributeLoaded;
    if Assigned(GDwmSetWindowAttribute) then
    begin
      DarkVal := AIsDark;
      GDwmSetWindowAttribute(AWnd, DWMWA_USE_IMMERSIVE_DARK_MODE, @DarkVal, SizeOf(DarkVal));
    end;
  end;
end;

procedure HbApplyWindowChrome(AWnd: HWND; const ATokens: THbTokens);
const
  DWMWA_USE_IMMERSIVE_DARK_MODE = 20;
  DWMWA_BORDER_COLOR = 34;
  DWMWA_CAPTION_COLOR = 35;
  DWMWA_TEXT_COLOR = 36;
var
  DarkVal: DWORD;
  CaptionCol, TextCol, BorderCol: COLORREF;
begin
  if (AWnd = 0) or (not IsWindow(AWnd)) then
    Exit;

  EnsureDwmAttributeLoaded;
  if not Assigned(GDwmSetWindowAttribute) then
    Exit;

  if RelativeLuminance(ATokens.Surface) < 0.2 then
    DarkVal := 1
  else
    DarkVal := 0;
  CaptionCol := COLORREF(AlphaColorToColor(ATokens.SurfaceAlt));
  TextCol := COLORREF(AlphaColorToColor(ATokens.Ink));
  BorderCol := COLORREF(AlphaColorToColor(ATokens.Border));

  // Win10 / legacy DWM ignores unsupported attributes (34/35/36) via HRESULT without raising.
  GDwmSetWindowAttribute(AWnd, DWMWA_USE_IMMERSIVE_DARK_MODE, @DarkVal, SizeOf(DarkVal));
  GDwmSetWindowAttribute(AWnd, DWMWA_CAPTION_COLOR, @CaptionCol, SizeOf(CaptionCol));
  GDwmSetWindowAttribute(AWnd, DWMWA_TEXT_COLOR, @TextCol, SizeOf(TextCol));
  GDwmSetWindowAttribute(AWnd, DWMWA_BORDER_COLOR, @BorderCol, SizeOf(BorderCol));
  RedrawWindow(AWnd, nil, 0, RDW_FRAME or RDW_INVALIDATE);
end;

procedure RegisterThemeOverride(const AThemeId: string; const AOverrideTokens: THbTokens);
begin
  THbTheme.RegisterOverride(AThemeId, AOverrideTokens);
end;

procedure RegisterThemeOverrideHook(AHook: THbOverrideHook);
begin
  THbTheme.RegisterOverrideHook(AHook);
end;

procedure ClearThemeOverrides;
begin
  THbTheme.ClearOverrides;
end;

procedure RefreshOpenVclForms;
var
  I: Integer;
  Form: TCustomForm;
begin
  if Assigned(Screen) then
  begin
    for I := 0 to Screen.CustomFormCount - 1 do
    begin
      Form := Screen.CustomForms[I];
      if (Form <> nil) and Form.HandleAllocated then
      begin
        PostMessage(Form.Handle, WM_HB_THEME_CHANGED, 0, 0);
        Form.Invalidate;
      end;
    end;
  end;
end;

initialization
  THbTheme.RegisterWindowRefreshHook(RefreshOpenVclForms);
  // 系统外观协调入口经 first-use 钩子启动：主题令牌第一次被取用时宿主已就绪。
  // 不在 initialization 直接启动——非 VCL 宿主（DUnitX 控制台、CLI）链接本单元后
  // 进程启动即访问违例，一个测试都跑不到（实测：HB 段启动即崩；去掉该调用后
  // 105/105 PASS）。协调器未启动时令牌解析照常，只是不做自动适配。
  THbTheme.RegisterFirstUseHook(
    procedure
    begin
      THbSystemAppearance.EnsureStartedWhenReady;
    end);

finalization
  THbTheme.RegisterWindowRefreshHook(nil);

end.
