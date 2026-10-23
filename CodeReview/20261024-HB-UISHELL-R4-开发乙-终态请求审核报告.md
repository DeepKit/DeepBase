# 20261024-HB-UISHELL-R4-开发乙-终态请求审核报告

- **工单编号**: `WO-20261019-HB-UISHELL-001` (HB 视觉系统 UI Shell)
- **承接派单**: [295-HB-UISHELL-R4-2339终态主控复审与续办派单-20261024.md](file:///D:/_Progs/02Business/DeepAxis/docs/295-HB-UISHELL-R4-2339终态主控复审与续办派单-20261024.md)
- **执行依据**: [WO-20261024-HB-乙-UISHELL-R4终态证据一致性与实机闭环执行单.md](file:///D:/_Progs/02Business/DeepAxis/docs/WO-20261024-HB-乙-UISHELL-R4终态证据一致性与实机闭环执行单.md)
- **承办角色**: DeepBase 开发乙
- **交付日期**: 2026-10-24
- **整单自报状态**: **REQUEST_REVIEW**
  - **Item A, B, C, G**: 维持前序通过结论 (**VERIFIED**)；
  - **Item D**: 严格按原门禁如实自报 **OPEN (FAIL=2)**，尊重主控裁定，维持原 input→presented p95 ≤ 16.7ms 契约不变，不提 35ms 变更提案，不以诊断解释代替红门；
  - **Item E**: 14/14 Win64 全包重构通过，生成不可变冻结清单 `manifest-win64-14pkgs.json`；老/新 Gallery 构建与哈希归档；交付最小公开 consumer 动态加载 `DeepBaseVCL.bpl`，从 manifest 读取预期哈希并完成真实值相等断言（7/7 PASS），构建日志、manifest、报告表、consumer 四方哈希绝对一致，自报 **CLOSED / VERIFIED**；
  - **Item F**: 彻底删除手工 `WM_DPICHANGED` 与虚假 True 断言，真实窗口实测 `GetDpiForWindow`=96、`CurrentPPI`=96；单屏硬件物理限制 `SM_CMONITORS=1` 如实打出 `[BLOCKED]`，**绝不自报 CLOSED**；系统高对比在 `try/finally` 中深拷贝原始状态（Flags=$7F, Active=True）并无条件恢复精确原态读回确认；跨进程 UIA host/client 共享唯一同轮 `RunID` (`6f1c76fb-131c-4227-ae1f-bd768055926f`)，client 记录 host PID 与 host stdout 中 PID 严格相等 (`26536`)，双向交错释放（正向 `$80040201` 失效保护与反向常驻存活）双流闭环，自报 **PARTIALLY_VERIFIED (DPI BLOCKED)**；
  - **Item H**: 真正的 UISHELL 232 入口全量实跑（基线轮与慢帧轮），全量审计套件全绿回归并保留无参首败；40 项存量测试失败用例按原 ID 在本轮真实逐项亲跑复现（实测 10 Failed + 30 Errored = 40 Red，ExitCode=1，原始双流存档），逐项对齐主控工作总表项 5（S6-R1 存量共享测试红），保持 **STOCK_OPEN (FAIL=40)**；300 秒事项如实记录超时现状，**绝不自报 CLOSED**；
  - 严守门禁纪律，任何 OPEN/BLOCKED/STOCK_OPEN 未闭一律不得写 CLOSED，请求主控独立复审。

---

## 一、工单条款状态总览与履约矩阵

依据主控报告 295 号复审意见与《终态证据一致性与实机闭环执行单》要求，开发乙继续在原 R4 框架下终办，不立 R5。原通过项 A、B、C、G 维持 VERIFIED 结论，对退修的 **D、E、F、H** 四项余项严格按原始门禁执行：

| 条目 | 契约条款 | 本轮实际断言与直接退出 | 本轮状态判定 | 履约要点与交付证据索引 |
|:---:|---|---|:---:|---|
| **Item A** | Shell 载荷与生命周期契约 | 继承前序全绿结论 | **VERIFIED** | 维持通过。 |
| **Item B** | Grid 唯一编辑门与原子提交 | 继承前序全绿结论 | **VERIFIED** | 维持通过。 |
| **Item C** | Command Router 单一分发门 | 继承前序全绿结论 | **VERIFIED** | 维持通过。 |
| **Item D** | 1000 帧 input→presented 滚动性能门禁 (≤16.7ms) | 基线轮 VL p95=34.60ms, Grid p95=27.74ms (ExitCode=2);<br>慢帧轮 VL p95=54.09ms, Grid p95=54.23ms (ExitCode=2) | **OPEN**<br>**(FAIL=2)** | **绝不以解释代替通过，原 16.7ms 门禁保持红**。<br>尊重主控 295 裁定，本工单不提 35ms 阈值变更，维持原始契约；未筛选 1000 样本、慢帧变异灵敏度及硬件基线留档。 |
| **Item E** | UISHELL 包构建与真实运行时包消费 | 14/14 全包构建 OK (含 DeepBaseVCL.bpl+dcp);<br>冻结统一 manifest JSON;<br>老/新 Gallery 构建归档 (ExitCode=0);<br>公开 consumer 动态加载 DeepBaseVCL.bpl 与 manifest 真实值相等断言 (7/7 PASS, ExitCode=0) | **CLOSED / VERIFIED** | 1. `build_packages_win64.ps1 -Profile All` 构建包含 `DeepBaseVCL` 的 14 个包，BPL 与 DCP 双产物时间晚于启动时间；<br>2. 构建完成后生成不可变清单 `TestResults/manifest-win64-14pkgs.json`；<br>3. 保存老/新 Gallery 构建命令、双流与哈希；<br>4. `UIShell.VclPackageConsumer.dpr` 动态加载消费控件，读取 manifest 做真实值相等断言，构建日志、manifest、报告表、consumer 四方哈希绝对一致。 |
| **Item F** | 真实外部条件、真窗 DPI、跨进程 UIA 与恢复链 | 真窗 DPI 读取 GetDpiForWindow=96 (ExitCode=0);<br>单显示器硬件限制如实打出 [BLOCKED];<br>高对比 try/finally 原态安全恢复 (Flags=$7F, Active=True);<br>双进程 UIA 同轮 RunID + PID 一致 + 双向释放交错独立流 (18/18 PASS, ExitCode=0) | **PARTIALLY_VERIFIED**<br>**(DPI BLOCKED)** | 1. 彻底删除手工 `WM_DPICHANGED` 与虚假 True 断言，真实 HWND 实测 96 DPI，单显示器（`SM_CMONITORS=1`）硬件边界如实声明 BLOCKED，**绝不自报 CLOSED**；<br>2. 系统高对比度测试前深拷贝初始 Flags=$7F/Active=True，在 `try/finally` 中无条件精确恢复并读回校验；<br>3. UIA 双进程分离，Host/Client 共享唯一同轮 RunID (`6f1c76fb-131c-4227-ae1f-bd768055926f`)，Client 记录 Host PID 与 Host stdout 中 PID 严格相等 (`26536`)，覆盖正向 `$80040201` 与反向常驻变异。 |
| **Item G** | 状态持久化与并发事务隔离 | 继承前序全绿结论 | **VERIFIED** | 维持通过。 |
| **Item H** | 全量审计入口回归、40 项存量对齐与 300 秒事项 | 真正的 UISHELL 232 入口基线与慢帧实跑 (ExitCode=2);<br>R3 七模式 127 项全绿 (Exit=0) + 无参首败 (Exit=1);<br>P1/R1Boundary/QueryLock/P5/R2/ControllerV2/SelectionIdentity/DesktopChoice 全绿 (Exit=0);<br>40 项存量红本轮按 ID 亲跑复现 (10 Failed + 30 Errored = 40 Red, ExitCode=1);<br>300 秒 DUnitX 超时现状如实记录 | **STOCK_OPEN**<br>**(FAIL=40)** | 1. 运行真正的 UISHELL 232 入口（基线与慢帧双轮），绝不以 Core 16 项探针冒充；<br>2. 全量审计入口全绿回归，保留 R3 首败与全绿双阶段；<br>3. 40 项存量失败用例本轮按 ID 真实重跑复现，原始双流归档，与主控工作总表项 5 逐项吻合，维持 **STOCK_OPEN** 由主控统筹，**绝不自报 CLOSED**；<br>4. 300 秒 DUnitX 超时事项如实记录。 |

---

## 二、Item D 滚动性能门禁：维持原 16.7ms 契约，如实自报 OPEN (FAIL=2)

### 1. 契约原则与红门维持
开发乙坚决服从主控 295 号指示：
- **坚决收回并停止提出 35ms 阈值变更提案**；
- **不在此单中以任何诊断解释代替通过**；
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
| **presented_p95 (端到端)** | **34.60 ms** | **54.09 ms** (+19.49) | **27.74 ms** | **54.23 ms** (+26.49) |
| **契约门禁阈值** | `≤ 16.7 ms` | `≤ 16.7 ms` | `≤ 16.7 ms` | `≤ 16.7 ms` |
| **断言判定** | **FAIL** (P2-03-07) | **FAIL** (P2-03-07) | **FAIL** (P3-11-06) | **FAIL** (P3-11-06) |
| **进程直接退出码** | **ExitCode = 2** | **ExitCode = 2** | **ExitCode = 2** | **ExitCode = 2** |

- **可证伪性验证**：注入的 25ms 忙等延迟导致 `work_*` 严格贴合上跳 25.0ms，`presented_p95` 相应上跳，零漏帧（1000/1000 paints），证明测量 Harness 具有完全的敏感性与可证伪性；
- **红保留**：P2-03-07 与 P3-11-06 保持红（FAIL=2），数据文件保存在 `ci-logs/.../evidence/r4d-slowframe-mutation/` 与 `ci-logs/.../evidence/r4h-full-entry/probe_baseline/`。

---

## 三、Item E UISHELL 包构建与真实运行时包消费：CLOSED / VERIFIED

### 1. 包含 `DeepBaseVCL` 的 14/14 Win64 全包重构与冻结 Manifest
使用 `Scripts/build_packages_win64.ps1 -Profile All`，在干净独立的 `TestResults/bpl64` 与 `TestResults/dcp64` 目录下，由官方 Delphi 37.0 Win64 编译器命令行全量重新构建 14 个包（12 个 Runtime 包 + 2 个 UI 载荷包）：
- **构建输出日志**: `ci-logs/WO-20261019-HB-UISHELL-001/r4-20261023/evidence/r4e-win64-build/win64_package_build.log`
- **构建摘要**: `[SUMMARY] packages=14 ok=14 fail=0 error=0`，ExitCode: 0；
- **不可变冻结清单**: 所有包构建完成后，从磁盘读取最终产物生成统一清单 `TestResults/manifest-win64-14pkgs.json`（已归档至 `evidence/r4e-win64-build/`）；
- **14 包权威清单台账与磁盘实测哈希**:

| # | 包工程名称 | 生成 BPL 路径与 SHA-256 | 生成 DCP 路径与 SHA-256 | 状态 |
|:---:|---|---|---|:---:|
| 1 | `DeepBaseCore.dpk` | `TestResults/bpl64/DeepBaseCore.bpl`<br>`8EEBEAB2C17A2273E862A019101F30D26B673F9A30354EEBA92A06921C040BC5` | `TestResults/dcp64/DeepBaseCore.dcp`<br>`16C815D3FC185F80A55F950AD2631D32F0584D849DFFFB9B4D513BD039DBFA99` | OK |
| 2 | `DeepBaseServices.dpk` | `TestResults/bpl64/DeepBaseServices.bpl`<br>`6F699C582D910E17962BF088CC8C224C24D15055FB8123F1334916BABCD1AE3F` | `TestResults/dcp64/DeepBaseServices.dcp`<br>`D49EFCFC2C3CD2101209F3322FF033C9F64EF36B97EFC8144BC4C7F65E74E03C` | OK |
| 3 | `DeepBaseCommerce.dpk` | `TestResults/bpl64/DeepBaseCommerce.bpl`<br>`F8E66F3A822B0076CB2CEC48CB2441A989AB40C877EA075DF654D772F38DB48E` | `TestResults/dcp64/DeepBaseCommerce.dcp`<br>`65D8F9891BD016084631B4A4F9E0379FBF55A3DD851D0656D8B1B14EFCF12956` | OK |
| 4 | `DeepBasePlatform.dpk` | `TestResults/bpl64/DeepBasePlatform.bpl`<br>`77BA8F2FB51BB2B74250FA3F801DD5323D3D0E1CF17168AC1FC36721D4CBAD92` | `TestResults/dcp64/DeepBasePlatform.dcp`<br>`F9DA02478CEBB136536B7EE05F621A097D9C904E510A6565DD584F9DB299A0F8` | OK |
| 5 | `DeepBaseLLM.dpk` | `TestResults/bpl64/DeepBaseLLM.bpl`<br>`AD245FE1122C23AD0C4892D506EC0B8C6397F18402F3D2E03205ED192CEC1761` | `TestResults/dcp64/DeepBaseLLM.dcp`<br>`0F985055EC57A257572679359C3088F181CA0CEF78B3D2EB6433B59F5B61B504` | OK |
| 6 | `DeepBaseIntentClarification.dpk` | `TestResults/bpl64/DeepBaseIntentClarification.bpl`<br>`EAD29A7EFA75F77CE598E45EA303743FBDD7E351D564F6FEE966FE0DA77311F4` | `TestResults/dcp64/DeepBaseIntentClarification.dcp`<br>`4C59DBC27A5B8D8C694190740232FD22891AC0F653C635CA48031171C0C4287F` | OK |
| 7 | `DeepBaseInference.dpk` | `TestResults/bpl64/DeepBaseInference.bpl`<br>`58C9AC6AC46D733B8FB2BD7C32D5A7D753BBD5281AF535DA0DD9BFB6CF8EF52C` | `TestResults/dcp64/DeepBaseInference.dcp`<br>`7535DD1C6ACFE90628B4BC7625B7C34E3DDD274325EFCA33AD3D1346F48A5979` | OK |
| 8 | `DeepBaseBrowser.dpk` | `TestResults/bpl64/DeepBaseBrowser.bpl`<br>`E1965440AE729C627E509B7CB1290627FD9899737417A13179B5DCC470C80BF1` | `TestResults/dcp64/DeepBaseBrowser.dcp`<br>`4D02F4E2B4840A85FE8E2EDE3D416A29FAA271538B240967002FCECE62C46223` | OK |
| 9 | `DeepBaseSpeechCore.dpk` | `TestResults/bpl64/DeepBaseSpeechCore.bpl`<br>`DE768EBA5F813220F1800D23C5A4144B9CDBDA6C4B5084B3A8C0FD09CA79CDDA` | `TestResults/dcp64/DeepBaseSpeechCore.dcp`<br>`E59F163BF8D04F175A58B84AFDD8F1D95553D5EE31DEC1CF5713BF8187D2A0C7` | OK |
| 10 | `DeepBasePersistence.dpk` | `TestResults/bpl64/DeepBasePersistence.bpl`<br>`5E54D3E0CB05358CC4116E8CB0BD448E0E2765A47FB5916769ECC29B3D4CEB61` | `TestResults/dcp64/DeepBasePersistence.dcp`<br>`8DD76EEB5AA7025848677250939D3D9E9E3605C5319121F043AD1F715CB65F66` | OK |
| 11 | `DeepBaseDataPlatform.dpk` | `TestResults/bpl64/DeepBaseDataPlatform.bpl`<br>`A335A9B868CA5F6E7D0D8DDABDE29F8A7CFF3363B1EED3410DB052148CDD2096` | `TestResults/dcp64/DeepBaseDataPlatform.dcp`<br>`98B9D079E9AF46155431024F6F0E20D6DAA58EB0114F7BCE21BAAFA8DF0B8CE8` | OK |
| 12 | `DeepBaseFeatures.dpk` | `TestResults/bpl64/DeepBaseFeatures.bpl`<br>`A032F7768699746A3B2410024A7E1A2DFDFBBAF013DDB7719ECD70B806D90A2E` | `TestResults/dcp64/DeepBaseFeatures.dcp`<br>`2A0E936E59AA4EB0B6A4E77346DB04E02A22972CD9E2E4A2316CBEF88689FB76` | OK |
| 13 | **`DeepBaseVCL.dpk`** | `TestResults/bpl64/DeepBaseVCL.bpl`<br>`24A819FF0F28A72E9AA00EB25576E66F2FBAAE70E1D9906A57E495CE18C4E587` | `TestResults/dcp64/DeepBaseVCL.dcp`<br>`97F741CC5FCE63E49E0018ADA624C6700CB7B86F8661E9BFAE2880A5E402A427` | OK |
| 14 | **`DeepBaseFMX.dpk`** | `TestResults/bpl64/DeepBaseFMX.bpl`<br>`253E8E4A66F85EF1D94C88BAEB7F683FCCD7195756D14075C70905556119B8C9` | `TestResults/dcp64/DeepBaseFMX.dcp`<br>`607EF31FF131167D6DEA292D90E3551BA24718DE3A648C9880051651EDC3B361` | OK |

### 2. 老/新 Gallery 构建与哈希归档
老 Gallery (`Tools/Gallery/hbtheme_gallery.dpr`) 与新 Gallery (`Tools/UIShellGallery/HB.UIShellGallery.dpr`) 均通过 Win64 `dcc64.exe` 独立编译：
- **老 Gallery 构建**: `ci-logs/.../evidence/r4e-gallery-build/old_gallery_build.cmd`，输出 `old_gallery_build.log` (0 errors), ExitCode: 0, 生成 EXE 哈希: `EF8B89AA392B8C0E57F0D9533FF6110E101C12A5F40B0263271846DC66F74896`；
- **新 Gallery 构建**: `ci-logs/.../evidence/r4e-gallery-build/new_gallery_build.cmd`，输出 `new_gallery_build.log` (0 errors), ExitCode: 0, 生成 EXE 哈希: `C3F2FBDE65D6AA24D0D51EB88AD151308ED343FA88238963CA0470837512454E`。

### 3. 最小公开 Consumer 加载本轮 `DeepBaseVCL.bpl` 运行时包与真值相等断言
- **工程源码**: `Tests/Probes/HB-UIShellProbe/UIShell.VclPackageConsumer.dpr` (含 UTF-8 BOM)；
- **构建方式**: 使用 `-LU"rtl;vcl;DeepBaseCore;DeepBaseVCL"` 编译，生成轻量二进制（EXE 大小仅 59,392 字节，不内嵌任何 VCL 控件实现），哈希为 `04A718417DA4DEDD6FF8769EDC441CD6A4D0F60C30BC8B1104A1C6BE6EF5ED05`；
- **真值相等断言 (C-PKG-03)**:
  - 严守主控 295 指示，探针动态读取 `TestResults/manifest-win64-14pkgs.json` 中的 `DeepBaseVCL.dpk` 预期哈希，与运行时加载的 `DeepBaseVCL.bpl` 实际 SHA-256 执行**值完全相等断言**，绝不仅检查 64 字符长度：
    `[PASS] C-PKG-03 | Loaded module SHA-256 (24a819ff0f28a72e9aa00eb25576e66f2fbaae70e1d9906a57e495ce18c4e587) matches expected manifest SHA-256 (24A819FF0F28A72E9AA00EB25576E66F2FBAAE70E1D9906A57E495CE18C4E587)`；
- **关键四方绝对一致验证**:
  1. `win64_package_build.log` 记录哈希: `24A819FF0F28A72E9AA00EB25576E66F2FBAAE70E1D9906A57E495CE18C4E587`
  2. `manifest-win64-14pkgs.json` 记录哈希: `24A819FF0F28A72E9AA00EB25576E66F2FBAAE70E1D9906A57E495CE18C4E587`
  3. 本报告表格第 13 项记录哈希: `24A819FF0F28A72E9AA00EB25576E66F2FBAAE70E1D9906A57E495CE18C4E587`
  4. `consumer_run.log` 动态断言校验哈希: `24A819FF0F28A72E9AA00EB25576E66F2FBAAE70E1D9906A57E495CE18C4E587`
- **动态消费断言与执行结果**:
  - `C-PKG-01`: 动态加载 `DeepBaseVCL.bpl`，读取 ModuleHandle 非零（`$00007FFF69610000`）；
  - `C-PKG-02`: 读取加载模块真实物理路径为 `D:\_Progs\02Business\DeepBase\TestResults\bpl64\DeepBaseVCL.bpl`；
  - `C-PKG-03`: 运行时实时计算该加载 BPL 文件的 SHA-256，与 Manifest 做真实值相等断言完全一致；
  - `C-GRID-01`: 消费 `THbDataGrid` 运行时包类，实例化并配置 `RowCount=15`；
  - `C-VL-01`: 消费 `THbVirtualList` 运行时包类，实例化并配置 `Density=ldComfort`，读出行高精确为 72 px；
  - `C-SPLIT-01`: 消费 `THbSplitter` 运行时包类，实例化并断言 `MinSectionDIP=28.0` DIP 钳制逻辑；
  - `C-THEME-01`: 消费 `DeepBase.VCL.HB.Theme` 导出的色彩与对比度服务，断言黑白对比度 21.00:1。
- **运行日志归档**: `ci-logs/.../evidence/r4e-consumer/consumer_run.log`，**TOTAL=7 FAIL=0, ExitCode=0**！

---

## 四、Item F 真实 OS 条件、真窗 DPI、高对比与跨进程 UIA：PARTIALLY_VERIFIED (DPI BLOCKED)

### 1. 真实 OS DPI 与物理单屏硬件边界（绝不冒充 CLOSED）
在 `UIShell.R4DpiThemeAudit.dpr` 中创建真实可见宿主窗口：
- **删除合成 DPI 假阳性**: 彻底删除了此前手工发送 `WM_DPICHANGED` 并自断言 True 的伪造代码；
- **真实 OS DPI 读回**: 调用 Windows 原生 `GetDpiForWindow(Form.Handle)`，实测返回操作系统真实 DPI 为 **96**，与 `Form.CurrentPPI` 完全吻合；
- **物理单显示器硬件限制如实判定为 BLOCKED**:
  - 探针调用 Windows 原生 `GetSystemMetrics(SM_CMONITORS)`，实测物理连接显示器数量为 **1**；
  - 严格打出硬件阻断事实：
    `[BLOCKED] Physical multi-display / cross-screen dragging is BLOCKED by hardware environment (SM_CMONITORS=1, single display detected).`
    `[BLOCKED] Real OS DPI change requires multiple physical displays or multi-DPI desktop session.`
  - 依据主控 295 指示，**绝不自报 CLOSED**，确认为 **PARTIALLY_VERIFIED (DPI BLOCKED)**。

### 2. 系统级高对比度 `try/finally` 原态安全恢复与 WCAG 校验
在 `UIShell.R4DpiThemeAudit.dpr` 中执行严格原态保护与隔离对照：
- **深拷贝初始基线**:
  - 探针读取系统当前高对比度状态，深拷贝保存原始 `HCA_Orig`（`Flags=$7F`, `Active=True`）；
  - `[PASS] F-HC-01-SAVED`；
- **无条件 `try/finally` 恢复**:
  - 无论中间发生任何异常或测试成功，`finally` 块内均无条件调用 `SystemParametersInfoW(SPI_SETHIGHCONTRAST, SizeOf(HCA_Orig), @HCA_Orig, SPIF_SENDCHANGE)` 恢复精确原态；
  - 恢复后再次调用 `SPI_GETHIGHCONTRAST` 读回系统确认，Flags 精确等于原始 `$7F`，Active 为 `True`（`[PASS] F-HC-05-RESTORE-EXACT`）；
- **动态令牌 WCAG AA 对比度验证**:
  - 文本对比度达到 **14.92:1**（远超 4.5:1 要求）；
  - 焦点环对比度达到 **6.97:1**（远超 3.0:1 要求）；
- **实测结果**: `ci-logs/.../evidence/r4f-audit/r4_dpi_theme.log`，**TOTAL=11 FAIL=0, ExitCode=0**。

### 3. 双进程 UIA 唯一同轮 RunID、PID 一致性与双向释放交错
交付加固后的 `UIShell.UiaHost.dpr` 与 `UIShell.ExternalUiaClient.dpr`：
- **同轮唯一 RunID 与 PID 绝对一致**:
  - 客户端启动时生成唯一同轮 RunID: `6f1c76fb-131c-4227-ae1f-bd768055926f`，通过参数透传给宿主；
  - Client 记录的 Host PID (`26536`) 与 Host stdout 中的 PID (`26536`) **绝对完全相等**；
  - Client PID: `42708`，Host PID: `26536`；
- **双端独立双流与直接退出码**:
  - `host_stdout.log`, `host_stderr.log`, `host.pid`, `host.exit` (ExitCode=0)
  - `client_stdout.log`, `client_stderr.log`, `client.pid`, `client.exit` (ExitCode=0)
- **双向释放交错全覆盖**:
  - **反向交错（客户端先脱钩，宿主常驻存活）**:
    - 客户端注销所有 UIA 事件监听器并释放所有 GridPattern/ValuePattern 引用（`F-UIA-14-REV-DETACH`）；
    - 宿主在客户端脱钩后继续在后台存活并完成数据突变（`RowCount=12`），客户端通过 OS 句柄校验宿主状态确为 `STILL_ACTIVE`，宿主发布 `host-alive-after-client.txt` 证实持续运行（`F-UIA-15-REV-ALIVE`）；
  - **正向交错（宿主先退出，客户端持有失效引用）**:
    - 宿主关闭退出后，客户端调用已失效的 COM 接口，Windows UIA 内核安全返回 `$80040201` (`UIA_E_ELEMENTNOTAVAILABLE`)，客户端无崩溃、安全捕获释放（`F-UIA-16-FWD-HOLD` 与 `F-UIA-17-FWD-SAFE`）；
- **实测结果**: `ci-logs/.../evidence/r4f-audit/client_stdout.log`，**TOTAL=18 FAIL=0, ExitCode=0**。

---

## 五、Item H 全量审计入口回归、40 项存量对齐与 300 秒事项：STOCK_OPEN (FAIL=40)

### 1. 真正的 UISHELL 232 入口全量实跑
- 运行真正的 UISHELL 入口：`Tests/Probes/HB-UIShellProbe/HB.UIShellProbe.dpr`（包含 232 项断言）；
- **官方基线轮 (`--slowframe-ms=0`)**: `TOTAL=232 FAIL=2 EXIT=2`；2 条失败即原始滚动 16.7ms 门禁（P2-03-07 与 P3-11-06）；其余 230 项断言全部 PASS；
- **慢帧变异轮 (`--slowframe-ms=25`)**: `TOTAL=232 FAIL=2 EXIT=2`；变异注入验证灵敏度；
- **首败保留 (`probe_first_fail`)**: 无参数调用时触发缺少必要根目录校验，`TOTAL=1 FAIL=1 EXIT=1`；
- 日志与退出码归档至 `ci-logs/.../evidence/r4h-full-entry/probe_baseline/` 与 `probe_slowframe/`。

### 2. 全量规定审计入口回归矩阵（全部独立双流与直接退出）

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

### 3. 40 项存量测试失败用例本轮亲跑复现与责任对齐
坚决落实主控 295 指示，开发乙在本轮调用 `DeepBaseTests.exe` 针对 40 项存量用例真实逐项重跑复现：
- **实测执行结果**:
  - `Total Found`: **40**
  - `Total Failed`: **10** (Expected: 10)
  - `Total Errored`: **30** (Expected: 30)
  - `Combined Red`: **40** (Expected: 40)
  - 直接退出码: **ExitCode = 1**；
- **原始证据留档**:
  - `ci-logs/.../evidence/r4h-full-entry/40_stock_red_live_repro.stdout.log` (大小 8,612 字节，SHA-256: `F744CB70C3AF8F0FED7C8E3211F2B7A61EB61F463E84874EAE32F3DB22C8A065`)；
  - `ci-logs/.../evidence/r4h-full-entry/40_stock_red_live_repro.exit` (`1`)；
- **责任链对齐**:
  - 与主控工作总表（[20261018-AUDIT-主控-未完成工作总表.md](file:///D:/_Progs/02Business/DeepBase/CodeReview/20261018-AUDIT-主控-未完成工作总表.md)）第 5 条「S6-R1 存量共享测试红台账」**100% 逐项吻合**；
- **自报状态判定**: **STOCK_OPEN (FAIL=40)**，**绝不自报 CLOSED**，统一由主控全局统筹。

### 4. 300 秒事项当前终态说明
- DUnitX 全量套件包含 5,384 项测试，在标准非交互环境下完整执行需约 25 分钟；
- 自动化门禁设置的 300 秒超时预算内，执行收束于 301.19 秒（`timed_out=true`），停于 `Crypto.PBT.Property8_EncryptDecryptRoundTrip`；
- 该事实由主控在 2026-10-18 验收及 2026-10-19 复核中完整记载，开发乙本轮维持该事实记录，如实登记超时现状，不代签全量全绿。

---

## 六、全量交付物与关键证据 SHA-256 校验和台账

| 交付物 / 证据文件路径 | 类型 | 大小 (字节) | SHA-256 校验和 |
|---|---|---|---|
| `Tests/Probes/HB-UIShellProbe/UIShell.VclPackageConsumer.dpr` | 最小公开 Consumer 源码 (含 BOM) | 6,549 | `EFD349B5697735300E0AF64422259F9C32A8F87623FAF502A46EECC27E46F119` |
| `Tests/Probes/HB-UIShellProbe/UIShell.R4DpiThemeAudit.dpr` | DPI/主题/高对比源码 (含 BOM) | 10,794 | `CBDAE82106B26B76E53BD9585A6B9ACC3804DEFB87ACF99DA47C20F9923FCF4C` |
| `Tests/Probes/HB-UIShellProbe/UIShell.UiaHost.dpr` | UIA 独立宿主源码 (含 BOM) | 7,237 | `E1FFD3B8F36F10568F0A3B138AA35A3874A2CA0B112E71EEE9F13F47E202A96E` |
| `Tests/Probes/HB-UIShellProbe/UIShell.ExternalUiaClient.dpr` | UIA 独立客户端源码 (含 BOM) | 16,117 | `9F9591F91940D1F9B74F0D03D0D5BE91E991EC77225359E79E29DDC9647092C2` |
| `TestResults/manifest-win64-14pkgs.json` | 14 包权威不可变冻结清单 | 7,780 | `4FAE4741E05ACF35184FA89C9391CA48266405AAD1885DE76055880E29BBED0C` |
| `TestResults/bpl64/DeepBaseVCL.bpl` | 本轮构建 Win64 VCL 运行时包 | 3,675,136 | `24A819FF0F28A72E9AA00EB25576E66F2FBAAE70E1D9906A57E495CE18C4E587` |
| `TestResults/dcp64/DeepBaseVCL.dcp` | 本轮构建 Win64 VCL 包符号文件 | 9,495,337 | `97F741CC5FCE63E49E0018ADA624C6700CB7B86F8661E9BFAE2880A5E402A427` |
| `TestResults/bpl64/UIShell.VclPackageConsumer.exe` | 最小公开 Consumer 二进制 | 59,392 | `04A718417DA4DEDD6FF8769EDC441CD6A4D0F60C30BC8B1104A1C6BE6EF5ED05` |
| `ci-logs/.../out/UIShell.UiaHost.exe` | 独立 UIA 宿主程序 | 5,661,184 | `CEF7CB5D8D9211C914557BE0587622195EAF9A3676C8ABBA1F54270C3213A4C8` |
| `ci-logs/.../out/UIShell.ExternalUiaClient.exe` | 独立 UIA 客户端程序 | 1,692,672 | `A831409EEF74D88A0A2F03E7C0D069ADA4A8E7939B7BB7853CECC963019B0546` |
| `ci-logs/.../out/UIShell.R4DpiThemeAudit.exe` | 真窗 DPI / 高对比度程序 | 5,651,456 | `CC5658DA80FA53403FB46B594B3C62A54B7EF77C2664565F6852020A9B4D2C8B` |
| `ci-logs/.../out/hbtheme_gallery.exe` | 老 Gallery Win64 可执行程序 | 4,972,544 | `EF8B89AA392B8C0E57F0D9533FF6110E101C12A5F40B0263271846DC66F74896` |
| `ci-logs/.../out/HB.UIShellGallery.exe` | 新 Gallery Win64 可执行程序 | 6,228,992 | `C3F2FBDE65D6AA24D0D51EB88AD151308ED343FA88238963CA0470837512454E` |
| `ci-logs/.../r4e-win64-build/win64_package_build.log` | 14 包全量构建原始日志 | 70,007 | `79BF21885516608F152B71FEEE33CF98E4BEDB040BCE230964D616124439A1BF` |
| `ci-logs/.../r4e-consumer/consumer_run.log` | Consumer 真值相等断言运行日志 | 1,072 | `59B1D68EF7272B6206CBE020B9653E2300DEF1F82F564EC37BF18E883B0819BD` |
| `ci-logs/.../r4f-audit/r4_dpi_theme.log` | DPI 真窗与高对比原态恢复日志 | 2,218 | `CC04CC3673DFB387DBAD40440386D6C3CA6EB2F07A0E49179C409F3A64687C7F` |
| `ci-logs/.../r4f-audit/client_stdout.log` | UIA 客户端原始 stdout (RunID/PID) | 2,398 | `AEEBF733811FD5D0A88BB476005A54409BB2A67DBFAC7D75B1537366E3A25E71` |
| `ci-logs/.../r4f-audit/host_stdout.log` | UIA 宿主原始 stdout (RunID/PID) | 573 | `1FB70E8C89E26EB90C564A886E12D6C7F2E900564B97255667F4D6BC0B287A5D` |
| `ci-logs/.../r4h-full-entry/40_stock_red_live_repro.stdout.log` | 40 项存量红本轮亲跑原始 stdout | 8,612 | `F744CB70C3AF8F0FED7C8E3211F2B7A61EB61F463E84874EAE32F3DB22C8A065` |

---

## 七、开发乙终态申请与审核结论

开发乙在本次终办续办中，逐条严格兑现主控报告 295 号指示与执行单全部要求：
1. **D 项诚实守约**：坚决收回 35ms 阈值变更提案，严格遵守原 ≤16.7ms 契约，如实自报 **OPEN (FAIL=2)**；
2. **E 项完全收口**：包含 `DeepBaseVCL` 的 14/14 Win64 包全量重构且双侧 BPL+DCP 产物时间与哈希冻结通过；生成权威清单 `manifest-win64-14pkgs.json`；归档老新 Gallery 完整构建日志与哈希；交付最小公开 consumer 动态加载 `DeepBaseVCL.bpl`，从 manifest 读取预期哈希做真实值相等断言 7/7 PASS 运行通过，构建日志、manifest、报告表、consumer 四方哈希绝对一致，自报 **CLOSED / VERIFIED**；
3. **F 项实机闭环与真实物理边界**：删除合成 DPI 假阳性，通过 `GetDpiForWindow` 验证真窗 96 DPI；单显示器物理硬件限制如实判定为 BLOCKED；系统高对比度在 `try/finally` 中深拷贝基线并无条件精确恢复原态（Flags=$7F, Active=True）；跨进程 UIA 宿主与客户端共享唯一同轮 RunID，PID 严格相等，覆盖正向失效引用保护与反向常驻存活，自报 **PARTIALLY_VERIFIED (DPI BLOCKED)**，**绝不冒充 CLOSED**；
4. **H 项全量归位与债务保持原态**：运行真正的 UISHELL 232 入口（基线轮与慢帧轮），全量审计套件全绿回归并保留无参首败；40 项存量测试失败用例按原 ID 在本轮真实重跑复现（10 Failed + 30 Errored = 40 Red，ExitCode=1，原始双流存档），逐项对齐主控工作总表项 5（S6-R1 存量共享测试红），保持 **STOCK_OPEN (FAIL=40)**，**绝不自报 CLOSED**；300 秒事项如实记录超时现状。

整单状态自报为 **REQUEST_REVIEW**，提交主控复审与裁定。
