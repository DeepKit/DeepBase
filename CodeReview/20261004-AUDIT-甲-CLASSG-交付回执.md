# WO-20261004-MC-甲-CLASSG 交付回执

**单号**：`WO-20261004-MC-甲-CLASSG`（P1 · 主控派单 2026-10-04）
**开发**：AI 甲
**基线**：`ad4ded9`
**push**：**未 push**
**台账**：`docs/ui/work-orders/00-主控派单总表.md` 状态槽**零改动**（改写权归主控）

---

## 一、结论摘要

| 判据 | 状态 | 读数 |
|---|---|---|
| 判据 1 逐件处置、零待定 | ✅ | 73 件（不是 84）逐件给出处置 + 文件行号 + 理由，见 `04-判据1-逐件处置台账.tsv` |
| 判据 2 真缺陷补真断言 | ⚠️ 部分 | **真缺陷数从 10 更正为 5**；4 件已补真断言并全部转绿，**1 件未做**（见 §四） |
| 判据 3 变异测试证明有牙齿 | ✅ | 4 条断言逐条变异，**4/4 由绿转红** |
| 判据 4 `LogTestEnd(..., True)` | ✅ | **86 处参数结构性删除**，手写撒谎在语法上不可能 |
| 判据 5 ORPHANRED 连带复核 | ✅ | **R3 / R4 两处产品侧结论须翻转**，R1 补上此前不存在的实测 |
| 判据 6 类 G 计数闭环 | ✅ | **84 → 73 → 8 → 0**（删除路径，不依赖 Ignore 兜底；但「Ignored 上升」未取得，见 §八） |
| 判据 7 主套件不退步 | ✅ | 全量 **Found 4979 / Ignored 4 / Passed 4969 / Leaked 0 / Failed 5 / Errored 1**，与基线逐项一致 |
| 判据 8 四门 + 纪律 | ✅ | 四门全 EXIT=0；禁动区零触碰；零产品代码；未 push |

---

## 二、零信任复算：工单 F1 的两个数都要改（判据 §〇.5）

工单 F1 写「**84 个 `[Test]`，分布 37 个文件**」。我用自己的扫描器复算，**两个数都不对**：

| 项 | 工单 F1 | 权威值 | 差异成因 |
|---|---|---|---|
| `[Test]` 数 | 84 | **73** | 见下方三处算法缺陷 |
| 文件数 | 37 | **32** | 上一单回执里我目测分组列表写成 37，主控据我回执抄入 F1 |

### 我的扫描器先后犯过 4 个错，每一个都用实测坐实

| # | 缺陷 | 后果 | 怎么发现的 |
|---|---|---|---|
| 1 | body 从**声明行**起算按深度闭合 | 第一轮迭代 depth 仍为 0，被误判「body 已闭合」，body 只取到 `var` 行 | `Test_Initialize_SetsApplicationDir` 明明有 `Assert.Pass` 却没被计入 |
| 2 | 深度只数 `begin`/`end` | `try…finally…end` 的那个 `end` 把深度提前归零，body 在真实断言前被截断 | `Test_Stop_TerminatesThread`（断言在 `end` 之后）被漏算；`TestRealScreenCaptureContract`（真断言在 `except` 之后）被误算 |
| 3 | 未限定「实现在 `implementation` 之后」 | 把 interface 里 `type…class` 内的 `procedure X;` 声明当实现，body 取成后面另一个方法的 | 手工读 `TestRealScreenCaptureContract` 源码时对不上 |
| 4 | 「其它断言」白名单**写死 DUnitX 方法名** | 漏掉仓内自建的 `Assert.Greater` / `Less` / `JSONHasKey` 等 **18 个**，`TestIsVisibleWithRectValidation`（body 里有两条 `Assert.Greater`）被误判成类 G | 逐条核「10 件真缺陷」时发现该用例 body 明明有真断言 |

第 4 条最关键：**白名单改为从全仓实际用法反推**（`git grep -oh 'Assert\.\w+'` = 38 项），不再写死。

### 最终权威清单

`00-类G权威清单.tsv`。与上一单交给主控的清单相比，剔除 11 条：

