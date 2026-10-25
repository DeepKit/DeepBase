# HB UISHELL R4-D3 — 开发乙 请求审核报告（门禁失效安全与软件闭环）

| 项 | 值 |
|---|---|
| 工单 | `WO-20261025-HB-开发乙-UISHELL-R4-D3门禁失效安全与软件闭环执行单.md`（`ISSUED / OPEN / 原 R4 续办`） |
| 依据 | `311-HB-UISHELL-R4-D2主控复审与D3续办裁定-20261025.md`（裁定 `REQUEST_CHANGES_R4-D3 / OPEN`） |
| 被审上轮报告 | `CodeReview/20261025-HB-UISHELL-R4-D2-开发乙-请求审核报告.md` |
| 唯一产品契约 | UISHELL 总工单 §17.3：目标验收环境下 VirtualList、DataGrid 正常轮各 1000 帧 `input→presented p95 ≤16.7 ms` |
| 执行人 | DeepBase 开发乙 |
| 工单状态 | **REQUEST_REVIEW / OPEN**（本机非合格验收环境，正常轮不得据此 CLOSE） |
| 最终源码提交 | `50146bc63a187df531fb7a466fc753b154be3e0e`（tree `8c6a7062615c790db01500257a2010c8349ca625`），**未 push** |
| 探针 EXE | `ci-logs/WO-20261019-HB-UISHELL-001/r4-d3-clean/HB.UIShellProbe.exe`，SHA256 `D8A9BE8C50FD74A796433A6759FE4D89BB80A0C92487D6828A0249AA6D7D752B`，由上述提交的干净 archive 构建 |
| 高对比审计 EXE | `ci-logs/WO-20261019-HB-UISHELL-001/r4-d3-clean-hc/UIShell.R4DpiThemeAudit.exe`，SHA256 `28E698845F07D404C578F13FB9F745B84BE91551B1458ECB01C78AC27B772EEC`，同一提交 |
| A/B 改前 EXE | `ci-logs/WO-20261019-HB-UISHELL-001/r4-d3-ab-before-build/HB.UIShellProbe.exe`，SHA256 `62BCE87C22A540A0AFBFE1B08CADED512AE975B450744CB75C7F386140701082`，父提交 `85c048d2` 的干净 archive |

> 本报告所有数字均从提交内的收据（receipt.json / exit.txt / manifest.json）、构建清单（build-manifest.json）与探针日志机读或由独立工具从 CSV 复算得到，没有手抄项。外部检索通道不可用，只引用本机实测。

---

## 0. 结论速览

| 项 | 结论 |
|---|---|
| **D3-0** 精确提交与不可变证据 | **已完成**：三个干净 archive 构建各持单一 manifest；16 个轮次各有独立 receipt/exit/manifest；证据已全部提交（含 311 点名的 `r4-d2-*`） |
| **D3-1** 环境资格门失效安全 | **已完成**：读数绑定实测窗口 HWND；判定为纯函数；未知/失败/矛盾一律不合格；产品 verdict 依赖资格；7 个端到端故障注入 + 15 例纯函数反例矩阵全部按预期转红 |
| **D3-2** P5 独立可复算 | **已完成**：1000 条逐例 CSV 落盘；每实例至少一次真实 WM_PAINT 成为断言；独立工具复算 14 轮全 PASS；5 种篡改全部非零 |
| **D3-3.1** 高对比软件闭环 | **已完成**：19/19 PASS，令牌/颜色/重绘/像素读回齐备，try/finally 恢复 + 独立进程确认 |
| **D3-3.2/3.3** 性能 A/B 因果证据 | **已做且结论为负**：同提交族/同环境/同负载 3+3 轮，两组件均无可归因收益 → 不宣称已优化（D2 的 VL −1.5% 宣称本报告不予维持） |
| **D3-4** 合格环境终验 | **外部阻断**：本机为远程会话 32 Hz，正常轮按设计转红；变异轮诊断值确认 +25 ms 生效；混合 DPI BLOCKED |
| 311 B1–B6 | 逐条对应见 §6 |

---

## 1. D3-0｜精确提交与不可变证据（311 B3）

### 1.1 提交身份

本单源码改动分布在两个提交（另有两个证据提交与若干工具提交，见 §9）：

| 提交 | 内容 |
|---|---|
| `54c542f` | `Tests/Probes/HB-UIShellProbe/HB.UIShellProbe.dpr`、`UIShell.R4DpiThemeAudit.dpr`（D3-1 环境门 + D3-2 P5 + D3-3.1 高对比闭环） |
| `50146bc` | 同一探针的 `efMonitor` 故障注入保真度修正（12 行）——**最终源码提交** |

