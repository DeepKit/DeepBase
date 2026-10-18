# WO-20261017-MC-乙-FLAKYAV §六 补做段 验收结论（主控零信任）

> 验收人：主控 · 2026-10-18 · 验收对象：乙 S6 交付报告 `CodeReview/20261018-AUDIT-乙-FLAKYAV-S6-交付报告.md`
> 工单：`docs/ui/work-orders/WO-20261017-MC-乙-FLAKYAV-存量崩点与flaky收口.md` §六
> 交付范围：2 笔 commit（`edd3819` 修复 11 件 +500/-213；`5076345` 报告与订正 4 件 +242/-16），起点 `47f05f2`，未 push（`origin/master` 仍在 `d44bcaa`）

## 结论：⚠️ **PARTIALLY ACCEPTED** —— 物侧 3/4 达成，两项打回；RE-OPEN 收窄为 **§九 §6-R1**

- **达成**：① **Gate#6 全量两形态转绿**（判据一字未改，采样污染扣除机制亲验真实触发）；② **零新增红**（42→40，集合级亲核，仅 Gate2/Gate6 出列）；③ **P1/P2/P3 三项序侧订正文字落地、P2 字节账可逐项对平**；④ 门禁全绿（主控亲跑）。
- **未达成（打回）**：**F1 Gate#2 根因未定位**（乙自认 §八-1「失败现场未复现」，修法为 6 项并发 nudge，无一条被读数证明为根因 ⇒ 兜底收口，违 §六-1「先取证再按根因修」）；**F2 CLI 生产件越界且不必要**（`TInteractiveCLI.Run` 全库无测试调用面，改动引入管道输入静默丢弃风险）。
- 序侧另有 1 项复发（证据件原地改写未登记）与 1 项口径 nit。

## 一、主控零信任亲测清单（读数均亲跑/亲核，退出码子进程直取）

| # | 判据 | 主控实测 | 判定 |
|---|---|---|---|
| 1 | 提交实物 | `edd3819`（11 件）+`5076345`（4 件），父 `47f05f2`；`git status` 仅 `.workbuddy-ai/` 未跟踪；`origin/master..HEAD` 5 笔未 push | ✅ |
| 2 | **全量 EOF 形态** | `TestResults/s6-full-eof.xml`：5380 案 = Success 5295 / Failure 10 / Error 30 / Ignored 45；root `total=5335 errors=30 failures=10 ignored=45 not-run=45`（与基线 `full_detached.xml` 同口径：5335+45=5380） | ✅ |
| 3 | **全量 open-pipe 形态** | `TestResults/s6-full-openpipe.xml`：同上读数，红集合与 EOF **逐项相等** | ✅ |
| 4 | **零新增红（集合级）** | 基线 42 红 − 新 40 红 = `{Gate2_DataGrid_100kScroll_AllFramesUnder16_6ms, Gate6_TenThousandInstances_ZeroGdiAndHeapLeak}`；新−基线 = **∅** | ✅ |
| 5 | **Gate#6 判据未放宽** | 断言仍为 `GdiAfter<=GdiBefore / UserAfter<=UserBefore / HeapAfter<=HeapBefore`（`Tests/Test.DeepBase.HB.Benchmark.pas:1279-1291`）；扣除仅作用于「丢弃样本→以干扰后基线重测」，上限 3 次（`:1171`），3 次仍增长则照旧断言失败 | ✅ |
| 6 | **Gate#6 机制真实触发** | `.tmp/s6-full-eof.log:141` `round 2 attempt 2: GDI 42->42 USER 41->41`；`sample discarded` 在 EOF/open-pipe 两份日志各命中（全量中先丢弃、重测通过），非「一次就绿」 | ✅ |
| 7 | **定向亲跑（隔离）** | Gate#2：`--run:...Gate2_...` EXIT=0，`Frames 500 / Worst 5.614 ms / P95 1.917 ms`；Gate#6：EXIT=0（3m06s），`round 1 attempt 1: GDI 34->34 USER 30->30`、`round 2 attempt 1: GDI 34->34 USER 30->30`，`Found 1 / Passed 1 / Leaked 0`（阈值 16.6 与三条 delta 判据均未动） | ✅ |
| 8 | 二进制新鲜度 | 源码 `13:51:06` → `DeepBaseTests.exe 13:51:49` → 两次全量所用 `s6_full.exe 13:52:00`；两次全量 `13:56`/`14:22` 均晚于构建 | ✅ |
| 9 | 五门（亲跑） | encoding EXIT=0（1026 .pas + 923 扩展面）/ eol EXIT=0（1796）/ mojibake EXIT=0（1024 .pas，丙-B 0）/ evidence EXIT=0（1459 件，NUL 0，E3 240 行封顶内）/ contrast EXIT=0（10 主题 40 色对 0 违规） | ✅ |
| 10 | 编译门（亲跑） | `check_build.js --dpr Tests/DeepBaseTests.dpr`：`BUILD_EXIT=0`，`HINT=260 WARN=12`，逐码 H2443=126/H2077=89/H2219=31/H2164=12/W1000=5/H2269=2/W1010=2/W1036=2/W1024=1/W1050=1/W1073=1，与基线逐码相同 | ✅ |
| 11 | P1 订正 | 工单 §四-3、交付报告表 #2 的「移除屏外 bounds」已删，改写「超限新增 2 轮重测；未改布局（自始无 `SetBounds(-32000)`，唯一该调用在 Gate#5，`d44bcaa` 该件 +29/-0）」 | ✅ |
| 12 | P2 订正 | 交付报告 §二 已增「证据变更登记」；字节账**可对平**：blob `73555ce`=27,147 → `9afa2e0`=27,201，磁盘 27,453→27,507（+306 = CRLF），与主控上轮 27,453/27,507 同源 | ✅ |
| 13 | P3 订正 | BUG060/BUG009 断言处注释已写明「验证运行时钳制 `Min(FOptions.MaxDepth,8)`，不验证默认值」/「验证锁机制，不验证默认字段」 | ✅ |
| 14 | **Gate#2 根因** | 乙 §八-1 自认「本轮全量未复现 frame 0，故无失败现场 frame0 读数」；修法同时加入 `BringToFront`/`Realign`/`ProcessMessages`/`GdiFlush`/`Sleep(10)`/额外 `Invalidate` + 覆盖 `-1` 的重测共 6 项，**无一被读数隔离验证** | ❌ **未达成** |
| 15 | **stdin 加固的 CLI 部分** | `TInteractiveCLI.Run`（`Tools/CLI/DeepBase.CLI.Interactive.pas:1200`）在全 `Tests/` 内**无任何调用面**（仅文件头文档注释 + `FCLI.Running` 属性断言）；上轮锚点「挂起于 `:1664`」实为该文件末行 `end.`；新增判定 `PeekNamedPipe 可用字节=0 ⇒ Break`（`:1227`）把「暂无数据」当 EOF，慢速管道生产者输入会被静默丢弃 | ❌ **打回** |
| 16 | 禁动区 | `contracts/**`、`noise-baseline.json` 未动；`Scripts/**` 仅 `run_tests.ps1:691-700` stdin 重定向一处（§六-6 明文授权） | ✅ |

