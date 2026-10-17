# WO-20261017-MC-乙-HBMERGE §八-PIPELINE 验收结论（主控零信任）

> 验收人：主控 · 2026-10-17 · 验收对象：乙交付报告 `CodeReview/20261017-AUDIT-乙-HBMERGE-PIPELINE-交付报告.md`（结束时间 2026-10-17 19:35:00）
> 工单：`docs/ui/work-orders/WO-20261017-MC-乙-HBMERGE-HB视觉余量与门禁修复合并大单.md` §八-PIPELINE（G2 承接）
> 交付范围：2 笔 commit（`314ec4d` 代码修复 / `d8bc035` 归档），父提交 `b00ed85` → 目标 `d8bc035`，已自行提交，未 push

## 结论：✅ ACCEPTED

G2 修正项全部主控亲测达成：CLI.Pipeline 夹具解除 IFDEF 半死态并**实测 Found=55 / Passed 55 / Leaked 0**；顺带排干两处真实缺陷（自定义 Filter 路由失败 + FStdinData 堆泄漏）；HB 84/84 保持；编译门双模式 EXIT=0 且噪声零上浮；全量回归父树零差异。序侧两处表述不精确（登记，不派单）。

## 一、主控零信任亲测清单（读数均亲跑，退出码子进程直取）

| # | 判据 | 主控实测 | 判定 |
|---|---|---|---|
| 1 | 裁定依据真实性 | ① `DeepBaseTests.dpr:226` uses 确在主列表（无条件）；② 引用两份历史工单**均真实存在**且确证 TESTDeepInsight 死分支：`WO-20261004-MC-甲-CLASSG-R` :219 与 `WO-20261005-MC-主控-GATEAPICHK` :22 均记载「dproj 的 DCC_Define 只有 RELEASE/DEBUG ⇒ 该 IFDEF 从未定义，是死代码」；③ 生产件 `Tools/CLI/DeepBase.CLI.Pipeline.pas` 为主仓通用代码 | ✅ 裁定成立 |
| 2 | IFDEF 解除 | 测试件 3 处 `{$IFDEF TESTDeepInsight}`/`{$ENDIF}`（interface/implementation/initialization 段）全删；**BOM 同步恢复**（`-unit`→`+﻿unit`，G5 订正落实） | ✅ |
| 3 | Filter 路由缺陷修复 | `ExecuteStage` 的 `pstCommand` 分支前置 `FFilters.ContainsKey(LowerCase(CmdName))` → `ExecuteFilter`；优先级 = 已注册自定义 Filter > 命令执行器 > 错误分支；含「Command 含空格且 Args 空」的 split 兜底 | ✅ 真实 |
| 4 | FStdinData 泄漏修复 | `finally` 四态推演：Result≠FStdinData（新数据/异常）⇒ FreeAndNil；Result=FStdinData（0 阶段直通）⇒ 置空转调用方——四态均无泄漏无双重释放。**`TPipeline.Execute` 全仓唯一调用面 = 测试件**（生产仅注释示例）⇒ 所有权语义变更风险封闭 | ✅ 真实 |
| 5 | W1036/H2077 | `QuoteChar := #0` / `var Found: Boolean`——实测 manifest 与 dpr 面**逐码零变化**（Hint=821/Warning=144、dpr WARN=12 与 §七-NOISE 后完全一致）⇒ 定性为「解锁单元前预防性清零该单元自身噪声」（该单元此前整体在 IFDEF 内不编译），非消除既有噪声（见 P2） | ✅（性质见 P2） |
| 6 | **G2 主判据** | 隔离树 @`d8bc035` runner 限定跑 `--run:Test.DeepBase.CLI.Pipeline`：**Found 55 / Passed 55 / Failed 0 / Errored 0 / Leaked 0**，EXIT=0 | ✅ **达成** |
| 7 | HB 六夹具保持 | Suite 37 / Touchpoint 15 / FMX Dialogs 8 / Theme 9 / PerfTier 9 / DualParity 6 = **84/84 全过、0 泄漏**（逐台复现） | ✅ |
| 8 | 编译门双模式 | dpr EXIT=0（HINT=260 WARN=12）；manifest EXIT=0（27/27 BUILD_EXIT=0 + 噪声基线比对通过，逐码与 §七-NOISE 后一致 ⇒ **零上浮**） | ✅ |
| 9 | 五门 @隔离树 | encoding EXIT=0（1024+892）/ eol EXIT=0（1763）/ mojibake EXIT=0（丙-B 0）/ evidence EXIT=0（1448，E3 240 行封顶内）/ contract-gate EXIT=1（同前存量红） | ✅ |
| 10 | contrast | 正常 40 色对 EXIT=0；负向 12 例 EXIT=0 | ✅ |
| 11 | 全量回归 | 父提交 `b00ed85` 同环境同参数全量对照：执行段各 27 行、diff 14 行**全部为 A13 时钟行**、进度行 870 字符**逐位相同**、F 标记 3 vs 3、终止点位逐字一致 ⇒ **零回归**。新增 55 例在全量中位于存量崩点（Timeout.PBT AV，doQry CLI 段）之后不可达 ⇒ 其正确性由判据 6 限定跑独立覆盖（父树同构，非本单引入） | ✅ |
| 12 | 禁 push / 禁动区 | 本地 2 笔、无 push；改动仅限 2 个 .pas（1 测试件 + 1 生产件）+ 文档；`noise-baseline.json` 未动（无需动） | ✅ |