> 另一工作线的 `2ab16ea`/`7b068f0`（THbVirtualList 批量替换）在本单证据构建之后、证据提交之前落库；它们**不属于本单证据**：每个轮次的收据都绑定 `50146bc` 与该提交的 EXE 哈希，复现时按收据中的提交取树即可。

### 1.2 干净 archive 构建与单一 manifest（D3-0.1）

三个构建全部 `git archive <commit>` 解包后用 `dcc64.exe -B --codepage:65001 -U<82 目录 / 5841 字符> -E<out> -NU<out>/dcu <dpr>` 编译，**均未使用工作树**：

| 构建目录 | 提交 | 源码单元 | dcc 退出码 | 编译起止 | EXE SHA-256 |
|---|---|---|---|---|---|
| `r4-d3-clean` | `50146bc6` | 1153 | **0** | 23:55:24 → 23:55:28 | `D8A9BE8C…D7D752B` |
| `r4-d3-clean-hc` | `50146bc6` | 1153 | **0** | 00:17:30 → 00:17:34 | `28E69884…B772EEC` |
| `r4-d3-ab-before-build` | `85c048d2` | 1153 | **0** | 22:57:23 → 22:57:27 | `62BCE87C…40701082` |

每个构建目录内的 `build-manifest.json` 绑定：commit/tree、**全部 1153 个源码单元的路径+字节+SHA-256**（`source-manifest.json`）、编译器路径与 SHA-256（`7B46B599…`）、完整 `dcc_argv` 与命令行、cwd、编译起止与退出码、`ulist.txt` 及其哈希、EXE 路径/字节/SHA-256。

> 与 D2 的差异如实披露：D2 用 `dcc32`（Win32），本单按本机唯一真实编译器用 `dcc64`（Win64，见环境事实）。因此 D3 的绝对性能数字与 D2 不可直接比较；A/B 对照在 D3 内部同一编译器下完成。

### 1.3 每轮独立收据（D3-0.2）

每个轮次目录（如 `r4-d3-official-normal1/normal1-20261025-235538-4d0c17e8/`）内都有：

- `receipt.json`：commit/tree、构建清单哈希、编译器、`dcc_argv`、**完整 argv 与命令行**、cwd、scenario、slow_frame_ms、**PID**、RunId、起止时间、超时、**真实退出码**、探针日志机读的 TOTAL/FAIL/RESULT、工具自身哈希；
- `exit.txt`：裸退出码；
- `manifest.json`：该轮产出的**逐文件 SHA-256 与字节数**（含 probe.log、probe.stdout.log、全部 CSV/JSON、receipt.json、exit.txt）。

PID 与退出码全部来自操作系统（`Popen.returncode`），没有任何补写。

### 1.4 证据已提交，不再未跟踪（D3-0.3）

| 提交 | 内容 |
|---|---|
| `a25f573` | 首代证据封存（含 311 B3 点名的全部 `r4-d2-*` 目录与 D2 EXE） |
| `efaf6b5` | 最终代证据（构建自 `50146bc`）：`r4-d3-clean`、12 个探针轮、`r4-d3-recalc`、`r4-d3-gate-verify`、`r4-d3-p5-tamper`；首代目录按原因改名 `*-gen1-33831a6` |
| `8e3f074` | 高对比闭环最终代（`r4-d3-clean-hc` + `r4-d3-hc`） |

`git status --porcelain` 中已无本单证据的未跟踪项（`ci-logs/...` 下其余未跟踪目录属其他会话的历史轮次，不在本单范围，未扫入）。

### 1.5 必须如实披露的 5 件证据卫生事件

1. **首两轮因 run_id 过长失效**：runner 最初生成含 38 字符 GUID 的 run_id，使 US-05 状态文件路径越过 Windows MAX_PATH(260)，原子写失败、该轮 9 红。已改短 run_id，两轮保留为 `r4-d3-official-normal{1,2}-INVALID-runid-over-maxpath`。
2. **变异轮因证据路径深度失效**：探针原子写临时文件 = 目标路径 + 38 字符 GUID + `.tmp`；scratch 放在证据树内时变异轮该路径 264 > 260。已把 scratch 根移出证据树（`.tmp/r4d3/scratch/<label>`），变异轮保留为 `r4-d3-official-mutation-INVALID-maxpath-tempfile`。
3. **三轮正常轮被取代**：上述修正后为统一构建身份全量重跑，首轮三轮保留为 `r4-d3-official-normal{1,2,3}-SUPERSEDED-scratch-in-evidence`。
4. **`efMonitor` 注入保真度修正引发全量重跑**：原注入只翻 ok 标志，已完成的自然读数仍留在记录里，资格门原因出现"display mode read failed"与"display mode 32 Hz < 60"并存的自相矛盾表述。修正后（`50146bc`）监视器未知时模式/DC/DPI/边界一并置未知，并按同一构建身份重跑全部 12 个探针轮；首代改名 `*-gen1-33831a6`。
5. **`core.longpaths=true`**：为提交含超长路径的首代失效轮证据，启用了 git 的 Windows 长路径支持（本地 `.git/config`，非跟踪文件）。这是本单对仓库配置的唯一改动。

