{ ============================================================================
  DeepBase.VCL.HB.Gpu.Api - Minimal DComp / DWM / Win32 High-Res Timer ABI (v3.1)

  Gate 0:
  1. 复用检查：现有最近邻是 VCL/DeepBase.VCL.HB.Theme.pas:EnsureDwmAttributeLoaded
     与 Winapi.D3D11/DXGI1_2/DXGI1_3/D2D1（均已核实 Delphi 13.1 缺 dcomp.dll 声明）。
  2. 不复用理由：集中封装 DirectComposition 最小 COM 虚表（按 Win10/11 SDK
     26100 dcomp.h 校验相邻重载倒序规则）、DWM 云母与 Cloak 接口、高精度等待计时器、
     安全 DLL 搜索目录及全屏探测，供 Gpu/ShellForm/Island 共用且避免重复动态加载。
  3. 落位：DeepBase/VCL/DeepBase.VCL.HB.Gpu.Api.pas（已登记入 DeepBaseVCL.dpk）。
  ============================================================================ }

unit DeepBase.VCL.HB.Gpu.Api;

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  Winapi.Windows,
  Winapi.Messages,
  Winapi.MultiMon,
  Winapi.D2D1,
  Winapi.DXGI,
  Winapi.DXGI1_2,
  Winapi.DxgiFormat,
  System.SysUtils,
  System.Math;

const
  // DWM Window Attributes (Windows 10/11 SDK)
  HB_DWMWA_USE_IMMERSIVE_DARK_MODE_19 = 19;
  HB_DWMWA_USE_IMMERSIVE_DARK_MODE    = 20;
  HB_DWMWA_CLOAK                      = 13;
  HB_DWMWA_WINDOW_CORNER_PREFERENCE   = 33;
  HB_DWMWA_BORDER_COLOR               = 34;
  HB_DWMWA_CAPTION_COLOR              = 35;
  HB_DWMWA_TEXT_COLOR                 = 36;
  HB_DWMWA_SYSTEMBACKDROP_TYPE        = 38;

  // DWM_WINDOW_CORNER_PREFERENCE
  HB_DWMWCP_DEFAULT    = 0;
  HB_DWMWCP_DONOTROUND = 1;
  HB_DWMWCP_ROUND      = 2;
  HB_DWMWCP_ROUNDSMALL = 3;

  // DWM_SYSTEMBACKDROP_TYPE (Win11 22H2+ Build >= 22621)
  HB_DWMSBT_AUTO            = 0;
  HB_DWMSBT_NONE            = 1;
  HB_DWMSBT_MAINWINDOW      = 2; // Mica
  HB_DWMSBT_TRANSIENTWINDOW = 3; // Acrylic
  HB_DWMSBT_TABBEDWINDOW    = 4; // Mica Alt

  // Window Extended Styles (ensure defined on older headers)
  HB_WS_EX_NOREDIRECTIONBITMAP = $00200000;
  HB_WS_EX_LAYERED             = $00080000;
  HB_WS_EX_TOOLWINDOW          = $00000080;
  HB_WS_EX_NOACTIVATE          = $08000000;

  // Waitable Timer High Resolution (Win10 1803+)
  HB_CREATE_WAITABLE_TIMER_HIGH_RESOLUTION = $00000002;
  HB_TIMER_ALL_ACCESS = $001F0003;

  // DLL search directory safety (Win8+ / KB2533623)
  HB_LOAD_LIBRARY_SEARCH_APPLICATION_DIR = $00000200;
  HB_LOAD_LIBRARY_SEARCH_SYSTEM32        = $00000800;
  HB_LOAD_WITH_ALTERED_SEARCH_PATH       = $00000008;

  // Shell notification state (fullscreen detection)
  HB_QUNS_NOT_PRESENT             = 1;
  HB_QUNS_BUSY                    = 2;
  HB_QUNS_RUNNING_D3D_FULL_SCREEN = 3;
  HB_QUNS_PRESENTATION_MODE       = 4;
  HB_QUNS_ACCEPTS_NOTIFICATIONS   = 5;
  HB_QUNS_QUIET_TIME              = 6;
  HB_QUNS_APP                     = 7;

  // DirectComposition IIDs (Windows SDK 10.0.26100.0 dcomp.h)
  IID_IDCompositionDevice2: TGUID = '{75F6468D-1B8E-447C-9BC6-75FEA80B5B25}';
  IID_IDCompositionDesktopDevice: TGUID = '{5F4633FE-1E08-4CB8-8C75-CE24333F5602}';
  IID_IDCompositionTarget: TGUID = '{EACDD04C-117E-4E17-88F4-D1B12B0E3D89}';
  IID_IDCompositionVisual: TGUID = '{4D93059D-097B-4651-9A60-F0F25116E2F3}';
  IID_IDCompositionVisual2: TGUID = '{E8DE1639-4331-4B26-BC5F-6A321D347A85}';

  // App frame message (coalesced by atomic flag)
  WM_HB_SHELL_FRAME = WM_APP + $04A1;

