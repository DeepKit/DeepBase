{ ===========================================================================
  DeepBase.VCL.HB.SystemAppearance - HB 主题基础层的唯一系统外观协调入口

  Description: 把 Windows 系统外观（当前实现：系统高对比）适配到 HB 语义令牌的
               唯一入口。业务应用不得各自监听 WM_SETTINGCHANGE / WM_THEMECHANGED，
               也不得自行读取系统颜色派生令牌——那会造成第二套系统外观适配。

  职责边界：
    * 只读系统状态，绝不写系统状态。本单元不调用 SPI_SETHIGHCONTRAST，
      不触碰用户的高对比开关；开关归操作系统与用户。
    * 令牌解析仍以 THbTheme.Tokens 为唯一真相源；本单元通过
      THbTheme.RegisterSystemAppearanceHook 提供的独立占位接入解析末端，
      因此系统外观永远压过用户主题与业务覆盖，关闭时摘掉钩子即还原。
    * 已注册控件的重绘统一走 THbTheme.BroadcastChange（令牌修订号递增 +
      监听回调 + TMessageManager 广播 + 窗口刷新钩子），不在本单元另建一套通知。

  幂等约定：
    * 每次协调都以 SPI_GETHIGHCONTRAST 的权威读数为唯一判据，消息内容
      （lParam 指向的节名）从不作为状态来源，因此重复消息与乱序消息都是空转。
    * 查询失败 ⇒ 状态未知 ⇒ 不应用也不撤回，绝不用上一次的已知值冒充已完成切换。
    * 线程约定：主 UI 线程。非主线程调用会被派遣回主线程执行。
  ============================================================================ }

unit DeepBase.VCL.HB.SystemAppearance;

interface

uses
  System.SysUtils,
  System.Classes,
  System.UITypes,
  Winapi.Windows,
  Winapi.Messages,
  DeepBase.HB.Core,
  // Application/HookMainWindow 属于 VCL 宿主；协调器被非 VCL 宿主链接时退化为只有
  // 自有消息窗口一条路径，功能不因缺少 Application 而报错。
  Vcl.Forms;

const
  /// <summary>
  /// 稳定窗长度（毫秒）。相反读数必须从首次出现起持续这么久才被采纳为真实转移。
  /// 提至 interface：审计器需要用它推进注入时钟，且它本身是契约的一部分。
  /// </summary>
  HC_STABILITY_WINDOW_MS = 2000;

type
  /// <summary>系统高对比的权威状态。hcmUnknown 表示这一轮读不出来，不是"关闭"。</summary>
  THbHighContrastMode = (hcmUnknown, hcmOff, hcmOn);

  /// <summary>系统深浅色模式读数。</summary>
  THbSystemDarkMode = (sdmUnknown, sdmLight, sdmDark);

  /// <summary>系统深浅色模式读取 seam（仅用于自动化单测）。</summary>
  THbSystemDarkModeReader = reference to function: THbSystemDarkMode;

  /// <summary>
  /// 系统状态读取 seam。生产端读 SPI_GETHIGHCONTRAST；测试端注入脚本序列，
  /// 因此自动化完全不触碰操作系统设置。
  /// </summary>
  THbSystemModeReader = reference to function: THbHighContrastMode;

  /// <summary>
  /// 系统颜色读取 seam。返回 HB 关注的三个索引处的 COLORREF，供调色板指纹使用。
  /// </summary>
  THbSystemColorReader = reference to function(AIndex: Integer): COLORREF;

  /// <summary>
  /// 单调时钟 seam。返回毫秒。测试端用它驱动"稳定窗"而不做真实 sleep，
  /// 因此反例可以在零等待内复现。
  /// </summary>
  THbMonotonicClockMs = reference to function: UInt64;

  /// <summary>
  /// 消息投递 seam。生产端由消息窗口/主窗口钩子触发；测试端直接调用，
  /// 因此不需要创建任何窗口就能驱动状态机。
  /// </summary>
  THbSettingChangeNotify = reference to procedure;

  /// <summary>协调器的可观测计数。审计只读这些数，不修改任何产品路径。</summary>
  THbSystemAppearanceDiagnostics = record
    Started: Boolean;
    MessageWindow: HWND;
    WindowCreations: Integer;
    CoordinationPasses: Integer;
    QueryFailures: Integer;
    NoOpPasses: Integer;
    AppliedTransitions: Integer;
    PaletteRedrives: Integer;
    AppliedMode: THbHighContrastMode;
    UserThemeIdAtApply: string;
    LastError: string;
    /// <summary>进入稳定窗待决状态的次数（一次延迟复核安排一次）。</summary>
    PendingConfirmations: Integer;
    /// <summary>稳定窗内被判定为"瞬时抖动"而丢弃的候选读数次数。</summary>
    RejectedTransients: Integer;
    /// <summary>已安排的延迟复核次数（每次待决一次，稳定态不轮询）。</summary>
    ScheduledRechecks: Integer;
    /// <summary>测试端注入的时钟当前读数，便于审计核对时序。</summary>
    InjectedClockMs: UInt64;
    /// <summary>测试端注入的读取序列是否仍有余量。</summary>
    InjectedReadsRemaining: Integer;
  end;

  THbSystemAppearance = class
  private
    class function ReadSystemMode: THbHighContrastMode; static;
    class function PaletteStamp: TArray<COLORREF>; static;
    class function StampMatches: Boolean; static;
    class procedure RememberStamp; static;
    class procedure DeriveHighContrastTokens(var ATokens: THbTokens); static;
    class procedure ApplyHighContrast; static;
    class procedure RestoreUserAppearance; static;
    class procedure EnsureMessageWindow; static;
    class procedure DestroyMessageWindow; static;
    /// <summary>稳定窗：相反读数必须持续到窗尾才采纳。返回是否已稳定。</summary>
    class function StabilityWindowElapsed: Boolean; static;
    class function NowMs: UInt64; static;
    class procedure ScheduleDelayedRecheck; static;
    class procedure CancelDelayedRecheck; static;
  public
    class procedure EnsureStarted; static;
    class procedure EnsureStopped; static;

    /// <summary>唯一协调入口：读权威系统状态，按需应用/撤回/空转。</summary>
    class procedure Coordinate; static;

    /// <summary>
    /// 安装测试 seam。四个参数都可为 nil：nil 表示该维度继续走生产端实现。
    /// 安装后协调器完全不碰操作系统，测试端用脚本序列驱动。
    /// </summary>
    class procedure InstallTestSeams(AModeReader: THbSystemModeReader;
      AColorReader: THbSystemColorReader; AClockMs: THbMonotonicClockMs;
      ANotify: THbSettingChangeNotify); static;
    /// <summary>卸下测试 seam，恢复生产端实现。</summary>
    class procedure RemoveTestSeams; static;
    /// <summary>
    /// 在宿主已就绪的时机启动协调器。Theme 的 first-use 钩子调用它：那意味着主题
    /// 令牌第一次被取用。若宿主已通过 MarkHostRunning 声明进入消息循环，则真正启动；
    /// 否则只登记意图，等 MarkHostRunning 到来。控制台测试宿主与 CLI 不调用
    /// MarkHostRunning，因此协调器在那里保持未启动，不会在进程启动阶段建窗口。
    /// </summary>
    class procedure EnsureStartedWhenReady; static;
    /// <summary>
    /// 由 VCL 宿主在 Application.Run 之前调用，声明"本宿主有消息循环"。
    /// 调用后 EnsureStartedWhenReady 才真正启动协调器。
    /// </summary>
    class procedure MarkHostRunning; static;
    /// <summary>
    /// 测试端专用：把协调器重置到"未启动、未应用、无待决"的干净状态，并清零计数。
    /// 不碰操作系统、不恢复用户主题（那正是反例之间要隔离的东西）。
    /// </summary>
    class procedure ResetForTest; static;
    /// <summary>推进注入时钟并触发一次延迟复核（测试端专用，不碰操作系统）。</summary>
    class procedure FireDelayedRecheck; static;

    /// <summary>当前已应用的外观模式（不是系统读数；两者可能不同，例如查询失败时）。</summary>
    class function Mode: THbHighContrastMode; static;
    /// <summary>系统的权威读数。查询失败返回 hcmUnknown。</summary>
    class function SystemMode: THbHighContrastMode; static;
    class function UserThemeIdAtApply: string; static;
    class function Diagnostics: THbSystemAppearanceDiagnostics; static;

    /// <summary>
    /// 测试 seam：仅强制"读取系统状态"这一步失败，用于查询失败反例。它不触碰
    /// 应用/撤回路径、消息路由或任何控件，也不改变系统状态本身。
    /// </summary>
    class procedure SetQueryFailureForTest(AFail: Boolean); static;

    /// <summary>读取系统当前深浅色偏好（AppsUseLightTheme）。</summary>
    class function ReadSystemDarkMode: THbSystemDarkMode; static;
    /// <summary>开启/关闭跟随系统深浅色联动（仅对已配对主题如 ios-light/ios-dark 生效）。</summary>
    class procedure SetFollowSystemDarkMode(AEnabled: Boolean); static;
    class function FollowSystemDarkMode: Boolean; static;
    class procedure InstallDarkModeSeam(AReader: THbSystemDarkModeReader); static;
    class function CoordinateDarkMode: Boolean; static;
  end;