---

## 2. D3-1｜环境资格门失效安全（311 B2）

### 2.1 实测原始数据与资格判定（最终代 normal1，PID 50508）

```
[OBSERVE] P0-ENV-10 - SM_REMOTESESSION=1（远程会话）
[OBSERVE] P0-ENV-11 - SM_CMONITORS=1（多屏本身不再是不合格条件）
[OBSERVE] P0-ENV-12 - 实测窗口监视器: ok=True device=\.\DISPLAY145 bounds=0,0,2560,1707 primary=True
[OBSERVE] P0-ENV-13 - 目标监视器显示模式=2560x1707 x 32bpp @ 32 Hz（VREFRESH），EnumDisplaySettings=32 Hz，监视器 DC ok=True
[OBSERVE] P0-ENV-14 - DWM ok=True cRefresh=2 qpcRefreshPeriod=312500 QPF ok=True QPF=10000000 => 换算刷新周期 31.2500 ms
[OBSERVE] P0-ENV-15 - 窗口 DPI=96
[OBSERVE] P0-ENV-16 - 实测帧量子=31313 us（31.3130 ms；DwmFlush 零负载中位数）
[FAIL]    P0-ENV-01 - 资格判定 ENVIRONMENT_UNQUALIFIED；
           reasons=[remote session (SM_REMOTESESSION=1); display mode 32 Hz < 60;
                    derived refresh period 31.2500 ms > 16.7; measured frame quantum 31.3130 ms > 16.7; ]
[BLOCKED] P0-ENV-02 - 环境门未闭合，产品性能断言不由本轮关闭
```

**判定：ENVIRONMENT_UNQUALIFIED**（远程 + 32 Hz + 刷新周期与实测量子均远大于 16.7 ms）。

### 2.2 失效安全性质（写入源码，机器可查）

1. **HWND 绑定**：`MonitorFromWindow(实测窗口) → GetMonitorInfo → 该监视器设备 → CreateDC(该设备)`，显示模式/DWM/QPF/DPI/帧量子全部读自该显示路径，取代 D2 的第一屏/screen DC。
2. **纯函数判定**：`JudgeEnvironmentRecord(TEnvRecord)` 只依赖一条记录；`ModeHz=0`、`RefreshPeriodMs=0`、`QuantumUs<=0`、`QpcRefreshPeriod=0`、`Qpf=0` 都是显式未知态，**一律不合格**，不再被当作可忽略值。
3. **多屏不再失败**：失败条件只针对测量窗口所在目标屏（`P0-ENV-11` 降为 informational）。
4. **产品 verdict 依赖资格**：`EmitProductPerformanceVerdict` 在 UNQUALIFIED 轮只发 `[BLOCKED]`，实测数值仅作诊断，**绝不可能产生产品 PASS**。
5. **实测窗口复核**：每次产品测量后以该测量窗口的 HWND 重读并复判（`P0-ENV-03`），资格与实测显示路径矛盾即降级转红。

### 2.3 反例清单与断言结果（最终代，全部机器校验通过）

| 反例 | 轮次目录 / RunId | PID | 退出码 | TOTAL/FAIL | 资格门记录到的注入原因 | 产品 PASS |
|---|---|---|---|---|---|---|
| DWM 失败 | `r4-d3-fault-dwm/fault-dwm-20261026-000235-251dc360` | 9584 | **1** | 235/1 | `DwmGetCompositionTimingInfo failed` | 无 |
| QPF 失败 | `r4-d3-fault-qpf/fault-qpf-20261026-000408-fdbae08b` | 58884 | **1** | 235/1 | `QueryPerformanceFrequency failed or returned 0` | 无 |
| ModeHz=0 | `r4-d3-fault-modehz/fault-modehz-20261026-000549-882d4984` | 63524 | **1** | 235/1 | `display refresh rate unknown (no source reported one; 0 is not an ignorable value)` | 无 |
| 监视器读取失败 | `r4-d3-fault-monitor/fault-monitor-20261026-000716-19edff19` | 24828 | **1** | 235/1 | `measurement-window monitor read failed; target-monitor display DC creation failed; display mode read failed; display refresh rate unknown` | 无 |
| 帧量子测量失败 | `r4-d3-fault-quantum-fail/fault-qfail-20261026-000850-051ca023` | 43864 | **1** | 235/1 | `measured frame quantum unknown` | 无 |
| 帧量子不符 | `r4-d3-fault-quantum-mismatch/fault-qmis-20261026-001025-2d5750f9` | 11432 | **1** | 235/1 | `measured frame quantum 93.7500 ms disagrees with derived refresh period 31.2500 ms` | 无 |
| 远程环境 | `r4-d3-fault-remote/fault-remote-20261026-001209-701c9e6a` | 46316 | **1** | 235/1 | `remote session`（本机天然即远程，注入值与之重合，已如实记录） | 无 |
| 纯函数矩阵 | `r4-d3-env-gate-selftest/selftest-20261026-001339-13df419b` | 53252 | **0** | **16/0 PASS** | 15 例合成记录：13 例故障模式全部转红 + 2 例正对照（健康 60 Hz 记录、多屏但目标屏健康）保持绿 | — |

