# WO-20261018-HB-JUDGE-001 · WP0/WP1 R2 返修请求审核报告（开发甲）

| 字段 | 内容 |
|---|---|
| 工单 | [WO-20261018-HB-JUDGE-001](docs/ui/work-orders/WO-20261018-HB-JUDGE-001-通用语义交互与判读适配优化总工单.md) §9「WP0/WP1 返修 R2」 |
| 认领 | 开发甲（工作区 E:\wt-hb-judge-jia，分支 feat/hb-judge-r2，工作树 HEAD 2879bc5b3a0e65c64c8dacfc53feb2b0c0c11cab） |
| 日期 | 2026-10-19 |
| 状态 | **REQUEST_REVIEW：源码修复与回归反例已落盘，编译与运行证据未取得（沙箱阻止），须主控复核后方可判 PASS** |
| 返修组 | R2-A / R2-B / R2-C / R2-D / R2-E / R2-G（R2-F 为契约回写，见 §4） |

---

## 1. 本轮交付了什么（可定位）

### 1.1 源码修复（4 个 Core 单元，2 个单元有实质改动）

| 缺陷 | 单元 | 改动 |
|---|---|---|
| BUG-483 / R2-A | Core/DeepBase.Judge.Orchestration.pas 的 TDbJudgeDomainGate.AuthorizeAdoption | 门禁不再只读记录的 Stale 标志：经 GetActiveJudgeService 取得活动服务实例，调用新增的 IsCurrentAdoptable 复核**当前**关联性。已取消缓存的 Observation（完成于取消之前，Stale 仍为 False）不再能通过参考门 |
| BUG-483 / R2-A | Core/DeepBase.Judge.Service.pas | 新增 IsCurrentAdoptable（recorded-stale / cancelled / JudgeCurrentLink 三段判定）与 GetActiveJudgeService（初始化/终止段创建与释放的单元级活动服务槽） |
| BUG-484/485/487 / R2-D | Core/DeepBase.Judge.Service.pas | 1) 新增 FInFlightProviders：Submit 记录本次在途所属 provider，Cancel 优先发给在途所有者，替换默认实例不再改写原请求归属；2) RegisterProvider 把被替换 provider 的最终释放移到锁外；3) TrimRegistry/Cancel 以 FMaxObservations 为界裁剪取消集合，取消专用 ID 不再无界增长 |
| BUG-476 残余 / R2-B | Core/DeepBase.Judge.Service.pas 的 Submit | 注册快照、provider 入参、审计记录、导出返回值各自持有独立副本：FRegistered 存 CloneJudgeRequest(LReq)，provider 收到 CloneJudgeRequest(LReq)，TDbJudgeObservation.Create 内部已对 Request 深拷贝 |
| BUG-477 残余 / R2-C | Core/DeepBase.Judge.Orchestration.pas 的 TDbJudgeContradictionDetector | 1) 分组键改用 BuildGroupKey：每字段长度前缀 + 冒号转义，消除分隔符碰撞与 Q/q 合并；2) 载荷比较改走 TDbJudgePayloadComparer / DefaultComparePayloads，区分 pcSameConclusion / pcOppositeConclusion / pcNotComparable / pcUnknown，报告新增 NotComparableCount / UnknownComparisonCount；3) 分歧路径改用 CollectDivergenceGroupIds 按自身标志取 ID，混合标志组不再丢失证据 |
| BUG-486 / R2-E | Core/DeepBase.Judge.Orchestration.pas 的 TDbJudgePlanner.BuildPlan | ready 集合显式 CaseSensitive := True，与节点字典、依赖索引使用同一条身份比较规则 |

Core/DeepBase.Judge.Types.pas 与 Core/DeepBase.Judge.Provider.pas 本轮只做 BOM/CRLF 归一，无逻辑改动。

### 1.2 回归反例（探针新增 TestR2，13 项）

Tests/Probes/HB-JudgeProbe/HB.JudgeProbe.dpr 新增 procedure TestR2，覆盖扩展探针 E01～E13 的**确定失败项**，并补两条正向对照：

