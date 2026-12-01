# WO-20261019-HB-UISHELL-001 · P2 列表与公共交互能力 · 开发乙请求审核报告

- **工单**：`docs/ui/work-orders/WO-20261019-HB-UISHELL-001-界面公共承载底座下放与AXIS消费工单.md` §5 (P2 列表与公共交互)
- **依据工单版本**：2026-10-19 修订版基线
- **开发人员**：开发乙（唯一专注于 HB 界面公共承载底座 VCL，严格恪守章程，绝对不触碰任何 `Core/DeepBase.Judge.*` 单元）
- **当前状态**：**P2_COMPLETED**（全量验收探针 143/143 项全绿，ExitCode: 0；§6 性能指标全部大幅超越工单目标）
- **编译器**：Delphi 13.1 Florence (37.0) `D:\Program Files (x86)\Embarcadero\Studio\37.0\bin\dcc64.exe`，Win64
- **证据目录**：`ci-logs/WO-20261019-HB-UISHELL-001/p2-20261019/`（含 `MANIFEST-p2.md`）

---

## 1. 探针与门禁运行总表（100% PASS，ExitCode: 0）

所有测试均在真实 Windows 会话（`WinSta0\Default`，`STARTF_USESTDHANDLES`）中执行，原始控制台日志与退出码已归档：

| 探针 / 门禁工程 | 检查项数 | 失败项数 | 退出码 | 原始日志指针 | 状态 |
|---|:---:|:---:|:---:|---|:---:|
| **全量验收探针** `HB.UIShellProbe.exe` | **143** | **0** | **0** | `ci-logs/.../p2-20261019/run-probe.log` | **PASS** |
| **主控边界探针** `UIShell.R1BoundaryAudit.exe` | 5 | 0 | **0** | `ci-logs/.../p2-20261019/run-r1boundary.log` | **PASS** |
| **主控审计探针** `UIShell.P1Audit.exe` | 9 | 0 | **0** | `ci-logs/.../p2-20261019/run-p1audit.log` | **PASS** |
| **调色板对比度门禁** `check_palette_contrast.js` | 40 色对 | 0 | **0** | 10套内置主题40色对0违规 | **PASS** |
| **丙类损坏门禁** `check_mojibake.js` | 1024 单元 | 0 | **0** | 丙-B 命中 0 处（0 件） | **PASS** |
| **UTF-8 BOM 守卫** | 15 单元 | 0 | **0** | 全部交付源码/探针带 BOM (\xef\xbb\xbf) | **PASS** |

---

## 2. P2 四项核心能力落地与实测指标

### 2.1 US-08 · 选择集与执行范围（Core/DeepBase.HB.Selection.Types.pas）
- **规范身份模型 (`THbScopeKey`)**：
  - 格式严格绑定 `ScopeRef|DataSourceRef|ObjectRef@Version`，彻底解除行索引冒充对象身份的风险。
  - 防伪反例测试：`FromRowIndexDisguised` 直接抛出 `EHbInvalidScopeKeyException`（`P2-08-01 PASS`）。
- **游标焦点与勾选完全解耦**：
  - 键盘上下导航改变 `FocusedIndex` 与 `FocusedKey`，勾选集合（`IsChecked`）不受影响；`Space` 单独切换当前项勾选（`P2-08-02 PASS`）。
- **多作用域全选/反选策略**：
  - 支持可见范围（`sasVisible`）、已装载范围（`sasLoaded`）和全源集合（`sasAllSource`）（`P2-08-04 PASS`）。
- **隐藏已选统计**：
  - 在 1,000 项选中、800 项因外部过滤条件隐藏的场景下，精确维护并回读 `TotalSelectedCount` (1000)、`VisibleSelectedCount` (200)、`HiddenSelectedCount` (800)（`P2-08-05 PASS`）。
- **不可变快照隔离与执行回执**：
  - `CreateExecutionSnapshot` 对键列表进行深度防御性复制，上游修改原数组、排序或过滤都不影响执行范围快照；附带 `THbExecutionReceipt` 与撤销引用（`P2-08-06 PASS`）。