`r4-d3-gate-verify/` 内 14 个 `gate-verify-*.txt` 是机器校验输出：每轮断言「资格门红 + 原因含预期针点 + 无产品 PASS + 收据退出码与日志 FAIL 数一致」，14/14 通过。A/B 基线三轮跑的是 D3 之前探针（无环境门），校验器按 `legacy` 场景显式标注"资格门断言不适用"，只校验无产品 PASS 与退出码一致性。

---

## 3. D3-2｜P5 独立可复算（311 B4）

### 3.1 逐例样本落盘

每轮导出 `p5_form_lifecycle.csv`（1001 行 = 表头 + 1000 实例）与 `p5_form_lifecycle.json`：

```
instance_index,visible,paint_count,start_ms,end_ms,total_ms
1,True,1,0.0000,12.1406,12.1406
2,True,1,12.1411,26.5433,14.4022
…
```

起止与总耗时改用**同一个 section 时钟**（`TStopwatch`），`total = end - start` 严格自洽；JSON 摘要含 iterations/samples/visible_count/paints_total/paints_min_per_instance 与 p50/p95/p99/max/mean。

### 3.2 断言收紧（每个实例都必须真实绘制）

| 断言 | 内容 | 结果（normal1） |
|---|---|---|
| `P5-R1-Fa` | 1000 样本且报告 p95 确是这些样本的 p95 | PASS（p50=12.4397 p95=23.6944 p99=29.8078 max=35.6626 mean=13.8055） |
| `P5-R1-Fb` | **每实例**至少一次真实 WM_PAINT（`min_paints_per_instance>=1`，不再看总数） | PASS（iterations=1000 visible=1000 paints=1000 min=1） |
| `P5-R1-Fd` | 导出的 CSV 回读行数 = 实例数 + 1 | PASS（csv_lines=1001） |
| `P5-R1-Fc` | create-show-paint-destroy p95 ≤ 50 ms（探针自设健全性上界，非产品契约） | PASS |

### 3.3 独立复算与对账

`r4d3_recalc.py` 从 CSV 重算样本数/p50/p95/p99/max/mean，并与探针 JSON 的 `*_unfiltered` 原始数组**逐条**对账（容差 5e-5，CSV 为 4 位小数）再与摘要统计对账（1e-3）。**14 个轮次全部 PASS**（`r4-d3-recalc/recalc-*.txt`）。

### 3.4 篡改反例（`r4-d3-p5-tamper/`，源轮 normal1）

| 用例 | 复算退出码 | 检出的失败数 |
|---|---|---|
| control-untouched（未篡改对照） | **0** | 0 |
| tamper-delete-row（删一行） | **1** | 505 |
| tamper-change-value（改一个 total 值） | **1** | 2 |
| tamper-duplicate-row（重复一行，样本数错） | **1** | 9 |
| tamper-paint-count-zero（某实例绘制计数置 0） | **1** | 2 |
| tamper-break-span（只改 end_ms 破坏起止差） | **1** | 1 |

样本数错、删行、改值均使门禁非零；未篡改对照保持 0。

---

## 4. D3-3｜可在本机完成的软件闭环（311 B5、B6）

### 4.1 高对比软件闭环（`r4-d3-hc/hc-20261026-001743-f03f19b7`，PID 35144，退出码 **0**，TOTAL=19 FAIL=0）

实测读数（探针 stdout，`probe.stdout.log`）：