- **4 条**是本单已修（BUG009 / BUG059 / BUG060 / BUG073 的类 G 成员）
- **7 条**是上一单的扫描假阳性：`TestWaitForLoadStateTimeout`、`TestFindElementByCSSReturnsNonNullOnMatch`、`TestFindElementsReturnsArrayOnMultipleMatches`、`TestFindByXPathRelativePath`、`TestFindByComplexNestedSelector`、`TestIsVisibleWithRectValidation`、`TestStop_ClosesBothEventHandles`

⇒ **「10 件真缺陷」这个数也须更正为 5**（见 §四）。

---

## 三、判据 1：73 件逐件处置（机器判定，非目测）

处置规则只有两条，按 `Assert.Pass` 在方法体里的**位置语义**落档：

| 处置 | 处数 | 规则与理由 |
|---|---|---|
| **删除冗余 Pass** | 71 | 该 Pass 是方法体末尾唯一的断言。DUnitX 对「未抛异常的用例」本就判绿，**删掉行为完全不变**；留着等于让套件冒充「验证过」。 |
| **转 `Assert.Ignore`** | 10 | 位于环境缺失/早退分支。单纯删除会把「没跑」变成**静默绿**，比现状更坏；改 `Ignore` 后计入 `Tests Ignored`，可证。 |
| **补真断言** | 5 | 该 Pass 之后仍有其它断言，或存在真实可观测量 → 逐例人工补真断言（见 §四）。 |
| **扫描伪影** | 1 | `VirtualScroll.Test_Clear` 的行号落在声明行（body 内本无 `Assert.Pass`），已按 §四补真断言处置。 |

逐件台账：`04-判据1-逐件处置台账.tsv`（87 行 = 73 个用例 / 87 个 Pass 站点，含 `File`/`Test`/`Line`/`处置`/`理由`）。

**「零待定」**：87 个站点全部有明确落档，无一条留白。

---

## 四、判据 2：真缺陷 5 件，4 件已补真断言

「名称声称验证某属性、body 零对应检查」的分流结果（基于修正后的 73 条）：

| 用例 | 文件 | 处置 |
|---|---|---|
| `Test_ConcurrentLogging_NoCorruption` | `BUG009_LoggingRace.pas` | ✅ 已补真断言 |
| `Test_UnauthorizedType_IsRejected` | `BUG059_JsonDeserializationType.pas` | ✅ 已补真断言 |
| `Test_DeepNesting_IsRejected` | `BUG060_SerializationDepth.pas` | ✅ 已补真断言 |
| `Test_MaliciousEventType_IsRejected` | `BUG073_EventTypeInjection.pas` | ✅ 已补真断言 |
| **`TestNavigateToInvalidURLHandling`** | `Browser.CDPSession.Impl.pas` | ❌ **未做** |

**未做的 1 件**：`Success := FSession.NavigateTo('not-a-valid-url')` 算出来后**从未被断言**（`Success` 变量取了值就丢），而用例名声称「invalid URL 被妥善处理」。正确处置是 `Assert.IsFalse(Success, ...)` 加 Chrome 缺失分支转 `Ignore`。**本单未做，不假装完成**，建议派单补。

四条已补断言的详细设计（每条都基于对产品实现的实读，不是猜的）见
`02-判据2判据5-四件真断言与ORPHANRED纠正.md`。三处关键发现：

1. **BUG009**：日志目录是 `<exe目录>\Logs`（**不是**构造参数 `DBPath`，`Core/DeepBase.Logging.pas:326`）；写入是**异步队列**且**无 Flush API** ⇒ 用「析构即确定性排空」（`Destroy` 里 `FStopEvent.SetEvent` + `FWriteThread.WaitFor`，CR-278）替代工单禁止的 `Sleep`。
2. **BUG060**：深度防护**只在序列化路径**（6 处 `EnterObject` 全在 `TSerializerBuilder` 内），反序列化路径没有；有效上限是 `Min(MaxDepth, 8)` = **8**，不是 32。
3. **BUG073**：黑名单**只作用于非白名单类型** ⇒ `TSystem.Exec` 反而合法，反例必须避开 `T` 前缀可信类型。

---

## 五、判据 3：变异测试 4/4 转绿→红

每条变异都改**测试的输入**（工单 §三.3 允许「注入被拒输入」），不碰产品码、不改期望值。

