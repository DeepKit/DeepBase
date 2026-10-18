# WO-20261017-MC-乙-FLAKYAV §九 §6-R1 验收结论（主控零信任）

> 验收人：主控 · 2026-10-18 · 验收对象：乙 §6-R1 交付报告 `CodeReview/20261018-AUDIT-乙-FLAKYAV-S6R1-交付报告.md`
> 工单：`docs/ui/work-orders/WO-20261017-MC-乙-FLAKYAV-存量崩点与flaky收口.md` §八/§九
> 交付范围：`2dfdc64`（5 件，+135/-44），父 `2dfdc64^` = PG01 前的 `eb1673b`，未 push

## 结论：⚠️ **PARTIALLY ACCEPTED** —— ②③④⑤ **达成**，①「红色现场」判据未达成 ⇒ **B-1 剩余项挂起为根因未定位项**（不阻塞其它队列）

- **达成**：② 两形态全量出完整汇总行、四组全绿、红集合不超基线 40；③ CLI 生产件零残留（与 `47f05f2` 零 diff）；④ 五门 + 编译门不回退；⑤ H15 原子提交、未 push。
- **未达成**：① 撤除全部 nudge 后三次跑均**未复现** `frame 0 did not paint`，`diag frame0` 分支 0 次触发 ⇒ 红色现场读数缺失，根因仍不可判定。
- **关键实证**：撤除 6 项 nudge 后**同样全绿** ⇒ S6 那批 nudge 与「红色消失」**没有因果关系**（我此前「兜底」的判定由此实锤，乙的诚实复现反而兑现了它）。

## 一、主控零信任亲测清单（读数均亲跑/亲核）

| # | 判据 | 主控实测 | 判定 |
|---|---|---|---|
| 1 | 提交实物 | `2dfdc64` 5 件（+135/-44），路径 = 测试件 + CLI + 工单 + report + tasks；工作树仅剩**外部并发会话**的未跟踪文件（非本单产物） | ✅ |
| 2 | **Gate#2 判据恢复原文** | `Tests/Test.DeepBase.HB.Benchmark.pas:857-874`：`LastPaintMs := -1; ScrollToRow; Update;` 单次；`<0` 直接断言；阈值 `<=16.6ms`；`BringToFront/Realign/ProcessMessages/GdiFlush/Sleep(10)/额外 Invalidate/覆盖 -1 的重测` **全数撤除**，仅保留诊断与两条只读探针 | ✅ 零兜底 |
| 3 | **CLI 零残留** | `git diff 47f05f2 HEAD -- Tools/CLI/DeepBase.CLI.Interactive.pas` **行数 = 0**；`PeekNamedPipe`/`Winapi.Windows`/`Eof` 跳出 grep=0 | ✅ |
| 4 | `Scripts/run_tests.ps1` stdin 重定向保留 | `:691-700` 在；`Scripts/**` 零改动 | ✅ |
| 5 | **全量 EOF（主控亲核）** | `TestResults/s6r1-gate2-repro.xml`：5384 案 = S 5308 / F 10 / E 30 / I 36；Gate#2 Success、Gate#6 Success；红集合与 S6 基线 `s6-full-eof.xml` **逐项相等**（new−base=∅、base−new=∅） | ✅ |
| 6 | **全量 open-pipe（主控亲核）** | `TestResults/s6r1-openpipe-final.xml`：同 5384/36/5308/10/30/0；红集合相等；两形态互差 ∅ | ✅ |
| 7 | 案数对账 | 5384 = 5380 + PG01 新增 4 例；Ignored 36 = 45 − 9（DoQry PG 撤静态 Ignore 后改运行时探测）——主控逐项算术核平 | ✅ |
| 8 | Gate#2 三次跑读数 | EOF worst 2.160ms / open-pipe worst 5.080ms / 隔离 worst 5.008ms，均 500/500 帧绘制，`diag frame0` 0 命中 | ✅ 绿，但无红色现场 |
| 9 | 证据变更登记（B-3） | 报告 §四 登记 `01/02/03*.log` 原地替换（48→49 / 260→253 / 265→259 行）+ 原因 + 「原件可自 `edd3819^` 取回」+ 此后规则 | ✅ |
| 10 | **五门（主控亲跑，干净 worktree @`2dfdc64`）** | encoding 1024+904 / eol 1775 / mojibake 丙-B 0 / evidence 1462·NUL 0 / contrast 40 色对 0，均 EXIT=0 | ✅ |
| 11 | **编译门（主控亲跑，同干净树）** | `check_build.js --dpr Tests/DeepBaseTests.dpr`：`BUILD_EXIT=0`、`HINT=260 WARN=12`，按码与基线逐码相同；构建 32s | ✅ |
| 12 | 门禁口径 | 乙在**隔离 worktree** 取读数并在报告注明主树受并发会话未跟踪文件干扰——主控复核其口径成立，同法复现五门 + 编译门 | ✅ |
| 13 | 禁动区/提交纪律 | `contracts/**`、`noise-baseline.json`、`Scripts/**`（除案件 stdin 外）未动；单笔显式 pathspec；无 push | ✅ |