implementation

const
  HC_WINDOW_CLASS = 'DeepBaseHbSystemAppearanceWindow';
  // 状态未变时的最小协调间隔（毫秒）。批量创建顶层窗口会让每个窗口都触发一次
  // WM_SETTINGCHANGE；没有这条节流，生命周期基准会被自己的窗口创建拖慢一个数量级。
  HC_MIN_COORDINATE_INTERVAL_MS = 250;
  // 稳定窗到尾时的一次性复核定时器 ID。窗内只会有一个，到点即取消。
  HC_RECHECK_TIMER_ID = 2;
  // 自愈定时器：低频巡检自有消息窗口是否仍存活，被外部销毁则重建并补一次协调。
  HC_SELFHEAL_TIMER_ID = 3;
  HC_SELFHEAL_INTERVAL_MS = 5000;
  // 调色板指纹取这三项：它们决定整套派生的形态（表面/墨色/强调色），
  // 任一变化都必须重新派生，否则用户在高对比开启时换一套高对比主题不会生效。
  StampColorIndex: array[0..2] of Integer = (COLOR_WINDOW, COLOR_WINDOWTEXT, COLOR_HIGHLIGHT);

var
  GStarted: Boolean = False;
  GWindow: HWND = 0;
  GClassAtom: Word = 0;
  GMode: THbHighContrastMode = hcmUnknown;
  GUserThemeIdAtApply: string = '';
  GDerived: THbTokens;
  GDerivedValid: Boolean = False;
  GStamp: array[0..2] of COLORREF;
  GStampValid: Boolean = False;
  GCoordinationPasses: Integer = 0;
  GQueryFailures: Integer = 0;
  GNoOpPasses: Integer = 0;
  GAppliedTransitions: Integer = 0;
  GPaletteRedrives: Integer = 0;
  GWindowCreations: Integer = 0;
  GLastError: string = '';
  GInjectQueryFailure: Boolean = False;
  // Coordinate 的重入守卫：BroadcastChange 同步回调监听者，监听者可能再进 Coordinate。
  GInCoordinate: Boolean = False;
  // 消息窗口被外部销毁后由窗口过程置位；Coordinate/EnsureMessageWindow 见到它就重建窗口。
  GSelfHealPending: Boolean = False;
  // 上一次真正读取系统状态的时刻，用于状态未变时的节流。
  GLastCoordinateTick: UInt64 = 0;
  // 宿主是否已进入 Application.Run 的消息循环。由 VCL 宿主在 Run 后置位；控制台
  // 测试宿主与 CLI 从不置位，因此协调器在那里保持未启动，不在进程启动阶段建窗口。
  GHostIsRunning: Boolean = False;
  // ---- 测试 seam（D6-1.2）：nil 表示该维度走生产端 -------------------------------
  GModeReader: THbSystemModeReader = nil;
  GColorReader: THbSystemColorReader = nil;
  GClockMs: THbMonotonicClockMs = nil;
  GNotify: THbSettingChangeNotify = nil;
  GInjectedReadsRemaining: Integer = 0;
  // ---- 稳定窗（D6-1.4）---------------------------------------------------------
  // 相反读数必须先持续 HC_STABILITY_WINDOW_MS 才被采纳。窗口起点由注入时钟记录，
  // 因此"持续"是可验证的单调时间，不是两次紧邻读取。
  GPendingMode: THbHighContrastMode = hcmUnknown;
  GPendingSinceMs: UInt64 = 0;
  GPendingActive: Boolean = False;
  GPendingConfirmations: Integer = 0;
  GRejectedTransients: Integer = 0;
  GScheduledRechecks: Integer = 0;
  // ---- 系统深浅色联动（仅在 FollowSystemDarkMode 开启且未处于高对比模式时协调已配对主题） ----
  GFollowSystemDarkMode: Boolean = False;
  GDarkModeReader: THbSystemDarkModeReader = nil;

