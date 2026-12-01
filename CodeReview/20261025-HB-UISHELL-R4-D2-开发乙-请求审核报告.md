# HB UISHELL R4-D2 — 开发乙 请求审核报告

| 项 | 值 |
|---|---|
| 工单 | `WO-20261025-HB-开发乙-UISHELL-R4-D2性能环境分层与终态闭环执行单.md`（`ISSUED / OPEN / 原 R4 续办`，不另立 R5） |
| 依据 | `309-HB-UISHELL-R4-D主控复审与D2续办裁定-20261025.md`（裁定 `REQUEST_CHANGES_R4-D2 / OPEN`） |
| 被审上轮报告 | `CodeReview/20261024-HB-UISHELL-R4-D-开发乙-请求审核报告.md`（SHA-256 `B875115982286A211347DBE6938977D5C93CBE38EE2856E766684345C78FA15C`，与 309 记载一致） |
| 唯一产品契约 | UISHELL 总工单 §17.3：目标验收环境下 VirtualList、DataGrid 正常轮各 1000 帧 `input→presented p95 ≤16.7 ms` |
| 执行人 | DeepBase 开发乙 |
| 工单状态 | **REQUEST_REVIEW / OPEN**（无合格验收环境下的正常轮，不得 CLOSE） |
| 源码提交 | `9f7b718300b34edd03b7d6e18f28d0f2b88e89f9`（tree `a8f3e57650c8a45d3be4a9360a22311f2592e9f3`），**未 push** |
| 探针 EXE | `ci-logs/WO-20261019-HB-UISHELL-001/r4-d2-clean/HB.UIShellProbe.exe`，SHA256 `BF87BE000625CFEBDB723650E7D19618D53FF22F15546C900E104E78394087DC`，由上述提交的干净 archive 构建 |

> 外部检索通道不可用（`web_search` → HTTP 401；`web_fetch` → 非公开 IP），本报告只引用本机实测。

---

## 0. 结论速览

| 项 | 结论 |
|---|---|
| **D2-0** 精确提交与身份 | **已完成**：差异逐段归属、`BeginReplaceItems` 隔离、干净 archive 构建、全输入哈希冻结 |
| **D2-1** 验收环境分层 | **已完成**：分层读数与判定落进探针；本机判为 `ENVIRONMENT_UNQUALIFIED`，环境门独立非零 |
| **D2-2** 公共组件性能 | **部分完成**：VL 有小幅可重复改善；DataGrid 批处理无可测效果（如实上报） |
| **D2-3** D/H 终态门禁 | **未完成（外部阻断）**：无 ≥60 Hz 真实桌面，无法产出 QUALIFIED_ACCEPTANCE 轮 |
| **D2-4** F 软件闭环 | **部分完成**：`P5-R1-F` 已修正并真实执行；高对比读回未做；混合 DPI BLOCKED |
| 309 B1–B4 | 逐条对应见 §6 |

---

## 1. D2-0｜范围与提交身份

### 1.1 未提交差异逐段归属（309 B2 / D2-0.1）

盘点时工作区有两个目标文件的未提交差异：

| 文件 | 盘点时差异 | 归属 |
|---|---|---|
| `Tests/Probes/HB-UIShellProbe/HB.UIShellProbe.dpr` | +160/−14，29 个 hunk | **全部属本单（原 R4-D 性能仪表）**：五段拆分 `THbFrameStage`、布局访问类 `TListLayoutAccess/TGridLayoutAccess/TProbeFormAccess`、`MeasureFrameQuantumUs`、`FrameQuantumUs/P95WithinQuantum`、`ADriveLayout/AModelProbe` 参数、`WorkMs = Dispatch+Model+Layout+PaintReq+GSlowFrame`、CSV 8 列、JSON 五段与四个 `*_unfiltered` 数组、P2-03-07 / P3-11-06 打印行。**无 JUDGE / AXIS / DeepShell / AutoFix / Inference 夹带** |
| `VCL/DeepBase.VCL.HB.VirtualList.pas` | +101/−50，36 个 hunk | 34 个 hunk 属本单性能改动（E1–E7）；**2 个 hunk（声明 + 实现，共 25 行）是 `BeginReplaceItems/EndReplaceItems`，不属本单** |

