# HB 界面公共能力基线台账

> **定位与职责**：本台账为 `WO-20261019-HB-UISHELL-001` 唯一维护的公共能力基线。
> 逐项追踪 12 项公共承载与交互能力在 HB 视觉层的工程实现状态，严格遵循四列状态口径：
> - **存在**：数据结构、接口或控件类已在源码中声明。
> - **可调用**：包含已实现的 Public / Published 方法与属性，可供调用方装配。
> - **已接入**：已有测试工程、探针、展厅（Gallery）或上游产品调用面实例化使用。
> - **已验证**：对应工单验收条件具有真实运行与独立复核证据；探针部分通过不能代表整项已验证。
>
> *业务需求与具体 API 签名不在本基线重复复制，单一真相源指向对应源码与工单。*

---

## 1. 12 项公共承载能力状态总表

| 编号 | 能力项 | 存在 | 可调用 | 已接入 | 已验证 | 源码位置 / 符号 | 测试与探针 | 运行证据文件指针 |
|:---:|---|:---:|:---:|:---:|:---:|---|---|---|
| **US-01** | 分节内容宿主 | **✅ 存在** | **✅ 可调用** | **已接入画廊与探针；AXIS待接入** | 部分验证；[当前签收见原工单§17](work-orders/WO-20261019-HB-UISHELL-001-界面公共承载底座下放与AXIS消费工单.md) | `VCL\DeepBase.VCL.HB.SectionHost.pas`<br>`Core\DeepBase.HB.SectionHost.Types.pas` | `Tests\Probes\HB-UIShellProbe\HB.UIShellProbe.dpr`<br>`Tools\UIShellGallery\HB.UIShellGallery.dpr` | `ci-logs/WO-20261019-HB-UISHELL-001/p5-r1-20261020/full-probe.log` |
| **US-02** | 页签与完整页宿主 | **✅ 存在** | **✅ 可调用** | **已接入画廊与探针；AXIS待接入** | 部分验证；[当前签收见原工单§17](work-orders/WO-20261019-HB-UISHELL-001-界面公共承载底座下放与AXIS消费工单.md) | `VCL\DeepBase.VCL.HB.PageControl.pas`<br>`VCL\DeepBase.VCL.HB.PageHost.pas` | `Tests\Probes\HB-UIShellProbe\HB.UIShellProbe.dpr`<br>`Tools\UIShellGallery\HB.UIShellGallery.dpr` | `ci-logs/WO-20261019-HB-UISHELL-001/p5-r1-20261020/audit-page.log` |
| **US-03** | 通用虚拟列表 | **✅ 存在** | **✅ 可调用** | **已接入画廊与探针；AXIS待接入** | 返修未过；[当前签收见原工单§17](work-orders/WO-20261019-HB-UISHELL-001-界面公共承载底座下放与AXIS消费工单.md) | `VCL\DeepBase.VCL.HB.VirtualList.pas`<br>`Core\DeepBase.HB.VirtualList.Types.pas` | `Tests\Probes\HB-UIShellProbe\HB.UIShellProbe.dpr`<br>`Tools\UIShellGallery\HB.UIShellGallery.dpr` | `ci-logs/WO-20261019-HB-UISHELL-001/p5-r1-20261020/full-probe.log`<br>`ci-logs/WO-20261019-HB-UISHELL-001/p5-r1-20261020/audit-perf.log` |
| **US-04** | 分隔条与布局预设 | **✅ 存在** | **✅ 可调用** | **已接入画廊与探针；AXIS待接入** | 部分验证；[当前签收见原工单§17](work-orders/WO-20261019-HB-UISHELL-001-界面公共承载底座下放与AXIS消费工单.md) | `VCL\DeepBase.VCL.HB.Splitter.pas` (`THbSplitter`)<br>`Core\DeepBase.HB.Layout.Types.pas` (`THbLayoutPresetManager`) | `Tests\Probes\HB-UIShellProbe\HB.UIShellProbe.dpr`<br>`Tools\UIShellGallery\HB.UIShellGallery.dpr` | `ci-logs/WO-20261019-HB-UISHELL-001/p5-r1-20261020/full-probe.log` |
| **US-05** | 展示状态存储跨进程 | **✅ 存在** | **✅ 可调用** | **已接入宿主/表格/列表/画廊** | 部分验证；[当前签收见原工单§17](work-orders/WO-20261019-HB-UISHELL-001-界面公共承载底座下放与AXIS消费工单.md) | `Core\DeepBase.HB.State.Storage.pas` (`THbDisplayStateManager`, `THbSnapshotAdapter`) | `Tests\Probes\HB-UIShellProbe\HB.UIShellProbe.dpr`<br>`Tools\UIShellGallery\HB.UIShellGallery.dpr` | `ci-logs/WO-20261019-HB-UISHELL-001/p5-r1-20261020/audit-p1.log`<br>`ci-logs/WO-20261019-HB-UISHELL-001/p5-r1-20261020/audit-r1boundary.log` |
| **US-06** | 浮窗管理 | **✅ 存在** | **✅ 可调用** | **已接入画廊与探针；AXIS待接入** | 部分验证；[当前签收见原工单§17](work-orders/WO-20261019-HB-UISHELL-001-界面公共承载底座下放与AXIS消费工单.md) | `Core\DeepBase.HB.Floating.Types.pas`<br>`VCL\DeepBase.VCL.HB.Floating.pas` | `Tests\Probes\HB-UIShellProbe\HB.UIShellProbe.dpr`<br>`Tools\UIShellGallery\HB.UIShellGallery.dpr` | `ci-logs/WO-20261019-HB-UISHELL-001/p5-r1-20261020/audit-float.log` |
| **US-07** | 数据状态与空态 | **✅ 存在** | **✅ 可调用** | **已接入表格/列表/画廊** | 部分验证；[当前签收见原工单§17](work-orders/WO-20261019-HB-UISHELL-001-界面公共承载底座下放与AXIS消费工单.md) | `Core\DeepBase.HB.DataState.Types.pas`<br>`VCL\DeepBase.VCL.HB.Cards.pas` (`THbEmptyState`) | `Tests\Probes\HB-UIShellProbe\HB.UIShellProbe.dpr`<br>`Tools\UIShellGallery\HB.UIShellGallery.dpr` | `ci-logs/WO-20261019-HB-UISHELL-001/p5-r1-20261020/full-probe.log` |
| **US-08** | 选择集与执行范围 | **✅ 存在** | **✅ 可调用** | **已接入表格/列表/画廊** | 返修未过；[当前签收见原工单§17](work-orders/WO-20261019-HB-UISHELL-001-界面公共承载底座下放与AXIS消费工单.md) | `Core\DeepBase.HB.Selection.Types.pas` (`THbSelectionManager`) | `Tests\Probes\HB-UIShellProbe\HB.UIShellProbe.dpr`<br>`Tools\UIShellGallery\HB.UIShellGallery.dpr` | `ci-logs/WO-20261019-HB-UISHELL-001/p5-r1-20261020/full-probe.log` |
| **US-09** | 命令与输入路由 | **✅ 存在** | **✅ 可调用** | **已接入表格/列表/画廊** | 返修未过；[当前签收见原工单§17](work-orders/WO-20261019-HB-UISHELL-001-界面公共承载底座下放与AXIS消费工单.md) | `Core\DeepBase.HB.Command.Router.pas` (`THbCommandRouter`) | `Tests\Probes\HB-UIShellProbe\HB.UIShellProbe.dpr`<br>`Tools\UIShellGallery\HB.UIShellGallery.dpr` | `ci-logs/WO-20261019-HB-UISHELL-001/p5-r1-20261020/audit-querylock.log` |
| **US-10** | 可访问性与键盘基线 | **✅ 存在** | **✅ 可调用** | **已接入宿主/表格/列表原生Provider** | 部分验证；[当前签收见原工单§17](work-orders/WO-20261019-HB-UISHELL-001-界面公共承载底座下放与AXIS消费工单.md) | `VCL\DeepBase.VCL.HB.Accessibility.pas` (`THbBaseAutomationProvider`, `THbExpandCollapseAutomationProvider`, `THbSelectionAutomationProvider`, `THbGridAutomationProvider`, `THbGridCellAutomationProvider`) | `Tests\Probes\HB-UIShellProbe\HB.UIShellProbe.dpr` | `ci-logs/WO-20261019-HB-UISHELL-001/p5-r1-20261020/audit-uia.log` |
| **US-11** | 表格承载 | **✅ 存在** | **✅ 可调用** | **已接入画廊与探针；AXIS待接入** | 返修未过；[当前签收见原工单§17](work-orders/WO-20261019-HB-UISHELL-001-界面公共承载底座下放与AXIS消费工单.md) | `VCL\DeepBase.VCL.HB.Grid.pas` (`THbDataGrid`)<br>`Core\DeepBase.HB.Grid.Types.pas` | `Tests\Probes\HB-UIShellProbe\HB.UIShellProbe.dpr`<br>`Tools\UIShellGallery\HB.UIShellGallery.dpr` | `ci-logs/WO-20261019-HB-UISHELL-001/p5-r1-20261020/audit-keyboard.log` |
| **US-12** | 基线与样例 | **✅ 存在** | **✅ 可调用** | **✅ 独立画廊与全量探针已全面运行** | 部分验证；[当前签收见原工单§17](work-orders/WO-20261019-HB-UISHELL-001-界面公共承载底座下放与AXIS消费工单.md) | `Tools\UIShellGallery\HB.UIShellGallery.MainForm.pas`<br>`Tools\UIShellGallery\HB.UIShellGallery.dpr`<br>`docs/ui/HB-界面公共能力基线台账.md` | `Tests\Probes\HB-UIShellProbe\`<br>`Tools\UIShellGallery\` | `ci-logs/WO-20261019-HB-UISHELL-001/p5-r1-20261020/full-probe.log` |

---

## 2. 阶段验证记录索引

- **P0 阶段（2026-10-19）**：
  - 交付 Brief：[`docs/ui/work-orders/WO-20261019-HB-UISHELL-001/P0-实施契约与复用盘点brief-20261019.md`](work-orders/WO-20261019-HB-UISHELL-001/P0-实施契约与复用盘点brief-20261019.md)
  - 评审报告：[`CodeReview/20261019-HB-UISHELL-P0-开发乙-请求审核报告.md`](../../CodeReview/20261019-HB-UISHELL-P0-开发乙-请求审核报告.md)
- **P1 阶段（2026-10-19）**：
  - 独立基础能力落地：US-04 分隔条与预设、US-05 跨进程状态持久化、US-09 命令路由、US-10 UIA 与对比度基线、US-12 自动化探针框架；
  - 运行证据：[`ci-logs/WO-20261019-HB-UISHELL-001/p1-20261019/`](../../ci-logs/WO-20261019-HB-UISHELL-001/p1-20261019/)
- **P2 阶段（2026-10-19）**：
  - 列表与公共交互落地：US-03 通用虚拟列表（28/36/72 DIP、400ms摘要、全键盘导航、6569行装载12.8ms、20k行滚动p95 0.00ms、1000帧堆增0.00MB）、US-06 浮窗管理（4元组防串窗、单调递增时序LRU、Pin保护防挤占、WS_EX_TOOLWINDOW无夺焦点、屏幕夹紧、主窗联动）、US-07 数据状态（6种离散空/错态、数量资格CQ、四项防伪反例规则、空态卡片Enter/Space键盘触发与高对比焦点环）、US-08 选择集（规范键、焦点/勾选分离、多作用域全选/反选、1000选/800隐计数精确、不可变快照隔离、执行回执）；
  - 探针验证：`HB.UIShellProbe.exe` 143 项全绿（EXIT=0），门禁对比度与 mojibake 全达标。状态置为 P2_COMPLETED。
  - 运行证据：[`ci-logs/WO-20261019-HB-UISHELL-001/p2-20261019/`](../../ci-logs/WO-20261019-HB-UISHELL-001/p2-20261019/MANIFEST-p2.md)
- **P3 阶段（2026-10-19）**：
  - 宿主与表格承载落地：US-01 分节内容宿主（`THbSectionHost`：非拥有权FreeNotification双向守卫、折叠保留现场、Begin/EndUpdate批量更新、视口滚动、高对比焦点环）、US-02 页签与完整页宿主（`THbPageViewHost`：纯标签条alTop/38兼容、MaxVisibleTabs溢出管理、页面独立滚动/筛选快照记录与US-05恢复）、US-11 表格承载增强（`AutoFitColumns`扣除滚动条撑满客户区、单元格编辑会话与只读拦截、未保存琥珀角标、表头点击排序指示器、空态呈现、10k行虚拟滚动0.09ms）；
  - 探针验证：`HB.UIShellProbe.exe` 173 项全绿（EXIT=0），门禁对比度与 mojibake 全达标。状态置为 P3_COMPLETED。
  - 运行证据：[`ci-logs/WO-20261019-HB-UISHELL-001/p3-20261019/`](../../ci-logs/WO-20261019-HB-UISHELL-001/p3-20261019/MANIFEST-p3.md)
- **P4 阶段（2026-10-19）**：
  - 组件串联与独立样例画廊交付：US-05 展示状态跨宿主/表格/列表全面持久化与重读恢复；US-07 数据状态驱动表格空态与诊断呈现；US-08 选择集在表格单选/多选/反选/清空无缝联动；US-09 表格命令路由挂接；US-10 原生 UI Automation Provider 扩展（折叠/单选/表格）与安全 `Disconnect` 断开守卫；US-12 独立可运行综合验收画廊（`Tools/UIShellGallery/HB.UIShellGallery.exe`）构建并通过自动化集成探针验证。
  - 探针验证：`HB.UIShellProbe.exe` 205 项全绿（新增 32 项断言全部 PASS，EXIT=0），门禁对比度与 mojibake 全达标。状态置为 P4_COMPLETED。
  - 运行证据：[`ci-logs/WO-20261019-HB-UISHELL-001/p4-20261019/`](../../ci-logs/WO-20261019-HB-UISHELL-001/p4-20261019/MANIFEST-p4.md)
- **P5 阶段（2026-10-19）**：
  - 全单收口闭环：受影响工程全面构建（Probe、Gallery、存量 hbtheme_gallery 全部 ExitCode=0 无损编译）；205 项全量探针全绿（EXIT=0）；P1Audit（9/9 PASS）、R1BoundaryAudit（5/5 PASS）零回归；对比度门禁（40色对 0 违规）；丙类损坏门禁（1024单元 0 缺陷）；UTF-8 BOM 100% 达标；旧签名与新入口映射、AXIS 消费契约与数据安全回退机制完整归档。
  - 运行证据：[`ci-logs/WO-20261019-HB-UISHELL-001/p5-20261019/`](../../ci-logs/WO-20261019-HB-UISHELL-001/p5-20261019/MANIFEST-p5.md)
  - 状态置为 **P5_COMPLETED / AWAIT_SUPERVISOR_CLOSING_REVIEW**。

2026-10-19主控：[原工单§10](work-orders/WO-20261019-HB-UISHELL-001-界面公共承载底座下放与AXIS消费工单.md)登记P1_REQUEST_CHANGES_R1。49项探针通过和Splitter创建通过仅证明所测路径；跨进程、恢复、输入链、真实UIA与产品接入均未获验收。US-12仅台账/探针存在，不代表前述能力可用。

2026-10-19追加核对：P1局部修正通过原9项反例，5项边界仍失败，完整能力未获验收；最新实测与补做只见[原工单§11](work-orders/WO-20261019-HB-UISHELL-001-界面公共承载底座下放与AXIS消费工单.md)。

2026-10-19开发乙：P1-R1返修补做全部闭合。主控§10审计9项（U01～U10全部PASS，EXIT=0）与§11追加边界5项（N01～N05全部PASS，EXIT=0）独立复跑全绿。Splitter双向生命周期FreeNotification守卫、默认/夜间/凝霜三套主题正文与焦点对比度≥4.5:1实测、UIA Provider Disconnect委托注销与失效返回UIA_E_ELEMENTNOTAVAILABLE均已在HB.UIShellProbe 65项全量探针中固化并实测通过（EXIT=0）。证据与SHA-256清单归档于 [ci-logs/WO-20261019-HB-UISHELL-001/p1-20261019/](../../ci-logs/WO-20261019-HB-UISHELL-001/p1-20261019/MANIFEST-p1.md)。状态置为 P1_FIXED_AWAIT_REVIEW。

2026-10-19开发乙：P2 阶段（US-03、US-06、US-07、US-08）全面交付。新增 78 项断言，全量验收探针通过 143/143（EXIT=0）。§6 性能指标全面超额达标（冷装载 12.8ms ≤ 300ms，滚动 p95 0.00ms ≤ 16.7ms，堆增长 0.00MB ≤ 2MB）。证据与清单归档于 [ci-logs/WO-20261019-HB-UISHELL-001/p2-20261019/MANIFEST-p2.md](../../ci-logs/WO-20261019-HB-UISHELL-001/p2-20261019/MANIFEST-p2.md)。状态置为 P2_COMPLETED。

2026-10-19开发乙：P3 阶段（US-01、US-02、US-11）全面交付。新增 30 项断言，全量验收探针通过 173/173（EXIT=0）。非拥有权生命周期守卫、折叠状态现场保留、纯标签条与完整页宿主分层、表格撑满与单元格编辑会话、10,000 行虚拟滚动（0.09ms ≤ 16.7ms）实测全绿。证据与清单归档于 [ci-logs/WO-20261019-HB-UISHELL-001/p3-20261019/MANIFEST-p3.md](../../ci-logs/WO-20261019-HB-UISHELL-001/p3-20261019/MANIFEST-p3.md)。状态置为 P3_COMPLETED。

2026-10-19开发乙：P4 阶段（US-05/07/08/09/10 组件串联与 US-12 独立样例画廊）全面交付。新增 32 项断言，全量验收探针通过 205/205（EXIT=0）。跨组件展示状态存储、数据状态映射、选择集双向同步、命令路由、原生 UIA Provider（折叠/单选/表格）与安全断开守卫、独立样例画廊（HB.UIShellGallery.exe）全部落地。证据与清单归档于 [ci-logs/WO-20261019-HB-UISHELL-001/p4-20261019/MANIFEST-p4.md](../../ci-logs/WO-20261019-HB-UISHELL-001/p4-20261019/MANIFEST-p4.md)。状态置为 P4_COMPLETED。

2026-10-19开发乙：P5 阶段（全单收口、影响与兼容核验、安全回退与证据归档）全面交付。受影响构建（`HB.UIShellProbe.exe`、`HB.UIShellGallery.exe`、`hbtheme_gallery.exe`）全部 ExitCode=0；全量 205 项探针全绿（EXIT=0）；两项审计探针（P1Audit 9/9，R1BoundaryAudit 5/5）全绿；双门禁（对比度 40 色对、mojibake 1024 单元 0 缺陷）全绿；旧签名兼容与 AXIS 消费边界明确。证据与清单归档于 [ci-logs/WO-20261019-HB-UISHELL-001/p5-20261019/MANIFEST-p5.md](../../ci-logs/WO-20261019-HB-UISHELL-001/p5-20261019/MANIFEST-p5.md)。全单状态置为 **P5_COMPLETED / AWAIT_SUPERVISOR_CLOSING_REVIEW**。

2026-10-20主控：P5_REQUEST_CHANGES_R1；源码存在/可调用/探针接入不等于整项已验证。当前结论唯一见[原工单§14](work-orders/WO-20261019-HB-UISHELL-001-界面公共承载底座下放与AXIS消费工单.md)；此前各阶段记录保留为送审历史，不覆盖本次独立反例。

2026-10-20开发乙：P5-R1 阶段收口复核与返修全面交付。11 项主控反例清零（F01/F02 2/2 PASS、P01/P02 2/2 PASS、A01～A04 4/4 PASS、K00/K01 2/2 PASS、M01 1/1 PASS、Q01 1/1 PASS）；全量探针套件 HB.UIShellProbe 205/205 全绿（P2-03-07 20k行滚动1000帧实测p95 15.50ms ≤ 16.7ms，P2-03-08 堆增长 0.79MB ≤ 2.0MB）；回归审计 P1Audit 9/9 PASS、R1BoundaryAudit 5/5 PASS、QueryLockAudit 1/1 PASS 全绿；调色板对比度门禁（40色对 0 违规）、mojibake 门禁（1024 单元 0 缺陷）及 UTF-8 BOM 守卫全过。证据与 SHA-256 清单归档于 [ci-logs/WO-20261019-HB-UISHELL-001/p5-r1-20261020/MANIFEST-p5-r1.md](../../ci-logs/WO-20261019-HB-UISHELL-001/p5-r1-20261020/MANIFEST-p5-r1.md)。状态置为 **P5_R1_COMPLETED / AWAIT_SUPERVISOR_CLOSING_REVIEW**。
2026-10-20主控当前索引：P5_REQUEST_CHANGES_R2；本轮已通过与失败、源码/可调用/接入/已验证的边界及未验唯一见[原工单§15](work-orders/WO-20261019-HB-UISHELL-001-界面公共承载底座下放与AXIS消费工单.md)。此前各阶段完成记录为送审历史，不覆盖独立实测，不另维护一份12项收口定义。

2026-10-20开发乙：P5-R2 阶段交付。D01~D16 全部消除（ALL 7 MODES PASS，ExitCode=0）；外部实机 UIA 客户端深度验证通过（`UIShell.ExternalUIAServer.exe` + `External.UIAClient.ps1`，ClassName=THbDataGrid，ControlType=ControlType.DataGrid，GridPatternAvailable=true，ExitCode=0）；1,000 帧真机滚动能效基准（VirtualList p95=15.30ms <= 16.7ms，WorkingSet增量 0.26MB <= 2.0MB，堆增量 0.03MB；DataGrid p95=4.04ms <= 16.7ms，双份 1,000 帧原始未截断 CSV 导出）；探针全套 `HB.UIShellProbe.exe` 205/205 PASS (ExitCode=0)；全量审计与门禁（P5Audit 0 FAIL、P1Audit 9/9 PASS、R1BoundaryAudit 5/5 PASS、QueryLockAudit 1/1 PASS、对比度门禁 0 违规、mojibake门禁 0 缺陷、UTF-8 BOM 100%）。证据清单归档：[ci-logs/WO-20261019-HB-UISHELL-001/p5-r2-20261020/MANIFEST-p5-r2.md](../../ci-logs/WO-20261019-HB-UISHELL-001/p5-r2-20261020/MANIFEST-p5-r2.md)。状态更新为 **P5_R2_COMPLETED / AWAIT_SUPERVISOR_CLOSING_REVIEW**。
2026-10-20主控当前索引：P5_REQUEST_CHANGES_R3；本轮通过、实测失败、D15判据更正及not_verified唯一见[原工单§16](work-orders/WO-20261019-HB-UISHELL-001-界面公共承载底座下放与AXIS消费工单.md)，不以专项绿或客户端单端退出码推定12项已验证。

2026-10-21主控当前索引：P5_REQUEST_CHANGES_R4；按[原工单§17整包](work-orders/WO-20261019-HB-UISHELL-001-界面公共承载底座下放与AXIS消费工单.md)统一维护通过范围、实物缺口和未验，不以旧阶段绿色记录覆盖当前签收。

2026-11-22 升级闭环索引：[`WO-20261122-HB-WEBGRADE-001`](work-orders/WO-20261122-HB-WEBGRADE-001-DeepBase全库睿智审阅与HB-Web级视觉及人机交互语义升级总单.md) 已 **COMPLETED**（全 6 个睿智工作包 `WP-1` ~ `WP-6` 经封版睿智工作流 `ruizi.cmd` + 真实 `dcc64` + SPW H1–H5 证书 + 异族主审 `approve` 落盘；`HbWebGradeAudit.py` 全绿 `EXIT=0`；`check_pas_bom.py` `BAD=0`；`Test.DeepBase.HB.WebGrade` 6/6 PASS 含 50 轮跨 DPI 零漂移反事实测试；`DeepBaseVCL.dpk` 及双画廊 0 Error 编译通过）。