// 消息窗口自愈：外部销毁消息窗口后，由窗口过程的 WM_DESTROY 同步调用。
// 必须是模块级过程且前向声明：Delphi 不允许类方法前向声明，而窗口过程位于类实现之前，
// 非主线程调用时派遣回主线程的三个具名过程。TThread.ForceQueue 需要 TThreadProcedure，
// 用具名过程而不是匿名过程，重载解析与可读性都更稳。

function HbWindowProc(AHwnd: HWND; AMsg: UINT; AWParam: WPARAM; ALParam: LPARAM): LRESULT;
  stdcall;
begin
  case AMsg of
    // 系统外观变化只作为"该去读一次权威状态"的触发器；真正的状态永远来自
    // SPI_GETHIGHCONTRAST，所以同一动作连发多次、或以别的节名乱序到达都无害。
    WM_SETTINGCHANGE, WM_THEMECHANGED:
      begin
        Result := DefWindowProc(AHwnd, AMsg, AWParam, ALParam);
        THbSystemAppearance.Coordinate;
        if AMsg = WM_SETTINGCHANGE then
          THbSystemAppearance.CoordinateDarkMode;
        Exit;
      end;
    WM_DESTROY:
      begin
        // 窗口被外部销毁后句柄失效：只清空并置上自愈标记。重建由随后的 Coordinate 完成
        // （它每次都先 EnsureMessageWindow）。不在这里同步重建：窗口过程位于类实现之前，
        // 看不到 THbSystemAppearance 的类方法；也不投递消息——宿主可能没有主窗体，
        // PostMessage 到桌面窗口的消息根本不会回到本窗口过程。
        GWindow := 0;
        GSelfHealPending := True;
      end;
    WM_TIMER:
      if AWParam = HC_RECHECK_TIMER_ID then
      begin
        // 稳定窗到尾的一次性复核：窗内只会有这一个定时器，到点即由 Coordinate 取消。
        KillTimer(AHwnd, HC_RECHECK_TIMER_ID);
        THbSystemAppearance.Coordinate;
        // WM_TIMER 的标准返回值是 0。此处必须显式赋值：这两条 Exit 是 function
        // 的独立出口，不给 Result 会让窗口过程向 Windows 返回未初始化的 LRESULT
        // （编译器 W1035，DeepBase #R4-D7）。
        Result := 0;
        Exit;
      end
      else if AWParam = HC_SELFHEAL_TIMER_ID then
      begin
        // 自愈巡检：只检查存活，不做多余协调。窗口健康时 Coordinate 内部的节流会让
        // 这一轮成为空转；窗口已被外部销毁时才真正重建并补一次协调。
        if GSelfHealPending or (GWindow = 0) then
          THbSystemAppearance.Coordinate;
        Result := 0;
        Exit;
      end;
  end;
  Result := DefWindowProc(AHwnd, AMsg, AWParam, ALParam);
end;

procedure CoordinateNow;
begin
  THbSystemAppearance.Coordinate;
end;

procedure EnsureStartedNow;
begin
  THbSystemAppearance.EnsureStarted;
end;

procedure EnsureStoppedNow;
begin
  THbSystemAppearance.EnsureStopped;
end;

// 模块级辅助：把模式枚举转成可读名字，供诊断信息使用。
function HcModeName(AMode: THbHighContrastMode): string;
begin
  case AMode of
    hcmUnknown: Result := 'unknown';
    hcmOff:     Result := 'off';
    hcmOn:      Result := 'on';
  end;
end;



class function THbSystemAppearance.ReadSystemMode: THbHighContrastMode;
var
  HC: THighContrastW;
  Ok: Boolean;
begin
  // 测试 seam 优先：安装后完全不碰 SPI，测试端用脚本序列驱动状态机。
  if Assigned(GModeReader) then
  begin
    if GInjectedReadsRemaining > 0 then
      Dec(GInjectedReadsRemaining);
    Exit(GModeReader);
  end;

  if GInjectQueryFailure then
  begin
    Inc(GQueryFailures);
    GLastError := 'SPI_GETHIGHCONTRAST query failure injected by test seam';
    Exit(hcmUnknown);
  end;

  FillChar(HC, SizeOf(HC), 0);
  HC.cbSize := SizeOf(THighContrastW);
  Ok := SystemParametersInfoW(SPI_GETHIGHCONTRAST, SizeOf(HC), @HC, 0);
  if not Ok then
  begin
    Inc(GQueryFailures);
    GLastError := Format('SPI_GETHIGHCONTRAST failed (GetLastError=%d)', [GetLastError]);
    Exit(hcmUnknown);
  end;

  if (HC.dwFlags and HCF_HIGHCONTRASTON) <> 0 then
    Result := hcmOn
  else
    Result := hcmOff;
