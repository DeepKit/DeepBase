# WO-20261201-010 · HB · 全量 Unit 6 条稳定失败清零与 TManagedWorker 根因工单

- 派单人：主控AI
- 下发时间：2026-12-01
- 前置：WO-20261201-009-R1 通过并由主控提交后开工
- 债务来源：`docs\debt.md` DEBT-20261201-009-001、DEBT-20261201-009-003
- 提交：HB 不 commit。
- 交付报告：`CodeReview\20261201-WO-20261201-010-HB-交付报告.md`

## 一、目标

全量 Unit 连续两轮 0 失败；`TManagedWorker` 的 idle Stop 问题有复现用例、有根因、有修复。

## 二、A 部分：6 条稳定失败

失败集合见 `CodeReview\20261201-WO-20261201-009-HB-证据\wo1201-009_run1_failset.txt`：

| 用例 | 条数 |
|---|---|
| `ConfigRegistrarDefaultModeA214`（FreshStore / TamperedMode / ExplicitObserve） | 3 |
| `EHAI.Conformance` HBV001 FreeInputTextEntry | 1 |
| `HB.Font` NoHardcodedSegoeUI_InVclHBUnits | 1 |
| `HB.Suite` Waterfall_FlatMode_HidesLevelBadge | 1 |

每一条按下面流程走，不许跳过：

1. 判定是**产品代码错**还是**用例过期**。判定依据写在报告里，要有源码行号或规范出处。
2. 产品代码错 → 修产品代码。
3. 用例过期 → 改用例，并在报告里写明它原本守的是哪条规范、规范何时变的。
4. 确实不该在本机跑的（例如依赖签名证书、依赖外部服务）→ 用显式的 `Skip` 并写明原因字符串，让它在输出里可见；不许注释掉、不许删。

同一类用例一次判定清楚：`ConfigRegistrarDefaultModeA214` 三条共享同一个前提，先查前提。

## 三、B 部分：TManagedWorker idle Start→Stop 不退出

事实：`TTaskScheduler` 的定时器线程在 B4 迁到 `TManagedWorker` 后，idle 状态下 Start 再 Stop，`Free` 内的 Join 不返回。R1 把默认改为无限等待后，这个问题从「5 秒超时后隔离移交」变成挂死。WO-20261201-009 让 Scheduler 暂时回到裸 `TThread` 绕开了它，但 `TManagedWorker` 本身的问题还在，别的调用方照样会踩。

调用方盘点（`TManagedWorker.Create`，不含测试、不含已撤出的 Scheduler）：共 **8** 处触达——组件自身 1 + 生产调用方 7。目前只在 Scheduler 上实测复现过 idle Start→Stop Join 不返回；下列 7 个调用方**未验证**，但理论上都能踩同一组件缺陷：

| # | 单元 |
|---|---|
| 1 | `Core\DeepBase.Feedback.pas` |
| 2 | `Core\DeepBase.MVVM.pas` |
| 3 | `Core\DeepBase.Resilience.Timeout.pas` |
| 4 | `Core\DeepBase.WorkerQueue.pas` |
| 5 | `Features\DeepBase.Browser.CDP.pas` |
| 6 | `Features\DeepBase.IntentClarification.LLMResilience.pas` |
| 7 | `VCL\DeepBase.VCL.LLMChatFrame.pas` |

（另：`Core\DeepBase.ManagedWorker.pas` 自身；`FMX\DeepBase.FMX.LLMChatFrame.pas` 亦有 Create，盘点时一并列入第 7 类 UI 面确认。）

因此：009 让 Scheduler 回裸线程只是**绕开**；根因必须修在 `TManagedWorker` 组件里，禁止只在 Scheduler 调用方打补丁了事。

做：

1. **先写复现用例**：`Tests\Test.DeepBase.ManagedWorker.pas` 里新增一条——worker 体是空循环加 `CancelEvent.WaitFor`，Start 后立即 Stop，断言 Free 在限定时间内返回。这条用例在修复前必须失败，失败输出存档。
2. **定位**：对照挂死栈 `_hang_stack_scheduler.txt`，查明 Cancel 之后 worker 为什么没有从等待里出来（事件句柄是否同一实例、Cancel 是否在 Start 之前就丢了信号、匿名过程捕获的变量是否为 nil）。根因写在报告里。
3. **修 `TManagedWorker`**：修在组件里，不在调用方加绕过。
4. **Scheduler 迁回**：复现用例转绿后，把 `TTaskScheduler` 的定时器重新收敛到 `TManagedWorker`，删除过渡用的 `TimerProc` 与 `FShutdownEvent`。迁回后全量套件必须仍然自然结束。
5. **调用方逐个确认**：组件修复后，对上表 7 个生产调用方（含 FMX LLMChatFrame 若仍存在 Create）逐个核对是否存在同样的 idle Start→Stop / Cancel→Free(Join) 路径；有的话各补一条定向用例（或扩展既有 fixture），证明该路径在修复后有界返回。核对结果写入证据 `_caller_audit.md`（每行：单元、是否有该路径、用例名或「无此路径」）。

5. **其他使用方**：TManagedWorker 在库内另有 7 个使用方——DeepBase.Feedback、DeepBase.MVVM、DeepBase.Resilience.Timeout、DeepBase.WorkerQueue、DeepBase.Browser.CDP、DeepBase.IntentClarification.LLMResilience、DeepBase.VCL.LLMChatFrame。修复后逐个确认是否存在同样的 idle Start→Stop 路径，存在的各补一条用例。

如果第 2 步的结论是 `TManagedWorker` 的设计无法承载这个场景，停下，出方案等主控确认，不要自行改设计。

## 四、不做

- 不改 `JoinTimeoutMs` 的默认值（R1 已定为 0）。
- 不清 W1033 等残留 Warning（DEBT-20261201-007-R1-001）。
- 不 commit。

## 五、验收（机器可查）

1. 全量 Unit 连续两轮：脚本 Summary `PASSED`，总退出码 0，XML `failures=0 errors=0`，用例总数不少于 5448。
2. 新增的 ManagedWorker 复现用例在修复前的失败输出、修复后的通过输出都在证据里。
3. `Core\DeepBase.Scheduler.pas` 中 `TManagedWorker` 重新成为定时器线程的唯一实现，`FShutdownEvent` 不存在。
4. 6 条用例的处置表：每条写了判定、依据、改动位置。
5. `_caller_audit.md`：上表 7 个调用方（含 FMX 同名面）逐个有「有/无 idle Start→Stop 路径」结论；有路径者有对应用例且定向跑通。
6. 证据放 `CodeReview\20261201-WO-20261201-010-HB-证据\`：`wo1201-010_run1.log`、`_run1.xml`、`_run2.log`、`_run2.xml`、`_managedworker_repro_before.log`、`_managedworker_repro_after.log`、`_disposition.md`、`_caller_audit.md`。

## 六、门禁

非睿智轻量门禁 G1–G5；开工先落 `docs\ui\work-orders\BRIEF-WO-20261201-010.md`。