```
原始系统高对比: Active=False, Flags=$0      （深拷贝基线，F-HC-01-SAVED）
SPI_SETHIGHCONTRAST 切换到 ON 并经 SPI_GETHIGHCONTRAST 复核: flags=$1   （F-HC-02-TOGGLE）
切换前 theme=huanjin-gold tokenRevision=20
        surface=#FFFDF8 surfaceAlt=#FFF6E6 sunken=#F5EFE6 ink=#292524 inkMuted=#766F64 focusRing=#92400E
切换后 theme=huanjin-gold tokenRevision=20（同一组令牌）
        Ink vs Surface 14.92:1、FocusRing vs Surface 6.97:1   （F-HC-03-TEXT / F-HC-04-BORDER PASS）
WM_PAINT delivered by the switch itself: 0
WM_PAINT after the driven repaint: list=1 grid=1 (driven=2)   （F-HC-06-REPAINT PASS）
virtuallist 像素: samples=42435 distinct=101 dominant=#FFF6E6(x28365) 最佳对比=#000000 19.58:1
                 [surface=True surfaceAlt=True sunken=True ink=True]   （F-HC-07-PIXELS-VL / F-HC-08-CONTRAST-VL PASS）
datagrid    像素: samples=44075 distinct=232 dominant=#F5EFE6(x16707) 最佳对比=#000000 18.37:1
                 [surface=True surfaceAlt=True sunken=True ink=True]   （F-HC-07-PIXELS-GR / F-HC-08-CONTRAST-GR PASS）
frost-contrast 应用后 tokenRevision=21（20→21），surface=#FFFFFF sunken=#E2E8F0 ink=#000000
        VL 主色 #F8FAFC 20.07:1、GR 主色 #E2E8F0 17.03:1     （F-HC-09-REVISION / F-HC-10-PIXELS-* PASS）
恢复: HB 主题回到 huanjin-gold，系统 flags=$0 active=False   （F-HC-05-RESTORE-EXACT PASS）
```

**独立进程确认恢复**（`hc-restore-independent.json`，由 `r4d3_check_hc_restore.py` 在审计进程退出后另起进程查询）：`live_highcontrast_on=false`、`recorded_original_highcontrast_on=false`、`operational_state_restored=true`、`full_flag_word_matches_original=true`、`verdict=RESTORED`，该子进程退出码 **0**。

**必须记录的产品发现（未实现，不属本单范围）**：HB 主题引擎**不随系统高对比切换而自适应**——切换前后 `tokenRevision` 与全套令牌颜色完全不变，且系统广播 itself 交付 0 次 WM_PAINT（HB 单元无 WM_SETTINGCHANGE 监听，已全仓检索证实）。本闭环因此驱动一次真实重绘后做像素读回；是否让 HB 在系统高对比下自动切到 `frost-contrast` 属产品行为变更，需主控/老板裁定，本报告不擅自实现。

### 4.2 性能 A/B 因果证据（D3-3.2，结论为负）

同提交族（`85c048d2` 改前 vs `50146bc6` 改后）、同环境（同一远程 32 Hz 桌面、同一时段）、同负载（`--slowframe-ms=0`、1000 帧、预热 60 帧）、改前/改后各三轮，工作段（product work span，即五段相加、与 D2 的 `product_work_ms` 同口径）统计：

| 组件 | 改前 work p95（3 轮） | 改后 work p95（3 轮） | 均值差 | 中位数 p50 均值 |
|---|---|---|---|---|
| VirtualList | 11.6897 / 12.4435 / 11.2751（mean 11.8028） | 12.1397 / 11.8967 / 11.5597（mean 11.8654） | **+0.0626 ms（+0.53%）** | 5.74 → 5.88（+2.5%） |
| DataGrid | 5.4854 / 7.6243 / 4.8066（mean 5.9721） | 5.2872 / 4.8705 / 5.3581（mean 5.1719） | −0.8002 ms（−13.40%） | 2.50 → 2.59（+3.4%） |

**如实定论**：
- VirtualList E1–E7：**无可归因收益**。p95 均值不降反升 0.53%，中位数升 2.5%，全部落在轮间噪声带内。D2 报告的"−1.5% 可重复改善"在本同构 A/B 下**不复现**，本报告不予维持。
- DataGrid 批处理：**无可归因收益**。−13.4% 的均值差由改前第 2 轮的单轮扰动（p95 7.62、max 165.7 ms，同轮 VL max 128.3 ms）拉出；剔除该轮后改前均值 5.146 与改后 5.172 基本重合，且中位数反而升 3.4%。改后各轮 max（10.2–20.4 ms）显著优于改前（26.8–165.7 ms），但在 3+3 轮与该环境噪声下**不能归因于本次改动**。
- 因此：**两组件均不宣称已优化**（D3-3.3）。是否回退 E1–E7 与 DataGrid 批处理，登记为主控裁定项（§7-8）；两处改动的正确性不变量在本轮全部保持（§6-B1 的 232 项中除环境门外全 PASS）。

