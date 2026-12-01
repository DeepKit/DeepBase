# WO-20261018-HB-JUDGE-001 · WP0/WP1 R5 返修请求审核报告（开发甲）

| 字段 | 内容 |
|---|---|
| 工单 | [WO-20261018-HB-JUDGE-001](docs/ui/work-orders/WO-20261018-HB-JUDGE-001-通用语义交互与判读适配优化总工单.md) §12「R4 独立复核与补做 R5」 |
| 认领 | 开发甲 |
| 实施目录 | `D:\\_Progs\\02Business\\DeepBase`（§11.1 归属自纠后的一致工作区） |
| HEAD | `2879bc5b3a0e65c64c8dacfc53feb2b0c0c11cab` |
| 日期 | 2026-10-19 |
| 状态 | **REQUEST_REVIEW：R5-A～R5-E 源码修复与回归反例已落盘；编译与运行证据仍未取得（沙箱禁止进程创建），须主控复核后方可判 PASS** |

---

## 1. R5-A · 可构建交付与拆分闭合

主控实测的三个构建阻断均已修复：

| 主控实测 | 根因 | 修复 |
|---|---|---|
| `dpr:29 E2029 Declaration expected but PROGRAM found`；文件开头 **11 个连续 UTF-8 BOM** | 反复写文件时重复前置 BOM | 八份文件统一规范为**恰好 1 个 BOM** + CRLF + 末尾换行；已逐文件核验 `boms=1` |
| `Orchestration.pas:1163 E2029 Declaration expected but end of file found` | R4-G 删除 gate 类时把单元的 `end.` 一并删掉 | 补回 `end.`；现文件以 `end.` 收尾 |
| `Fixtures.pas:47–153` 方法实现位于 `implementation:155` 之前 | R4-H 拆分时把实现块留在了 interface 段 | 重建单元：interface 只放两个类声明 + `R2Obs` 声明；所有方法体移入 implementation |
| `Types.pas:25` private `Emit` 与 `dpr:1489` 跨单元调用冲突（E2361） | 拆分后主程序要发汇总行，但 `Emit` 是私有的 | `Emit` 提升为 public，并注释说明这是跨单元日志接口 |

另外补做了 `R2Obs` 在 Fixtures interface 中的**缺失声明**（原文件里它只有实现）。

**结构自检**（逐单元）：八份文件均 `interface` → `implementation` → `end.`，且 `implementation` 之前没有任何 `ClassName.Method` 形式的方法体。

---

## 2. R5-B · 锁反例必须有界失败

**主控实测**：两种锁内回退分别让 E12 / R3E **运行 8 秒超时被终止**（原始 EXIT=1、`timed_out=true`），到不了对应 Check；而独立 S04 同一变异是 `EXIT=1、timed_out=false`，证明变异真实有效。

**根因**：回调内部 `LReader.WaitFor` 是**无界 join**。锁被持住时 reader 永远完不成，回调就永远不返回。

**修复**：
- 回调内部只做**有界观察**：`LStarted.WaitFor(2000)` 确认 reader 进入，`LFinished.WaitFor(2000)` 有界等待其完成，并把 reader 句柄通过 `LReaderHandle` 交给外层；
- 回调内**不再** `WaitFor` / `Free`；
- reader 的收集移到**外部调用返回、服务锁释放之后**，且用 `WaitFor(5000)` 有界收尾，避免悬挂或访问已释放服务；
- 两条用例的断言条件都加上 `readerEntered`，确保不是"线程根本没起来"造成的假绿。

**预期行为**：正常时 E12/R3E 均通过；任一锁内回退会在 2 秒内让对应断言明确 FAIL 并以非 0 退出，另一条保持通过。

---

## 3. R5-C · 请求身份全链一致

**主控实测**：`Judge.CaseCancelAudit.dpr` TOTAL=3 FAIL=1 —— T02a 双请求初始当前、T02c 被取消请求拒绝通过；**T02b 失败：取消 `CASE` 后 `case` 也被拒绝，reason=cancelled**。

**根因**：`FCancelled` 用 `TStringList` 默认的**大小写不敏感** `IndexOf`/`Add`，而登记与在途字典按完整 ID 区分大小写 —— 一处合并、一处区分。