type
  // DirectComposition minimal COM ABI.
  // MSVC++ places adjacent overloaded virtual methods in REVERSE declaration order!
  IDCompositionVisual = interface(IUnknown)
    ['{4D93059D-097B-4651-9A60-F0F25116E2F3}']
    // 0: SetOffsetX(IDCompositionAnimation*)  1: SetOffsetX(float)
    function SetOffsetX_Anim(animation: IUnknown): HRESULT; stdcall;
    function SetOffsetX(offsetX: Single): HRESULT; stdcall;
    // 2: SetOffsetY(IDCompositionAnimation*)  3: SetOffsetY(float)
    function SetOffsetY_Anim(animation: IUnknown): HRESULT; stdcall;
    function SetOffsetY(offsetY: Single): HRESULT; stdcall;
    // 4: SetTransform(IDCompositionTransform*)  5: SetTransform(const D2D_MATRIX_3X2_F&)
    function SetTransform_Obj(transform: IUnknown): HRESULT; stdcall;
    function SetTransform(const matrix: TD2DMatrix3x2F): HRESULT; stdcall;
    // 6..9
    function SetTransformParent(visual: IDCompositionVisual): HRESULT; stdcall;
    function SetEffect(effect: IUnknown): HRESULT; stdcall;
    function SetBitmapInterpolationMode(interpolationMode: DWORD): HRESULT; stdcall;
    function SetBorderMode(borderMode: DWORD): HRESULT; stdcall;
    // 10: SetClip(IDCompositionClip*)  11: SetClip(const D2D_RECT_F&)
    function SetClip_Obj(clip: IUnknown): HRESULT; stdcall;
    function SetClip(const rect: TD2DRectF): HRESULT; stdcall;
    // 12..16
    function SetContent(content: IUnknown): HRESULT; stdcall;
    function AddVisual(visual: IDCompositionVisual; insertAbove: BOOL;
      referenceVisual: IDCompositionVisual): HRESULT; stdcall;
    function RemoveVisual(visual: IDCompositionVisual): HRESULT; stdcall;
    function RemoveAllVisuals: HRESULT; stdcall;
    function SetCompositeMode(compositeMode: DWORD): HRESULT; stdcall;
  end;

  IDCompositionVisual2 = interface(IDCompositionVisual)
    ['{E8DE1639-4331-4B26-BC5F-6A321D347A85}']
    function SetOpacityMode(mode: DWORD): HRESULT; stdcall;
    function SetBackFaceVisibility(visibility: DWORD): HRESULT; stdcall;
  end;

  IDCompositionTarget = interface(IUnknown)
    ['{EACDD04C-117E-4E17-88F4-D1B12B0E3D89}']
    function SetRoot(visual: IDCompositionVisual): HRESULT; stdcall;
  end;

  TDCompositionFrameStatistics = record
    lastFrameTime: Int64;
    currentCompositionRateNumerator: Cardinal;
    currentCompositionRateDenominator: Cardinal;
    currentTime: Int64;
    timeFrequency: Int64;
    nextEstimatedFrameTime: Int64;
  end;

  IDCompositionDevice2 = interface(IUnknown)
    ['{75F6468D-1B8E-447C-9BC6-75FEA80B5B25}']
    function Commit: HRESULT; stdcall;
    function WaitForCommitCompletion: HRESULT; stdcall;
    function GetFrameStatistics(out statistics: TDCompositionFrameStatistics): HRESULT; stdcall;
    function CreateVisual(out visual: IDCompositionVisual2): HRESULT; stdcall;
    function CreateSurfaceFactory(renderingDevice: IUnknown; out surfaceFactory: IUnknown): HRESULT; stdcall;
    function CreateSurface(width, height: Cardinal; pixelFormat: DXGI_FORMAT;
      alphaMode: DXGI_ALPHA_MODE; out surface: IUnknown): HRESULT; stdcall;
    function CreateVirtualSurface(initialWidth, initialHeight: Cardinal;
      pixelFormat: DXGI_FORMAT; alphaMode: DXGI_ALPHA_MODE; out virtualSurface: IUnknown): HRESULT; stdcall;
    function CreateTranslateTransform(out translateTransform: IUnknown): HRESULT; stdcall;
    function CreateScaleTransform(out scaleTransform: IUnknown): HRESULT; stdcall;
    function CreateRotateTransform(out rotateTransform: IUnknown): HRESULT; stdcall;
    function CreateSkewTransform(out skewTransform: IUnknown): HRESULT; stdcall;
    function CreateMatrixTransform(out matrixTransform: IUnknown): HRESULT; stdcall;
    function CreateTransformGroup(transforms: Pointer; elements: Cardinal;
      out transformGroup: IUnknown): HRESULT; stdcall;
    function CreateTranslateTransform3D(out translateTransform3D: IUnknown): HRESULT; stdcall;
    function CreateScaleTransform3D(out scaleTransform3D: IUnknown): HRESULT; stdcall;
    function CreateRotateTransform3D(out rotateTransform3D: IUnknown): HRESULT; stdcall;
    function CreateMatrixTransform3D(out matrixTransform3D: IUnknown): HRESULT; stdcall;
    function CreateTransform3DGroup(transforms3D: Pointer; elements: Cardinal;
      out transform3DGroup: IUnknown): HRESULT; stdcall;
    function CreateEffectGroup(out effectGroup: IUnknown): HRESULT; stdcall;
    function CreateRectangleClip(out clip: IUnknown): HRESULT; stdcall;
    function CreateAnimation(out animation: IUnknown): HRESULT; stdcall;
  end;

  IDCompositionDesktopDevice = interface(IDCompositionDevice2)
    ['{5F4633FE-1E08-4CB8-8C75-CE24333F5602}']
    function CreateTargetForHwnd(hwnd: HWND; topmost: BOOL;
      out target: IDCompositionTarget): HRESULT; stdcall;
    function CreateSurfaceFromHandle(handle: THandle; out surface: IUnknown): HRESULT; stdcall;
    function CreateSurfaceFromHwnd(hwnd: HWND; out surface: IUnknown): HRESULT; stdcall;
  end;

  THbMargins = record
    cxLeftWidth: Integer;
    cxRightWidth: Integer;
    cyTopHeight: Integer;
    cyBottomHeight: Integer;
  end;

