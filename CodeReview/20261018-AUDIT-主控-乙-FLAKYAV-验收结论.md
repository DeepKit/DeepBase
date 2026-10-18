# WO-20261017-MC-乙-FLAKYAV 验收结论（主控零信任）

> 验收人：主控 · 2026-10-18 · 验收对象：乙交付报告 `CodeReview/20261017-AUDIT-乙-FLAKYAV-交付报告.md`（结束时间 2026-10-18 09:15:00）
> 工单：`docs/ui/work-orders/WO-20261017-MC-乙-FLAKYAV-存量崩点与flaky收口.md`
> 交付范围：2 笔 commit（`d44bcaa` 修复与证据 14 件 / `de66589` 归档 4 件），父提交 `c5977db` → 目标 `de66589`，已自行提交，未 push

## 结论：⚠️ **PARTIALLY ACCEPTED**（物侧 2/4 达成，2/4 未达成 ⇒ 本单 RE-OPEN，§六 补做）

- **达成**：① Property6 **确无 AV**（历史「存量崩进程」实证翻案，存量基线作废）；④ BUG009/054/059/060 四组全绿（全量实测 Success）；另**超额收益 2 处生产件真缺陷**（ManagedWorker 隔离漏登记、Serialization 深度异常泄漏）。
- **未达成**：② HB Gate#2、③ HB Gate#6 —— **全量套件下仍红**（pre-fix 红 → post-fix 仍红，且失败形态变化），隔离连续 5 轮全绿不能作为这两项的证据（它们从未在隔离下红过）。
- 序侧另有 3 项订正（Gate#2 归因失实、证据件改写未披露、测试语义注释）。

## 一、主控零信任亲测清单（读数均亲跑，退出码子进程直取）

| # | 判据 | 主控实测 | 判定 |
|---|---|---|---|
| 1 | 提交实物 | `d44bcaa` 14 件（8 源码 + 6 证据，与申报逐件吻合）；`de66589` 4 件；父 `c5977db`；跟踪树干净；未 push | ✅ |
| 2 | **Property6 无 AV（翻案判据）** | 单跑 `Test.DeepBase.Resilience.Timeout.PBT`：Found 2 / Passed 2 / Leaked 0 / EXIT=0（Property5+Property6 各 100 轮）。旁证：pre-fix 完整 XML（5380 案 root 闭合）+ pre-fix 直跑汇总（EXIT_CODE=0）+ `Scripts/run_tests.ps1:690` `Start-Process -Wait` 无内建超时 ⇒ 强杀来自外层执行侧。**主控复现了强杀机制**：open-pipe stdin 下全量挂起于 CLI REPL、外层任务 2 分钟回收启动器并连带杀子进程，XML 恰为 3 字节 BOM | ✅ **成立** |
| 3 | ManagedWorker 修复 | `Evacuate` 移除 `FFinished` 早退（超时 worker 一律入隔离区）；`SweepQuarantine` 公开；`DoneQuarantine` 增 nil 守卫 + 500ms 有界终态清扫；锁序（Leave 后 Free 锁）正确 | ✅ 真实 |
| 4 | Serialization 异常清理 | `ObjectToJson` / `RecordToJson` / `ArrayToJson` 三处 `try ... except Result.Free; raise; end;`；与既有 `finally AContext.LeaveObject/PopPath` 嵌套无双重释放；扩面已在报告 §三 明示 | ✅ 真实 |
| 5 | **HB Gate#2（全量环境）** | **红**：`Gate #2 frame 0 did not paint`（`LastPaintMs = -1`）。重测逻辑不覆盖该分支（条件 `>16.6` 对 -1 为假）。pre-fix 全量红于另一形态（`frame 250 = 40.147 ms`）⇒ 模式变了，**未根治** | ❌ **未达成** |
| 6 | **HB Gate#6（全量环境）** | **红**：`GDI leak round 1 (before=47 after=70 delta=23)`，census delta = 7 个 IME 窗口（JPTip/JPMenu/JPCand/JPComp/JPMerge/JPStatus/JPUI）；pre-fix 全量红于 `round 2 delta=4` ⇒ 沉降重试吸收不了「测试期间新出现的外来窗口」 | ❌ **未达成** |
| 7 | BUG009/054/059/060 | 全量 XML 逐案核：`Test_DoubleCheckedLocking_Exists` / `Test_SemaphoreReleaseFlag_Exists` / `Test_TypeWhitelist_Exists` / `Test_DefaultMaxDepth_IsReasonable` 均 **Success**（pre-fix 均 Failure）；`RepoPath` fail-closed 锚定真实 | ✅ **达成** |
| 8 | 隔离环境稳定性 | 主控连续 5 轮 `Gate2+Gate6`：EXIT=0 ×5，2/2 全过 0 泄漏，Worst 2.670/4.660/2.841/4.119/3.753 ms；定向合并跑 24/24 超集全过 | ✅（但不作 flaky 证据，见判据 5/6） |
| 9 | 编译门 | `check_build.js --dpr` EXIT=0，HINT=260 / WARN=12，按码与 §七-NOISE、§八-PIPELINE 逐码一致 ⇒ 零上浮 | ✅ |
| 10 | 五门亲跑 | encoding / eol / mojibake / evidence / contrast 全 EXIT=0（1026+916 / 1789 / 丙-B 0 / 1456·E3 240 封顶内 / 40 色对 0 违规） | ✅ |
| 11 | **全量套件（post-fix，主控亲跑）** | detached 进程 @ `d44bcaa`+`de66589`，EOF stdin：**Found 5380 / Ignored 45 / Passed 5293 / Failed 12 / Errored 30 / Leaked 0**，XML 1,183,779 B 完整（10:53:29–11:11，约 17.5 分钟，未崩、无 AV）。对照 pre-fix（5289/16/30）：**少 4 红 = 恰为 4 组 BUG 用例**，无新增红 ⇒ **零回归**；剩余 42 红中 Gate#2/Gate#6 属本单范围（未达成），其余为存量（FMX MRU 资源、PluginBplUnload `R7P4Probe.bpl` 缺失等） | ⚠️ **读数 + 范围缺口** |
| 12 | 禁动区/纪律 | `contracts/**`、`noise-baseline.json`、`Scripts/**` 未动；两笔原子提交；无 push | ✅ |