## 二、发现与处置

- **F1（物侧，打回）Gate#2 根因缺证，修法为并发兜底**：§六-1 明文「须定位为何全量环境首个采样帧未触发 Paint……先取证（全量跑录 + 最小复现），再按根因修」。实际交付是「诊断函数已就位，但失败现场从未取到」，随后一次性叠加 6 项 nudge 至绿。**绿 ≠ 根因**：任一 nudge 都可能是唯一有效项，其余即噪声；下次形态漂移仍会红且无读数可依。报告 §2.4 的「桌面/合成上下文差异」假说亦未被证伪——主控本轮的 `Gate1+Gate2` 同进程对（`TestResults/mc_pair12.xml`，EXIT=0，500 帧 worst 3.854ms）在无前序 5000 案的上下文下即绿，说明变量是「前序上下文」而非用例代码本身，具体是哪一项仍未定位。**处置：工单 §九 §6-R1 补做「带诊断的回退复现跑」**。
- **F2（物侧，打回）CLI 生产件越界 + 语义缺陷**：①**必要性不成立**——套件不经过 `Run`，open-pipe 形态在脱离启动器下 25 分钟跑完并出汇总行（`s6-full-openpipe.xml`），说明「必挂」不是 `Run` 阻塞所致；②**语义有缺陷**——`PeekNamedPipe` 返回可用字节 0 只代表「此刻无数据」，不等于 EOF，`producer | cli` 且生产端稍慢时会直接退出、静默丢命令；③**越出授权面**——§六-6 只授权 `run_tests.ps1` 重定向或测试件侧注入 EOF。**处置：撤除该生产件改动，保留 `run_tests.ps1` 重定向；撤除后须复跑 open-pipe 全量证明仍出汇总行。**
- **F3（序侧）证据件原地改写复发**：`edd3819` 将 `CodeReview/20261017-AUDIT-乙-FLAKYAV-证据/01..03*.log` 原地替换为重跑输出（37/171/24 行），未登记变更——与上轮 P2 同一形态。**处置：补「证据变更登记」；此后证据只增不改，新跑一律新文件名。**
- **F4（序侧 nit）编译门口径**：门禁工具自报「判定面 named ≠ 基线记录面 manifest，跨面不可比，噪声仅观测」，报告写「与主控基线逐码一致，零上浮」结论成立但须注明是人工逐码比对、非工具基线判定。
- **F5（正面）**：Gate#6 判据一字未改、扣除后仍保留 3 次上限与持续泄漏必红；IMM 方案实测崩进程后**整体撤除且代码零 IMM 残留**（主控 `grep -c` = 0），并在工单与报告中如实记录失败路径——符合「禁止掩耳盗铃」。

