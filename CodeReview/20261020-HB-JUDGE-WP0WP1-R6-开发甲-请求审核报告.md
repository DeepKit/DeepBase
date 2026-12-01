# WO-20261018-HB-JUDGE-001 · WP0/WP1 R6 返修请求审核报告（开发甲）

| 字段 | 内容 |
|---|---|
| 工单 | [WO-20261018-HB-JUDGE-001](docs/ui/work-orders/WO-20261018-HB-JUDGE-001-通用语义交互与判读适配优化总工单.md) §13「R5 独立复核与补做 R6」 |
| 认领 | 开发甲 |
| 实施目录 | `D:\\_Progs\\02Business\\DeepBase` |
| HEAD | `2879bc5b3a0e65c64c8dacfc53feb2b0c0c11cab` |
| 日期 | 2026-10-20 |
| 状态 | **REQUEST_REVIEW：R6-A/R6-B 源码修复已落盘；编译与运行证据仍未取得（沙箱禁止进程创建），须主控复核后方可判 PASS** |

---

## 1. R6-A · 实际线程 API 与可构建交付

**主控实测**：完整原探针 BUILD EXIT=1，`HB.JudgeProbe.Rework.pas:314,589` 两处
`LReaderHandle.WaitFor(5000)` 均报 **E2034 Too many actual parameters**，随后主入口 F2063。

**根因（已对本机 RTL 逐字核对）**：

| 类型 | 真实签名 | 出处 |
|---|---|---|
| `TThread` | `function WaitFor: LongWord;` —— **无超时重载** | `source\\rtl\\common\\System.Classes.pas:1922` |
| `TEvent`（`THandleObject` 族） | `function WaitFor(Timeout: Cardinal = INFINITE): TWaitResult;` | `source\\rtl\\common\\System.SyncObjs.pas:94` |

带 `Timeout` 的那个 `WaitFor(Timeout: Cardinal = INFINITE): TWaitResult` 属于
`TMultiWaitEvent`（`System.Classes.pas:22042`），**不是** `TThread`。R5-B 把事件等待的
写法套到了线程句柄上，所以两处都报 E2034。

**修复**：
- 线程句柄改回**无参** `LReaderHandle.WaitFor`；
- 有界性改由 reader 自己最后一步设置的**完成事件**提供：`if LFinished.WaitFor(5000) = wrSignaled then ...`（E12）与 `if LCancelDone.WaitFor(5000) = wrSignaled then ...`（R3E）；
- 超时未完成时**不释放**仍在运行的线程，也不释放它触碰的服务与事件：线程留在进程内跑完为止，因此既不会悬挂等待，也不会 use-after-free；
- 保留 R5-B 的核心结构：回调内只做有界观察，锁外收束。

**静态核验**：`Rework.pas` 内 15 处 `WaitFor` 已按接收者类型逐一分类（8 个 TEvent 变量 + 4 个 TThread 变量），**0 处线程+参数、0 处事件缺参**。

---

## 2. R6-B · 候选身份反例须真正能红

**主控实测**：抽取 R5 的 J03/J03b 原方法体，正常 2/2 通过；**仅在隔离 Core 副本从分组键去掉选项指纹后，仍 2/2 通过** —— 变异漏检。

**根因（主控已定位，本报告确认）**：
- J03 负例喂的是 `{"answer":"A"}` / `{"answer":"B"}`，而比较器只识别 `approve`/`reject`，两个载荷都落到 `pcSameConclusion` 兜底 ⇒ 无论指纹是否生效都不会产生矛盾；
- J03b 正例却换成 `approve`/`reject`，与负例不是同一套语义。

**修复**：
- **J03 与 J03b 统一使用同一套可比较 payload 语义**（`"approve"` / `"reject"`）与同一个 `LCmpApprove` 比较器；
- 两侧固定同一问题 `q-j03`、同一版本、同一判据、同一输入、同一上下文，**仅选项含义对调**；
- J03 断言收紧为 `ContentContradictionCount = 0` **且** `GroupCount = 0`；J03b 断言收紧为 `= 1` **且** `GroupCount = 1`。

**变异预期（可证伪）**：删除分组键中的选项指纹后
- J03：两组并成一组 ⇒ 同组内 approve 对 reject ⇒ `ContentContradictionCount = 1`、`GroupCount = 1` ⇒ **J03 明确 FAIL**；
- J03b：本来同组 ⇒ 结果不变 ⇒ **J03b 仍通过**。

二者除候选指纹外完全同构，因此该变异只能打死 J03、打不死 J03b。

---

## 3. R6-C · 原范围实跑及证据回写

- **brief §4.1 已按本轮身份更新**（R6-C 回写，2026-10-20）：标题与引言注明「主控 §13.1 实测 BUILD EXIT=1 已由 R6-A 修复，但修复后尚未再经编译器确认」；「外部调用锁外」与「矛盾/协议分歧呈现」两行改为如实反映上一版完整探针 BUILD EXIT=1、主控仅抽取实测通过、本轮待重编译待运行，并把「旧版 J03/J03b 删指纹后仍 2/2 漏检」写入已运行列。
- 未实现的类型化答案/分布/校准能力继续在 §4.1 登记债务，未以局部探针替代整单验收。
- 参考产品门仍只在测试夹具 `HB.JudgeProbe.Fixtures.pas` 的 `TProbeReferenceDomainGate`，Core 未重新放入具体授权策略。

