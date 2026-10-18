# WO-20261017-MC-乙-FLAKYAV §九 §6-R1 · 交付报告

> 开发：乙 · 2026-10-18 · 工单 `docs/ui/work-orders/WO-20261017-MC-乙-FLAKYAV-存量崩点与flaky收口.md` §八/§九
> 主控验收依据：`CodeReview/20261018-AUDIT-主控-乙-FLAKYAV-S6-验收结论.md`
> 结论：**B-2/B-3 达成；B-1 的「红色现场」判据未达成**（两形态全量 + 隔离跑均未复现，如实报卡点，不预写根因）。

## 一、判据达成总表

| # | 判据（§九） | 结果 | 读数/说明 |
|---|---|---|---|
| ① | 有一次**红色现场**的 frame0 诊断读数落盘，根因结论与读数一致 | ❌ **未达成** | 撤除全部 nudge 后，EOF 全量、open-pipe 全量、隔离跑三次均绿；`diag frame0` 分支 0 次触发（探针保留，下次自然复现即落盘） |
| ② | 修后 EOF + open-pipe 两形态全量出完整汇总行，Gate#2/Gate#6/BUG 四组全绿、红集合不超基线 40 | ✅ | 两形态均 `Found 5384 / Ignored 36 / Passed 5308 / Failed 10 / Errored 30 / Leaked 0`；红集合 40，与基线**逐项相等**（`new-vs-baseline=∅`，两形态互差 `∅`） |
| ③ | CLI 生产件零残留，撤除后 open-pipe 全量仍出汇总行 | ✅ | 文件与 `47f05f2` **零 diff**；`PeekNamedPipe`/`Winapi.Windows`/`Eof` 跳出 grep=0；open-pipe 全量完整跑完 |
| ④ | 五门 + 编译门不回退 | ✅ | 见 §六（干净 worktree @ 本提交） |
| ⑤ | 原子提交、禁 push | ✅ | 见 §七 |

## 二、B-1 Gate#2：撤除 nudge + 取证跑

### 2.1 定位与撤除范围

- `Tests/Test.DeepBase.HB.Benchmark.pas:801`（`Gate2_DataGrid_100kScroll_AllFramesUnder16_6ms`）
- 撤除的 6 项 nudge：`Form.BringToFront`、`Form.Realign`、show 后 `Application.ProcessMessages`+`GdiFlush`、预热后 `ProcessMessages/GdiFlush/Sleep(10)` 沉降块、采样帧额外 `Grid.Invalidate`、覆盖 `LastPaintMs<0` 的 2 轮重测（重测条件恢复为仅 `>16.6ms`）。
- 保留：`DescribeWindowState`（`:554`）、入口诊断行、首个未绘制帧的两条只读探针（`UpdateWindow(form)` 前后 update rect + paints 增量；`RedrawWindow(grid, INVALIDATE|UPDATENOW)` paints 增量）。
- 采样判据恢复原文：`LastPaintMs := -1; ScrollToRow; Update;` 单次；`<0` 直接断言；阈值 `<=16.6ms` 未动。

### 2.2 三次跑读数

| 跑 | 形态 | 结果 | Gate#2 读数 | frame0 诊断 |
|---|---|---|---|---|
| `s6r1-gate2-repro`（16:00 起） | EOF stdin 全量 | 绿 | Frames 500 / Worst **2.160 ms** / P95 1.664 ms | **未触发** |
| `s6r1-openpipe-final`（17:02 起） | open-pipe 全量 | 绿 | Frames 500 / Worst **5.080 ms** / P95 0.961 ms | **未触发** |
| `s6r1-gate2-isolated` | 隔离 | 绿 | Frames 500 / Worst **5.008 ms** / P95 1.699 ms | **未触发** |

入口诊断（三次一致，仅句柄/坐标不同）：

