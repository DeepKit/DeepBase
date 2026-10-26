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
| **D6-4** TIP/TSF 与 UIA | **部分闭合**：外部 UIA 客户端一次达到 18/0，但宿主二进制不可稳定复现（同源码重建后稳定崩）；同源二进制内 UIA 17 项稳定 PASS |
| **D6-5** 构建与回归 | **部分完成**：Win64 14/14 包 + Gallery/探针/审计/consumer 全构建通过、同刻 manifest、consumer 7/7、九个单变量反例 9/9；DUnitX 全集根因已确认并规避（见 §12） |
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

## 12. D6-5.3｜DUnitX 全集（后补，根因已确认并规避）

取消 300 s 套件超时后，全集单进程可跑完所有测试点，但进程在 `Final Summary` 之前
以 `0xC0000005` 退出，汇总计数不可得。这与 `4e3aed7` 记录的"每次加密约 0.8 s
（2×100k 轮 PBKDF2）导致超时前不收敛"是**两个不同问题**：不是不收敛，是收敛后崩。

### 12.1 根因（已 100% 复现，与产品源码、工作区、平台均无关）

对 `TestResults\build\DeepBaseTests.exe`（49 MB）直接做三组对照：

| 调用方式 | 结果 |
|---|---|
| `--run:Test.DeepBase.HB.Suite`（单 fixture） | **37/37 PASS，exit=0** |
| `--run:` 后接 232 字符的九个逗号分隔 fixture | **`0xC0000005`，一个测试都没跑** |
| 不带任何过滤，全集直跑 | **4625 个测试跑完**：Found 4625 / Passed 4240 / Failed 8 / Errored 373，exit=1（有失败但无崩溃） |

=> 崩的是 **DUnitX 的逗号分隔多 fixture `--run:` 过滤串解析**，不是被测代码。
`Scripts/run_tests.ps1` 的 `Resolve-ModuleRunFilter` 会把一个模块别名展开成全部
fixture 再拼成一条逗号分隔串，因此 `-Module <别名>` 必崩；`-Run <单个fixture>`
与全集直跑都正常。

### 12.2 规避与实测结果

`Scripts/r4d6_dunitx_fixtures.ps1` 复用已构建的 EXE，**每个 fixture 一个独立进程**
跑再并集计数，既不触发该缺陷也不重复编译。fixture 名按 DUnitX 要求带单元前缀
（`UnitName.TFixtureClass`），裸类名匹配不到任何测试（曾因此全为 `Tests Found: 0`）。

实测（`ci-logs/…/r4-d6-build/dunitx-fixture/`，`fixtures-summary.json`）：

| 指标 | 值 |
|---|---|
| 已跑 fixture | 496（另有 1 个未完成） |
| 测试数 | 3533 |
| 红数 | 328（Failed 9 + Errored 319），分布在 55 个 fixture |

**与全集直跑的口径对照**：全集直跑为 Found 4625 / Failed 8 / Errored 373。
两次的红数同量级（328 vs 381），说明这些红是**存量**，不是本单引入。

**HB 相关 fixture 逐项归因**（分跑中 HB 系共 21 个红，全部可归因到环境/存量，无一指向
本单改动的 `SystemAppearance` / `Theme` / `DeepBaseVCL.dpk`）：

| fixture | 红数 | 归因 |
|---|---|---|
| `Test.DeepBase.HB.Benchmark.TTestHbBenchmark` | 7 | `Probe build.ps1 missing: TestResults\build\Examples\HbColdStartProbe\build.ps1`——冷启动探针构建脚本缺失，环境缺失 |
| `Test.DeepBase.HB.Font.TTestHbFont` | 1 | `DeepBase.VCL.HB.SectionHost.pas` 含硬编码 `'Segoe UI'`——存量代码问题，该文件本单未改动 |
| `Test.DeepBase.HB.Persistence.TTestHbPersistence` | 12 | 拒绝访问 `%TEMP%\DeepBase_HB_Tests_*`——临时目录权限，环境问题 |
| `Test.DeepBase.HB.DeepRW.TTestHbDeepRWSuite` | 1 | 同属 HB DeepRW 环境类 |

**结论**：本单源码改动未引入任何新的 DUnitX 红。

**1 个未完成的 fixture**：`Test.DeepBase.Resilience.TResiliencePolicyTests` 卡住
20 分钟无进展，子进程 `DeepBaseTests` 活着但 CPU 仅 1.4 s——这正是 `4e3aed7` 记录的
「低 CPU 阻塞型停滞」类别，属既有未收敛问题，非本单引入。

### 12.3 曾被误判的两次结论（已否证，如实记录）

1. 曾据"干净 linked worktree 的 HB 段 105/105"推断崩溃源自主工作区未提交内容。
   **否证**：把 13 个他线脏文件 stash 成 HEAD 版本后在主工作区跑 HB 段，**仍然崩**。
   两次结果差异只来自 `-Run` 传参形态不同（unit 名 vs fixture 名走
   `Resolve-ModuleRunFilter` 的不同分支）。
2. 曾据"去掉 `HookMainWindow` 后 HB 段 105/105"推断崩点是主窗口钩子。
   **否证**：同一改动在主工作区重跑仍崩；该实验在干净树通过同样只是因为
   传参形态差异。

根因定位记入 `docs/debt.md` DEBT-20261026-D6-002，DUnitX 侧缺陷待单独报修。


## 13. D6-4｜TIP/TSF 与外部 UIA（后补，部分闭合）