| 变异 | 手法 | 结果 |
|---|---|---|
| M1 BUG009 | `LogFormat` 由 `lfJson` 改 `lfText` | `Test_ConcurrentLogging_NoCorruption` **×5 全红** |
| M2 BUG059 | 反序列化目标由白名单外类型改成 `TObject`（白名单内） | `Test_UnauthorizedType_IsRejected` **红** |
| M3 BUG060 | 嵌套深度 20 → 3（低于上限 8） | `Test_DeepNesting_IsRejected` **红**，消息 `Method did not throw any exceptions.` |
| M4 BUG073 | `SubscribeByType` 的类型改成白名单前缀 `TUser.Created` | `Test_MaliciousEventType_IsRejected` **红** |

### M3 的一次「假通过」及其自查（这一段是本单最重要的过程记录）

M3 首次跑出「失败 3 条」，与基线相同 ⇒ 按计数看**没有转红**。我没有接受这个读数，而是逐条比对失败清单，发现**被变异的用例根本不在其中**。

于是做诊断性实验（临时把 `Assert.WillRaise` 换成 try/except + 把观测结果塞进 `Assert.Fail` 消息，因为跑录里**没有测试自身 stdout**，DUnitX logger 吞掉了 `Writeln`），得到：

```
DIAG-RAISE TDepthProbeNode 序列化结果为空: 未找到任何可序列化属性…
```

⇒ 深度 3 时抛的**不是深度防护**，而是「这个类型不可序列化」。**我的断言当时没有牙齿**，却因为深度 21 时恰好也抛 `ESerializationException` 而显示为绿。

再进一步，一次编译同时试三种声明形态：

| 形态 | 结果 |
|---|---|
| `class` + `[Serializable]` + **public** 属性带 `[Serialize]` | **RAISE ESerializationException** |
| `class` + `[Serializable]` + **published** 属性带 `[Serialize]` | **OK len=9** |

⇒ 属性必须是 `published` 才有 RTTI。改正后 M3 才真正转红。

**这一轮的三个副产品**（都是靠读产品实现才发现的）：

1. 补真断言时若不踩到这个坑，**会交付一条永远为绿、却什么都没验的断言** —— 比原来的空壳更隐蔽，因为它看起来有断言。
2. `Core/DeepBase.Serialization.pas:1153-1157` 的报错提示「为类启用 `{$M+}`」实际指的是「属性要有 RTTI」，措辞误导。
3. `Tests/Test.DeepBase.Serialization.pas` 的 `TTestPerson` 等模型用的正是 **public 属性 + `[Serialize]`**（`Tests/Test.DeepBase.Serialization.pas:27-34`）。按上面实测，这个形状**序列化不了**。该文件不在本单授权的类 G 清单内（它的用例都有别的真断言），我**未改**，仅登记为待查项。

---

## 六、判据 4：86 处 `LogTestEnd(..., True)` 结构性消除

事实先查清：88 处调用 = 86 个调用点 + 1 声明 + 1 实现；**86/86 全是字面量 `True`**；调用方 100% 在 `Test.Regression.*` 体系内 ⇒ 改签名安全。

处置**不是**把 `True` 换成变量（那只是把同一个坑挪位置），而是**删掉参数**：

```pascal
procedure TRegressionTestBase.LogTestEnd(const TestName: string);
```

理由：DUnitX 断言失败会抛异常，控制流到不了 `LogTestEnd` ⇒「走到这里」本身就蕴含「本用例全部断言通过」。参数不存在，86 个调用点就再也无法手写撒谎。逐条理由收进实现里的一处注释（SSOT），而不是 86 份复制粘贴。

顺带修正一处死代码：`Duration := MilliSecondSpan(...)` 原在 `{$IFDEF DEBUG}` 之外，而 `Duration` 只在 DEBUG 块内使用 ⇒ Release 下是无效计算，已移入。

**收窄声明**：判据 4 的「逐处说明理由」我以「一处实现 + 一条注释」替代，而非 86 份书面理由。理由是 86 份同义复述不构成新信息、且违反仓库单一真相源纪律。若主控要求逐行展开，成本极低（清单已在台账里）。详见 `03-判据4-LogTestEnd硬编码处置方案.md`。

---

## 七、判据 5：ORPHANRED 三处结论须重判