```
phase=after-show | form vis=True showing=True iswin=True isvis=True wsvis=True iconic=False enabled=True ... upd=False upr=(0,0)-(0,0) 0x0
| grid alloc=True vis=True showing=True isvis=True wsvis=True ... upd=False upr=(0,0)-(0,0) 0x0 paints=1 formupdnow=False
| app modal=0 term=False forms=0 activeform=<nil> fg=<0 in open-pipe runs> desktop=Default wstation=WinSta0
```

关键新读数：
1. 入口 `grid paints=1` —— 网格在 `Form.Show` 阶段已真实绘制过一次，采样首帧不是进程首绘。
2. open-pipe 两次全量里 `fg=0000000000000000/pid0`（**无前台窗口**）仍 500/500 帧全部绘制 ⇒ 绘制不依赖前台/焦点。
3. `upd=False`、`upr` 空是「此刻无待处理 update region」的正常快照；采样帧内 `ScrollToRow` 自己产生 invalidate，无法从入口快照外推。

### 2.3 结论（按 §九 互斥项）

- (a)/(b)/(c) **均无现场可依**：没有一次 `LastPaintMs<0`，两条探针从未触发，不能声称 update region 为空、也不能声称 `UpdateWindow` 不送 WM_PAINT。
- 按 **(d) 以上皆非** 记录：新读数（入口 paints=1、无前台仍全帧绘制）+ 新假说——**历史红点不是采样路径的确定性缺陷**，更像外部执行环境的瞬时消息/绘制饥饿；6 项 nudge 与「红色消失」无因果证据（撤除后同样绿）。
- **修法：除撤除 nudge 外零改动**。没有任何读数支持额外代码改动，故不引入新机制（避免再次「绿了但不知道为什么绿」）。

### 2.4 证据

- `TestResults/s6r1-gate2-repro.xml` + `.tmp/s6r1-gate2-repro.log`（EOF 全量，红色现场**未取到**）
- `TestResults/s6r1-openpipe-final.xml` + `.tmp/s6r1-openpipe-final.log`（open-pipe 全量）
- `TestResults/s6r1-gate2-isolated.xml` + `.tmp/s6r1-gate2-isolated.log`（隔离）
- 过程件：`TestResults/s6r1-full-openpipe.xml` + `.tmp/s6r1-full-openpipe.log`（首次 open-pipe，含外部污染红，见 §五-注）

## 三、B-2 CLI 生产件撤除

- 定位：`Tools/CLI/DeepBase.CLI.Interactive.pas`
- 撤除内容：`uses Winapi.Windows`、`Run` 内 `if Eof then Break`、`GetFileType/PeekNamedPipe` 跳出块。
- 验证：`git diff 47f05f2 -- <file>` 为空（零 diff）；`grep -c "PeekNamedPipe\|Winapi.Windows"` = **0**；`grep -n "if Eof then"` = 空。
- 保留：`Scripts/run_tests.ps1:691-700` 空文件重定向 stdin（未改）。
- open-pipe 全量（`tail -f /dev/null | exe`，stdin 管道常开）完整跑完并出汇总行 ⇒ 「必挂」归因最终验证成立：**挂起与 CLI REPL 无关**。

## 四、B-3 证据变更登记（补登记 `edd3819`）

| 证据件 | 变更 | 前 → 后（`wc -l`） | 原因/范围 |
|---|---|---|---|
| `CodeReview/20261017-AUDIT-乙-FLAKYAV-证据/01-post-fix-4items-run.log` | 原地替换 | 48 → 49 | S6 修复后重跑输出覆盖旧输出；全文 3 件，未保留原件 |
| `.../02-post-fix-hb-5passes.log` | 原地替换 | 260 → 253 | 同上 |
| `.../03-post-fix-gates.log` | 原地替换 | 265 → 259 | 同上 |

