# WO-20261004-MC-甲-ZEROASSERT 「零断言」用例处理：102 个 / 50 文件（主控派单 · P1）

**单号**：`WO-20261004-MC-甲-ZEROASSERT`
**派单**：主控（2026-10-04，由 `WO-20261004-MC-甲-CLASSG` 零信任验收结论 §九 派生）
**优先级**：**P1** —— 这是比类 G 更大的盲区，且**上一单的处置方式本身在扩大它**
**前置**：`CodeReview/20261004-AUDIT-主控-甲-CLASSG-验收结论.md` §九；机读清单 `CodeReview/20261004-AUDIT-甲-CLASSG-证据/判据9-零断言用例全仓清单.tsv`

---

## 〇、纪律

1. 可分批多笔 H15 提交，每笔 message 带单号，显式 pathspec，选项在 `--` 前，**禁 push**。
2. 台账状态槽改写权归主控，本单只写回执。
3. **本单只改测试夹具，不改产品代码**。产品侧问题指名文件并停下报主控。
4. **禁止用改名省事**。改名只有在确实只能做冒烟时才允许，且必须逐件说明。
5. 零信任：开工前自行复扫，与主控清单不一致就报差异。

---

## 一、问题定义与规模

**判据**：某 `[Test]` 方法的**实现体**内，一个 `Assert.*` 调用都没有——**连 `Assert.Pass` 都没有**。

| 口径（命名符合 `/^(Test|Property|Check|Verify|Ensure|Should)/i`） | 基线 `ad4ded9` | HEAD | 变化 |
|---|---|---|---|
| 类 G（唯一断言 = `Assert.Pass`） | 78 | 2 | −76 |
| 零 `Assert.*` 调用 | 48 | **102** | **+54** |
| **什么都不验的合计** | **126** | **104** | **−22** |

**为什么上一单之后反而变多**：`WO-20261004-MC-甲-CLASSG` 用「删除冗余 `Assert.Pass`」处置了 71 处类 G。删除后这些方法体从「有一条无意义断言」变成「一条断言都没有」。两者读数同样全绿，**后者连「作者曾在此处留过标记」这个信号都没了**。

⇒ **单看类 G 数字会严重高估上一单的成效**：类 G 减了 97%，而「什么都不验」的总量只净减 22/126（−17%）。

**关键性质**：零断言用例**不在**原类 G 口径内（`Assert.Pass` 写在 `//` 注释里的用例会被词法扫描器整类漏掉，`BUG013\|Test_RSASign_HasCorrectLength` 就是这样一件，已由 CLASSG-R 接手），所以它是**继承性盲区**，本单第一次正式清点。

---

## 二、清单与分布

机读清单：`CodeReview/20261004-AUDIT-甲-CLASSG-证据/判据9-零断言用例全仓清单.tsv`
（列为 `文件 / 用例 / 行号 / 类`，共 **102 行数据 / 50 文件**）

按文件条数前 12：

| 条数 | 文件 |
|---|---|
| 7 | `Tests/Integration/Test.Integration.Core.pas` |
| 6 | `Tests/Test.DeepBase.KeyManager.pas` |
| 5 | `Tests/Test.DeepBase.Browser.Session.pas` |
| 5 | `Tests/Test.DeepBase.CLI.SSH.pas` |
| 4 | `Tests/GUI/Test.GUI.VCL.pas` |
| 4 | `Tests/Test.DeepBase.Desktop.Screen.Click.RegionLocator.pas` |
| 3 | `Tests/GUI/Test.GUI.Core.pas` |
| 3 | `Tests/Regression/Test.Regression.BUG013_RSASignature.pas` |
| 3 | `Tests/Test.DeepBase.IntentClarification.Round2.PBT.pas` |
| 3 | `Tests/Test.DeepBase.SingleInstance.pas` |
| 3 | `Tests/Test.DeepBase.SplashScreen.pas` |
| 3 | `Tests/Test.DeepBase.TrayIcon.pas` |

