# P2 中途观察（非终裁）

- 来源：非 CI 全量进行中的 `Tests\Logs\test-diagnostic.log`
- mid 样本（seq≈2484）：start=201 end=557 net=+356；绝大多数 delta=0；最大单点 +182（FMX Dialog Execute）
- 后半（seq≈3503）：count≈690，出现回落（LoggingPerformance -16）→ 非严格单调泄漏
- 类型直方图：`NtQuerySystemInformation` 全表扫描在本机过慢，测试中途采样放弃；终裁后做一次末采样
- 倾向：BOUNDED_ONE_SHOT_OR_MIXED（多处以用例一次性抬升为主，伴随回落）