### 1.2 `BeginReplaceItems/EndReplaceItems` 的隔离（309 B3 / D2-0.2）

- 全仓检索：`BeginReplaceItems` / `EndReplaceItems` **零调用方**（仅声明与实现各 2 处，无任何调用点）。
- 无契约、无回归覆盖、不属本单性能范围 → 按 D2-0.2 **从本单精确提交中隔离**，留在工作区不提交。
- 隔离后 `VirtualList.pas` 的提交差异纯化为 **+76/−50**，全部是 E1–E7。
- 该功能来自 `stash@{0}`（`WIP on master: 4b13a94`），属既有 UISHELL R4 工作线；建议由其归属线补契约与回归后再提交。**本报告不为其背书**。

> 因此存在一个必须说清的事实：**工作区构建与提交构建的 EXE 不同**（工作树含 `BeginReplaceItems`，SHA256 `83EB899A…`；干净提交构建 `BF87BE00…`）。§3 的正式轮次全部使用**干净提交构建**；§4 的三轮 A-B 使用工作树构建，已分别标注。

### 1.3 精确提交与干净构建（D2-0.3）

```
commit 9f7b718300b34edd03b7d6e18f28d0f2b88e89f9
tree   a8f3e57650c8a45d3be4a9360a22311f2592e9f3
files  VCL/DeepBase.VCL.HB.VirtualList.pas   (+76/-50)
       VCL/DeepBase.VCL.HB.Grid.pas          (+24/-2)
       Tests/Probes/HB-UIShellProbe/HB.UIShellProbe.dpr (+415/-14)
```

提交内容在干净树中的哈希（`ci-logs/WO-20261019-HB-UISHELL-001/r4-d2-clean/source-manifest.json` 记录全部 **1153** 个源码单元）：

| 文件 | 字节 | BOM | CRLF | lone-LF | SHA256 |
|---|---|---|---|---|---|
| `VCL/DeepBase.VCL.HB.VirtualList.pas` | 55853 | `efbbbf` | 1760 | 0 | `85F343830902E5B0991A801C957318ED1C01CF2E914200DDC11E99D8733B9C9F` |
| `VCL/DeepBase.VCL.HB.Grid.pas` | 54992 | `efbbbf` | 1714 | 0 | `248B30821AB76B53FD2525AC31E0FD19F573F9245DE03C402338DE051E108A6E` |
| `Tests/Probes/HB-UIShellProbe/HB.UIShellProbe.dpr` | 121258 | `efbbbf` | 2884 | 0 | `4E148A4396678EC86611CF9D30827198B549B1F9F68E77AAC60DFFF6602FC8D0` |

构建方式：`git archive --format=tar HEAD` 解到 `.tmp/r4d2-clean/`（3796 文件，**不含任何未跟踪文件与工作区编辑**），`-U` 由该 archive 重新枚举（**70 目录 / 4478 字符**），输出到 `ci-logs/WO-20261019-HB-UISHELL-001/r4-d2-clean/`。

- 编译器：`D:\Program Files (x86)\Embarcadero\Studio\37.0\bin\dcc32.exe`，SHA256 `951E611AF97C066D376C93AFEE3798A28112DDCB1028390FD30F71FCF6D59851`
- 编译日志 `r4-d2-clean/compile-clean.log`：`compile_exit=0`，`29288 lines, 1.92 seconds, 3648776 bytes code, 135976 bytes data`
- `-U` 实参存档于 `r4-d2-clean/ulist.txt`

### 1.4 证据落位与命名一致性（309 B2 / D2-0.4、D2-0.5）

新证据全部落在 `ci-logs/WO-20261019-HB-UISHELL-001/r4-d2-*`：

| 目录 | 用途 |
|---|---|
| `r4-d2-clean/` | 干净构建 + `source-manifest.json` + `compile-clean.log` + `ulist.txt` |
| `r4-d2-official-normal/`、`-normal2/`、`-normal3/` | 干净构建的正常轮 ×3 |
| `r4-d2-official-mutation/` | 干净构建的 +25 ms 变异轮 |
| `r4-d2-round1..3/` | 工作树构建的 A-B 轮（§4） |
| `r4-d2-smoke/` | 环境分层与 `P5-R1-F` 的首次验证轮 |

