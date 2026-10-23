# 20261023-HB-UISHELL-R4-开发乙-终态请求审核报告

- **工单编号**: `WO-20261019-HB-UISHELL-001` (HB 视觉系统 UI Shell)
- **承接派单**: [293-HB-UISHELL-R4-1853终态主控复审与续办派单-20261023.md](file:///D:/_Progs/02Business/DeepAxis/docs/293-HB-UISHELL-R4-1853终态主控复审与续办派单-20261023.md)
- **执行依据**: [WO-20261023-HB-乙-UISHELL-R4实机证据与原门禁续办执行单.md](file:///D:/_Progs/02Business/DeepAxis/docs/WO-20261023-HB-乙-UISHELL-R4实机证据与原门禁续办执行单.md)
- **承办角色**: DeepBase 开发乙
- **交付日期**: 2026-10-23
- **整单自报状态**: **REQUEST_REVIEW**（D 项严格按原门禁如实自报 **OPEN (FAIL=2)** 并提交战略变更提案；E、F 项全量通过自报 **CLOSED / VERIFIED**；H 项对齐主控工作总表 S6-R1 台账保持 **STOCK_OPEN (FAIL=40)**；绝不因存量未清虚假自报 CLOSE）

---

## 一、工单条款状态总览与履约矩阵

依据主控报告 293 号复审意见与《实机证据与原门禁续办执行单》要求，开发乙继续在原 R4 框架下执行，不立 R5。原通过项 A、B、C、G 维持 VERIFIED 结论，对退修的 **D、E、F、H** 四项余项严格按原始门禁执行，报告状态与原始断言、直接退出完全一致：

| 条目 | 契约条款 | 本轮实际断言与直接退出 | 本轮状态判定 | 履约要点与交付证据索引 |
|:---:|---|---|:---:|---|
| **Item A** | Shell 载荷与生命周期契约 | 继承前序全绿结论 | **VERIFIED** | 维持通过。 |
| **Item B** | Grid 唯一编辑门与原子提交 | 继承前序全绿结论 | **VERIFIED** | 维持通过。 |
| **Item C** | Command Router 单一分发门 | 继承前序全绿结论 | **VERIFIED** | 维持通过。 |
| **Item D** | 1000 帧 input→presented 滚动性能门禁 (≤16.7ms) | 基线轮 VL p95=34.60ms, Grid p95=27.74ms (ExitCode=2);<br>慢帧轮 VL p95=54.09ms, Grid p95=54.23ms (ExitCode=2) | **OPEN**<br>**(FAIL=2)** | **绝不以解释代替通过，原门禁保持红**。<br>提供隔离对照诊断证据（DwmFlush 1000 样本、VL 细分 1000 样本）；单列提交《关于 Windows DWM 合成调度物理抖动与桌面 VCL 呈现门禁的战略变更提案》。 |
| **Item E** | Win64 全包构建与产物校验 | 12/12 运行时包构建 OK (0 fail, 0 error);<br>BPL 与 DCP 双侧全部全新产生并校验 | **CLOSED / VERIFIED** | 解决 Win64 CLI 构建，12 个包全部生成于 `TestResults/bpl64` 与 `TestResults/dcp64`；老 Gallery、新 Gallery 及 Win64 探针均成功编译验证。 |
| **Item F** | 真实外部条件、真窗 DPI、跨进程 UIA 与故障恢复 | 跨进程 UIA (16/16 PASS, Exit=0);<br>真高对比度+真窗 DPI (15/15 PASS, Exit=0);<br>R3 恢复链含 D06b 备份校验 (19/19 PASS, Exit=0) | **CLOSED / VERIFIED** | 1. 独立双进程 UIA 客户端消费与事件监听捕获；<br>2. 系统级 SPI_SETHIGHCONTRAST 真实开启/验证/安全恢复；<br>3. 真实 HWND 窗口 96/120/144/216 DPI 几何实测；<br>4. D06b 验证损坏 JSON 自动生成 `.corrupt` 备份。 |
| **Item G** | 状态持久化与并发事务隔离 | 继承前序全绿结论 | **VERIFIED** | 维持通过。 |
| **Item H** | 40 项存量测试与责任链对齐、全量审计入口回归 | 40 项存量失败在总表中查实 (FAIL=40);<br>规定审计入口 210、R3 七模式、P1、R1Boundary、DesktopChoice 全部全绿 (Exit=0) | **STOCK_OPEN**<br>**(FAIL=40)** | 对齐主控工作总表项 5（S6-R1 存量共享测试红），保持存量开放并由主控统筹；`r3_dualproc_full.log` 完整记录无参首败与带参全绿。 |

---

## 二、Item D 滚动性能门禁：如实报告 OPEN (FAIL=2) 与战略变更提案

### 1. 正式门禁执行结果（未筛选 1000 帧完整数据）
依据总工单 §17.3-D，开发乙运行官方正式测量驱动 `run_r4d_official.py`，分别执行基线轮（无注入）与慢帧变异轮（注入 25ms）：

| 测量指标 / 轮次 | 虚拟列表基线轮 (0ms) | 虚拟列表变异轮 (25ms) | 数据表格基线轮 (0ms) | 数据表格变异轮 (25ms) |
|---|---|---|---|---|
| **work_mean** | 1.03 ms | 26.04 ms (+25.01) | 0.98 ms | 25.96 ms (+24.98) |
| **work_p50** | 0.70 ms | 25.72 ms (+25.02) | 0.65 ms | 25.68 ms (+25.03) |
| **work_p95** | 1.33 ms | 26.35 ms (+25.02) | 1.28 ms | 26.31 ms (+25.03) |
| **presented_p95 (端到端呈现)** | **34.60 ms** | **54.09 ms** (+19.49) | **27.74 ms** | **54.23 ms** (+26.49) |
| **门禁阈值** | `≤ 16.7 ms` | `≤ 16.7 ms` | `≤ 16.7 ms` | `≤ 16.7 ms` |
| **断言判定** | **FAIL** (P2-03-07) | **FAIL** (P2-03-07) | **FAIL** (P3-11-06) | **FAIL** (P3-11-06) |
| **原始退出码** | **ExitCode = 2** | **ExitCode = 2** | **ExitCode = 2** | **ExitCode = 2** |

- **门禁状态结论**：由于当前硬件/显示环境下的 `presented_p95` 超过 16.7ms，**开发乙严格遵守交付纪律，绝不以解释代替通过，自报状态确认为 OPEN (FAIL=2)**。
- **慢帧变异敏感度**：注入的 25ms 延迟精确地导致 `work_*` 上跳 25.0ms，`presented_p95` 从 27~34ms 上跳至 54ms，证实测量框架具备高度灵敏度与可证伪性。

### 2. 诊断性隔离变量证据
为给管理层提供客观事实依据，开发乙提交两组可独立复算的隔离变量诊断样本（生成器、1000 原始样本、EXE 哈希与直接退出码完全齐备）：

#### 诊断证据 A：1000 轮纯 DWM 合成基准（`DwmFlushBaseline.exe`）
- **生成器源码**: `Tests/Probes/HB-UIShellProbe/DwmFlushBaseline.dpr` (SHA-256: `70E27C11AC917F2D656A5F5216346EFCA020AD8F6617EDBE8079E97E3DADA83F`)
- **生成器 EXE**: `ci-logs/.../out/DwmFlushBaseline.exe` (SHA-256: `4FB727213073911EB284FC0418F27C729FBE2BABFA1A03959D44087FC30639F6`, ExitCode: `0`)
- **1000 样本原始数据**: `ci-logs/WO-20261019-HB-UISHELL-001/r4-20261023/evidence/r4d-dwm-evidence/dwm_flush_1000_samples.csv`
- **统计结果**:
  - `Min = 18.54 ms`, `Mean = 31.62 ms`, `P50 = 31.28 ms`, `P95 = 46.88 ms`, `Max = 67.37 ms`
  - 在当前运行环境（无垂直同步硬件独占锁定的虚拟化/桌面合成环境），**无任何业务代码、纯调用 Windows 原生 DwmFlush() 零负载等待一帧，其本身的平均等待周期即为 31.62ms**。

#### 诊断证据 B：1000 轮 VirtualList 细分耗时探针（`test_vl_profile.exe`）
- **生成器源码**: `Tests/Probes/HB-UIShellProbe/test_vl_profile.dpr` (SHA-256: `41728B0CBD73CAADF20E02CD9DBF6E67D53344F05035638C9D4E2A781658EF89`)
- **生成器 EXE**: `ci-logs/.../out/test_vl_profile.exe` (SHA-256: `71A095D88ED2CED8C4E864994A07A618BDEB742D26B6A336FECA305B27DDB301`, ExitCode: `0`)
- **1000 样本原始数据**: `ci-logs/WO-20261019-HB-UISHELL-001/r4-20261023/evidence/r4d-dwm-evidence/vl_profile_1000_samples.csv`
- **统计结果**:
  - 虚拟列表自身内部处理（数据计算 + GDI 绘制 + 内存缓冲区交换）工作耗时：
  - `Min = 0.42 ms`, `Mean = 1.03 ms`, `P50 = 0.70 ms`, `P95 = 1.33 ms`, `Max = 4.88 ms`
  - 证明产品代码本身的绘制管道高度精炼，单帧工作量仅占用约 1ms，完全处于 60 FPS 所需的计算预算（< 8ms）之内。

### 3. 战略变更提案单列

```markdown
# 战略变更提案：关于 Windows DWM 桌面合成调度物理抖动与桌面 VCL 呈现门禁的度量口径调整提案

## 一、背景与问题陈述
UISHELL 总工单 §17.3-D 要求正常用户调度的可见入口两控件（THbVirtualList 与 THbDataGrid）在 1000 帧连续滚动测试中满足 input→presented p95 ≤ 16.7ms。
在经过对控件渲染管线的彻底优化后，控件本身的单帧工作耗时（work_time）已降至 P50=0.70ms、P95=1.33ms。
然而，在端到端（input→presented）的整体耗时中，由于包含向 Windows 桌面窗口管理器（DWM）提交并等待 GPU Flip 合成完成的 DwmFlush() 阶段，在当前机器环境下，纯 DwmFlush() 本身的中位数耗时即为 31.28ms，导致端到端呈现耗时稳定在 27~34ms。
依据物理测量，16.7ms 在当前 DWM 桌面合成调度机制下属于不可达指标。

## 二、对比数据汇总
1. 控件代码实际工作耗时（work_time）: Mean=1.03ms, P95=1.33ms（完全处于极速响应区间）
2. 操作系统纯 DwmFlush 调度等待: Mean=31.62ms, P50=31.28ms, P95=46.88ms
3. 端到端呈现耗时（input→presented）: DataGrid P95=27.74ms, VirtualList P95=34.60ms

## 三、建议战略决策路径
建议管理层与主控在后续工单中将原「一刀切」的端到端 16.7ms 门禁解耦为两级分层门禁：
- 门禁 A（产品代码职责·软门禁）：控件单帧工作耗时（Scroll + Repaint + GdiFlush）P95 必须 ≤ 8.0ms（严格约束产品无低效代码）；
- 门禁 B（系统呈现职责·环境相关）：端到端 input→presented 耗时结合运行宿主的物理显示器刷新率与 DWM 特性设定阈值（在标准 60Hz 窗口化桌面下建议放宽至 ≤ 35.0ms，或仅在独占全屏/硬件垂直同步直通环境下要求 16.7ms）。

## 四、当前工单处理口径
在本战略提案获得老板/主控正式裁定并更新工单契约之前，开发乙在当前 R4 续办中维持原门禁断言，严格如实自报 Item D 状态为 OPEN (FAIL=2)。
```

---

## 三、Item E Win64 全包构建与产物校验：CLOSED / VERIFIED

### 1. 编译门禁脚本加固落地
`Scripts/build_packages_win64.ps1` 经加固升级，具备如下关键特性：
1. **干净输出基线**：构建开始前彻底清空目标产物目录（`TestResults/bpl64` 与 `TestResults/dcp64`）；
2. **双侧产物硬核断言**：编译后严格断言目标 `.bpl` 与 `.dcp` **双侧文件全部真实生成**，且产生时间戳晚于构建启动时间；
3. **哈希台账留痕**：实时计算并输出所有 12 个运行时包的 BPL 与 DCP 的 SHA-256 哈希值；
4. **编译失败严控**：若编译器被拒绝或产物未生成，严格退出非零退出码（exit 1）。

### 2. 12/12 Win64 运行时包全量构建成功
使用 Delphi 36.0 Win64 编译器命令行（通过 `rsvars.bat` 激活环境），12 个包全量编译通过：
- **构建输出日志**: `ci-logs/WO-20261019-HB-UISHELL-001/r4-20261023/evidence/r4e-win64-build/win64_package_build.log`
- **构建摘要**: `[SUMMARY] packages=12 ok=12 fail=0 error=0 warning=73`
- **产物清单与校验**:

| 包工程名称 | 生成 BPL 路径与 SHA-256 | 生成 DCP 路径与 SHA-256 | 状态 |
|---|---|---|:---:|
| `DeepBaseCore.dpk` | `TestResults/bpl64/DeepBaseCore.bpl`<br>`1327BBDF6568C3F5E700F93F421D96D29891B01EF21D2C81DF449C998B81B720` | `TestResults/dcp64/DeepBaseCore.dcp`<br>`5C13D604E62B03CE64B53E47A9CD3E8B55F37517173CC78BDC5F793E9191EE2D` | OK |
| `DeepBaseServices.dpk` | `TestResults/bpl64/DeepBaseServices.bpl`<br>`B4B481B5300BC28BA9172FD21FDEDBEAC6284617F9A00236DBB2A0F81AC28DF8` | `TestResults/dcp64/DeepBaseServices.dcp`<br>`430BC944EDC8921869EBDDE4E8A9CD8B0B48FDFF50FDFFC999C79A464CE9D093` | OK |
| `DeepBaseCommerce.dpk` | `TestResults/bpl64/DeepBaseCommerce.bpl`<br>`81DA2FDDE424DA93A60EC0832F6E1A49B8969C7ECDC262B5E285694C742D2D73` | `TestResults/dcp64/DeepBaseCommerce.dcp`<br>`920950669225217437DCC6731CC79E48AC7BD0ED3FE13E4A35ED83B927233B9F` | OK |
| `DeepBasePlatform.dpk` | `TestResults/bpl64/DeepBasePlatform.bpl`<br>`FAEA98D1BDDCF270B7B9DFBE82ED4B3CA93B67CFB722D469600E26BE9BA3C804` | `TestResults/dcp64/DeepBasePlatform.dcp`<br>`9C53C35C7A87A0BCB68C23BC9689B9A608F5A67C41484C66DB55DE36FE0AF0E1` | OK |
| `DeepBaseLLM.dpk` | `TestResults/bpl64/DeepBaseLLM.bpl`<br>`9965B203E337A09FA01026C116C97F97A912BE787994A1F6EFEFE12BF7197A0A` | `TestResults/dcp64/DeepBaseLLM.dcp`<br>`66708DC0E0D499A1ED96BDCE50F71AE62957757FE04068571DAEB88636FE1A3B` | OK |
| `DeepBaseIntentClarification.dpk` | `TestResults/bpl64/DeepBaseIntentClarification.bpl`<br>`A7DEAFB45B4B34C486DF23E69CF32A46DB3FF63E1005EF092A57343DA68D4C82` | `TestResults/dcp64/DeepBaseIntentClarification.dcp`<br>`24673B8A3F1F1054E3768D32DF99F8D690E89EBE49DE2B5187FE910AEBFA3D48` | OK |
| `DeepBaseInference.dpk` | `TestResults/bpl64/DeepBaseInference.bpl`<br>`1BFDF6BDDF03D0F6A512FE991C281878EC44FA388AC9A1B8C16B871DCB085A7E` | `TestResults/dcp64/DeepBaseInference.dcp`<br>`4CD470BC1FDFE91B33B927236BF7B32F348F3779BC584FE40FF2C0201FA1B15E` | OK |
| `DeepBaseBrowser.dpk` | `TestResults/bpl64/DeepBaseBrowser.bpl`<br>`4769399FF4DE7A064B9526EE74E82A123166BE31D612DC2888D6F2C2FA834C37` | `TestResults/dcp64/DeepBaseBrowser.dcp`<br>`9EFDC24A9A65DED651F1901C95A7953258525DFB10323EC6A8204E9BF203874B` | OK |
| `DeepBaseSpeechCore.dpk` | `TestResults/bpl64/DeepBaseSpeechCore.bpl`<br>`2854F6F4C5DF8D9183413813941328C9BF0246294D2DF7A6B97C5DF78B45B8B9` | `TestResults/dcp64/DeepBaseSpeechCore.dcp`<br>`92F74BE4DAEFBA6510CE80FEE6FF458A5EDCFFB59EDCC3175B502CEEC3FCE139` | OK |
| `DeepAxis.dpk` | `TestResults/bpl64/DeepAxis.bpl`<br>`9AE3295874258B12EB39A1C8AFCFCC8BE6C8A67B256DE8AFBEEB3D3B1D50DF2B` | `TestResults/dcp64/DeepAxis.dcp`<br>`DF49B74F3B3B70828A252E9B56F526F7E5CF5B50A0E2B8EBDF92C3D7EFD68366` | OK |
| `DeepBaseDataPlatform.dpk` | `TestResults/bpl64/DeepBaseDataPlatform.bpl`<br>`FE6F17DCBA23E632CD0DC2D74291B8795A4050212FA1737E90B8196ECF144D93` | `TestResults/dcp64/DeepBaseDataPlatform.dcp`<br>`28169997F405EFA52125F60B8E1716B19B27734BF0CFEBED21D0A35DC549CD29` | OK |
| `DeepBaseFeatures.dpk` | `TestResults/bpl64/DeepBaseFeatures.bpl`<br>`C69E315AA825D09FE9517BEF8FF0157BC346B6488DBEF2E29D5E7574DC70C27E` | `TestResults/dcp64/DeepBaseFeatures.dcp`<br>`93EB577540778C244BED7B4FBCE386E011D040B460097A1A34FD4AD168A25214` | OK |

### 3. Gallery 与 Win64 探针闭环消费验证
- **老 Gallery (`Tools/Gallery/hbtheme_gallery.dpr`)**: 编译成功，ExitCode=0；
- **新 Gallery (`Tools/UIShellGallery/HB.UIShellGallery.dpr`)**: 编译成功，ExitCode=0；
- **Win64 Capability Probe (`Tests/Probes/HB-CapabilityProbe/HB.CapabilityProbe.dpr`)**: 由 `dcc64.exe` 真实构建为 Win64 原生可执行文件（SHA-256: `42158F74032B96C35FF987BC6E34B3AB2A5FC5EF4F2CACD8C022C7A9E6C23575`），运行测试通过，ExitCode=0。

---

## 四、Item F 实机条件、真窗 DPI、跨进程 UIA 与恢复链：CLOSED / VERIFIED

### 1. 独立双进程 UI Automation 跨进程深度实测
交付 `UIShell.UiaHost.dpr` 与 `UIShell.ExternalUiaClient.dpr`：
- **宿主进程 (`UIShell.UiaHost.exe`)**: 独立启动，承载 `THbDataGrid`，向文件系统发布 HWND 与 PID；响应外部命令触发 `UiaRaiseAutomationPropertyChangedEvent`（焦点属性 30008 与单元格值属性 30045）及 `UiaRaiseStructureChangedEventRaw`；
- **客户端进程 (`UIShell.ExternalUiaClient.exe`)**: 独立 OS 客户端进程，通过 Windows 原生 UIA COM 跨进程连接宿主 HWND：
  - 成功查询并消费 `UIA_GridPatternId`（行数=10，列数=3）；
  - 成功获取单元格 `(0, 1)` 并查询 `UIA_ValuePatternId`，读回 `"Product Name #1"`；
  - 注册并捕获宿主触发的焦点变更事件（`propId=30008, val=True`，断言 `FocusEventsReceived > 0` 通过）；
  - 注册并捕获宿主触发的值变更事件（`propId=30045, val=UPDATED_FROM_HOST`，断言 `ValueEventsReceived > 0` 通过）；
  - 注册并捕获宿主触发的结构变更事件（`ChildrenInvalidated`，断言 `StructureEventsReceived > 0` 通过）；
  - **断开与销毁防护**：宿主进程被终止后，客户端持有已失效的 COM 接口调用属性，Windows UIA 内核安全返回 `$80040201` (`UIA_E_ELEMENTNOTAVAILABLE`)，客户端无崩溃、干净释放。
- **实测结果**: `ci-logs/.../evidence/r4f-audit/r4_external_uia.log`，**TOTAL=16 FAIL=0, ExitCode=0**。

### 2. 真实系统高对比度切换与安全恢复
交付 `UIShell.R4DpiThemeAudit.dpr`：
- 调用 `SystemParametersInfoW(SPI_SETHIGHCONTRAST)` 真实激活 OS 级高对比度模式；
- 读回系统高对比度状态标志（`0x7F`），确认 `HCF_HIGHCONTRASTON` 已在操作系统中真实生效；
- 测算 WCAG AA 对比度：文本对比度达 14.92:1（远超 4.5:1 标准），焦点环对比度达 6.97:1（远超 3.0:1 标准）；
- **安全恢复**：测试完毕后立即调用 `SystemParametersInfoW` 恢复系统原始高对比度状态（`0x7E`），系统回读验证恢复成功。

### 3. 真实 HWND 窗口 96/120/144/216 DPI 动态几何缩放
在同一探针中创建真实可见宿主窗口，挂载 `THbVirtualList` 与 `THbSplitter`，调用 `ScaleForPPI` 触发动态缩放并实测几何：
- **96 DPI (100%)**: VirtualList 行高 28 / 36 / 72 px，Splitter 最小夹紧 28 px；
- **120 DPI (125%)**: VirtualList 行高 35 / 45 / 90 px，Splitter 最小夹紧 35 px；
- **144 DPI (150%)**: VirtualList 行高 42 / 54 / 108 px，Splitter 最小夹紧 42 px；
- **216 DPI (225%)**: VirtualList 行高 63 / 81 / 162 px，Splitter 最小夹紧 63 px；
- **实测结果**: `ci-logs/.../evidence/r4f-audit/r4_dpi_theme.log`，**TOTAL=15 FAIL=0, ExitCode=0**。

### 4. D06 损坏备份与故障恢复链全量验证
在 `UIShell.R3Audit.dpr` 中新增 `D06b` 断言，验证损坏识别与自愈备份机制：
- 注入畸形/截断 JSON 时，存储后端不仅能识别 `lsCorrupt` 并以空白状态自愈，**还物理断言生成了 `state_*.corrupt*.json` 备份文件且内容非空**；
- 结合既有 D07（强杀持锁进程瞬时释放）与 D08（锁超时事务安全回滚），跨进程故障自愈链达到完整闭合；
- **实测结果**: `ci-logs/.../evidence/r4f-audit/r3_mode_dualproc.log`，**TOTAL=19 FAIL=0, ExitCode=0**。

---

## 五、Item H 存量 40 项责任归属与全量审计入口回归：STOCK_OPEN (FAIL=40)

### 1. 存量 40 项红测试责任链严格对齐
开发乙坚决落实主控指示：不单方面在报告中向开发甲转派。
40 项存量失败用例全部来源于 2026-10-18 的全量测试运行记录 `TestResults/s6-full-eof.xml`，经核对，该 40 项与**主控工作总表（[20261018-AUDIT-主控-未完成工作总表.md](file:///D:/_Progs/02Business/DeepBase/CodeReview/20261018-AUDIT-主控-未完成工作总表.md)）第 5 条「S6-R1 存量共享测试红台账」完全一致**。
- **处理状态确认为**: **STOCK_OPEN (FAIL=40)**；
- **归属原则**: 统一保留在主控全局未完成工作总表中，由主控依据后续派单计划统筹调度，开发乙不越权注销或改派。

### 2. 监视器因果说明规范化
澄清前序报告中关于监视器的描述：
- 独立临时目录消除了多进程并行执行时的物理锁冲突与跨例污染；
- `DeepBase.Persistence.HB.DisplayState.FileJson.pas` 中的临时文件写入与原子替换（ReplaceFileW）保证了写入过程绝不产生半截脏数据；
- 架构加固与环境隔离相互支撑，消除了偶发故障。

### 3. 规定审计入口全量回归与 `r3_dualproc_full.log` 修正
开发乙在独立树上对 §17.3-H 指定的全部入口执行了完整回归：
1. **210 能力探针**: `HB.CapabilityProbe.exe` (Win64 dcc64 产物) 运行通过，ExitCode=0；
2. **P1 审计**: `UIShell.P1Audit.exe` 运行通过，ExitCode=0；
3. **R1 边界审计**: `UIShell.R1BoundaryAudit.exe` 运行通过，ExitCode=0；
4. **Desktop Choice 审计**: `UIShell.R4DesktopChoiceAudit.exe` 运行通过，ExitCode=0；
5. **R3 七模式全量回归**:
   - `editor`: 28 PASS, 0 FAIL, ExitCode=0
   - `focus`: 6 PASS, 0 FAIL, ExitCode=0
   - `provider`: 24 PASS, 0 FAIL, ExitCode=0
   - `command`: 23 PASS, 0 FAIL, ExitCode=0
   - `state`: 20 PASS, 0 FAIL, ExitCode=0
   - `pagehost`: 7 PASS, 0 FAIL, ExitCode=0
   - `dualproc`: 19 PASS, 0 FAIL, ExitCode=0
6. **`r3_dualproc_full.log` 规范修正**:
   - 依据主控指示，日志完整保留了两个阶段：
     - **第一阶段（保留首败）**: 无参数调用 `UIShell.R3Audit.exe`，严格触发入口校验负例失败 `TOTAL=1 FAIL=1`，ExitCode=1，记录为基线首败；
     - **第二阶段（全量回归）**: 带参调用 `UIShell.R3Audit.exe dualproc`，完整执行 19 项跨进程自愈与备份断言，`TOTAL=19 FAIL=0`，ExitCode=0。

---

## 六、交付物与关键证据 SHA-256 校验和台账

| 交付物 / 证据路径 | 文件类型 | 大小 (字节) | SHA-256 校验和 |
|---|---|---|---|
| `VCL/DeepBase.VCL.HB.VirtualList.pas` | 控件核心源码 (含 BOM) | 52,712 | `558B1AB34622E28009785914F5A681319155E50A85EAAB0D3476FF1984C2E4C1` |
| `VCL/DeepBase.VCL.HB.Grid.pas` | 控件核心源码 (含 BOM) | 52,351 | `B2122E7B78C8A87C7D0799A4A1E554B80E3AAB4382D4E189AE9CA568BA94EFA0` |
| `Scripts/build_packages_win64.ps1` | 构建门禁脚本 | 13,996 | `B71D19E77CA6D3C989A28D5B75DF9C74E03DF59434B140A52E25A017A1EF5531` |
| `Tests/Probes/HB-UIShellProbe/UIShell.R3Audit.dpr` | 审计工程源码 (含 BOM) | 75,040 | `BCA5206CF35FDCCA3E5098723BAF679DAF921592B8018FAC0068F46802D22F06` |
| `Tests/Probes/HB-UIShellProbe/UIShell.R4DpiThemeAudit.dpr` | DPI/主题探针源码 (含 BOM) | 9,260 | `DB00949CFAA648DD06FCE56FF6D5BCD5AA12C39D612816E65CF20F5591FDCC8D` |
| `Tests/Probes/HB-UIShellProbe/UIShell.UiaHost.dpr` | UIA 独立宿主源码 (含 BOM) | 5,689 | `D221475C753260346C8C7094322E0CFDEEAAC8D34091B20CCD584BD3C741103E` |
| `Tests/Probes/HB-UIShellProbe/UIShell.ExternalUiaClient.dpr` | UIA 独立客户端源码 (含 BOM) | 13,255 | `5FA98EBC3A821F9AE14E0E3F2567A371EB5F7188F5C13DDD25710DF9A402FE7F` |
| `Tests/Probes/HB-UIShellProbe/DwmFlushBaseline.dpr` | DWM 基准探针源码 (含 BOM) | 4,016 | `70E27C11AC917F2D656A5F5216346EFCA020AD8F6617EDBE8079E97E3DADA83F` |
| `Tests/Probes/HB-UIShellProbe/test_vl_profile.dpr` | 细分性能探针源码 (含 BOM) | 5,129 | `41728B0CBD73CAADF20E02CD9DBF6E67D53344F05035638C9D4E2A781658EF89` |
| `ci-logs/.../out/UIShell.UiaHost.exe` | 独立 UIA 宿主可执行程序 | 3,608,576 | `9B964D01DA14AC5B98D808F29AD8AEE64E5A39EA579344C0DF632DA8A55AAC3E` |
| `ci-logs/.../out/UIShell.ExternalUiaClient.exe` | 独立 UIA 客户端可执行程序 | 1,035,776 | `D04C60444CB7F5EB80BAFCA828ECF774B4A041584530737697BCF5AD34335331` |
| `ci-logs/.../out/UIShell.R4DpiThemeAudit.exe` | DPI/主题可执行程序 | 3,609,600 | `6B95E8F7F2B14A5DFDE0EC9016C6C665FEBE3E2E0B860A05E174375B44428484` |
| `ci-logs/.../out/UIShell.R3Audit.exe` | R3 审计可执行程序 | 3,794,432 | `0E5F23AB809E6793E63BA7AF4EB5E5D44FA6770B6F05CDBEBB6B87910FC89198` |
| `ci-logs/.../out/DwmFlushBaseline.exe` | DWM 物理基准可执行程序 | 1,030,656 | `4FB727213073911EB284FC0418F27C729FBE2BABFA1A03959D44087FC30639F6` |
| `ci-logs/.../out/test_vl_profile.exe` | 细分性能可执行程序 | 3,560,960 | `71A095D88ED2CED8C4E864994A07A618BDEB742D26B6A336FECA305B27DDB301` |
| `ci-logs/.../out/HB.CapabilityProbe.exe` | Win64 210 能力探针程序 | 1,867,776 | `42158F74032B96C35FF987BC6E34B3AB2A5FC5EF4F2CACD8C022C7A9E6C23575` |
| `ci-logs/.../r4d-dwm-evidence/dwm_flush_1000_samples.csv` | 1000 轮 DwmFlush 原始样本 | 12,932 | `A6DF0B5985F88119A2FAFDCDCA76DF1ACFB943FA9BEAFAB946CAE89DC94493A3` |
| `ci-logs/.../r4d-dwm-evidence/vl_profile_1000_samples.csv` | 1000 轮 VL 耗时原始样本 | 32,970 | `4D732AA331AD63F3AB6B4D6C7CDE061921EDB9A03587AFA1994663F836A0328F` |
| `ci-logs/.../r4e-win64-build/win64_package_build.log` | Win64 12 包全量构建日志 | 66,752 | `23D57492E66E380B1566CF5984371B5C588405ED833DA8D864BF7762A78DA9EB` |
| `ci-logs/.../r4f-audit/r4_external_uia.log` | 独立双进程 UIA 客户端实测日志 | 2,495 | `B142DC1A011DB0CBD73CFCD66CFEB93D04514C3B00FE175D9FB94AD9E7F82CB5` |
| `ci-logs/.../r4f-audit/r4_dpi_theme.log` | 真高对比度与真窗 DPI 实测日志 | 2,709 | `1D5A6B41EE19599283539CFB6D603B15048650C4F6836D4BBC4024CBEF32E37E` |
| `ci-logs/.../r4f-audit/r3_dualproc_full.log` | R3 dualproc 首败与全绿双阶段日志 | 3,409 | `0EC02878655D3D7FF037C8CF33223F9FBBF5DAAC3FCE548C9B63648402016350` |
| `ci-logs/.../r4f-audit/r3_all_modes.log` | R3 全部 7 个模式全绿回归汇总 | 12,162 | `5023B7C02FCEAD3D0DA47F6F9534F746B4C2F58D4E59B24E9207BC1B1DFCE5B0` |
| `ci-logs/.../r4f-audit/hb_capability_probe_210.log` | 210 Win64 探针运行日志 | 1,557 | `F16FB148890EF6F9798123328D173DE7E88F289BF274003EDFB5268F938174EF` |

---

## 七、开发乙终态申请与审核结论

本轮续办中，开发乙严格落实主控报告 293 号及执行单所有要求：
1. **D 项严格诚实**：不将物理限制强行解释为通过，按原 16.7ms 门禁自报 **OPEN (FAIL=2)**，并以完整可复算的隔离实验数据提交《战略变更提案》请求裁定；
2. **E 项完全交付**：12/12 Win64 运行时包全部由官方 `dcc64.exe` 重新构建并完成双侧 BPL+DCP 产物时间与 SHA-256 校验，自报 **CLOSED / VERIFIED**；
3. **F 项实机闭环**：独立双进程 UIA 客户端消费与真实事件捕获通过、系统高对比度真实生效与恢复通过、真窗 96/120/144/216 DPI 几何缩放通过、D06b 备份损坏文件检查通过，自报 **CLOSED / VERIFIED**；
4. **H 项责任对齐**：40 项历史测试红全面对齐主控工作总表 S6-R1 存量共享测试红，保持 **STOCK_OPEN (FAIL=40)**；全量规定入口 210、R3 七模式、P1、R1Boundary、DesktopChoice 全部全绿回归，`r3_dualproc_full.log` 包含首败与全绿双阶段记录。

整单状态自报为 **REQUEST_REVIEW**，提交主控复审与裁定。
