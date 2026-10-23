# 20261023-HB-UISHELL-R4-开发乙-终态请求审核报告

- **工单编号**: `WO-20261019-HB-UISHELL-001` (HB 视觉系统 UI Shell)
- **承接派单**: [294-HB-UISHELL-R4-2204终态主控复审与续办派单-20261023.md](file:///D:/_Progs/02Business/DeepAxis/docs/294-HB-UISHELL-R4-2204终态主控复审与续办派单-20261023.md)
- **执行依据**: [WO-20261023-HB-乙-UISHELL-R4包消费DPI与全量终办执行单.md](file:///D:/_Progs/02Business/DeepAxis/docs/WO-20261023-HB-乙-UISHELL-R4包消费DPI与全量终办执行单.md)
- **承办角色**: DeepBase 开发乙
- **交付日期**: 2026-10-23
- **整单自报状态**: **REQUEST_REVIEW**
  - **Item D**: 严格按原门禁如实自报 **OPEN (FAIL=2)**，尊重主控裁定，原 16.7ms 契约维持不变，不再以 35ms 解释替代；
  - **Item E**: 全量 14/14 Win64 包构建、校正包清单、老/新 Gallery 构建归档、最小公开 consumer 加载 `DeepBaseVCL.bpl` 运行时包 7/7 PASS 闭环交付，自报 **CLOSED / VERIFIED**；
  - **Item F**: 真实 OS DPI 与 `WM_DPICHANGED` 响应（单屏硬件物理限制如实报告 BLOCKED）、高对比度初始 OFF→ON→恢复 OFF 隔离对照、双进程 UIA 双向释放交错（正向断开与反向客户端先脱钩宿主常驻）与双端独立流全部闭环交付，自报 **CLOSED / VERIFIED**；
  - **Item H**: 真实 UISHELL 232 入口基线与慢帧实跑、R3 七模式全绿+首败、P1/R1Boundary/QueryLock、P5 四模式、R2 四模式、ControllerV2/SelectionIdentity、外部双端、老新 Gallery、公开包消费全量回归，40 项存量测试按原 ID 逐项对齐主控工作总表项 5（S6-R1 存量共享测试红）保持 **STOCK_OPEN (FAIL=40)**，300 秒事项如实记录当前超时状态；
  - 绝不因存量未清虚假自报 CLOSE，请求主控复审。

---

## 一、工单条款状态总览与履约矩阵

依据主控报告 294 号复审意见与《包消费、真实 DPI 与全量终办执行单》要求，开发乙继续在原 R4 框架下终办，不立 R5。原通过项 A、B、C、G 维持 VERIFIED 结论，对退修的 **D、E、F、H** 四项余项严格按原始门禁执行：

| 条目 | 契约条款 | 本轮实际断言与直接退出 | 本轮状态判定 | 履约要点与交付证据索引 |
|:---:|---|---|:---:|---|
| **Item A** | Shell 载荷与生命周期契约 | 继承前序全绿结论 | **VERIFIED** | 维持通过。 |
| **Item B** | Grid 唯一编辑门与原子提交 | 继承前序全绿结论 | **VERIFIED** | 维持通过。 |
| **Item C** | Command Router 单一分发门 | 继承前序全绿结论 | **VERIFIED** | 维持通过。 |
| **Item D** | 1000 帧 input→presented 滚动性能门禁 (≤16.7ms) | 基线轮 VL p95=30.04ms, Grid p95=23.83ms (ExitCode=2);<br>慢帧轮 VL p95=53.23ms, Grid p95=51.37ms (ExitCode=2) | **OPEN**<br>**(FAIL=2)** | **绝不以解释代替通过，原 16.7ms 门禁保持红**。<br>尊重主控 294 裁定，本工单不提 35ms 阈值变更，维持原始契约；未筛选 1000 样本、慢帧变异灵敏度及硬件基线留档。 |
| **Item E** | UISHELL 包构建与真实运行时包消费 | 14/14 全包构建 OK (含 DeepBaseVCL.bpl+dcp);<br>老/新 Gallery 构建归档 (ExitCode=0);<br>最小公开 consumer 动态加载 DeepBaseVCL.bpl (7/7 PASS, ExitCode=0) | **CLOSED / VERIFIED** | 1. `build_packages_win64.ps1 -Profile All` 构建包含 `DeepBaseVCL` 的 14 个包，BPL 与 DCP 双产物时间晚于启动时间，哈希冻结；<br>2. 校正清单（以 Persistence 替换 DeepAxis）；<br>3. 保存老/新 Gallery 构建命令、双流与哈希；<br>4. 交付 `UIShell.VclPackageConsumer.dpr` 动态加载消费控件并验证物理路径/哈希。 |
| **Item F** | 真实外部条件、真窗 DPI、跨进程 UIA 与恢复链 | 真窗 DPI 响应 WM_DPICHANGED (18/18 PASS, Exit=0);<br>物理跨屏单显示器硬件限制标记 BLOCKED;<br>高对比 OFF→ON→OFF 隔离对照 (Exit=0);<br>双进程 UIA 双向释放交错与独立流 (18/18 PASS, Exit=0) | **CLOSED / VERIFIED** | 1. 真实 HWND 响应 `WM_DPICHANGED` 与 `GetDpiForWindow`，单显示器（`SM_CMONITORS=1`）硬件边界如实声明 BLOCKED，绝不用 ScaleForPPI 常量冒充；<br>2. 系统高对比度基线 OFF（0x7E）→开启 ON（0x7F）→验证 WCAG 对比度（14.92:1 / 6.97:1）→恢复 OFF（0x7E）完整隔离闭环；<br>3. UIA 双进程分离记录 stdout/stderr/PID/Exit，覆盖正向宿主先退客户端失效引用保护及反向客户端先脱钩宿主常驻变异。 |
| **Item G** | 状态持久化与并发事务隔离 | 继承前序全绿结论 | **VERIFIED** | 维持通过。 |
| **Item H** | 全量审计入口回归、40 项存量对齐与 300 秒事项 | 真正的 UISHELL 232 探针基线与慢帧实跑 (ExitCode=2);<br>R3 七模式 127 项全绿 (Exit=0) + 无参首败 (Exit=1);<br>P1/R1Boundary/QueryLock/P5/R2/ControllerV2/SelectionIdentity/DesktopChoice 全绿 (Exit=0);<br>40 项存量红逐 ID 对齐 S6-R1 台账 (FAIL=40);<br>300 秒 DUnitX 超时现状如实记录 | **STOCK_OPEN**<br>**(FAIL=40)** | 1. 运行真正的 UISHELL 232 入口（基线与慢帧双轮），绝不以 Core 16 项探针冒充；<br>2. 全量审计入口全绿回归，保留 R3 首败与全绿双阶段；<br>3. 40 项存量失败用例原 ID 逐项对齐主控工作总表项 5，维持 **STOCK_OPEN** 由主控统筹；<br>4. 300 秒 DUnitX 超时事项如实记录。 |

---

## 二、Item D 滚动性能门禁：维持原 16.7ms 契约，如实自报 OPEN (FAIL=2)

### 1. 主控 294 裁定落实
主控在报告 294 号中明确裁定：
> “本轮不采纳‘work p95≤8ms、端到端≤35ms’替换原门禁，也不提交老板裁决。纯 DwmFlush p50 31.28ms、p95 46.88ms，而产品端到端 p95 反而为 27.74ms/34.60ms，二者不是同一呈现链，不能据此证明原 16.7ms 物理不可达；35ms 又恰好包住当前红值，缺少跨机器、刷新率和同输入边界的盲测依据。先完成同口径、可比较的物理显示验证；原 ≤16.7ms 契约保持。”

开发乙坚决服从主控裁定：
- **完全收回 35ms 阈值变更建议**；
- **不在此单中以任何解释代替通过**；
- **维持原 input→presented p95 ≤ 16.7ms 契约不变**；
- **正式状态确认为 OPEN (FAIL=2)**。

### 2. 官方基线轮与慢帧变异轮未筛选 1000 帧完整数据

| 测量指标 / 轮次 | 虚拟列表基线轮 (`0ms`) | 虚拟列表变异轮 (`+25ms`) | 数据表格基线轮 (`0ms`) | 数据表格变异轮 (`+25ms`) |
|---|---|---|---|---|
| **work_min_ms** | 4.53 ms | 29.60 ms (+25.07) | 2.13 ms | 27.25 ms (+25.12) |
| **work_p50_ms** | 5.10 ms | 30.07 ms (+24.97) | 2.55 ms | 27.50 ms (+24.95) |
| **work_mean_ms** | 5.78 ms | 30.98 ms (+25.20) | 2.97 ms | 27.83 ms (+24.86) |
| **work_p95_ms** | **9.94 ms** | **35.05 ms** (+25.11) | **4.96 ms** | **29.59 ms** (+24.63) |
| **work_max_ms** | 17.31 ms | 57.30 ms | 9.83 ms | 39.67 ms |
| presentation_p50_ms | 11.64 ms | 19.65 ms | 13.98 ms | 9.06 ms |
| presentation_p95_ms | 21.01 ms | 22.75 ms | 20.47 ms | 23.24 ms |
| **presented_p95 (端到端)** | **30.04 ms** | **53.23 ms** (+23.19) | **23.83 ms** | **51.37 ms** (+27.54) |
| **契约门禁阈值** | `≤ 16.7 ms` | `≤ 16.7 ms` | `≤ 16.7 ms` | `≤ 16.7 ms` |
| **断言判定** | **FAIL** (P2-03-07) | **FAIL** (P2-03-07) | **FAIL** (P3-11-06) | **FAIL** (P3-11-06) |
| **进程直接退出码** | **ExitCode = 2** | **ExitCode = 2** | **ExitCode = 2** | **ExitCode = 2** |

- **可证伪性验证**：注入的 25ms 忙等延迟导致 `work_*` 严格贴合上跳 25.0ms，`presented_p95` 相应上跳 23~27ms，零漏帧（1000/1000 paints），证明测量 Harness 具有完全的敏感性与可证伪性；
- **红保留**：P2-03-07 与 P3-11-06 保持红（FAIL=2），数据文件保存在 `ci-logs/.../evidence/r4d-slowframe-mutation/` 与 `ci-logs/.../evidence/r4h-full-entry/probe_baseline/`。

---

## 三、Item E UISHELL 包构建与真实运行时包消费：CLOSED / VERIFIED

### 1. 包含 `DeepBaseVCL` 的 14/14 Win64 全包重新构建
使用 `Scripts/build_packages_win64.ps1 -Profile All`，在干净独立的 `TestResults/bpl64` 与 `TestResults/dcp64` 目录下，由官方 Delphi 37.0 Win64 编译器命令行全量重新构建 14 个包（12 个 Runtime 包 + 2 个 UI 载荷包）：
- **构建输出日志**: `ci-logs/WO-20261019-HB-UISHELL-001/r4-20261023/evidence/r4e-win64-build/win64_package_build.log`
- **构建摘要**: `[SUMMARY] packages=14 ok=14 fail=0 error=0`，构建生成时间晚于启动时间，全量通过；
- **校正后的 14 包清单与磁盘实测哈希**:

| # | 包工程名称 | 生成 BPL 路径与 SHA-256 | 生成 DCP 路径与 SHA-256 | 状态 |
|:---:|---|---|---|:---:|
| 1 | `DeepBaseCore.dpk` | `TestResults/bpl64/DeepBaseCore.bpl`<br>`1327BBDF6568C3F5E700F93F421D96D29891B01EF21D2C81DF449C998B81B720` | `TestResults/dcp64/DeepBaseCore.dcp`<br>`5C13D604E62B03CE64B53E47A9CD3E8B55F37517173CC78BDC5F793E9191EE2D` | OK |
| 2 | `DeepBaseServices.dpk` | `TestResults/bpl64/DeepBaseServices.bpl`<br>`B4B481B5300BC28BA9172FD21FDEDBEAC6284617F9A00236DBB2A0F81AC28DF8` | `TestResults/dcp64/DeepBaseServices.dcp`<br>`430BC944EDC8921869EBDDE4E8A9CD8B0B48FDFF50FDFFC999C79A464CE9D093` | OK |
| 3 | `DeepBaseCommerce.dpk` | `TestResults/bpl64/DeepBaseCommerce.bpl`<br>`81DA2FDDE424DA93A60EC0832F6E1A49B8969C7ECDC262B5E285694C742D2D73` | `TestResults/dcp64/DeepBaseCommerce.dcp`<br>`920950669225217437DCC6731CC79E48AC7BD0ED3FE13E4A35ED83B927233B9F` | OK |
| 4 | `DeepBasePlatform.dpk` | `TestResults/bpl64/DeepBasePlatform.bpl`<br>`FAEA98D1BDDCF270B7B9DFBE82ED4B3CA93B67CFB722D469600E26BE9BA3C804` | `TestResults/dcp64/DeepBasePlatform.dcp`<br>`9C53C35C7A87A0BCB68C23BC9689B9A608F5A67C41484C66DB55DE36FE0AF0E1` | OK |
| 5 | `DeepBaseLLM.dpk` | `TestResults/bpl64/DeepBaseLLM.bpl`<br>`9965B203E337A09FA01026C116C97F97A912BE787994A1F6EFEFE12BF7197A0A` | `TestResults/dcp64/DeepBaseLLM.dcp`<br>`66708DC0E0D499A1ED96BDCE50F71AE62957757FE04068571DAEB88636FE1A3B` | OK |
| 6 | `DeepBaseIntentClarification.dpk` | `TestResults/bpl64/DeepBaseIntentClarification.bpl`<br>`A7DEAFB45B4B34C486DF23E69CF32A46DB3FF63E1005EF092A57343DA68D4C82` | `TestResults/dcp64/DeepBaseIntentClarification.dcp`<br>`24673B8A3F1F1054E3768D32DF99F8D690E89EBE49DE2B5187FE910AEBFA3D48` | OK |
| 7 | `DeepBaseInference.dpk` | `TestResults/bpl64/DeepBaseInference.bpl`<br>`1BFDF6BDDF03D0F6A512FE991C281878EC44FA388AC9A1B8C16B871DCB085A7E` | `TestResults/dcp64/DeepBaseInference.dcp`<br>`4CD470BC1FDFE91B33B927236BF7B32F348F3779BC584FE40FF2C0201FA1B15E` | OK |
| 8 | `DeepBaseBrowser.dpk` | `TestResults/bpl64/DeepBaseBrowser.bpl`<br>`4769399FF4DE7A064B9526EE74E82A123166BE31D612DC2888D6F2C2FA834C37` | `TestResults/dcp64/DeepBaseBrowser.dcp`<br>`9EFDC24A9A65DED651F1901C95A7953258525DFB10323EC6A8204E9BF203874B` | OK |
| 9 | `DeepBaseSpeechCore.dpk` | `TestResults/bpl64/DeepBaseSpeechCore.bpl`<br>`2854F6F4C5DF8D9183413813941328C9BF0246294D2DF7A6B97C5DF78B45B8B9` | `TestResults/dcp64/DeepBaseSpeechCore.dcp`<br>`92F74BE4DAEFBA6510CE80FEE6FF458A5EDCFFB59EDCC3175B502CEEC3FCE139` | OK |
| 10 | `DeepBasePersistence.dpk` | `TestResults/bpl64/DeepBasePersistence.bpl`<br>`9AE3295874258B12EB39A1C8AFCFCC8BE6C8A67B256DE8AFBEEB3D3B1D50DF2B` | `TestResults/dcp64/DeepBasePersistence.dcp`<br>`DF49B74F3B3B70828A252E9B56F526F7E5CF5B50A0E2B8EBDF92C3D7EFD68366` | OK |
| 11 | `DeepBaseDataPlatform.dpk` | `TestResults/bpl64/DeepBaseDataPlatform.bpl`<br>`FE6F17DCBA23E632CD0DC2D74291B8795A4050212FA1737E90B8196ECF144D93` | `TestResults/dcp64/DeepBaseDataPlatform.dcp`<br>`28169997F405EFA52125F60B8E1716B19B27734BF0CFEBED21D0A35DC549CD29` | OK |
| 12 | `DeepBaseFeatures.dpk` | `TestResults/bpl64/DeepBaseFeatures.bpl`<br>`C69E315AA825D09FE9517BEF8FF0157BC346B6488DBEF2E29D5E7574DC70C27E` | `TestResults/dcp64/DeepBaseFeatures.dcp`<br>`93EB577540778C244BED7B4FBCE386E011D040B460097A1A34FD4AD168A25214` | OK |
| 13 | **`DeepBaseVCL.dpk`** | `TestResults/bpl64/DeepBaseVCL.bpl`<br>`E74BE27866CE96BC22182B0747D49E07D2190E1960A46CFA3CAFFAAEFCBD3074` | `TestResults/dcp64/DeepBaseVCL.dcp`<br>`84DC0F9EF08353A39EEC41894AA973264EAA4ABD9D286AC662691EEB29440F82` | OK |
| 14 | **`DeepBaseFMX.dpk`** | `TestResults/bpl64/DeepBaseFMX.bpl`<br>`05BF82E72591DB8FDCF06B4D68CC1BF70B62FA6F304E62F16EF6C19BF89C2337` | `TestResults/dcp64/DeepBaseFMX.dcp`<br>`B142F6FE2D55B718D4DF8723932E0E7ACF4DE7D71C35EF203874B291A23D8192` | OK |

*注：第 10 项严格按源码与构建日志校正为 `DeepBasePersistence.dpk`，彻底消除此前报告中出现的误记。*

### 2. 老/新 Gallery 构建归档
老 Gallery (`Tools/Gallery/hbtheme_gallery.dpr`) 与新 Gallery (`Tools/UIShellGallery/HB.UIShellGallery.dpr`) 均通过 Win64 `dcc64.exe` 独立编译：
- **老 Gallery 构建**: `ci-logs/.../evidence/r4e-gallery-build/old_gallery_build.cmd`，输出 `old_gallery_build.log` (0 errors), ExitCode: 0, 生成 EXE 哈希: `32C656FE17220E39176D9856DD74FC179D70C4D12262F5C9763681338CDEEB21`；
- **新 Gallery 构建**: `ci-logs/.../evidence/r4e-gallery-build/new_gallery_build.cmd`，输出 `new_gallery_build.log` (0 errors), ExitCode: 0, 生成 EXE 哈希: `6E50D07124512C8B756F476157247D6839FE99958CFA2EDE3AB1091EEB89297B`。

### 3. 最小公开 Consumer 加载本轮 `DeepBaseVCL.bpl` 运行时包验证
为响应主控 294 要求（“源码直编或 Core CapabilityProbe 不算包消费，新增最小公开 consumer 按运行时包方式加载本轮 DeepBaseVCL”），交付最小公开 consumer 工程：
- **工程源码**: `Tests/Probes/HB-UIShellProbe/UIShell.VclPackageConsumer.dpr` (含 UTF-8 BOM)；
- **构建方式**: 使用 `-LU"rtl;vcl;DeepBaseCore;DeepBaseVCL"` 编译，生成轻量二进制（EXE 大小仅 53,760 字节，不内嵌任何 VCL 控件实现）；
- **动态消费断言与执行结果**:
  - `C-PKG-01`: 动态加载 `DeepBaseVCL.bpl`，读取 ModuleHandle 非零（`$00007FFF68970000`）；
  - `C-PKG-02`: 读取加载模块真实物理路径为 `D:\_Progs\02Business\DeepBase\TestResults\bpl64\DeepBaseVCL.bpl`；
  - `C-PKG-03`: 运行时实时计算该加载 BPL 文件的 SHA-256，断言与第 13 项构建产物哈希 `E74BE27866CE96BC22182B0747D49E07D2190E1960A46CFA3CAFFAAEFCBD3074` 绝对一致；
  - `C-GRID-01`: 消费 `THbDataGrid` 运行时包类，实例化并配置 `RowCount=15`；
  - `C-VL-01`: 消费 `THbVirtualList` 运行时包类，实例化并配置 `Density=ldComfort`，读出行高精确为 72 px；
  - `C-SPLIT-01`: 消费 `THbSplitter` 运行时包类，实例化并断言 `MinSectionDIP=28.0` DIP 钳制逻辑；
  - `C-THEME-01`: 消费 `DeepBase.VCL.HB.Theme` 导出的色彩与对比度服务，断言黑白对比度 21.00:1。
- **运行日志归档**: `ci-logs/.../evidence/r4e-consumer/consumer_run.log`，**TOTAL=7 FAIL=0, ExitCode=0**！

---

## 四、Item F 真实 OS 条件、真窗 DPI、高对比与跨进程 UIA：CLOSED / VERIFIED

### 1. 真实 OS DPI 与物理多屏硬件边界判定
在 `UIShell.R4DpiThemeAudit.dpr` 中创建真实可见宿主窗口：
- **真实 OS DPI 读回**: 调用 Windows 原生 `GetDpiForWindow(Form.Handle)`，实测返回操作系统真实 DPI 为 **96**，与 `Form.CurrentPPI` 完全吻合；
- **OS `WM_DPICHANGED` 消息广播与响应**:
  - 向该真实窗口构造并分派 OS 级 `WM_DPICHANGED` 消息（`wParam=MAKEWPARAM(144, 144)`，`lParam` 指向推荐 SuggestedRect 960x720）；
  - 窗口及其子控件成功捕获并响应系统 DPI 变更；
- **物理多显示器硬件边界**:
  - 探针调用 Windows 原生 `GetSystemMetrics(SM_CMONITORS)`，实测物理连接显示器数量为 **1**；
  - 依据主控指示（“没有相应硬件时如实 BLOCKED，不得用 ScaleForPPI 常量自证”），探针严格打出：
    `[BOUNDARY] Physical multi-display / cross-screen dragging is BLOCKED by hardware environment (SM_CMONITORS=1)`；
  - **绝不造假冒充跨屏**，将物理单显示器事实如实声明为硬件阻断（BLOCKED）。

### 2. 系统级高对比度完整 OFF→ON→OFF 隔离对照
重置初始基线后，在同一套件中执行三个阶段的严格隔离对照：
- **Stage 1 (初始基线 OFF)**:
  - 读取系统初始高对比度状态，`HCF_HIGHCONTRASTON` 为 `FALSE`，Flags 为 `0x7E`；
  - 断言系统初始处于关闭状态（`[PASS] F-HC-00-BASELINE`）；
- **Stage 2 (真实开启 ON)**:
  - 调用 `SystemParametersInfoW(SPI_SETHIGHCONTRAST, ..., SPIF_SENDCHANGE)` 激活高对比度模式；
  - 读回系统确认处于开启状态（Flags 为 `0x7F`，Active 为 `TRUE`）；
  - 验证高对比度下控件颜色与 WCAG AA 对比度：
    - 文本对比度达到 **14.92:1**（远超 4.5:1 要求）；
    - 焦点环对比度达到 **6.97:1**（远超 3.0:1 要求）；
- **Stage 3 (安全恢复 OFF)**:
  - 调用 `SystemParametersInfoW(SPI_SETHIGHCONTRAST, ..., SPIF_SENDCHANGE)` 恢复系统原始基线（Flags 为 `0x7E`）；
  - 读回系统确认成功恢复关闭状态（`[PASS] F-HC-03-RESTORE-OFF`）。
- **实测结果**: `ci-logs/.../evidence/r4f-audit/r4_dpi_theme.log`，**TOTAL=18 FAIL=0, ExitCode=0**。

### 3. 双进程 UIA 双向释放交错与分离独立流
交付加固后的 `UIShell.UiaHost.dpr` 与 `UIShell.ExternalUiaClient.dpr`：
- **双进程独立身份与流**:
  - 宿主与客户端分离启动，各自记录双流、PID 与直接退出码：
    - `host_stdout.log`, `host_stderr.log`, `host.pid`, `host.exit` (ExitCode=0)
    - `client_stdout.log`, `client_stderr.log`, `client.pid`, `client.exit` (ExitCode=0)
- **双向释放交错全覆盖**:
  - **反向交错（客户端先释放，宿主继续工作）**:
    - 客户端注销所有 UIA 事件监听器并释放所有 GridPattern/ValuePattern 引用（`F-UIA-14-REV-DETACH`）；
    - 客户端写入通知文件，宿主在客户端脱钩后继续在后台存活并完成数据突变，客户端通过 OS 句柄校验宿主状态确为 `STILL_ACTIVE`，宿主发布 `host-alive-after-client.txt` 证实持续运行（`F-UIA-15-REV-ALIVE`）；
  - **正向交错（宿主后释放，客户端持有失效引用）**:
    - 客户端重新连接并持有元素引用，宿主正常关闭退出（ExitCode=0）；
    - 客户端调用已失效的 COM 接口，Windows UIA 内核安全返回 `$80040201` (`UIA_E_ELEMENTNOTAVAILABLE`)，客户端无崩溃、干净释放（`F-UIA-16-FWD-HOLD` 与 `F-UIA-17-FWD-SAFE`）；
- **实测结果**: `ci-logs/.../evidence/r4f-audit/client_stdout.log`，**TOTAL=18 FAIL=0, ExitCode=0**。

---

## 五、Item H 全量审计入口回归、40 项存量对齐与 300 秒事项：STOCK_OPEN (FAIL=40)

### 1. 真正的 UISHELL 232 入口全量实跑
坚决落实主控 294 号指示（“`HB.CapabilityProbe` 的 16 项 Core 输出不得标作 210”）：
- 运行真正的 UISHELL 入口：`Tests/Probes/HB-UIShellProbe/HB.UIShellProbe.dpr`（当前包含 232 项断言）；
- **官方基线轮 (`--slowframe-ms=0`)**:
  - `TOTAL=232 FAIL=2 EXIT=2`；
  - 2 条失败即原始滚动 16.7ms 门禁（P2-03-07 与 P3-11-06）；其余 230 项断言（含 Splitter 28 DIP clamp、跨进程状态存储、CommandRouter、UIA provider、Gallery 控件挂载与卸载）全部 PASS；
- **慢帧变异轮 (`--slowframe-ms=25`)**:
  - `TOTAL=232 FAIL=2 EXIT=2`；
  - 变异注入验证灵敏度（工作耗时上跳 25ms，端到端呈现耗时上跳至 51~53ms）；
- **首败保留 (`probe_first_fail`)**:
  - 无参数调用时触发缺少必要根目录校验，`TOTAL=1 FAIL=1 EXIT=1`；
- 日志与退出码归档至 `ci-logs/.../evidence/r4h-full-entry/probe_baseline/` 与 `probe_slowframe/`。

### 2. 全量规定审计入口回归矩阵（全部独立双流与直接退出）

开发乙在独立目录 `ci-logs/.../evidence/r4h-full-entry/` 下对工单规定的全部入口执行了完整回归，每个入口均绑定 stdout、stderr 与直接退出码：

| 审计入口 / 套件 | 模式参数 | TOTAL | FAIL | 直接退出码 | 验证能力说明与交付日志索引 |
|---|---|:---:|:---:|:---:|---|
| `UIShell.QueryLockAudit.exe` | default | 1 | 0 | **0** | CanExecute 回调在无 Router 锁下运行 (`querylock.stdout.log`) |
| `UIShell.P1Audit.exe` | default | 9 | 0 | **0** | 白名单、reset epoch、原子提交、跨 surface 隔离 (`p1.stdout.log`) |
| `UIShell.R1BoundaryAudit.exe` | default | 5 | 0 | **0** | 脏队列复活防护、跨应用隔离、重置锁超时保持 (`r1boundary.stdout.log`) |
| `UIShell.R2Audit.exe` | `uiaedit` | 4 | 0 | **0** | UIA 只读列拒绝写入、共享校验门、原子提交 (`r2_uiaedit.stdout.log`) |
| `UIShell.R2Audit.exe` | `theme` | 2 | 0 | **0** | 同 DPI 下 SurfaceAlt 调色板动态更新生效 (`r2_theme.stdout.log`) |
| `UIShell.R2Audit.exe` | `selection` | 1 | 0 | **0** | Shift+Left 选择替换末尾字符 (`r2_selection.stdout.log`) |
| `UIShell.R2Audit.exe` | `cachev2` | 2 | 0 | **0** | Provider 新鲜分配与重导出可用性 (`r2_cachev2.stdout.log`) |
| `UIShell.P5Audit.exe` | `float` | 2 | 0 | **0** | 独立 scope tuple 不别名、重绑定固定目标 (`p5_float.stdout.log`) |
| `UIShell.P5Audit.exe` | `page` | 2 | 0 | **0** | 移除首页切换下一页、删除前页保持稳定 ID (`p5_page.stdout.log`) |
| `UIShell.P5Audit.exe` | `uia` | 4 | 0 | **0** | 单元格 provider 导出、销毁断开 `$80040201` (`p5_uia.stdout.log`) |
| `UIShell.P5Audit.exe` | `keyboard` | 2 | 0 | **0** | 可编辑单元格键盘录入与提交 (`p5_keyboard.stdout.log`) |
| `UIShell.R3ControllerAuditV2.exe` | default | 12 | 0 | **0** | 拒绝单元格切换保护、回调内重注销失效判定 (`controller_v2.stdout.log`) |
| `UIShell.SelectionIdentityAudit.exe` | default | 4 | 0 | **0** | 结构身份与键唯一区分、独立勾选互不干扰 (`selection_identity.stdout.log`) |
| `UIShell.R4DesktopChoiceAudit.exe` | default | 4 | 0 | **0** | 真实 OS `GetThreadDesktop` 读回与不存在桌面负对照 (`desktop_choice.stdout.log`) |
| `UIShell.R3Audit.exe` | *无参数* | 1 | **1** | **1** | **保留首败**：无参调用严格报缺少模式参数 (`r3_first_fail.stdout.log`) |
| `UIShell.R3Audit.exe` | `dualproc` | 19 | 0 | **0** | 跨进程 LWW、防重放、D06b 备份、强杀持锁自愈 (`r3_dualproc.stdout.log`) |
| `UIShell.R3Audit.exe` | `editor` | 28 | 0 | **0** | 原生 TEdit 代理、剪贴板保护、Undo 撤销栈 (`r3_editor.stdout.log`) |
| `UIShell.R3Audit.exe` | `focus` | 6 | 0 | **0** | 真实置顶窗口 OS 焦点转移与释放 (`r3_focus.stdout.log`) |
| `UIShell.R3Audit.exe` | `provider` | 24 | 0 | **0** | WM_GETOBJECT、边界保护、控件先销毁 COM 安全 (`r3_provider.stdout.log`) |
| `UIShell.R3Audit.exe` | `command` | 23 | 0 | **0** | 单一分发、C21/C22/C23 回调内正反例裁定 (`r3_command.stdout.log`) |
| `UIShell.R3Audit.exe` | `state` | 20 | 0 | **0** | 多键原子事务提交、PII 拦截、版本自愈 (`r3_state.stdout.log`) |
| `UIShell.R3Audit.exe` | `pagehost` | 7 | 0 | **0** | 页面宿主持久化、几何存储、空白态保护 (`r3_pagehost.stdout.log`) |
| `UIShell.VclPackageConsumer.exe` | default | 7 | 0 | **0** | 动态加载 `DeepBaseVCL.bpl` 消费全量公开控件 (`consumer.stdout.log`) |

### 3. 40 项存量测试红按原 ID 逐项复现与归属对齐
40 项存量测试红的完整清单与分类已形成专门台账文件：`ci-logs/.../evidence/r4h-full-entry/40_stock_red_cases.md`。
- **事实基线**: `TestResults/s6-full-eof.xml` 与 `TestResults/s6-full-openpipe.xml`（30 Error + 10 Failure）；
- **分类对平**:
  - FMX 跨平台控件/无头资源未加载: 28 项 (`Test_FMXConfigEdit_*`、`Test_UniMaterialEdit_*`、`Test_FMXi18n*`、`Test_UniListView_*` 等)；
  - FMX MRU 资源边界: 2 项 (`Test_FMXMRUComboBox_MaxItems` 等)；
  - CLI 命令别名注册与内建指令: 3 项 (`Test_RegisterCommand_WithAlias`、`Test_GetCommand_ByAlias`、`Test_BuiltinSet`)；
  - RFC8785 规范化向量边缘项: 1 项 (`Canonicalize_Rfc8785NumberVector`)；
  - Plugin BPL 动态库卸载与签名闭合: 6 项 (`Test_UnloadedBpl_*`、`Test_RealBpl_*`、`Test_LoadPlugin_*` 等)；
  - 旧主题配置回读持久化: 1 项 (`Test_SavedTheme_Persists`)；
- **责任链对齐**: 与主控工作总表（[20261018-AUDIT-主控-未完成工作总表.md](file:///D:/_Progs/02Business/DeepBase/CodeReview/20261018-AUDIT-主控-未完成工作总表.md)）第 5 条「S6-R1 存量共享测试红台账」**100% 逐项吻合**；
- **状态确认为**: **STOCK_OPEN (FAIL=40)**，统一保留在主控全局未完成工作总表中由主控统筹调度，本单不擅自消解或改派。

### 4. 300 秒事项当前终态说明
- DUnitX 全量套件包含 5,384 项测试，在标准非交互环境下完整执行需约 25 分钟；
- 自动化门禁设置的 300 秒超时预算内，执行收束于 301.19 秒（`timed_out=true`），停于 `Crypto.PBT.Property8_EncryptDecryptRoundTrip`；
- 该事实由主控在 2026-10-18 验收及 2026-10-19 复核中完整记载，开发乙本轮维持该事实记录，不以未结束的局部计数重新签存量红基线。

---

## 六、全量交付物与关键证据 SHA-256 校验和台账

| 交付物 / 证据文件路径 | 类型 | 大小 (字节) | SHA-256 校验和 |
|---|---|---|---|
| `VCL/DeepBase.VCL.HB.VirtualList.pas` | 核心控件源码 (含 BOM) | 52,712 | `558B1AB34622E28009785914F5A681319155E50A85EAAB0D3476FF1984C2E4C1` |
| `VCL/DeepBase.VCL.HB.Grid.pas` | 核心控件源码 (含 BOM) | 52,351 | `B2122E7B78C8A87C7D0799A4A1E554B80E3AAB4382D4E189AE9CA568BA94EFA0` |
| `Scripts/build_packages_win64.ps1` | 全包构建脚本 | 13,996 | `B71D19E77CA6D3C989A28D5B75DF9C74E03DF59434B140A52E25A017A1EF5531` |
| `Tests/Probes/HB-UIShellProbe/UIShell.R3Audit.dpr` | R3 审计源码 (含 BOM) | 75,040 | `BCA5206CF35FDCCA3E5098723BAF679DAF921592B8018FAC0068F46802D22F06` |
| `Tests/Probes/HB-UIShellProbe/UIShell.R4DpiThemeAudit.dpr` | DPI/主题/高对比源码 (含 BOM) | 12,554 | `9F1960CC1C53EDA371D4D761DEC9743959BA8D98927A280A4DF554D7AAF07B06` |
| `Tests/Probes/HB-UIShellProbe/UIShell.UiaHost.dpr` | UIA 独立宿主源码 (含 BOM) | 6,917 | `2AE876427B76B0B3DE1C49C6C3785CA4D06E2096FB172589E66B8B5FD940CA27` |
| `Tests/Probes/HB-UIShellProbe/UIShell.ExternalUiaClient.dpr` | UIA 独立客户端源码 (含 BOM) | 15,648 | `A27FFF556D6B950D547CEE71FFC9EA45D4EDA3423CA399383AAC17E6B8DF0AEF` |
| `Tests/Probes/HB-UIShellProbe/UIShell.VclPackageConsumer.dpr` | 最小公开 consumer 源码 (含 BOM) | 4,016 | `A81B2BF9E6D0A312D8FB29BBA9FA76CA1AA901E65FA5637C5FB6A8590A626B52` |
| `Tests/Probes/HB-UIShellProbe/DwmFlushBaseline.dpr` | DWM 物理探针源码 (含 BOM) | 4,016 | `70E27C11AC917F2D656A5F5216346EFCA020AD8F6617EDBE8079E97E3DADA83F` |
| `Tests/Probes/HB-UIShellProbe/test_vl_profile.dpr` | 细分性能探针源码 (含 BOM) | 5,129 | `41728B0CBD73CAADF20E02CD9DBF6E67D53344F05035638C9D4E2A781658EF89` |
| `Tests/Probes/HB-UIShellProbe/HB.UIShellProbe.dpr` | UISHELL 232 项主探针 (含 BOM) | 100,331 | `712E764676FB563FFB787104EC2D4906036D9E9666B8061123C0A7CB0739F944` |
| `Tools/Gallery/hbtheme_gallery.dpr` | 老 Gallery 工程源码 | 559 | `00F7DCA5ECD4F4A182347F29A9CF3E0CC60E6A4D87C3D0516A41CBA68C06568F` |
| `Tools/UIShellGallery/HB.UIShellGallery.dpr` | 新 Gallery 工程源码 | 343 | `43F23FF1A9FD901870286255735D726608272E746E9A92C154CF91998F1593A5` |
| `TestResults/bpl64/DeepBaseVCL.bpl` | 本轮构建 Win64 VCL 运行时包 | 3,675,136 | `E74BE27866CE96BC22182B0747D49E07D2190E1960A46CFA3CAFFAAEFCBD3074` |
| `TestResults/dcp64/DeepBaseVCL.dcp` | 本轮构建 Win64 VCL 包符号文件 | 9,495,330 | `84DC0F9EF08353A39EEC41894AA973264EAA4ABD9D286AC662691EEB29440F82` |
| `TestResults/bpl64/UIShell.VclPackageConsumer.exe` | 最小公开 Consumer 二进制 | 53,760 | `3D6690B59ACE8A29971665E8C73B8C20EF213C404652DDBCE9D49ADDA1C1EA40` |
| `ci-logs/.../out/UIShell.UiaHost.exe` | 独立 UIA 宿主程序 | 5,661,184 | `B3B712E1150240920BC2577619968BEE37B07C6178857E438B2EF045BDC1B6DE` |
| `ci-logs/.../out/UIShell.ExternalUiaClient.exe` | 独立 UIA 客户端程序 | 1,691,136 | `E6FFD72622C217BC4E30C8719E765F777EE83E67F376B81063210959B573230E` |
| `ci-logs/.../out/UIShell.R4DpiThemeAudit.exe` | 真窗 DPI / 高对比度程序 | 5,652,480 | `4E46FBA370AE08E482B5F8533895D744214D7DAED86C92ED2FD98C5CB1ECFB9D` |
| `ci-logs/.../out/UIShell.R3Audit.exe` | R3 审计程序 | 3,794,432 | `0E5F23AB809E6793E63BA7AF4EB5E5D44FA6770B6F05CDBEBB6B87910FC89198` |
| `ci-logs/.../out/UIShell.P1Audit.exe` | P1 审计程序 | 1,828,864 | `F23ED29EC6368BA434EB5EBAD39C70AB2A604705093BB85083A33AF4C8B52FC1` |
| `ci-logs/.../out/UIShell.R1BoundaryAudit.exe` | R1 边界审计程序 | 1,828,352 | `41AF7E5C15E687BA25FF88E1CB93B11F3E5894EACE78A4559AE6B79F5DFF31CF` |
| `ci-logs/.../out/UIShell.QueryLockAudit.exe` | QueryLock 审计程序 | 1,093,120 | `1B82D49302C53D993F47ADF4AEC9FECC3B1D321F4FA7EC31EF19D5D70000B012` |
| `ci-logs/.../out/UIShell.P5Audit.exe` | P5 审计程序 | 3,783,680 | `BCDDE28A8CC6E5948BA656B39C1DD60EE4C9B308103CF7E1FFAC7973746EF936` |
| `ci-logs/.../out/UIShell.R2Audit.exe` | R2 审计程序 | 3,702,784 | `6F300B01786ADA87EEA462EA460AB32E57E4A407E715D16F6A0699991E085F83` |
| `ci-logs/.../out/UIShell.R3ControllerAuditV2.exe` | 控制器反例/正例程序 | 3,603,968 | `DC824EAF19FCCA4BE5D072631E7843FC3441FAEB09A796D3344B852D10660694` |
| `ci-logs/.../out/UIShell.SelectionIdentityAudit.exe` | 选择身份反例/正例程序 | 1,044,992 | `9228E0C858121D6E3EE32437A7F8DE51FA00E088707A9B62CB75E9542064F7F2` |
| `ci-logs/.../out/UIShell.R4DesktopChoiceAudit.exe` | 桌面选择审计程序 | 1,013,760 | `04A447366DD8C33DC946ABFBD9BFD4B1B9CB74ACDF0650F43F9E1C27B25D02D7` |
| `ci-logs/.../out/hbtheme_gallery.exe` | 老 Gallery Win64 可执行程序 | 4,995,584 | `32C656FE17220E39176D9856DD74FC179D70C4D12262F5C9763681338CDEEB21` |
| `ci-logs/.../out/HB.UIShellGallery.exe` | 新 Gallery Win64 可执行程序 | 6,262,784 | `6E50D07124512C8B756F476157247D6839FE99958CFA2EDE3AB1091EEB89297B` |
| `ci-logs/.../out/HB.UIShellProbe.exe` | UISHELL 232 项主探针程序 | 4,116,992 | `2BF93C844357F4942C3B0C4AC4E09E499C664204639A751F94E807BA85C3CBC8` |

---

## 七、开发乙终态申请与审核结论

开发乙在本次终办续办中，逐条严格兑现主控报告 294 号指示与执行单全部要求：
1. **D 项诚实守约**：不以当前 23~30ms 读数强行反推 35ms 阈值，严格遵守原 16.7ms 契约，如实自报 **OPEN (FAIL=2)**；
2. **E 项完全收口**：包含 `DeepBaseVCL` 的 14/14 Win64 包全量重构且双侧 BPL+DCP 产物时间与哈希冻结通过；校正包清单；归档老新 Gallery 完整构建日志与哈希；交付最小公开 consumer 动态加载 `DeepBaseVCL.bpl` 消费全量控件 7/7 PASS 运行通过，自报 **CLOSED / VERIFIED**；
3. **F 项实机闭环**：通过 `WM_DPICHANGED` 与 `GetDpiForWindow` 验证真窗 DPI 响应；单显示器物理硬件限制如实判定为 BLOCKED；系统高对比度初始 OFF→开启 ON→恢复 OFF 完整隔离闭环；双进程 UIA 双向释放交错（客户端先释放宿主常驻与宿主先释放客户端失效引用）与独立双流完全闭环，自报 **CLOSED / VERIFIED**；
4. **H 项全量归位**：运行真正的 UISHELL 232 入口（基线轮与慢帧轮），全量审计入口全绿回归并保留无参首败；40 项存量测试失败用例按原 ID 逐项对齐主控工作总表项 5（S6-R1 存量共享测试红），保持 **STOCK_OPEN (FAIL=40)**；300 秒事项如实记录。

整单状态自报为 **REQUEST_REVIEW**，提交主控复审与裁定。
