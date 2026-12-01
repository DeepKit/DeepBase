# WO-20261018-HB-JUDGE-001 · WP0/WP1 R3 返修请求审核报告（开发甲）

| 字段 | 内容 |
|---|---|
| 工单 | [WO-20261018-HB-JUDGE-001](docs/ui/work-orders/WO-20261018-HB-JUDGE-001-通用语义交互与判读适配优化总工单.md) §10「WP0/WP1 返修 R3」 |
| 认领 | 开发甲（工作区 E:\wt-hb-judge-jia，分支 feat/hb-judge-r2） |
| 核验对象 | 主控 pin 149ab363edf065139669883f1a097b73b7036caf；本仓工作区 HEAD 2879bc5b3a0e65c64c8dacfc53feb2b0c0c11cab |
| 日期 | 2026-10-19 |
| 状态 | **REQUEST_REVIEW：源码修复与回归反例已落盘；编译与运行证据未取得（沙箱阻止进程创建），须主控复核后方可判 PASS** |

---

## 1. 本轮改了什么（对照 §10.2 六项补做段）

### R3-A · 去除「最后创建的全局服务」作为采用依据

- **删除** `Core/DeepBase.Judge.Service.pas` 中的 `GetActiveJudgeService`、`GActiveService`、`GActiveServiceLock` 及 `initialization/finalization` 段：构造/析构不再把自己登记为「全局当前服务」。
- **改写** `IDbJudgeDomainGate.AuthorizeAdoption` 签名：新增必需参数 `const AService: TDbJudgeService`，即**产生该观测的那个服务**。调用方必须显式指名；不存在默认 provider 兜底，也不存在 `nil` 跳过。
- **行为**：`AService = nil` 推得 `aoHumanConfirmationRequired` + 原因 `producing-service-not-consultable`；服务在场但观测已不当前推得 `aoRejected` + `observation-not-adoptable:<why>`。
- 反例：J04（另一服务的同 RequestId 注册不能借用）、J05（服务销毁后缓存不得绕过）。

### R3-B · 语义比较与候选身份

- **分组键加入选项集指纹**：`BuildGroupKey` 追加有序 `(OptionId, OptionLabel)` 列表，同一选项 id 在不同候选集里含义对调时不再落入同一比较组（J03）。
- **Core 不解析载荷**：交付版不含任何 JSON 启发式。无比较器时一律 `pcUnknown`，绝不升格为矛盾；比较契约由产品经 `TDbJudgePayloadComparer` 提供。曾在本仓另一工作树出现的 `TryExtractJsonField` / `DefaultComparePayloads`（会猜 `answer` 字段）**未进入本交付**。
- 反例：J01（未知 schema 仅空白/顺序变化推得矛盾数 0）、J02（嵌套 `metadata.answer` 不得覆盖顶层结论推得矛盾数 0）。
- `pcNotComparable` / `pcUnknown` 计数进报告，不再伪装成「已比较」。

### R3-C · 在途代次与取消所有者

- `FInFlightProviders` 键从 `RequestId` 改为 `RequestId + '#' + Generation`。
- `Submit` 登记当代句柄；完成时**只删自己那一代**。
- `Cancel` 收集该 RequestId 下所有仍在途的代次句柄（去重），在锁外逐个调用；无在途代次时才回落到当前默认 provider。
- 反例：J06（两真实线程同 RequestId 并行；第二代入完成、换 P3 后 Cancel 推得 `liveP1>0` 且 `unusedP3=0`）。
- 保留 R2 已通过的 E07/E12/E13 与有界淘汰。

### R3-D · Core 授权边界

- `TDbJudgeDomainGate` 定位改为**非授权参考实现**：只做生命周期半场（记录 Stale、当前适用性），**不再调用** `TEhaiAuthorityBasis.Covers` / `IsValidAt`，**不再产生** `aoAuthorized`。
- 走到域决策即 `aoHumanConfirmationRequired` + `domain-authorization-required: product gate must evaluate authority coverage, validity and adoption eligibility`。
- 静态守卫 `STAT-4`：Core 源码中不得出现 `.Covers(` / `.IsValidAt(`。
- 反例：J05b（当前观测 + 有效 standing，Core 仍不得授权）；V-7.1～V-7.5 相应改写为「Core 不授权」口径，权威相关正例移交产品门。

