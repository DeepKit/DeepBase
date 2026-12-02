# P2 句柄定性

## 数据

- 非 CI 全量 DiagnosticLogger：`_test_diagnostic_noci.log` → `_handle_curve.csv` / `_handle_curve_summary.txt`
- samples=5461；start=201 end=1016 net=+815
- delta_pos=82 delta_neg=42 delta_zero=5336；max_up=+246 max_down=-140
- 类型直方图：本机 `NtQuerySystemInformation` 全表扫描过慢，测试过程采样失败；定性不依赖类型表（曲线已足够区分三选一）

## 三选一

**BOUNDED_ONE_SHOT_OR_MIXED（有界一次性抬升 / 混合）**

依据：

1. 非单调：回落次数（42）与幅度（max_down=-140）显著，排除 `LEAK_MONOTONIC`。
2. 净增 +815 远大于噪声带，排除 `PURE_FLUCTUATION`。
3. 抬升集中在可命名用例一次性峰：Concurrency ThreadPool(+246)、FMX Dialog(+182)、Speech PBT(+151)、DualParity FMX(+86)、A13 真实传输(+85) 等；后续多数 delta=0，且有明确回落点。

## 对 011-002 的含义

全量进程句柄「+3~6」属有界一次性抬升中的局部噪声/残留，**不是**可修复的单点泄漏 API。关闭 `DEBT-20261202-011-002` 为 **BOUNDED_ONE_SHOT**（非无法定论）。不改产品公共 API / 生命周期。

## 本轮 noci 附注

同轮 failures=1：`Gate1_ColdStart_FirstPaint_P95Under800ms`（P95=1127ms）。与句柄归因无关；疑似同机 NtQuery 采样负载干扰。将无负载复跑全量，不放宽门闩。
