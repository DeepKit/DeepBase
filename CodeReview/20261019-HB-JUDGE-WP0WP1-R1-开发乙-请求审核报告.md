# WO-20261018-HB-JUDGE-001 · WP0/WP1 R1 返修 · 开发乙请求审核报告

- 工单：`docs/ui/work-orders/WO-20261018-HB-JUDGE-001-通用语义交互与判读适配优化总工单.md` §8
- 缺陷来源：`CodeReview/20261019-HB-JUDGE-WP0WP1-主控独立复核报告.md`（R1-01～R1-09 / BUG-474～482）
- 认领范围：**R1-A～R1-E（WP0、WP1 返修）**。WP2～WP6 未认领、未动。
- 源码 pin：`81f4a8484ec852aae2951948fa6a2185a0f0bb64`（未提交，WP6 统一提交）
- 编译器：Delphi 13.1 Florence (37.0) `D:\Program Files (x86)\Embarcadero\Studio\37.0\bin\dcc64.exe`，Win64
- 开工：2026-10-19（会话上半场开始整改，中断后续做；可核验的构建/运行从 14:40 起）
- **结束时间：2026-10-19 14:47:27 (GMT+8)**

---

## 1. 结论先说

R1-01～R1-09 全部有对应改动与可证伪检查；原 64 项检查保留，新增 24 项（C01～C12、STAT-1～3、STAT-2b），**总计 88 项全绿，运行退出码 0**。

为避免“测试通过”变成自证，另做了一次**变异实验**：把 `LatestFresh` 的当前关联校验替换成 `True`（等价于回到缺陷行为），同一探针立刻出现 7 项失败（V-4.1/4.2/4.3、C01-b、C02、C03-a、C04），恢复源码后重新全绿。变异只用于证明反例有效，不是交付代码。

**状态：FIXED_AWAIT_REVIEW。** 主控复核通过前不是 CLOSE。

---

## 2. 逐项修复与反例

| 复核项 | 改动 | 反例（修复后通过） | 变异下是否变红 |
|---|---|---|---|
| R1-01 / BUG-474 | `Service` 分离“记录时鲜度”与“当前可采用性”：`JudgeCurrentLink` 每次读取校验代次/输入身份/上下文；`LatestFresh` 只返回通过者，`ObservationsSnapshot` 保留完整审计 | C01-a/b/c（取消后不可取回、审计仍在）、C02（切账号/作用域）、C04（重试在途时旧答案不可读） | 是（C01-b/C02/C04） |
| R1-02 / BUG-475 | `IsSameVersion` 纳入 `SnapshotId`；不可定位输入（无版本令牌且无快照）完成即记 `input-unresolvable` stale | C03-a（仅快照变化即失效）、C03-b（不可定位输入不冒充当前） | 是（C03-a） |
| R1-03 / BUG-476 | `CloneJudgeRequest` / `CloneJudgeObservation` 深拷贝托管数组；输入、存储、返回、导出四个边界统一使用 | C05（调用方改原数组）、C06（改导出副本） | 否（与鲜度无关，独立成立） |
| R1-04 / BUG-477 | 明确比较契约：分组键含问题/判据版本、对象、版本令牌、快照、上下文；`ContentContradiction`（同标签不同逐字载荷）与 `PrimitiveTagDivergence`（标签不同）分开计数、分开上浮 | C07-a/b、ORCH-1/2 | 否 |
| R1-05 / BUG-478 | 计划步骤新增 `BlockedReason`；材料阻断先判，随后按已发射的上游步骤传播 `upstream-blocked:<node>`；无依赖分支不受影响 | C08-a/b/c | 否 |
| R1-06 / BUG-479 | `FromObservation` 对 `jsCancelled` 单独分流到 `hpCancelledOrSuperseded`，不再落到 `hpTransportFailure` | C09 | 否 |
| R1-07 / BUG-480 | `Cancel` 在锁外调用提供商；`Submit` 的提供商调用同样在锁外；观察 id 在锁内生成；注册表/代次/取消集合随审计环回收 | C10（回调重入服务，5s 看门狗）、C12（两线程各 120 次提交，240 个 id 唯一） | 否 |
| R1-08 / BUG-481 | 新增 `DbJudgeUtcNow`（`TTimeZone.Local.ToUniversalTime`），三个 `*Utc` 字段统一使用；接口注释写明时区约定 | C11-a/b/c（偏差 ≤2 分钟）、STAT-1（源码无本地时钟赋值） | 否 |
| R1-09 / BUG-482 | 见 §4 契约口径订正；STAT-2/2b 证明服务代码不做授权判定，STAT-3 证明 Core 不解析载荷 | STAT-2、STAT-2b、STAT-3 | 否 |