**关于标准流的如实更正（309 B2 点名）**：探针自写单一日志文件 `probe.log`（`TChecker.SaveLog` → `FLines.SaveToFile`），磁盘上**只有 `probe.log` 一个文件**，不存在 `probe.stdout.log` / `probe.stderr.log`。上轮报告声称每轮有三个标准流文件是**错的**，本报告据实只声明一个文件。

仓库根 `evidence/r4-20261024/` 仅作历史诊断索引，**不作为终验唯一载体**——本轮终验载体是上述 `ci-logs/.../r4-d2-*`。

---

## 2. D2-1｜验收环境分层

探针在任何产品测量**之前**读取并固化以下量（`[OBSERVE] P0-ENV-10..15`），并给出机器可判的层位：

```
[OBSERVE] P0-ENV-10 - SM_REMOTESESSION=1 (nonzero means this is a remote session)
[OBSERVE] P0-ENV-11 - SM_CMONITORS=1
[OBSERVE] P0-ENV-12 - primary monitor bounds=0,0,2560,1707 primary=True
[OBSERVE] P0-ENV-13 - display mode=2560x1707 x 32bpp @ 32 Hz (VREFRESH, 0 means hardware default)
[OBSERVE] P0-ENV-14 - DWM cRefresh=2 qpcRefreshPeriod=312500 QPF=10000000 => refresh period 31.2500 ms
[OBSERVE] P0-ENV-15 - screen DPI=96
[FAIL]    P0-ENV-01 - acceptance environment is QUALIFIED_ACCEPTANCE (…)
           (stratum=ENVIRONMENT_UNQUALIFIED; reasons=[remote session; display mode 32 Hz < 60;
            derived refresh period 31.2500 ms > 16.7; ])
[BLOCKED] P0-ENV-02 - environment gate is BLOCKED, product performance assertions are NOT closed by this run
```

**309 B1 的点名更正已落实**：上轮报告把 `qpcRefreshPeriod=312500` 直接宣称为 100 ns 单位。本轮按 D2-1 要求先读 `QueryPerformanceFrequency`（实测 `QPF=10000000`，即 100 ns/格），再用 `1000*qpcRefreshPeriod/QPF` 换算得 **31.2500 ms**，并与 GDI `VREFRESH` 读出的 **32 Hz**（1000/32 = 31.25 ms）**交叉一致**。两条独立路径互相印证，刷新周期结论不再是单位假设。

层位判定规则（写进探针，机器可查）：

- `QUALIFIED_ACCEPTANCE` ⇔ 非远程会话 ∧ 监视器数 = 1 ∧ 显示模式 ≥60 Hz ∧ 换算刷新周期 ≤16.7 ms ∧ 显示模式与换算周期相差 ≤1.0 ms
- 否则 `ENVIRONMENT_UNQUALIFIED`

本机 7 轮全部判为 `ENVIRONMENT_UNQUALIFIED`，理由三项一致。

**关键性质**：环境门 `P0-ENV-01` 是**独立的 FAIL**，`P0-ENV-02` 是独立的 `[BLOCKED]` 记录；它与产品性能断言 `P2-03-07` / `P3-11-06` **分开归因**。`[OBSERVE]` 不计入 `TOTAL/FAIL`，环境事实永远不会被算成产品失败，也不会被当成产品通过。16.7 ms 阈值未改，`UNQUALIFIED` 轮不得产生产品 PASS，也不得用该轮关闭 D/H。

---

## 3. D2-3｜干净提交构建的正式轮

探针 EXE：`BF87BE000625CFEBDB723650E7D19618D53FF22F15546C900E104E78394087DC`（来自 §1.3 的干净 archive）。

### 3.1 运行记录