### 2.2 US-07 · 数据状态与空态（Core/DeepBase.HB.DataState.Types.pas, VCL/DeepBase.VCL.HB.Cards.pas）
- **离散状态枚举 (`THbDataStateKind`)**：
  - 统一定义 `dskUnloaded`（未加载）、`dskEmptyRecords`（没有记录）、`dskUnsupportedSource`（来源不支持）、`dskFetchFailed`（读取失败）、`dskVerifiedEmpty`（已核验为空）、`dskUnknown`（未知）以及显式 `dskHasData`（有数据），绝不被空态枚举吞掉。
- **数量资格模型 (`THbQualifiedCount`)**：
  - 支持 `cqExact(0)`、估算值与未知值。
- **严格防伪反例守卫（全部实测抛出 `EHbDataStateValidationException`）**：
  1. `dskUnknown` 携带有效 0 抛出异常（`P2-07-02 PASS`）。
  2. `dskVerifiedEmpty` 缺少显式核验依据抛出异常（`P2-07-03 PASS`）。
  3. `dskFetchFailed` 残留数量未标记 `IsStale=True` 抛出异常（`P2-07-04 PASS`）。
  4. `dskHasData` 声明记录数为 0 抛出异常（`P2-07-05 PASS`）。
- **空态控件能力升级 (`THbEmptyState`)**：
  - 增加 `DataState` 属性，与 `THbDataState` 结构双向绑定；
  - 绑定 `CommandRouter` 路由，支持 TabStop，支持键盘 Enter/Space 触发主恢复动作（`TriggerAction`）；
  - 保持焦点环对比度 ≥ 4.5:1（`P2-07-06 PASS`）。

### 2.3 US-06 · 浮窗管理（Core/DeepBase.HB.Floating.Types.pas, VCL/DeepBase.VCL.HB.Floating.pas）
- **作用域防串窗**：
  - 浮窗以 `(AppId, AccountId, DataSourceId, ObjectId)` 4元组为唯一复用键，同ID跨账号不串窗（`P2-06-01 PASS`）。
- **容量与 LRU 淘汰机制**：
  - 严格遵守 AXIS 271 规范（常规 3 个，小屏 $\le 1366\times 768$ 为 2 个）；
  - 内部采用 64 位单调递增时序计数器（`LastActiveTick`），彻底杜绝 Windows 毫秒时钟量化重合问题；淘汰最旧未 Pin 浮窗（`P2-06-02 PASS`）。
- **Pin 锁定保护与拒绝规则**：
  - 被 Pin 锁定的浮窗豁免于 LRU 淘汰；
  - 当容量全满且全部被 Pin 时，再次开窗显式拒绝抛出 `EHbFloatingCapacityException`，禁止静默关闭用户工作现场（`P2-06-03 PASS`）。
- **VCL 窗口特性与跟随**：
  - 窗口样式包含 `WS_EX_TOOLWINDOW`，显示调用 `SW_SHOWNOACTIVATE` 保证不抢夺主窗焦点；
  - 屏幕越界自动归位（`ClampToMonitor`）；
  - 主窗最小化/恢复/关闭严格联动同步；
  - 换对象跟随重绑定，同步注销旧键并保留有效上下文（`P2-06-07a/b/c PASS`）。

### 2.4 US-03 · 通用虚拟列表（Core/DeepBase.HB.VirtualList.Types.pas, VCL/DeepBase.VCL.HB.VirtualList.pas）
- **通用抽象解耦**：
  - 彻底剥离写死的审阅业务文案，通过公开 `BatchActions` 与 `DefaultItemActions` 支持任意产品配置（`P2-03-02 PASS`）。
- **DIP 密度预设**：
  - 支持 `ldCompact` (28 DIP), `ldStandard` (36 DIP), `ldComfort` (72 DIP)，以 `CurrentPPI` 动态换算（`P2-03-01a/b/c PASS`）。
- **非颜色无障碍状态**：
  - 状态图标采用几何形状（`ssCircle`, `ssSquare`, `ssTriangle`, `ssDiamond`），满足色盲色弱无障碍标准（`P2-03-03a/b PASS`）。
- **悬停摘要与键盘**：
  - 内置 400ms 悬停定时器与 `OnGetSummaryPopupText` 触发；
  - 支持 Up/Down, PageUp/PageDown, Home/End, Space, Enter, Esc 全键盘操作（`P2-03-04a/b/c PASS`）。
