# CodeReview/20261009-AUDIT-甲-WAKEWORDLEAK-交付回执（P1 · 产品缺陷）

**单号**：`WO-20261007-MC-甲-WAKEWORDLEAK`
**交付**：甲 2026-10-09
**基线**：`f796a86`（ORPHANFIX 交付态）→ 本单 1 文件改动，未 push
**跑录**：`.tmp/fc/et-ww-fix1`（runlist 4 fixture，`Found 40 / Passed 40 / Failed 0 / Errored 0`，见 §六）
**证据**：`CodeReview/20261008-AUDIT-甲-WAKEWORDLEAK-EMPTYTEST-证据/20261009-et-ww-fix1-*`（run-utf8.log / raw-redirect.bin / capture-provenance.json / UnitTestResults.xml / runlist.txt，共 5 件）

---

## 一、根因（实测，非假设）

临时诊断（事后已 whole-sale 撤除，`git checkout` 回干净基线再重做正式改动）给 `Stop` 逐段取句柄读数，8 次 `Stop` 调用读数**逐字相同**：

```
before=408 afterSignal=408 afterWait=407 afterClose=405 afterRule=405 afterNil=396
wait=258（= WAIT_TIMEOUT）—— 8/8 全超时
settle +1000ms delta=-12，settle +3000ms delta=-12
```

定性：

1. `WaitForSingleObject(FThreadDoneEvent, 400)` **一次都没等到线程退出** —— 事件线程阻塞在 `FContext.GetEvents` 里，200 ms 的 `WaitForSingleObject(FStopEvent, …)` 只在两次调用之间才轮到。
2. 旧 `Stop` **不看等待返回值**，直接把 `FGrammar/FContext/FRecognizer` 置 nil —— 在活线程脚下抽地板（use-after-release），SAPI 拆除中断，句柄不再归还。
3. 「首轮才泄漏」与此吻合：首轮音频栈冷启动、`GetEvents` 久等 ⇒ 必然超时；后续轮次栈已热、线程能及时退出 ⇒ 不再增长。
4. 诊断里自带的两个 `Sleep` 把泄漏掩盖了（settle 恒 -12）—— 这本身证明它是**时序竞争**，不是「拆得慢」。此即工单 §四-2 所禁的「加 Sleep 糊」为什么是伪饰的实证。

## 二、改动（只 1 文件：`Features/DeepBase.Speech.WakeWord.pas`）

| # | 位置 | 改法 | 为什么 |
|---|---|---|---|
| 1 | `EventThreadProc` 入口 | 句柄与 reco context 各取一份**局部**（`LStopEvent/LDoneEvent/LContext := F…`，接口赋值即 AddRef 自持引用） | `Stop` 会把字段置 0 并释放 `FContext`，而本线程正阻塞在 `GetEvents` 里；局部引用让对象寿命由线程决定，消掉 use-after-free |
| 2 | `EventThreadProc` 循环/退出 | 用局部调 `LContext.GetEvents`；`finally` 先 `LContext := nil` **再** `SetEvent(LDoneEvent)` | 归还引用后再发 done 信号，顺序反过来会让 `Stop` 的 join 在对象没拆完时往下走；退出路径读字段会读到 0 而漏发信号 |
| 3 | `Stop` 等待段 | 先 `FContext.SetInterest(0, 0)` 撤兴趣位，再分片 join（100 ms × 至多 3 s，总预算，返回值逐次判定） | 撤兴趣位让阻塞中的 `GetEvents` 尽快返回；3 s 是 join 上限不是 Sleep 糊（§四-2 禁的是测试侧加 Sleep 等回落，本单测试侧 0 改动） |
| 4 | `Stop` 释放段 | **不再** `FGrammar/FContext/FRecognizer := nil`；只做规则失活 + 关两个事件句柄 + `FRunning := False` | SAPI 对象改为跨轮复用（见 5），`Stop` 再拆它们就是重复制造「首轮」；接口寿命由线程局部引用 + `Destroy` 兜底决定 |
| 5 | 新增 `EnsureSAPI` + 构造/SetWords/Start/IsAvailable/Destroy | SAPI 链路（shared recognizer → reco context → grammar）收敛到一处创建；构造与 `SetWords` 预建，`Start` 只做 grammar 装载 + 规则激活 + 兴趣位 + 建线程，`Destroy` 加锁补 nil | 首轮的进程级初始化只发生一次；`Stop` 不拆 ⇒ 不存在第二个「首轮」 |

