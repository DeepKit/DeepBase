# WO-20261203-013 · 前 5 个增长点句柄类型分布差分表（0 DupFail）

所有样本均由 `DeepBaseTests.exe` 进程内直接通过 `NtQuerySystemInformation(SystemExtendedHandleInformation=64)` + `NtQueryObject(0, ObjectTypesInformation=3)` 采集（零跨进程 `DuplicateHandle`，`dup_fail_count=0`，所有类型名称可读）。

## 一、20 次重复有界性汇总（不沉降 vs 2 秒沉降）

| 用例 | 模式 | PID | Base | Iter1 | Iter20 | Δ1 (1 vs Base) | Δ(2..20) | 稳定后零增量轮次 | 单选定性 |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|
| `Test.DeepBase.PerformanceSuite.TConcurrencyBenchmarkTests.Test_ThreadPoolTasks` | nosettle (0ms) | 55064 | 187 | 300 | 331 | +113 | +31 | 18/19 | `BOUNDED_ONE_SHOT` |
| `Test.DeepBase.PerformanceSuite.TConcurrencyBenchmarkTests.Test_ThreadPoolTasks` | settle2s (2000ms) | 62804 | 187 | 381 | 381 | +194 | +0 | 17/19 | `BOUNDED_ONE_SHOT` |
| `Test.DeepBase.FMX.HB.Dialogs.TTestFmxHbDialogs.Test_FMX_Dialog_Execute_OkPath` | nosettle (0ms) | 23984 | 187 | 517 | 518 | +330 | +1 | 18/19 | `BOUNDED_ONE_SHOT` |
| `Test.DeepBase.FMX.HB.Dialogs.TTestFmxHbDialogs.Test_FMX_Dialog_Execute_OkPath` | settle2s (2000ms) | 70652 | 187 | 517 | 507 | +330 | -10 | 18/19 | `BOUNDED_ONE_SHOT` |
| `Test.DeepBase.Speech.PBT.TSpeechRegistryPBT.P2_Enable_Disable_Idempotent` | nosettle (0ms) | 40952 | 187 | 368 | 368 | +181 | +0 | 19/19 | `BOUNDED_ONE_SHOT` |
| `Test.DeepBase.Speech.PBT.TSpeechRegistryPBT.P2_Enable_Disable_Idempotent` | settle2s (2000ms) | 35356 | 187 | 240 | 241 | +53 | +1 | 18/19 | `BOUNDED_ONE_SHOT` |
| `Test.DeepBase.HB.DualParity.TTestHbDualParity.Test_DualParity_FMX_GoldenHash_Portrait4x5` | nosettle (0ms) | 22368 | 187 | 430 | 432 | +243 | +2 | 18/19 | `BOUNDED_ONE_SHOT` |
| `Test.DeepBase.HB.DualParity.TTestHbDualParity.Test_DualParity_FMX_GoldenHash_Portrait4x5` | settle2s (2000ms) | 34360 | 187 | 428 | 430 | +241 | +2 | 18/19 | `BOUNDED_ONE_SHOT` |
| `Test.DeepBase.A13TimeFraming.TA13TimeFramingTests.P3_RealTransportAgainstTruthfulServer_IsTrusted` | nosettle (0ms) | 71080 | 187 | 274 | 278 | +87 | +4 | 18/19 | `BOUNDED_ONE_SHOT` |
| `Test.DeepBase.A13TimeFraming.TA13TimeFramingTests.P3_RealTransportAgainstTruthfulServer_IsTrusted` | settle2s (2000ms) | 7660 | 187 | 272 | 273 | +85 | +1 | 17/19 | `BOUNDED_ONE_SHOT` |

## 二、增长点首次抬升类型分布差分（Iter1 − Baseline，按类型计数）

| 用例 | 模式 | Event | Thread | File | Key | Section | Semaphore | Timer | EtwRegistration | ALPC Port | IoCompletion | Mutant | Other |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `threadpool` | nosettle | +46 | +97 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| `threadpool` | settle2s | +97 | +97 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| `fmx_dialog` | nosettle | +120 | +24 | +13 | +19 | +8 | +29 | +18 | +55 | +10 | +12 | +13 | +10 |
| `fmx_dialog` | settle2s | +120 | +24 | +12 | +19 | +8 | +29 | +18 | +55 | +10 | +12 | +13 | +10 |
| `speech_pbt` | nosettle | +45 | +7 | +4 | +39 | +9 | +13 | +1 | +41 | +9 | +4 | +4 | +5 |
| `speech_pbt` | settle2s | +28 | +3 | +1 | +3 | +2 | 0 | 0 | +7 | +1 | +3 | 0 | +5 |
| `dual_parity` | nosettle | +46 | +41 | +11 | +9 | +12 | +43 | +41 | +22 | +4 | +3 | +6 | +5 |
| `dual_parity` | settle2s | +46 | +41 | +11 | +9 | +12 | +42 | +40 | +22 | +4 | +3 | +6 | +5 |
| `a13_timeframing` | nosettle | +29 | +8 | +3 | +6 | +1 | +1 | 0 | +19 | +7 | +1 | 0 | +12 |
| `a13_timeframing` | settle2s | +28 | +7 | +3 | +6 | +1 | +1 | 0 | +19 | +7 | +1 | 0 | +12 |

## 三、后续 19 次重复类型分布差分（Iter20 − Iter1，验证零线性累加）

| 用例 | 模式 | Iter20 − Iter1 句柄类型差分明细 |
|---|---|---|
| `threadpool` | nosettle | Event: +1 |
| `threadpool` | settle2s | 无变化（全类型 0） |
| `fmx_dialog` | nosettle | 无变化（全类型 0） |
| `fmx_dialog` | settle2s | Event: -8, IoCompletion: -1, Thread: -1 |
| `speech_pbt` | nosettle | 无变化（全类型 0） |
| `speech_pbt` | settle2s | ALPC Port: -1, Event: +1, Thread: +1 |
| `dual_parity` | nosettle | Event: +1, IoCompletion: +1 |
| `dual_parity` | settle2s | ALPC Port: -2, Semaphore: +2, Timer: +2 |
| `a13_timeframing` | nosettle | Event: +2, Thread: +2 |
| `a13_timeframing` | settle2s | ALPC Port: -3, Event: +2, Thread: +2 |