---

## 5. D3-4｜合格环境终验与 Human Gate

### 5.1 正式轮次真实结果（最终代，全部构建自 `50146bc`）

| 轮次 | RunId | PID | 起 → 止 | 真实退出码 | TOTAL | FAIL | 红项 |
|---|---|---|---|---|---|---|---|
| 正常轮 1 | `normal1-20261025-235538-4d0c17e8` | 50508 | 23:55:38 → 23:57:06 | **1** | 235 | 1 | `P0-ENV-01` |
| 正常轮 2 | `normal2-20261025-235706-7025b1b3` | 36596 | 23:57:06 → 23:58:33 | **1** | 235 | 1 | `P0-ENV-01` |
| 正常轮 3 | `normal3-20261025-235841-267fcd7a` | 51560 | 23:58:41 → 00:00:11 | **1** | 235 | 1 | `P0-ENV-01` |
| 变异轮（+25 ms） | `mutation-20261026-000012-4a43471a` | 41920 | 00:00:12 → 00:02:24 | **1** | 235 | 1 | `P0-ENV-01` |

两条产品性能断言在四轮中均为 `[BLOCKED]`（不是 PASS 也不是 FAIL），诊断值：

| 轮次 | VL input→presented p95 (ms) | GR input→presented p95 (ms) |
|---|---|---|
| 正常 1 / 2 / 3 | 61.1538 / 35.4338 / 61.4830 | 33.9752 / 34.0873 / 61.4475 |
| 变异（+25 ms） | **94.8886** | **63.0794** |

即：同一代码同一断言，注入 +25 ms 后 VL 抬升约 +34～+59 ms、GR 抬升约 +29 ms，**门禁在本环境仍可证伪**（不存在恒绿）；同时因为环境不合格，它只能以 BLOCKED 呈现，绝不冒充产品通过。

### 5.2 未达成项与阻断责任

- **QUALIFIED_ACCEPTANCE 下的正常轮 0 fail / 232/0/EXIT0**：外部阻断。本机唯一活动监视器是远程显示适配器（`\\.\DISPLAY145`，32 Hz，远程会话 `SM_REMOTESESSION=1`，DPI 96，`SM_CMONITORS=1`）。无第二块屏、无本地 60 Hz 控制台。
- **混合 DPI / 跨屏往返**：外部阻断（`SM_CMONITORS=1`、DPI 96、单物理显示器；审计轮 `F-DPI-HW-MONITOR` 如实记录）。
- 按 D3-4.3，本报告**不自行申请 Human Gate**，但按工单提交精确 blocker 包（§2.1 环境原始数据 + §5.2 阻断原因 + §4 已完成的软件项清单），请主控据此向老板申请。

---

## 6. 逐条对应 311 B1–B6

| 311 项 | 结论 | 证据 |
|---|---|---|
| **B1** 正常轮仍红 | **成立且按设计如此**：四轮 `TOTAL=235 FAIL=1 EXIT=1`，唯一红项是环境门；VL/Grid 断言为 BLOCKED。原契约 `≤16.7 ms` 与 `232/0/EXIT0` 仍未达成，原因是环境不合格而非门禁失灵 | §5.1 各轮 `probe.log` / `receipt.json` |
| **B2** 环境门不是失效安全 | **已修正**：HWND 绑定 + 纯函数判定 + 未知/失败/矛盾一律不合格 + 多屏不再失败 + 产品 verdict 依赖资格 + 实测窗口复核；7 个端到端反例 + 15 例纯函数矩阵 | §2；`r4-d3-fault-*`、`r4-d3-env-gate-selftest`、`r4-d3-gate-verify/` |
| **B3** 证据未封存、收据不完整 | **已修正**：单一构建 manifest 绑定编译器/完整命令/-U/cwd/起止/退出码/EXE/全部源单元哈希；每轮独立 receipt/exit/manifest 绑定 PID/RunId/起止/真实退出码/逐文件 SHA-256；证据（含 `r4-d2-*`）已提交 | §1；`r4-d3-clean*/build-manifest.json`、各轮 `receipt.json`/`manifest.json` |
| **B4** P5 不能独立复算 | **已修正**：1000 条逐例 CSV + 摘要 JSON；每实例至少一次真实绘制成为断言；独立工具复算 14 轮全 PASS；5 种篡改全部非零 | §3；`r4-d3-recalc/`、`r4-d3-p5-tamper/` |
| **B5** 仍有本地软件项未做 | **高对比已闭环**（19/19 + 独立进程确认恢复）；混合 DPI 仍为物理环境 BLOCKED；HB 不随系统高对比自适应已作为产品发现登记 | §4.1、§5.2 |
| **B6** 性能改善因果证据不足 | **已按同构 A/B 重做且结论为负**：同提交族/同环境/同负载/3+3 轮；两组件均无可归因收益，不宣称已优化（D2 的 VL −1.5% 不予维持） | §4.2；`r4-d3-recalc/ab-work-span.{json,txt}` |