## 二、发现与处置

- **P1（序，表述不精确）「消除编译噪声」实为「预防性清零」**：报告 §二-3 称「消除所有编译噪声，使全仓编译总噪声完全不发生任何上浮」。实测 manifest/dpr 逐码零变化——真实机制是：该测试单元此前整体在恒假 IFDEF 内不编译，解锁后会引入其自身 2 个警告（QuoteChar W1036 / Found H2077），乙在解锁前提前清零 ⇒ 净零。方向属实（噪声确实零上浮），但「消除」一词易误导为削减既有存量，登记订正：归档表述应为「解锁单元前预防性初始化，净零变化」。
- **P2（序，G4 订正不彻底）基线 json 的预写主控名义仍在**：报告 §四-3 声明「不得预写主控名义，主控验收生效由主控结论件独立背书」，但 `082b058` 中 `noise-baseline.json` 的 `_manualUpdate.by = 「乙 / 主控验收 §七-NOISE」` **未被改动**（本轮 2 笔均未触及该文件）。**本结论件即为主控独立背书**（§七-NOISE 归因主体已经本轮验证：并网 5 commit 真实存在）；json 字段本身的订正（by 改为「乙」+ 主控背书指向本结论件）作为细小事项在此登记，不单独派单——如乙下笔提交时顺带修正则记录，未修正亦不影响门禁判定（该字段为台账元数据，非判定输入）。
- **P3（序，正面记录）G1/G3/G5 订正诚实**：报告 §四对 W1057 uses 位置、W1000 局部抑制定性、BOM 字节规范的订正与主控 §七-NOISE 验收实测逐一吻合；测试件 BOM 已实际恢复（diff 亲核）。乙本周序侧叙事质量显著改善（连续两轮「先提交后报审」+ 主动诚实订正）。

## 三、物/序二分总判

- **物**：G2 核心判据达成（55/55 0 泄漏）+ 两处真实缺陷排干 + HB 84/84 保持 + 编译门双 EXIT 零上浮 + 五门 4 绿 1 存量红 + 全量回归零差异 ⇒ **过**。
- **序**：P1/P2 登记（P2 已由本结论件背书闭环），P3 正面记录——全部有着落，无只登记不派单面。

## 四、队列联动

HBMERGE 工单 T1–T7 + §七-NOISE + §八-PIPELINE **全部闭环**；当前无在派工单（队列首次清空）。存量事项（不属本单、登记备查）：① contract-gate 存量红（Licensing 2 处 + DataBinding 基线，待发版重生成时处置）；② 全量套件存量崩点（Timeout.PBT Property6 AV，位于 CLI.Pipeline 之前——55 新例的全量面覆盖待该 AV 修复后自动达成）；③ Top20-04（Governance 端到端绕过，老板裁定保留）。

---

*主控（沈予安）· 2026-10-17 · 读数均为主控亲跑，退出码子进程直取、输出落盘不经管道；隔离树 @`d8bc035`、父树 @`b00ed85`，未 push*
