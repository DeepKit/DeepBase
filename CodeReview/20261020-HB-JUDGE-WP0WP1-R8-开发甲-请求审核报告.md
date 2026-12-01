# WO-20261018-HB-JUDGE-001 · WP0/WP1 R8 返修请求审核报告（开发甲）

| 字段 | 内容 |
|---|---|
| 工单 | [WO-20261018-HB-JUDGE-001](docs/ui/work-orders/WO-20261018-HB-JUDGE-001-通用语义交互与判读适配优化总工单.md) §15「R7 独立复核与补做 R8」 |
| 认领 | 开发甲 |
| 实施目录 | `D:\_Progs\02Business\DeepBase` |
| HEAD | `2879bc5b3a0e65c64c8dacfc53feb2b0c0c11cab` |
| 日期 | 2026-10-20 |
| 状态 | **REQUEST_REVIEW：R8-A/R8-B 源码修复已落盘；本轮修复后的编译与运行证据未取得（沙箱禁止进程创建），须主控复核后方可判 PASS** |

> **本轮基线（主控 §15.1 独立实测）**：完整原入口 **BUILD EXIT=0、TOTAL=138、FAIL=1、RUN EXIT=1、timed_out=false**，唯一红项为 V-1.3「banned unit next to a comment is still detected」。C04、C07 三类断言、R4G 四类覆盖、两条锁反例均已通过。§15.2 另指出超时/异常路径仍无所有权闭合。

---

## 1. R8-A · 在正确词法边界剥离注释

**主控根因**（`HB.JudgeProbe.dpr:237`）：`LPending := LPending + ' ' + LLine` 在剥离注释**之前**把多行 uses 拼成单行；`CheckUsesUnits:179` 之后才调 `StripDelphiComments`，此时 `//` 已经吞掉其后的真实单元。R7 新增的负例正是把这条漏检测了出来。

**修复**：把注释剥离提到**行切分之前**，对整个源码统一剥离后再按行扫描：

- 行注释只在自己的换行处结束，因此后续行上的真实依赖仍然可见；
- 注释内的 `;` 不再提前终止 uses 子句；
- 复用现有 `StripDelphiComments`，未另造平行扫描器；`CheckUsesUnits` 内的二次剥离保留为幂等纵深防御；
- 源码注释本身**未删除**，负例**未删**，失败基线**未抬**。

**新增两条精确反例**（补足 §15.3 要求）：

| 用例 | 期望 |
|---|---|
| 多行 uses 中行注释**之后**的 `Vcl.Controls` | 检出 |
| 注释内含 `;` 后的 `Vcl.Controls` | 检出（不提前结束） |

连同 R7 已有的三条标定（合法注释接受 / 注释旁真实禁用单元检出 / 仅注释提及不算依赖）合计五条。

**非编译敏感度证据**：`ci-logs/WO-20261018-HB-JUDGE-001/r8-jia-20261020/scanner-sim.js` 以同一算法复刻扫描器，`scanner-sim-out.log` 记录 **TOTAL=4 FAIL=0**（含 R7 漏检项已能检出）。该模拟**不是** Delphi 编译或运行结果，只证明算法修正方向正确，不替代完整入口判定。

---

## 2. R8-B · 夹具资源在完成与异常时实际归还

**主控残留**：完成事件 5 秒超时后直接返回，服务、两事件与线程句柄留给进程退出；迟到 reader 完成后无回收路径；provider 注册成功但 reader 创建前抛异常时，`finally` 因 reader 为 nil 不释放已创建的服务/事件。抽取实测迟到 reader 完成后三项资源析构计数均为 0。

**修复**：新增 `TProbeResourceOwner`（`HB.JudgeProbe.Types.pas`）作为**显式所有者**，把所有权从"闭包偶然捕获"改为"登记制"：

| 路径 | 归还方式 |
|---|---|
| 正常完成 | `ReleaseNow` 立即释放 reader → 事件 → 服务 |
| 超时且 reader 仍活动 | `DeferToTimeoutHandover` 启动**有界回收线程**，迟到 reader 结束后释放全部对象**以及 owner 自身**（`FinishHandover`）；不再留给进程退出 |
| reader 创建前异常 | `ReleaseNow` 仍释放已创建的服务与事件 |

约束与保留：

- **不把具体策略放回 Core**，改动只落在探针夹具与可复用的 `TProbeResourceOwner`；
- 任何释放都是 **join 后再 free**，禁止在运行中的线程下释放；
- 有界观察（`WaitFor(2000)`）与**显式超时 FAIL** 保留，不吞异常、不无界等待；
- 移交后测试**不得**再 `LOwner.Free`（`DeferToTimeoutHandover` 成功即转移所有权），否则会与回收线程竞争；
- E12 与 R3E 使用同一规则。

原 UAF 修正（R7-B 把服务/事件移入完成分支）保留，未回退。

---

## 3. R8-C · 同身份完整交付与三态回写

- **brief §4.1 已按本轮身份回写**：写入主控 §15.1 的 **BUILD EXIT=0 / TOTAL=138 / FAIL=1 / RUN EXIT=1**，并声明"C04、C07、R4G、两条锁反例均已通过，不得再记为全红"；同时写明本轮 R8 修复后未经编译器确认，只记源码存在，附算法模拟为**非编译**证据。
- 「外部调用锁外」行更新为 R8-B 的三路归还；「矛盾/协议分歧呈现」行更正为**主控已通过**。
- 类型化答案、概率分布/校准、真实提供商与产品接入等债务继续逐条保留；不以聚焦修复代签整个 WP/CLOSE。

