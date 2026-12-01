# WO-20261018-HB-JUDGE-001 · WP0/WP1 R4 返修请求审核报告（开发甲）

| 字段 | 内容 |
|---|---|
| 工单 | [WO-20261018-HB-JUDGE-001](docs/ui/work-orders/WO-20261018-HB-JUDGE-001-通用语义交互与判读适配优化总工单.md) §11「R3独立复核与补做R4」 |
| 认领 | 开发甲 |
| 核验对象 | 主控 pin 149ab363edf065139669883f1a097b73b7036caf；本仓工作区 HEAD 2879bc5b3a0e65c64c8dacfc53feb2b0c0c11cab |
| 日期 | 2026-10-19 |
| 状态 | **REQUEST_REVIEW：源码修复、回归反例与结构拆分已落盘；编译与运行证据仍未取得（沙箱阻止进程创建），须主控复核后方可判 PASS** |

> **归属自纠（§11.1 已记录）**：主控核验指出，此前 R3 报告列出的五个 SHA-256 实际对应 **D:\\_Progs\\02Business\\DeepBase** 的未提交文件，而 E:\\wt-hb-judge-jia 仍是 149ab36 的 R2 源码。本轮 R4 起，开发甲统一在 **D:\\_Progs\\02Business\\DeepBase** 工作区实施并交付，本节及 §5 的哈希均以该路径的实际文件为准，可逐字节复核。

---

## 1. R4-A · 可编译交付（E2003 修复）

**主控实测**：`Orchestration.pas:288` 首报 `E2003 Undeclared identifier: 'TDbJudgeService'`，整套送审探针 BUILD EXIT=1。

**根因**：`IDbJudgeDomainGate.AuthorizeAdoption` 的公开签名引用 `TDbJudgeService`，但 `DeepBase.Judge.Service` 只出现在 implementation uses 子句中，interface 段不可见。

**修复**：将 `DeepBase.Judge.Service` 移入 **interface** uses 子句，并从 implementation uses 中删除（消除重复声明）。

**验证状态**：见 §4 —— 本会话沙箱仍禁止进程创建（`spawnSync EPERM` / 退出码 `3221225794` = 0xC0000142），编译与运行均未取得。这是环境事实，不是"改报告为环境受阻"；真实强制重编译须由主控执行。

---

## 2. R4-B · 产生者身份与代次复用（S01 / S02）

**主控实测**：S01 —— S1 已取消的 Observation 传给拥有同 RequestId/输入/代次的 S2，`S2.IsCurrentAdoptable` 仍 True。S02 —— 容量 1、旧观测淘汰后复用同 ID，旧/新 Generation 均 1，旧缓存又变当前。

**根因**：
- S01：`IsCurrentAdoptable` 只查本服务自己的注册表，无法识别观测来自别的服务；
- S02：per-id 的 Generation 在注册项被淘汰后**从 1 重启**，于是 `(RequestId, Generation)` 二元组会与重试碰撞，旧副本冒充当前。

**修复**（三层身份，均不可复用）：
1. `FServiceInstanceId` —— 构造时从进程级计数器取唯一实例号，盖在每个 Observation 上（`TDbJudgeObservation.ServiceInstanceId`）。`JudgeCurrentLink` 首查 `foreign-service-observation`。
2. `FSubmitSeq` —— 进程内单调递增的提交序号，Observation 记录 `SubmitSequence`。`FSubmitSeqById` 保存该 id 当前的活序号，与 `FRegistered` 同生命周期（同一 `TrimRegistry` 规则），不会无限增长。
3. `JudgeCurrentLink` 增补 `current-submit-sequence-missing` / `submit-superseded` 两个失败原因。

**探针反例**（`TestR4`）：S00（正向：产生服务认为自己的观测当前）、S01（负向：借用拒绝）、S02 + S02b（负向 + 正向对照）。

---

## 3. R4-C · 请求身份的结构键（S03）

**主控实测**：入口接受 `request#part`，P1 在途时换 P2 再 Cancel，读数 `owner=0 / unrelated=1`。

**根因**：复合键 `RequestId + '#' + Generation` 在回收与取消时按**第一个 `#`** 拆分，含 `#` 的合法 ID 被解析成错误的请求 id，导致误删并漏掉真正所有者。

**修复**：新增 `EncodeInFlightKey` / `TryDecodeInFlightKey`，用**长度前缀**编码（`%d:%s#%d`）。登记、回收、取消三处共用同一对函数；畸形键显式返回 False 并被删除，不做猜测。

**探针反例**：S03（`request#part` ⇒ `owner=1 / unrelated=0`）。

---

## 4. R4-D · 锁反例的有效性（E12 / R3E）

**主控实测**：抽取的 E12/R3E 方法体在「Cancel 移回锁内」与「RegisterProvider 释放移回锁内」两种变异下**仍 2/2 PASS**；主控独立 S04 单项在正常时 EXIT=0、同一变异 EXIT=1（`completedDuringCallback=False`）。