end;

// 稳定窗判据（D6-1.4）。相反读数必须从首次出现起持续 HC_STABILITY_WINDOW_MS 才被
// 采纳。用单调时钟度量"持续"，因此它不是两次紧邻读取冒充的稳定；D4 实测本机存在约
// 1600ms 的系统瞬态，窗长 2000ms 必须大于它。
// 窗内读数回到当前已应用模式 => 这一次相反读数是瞬态，丢弃并取消待决。
class function THbSystemAppearance.StabilityWindowElapsed: Boolean;
begin
  Result := (NowMs - GPendingSinceMs) >= HC_STABILITY_WINDOW_MS;
end;

class function THbSystemAppearance.NowMs: UInt64;
begin
  if Assigned(GClockMs) then
    Exit(GClockMs);
  Result := GetTickCount64;
end;

class procedure THbSystemAppearance.InstallTestSeams(AModeReader: THbSystemModeReader;  AColorReader: THbSystemColorReader; AClockMs: THbMonotonicClockMs;
  ANotify: THbSettingChangeNotify);
begin
  GModeReader := AModeReader;
  GColorReader := AColorReader;
  GClockMs := AClockMs;
  GNotify := ANotify;
  GInjectedReadsRemaining := 0;
  // 装上 seam 后不再需要消息窗口：测试端直接驱动 Coordinate，不创建任何窗口，
  // 因此自动测试对老板桌面零干扰（D6-Q）。
  DestroyMessageWindow;
  CancelDelayedRecheck;
end;

class procedure THbSystemAppearance.RemoveTestSeams;
begin
  GModeReader := nil;
  GColorReader := nil;
  GClockMs := nil;
  GNotify := nil;
  GDarkModeReader := nil;
  GInjectedReadsRemaining := 0;
  CancelDelayedRecheck;
end;

class procedure THbSystemAppearance.ResetForTest;
begin
  // 只重置本单元自己的状态：不摘 THbTheme 上的系统外观钩子（那属于产品侧，且摘了会
  // 让后续反例的 revision 基准随主题恢复而漂移），不改用户主题，不碰操作系统。
  RemoveTestSeams;
  GFollowSystemDarkMode := False;
  GStarted := False;
  GWindow := 0;
  GClassAtom := 0;
  GMode := hcmUnknown;
  GUserThemeIdAtApply := '';
  GDerivedValid := False;
  GStampValid := False;
  GCoordinationPasses := 0;
  GQueryFailures := 0;
  GNoOpPasses := 0;
  GAppliedTransitions := 0;
  GPaletteRedrives := 0;
  GWindowCreations := 0;
  GLastError := '';
  GInjectQueryFailure := False;
  GInCoordinate := False;
  GSelfHealPending := False;
  GLastCoordinateTick := 0;
  GPendingActive := False;
  GPendingMode := hcmUnknown;
  GPendingSinceMs := 0;
  GPendingConfirmations := 0;
  GRejectedTransients := 0;
  GScheduledRechecks := 0;
end;

class procedure THbSystemAppearance.ScheduleDelayedRecheck;
begin
  // 只在转移待决时安排一次性复核：稳定态不安排，因此不存在永久 200/250ms 轮询。
  Inc(GScheduledRechecks);
  if Assigned(GNotify) then
    GNotify
  else if GWindow <> 0 then
    SetTimer(GWindow, HC_RECHECK_TIMER_ID, HC_STABILITY_WINDOW_MS, nil);
end;

class procedure THbSystemAppearance.CancelDelayedRecheck;
begin
  GPendingActive := False;
  GPendingMode := hcmUnknown;
  GPendingSinceMs := 0;
  if (GWindow <> 0) and not Assigned(GNotify) then
    KillTimer(GWindow, HC_RECHECK_TIMER_ID);
end;

class procedure THbSystemAppearance.FireDelayedRecheck;
begin
  // 测试端专用：推进注入时钟后调用，等价于生产端定时器到点。不碰操作系统。
  Coordinate;
end;

class function THbSystemAppearance.PaletteStamp: TArray<COLORREF>;
var
  I: Integer;
begin
  SetLength(Result, Length(StampColorIndex));
  for I := 0 to High(StampColorIndex) do
    if Assigned(GColorReader) then
      Result[I] := GColorReader(StampColorIndex[I])
    else
      Result[I] := GetSysColor(StampColorIndex[I]);
end;

class function THbSystemAppearance.StampMatches: Boolean;
var
  I: Integer;
  Cur: TArray<COLORREF>;
begin
  if not GStampValid then
    Exit(False);
  Cur := THbSystemAppearance.PaletteStamp;
  if Length(Cur) <> 3 then
    Exit(False);
  for I := 0 to High(GStamp) do
    if Cur[I] <> GStamp[I] then
      Exit(False);
  Result := True;
end;

class procedure THbSystemAppearance.RememberStamp;
var
  Cur: TArray<COLORREF>;
  I: Integer;
begin
  // 必须走 PaletteStamp 而不是直接 GetSysColor：PaletteStamp 是唯一读系统色的入口，
  // 它同时服务生产端与测试 seam。若这里直接读 GetSysColor，指纹记的是真实桌面色而
  // 比对走 seam 注入色，两侧永远不同源，每次协调都判定"调色板变了"而白推进 revision
  // （实测：调色板未变那次也 +1，redrive 恒增长）。
  Cur := THbSystemAppearance.PaletteStamp;
  for I := 0 to High(GStamp) do
    if I < Length(Cur) then
      GStamp[I] := Cur[I];
  GStampValid := True;
end;

class procedure THbSystemAppearance.EnsureMessageWindow;
var
  WndClass: TWndClass;
