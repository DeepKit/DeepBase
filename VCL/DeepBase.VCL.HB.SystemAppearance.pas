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

type
  /// <summary>系统高对比的权威状态。hcmUnknown 表示这一轮读不出来，不是"关闭"。</summary>
  THbHighContrastMode = (hcmUnknown, hcmOff, hcmOn);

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
  end;

  THbSystemAppearance = class
  private
    class function ReadSystemMode: THbHighContrastMode; static;
    class function ConfirmTransition(ACandidate: THbHighContrastMode): Boolean; static;
    class function PaletteStamp: TArray<COLORREF>; static;
    class function StampMatches: Boolean; static;
    class procedure RememberStamp; static;
    class procedure DeriveHighContrastTokens(var ATokens: THbTokens); static;
    class procedure ApplyHighContrast; static;
    class procedure RestoreUserAppearance; static;
    class procedure EnsureMessageWindow; static;
    class procedure DestroyMessageWindow; static;
  public
    class procedure EnsureStarted; static;
    class procedure EnsureStopped; static;

    /// <summary>唯一协调入口：读权威系统状态，按需应用/撤回/空转。</summary>
    class procedure Coordinate; static;

    /// <summary>主窗口消息钩子：仅在自有消息窗口失效时兜底重建并补收一次协调。
    /// 签名必须是 `function(var Message: TMessage): Boolean of object`：
    /// Vcl.Forms.TWindowHook 就是这个类型，返回 False 表示继续走默认处理。
    /// 刻意不加 static：TWindowHook 要方法指针，static 会退化成普通过程指针。</summary>
    class function MainWindowHook(var AMessage: TMessage): Boolean;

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
  end;

implementation

const
  HC_WINDOW_CLASS = 'DeepBaseHbSystemAppearanceWindow';
  // 状态未变时的最小协调间隔（毫秒）。批量创建顶层窗口会让每个窗口都触发一次
  // WM_SETTINGCHANGE；没有这条节流，生命周期基准会被自己的窗口创建拖慢一个数量级。
  HC_MIN_COORDINATE_INTERVAL_MS = 250;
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



class function THbSystemAppearance.ReadSystemMode: THbHighContrastMode;
var
  HC: THighContrastW;
  Ok: Boolean;
begin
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

// 只在"准备做一次真实转移"之前调它。Windows 对同一次设置变更会发出多条
// WM_SETTINGCHANGE，其中先到的那几条里 SPI 还可能返回上一次的状态；把这种抖动当成
// 事实就会触发一次多余转移，把刚应用好的模式又覆盖回旧值（实测表现为"重复 ON 之后
// appliedMode 掉回 OFF、transitions 多一次"）。
// 这里要求候选值与当前已应用模式不同，且连续两次读取都给同一个候选值，才认定这是一次
// 真实转移。候选值等于当前模式时不是转移，直接放行，保持普通读取的快速路径。
class function THbSystemAppearance.ConfirmTransition(ACandidate: THbHighContrastMode): Boolean;
var
  HC: THighContrastW;
  I, Same: Integer;
begin
  if (ACandidate = hcmUnknown) or (ACandidate = GMode) then
    Exit(True);
  Same := 0;
  for I := 1 to 2 do
  begin
    FillChar(HC, SizeOf(HC), 0);
    HC.cbSize := SizeOf(THighContrastW);
    if not SystemParametersInfoW(SPI_GETHIGHCONTRAST, SizeOf(HC), @HC, 0) then
      Exit(False);
    if ((HC.dwFlags and HCF_HIGHCONTRASTON) <> 0) = (ACandidate = hcmOn) then
      Inc(Same);
  end;
  Result := Same = 2;
end;

class function THbSystemAppearance.PaletteStamp: TArray<COLORREF>;
var
  I: Integer;
begin
  SetLength(Result, Length(StampColorIndex));
  for I := 0 to High(StampColorIndex) do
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
  I: Integer;