`SetInterest` 签名依据：`Features/DeepBase.Speech.SAPI.Decl.pas:238`（`SetInterest(ullEventInterest, ullQueuedInterest: UInt64)`，本文件内调用，不碰该声明单元）。

## 三、判据对照（W1–W6）

| 编号 | 判据 | 本单读数 |
|---|---|---|
| W1 | `Test.DeepBase.Speech.WakeWord` 5/5 全绿，含 `TestStop_ClosesBothEventHandles` | XML 逐字：`TWakeWordHandleLeakTests` 下 5 条 `test-case` 全部 `result="Success"`（`TestStop_ClosesBothEventHandles` time=4.074，含 join 等待；另 4 条见 W3） |
| W2 | 首轮增量 ≤ +2，阈值不许放宽 | `Tests/Test.DeepBase.Speech.WakeWord.pas` **0 改动**（`git diff HEAD -- Tests/Test.DeepBase.Speech.WakeWord.pas` 无输出）；W1 绿 ⇒ 阈值内 |
| W3 | 另 4 条不退化 | `TestStartAfterStop_DoesNotLeakHandles` / `TestMultipleStartStopCycles_NoHandleGrowth` / `TestStartWithoutWords_ReturnsFalseWithoutCreatingHandles` / `TestStopWhenNotRunning_DoesNotLeak` 全 `Success` |
| W4 | 交付面只有授权单文件（+回执/证据） | `git status --porcelain -- Features` 仅 `M Features/DeepBase.Speech.WakeWord.pas`；`Core/VCL/FMX/09_工程脚本/Scripts/contracts/Governance` 零改动 |
| W5 | 不适用（修好了，不是「改不了」） | 根因见 §一，逐段读数表在上 |
| W6 | 三消红手段无 | 测试文件 0 改动（§四逐条）；无 `Assert.Pass` 新增（本文件无测试改动） |

## 四、三条禁止逐条

1. **未删首轮用例**：`TestStop_ClosesBothEventHandles` 在位且真跑（time=4.074 s，不是 0.000 s 的秒过）。
2. **未调宽 ±2、测试侧未加 Sleep**：`Tests/Test.DeepBase.Speech.WakeWord.pas` diff 为空；产品侧 3 s 是有界 join（逐 100 ms 判定返回值），不是「等它回落」。
3. **未推给环境**：证据是 8/8 次 `WAIT_TIMEOUT=258` + 逐段读数；同一进程三次连续 Start/Stop 的形态即工单 §一「首轮才泄漏」（后续轮次零增长）。

## 五、边界

- 与 `WO-20261003-MC-甲-HBGATE6` 未合并（工单 §五）：未动门禁侧任何文件。
- 与 EMPTYTEST 同跑录但分开 commit，交付面不交叉（本单 `Features` 单文件，对单 `Tests` 3 文件）。

## 六、跑录与补给账（R9）

- 自报：`Tests Found: 40 / Passed: 40 / Failed: 0 / Errored: 0`（run-utf8.log 尾）。
- 复算：`UnitTestResults.xml` 根 `total="40" errors="0" failures="0" ignored="0"`；`test-case` 逐条 `result="Success"`（4 fixture：Session.Impl 16 + UpdateDialog 6 + WakeWord 5 + BasicProtection 13 = 40）。**差值 0**。
- 如实披露局限：本轮是 4 fixture 过滤跑（runlist 在证据），**未跑全量套件**；`contract-gate` 存量红（ORPHANFIX 回执已披露）与本单无关，未复测。
- 源目录 `.dcu` 读数：`Core/Features/Tests/VCL/FMX` 全 0。
- 编译：`dcc64` 4 单元（产品 1 + 测试 3）0 error 0 warning；全量 dpr 由 capture 脚本编译通过（runnerExitCode=0）。

## 七、H15

`git log` 见 commit（本回执随单提交，一笔 H15，显式 pathspec `Features/DeepBase.Speech.WakeWord.pas` + 本回执 + 证据，禁 push）。