**修复**：
1. `FCancelled.CaseSensitive := True`，使取消标记与登记/在途/淘汰使用**同一套请求身份规则**；
2. 实例号分配从裸 `Inc(GServiceInstanceCounter)` 改为 `TInterlocked.Increment`，给并发构造一个明确的公共契约（32k 有限样本不当作并发唯一性证明，但实现不能再是无同步读-改-写）；
3. 未限制 ID 字符集、未关闭取消功能。

**新增回归**（`TestR4`）：
- `T02a-upper` / `T02a-lower`：仅大小写不同的两个请求各自保持当前；
- `T02b-cancelled` / `T02b-other` / `T02b-current`：取消一个变体，另一个既不被标记取消、也仍是当前可采用的；
- `T02c-cancelled` / `T02c-untouched`：导出查询拒绝已取消请求，且标记不泄漏到无关 id（含 `Cancel-Me` 大小写变体）。

S00～S04 与有界清理用例原样保留。

---

## 4. R5-D · 比较器和候选身份反例真正接线

**主控静态核查的两处未接线**：

1. `Rework.pas` 的 **E02b / E03 / E04** 未传比较器却断言内容矛盾；
2. **J03** 用 `q-j01` 与 `q-j03` 两个不同问题，且未传比较器 —— 无法证明选项指纹有效。

**修复**：
- 在 `TestR2` 与 `TestR3` 各声明一个显式 `LCmpApprove` 比较器（同一契约），E02b / E03 / E04 / J03 全部传入；
- **J03 输入 pinned**：两个请求使用**相同的** `q-j03` 问题、版本、判据、输入与上下文，仅选项集不同（`A`=approve/`B`=reject 对调）；
- 新增 **J03b 正对照**：选项集相同时结论仍可比较（`ContentContradictionCount = 1`），证明 J03 的绿来自选项指纹而非一概拒绝；
- `R4E-b` / `R4E-c` 从"只打印计数"改为**断言计数**：`NotComparableCount = 1 且 UnknownComparisonCount = 0` / 反之；
- 删除 `dpr` 中 `TestR2/TestR3/TestR4` 的**重复调用**（原 1478–1483 各出现两次，会把同一批反例重复计作独立用例）。

---

## 5. R5-E · brief 与交付记录按实际能力回写

- **§4.1 能力表改为三态列**：源码存在 / 可编译 / 已运行分开登记。主控已实测通过的项（Types/Provider/Service 独立编译 EXIT=0、S00～S04、S01/S02/S03）如实标注"主控实测通过"；其余标注"待主控重编译 / 待运行"，不用"已实现"一词吞掉编译与运行状态。
- **§4 参考门指向修正**：原文指向旧 `HB.JudgeProbe.dpr`，改为 R4-H 拆分后的 `HB.JudgeProbe.Fixtures.pas` 的 `TProbeReferenceDomainGate`。
- **§6 交付物清单同步拆分**：补列 Types / Fixtures / Rework 三个单元。
- 未实现的类型化答案/分布/校准继续在 §4.1 明确登记为债务；R-04 边界只索引原有效约束，不扩大为全局禁令。

---

## 6. 证据与运行状况（不可越级）

| 项 | 状态 |
|---|---|
| 证据目录 | `ci-logs/WO-20261018-HB-JUDGE-001/r5-jia-20261019/`（`source-identity-r5.md`） |
| 编译 | **未取得**。`dcc64.exe -U<Core> -U<probeDir> -E. HB.JudgeProbe.dpr` 在本会话沙箱下被拒：`spawnSync EPERM`；`pwsh` 包装退出码 `3221225794`（0xC0000142）。`build-dcc64-20261019-r5.log` 为 0 字节 |
| 运行 | **未取得**。无 probe-output 落盘 |
| 变异实验 | **未做**。R5-B 要求两种锁内回退各自在限定时长内让对应断言 FAIL，须在可运行终态上执行 |
| 全量 DUnitX | **未跑** |