**正确性不变量**：最终代四轮中除 `P0-ENV-01` 外 234 项全 PASS，含 `P2-03-07a/b`（真实可见窗口、未抢前台、每帧真绘制并跨呈现边界）、`P3-11-06a/b`、`P2-03-08`（WS 增长 ≤2.0 MB）、`P4-12-*`（Gallery 集成与干净拆除）等，即 A/B 的"正确性不回退"在本环境成立。

---

## 7. 未验 / 外部阻断清单

| # | 事项 | 状态 | 依据 |
|---|---|---|---|
| 1 | QUALIFIED_ACCEPTANCE 下正常轮 0 fail / 232/0/EXIT0 | **外部阻断** | 远程会话 + 32 Hz（§2.1） |
| 2 | 变异轮在合格环境下完成绿→红 | **外部阻断** | 同 #1；本环境已证明可证伪（§5.1 诊断值） |
| 3 | 混合 DPI / 跨屏往返与状态恢复 | **外部阻断** | `SM_CMONITORS=1`、DPI 96、单物理显示器 |
| 4 | HB 在系统高对比下自动切换主题 | **未实现（产品决策项）** | §4.1 的产品发现；需主控/老板裁定后另行开工 |
| 5 | E1–E7 / DataGrid 批处理是否回退 | **待主控裁定** | A/B 结论为负（§4.2）；正确性不变量保持，本报告不擅自回退 |
| 6 | `RowSlot := Item` 的分配/引用计数成本结论 | **not_verified** | 未做微基准，不宣称（承 D2 口径） |
| 7 | 40 项存量编码门禁红 / 300 s 全量超时 | **不属本单** | 本轮两文件经机器差分确认 0 新增红（§9-4） |
| 8 | `r4-d2-*` 历史轮次的编译器为 dcc32 | **已披露** | 与 D3 的 dcc64 不同族，绝对数字不可跨代比较（§1.2） |

---

## 8. 交付物与路径（绝对路径）