procedure HbMaskFpuExceptions;
function HbGetWindowsBuildNumber: Cardinal;
function HbIsWin11MicaCapable: Boolean;
function HbIsSystemTransparencyEnabled: Boolean;
function HbIsSystemHighContrastEnabled: Boolean;
function HbIsReduceMotionEnabled: Boolean;
function HbIsPowerSaverOrBattery: Boolean;
function HbIsFullscreenAppActive: Boolean;
function HbGetMonitorRefreshHz(AWnd: HWND): Integer;
function HbComputeTargetRefreshHz(AMonitorHz: Integer; ABatteryMode: Boolean): Integer;
function HbSetDefaultDllDirectoriesSafe: Boolean;

function HbDCompositionCreateDevice2(ARenderingDevice: IUnknown;
  const AIID: TGUID; out ADevice): HRESULT;
function HbDwmSetWindowAttribute(AWnd: HWND; AAttr: DWORD;
  APtr: Pointer; ASize: DWORD): HRESULT;
function HbDwmExtendFrameAllClient(AWnd: HWND): HRESULT;
function HbDwmCloakWindow(AWnd: HWND; ACloak: Boolean): HRESULT;
function HbDwmConfigureBackdrop(AWnd: HWND; AIsDark, AUseMica: Boolean;
  ACornerPref: DWORD = HB_DWMWCP_ROUND): HRESULT;

