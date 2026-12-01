# WO-20261018-HB-JUDGE-001 · WP0/WP1 R7 返修请求审核报告（开发甲）

| 字段 | 内容 |
|---|---|
| 工单 | [WO-20261018-HB-JUDGE-001](docs/ui/work-orders/WO-20261018-HB-JUDGE-001-通用语义交互与判读适配优化总工单.md) §14「R6 独立复核与补做 R7」 |
| 认领 | 开发甲 |
| 实施目录 | `D:\_Progs\02Business\DeepBase` |
| HEAD | `2879bc5b3a0e65c64c8dacfc53feb2b0c0c11cab` |
| 日期 | 2026-10-20 |
| 状态 | **REQUEST_REVIEW：R7-A/R7-B 源码修复已落盘；本轮修复后的编译与运行证据未取得（沙箱禁止进程创建），须主控复核后方可判 PASS** |

> **本轮基线（主控 §14.1 独立实测，不重复自报）**：完整原入口 **BUILD EXIT=0、TOTAL=133、FAIL=4、RUN EXIT=4、timed_out=false**。R6 的 E2034/F2063 构建阻断已消除。四个红项分别为 V-1.1、C04、C07-a、C07-b。另有一项真实缺陷：E12/R3E 超时清理在超时分支仍无条件释放事件与服务。

---

## 1. R7-A · 原套件按冻结契约修正四红

### 1.1 V-1.1 · 扫描器把 uses 段内的合法注释当成单元名

**实测**：`violations: //,R4-A:,the,public,IDbJudgeDomainGate.AuthorizeAdoption,...` —— 整段注释被逐词判为未知单元。

**根因**：`UsesClauseViolations` 逐行抓 `uses` 子句后交给 `CheckUsesUnits`，后者只做**逗号/分号/空格切分**，从不剥离注释。R4-A 在 `Orchestration.pas:23–35` 的 interface uses 里加了一段解释性 `//` 注释，于是注释每个词都成了"单元"。

**修复**：
- `CheckUsesUnits` 在切分前先 `StripDelphiComments(AClause)`；
- 再把 `#13#10`/`#10`/`#13`/`#9` 统一折成空格（多行子句本就用换行拼接，注释行剥离后会留下换行）；
- **没有删源码注释**：注释保留，扫描器学会忽略它。

**新增标定（三正一反，证明不是靠扫描器失明变绿）**：

| 用例 | 期望 |
|---|---|
| uses 段含 `//`、`{}`、`(* *)` 三种合法注释 | 接受 |
| 注释旁边放了真实禁用单元 `Vcl.Controls` | **仍然拒绝** |
| 禁用单元只出现在注释文字里 | 接受（不是依赖） |

### 1.2 C04 · 断言绑死了旧原因字符串

**实测**：`sawOld=False reason=submit-superseded`。

**根因**：C04 要求 `Pos('generation-superseded', LSawWhy) > 0`。R4-B 引入的**每次提交序号**检查排在代次检查之前，所以重试在途时返回的是更严格的 `submit-superseded`。过期答案**确实被拒绝了**（`sawOld=False`），只是原因字符串变了。

**修复**（不放宽为"任意失败"）：
- 断言仍要求"未被采用"**且**原因必须是**已声明的失效原因之一**：`submit-superseded` 或 `generation-superseded`（两者都是 `Service.pas` 拒绝集合里的公开原因）；
- 新增 C04 正面对照：重试落定后，**最新提交重新可被采用**（`LatestFresh` 为真且 `Stale=False`）。没有这条，C04 会靠"一律拒绝"假绿；
- 未删除 R4-B 的提交身份检查。

### 1.3 C07-a / C07-b · 未传比较器却断言内容矛盾

**实测**：`content=0 divergence=1`、`paths=contradiction`。

**根因**：C07 直接把两个不同 JSON 载荷当作内容矛盾，但 R3-B 已冻结"**无比较器 ⇒ 未知**"的边界，Core 不再猜 JSON。

**修复**（三类主张分开断言，不恢复 Core 猜 JSON）：