---

## 4. 证据与运行状况（不可越级）

| 项 | 状态 |
|---|---|
| 证据目录 | `ci-logs/WO-20261018-HB-JUDGE-001/r8-jia-20261020/` |
| 编译 | **未取得**。`dcc64.exe -B -U<Core> -U<probeDir> -E. HB.JudgeProbe.dpr` 被沙箱拒绝：`spawnSync EPERM`；`pwsh` 包装退出码 `3221225794`（0xC0000142），日志未生成 |
| 运行 | **未取得**。无 probe-output 落盘，无 TOTAL/FAIL、无退出码 |
| 非编译证据 | `scanner-sim.js` + `scanner-sim-out.log`（TOTAL=4 FAIL=0），仅证明扫描算法修正方向 |
| 变异实验 | **未做**。三种回退（Cancel 锁内 / RegisterProvider 释放锁内 / 删除选项指纹）须在可运行终态上于**完整入口**复核 |
| 全量 DUnitX | **未跑** |

**静态自检**（不替代编译）：八份文件 BOM=1、CRLF、无孤立 LF、以 `end.` 收尾；`LReaderHandle` 已全部替换为 `LOwner` 且无残留引用；`TProbeResourceOwner` 已在 `HB.JudgeProbe.Types.pas` 声明与实现，Rework 的 uses 已含该单元。

---

## 5. 源码身份（SHA-256）

| 文件 | SHA-256 | 字节 | BOM 数 | 行数 |
|---|---|---|---|---|
| `Core/DeepBase.Judge.Types.pas` | `35afcb819d7bf354c419a507475814153ef2cf64b5272d6a5c9e9b553ac8d406` | 13302 | 1 | 323 |
| `Core/DeepBase.Judge.Provider.pas` | `9e84b847f9f76ced24ff3ecb1924c973db85621d840224bd2c5399475b2c14a1` | 8471 | 1 | 263 |
| `Core/DeepBase.Judge.Service.pas` | `6c2d154647a5661e1ce9124bbab02bc9f0d75a13d256f5ac8dc654362763213f` | 30009 | 1 | 796 |
| `Core/DeepBase.Judge.Orchestration.pas` | `c0ce5bb10f38afcea320690912035a71fba3f89b485991d2ece8a34af5b6d610` | 44722 | 1 | 1161 |
| `Tests/Probes/HB-JudgeProbe/HB.JudgeProbe.dpr` | `a8824ad86fa5136602a2511274fe602d9292871d2fb672ffc75f4b1ae5dbbb96` | 72142 | 1 | 1640 |
| `Tests/Probes/HB-JudgeProbe/HB.JudgeProbe.Types.pas` | `2b9c36538e6d782d86c7d79d2de106ba53200b5c90874102dc39d6ee7e2418fd` | 9436 | 1 | 292 |
| `Tests/Probes/HB-JudgeProbe/HB.JudgeProbe.Fixtures.pas` | `fdc376ab913b733b320aa6e815c1c9fda3edf48fb88d35a78e2ae393240db5b8` | 7021 | 1 | 166 |
| `Tests/Probes/HB-JudgeProbe/HB.JudgeProbe.Rework.pas` | `4d39c13f6f6fa0cfa508e168adda533d00ff0b2ceba65d277e52c08be6e7d999` | 42196 | 1 | 933 |

**均未提交、未推送。**

---

## 6. not_verified（不得据此宣称任何通过）

1. 编译未通过：本轮源码未经 `dcc64` 编译。R8-A 的调用顺序调整、R8-B 新增的 `TProbeResourceOwner` 与 E12/R3E 改造均**无编译器确认**；`FinishHandover` 中 `Free` 后访问成员之类的编译期问题无法在本地排除。
2. 运行未通过：完整入口未运行，**无法证明 138 项全绿**；新增两条扫描器反例、三路资源归还与超时 FAIL 的实际行为均未执行。
3. 非编译模拟只覆盖扫描器算法，**不覆盖** R8-B 的线程与资源生命周期。
4. 变异未做：R8-C 要求的三种回退「在完整入口各自精确新增对应失败、其余保持通过」未复核。
5. 全量 DUnitX 未跑；§15.4 口径不变：此前 300 秒超时与 40 红/flaky 未获重新签收；真实提供商/校准、产品 UI 与领域接入、真实数据与任务收益仍未验。
6. 本节不开 CLOSE。

---

## 7. 交主控复跑

1. **强制重编译完整入口**：`dcc64.exe -B -U"<repo>\Core" -U"<repo>\Tests\Probes\HB-JudgeProbe" -E. HB.JudgeProbe.dpr`，确认 BUILD EXIT=0，保存首错与 DCU/EXE 身份。
2. **完整套件运行**：期望 V-1.3 转绿、总数 138（+2 新反例；若 `TestRegressions` 的 C04 新正对照另计则相应增加），记录 TOTAL/FAIL 与退出码。
3. **R8-B 复核**：用主控已有的调度闸门探针复跑正常完成、迟到/超时后完成、reader 创建前异常三路，确认三项资源析构计数在迟到完成后**不再为 0**，且超时输出显式 FAIL、`timed_out=false`。
4. **三种回退**（Cancel 锁内 / RegisterProvider 释放锁内 / 删除选项指纹）：确认各自**只**新增对应失败（R3E / E12 / J03），另一条锁反例与 J03b 保持通过。

---

*本报告只登记源码修复、回归反例设计与未取证事项。修复未经编译与运行验证，不构成任何通过结论。*
