# WO-20261018-HB-JUDGE-001 · WP0/WP1 请求审核报告（开发乙）

- 工单：`docs/ui/work-orders/WO-20261018-HB-JUDGE-001-通用语义交互与判读适配优化总工单.md`
- 角色：唯一开发乙（老板直接派单，串行于既有 FLAKYAV / FEAT01 队列安排之外执行本单 WP0/WP1）
- 开工：**2026-10-19 09:11:21 (GMT+8)**
- 结束：**2026-10-19 10:19:41 (GMT+8)**
- 结论：**请求审核**。WP0/WP1 已实现并附非视觉实测；本包不宣称 CLOSE，未清债务见 §6。

## 1. 认领与交付范围

| WP | 处理 | 说明 |
|---|---|---|
| WP0 | ✅ 已实现（待复核） | 契约 brief：`docs/ui/work-orders/WO-20261018-HB-JUDGE-001/WP0-基线盘点与实施契约-20261019.md` |
| WP1 | ✅ 已实现（待复核） | 4 个 Core 单元 + V-1～V-7 非视觉探针，64/64 PASS |
| WP2 | ☐ 未认领 | 缺 AXIS 真实编辑 Frame 样本；本包只交付 WP1 结果绑定所需的 Core 侧，不含视觉宿主 |
| WP3–WP6 | ☐ 未认领 | 属产品仓/主控集成；源码提交按工单约定统一在 WP6 执行 |

源码 pin：`81f4a8484ec852aae2951948fa6a2185a0f0bb64`（与 WP0 契约一致；在途他人改动保留，
本包未提交、未推送）。编译器：Delphi 13.1 Florence (37.0) `dcc64.exe`，Win64。

## 2. 交付物清单

| 文件 | 职责 | SHA-256 |
|---|---|---|
| `Core/DeepBase.Judge.Types.pas` | 传输/生命周期信封：状态码（仅传输级）、问题/输入/选项引用、逐字原始结果、独立观测记录 | `6951cabb8935de437f3c050d671ac1ff9b898186627c735d0991620c25e92f81` |
| `Core/DeepBase.Judge.Provider.pas` | 可替换提供商边界 `IDbJudgeProvider` + 确定性离线夹具 `TDbSimulatedJudgeProvider` | `e73bc86010d0192703534b5dc0643e6bb2b09dacace68be728d560b226aa297d` |
| `Core/DeepBase.Judge.Service.pas` | 请求生命周期：代次/取消、注册快照、陈旧隔离（三类可判理由）、有界审计环 | `7404c86d029586042c188d2a19865b91f157b91117959caed86e43fa774312ba` |
| `Core/DeepBase.Judge.Orchestration.pas` | 公共编排：依赖拓扑、材料预检、矛盾上浮、有界收敛（J-5 可回查）、人工路径、`IDbJudgeDomainGate` | `2c9b0f0ecb70f89b4c4adafc634b42f8110a295faa1f32bd4ad3dc8a39a8f459` |
| `Tests/Probes/HB-JudgeProbe/HB.JudgeProbe.dpr` | V-1～V-7 + 编排验收探针（64 检查，正负例） | `549d4b7876467052ba42ee6f7e3ba9eabd67a99e9757976862d32c82a883ab6b` |
| `Tests/Probes/HB-JudgeProbe/README.md` | 探针构建/运行/覆盖/边界说明 | 同上目录 |
| `ci-logs/WO-20261018-HB-JUDGE-001/build-dcc64-20261019.log` | 构建原始输出（退出码 0） | `325025a3325df1021ab6d8247c9e42a228bb3eb6e211af001cc35a4cddb4d2eb` |
| `ci-logs/WO-20261018-HB-JUDGE-001/run-probe-20261019.log` | 运行原始输出（TOTAL=64 FAIL=0，退出码 0） | `bed2d43f91f1d96baef4879d0648dcf990658a0fc09c4e690b3971fe5078a899` |
| `ci-logs/WO-20261018-HB-JUDGE-001/MANIFEST.md` | 证据清单与记账边界 | 目录内 |

另：`ci-logs/JEV-CROSS-DOC-AUDIT-20261018-175626/` 与 `ci-logs/JEV-REVIEW-FOLLOWUP-20261018-220852/`
为前期跨域复核证据，与本包相互独立，未被改动。

## 3. 构建与实测记录

```
cd Tests/Probes/HB-JudgeProbe
dcc64.exe -U"../../../Core" -E. HB.JudgeProbe.dpr   → 退出码 0（见 build 日志）
HB.JudgeProbe.exe                                   → 退出码 0（见 run 日志）
```