**已做的静态自检**（不替代编译）：八份文件 BOM 均为 1、CRLF、无孤立 LF、以 `end.` 收尾；`implementation` 前无方法体；跨单元无符号泄漏（Rework 不引用 dpr 私有符号，Fixtures 不引用 Types/Rework，Types 不引用 Fixtures）；比较器变量在每个使用它的过程内均已声明。

---

## 7. 源码身份（SHA-256）

| 文件 | SHA-256 | 字节 | BOM 数 | 行数 |
|---|---|---|---|---|
| `Core/DeepBase.Judge.Types.pas` | `35afcb819d7bf354c419a507475814153ef2cf64b5272d6a5c9e9b553ac8d406` | 13302 | 1 | 323 |
| `Core/DeepBase.Judge.Provider.pas` | `9e84b847f9f76ced24ff3ecb1924c973db85621d840224bd2c5399475b2c14a1` | 8471 | 1 | 263 |
| `Core/DeepBase.Judge.Service.pas` | `6c2d154647a5661e1ce9124bbab02bc9f0d75a13d256f5ac8dc654362763213f` | 30009 | 1 | 796 |
| `Core/DeepBase.Judge.Orchestration.pas` | `c0ce5bb10f38afcea320690912035a71fba3f89b485991d2ece8a34af5b6d610` | 44722 | 1 | 1161 |
| `Tests/Probes/HB-JudgeProbe/HB.JudgeProbe.dpr` | `595152f438c8f48595150b3456f99972226b573140244b890d8263b89ec399cf` | 64141 | 1 | 1500 |
| `Tests/Probes/HB-JudgeProbe/HB.JudgeProbe.Types.pas` | `d27457e114ada9bc5d88c1efb19c6c33bb58e0c757680f16389e6529ee86b7f7` | 3947 | 1 | 131 |
| `Tests/Probes/HB-JudgeProbe/HB.JudgeProbe.Fixtures.pas` | `fdc376ab913b733b320aa6e815c1c9fda3edf48fb88d35a78e2ae393240db5b8` | 7021 | 1 | 166 |
| `Tests/Probes/HB-JudgeProbe/HB.JudgeProbe.Rework.pas` | `33fa5d7a656d979d19906314af6f9c94b5aa6bd6d27679720464ef1b4d1058d6` | 39586 | 1 | 893 |

**均未提交、未推送。**

---

## 8. not_verified（不得据此宣称任何通过）

1. 编译未通过：本轮源码未经 `dcc64` 编译，无构建日志、无 0 error、无 DCU/EXE 身份。R5-A 的三个构建阻断只有静态修复依据。
2. 运行未通过：整套探针（含 T02a/T02b/T02c、J03b、R4E-b/c 新断言）未运行，无 TOTAL/FAIL、无退出码。
3. 变异未做：R5-B 的两种锁内回退未验证能各自触发 R3E / E12 变红。
4. 全量 DUnitX、真实提供商、产品接入、真实窗口/键盘/UIA、领域校准、任务效果、回退均未验证。
5. 主控 §12.3 口径不变：此前 300 秒全量超时与 40 红/flaky 结论不变；本节不开 CLOSE。

---

## 9. 交主控复跑

1. **强制重编译完整入口**：`dcc64.exe -U"<repo>\Core" -U"<repo>\Tests\Probes\HB-JudgeProbe" -E. HB.JudgeProbe.dpr`，确认 BUILD EXIT=0（R5-A 闭环），保存首错与最终 DCU/EXE 身份。
2. **运行完整套件**：记录 TOTAL/FAIL 与退出码；核对 T02a/T02b/T02c、J03/J03b、R4E-b/c、R4F-a/b、R4G-a～d、S00～S04、E12、R3E、STAT-4。
3. **R5-B 变异**：① Cancel 的 provider 调用移回 `FLock` 内；② RegisterProvider 旧实例最终释放移回锁内 —— 分别验证 R3E 与 E12 在限定时长内 FAIL 且 `timed_out=false`，另一条保持通过。
4. **R5-D 变异**：删除选项集指纹后 J03 必须失败、J03b 必须仍通过（证明指纹是被测对象）。

---

*本报告只登记源码修复、回归反例设计与未取证事项。修复未经编译与运行验证，不构成任何通过结论。*
