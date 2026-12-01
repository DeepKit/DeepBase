# HB-JUDGE-001 WP0/WP1 主控独立复核

- 日期：2026-10-19（GMT+8）。
- 结论：**REQUEST_CHANGES。WP0/WP1 本批不通过验收，总工单保持 OPEN。**
- 范围：开发乙送审的四个 Core 单元、WP0 brief、原探针及原始证据；未修改生产源码，未调用模型或产品。
- 依据：[原总工单](../docs/ui/work-orders/WO-20261018-HB-JUDGE-001-通用语义交互与判读适配优化总工单.md)、[开发请求报告](20261019-HB-JUDGE-WP0WP1-开发乙-请求审核报告.md)。
- 身份：HEAD 为 81f4a8484ec852aae2951948fa6a2185a0f0bb64；未提交源码同时绑定审核目录的 before-manifest.json，不能只靠 HEAD 定义送审内容。

## 1. 证据与范围结论

| 核对 | 独立结果 | 结论边界 |
|---|---|---|
| 四个 Core 单元、探针及两份日志的送审哈希 | 逐份对照报告与隔离快照 | 源码/原日志身份可追溯，具体校验见 hash-check.json |
| 原探针重建重跑 | 构建 exit=0；运行 exit=0；TOTAL=64 FAIL=0 | 原 64/64 属实，但没有覆盖下列边界，不接受其为 WP1 完整验收 |
| 独立反例探针 | 构建 exit=0；运行 exit=11；TOTAL=12 FAIL=11 | 正常路径对照通过；11 个边界检查失败，归入下面 8 项运行缺陷 |
| WP0/WP1 契约核对 | 另有 1 项范围/契约缺口 | 当前是传输信封与部分编排，不是完整的类型化判读交付 |
| 提供商、产品、视觉与全库回归 | 本次未执行 | 不因离线绿灯推导真实模型、产品可用或全量通过 |

独立构建使用副本中的 Core，强制重编译，DCU/EXE/日志均写入审核目录。原开发证据保持原样；审核探针首次缺少 DateUtils 引用的编译失败也保留，修正后重建退出码为 0。

审核证据：[review-20261019-102519](../ci-logs/WO-20261018-HB-JUDGE-001/review-20261019-102519/brief.md)。原探针运行见 run-original.log；当前独立反例见 run-independent-02.log，构建见 build-independent-03.log；命令/时间/退出码见 runs.json，EXE 与最终证据哈希见 review-artifact-manifest.json。

## 2. 必须整改