| 轮次 | RunId | PID | 起 | 止 | 退出码 |
|---|---|---|---|---|---|
| 正常轮 1 | `20261025-183013-{296A1219-…}` | 20908 | 18:30:13 | 18:31:42 | **3** |
| 正常轮 2 | `r4-d2-official-normal2` | — | 18:34:08 | 18:35:34 | **3** |
| 正常轮 3 | `r4-d2-official-normal3` | — | 18:35:34 | 18:37:06 | **3** |
| 变异轮（+25 ms） | `20261025-183142-{CB6EB584-…}` | 61736 | 18:31:42 | 18:33:49 | **3** |

命令（四轮同形，仅 `--slowframe-ms` 不同）：

```
HB.UIShellProbe.exe --log=<root>\probe.log --scratch=<root>\scratch --evidence=<root> --slowframe-ms=0
```

cwd = `D:\_Progs\02Business\DeepBase`。

### 3.2 结果（每轮 + 合并，不挑最好轮）

| 轮次 | TOTAL | FAIL | 红项 |
|---|---|---|---|
| 正常轮 1 | 236 | 3 | `P0-ENV-01`、`P2-03-07`、`P3-11-06` |
| 正常轮 2 | 236 | 3 | 同上 |
| 正常轮 3 | 236 | 3 | 同上 |
| 变异轮 | 236 | 3 | 同上 |

`TOTAL=236` = 原 232 + `P0-ENV-01` + `P5-R1-Fa/b/c` 三项。

| 轮次 | VL total p95 | VL work p95 | VL present p95 | GR total p95 | GR work p95 | GR present p95 |
|---|---|---|---|---|---|---|
| 正常轮 1 | 63.58 | 12.95 | 56.44 | 35.55 | 5.50 | 32.72 |
| 正常轮 2 | **33.07** | 12.93 | 27.02 | **32.79** | 5.64 | 30.08 |
| 正常轮 3 | 62.19 | 12.97 | 53.32 | 60.37 | 6.54 | 54.73 |
| 变异轮 | 93.57 | **38.27** | 59.66 | 63.31 | **30.51** | 34.08 |

（正常轮 1/3 的呈现路径被同时段其他进程扰动，`present p95` 抬到 53–56 ms；工作段不受影响，仍稳定在 12.9 / 5.5 ms。轮次全部保留，不删除、不替换。）

**独立复算**（不抄探针摘要，由外部脚本直接从每份 CSV 的 1000 条未过滤样本重算，p95 口径 = 升序索引 `Floor(0.95*N)`）：

| 轮次 / 组件 | 样本数 | total p50 | total p95 | total p99 | total max | work p95 | present p95 | total ≤16.7 ms | CSV SHA256（前16位） |
|---|---|---|---|---|---|---|---|---|---|
| 正常轮 1 / VL | 1000 | 31.3932 | 63.5797 | 65.6217 | 92.7714 | 12.9515 | 56.4361 | 0 / 1000 | `23B40DB7BBC4D957` |
| 正常轮 1 / GR | 1000 | 31.2681 | 35.5517 | 63.8222 | 66.4618 | 5.4991 | 32.7194 | 0 / 1000 | `3E3E0AF5C8522A64` |
| 正常轮 2 / VL | 1000 | 31.2432 | 33.0717 | 62.4044 | 65.7086 | 12.9291 | 27.0211 | 0 / 1000 | `67C4250A4A205EE7` |
| 正常轮 2 / GR | 1000 | 31.2592 | 32.7877 | 62.5612 | 64.1829 | 5.6429 | 30.0750 | 0 / 1000 | `F555FF12E8D5DFF1` |
| 正常轮 3 / VL | 1000 | 31.3126 | 62.1907 | 64.5434 | 94.9903 | 12.9717 | 53.3184 | 0 / 1000 | `C1B1EA70DB53F3B4` |
| 正常轮 3 / GR | 1000 | 31.2866 | 60.3746 | 64.5686 | 125.7079 | 6.5443 | 54.7269 | 0 / 1000 | `73F62C3E1526849B` |
| 变异轮 / VL | 1000 | 62.5949 | 93.5681 | 96.4669 | 134.7003 | 38.2746 | 59.6630 | 0 / 1000 | `72E794360D84C1CB` |
| 变异轮 / GR | 1000 | 31.5218 | 63.3095 | 86.0381 | 95.1217 | 30.5061 | 34.0839 | 0 / 1000 | `0D1BE5284E56AEE8` |

