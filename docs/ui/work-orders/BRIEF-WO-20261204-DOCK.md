# BRIEF · WO-20261204-DOCK · DeepBase HB Dock/悬浮/托盘 Flyout 面板平台底座（D0 核实表与 API 草案）

- **工单**：[`docs/ui/work-orders/WO-20261204-DOCK-HB-面板平台底座工单.md`](WO-20261204-DOCK-HB-面板平台底座工单.md)（对齐修订版）
- **需求源（只读）**：`D:\_Progs\02Business\DueRun\WO\WO-20261204-003-界面平台化重构方案.md` §3、§9
- **基线 HEAD**：`b704b9bd06bcc9a6e58ea69585a62c336bf4b888`
- **阶段状态**：**D0_FROZEN -> IMPLEMENTING**（主控已批准冻结 D0 并同步 4 项轻量修订，进入 D4/D4b 优先批次及 D1/D2/D3/D5 连续实现）
- **取证日志**：[`CodeReview/20261204-WO-20261204-DOCK-HB-证据/d0_repro.log`](../../../CodeReview/20261204-WO-20261204-DOCK-HB-证据/d0_repro.log)

---

## 一、D0 现状核实表（含 §1 全部“待核实”项实测复现）

所有结论均基于源码逐行阅读、全库符号检索及 Win64 实编译探针复现（`d0_repro.log`）。

