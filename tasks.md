# DeepBase 任务清单与审查跟踪

> 本文件只保留**未完成**与**进行中**工作。已完成任务见 `history.md`，
> 逐条 Bug 详情见 `bugfix.md`（BUG-334 ~ BUG-473 / BUG-CR-xxx / BUG-META-xxx 编号），完整审查报告见 `CodeReview/20260902-Framework-Audit.md`。
> 状态图例：☐ 未开始 · 🔧 进行中 · ✅ 已完成/已修复（回归通过）· ⏸ 暂缓 · ❌ 不做（注理由）
> 提交规则：Delphi 13.1 (Compiler 37) on Win64，优先采用现代语法，每个 ✅ 必须附 DUnitX 回归并通过编译门禁。

## 当前基线（主控 2026-10-11 对账）

- 编译器环境: Embarcadero Delphi 13.1 (Florence / Compiler 37.0) on Win64 (`dcc64.exe`)
- 单测基线: 全量 5047 found / 5035 passed / 7 failed（证据 `.tmp/mcverify/fullrun.log`，ORPHANFIX 验收）；HEAD `21c9855`
- 已闭环（已迁 `history.md`）: WO-20260903-001 · WO-20260902-001/002 · WO-20260904-001/002R/003/004/005R · WO-20260905-001/002 · CLASSG-R · ORPHANFIX · CDPSKELETON · WAKEWORDLEAK · EMPTYTEST
- 在途工单:
 - ✅ `docs/WO-20261011-甲-META01-元系统阻断级修复工单.md` + `docs/WO-20261012-甲-META01R1-F1返工与提交工单.md`（开发甲）：R1 复验通过，两笔提交已执行（cd52161/e84dfed）
 - ✅ `docs/WO-20261012-主控-BIG01-甲乙收尾与P3攻坚大工单.md`（甲部分 F2+Property6+建档：验收结论 `CodeReview/20261012-AUDIT-主控-BIG01-验收结论.md`，`0c5a169` 入账；乙 P3 = P3ARCH02 A1~A5：验收结论 `CodeReview/20261013-AUDIT-主控-P3ARCH02-验收结论.md`，`de7270c` 入账——两行旧记录合并于此）
 - ✅ `docs/WO-20261011-乙-P3ARCH02-架构纪律与剩余P1工单.md`（开发乙，A1~A5 完成交付，回执 `CodeReview/20261013-AUDIT-乙-P3ARCH02-交付回执.md`）
 - ✅ `docs/ui/work-orders/WO-20261017-MC-乙-HBMERGE-HB视觉余量与门禁修复合并大单.md`（唯一开发乙）：T1~T6 串行全量完工原子提交；T7 验收无遗留已关闭；§七-NOISE 补做段完工（主控验收通过）；§八-PIPELINE 补做段完工（裁定默认注册，CLI.Pipeline 55/55 全过 0 泄漏 + 自定义 Filter 路由与生命周期修复，双模式门禁 EXIT=0，报告已就绪）
 - 🟠 `docs/ui/work-orders/WO-20261017-MC-乙-FLAKYAV-存量崩点与flaky收口.md`（唯一开发乙，P1，**§六 补做验收 PARTIALLY ACCEPTED → RE-OPEN 收窄为 §九 §6-R1**，结论件 `CodeReview/20261018-AUDIT-主控-乙-FLAKYAV-S6-验收结论.md`）：**达成**——Gate#6 全量两形态转绿（判据一字未改，census 差集扣除 + 3 次上限，主控亲验机制触发）、零新增红（42→40，集合级差集恰为 Gate2/Gate6）、P1/P2/P3 订正落地（P2 字节账 blob 27,147→27,201 = 磁盘 27,453→27,507）、五门+编译门亲跑 EXIT=0。**打回 2 项**——① Gate#2 根因未定位（自认未复现失败现场，修法为 6 项并发 nudge = 兜底）；② `Tools/CLI/DeepBase.CLI.Interactive.pas` 越界且不必要（`Run` 全库无测试调用面；`PeekNamedPipe 可用字节=0 ⇒ Break` 会把「暂无数据」当 EOF，慢速管道输入被静默丢弃）。**§九 §6-R1 已交**：6 项 nudge 全撤、探针保留；EOF/open-pipe 两形态全量 5384/36/5308/10/30/0，红集合 40 与基线逐项相等，Gate#2 2.160/5.080ms 绿；CLI 生产件与 `47f05f2` 零 diff 且 open-pipe 出汇总行；证据变更登记已补。**仍未达成**：Gate#2 红色现场三次跑均未复现 ⇒ 根因未定位（按 §九(d) 记新读数+新假说，不预写结论）。报告 `CodeReview/20261018-AUDIT-乙-FLAKYAV-S6R1-交付报告.md`
 - 🔧 `docs/WO-20261014-甲-FEAT01-Features审计工单.md`（**承接改判乙**，2026-10-17：原派甲闲置 3 天无交付 + 老板「一个开发」指令 ⇒ 改判唯一开发乙；排在 FLAKYAV 之后串行；先出缺口清单再动手）
 - ✅ `docs/WO-20261013-乙-PG01-PG真库联机验证工单.md`（开发乙）：真库联机完成（DoQry PG 9/9、CR-003 2/2、CR-014 2/2，均真连 `127.0.0.1:5432/bcw_runtime`，密码仅进程环境变量）；报告 `CodeReview/20261018-AUDIT-乙-PG01-交付报告.md`，CR-003/CR-014 两行按实测回填（主控复核后关）
  - 🔧 `docs/WO-20261026-HB-开发乙-UISHELL-R4-D6静默软件终态与H5封装总工单.md`(唯一开发乙，一次性终态单)：**已闭合**——D6-0 基线与 linked-worktree 钩子修正（五类门禁用例）、D6-Q 老板桌面零干扰（默认入口无屏、未授权写 `H5_NOT_AUTHORIZED` receipt 并零副作用退出）、D6-1 协调器四路可注入 seam + 2000 ms 稳定窗（7/7 反例过、同二进制三轮签名一致）、D6-2 审计器默认路径无屏化 + 删除 `MonitorCount = 1` 写死、D6-3 跨进程恢复（`UIShell.R3Audit state` 20/20）、D6-5.1 Win64 14/14 包 + Gallery/探针/审计/consumer 构建、D6-5.2 同刻 manifest（consumer 7/7）、D6-5.5 九个结构化单变量反例 9/9、D6-7.5 SSOT 更新。**未清**：D6-5.3 DUnitX 全集单进程跑完后 `0xC0000005`——根因已确认为 DUnitX 多 fixture `--run:` 过滤串缺陷（单 fixture 正常、全集直跑 4625 个测试正常），已用每 fixture 一进程的驱动规避，DUnitX 侧待报修；D6-4 外部 UIA 客户端一次达到 18/0 但宿主二进制不可稳定复现（同 pristine 源码重建后稳定崩，七类假说全部否证）；D6-6 授权后联合 H5 实机轮次（待老板安排时段 + `HB_ALLOW_INTERACTIVE_H5=YES`）。两项未清根因均见 `docs/debt.md`。报告 `CodeReview/20261026-HB-UISHELL-R4-D6-开发乙-请求审核报告.md`



## 登记债务（待治理）

- **DEBT-20260905-001** ⏸ `DeepBase.DataBinding.pas:109` / `DeepBase.Services.Interfaces.pas:47` 占位 GUID `{A1B2C3D4-...}` 复用（待接口治理统一换发）
- **BLOCKED-39X-DATA** ⏸ 3.9.x 列签名待 dump（WO-20260902-002 FIX-D 占位 `e4a7b3c9f1`）
- **CR-606** ⏸ Perception 两测试 VM 图形会话允许红（StaticPair/InjectedBitmap）
- **新增** 🟠 部分闭环：flaky/AV 四项 ⇒ `WO-20261017-MC-乙-FLAKYAV`：Property6（无 AV，基线订正）+ BUG009/054/059/060 **已闭环**；**Gate#6 已闭环**（全量两形态绿，判据未放宽）；**Gate#2 绿但根因未定位**（§九 §6-R1 已补做：nudge 全撤后两形态仍绿，红色现场未复现，根因仍缺证）。台账订正：「open-pipe stdin 下全量必挂（CLI REPL ReadLn）」归因**作废**——`Tools/CLI/DeepBase.CLI.Interactive.pas:1664` 改动前即文件末行 `end.`，`Run` 无测试调用者，open-pipe 在脱离启动器下完整跑完 5380 案

## 一、🔧 P0 待环境验证转正（乙 A5 跟进）