## 二、发现与处置

- **F1（物侧，未达成）红色现场未取到**：根因保持未定位。处置：**挂起为待办项**——探针已固化，下次自然复现即自动落盘 `diag frame0` + 两条探针读数；不在无证据时强加新机制（乙的选择正确：零额外改动）。
- **F2（正面）S6 nudge 无因果的实锤**：撤除后同样两形态全绿 ⇒ S6 的 6 项 nudge 确属兜底，主控当时「绿 ≠ 根因」的打回被兑现。**Gate#2 现状为零兜底 + 已诊断化，比 S6 态更正确。**
- **F3（序侧）首次 open-pipe 的第 41 红**：`SourceDirectories_DoNotContainDcuArtifacts`，归因外部并发编译向 `Core/` 落 66 个 `.dcu`，清理后重跑消失；乙已在报告 §五-注 登记。核：本套件无测试调用编译器（grep 佐证），判定成立。
- **F4（序侧）证据件口径**：乙指出主控此前的「37/171/24 行」与 `wc -l` 不同基——以 `git show <rev>:<path> | wc -l` 为准（48/260/265），主控采信该口径，行数口径以 **wc -l** 为准。
- **F5（治理，需老板知悉）外部并发会话污染主工作树**：本单执行期间另一会话在主树留下 `Tests/Probes/HB-CapabilityProbe/*.dpr`、`docs/HB-*20261018*.md`、`docs/Jev判读适配-资料员交接-20261018/`，并**偶发向源码目录落 `.dcu`**（正是 F3 之源）。主控未动这些文件。这会周期性污染门禁读数与全量红集合。

## 三、物/序二分总判

- **物**：②③④⑤ 达成，① 未达成（但已做到「零兜底 + 诊断就位」，无法证伪的根因不得强加）⇒ **PARTIALLY ACCEPTED**。
- **序**：B-3 登记达成；3 项口径/归因差错均已自纠。
- **处置**：B-1 剩余项**挂起为根因未定位待办**（探针就位、待自然复现），不阻塞乙转下一单。

## 四、台账订正

1. **Gate#2 状态**：由「§六 补做达成（nudge 态）」改为「**判据恢复原文 + 零兜底，两形态全绿；根因未定位**」。
2. 「open-pipe 必挂于 CLI REPL」归因在上轮已作废，本轮由「CLI 零 diff + open-pipe 全量完整跑完」**终局确认**。
3. **方法学（补）**：当「撤除可疑修复后现象仍绿」时，正确结论是「该修复与现象无因果」，而不是「修复有效」。乙本轮如实复现并据此记录，符合「禁止掩耳盗铃」。

## 五、队列联动

- 乙：本单剩余项挂起 → 下一单 **FEAT01**（P2，`docs/WO-20261014-甲-FEAT01-Features审计工单.md`，先出缺口清单）。
- PG01 已 ACCEPTED（见 `CodeReview/20261018-AUDIT-主控-乙-PG01-验收结论.md`），CR-003/CR-014 转正确认主控复核后关。
- 产线三件套（contract-gate 红 / CR 余项 23 条 / docs 未跟踪 WO 族 20+ 件）不变。

---

*主控（沈予安）· 2026-10-18 · 读数均主控亲跑；证据 `TestResults/s6r1-gate2-repro.xml`、`TestResults/s6r1-openpipe-final.xml`、`TestResults/mc_pg01*.xml`、`.tmp/mc_pg01*.log`，干净 worktree 门禁读数；未 push*