| 断言 | 语义 |
|---|---|
| C07-a（无比较器） | 同标签不同载荷 ⇒ `ContentContradictionCount = 0` **且** `UnknownComparisonCount > 0`（保持未知并留证据） |
| C07-a（有比较器） | 注入显式比较契约后，同一集合 ⇒ `ContentContradictionCount = 1` **且** `PrimitiveTagDivergenceCount = 1`（内容矛盾与标签分歧是两种主张，不合并） |
| C07-b | 两条人工路径各自带**非空** `EvidenceRefs` |

比较器以局部变量 `LAnyDifference: TDbJudgePayloadComparer` 绑定后传入，不在调用点内联匿名函数。

---

## 2. R7-B · 超时资源生命周期闭合

**主控反证**：`Rework.pas:317–325`、`601–611` 把 `thread.WaitFor/Free` 放在事件成功分支，**事件与服务却在分支外无条件释放**；注入调度闸门后观察器两次记录 `RESOURCE_FREED_WHILE_READER_RUNNING`。

**根因**：R6-A 只把**线程句柄**的释放放进了成功分支，`LStarted/LFinished/LSvc`（E12）与 `LCancelEntered/LCancelDone/LSvc1`（R3E）仍然无条件 Free —— 与"未完成时保持资源存活"的注释相反。

**修复（R7-B 完整生命周期）**：
- **所有权规则**：完成事件说 reader 结束之前，测试拥有全部对象；事件成功后才在**同一分支内**依次释放 线程 → 事件 → 服务；
- **超时路径**：不释放任何 reader 仍可触及的对象（有意留给进程退出），并且**显式输出一条 FAIL**：`reader did not finish within the bounded wait`，detail 说明 `timed out after 5000 ms; helper resources intentionally not freed`；
- **异常路径**：`finally` 结构本身保证任何异常都走同一收尾；
- 有界性保留：先 `完成事件.WaitFor(5000)`，确认后才 `TThread.WaitFor`（无参，Delphi 37.0 无超时重载）；
- 不靠吞异常、不改注释了事、不依赖进程退出掩盖遗留 —— 超时是**可见失败**。

E12 与 R3E 采用同一规则。

---

## 3. R7-C · 一次性完整交付与三态回写

- **brief §4.1 已按本轮身份回写**：明确写入"主控 §14.1 实测 BUILD EXIT=0、TOTAL=133、FAIL=4、RUN EXIT=4、timed_out=false；R6 的 E2034/F2063 已消除，不得再登记为未构建"，同时写明"本轮 R7 修复后尚未再经编译器确认，只记到源码存在，**不得写成已编译或全绿**"。
- 「外部调用锁外」与「矛盾/协议分歧呈现」两行同步为最新事实（前者注明 R7-B 改动待重跑；后者注明 C07-a/b 在 R6 版为红、修复后待重跑）。
- 类型化答案、概率分布/校准、真实提供商与产品接入继续列债务；不以本轮修复代签整个 WP 或 CLOSE。

---

## 4. 证据与运行状况（不可越级）

| 项 | 状态 |
|---|---|
| 证据目录 | `ci-logs/WO-20261018-HB-JUDGE-001/r7-jia-20261020/`（`source-identity-r7.md`） |
| 编译 | **未取得**。`dcc64.exe -B -U<Core> -U<probeDir> -E. HB.JudgeProbe.dpr` 在本会话沙箱下被拒：`spawnSync EPERM`；`pwsh` 包装退出码 `3221225794`（0xC0000142），日志未生成 |
| 运行 | **未取得**。无 probe-output 落盘，无 TOTAL/FAIL、无退出码 |
| 变异实验 | **未做**。三种回退（Cancel 锁内 / RegisterProvider 释放锁内 / 删除选项指纹）须在可运行终态上于**完整入口**复核 |
| 全量 DUnitX | **未跑** |

**已做的静态自检**（不替代编译）：八份文件 BOM=1、CRLF、无孤立 LF、均以 `end.` 收尾；C07 的比较器已由局部变量绑定（不在调用点内联匿名函数）；`AChecker.Check` 参数中无赋值表达式。