复算值与探针摘要逐位一致（如正常轮 2 VL total p95 复算 `33.0717` vs 摘要 `33.07`）。**八份 CSV 中 `total ≤16.7 ms` 的帧数全部为 0**，而 `work p95` 全部在 5.5–13.0 ms 之间。

**判定**：正常轮两条性能断言仍红、`EXIT=3` 非零；`232 FAIL=0 EXIT=0` **未达成**。**且本轮层位为 `ENVIRONMENT_UNQUALIFIED`，按 D2-1 不得用该轮关闭 D/H。**

### 3.3 变异轮可证伪性

同一代码、同一断言：`+25 ms` 后 VL work p95 `12.95 → 38.27`（×2.95），GR `5.50 → 30.51`（×5.55），两条断言继续红，进程退出码非零 → **门禁仍然可证伪**，不存在恒绿或阈值被放宽。

---

## 4. D2-2｜公共组件性能与正确性

### 4.1 A-B 对照（D2-2.1）

同环境、同二进制族、`--slowframe-ms=0`，每组件 1000 帧，**每轮与合并分布全部列出**。工作树构建轮（`r4-d2-round1..3`，EXE `83EB899A…`）：

| 轮次 | VL total p95 | VL work p95 | GR total p95 | GR work p95 |
|---|---|---|---|---|
| round1 | 34.89 | 12.96 | 33.39 | 5.79 |
| round2 | 62.13 | 12.66 | 61.12 | 6.05 |
| round3 | 32.87 | 13.07 | 33.08 | 6.10 |
| 干净构建 normal2 | 33.07 | 12.93 | 32.79 | 5.64 |
| 干净构建 normal3 | 62.19 | 12.97 | 60.37 | 6.54 |
| 干净构建 normal1 | 63.58 | 12.95 | 35.55 | 5.50 |

**VirtualList（E1–E7）**：work p95 在 6 轮中为 `12.66 / 12.93 / 12.95 / 12.96 / 12.97 / 13.07`，极差 0.41 ms。改前有效基线（`baseline-quantum`，同 32 Hz 环境）为 `13.1321`。→ **约 −0.2 ms（−1.5%）的小幅但可重复改善**，方向与机理一致（每帧 7 次 ARGB→COLORREF 换算与每行 7 个 managed 字段拷贝离开热路径）。

**DataGrid（本轮批处理）**：work p95 在 6 轮中为 `5.50 / 5.64 / 5.79 / 6.05 / 6.10 / 6.54`，均值 5.94；改前基线为 `5.5897`。**如实结论：批处理未产生可测改善，落在这条组件本身的轮间噪声带内**（未改动的 DataGrid 在历轮同样介于 5.50–6.62 ms）。

### 4.2 DataGrid 画像结论与"未改"的部分（309 B3 / D2-2.3）

按五段画像，DataGrid 的 paint 段 p95 约 5.4 ms，其构成是**每单元格 `DrawString`**（可见行数 × 列数 ≈ 20×3 = 60 次/帧），这是不可批次的真实文本绘制。据此：

**已改（输出可证明等价）**：
1. 表头列分隔线：逐列 `DrawLine` → 收进一条 `TGPGraphicsPath`，循环后一次 `DrawPath`。同一支笔、同一颜色、互不相交。
2. 行内未存三角标记：逐格 `FillPolygon` → `AddPolygon` 收进同一条路径，行末一次 `FillPath` 后 `Reset`。`FillPath` 对互不相交子路径逐个填充，与逐格 `FillPolygon` 等价。

**画像后决定不改（如实说明理由）**：
- `TGPGraphics.Create(Canvas.Handle)` 每帧新建：缓存该对象要跨帧持有 HDC，而 VCL 每帧给出的 `Canvas.Handle` 不同；在无法做像素级读回验证的前提下缓存它会引入"画到过期 DC"的正确性风险。工单明令"不为追数字降低视觉质量"，故不改。
- 整面 `FillRectangle` + `DrawRectangle`：两者分别承担背景与边框，行区不覆盖整面，均不可去。
- 全局 `SmoothingModeAntiAlias`：改动会改变全部矩形/文本边缘的视觉输出，同上不改。
- 逐行底边框 `DrawLine`：若批到行循环外会改变 z 序（边框将由"被下一行背景覆盖一半"变为"完整可见"），属视觉变化，不改。