（完整分布见清单；其余 38 个文件各 1–2 条。）

另有一个未过滤的全量口径：HEAD 全部方法体内零 `Assert.*` 的有 **183 个 / 102 文件**（含非测试命名，如 `GetBugNumber` / `NewTestDir` / `InitializeTestData` 等辅助方法）。本单只处理**命名符合测试约定**的 102 个；辅助方法不在范围内。

---

## 三、处置要求

对 102 件逐件给出**下列四种处置之一**，并写入回执台账（列：文件 / 用例 / 行号 / 处置 / 理由）：

1. **补真断言**（首选）。能观测什么就断言什么，必须带正对照（否则「一律拒绝/一律 False」也能让断言绿）。
2. **转 `Assert.Ignore('...')`**。适用于确实只能做冒烟、或依赖本机不可用环境（真实浏览器 / 真实硬件 / 平台门）。转 Ignore 的价值：让「没跑」计入 `Tests Ignored`，不再伪装成通过。
3. **删用例**。仅当该用例验证的目标已被其它用例完全覆盖，且必须在回执指名覆盖它的那一个。
4. **保留但登记为已知不可测**。必须写明为什么以上三条都不通，且最多占总数的 10%。

**硬禁止**：
- 禁止把用例名改成不像在验证什么来省事。
- 禁止用空 `Assert.Pass` / 空 `Assert.IsTrue(True)` 冒充处置。
- 禁止为了让读数变绿而 `Assert.Ignore` 一个本来能补真断言的用例——**转 Ignore 必须是「确实测不了」，不是「懒得测」**。

---

## 四、特别提醒：`Assert.Ignore` 只有在用例真的会跑时才有意义

上一单把 10 处类 G 转成了 `Assert.Ignore`，但 `Tests Ignored` 两次全量跑都是 **4**，一条都没涨。原因已查明：**HEAD 全部 15 处 `Assert.Ignore` 一处都不在主套件里执行**——

- 14 处在 3 个**未注册进** `Tests/DeepBaseTests.dpr` 的 Browser 单元（`CDPSession.Impl` / `Session.Impl` / `WebElement.Impl`）；
- 第 15 处在 `Tests/Test.DeepBase.FMX.UpdateDialog.pas`，被 `{$IF DEFINED(IOS) OR DEFINED(ANDROID)}` 平台门挡掉。

⇒ 本单处置前，**先确认该用例所属 fixture 已注册进 dpr**。若未注册，转 `Ignore` 是无效处置——那种情况应先报主控走 ORPHANREG 一线的注册问题，或改判为删用例。

---

## 五、验收判据

| 判据 | 达标条件 |
|---|---|
| Z1 逐件有处置 | 102 件零待定，台账列出文件/用例/行号/处置/理由 |
| Z2 全仓复扫 | 主控复扫 HEAD，命名符合测试约定的零断言用例数**低于 102**，且回执逐件对账差值 |
| Z3 变异测试 | 新补的真断言抽样 ≥ 10 件做变异测试（改期望值/改调用），证明由绿转红，跑录随附 |
| Z4 「保留但登记」上限 | 不超过 10 件 |
| Z5 `Tests Ignored` 可解释 | 若全量 `Tests Ignored` 上升，须能逐条指出是哪些用例；若未上升，须说明转 Ignore 的用例为何未执行 |
| Z6 纪律 | 每笔 H15、四门 EXIT=0、零产品代码、未 push |

---

## 六、不在本单

- 2 处漏改类 G + `BUG013` 死用例 + `TestNavigateToInvalidURLHandling` ⇒ 归 `WO-20261004-MC-甲-CLASSG-R`。
- 3 个 Browser 单元未注册进 dpr ⇒ 归 ORPHANREG 一线。
- `Assert.WillRaise(<匿名方法>)` 泄漏 `$ActRec` ⇒ 已在 CLASSG-R §五.1 登记。
- 非测试命名的 81 个零断言辅助方法。
- 任何 `Core/**` / `Features/**` 产品代码改动。
