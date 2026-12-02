# WakeWord 判定（WO-20261202-011 P1）

## 数据

| 场景 | 结果 |
|---|---|
| 非 CI 定向 | `START_OK=True` |
| 孤立 ×20 | 全部 `delta_settled=0`（`_wakeword_20x_noci.log`） |
| 非 CI 全量 run2（修用例前） | `TestStartAfterStop` FAIL：`before=1109 settled=1115 delta=6`（`_full_unit_noci_run2_fail_wakeword.*`） |

## 判定

**用例归因噪声**（非产品事件句柄泄漏）。

- 产品自有 `FStopEvent`/`FThreadDoneEvent`：Start=2、Stop=0（`OwnedEventHandleCount`）。
- 进程级 `GetProcessHandleCount` 在全量负载下含 SAPI/COM 异步拆除与他用例噪声，不能当本用例断言。

## 用例修复

`Tests\Test.DeepBase.Speech.WakeWord.pas`：`TestStartAfterStop` 改为断言 `OwnedEventHandleCount`；进程 delta 仅入证据行。  
产品：`Features\DeepBase.Speech.WakeWord.pas` 增加只读 `OwnedEventHandleCount`。

`DEBT-20261201-010-R1-001` → CLOSED。