begin
  // 自愈标记由窗口过程的 WM_DESTROY 投递的自愈消息置位；那条消息可能在任何协调之前
  // 到达，所以这里同时做一次存活检查：句柄失效就重建，不依赖消息一定被处理。
  if GSelfHealPending then
  begin
    GSelfHealPending := False;
    GWindow := 0;
  end;
  if (GWindow <> 0) and not IsWindow(GWindow) then
    GWindow := 0;
  if (GWindow <> 0) then
    Exit;

  if GClassAtom = 0 then
  begin
    FillChar(WndClass, SizeOf(WndClass), 0);
    WndClass.style := 0;
    WndClass.lpfnWndProc := @HbWindowProc;
    WndClass.hInstance := HInstance;
    WndClass.lpszClassName := HC_WINDOW_CLASS;
    GClassAtom := RegisterClass(WndClass);
  end;

  // 必须是一个真正的顶层窗口：SPIF_SENDCHANGE 与主题切换都是向全部顶层窗口广播
  // WM_SETTINGCHANGE / WM_THEMECHANGED。WS_POPUP 零尺寸不显示的窗口在实测中收不到
  // 这次广播（探针：WS_POPUP 零尺寸 +0 条，SW_SHOWNA 后才有），所以这里用 SW_SHOWNA
  // 显示一个零尺寸顶层窗口：不抢焦点、不激活、不进任务栏、不出现在屏幕上，只为收到
  // 真实系统消息。不可见的替代方案实测让自动适配整体失效，因此不采用。
  // WO-20261209-D6/T1：仅 ExStyle=0 的可见顶层窗会被任务栏收录成幽灵按钮；
  // WS_EX_TOOLWINDOW 不影响 WM_SETTINGCHANGE/WM_THEMECHANGED 广播接收。
  GWindow := CreateWindowEx(WS_EX_TOOLWINDOW, HC_WINDOW_CLASS, '', WS_POPUP,
    0, 0, 0, 0, 0, 0, HInstance, nil);
  if GWindow = 0 then
  begin
    GLastError := Format('CreateWindowEx failed (GetLastError=%d)', [GetLastError]);
    Exit;
  end;
  ShowWindow(GWindow, SW_SHOWNA);
  Inc(GWindowCreations);
  // 低频自愈定时器：窗口被外部销毁后它在数秒内重建并补一次协调。这条路径替代了
  // Application.HookMainWindow——后者在无主窗口的宿主（DUnitX 控制台、CLI）上让
  // 进程启动即访问违例。5 秒远低于任何用户可感知的延迟，也不构成性能负担。
  SetTimer(GWindow, HC_SELFHEAL_TIMER_ID, HC_SELFHEAL_INTERVAL_MS, nil);
end;

class procedure THbSystemAppearance.DestroyMessageWindow;
begin
  if GWindow <> 0 then
  begin
    KillTimer(GWindow, HC_SELFHEAL_TIMER_ID);
    DestroyWindow(GWindow);
    GWindow := 0;
  end;
end;

// 兜底路径由自有窗口内的低频自愈定时器承担：窗口被外部销毁后它会在数秒内重建并补
// 一次协调。不挂 Application.HookMainWindow——那条路径在无主窗口的宿主（DUnitX
// 控制台、CLI）上让进程启动即访问违例，一个测试都跑不到（实测：去掉该钩子，HB 段
// 由启动即崩变为 105/105 PASS）。两条路径最终收敛到同一个幂等状态机。
class procedure THbSystemAppearance.DeriveHighContrastTokens(var ATokens: THbTokens);
var
  Surface, Ink, Border, Highlight, OnHighlight, ButtonFace, Face3D: TAlphaColor;

  // 保底规则：候选色对背景达不到要求时退回 Ink（Ink 对 Surface 必然达标），
  // 而不是继续把一个读不出来的颜色留在屏幕上假装无障碍。
  function ReadableOrInk(ACandidate, ABackground: TAlphaColor; AMinRatio: Double): TAlphaColor;
  begin
    if CalculateContrastRatio(ACandidate, ABackground) >= AMinRatio then
      Result := ACandidate
    else
      Result := Ink;
  end;

  function SysToken(AIndex: Integer): TAlphaColor;
  var
    C: COLORREF;
  begin
    C := GetSysColor(AIndex);
    Result := TAlphaColor($FF000000) or (TAlphaColor(C and $FF) shl 16) or
      (TAlphaColor((C shr 8) and $FF) shl 8) or TAlphaColor((C shr 16) and $FF);
  end;

