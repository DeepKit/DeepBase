# WO-20261004-MC-甲-CLASSG 84 处「空壳 Assert.Pass 断言」补真断言（主控派单 · P1）

**单号**：`WO-20261004-MC-甲-CLASSG`
**派单**：主控（2026-10-04，`WO-20261003-MC-甲-FAILCLOSED` 判据 7 验收观察项转正）
**优先级**：**P1** —— 它比形态 A/B 更难发现，且已有 **10 件被指名为真缺陷**
**前置**：`CodeReview/20261003-AUDIT-甲-FAILCLOSED-证据/判据7-清查结论与第三形态.md` §三、`判据7-类G-空壳断言全仓清点.tsv`（96 行机读清单）

---

## 〇、纪律与口径

1. 一笔 H15 原子提交（或按两个形态分两笔），message 带单号，显式 pathspec，选项在 `--` 前，**禁 push**。
2. 台账状态槽改写权归主控，本单只写回执。
3. **本单只改测试夹具，不改产品代码**。产品侧问题归各自工单；若判据要求改产品，先指名文件并停下报主控。
4. **禁止用「把用例名改得不那么像在验证」来省事**。改名只有在确实只能做冒烟时才允许，且必须在回执里逐件说明为什么不能补真断言。
5. 零信任：开发须自行复算计数，**与主控清单不一致就报差异**，不得照抄。

---

## 一、问题：跑到、没崩、什么都没验

**判据**：某 `[Test]` 方法的**实现体**内出现 `Assert.Pass`，且**不含任何其它** `Assert.*` 调用。

基线 `d86ead8`，命中 **84 个 `[Test]`，分布 37 个文件**。

它与 `WO-20261003-MC-甲-FAILCLOSED` 已处置的两种形态都不同：

| 形态 | 发生什么 | 读数表现 | 本单状态 |
|---|---|---|---|
| A / A' | 源文件找不到 | `Assert.Pass` 静默算过 | ✅ 已改 fail-closed |
| B | 单例未初始化 | `Assert.Pass` 静默算过 | ✅ 已改 SetUp 显式前提 |
| **G** | **真的跑了，但唯一的「断言」是一句成功陈述** | **与真验证过的用例完全不可区分** | **← 本单** |

⇒ **类 G 的危害等级不低于形态 A**：形态 A 至少在消息里写了「跳过」，类 G 连这个都没有。

**样例（主控已亲读坐实，`Tests/Regression/Test.Regression.BUG009_LoggingRace.pas`）**：
`Test_ConcurrentLogging_NoCorruption` 起 5 个线程各写 100 行日志、等全部结束，然后唯一断言是

```pascal
    // 如果没有异常，测试通过
    Assert.Pass('并发日志写入完成，无数据损坏');   // ← 从未读回日志文件做任何校验
```

用例名声称「无数据损坏」，**全程没有读回日志文件校验任何一个字节**。该例还带 `[RepeatTest(5)]`
⇒ 向套件贡献 **5 条与真验证不可区分的绿**。

---

## 二、主控已核实的事实（待本单复算）

| # | 事实 | 取证 |
|---|---|---|
| F1 | 84 个 `[Test]` / 37 文件的命中清单 | `判据7-类G-空壳断言全仓清点.tsv`（机读） |
| F2 | **10 件被指名为真缺陷**（用例名声称验证某属性，body 零对应检查） | 同上 §分流表 |
| F3 | 其余 74 件为冒烟型（名称即 Smoke / NotCrashes / Install 等），需逐件裁定 | 同上 |
| F4 | 配套信号：`LogTestEnd` 全仓 88 处调用，**86 处把成功标记硬编码为 `True`**（21 文件）⇒ 诊断日志恒报成功，与类 G 是同一缺陷的另一层表现 | FAILCLOSED 判据 7 |
| F5 | `Test_UnauthorizedType_IsRejected`（真身 `Test.Regression.BUG059_JsonDeserializationType.pas:113`）是类 G 成员，其 `Assert.Pass` 曾被 ORPHANRED R3 当作「其他防线挡住了该攻击」的证据 | 主控已亲读源码订正，ORPHANRED R3 证据前提已撤回 |
| F6 | form A/B 已由 FAILCLOSED 处置完毕，本单**不重复处置**，但**改完后不得回退它们的 fail-closed 语义** | `d9fe669` / `7da20ad` |