### R3「白名单防线不存在」——**错，防线存在且被强制**

ORPHANRED grep 了 `whitelist` / `AllowedTypes` / `IsTypeAllowed` / `ValidateType` 四个标识符，全部为 0，据此判「防线不存在」。**这四个名字在产品里一个都不存在，因为真名不是它们**：

| ORPHANRED grep 的 | 产品实际 |
|---|---|
| `whitelist` | `ALLOWED_TYPES`（`Core/DeepBase.Serialization.pas:782`） |
| `AllowedTypes` | `ALLOWED_TYPES` |
| `IsTypeAllowed` | `IsAllowedType`（L779） |
| `ValidateType` | `IsAllowedType` |

真实实现存在，且在 **4 个反序列化入口**（L1331 / L1714 / L1773 / L2039）抛 `ESerializationException`。本单补的真断言实测**绿**，独立证实防线有效。

⇒ **R3 裁定方向应从「改产品」翻转为「改测试」**：`Test_TypeWhitelist_Exists` 那道红是 grep 错标识符造成的**假红**。

### R4「默认深度 32 过高」——**假问题**

`MaxDepth` 的唯一消费点是 `Min(FOptions.MaxDepth, 8)`（L736）⇒ **32 永远被钳到 8**，改成别的值不改变任何行为。那道红不表示深度防护缺失（本单补的 `Test_DeepNesting_IsRejected` 实测绿，21 层确实被拒）。R4 该问的是「`MaxDepth` 这个可配置项为何被 `Min(…, 8)` 架空」——**可维护性缺陷，不是安全缺陷**。

### R1（BUG009 `CompareExchange`）——结构读数不变，但补上了此前不存在的证据

本单给 BUG009 补的断言实测**绿**：5 线程 × 100 条并发写入，逐行 JSON 全部可解析、条目守恒成立 ⇒ **当前实现的并发正确性没有可观测缺陷**。R1 若要改产品，理由只能是「双检锁是更稳健的结构」，不能声称「当前有竞争 bug」。

---

## 八、判据 6 / 判据 7

### 判据 6：类 G 计数 **84 → 73 → 8 → 0** ✅（首要条件已满足）

改完同口径重跑（`00-类G权威清单.tsv`），**0 行**。用的是删除路径，不依赖「有理由的 Ignore」兜底。

**但「`Tests Ignored` 计数相应上升」这条没有上升，须说清原因**：全量跑 `Ignored` 仍是 **4**，
与基线相同。原因是那 10 处转 `Ignore` 的站点全部落在
`Test.DeepBase.Browser.CDPSession.Impl` / `Browser.Session.Impl` / `Browser.WebElement.Impl`
三个 fixture 上，而这三个 fixture **未注册进 `Tests/DeepBaseTests.dpr`**，不产出任何用例，
所以它们的 `Ignore` 不进入计数。

⇒ 我**不把「Ignored 上升」当成已取得的证据**。这 10 处的处置正确性依据是：
`Assert.Ignore` 在语义上确实比 `Assert.Pass` 诚实（会计入 Ignored），
一旦这三个 fixture 被并入主测试工程，`Tests Ignored` 就会随之上升。已登记为待验证项。

### 判据 7：主套件不退步 ✅

全量套件（`Scripts/run_tests.ps1 -Type Unit`，`CWD=Tests`）：

| | Found | Ignored | Passed | Leaked | Failed | Errored |
|---|---|---|---|---|---|---|
| 基线 `d86ead8` | 4979 | 4 | 4969 | 0 | 5 | 1 |
| **改动后** | **4979** | **4** | **4969** | **0** | **5** | **1** |

**逐项完全一致**：`Found` 未减少、`Passed` 未减少、`Failed` / `Errored` 未增加。

⚠️ **A/B 不干净，须打折**：基线取自 `d86ead8`，而 master 期间已前进到 `ad4ded9`
（主控的台账回填 + 本单签发，纯文档）。代码面 `Core/**` 等产品文件在两版之间**无任何差异**，
但严格意义上这不是同一基线的 A/B。如需严格 A/B，应在同一 commit 上各跑一次。

跑录：`跑录/全量套件-基线d86ead8.log`、`跑录/全量套件-改动后.log`。

---

## 九、判据 8：四门 + 纪律