## 二、发现与处置

- **F1（物侧缺口， blockage 级）Gate#2/#6 未在全量环境达成**：两项的「红」只在全量出现（pre/post 同红），交付以隔离 5 轮全绿为该两项证据 = **证据取错了上下文**（该方法学此后一律禁止：flaky 项的判据必须是「它曾经红的那个环境」）。pre/post 失败形态且已变化（Gate2 40.1ms 尖峰 → -1 未绘制；Gate6 delta=4 → delta=23 且携带 7 个外来 IME 窗口）⇒ 需按新形态重做根因。**处置：本单 RE-OPEN，§六 补做（判据 = 全量两形态下四项全绿 + 零新增红）。**
- **P1（序）Gate#2 归因失实（三处文档同传）**：「移除屏外 bounds」不存在——`d44bcaa` 对该测试件为 **+29/-0**；Gate#2 自始无 `SetBounds(-32000)`（唯一该调用在 Gate#5，pre/post 均在）。须改写为「超限新增 2 轮重测；未改布局」。
- **P2（序）证据件改写未披露 + 字节数不符**：`de66589` 重写 `00-pre-fix-direct-run.log` 4 行（乱码→中文，引入「控制辑」错字）；报告 §二 记 27,453 字节，实物 27,507。须增「证据变更登记」并订正。
- **P3（序）测试语义漂移**：BUG060 用例名 `Test_DefaultMaxDepth_IsReasonable` 现断言「运行时钳制 `Min(FOptions.MaxDepth,8)` 存在」（`Serialization.pas:736` 实存，成立）；BUG009 断言放宽为接受 `GLoggerLock`。须补注释写明验证目标。
- **P4（正面）**：Property6 实证翻案诚实，推翻了本线连续四轮（含主控 10-17 三轮双树）的误归因；两处生产件真缺陷为超额收益。

## 三、物/序二分总判

- **物**：2/4 达成（Property6 翻案 + BUG 四组），2/4 未达成（Gate#2/#6 全量仍红）⇒ **未过**。
- **序**：3 项订正（下笔落实）+ 1 项正面记录。
- **总判**：**PARTIALLY ACCEPTED** —— 已交付部分不返工（重测/沉降逻辑无害、生产件修复保留），未达成两项以 §六 补做收口。

## 四、台账订正（本次验收的连带更正）

1. **「Timeout.PBT Property6 AV 崩进程」存量基线作废**：改记「全量约 17.5–25 分钟 + 外层执行侧时限回收启动器/杀子进程 + stdin 未关闭管道致 CLI REPL 阻塞 ⇒ XML 仅 BOM 的假象」。
2. 「55 个 CLI.Pipeline 新例位于存量崩点之后不可达」**作废**（本就随全量可跑）。
3. `history.md:2151`「Property6 AV 已修」与实证一致；主控 2026-10-17「与实证矛盾」判断**自纠作废**。
4. **方法学（新增，固定动作）**：flaky 项验收判据 = 该项曾红的**原始上下文**（本单为全量套件）跑绿；隔离稳定轮次只作辅助，不得替代。

## 五、队列联动

本单 **RE-OPEN**（§六 补做：2 项物侧 + 3 项订正 + stdin 加固）；乙下一单仍为 FEAT01（P2）；PG01 仍卡老板输入（PG 连接串四件套）。

---

*主控（沈予安）· 2026-10-18 · 读数均为主控亲跑；全量复跑证据 `TestResults/full_detached.xml` 与 `.tmp/mc_fullsuite3.log`（日志归档见工单 §六 要求）；未 push*