| ID | 验证动作 | 涉及 | 状态 | 结论措辞 |
|---|---|---|---|---|
| CR-002 | POSIX 冒烟不可验（CI Windows-only 自举无执行面） | Core\DeepBase.Crypto.OpenSSL.pas | ⏸ 挂起 | 因 CI 运行环境仅配置 Windows-latest 节点，POSIX 构建与冒烟测试当前不可执行，标记为挂起待跨平台 CI 矩阵建立 |
| CR-003 | PG 实测出队（需真库） | Persistence\DeepBase.DB.JobQueue.pas | ✅ 已验（2026-10-18 真库） | `TTestDBJobQueuePG` 2/2：独立 schema `deepbase_cr003_test` 自建自删；`LIMIT 1 ... FOR UPDATE SKIP LOCKED` 由「另一会话锁住队首行 → 出队跳到次行、锁行仍 pending」实证。证据 `TestResults/pg01-jobqueue.xml` + `.tmp/pg01-jobqueue.log`（连接 127.0.0.1:5432/bcw_runtime，密码来自环境变量） |
| CR-005 | >2^53 专项用例（BUG338 测的是 Trim）| doQry\src\uDoQryExecutor.pas | ✅已验 | 甲 M8 已补 `CR005_DoQryInt64Precision` 3 用例通过 |
| CR-006/007/012 | 运行时用例；verify_doqry 独立编译验证 | doQry\uDoQryLegacy.pas | ✅ 已验 | .\Scripts\verify_doqry.ps1 独立编译验证 ALL PASS 且已纳入 CI 脚本 |
| CR-014 | PG 实测删除用户/角色事务路径 | Authorization.FireDAC | ✅ 已验（2026-10-18 真库） | `TTestAuthorizationPG` 2/2：独立 schema `deepbase_cr014_test` 自建自删角色/用户（不碰既有角色）；DeleteRole/DeleteUser 的 OwnTx 双语句事务路径真跑，级联清 `auth_user_roles` 且对侧对象保留、事务已提交。证据 `TestResults/pg01-authz.xml` + `.tmp/pg01-authz.log`（连接 127.0.0.1:5432/bcw_runtime，密码来自环境变量） |

## 二、🟠 审计剩余高优（乙 A4；C-CON-03 已关闭）

### P0 — 状态更新

| ID | 模块 | 描述 | 去向 | 状态 |
|----|------|------|------|------|
| P-DB-05 | `DB.ConnectionPool.Destroy`（`:204` 持锁直释） | 无 drain 即 Free pool | 乙 A1 先落 | ✅（A1 已落：Shutdown 5s 有界排干 + 超时 Extract 剥离在途项 leak > UAF） |
| P-DB-06 | `DB.StatusMachine` | `GetTableDef:288` 无锁并发 Register | 乙 A4 | ✅（A4 已落：锁内快照与校验，Def 不暴露无锁区，回归用例 Test_P_DB_06） |
| P-DB-07 | `IntentClarification.Storage` | `StrToFloatDef` 受 locale 影响 | 乙 A4 | ✅（A4 已落：StrToFloatDef 统一 TFormatSettings.Invariant，回归用例 Test_P_DB_07） |
| C-CON-02 | `FileWatcher` NotifyChange | `edmMainThread` 异步计数/drain 缺口 | 乙 A4 | ✅（A4 已落：IFileWatcherGuard 接口守卫，废止 FreeAndNil 裸释放，Destroy 排干 MainThread 队列，回归用例 Test_C_CON_02） |
| CR-291 | `Resilience.Bulkhead` | 快速路径空等 / 析构排空 | 乙 A4 | ✅（A4 已落：快速路径有界等待 Min(200, FQueueTimeoutMs)，Destroy 3s 有界排干，回归用例 Test_CR291） |
| ~~C-CON-03~~ | ~~`Resilience.Timeout`~~ | ~~TManagedWorker 重构已消除，关闭~~ | — | ✅（本轮订正） |

### P1 — 节选（完整清单见审计报告 §三）

| ID | 模块 | 描述 | 去向 |
|----|------|------|------|
| C-SEC-05 | Authorization | Session token 常量时间比较 | 乙 A4 |
| C-CON-05 | ObjectPool | 回调持锁死锁风险（FIX-1 后复查） | 乙 A4 |
| C-CON-06 | EventBus | `edmMainThread` Queue 未计入 FAsyncCount | 乙 A4 |
| C-MVVM-01 | MVVM | Wait 超时后悬空 Self | 乙 A4 |
| P-DB Pool/DoQry | 多项 | Release 复活 Invalidate、INFO→Debug SQL 泄露、JobQueue 事务隔离不一致 | 乙 A4 |
| HB-01 | HB Types | uses 冗余 | Backlog |

### Features 待审（F3→F9，20260825 交接文档优先级；9 月 A/B/C/D 战役部分覆盖，缺口待清点）

> 已派单：`docs/WO-20261014-甲-FEAT01-Features审计工单.md`（**承接改判唯一开发乙**，2026-10-17：原派甲闲置 3 天 + 老板「一个开发」指令；先出缺口清单再动手，顺带 F1 小修；排在 FLAKYAV 之后）

- F3 Commerce · F4 Desktop + Inference · F6–F7 IntentClarification · F8–F9 Speech · Governance / DeepFlow 独立审阅

## 三、🟡 剩余 CR 子项（乙 A4；修不完留名转下批）

### Core
- [ ] CR-268 余项：edmAsync handler 异常接入 OnError 统计通道
- [ ] CR-283 余项：XML/Binary 嵌套空对象行为待 Owner 追加决策
- [ ] CR-284 余项：Reflection FromString 可诊断化 / DeepClone 真递归
- [ ] CR-286 余项：Template 未闭合标签报错 / 自定义分隔符 / 引号感知切分
- [ ] CR-287 余项：代理对 / 换行保真 / IgnoreBlankLines / IsBinary 统一
- [ ] CR-288 余项：插件 psLoading 拒绝 / 门禁回滚 / 泄漏 / 拓扑排序
- [ ] CR-289 余项：Finalize 锁内复查 / WhenReady 入锁 / 失败回滚
- [ ] CR-291 余项：Bulkhead 快速路径空等 / 析构排空
- [ ] CR-292 余项：IgnoreIf 生效 / 动作锁外化 / FromJSON 白名单
- [ ] CR-293 余项：UpdateUser 合并活体 / token 单临界区+哈希 / 审计异步
- [ ] CR-295 余项：CheckAll 原子性 / TryExecute 保类型
- [ ] CR-299 余项：ISO 偏移量与小数秒
- [ ] CR-310 余项：Plural 小数 Invariant 化
- [ ] CR-311 余项：MVVM 保类型 / 关停 SelfRef
- [ ] CR-313 余项：CSV 公式前缀 / DOCX 转义复核
- [ ] CR-317 余项：GBK 乱码 UTF-8 重写（并入甲 M5 门禁）

### Persistence
- [ ] CR-231 Migrations 数值排序
- [ ] CR-233 EnsureSchemaIfNeeded 原子化
- [ ] CR-235 StatusMachine 乐观守卫+裸指针收敛
- [ ] CR-236 ORM Count 方言 / CreateTable PG 分支
- [ ] CR-240 Logging legacy 一次性切换 / 枚举钳制

### Tools/Infra（甲 M9）
- [ ] doQry 纳入主测试图；`Scripts\verify_doqry.ps1` 接入 CI

## 四、🔵 Backlog（低优）
- CR-601 性能族 · CR-602 安全加固族 · CR-603 API 语义族 · CR-604 卫生族
- CR-605：Config 写门禁 4000 已校准；语句缓存可回调 5000
- CR-607 raw-stream 重载 · 存量 App.LogLevel 迁移语句观察一版后移除
- 架构 SSOT：PBKDF2 三实现合并、Protection/Crypto 双栈 deprecation、Shutdown 协议统一文档化（乙 A1 协议页先行）
- P3 全量（CR-404/405/406/407）：本轮只做 CR-402/403（乙 A1/A2），余下入 Backlog
 - 🟠 `docs/ui/work-orders/WO-20261017-MC-乙-FLAKYAV-存量崩点与flaky收口.md`（唯一开发乙，P1，**§6-R1 验收 PARTIALLY ACCEPTED**，结论件 `CodeReview/20261018-AUDIT-主控-乙-FLAKYAV-S6R1-验收结论.md`）：**Gate#6 已闭环**；**Gate#2 = 判据恢复原文 + 零兜底 + 诊断就位，两形态全量绿，但根因未定位**——撤除全部 6 项 nudge 后仍绿（实锤 S6 nudge 与红色消失无因果），探针已固化，待下次自然复现 `frame 0 did not paint` 自动落盘 `diag frame0`；**B-1 挂起，不阻塞其它队列**。CLI 生产件已撤至与 `47f05f2` 零 diff，「open-pipe 必挂于 CLI REPL」归因终局确认作废