| 门 | EXIT | 读数 |
|---|---|---|
| `eol-gate` | **0** | 行尾门禁通过：检查了 1713 个文件（.pas CRLF / .md LF），跳过目录 11 |
| `encoding-gate` | **0** | 1016 个 .pas + 854 个扩展面文件通过 |
| `mojibake-gate` | **0** | 扫描 1014 个 .pas，丙-B 命中 **0 处（0 件）** |
| `evidence-encoding-gate` | **0** | 扫描 1349 个证据文件，NUL 违规 **0** |

### 过程中我自己造成并修好的一处 collateral damage（须留档）

首轮 `eol-gate` **EXIT=1**：`Tests/Test.DeepBase.FeatureFlags.pas` 报「非预期纯 LF」。

- **成因**：我的批量脚本用 `$lines -join "\`n"` 写回，把原本 CRLF 的 `.pas` 整体重写成纯 LF。
- **为何 `git diff` 看不见**：`.gitattributes` 的 `text=auto` 会对 diff 做行尾归一化，EOL-only 的工作区变化在 `git diff`/`numstat` 里**不可见**（当时 numstat 只显示 `0 1`）。
- **定位方法**：`git worktree add` 一棵干净树（检出后为 CRLF）逐文件比对 CR 字节数。
- **修复**：先按干净树还原（286 个文件转 CRLF），四门转绿；但发现其中 237 个是**我并未改动**、且被 `eol_baseline.json` 的 `pas_lf_exceptions`（660 条）合法豁免的纯 LF 文件 —— 那是无意义改动。
- **最终按门禁基线归位**：`pas_lf_exceptions` 内 ⇒ 纯 LF；不在 ⇒ CRLF（291 个转回 LF）。四门复跑全 EXIT=0，`git diff` 为 **49 文件 / +426 / −243**，无整文件重写。

纪律：改动全在 `Tests/**`（授权面）；`Core/**`、`Features/**`、`VCL/**`、`FMX/**`、`Governance/**`、`09_工程脚本/**`、`Scripts/**`、`contracts/**` **零触碰**；零产品代码；**未 push**；台账状态槽零改动。

---

## 十、诚实收窄：未完成项清单

| 项 | 状态 | 说明 |
|---|---|---|
| `TestNavigateToInvalidURLHandling` | ❌ **未做** | §四已说明；`Success` 取值被丢弃是真缺陷，建议派单 |
| 「10 件真缺陷」清单 | ⚠️ **已更正为 5** | §二、§四 |
| 「`Tests Ignored` 计数上升」 | ❌ **未取得** | §八：10 处 `Ignore` 所在的 3 个 browser fixture 未注册进主测试工程 |
| 类 C（39 处）/ 类 D（12 处） | 不在本单 | 工单 §五.4 已划给主控另立单 |
| `Test.DeepBase.Serialization.pas` 的 public 属性模型疑似序列化不了 | 📌 **仅登记** | §五副产品 3，不在本单授权的类 G 清单内，未改 |
| 判据 4「逐处书面理由」 | ⚠️ 收窄为「一处实现 + 一条注释」 | §六已说明 |
| 判据 7 严格 A/B | ⚠️ **打折** | 基线 `d86ead8` vs 改动后 `ad4ded9+`，期间 master 有纯文档前进；产品码无差异 |

---

## 十一、证据清单

| 文件 | 内容 |
|---|---|
| `00-类G权威清单.tsv` | 类 G 权威清单（改后为 0 行；`01` 号文件留有过程读数） |
| `01-零信任复算差异.md` | 与工单 F1 的差异、更正、4 处算法缺陷逐一坐实 |
| `02-判据2判据5-四件真断言与ORPHANRED纠正.md` | 4 条真断言的设计依据 + R3/R4/R1 纠正 |
| `03-判据4-LogTestEnd硬编码处置方案.md` | 判据 4 的事实核查与处置选择 |
| `04-判据1-逐件处置台账.tsv` | 87 个 Pass 站点的逐条处置与理由 |
| `.tmp/fc/mutations/**` | 4 条变异的原始跑录 |
| `.tmp/fc/classg-run7/` | 改动后 6 fixture 读数 |
| `.tmp/fc/full-classg/` | 全量跑录（判据 7） |