### 4.3 正确性不变量（D2-2.4）

受影响组件回归从**同一提交构建**运行，全部 PASS：`P2-03-05`（空态结构化标题）、`P2-03-07a/b`（真实可见窗口、未抢前台、每帧真绘制并跨呈现边界）、`P2-03-08`（WS 增长 ≤2.0 MB）、`P3-11-01a/02a/02b/03a/03b/04/05`、`P3-11-06a/b`、`P4-12-03/04/05*/06*/07/10/11`、`P4-12-12..15`（Gallery 集成与干净拆除）。

VirtualList 侧不变量保持：`inherited;`、`DC := Canvas.Handle;`、`EnsureGdiResources;`、整面 `Rectangle`、空态分支 `Exit;`、`if VisCount = 0 then Exit;`、Phase 1 固定 `VisRows: array[0..63]`、`finally` 三段 `SelectObject` 复原配平。DataGrid 侧保持空态 `Exit` 与 `TGPGraphics` 生命周期异常安全（`finally` 中 `MarkPath.Free; SepPath.Free; Graphics.Free;`）。

### 4.4 编码门禁机器差分（309 B4 / D2-2.5）

| 门禁 | 命令 | 退出码 | 结果 |
|---|---|---|---|
| 编码 | `node 09_工程脚本/encoding-gate/check_pas_encoding.js` | **1** | 违规 **13 项，全部存量**：`ci-logs/MC-THREE-LINE-…/snapshots/axis/…` ×3、`ci-logs/WO-20261018-HB-JUDGE-001/review-…/snapshot/Core/…` ×2、`Features/DeepBase.Inference.Runtime.pas`、`Features/DeepBase.Inference.Session.pas`、`Features/DeepBase.Speech.TTS.StepFun.pas`、`scratch/diag_paint.pas`、`scratch/test_batch.pas`、`scratch/test_breakdown.pas`、`scratch/test_charset.pas`、`VCL/DeepBase.VCL.LLMSettingsFrame.pas`，均为 `G3 缺UTF-8 BOM` |
| 乱码 | `node 09_工程脚本/mojibake-gate/check_mojibake.js`（git 已在 PATH） | **0** | 通过 |

**机器差分**：本轮三个文件（`VirtualList.pas`、`Grid.pas`、`HB.UIShellProbe.dpr`）**均不在 13 项违规清单内**；提交内容在干净树中 BOM `efbbbf`、CRLF、lone-LF = 0（§1.3 表）。→ **本轮改动不新增红**。

> 注：乱码门禁上轮因 `git` 不在 PATH 而 fail-closed（exit 2）。`D:\Programs\MinGit\cmd\git.exe` 确实存在，加入 PATH 后重跑 exit=0，该"环境导致"理由本轮不再成立，此处更正。

---

## 5. D2-3 末项｜`P5-R1-F` 修正与真实执行（309 B4 / D2-3 末段）

上轮探针中**不存在** `P5-R1-F`；主控指出的缺陷形态（创建 1000次但从不显示、零绘制、均值冒名 p95）在本轮被完整修正并落入 232 必需检查集：

- 每轮次真实 `ShowWindow(SW_SHOWNOACTIVATE)` 显示窗口，`UpdateWindow` 同步触发真实 `WM_PAINT`；
- 绘制次数由窗口过程内部 `TPaintCountingForm.WMPaint` 自计，不用秒表推断；
- 保留全部 1000 个逐例样本，报告的 p95 由**同一批样本**在现场重算，均值同时打印以便对照。

四轮结果（正常轮 1/2/3 + 变异轮，全部 PASS）：

| 轮次 | 样本数 | 可见窗口 | 实际绘制 | p50 | **p95** | p99 | max | mean |
|---|---|---|---|---|---|---|---|---|
| 正常轮 1 | 1000 | 1000 | 1000 | 13.5240 | **24.6233** | 31.1110 | 39.2918 | 14.8471 |
| 正常轮 2 | 1000 | 1000 | 1000 | 13.5511 | **26.7406** | — | — | — |
| 正常轮 3 | 1000 | 1000 | 1000 | 18.8345 | **27.4009** | — | — | — |
| 变异轮 | 1000 | 1000 | 1000 | 13.2823 | **25.5956** | 40.7727 | 75.0603 | 15.6133 |