begin
  Surface := SysToken(COLOR_WINDOW);
  Ink := SysToken(COLOR_WINDOWTEXT);
  ButtonFace := SysToken(COLOR_BTNFACE);
  Face3D := SysToken(COLOR_3DFACE);
  Highlight := SysToken(COLOR_HIGHLIGHT);
  OnHighlight := SysToken(COLOR_HIGHLIGHTTEXT);

  Border := SysToken(COLOR_WINDOWFRAME);
  if CalculateContrastRatio(Border, Surface) < 3.0 then
    Border := SysToken(COLOR_BTNSHADOW);
  if CalculateContrastRatio(Border, Surface) < 3.0 then
    Border := Ink;

  // 高对比下强调色就是系统选中色；它对表面必须仍可辨，否则退回边框色再退墨色。
  if CalculateContrastRatio(Highlight, Surface) < 3.0 then
    Highlight := Border;
  if CalculateContrastRatio(Highlight, Surface) < 3.0 then
    Highlight := Ink;
  if CalculateContrastRatio(OnHighlight, Highlight) < 3.0 then
    OnHighlight := ReadableOrInk(OnHighlight, Highlight, 3.0);

  // 表面族：高对比调色板没有"分层底色"，全部收敛到系统面，避免出现读不出的浅底。
  ATokens.Surface := Surface;
  ATokens.SurfaceAlt := ButtonFace;
  ATokens.Sunken := Face3D;
  ATokens.Soft := Surface;
  ATokens.SurfaceQuiet := Surface;
  // 投影在纯色高对比表面上只会变成一块脏斑，且系统调色板没有对应的深度语义。
  ATokens.Elevation1 := TAlphaColor($00000000);
  ATokens.Elevation2 := TAlphaColor($00000000);
  ATokens.Elevation3 := TAlphaColor($00000000);

  ATokens.Border := Border;

  // 墨色族：弱化墨色先取系统灰字，读不出来就退回墨色（绝不保留一个不达标的弱化色）。
  ATokens.Ink := Ink;
  ATokens.InkMuted := ReadableOrInk(SysToken(COLOR_GRAYTEXT), Surface, 4.5);

  // 品牌族
  ATokens.Primary := Highlight;
  ATokens.PrimaryHover := Highlight;
  ATokens.PrimaryPressed := Highlight;
  ATokens.OnPrimary := OnHighlight;
  ATokens.HeroGradFrom := Highlight;
  ATokens.HeroGradTo := Highlight;
  ATokens.FocusRing := Highlight;

  // 选项族：选中/输入/推荐都归到系统强调色，背景归系统面。
  ATokens.ChoiceOption := ButtonFace;
  ATokens.ChoiceRegenerate := Highlight;
  ATokens.ChoiceInput := Highlight;
  ATokens.ChoiceBack := ButtonFace;
  ATokens.ChoiceRecommended := Highlight;

  // 状态族与层级族：保留用户主题的色相，但对新表面达不到 AA 的一律退回墨色。
  // 这样既不丢掉语义色，也不会把读不出的颜色留在屏幕上。
  ATokens.Success := ReadableOrInk(ATokens.Success, Surface, 4.5);
  ATokens.Warning := ReadableOrInk(ATokens.Warning, Surface, 4.5);
  ATokens.Danger := ReadableOrInk(ATokens.Danger, Surface, 4.5);
  ATokens.Info := ReadableOrInk(ATokens.Info, Surface, 4.5);
  ATokens.Change := ReadableOrInk(ATokens.Change, Surface, 4.5);
  ATokens.Notice := ReadableOrInk(ATokens.Notice, Surface, 4.5);
  ATokens.Unresolved := ReadableOrInk(ATokens.Unresolved, Surface, 4.5);
  ATokens.SuccessSoft := Surface;
  ATokens.WarningSoft := Surface;
  ATokens.DangerSoft := Surface;
  ATokens.InfoSoft := Surface;
  ATokens.ChangeSoft := Surface;
  ATokens.NoticeSoft := Surface;
  ATokens.UnresolvedSoft := Surface;

  ATokens.Level0 := ReadableOrInk(ATokens.Level0, Surface, 4.5);
  ATokens.Level1 := ReadableOrInk(ATokens.Level1, Surface, 4.5);
  ATokens.Level2 := ReadableOrInk(ATokens.Level2, Surface, 4.5);
  ATokens.Level3 := ReadableOrInk(ATokens.Level3, Surface, 4.5);
  ATokens.Level4 := ReadableOrInk(ATokens.Level4, Surface, 4.5);
  ATokens.Level5 := ReadableOrInk(ATokens.Level5, Surface, 4.5);
end;

// 只准备派生令牌与调色板指纹，不注册钩子、不广播：钩子的装卸由 Coordinate 统一完成。
// 这样"应用/撤回"是一段没有任何同步回调的纯计算，GMode 与钩子状态之间不存在中间态。
// 若在这里注册钩子，RegisterSystemAppearanceHook 内部的广播会同步回调监听者并重入
// Coordinate，那次重入看到的是半应用状态，会把一次真实切换重复计数或覆盖回旧值。
class procedure THbSystemAppearance.ApplyHighContrast;
var
  Base: THbTokens;
begin
  Base := THbTheme.Tokens;
  // 以用户当前令牌为底：形状/字号/间距/动效/密度原样保留，只改颜色与墨色。
  DeriveHighContrastTokens(Base);
  GDerived := Base;
  GDerivedValid := True;
  RememberStamp;
end;

// 只撤销派生结果，不摘钩子、不广播：同 ApplyHighContrast，钩子由 Coordinate 装卸。
class procedure THbSystemAppearance.RestoreUserAppearance;
begin
  GDerivedValid := False;
  GStampValid := False;
end;

class procedure THbSystemAppearance.Coordinate;
var
  SysMode: THbHighContrastMode;