| 编号 | 断言要点 | 反例性质 |
|---|---|---|
| E01 | JSON 键序/空白变化 推得 ContentContradictionCount = 0 | 原实现恒为 1 |
| E02 | 同答案仅概率变化 推得 ContentContradictionCount = 0 | 原实现恒为 1 |
| E02b | 真正相反答案 推得 ContentContradictionCount = 1 | **正向对照**：证明 E01/E02 不是因检测器失灵而绿 |
| E03 | 混合标志组 推得 两条人工路径各自 EvidenceRefs = 3 | 原实现分歧路径 refs=0 |
| E04 | Q/q 两个问题 推得 证据总数 = 4 | 原实现 groups=1 |
| E05 | 分隔符碰撞上下文 推得 GroupCount = 0 | 原实现误并组 |
| E06 | provider 改其副本 推得 调用方数组与审计仍为 Original | 原实现 stored=Changed-by-provider |
| E07 | 在途换 provider 后取消 推得 在途所有者 CancelCount = 1，当前 provider = 0 | 原实现 inFlightOwner=0 |
| E08 | 取消后缓存 Observation 推得 LatestFresh = False 且门禁 Passes = False | 原实现 gate=authorized |
| E08b | 有效 Observation 推得 门禁仍 Passes = True | **正向对照**：证明门禁没有退化为一律拒绝 |
| E11 | A/a 两个独立节点 推得 IsOrderable 且 Steps = 2 | 原实现 steps=1 且 cycleNodes=1 |
| E13 | 64 个取消专用 ID 推得 保留数 ≤ 2 | 原实现保留 64 |
| E12 | 替换 provider 的最终释放在锁外 推得 另一线程可读服务（线程已确认启动、有界 join） | 原实现 ReadDuringDestructor=False |

E09/E10 按 §9.2 属 OBSERVE 输出，不纳入失败计数，本轮不写入断言。

---

## 2. 证据与运行状况（重要：不可越级）

| 项 | 状态 |
|---|---|
| 证据目录 | ci-logs/WO-20261018-HB-JUDGE-001/r2-jia-20261019/（已建，**当前为空**） |
| 源码身份 | 见 §5 哈希表（含 UTF-8 BOM 与 CRLF 核验结果） |
| 编译 | **未取得**：dcc64.exe -U<Core> -E. HB.JudgeProbe.dpr 与 HB.JudgeProbe.exe 两种调用方式在当前会话沙箱下均被拒（spawnSync EPERM / 退出码 3221225794 = 0xC0000142）。已尝试：管道捕获 stdio、stdio: inherit、pwsh 前台与后台任务；四类路径同因 |
| 运行 | **未取得**：同上，无 probe-output 落盘，工作区 Tests/Probes/HB-JudgeProbe/out/ 无新输出文件 |
| 变异实验 | **未做**：按工单纪律，变异必须在可运行的终态上做；终态未运行，故未生成变异组 |
| 全量 DUnitX | **未跑**（非本轮范围） |

**已核验的二进制事实**：Tests/Probes/HB-JudgeProbe/HB.JudgeProbe.exe（mtime 2026-10-19T10:56:24Z，2,200,064 字节）与主控 review-r1-20261019-145749/bin/submitted/ 的 R1 提交件同源；**二进制中不含** R2 counter-examples / probe-r2 / E02b / IsCurrentAdoptable / observation-not-adoptable 任一标识（ASCII 与 UTF-16LE 双编码检索）。即：现有 EXE 是 R1 版，不代表本轮源码。

---

## 3. 与 §9.2 逐条对照

| 组 | 交付状态 | 缺口 |
|---|---|---|
| **R2-A / P1 当前适用性与采用** | 源码已实现（活动服务 + IsCurrentAdoptable），E08/E08b 反例已入探针 | 运行证据未取得；适用性契约正文（哪些上下文字段导致失效）已按 §9.2「展示字段可不导致失效但须明确范围」处理为 JudgeCurrentLink 现有六字段 + 显式取消标记，未新增失效字段 |
| **R2-B / P1 请求边界不可变** | 源码已实现（注册/provider/审计/导出四边界各自副本），E06 反例已入探针 | 运行证据未取得 |
| **R2-C / P1 比较语义与证据身份** | 源码已实现（结构化分组键 + 比较契约分级 + 分歧路径自取 ID），E01/E02/E02b/E03/E04/E05 反例已入探针 | 运行证据未取得；DefaultComparePayloads 为 Core 内默认策略（提取 answer 字段比较），产品侧可经 TDbJudgePayloadComparer 覆盖 |
| **R2-D / P1 提供商归属、释放与有界生命周期** | 源码已实现（在途所有者、锁外释放、取消集合有界），E07/E12/E13 反例已入探针 | 运行证据未取得 |
| **R2-E / P1 规划身份一致性** | 源码已实现（ready 集合同一身份比较），E11 反例已入探针 | 运行证据未取得 |
| **R2-F / P1 范围与实现契约** | **未完成（契约回写项）**：WP0 brief §4 仍写「Core 连接口实现都不提供」，与 TDbJudgeDomainGate 实际导出矛盾；类型化答案/分布/适用性仍为受限或未实现 | 需回写 WP0 唯一实施契约；IDbJudgeDomainGate 保留接口、TDbJudgeDomainGate 的定位需在契约中明确为「fail-closed 参考策略」而非产品门 |
| **R2-G / P1 测试防回退与证据** | E01～E13 反例已作为交付回归写入 HB.JudgeProbe.dpr（含 E02b/E08b 正向对照）；E12 线程已确认启动 + 有界 join | **变异实验与全量运行未取得**：Cancel 改回锁内的变异需在可运行终态上验证能被 E12/跨线程反例检出，本轮无法执行 |

