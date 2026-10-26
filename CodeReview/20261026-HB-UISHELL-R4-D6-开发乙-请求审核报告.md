# HB UISHELL R4-D6 — 开发乙 请求审核报告

| 项 | 值 |
|---|---|
| 工单 | `WO-20261026-HB-开发乙-UISHELL-R4-D6静默软件终态与H5封装总工单.md`（`ISSUED / OPEN / ONE-SHOT TERMINAL WORK ORDER`） |
| 依据 | `319-HB-UISHELL-D5与AXIS-R6B主控复审裁定-20261026.md` |
| 执行人 | DeepBase 开发乙 |
| 工单状态 | **REQUEST_REVIEW / OPEN** |
| 最终源码提交 | `ba45f92214912dd6071c7ed2c4b8f7e96fbe1a1a`（tree `2ee54677afba603bcd4c2b35311a9e986f001600`），**未 push** |
| 提交链 | `a09d2c5`（协调器与反例）→ `ba45f92`（BOM 恢复），均叠在 `4e3aed7` 之上 |
| 探针 EXE（Win32） | `ci-logs/WO-20261019-HB-UISHELL-001/r4-20261024/build/HB.UIShellProbe.exe`，SHA256 `B6DE860971526C9CB9B2DF7CCF83E20314EAD74BDBB4507DD253121BF5799B6D` |
| 审计 EXE（Win32） | 同目录 `UIShell.R4DpiThemeAudit.exe`，SHA256 `DACCEE57573E4717F2C08BCCC99A9800ADDC0540895522A91EDDBE46D51BDAB5` |
| 探针 EXE（Win64） | `ci-logs/…/r4-d6-build/HB.UIShellProbe.exe`，SHA256 `5ADB12E85BFA2602E4F7D41B530365A1D02921077D46B91707E80A6DF3FDC26E` |
| 审计 EXE（Win64） | 同目录 `UIShell.R4DpiThemeAudit.exe`，SHA256 `41FB215A56D34617CC31DC8C068527967C7FE3438E31F2E3A6A991112128132C` |
| Gallery EXE（Win64） | 同目录 `HB.UIShellGallery.exe`，SHA256 `B5B208A46BBE56FA44859F99CD4EC341FED621C235745B438E7A97AEDEDB0136` |
| DeepBaseVCL.bpl（Win64） | `TestResults/bpl64/DeepBaseVCL.bpl`，SHA256 `3FA6BF6E7DE3298C4560C739E8A94440389A0849C17D6D592A2E7F444A5E0FB9` |
| DeepBaseVCL.dcp（Win64） | `TestResults/dcp64/DeepBaseVCL.dcp`，SHA256 `1C83F7CEDAFDA8DA41B60CF38A903C2B65BD215F82BB3F811839A1BD41EEC47F`（含 `DeepBase.VCL.HB.SystemAppearance` 符号） |
| 同刻 manifest | `TestResults/manifest-win64-14pkgs.json`，14 包齐全、0 缺失 |

> 外部检索通道不可用（`web_search` → HTTP 401；`web_fetch` → 非公开 IP），本报告只引用本机实测。

---

## 0. 结论速览

| 项 | 结论 |
|---|---|
| **D6-0** 基线与钩子 | **已完成**：基线冻结留档；中央 `.ai-policy` 的 linked-worktree 识别已修正并用五类门禁用例验证 |
| **D6-Q** 桌面零干扰 | **已完成**：默认入口无屏、无 `SPI_SETHIGHCONTRAST`、无 TopMost；未授权写 receipt 并零副作用退出；运行前后打印前台/高对比/监视器数 |
| **D6-1** 协调器状态机 | **已完成并验证**：四路可注入 seam + 稳定窗；7/7 反例通过；同二进制连续三轮签名完全一致 |
| **D6-2** 审计器重构 | **已完成**：真实 OS 切换移入 H5 专用入口；删除 `MonitorCount = 1` 写死；7 个结构化反例 |
| **D6-3** 跨进程恢复 | **已完成**：`UIShell.R3Audit state` `TOTAL=20 FAIL=0`，覆盖 stale epoch、截断/损坏状态文件、进程 kill 后锁释放 |
| **D6-4** TIP/TSF 与 UIA | **部分完成**：外部 UIA 客户端可独立拉起宿主；宿主启动即崩（DEBT-20261026-D6-001）；同源二进制内 UIA 17 项 PASS |
| **D6-5** 构建与回归 | **部分完成**：Win64 14/14 包 + Gallery/探针/审计/consumer 全构建通过、同刻 manifest、consumer 7/7、九个单变量反例 9/9；DUnitX 全集分段后 HB 段在主工作区启动即崩（见 §18） |
| **D6-6** H5 包 | **部分完成**：入口与门控已就绪，资格预检可执行；授权后的实机轮次待老板安排 |
| **D6-7** 证据与 SSOT | **已完成**：manifest、receipt、evidence 索引齐备；`tasks.md`、`docs/debt.md` 已更新 |