### R3-E · 真正的 Cancel 锁反例

- 新增 `R3E`：真实读线程（已确认启动、有界等待）+ 主线程 `Cancel`。若把 provider Cancel 移回服务锁内，读线程会被外部调用阻塞推得变红。
- 与 E12 明确分工：E12 证明 `RegisterProvider` 的**释放**路径在锁外；R3E 证明 `Cancel` 的**provider 调用**在锁外。两条边界不得互相替代。

### R3-F · 实施契约与未实现项（部分完成）

- 已在源码注释与类文档中写明 `TDbJudgeDomainGate` 的参考实现定位，以及「类型化答案/分布/校准仍无实现」。
- **未完成**：`WP0-基线盘点与实施契约-20261019.md` §4 第 47 行「Core 连接口实现都不提供」尚未回写，与 `IDbJudgeDomainGate` 接口 + `TDbJudgeDomainGate` 参考类并存的事实仍矛盾。需主控先裁定口径（见 §7），再回写 brief。

---

## 2. 回归反例清单（本轮探针新增）

`Tests/Probes/HB-JudgeProbe/HB.JudgeProbe.dpr` 新增 `procedure TestR3`：

| 编号 | 断言要点 | 原实现读数 |
|---|---|---|
| J01 | 未知 schema 空白/字段序变化推得 `ContentContradictionCount = 0` | 恒 1 |
| J02 | 嵌套 `metadata.answer` 不覆盖顶层推得 `ContentContradictionCount = 0` | 恒 1 |
| J03 | 选项含义对调推得不共享比较身份，`ContentContradictionCount = 0` | 误并组 |
| J04 | 取消后的缓存不得借用另一服务注册表推得 `Passes = False` | authorized |
| J05 | 服务销毁后（`AService = nil`）推得不得授权且转人工 | authorized |
| J05b | 当前观测 + 有效权威推得 Core 仍不授权（正向对照，防「一律拒绝」式假绿） | — |
| J06 | 并行两代 + 换 P3 后 Cancel 推得命中在途所有者、不碰未用 provider | liveP1=0 / unusedP3=1 |
| R3E | Cancel 的 provider 调用在锁外（真实线程 + 有界 join） | — |
| STAT-4 | Core 门不含 `.Covers(` / `.IsValidAt(` | — |

R2 轮次交付的 E01～E13 与 E02b/E08b 正向对照继续保留；E08b 已按 R3-D 改写为「到达域决策但 Core 不授权」。

---

## 3. 证据与运行状况（不可越级）

| 项 | 状态 |
|---|---|
| 证据目录 | `ci-logs/WO-20261018-HB-JUDGE-001/r2-jia-20261019/`（受阻记录 `ENVIRONMENT-BLOCKED-20261019-r2-jia.md`、`expected-counts.md`、`source-identity-r3.md`） |
| 编译 | **未取得**。`dcc64.exe -U"<repo>\Core" -E. HB.JudgeProbe.dpr` 与 `HB.JudgeProbe.exe` 四条调用路径（管道 stdio / `stdio: inherit` / pwsh 前台 / pwsh 后台）全部被当前会话沙箱拒绝：`spawnSync EPERM` 或退出码 `3221225794`（0xC0000142） |
| 运行 | **未取得**。无 probe-output 落盘；`Tests/Probes/HB-JudgeProbe/out/` 无新输出文件 |
| 变异实验 | **未做**。R3-E 要求「Cancel 锁内变异必须红」，须在可运行终态上执行；终态未运行 |
| 全量 DUnitX | **未跑** |

**二进制事实**：现有 `HB.JudgeProbe.exe`（mtime 2026-10-19T10:56:24Z，2,200,064 字节）与主控 `review-r1-20261019-145749/bin/submitted/` 同源，属 R1 版；其中检索不到 `TestR3` / `J06` / `domain-authorization-required` 等本轮标识（ASCII 与 UTF-16LE 双编码）。源码 mtime 晚于二进制约 2 小时，二进制不反映本轮改动。