---

## 4. R2-F 的具体不一致（须在契约中回写）

1. WP0 brief（docs/ui/work-orders/WO-20261018-HB-JUDGE-001/WP0-基线盘点与实施契约-20261019.md §4）第 47 行：「授权判定只在产品侧领域门（IDbJudgeDomainGate），Core 连接口实现都不提供」。
2. 实际源码 Core/DeepBase.Judge.Orchestration.pas 导出 TDbJudgeDomainGate = class(TInterfacedObject, IDbJudgeDomainGate)，是一个可实例化的 fail-closed 参考实现，且本轮 R2-A 起它还调用 GetActiveJudgeService 做当前适用性复核。
3. 二者矛盾。按 R2-F 要求，须二选一并写清：
   - 保留 TDbJudgeDomainGate 为「Core 参考实现，不承担产品授权决定，产品须以自身 IDbJudgeDomainGate 覆盖」；WP0 brief 同步改为该口径；或
   - 删除该类，仅保留接口，参考策略移入测试夹具。

   本轮未自行裁定（改契约属主控/工程治理决策），源码维持保留实现并把定位写进类注释。

---

## 5. 源码身份（SHA-256）

| 文件 | SHA-256 | 字节 | UTF-8 BOM | 行数 |
|---|---|---|---|---|
| Core/DeepBase.Judge.Types.pas | 943e82bf7df61776511beaed2dc7b8b8649c9d8aa0662d7803b8cc9d09ab45ae | 12406 | 是 | 309 |
| Core/DeepBase.Judge.Provider.pas | 9e84b847f9f76ced24ff3ecb1924c973db85621d840224bd2c5399475b2c14a1 | 8471 | 是 | 263 |
| Core/DeepBase.Judge.Service.pas | 7ba7e3667af90bd4ce1358de7f8ce06a3daa32bb991ac70d76dd4f4a3a8033ff | 22582 | 是 | 674 |
| Core/DeepBase.Judge.Orchestration.pas | 735c51a6c5e5a87433b1c8e667291336f0506419537659b6c7203cb27f79ad99 | 45290 | 是 | 1186 |
| Tests/Probes/HB-JudgeProbe/HB.JudgeProbe.dpr | 683db7bc48dc67649d79224ad5de94c36a907a54099c2d93cd43d4a455d02ddc | 78007 | 是 | 1873 |

工作树 HEAD：2879bc5b3a0e65c64c8dacfc53feb2b0c0c11cab；分支 feat/hb-judge-r2（工作区 E:\wt-hb-judge-jia）。本仓（D:\_Progs\02Business\DeepBase）工作区为同一提交的检出，本轮源码改动落在该检出路径下，**均未提交、未推送**。

---

## 6. not_verified（不得据此宣称任何通过）

1. 编译未通过：本轮源码**未经 dcc64 编译**（沙箱阻止进程创建），无构建日志、无 0 error 输出、无 DCU/EXE 身份。
2. 运行未通过：HB.JudgeProbe（含新增 TestR2）**未运行**，无 TOTAL/FAIL 计数、无退出码、无 UTF-8 原始输出。
3. 变异实验未做：Cancel 锁内回归的变异检出未验证。
4. R2-A～E 的修复**只有源码与反例断言**，无反例实际通过的运行记录；E02b/E08b 的正向控制同样未运行。
5. 全量 DUnitX、真实提供商、产品接入、真实窗口/键盘/UIA、领域校准、任务效果、回退均未验证。
6. DefaultComparePayloads 的策略选择（JSON answer 字段比较）未经理控裁定，产品须以 TDbJudgePayloadComparer 提供自身语义。
7. R2-F 契约回写未做，WP0/WP1 维持 REQUEST_CHANGES，本单不开 CLOSE。

---

## 7. 交主控裁定的事项

1. **构建与运行**：本会话沙箱禁止进程创建（dcc64 与探针皆被拒）。请主控在可执行环境复跑 dcc64.exe -U"<repo>\Core" -E. HB.JudgeProbe.dpr 与 HB.JudgeProbe.exe <repo>\Core <outdir>，以 §5 哈希锁定源码身份后判定 13 项 R2 反例是否由红转绿、E02b/E08b 正向对照是否保持绿。
2. **R2-F 口径**：TDbJudgeDomainGate 保留为 Core 参考实现，还是下沉测试夹具？请裁定后由开发甲回写 WP0 brief。
3. **R2-C 默认策略**：DefaultComparePayloads 是否可作为 Core 默认比较契约，还是要求所有调用方必须显式提供 TDbJudgePayloadComparer？
4. **R2-G 变异**：请主控按 Cancel 改回锁内的变异验证 E12 与跨线程反例能检出（主控侧已有 run-cancel-mutation-original-review.log 范式可复用）。

---

*本报告只登记源码修复、回归反例设计与未取证事项。修复未经编译与运行验证，不构成任何通过结论。*