function HbCreateHighResWaitableTimer(out AIsHighRes: Boolean): THandle;
function HbGetWindowDpiSafe(AWnd: HWND): Integer;
function HbGetSystemMetricsForDpiSafe(AIndex, ADpi: Integer): Integer;
function HbAutoHideTaskbarEdgeMask(AWnd: HWND): Cardinal;
function HbProcessSupportsChildLayeredWindows: Boolean;

implementation

uses
  System.Win.Registry,
  Winapi.ShellAPI;

type
  TDCompositionCreateDevice2Fn = function(renderingDevice: IUnknown;
    const iid: TGUID; out dcompositionDevice): HRESULT; stdcall;
  TDwmSetWindowAttributeFn = function(hwnd: HWND; dwAttribute: DWORD;
    pvAttribute: Pointer; cbAttribute: DWORD): HRESULT; stdcall;
  TDwmExtendFrameIntoClientAreaFn = function(hwnd: HWND;
    const pMarInset: THbMargins): HRESULT; stdcall;
  TCreateWaitableTimerExWFn = function(lpTimerAttributes: PSecurityAttributes;
    lpTimerName: PWideChar; dwFlags: DWORD; dwDesiredAccess: DWORD): THandle; stdcall;
  TSetDefaultDllDirectoriesFn = function(DirectoryFlags: DWORD): BOOL; stdcall;
  TGetDpiForWindowFn = function(hwnd: HWND): UINT; stdcall;
  TGetSystemMetricsForDpiFn = function(nIndex: Integer; dpi: UINT): Integer; stdcall;
  TSHQueryUserNotificationStateFn = function(out pquns: Integer): HRESULT; stdcall;
  TRtlGetVersionFn = function(var lpVersionInformation: TOSVersionInfoW): LONG; stdcall;

var
  GInitDone: Boolean = False;
  GDCompCreate2: TDCompositionCreateDevice2Fn = nil;
  GDwmSetAttr: TDwmSetWindowAttributeFn = nil;
  GDwmExtend: TDwmExtendFrameIntoClientAreaFn = nil;
  GCreateWaitableTimerExW: TCreateWaitableTimerExWFn = nil;
  GSetDefaultDllDirs: TSetDefaultDllDirectoriesFn = nil;
  GGetDpiForWindow: TGetDpiForWindowFn = nil;
  GGetSystemMetricsForDpi: TGetSystemMetricsForDpiFn = nil;
  GSHQueryNotifState: TSHQueryUserNotificationStateFn = nil;
  GCachedBuildNumber: Cardinal = 0;

procedure EnsureProcsLoaded;
var
  HMod: HMODULE;
begin
  if GInitDone then
    Exit;
  GInitDone := True;

  HMod := LoadLibraryW('dcomp.dll');
  if HMod <> 0 then
    @GDCompCreate2 := GetProcAddress(HMod, 'DCompositionCreateDevice2');

  HMod := LoadLibraryW('dwmapi.dll');
  if HMod <> 0 then
  begin
    @GDwmSetAttr := GetProcAddress(HMod, 'DwmSetWindowAttribute');
    @GDwmExtend := GetProcAddress(HMod, 'DwmExtendFrameIntoClientArea');
  end;

  HMod := GetModuleHandleW('kernel32.dll');
  if HMod <> 0 then
  begin
    @GCreateWaitableTimerExW := GetProcAddress(HMod, 'CreateWaitableTimerExW');
    @GSetDefaultDllDirs := GetProcAddress(HMod, 'SetDefaultDllDirectories');
  end;

  HMod := GetModuleHandleW('user32.dll');
  if HMod <> 0 then
  begin
    @GGetDpiForWindow := GetProcAddress(HMod, 'GetDpiForWindow');
    @GGetSystemMetricsForDpi := GetProcAddress(HMod, 'GetSystemMetricsForDpi');
  end;

  HMod := LoadLibraryW('shell32.dll');
  if HMod <> 0 then
    @GSHQueryNotifState := GetProcAddress(HMod, 'SHQueryUserNotificationState');