begin
  for I := 0 to High(StampColorIndex) do
    GStamp[I] := GetSysColor(StampColorIndex[I]);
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
  GWindow := CreateWindowEx(0, HC_WINDOW_CLASS, '', WS_POPUP,
    0, 0, 0, 0, 0, 0, HInstance, nil);
  if GWindow = 0 then
  begin
    GLastError := Format('CreateWindowEx failed (GetLastError=%d)', [GetLastError]);
    Exit;
  end;
  ShowWindow(GWindow, SW_SHOWNA);
  Inc(GWindowCreations);
end;

class procedure THbSystemAppearance.DestroyMessageWindow;
begin
  if GWindow <> 0 then
  begin
    DestroyWindow(GWindow);
    GWindow := 0;
  end;
end;

// 兜底路径：自有消息窗口被外部销毁后，系统广播只会发给仍然存在的顶层窗口。
// 主窗口的消息循环是这里唯一还能观察到 WM_SETTINGCHANGE / WM_THEMECHANGED 的地方，
// 所以挂一个主窗口钩子，见到这两条消息就重建自有窗口并协调一次。
// 这是窗口失效后的补收路径，不是常规路径：窗口健康时钩子什么也不做，
// 两条路径最终收敛到同一个幂等状态机。
class function THbSystemAppearance.MainWindowHook(var AMessage: TMessage): Boolean;
begin
  case AMessage.Msg of
    WM_SETTINGCHANGE, WM_THEMECHANGED:
      begin
        if (GWindow = 0) or (not IsWindow(GWindow)) then
        begin
          EnsureMessageWindow;
          if GWindow <> 0 then
            Coordinate;
        end;
      end;
  end;
  // 返回 False：本钩子只在自有窗口失效时补收，从不拦截主窗口的默认消息处理。
  Result := False;
end;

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

  // 节流的判据是"系统状态与当前已应用模式一致"，不是时间。批量创建顶层窗口会让每个
  // 窗口都触发一次 WM_SETTINGCHANGE，而那些触发的系统状态一次都没变，跳过它们不为降低
  // 真实性；真正的切换必然读出不同状态，因此永远不会被这条优化吞掉。用时间做判据会漏掉
  // 紧随上一次协调的真实切换（实测：启动后 250ms 内的切换被整片跳过）。
  if (SysMode = GMode) and (GetTickCount64 - GLastCoordinateTick < HC_MIN_COORDINATE_INTERVAL_MS) then
  begin
    Inc(GNoOpPasses);
    Exit;
  end;
  GLastCoordinateTick := GetTickCount64;

  // 候选转移先用 ConfirmTransition 做两次一致读取，滤掉 Windows 重复设置同一值时的
  // 瞬时抖动；确认不通过就当这一轮什么都没发生，不应用也不撤回，更不虚增 transitions。
  if (SysMode <> GMode) and (not ConfirmTransition(SysMode)) then
  begin
    GLastError := 'system high contrast read unstable; transition not confirmed this pass';
    Exit;
  end;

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
      Inc(GNoOpPasses);
      if (SysMode = hcmOn) and (not StampMatches) then
      begin
        // 用户在高对比开启期间换了一套高对比主题：调色板变了，重新派生并广播。
        Inc(GPaletteRedrives);
        ApplyHighContrast;
        THbTheme.BroadcastChange;
      end;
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
  // 主窗口钩子只在自有窗口失效时兜底重建，见 MainWindowHook 的说明。
  if Assigned(Application) then
    Application.HookMainWindow(MainWindowHook);
  // 启动时已开启高对比也必须适配：这里做第一次权威读取。
  Coordinate;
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
  if Assigned(Application) then
    Application.UnhookMainWindow(MainWindowHook);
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
end;

class procedure THbSystemAppearance.SetQueryFailureForTest(AFail: Boolean);
begin
  GInjectQueryFailure := AFail;
  if not AFail then
    GLastError := '';
end;



end.