探针运行：开始 10:14:35、结束 10:14:35、`TOTAL=64 FAIL=0`、`RESULT: PASS`；
退出码定义为失败检查数（0 才 PASS），无静默跳过、无 `or True` 类恒真断言
（开发过程中出现过两处恒真写法，已当场重写为实断言并复跑）。

## 4. WP0 契约要点（R-04 禁码交集）

- 禁码来源：`docs/EHAI-HACI-Implementation-Mapping.md` 状态「未实现、未引用、无 Provider、本轮严禁编写任何代码」。
- 与本轮 WP1 的交集判定：**决策原语模式（Binary/Choice/Ordinal）、selected_signal、概率解释、
  evidence_refs 契约、弃权语义**均未编写；Core 只做传输/生命周期信封。
- 四条设计红线（已写入契约 brief）：
  1. 只传信封与原始负载，逐字保留、不解析不改写不打分；
  2. 状态只用传输级（jsOk/jsTimeout/jsCancelled/jsTransportError/jsProviderRejected）；
  3. 内容级状态沿用 EHAI 冻结语义（如 csNoReliableCandidates），不新造二等状态；
  4. 授权只经产品侧 `IDbJudgeDomainGate`，Core 不含领域许可规则。
- 若主控将信封判为受限交付，契约 brief 中已列明可干净移除的单元+API 清单（移除不影响其余部分）。

## 5. WP1 实现与实测结论（逐条）

| 验收 | 结论 | 关键实测 |
|---|---|---|
| V-1 依赖与 UI 调用路径 | ✅ | 4 单元 uses 白名单通过；源码无 `Vcl./FMX./Winapi./FireDAC.`；扫描器正负校准；provider 回调内可读服务（锁外调用，不阻塞） |
| V-2 原语保真 | ✅ | Choice/Score/Noul 三类逐字返回（含 media type）；问题/判据/输入版本可回查；反射断言原始结果无 probability/score/signal/effect 字段 |
| V-3 失败分类 | ✅ | provider 抛异常→`jsTransportError` 且生命周期不丢、服务续用；timeout/rejected 原因逐字；`jsCancelled` 不并入故障；取消后重提取得新鲜结果 |
| V-4 陈旧隔离 | ✅ | 三条路径分别命中 `generation-superseded` / `input-version-changed` / `context-drift`；陈旧记录仅作审计，`LatestFresh` 取不到；当前结果不被覆盖 |
| V-5 有界收敛 | ✅ | 40→7（复用冻结 ≤7 守卫）；保留/丢弃引用逐条可寻（discarded=33，无一静默丢失）；陈旧排除计数=1；两次复跑映射一致 |
| V-6 无可靠候选/材料不足 | ✅ | 空集与全陈旧集复用冻结 no-reliable-candidates 态（不硬凑）；材料预检阻断并指名缺口；每次 Submit 只调 provider 一次（无静默重试）；计划按依赖确定排序、阻断步骤可定位 |
| V-7 领域门 | ✅ | 高分（score 0.99）无授权⇒不得通过（转人工确认）；有效 standing 授权按覆盖放行且**不要求重签**；过期/越域⇒拒绝；陈旧观测即便持有效授权仍拒绝 |
| 编排 | ✅ | 同题同输入异标签⇒上浮给人（不自动消解、不乘概率）；一致标签不虚构矛盾；环路计划拒绝排序；未知依赖登记不猜测；预检对输入排列确定 |

## 6. not_verified 与未闭债务

1. **真实提供商未测**：夹具只证明契约；WP5 的配置/授权覆盖/原始响应登记未做。
2. **产品未接入**：三入口（WP3）、两产品影子接入（WP4）、真实窗口/DPI/焦点（WP2）均未验；
   E-1 误按产品风险仍待验（沿用原结论）。
3. **程序哈希**：可执行的 SHA-256 未在本报告登记（仅源码与日志哈希）；提交前于 WP6 补。
4. **未提交**：按工单约定源码提交统一在 WP6 逐仓执行；本包保持工作树可复核状态。
5. **语义留名**：机器观测未转 `TEhaiTraceRecord`（冻结 meta-action 枚举只有人的动作）；
   AuthorityHolder 单独变化不被冻结 `IsEqual` 视为漂移（对象/范围变更会命中），授权改判由领域门
   在采用时刻按 basis 复查兜底。

## 7. 请主控复核

1. WP1 四单元与探针 64 项的独立复核（原始日志 + 哈希见 §2/§3）。
2. R-04 交集判定是否采纳（§4）；若判受限，按契约 brief 的移除清单处理。
3. WP2 前置：AXIS 真实编辑 Frame 样本仍缺（WP0 已登记），请主控指认样本来源或维持条件性放行。
4. 复核通过后按工单约定在 WP6 统一提交，本包不自行 commit。

—— 开发乙，2026-10-19 10:19:41 (GMT+8)