三项断言：`P5-R1-Fa`（1000 样本 + 报告的 p95 确是这些样本的 p95）、`P5-R1-Fb`（每轮次真显示且真绘制）、`P5-R1-Fc`（create-show-paint-destroy p95 ≤50 ms，**探针自设的健全性上界，不是 16.7 ms 产品契约**，已在断言描述中显式标注）。

---

## 6. 逐条对应 309 复审意见

### B1｜D 与 H 的硬验收仍失败 — **成立，未关闭**

正常轮 `32.87–62.19 / 32.79–60.37 ms`、`236 项中 3 红 / EXIT=3`。原契约 `≤16.7 ms` 与 `232/0/EXIT0` 均未达成。`work p95` 远低于 16.7 ms 只作分段读数，**不替代端到端验收**。32 Hz 呈现量子（31.25 ms，双路径交叉印证）解释红项，但**只证明本会话不是合格验收环境**，不把红项改签为通过。`effective_hz=0.0064` 的错误表述已删除，改为按 `QPF` 换算并与 `VREFRESH` 交叉验证。

### B2｜没有精确提交和同源交付 — **已修正**

- 精确提交 `9f7b718`，仅三文件，无 push，无他线文件夹带（§1.1–1.3）。
- 探针由**该提交的干净 archive** 构建（非脏工作树），1153 个源码单元 + 编译器 + `-U` 实参 + EXE 全哈希冻结（§1.3）。
- 运行记录含 commit/tree、cwd、命令、PID、RunId、起止时间、退出码（§3.1）。
- 证据改落 `ci-logs/.../r4-d2-*` 并提交 manifest；`evidence/r4-20261024/` 降为历史索引。
- **标准流声明已据实更正为单一 `probe.log`**（§1.4）。

### B3｜"公共组件结构性修复"尚未成立 — **部分修正，如实定论**

- VL：6 轮 work p95 极差 0.41 ms、稳定低于改前基线约 0.2 ms，属**可重复的小幅改善**，不再是无证据宣称。
- **managed record 赋值的成本结论已按 309 要求降级**：不宣称"消除七次字段复制成本"。`RowSlot := Item` 对含字符串与动态数组的 record 仍由编译器执行引用计数，本报告未对其做分配/引用计数级微基准，故该项记为 **not_verified**（§8）。
- DataGrid：批处理落地但**无可测改善**（§4.1）；`TGPGraphics` 生命周期、全局抗锯齿、逐列线、逐格路径**画像后决定不改**，理由与视觉风险写明（§4.2）。paint p95 未改善这一事实如实上报，不用"结构性优化已生效"措辞。
- `BeginReplaceItems/EndReplaceItems` 零调用方、无契约、无回归 → 已**隔离出本单提交**（§1.2）。

### B4｜F 与其他必需项未完成 — **部分修正**

- `P5-R1-F`：已从不存在修正为真实执行，1000 样本 + 真显示 + 真绘制 + p95 口径一致（§5）。
- 高对比切换后 HB 真实控件令牌重取/重绘/像素读回：**未做**（§8）。`evidence/r4-20261024/dpi-theme/` 在 2026-10-25T18:30 核查为**空**。
- 真实混合 DPI、跨屏移动与恢复：`monitors=1`、`dpi=96` → **BLOCKED**（§8）。
- 编码门禁：已提供机器差分，本轮三文件 0 新增红（§4.4）。

---

## 7. 未验 / 外部阻断清单（D2-5 口径）