主控 2026-10-19：HB-JUDGE WP0/WP1 为 REQUEST_CHANGES_R3；开发甲执行原总工单 §10。旧 88/12/11 探针通过；新反例6失败、Cancel锁变异漏检。状态与补做内容只在[总工单§10](docs/ui/work-orders/WO-20261018-HB-JUDGE-001-通用语义交互与判读适配优化总工单.md#10-wp0wp1-返修-r3主控独立复核--开发甲执行)维护。

开发甲 2026-10-19 R3 交付登记（未提交、未推送）：R3-A 去除全局服务兜底、门禁改须指名产生观测的服务（J04/J05）；R3-B 分组键加入选项集指纹、Core 无 JSON 启发式（J01/J02/J03）；R3-C 在途句柄按 RequestId 加代次键控、Cancel 只取在途代次（J06）；R3-D Core 门不再调用 Covers 与 IsValidAt、不产生 aoAuthorized，静态守卫 STAT-4（J05b）；R3-E 新增真实跨线程 Cancel 锁反例 R3E（与 E12 分工）；R3-F 部分完成，WP0 brief 第 4 节未回写。送审：[R3 请求审核报告](CodeReview/20261019-HB-JUDGE-WP0WP1-R3-开发甲-请求审核报告.md)；源码身份见 ci-logs/WO-20261018-HB-JUDGE-001/r2-jia-20261019/source-identity-r3.md。编译与运行证据未取得：本会话沙箱禁止进程创建（dcc64 与探针四条路径均被拒，EPERM 或 0xC0000142），无 TOTAL/FAIL、无退出码、无变异组；不得据此宣称任何通过。

主控 2026-10-19：HB-UISHELL P0独立契约接受保留，P1为REQUEST_CHANGES_R1；开发乙按[原工单§10](docs/ui/work-orders/WO-20261019-HB-UISHELL-001-界面公共承载底座下放与AXIS消费工单.md)补做。49项通过不覆盖新反例；各产品按单项真实交付消费，不设整单停工门。

2026-10-19主控追加核对：HB-UISHELL原9项反例已通过，追加5项边界失败，P1仍REQUEST_CHANGES_R1。唯一处置源：[原工单§11](docs/ui/work-orders/WO-20261019-HB-UISHELL-001-界面公共承载底座下放与AXIS消费工单.md)。独立部分按原依赖继续。


2026-10-19主控R3复核：WP0/WP1为REQUEST_CHANGES_R4；整套编译失败、独立服务3项失败及无效锁反例的补做只在[原工单§11](docs/ui/work-orders/WO-20261018-HB-JUDGE-001-通用语义交互与判读适配优化总工单.md)维护。旧环境受阻报告保留历史，不代表当前构建事实。
开发甲 2026-10-19 R4 交付登记（未提交、未推送；实施工作区 D:\_Progs\02Business\DeepBase，已按 §11.1 归属自纠）：R4-A 将 DeepBase.Judge.Service 移入 Orchestration 的 interface uses（修 E2003）；R4-B 增加 FServiceInstanceId 与 FSubmitSeq/FSubmitSeqById 三层不可复用身份（S01/S02）；R4-C 在途键改长度前缀编码 EncodeInFlightKey/TryDecodeInFlightKey（S03）；R4-D 给 fixture 增加 CancelBody/ReleaseBody 回调域，E12 与 R3E 的 reader 改在真实回调区间内启动、确认进入并有界 join；R4-E 保持无比较器即未知并补 R4E-a/b/c 正负对照；R4-F 恢复 LKeys.CaseSensitive 与 CollectDivergenceGroupIds 混合标志取证，删除无效分支；R4-G 从 Core 删除 TDbJudgeDomainGate 类，参考门移入测试夹具 TProbeReferenceDomainGate，静态守卫 STAT-4 加强；R4-H 回写 WP0 brief §4 并新增 §4.1 能力表，探针按职责拆为 Types/Fixtures/Rework 三单元（dpr 2451 行降至 1503 行）。送审：[R4 请求审核报告](CodeReview/20261019-HB-JUDGE-WP0WP1-R4-开发甲-请求审核报告.md)；源码身份见 ci-logs/WO-20261018-HB-JUDGE-001/r4-jia-20261019/source-identity-r4.md。编译与运行仍未取得：本会话沙箱禁止进程创建（spawnSync EPERM / 0xC0000142），无 TOTAL/FAIL、无退出码、无变异组；不得据此宣称任何通过。
开发甲 2026-10-19 R5 交付登记（未提交、未推送；实施目录 D:\_Progs\02Business\DeepBase）：R5-A 八份文件统一为单个 UTF-8 BOM（原 dpr 有 11 个）、补回 Orchestration 缺失的 end.、重建 Fixtures 单元使声明与实现各归其位（并补 R2Obs 声明）、Emit 提升为 public 修 E2361；R5-B E12/R3E 的 reader 改为在回调内有界观察并把 join 移到锁释放后（WaitFor(5000)），两种锁内回退不再 8 秒超时；R5-C FCancelled 启用 CaseSensitive 使取消标记与登记同一身份规则、实例号改 TInterlocked.Increment，新增 T02a/T02b/T02c 大小写反例；R5-D E02b/E03/E04/J03 接入显式比较器、J03 输入 pinned 为同问题仅选项不同并加 J03b 正对照、R4E-b/c 改为断言计数、删除 dpr 中 TestR2/3/4 的重复调用；R5-E brief §4.1 改三态列（源码存在/可编译/已运行）、修正参考门指向 Fixtures 单元、同步 §6 交付物清单。送审：[R5 请求审核报告](CodeReview/20261019-HB-JUDGE-WP0WP1-R5-开发甲-请求审核报告.md)；源码身份见 ci-logs/WO-20261018-HB-JUDGE-001/r5-jia-20261019/source-identity-r5.md。编译与运行仍未取得：本会话沙箱禁止进程创建（spawnSync EPERM 或 0xC0000142），build 日志 0 字节，无 TOTAL/FAIL、无退出码、无变异组；静态自检（BOM/结构/跨单元符号）不替代编译。
开发甲 2026-10-20 R6 交付登记（未提交、未推送；实施目录 D:\_Progs\02Business\DeepBase）：R6-A 对照本机 Delphi37.0 RTL 修正 E2034 —— TThread.WaitFor 无超时重载（System.Classes.pas:1922），WaitFor(Timeout) 属 TEvent（System.SyncObjs.pas:94）与 TMultiWaitEvent，两处线程句柄改回无参 WaitFor，有界性改由 reader 最后设置的完成事件提供，超时不释放仍在运行的线程与其服务/事件；R6-B J03/J03b 统一使用 approve/reject 与同一 LCmpApprove 比较器，仅选项含义对调，J03 收紧为 count=0 且 GroupCount=0、J03b 为 1 且 1，删指纹后 J03 必红而 J03b 仍绿；R6-C brief §4.1 按本轮身份回写三态（注明上一版完整探针 BUILD EXIT=1 已由 R6-A 修复但未经编译器确认、旧版 J03/J03b 删指纹后仍 2/2 漏检）。送审：[R6 请求审核报告](CodeReview/20261020-HB-JUDGE-WP0WP1-R6-开发甲-请求审核报告.md)；源码身份见 ci-logs/WO-20261018-HB-JUDGE-001/r6-jia-20261020/source-identity-r6.md。编译与运行仍未取得：本会话沙箱禁止进程创建（spawnSync EPERM 或 0xC0000142），无 TOTAL/FAIL、无退出码、无变异组；15 处 WaitFor 与 RTL 签名逐一比对的静态自检不替代编译。
开发甲 2026-10-20 R7 交付登记（未提交、未推送；实施目录 D:\_Progs\02Business\DeepBase）：基线为主控 §14.1 实测完整入口 BUILD EXIT=0 / TOTAL=133 / FAIL=4 / RUN EXIT=4（R6 构建阻断已消除，不得再记未构建）。R7-A 修正四红：V-1.1 扫描器先 StripDelphiComments 再切分并折平换行（注释保留、不删源码注释），新增三条标定（合法注释接受 / 注释旁真实禁用单元仍拒绝 / 仅注释提及不算依赖）；C04 断言改为「未被采用且原因为已声明失效原因之一 submit-superseded 或 generation-superseded」并加「重试落定后最新提交重新可采用」正面对照；C07-a 拆为无比较器（未知计数>0 且内容矛盾=0）与有比较器（内容矛盾=1 且标签分歧=1）两类，C07-b 要求两条人工路径各自非空 EvidenceRefs，比较器以局部变量绑定。R7-B 闭合 E12/R3E 超时资源生命周期：线程/事件/服务仅在完成事件确认后同分支释放，超时不释放并显式输出 FAIL（reader did not finish within the bounded wait）。R7-C brief §4.1 按本轮身份回写三态并明示修复后未经编译器确认。送审：[R7 请求审核报告](CodeReview/20261020-HB-JUDGE-WP0WP1-R7-开发甲-请求审核报告.md)；源码身份见 ci-logs/WO-20261018-HB-JUDGE-001/r7-jia-20261020/source-identity-r7.md。编译与运行本轮仍未取得：本会话沙箱禁止进程创建（spawnSync EPERM 或 0xC0000142），无法确认四红是否转绿；三种回退变异亦未复核。
开发甲 2026-10-20 R8 交付登记（未提交、未推送）：基线为主控 §15.1 实测完整入口 BUILD=0 / TOTAL=138 / FAIL=1 / RUN=1（唯一红项 V-1.3 banned unit next to a comment）。R8-A 修 uses 扫描的词法边界——把 StripDelphiComments 提到按行切分之前，使行注释不再吞掉其后的真实依赖、注释内分号不再提前结束 uses；复用现有剥离能力不另造扫描器，保留源码注释与全部负例，并新增「多行 uses 注释后的禁用单元」「注释内分号后的禁用单元」两条反例（连同 R7 三条合计五条）。R8-B 新增 TProbeResourceOwner 作为显式所有者，闭合三路归还：正常完成立即释放、超时且 reader 仍活动时移交有界回收线程并在迟到完成后释放全部对象含 owner 自身、reader 创建前异常仍释放已建服务与事件；释放一律 join 后 free，保留有界观察与显式超时 FAIL，移交后测试不再 Free owner；E12/R3E 同规则，R7-B 的 UAF 修正不回退。R8-C brief §4.1 按本轮身份回写（BUILD0/138/FAIL1/RUN1，C04/C07/R4G/两条锁反例已通过不得再记全红）。送审：[R8 请求审核报告](CodeReview/20261020-HB-JUDGE-WP0WP1-R8-开发甲-请求审核报告.md)；源码身份见 ci-logs/WO-20261018-HB-JUDGE-001/r8-jia-20261020/source-identity-r8.md；扫描器算法模拟（非编译证据）scanner-sim-out.log 为 4/4。编译与运行本轮仍未取得：沙箱禁止进程创建（EPERM 或 0xC0000142），无法确认 138 项全绿；三种回退变异亦未复核。
开发甲 2026-10-20 R9「Core 非视觉可消费交付整包」登记（未提交、未推送）：基线为主控 §16.1 实测——完整原入口 BUILD=0 但 RUN=1 且**未到汇总**，E12 断言后 `EAccessViolation`；另报回收线程自等待。**A 已修**：(1) 删除 E12 finally 中对已最终析构 provider 的 `LP1.ReleaseBody := nil` 悬空写入，不保留额外强引用以维持最终释放边界测试效力；(2) `TProbeResourceOwner.Destroy` 不再 join 回收线程（消除自等待），回收线程改 `FreeOnTerminate := True` **自归还**，`FinishHandover` 先 join 迟到 reader 再释放 owner，四条路径（正常/迟到/reader 前异常/移交未发生）各归还一次。**B**：既有测试主题与标定原样保留，四文件 1640/944/298/166 行均低于 2000 行阈值，删除失效局部句柄 `LReaderHandle`。**C/D**：既有覆盖原样保留未新增断言（提交分类/重试/失效/S 系列/大小写/深拷贝/E07,E12,R3E/编排/比较器/参考门），本轮未运行。**E**：新增独立最小消费样例 `HB.JudgeConsumeSample.dpr`（S1 正常观测可回查、S2 切上下文后旧观测不可采用且历史保留、S3 缺材料/矛盾/未知/环依赖转人工），仅本地合成、首行明示非产品采用。**F**：新增 `Run-JudgeVerification.ps1`，冻结当前工作区九个源码（含未提交）并 `-B` 隔离构建、取直接退出码与超时标志、六类失败互不混淆。**G**：三种变异未做；生命周期三路径以 `lifecycle-model.js` 建模 9/9（明确标注非编译证据）。**H**：brief §4.1 按本轮身份重整三态。报告 [R9 交付报告](CodeReview/20261020-HB-JUDGE-R9-开发甲-Core离线交付整包-交付报告.md)，清单 ci-logs/WO-20261018-HB-JUDGE-001/r9-jia-20261020/DELIVERY-MANIFEST.md。**沙箱仍禁止进程创建**（EPERM 或 0xC0000142），两入口未构建未运行，§16.4 准出第 1 项未达成，**不自报通过**。
开发甲 2026-10-20 R10 验证交付收口登记（未提交、未推送）：主控 §17.1 已核 Core 与消费样例通过（完整探针 140/0、消费样例 SCENARIOS=11/FAIL=0、三变异各只新增 R3E/E12/J03、生命周期正常/异常/迟到三路实跑通过、回收线程自等待已消除），本轮**不动 Core**。§17.2 四个脚本缺口全部修复：**A** 源集由 9 扩为 11（补 `Core\DeepBase.EHAI.Types.pas`，冻结区镜像仓库目录，搜索路径 Core+Probes 并置，产出全部导到 out/，冻结区不再被写入）；**B** 每入口独立参数契约（Probe 无参、ConsumeSample 只传专属输出目录）、固定 WorkDir、子进程显式 `WINSTA=winsta0`/`DESKTOP=default`、有界等待且只杀自有子进程、原始字节单列；**C** 成功须同时满足非零计数+FAIL=0+RESULT PASS+退出 0+无超时，六类失败改由原始退出状态分类（原生 NTSTATUS 集合，不靠异常文字正则），并修掉主控实测的 false-green；**D** 新增 `-Mutants`/`-MutantDir` 受控变异（私有副本替换→独立构建运行→校验恰好新增一条失败→丢弃副本）；**E** `run-records.json` 结构化记录（UTC 起止/命令/输入/哈希/退出码/超时/分类）。证据：`classifier-model.js` 自验 TOTAL=10 FAIL=0（含主控 false-green 与原生状态码两条反例）、17 项结构检查全通过。报告 [R10 交付报告](CodeReview/20261020-HB-JUDGE-R10-开发甲-验证交付收口整包-交付报告.md)，清单 ci-logs/WO-20261018-HB-JUDGE-001/r10-jia-20261020/DELIVERY-MANIFEST.md。**未达成**：脚本本身在本会话无法执行（沙箱 EPERM/0xC0000142），无脚本自身构建/运行证据；三种变异未执行；全量 DUnitX、40 红与 300 秒未改签；整单不 CLOSE。
开发甲 2026-10-20 R11 执行与证据验证整包登记（未提交、未推送）：基线主控 §18.1——原样脚本 Probe 真实 140/**10**、消费样例 11/0，同 EXE 正确参数下 140/0，故 10 红属**调用路径**；Core/探针/样例本轮**零改动**。五个脚本缺陷全部修复：**A** Probe 真实契约为**两个参数**（ParamStr(1)=Core 目录、ParamStr(2)=输出目录，原写「无参」导致回落到不存在的 Core 路径），Consume 一个参数；正常与变异共用 `Invoke-Entry` 单一封装；**B** 标准句柄直接重定向到文件保留**原生字节**（不再 ReadToEnd 解码后写 UTF-8），字节数/哈希取文件实际字节，桌面经 `CreateProcess` + 真实 `STARTUPINFO.lpDesktop`（不再用 WINSTA/DESKTOP 环境变量冒充），超时仅 TerminateProcess 自有子进程并有界收束；**C** 两种锁变异改投 `Core/DeepBase.Judge.Service.pas`（原误投 Rework.pas 导致 E1038），指纹变异投 Orchestration；判据改为解析 `[FAIL] <id>` 的**精确差集**（恰好一条新增、即命名用例、基线失败不消失、分类为 TEST_FAILED），可拒绝「目标项 PASS 而无关项 FAIL」负控制；附 3 份完整替换源与逐份 diff；**D** 每次调用独占 `run-NNN` 目录（do/while 探测），同一 EvidenceDir 连跑不覆盖首败；**E** 报告/清单/brief 修正「Probe 无参」「raw 字节」「冻结 11 项」三处错误表述。报告 [R11 交付报告](CodeReview/20261020-HB-JUDGE-R11-开发甲-执行与证据验证整包-交付报告.md)，清单 ci-logs/WO-20261018-HB-JUDGE-001/r11-jia-20261020/DELIVERY-MANIFEST.md。**未达成**：脚本本会话仍无法执行（沙箱 EPERM/0xC0000142），19 项静态核验代替不了真实运行；lpDesktop 无 OS 回读；三种变异未实际跑；全量 DUnitX、40 红与 300 秒未改签；整单不 CLOSE。
开发甲 2026-10-20 R12 原生执行与证据收口登记（未提交、未推送）：基线主控 §19.1——原样脚本 PowerShell7 EXIT2，内嵌 C# CS0266；Core/探针/样例本轮零改动。**A** 把 PowerShell 内嵌 C# 整段替换为 **Python 原生 subprocess 封装**（复用已实跑的 runner.py 机制）：`si.lpDesktop = r"winsta0\\default"` 恰一个反斜杠、Popen 文件重定向由 CPython 复制为可继承句柄、构建与运行共用同一 `build_and_run()`/`invoke_proc()`、超时只 kill 自有子进程。**B** `normalise(status)=status & 0xFFFFFFFF` 统一位宽后再分类，修复 0xC0000142/0xC0000005 被误记 NO_SUMMARY；变异契约要求基线 PASS、**count 与基线一致**（拒截短）、恰好一条新增且为命名用例、基线失败与通过均不丢失（含 J03b）、FAIL=1+RESULT FAIL+退出非 0（拒「FAIL=1 但 RESULT PASS/EXIT0」）、非崩溃非超时。**C** 新增 `Run-JudgeSelfCheck.py`，import 交付入口自身函数并启动**真实子进程**产出真实字节/状态（含 RtlExitUserProcess 0xC0000142/0xC0000005、CP936 BF D8 D6 C6 原字节）。**D** 每阶段 record.json 含命令/工作目录/UTC 起止/原始流哈希与字节数/退出码与无符号值/超时/分类，构建失败也先落记录，run-NNN 独占。**E** 三份变异源复刻并逐行比对（各只增 2–5 行于目标位置）；已将 `Run-JudgeVerification.py` 改名为可 import 的 `run_judge_verification.py`。报告 [R12 交付报告](CodeReview/20261020-HB-JUDGE-R12-开发甲-原生执行与证据收口整包-交付报告.md)，清单 ci-logs/WO-20261018-HB-JUDGE-001/r12-jia-20261020/DELIVERY-MANIFEST.md。**未达成**：沙箱仍禁进程创建（python.exe 与 dcc64.exe 均 EPERM），新封装与自检脚本均**未执行**；桌面 OS 回读未实现（只记请求值）；三份变异未运行；全量 DUnitX、40 红与 300 秒未改签；整单不 CLOSE。
开发甲 2026-10-20 R13 验证契约与执行证据整包登记（未提交、未推送）：基线主控 §20.1——**正常 Python 入口已实跑通过**（Probe 140/0、Consume 11/0、EXIT0），三种真实变异反例有效但因判据错误被拒；Core 与十份 Delphi 源本轮零改动。**A** `mutant_delta` 改为**多重集合精确迁移**（不再用 set 抹掉重复标签）：要求 count 相同且无缺失/新增 id、判决变化者**恰为期望那一个**、目标恰新增 1 FAIL 并消耗 1 PASS、总 PASS 恰减 1（拒「同一目标同时 PASS+FAIL」）、汇总 FAIL=1 与逐条行数一致、RESULT/退出码/非超时一致；本会话以等价逻辑复核 3 合法全接受、4 类矛盾全拒绝（截短/双状态/liar/无关）。**B** 自检修正三处自身错误：`-1073741510` 实为 `0xC000013A`、正确负值 `-1073741502`/`-1073741819`；改调 **ntdll.RtlExitUserProcess**（kernel32 无此导出）；**删除第二套 Popen**，一律复用交付 `invoke_proc`，用例显式分 `[UNIT]`/`[NATIVE]`。**C** `invoke_proc` 全路径 try/except/finally：OSError 记 `launch_error` 不抛裸回溯，新增 `process_started`/`kill_error`/`stage`/`classification`，二次等待 `reap_timeout` 有界，`_write_record` 使 9 条返回路径均把**最终分类**写盘。**D** 新增 `readback_desktop` 由**同款 STARTUPINFO 的专用子进程自查询**其窗口站/桌面（不用父句柄、不硬编码 Default），失败记 `readback_ok=false`；新增 `companion-identity.json` 冻结自检与三份变异源。报告 [R13 交付报告](CodeReview/20261020-HB-JUDGE-R13-开发甲-验证契约与执行证据-交付报告.md)，清单 ci-logs/WO-20261018-HB-JUDGE-001/r13-jia-20261020/DELIVERY-MANIFEST.md。**未达成**：沙箱仍禁进程创建（python.exe EPERM），两个脚本**未执行**、桌面回读未实测、三变异未重跑；全量 DUnitX、40 红与 300 秒未改签；整单不 CLOSE。

2026-10-19主控R4复核：WP0/WP1为REQUEST_CHANGES_R5；开发甲在实际交付主仓按[原工单§12](docs/ui/work-orders/WO-20261018-HB-JUDGE-001-通用语义交互与判读适配优化总工单.md)继续。局部通过、构建缺口、取消串扰及锁变异超时的事实/补做只在该节维护，不因旧报告或旧EXE改写结论，不增加待裁门。

2026-10-20主控：HB-UISHELL P5_REQUEST_CHANGES_R1；开发乙继续[原单§14](docs/ui/work-orders/WO-20261019-HB-UISHELL-001-界面公共承载底座下放与AXIS消费工单.md)，当前实测、返修和未验只维护于该节。

2026-10-20主控：HB-JUDGE R5完整构建未过，开发甲执行[原单§13 R6](docs/ui/work-orders/WO-20261018-HB-JUDGE-001-通用语义交互与判读适配优化总工单.md)；独立5/3通过及候选变异漏检仅在该节维护。
- HB-JUDGE：正常入口、自检及三种变异判据已核；完整交付REQUEST_CHANGES_R14。开发甲连续执行[原单§21完整入口与结果协议验收整包](docs/ui/work-orders/WO-20261018-HB-JUDGE-001-通用语义交互与判读适配优化总工单.md)，已核/补做/未验仅在原单维护，整批一次送审。
- HB-UISHELL（开发乙 2026-10-20 P5-R2 交付）：D01~D16 深度反例全过（7/7模式 PASS），外部实机 UIA 客户端 GridPatternAvailable=true (ExitCode=0)，可见非激活窗口 1,000 帧真实滚动（VirtualList p95=15.30ms, DataGrid p95=4.04ms，原始 CSV 导出），探针 205/205 PASS (ExitCode=0)，全量审计与门禁全绿，证据归档 [ci-logs/WO-20261019-HB-UISHELL-001/p5-r2-20261020/MANIFEST-p5-r2.md](ci-logs/WO-20261019-HB-UISHELL-001/p5-r2-20261020/MANIFEST-p5-r2.md)。状态更新为 **P5_R2_COMPLETED / AWAIT_SUPERVISOR_CLOSING_REVIEW**。
- 2026-10-21主控：HB-UISHELL OPEN / P0_ACCEPTED / P5_REQUEST_CHANGES_R4；开发乙一次执行[原工单§17整包](docs/ui/work-orders/WO-20261019-HB-UISHELL-001-界面公共承载底座下放与AXIS消费工单.md)，质量结果、准出和not_verified仅维护该节；既有通过保留。

2026-10-21主控补核：开发甲仍执行[HB-JUDGE原单§21 R14](docs/ui/work-orders/WO-20261018-HB-JUDGE-001-通用语义交互与判读适配优化总工单.md)；桌面实际选择/同GUI正反对照并入既有R14-C/D，独立实测见原单§21.5，不另派一轮。

开发甲 2026-10-23 R14 终态续办交付登记（实施提交 cb80d4b，未推送）：承接主控报告 290 §3 与独立复核要求，彻底闭环 P1 与 P2：
1. P1: 统一解析 Probe 与 Consume 全部 TOTAL/SCENARIOS 与 RESULT，验证器逐行全流扫描，新增 summary_unique/result_unique/no_trailing_assertions/summary_before_result 硬门禁，严密拒收重复同值、先PASS后FAIL、先FAIL后PASS、矛盾及尾部追加断言；保留合法重复标签多重集合。
2. P2: 补全完整 CLI 矩阵负例 ctl-mutant-inflated，基线正常通过，真实启动变异协议夹具（3条断言报140），变异子进程被精准判定 PROTOCOL_MISMATCH/REJECTED，整轮变异 FAIL、CLI 退出 1；不再以 NOT_RUN 或 UNIT 代替。
3. Probe/Consume 同构覆盖：协议夹具 HB.JudgeProtocolControl.dpr 统管双入口，CLI 矩阵对称覆盖 Probe/Consume 协议反例；自检 TOTAL=47 FAIL=0。
4. 终态矩阵 38 步全绿（failures=0，RESULT: PASS），汇总 SHA-256 a80d94873e556f3fc733c2b1af50f6b1b53b5a7e98fc45c19d22ebefec90fd4a。Core 零改动、13 源码闭包与三真实变异保持精确。
交付报告落盘 [CodeReview/20261023-HB-JUDGE-R14-开发甲-终态请求审核报告.md](CodeReview/20261023-HB-JUDGE-R14-开发甲-终态请求审核报告.md)。

## 2026-11-05 主控登记（全库审阅 + 包 A 落地）

- 实测基线：`master` @ `6898e1af`（10:39:45）；staged 空；43 件 ` M`；未跟踪**逐文件 21,432**（`git status --porcelain` 折叠目录后为 276 行，两个数量级错配）；worktree 4 个。
- 全库机械体检：已跟踪 Delphi 源件 1,175 个 / 590,516 行；U+FFFD 0、多重 CR 0；含中文无 BOM 工作树 63 / HEAD 57；4 个 `.dpr` HEAD 即非 UTF-8（GBK / 原始字节）。门禁 ENC=1、EOL=1（红），`--root` 不存在两门均 `EXIT=3`（9 月 fail-open P0 已闭环）；负样本全套因 `Z:\Temp` EPERM 未取得结论。
- 审阅结论件 [20261105-AUDIT-主控-全库代码独立审阅报告.md](CodeReview/20261105-AUDIT-主控-全库代码独立审阅报告.md)：4 真安全洞（治理默认 observe / GateResolver 零条件放行 / Unlock 硬编码种子 / ProjectionResolver fail-open）、5 真缺陷、3 设计问题；逐条 HEAD `file:line` 亲核。**语义审阅仅 30/1,175 源件，不是全库逐行审阅**。
- 包 A 三件清单：[43 件只读定性冻结清单](CodeReview/20261105-AUDIT-主控-工作树43件只读定性冻结清单.md)、[未跟踪件分类登记](CodeReview/20261105-AUDIT-主控-未跟踪件分类登记.md)、本报告；同轮派单 [WO-20261105-MC2](docs/ui/work-orders/WO-20261105-MC2-主控-全库缺陷与设计优化收口总单.md) 状态 `ISSUED / QUEUED`，解锁前置为「WO-20261105-MC 包 A 登记完成 + D7 终态释放唯一写入者」。
- **本台账不改写**：`CodeReview/20261018-AUDIT-主控-未完成工作总表.md` 属 43 件在制品（H2），其滚动由审阅报告 §二/§六 与 MC2 包 C 承接；此为 WO-20261105-MC 包 A 第 2/4 条的内部错配，已登记不静默修正。
- 在途权威仍为：D7 总工单 `PARTIAL_ACCEPT / REQUEST_CHANGES / OPEN`；DeepAxis 334 封版 `NOT_READY` / 生产 `NO-GO`，阻断 B1～B5 + H1～H5。本轮不改 D7 状态、不签 SOFTWARE_CLOSED、不授权 H5。

## 2026-11-06 主控登记（多模型会议 + 全库缺陷修复总单）

- 基线复测：`master` @ `9436d2b5`（00:15:57）；staged 空；43 件 ` M` 集合 hash `1805d2b0…` 未变；未跟踪逐文件 21,432。
- 三组多模型会议（安全洞方案 / 缺陷与门禁方案 / 派单与验证裁决）；争议锚点全部经 `git show HEAD:` 逐行亲核。审核结果：4 安全洞 + 5 真缺陷 + 3 设计问题成立；**锚点错配更正 4 处**（Serialization 裸 `[0]` 7 处、WorkerQueue 裸吞 11 处、HB.Core 异常起点 :1456/:1464/:1474/:1492、Authorization :1648/:1747 与 :1614 不冲突）；**新发现 3 条**（AGENTS.md:165 引用的 Python BOM 执法器 HEAD 与工作树均不存在且 AGENTS 为自动生成、`Lifecycle.pas:204` legacy 路径整块跳过 5 个 fail-closed 组件、`hardUtf8Exceptions`「3 件死条目」实为 1 件死条目 + 2 件 G3 真违规）。
- **主控裁决 A1**：否决会议一组「删除整条 observe 链」，改采最小充分集（缺省 → enforce、legacy 路径补 fail-closed、持久化覆写与 `SwitchMode` 降级加显式授权，保留 observe 产品能力）。依据：`ObserveGateResolver.pas:3-9` 是有意产品能力、`:67-74` 无 provider 已 fail-closed、L8 `OBSERVATION ACTIVE` / EHAI FROZEN v1.0、MC2 D-1a 在册判据要求「显式开启 observe 才记录影响」；删链构成未授权产品干预。
- **裁决 C 组**：C1+C2（读数可信，仍红）与 C3（消项转绿）分笔提交；不预设「恰 6 项」，改为 `violations[]` 修前修后集合相等；全库绿口径 = 隔离 `--detach` @ 目标 commit 的提交段门禁绿，主树 6 项 G3 属 D7 独占存量、记一笔即止。
- 新大工单 [WO-20261106-MC3](docs/ui/work-orders/WO-20261106-MC3-主控-全库缺陷修复总单.md) `ISSUED`：P0~P6 阶段门控、整改五件套 12 条、Q1~Q6 先证后修补证令、D1~D9 DoD；登记**产品干预 INT-20261106-01**。唯一写入者仍为 D7 开发乙，43 件/21,432 件降为只读锚点。
- 本轮未向老板提问：补证后无确证战略问题；Human Gate 与商用签名默认拒绝，不阻塞软件项收口、阻塞总签与发布。

## 2026-11-06 主控登记（MC3 开发乙 D0 先证审核 + 同轮解锁）

- 审核对象：开发乙报告落**仓外** `D:\BCW\runs\deepbase\WO-20261106-MC3\20261106-WO-20261106-MC3-开发乙-请求审核报告.md`（25,146 B，sha256 `7a1448fa…`）；初判「交付物缺失」经独立复核推翻，实体存在。证据包 9 件，8/8 SHA-256 与报告 §11 全 MATCH。
- 审核结论 `NOT_VERIFIED`：物侧 D0 先证合格（主树零增量、零凑绿、12 条未开工符合原状态门）；软件项 12 条 `PENDING`、D1/D3/D4/D5 未取得、证据未入库。结论件 [20261106-AUDIT-主控-MC3-开发乙D0先证审核结论.md](CodeReview/20261106-AUDIT-主控-MC3-开发乙D0先证审核结论.md)。
- **E10 死锁（主控工单缺陷）**：MC3 §2 P1 前置「D7 CLOSED/VERIFIED」与 §9「D7 状态冻结」互斥 ⇒ 唯一写入者永远无法开工。主控当场签发《写权释放登记 `WR-20261106-01`》并把 P1 正名为写权授予门：D7 状态字段一字不动、322 §2 七条阻断转为 P1 待修清单、不新增第二写入者、不抬基线。同轮落 MC3 §10 RE-OPEN 段（授权/订正/入库/可开工正文/边界五要素）。
- **E1~E10 裁决**：E1/E2/E3/E4/E10 成立（主控 4 处判据错误已订正：`GATE_SKIP_DIRS` 实 12 项非 13、B4 awk 11 行不可复算、修前 `GATE_SCAN` 0/0 使集合相等判据不可执行、「6 项 G3」实为修后 SKIP 生效 7 项含 2 项 G4）；**E6 不成立**（三处 `Exit(True)` 是布尔查询，开发乙误判）；E5/E7/E8/E9 部分成立（E8「43 全为快照」撤回，实为 47 处；E9 主控会签不触碰 L2 冻结边界、不上报老板）。
- 门禁修前基线亲跑：ENC `EXIT=1` / 16 项、EOL `EXIT=1` / 573 项、两门 `GATE_SCAN` 0/0。
- 仓外落位判**序侧记一笔即止**（保 21,432 只读基线、已显式披露）；入库指令与基线口径重定义写进 MC3 §10.3。D7 / MC / MC2 / 334 状态一律不改，H5 默认拒绝。

## 2026-11-06 主控登记（MC3 第二轮：P1 前置 + C1/C2 审核 + §11 RE-OPEN）

- 审核对象 `CodeReview/20261106-WO-20261106-MC3-开发乙-P1前置与C1C2-请求审核报告.md`（27,090 B，**已入库**），主树 `9cf54a0a → b832fe57`（开发乙 6 笔），隔离 `--detach` 树 `wo-mc3-20261106-detach` @ `f854cc25`（C1+C2 五文件 +190/−19）。21 件证据 manifest **8/8 + 13/13 全 OK**、仓内外逐字节一致 22/22。
- 结论 **`NOT_VERIFIED`**（物侧合格 / 序侧记一笔；10 条 `PENDING`、D1/D4/D5 未取得、N4 未消项、F3 未固化）⇒ 同轮落 [MC3 §11 RE-OPEN 第二轮](docs/ui/work-orders/WO-20261106-MC3-主控-全库缺陷修复总单.md) `ISSUED / 可开工`。结论件 [20261106-AUDIT-主控-MC3-P1前置与C1C2审核结论.md](CodeReview/20261106-AUDIT-主控-MC3-P1前置与C1C2审核结论.md)。
- **★ 新阻断裁决（老板点名）**：T0 27/27 `BUILD_EXIT=0`、`F2039=0`，编译门仍 `EXIT=1`，红因 `H2077 721>431` 等。开发乙 M4 称「基线陈旧/27 件面不可比」= **误判**（亲核推翻）：基线 `measuredAt` 与 T0 stdout 同为 27 件面、`check_build.js:194-204` 走的是**同面比对**分支（跨面分支会打印「未比对·仅观测」且不红）、`ced004b..HEAD` 的 `check_build.js`/`T0-生产契约面.txt`/BDS 37.0 零改动、58 个 `.pas` +26593/−813 ⇒ 4 码增长是**源码真实增长**。**重刷基线 = 抬基线凑绿**，禁；登记为本单新增缺陷 **N4**（N1~N3 已占用）并插入 P1，Q7 先证后修、Q7 未完成不得改源码消噪。
- **五项裁定**（主控自决，不上推）：① D6/§2 P4/§10.5「C1+C2 后仍红、变绿即凑绿」= **定义域错配**（把主树面套到隔离干净 HEAD 面），订正为**分面判据**（隔离树 `EXIT=0` 是预期；主树面核「四不改」抓凑绿），不打回；② 噪声重裁为 N4，否决「环境项不阻塞」与「按面重算」；③ P1 判定面正名「T0 生产契约面 27 件」，`Z:\Temp` EPERM 才是环境项、固化为运行前置 + 原生环境复跑；④ C3 仓外生成源 `D:\_Progs\02Business\.ai-policy\projects\DeepBase.md` 属既有授权面，GBK 判据改「先 GBK→UTF-8 再补 BOM 再自检」；⑤ 阶段顺序偏差接纳为「判据链前置补链」、不打回、`f854cc25` 保留、阶段表补例外条款。
- **F3 可达性**：`f854cc25` 的 `branch -a --contains` 与 `tag --contains` **均空**（detached 对象可被 gc 回收）⇒ 主控自办建分支 ref `wo/WO-20261106-MC3-c1c2`（登记动作，不改业务代码 / 不改 HEAD / 不碰 43 件与 21,432），**不并入 master**（中间态、绕开状态门）。
- 主控亲跑：隔离树两门 `EXIT=0` / `GATE_SCAN` 各 1 行 / 14 字段 / `scannedPasCount=1046` / `violations=[]`，红侧 `EXIT=3` + `scannedFileCount=0`；主树两门仍 `EXIT=1` / `GATE_SCAN=0/0`（补丁未并入，主树仍无可核扫描计数）。
- **新增错配 X1~X3**：X1 D1「Win32/Win64 双模式」在 `check_build.js` **无实现入口**（仅 `:570 lib\Win64` 一处、T0 stdout `Win32` 命中 0）⇒ D1 判据不可执行、未取得前标 `UNVERIFIED`；X2 基线 `generatedFrom` 指向 `ced004b` 但该 commit 的基线是 425 版 ≠ 当前 431（随 Q7 补证）；X3 §5 D2「1,175 源件」未注 commit，实测 `.pas` 1047 与 `scannedPasCount` 1046 差 1。
- 两组多模型会议 + 逐锚点亲核；**本轮无战略项、不上报不提问**；H5 默认拒绝、不阻塞软件项收口。MC / MC2 / D7 / 334 状态一字不动；主树 43 件 hash `1805d2b0…` 与 21,432 守恒、源码零改动。

## 2026-11-06 主控登记（MC3 第三轮：Q7 先证与补证审核 + §12 RE-OPEN）

- 审核对象 `CodeReview/20261106-WO-20261106-MC3-开发乙-Q7先证与补证-请求审核报告.md`（16,427 B，sha `6ddfedfcd…`）；证据 `ci-logs/WO-20261106-MC3/q7/` **90 件** + manifest **89/89 OK**。提交链 `cad217b9 → f449c9c2 → 3c1f5c91`（两笔均 master，F3 可达）；43 件 hash `1805d2b0…`、21,432、staged 0、源码零改动、基线 sha 前后相同。
- 结论 **`NOT_VERIFIED`**（物侧合格 / 序侧记一笔；10 条 `PENDING`、D1/D4/D5 未取得、N4 未消项）⇒ 同轮落 [MC3 §12 RE-OPEN 第三轮](docs/ui/work-orders/WO-20261106-MC3-主控-全库缺陷修复总单.md) `ISSUED / 可开工`。结论件 [20261106-AUDIT-主控-MC3-Q7先证与补证审核结论.md](CodeReview/20261106-AUDIT-主控-MC3-Q7先证与补证审核结论.md)。
- **★ 主控自纠 5 条（本轮实质质量结果）**：① 上一轮「同面 27 件」漏锁**第四常量** `noise-baseline.json`（`ced004b..HEAD` 18+/19−，X2 `generatedFrom` 错锚坐实：降噪 `01cb5d90` @18:30:18 改 10 文件、`082b0582` @18:30:38 只写基线）；②「四码增长 100% 归因 58 个 `.pas` 自身新增 Hint」**机制错误** ⇒ Q7 逐条复算证明增量主体是同一未改动 Core 单元被 24~25 工程重复编译的计数放大；**但源码归因方向仍成立**（`git diff ced004b..HEAD -- '*.dpr' '*.dpk'` 新增 uses/contains **66 行**扩大编译闭包）；③「禁抬基线凑绿」**继续完全成立**；④ §11.1「逐码消除」改法错配 ⇒ 重写 **N4-R**；⑤ §11.2 决定性判据**定义域错配** ⇒ 订正 `M1∨M2` + 三桶零残差。驳回开发乙「主控归因链被推翻」的过度推论（应为「机制推翻、源码归因仍成立」），不判打回。
- **§8 六项裁决**：① Q7 口径部分接纳附订正（取证完成但判据错配，N4 挂 `UNVERIFIED`、补 Q8、「重查」限只读且禁改基线字节）；② N4 改法重写接纳；③ X2 `generatedFrom` 订正为 `082b0582` + reason 注 `01cb5d90`、`noise` 数值区字节锁死；④ F3 判据字面改为「HEAD 仅由结论/证据件推进且源码零改动」；⑤ B2 7→9 / B4 14→17 三处同步；⑥ X1 改判 Win64 单模式口径、真双模式另开工单不扩权。
- **Q8 补证令**：`CLOSURE_ATTRIBUTED` 二进制判据 + **三桶零残差**（桶①闭包放大 `Δ行≡Δ工程×k`、桶②改动 `.pas` 自身新增含 2 件 AutoFix `M` 件、桶③新增文件首现=0；三桶和须 = `+290/+360/+44/+24`），且须与 `baseline.reason` 已记账的 425→431 历史并网**去重**（防循环论证）。最小证据集 6 件。
- **★ 伪状态门解除**：开发乙 §9「下一轮开工条件 = §8 裁定落单 + X1/D4/D5 补证取得」= 主控自办动作伪装成前置，照单执行将复现 E10 死锁 ⇒ 同轮裁完六项 + X1/D4/D5 **指令化并行**、10 条顺序门**即刻开工**（A1 起，依赖矩阵见 §12.6）；真状态门仅保留「C3 须 P3 完成 + 会签」。
- **新检出序侧错配（记一笔即止）**：α 两跑基线不同（A stdout:33「基线 425」/ B:33「基线 431」，§11.2 三常量漏锁基线）；β W1000 双口径 15/24；γ 旁路 `.res生成` 0/2/3「逐字一致」不精确 + 缺清残留对照跑；δ X1 单模式；**5 个**复算脚本硬编码仓外 `D:/BCW/...` 致仓内不可端到端重跑（读数经独立复算证实不假）；`AutoFix` 两件实为 `M` 非新增文件；44.85% 为文件级覆盖率、与判据不同构；仓根 `tools/` 系历史既有（mtime 10-19 / 8-29）、非本轮新建，与 `q7/tools/` 同名歧义，**不判违规**。
- 两组多模型会议 + 逐锚点亲核；**本轮无战略项、不上报不提问**；H5 默认拒绝。MC / MC2 / D7 / 334 状态一字不动；C1+C2 保留 `wo/WO-20261106-MC3-c1c2` 不并入 master。

## 2026-11-07 主控登记（MC3 第四轮：S13 开发审核 + §14 RE-OPEN 第五轮）

- 审核对象 `CodeReview/20261106-WO-20261106-MC3-开发乙-S13第四轮开发-请求审核报告.md`（commit `69cc0503` @22:04:17，25,794 B，sha `ac36e7a0…`）；源码段 `b9c35065` @21:51:37（隔离树 13 件 `+1592/−278`，ref `wo/WO-20261106-MC3-s13-source`，不并入 master）。三份 manifest **38/38 + 89/89 + 9/9 OK**；43 件 hash `1805d2b0…`、`+279/−71`、四常量与 `.gitignore` 逐字节不变、staged 0；13 件与 43 件交集 ∅。
- 结论 **`NOT_VERIFIED`**（物侧部分合格 / 序侧记一笔；不打回、不阻塞、不上报、不提问）⇒ 同轮落 [§14 第五轮派单](docs/ui/work-orders/WO-20261106-MC3-主控-S14第五轮派单-开发乙.md) `ISSUED / 可开工`。结论件 [20261106-AUDIT-主控-MC3-S13第四轮开发乙审核结论.md](CodeReview/20261106-AUDIT-主控-MC3-S13第四轮开发乙审核结论.md)。
- **★ 七项裁定（本轮实质质量结果）**：① **判据死锁 D1** —— §13.1 任务5「逐码≤431/51/155/11 ∧ EXIT=0」与 §12.3「Q8 未完成不得改源码消噪」互斥 ⇒ 完成条件永不可达；开发乙遵守禁令不算执行不力；拆「判据可判门 + 消噪授权门」，`EXIT=0` 移为 Q8 闭合后终态判据，立 `N4_R_CLOSED`（A~E 五条，真消噪须逐码实降且零残差可映射、禁仅改计数口径）。② **死锁 D2** —— C3 删 baseline 4 条目（sha 必变）与 §12.9 四不改②互斥 ⇒ 立「C3 阶段 baseline 合法例外」（只减不增 + 前后 diff + 无 `.bak`；噪声基线仍锁死）。③ **C3 第三次伪状态门解除** —— `MAIN_CONTROL_COSIGN` 属主控自办动作 ⇒ 当场 `CONDITIONAL_GRANTED`，解锁 6 条 AND。④ D4 31/31 过滤集属口径错配、全量面 `NOT_VERIFIED`、`F=5` 未归因不得判 0 失败。⑤ 新缺陷 **N5** `Publisher.Manifest.pas:15 E2029` 登记五件套（本轮只登记不改）。⑥ A3 tool 侧 `UNVERIFIED`。⑦ 旧基线 21,432 失效，改逐文件实测 **21,533**，差 2 已归因。
- **★ C3 硬冲突实测**：C3 触碰 **6/6 命中** 43 件 ` M` 在制品（4 件 GBK `.dpr` + `AGENTS.md` + `Tools/LogAnalyzer/LogAnalyzer.dpr`）；`1805d2b0…` 只是路径集合 hash（转码不动它），但违反「43 件只读」与 `+279/−71` 守恒 ⇒ 必须**重定义基线口径 + 隔离树执行 + 白名单逐件 pre/post sha + 生成 diff 三方比对不静默覆盖 D7 半装配**；「先由 D7 交付 43 件」不可行（D7 仍 `OPEN`，复发 E10）。
- **★ 物侧两处真缺口（会议检出、主控亲核坐实）**：① `Tools/UniPublisher/Core/Publisher.Manifest.pas:15` 块注释内 JSON 的 `}` 提前闭合 ⇒ `DeepPublisher.dpr BUILD_EXIT=1 / E2029`，且该文件不在 T0 27 件判定面 ⇒ 本轮改的 `DeepPublisher.MainForm.pas` 57 行（含 `TPublisherUnlockIssuer`）**从未编译验证**，A3 tool 侧不得随 52/52 追认。② `H2077 721→745`（+24）报告零登记；实测 24 个工程各 +1（同面重复计数放大），新增那 1 条 hint 的源码行 UNVERIFIED。另 B5 `ReportBroadcastDiagnostic` 有 **2 个调用点**（同步 `:1560` / 异步 `:1551`）使「诊断恰好 1 条」判据边界失效。⇒ Q9/Q10 补证令。
- **物侧合格**：A3 产品单元 4 项硬编码符号 0 命中 + `TKeyManager` fail-closed + HMAC 常时间比对；B1 caller-owned clone 与 7 处 `Free` 无漏/双重；B4 8 处 `except` 全带 `on E:`；B5 单一写入口；13 件新增行对 `{$IFDEF}`/`{$HINT OFF}`/`{$WARN}` 命中 0；T0 27/27 `BUILD_EXIT=0`、52/52 `Leaked=0`（过滤集）。
- 两组多模型会议 + 逐锚点亲核；**本轮无战略项、不上报不提问**；C3 生成源属 §11.4 已裁既有授权面，不升级跨仓。MC / MC2 / D7 / 334 状态一字不动；`b9c35065` / `f854cc25` / `166ff808` 三分支均不并入 master；Human Gate 默认拒绝。

## 2026-11-07 主控补滚动（S14 → S15 → S16 三轮，含第二次状态错配复核）

- **状态链（实测）**：`a548fd24`（S13 结论 + §14）→ `6988f08d`（S14 报告）→ `dc2a8123`（S14 结论 + §15 派单）→ `b231f732`（S15 报告 + 4hex 评估 + `q7/s15/` 89 件）→ `a9adbedc`（会话滞后披露 + 31 件补证）→ **`050ca4b4`（S15 审核结论 + §16 派单，16:55:17）**。生效口径 = [§16 第七轮派单](docs/ui/work-orders/WO-20261106-MC3-主控-S16第七轮派单-开发乙.md) `ISSUED / 可开工`。
- **★ 第二次状态错配**：本会话输入锚点停 13:06/13:10（`b231f732`/`a9adbedc`、`S15 审核与 S16 未签发`），复核期间并行通道于 16:55 已签发两件 ⇒ **主控不再重复签发 S16、不改其状态**，转为对 `050ca4b4` 做零信任复核，结论 `ACCEPTED WITH CORRECTIONS`，补正以 [S16 §16-A 追加段](docs/ui/work-orders/WO-20261106-MC3-主控-S16第七轮派单-开发乙.md) 同轮落地。复核件 [20261107-AUDIT-主控-MC3-S15S16签发件零信任复核与第二次状态错配披露.md](CodeReview/20261107-AUDIT-主控-MC3-S15S16签发件零信任复核与第二次状态错配披露.md)。
- **物侧亲核（`050ca4b4` 六条锚点逐条为真）**：`check_build.js:675 '-Q','-B','-DDEBUG'` ⇒ 正式门禁强制 DEBUG、RELEASE 反例只是单独探针，**A3 生产密钥边界未闭合**；`Tools/UniPublisher` 内 `KeyManager.Initialize` **0 命中**；`Core/DeepBase.KeyManager.pas:226/:266/:287/:914` `SetInstance/SetKeyManager` 仍可全局替换；`fe091f99` 树内 Publisher `.res` = 0 而工作树有 2,500 B 被 `.gitignore:74` 忽略 ⇒ 编译绿依赖外生文件；`ValidateCode` 一次只验一个 payload ⇒ 4hex `9/65536` 概率**勘误为 `1/65536`**；`TEMP=z:\Temp` 与 900s `Test ERROR` 448/469 全为环境 IO 事件。
- **★ Q9 裁定**：不是互斥双结论，是同一判据两时点 ⇒ 采信 11:39 CLOSED 批次，`Q9_CRITERION_CLOSED=true`（`:1776 LClone := nil;` / 24 份 raw / `1×24=24` 零残差 / 三码逐字不变）；S15 报告 `NOT_VERIFIED` 属索引滞后；**Q9 闭合 ≠ N4-R 解锁**（`SEMANTIC_JOIN_CLOSES_Q8=false`）。D4 240s 与 900s 不互相推翻，`BLOCKING_POINT_CLOSED` 降级为「Property7 单点已闭合」。
- **★ 隔离树**：实测 **15 棵**（披露件登记 4 棵不足），`wo-mc3-20261106-detach` dirty=2 点名 `?? TestResults-D4/`、`?? Tests/data/` ⇒ 全部保留、不清理、不并 master、不迁 `.tmp`，核验属主控自办、不作 D7 前置。
- **守恒**：9 份 manifest 全 OK（9/89/38/30/25/47/22/78/89）；四常量与 `.gitignore` 逐字节不变；43 件 hash `1805d2b0…`、`+279/−71`、staged 0、未跟踪 **21,657**（新基线）；`fe091f99` 8 件与 43 件交集 ∅；源码零改动。
- 两组多模型会议 + 逐锚点亲核；**本轮无战略项、不上报、不提问**（4hex 升级属产品不可逆迁移，但存量/下游事实全 `NOT_VERIFIED`，上报无从拍板 ⇒ 冻结现状登记为 §16-A 待裁项）；Human Gate 与商用签名默认拒绝。MC / MC2 / D7 / 334 状态一字不动。

## 2026-12-21 主控签发（L1-WP7：双模找窗、防复用绑定与「一屏一时段」现场校准层 · V3 终稿）

- **状态**：`ISSUED`（交 **Line-1 一线** 实施；主控本轮零生产 `.pas` 改动）→ 完成后回交四件套报主控签发 **`Gate-H4`**，解锁 Phase 1（`#17 DeepUiMap`、`#16 AsTold`）与 Phase 2（`#01 DeepAxis`、`#14 DueRun`）挂接与 UI 接入。
- **正式工单**：[WORKORDER_DEEPBASE_L1_WP7_WINDOW_BIND_AND_LIVE_CALIBRATION_20261221.md](docs/WORKORDER_DEEPBASE_L1_WP7_WINDOW_BIND_AND_LIVE_CALIBRATION_20261221.md)（基线 `master @ 2758b183`）。
- **切片序列（对齐 `odd-gate v0.6`）**：`L1-WP7A`（`ABI 1.1` `geometry_origin` + `VerifyProfileReadOnly` + `OpenOrCreate` 修复 + `Focus` IL 缓存/双窗 `IsHungAppWindow`）→ `L1-WP7B`（新建 `WindowFinder.pas` 纯平台三元组找窗与常驻句柄绑定 + `IScreenTopologyProvider`）→ `L1-WP7C`（新建 `Calibration.pas` `DELETE` 日志单写库 + 墓碑表 + 先验变换 + `Locators` 唯一性）→ `L1-WP7D`（`Engine` / `Input` / `InputWin32` / `Bridge.Cdp` 薄挂钩、`ScopeHashV2`、4 态派发真相、`LEFTDOWN` 实际光标终检）→ `L1-WP7E`（新建零 `Actor` 依赖 `VCL.HB.CalibrationBar.pas` + `hvrun` 四机池验收 + 异族 H5 盲审）。
- **首版红线**：仅开放 `grlRead/grlWrite` 非 `glkWebDom` 校准覆盖；`grlCommit/grlDestructive` 与 `glkWebDom` 零偏移零尺寸放宽；废弃全屏 `Alpha=1` 浮层，改 Spy++ 激活式拖拽准星 + `Ctrl+Shift+F8` 悬停热键。

## 2026-12-28 跨仓编译隔离提醒（来自下游 DeepFrames 联编实测）

- [ ] **DB-WT-ISOLATION-01（主树在途改动联编撞车提醒）**：`DeepFrames` 等下游工程直接将 `D:\_Progs\02Business\DeepBase\Core;Services;Persistence;Features;VCL` 纳入 `dcc64 -U` 源码编译路径；2026-12-28 10:40 联编时曾因本仓主工作树 `Core/DeepBase.PluginManager.Discovery.pas` 处于半改在途态短暂触发下游 `E2004/E2065` 编译阻断。请后续大改 `Core/` 或插件公共接口时优先在外置独立 git worktree 中完成自编绿灯后再落地主工作树，避免阻塞同机下游仓库构建。