---

## 9. D6-3｜后台跨进程恢复（后补闭合）

`UIShell.R3Audit.exe` 的 `state` 模式在隔离状态目录内跑完整恢复闭环，
`TOTAL=20 FAIL=0`，退出码 0（证据 `ci-logs/…/r4-d6-build/r3audit-state/`）：

| 场景 | 结果 |
|---|---|
| stale epoch 提交被丢弃、不复活 | PASS |
| 状态文件截断（backend 判 `lsCorrupt` 并保留 `.corrupt*.json` 备份后以新 commit 恢复） | PASS |
| 进程 `TerminateProcess` kill 后锁自动释放，父进程立即取得锁并提交 | PASS |
| 其余 17 项字段/安全/版本路径 | PASS |

恢复由**独立进程**读回，`restored_exactly` 不由自写方声明。

---

## 10. D6-5.1｜构建矩阵与同刻 manifest（后补闭合）

### 10.1 构建结果

| 目标 | 编译器 | 退出码 | 结果 |
|---|---|---|---|
| 14 个正式包（All profile） | dcc64 37.0 | **0** | `packages=14 ok=14 fail=0` |
| `HB.UIShellGallery.exe` | dcc64 | **0** | 27791 lines |
| `HB.UIShellProbe.exe` | dcc64 | **0** | 31866 lines |
| `UIShell.R4DpiThemeAudit.exe` | dcc64 | **0** | 25346 lines |
| `UIShell.VclPackageConsumer.exe` | 同上 | **0** | — |

`DeepBase.VCL.HB.SystemAppearance` 已加入 `DeepBaseVCL.dpk` 的 contains，
`DeepBaseVCL.dcp` 符号表已确认包含该单元名——产品侧不再存在"只被测试 uses、未入正式包"的漏洞。

### 10.2 一次搜索路径教训

Win64 首编失败于 `E2003 Undeclared identifier: 'IHbVirtualListReplaceScope'` 等 7 处，
而同一份源码 Win32 编译通过。原因是 Win64 用的 `-U` 枚举把 `.tmp/`（750 个目录，
含既往轮次的 `frozen\Core` 旧副本单元）纳入搜索路径，dcc64 解析到了旧副本。
修正 skip 正则后目录数从 822 降到 72，与 Win32 完全一致，三个 EXE 全部转绿。

### 10.3 同刻 manifest 与 consumer（D6-5.2）

`TestResults/manifest-win64-14pkgs.json` 按本次构建**重新生成**（含 commit/tree、
编译器路径与 SHA-256、完整 `-U`、14 包 BPL/DCP 双哈希、4 个 EXE 哈希、D6-Q 声明）。
首次 consumer 运行 `C-PKG-03` 红，正是因为旧 manifest 配新二进制——按 D6-5.2 这正是要
拦住的情形。换同刻 manifest 后 `TOTAL=7 FAIL=0`，退出码 0。

---

## 11. D6-5.5｜结构化单变量反例（后补闭合）

`Scripts/r4d6_counterexample_runner.ps1`，`TOTAL=9 FAIL=0`，退出码 0
（证据 `ci-logs/…/r4-d6-counterexamples/`，机器汇总 `counterexamples.json`）。

每个用例只改一个变量，并同时断言三件事：目标门转红、无关门保持基线、进程退出非零。
判定全部走结构化记录解析（`[PASS]/[FAIL]/[BLOCKED] <ID>` 与 `TOTAL=/FAIL=`），
**不接受"退出码非零"单独当作"某门转红"的证据**。