---

## 4. 证据与运行状况（不可越级）

| 项 | 状态 |
|---|---|
| 证据目录 | `ci-logs/WO-20261018-HB-JUDGE-001/r6-jia-20261020/`（`source-identity-r6.md`） |
| 编译 | **未取得**。`dcc64.exe -U<Core> -U<probeDir> -E. HB.JudgeProbe.dpr` 在本会话沙箱下被拒：`spawnSync EPERM`；`pwsh` 包装退出码 `3221225794`（0xC0000142），日志未生成 |
| 运行 | **未取得**。无 probe-output 落盘，无 TOTAL/FAIL、无退出码 |
| 变异实验 | **未做**。R6-B 的选项指纹删除变异、R6-C 的两种锁内回退变异均须在可运行终态上执行 |
| 全量 DUnitX | **未跑** |

**已做的静态自检**（不替代编译）：八份文件 BOM 均为 1、CRLF、无孤立 LF；`implementation` 前无方法体；跨单元无符号泄漏；15 处 `WaitFor` 与 RTL 真实签名逐一匹配。

---

## 5. 源码身份（SHA-256）

| 文件 | SHA-256 | 字节 | BOM 数 | 行数 |
|---|---|---|---|---|
| `Core/DeepBase.Judge.Types.pas` | `35afcb819d7bf354c419a507475814153ef2cf64b5272d6a5c9e9b553ac8d406` | 13302 | 1 | 323 |
| `Core/DeepBase.Judge.Provider.pas` | `9e84b847f9f76ced24ff3ecb1924c973db85621d840224bd2c5399475b2c14a1` | 8471 | 1 | 263 |
| `Core/DeepBase.Judge.Service.pas` | `6c2d154647a5661e1ce9124bbab02bc9f0d75a13d256f5ac8dc654362763213f` | 30009 | 1 | 796 |
| `Core/DeepBase.Judge.Orchestration.pas` | `c0ce5bb10f38afcea320690912035a71fba3f89b485991d2ece8a34af5b6d610` | 44722 | 1 | 1161 |
| `Tests/Probes/HB-JudgeProbe/HB.JudgeProbe.dpr` | `595152f438c8f48595150b3456f99972226b573140244b890d8263b89ec399cf` | 64141 | 1 | 1500 |
| `Tests/Probes/HB-JudgeProbe/HB.JudgeProbe.Types.pas` | `d27457e114ada9bc5d88c1efb19c6c33bb58e0c757680f16389e6529ee86b7f7` | 3947 | 1 | 131 |
| `Tests/Probes/HB-JudgeProbe/HB.JudgeProbe.Fixtures.pas` | `fdc376ab913b733b320aa6e815c1c9fda3edf48fb88d35a78e2ae393240db5b8` | 7021 | 1 | 166 |
| `Tests/Probes/HB-JudgeProbe/HB.JudgeProbe.Rework.pas` | `377273a9452c8d753f2fb00d093085d7b3ec4fe7ed99290c8c6d149498f2c1d3` | 40670 | 1 | 908 |

**均未提交、未推送。**

---

## 6. not_verified（不得据此宣称任何通过）

1. 编译未通过：本轮源码未经 `dcc64` 编译。R6-A 的 E2034 修复有 RTL 签名作依据，但没有编译器确认；主入口 F2063 是否连带消除亦未验。
2. 运行未通过：完整套件（含 T02a/T02b/T02c、J03/J03b、R4E-b/c、R4F-a/b、R4G-a～d、S00～S04、E12、R3E、STAT-4）未运行。
3. 变异未做：R6-B 的指纹变异、R6-C 的两种锁内回退变异均未执行，无法确认「J03 必红、J03b 仍绿」与「R3E/E12 有界 FAIL 且 `timed_out=false`」。
4. 全量 DUnitX、真实提供商、产品接入、真实窗口/键盘/UIA、领域校准、任务效果、回退均未验证。
5. 主控 §13.3 口径不变：原 300 秒全量超时与 40 红/flaky 结论不变；本节不开 CLOSE。

---

## 7. 交主控复跑

1. **强制重编译完整入口**：`dcc64.exe -U"<repo>\Core" -U"<repo>\Tests\Probes\HB-JudgeProbe" -E. HB.JudgeProbe.dpr`，确认 BUILD EXIT=0（R6-A 闭环），保存首错与 DCU/EXE 身份。
2. **完整套件运行**：记录 TOTAL/FAIL 与退出码；重点核对 T02a/T02b/T02c、J03/J03b、R4E-b/c、R4F-a/b、R4G-a～d 与 STAT-4。
3. **R6-B 变异**：在隔离副本删除分组键中的选项指纹，确认 J03 FAIL、J03b 仍通过；源码还原后重跑应恢复全绿。
4. **R6-C 变异**：① Cancel 的 provider 调用移回 `FLock` 内；② RegisterProvider 旧实例最终释放移回锁内 —— 分别验证 R3E 与 E12 在限定时长内 FAIL 且 `timed_out=false`，另一项保持通过。

---

*本报告只登记源码修复、回归反例设计与未取证事项。修复未经编译与运行验证，不构成任何通过结论。*