**根因**：
- E12 先让 reader 线程读完，**再**替换 provider —— reader 根本不在被测区间内；
- R3E 先启动 reader、等它进入，**再** Cancel —— 同样在区间外；
- provider 的 `Cancel` 仅计数、析构只有 `inherited`，没有真正的外部调用区间。

**修复**：给 fixture 增加两个回调域 —— `CancelBody`（在 `Cancel` 内调用）与 `ReleaseBody`（在析构内调用）。两个断言都改为**从回调内部启动 reader 线程**，确认其进入（`WaitFor(2000)`），有界等待其完成，再安全 join。这样 reader 的读取真正落在被锁保护的外部调用区间内。

**探针反例**：E12（`readerEntered` + `ReadDuringDestructor` 双条件）、R3E（`readerEntered` + `ReadDuringCancel` 双条件）。

---

## 5. R4-E / R4-F · 比较器与非空正例 + 恢复 R2 修正

- **R4-E**：保持「无比较器 ⇒ `pcUnknown`」不变（原 R3-B 口径，无需新裁定），新增三条正负对照：`R4E-a`（声明比较器 ⇒ 相反结论被呈现）、`R4E-b`（比较器拒绝比较 ⇒ 不断言）、`R4E-c`（无比较器 ⇒ 未知且计数上报）。
- **R4-F**（静态复核发现的两处回退）：
  1. `Detect` 的 `LKeys` 缺 `CaseSensitive := True`，而组字典按大小写敏感 —— 补上，与组字典一致；
  2. `FromContradictions` 的分歧路径仍按 `ContentContradiction = False` 取 ID，混合标志组证据被丢弃 —— 改调 `CollectDivergenceGroupIds`（按自身标志取），并把只被 True 分支使用的 `CollectGroupIds` 专名为 `CollectContentGroupIds`，删除无效分支。
- **探针反例**：`R4F-a`（混合标志组两条路径各有同组 3 份依据）、`R4F-b`（`Q`/`q` 两组共 4 份依据均保留）。

---

## 6. R4-G · Core 与产品门的原边界

**主控要求**：执行原 R3-D，不等老板新裁定。Core 保留领域门接口及独立生命周期资格服务；具体参考授权策略迁入测试夹具或产品。

**修复**：
- **删除** `Core/DeepBase.Judge.Orchestration.pas` 中的 `TDbJudgeDomainGate` 类（含实现）。Core 现在只有 `IDbJudgeDomainGate` 接口 + `TDbJudgeService.IsCurrentAdoptable`。
- 参考策略移入 **测试夹具** `TProbeReferenceDomainGate`（`HB.JudgeProbe.Fixtures`），保留 fail-closed 语义并复用 `TEhaiAuthorityBasis.Covers/IsValidAt` —— 这是仓库内唯一评估授权覆盖的地方。
- 静态守卫 `STAT-4` 加强：Core 中不得出现 `TDbJudgeDomainGate = class`、`.Covers(`、`.IsValidAt(`，且必须仍声明 `IDbJudgeDomainGate = interface`。
- V-7.2/7.3/7.4 与 E08b/J05b 恢复为**已通过的正例口径**（有效覆盖不重签、过期拒绝、不覆盖拒绝），另在 `TestR4` 增 `R4G-a～d` 四条参考门断言。

---

## 7. R4-H · 契约回写与结构审查

- **WP0 brief 回写**：§4 第 47 行原「Core 连接口实现都不提供」改写为「Core 只保留接口与非领域当前适用性服务，不提供具体领域门实现；参考策略在测试夹具与产品侧」；新增 **§4.1 WP1 逐项能力表**，逐项标明包络、类型化答案/分布、比较、领域门、校准的已实现/未实现/验证位置。
- **探针结构拆分**（原 2451 行 > 2000 行阈值）：
  - `HB.JudgeProbe.Types.pas`（129 行）—— `TChecker` + `GCoreDir/GOutDir` + 共享 fixture 辅助（`Ctx/Q/InRef/Req`）；
  - `HB.JudgeProbe.Fixtures.pas`（158 行）—— `TProbeR2Provider`（含 R4-D 回调域）、`TProbeReferenceDomainGate`、`R2Obs`；
  - `HB.JudgeProbe.Rework.pas`（764 行）—— `TestR2` / `TestR3` / `TestR4`；
  - `HB.JudgeProbe.dpr`（1503 行）—— 只留 V-1..V-7 基线、R1 回归、静态检查与 main runner。
  - 输入隔离：J03 原先两个输入 QuestionId 本已不同（主控指出不能证明选项指纹有效）；本轮 `R4F-b` 改用 `Q`/`q` 明确验证大小写分组，`S01`/`S02`/`S03` 各自独立构造服务与请求，不共享可变状态。

---

## 8. 证据与运行状况（不可越级）