end;

procedure HbMaskFpuExceptions;
begin
  SetExceptionMask([exInvalidOp, exDenormalized, exZeroDivide, exOverflow,
    exUnderflow, exPrecision]);
end;

function HbGetWindowsBuildNumber: Cardinal;
var
  HMod: HMODULE;
  RtlGetVer: TRtlGetVersionFn;
  Info: TOSVersionInfoW;
begin
  if GCachedBuildNumber <> 0 then
    Exit(GCachedBuildNumber);
  GCachedBuildNumber := 0;
  HMod := GetModuleHandleW('ntdll.dll');
  if HMod <> 0 then
  begin
    @RtlGetVer := GetProcAddress(HMod, 'RtlGetVersion');
    if Assigned(RtlGetVer) then
    begin
      FillChar(Info, SizeOf(Info), 0);
      Info.dwOSVersionInfoSize := SizeOf(Info);
      if RtlGetVer(Info) = 0 then
        GCachedBuildNumber := Info.dwBuildNumber;
    end;
  end;
  Result := GCachedBuildNumber;
end;

function HbIsWin11MicaCapable: Boolean;
begin
  Result := (HbGetWindowsBuildNumber >= 22621) and (GetSystemMetrics(SM_REMOTESESSION) = 0);
end;

function HbIsSystemTransparencyEnabled: Boolean;
var
  Reg: TRegistry;
begin
  Result := True;
  if GetSystemMetrics(SM_REMOTESESSION) <> 0 then
    Exit(False);
  Reg := TRegistry.Create(KEY_READ);
  try
    Reg.RootKey := HKEY_CURRENT_USER;
    if Reg.OpenKeyReadOnly('\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize') then
    begin
      if Reg.ValueExists('EnableTransparency') then
        Result := Reg.ReadInteger('EnableTransparency') <> 0;
    end;
  except
    Result := True;
  end;
  Reg.Free;
end;

function HbIsSystemHighContrastEnabled: Boolean;
var
  HC: THighContrastW;
begin
  FillChar(HC, SizeOf(HC), 0);
  HC.cbSize := SizeOf(HC);
  if SystemParametersInfoW(SPI_GETHIGHCONTRAST, SizeOf(HC), @HC, 0) then
    Result := (HC.dwFlags and HCF_HIGHCONTRASTON) <> 0
  else
    Result := False;
end;

function HbIsReduceMotionEnabled: Boolean;
var
  AnimOn: BOOL;
begin
  AnimOn := True;
  if SystemParametersInfoW(SPI_GETCLIENTAREAANIMATION, 0, @AnimOn, 0) then
    Result := not AnimOn
  else
    Result := False;
end;

function HbIsPowerSaverOrBattery: Boolean;
var
  PS: TSystemPowerStatus;
begin
  FillChar(PS, SizeOf(PS), 0);
  if GetSystemPowerStatus(PS) then
    Result := (PS.ACLineStatus = 0) or (PS.Reserved1 = 1)
  else
    Result := False;
end;

function HbIsFullscreenAppActive: Boolean;
var
  State: Integer;
begin
  EnsureProcsLoaded;
  Result := False;
  if Assigned(GSHQueryNotifState) then
  begin
    if Succeeded(GSHQueryNotifState(State)) then
      Result := State in [HB_QUNS_BUSY, HB_QUNS_RUNNING_D3D_FULL_SCREEN,
        HB_QUNS_PRESENTATION_MODE];
  end;
end;

function HbGetMonitorRefreshHz(AWnd: HWND): Integer;
const
  HB_ENUM_CURRENT_SETTINGS = DWORD(-1);
var
  Mon: HMONITOR;
  MI: TMonitorInfoExW;
  DM: TDeviceModeW;
begin
  Result := 60;
  Mon := MonitorFromWindow(AWnd, MONITOR_DEFAULTTONEAREST);
  if Mon = 0 then
    Exit;
  FillChar(MI, SizeOf(MI), 0);
  MI.cbSize := SizeOf(MI);
  if not GetMonitorInfoW(Mon, @MI) then
    Exit;
  FillChar(DM, SizeOf(DM), 0);
  DM.dmSize := SizeOf(DM);
  if EnumDisplaySettingsW(PWideChar(@MI.szDevice[0]), HB_ENUM_CURRENT_SETTINGS, DM) then
  begin
    if DM.dmDisplayFrequency >= 30 then
      Result := Integer(DM.dmDisplayFrequency);
  end;