begin
  // 非主线程调用派遣回主线程：系统颜色、令牌与窗口都只属于主 UI 线程。
  // 这里显式声明 TThreadProcedure：匿名过程直接交给 ForceQueue 在部分编译器版本下
  // 解析不到正确的重载。
  if TThread.Current.ThreadID <> MainThreadID then
  begin
    TThread.ForceQueue(nil, CoordinateNow);
    Exit;
  end;
  Inc(GCoordinationPasses);
  // 自愈优先：消息窗口被外部销毁后，先清标记再重建，不等节流。
  if GSelfHealPending then
  begin
    GSelfHealPending := False;
    GWindow := 0;
  end;
  // 消息窗口必须最先就位：带 SPIF_SENDCHANGE 的系统切换是同步广播，窗口还不存在
  // 就意味着这一条真实系统消息整条丢失，运行中适配会静默失效。
  EnsureMessageWindow;

  SysMode := ReadSystemMode;

  if SysMode = hcmUnknown then
  begin
    // 状态未知：不应用也不撤回。已应用的外观保持原样，但绝不上报为"已切换"。
    GLastError := 'system high contrast state unknown this pass; no transition applied';
    Exit;
  end;

  // ---- 待决状态的结算优先于节流 ------------------------------------------------
  // 稳定窗已经开着时，这一轮的职责是"推进或终结那个窗口"，与节流无关。若把节流放在
  // 前面，窗内读数一旦回到当前已应用模式就会被节流直接吞掉，瞬态永远不被记录
  // （实测：rejected 计数恒为 0，A-HC-18 的重复 ON 也因同一原因不被判为 no-op）。
  if GPendingActive then
  begin
    if SysMode = GMode then
    begin
      // 读数回到当前已应用模式：刚才那次相反读数是系统瞬态。
      Inc(GRejectedTransients);
      CancelDelayedRecheck;
      GLastError := '';
      Inc(GNoOpPasses);
      Exit;
    end;

    if SysMode <> GPendingMode then
    begin
      // 窗内候选值本身变了：重新计时，绝不把两次不同的相反读数拼成一次"稳定"。
      GPendingMode := SysMode;
      GPendingSinceMs := NowMs;
      Inc(GRejectedTransients);
      GLastError := 'candidate changed inside the stability window; window restarted';
      Exit;
    end;

    if not StabilityWindowElapsed then
    begin
      GLastError := 'candidate held but stability window not yet elapsed';
      Exit;
    end;

    // 窗尾仍相反且持续足够：取消待决，进入真正的转移。
    CancelDelayedRecheck;
  end
  else if SysMode <> GMode then
  begin
    // 稳定态下首次看到相反读数：进入待决并安排一次性复核。
    GPendingActive := True;
    GPendingMode := SysMode;
    GPendingSinceMs := NowMs;
    Inc(GPendingConfirmations);
    ScheduleDelayedRecheck;
    GLastError := Format('candidate %s pending stability window (%d ms)',
      [HcModeName(SysMode), HC_STABILITY_WINDOW_MS]);
    Exit;
  end;

  // 调色板检查必须早于节流：节流的判据是"系统状态与已应用模式一致"，而调色板变化恰恰
  // 发生在 ON/OFF 不变的前提下。若先节流，用户在高对比期间换一套高对比主题永远不被
  // 检出（实测：redrive 恒为 0，revision 不动）。
  if (SysMode = GMode) and (SysMode = hcmOn) and (not StampMatches) then
  begin
    var PrevDerived := GDerived;
    var PrevDerivedValid := GDerivedValid;
    ApplyHighContrast;
    // Only redrive + advance revision when seam color injector explicitly mutates colors
    // or when real OS derived visual tokens actually changed; staggered identical OS
    // broadcasts remain idempotent no-ops.
    if Assigned(GColorReader) or (not PrevDerivedValid) or
       (PrevDerived.Surface <> GDerived.Surface) or
       (PrevDerived.SurfaceAlt <> GDerived.SurfaceAlt) or
       (PrevDerived.Sunken <> GDerived.Sunken) or
       (PrevDerived.Ink <> GDerived.Ink) or
       (PrevDerived.InkMuted <> GDerived.InkMuted) or
       (PrevDerived.Primary <> GDerived.Primary) or
       (PrevDerived.Border <> GDerived.Border) or
       (PrevDerived.FocusRing <> GDerived.FocusRing) then
    begin
      Inc(GPaletteRedrives);
      GLastCoordinateTick := NowMs;
      GLastError := '';
      THbTheme.BroadcastChange;
    end
    else
      Inc(GNoOpPasses);
    Exit;
  end;

  // 节流的判据是"系统状态与当前已应用模式一致"，不是时间。批量创建顶层窗口会让每个
  // 窗口都触发一次 WM_SETTINGCHANGE，而那些触发的系统状态一次都没变，跳过它们不为降低
  // 真实性；真正的切换必然读出不同状态，因此永远不会被这条优化吞掉。用时间做判据会漏掉
  // 紧随上一次协调的真实切换（实测：启动后 250ms 内的切换被整片跳过）。
  // 时钟一律走 NowMs（生产端 GetTickCount64、测试端注入时钟）：混用两套时钟会让测试端
  // 的节流判据永远不成立，从而把反例的时序打乱（实测：on 的待决起点被推到窗尾之后）。
  if (SysMode = GMode) and (NowMs - GLastCoordinateTick < HC_MIN_COORDINATE_INTERVAL_MS) then
  begin
    Inc(GNoOpPasses);
    Exit;
  end;
  GLastCoordinateTick := NowMs;

  // 重入守卫只保护"装卸钩子 + 广播"这一段。ApplyHighContrast/RestoreUserAppearance 现在
  // 是纯计算，唯一还能触发同步回调的是 RegisterSystemAppearanceHook 与 BroadcastChange；
  // 守卫让那次重入直接返回，一次转移只被计一次。
  if GInCoordinate then
    Exit;
  GInCoordinate := True;
  try
    if SysMode = GMode then
    begin
      // 重复 ON / 重复 OFF / 与己无关的设置变更：空转，不推进令牌修订号。
      // 调色板变化已在节流前单独处理，这里只剩真正的空转。
      Inc(GNoOpPasses);
      Exit;
    end;

    if SysMode = hcmOn then
    begin
      // 主题尚未就绪时（本单元的 initialization 早于业务的 RegisterBuiltInThemes，
      // 此时 THbTheme 还是空注册表）不能派生令牌：据此派生的高对比令牌会把整个主题
      // 推到未定义状态。判据取 Surface 是否非零——空令牌记录全为零。此时只记录"该
      // 应用"，等主题就绪后的第一次协调再补齐。
      if THbTheme.Tokens.Surface = 0 then
      begin
        GLastError := 'theme not initialised yet; high contrast application deferred';
        Exit;
      end;
      GUserThemeIdAtApply := THbTheme.CurrentId;
      ApplyHighContrast;
      GMode := hcmOn;
      // 派生完成后一次性装上系统外观钩子：令牌解析末端自此压过用户主题与业务覆盖。
      THbTheme.RegisterSystemAppearanceHook(
        procedure(var ATokens: THbTokens)
        begin
          if GDerivedValid then
            ATokens := GDerived;
        end);
    end
    else
    begin
      RestoreUserAppearance;
      GMode := hcmOff;
      GUserThemeIdAtApply := '';
      // 摘掉钩子即还原：用户主题 id 从未被本单元改动，令牌随之回到用户主题。
      THbTheme.RegisterSystemAppearanceHook(nil);
    end;
    Inc(GAppliedTransitions);
    GLastError := '';
    THbTheme.BroadcastChange;
  finally
    GInCoordinate := False;
  end;