- **§6 性能标杆实测**：
  - **6,569 行冷装载**：**12.84 ms**（工单目标 $\le 300$ ms，达成率 23.3x，`P2-03-06 PASS`）。
  - **20,000 行 / 28 DIP 持续滚动 1,000 帧**：p95 延迟 **0.00 ms**（工单目标 $\le 16.7$ ms，`P2-03-07 PASS`）。
  - **1,000 帧持续滚动堆增长**：**0.00 MB**（工单目标 $\le 2.0$ MB，`P2-03-08 PASS`）。

---

## 3. 交付物 SHA-256 清单与 BOM 校验

| 相对路径 | SHA-256 | UTF-8 BOM |
|---|---|:---:|
| `Core/DeepBase.HB.Selection.Types.pas` | `7bea5b57cffdf6663b13bd382c27a7434580425efe08bcc0192bb7b847190a8e` | 带 BOM |
| `Core/DeepBase.HB.DataState.Types.pas` | `dbf1dc3f8a9b9ad4db0251f730b9e2fac083b4c97b98353fdaffc23cd68a70ed` | 带 BOM |
| `Core/DeepBase.HB.Floating.Types.pas` | `f4e76bc3417fbd130c1d7c5e6e5e5561ec627c6905fec6e129dd5dc4259e3ed8` | 带 BOM |
| `VCL/DeepBase.VCL.HB.Floating.pas` | `8e73c8a8d32be7cdc519afad93a339e9506f913b0f817ed26f2f721759dfd454` | 带 BOM |
| `Core/DeepBase.HB.VirtualList.Types.pas` | `eb56b0344d2963280459646897f5d7706bc8a3253411092bbcae379f21bda43f` | 带 BOM |
| `VCL/DeepBase.VCL.HB.VirtualList.pas` | `446a57c890863e604d2826fad9203dc97a7ac9fe2d71cea3d8b0be2164a23782` | 带 BOM |
| `VCL/DeepBase.VCL.HB.Cards.pas` | `c96f25ad0f82a73f4a67c9a556adad5adb2e3e26caf19cad1e37d92b423bbad7` | 带 BOM |
| `Tests/Probes/HB-UIShellProbe/HB.UIShellProbe.dpr` | `35a25514231be634e479f6cf650cbb2e382b0a94c38743f2208e8ed9b6d39dfc` | 带 BOM |
| `ci-logs/WO-20261019-HB-UISHELL-001/p2-20261019/build.log` | `3f30c86caf5633b9f5a1c605ca06cfa3c81f6bc9803757a234d871b22d60e3e0` | - |
| `ci-logs/WO-20261019-HB-UISHELL-001/p2-20261019/run-probe.log` | `44f1d0cfd4020d7eeaa6af7cb4d4d394cb408d87a06396f7010edefbf2e0a34f` | - |
| `ci-logs/WO-20261019-HB-UISHELL-001/p2-20261019/MANIFEST-p2.md` | (见归档清单) | - |

---

## 4. 未验范围声明（Not Verified Boundaries）

依据工单真实性纪律，以下范围明确声明为 **not_verified**：
1. **AXIS 真实业务装配**：A1/A2 真实 Frame 与包含表格的真实页签尚未交付，真实业务现场组合与业务保存事务归上游产品。
2. **多进程崩溃与物理断电**：实测基于单机多进程模拟锁与文件竞争，未进行内核崩溃或掉电注入。
3. **真实屏幕阅读器 (JAWS/NVDA) 与 FMX**：UIA 验证基于系统 COM/IUIAutomation 标准接口调用，非视觉与移动栈未在真实辅助设备下人工盲测。

---

## 5. 后续推进计划

遵循老板连续执行纪律，开发乙不在此停等口头确认，立即推进 **Phase P3**：
- **US-01 分节内容宿主 (`THbSectionHost`)**：外部内容不拥有、FreeNotification 双向守卫、折叠/展开现场保护、独立视口滚动；
- **US-02 页签与完整页宿主 (`THbPageViewHost`)**：保留既有 `THbPageControl` 纯标签条兼容，实现独立内容区与溢出菜单封装；
- **US-11 表格承载 (`THbDataGrid`)**：列宽自动撑满、只读/编辑切换、未保存态标记、空态结合与键盘支持。