end;

function HbComputeTargetRefreshHz(AMonitorHz: Integer; ABatteryMode: Boolean): Integer;
var
  Divisor: Integer;
begin
  if AMonitorHz < 30 then
    AMonitorHz := 60;
  if ABatteryMode then
  begin
    if AMonitorHz > 60 then
      Exit(60);
    Exit(AMonitorHz);
  end;
  // 144Hz 及以下严格跟随刷新率，超过 144Hz 取整数分频避免抖动
  if AMonitorHz <= 144 then
    Result := AMonitorHz
  else
  begin
    Divisor := Ceil(AMonitorHz / 120.0);
    if Divisor < 1 then
      Divisor := 1;
    Result := Max(60, AMonitorHz div Divisor);
  end;
end;

function HbSetDefaultDllDirectoriesSafe: Boolean;
begin
  EnsureProcsLoaded;
  if Assigned(GSetDefaultDllDirs) then
    Result := GSetDefaultDllDirs(HB_LOAD_LIBRARY_SEARCH_APPLICATION_DIR or
      HB_LOAD_LIBRARY_SEARCH_SYSTEM32)
  else
    Result := False;
end;

function HbDCompositionCreateDevice2(ARenderingDevice: IUnknown;
  const AIID: TGUID; out ADevice): HRESULT;
begin
  Pointer(ADevice) := nil;
  EnsureProcsLoaded;
  if not Assigned(GDCompCreate2) then
    Exit(E_NOTIMPL);
  Result := GDCompCreate2(ARenderingDevice, AIID, ADevice);
end;

function HbDwmSetWindowAttribute(AWnd: HWND; AAttr: DWORD;
  APtr: Pointer; ASize: DWORD): HRESULT;
begin
  EnsureProcsLoaded;
  if (AWnd = 0) or (not Assigned(GDwmSetAttr)) then
    Exit(E_FAIL);
  Result := GDwmSetAttr(AWnd, AAttr, APtr, ASize);
end;

function HbDwmExtendFrameAllClient(AWnd: HWND): HRESULT;
var
  M: THbMargins;
begin
  EnsureProcsLoaded;
  if (AWnd = 0) or (not Assigned(GDwmExtend)) then
    Exit(E_FAIL);
  M.cxLeftWidth := -1;
  M.cxRightWidth := -1;
  M.cyTopHeight := -1;
  M.cyBottomHeight := -1;
  Result := GDwmExtend(AWnd, M);
end;

function HbDwmCloakWindow(AWnd: HWND; ACloak: Boolean): HRESULT;
var
  Val: BOOL;
begin
  Val := ACloak;
  Result := HbDwmSetWindowAttribute(AWnd, HB_DWMWA_CLOAK, @Val, SizeOf(Val));
end;

function HbDwmConfigureBackdrop(AWnd: HWND; AIsDark, AUseMica: Boolean;
  ACornerPref: DWORD): HRESULT;
var
  DarkVal, BackdropVal, CornerVal: DWORD;
  HR: HRESULT;
begin
  if AWnd = 0 then
    Exit(E_INVALIDARG);
  if AIsDark then
    DarkVal := 1
  else
    DarkVal := 0;
  // 先试属性 20，不支持时回退 Win10 1809/1903 属性 19
  HR := HbDwmSetWindowAttribute(AWnd, HB_DWMWA_USE_IMMERSIVE_DARK_MODE,
    @DarkVal, SizeOf(DarkVal));
  if Failed(HR) then
    HbDwmSetWindowAttribute(AWnd, HB_DWMWA_USE_IMMERSIVE_DARK_MODE_19,
      @DarkVal, SizeOf(DarkVal));

  CornerVal := ACornerPref;
  HbDwmSetWindowAttribute(AWnd, HB_DWMWA_WINDOW_CORNER_PREFERENCE,
    @CornerVal, SizeOf(CornerVal));

  if AUseMica then
    BackdropVal := HB_DWMSBT_MAINWINDOW
  else
    BackdropVal := HB_DWMSBT_NONE;
  Result := HbDwmSetWindowAttribute(AWnd, HB_DWMWA_SYSTEMBACKDROP_TYPE,
    @BackdropVal, SizeOf(BackdropVal));