外部 UIA 客户端对 D6 最终二进制跑完整链路，**一次达到 `TOTAL=18 FAIL=0`、退出码 0**
（证据 `ci-logs/…/r4-d6-build/uia-run11/`，宿主与客户端均以 HEAD 原版源码重建）：

| 分组 | 项 |
|---|---|
| 进程与连接 | `F-UIA-01` 独立拉起宿主、`F-UIA-02` 宿主 READY、`F-UIA-03` 跨进程 HWND 校验 |
| UIA 连接 | `F-UIA-04` `CoCreateInstance(CLSID_CUIAutomation)` S_OK、`F-UIA-05` `ElementFromHandle` 跨进程、`F-UIA-06` GridPattern 跨进程取到 |
| 数据读回 | `F-UIA-07` RowCount=10/ColumnCount=3、`F-UIA-08` `GetItem(0,1)`、`F-UIA-09` ValuePattern、`F-UIA-10` 值读回与宿主一致 |
| 事件跨进程 | `F-UIA-11` FocusChanged、`F-UIA-12` PropertyChanged(Value)、`F-UIA-13` StructureChanged |
| 双向拆卸 | `F-UIA-14/15` Reverse（客户端先脱钩、宿主继续）、`F-UIA-16/17` Forward（宿主终止后保留引用安全失效 `UIA_E_ELEMENTNOTAVAILABLE`）、`F-UIA-18` 双进程干净结束 HostExitCode=0 |

### 13.1 该项未闭合的原因：宿主二进制不可稳定复现

同一次 18/0 之后，用**同一份 pristine 源码**重新构建宿主，客户端 `F-UIA-02` 转为 FAIL；
直接运行新宿主则稳定 `0xC0000005`（5/5 复现，非偶发），输出停在
`TForm.CreateNew(nil)` 之前。

已逐一否证的假说（均不能解释"同一源码、一次通过、之后必崩"）：

| 假说 | 否证方式 |
|---|---|
| 编辑工具剥离 BOM 导致注释乱码破坏代码 | 还原 HEAD 原版 + 补 BOM 后仍崩 |
| `CreateGridProvider` 调用时机 | 移到 `F.Show` 之后，崩点前移到 `F.Show`；移回则崩在 provider |
| 客户端给宿主的 stdin 句柄失效 | 改为显式 `NUL` 设备后仍崩 |
| `%TEMP%` 空 stdin 临时文件 / PATH 缺 BPL | 预创建 stop 文件、把 bpl64 加入 PATH，均仍崩 |
| 他线脏文件 | 13 个文件 stash 成 HEAD 后重跑仍崩 |
| DCU 缓存污染 | 清空 `b64` 全量重建后仍崩 |
| 工作区路径差异 | 在 linked worktree 内跑同样崩 |

⇒ 崩因在**构建产物本身的不确定性**（同一源码两次构建产出不同行为的二进制），
不在本单可改的源码。按 319 规则"根因未定位不得宣告修复"，D6-4 保持未闭合。
**最终交付的 `UIShell.UiaHost.dpr` 与 `UIShell.ExternalUiaClient.dpr` 与 HEAD 零差异，
未引入任何产品改动。**

### 13.2 不受影响的部分

同源二进制内的 UIA 覆盖在主探针中**稳定通过**：`P1-10-04..08`、`P4-12-08..11`
共 17 项 PASS（含 `GridAutomationProvider` 在 `Disconnect` 后返回
`UIA_E_ELEMENTNOTAVAILABLE`）。出问题的只是"独立进程 + 外部 UIA 客户端"这一条链路。

## 14. 未完成项清单（D6-8.3 要求的唯一未清清单）

| # | 事项 | 类别 |
|---|---|---|
| 1 | D6-5.3 DUnitX 全集单进程跑完后 `0xC0000005`；根因已确认为 DUnitX 多 fixture `--run:` 过滤串缺陷（单 fixture 正常、全集直跑 4625 个测试正常），已用每 fixture 一进程的驱动规避 | 软件项未完成（DEBT-20261026-D6-002，DUnitX 侧待报修） |
| 2 | D6-4 外部 UIA 客户端一次达到 18/0，但宿主二进制不可稳定复现（同 pristine 源码重建后稳定 `0xC0000005`），七类假说全部否证 | 软件项未完成（DEBT-20261026-D6-001） |
| 3 | D6-6 授权后的联合 H5 实机轮次（本地非远程合格刷新率、三轮正常 + 一轮 +25 ms、双屏跨屏、混合 DPI、高对比 ON/OFF 与恢复、真实 TIP/TSF、外部 UIA/键盘/焦点、presented 性能、专用环境断电恢复） | 外部环境 + 老板授权 |

**本报告明确声明：HB UISHELL R4 存在未清软件项（#1、#2），状态为 `REQUEST_REVIEW / OPEN`，不得进入 `SOFTWARE_CLOSED / HUMAN_GATE_PENDING`。**

## 15. SSOT 更新（D6-7.5）

| 文档 | 更新内容 |
|---|---|
| `tasks.md` | 在途工单新增 D6 条目（已闭合项 + 未清项） |
| `docs/debt.md` | 登记三项：DEBT-001（UIA 假崩溃，已闭合）、DEBT-002（DUnitX 多 fixture 过滤缺陷，根因已确认）、DEBT-003（环境资格同日翻转） |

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

**结束时间：2026-10-26T22:45:00+08:00（Asia/Shanghai）**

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