R1-03/R1-04/R1-05/R1-06/R1-08 的反例不在上述变异路径上，各自由独立断言覆盖；未逐项做变异，避免把“变异实验”包装成全量证明。

---

## 3. 构建、运行与证据

| 项 | 值 |
|---|---|
| 构建命令 | `dcc64.exe -U"../../../Core" -E. HB.JudgeProbe.dpr`（工作目录 `Tests/Probes/HB-JudgeProbe`） |
| 构建退出码 | **0** |
| 运行命令 | `HB.JudgeProbe.exe` |
| 运行退出码 | **0** |
| 结果 | `TOTAL=88 FAIL=0` `RESULT: PASS`（2026-10-19 14:44:58） |
| 变异运行 | `TOTAL=88 FAIL=7`，退出码 **7**（预期失败） |
| 证据目录 | `ci-logs/WO-20261018-HB-JUDGE-001/r1-20261019/` |
| 清单 | 同目录 `MANIFEST-r1.md`（哈希、命令、退出码、时间、边界） |

源码身份（SHA-256）：

| 文件 | SHA-256 |
|---|---|
| `Core/DeepBase.Judge.Types.pas` | `f98eb60f…47b6d` |
| `Core/DeepBase.Judge.Provider.pas` | `eeec9133…a4fa0f` |
| `Core/DeepBase.Judge.Service.pas` | `f6e35038…aac1e2` |
| `Core/DeepBase.Judge.Orchestration.pas` | `e38ba81e…43dd1f` |
| `Tests/Probes/HB-JudgeProbe/HB.JudgeProbe.dpr` | `8c9d8874…2f71bb` |

完整哈希见 `MANIFEST-r1.md`。原 WP1 证据目录（`build-dcc64-20261019.log` / `run-probe-20261019.log` / `MANIFEST.md`）**未改动**，本次审核快照可对照。

---

## 4. R1-D 契约口径订正（WP1 逐项：已交付 / 受限 / 未实现）