---

## 5. 源码身份（SHA-256）

| 文件 | SHA-256 | 字节 | BOM 数 | 行数 |
|---|---|---|---|---|
| `Core/DeepBase.Judge.Types.pas` | `35afcb819d7bf354c419a507475814153ef2cf64b5272d6a5c9e9b553ac8d406` | 13302 | 1 | 323 |
| `Core/DeepBase.Judge.Provider.pas` | `9e84b847f9f76ced24ff3ecb1924c973db85621d840224bd2c5399475b2c14a1` | 8471 | 1 | 263 |
| `Core/DeepBase.Judge.Service.pas` | `6c2d154647a5661e1ce9124bbab02bc9f0d75a13d256f5ac8dc654362763213f` | 30009 | 1 | 796 |
| `Core/DeepBase.Judge.Orchestration.pas` | `c0ce5bb10f38afcea320690912035a71fba3f89b485991d2ece8a34af5b6d610` | 44722 | 1 | 1161 |
| `Tests/Probes/HB-JudgeProbe/HB.JudgeProbe.dpr` | `7b44f712ceb86b09e0fffd377a1d63c3b7555b82f51a9e520e9edcf1a6467754` | 69889 | 1 | 1602 |
| `Tests/Probes/HB-JudgeProbe/HB.JudgeProbe.Types.pas` | `d27457e114ada9bc5d88c1efb19c6c33bb58e0c757680f16389e6529ee86b7f7` | 3947 | 1 | 131 |
| `Tests/Probes/HB-JudgeProbe/HB.JudgeProbe.Fixtures.pas` | `fdc376ab913b733b320aa6e815c1c9fda3edf48fb88d35a78e2ae393240db5b8` | 7021 | 1 | 166 |
| `Tests/Probes/HB-JudgeProbe/HB.JudgeProbe.Rework.pas` | `0b3ef33a844e59dce8b3c7b7d3343f53969c79427d3be990aa1fdef923be68b9` | 41427 | 1 | 918 |

**均未提交、未推送。**

---

## 6. not_verified（不得据此宣称任何通过）

1. 编译未通过：本轮源码未经 `dcc64` 编译。R7 的三个单测点修改（扫描器注释剥离、C04 原因集合、C07 比较器注入）与 R7-B 生命周期重构均无编译器确认。
2. 运行未通过：完整入口未运行，**无法确认四红已转绿**，也无法确认新加的三条扫描器标定、C04 正面对照、C07 三类断言、以及超时 FAIL 输出是否按预期工作。
3. 变异未做：R7-C 要求的三种回退「在完整入口各自精确新增失败、其余保持通过」未复核。
4. 全量 DUnitX 未跑；主控 §14.3 口径不变：此前 300 秒超时与 40 红/flaky 未获重新签收；真实提供商/校准、产品 UI 与领域接入、真实数据与任务收益仍未验。
5. 本节不开 CLOSE。

---

## 7. 交主控复跑

1. **强制重编译完整入口**：`dcc64.exe -B -U"<repo>\Core" -U"<repo>\Tests\Probes\HB-JudgeProbe" -E. HB.JudgeProbe.dpr`，确认 BUILD EXIT=0 并保存首错与 DCU/EXE 身份。
2. **完整套件运行**：期望原四红（V-1.1 / C04 / C07-a / C07-b）转绿；重点核对新增的三条 V-1.3 扫描器标定、C04 正面对照、C07 三类断言。
3. **R7-B 复核**：用主控已有的调度闸门探针复跑，确认不再出现 `RESOURCE_FREED_WHILE_READER_RUNNING`，且超时时输出 `reader did not finish within the bounded wait` 并以非 0 退出、`timed_out=false`。
4. **三种回退**（Cancel 锁内 / RegisterProvider 释放锁内 / 删除选项指纹）：确认各自**只**新增对应失败（R3E / E12 / J03），另一条锁反例与 J03b 保持通过。

---

*本报告只登记源码修复、回归反例设计与未取证事项。修复未经编译与运行验证，不构成任何通过结论。*