**10 件真缺陷清单**（F2）：
`Test_ConcurrentLogging_NoCorruption`(BUG009)、`Test_UnauthorizedType_IsRejected`(BUG059)、
`Test_DeepNesting_IsRejected`(BUG060)、`Test_MaliciousEventType_IsRejected`(BUG073)、
`Test_WeChat39x_FingerprintPrefixValid`(BUG332)、`TestNavigateToInvalidURLHandling`、
`TestIsVisibleWithRectValidation`、`LoadGates_ValidatesActionKeysExistInActionGrid`、
`Test_Validate_PassesWithValidData`、`Test_Release_MultipleCallsSafe`

---

## 三、判据（主控验收用）

| # | 判据 | 达成标准 |
|---|---|---|
| 1 | 84 件逐件处置 | 每件给出处置方式（补真断言 / 改名并说明为何不能补 / 标 `Assert.Ignore` 且证明 `Tests Ignored` 计数上升）+ 文件行号。**零「待定」** |
| 2 | 10 件真缺陷优先且必须补真断言 | 这 10 件**不许改名省事**。每件要写清「现在补什么检查」。例：BUG009 那条必须**读回日志文件**并校验行数/内容完整性；BUG059/060/073 三条必须**真的构造一次非法输入并真的走一次产品路径** |
| 3 | 补完后必须证明「检查有牙齿」 | 对每件新补的断言，做一次**变异测试**：故意让产品侧该防的那一步失效（或注入被拒输入），证明用例**由绿转红**。只证明「改完还是绿」不算完成 |
| 4 | `LogTestEnd(..., True)` 硬编码处置 | 86 处改为**由实际执行结果推导**，不得继续硬编码 `True`。若个别处确实只能恒真，逐处说明理由 |
| 5 | ORPHANRED R3 连带复核 | BUG059/060/073 三件的真断言补完后，把新读数回报主控，**R1/R4/R7 的产品侧结论要据此重判**，不得沿用撤回前的推论 |
| 6 | 类 G 计数闭环 | 改完后 `判据7-类G-空壳断言全仓清点.tsv` 同口径重跑，**计数降到 0**（或剩余件全是有理由的 `Ignore`，且 `Tests Ignored` 计数相应上升） |
| 7 | 主套件不退步 | 全量 `Found/Passed/Failed/Errored` 与改前一致或更好；`Found` 不得减少 |
| 8 | 四门 + 纪律 | eol/encoding/mojibake/evidence-encoding 全 EXIT=0；一笔 H15；禁 push；台账状态槽不改 |

---

## 四、授权面与禁动区

**授权**：`Tests/**`（含 `Tests/DeepBaseTests.dpr` 若需注册改动）、`CodeReview/20261004-AUDIT-甲-CLASSG-证据/**`。

**禁动**：`Core/**`、`contracts/**`、`Features/**`、`09_工程脚本/**`、`Scripts/**`、`noise-baseline.json`、`Governance/**`、`VCL/**`、`FMX/**`。

**明令禁止**：
- 把 `Assert.Pass` 换成 `Assert.Ignore` 就宣称完成（判据 6 要求 `Tests Ignored` 上升可证）
- 删用例
- 用「改名让它听起来不像在验证」来消掉 10 件真缺陷
- 提高阈值、加 `Retry`、加 `Sleep` 让偶发断言变稳定
- 顺手改产品代码「让测试过」——发现产品真缺陷就**指名文件行号并停下报主控**

---

## 五、不在本单

1. `WO-20261003-MC-甲-FAILCLOSED` 判据 5（全量 A/B）与判据 6（阴性对照两臂）未结项 —— 归该单本身，由甲继续收口。**本单判据 7 的全量跑可与它合并做，但两单结论不得互相替代。**
2. `WO-20261003-MC-甲-ORPHANRED` R6 的 `Security` 模块未挂载红（`BUG058.Test_SecurityModule_ShouldWorkAsReplacement`）—— 归 ORPHANRED，本单不得顺手修。
3. `Test.Regression.BUG034_HardcodedKeys.pas:12,97` 的 `GetAffectedFile` 仍返回那个 **git 全史从未存在**的 `Features/` 下 Protection 路径（真身在 `Core/DeepBase.Protection.pas`，FAILCLOSED 已订正其断言用路径，但这两个描述性字段没跟着改）—— 归 FAILCLOSED 收口时一并订正。
4. 类 C（39 处 / 6 文件，其中 3 个 browser 文件占 36 处）与类 D（12 处 / 8 文件）—— FAILCLOSED 已落盘待派，主控另立单。