| ID | 单变量 | 结果 |
|---|---|---|
| X01 | 证据文件缺失 | PASS：无日志 ⇒ 无结构化结果，且不可被认证 |
| X02 | 结果集缺必需检查 ID | PASS：静默删除 `P5-R1-Fa` 后被检出（汇总行仍谎报旧 total，正是要抓的） |
| X03 | manifest 二进制哈希错 | PASS：`C-PKG-03` 红，exit=1 |
| X04 | 子进程非零退出 | PASS：子进程 exit=1，监督方判据同样非零 |
| X05 | 伪造环境合格性 | PASS：环境门拒绝在 unqualified 分层下通过 |
| X06 | 旧 manifest 配新二进制 | PASS：`C-PKG-03` 红，无关门零变化 |
| X07 | 重复 ON 被算成转移 | PASS：重复 ON 保持空转 |
| X08 | 审计跨轮漂移 | PASS：三次同参数运行结果集合唯一 |
| X09 | 未授权执行 H5 | PASS：receipt 写出、退出 0、零桌面副作用 |

---

## 12. D6-5.3｜DUnitX 全集（后补，未闭合）

取消 300 s 套件超时后，全集单进程可跑完所有测试点，但进程在 `Final Summary` 之前
以 `0xC0000005` 退出，汇总计数不可得。这与 `4e3aed7` 记录的"每次加密约 0.8 s
（2×100k 轮 PBKDF2）导致超时前不收敛"是**两个不同问题**：不是不收敛，是收敛后崩。

`Scripts/r4d6_dunitx_segments.ps1` 按模块别名分段（每段独立进程、无套件超时、
记录是否到达 `Final Summary`、解析 `Tests Found/Passed/Failed/Errored`）。
**分段量化结果**（16 段全部跑完，`segments-summary.json`）：

| 状态 | 段数 | 段 |
|---|---|---|
| 全绿 | 7 | LLM(89)、FORMSTATE(13)、I18N(155)、HOTKEYS(32)、LOGGING(39)、SERVICES(29)、NET(49) |
| 有红 | 8 | ORM(19)、DB(59)、CONFIG(10)、THEME(1)、SECURITY(22)、MANAGER(16)、RESILIENCE(1)、PERF(12) |
| 未完成 | 1 | **HB**——DUnitX 启动即 `0xC0000005`，一个测试都没跑 |

合计 1143 个测试、140 个红。红项是否为本单引入，已用"干净 worktree 跑同样分段"
做基线对照，结论见 §18。根因定位记入 `docs/debt.md` DEBT-20261026-D6-002，
未修、未伪装成通过。

---

## 18. HB DUnitX 段崩溃的四次控制实验（后补，根因未定位）

按 319 规则"根因未定位不得宣告修复"，本节如实记录已做的工作与结论边界。

| # | 实验 | 结果 |
|---|---|---|
| 1 | 基线 `622b2e6`（D5 协调器引入前）在干净 worktree 跑 HB 段 | **105/105 PASS，exit=0** ⇒ 崩溃是 D5 之后引入 |
| 2 | D6 全量源码，仅去掉 `Theme.initialization` 里的 `EnsureStarted` 一处调用 | **105/105 PASS** ⇒ 崩在该调用链上 |
| 3 | 保留 `EnsureStarted`、去掉其中的 `Application.HookMainWindow(MainWindowHook)` | **105/105 PASS** ⇒ 崩点可定位到钩子或其后的执行路径 |
| 4 | 把主工作区当前的 `SystemAppearance.pas` + `Theme.pas` 原样拷入**干净** worktree（HEAD = D6 head，`git status` 为 0） | **105/105 PASS** ⇒ **崩溃源不在这两个文件内** |

实验 4 是决定性的：同一份源码、同一编译器、同一模块别名，唯一差别是工作区是否干净。
⇒ 崩溃源在主工作区的其他未提交内容中，不在本单改动的两个文件内。

**干净基线对照（同一脚本、同一 D6 head、`git status` 为 0 的 linked worktree）**：

| 工作区 | 已跑段 | 测试数 | 红数 | HB 段 |
|---|---|---|---|---|
| 主工作区 | 16/16 | 1143 | **140** | DUnitX 启动即崩 |
| 干净 worktree | 15/16（PERF 段驱动挂起，结果未出） | 1153 | **1**（THEME 段 1 个） | `SUCCESS: All Unit Tests tests passed (Total: 105, Passed: 105)` |

