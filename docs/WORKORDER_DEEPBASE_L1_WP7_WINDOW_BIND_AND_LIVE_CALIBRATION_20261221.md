# 工单：DeepBase L1-WP7 — 双模找窗、防复用绑定与「一屏一时段」现场校准层（V3 终稿）

> **状态**：`ISSUED`（签发给 **Line-1 一线** 实施；主控本轮零生产 `.pas` 改动） · **日期**：`2026-12-21`
> **底座基线**：`D:\_Progs\02Business\DeepBase`（`master @ 2758b183`）
> **跨线门**：完成后回交四件套报主控签发 **`Gate-H4`**，解锁 Phase 1（`#17 DeepUiMap`、`#16 AsTold`）与 Phase 2（`#01 DeepAxis`、`#14 DueRun`）挂接与 UI 接入。
> **评审溯源（两轮双异族模型红队审定，核心缺陷已全量闭环）**：
> - Round 1 `gpt-6.3-astra`（`5 P0 + 9 P1 + 5 P2`）：[R1 Red-Team Review: DeepBase L1-WP7 Window Finder \& Live Calibration ...](t3-thread://v2/2f545548-6bf9-4fff-adb0-11c9ce13273c/thread:delegated-task:command%3Amcp%3Af3f77223-fde7-4cd4-b5bc-a43346dea2c8%3Adelegate-task%3Al1-wp7-r1-astra63)
> - Round 1 `claude-opus-5-5`（`5 P0 + 8 P1 + 6 P2` + 瘦身清单）：[R1 Red-Team Review: DeepBase L1-WP7 Window Finder \& Live Calibration ...](t3-thread://v2/2f545548-6bf9-4fff-adb0-11c9ce13273c/thread:delegated-task:command%3Amcp%3Af3f77223-fde7-4cd4-b5bc-a43346dea2c8%3Adelegate-task%3Al1-wp7-r1-opus55-v2)
> - Round 2 `gpt-6.3-astra`（`BLOCK` → `8 P0 + 9 P1` 二阶压测条款已全量钉死入本 V3）：[R2 Convergence Review: DeepBase L1-WP7 V2 (astra6.3)](t3-thread://v2/2f545548-6bf9-4fff-adb0-11c9ce13273c/thread:delegated-task:command%3Amcp%3Ac4405b58-0adf-41d0-a4c1-bce92eadaad4%3Adelegate-task%3Al1-wp7-r2-astra63)
> - Round 2 `claude-opus-5-5`（49 步只读源码取证，`52,247 B` 推理已归档；后续 Antigravity 触达第三方配额上限、`:8000` `claudeAgent` 报 `503` 未动用付费 `@code`）：[R2 Convergence Review: DeepBase L1-WP7 V2 (opus5.5)](t3-thread://v2/2f545548-6bf9-4fff-adb0-11c9ce13273c/thread:delegated-task:command%3Amcp%3Ac4405b58-0adf-41d0-a4c1-bce92eadaad4%3Adelegate-task%3Al1-wp7-r2-opus55)、[R2 Convergence \& Cross-Exam Review: DeepBase L1-WP7 V2 (opus5.5)](t3-thread://v2/2f545548-6bf9-4fff-adb0-11c9ce13273c/thread:delegated-task:command%3Amcp%3A68ba580e-cf79-476f-b4a3-92e24e2a8e60%3Adelegate-task%3Al1-wp7-r2-opus55-ca)

---

## §0 Gate 0 新建文件三行声明（4 项：本工单 + 3 个新 `.pas` 单元）

1. **`docs/WORKORDER_DEEPBASE_L1_WP7_WINDOW_BIND_AND_LIVE_CALIBRATION_20261221.md`（本工单）**
   - 复用检查：现有最近邻为 `tasks.md` 与 `docs/` 下既有架构/工单说明。
   - 不复用理由：跨 5 个切片的 V3 正式契约与安全边界须独立成单锁定，避免淹没 `tasks.md` 主台账。
   - 落位：`docs/`（仓库既有文档目录）。
2. **`Features/DeepBase.Platform.Win32.WindowFinder.pas`（`L1-WP7B` 新建，`<= 500` 行，零 VCL 引用）**
   - 复用检查：现有最近邻为 [DeepBase.Platform.Win32.Focus.pas](file:///D:/_Progs/02Business/DeepBase/Features/DeepBase.Platform.Win32.Focus.pas) 与 [DeepBase.Desktop.Actor.Engine.pas:1108](file:///D:/_Progs/02Business/DeepBase/Features/DeepBase.Desktop.Actor.Engine.pas#L1108) `DefaultEnvCapture`（下游重复件 `DeepUiMap.Recorder.pas:183`）。
   - 不复用理由：多维找窗、UWP/Electron 过滤、常驻句柄防复用绑定、`QueryDisplayConfig` EDID 屏指纹与 `WindowFromPoint` 命中属独立纯 Win32 能力，塞入 `Focus.pas` 或 `Engine.pas` 违反职责边界。
   - 落位：`DeepBasePlatform.dpk` / `Scripts/v2/package-dag.json` `platform`（同步增补 `scan_globs` / `globs` / `public_globs`）。
3. **`Features/DeepBase.Desktop.Actor.Calibration.pas`（`L1-WP7C` 新建，`<= 600` 行，零 `Vcl.Forms` 引用）**
   - 复用检查：现有最近邻为 [DeepBase.Desktop.Actor.ProfileStore.pas](file:///D:/_Progs/02Business/DeepBase/Features/DeepBase.Desktop.Actor.ProfileStore.pas) 与 [DeepBase.Desktop.Actor.Types.pas](file:///D:/_Progs/02Business/DeepBase/Features/DeepBase.Desktop.Actor.Types.pas)。
   - 不复用理由：`ProfileStore.pas` 专责签名只读母版与 `consumer.db` 熔断，`gui_calibration.db`（`DELETE` 日志）读写、墓碑校验与 `ApplyCalibrationPrior` 先验变换须独立生命周期与单写角色边界。
   - 落位：`DeepBaseDesktopActor.dpk` / `Scripts/v2/package-dag.json` `automation.actor`。
4. **`VCL/DeepBase.VCL.HB.CalibrationBar.pas`（`L1-WP7E` 新建，`<= 700` 行，零 `DeepBase.Desktop.Actor.*` 引用）**
   - 复用检查：现有最近邻为 `VCL/DeepBase.VCL.HB.WebViewHost.pas`（`ui.vcl.hb`）。
   - 不复用理由：走查条、Spy++ 拖拽准星与暂停态参数表属 VCL 展示层，与浏览器宿主无生命周期共享；控制器接口 `IHbCalibrationController` 与轻量 VM 记录直接定义在本单元 `interface`（纯 RTL/Winapi），零污染 `core`/`platform`，不修改 `ui.vcl.hb.allow_deps`。
   - 落位：`DeepBaseVCL.dpk` / `Scripts/v2/package-dag.json` `ui.vcl.hb`。

> 注：自 `2026-12-21` 起全库已切换为 **`DueRun` 事后跟踪管理模式（`strict_permit=false` 默认）**——**严禁再停下来等待人类敲终端命令签发 `odd-permit`！** `L1-WP7A` 已完成并推裸仓（`DeepBase @ 9e6c416d`）；`L1-WP7B` 已暂存并通过 `26/26` 单测与 `13/13` 包 `0 warning`，可直接 `git commit` 后连贯推进 `L1-WP7C -> L1-WP7D -> L1-WP7E`。提交消息仍须写清 Gate 0 复用依据与 `L1-WP7` 切片标识，供 `DueRun` `audit-ledger.jsonl` 事后追踪与裸仓自动快进。

---

## §1 首版硬范围边界（先做安全可证的最小闭环）

- **首版开放**：
  1. 双模找窗（自动多维候选消歧 + Spy++ 拖拽准星绑窗 + 悬停热键 `Ctrl+Shift+F8` 取点）；
  2. `FrameRoot / Geometry / Content` 分离身份 + 常驻 `OpenProcess` 句柄防 PID 回收校验；
  3. 签名 `ABI 1.1` 统一客户区物理像素原点（`"geometry_origin": "client_physical_px"`）；
  4. 零写入只读探针 `VerifyProfileReadOnly` + `ProbeAndHoverStep`（`HoverMove` 唯一通道）；
  5. **仅针对 `grlRead` 与 `grlWrite` 且非 `glkWebDom`（`glkUia` / `glkVisualMap`）控件**开放生产校准先验与尺寸/DPI 租约例外；
  6. 独立 `gui_calibration.db`（`DELETE` 日志单写者 + `db_instance_guid`）+ `consumer.db` 墓碑表（`gui_calibration_revocations`）与 VCL 校准浮条。
- **首版明确砍掉 / 暂缓（禁止一线顺手夹带）**：
  1. **`grlCommit` 与 `grlDestructive`**：**零生产校准偏移、零尺寸/DPI 租约放宽**（仅允许只读 `ProbeAndHoverStep` 诊断；布局漂移须重新录制并重签母版）；
  2. **`glkWebDom`（`gamCdpDomDispatch`）**：排除出屏幕坐标校准（`Bridge.Cdp.pas:361` 最终按 selector 派发，严禁回退坐标点击；CDP 发送后传输异常须上报 `gdsDispatchUncertain`）；
  3. 弹出菜单托管控件（`#32768`）生产点击、自动 `RegionGroup` 同组连带传播、任意 `TextInputMode` 覆盖、无人值守自动重绑；
  4. 全虚拟屏 `Alpha=1` 捕鼠浮层与手写 `EnumWindows` 射线检测、`clmMonitorPersistent` 永久显示器租约、`acClientProportional` 比例锚定、`WinEventHook` 常驻线程、跨步进程内租约缓存。

---

## §2 既有源码缺陷修复基线（经两轮核实真实行号）

1. [Engine.pas:1125](file:///D:/_Progs/02Business/DeepBase/Features/DeepBase.Desktop.Actor.Engine.pas#L1125)：`DefaultEnvCapture` 删掉 `LClass=''` 时 `GetForegroundWindow` 兜底（无绑定且无类名/进程条件直接返 `gvWindowNotFound`）；多窗匹配严禁盲取首个。
2. [Engine.pas:1139](file:///D:/_Progs/02Business/DeepBase/Features/DeepBase.Desktop.Actor.Engine.pas#L1139)：改用 `PROCESS_QUERY_LIMITED_INFORMATION ($1000)`。
3. [Engine.pas:1149](file:///D:/_Progs/02Business/DeepBase/Features/DeepBase.Desktop.Actor.Engine.pas#L1149)：`DpiScalePct` 默认值改为 `100`（原误写 `96`），只要 `LHwnd <> 0` 均调 `GetDpiForWindow`。
4. [Engine.pas:1134](file:///D:/_Progs/02Business/DeepBase/Features/DeepBase.Desktop.Actor.Engine.pas#L1134) / [Locators.pas:362](file:///D:/_Progs/02Business/DeepBase/Features/DeepBase.Desktop.Actor.Locators.pas#L362)：三源几何冲突（外框 vs 客户区），按 §3.1 统一。
5. [ProfileStore.pas:20,253,978,985](file:///D:/_Progs/02Business/DeepBase/Features/DeepBase.Desktop.Actor.ProfileStore.pas#L253)：升 `CMaxSupportedAbiMinor = 1`、统一顶层 `abi_minor` 与嵌套 `abi.minor` 解析、修正无效 FireDAC `'OpenOrCreate'` 字符串、拆出只读验签 `VerifyProfileReadOnly`、修正 `LockingMode=Normal` 与单线程连接规范。
6. [Focus.pas:213,258](file:///D:/_Progs/02Business/DeepBase/Features/DeepBase.Platform.Win32.Focus.pas#L258)：缓存本进程 Integrity Level；在 `AttachThreadInput` 前对目标窗与当前前台窗双查 `IsHungAppWindow`。
7. [Engine.pas:208,241,252](file:///D:/_Progs/02Business/DeepBase/Features/DeepBase.Desktop.Actor.Engine.pas#L241)：缓存 `dwmapi` / `shcore` 函数指针；修复 `OcclusionEnumCallback` 丢弃 `SeenTarget` 与枚举返回值导致空列表假放行的漏洞。
8. [DPIMapper.pas](file:///D:/_Progs/02Business/DeepBase/Features/DeepBase.Desktop.Screen.Click.DPIMapper.pas)：文件头注记「仅限宿主 VCL UI 使用，禁止用于目标窗口几何」。

---

## §3 终稿架构硬条款（V3 唯一真相源）

### 3.1 统一几何原点与签名 `ABI 1.1`
- **`TGuiGeometryOrigin = (ggoUnknownLegacy, ggoLegacyWindowOuter, ggoClientPhysicalPx)`**。
- 签名 `profile.json` 载入 `"geometry_origin": "client_physical_px" | "window_outer_px"`（**必须位于受签名覆盖载荷内，严禁从 SQL 缓存行旁路覆写**）。
- **`ABI >= 1.1` 缺字段直接拒载**；`ABI 1.0` 老图纸无字段时置 `ggoUnknownLegacy`，保持各自既有 `EnvProvider` 的 `WindowRect` 行为零变化，**但校准租约一律拒绝挂载（`gvCalibrationRejected`）**。
- **共享客户区采集原语** `CaptureWindowGeometry(AGeometryHwnd, AFrameRootHwnd: HWND; out AOuter, AClient, AVisibleFrame: TRect; out AErr: string): Boolean`（导出供 `DefaultEnvCapture` 与 `AsTold.CaptureHostOriginEnv` 共用）：
  - 在 `try..finally` 中切换 `SetThreadDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2)`（若系统/进程无法切换则返回失败、校准拒绝）；
  - 客户区用 **`SetLastError(0); MapWindowPoints(AGeometryHwnd, 0, PRect(@LClient)^, 2)`**（两点映射 `RECT` 原生 RTL 镜像安全；返回值 `0` 时必须检查 `GetLastError = 0` 才算成功！）；
  - 可见外框（供高亮与浮条停靠）恒取 **`AFrameRootHwnd`** 的 `DWMWA_EXTENDED_FRAME_BOUNDS`（失败退回 `GetWindowRect`）；
  - 保持 **`TGuiEnvFingerprint.ComputeHash`** 既有字段语义不破（新增 `OuterWindowRectPx / ClientScreenRectPx / VisibleFrameRectPx / FrameRootHwnd / ScreenScopeKey / MonitorDpiPct` 只进 `ScopeHashV2`）。
- 黄金一致性测试拆两段：`DeepBase` 测 `DefaultEnvCapture` vs `CaptureWindowGeometry`；`AsTold` 测 `CaptureHostOriginEnv` 委托同一原语。

### 3.2 双模找窗与防复用绑定（`WindowFinder.pas`）
- **过滤与匹配**：先 `GetWindowThreadProcessId` 过滤 `SelfPid`，再安全调跨进程 `GetWindowTextW`（**严禁 `WM_GETTEXT`**）；过滤不可见、`<= 1x1`、`MonitorFromWindow(MONITOR_DEFAULTTONULL)=0`、`DWMWA_CLOAKED<>0`、有 `GW_OWNER` 弹出窗、`WS_EX_TOOLWINDOW`、`WS_EX_LAYERED` 且 `bAlpha=0`。支持 `TWindowClassMatchMode = (wcmmExact, wcmmPrefix, wcmmWildcard)` 适配 Qt/Electron。多命中必返 `wbvAmbiguousMultiMatch`。
- **三元组身份拆分**（分别存 `Hwnd / Pid / Tid / RealGetWindowClassW`）：
  - **`FrameRoot`**：`GA_ROOT`（UWP 为 `ApplicationFrameWindow`）——唯一用于前台门禁、`OcclusionEnumCallback` 锚点与外框停靠；
  - **`Geometry`**：客户区坐标基准（缺省 = `FrameRoot`；`Shift` 绑子面板时为子 `HWND`）——用于 `CaptureWindowGeometry` 与 `IsChild(FrameRoot, Geometry)` 验证；
  - **`Content`**：实际业务进程（UWP 为子窗 `Windows.UI.Core.CoreWindow` 进程，最小化成 cloaked 顶层窗时标记 `IsUwpSuspended=True` 拒绝绑定/执行）。
- **活绑定租约 `IBoundWindowLease`**（**严格仅进程内有效**）：
  - 持有 `OpenProcess(SYNCHRONIZE or PROCESS_QUERY_LIMITED_INFORMATION, False, ContentPid)`（防 OS PID 回收；PPL/杀软失败返 `wbvProtectedOrAccessDenied`）；
  - 持有随机 `BindingInstanceGuid` + 单调 `ProcessLocalEpoch`（**严禁写入持久化 `CalibrationScopeKey`！**）；
  - `VerifyBoundWindow` 校验 `WaitForSingleObject(hProc, 0) = WAIT_TIMEOUT`、`IsWindow`、`FrameRoot/Geometry/Content` 三组 `(Pid, Tid, RealClass)` 及父子/owner 关系；不符返 `wbvNeedsRebind`（只给候选，永不继承 `CommitGrant`）。
  - 诚实边界：同进程、同 TID、同类、同 HWND 重建无法仅靠轮询 100% 排除，须依赖定位器业务锚点复核。
- **EDID 物理显示器指纹 `TScreenScopeInfo`**：
  - 在 `PMv2` 上下文中通过 `QueryDisplayConfig` 将 `HMONITOR` 的 GDI 设备名匹配到 `sourceInfo`，收集对应全部 target（克隆/镜像模式排序汇总！），提取 **EDID 制造商 ID + 产品码 + 友好名 + 物理 W×H**（`monitorDevicePath` 仅作两台同型号显示器的并列消歧键，换扩展坞接口不掉租约；VM/RDP 无 EDID 时退回 `MonitorDeviceName` 并置 `IsFallbackDeviceId=True`）；
  - 并列记录 `MonitorDpiPct`（`shcore!GetDpiForMonitor` 于 `PMv2` 下取值）、`FrameRootDpiPct`（`GetDpiForWindow(FrameRootHwnd)`）及 `WindowDpiAwarenessKind`（注意：官方建议避免混用差异语义，所有 DPI 字段单独标注来源与版本）。提供 `IScreenTopologyProvider` 供纯 CLI 注入多屏/负坐标/克隆/混合 DPI 表。
- **遮挡扫描显式四态** `TOcclusionScanOutcome = (osoClearAboveTarget, osoOccluded, osoTargetNotSeen, osoEnumError)`：
  - 恒以 `FrameRootHwnd` 为锚点，仅接受可见/非 iconic/非 cloaked 顶层根窗；回调遇 `FrameRootHwnd` 置 `SeenTarget := True` 后 `Exit(False)` 早停；**若枚举结束未见 `FrameRootHwnd`（如刚销毁/最小化）或返回异常，一律失败关闭返 `gvWindowOccluded`**；
  - 校验枚举前后 `VerifyBoundWindow` 未变化。`OcclusionVerdict` **严禁对 `SelfPid` 全局豁免**。
- **`TryEnsureForeground`**：默认 `AllowAutoForeground = False`；后台/无人值守与 `grlCommit / grlDestructive` 严禁自动抢焦点。

### 3.3 先验变换、非熔断裁决与定位器唯一性（`Calibration.pas` + `Locators.pas`）
- **4 种边缘锚定**：`TGuiAnchorCorner = (acTopLeft, acTopRight, acBottomLeft, acBottomRight)`（默认推荐距期望中心最近角）。
- **总位移硬上界**：校验 **`Abs(OffX) <= LMaxShift` 且 `Abs(OffY) <= LMaxShift`**（不仅是 `|Delta|`！），其中 `LMaxShift` 默认 `Min(160, BaseClientDim div 4)`（若母版显式签名 `max_calibration_shift_px` 则取更严者）。右锚点宽从 `800 -> 1400` 即使 `Delta=0`（`OffX=600`）也必被拦截！
- **按控件判定尺寸/DPI 租约例外**：在 `FindControl` **之后**才决定是否允许租约放宽窗口尺寸/DPI 门禁——`grlCommit / grlDestructive` 永远严格遵守母版 `(DpiScalePct, ExpectedW/H)`！
- **深复制 `GuardRois` 与删除 `24px` 启发式**：
  - `ApplyCalibrationPrior` 必须**深复制** `LEffectiveControl.GuardRois` 及其每个 `ExcludeRects` 数组，严禁污染 `ABundle.Controls` 原件；
  - **删除 `<= 24px` 启发式自动平移**！存量 `GuardRois` 默认 `window_fixed` 不平移；仅签名 `ABI 1.1` 显式声明 `anchor_mode = "follow_control"` 的守卫项才随 `(OffX, OffY)` 同步平移其 `RectRel` 与全部 `ExcludeRects`；
  - 越出客户区边界或违反风险/位移规则一律返回 **新增非熔断裁决码 `gvCalibrationRejected`**（`CircuitThreshold = 0`、**非可重试**、写入 `consumer.db` 墓碑并失败关闭——绝不返 `gvGuardRoiCorrupted` 把整份 profile 熔断！）。
- **四大定位器确定性规则（严禁静默取首）**：
  - 校准态 `ExpectedRectRel.IsSet = False`（空 ROI）一律返 `gvCalibrationRejected`；
  - `EdgeZncc`：仅在 `ExpectedRectRel ± LayoutTolerancePx` 搜索（禁止全屏搜），严格执行 top-2 显著度边际校验，不假设混合 DPI 自动缩放模板；
  - `OcrLabel`：必须注入已授权本地 OCR provider（`Engine:535` 默认 `nil` 时拒效），禁空裁剪退全图，归一化后 **唯一命中**（`>1` 命中返 `gvAnchorAmbiguous`）；请求文本在 `ExpectedLabels` 内不等于 OCR 已命中；
  - `ColorMulti`：`ExpectedRectRel.IsSet` 时按 ROI 裁剪，校验全部偏移采样点都在合法域内且 **唯一命中**（`>1` 命中返 `gvAnchorAmbiguous`），禁止把合成 `5x5` 矩形当真实宽内区；
  - `UIA`：`FindAll`（限当前期望 ROI/子树）验证 **唯一命中**（`>1` 命中返 `gvAnchorAmbiguous`）。

### 3.4 `ScopeHashV2`、四态派发真相与 `LEFTDOWN` 终检
- **不可变 `TEffectiveActionSnapshot` + `ComputeScopeHashV2`**（确定性版本化序列化，**不改变 `Core\DeepBase.EHAI.Types.pas` 的 `TEhaiContextBinding` 记录布局**，`EHAI` 通过 `CreateVersioned` 的既有字符串槽位传入 `'gui_scope_v2:' + ScopeHashV2`）：
  ```text
  v2 | ConsumerId | ActionId | SlotKey | ProfileSha256 | ProfileGen | ControlKey
     | DbInstanceGuid | LeaseId | LeaseRev | LeaseRowSha256 | ScreenScopeKey
     | GeometryOrigin | ExpectedRectEffective | GuardSpecSha256
     | ActionMode | InputMethod | PayloadSha256 | EnvHash
  ```
- **`TCommitGrant.GrantSchemaVer`**：新 `ABI >= 1.1` 或挂接任何校准租约时强制 `GrantSchemaVer = 2`（拒绝旧版 Grant 降级）。
- **确认后双库复核（解决矛盾 & 1px ZNCC 抖动）**：
  - 冻结 `TEffectiveActionSnapshot`；确认后允许**只读**复核 `(DbInstanceGuid, LeaseId, LeaseRev, TombstoneMaxRev)` 是否与快照一致（任何变更或新增撤销直接返 `gvContextChangedAfterConfirm`，**绝不用新参数替换旧快照继续派发**）；
  - 重定位所得实际 `ClickPointPx` 校验：① 落入确认时的 `ConfirmedLocatedRectPx`；② 与 `ConfirmedClickPointPx` 曼哈顿距离 `<= Min(2, LayoutTolerancePx)`（避免 1px 模板抖动误杀合法确认）。
- **可选扩展接口 `IDesktopInputDeviceEx`**（保留既有 `IDesktopInputDevice` 兼容现有测试替身）：
  - 四态派发结果 `TGuiDispatchState = (gdsNotDispatched, gdsDispatchUncertain, gdsDispatched, gdsPostVerifyFailedAfterDispatch)`；
  - 设备层按真实调用阶段报告（如 `DOWN` 成功 `UP` 失败 → `gdsDispatchUncertain`；`Hover` 被用户中断 → `gdsNotDispatched` + `gvUserInterrupted`；CDP 发送后传输超时/断连 → `gdsDispatchUncertain`）；
  - 两阶段提交锁：发起前 `in_flight` → 仅 `PostVerify` 通过转 `confirmed` → `gdsDispatchUncertain` 或 `gdsPostVerifyFailedAfterDispatch` 转 `uncertain`（**严禁自动重试！**）；`gvUserInterrupted` 追加至 `TGuiGateVerdict` 末尾，映射为 `Retryable=False, Pause=True`。
- **`LEFTDOWN` 前实际光标终检（两条执行路径 `ExecuteInternal` 与 `ExecuteDestructive` 均贯通）**：
  - 在 `PMv2` 上下文对**真实 `GetCursorPos(LCurPt)`**（非期望点！）校验：① 在 `ClientScreenRectPx` 内；② 若 `LocatedRectPx` 宽高均 `> 6px`，须在 `DeflateRect(LocatedRectPx, 2, 2)` 内，否则必须 `LCurPt = ClickPointPx`；③ `GetAncestor(WindowFromPoint(LCurPt), GA_ROOT) = Target.FrameRootHwnd`（兼容子渲染控件防误拒）；④ `VerifyBoundWindow` 与前台/遮挡有效。任一不符立即中止返 `gvUserInterrupted`（绝不拉回鼠标）。
  - 点击后发送文本前，重新核对实际输入焦点控件归属目标窗。
  - **诚实边界**：Win32 用户态检查到 `SendInput` 间仍存在亚毫秒级竞争窗口，不宣称内核原子性。

### 3.5 真零写入 `VerifyProfileReadOnly` 与 `DELETE` 日志双库隔离
- **`TGuiProfileStore.VerifyProfileReadOnly`**：
  - 修正 `ProfileStore.pas:253` 无效 `'OpenOrCreate'` 字符串（使用 FireDAC 有效值 `OpenMode=ReadOnly` / `ReadWrite` / `CreateUTF8`）；
  - 先检查 `TFile.Exists(FConsumerPath)`：存在则以 `OpenMode=ReadOnly` + `PRAGMA query_only=ON` 只读查高水位/时钟/熔断；**零写入、零建库**！生产 `LocateCore(glmProduction)` 仅在完整动作成功后才 `ClearConsecutiveFailures`（失败计数按 `Profile+Control+Gen` 存，开闸按 `Profile+Gen` 认）。
- **`ProbeAndHoverStep`** = `BuildPreviewFrame(..., glmCalibrationProbe)`（调 `VerifyProfileReadOnly`）+ `FDevice.HoverMove`（显式绑定 `FTargetHwnd`；会话开始检查 `SPI_GETACTIVEWINDOWTRACKING`，若开启则警告/提示焦点随鼠风险；诚实披露目标软件自身悬停菜单/标已读等副作用不可物理消除）。
- **`gui_calibration.db`（用户本地目录，改用 `JournalMode=DELETE`）**：
  - 舍弃 WAL：低频写 + 多进程只读场景下 `DELETE` 模式消除 `-wal/-shm` sidecar 跨提权 ACL / 只读目录 / 关闭时 checkpoint 污染问题！
  - 配置：`JournalMode=DELETE`、`LockingMode=Normal`、`Synchronous=Full`、`BusyTimeout=1500`；`meta` 表首建时生成不可变随机 **`db_instance_guid`**；`lease_id` 在同一作用域多次保存间保持不变，每次保存经 `BEGIN IMMEDIATE` + `expected_rev` CAS 递增 `lease_rev`（删库重建产生新 `db_instance_guid`，彻底根绝旧 Grant / 旧墓碑碰撞！）。
  - 按消费者独立路径（如 `<PerUserLocalAppData>\DeepBase\<ConsumerId>\gui_calibration.db`），免除多宿主抢同一库及 `Local\` 跨完整性级别互斥锁风险；数据库短事务 CAS 即最终写仲裁。
  - 运行时读端：先判 `TFile.Exists`（仅确认文件不存在 → 无覆盖）；存在则 `OpenMode=ReadOnly` + `PRAGMA query_only=ON`（其他任何打不开/读异常 → **失败关闭拒绝覆盖并告警**）。
- **`consumer.db`（运行时单写，保持 `WAL` + `LockingMode=Normal`）**：
  - 每线程独占一个 `TGuiProfileStore`/`TFDConnection`（每次查询必 `FetchAll` + `Close` 防锁住旧快照；异常必 `Rollback` 并丢弃坏连接）；
  - DDL 唯一在 `DeepBase.Desktop.Actor.ProfileStore` / `Calibration` 定义：`gui_calibration_revocations(db_instance_guid, lease_id, scope_key, revoked_up_to_rev, reason, created_at_utc)`；
  - 若 `gui_calibration_revocations` 表缺失 → **失败关闭视同已撤销**；生效规则：`lease.state = 'active'` 且 `lease.lease_rev > COALESCE(max_revoked_up_to_rev, -1)`；
  - 租约模式仅留 `clmLogonSession`（若为 UAC split token 则经 `TokenLinkedToken` 归一化 LUID）与 `clmShift12h`。
- **实测性能口径**：移除无实测依据的微秒承诺，bench 实测输出冷启动/热连接/验签/扫描/遮挡/DB/非睡眠整步 `P50/P95/P99`，`P95 <= 5ms` 仅作待证优化目标。

### 3.6 VCL 校准浮条（`VCL/DeepBase.VCL.HB.CalibrationBar.pas`）
- **接口倒置零 DAG 污染**：`IHbCalibrationController` 与纯 RTL/Winapi VM 记录直接声明在 `CalibrationBar.pas` `interface`（零 `DeepBase.Desktop.Actor.*` 引用）；核验/补充 `DeepBaseVCL.dpk` `requires DeepBasePlatform;`。
- **Spy++ 拖拽准星（零 `Alpha=1` 全屏浮层）**：
  - 拖拽按下时显式激活准星小胶囊并校验 `GetCapture = FCrosshairHandle`（不具备前台捕获条件则退回仅热键取点）；
  - 拖拽期间为浮条临时置 `WS_EX_TRANSPARENT` 使 `WindowFromPoint` 穿透本方浮条；`SetThreadDpiAwarenessContext(PMv2)` 创建高亮框（`DWMWA_EXTENDED_FRAME_BOUNDS`）并在同上下文内读 `GetCursorPos`；
  - 取消通道：**右键取消**或**拖回原准星图标松手**（无焦点时绝不依赖 `Esc`！）；主动释放前先置 `FDragActive := False`，幂等处理 `WM_CAPTURECHANGED`、`WM_CANCELMODE`、失活、销毁与超时。
- **悬停热键取点**：`Ctrl+Shift+F8`（`MOD_NOREPEAT`，已核验不冲突 `AsTold` 默认热键及 `DeepUiMap Ctrl+Shift+F9`），会话内注册、`try..finally` 注销；`[⚙ 参数表]` 进入显式 `cbsPausedTableEdit`（可激活普通窗、注销热键），关闭后可选恢复前台并重探。
- **全操作期防自遮挡（删除 `<80ms` 假定）**：高亮框与任何与目标 `FrameRoot` 相交的本方辅助窗，在**整个 `ProbeAndHoverStep` 或 `Execute`（含长 OCR）期间**保持 `SW_HIDE` + `DwmFlush`（验证 `not IsWindowVisible`），以 `OperationId` 收尾且会话有效时才 `SW_SHOWNA` 恢复。

---

## §4 五切片实施路径（对齐 `odd-gate v0.6` Token 预算）

> 免停等说明：在 `DueRun` 事后跟踪模式下，`L1-WP7A..E` 全部切片免签 `odd-permit` 连续推进（硬红线仍自动拦截超行/缺 BOM/假绿/改门禁配置）；提交消息写清 `L1-WP7X` 与 Gate 0 依据即可，严禁靠拆半成品绕过检查。

1. **`L1-WP7A`（几何统一与底层热修复）**：`Types.pas`（`TGuiGeometryOrigin` + `gvCalibrationRejected` + `gvUserInterrupted` + `TGuiDispatchState`）+ `ProfileStore.pas`（`CMaxSupportedAbiMinor=1` + `'OpenOrCreate'` 修复 + `VerifyProfileReadOnly` + `LockingMode=Normal`）+ `Focus.pas`（IL 缓存 + 双窗 `IsHungAppWindow`）+ `DPIMapper.pas` 头注。
2. **`L1-WP7B`（纯平台找窗与防复用绑定）**：新建 `Features/DeepBase.Platform.Win32.WindowFinder.pas` + 增补 `DeepBasePlatform.dpk` 与 `package-dag.json`（`platform` `scan_globs/globs/public_globs`）+ 注入 `IScreenTopologyProvider` 的 CLI 单测。
3. **`L1-WP7C`（校准存储、先验变换与快照契约）**：新建 `Features/DeepBase.Desktop.Actor.Calibration.pas` + `DeepBaseDesktopActor.dpk` 与 `package-dag.json`（`automation.actor`）+ `Locators.pas`（ColorMulti ROI/唯一、OcrLabel 唯一、UIA 唯一）+ 双库 `DELETE`/`WAL`/墓碑/CAS 并发 CLI 单测。
4. **`L1-WP7D`（Engine 薄挂钩与设备终检贯通）**：`Input.pas` / `InputWin32.pas`（可选 `IDesktopInputDeviceEx`、实际光标终检、4 态派发阶段）+ `Engine.pas`（`DefaultEnvCapture` 3 Bug + `OcclusionScanOutcome` 四态早停 + `LocateCore` + `ApplyCalibrationPrior` + `ScopeHashV2` + `ProbeAndHoverStep` + 两条执行路径贯通 + 按控件尺寸例外）+ `Bridge.Cdp.pas`（发送后错误报告 `gdsDispatchUncertain`）。
5. **`L1-WP7E`（VCL 零依赖浮条与 VM 验收）**：新建 `VCL/DeepBase.VCL.HB.CalibrationBar.pas` + `DeepBaseVCL.dpk`（核验 `requires DeepBasePlatform;`）与 `package-dag.json`（`ui.vcl.hb`）+ `hvrun.cmd -Profile deepbase.gui.gate.v1` 四机池交互验收 + 跨模型家族 SPW H5 只读盲审。

---

## §5 四层验收矩阵

1. **纯 CLI 无头单测**：
   - `ABI 1.0` 无 `geometry_origin` 拒接校准、`ABI 1.1` 缺字段拒载、`CaptureWindowGeometry` RTL 与负坐标；
   - `Delta=0` 但右锚点宽 `800 -> 1400`（`OffX=600`）拦截、`grlCommit/Destructive` 零偏移零尺寸放宽、深复制不污染 `ABundle.Controls`、`gvCalibrationRejected` 非熔断且写墓碑；
   - 空 ROI / 重复 OCR / 重复同色 / 重复 UIA 全拒效（`gvAnchorAmbiguous`），拒绝路径真实输入计数 `= 0`；
   - `ScopeHashV2` 防降级、`LeaseRev` 变化 `gvContextChangedAfterConfirm`、`1px` 模板抖动通过、超 `2px`/出内区拦截；
   - `VerifyProfileReadOnly` 对无库目录不建文件、对活库零写字节；`gui_calibration.db` `DELETE` 无 `-wal/-shm`、只读目录/并发 CAS/删库重建新 `db_instance_guid`/墓碑表缺失失败关闭；
   - `IScreenTopologyProvider` 注入克隆/负坐标/100%-150% 混合 DPI/换扩展坞端口测试；bench 报告冷启动/热连接/各段 `P50/P95/P99`。
2. **Hyper-V 四机池（`hvrun.cmd -Profile deepbase.gui.gate.v1`，先核实交互控制台会话）**：
   - 合成目标窗：拖拽激活与 `GetCapture`、右键取消、拖回原点取消、`WM_CAPTURECHANGED` 幂等、最大化窗长耗时遮挡隐藏 + `DwmFlush`、Hover 移开鼠报 `gvUserInterrupted` 不拉回、`DOWN` 成功 `UP` 失败报 `gdsDispatchUncertain`、两条执行路径贯通测试。
3. **真机双屏人工验收单**（单虚拟屏 VM 无法覆盖）：主 150% + 负坐标副 100%、克隆屏、UWP 计算器/设置、Chrome/Electron 多开、Qt 微信 4.x、管理员提权窗 UIPI 红灯、独占全屏退出。
4. **H5 收口四件套**：Commit SHA（无 `--no-verify`、无残留 permit）+ CLI/VM 实测日志 + 异族模型 SPW H5 只读盲审回执 + `not_verified` 清单，报主控签发 `Gate-H4`。