---

## 4. 与 §10.2 逐条对照

| 项 | 源码 | 反例 | 运行证据 |
|---|---|---|---|
| R3-A 采用的服务归属 | 完成 | J04 / J05 | 未取得 |
| R3-B 语义比较与候选身份 | 完成 | J01 / J02 / J03 | 未取得 |
| R3-C 在途代次与取消所有者 | 完成 | J06 | 未取得 |
| R3-D Core 授权边界 | 完成 | J05b / STAT-4 | 未取得 |
| R3-E 真正的 Cancel 锁反例 | 完成（锁外保持） | R3E | 未取得 |
| R3-F 实施契约与未实现项 | **部分**：类注释已写，WP0 brief §4 未回写 | — | 不适用 |

---

## 5. 源码身份（SHA-256）

| `Core/DeepBase.Judge.Types.pas` | `943e82bf7df61776511beaed2dc7b8b8649c9d8aa0662d7803b8cc9d09ab45ae` | 12406 | 是 | 309 |
| `Core/DeepBase.Judge.Provider.pas` | `9e84b847f9f76ced24ff3ecb1924c973db85621d840224bd2c5399475b2c14a1` | 8471 | 是 | 263 |
| `Core/DeepBase.Judge.Service.pas` | `aa7c9bdf13f3c519b80407b635ee527655852eb970a94e3ac897944a113e434b` | 22714 | 是 | 652 |
| `Core/DeepBase.Judge.Orchestration.pas` | `c27645821cabf86395d97b24caa3ae7f70d7d926eed52519c5cd5c6e2bd57e6b` | 46570 | 是 | 1203 |
| `Tests/Probes/HB-JudgeProbe/HB.JudgeProbe.dpr` | `b3c1dc138c646d68511203f7b6289b6354b1aa8de64052c93efe05a4e28968e5` | 89028 | 是 | 2131 |

五份文件均为 UTF-8 with BOM + CRLF，无孤立 LF。**均未提交、未推送**。

---

## 6. not_verified（不得据此宣称任何通过）

1. 编译未通过：本轮源码未经 `dcc64` 编译，无构建日志、无 0 error、无 DCU/EXE 身份。
2. 运行未通过：探针未运行，无 TOTAL/FAIL、无退出码、无 UTF-8 原始输出。
3. 变异未做：R3-E 的「Cancel 锁内变异必须红」未验证；E12 的 RegisterProvider 锁内变异同样未验证。
4. J01～J06 / R3E / STAT-4 只有断言，无实际由红转绿的运行记录；J05b 的正向控制亦未运行。
5. 全量 DUnitX、真实提供商、产品接入、真实窗口/键盘/UIA、领域校准、任务效果、回退均未验证。
6. R3-F 的 WP0 brief 回写未做，WP0/WP1 维持 REQUEST_CHANGES，本单不开 CLOSE。
7. 主控 §10.3 已声明：全量构建成功但运行 300 秒未完成（最后事件 Crypto.PBT Property7），**不复签 5384/40 红基线，不消除 flaky**；本轮不改变该结论。

---

## 7. 交主控裁定

1. **构建与运行**：本会话沙箱禁止进程创建。请主控在可执行环境以 §5 哈希锁定源码后复跑构建与探针，判定 J01～J06 / R3E / STAT-4 是否由红转绿、J05b 是否保持绿。
2. **R3-E 变异**：请主控执行「Cancel 的 provider 调用移回 `FLock` 内」的变异，验证 R3E 变红、E12 仍绿（两条边界互相不可替代）。
3. **R3-F 口径**：`TDbJudgeDomainGate` 保留为「Core 非授权参考实现」并回写 WP0 brief §4，还是整类下沉测试夹具？请裁定后由开发甲回写。
4. **比较契约默认值**：无 `TDbJudgePayloadComparer` 时保持 `pcUnknown`（当前实现）是否为最终口径？产品门是否必须显式提供比较器？

---

*本报告只登记源码修复、回归反例设计与未取证事项。修复未经编译与运行验证，不构成任何通过结论。*
