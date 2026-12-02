# WO-20261201-010 · TManagedWorker 调用方审计

组件修复（010-R1）：`DoneEvent` / `FFinished` 在 `TCoreThread.DoTerminate` 置位；`Start` 非阻塞；无 `FStartedEvent`。

| # | 单元 | idle Start→Stop / Cancel→Free(Join) | 定向用例 |
|---|---|---|---|
| 1 | `Core/DeepBase.Feedback.pas` | **有**：`StartNotificationPolling` CancelEvent 间歇；`StopNotificationPolling`→`FreeAndNil(FPollingWorker)` | `TTestFeedbackManagerPollingLifecycle.StartNotificationPolling_ThenStop_JoinsWithinTwoSeconds` |
| 2 | `Core/DeepBase.MVVM.pas` | **有**：`TAsyncCommand` Execute→Destroy Cancel/Wait/Evacuate | `TTestAsyncCommand.Test_ExecuteThenImmediateFree_JoinsWithinTwoSeconds` |
| 3 | `Core/DeepBase.Resilience.Timeout.pas` | **无此路径**：Create→Start→Wait(timeout)→Free/Evacuate | — |
| 4 | `Core/DeepBase.WorkerQueue.pas` | **无此路径**：job 包装 Create→Start→Wait→Free/Evacuate | — |
| 5 | `Features/DeepBase.Browser.CDP.pas` | **有**：CancelEvent.WaitFor(100) 轮询 | `TAutomationCDPLifecycleTests.TestWaitForSelector_StartThenImmediateDestroy_JoinsWithinTwoSeconds` |
| 6 | `Features/DeepBase.IntentClarification.LLMResilience.pas` | **无此路径**：工作完成后 Free | — |
| 7 | `VCL/DeepBase.VCL.LLMChatFrame.pas` | **有**：Send Start；Destroy Cancel→Wait(2000)/Evacuate/Free | `TTestManagedWorker.LLMChatFrame_VCL_DestroyPattern_JoinsWithinTwoSeconds`（headless 同序；Win64 Unit 不挂 VCL frame） |
| 7b | `FMX/DeepBase.FMX.LLMChatFrame.pas` | **有**：同 VCL | `TTestManagedWorker.LLMChatFrame_FMX_DestroyPattern_JoinsWithinTwoSeconds`（FMX 不在 DeepBaseTests Win64；同序替代证明） |

Scheduler：`TManagedWorker`；用例 `TTaskSchedulerExecutionTests.Test_Start_Stop` / `Test_Start_Stop_TimeCritical_FiftyCycles`。
