# WO-20261017-MC-乙-FLAKYAV：存量崩点与 flaky 项收口（主控派单 · P1）

**单号**：`WO-20261017-MC-乙-FLAKYAV`
**派单**：主控（2026-10-17，HBMERGE 全单闭环后队列空闲，同轮派生）
**承接**：唯一开发乙
**优先级**：**P1**（全量 Unit 套件现存崩进程，主套件即红——每一轮验收的全量回归判据都绕不开它）
**来源**：tasks.md「登记债务」§新增 flaky/AV 未定位行（原记「甲乙两单均未覆盖，待下批」——下批即本批）；F2（`WO-20261002-MC-甲-F2`）之后 Property6 AV 仍复现（history.md:2151 称已修与实证矛盾，以实证为准，见下）

## 〇、先取证后修（DA-131B 教训，硬性）

动代码前必须先在隔离 `--detach` 工作树 @ 当前 HEAD 留档当前红读数（跑录 + 退出码 + XML 状态），未留档不得动手。

## 一、范围（四项，按优先级）

| # | 项 | 性质 | 实证锚点 |
|---|---|---|---|
| 1 | `Timeout.PBT Property6` 空指针 AV（疑 ASLR） | **存量崩进程**——全量 Unit 套件跑到 doQry CLI 交互测试段后进程终止（EXIT=1、DUnitX 无汇总行、XML 仅 BOM），2026-10-17 四轮双树对照（A11YGATE/TOUCHPOINT/HBMERGE/PIPELINE 父树与目标树）均同形态复现 | tasks.md:25；本批须先定位崩点确切测试与调用栈 |
| 2 | HB Gate#2 帧预算 flaky | 偶发红，阈值/计时源不稳 | tasks.md:25；FEAT01 门禁白名单同列 |
| 3 | HB Gate#6 句柄 flaky | 偶发红 | 同上 |
| 4 | `BUG009/054/059/060 _Exists` flaky | 偶发红 | 同上 |

**授权面**：`Tests/**` 下上述四个测试件 + 其直接依赖的生产件（预期 `Core/DeepBase.Resilience.Timeout.pas`、`Core/DeepBase.ManagedWorker.pas`，与 F2 授权面同域；如实扩面须在报告中逐件说明）。
**禁动区**：`contracts/**`、`09_工程脚本/build-gate/noise-baseline.json`、`Scripts/**`；禁为让套件「变绿」而删/跳过用例（真修或显式登记二选一，禁静默弱化）。

## 二、工作要求

1. **崩点定位**：给出确切测试名、异常类、调用栈（跑录留档）；区分「Timeout.PBT AV」与「doQry CLI 段其他崩点」——实证段位与台账归因不一致时以实证重写台账，不得照抄。
2. **修复**：崩点按 fail-closed 修（nil 判空/生命周期/计时源择一，附回归用例）；flaky 项逐项归因（计时/句柄计数/文件系统竞态）后修或显式登记白名单化理由（白名单化也须给出连续观测证据，禁一言以蔽之）。
3. **证据**：隔离树 @ 新 commit 全量 Unit 套件跑出 **DUnitX 汇总行**（`total/failures/errors` 完整）且 EXIT=0；若仍有红，逐项归因表；flaky 项同参数**连续 5 次**全绿留档；父树（当前 HEAD）双树对照执行段 diff 唯一允许差异 = 时钟行。
4. **联动**：本单完工后 `tests.md` 两项待联调（CR-003/CR-014）不受影响（PG 真库线仍等老板连接串）；FEAT01 的门禁 flaky 白名单按本单结论收敛（修掉的项从白名单移除）。

## 三、验收判据（主控）

隔离树全量套件 DUnitX 汇总行出现 + failures/errors=0（或逐项归因入账）+ 双树对照零回归 + flaky 连续 5 次稳定；H15 一笔原子提交（先取证件可与修复分笔）；禁 push；报告列「项-定位-修法-证据」对照表，缺项不报审。

---

*主控（沈予安）· 2026-10-17 · 派生依据：HBMERGE 闭环后队列空闲 + tasks.md 待下批项转正；未 push*

## 四、乙交付（2026-10-18）

- **交付报告**：`CodeReview/20261017-AUDIT-乙-FLAKYAV-交付报告.md`
- **提交哈希**：`d44bcaa`（代码与证据原子提交）
- **交付状态**：完工待主控验收
- **要点**：
  1. 纪律 〇 取证留档完毕（`CodeReview/20261017-AUDIT-乙-FLAKYAV-证据/`）。
  2. 坐实 Property6 并非 AV 崩进程（历史 5380 案无换行缓冲+超时强杀假象），实测 100/100 全绿；顺带排查并修复 `Core/DeepBase.ManagedWorker.pas` 中 `Evacuate` 误早退漏隔离的真实竞态缺陷与内存泄漏隐患。
  3. HB Gate#2 移除屏外 bounds 触发正常 Paint 并支持多轮试算；HB Gate#6 增加基线沉降与 10 轮队列排空；两用例连续 5 轮全绿。
  4. BUG009/054/059/060 绝对路径锚定并修复 Core.Serialization 异常泄漏；15/15 用例全绿。
  5. 门禁全绿（BUILD_EXIT=0，编码/行尾/mojibake/证据编码/对比度全过）。