- 性质：序侧违规（证据应只增不改）；本次仅补登记，不回滚（原件已在 `edd3819` 丢失，`edd3819^` 仍可从 git 取回）。
- 口径说明：主控结论中的「37/171/24 行」与上表 `wc -l` 不同基（疑为非空行/差异行口径）；本表以 `git show <rev>:<path> | wc -l` 为准。
- 此后规则：证据只增不改，新跑一律新文件名（本单 `s6r1-*` 均为新文件）。

## 五、全量读数与红集合

| 跑 | 形态 | Found | Ignored | Passed | Failed | Errored | Leaked | Gate#2 | Gate#6 |
|---|---|---|---|---|---|---|---|---|---|
| `s6r1-gate2-repro` | EOF | 5384 | 36 | 5308 | 10 | 30 | 0 | 绿 2.160ms | 绿（round1/2 各丢弃 1 次后重测 36→36/35→35、36→34） |
| `s6r1-openpipe-final` | open-pipe | 5384 | 36 | 5308 | 10 | 30 | 0 | 绿 5.080ms | 绿（36→36/31→31） |

- Found 5384 = 基线 5380 + 本日 PG01 新增 4 例（CR-003 2 + CR-014 2）；Ignored 36 = 基线 45 − 9（DoQry PG 撤静态 `[Ignore]` 后改为运行时探测，无库时计 Passed）。
- 红集合：40，与基线 `s6-full-eof.xml` **逐项相等**；EOF↔open-pipe 互差为空；无 BUG 组红、无 Gate#2/#6 红。
- 注：首次 open-pipe（`s6r1-full-openpipe`）出现第 41 红 `SourceDirectories_DoNotContainDcuArtifacts`，归因为**外部并发编译**在 16:23:33 向 `Core/` 落了 66 个 `.dcu`（本套件无任何测试调用编译器，grep 佐证）；清理后单跑该用例 1/1 通过，随后重跑得干净的 `s6r1-openpipe-final`。该次运行仅作过程件保留。

## 六、门禁（干净 worktree @ 本提交）

| 门 | 读数 | EXIT |
|---|---|---|
| 编译门 | `BUILD_EXIT=0`；`Hint=260 Warning=12`；按码 `H2443=126,H2077=89,H2219=31,H2164=12,W1000=5,H2269=2,W1010=2,W1036=2,W1024=1,W1050=1,W1073=1` | 0 |
| 编码门 | 1024 `.pas` + 903 扩展面 | 0 |
| 行尾门 | 1774 文件 | 0 |
| 丙类损坏门 | 1024 `.pas`，丙-B 0 | 0 |
| 证据编码门 | 1461 件，NUL 0，E3 240 行 | 0 |
| 对比度门 | 10 主题 40 色对，0 违规 | 0 |

> 主树跑门禁时受并行会话未跟踪文件干扰（`Tests/Probes/HB-CapabilityProbe/*.dpr` 触发编译门 fail-closed；未跟踪 `docs/HB-…核对要求-20261018.md` 触发 eol L2），故以本提交的隔离 worktree 读数为准。

## 七、提交

- 单笔原子提交（显式 pathspec），未 push。
- 禁动区：`contracts/**`、`09_工程脚本/build-gate/noise-baseline.json` 未动；`Scripts/**` 零改动。

## 八、遗留

1. **Gate#2 根因仍未定位**：需要一次自然复现的红色跑录（探针已保留并会在 `LastPaintMs<0` 时自动打印 `diag frame0` + 两条探针读数）。本单三次跑均未复现，无法在 (a)/(b)/(c) 中择一，按 (d) 记录。
2. 外部并发会话会在本工作树生成未跟踪文件（`Tests/Probes/**`、`docs/HB-*`）并偶发向源码目录落 `.dcu`；已清理 `.dcu`，未跟踪件未动。
3. PG01 的 9 个 DoQry PG 用例现为运行时探测：全量口径 `Ignored 45→36 / Passed +9`，已在 PG01 报告中登记。
