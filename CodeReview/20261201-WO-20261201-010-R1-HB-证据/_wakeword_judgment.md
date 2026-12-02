# WakeWord 句柄增长判定（WO-20261201-010-R1）

## 数据

| 场景 | 结果 |
|---|---|
| 孤立 `TestStartAfterStop_DoesNotLeakHandles` ×20 | 全部 exit=0，Passed=1，Failed=0（`_wakeword_20x.log`） |
| XML 样本 | `time="0"`；本机 SAPI `Start` 返回 False → `Assert.Pass` 跳过路径 |
| 全量上下文（010 交付） | 进程句柄曾录 1121→1125（+4）；阈值 `before+3` |

## 判定（三选一）

**无法定论** → 登记 `docs\debt.md` DEBT-20261201-010-R1-001。

理由：孤立跑未进入真实 Start/Stop（SAPI 不可用），无法取得产品句柄分类样本；全量增长来自进程级 `GetProcessHandleCount`，无类型分解，不能区分产品泄漏与他用例噪声。