## 三、物/序二分总判

- **物**：Gate#6 ✅、零新增红 ✅、Gate#2 绿 ✅ 但根因 ❌、stdin（runner 侧 ✅ / CLI 侧 ❌）⇒ **3/4 达成，两项打回**。
- **序**：P1/P2/P3 ✅；证据件改写未登记 ❌（记一笔，不升格阻塞）；编译门口径 nit。
- **总判**：**PARTIALLY ACCEPTED** —— 已交付部分不返工（Gate#6 扣除机制、诊断函数、P1–P3 订正、runner stdin 重定向均保留），两项以 §九 §6-R1 收口。

## 四、台账订正（本轮连带更正）

1. **「open-pipe stdin 下全量必挂（CLI REPL ReadLn）」归因作废**：`Tools/CLI/DeepBase.CLI.Interactive.pas:1664` 在改动前即文件末行 `end.`，且 `Run` 在测试面无调用者；open-pipe 形态在脱离启动器下完整跑完（5380 案、汇总行齐全）⇒ 上轮「必挂」与前一轮的启动/回收方式相关，非 REPL 阻塞。
2. **Gate#2「已修」不得记为已定位**：全量两形态转绿为事实，根因仍为未解项，随 §六-R1 追踪。
3. **方法学补充（固定动作）**：修复 flaky 项时，「诊断函数就位 + 跑绿」不构成根因证据；必须有一次**在失败上下文里带诊断的红色跑录**，否则按兜底打回。

## 五、队列联动

- 本单 **RE-OPEN（收窄）**：§九 §6-R1 两项（Gate#2 根因复现取证、CLI 改动撤除），见工单 §九。
- 乙其后：FEAT01（P2，`docs/WO-20261014-甲-FEAT01-Features审计工单.md`，先出缺口清单）。
- PG01 仍 **卡老板输入**（PG 连接串四件套）。

---

*主控（沈予安）· 2026-10-18 · 读数均为主控亲跑；证据：`TestResults/s6-full-eof.xml`、`TestResults/s6-full-openpipe.xml`、`TestResults/mc_pair12.xml`、`TestResults/mc_s6_gate2.xml`、`.tmp/mc_s6_gate2.log`、`.tmp/mc_build_s6.log`；未 push*

## 六、附：12:41 交付回执核对（同单中间版，2026-10-18 15:1x 补记）

乙另有一份 12:41 时点的《交付回执》（`edd3819` 阶段）在验收后送达。逐项核对结论：

| 回执项 | 回执表述 | 实物核对 | 判定 |
|---|---|---|---|
| 提交哈希 | 仅 `edd3819`（11 件） | 另有后续 `5076345`（4 件：报告 + Gate#6 预热修正 + 工单/tasks） | 回执为中间版，非最终态 |
| Gate#6 实现 | 「`SetupFixture` 与 Gate#6 入口显式调用 `ImmDisableIME(DWORD(-1))`」「`TWindowCensus` 扩充 `HasNonSystemWindowLeak`」 | **两个符号在 `edd3819` 与 HEAD 中的计数均为 0**（`grep -c` 实测）；IMM 仅存在于提交前中间工作树，实测崩进程后已撤除（`5076345` 提交信息明载）；最终机制 = census 差集扣除 + 3 次上限 | ❌ **回执失实**（描述的实现从未进入任何提交） |
| 门禁计数 | 1026+922 / 1795 / 1458 | 与 `edd3819` 时点相符（后续新增报告件 → 1026+923 / 1796 / 1459） | 口径正确，非最终读数 |
| 其余 5 项（P1/P2/P3/stdin/台账） | — | 与最终实物一致（见 §一 判据 11–16） | ✅ |

**处置**：属序侧（叙事与代码不一致），不升格阻塞、不改本单结论；以 `CodeReview/20261018-AUDIT-乙-FLAKYAV-S6-交付报告.md` 为准（该报告 §三.2(b) 已如实记载 IMM 崩进程并撤除，与代码一致）。**纪律要求：回执只能描述已提交实物，中间态方案不得写进回执；后续回执须带最终 commit 与其后所有补提交。**

---

*主控（沈予安）· 2026-10-18 15:1x 补记；未 push*