| # | 事项 | 状态 | 依据 |
|---|---|---|---|
| 1 | QUALIFIED_ACCEPTANCE 下的正常轮与 232/0/EXIT0 | **外部阻断** | 本机唯一活动监视器为远程显示适配器 32 Hz；`query session` 显示 `rdp-tcp#45 fuyi.it ID 1 Active`、`console ID 2 Conn`，无法从 RDP 内接管本地 60 Hz 控制台。无第二块屏幕、无等效正式桌面 |
| 2 | `+25 ms` 变异轮在 QUALIFIED_ACCEPTANCE 下转红 | **外部阻断** | 同 #1；UNQUALIFIED 轮已转红（§3.3） |
| 3 | 高对比切换后 HB 真实控件闭环 | **未做** | `dpi-theme/` 为空；需系统级高对比切换 + 进程外读回 |
| 4 | 混合 DPI / 跨屏往返与状态恢复 | **BLOCKED** | `monitors=1`、`dpi=96` |
| 5 | `RowSlot := Item` 的分配/引用计数成本结论 | **not_verified** | 未做微基准；不宣称 |
| 6 | DataGrid `TGPGraphics` 复用 / 全局抗锯齿调整 | **not_verified（有意不改）** | 无像素级读回验证，视觉回归风险 > 收益（§4.2） |
| 7 | 40 项存量红 / 300 s 全量超时 | **不属本单** | 只引主控总表，不冒充全库绿 |

按 D2-4.3：软件项未全部完成（#3 未做）且物理环境缺失（#1/#2/#4），本报告**不提交 Human Gate 请求**，由主控决定是否发起。

---

## 8. 交付物与路径

| 类别 | 绝对路径 |
|---|---|
| 请求审核报告（本文件） | `D:\_Progs\02Business\DeepBase\CodeReview\20261025-HB-UISHELL-R4-D2-开发乙-请求审核报告.md` |
| 源码提交 | `9f7b718300b34edd03b7d6e18f28d0f2b88e89f9`（未 push） |
| 源码清单 | `D:\_Progs\02Business\DeepBase\ci-logs\WO-20261019-HB-UISHELL-001\r4-d2-clean\source-manifest.json` |
| 编译日志 | `D:\_Progs\02Business\DeepBase\ci-logs\WO-20261019-HB-UISHELL-001\r4-d2-clean\compile-clean.log` |
| 探针 EXE | `D:\_Progs\02Business\DeepBase\ci-logs\WO-20261019-HB-UISHELL-001\r4-d2-clean\HB.UIShellProbe.exe` |
| 正式轮证据 | `D:\_Progs\02Business\DeepBase\ci-logs\WO-20261019-HB-UISHELL-001\r4-d2-official-normal{,2,3}\` 与 `r4-d2-official-mutation\` |
| A-B 轮证据 | `D:\_Progs\02Business\DeepBase\ci-logs\WO-20261019-HB-UISHELL-001\r4-d2-round1..3\` |
| 历史诊断索引 | `D:\_Progs\02Business\DeepBase\evidence\r4-20261024\`（非终验载体） |

**未提交**：`VCL/DeepBase.VCL.HB.VirtualList.pas` 工作区中隔离出的 `BeginReplaceItems/EndReplaceItems`（§1.2）；本仓他线未提交改动（`AGENTS.md`、`Core/DeepBase.AutoFix.*`、`Features/*`、`VCL/DeepBase.VCL.DeepShell.*`、`VCL/DeepBase.VCL.LLMSettingsFrame.pas` 等）**不属本单，未提交、不背书**。

---

## 9. 自审

- 是否夹带他线改动：否。提交仅三文件；`BeginReplaceItems` 已隔离并说明归属。
- 是否引入无复用价值 helper：否。`TPaintCountingForm` 服务于"绘制次数必须来自窗口过程本身"这一取证需求；`SepPath/MarkPath` 是局部批次对象。
- 是否调阈值/滤样本/减负载/移计时边界：否。16.7 ms 未动，1000 帧未过滤，预热 60 帧不变，五段相加仍等于原 `product_work_ms`。
- 是否用环境结论冒充产品结论：否。`ENVIRONMENT_UNQUALIFIED` 轮不计产品 PASS；环境门独立 FAIL + BLOCKED。
- 注释是否只写 why：是。

---

## 10. 结束时间

**结束时间：2026-10-25T18:39:30+08:00（Asia/Shanghai）**

（本行时间戳在本报告定稿时由开发乙取自本机时钟；其后未再改动任何证据文件。）