| 编号 / 优先级 | 事实与影响 | 可复核位置 / 反例 | 整改验收 |
|---|---|---|---|
| R1-01 / BUG-474 / P1 | LatestFresh 只读完成时留下的 Stale 标记，没有核对当前代次、输入及上下文。结果完成后取消、切账号/版本，或新一代请求仍在运行时，旧结果仍被作为 fresh 取回 | [Service:263](../Core/DeepBase.Judge.Service.pas:263)；C01/C02/C04 均读到旧结果 | 区分历史完成时鲜度与当前可采用性；读取/采用需校验现行关联，历史审计仍可回查，不能靠删除审计或永远不返回结果掩盖 |
| R1-02 / BUG-475 / P1 | IsResolvable 允许仅靠 SnapshotId 定位，但 IsSameVersion 不比较 SnapshotId。无 VersionToken、仅快照变化时，在途旧结果未判陈旧 | [Types:176](../Core/DeepBase.Judge.Types.pas:176)、[Service:190](../Core/DeepBase.Judge.Service.pas:190)；C03 的 Stale=False | 两种合法定位方式均有一致身份规则；快照变化必须失效，并覆盖引用缺失/不可解析分支 |
| R1-03 / BUG-476 / P1 | Request.Options 直接共享动态数组；记录与导出也是浅拷贝。调用方修改原 Options 或导出的审计结果，可改写服务内部历史请求 | [Types:198](../Core/DeepBase.Judge.Types.pas:198)、[Service:281](../Core/DeepBase.Judge.Service.pas:281)；C05/C06 读到改写后的标签 | 输入、存储、提交结果和导出边界均保证历史快照不可被外部改写；检查所有托管数组，不能只修一个导出方法 |
| R1-04 / BUG-477 / P1 | 所谓内容矛盾只比较 PrimitiveTag 是否不同。同为 choice 的 approve/reject 不上浮；不同原语标签本身又不足以证明内容矛盾。分组还未包括问题/判据版本、快照与上下文等适用维度 | [Orchestration:559](../Core/DeepBase.Judge.Orchestration.pas:559)、[Orchestration:594](../Core/DeepBase.Judge.Orchestration.pas:594)；C07 GroupCount=0 | 按明确类型/领域比较契约检测可比较结论；协议标签不一致与内容矛盾分开。若比较契约未交付，能力保持未实现，不能重命名探针期待后宣告完成 |
| R1-05 / BUG-478 / P1 | 计划步骤仅根据自身材料设置 Blocked，没有传播上游阻断。A 缺材料而 B 依赖 A 时，B 仍呈现 ready | [Orchestration:482](../Core/DeepBase.Judge.Orchestration.pas:482)；C08 的 B.Blocked=False | 下游不能在前置未满足时标为就绪，给出依赖原因；独立分支仍可继续，不能用全局停工替代依赖处理 |
| R1-06 / BUG-479 / P2 | provider 返回 jsCancelled 时，FromObservation 无分流，输出 hpTransportFailure。原 V-3.6 只断言枚举值，没有验证恢复路径 | [Orchestration:856](../Core/DeepBase.Judge.Orchestration.pas:856)、[原探针:531](../Tests/Probes/HB-JudgeProbe/HB.JudgeProbe.dpr:531)；C09=transport-failure | 主动取消、被替代与传输故障分别生成正确路径，不引导普通取消走故障恢复 |
| R1-07 / BUG-480 / P1 | Cancel 在持有服务锁时调用外部 provider.Cancel。独立 provider 回调等待另一个线程读服务，后者在回调期间被锁住；若 provider 无界等待该工作线程，会形成死锁条件 | [Service:159](../Core/DeepBase.Judge.Service.pas:159)；C10 在确认工作线程已启动后，回调内仍无法读服务 | 外部调用不占服务内部锁，取消/替换提供商与结果完成可并发；加入真正跨线程反例。原 Submit 同线程回调不构成取消锁边界证明 |
| R1-08 / BUG-481 / P2 | RequestedAtUtc、CapturedAtUtc、RecordedAtUtc 均赋 Now。当前 GMT+8 环境中 RecordedAtUtc 与真实 UTC 差 480 分钟 | [Types:203](../Core/DeepBase.Judge.Types.pas:203)、[Types:224](../Core/DeepBase.Judge.Types.pas:224)、[Types:256](../Core/DeepBase.Judge.Types.pas:256)；C11=480.0 分钟 | UTC 字段实际记录 UTC，明确接口时区约定，测试不通过修改系统时区伪造 |
| R1-09 / BUG-482 / P1 | 原语保真仅证明 JSON 字符串原样返回，V-2.7 甚至要求结果没有 probability/score/signal 字段；尚未交付类型化答案/分布/适用性契约。WP0 又说 Core 不提供领域门实现，实际公开了 TDbJudgeDomainGate；“交集为空”不能替代范围核对 | [原探针:435](../Tests/Probes/HB-JudgeProbe/HB.JudgeProbe.dpr:435)、[Orchestration:222](../Core/DeepBase.Judge.Orchestration.pas:222)、WP0 §4 与总单 WP1 | 按原单逐项列出已交付/缺失/受限交集，明确通用覆盖校验与产品授权门的职责。R-04 原范围不解除也不扩大；不能把 RawPayload 等同完整类型化能力，未交付项不得记完成 |

R1-01～R1-08 由真实 public API 反例复现，R1-09 为源码/契约核对。上述定位针对审核快照；修复后提交新 digest 与新行号，不沿用本次程序身份。

缺陷状态登记于 [bugfix.md](../bugfix.md)，本报告保留本次核验事实；修复仍按原单 §8 执行。

## 3. 补测范围与修复纪律

修复先固化反例，复用现有接口与组件；允许正确重构，不要求保留有缺陷的 API 形状。适配审核探针时可更新调用方式，不能改变业务期待。

- 保留原 64 项中的有效覆盖；对“标签不同即内容矛盾”等错误期待，按明确契约修正并留下理由，不能为守住旧计数保留错误标准。
- C01～C11 应在修复前失败、修复后通过，正常结果仍可取回，审计仍可恢复，独立计划分支不受阻断传播误伤。
- 另补实际并发 ID 唯一性、超时责任和注册表生命周期验证：NextObservationId 的计数发生在加锁前，TimeoutMs 目前仅透传，审计环以外的注册/代次/取消集合尚无清理证据。这些是静态待核查点，未计入本次 11 个失败，不宣称已经复现 ID 冲突或超时死锁。
- 范围内修复无需重复请求用户确认；受旧任务限制的实际交集按 R-04 处理，只挂起对应部分。无必要提供商/数据覆盖时，不阻塞独立生命周期修复。

## 4. 本次接受与不接受

接受：源码及原始日志可追溯；非视觉依赖边界和原探针可重建；独立观测、提供商替换接口、材料预检、收敛审计等有可保留资产。

不接受：WP0/WP1 已完整交付、V-1～V-7 已全部验收、生产可用或可以 CLOSE。当前判为 REQUEST_CHANGES，整改仍在原总单 §8，不另立新工单。

## 5. not_verified

真实提供商、两产品接入、AsWish 三入口、VCL/FMX 真实窗口、领域校准、长稳/全库回归和生产集成均未验证。未测试每种合法输入组合；静态关注点不冒充已复现故障。未修改代码、未替开发实现、未解除既有约束，也未代签最终结项。