| 类别 | 绝对路径 |
|---|---|
| 请求审核报告（本文件） | `D:\_Progs\02Business\DeepBase\CodeReview\20261026-HB-UISHELL-R4-D3-开发乙-请求审核报告.md` |
| 最终源码提交 | `50146bc63a187df531fb7a466fc753b154be3e0e`（tree `8c6a7062615c790db01500257a2010c8349ca625`），未 push |
| 探针干净构建 | `D:\_Progs\02Business\DeepBase\ci-logs\WO-20261019-HB-UISHELL-001\r4-d3-clean\`（`build-manifest.json`、`compile-clean.log`、`source-manifest.json`、`ulist.txt`、`HB.UIShellProbe.exe`） |
| 高对比审计干净构建 | `…\r4-d3-clean-hc\`（同上五件，`UIShell.R4DpiThemeAudit.exe`） |
| A/B 改前构建 | `…\r4-d3-ab-before-build\`（父提交 `85c048d2`） |
| 正式轮 ×4 | `…\r4-d3-official-normal1\`、`-normal2\`、`-normal3\`、`-mutation\` |
| 反例 ×8 | `…\r4-d3-fault-dwm\`、`-qpf\`、`-modehz\`、`-monitor\`、`-quantum-fail\`、`-quantum-mismatch\`、`-remote\`、`r4-d3-env-gate-selftest\` |
| A/B 改前 ×3 | `…\r4-d3-ab-before1\`、`-2\`、`-3\` |
| 高对比闭环 | `…\r4-d3-hc\`（含 `hc_state.json`、`hc-restore-independent.json`） |
| 独立复算 | `…\r4-d3-recalc\`（14 个 `recalc-*.txt`、`recalc-summary.json`、`ab-work-span.{json,txt}`） |
| 门禁断言校验 | `…\r4-d3-gate-verify\`（14 个 `gate-verify-*.txt`、`gate-verify-summary.json`） |
| P5 篡改反例 | `…\r4-d3-p5-tamper\`（6 用例 + `tamper-summary.json`） |
| 失效/被取代轮次（留痕） | `…\r4-d3-official-normal{1,2}-INVALID-runid-over-maxpath\`、`r4-d3-official-mutation-INVALID-maxpath-tempfile\`、`r4-d3-official-normal{1,2,3}-SUPERSEDED-scratch-in-evidence\`、`r4-d3-hc-INVALID-checker-bom-crash\` |
| 首代证据（留痕） | `…\r4-d3-clean-gen1-33831a6\`、`r4-d3-clean-hc-gen1-33831a6\`、`r4-d3-{official-normal1..3,mutation,fault-*,env-gate-selftest,hc,recalc,gate-verify,p5-tamper}-gen1-33831a6\` |
| D2 历史证据（本次一并封存） | `…\r4-d2-clean\`、`r4-d2-official-normal{,2,3}\`、`r4-d2-official-mutation\`、`r4-d2-round1..3\`、`r4-d2-smoke\` |
| 工具（已提交） | `Tests\Probes\HB-UIShellProbe\r4d3_build_clean.py`、`r4d3_run_round.py`、`r4d3_recalc.py`、`r4d3_check_hc_restore.py`、`r4d3_verify_gate.py` |

---

## 9. 自审

- **是否夹带他线改动**：否。本单两个源码提交分别只含 `HB.UIShellProbe.dpr`（+ `UIShell.R4DpiThemeAudit.dpr`）与 12 行保真度修正；另一工作线在其间提交的 `THbVirtualList` 批量替换未被本单扫入任何提交。
- **是否伪造/补写**：否。PID、退出码、起止时间全部来自子进程收据；资格判定原因、性能数值来自探针日志与 CSV 复算；未手抄任何数字。
- **是否改阈值/滤样本/降视觉质量**：否。16.7 ms 未动，1000 帧未过滤，预热 60 帧不变，五段相加仍等于原 `product_work_ms`；像素读回用全分辨率采样（每 2 像素），未跳过任何区域。
- **是否用环境结论冒充产品结论**：否。UNQUALIFIED 轮产品断言一律 BLOCKED；环境门独立 FAIL。
- **编码门禁机器差分**：`node 09_工程脚本/encoding-gate/check_pas_encoding.js`（git 在 PATH）退出 1，违规 13 项全部存量（ci-logs 快照、Features、scratch、LLMSettingsFrame），本轮两文件均不在清单；`mojibake-gate` 退出 0（扫描 1046 个 .pas，0 新增）。
- **注释是否只写 why**：是。

---

## 10. 本单提交清单（hash → message 首行）

| hash | message 首行 |
|---|---|
| `54c542f` | `feat(uishell): #R4-D3 环境资格门失效安全与 P5 逐例可复算 — 门禁不得误签、产品 verdict 依赖环境资格` |
| `33831a6` | `test(uishell): #R4-D3 证据链工具 — 干净 archive 构建、轮次收据/manifest、独立复算、独立恢复确认` |
| `86319e9` | `test(uishell): #R4-D3 证据链工具修正 — Windows tar stdin 不可用改 tarfile、长路径解包、证据树不入 -U、收据补探针内部 RunId` |
| `6133d33` | `test(uishell): #R4-D3 工具口径修正 — 复算兼容上一代 4 列 CSV、恢复确认以操作态为判据并全量披露、新增门禁断言校验器` |
| `b835632` | `test(uishell): #R4-D3 校验器补 legacy 场景 — A/B 基线轮跑的是 D3 之前探针，无环境门，资格门断言显式标注不适用而非失败` |
| `1f4cb58` | `test(uishell): #R4-D3 轮次工具 MAX_PATH 与 scratch 根修正 — 短 run-id、scratch 移出证据树` |
| `a25f573` | `evidence(uishell): #R4-D3 封存全部终验证据 — 提交 33831a6 干净构建、三轮正常+一轮变异、7 故障注入+自测、A/B 改前3轮、高对比闭环、P5 篡改反例与独立复算` |
| `50146bc` | `fix(uishell): #R4-D3 监视器读取失败反例保真度 — 注入该故障时模式/DC/DPI/边界一并置未知，避免"读取失败却仍报 32 Hz"的自相矛盾读数` |
| `efaf6b5` | `evidence(uishell): #R4-D3 最终代证据（构建自最终源码提交 50146bc）— 全量重跑 12 探针轮，gen1 证据按原因改名保留` |
| `8e3f074` | `evidence(uishell): #R4-D3 高对比闭环最终代（构建自 50146bc）+ 构建工具长路径清理修正` |

（其中 `2ab16ea`/`7b068f0` 为另一工作线的 THbVirtualList 批量替换提交，非本单。）

---

## 11. 结束时间

**结束时间：2026-10-26T00:20:00+08:00（Asia/Shanghai）**

（本行时间戳在本报告定稿时由开发乙取自本机时钟；其后未再改动任何证据文件。）