| WP1 要求 | 状态 | 口径 |
|---|---|---|
| 可替换提供商边界 | 已交付 | `IDbJudgeProvider`（Submit/Cancel + ProviderId/ModelId/ModelVersion）；离线夹具实现仅用于探针 |
| 保留三类原语原始结果与必要概率信息 | **受限** | `PrimitiveTag` + `RawPayload` 逐字承载；Core **不解析** JSON、不建 Choice/Score/Noul 类型、不读概率字段。R-04 禁码未解除 |
| 模型/问题/判据/选项/输入/策略版本分别可追溯 | 已交付 | `ProviderId/ModelId/ModelVersion`；`TDbJudgeQuestionRef`（QuestionId/QuestionVersion/CriteriaVersion）；`Options`（OptionId/OptionLabel）；`TDbJudgeInputRef`（ObjectRef/VersionToken/SnapshotId）。“策略版本”由 `TDbConvergenceInfo.RuleId/RuleVersion` 承载 |
| 不可变输入/版本化引用、请求标识、重试/取消代次、适用范围 | 已交付 | `RequestId`、`TDbJudgeInputRef`、`Generation`、`Cancel`、`UpdateContext`、`TEhaiContextBinding`（范围/授权持有者） |
| 旧响应不得覆盖当前结果 | 已交付 | `JudgeStale`（完成时）+ `JudgeCurrentLink`（读取时）；旧结果保留为审计，不删除 |
| 材料与差异引用、阻断原因 | 已交付（差异为引用级） | `TDbJudgeMaterialCheck`（Missing/Resolved/Reason）、`TDbJudgePlanStep.BlockedReason`；“差异引用”= 观测 id + 材料名 + 逐字载荷，不做字段级 diff |
| 候选收敛信息（J-5） | 已交付 | `TDbConvergenceInfo`：规则 id/版本、输入/输出数、保留与丢弃观测 id、排除的 stale 数、生效上界（≤7）；候选文本为逐字载荷，不设推荐、不算分 |
| 领域比较/判断/授权归产品 | 已交付（边界） | Core 只提供 `IDbJudgeDomainGate` 接口与**纯策略参考实现** `TDbJudgeDomainGate`：输入由产品给出的 `TEhaiAuthorityBasis`，不自行读取授权数据源；真实门由产品实现。`Service` 内无授权判定（STAT-2） |
| 公共编排：前置、依赖、矛盾、补证据、人工路径 | 部分交付 | 前置/依赖/矛盾/人工路径已交付；“补证据”目前只有 `hpMaterialMissing` 的阻断与证据引用，**没有**自动补材料采集器（未实现，不记完成） |
| 不弹窗、不把多题概率相乘 | 已交付 | Core 无 UI 依赖；无分数/概率运算代码（STAT-3 只覆盖解析，概率运算由代码结构保证：无相关字段与运算） |
| V-1～V-7 非视觉正负实测 | 已交付 | 88 项探针；负例见 §2 |
| 离线夹具与真实提供商分开记账 | 已交付 | `MANIFEST-r1.md` 记账边界；WP5 未开始 |

`TDbJudgeObservation` 不转 `TEhaiTraceRecord`：机器观测不是人的交互动作，冻结的 meta-action 枚举无对应成员；产品以自己的记录引用 `ObservationId`。此口径与 WP0 声明一致，未扩大 R-04。

---

## 5. not_verified / 未清债务

1. **真实提供商未测**：全部证据来自 `TDbSimulatedJudgeProvider`。超时语义、真实错误码分布、真实载荷形态均未验证（WP5）。
2. **产品未接入**：无 AXIS/AsWish 真实路径，领域门只有接口与参考策略，无真实授权数据源。
3. **视觉/宿主未验**：本包非视觉，VCL 真实窗口、DPI、键盘与恢复属 WP2/UISHELL-001。
4. **未提交**：按工单 WP6 统一提交；当前工作区含大量他人在途改动，未动。
5. **超时责任**：`TimeoutMs` 由提供商适配器执行，服务不加第二层超时；这一点是契约声明，未做真实超时注入实验（同步调用无法在不改适配器的情况下证伪）。
6. **变异覆盖有限**：只对 R1-01/R1-02 做了变异；其余项靠独立断言，未做变异。
7. **`TDbJudgeDomainGate` 定位**：它是参考策略实现，不是产品门。若主控认为 Core 不应携带任何具体策略实现，可下沉到探针；本报告不把它记作“产品授权已可用”。

---

## 6. 请审核

1. R1-A（R1-01/02/03/08）的“历史鲜度 vs 当前可采用性”分离是否满足审计与取回双重要求。
2. R1-B（R1-04/05/06）的两类矛盾分列、阻断传播与取消分流是否符合契约语义。
3. R1-C（R1-07）的锁边界与并发证据是否足够；超时责任归属是否接受“适配器执行”。
4. R1-D（§4 表）中“受限/未实现”的口径是否与 R-04 及 WP0 声明一致。
5. 是否接受 `TDbJudgeDomainGate` 作为 Core 内参考策略，或要求下沉。
6. 复核通过后，是否按队列继续 UISHELL-001 P0（brief），再回 WP1 剩余项。

---

**结束时间：2026-10-19 14:47:27 (GMT+8)**
