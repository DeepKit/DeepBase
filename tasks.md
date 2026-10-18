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
 - 🟠 `docs/ui/work-orders/WO-20261017-MC-乙-FLAKYAV-存量崩点与flaky收口.md`（唯一开发乙，P1，**主控验收 PARTIALLY ACCEPTED → RE-OPEN §六**，结论件 `CodeReview/20261018-AUDIT-主控-乙-FLAKYAV-验收结论.md`）：**达成 2/4**——Property6 确无 AV（存量「崩进程」基线作废：外层时限回收 + stdin 未关管道致 CLI REPL 阻塞）；BUG009/054/059/060 全量 XML 均 Success；另修 ManagedWorker `Evacuate` 漏登记与 Serialization 深度异常泄漏。**未达成 2/4**——Gate#2（全量 `frame 0 did not paint` -1，重测不覆盖）、Gate#6（全量 GDI delta=23 + 7 个外来 IME 窗口），隔离 5 轮绿不构成证据。主控全量复跑 5380/45/5293/**12F+30E**/0 泄漏（较 pre-fix 少 4 红=恰为 4 组 BUG，零新增红）。§六 补做：2 项物侧 + 3 项序侧订正 + stdin 加固
 - 🔧 `docs/WO-20261014-甲-FEAT01-Features审计工单.md`（**承接改判乙**，2026-10-17：原派甲闲置 3 天无交付 + 老板「一个开发」指令 ⇒ 改判唯一开发乙；排在 FLAKYAV 之后串行；先出缺口清单再动手）
 - ⏸ `docs/WO-20261013-乙-PG01-PG真库联机验证工单.md`（开发乙）：**卡在老板输入**——连接串四件套（host/端口/库名/用户/密码），工单明文「拿到前本单不开工」；CR-003/CR-014 两行随本单转正

## 登记债务（待治理）

- **DEBT-20260905-001** ⏸ `DeepBase.DataBinding.pas:109` / `DeepBase.Services.Interfaces.pas:47` 占位 GUID `{A1B2C3D4-...}` 复用（待接口治理统一换发）
- **BLOCKED-39X-DATA** ⏸ 3.9.x 列签名待 dump（WO-20260902-002 FIX-D 占位 `e4a7b3c9f1`）
- **CR-606** ⏸ Perception 两测试 VM 图形会话允许红（StaticPair/InjectedBitmap）
- **新增** 🟠 部分闭环：flaky/AV 四项 ⇒ `WO-20261017-MC-乙-FLAKYAV` **PARTIALLY ACCEPTED**（`CodeReview/20261018-AUDIT-主控-乙-FLAKYAV-验收结论.md`）：Property6（无 AV，基线订正）+ BUG009/054/059/060 **已闭环**；Gate#2/Gate#6 **全量下仍红**（RE-OPEN §六）。**Property6 确无 AV**——history.md:2151 本即正确，2026-10-17「与实证矛盾」判断作废；「全量套件崩进程」基线改记「外层执行侧时限回收启动器/杀子进程 + stdin 未关闭管道致 CLI REPL 阻塞 ⇒ XML 仅 BOM 的假象」

## 一、🔧 P0 待环境验证转正（乙 A5 跟进）

| ID | 验证动作 | 涉及 | 状态 | 结论措辞 |
|---|---|---|---|---|
| CR-002 | POSIX 冒烟不可验（CI Windows-only 自举无执行面） | Core\DeepBase.Crypto.OpenSSL.pas | ⏸ 挂起 | 因 CI 运行环境仅配置 Windows-latest 节点，POSIX 构建与冒烟测试当前不可执行，标记为挂起待跨平台 CI 矩阵建立 |
| CR-003 | PG 实测出队（需真库） | Persistence\DeepBase.DB.JobQueue.pas | ⏸ 卡老板输入 | 老板 2026-10-13 已批真库，**待连接串四件套**（host/端口/库名/用户/密码），见 WO-20261013-乙-PG01（拿到前不开工） |
| CR-005 | >2^53 专项用例（BUG338 测的是 Trim）| doQry\src\uDoQryExecutor.pas | ✅已验 | 甲 M8 已补 `CR005_DoQryInt64Precision` 3 用例通过 |
| CR-006/007/012 | 运行时用例；verify_doqry 独立编译验证 | doQry\uDoQryLegacy.pas | ✅ 已验 | .\Scripts\verify_doqry.ps1 独立编译验证 ALL PASS 且已纳入 CI 脚本 |
| CR-014 | PG 实测删除用户/角色事务路径 | Authorization.FireDAC | ⏸ 卡老板输入 | 老板 2026-10-13 已批真库，**待连接串四件套**（host/端口/库名/用户/密码），见 WO-20261013-乙-PG01（拿到前不开工） |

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