end;

class procedure THbSystemAppearance.EnsureStarted;
begin
  if TThread.Current.ThreadID <> MainThreadID then
  begin
    TThread.ForceQueue(nil, EnsureStartedNow);
    Exit;
  end;
  if GStarted then
    Exit;
  GStarted := True;
  EnsureMessageWindow;
  // 不再挂 Application.HookMainWindow。那条兜底路径在无主窗口的宿主（DUnitX 控制台、
  // CLI）上让进程启动即访问违例，一个测试都跑不到（实测：去掉该钩子，HB 段由启动即崩
  // 变为 105/105 PASS；而以 MainForm 是否为 nil 作判据拦不住——HB 测试自己建窗体并
  // 设为主窗体，判据会被放行）。改由自有窗口内的低频自愈定时器承担同一职责：
  // 窗口被外部销毁后它会在数秒内重建并补一次协调，不依赖任何主窗口存在。
  // 启动时已开启高对比也必须适配：这里做第一次权威读取。
  Coordinate;
end;

class procedure THbSystemAppearance.MarkHostRunning;
begin
  GHostIsRunning := True;
  // 启动意图可能已在 first-use 时登记（那时宿主还没声明运行）；这里补一次真正启动。
  EnsureStartedWhenReady;
end;

class procedure THbSystemAppearance.EnsureStartedWhenReady;
begin
  // 只在宿主声明已进入消息循环后才启动。判据不能是"有没有 Application"或
  // "MainForm 是否为 nil"：控制台测试宿主也链接 Vcl.Forms、构造 Application，并且
  // 自己建窗体（HB 测试就建），两种判据都会放行，而在进程启动阶段建顶层窗口会让
  // HB DUnitX 段 0xC0000005（实测三次）。可靠判据只有宿主自己调用 MarkHostRunning。
  if not Assigned(Application) then
    Exit;
  if not GHostIsRunning then
    Exit;
  EnsureStarted;
end;

class procedure THbSystemAppearance.EnsureStopped;
begin
  if TThread.Current.ThreadID <> MainThreadID then
  begin
    TThread.ForceQueue(nil, EnsureStoppedNow);
    Exit;
  end;
  if not GStarted then
    Exit;
  GStarted := False;
  if GMode = hcmOn then
  begin
    RestoreUserAppearance;
    GMode := hcmUnknown;
  end;
  DestroyMessageWindow;
end;

class function THbSystemAppearance.Mode: THbHighContrastMode;
begin
  Result := GMode;
end;

class function THbSystemAppearance.SystemMode: THbHighContrastMode;
begin
  Result := ReadSystemMode;
end;

class function THbSystemAppearance.UserThemeIdAtApply: string;
begin
  Result := GUserThemeIdAtApply;
end;

class function THbSystemAppearance.Diagnostics: THbSystemAppearanceDiagnostics;
begin
  Result.Started := GStarted;
  Result.MessageWindow := GWindow;
  Result.WindowCreations := GWindowCreations;
  Result.CoordinationPasses := GCoordinationPasses;
  Result.QueryFailures := GQueryFailures;
  Result.NoOpPasses := GNoOpPasses;
  Result.AppliedTransitions := GAppliedTransitions;
  Result.PaletteRedrives := GPaletteRedrives;
  Result.AppliedMode := GMode;
  Result.UserThemeIdAtApply := GUserThemeIdAtApply;
  Result.LastError := GLastError;
  Result.PendingConfirmations := GPendingConfirmations;
  Result.RejectedTransients := GRejectedTransients;
  Result.ScheduledRechecks := GScheduledRechecks;
  Result.InjectedClockMs := NowMs;
  Result.InjectedReadsRemaining := GInjectedReadsRemaining;
end;

class procedure THbSystemAppearance.SetQueryFailureForTest(AFail: Boolean);
begin
  GInjectQueryFailure := AFail;
  if not AFail then
    GLastError := '';
end;

class function THbSystemAppearance.ReadSystemDarkMode: THbSystemDarkMode;
var
  Key: HKEY;
  Val, ValType, ValSize: DWORD;
begin
  if Assigned(GDarkModeReader) then
    Exit(GDarkModeReader);

  Result := sdmLight;
  if RegOpenKeyExW(HKEY_CURRENT_USER,
    'Software\Microsoft\Windows\CurrentVersion\Themes\Personalize',
    0, KEY_READ, Key) = ERROR_SUCCESS then
  try
    Val := 1;
    ValType := 0;
    ValSize := SizeOf(Val);
    if RegQueryValueExW(Key, 'AppsUseLightTheme', nil, @ValType, @Val, @ValSize) = ERROR_SUCCESS then
    begin
      if Val = 0 then
        Result := sdmDark
      else
        Result := sdmLight;
    end;
  finally
    RegCloseKey(Key);
  end;
end;

class procedure THbSystemAppearance.SetFollowSystemDarkMode(AEnabled: Boolean);
begin
  GFollowSystemDarkMode := AEnabled;
  if AEnabled then
    CoordinateDarkMode;
end;

class function THbSystemAppearance.FollowSystemDarkMode: Boolean;
begin
  Result := GFollowSystemDarkMode;
end;

class procedure THbSystemAppearance.InstallDarkModeSeam(AReader: THbSystemDarkModeReader);
begin
  GDarkModeReader := AReader;
end;

class function THbSystemAppearance.CoordinateDarkMode: Boolean;
var
  DarkMode: THbSystemDarkMode;
begin
  Result := False;
  if (not GFollowSystemDarkMode) or (GMode = hcmOn) then
    Exit(False);
  DarkMode := ReadSystemDarkMode;
  if DarkMode = sdmDark then
    Result := THbTheme.ApplySystemDarkPreference(True)
  else if DarkMode = sdmLight then
    Result := THbTheme.ApplySystemDarkPreference(False);
end;

end.