| 项 | 状态 |
|---|---|
| 证据目录 | `ci-logs/WO-20261018-HB-JUDGE-001/r4-jia-20261019/`（`source-identity-r4.md`） |
| 编译 | **未取得**。`dcc64.exe -U<Core> -U<probeDir> -E. HB.JudgeProbe.dpr` 在本会话沙箱下被拒：`spawnSync EPERM`；`pwsh` 包装退出码 `3221225794`（0xC0000142）。原始日志 `build-dcc64-20261019-r4.log` 为 0 字节 |
| 运行 | **未取得**。无 probe-output 落盘 |
| 变异实验 | **未做**。R4-D 要求「两种回退各自必须触发对应测试变红」，须在可运行终态上执行；终态未运行 |
| 全量 DUnitX | **未跑** |

**二进制事实**：现有 `HB.JudgeProbe.exe`（mtime 2026-10-19T10:56:24Z）属 R1 版，不含本轮任何标识（`TestR4`/`S03`/`TProbeReferenceDomainGate`/`EncodeInFlightKey`），不能代表本轮源码。

---

## 9. 源码身份（SHA-256）

| 文件 | SHA-256 | 字节 | 行数 |
|---|---|---|---|
| `Core/DeepBase.Judge.Types.pas` | `35afcb819d7bf354c419a507475814153ef2cf64b5272d6a5c9e9b553ac8d406` | 13302 | 323 |
| `Core/DeepBase.Judge.Provider.pas` | `9e84b847f9f76ced24ff3ecb1924c973db85621d840224bd2c5399475b2c14a1` | 8471 | 263 |
| `Core/DeepBase.Judge.Service.pas` | `b2561a6292d76c4808f2163d26aed04bf07da7a18661448fa1d973fa21f2d34e` | 29392 | 788 |
| `Core/DeepBase.Judge.Orchestration.pas` | `357773a94fe137001bae8a677973c7a2cae79e61f87de9f08d7a14631822c5aa` | 44720 | 1162 |
| `Tests/Probes/HB-JudgeProbe/HB.JudgeProbe.dpr` | `839c043c2b302e0198de67436d1e75e322362845e1811319f6b79d99bfade9c5` | 64240 | 1503 |
| `Tests/Probes/HB-JudgeProbe/HB.JudgeProbe.Types.pas` | `a74478a4612a71e43d1608843fd39aa34275fb54cb4be6815f4071d7a8db03d1` | 3793 | 129 |
| `Tests/Probes/HB-JudgeProbe/HB.JudgeProbe.Fixtures.pas` | `24b3ad5ec5ccd61804a446ee59e79288ac8bd64d981abe4b697c4be911a04c17` | 6509 | 158 |
| `Tests/Probes/HB-JudgeProbe/HB.JudgeProbe.Rework.pas` | `91727f35f7e035be19935138aa250afb6312cca1bcad88f61a3782d4c2d26c21` | 33357 | 764 |

八份文件均为 UTF-8 with BOM + CRLF，无孤立 LF。**均未提交、未推送**。

---

## 10. not_verified（不得据此宣称任何通过）

1. 编译未通过：本轮源码未经 `dcc64` 编译，无构建日志、无 0 error、无 DCU/EXE 身份。
2. 运行未通过：整套探针（含 `TestR4` 的 S00/S01/S02/S02b/S03、R4E-a/b/c、R4F-a/b、R4G-a～d、E12、R3E、STAT-4）未运行，无 TOTAL/FAIL、无退出码。
3. 变异未做：R4-D 的两种锁内回退（Cancel 锁内、RegisterProvider 释放锁内）未验证能各自触发 E12 / R3E 变红。
4. R4-A 的编译修复只有静态依据（符号已进 interface uses），无编译器确认。
5. 全量 DUnitX、真实提供商、产品接入、真实窗口/键盘/UIA、领域校准、任务效果、回退均未验证。
6. 主控 §11.3 口径不变：此前 300 秒全量超时与 40 红/flaky 结论不变；本节不开 CLOSE。

---

## 11. 交主控裁定 / 复跑

1. **强制重编译**：请主控在可执行环境以 §9 哈希锁定源码后，执行
   `dcc64.exe -U"<repo>\Core" -U"<probeDir>" -E. HB.JudgeProbe.dpr`，确认 BUILD EXIT=0（R4-A 闭环），再运行探针记录 TOTAL/FAIL 与退出码。
2. **R4-D 变异**：请主控执行两种回退 ——① 把 `Cancel` 的 provider 调用移回 `FLock` 内；② 把 `RegisterProvider` 的旧实例最终释放移回锁内 —— 分别验证 R3E 与 E12 变红、另一条仍绿。
3. **R4-E 口径确认**：「无比较器 ⇒ `pcUnknown`，只有声称可比较结论矛盾的任务才提供比较器」是否为最终口径；`DefaultComparePayloads` 是否彻底不入 Core（当前实现已不入）。
4. **R4-G 边界确认**：参考门仅存于测试夹具是否符合预期；产品侧领域门的接入时点由 WP4 定。

---

*本报告只登记源码修复、回归反例设计与未取证事项。修复未经编译与运行验证，不构成任何通过结论。*