| # | 能力项 | 工单 §1 预期 | 实测核实结论（文件:行号） | 复现证据 / 额外发现 |
|---|---|---|---|---|
| 1 | Dock 容器 | `THbDockSite.DockPanel` 仅设 `Align`，`dpCenterTab` 与 `alClient` 无差别 | **CONFIRMED**。[`VCL/DeepBase.VCL.HB.Dock.pas`](../../../VCL/DeepBase.VCL.HB.Dock.pas#L36-L143)：`DockPanel` 仅映射 `dpLeft/dpRight/dpTop/dpBottom/dpCenterTab` 到 `TAlign`，**未处理 `dpFloatWindow`**；多面板 `dpCenterTab` 均设 `alClient` 直接重叠；`THbDockSite`/`THbDockPanel` 继承 `TCustomControl` 而非 `THbCustomControl`（缺 `ChangeScale`/`UpdateDpiMetrics`、缺 `THbTheme` 订阅与 GDI+ 管线，`Paint` 使用 `and $00FFFFFF` 剥离 Alpha）。 | 全库检索 `THbDockSite` 无业务调用点；D2 将组合复用 `THbSplitter` + `THbPageViewHost`。 |
| 2 | 引导区 | `THbDockGuideZone` 已定义，`ActiveGuideZone` 仅是属性 | **CONFIRMED**。[`Core/DeepBase.HB.Dock.Types.pas`](../../../Core/DeepBase.HB.Dock.Types.pas#L34-L41) 已定义 6 个枚举值；[`VCL/DeepBase.VCL.HB.Dock.pas`](../../../VCL/DeepBase.VCL.HB.Dock.pas#L50) `ActiveGuideZone` 无 setter 触发重绘，`Paint` 未读取，无命中测试方法。 | D2 将使用独立透明穿透浮层绘制引导区并复用 `THbDockGuideZone`。 |
| 3 | 拖出悬浮与释放顺序 | `TearOffToFloat` 创建裸 `TCustomForm.CreateNew(nil)`，释放顺序存在悬空/重复释放风险（**待复现**） | **REPRODUCED（必崩缺陷）**。[`VCL/DeepBase.VCL.HB.Dock.pas`](../../../VCL/DeepBase.VCL.HB.Dock.pas#L159-L205)：<br>1) 正常所有者链路（`Site` 拥有 `Panel`，`Panel.TearOffToFloat` 设 `Parent := FFloatForm`，随后 `Site.Free`）必抛 `EInvalidPointer: Invalid pointer operation`——因 `Panel.Destroy` 在自身析构栈内调用 `FFloatForm.Free`，而 `TWinControl.Destroy` 递归销毁子控件 `Controls[]` 再次销毁正在析构中的 `Panel`；<br>2) 若外部先关闭/释放 `FFloatForm`，`Panel` 缺 `FreeNotification` 与 `OnClose`，`FFloatForm` 变为悬空指针，后续 `Site.Free` 同样抛 `EInvalidPointer`；<br>3) `TCustomForm.CreateNew(nil)` 无主题、无 ESC 关闭、无 Pin/Topmost/NoActivate。 | `d0_repro.log` `[1a]` & `[1b]` 两次均稳定复现 `EInvalidPointer`。D2 强制 `Owner <> Parent`（析构/回停先 `Parent := nil` 再释放浮窗）。 |
| 4 | 文件头声明 | 文件头写有 `THbFloatIsland`，单元内无该类型 | **CONFIRMED**。[`VCL/DeepBase.VCL.HB.Dock.pas`](../../../VCL/DeepBase.VCL.HB.Dock.pas#L5) 注释声明 `THbFloatIsland`，全库源码无此类型定义；实际浮窗实现位于 [`VCL/DeepBase.VCL.HB.Floating.pas`](../../../VCL/DeepBase.VCL.HB.Floating.pas)（`THbFloatingForm` + `THbFloatingWindowManager`）。 | D2 清理过期注释并改用 `THbFloatingForm`。 |
| 5 | 悬浮管理 & `UpdateBounds` | 容量策略为刻意设计需允许宿主覆盖；`UpdateBounds` 是否被 VCL 层调用（**待核实**） | **CONFIRMED + 额外缺陷**。[`Core/DeepBase.HB.Floating.Types.pas`](../../../Core/DeepBase.HB.Floating.Types.pas#L170-L288)：默认策略常规 3、小屏（`<=1366x768`）2；超限 `ceaReject` 或全 Pin 时抛 `EHbFloatingCapacityException`。<br>1) 全库搜索确认 **`UpdateBounds` 在 `VCL/` 中零调用**（[`VCL/DeepBase.VCL.HB.Floating.pas`](../../../VCL/DeepBase.VCL.HB.Floating.pas) 从未回写移动/缩放/DPI）；<br>2) **新增发现**：[`THbFloatingWindowManager.Create`](../../../VCL/DeepBase.VCL.HB.Floating.pas#L217-L220) 判定 `if APolicy.NormalCapacity > 0 then Pol := APolicy else Pol := DefaultPolicy`，导致传入 `NormalCapacity <= 0` 会静默回退到 `3`；<br>3) `OpenOrShow` 使用 `Screen.Width/Height` 而非目标显示器尺寸，且用 `Form.Show`（非 `SW_SHOWNOACTIVATE` + `WM_MOUSEACTIVATE`）；`THbFloatingForm.Paint` 仍用 GDI `Canvas.Rectangle`/`TextOut`。 | `d0_repro.log` `[3]` 实测 `NormalCapacity=0` 回退为 `3`。D3 增设显式 `Unlimited: Boolean` 与 `RaiseOnExceeded: Boolean`。 |
| 6 | 多屏恢复 | `RescueOffScreenWindow` 仅判中心点，不处理标题栏与跨屏 DPI | **CONFIRMED**。[`VCL/DeepBase.VCL.HB.Dock.pas`](../../../VCL/DeepBase.VCL.HB.Dock.pas#L259-L291) 用 `PtInRect(Monitors[I].BoundsRect, CenterPt)`：<br>1) 窗口上沿高出工作区（如 `Top = -34`、`Height = 400`）时中心点仍在屏内，`RescueOffScreenWindow` 不纠正，标题栏锁死在屏外；<br>2) 用 `BoundsRect` 未避让任务栏，且无 `WM_DPICHANGED`/`WM_DISPLAYCHANGE` 与相对工作区逻辑坐标持久化。 | `d0_repro.log` `[2]` 实测 `OrigTop=-34` 时 `Rescued=FALSE`。D0 优先冻结 `THbMonitorGuard` 纯函数供 D3/D4 共用。 |
| 7 | 托盘 & Flyout | `OnTrayMouseUp` 仅处理右键；`WMKillFocus` 无条件 `Hide`；`PopupAt` 用光标且仅适配底部任务栏（**待核实**） | **CONFIRMED**。[`VCL/DeepBase.VCL.HB.Tray.pas`](../../../VCL/DeepBase.VCL.HB.Tray.pas)：<br>1) `OnTrayMouseUp`（L974-978）仅判 `mbRight`，左键无事件且缺单击/双击防抖及与失焦关闭的竞态处理；<br>2) `THbTrayMenuForm.WMKillFocus`（L262-266）无条件 `Hide`，子控件获焦即误关菜单；<br>3) `PopupAt`（L367-377）硬编码“底部任务栏向上弹出”，未结合 `MonitorFromPoint` + `WorkareaRect` + `SHAppBarMessage(ABM_GETTASKBARPOS)`（[`Core/DeepBase.HB.Tray.Types.pas`](../../../Core/DeepBase.HB.Tray.Types.pas#L65) 已定义 `THbTaskbarEdge` 但未实现）；<br>4) `CreateParams` 缺 `WS_EX_NOACTIVATE`，`PopupAt` 前未调用 `SetForegroundWindow`；<br>5) `THbTrayIcon.FOverlayIcon`（L134）已存在但无严重度色阶。 | `d0_repro.log` `[4]` 实测子按钮接收 `WM_KILLFOCUS` 后窗体 `Visible` 从 `TRUE` 变为 `FALSE`。D4 改用 `WM_ACTIVATE(WA_INACTIVE)` 检查 `IsChild` 与 `GW_OWNER` 链。 |
| 8 | 布局持久化 | `THbDisplayStateManager`、`THbLayoutPresetManager`、`THbSectionLayoutSnapshot` 能否承载停靠树 | **CONFIRMED WITH GAP（边界已定）**。[`Core/DeepBase.HB.State.Storage.pas`](../../../Core/DeepBase.HB.State.Storage.pas#L32-L40,L588-L615) 的 `THbFieldType` 中 **`ftGeometry` 硬限 ≤64 字符**、`ftIdentifier` 硬限 ≤64 且仅允许字母数字及 `_.:-`；[`Core/DeepBase.HB.Layout.Types.pas`](../../../Core/DeepBase.HB.Layout.Types.pas) `THbLayoutPresetManager` 强绑 1D `Ratio`。 | `d0_repro.log` `[5]` 实测 67 字节 JSON 被 `ftGeometry` 拒绝。按修订工单 §3 D1：禁止写 `ftGeometry` 或 `THbLayoutPresetManager`，D1 交付纯 JSON 序列化/反序列化（及可选 `ftLayoutJson` 槽位），多视角 Preset 持久化归宿主。 |
| 9 | 测试覆盖 | `Tests/` 中无 `THbDockSite`、`THbFloatIsland` 引用 | **CONFIRMED**。`Tests/` 仅 `Test.DeepBase.HB.Tray.pas` 测托盘数据、徽章渲染与 `THbSplash` 3 条用例、`Tests/Probes/HB-UIShellProbe/HB.UIShellProbe.dpr` 测 `THbFloatingWindowManager`；Dock 容器、多屏保护、Flyout、Toast 堆叠零单测。 | 需新建 `Tests/Test.DeepBase.HB.Dock.pas` 并在 D1–D5 全量补齐单测与 3 轮 20 面板句柄压力测试。 |
| 10 | 零子句柄浮卡 (`THbSplash`) | 基于 `VCL/DeepBase.VCL.HB.Splash.pas` 增量升级，不重写第二套浮卡框架 | **CONFIRMED（含 D4b 重点核实）**。[`VCL/DeepBase.VCL.HB.Splash.pas`](../../../VCL/DeepBase.VCL.HB.Splash.pas)（1262 行）：零子 HWND 全 GDI+ 自绘、共享 `THbAnimationScheduler`、DWM 圆角 + `ComputeOuterBorderColor`、自带 `YieldForModal` 钩子。**关键核实**：<br>1) `ShowSplash`（L712-715）先设 `Visible := True` 再调 `ShowWindow(SW_SHOWNOACTIVATE)`，会触发激活抢焦点；<br>2) `WMExitSizeMove`（L644-648）内联硬编码工作区钳位，应收敛复用 `THbMonitorGuardMath`；<br>3) `THbSplashOptions` 为 `record`，追加字段并用 `Default()` 可保持 100% 调用向后兼容。 | `Test.DeepBase.HB.Tray.pas` 已有 3 条 `TTestHbSplash` 回归用例。D4b 复用其零子 HWND 核，Toast 堆叠拆独立单元以守住 2000 行红线。 |

---

## 二、Gate 0 新建/扩展落位声明

| 动作 | 路径 | 复用检查（最近邻） | 不复用/独立成文件理由 | Layout 白名单 |
|---|---|---|---|---|
| **扩展** | `Core/DeepBase.HB.Dock.Types.pas` | 本单元（57 行） | 契约与纯函数 SSOT：扩展节点/内容契约类型及 **`THbMonitorGuard` 纯函数**（供 D1/D3/D4 共用） | `Core` |
| **新建** | `Core/DeepBase.HB.Dock.Model.pas` | `Core/DeepBase.HB.Layout.Types.pas:THbLayoutPresetManager` | `THbLayoutPresetManager` 仅管理单一 1D 分割比例，不承载 `Split`/`TabGroup`/`Float` 树操作与 `hb.dock.layout.v1` JSON 解析；工单 §4 明确预期 `DeepBase.HB.Dock.Model.pas` | `Core`（登记 `DeepBaseCore.dpk`） |
| **扩展** | `Core/DeepBase.HB.Floating.Types.pas` | 本单元（438 行） | 扩展 `Unlimited: Boolean`、`RaiseOnExceeded: Boolean` 与悬浮选项契约 | `Core` |
| **扩展** | `Core/DeepBase.HB.Tray.Types.pas` | 本单元（69 行） | 扩展 `THbTrayBadgeSeverity` 及纯函数化 Flyout 定位、防抖竞态与失焦收起判定 | `Core` |
| **扩展** | `Core/DeepBase.HB.State.Storage.pas`（可选槽位） | 本单元（1063 行） | 如宿主使用 `THbDisplayStateManager` 存布局树，增补 `ftLayoutJson`（JSON 结构校验 + ≤64KB + PII 守卫），禁止写 `ftGeometry` | `Core` |
| **扩展** | `VCL/DeepBase.VCL.HB.Dock.pas` | 本单元（293 行） | 升级 `THbDockSite`/`THbDockPanel`（组合复用 `THbSplitter` + `THbPageViewHost`）、透明穿透引导浮层、`THbMonitorGuard` VCL 封装与熔断隔离 | `VCL` |
| **扩展** | `VCL/DeepBase.VCL.HB.Floating.pas` | 本单元（395 行） | 补齐置顶（`SWP_NOACTIVATE`）、透明度、穿透及 `ResetInteractive`、不抢焦点（`SW_SHOWNOACTIVATE` + `MA_NOACTIVATE`）、四角吸附、`WM_DPICHANGED`、回写 `UpdateBounds` | `VCL` |
| **扩展** | `VCL/DeepBase.VCL.HB.Tray.pas` | 本单元（996 行） | `WM_ACTIVATE(WA_INACTIVE)` 替代 `WMKillFocus`、左键/双击防抖竞态、严重度角标（RAII 释放 `HICON`）与多行摘要 Tooltip | `VCL` |
| **新建** | `VCL/DeepBase.VCL.HB.TrayFlyout.pas` | `VCL/DeepBase.VCL.HB.Tray.pas:THbTrayMenuForm` | 原 `Tray.pas` 已近千行且耦合离散菜单项列表；工单 §4 明确要求“新增 Flyout 优先独立单元”，承载任意内容控件与四边定位 | `VCL`（登记 `DeepBaseVCL.dpk`） |
| **扩展** | `VCL/DeepBase.VCL.HB.Splash.pas` | 本单元（1262 行） | 5 项向后兼容增量（严重度、多自绘药丸按钮、倒计时悬停暂停、真不抢焦点+锚点、`YieldForModal`），保持零子 HWND 架构并远离 2000 行上限 | `VCL` |
| **新建** | `VCL/DeepBase.VCL.HB.ToastStack.pas` | `VCL/DeepBase.VCL.HB.Splash.pas:THbSplashForm` | `Splash.pas` 已 1262 行且定位单实例等宽启动/等待卡；工单 §3 D4b/§4 明确要求 Toast 堆叠队列独立单元，复用 `THbSplash` 零子句柄绘制内核与 `THbMonitorGuardMath` | `VCL`（登记 `DeepBaseVCL.dpk`） |
| **新建** | `Tests/Test.DeepBase.HB.Dock.pas` | `Tests/Test.DeepBase.HB.Tray.pas` | D1–D5 纯函数、模型、控件、Toast 堆叠合并及 3 轮资源回落测试集中入口 | `Tests`（登记 `DeepBaseTests.dpr`） |

---

## 三、仅含接口声明的 API 草案（待主控确认冻结）

> 遵循约定：仅含公共类型、接口、纯函数与类方法声明（无实现体）；注释只写 why/契约边界。

### 3.1 `THbMonitorGuard` 纯函数（优先冻结，供 D1 / D3 / D4 共用，`Core/DeepBase.HB.Dock.Types.pas`）

```pascal
unit DeepBase.HB.Dock.Types;

type
  THbDockPosition = (
    dpLeft,
    dpRight,
    dpTop,
    dpBottom,
    dpCenterTab,
    dpFloatWindow
  );
  THbDockPositions = set of THbDockPosition;

  THbDockGuideZone = (
    dgzNone,
    dgzLeft,
    dgzRight,
    dgzTop,
    dgzBottom,
    dgzCenterTab
  );

  /// <summary>
  /// Anchor/saved placement relative to target monitor workarea in 96-DPI logical DIPs
  /// so cross-DPI and monitor-topology recovery stays invariant.
  /// </summary>
  THbMonitorPlacement = record
    MonitorId: string;
    RelLeftDip: Single;
    RelTopDip: Single;
    WidthDip: Single;
    HeightDip: Single;
    SavedDPI: Integer;
    class function DefaultPlacement: THbMonitorPlacement; static;
  end;

  THbMonitorWorkareaInfo = record
    MonitorId: string;
    BoundsRect: TRect;
    WorkareaRect: TRect;
    DPI: Integer;
    IsPrimary: Boolean;
  end;

  /// <summary>
  /// Pure monitor math shared by D1 layout validation, D3 floating/window guard, and D4 tray flyout
  /// to guarantee a single source of clamping truth across negative-coordinate and mixed-DPI displays.
  /// </summary>
  THbMonitorGuardMath = record
    class function TitleBarVisibleArea(const AWindowRect, AWorkarea: TRect;
      ATitleHeightPx: Integer): Integer; static;
    class function IsTitleBarSufficientlyVisible(const AWindowRect: TRect;
      const AMonitors: TArray<THbMonitorWorkareaInfo>;
      ATitleHeightPx: Integer; AMinVisiblePxWidth: Integer = 48;
      AMinVisiblePxHeight: Integer = 16): Boolean; static;
    class function SelectTargetMonitor(const AWindowRect: TRect;
      const AMonitors: TArray<THbMonitorWorkareaInfo>;
      const APreferredMonitorId: string = ''): Integer; static;
    class function ClampWindowToWorkarea(const AWindowRect, AWorkarea: TRect;
      ATargetDPI: Integer; ATitleHeightDip: Single = 32.0;
      AMaxWorkareaRatio: Single = 0.92; AMinVisibleWidthDip: Single = 64.0): TRect; static;
    class function ClampOverlayToWorkarea(const ACandidateRect, AWorkarea: TRect;
      ATargetDPI: Integer; AMarginDip: Single = 8.0): TRect; static;
    class function CaptureRelativePlacement(const AWindowRect: TRect;
      const AMonitor: THbMonitorWorkareaInfo): THbMonitorPlacement; static;
    class function ResolveRelativePlacement(const APlacement: THbMonitorPlacement;
      const AMonitors: TArray<THbMonitorWorkareaInfo>;
      AMaxWorkareaRatio: Single = 0.92): TRect; static;
  end;
```

### 3.2 停靠布局模型（`Core/DeepBase.HB.Dock.Types.pas` + `Core/DeepBase.HB.Dock.Model.pas`）

```pascal
unit DeepBase.HB.Dock.Model;

const
  HB_DOCK_LAYOUT_SCHEMA_V1 = 'hb.dock.layout.v1';
  HB_DOCK_MAX_JSON_BYTES   = 65536; // 64KB hard cap against malformed/oversized payloads
  HB_DOCK_MAX_TREE_DEPTH   = 8;     // prevents pathological deep recursion
  HB_DOCK_MAX_NODE_COUNT   = 32;

type
  THbDockNodeKind = (dnkSplit, dnkTabGroup, dnkFloat);
  THbDockSplitOrientation = (dsoHorizontal, dsoVertical);

  THbDockLayoutImportResult = record
    Success: Boolean;
    DroppedUnknownInstanceIds: TArray<string>;
    ErrorCode: string;
    ErrorMessage: string;
  end;

  THbDockNode = class
  public
    function Kind: THbDockNodeKind; virtual; abstract;
    function Clone: THbDockNode; virtual; abstract;
    property NodeId: string read FNodeId write FNodeId;
    property Parent: THbDockNode read FParent;
  end;

  THbDockSplitNode = class(THbDockNode)
  public
    constructor Create(AOrientation: THbDockSplitOrientation; ARatio: Single = 0.5);
    destructor Destroy; override;
    function Kind: THbDockNodeKind; override;
    function Clone: THbDockNode; override;
    property Orientation: THbDockSplitOrientation read FOrientation write FOrientation;
    property Ratio: Single read FRatio write SetRatio; // clamped [0.05 .. 0.95]
    property First: THbDockNode read FFirst write SetFirst;
    property Second: THbDockNode read FSecond write SetSecond;
  end;

  THbDockTabGroupNode = class(THbDockNode)
  public
    constructor Create;
    destructor Destroy; override;
    function Kind: THbDockNodeKind; override;
    function Clone: THbDockNode; override;
    // DeepBase treats InstanceId as opaque; business panel types/params stay in host.
    property InstanceIds: TList<string> read FInstanceIds;
    property ActiveInstanceId: string read FActiveInstanceId write FActiveInstanceId;
  end;

  THbDockFloatNode = class(THbDockNode)
  public
    constructor Create;
    destructor Destroy; override;
    function Kind: THbDockNodeKind; override;
    function Clone: THbDockNode; override;
    property InstanceIds: TList<string> read FInstanceIds;
    property ActiveInstanceId: string read FActiveInstanceId write FActiveInstanceId;
    property Placement: THbMonitorPlacement read FPlacement write FPlacement;
    property IsPinned: Boolean read FIsPinned write FIsPinned;
  end;

  /// <summary>
  /// Non-visual docking layout tree maintaining invariants (no empty TabGroup, no single-child Split).
  /// </summary>
  THbDockLayoutModel = class
  public
    constructor Create;
    destructor Destroy; override;

    procedure Clear;
    function Dock(const AInstanceId: string; ATargetPosition: THbDockPosition;
      const ATargetInstanceId: string = ''; ARatio: Single = 0.35): Boolean;
    function Undock(const AInstanceId: string): Boolean;
    function MoveToTab(const AInstanceId, ATargetGroupOrInstanceId: string;
      AInsertIndex: Integer = -1): Boolean;
    function Float(const AInstanceId: string; const APlacement: THbMonitorPlacement): Boolean;
    function Close(const AInstanceId: string): Boolean;
    function ReorderTab(const AGroupNodeId, AInstanceId: string; ANewIndex: Integer): Boolean;
    function SetActiveTab(const AInstanceId: string): Boolean;
    function SetSplitRatio(const ASplitNodeId: string; ARatio: Single): Boolean;
    function FindGroupByInstance(const AInstanceId: string; out AGroup: THbDockTabGroupNode): Boolean;
    function FindFloatByInstance(const AInstanceId: string; out AFloat: THbDockFloatNode): Boolean;
    function ContainsInstance(const AInstanceId: string): Boolean;
    function ValidateTree(out AErrorReason: string): Boolean;

    // Pure versioned JSON API; multi-workspace preset storage remains owned by host.
    function ExportToJson: string;
    function TryImportFromJson(const AJson: string;
      const AKnownInstanceIds: TArray<string>;
      const AMonitors: TArray<THbMonitorWorkareaInfo>;
      out AResult: THbDockLayoutImportResult): Boolean;

    // Optional single-slot persistence on THbDisplayStateManager (requires ftLayoutJson, never ftGeometry).
    function SaveToStateManager(AManager: THbDisplayStateManager;
      const AContext: THbLayoutContextKey): Boolean;
    function LoadFromStateManager(AManager: THbDisplayStateManager;
      const AContext: THbLayoutContextKey;
      const AKnownInstanceIds: TArray<string>;
      const AMonitors: TArray<THbMonitorWorkareaInfo>;
      out AResult: THbDockLayoutImportResult): Boolean;

    property Root: THbDockNode read FRoot;
    property FloatNodes: TObjectList<THbDockFloatNode> read FFloatNodes;
    property OnChanged: TNotifyEvent read FOnChanged write FOnChanged;
  end;
```

### 3.3 面板内容契约与订阅管理（`Core/DeepBase.HB.Dock.Types.pas`）

```pascal
type
  THbDockPanelLifecycleState = (
    dplsCreated,
    dplsAttached,
    dplsHidden,
    dplsClosing,
    dplsDisposed,
    dplsFaulted
  );

  THbDockPanelOwnership = (dpoCallerOwned, dpoHostOwned);

  THbDockUnsubscribeProc = reference to procedure;

  /// <summary>
  /// Tracks theme/animation/i18n/worker subscriptions so Dispose unsubscribes deterministically
  /// before HWND teardown.
  /// </summary>
  IHbDockSubscriptionBag = interface
    ['{D7E2B6C1-4B8F-49A2-8D90-63A5A1E4F201}']
    procedure Add(const AUnsubscribe: THbDockUnsubscribeProc);
    procedure DisposeAll;
    function Count: Integer;
  end;

  /// <summary>
  /// Panel content lifecycle contract. VCL Reparent may recreate child HWNDs, but Delphi
  /// objects and logical state MUST survive surface transitions without rebuilding business objects.
  /// OnDispose is guaranteed to execute on the main thread.
  /// </summary>
  IHbDockPanelContent = interface
    ['{A41E92F8-2C6D-4D7E-9F1B-8E4C72D15390}']
    function GetInstanceId: string;
    function GetTitle: string;
    procedure OnAttached(const ASiteOrForm: TObject; const ASubscriptions: IHbDockSubscriptionBag);
    procedure OnBeforeReparent(ANewSurface: THbDockPosition);
    procedure OnAfterReparent(ANewSurface: THbDockPosition);
    procedure OnBeforeClose(var ACanClose: Boolean);
    procedure OnClosed;
    procedure OnDispose;
  end;

  THbDockPanelClosingEvent = procedure(Sender: TObject; var CanClose: Boolean) of object;
  THbDockPanelFaultEvent = procedure(Sender: TObject; const AInstanceId, AStep: string; AException: Exception) of object;
```

### 3.4 `THbDockSite` / `THbDockPanel` 扩展与 VCL `THbMonitorGuard`（`VCL/DeepBase.VCL.HB.Dock.pas`）

```pascal
unit DeepBase.VCL.HB.Dock;

type
  THbDockPanel = class(THbCustomControl)
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    procedure AttachContent(AContentControl: TControl;
      AOwnership: THbDockPanelOwnership = dpoCallerOwned);
    function RequestClose: Boolean;
    // Enforces Owner <> Parent; unparents before freeing FFloatForm to prevent double-free.
    procedure TearOffToFloat(const AOptions: THbFloatingOptions); overload;
    procedure TearOffToFloat; overload;
    procedure DockBackTo(ASite: THbDockSite; APosition: THbDockPosition);

    property InstanceId: string read FInstanceId write FInstanceId;
    property IsFloating: Boolean read FIsFloating;
    property FloatForm: THbFloatingForm read FFloatForm;
    property LifecycleState: THbDockPanelLifecycleState read FLifecycleState;
    property LastFaultMessage: string read FLastFaultMessage;
    property Subscriptions: IHbDockSubscriptionBag read FSubscriptions;
    property ContentControl: TControl read FContentControl;
    property ContentContract: IHbDockPanelContent read FContentContract write FContentContract;
    property Ownership: THbDockPanelOwnership read FOwnership write FOwnership;
  published
    property Align;
    property Anchors;
    property Title: string read FTitle write SetTitle;
    property Position: THbDockPosition read FPosition write FPosition default dpCenterTab;
    property AllowedAreas: THbDockPositions read FAllowedAreas write FAllowedAreas
      default [dpLeft, dpRight, dpTop, dpBottom, dpCenterTab, dpFloatWindow];
    property CanClose: Boolean read FCanClose write FCanClose default True;
    property CanFloat: Boolean read FCanFloat write FCanFloat default True;
    property ShowHeader: Boolean read FShowHeader write SetShowHeader default True;
    property OnClosing: THbDockPanelClosingEvent read FOnClosing write FOnClosing;
    property OnClosed: TNotifyEvent read FOnClosed write FOnClosed;
    property OnContentFault: THbDockPanelFaultEvent read FOnContentFault write FOnContentFault;
  end;

  /// <summary>
  /// Model-driven dock container composing THbSplitter + THbPageViewHost (v1 max interactive
  /// split depth <= 2, center tab group, float windows) with a transparent click-through guide overlay.
  /// </summary>
  THbDockSite = class(THbCustomControl)
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    procedure DockPanel(APanel: THbDockPanel; APosition: THbDockPosition;
      const ATargetInstanceId: string = ''; ARatio: Single = 0.35); overload;
    procedure DockPanel(APanel: THbDockPanel; APosition: THbDockPosition); overload;
    procedure UndockPanel(APanel: THbDockPanel);
    function ClosePanel(const AInstanceId: string): Boolean;
    function FindPanel(const AInstanceId: string): THbDockPanel;
    procedure ApplyLayoutModel;
    function HitTestGuideZone(const APt: TPoint; AIsClientPt: Boolean = True): THbDockGuideZone;

    property Panels: TList<THbDockPanel> read FPanels;
    property LayoutModel: THbDockLayoutModel read FLayoutModel;
    property ActiveGuideZone: THbDockGuideZone read FActiveGuideZone write SetActiveGuideZone;
    property AllowedAreas: THbDockPositions read FAllowedAreas write FAllowedAreas;
    property MinPaneDip: Single read FMinPaneDip write SetMinPaneDip; // default 120.0
    property TabBarHeightDip: Single read FTabBarHeightDip write SetTabBarHeightDip; // default 32.0
    property SplitterThicknessDip: Single read FSplitterThicknessDip write SetSplitterThicknessDip; // default 4.0
    property MaxInteractiveSplitDepth: Integer read FMaxInteractiveSplitDepth write SetMaxInteractiveSplitDepth; // default 2 (layered below HB_DOCK_MAX_TREE_DEPTH=8)
    property OnLayoutChanged: TNotifyEvent read FOnLayoutChanged write FOnLayoutChanged;
    property OnPanelFault: THbDockPanelFaultEvent read FOnPanelFault write FOnPanelFault;
  end;

  /// <summary>VCL adapter over THbMonitorGuardMath (replaces center-point-only RescueOffScreenWindow).</summary>
  THbMonitorGuard = class
  public
    class function CaptureMonitors: TArray<THbMonitorWorkareaInfo>; static;
    class function EnsureWindowVisible(AForm: TCustomForm; ATitleBarHeightDip: Single = 32.0): Boolean; static;
    class function CapturePlacement(AForm: TCustomForm): THbMonitorPlacement; static;
    class procedure RestorePlacement(AForm: TCustomForm; const APlacement: THbMonitorPlacement;
      AMaxWorkareaRatio: Single = 0.92); static;
    class procedure HandleDpiChanged(AForm: TCustomForm; ANewPPI: Integer; PSuggestedRect: PRect = nil); static;
    class procedure HandleDisplayChange(AForm: TCustomForm; const ALastPlacement: THbMonitorPlacement); static;
  end;
```

### 3.5 悬浮策略与选项（`Core/DeepBase.HB.Floating.Types.pas` + `VCL/DeepBase.VCL.HB.Floating.pas`）

```pascal
unit DeepBase.HB.Floating.Types;

type
  THbFloatingAnchor = (faFree, faTopLeft, faTopRight, faBottomLeft, faBottomRight);

  THbFloatingOptions = record
    Topmost: Boolean;
    Opacity: Byte;          // Win32 raw Alpha [102..255], default 255
    ClickThrough: Boolean;  // WS_EX_LAYERED or WS_EX_TRANSPARENT; requires ResetInteractive escape hatch
    NoActivate: Boolean;    // SW_SHOWNOACTIVATE + WM_MOUSEACTIVATE=MA_NOACTIVATE
    Anchor: THbFloatingAnchor;
    AnchorMarginDip: Single;
    class function DefaultOptions: THbFloatingOptions; static;
    class function PercentToAlpha(APercent: Integer): Byte; static; // clamps 40..100 -> 102..255
  end;

  // THbFloatingCapacityPolicy additions:
  //   Unlimited: Boolean;       // explicit switch; never silently reset <=0 to DefaultPolicy
  //   RaiseOnExceeded: Boolean; // default False (RegisterOrReuse returns False instead of raising)
  //   class function UnlimitedPolicy(ARaiseOnExceeded: Boolean = False): THbFloatingCapacityPolicy; static;
```

```pascal
unit DeepBase.VCL.HB.Floating;

type
  THbFloatingForm = class(TCustomForm)
  public
    procedure ApplyOptions(const AOptions: THbFloatingOptions);
    procedure SetTopmost(AEnabled: Boolean); // SetWindowPos(HWND_TOPMOST/NOTOPMOST, SWP_NOACTIVATE), no RecreateWnd
    procedure SetOpacity(AAlpha: Byte);
    procedure SetClickThrough(AEnabled: Boolean);
    procedure ResetInteractive; // code escape hatch: clears WS_EX_TRANSPARENT
    procedure SnapToAnchor(AAnchor: THbFloatingAnchor; AMarginDip: Single = 12.0);
    property Options: THbFloatingOptions read FOptions write ApplyOptions;
    property IsClickThrough: Boolean read GetIsClickThrough;
  end;

  // THbFloatingWindowManager enhancements:
  // - Honors APolicy.Unlimited without resetting to DefaultPolicy.
  // - Calls FRegistry.UpdateBounds on move/resize/DPI change.
  // - Exposes ResetAllClickThroughInteractive escape hatch.
```

### 3.6 托盘 Flyout 与托盘增强（`Core/DeepBase.HB.Tray.Types.pas` + `VCL/DeepBase.VCL.HB.TrayFlyout.pas` + `VCL/DeepBase.VCL.HB.Tray.pas`）

```pascal
unit Core/DeepBase.HB.Tray.Types;

type
  THbTrayBadgeSeverity = (tbsNone, tbsInfo, tbsWarn, tbsError);

  THbTrayTaskbarInfo = record
    Edge: THbTaskbarEdge;
    TaskbarRect: TRect;
    WorkareaRect: TRect;
    DPI: Integer;
  end;

  THbTrayToggleDecision = (ttdOpen, ttdClose, ttdSuppressAfterDismiss);

/// <summary>Pure positioning for all 4 taskbar edges across multi-monitor workareas (clamped via THbMonitorGuardMath).</summary>
function ComputeTrayFlyoutBounds(const AAnchorPt: TPoint; const AFlyoutSizeDip: TSize;
  const ATaskbar: THbTrayTaskbarInfo; AMarginDip: Single = 8.0): TRect;

/// <summary>Pure focus-loss predicate for WM_ACTIVATE(WA_INACTIVE): dismiss only outside self/children/GW_OWNER chain.</summary>
function ShouldDismissTrayFlyout(ATargetHwnd, AFlyoutHwnd: NativeUInt;
  AIsChildOfFlyout, AIsInOwnerChain: Boolean): Boolean;

/// <summary>Pure toggle/debounce decision resolving left-click vs deactivate-dismiss race.</summary>
function ResolveTrayFlyoutToggle(AIsCurrentlyVisible: Boolean;
  AMsSinceLastDismiss, ADebounceMs: Int64): THbTrayToggleDecision;
```

```pascal
unit VCL/DeepBase.VCL.HB.TrayFlyout;

type
  THbTrayFlyout = class(TComponent)
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    procedure SetContent(AContent: TControl; AOwnership: THbDockPanelOwnership = dpoCallerOwned);
    procedure PopupAtTray;
    procedure PopupAt(X, Y: Integer);
    procedure ToggleAtTray;
    procedure Dismiss;
    function IsVisible: Boolean;
    class function QueryTaskbarInfoForPoint(const APt: TPoint): THbTrayTaskbarInfo; static;

    property Content: TControl read FContent;
    property FlyoutWidthDip: Single read FFlyoutWidthDip write FFlyoutWidthDip;
    property FlyoutHeightDip: Single read FFlyoutHeightDip write FFlyoutHeightDip;
    property DismissToggleDebounceMs: Integer read FDismissToggleDebounceMs write FDismissToggleDebounceMs default 200;
    property OnShow: TNotifyEvent read FOnShow write FOnShow;
    property OnDismiss: TNotifyEvent read FOnDismiss write FOnDismiss;
  end;
```

```pascal
// Additions to VCL/DeepBase.VCL.HB.Tray.pas:
// - THbTrayMenuForm: replace unconditional WMKillFocus Hide with WM_ACTIVATE(WA_INACTIVE) checking IsChild / GW_OWNER chain.
// - THbTrayIcon:
//     property BadgeSeverity: THbTrayBadgeSeverity read FBadgeSeverity write SetBadgeSeverity default tbsNone;
//     property ToolTipLines: TStrings read FToolTipLines;
//     property ClickDebounceMs: Integer read FClickDebounceMs write FClickDebounceMs default 220;
//     property OnLeftClick: TNotifyEvent read FOnLeftClick write FOnLeftClick;
//     // FOverlayIcon rendering enforces RAII HICON cleanup on every update.
//     class function RenderOverlayBitmap(ABase: TIcon; ABadgeCount: Integer;
//       ASeverity: THbTrayBadgeSeverity; ABreathingDot: Boolean; ABreathPhase: Single; APPI: Integer): TBitmap; overload; static;
```

### 3.7 D4b · 零子句柄 `THbSplash` 增量扩展与 `THbToastStack`（`VCL/DeepBase.VCL.HB.Splash.pas` + `VCL/DeepBase.VCL.HB.ToastStack.pas`）

```pascal
unit DeepBase.VCL.HB.Splash; // 5 backward-compatible increments; zero child HWND preserved

type
  THbSplashSeverity = (ssInfo, ssSuccess, ssWarn, ssDanger);

  THbSplashAnchor = (saCenter, saBottomRight, saTopCenter);

  THbSplashAction = record
    ActionId: string;
    Caption: string;
    IsPrimary: Boolean;
    CloseOnClick: Boolean;
    OnClick: TNotifyEvent;
  end;

  THbSplashActionEvent = procedure(Sender: TObject; const AActionId: string) of object;

  // Backward-compatible additions to THbSplashOptions (Default()-safe):
  //   Severity: THbSplashSeverity;        // ssInfo default -> drives 3px top accent bar & icon color
  //   Actions: TArray<THbSplashAction>;   // <= 3 self-painted pill buttons (zero child HWND); empty falls back to HideCaption
  //   AutoCloseSec: Integer;              // >0 enables bottom countdown bar via THbAnimationScheduler; pauses on hover
  //   AllowActivate: Boolean;             // False default = non-focus-stealing (WS_EX_NOACTIVATE + SW_SHOWNOACTIVATE); True allows activation
  //   Anchor: THbSplashAnchor;            // saCenter default; saBottomRight / saTopCenter clamped via THbMonitorGuardMath
  //   OnActionClick: THbSplashActionEvent;
  //   OnAutoClosed: TNotifyEvent;

  // THbSplashForm & THbSplash static facade:
  // - Keep all existing THbSplash.Show / ShowOptions / Update / UpdateProgress / Dismiss / YieldForModal signatures intact.
  // - Expose YieldForModal hook for host high-Z confirmation cards.
  // - Pure countdown step helper for headless unit tests:
  //   class function StepCountdownMs(ARemainingMs, ADeltaMs: Double; AIsHovered: Boolean): Double; static;
```

```pascal
unit DeepBase.VCL.HB.ToastStack; // independent unit reusing THbSplash zero-child-HWND render kernel

const
  HB_TOAST_MAX_VISIBLE = 3;

type
  THbToastItem = record
    ToastId: string;
    GroupKey: string; // identical GroupKey or burst overflow folds into "+N 条相似通知" pill
    Title: string;
    Message: string;
    Severity: THbSplashSeverity;
    Actions: TArray<THbSplashAction>;
    DurationSec: Integer;
    CreatedTickMs: Int64;
    CoalescedCount: Integer;
  end;

  /// <summary>
  /// Pure stack layout & burst-coalescing engine for headless unit testing.
  /// High-severity protection: low-severity (ssInfo/ssWarn) never evicts active ssDanger;
  /// newly pushed ssDanger preferentially replaces the oldest low-severity slot.
  /// </summary>
  THbToastStackModel = class
  public
    constructor Create(AMaxVisible: Integer = HB_TOAST_MAX_VISIBLE; ABurstWindowMs: Int64 = 1500);
    destructor Destroy; override;

    procedure Push(const AItem: THbToastItem; ANowTickMs: Int64);
    function Dismiss(const AToastId: string): Boolean;
    procedure Clear;
    function VisibleItems: TArray<THbToastItem>; // count guaranteed <= MaxVisible
    function CoalescedOverflowCount: Integer;
    class function ComputeStackSlots(const ASizesDip: TArray<TSize>;
      const AWorkarea: TRect; ADPI: Integer; AGapDip: Single = 10.0;
      AMarginDip: Single = 16.0): TArray<TRect>; static; // clamped via THbMonitorGuardMath
  end;

  /// <summary>
  /// VCL desktop toast stack host reusing THbSplash zero-child-HWND painting & THbAnimationScheduler.
  /// Never steals focus (WS_EX_NOACTIVATE + SW_SHOWNOACTIVATE) and yields on modal/safety cards.
  /// </summary>
  THbToastStack = class
  public
    class procedure Push(const ATitle, AMessage: string;
      ASeverity: THbSplashSeverity = ssInfo; ADurationSec: Integer = 5;
      const AGroupKey: string = ''); static;
    class procedure PushOptions(const AItem: THbToastItem); static;
    class procedure Dismiss(const AToastId: string); static;
    class procedure DismissAll; static;
    class procedure YieldForModal; static;
    class function ActiveWindowCount: Integer; static; // always <= 3
  end;
```

---

## 四、待主控冻结确认点

1. **优先冻结 `THbMonitorGuardMath` 纯函数**：确认 §3.1 签名供 D1/D3/D4/D4b 共用，不另建第二套钳位逻辑。
2. **模型与 `InstanceId` 边界**：确认 D1 `THbDockLayoutModel` 仅持有不透明 `InstanceId`、限制 `≤64KB / 深度 ≤8 / 节点 ≤32`、仅交付纯 JSON API（及可选 `ftLayoutJson` 槽位，不写 `ftGeometry`、不动 `THbLayoutPresetManager`）。
3. **其余 API 草案（含 D4b `THbSplash` / `THbToastStack`）与 Gate 0 落位**：确认 §3.2–§3.7 接口签名及 §二 Gate 0 落位后，立即解除停等并连续推进 D1–D5（优先同轨交付 D4 `THbTrayFlyout` + D4b `THbSplash`/`THbToastStack` 以解除 DueRun 内测阻塞）。