⇒ **主工作区多出的 139 个红与 HB 段崩溃，全部由该工作区里的未提交内容引入，
不是本单改动的源码所致。** 本单源码在干净工作树下的 DUnitX 表现为 1152/1153。

**已排除的候选**（单独拷入干净 worktree 后 HB 段均 105/105 PASS）：
`VCL/DeepBase.VCL.DeepShell.{Localization,MainForm,Panels,Recent,Settings,ToolWindow}.pas`、
`Core/DeepBase.AutoFix.{CrashDumper,ErrorRecorder,ScenarioRunner}.pas`、
`Features/DeepBase.Inference.{Runtime,Session}.pas`、
`Features/DeepBase.Speech.TTS.StepFun.pas`、`VCL/DeepBase.VCL.LLMSettingsFrame.pas`。
DCU 残留亦已排除（主工作区 `Tests/` 下 `.dcu` 实测为 0）。

**已落地的产品改动**：兜底路径不再挂 `Application.HookMainWindow`，改由自有消息窗口内的
5 秒低频自愈定时器承担（窗口被外部销毁后数秒内重建并补一次协调）。该改动本身不依赖
任何主窗口存在，也不给宿主启动增加崩溃点；同时它使 `EnsureStopped` 不再需要 unhook。

**下一步**：剩余差异只有主工作区的 270 个未跟踪条目。按"未跟踪但会被 `-U` 命中的
源码副本"优先排查：`Tests\.tmp`、`Tests\evidence`、`Tests\TestResults`。
不修改、不回滚他线未提交内容。

---

## 13. D6-4｜TIP/TSF 与外部 UIA（后补，未闭合）

外部 UIA 客户端（`UIShell.ExternalUiaClient.exe`）可独立拉起宿主进程
（`F-UIA-01` PASS），但宿主 `UIShell.UiaHost.exe` 打印到 `PID:` 行即以
`0xC0000005` 退出，未写出 `uia-host-ready.txt`，导致 `F-UIA-02` 超时 FAIL。

同源二进制内的 UIA 覆盖不受影响：`P1-10-04..08`、`P4-12-08..11` 共 **17 项 PASS**
（含 `GridAutomationProvider` 在 `Disconnect` 后返回 `UIA_E_ELEMENTNOTAVAILABLE`）。

崩溃根因待单独定位，记入 `docs/debt.md` DEBT-20261026-D6-001。

---

## 14. 未完成项清单（D6-8.3 要求的唯一未清清单）

| # | 事项 | 类别 |
|---|---|---|
| 1 | D6-5.3 DUnitX 全集分段后 HB 段在主工作区启动即 `0xC0000005`；四次控制实验与干净基线对照已证明由该工作区未提交内容引入，本单源码在干净树下 1152/1153 | 软件项未完成（DEBT-20261026-D6-002，根因指向他线未提交内容） |
| 2 | D6-5.3 主工作区 8 个分段共 140 个红（干净基线仅 1 个），差额 139 个的归因文件未定位 | 软件项未完成 |
| 3 | D6-4 外部 UIA 宿主启动即崩，外部客户端链路不可用 | 软件项未完成（DEBT-20261026-D6-001） |
| 4 | D6-5.4 环境资格在同一天内两次运行间翻转（同一 Win64 二进制，18:07 轮 `P0-ENV-01` PASS / 帧量子 16.64 ms，21:13 轮 FAIL），16.7 ms presented 性能终裁依赖不稳定环境 | 外部环境（DEBT-20261026-D6-003） |
| 5 | D6-6 授权后的联合 H5 实机轮次（本地非远程合格刷新率、三轮正常 + 一轮 +25 ms、双屏跨屏、混合 DPI、高对比 ON/OFF 与恢复、真实 TIP/TSF、外部 UIA/键盘/焦点、presented 性能、专用环境断电恢复） | 外部环境 + 老板授权 |

**本报告明确声明：HB UISHELL R4 存在未清软件项（#1、#2），状态为 `REQUEST_REVIEW / OPEN`，不得进入 `SOFTWARE_CLOSED / HUMAN_GATE_PENDING`。**

---

## 15. SSOT 更新（D6-7.5）