end;

function HbCreateHighResWaitableTimer(out AIsHighRes: Boolean): THandle;
begin
  EnsureProcsLoaded;
  AIsHighRes := False;
  if Assigned(GCreateWaitableTimerExW) then
  begin
    Result := GCreateWaitableTimerExW(nil, nil,
      HB_CREATE_WAITABLE_TIMER_HIGH_RESOLUTION, HB_TIMER_ALL_ACCESS);
    if Result <> 0 then
    begin
      AIsHighRes := True;
      Exit;
    end;
  end;
  Result := CreateWaitableTimerW(nil, False, nil);
end;

function HbGetWindowDpiSafe(AWnd: HWND): Integer;
var
  DC: HDC;
begin
  EnsureProcsLoaded;
  if (AWnd <> 0) and Assigned(GGetDpiForWindow) then
  begin
    Result := Integer(GGetDpiForWindow(AWnd));
    if Result > 0 then
      Exit;
  end;
  DC := GetDC(0);
  if DC <> 0 then
  begin
    Result := GetDeviceCaps(DC, LOGPIXELSX);
    ReleaseDC(0, DC);
  end
  else
    Result := 96;
  if Result <= 0 then
    Result := 96;
end;

function HbGetSystemMetricsForDpiSafe(AIndex, ADpi: Integer): Integer;
begin
  EnsureProcsLoaded;
  if Assigned(GGetSystemMetricsForDpi) then
    Result := GGetSystemMetricsForDpi(AIndex, Cardinal(ADpi))
  else
    Result := MulDiv(GetSystemMetrics(AIndex), ADpi, 96);
end;

function HbAutoHideTaskbarEdgeMask(AWnd: HWND): Cardinal;
const
  ABM_GETAUTOHIDEBAREX = $0000000B;
  Edges: array[0..3] of Cardinal = (ABE_LEFT, ABE_TOP, ABE_RIGHT, ABE_BOTTOM);
var
  ABD: TAppBarData;
  Mon: HMONITOR;
  MI: TMonitorInfo;
  I: Integer;
begin
  Result := 0;
  Mon := MonitorFromWindow(AWnd, MONITOR_DEFAULTTONEAREST);
  if Mon = 0 then
    Exit;
  FillChar(MI, SizeOf(MI), 0);
  MI.cbSize := SizeOf(MI);
  if not GetMonitorInfoW(Mon, @MI) then
    Exit;
  for I := 0 to 3 do
  begin
    FillChar(ABD, SizeOf(ABD), 0);
    ABD.cbSize := SizeOf(ABD);
    ABD.uEdge := Edges[I];
    ABD.rc := MI.rcMonitor;
    if SHAppBarMessage(ABM_GETAUTOHIDEBAREX, ABD) <> 0 then
      Result := Result or (Cardinal(1) shl I);
  end;
end;

var
  GChildLayeredChecked: Boolean = False;
  GChildLayeredOk: Boolean = False;

function HbProcessSupportsChildLayeredWindows: Boolean;
var
  ParentW, ChildW: HWND;
begin
  if GChildLayeredChecked then
    Exit(GChildLayeredOk);
  GChildLayeredChecked := True;
  GChildLayeredOk := False;
  ParentW := CreateWindowExW(HB_WS_EX_TOOLWINDOW, 'STATIC', '', WS_POPUP,
    0, 0, 4, 4, 0, 0, HInstance, nil);
  if ParentW <> 0 then
  begin
    try
      ChildW := CreateWindowExW(HB_WS_EX_LAYERED, 'STATIC', '', WS_CHILD,
        0, 0, 2, 2, ParentW, 0, HInstance, nil);
      if ChildW <> 0 then
      begin
        GChildLayeredOk := True;
        DestroyWindow(ChildW);
      end;
    finally
      DestroyWindow(ParentW);
    end;
  end;
  SetLastError(0);
  Result := GChildLayeredOk;
end;

end.