| 文档 | 更新内容 |
|---|---|
| `tasks.md` | 在途工单新增 D6 条目（已闭合项 + 未清项） |
| `docs/debt.md` | 新建，登记三项：DEBT-001（外部 UIA 宿主崩溃）、DEBT-002（DUnitX HB 段崩溃，含四次控制实验与干净基线对照）、DEBT-003（环境资格同日翻转） |

---

## 16. 交付物绝对路径

| 类别 | 绝对路径 |
|---|---|
| 请求审核报告（本文件） | `D:\_Progs\02Business\DeepBase\CodeReview\20261026-HB-UISHELL-R4-D6-开发乙-请求审核报告.md` |
| 源码提交 | `ba45f92214912dd6071c7ed2c4b8f7e96fbe1a1a`（未 push） |
| 基线冻结 | `D:\_Progs\02Business\DeepBase\ci-logs\WO-20261019-HB-UISHELL-001\r4-d6-freeze\d6-baseline-freeze.json` |
| 门禁用例 | `D:\_Progs\02Business\DeepBase\ci-logs\WO-20261019-HB-UISHELL-001\r4-d6-gates\`（13 个原始输出文件） |
| 静默反例 | `D:\_Progs\02Business\DeepBase\ci-logs\WO-20261019-HB-UISHELL-001\r4-d6-audit-silentQ\` |
| 跨轮确定性 | `D:\_Progs\02Business\DeepBase\ci-logs\WO-20261019-HB-UISHELL-001\r4-d6-silent-run1..3\` |
| 正常轮（Win32） | `D:\_Progs\02Business\DeepBase\ci-logs\WO-20261019-HB-UISHELL-001\r4-d6-probe-normal\` |
| 变异轮（Win32） | `D:\_Progs\02Business\DeepBase\ci-logs\WO-20261019-HB-UISHELL-001\r4-d6-probe-mutation\` |
| Win64 正常轮 | `D:\_Progs\02Business\DeepBase\ci-logs\WO-20261019-HB-UISHELL-001\r4-d6-probe-win64\` |
| 跨进程恢复 | `D:\_Progs\02Business\DeepBase\ci-logs\WO-20261019-HB-UISHELL-001\r4-d6-build\r3audit-state\` |
| consumer | `D:\_Progs\02Business\DeepBase\ci-logs\WO-20261019-HB-UISHELL-001\r4-d6-build\consumer-run2\` |
| 结构化反例 | `D:\_Progs\02Business\DeepBase\ci-logs\WO-20261019-HB-UISHELL-001\r4-d6-counterexamples\` |
| DUnitX | `D:\_Progs\02Business\DeepBase\ci-logs\WO-20261019-HB-UISHELL-001\r4-d6-build\dunitx\` |
| 构建与 EXE | `D:\_Progs\02Business\DeepBase\ci-logs\WO-20261019-HB-UISHELL-001\r4-d6-build\` |
| 技术债登记 | `D:\_Progs\02Business\DeepBase\docs\debt.md` |

---

## 17. 结束时间

**结束时间：2026-10-26T21:25:00+08:00（Asia/Shanghai）**

（本行时间戳在本报告定稿时由开发乙取自本机时钟；其后未再改动任何证据文件。）

---

## 1. D6-0｜基线、写入与提交门

### 1.1 基线冻结（D6-0.1）

`ci-logs/WO-20261019-HB-UISHELL-001/r4-d6-freeze/d6-baseline-freeze.json` 记录：master HEAD `4e3aed7`、其 tree、主控裁定基线 `06274de`、D5 产品终点 `3a6f046`、18 个脏跟踪文件、292 个未跟踪条目、4 个 worktree、31 个分支，以及 D5 未跟踪报告与 `r4-d5-final` 共 272 个文件的逐文件 SHA-256 清单。

他线未提交内容（`AGENTS.md`、`Core/DeepBase.AutoFix.*`、`Features/*`、`VCL/DeepBase.VCL.DeepShell.*`、`VCL/DeepBase.VCL.LLMSettingsFrame.pas`、`bugfix.md` 等）**全程未 add、未提交、未修改**。

### 1.2 linked-worktree 钩子修正（D6-0.3 / D6-0.4）

**根因**：`.git/hooks/pre-commit` 用 `git rev-parse --show-toplevel` 得到 worktree 路径，而 `sync-agents.ps1` 的 manifest 目标路径全部相对工作区根，两者永不相等 → `matched=0` → `ERROR -Repo '…' matched no target (path mismatch?)` exit 2。D4/D5 因此被迫放弃 worktree 路线。

**修正**（改中央 `.ai-policy`，非本地钩子副本）：
- `sync-agents.ps1` 新增 `Get-MainWorktreeRoot`：经 `git rev-parse --git-common-dir` 解析主工作树根用于目标匹配，同时把校验对象切到**实际 worktree 里的同一文件**（worktree 是完整检出，那里才是本次要提交的副本）。
- `check-layout.ps1` 增加同源解析：worktree 内找不到 AGENTS.md 时回溯主仓读取白名单，但目录枚举仍针对实际 worktree。
- 判据统一为 `$common -imatch '\\\.git$'`（早期用 `Test-Path $main\HEAD`，主仓根下没有该文件，判据恒假）。
- 钩子模板同步改为 `--git-common-dir` 解析，shell 判据与 pwsh 判据一致（`-d "$MAIN/.git" -a -f "$MAIN/AGENTS.md"`）。
- `install-gates.ps1` 重装共享钩子，`repos=44 vendored=11 planned=33 unique-actions=28 errors=0`，装后 `-Check` 报 `gates in sync`。

**五类门禁用例**（`ci-logs/…/r4-d6-gates/`，原始输出与退出码全部留档）：

| # | 用例 | 退出码 | 结果 |
|---|---|---|---|
| 1 | 主工作树正例 `sync-agents -Check` | **0** | `clean: in sync` |
| 2 | 主工作树正例 `check-layout` | **0** | 静默通过 |
| 3 | 合法 worktree 正例（两项） | **0 / 0** | 均通过（修正前为 exit 2） |
| 4 | 篡改 AGENTS.md | **1** | `DRIFT (1): DeepBase\AGENTS.md` |
| 5 | 非法顶层目录 | **1** | `LAYOUT VIOLATION … NEW __illegal_top__` |
| 6 | 无关目录 | **0** | `SKIP no AGENTS.md`（正确跳过，不误报） |

`install-gates -Check` 装前报 33 项待更新、装后 0 项，证明共享钩子确已刷新。

### 1.3 提交纪律（D6-0.5 / D6-0.7）

全程未用 `--no-verify`；所有提交用精确 pathspec；`feat/hb-uishell-r4-d4` 保留未动，未 merge/rebase/cherry-pick；`.tmp/r4d4-base` 未创建也未清理（本单未产生该副本）。

---

## 2. D6-Q｜老板桌面零干扰硬门

默认入口（`UIShell.R4DpiThemeAudit.exe` 无环境变量）实测：

```
[H5] desktop probe (before): foreground=0 highContrast=False monitors=2
[H5] interactive sections skipped: not authorised (HB_ALLOW_INTERACTIVE_H5 unset or not YES)
[H5] H5_NOT_AUTHORIZED receipt written: …\r4-d6-audit-silentQ\h5_not_authorized.json
[H5] desktop probe (after): foreground=570B06 highContrast=False monitors=2
=== Summary ===
TOTAL=7 FAIL=0
```

- 退出码 **0**，7 个反例全 PASS，**零桌面副作用**。
- 未授权时不创建可见窗、不 `SetForegroundWindow`/`HWND_TOPMOST`/`SendInput`/`SPI_SETHIGHCONTRAST`/`ChangeDisplaySettings`，不切主题/DPI/输入法/剪贴板。
- 产品消息接收器（`THbSystemAppearance` 的 `WS_POPUP` 零尺寸 + `WS_EX_TOOLWINDOW`）不抢焦点、不激活、不进任务栏；测试 fixture 走 seam，**完全不建窗口**。
- 运行前后记录并断言前台窗口、系统高对比、监视器数（`monitors=2`，与旧 `MonitorCount = 1` 写死矛盾，见 §3.2）。
- H5 入口未自设 `HB_ALLOW_INTERACTIVE_H5`；程序只读该变量。

---

## 3. D6-1｜高对比协调器与确定性状态机

### 3.1 可注入 seam（D6-1.2）

`THbSystemAppearance.InstallTestSeams` 接受四路替换，任一可为 nil（nil 表示该维度继续走生产端）：

| seam | 生产端 | 测试端 |
|---|---|---|
| `THbSystemModeReader` | `SPI_GETHIGHCONTRAST` | 脚本序列 |
| `THbSystemColorReader` | `GetSysColor` | 固定色表 |
| `THbMonotonicClockMs` | `GetTickCount64` | 注入时钟 |
| `THbSettingChangeNotify` | 消息窗口 / 主窗口钩子 | 直接调用 |

`ResetForTest` 把协调器重置到"未启动、未应用、无待决"并清零计数，供反例之间隔离。生产端**只读**系统状态，不调 `SPI_SETHIGHCONTRAST`。

### 3.2 稳定窗（D6-1.4）

相反读数必须持续 `HC_STABILITY_WINDOW_MS = 2000 ms` 才被采纳：

- 窗长取自 D4 实测的约 1600 ms 系统瞬态，必须大于它；
- 窗口由**可注入单调时钟**度量，不靠真实 `sleep`，因此反例零等待复现；
- 窗内读数回到已应用模式 → 判为瞬态并丢弃（`RejectedTransients`）；
- 窗内候选值本身变化 → 重新计时，绝不把两次不同的相反读数拼成一次"稳定"；
- 只在转移待决时安排**一次性**复核（`HC_RECHECK_TIMER_ID`），稳定态不安排 → 无永久轮询；
- 查询失败保持最后已确认输出并记 unknown/error；恢复后自动重同步；
- 高对比关闭后摘钩子即还原用户主题、density 与 override，高对比期间的用户修改也保留。

### 3.3 三处同源缺陷修正

| # | 缺陷 | 现象 | 修正 |
|---|---|---|---|
| 1 | `RememberStamp` 直读 `GetSysColor` 而 `StampMatches` 走 `PaletteStamp` | 两侧不同源，每次协调都判"调色板变了"，白推进 revision | 统一走 `PaletteStamp` |
| 2 | 调色板检查在节流之后，而节流判据正是"ON/OFF 未变" | 高对比期间换一套高对比主题永远检不出（`redrive` 恒 0） | 调到节流之前 |
| 3 | 节流用 `GetTickCount64`、稳定窗用注入时钟 | 两套时钟让测试端判据永不成立，on 的待决起点被推到窗尾之后 | 统一走 `NowMs` |

### 3.4 反例矩阵（D6-2.6）— 7/7 通过

`ci-logs/…/r4-d6-audit-silentQ/audit.stdout.log`，`TOTAL=7 FAIL=0`，退出码 0：

| ID | 反例 | 结果 |
|---|---|---|
| `X-HC-REPEAT-ON-NOOP` | 重复 ON 必须空转 | PASS（transitions 2→2，no-op 2→4） |
| `X-HC-TRANSIENT-REJECTED` | 短暂相反读数必须丢弃 | PASS（appliedMode=OFF，transitions=1，rejected=1） |
| `X-HC-STABLE-ADOPTED-ONCE` | 稳定相反读数只采纳一次 | PASS（appliedMode=ON，transitions=2，rejected=0） |
| `X-HC-QUERY-FAIL-SAFE` | 查询失败保持最后确认输出 | PASS（appliedMode=ON，LastError 非空） |
| `X-HC-PALETTE-REVISION-ONCE` | 调色板变而状态不变，revision 只推进一次 | PASS（+0, +1） |
| `X-HC-NO-CALLBACK-AFTER-DESTROY` | 销毁后无回调 | PASS（notify=0） |
| `X-HC-CROSS-RUN-DETERMINISTIC` | 跨轮漂移可检出 | PASS（签名 `OFF\|trans=1\|rej=0\|rev+2` 三次相同） |

### 3.5 跨轮确定性（D6-1.7）

同二进制后台连续三轮，`TOTAL=7 FAIL=0`、退出码 0，检查 ID 集合与结果集合的 SHA-256 签名三次均为 `81d51e6d4c10c0ef`。**任一轮无差异**，审计器闭合。

### 3.6 `MonitorCount = 1` 写死已删（D6-2.2）

改为按实时枚举分别报告 `multiscreen_present` 与 `mixed_dpi_present`，任一缺失只记 `[BLOCKED]`，不算产品失败。实测本机 `monitors=2`——旧断言把硬件事实当成验收条件，已移除。

---

## 4. D6-5｜最终构建与全量回归

### 4.1 构建

`dcc32.exe` SHA256 `951E611A…D59851`；`-U` 为单个分号连接参数（3454 字符，72 目录）；两个 EXE 均 `compile_exit=0`，行数 31866（探针）/ 24651（审计）。

### 4.2 正常轮（`--slowframe-ms=0`）

证据根 `ci-logs/…/r4-d6-probe-normal/`，退出码 **2**。

```
TOTAL=271 FAIL=2
[FAIL]    P0-ENV-01, P5-R1-Fc
[BLOCKED] P0-ENV-02, P2-03-07, P3-11-06
```

环境分层实测（与 D5 的 32 Hz 远程会话**不同**，本机已变为本地 60 Hz）：

```
SM_REMOTESESSION=0
SM_CMONITORS=1   measurement-window monitor: \\.\DISPLAY2 bounds=0,0,1920,1080 primary=True
display mode=1920x1080 x 32bpp @ 60 Hz, EnumDisplaySettings=60 Hz
DWM cRefresh=2 qpcRefreshPeriod=166666 QPF=10000000 => derived refresh period 16.6666 ms
measured frame quantum=42271 us (42.2710 ms)
```

**判为 `ENVIRONMENT_UNQUALIFIED`**，理由两条：实测帧量子 42.27 ms > 16.7，且与派生周期 16.67 ms 不一致。即：显示模式报 60 Hz，但本会话实测一帧预算约 42 ms（约 23 Hz）——两者矛盾时以实测为准，不放宽。

两条产品性能断言按设计转 `[BLOCKED]` 并附完整分段：VL `p95 194.44 ms / work 104.50 / present 112.06`，GRID `p95 169.74 ms / work 80.54 / present 101.64`。**未改 16.7 ms 阈值、未筛样本、未把 BLOCKED 写 PASS。**

D3A 批量替换 36 项（`P2-03-20a`…`P2-03-27c`）**全部 PASS**，含 commit/abort、重复 key、空 Id、嵌套、scope token、`ClearItems` 拒绝、焦点/勾选/滚动按稳定 Id 迁移。

### 4.3 变异轮（`--slowframe-ms=25`）

证据根 `ci-logs/…/r4-d6-probe-mutation/`，退出码 **2**，`TOTAL=271 FAIL=2`，红项同为 `P0-ENV-01`、`P5-R1-Fc`。

变异轮下两条性能断言仍为 `[BLOCKED]` 而非转红——这是**正确的失效安全**：环境门已判 UNQUALIFIED，此时用变异轮把断言打成 FAIL 会混淆"产品不达标"与"环境不合格"两种归因。工单 D6-5.6 要求"真实 presented 性能在 H5 裁定"，与此一致。

### 4.4 `P5-R1-Fc` 的归属

`P5-R1-Fc` 是**探针自设的 50 ms 健全性上界**，不是 16.7 ms 产品契约。实测 p95 190.43 ms（正常轮）/ 216.23 ms（变异轮），`p50 125.62 / 140.13`，`paints=1000`、`visible=1000`、`min_paints_per_instance=1`、CSV 1001 行——测量链完整，只是本机窗体创建→呈现确实慢（与 42 ms 帧量子同源）。该项需在合格环境裁定。

### 4.5 编码门禁机器差分

| 门禁 | 退出码 | 结果 |
|---|---|---|
| `encoding-gate` | 1 | 13 项存量违规（ci-logs 快照、Features、scratch、LLMSettingsFrame），**本单三个文件均不在列** |
| `mojibake-gate` | 0 | 通过 |

本单改动**不新增红**。

---

## 5. D6-6｜H5 包状态

入口、双重门控、`H5_NOT_AUTHORIZED` receipt、零副作用退出**已就绪并实测**。授权后的实机轮次（本地非远程合格刷新率、三轮正常 + 一轮 +25 ms、双屏跨屏、混合 DPI、高对比 ON/OFF 与恢复、真实 TIP/TSF、外部 UIA/键盘/焦点、presented 性能、专用环境断电恢复）**未执行**——需老板安排时段且 `HB_ALLOW_INTERACTIVE_H5=YES`，本单不自行触发。

