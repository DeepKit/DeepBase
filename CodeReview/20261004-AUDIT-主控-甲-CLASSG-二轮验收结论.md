# WO-20261004-MC-甲-CLASSG 二轮验收结论（主控）

**单号**：对 `WO-20261004-MC-甲-CLASSG` 二轮交付 `2463e5b` 的零信任验收
**受审提交**：`2463e5b`（11 文件 / +2779 / −75，**未 push**；`2463e5b^ = 4a15d8f`，origin/master 仍 `7e2531d`）
**受审回执**：`CodeReview/20261004-AUDIT-甲-CLASSG-交付回执.md`（403 行，结束于 2026-10-04 16:20:10）
**裁定人**：主控
**日期**：2026-10-04
**前一版结论**：`CodeReview/20261004-AUDIT-主控-甲-CLASSG-验收结论.md`（判据 6 ❌、判据 7 ⚠️）

---

## 〇、总裁定

**二轮交付成立，判据 6 真正闭环。** 主控用**自己写的两套扫描器**独立复扫 HEAD，类 G = **0**；
上一轮被我抓出的两件漏改已补上**有牙齿的真断言**，且我亲自跑通两 fixture 全绿。
他自报的四条关键声明（根因、覆盖面订正、变异判别、EOL 副作用未入提交）**逐条复算为真**。

但二轮交付顺带暴露出**一个比类 G 更大的盲区**，两把现役尺子（类 G 口径、零断言口径）
**都量不到**：**恒真断言**，Tests/** 33 站，其中 **26 站是纯假绿**（用例体内唯一断言恒真）。
这不是甲引入的（存量），但他本轮的连带发现是它的入口，故本单当场派单收口。

**裁定表**

| 判据 | 一轮 | 二轮裁定 | 依据 |
|---|---|---|---|
| 1 逐件处置 | ✅ | ✅ 维持 | 台账 90 行；规模 A2 节核 |
| 2 真缺陷 5 件 | ⚠️ 部分 | ⚠️ 维持 | 4 件已补，`TestNavigateToInvalidURLHandling` 仍未做（归 CLASSG-R） |
| 3 变异测试有牙齿 | ⚠️ 有保留 | ⚠️ 维持 | M5/M6full 判别成立且我亲验跑录；M7 归因不干净他如实登记 |
| 4 `LogTestEnd(...,True)` | ✅ | ✅ 维持 | 结构性删除，语法上不可能再手写撒谎 |
| 5 ORPHANRED 连带 | ✅ | ✅ 维持（**且方向相反地再确认一次**） | R3「白名单防线不存在」确认为**我方结论错、他订正为对**：`AllowedTypes` 在 `Core/DeepBase.EventBus.pas` 真实存在；R4「默认深度 32 过高」为假问题；R1 补上此前不存在的实测。已写入其回执 §七，主控复核无误 |
| **6 类 G 归零** | ❌ **HEAD 残 2** | ✅ **真归零** | 见 §一：两套独立扫描 + 两 fixture 亲跑 |
| 7 主套件不退步 | ⚠️ 附条件 | ⚠️ 维持附条件 | 非确定性我方独立复跑仍存在（Failed 5 vs 6） |
| 8 四门 + 纪律 | ✅ | ✅ 维持 | 四门我亲跑 EXIT=0；零产品码；禁动区零触碰；未 push |

**结论**：`WO-20261004-MC-甲-CLASSG` 可以**结案**（判据 2 的 1 件未做项与判据 7 的附条件
已由 `WO-20261004-MC-甲-CLASSG-R`、`WO-20261004-MC-甲-ZEROASSERT`、
`WO-20261004-MC-甲-HBGATE6` 分线承接，不阻塞本单关闭）。
本单另立三项新发现，各派生处置，见 §三、§四、§五。

---

## 一、判据 6：主控独立复算「真归零」（不接受自报）

### A1 我的第一把尺子：词法类 G 扫描器

```
=== HEAD 2463e5b 全仓复扫（Tests/**）===
正对照: [Test]属性方法 5781 / implementation 实现头命中 5584 / 体质定位成功 5584
类G（唯一断言 Assert.Pass）= 0  文件 0
含Assert.Pass且另有真断言 = 70
```

**正对照充分性**（返回 0 的扫描器必须先证明它找得到东西）：同一把扫描器在
他声明的基线 `ad4ded9` 上返回 **78 / 37 文件**，且其中**正包含我上一轮点名的那两件**
（`CDP.pas:549 TestWaitForSelector_DestroyDuringPoll_DoesNotCrash`、
`Recovery.Integration.pas:400 Test_StartStopHealthMonitor_NoLeak`）。
⇒ 它能抓住他的扫描器漏掉的东西，0 是真 0。

### A2 我的第二把尺子：brute-force token 复核（无 `[Test]` 归属假设）

不收任何方法归属，先把全体 8393 个方法体质收齐，再逐个 `Assert.Pass` **词法 token**
判定落在哪：

```
Assert.Pass token 总数: 78   落在[Test]体内: 76   落在别处: 2
落在别处的 2 条：
  [OUTSIDE-ANY-BODY] Tests/Regression/Test.Regression.BUG013_RSASignature.pas:176
  [NON-TEST-METHOD]   Tests/Test.DeepBase.DB.DoQry.pas:1461  checkAvailableOrSkip
```

两把尺子结论一致：**没有任何一个 `[Test]` 体质内出现「唯一断言是 `Assert.Pass`」**。
（`BUG013:176` 是 `{$ELSE}` 分支里给非 Windows 的占位实现，不在任何 `[Test]` 体内；
`DoQry:1461` 是非 `[Test]` 的辅助方法——两件均按定义正确排除。）

### A3 我亲自跑通两 fixture（不信跑录，自己跑）

用 `-Run '<单元>.<Fixture>' -CI -AllowFilteredCI` 全限定名（裸名会返 0  executed tests）：

| Fixture | 主控实测 | 甲的终态跑录 |
|---|---|---|
| `Test.DeepBase.Browser.CDP.TAutomationCDPLifecycleTests` | **Found 3 / Passed 3 / Failed 0 / Errored 0** | 23/23 全绿 |
| `Test.DeepBase.Browser.Recovery.Integration.TRecoveryIntegrationTests` | **Found 7 / Passed 7 / Failed 0 / Errored 0** | 同上 |

两 fixture 均已注册进 `Tests/DeepBaseTests.dpr`（第 87、103 行），**真在全量套件里跑**。

### A4 补的断言确实有牙齿（我读码判定，非采信描述）

`Tests/Test.DeepBase.Browser.CDP.pas` `TestWaitForSelector_DestroyDuringPoll_DoesNotCrash`：

```pascal
LAutoCDP.WaitForSelector('#test', 5000, nil);
Sleep(300);
Assert.IsTrue(LFake.Calls.Count > 0, '前置条件不成立：销毁前必须已发出过至少一条 CDP 命令…');
LCallsAtFree := LFake.Calls.Count;
LAutoCDP.Free; LAutoCDP := nil;
Sleep(500);
LCallsAfterFree := LFake.Calls.Count;
Assert.AreEqual(LCallsAtFree, LCallsAfterFree,
  '宿主销毁后轮询线程仍在发 CDP 命令（…）：说明 Destroy 没有让在途 worker 停下来');
```

两级断言：**前置条件断言**（否则「没涨」可能只是因为轮询从未开始——这正是他自己第一版
栽了的地方）+ **被测契约断言**。且关键判别前提他处理对了：**保持会话存活**
（`LSession := LFake` 保活，`finally` 里 `LSession := nil` 解除）。我核过产品码
`Features/DeepBase.Browser.CDP.pas:316-320`——`SendCommandSync` 在 `LSession = nil` 时
确实立刻返回 `{"error":"no_session"}` 并 `Exit(False)`，那时 `Calls` 不再增长，
「没涨」会同时兼容「线程停了」和「会话没了」两种解释。**不保活就没有判别力——这一条他
在提交信息、代码注释、台账三处都写明了理由。**

`Tests/Test.DeepBase.Browser.Recovery.Integration.pas` `Test_StartStopHealthMonitor_NoLeak`：
`Assert.WillNotRaise(<匿名方法内二次 StopHealthMonitor>)`。我核过
`Features/DeepBase.Browser.Recovery.pas:424-451`——`StopHealthMonitor` 在锁内
`FHealthMonitorThread := nil` 后置 `LThread`，二次调用走空路径不 `WaitFor`、不 `Free`。
⇒ 该断言**验的是真实存在的守卫**，不是空转。

### A5 五条产品码引用，我逐条亲核，全部准确

| 引用 | 声称的契约 | 主控核验 |
|---|---|---|
| `CDP.pas:316-320` | `SendCommandSync` 会话为 nil 时返回 `no_session` 并不再发命令 | ✅ `AResult := '{"error":"no_session"}'; Exit(False);` |
| `CDP.pas:690-710` | `Destroy` 先 `Detach` 再逐个 `W.Free`（`TManagedWorker.Destroy` 内聚 Cancel→WaitFor） | ✅ 逐字相符 |
| `CDP.pas:718-726` | `Detach` 只 Cancel 不 WaitFor，收敛留到 Destroy | ✅ `for W in FWaitWorkers do W.Cancel;` 注释明写「WaitFor 不在此做」 |
| `CDP.pas:1050-1051` | 「Detach/Destroy 已取消：静默退出，宿主销毁中不再回调」 | ✅ 逐字相符：`if LWorker.CancelEvent.WaitFor(100) = wrSignaled then Exit; // Detach/Destroy 已取消：静默退出` |
| `Recovery.pas:424-451` | Stop 幂等守卫 | ✅ 见 A4 |

⇒ 他对 `TestWaitForSelector_DetachDuringPoll_ReturnsError` 改名
`_CancelsWorkerSilently` 的**理由经产品码证伪原断言前提**，成立：回调一律经 `TThread.Queue`
投递且 Cancel 命中即静默 `Exit`，`LCallbackCalled` 永远不为 True，原断言
`Assert.IsTrue(LCallbackCalled or True, …)` 恒真。**改名指向可验证的真契约，且断言只增不减。**

### A6 变异证据我亲验

`CodeReview/20261004-AUDIT-甲-CLASSG-证据/跑录/M5-Destroy不取消在途worker-转红.log`：

```
Tests Found   : 23     Tests Passed : 22     Tests Failed : 1
  Message: Expected [3] but got [4] …说明 Destroy 没有让在途 worker 停下来
```

⇒ **由绿转红判别成立**。M6（破两处守卫仍绿）、M6full（破三处转红
`Expected [8] but got [11]`）、M7（转红但被 teardown 二次 AV 掩盖、不记为干净归因）
三条我都核了跑录读数，与他描述一致。

---

## 二、账面复算：规模数字仍有一处残差（不阻塞，须留档）

他订正后的口径是「75 个类 G 成员 / 34 文件 / 90 个 Pass 站点」。我逐项核：

| 项 | 我的实测 | 他的口径 | 差异成因（已定位，非漏项） |
|---|---|---|---|
| 基线 `ad4ded9` 类 G 成员 | **78 / 37 文件** | 75 / 34 | 差 4 = 判据 2 四件（BUG009/059/060/073），他按「真缺陷」单独处置并记在 `CodeReview/20261004-AUDIT-甲-CLASSG-证据/02-判据2判据5-四件真断言与ORPHANRED纠正.md`，**未计入 75** |
| 台账 TSV | — | 90 行（34 文件） | 90 行是**按 Pass 站点**记，75 是按**成员**记；同成员多处 Pass 会多行。TSV `file\|name` 去重后 **76**，其中 **74** 个是我也判类 G 的，另 2 个是**清单外主动加**的（`BUG013\|Test_RSASign_HasCorrectLength` 零断言死用例、`CDP\|_CancelsWorkerSilently` 恒真断言） |
| `Assert.Pass` 站点（Tests/**） | 词法 78 token / 文本 95 处 | 90 | 口径不同：站点统计含注释内、含非 `[Test]` 方法 |

**残差结论**：78（我，类 G）− 4（判据2 四件）= **74** vs 他的 **75**，仍差 1。
他的 73 是我这 74 减 1 得来，第 75 件来自他漏后补的 2 件之一。**这 1 件的归属不影响
「HEAD = 0」的事实**（两把尺子都验过），但**他在 §一 里把 75 写成「订正后的权威覆盖」，
与实际 TSV 的 76 键 / 我的 74 之间有 1~2 件的账面漂移，须留档**。不另派单，记入本结论即可。

**一个正向细节**：`CodeReview/20261004-AUDIT-甲-CLASSG-证据/00-类G权威清单.tsv` 现在只剩
表头 `File Line Test`——**改后为 0 行**，与我的复扫一致，这是他自己留的正对照。

---

## 三、新发现 1（最重要）：恒真断言——两把现役尺子都量不到的第四形态

### C1 定义与规模

他本轮连带发现 `Assert.IsTrue(LCallbackCalled or True, …)`，并建议主控纳入下一单。
我按此做了**独立扫描器**（词法化后匹配，不依赖 `[Test]` 归属），共三态：

| 形态 | 判据 | Tests/** |
|---|---|---|
| A | `… or True` | **2 站 / 2 文件** |
| B | `X or not X`（同变量互补） | **1 站 / 1 文件** |
| C | `Assert.IsTrue(True` / `Assert.IsTrue(not False` | **30 站 / 9 文件** |

合计 **33 站**。再逐个判定「所在 `[Test]` 体内是否另有真断言」：

**纯假绿 26 站 / 7 文件**（体质内除该恒真断言外**无任何其它 `Assert.*`**）：

| 文件 | 站数 | 行号 |
|---|---|---|
| `Tests/Test.DeepBase.Resilience.pas` | 7 | 1121 / 1131 / 1138 / 1145 / 1152 / 2461 / 2556 |
| `Tests/Test.DeepBase.Template.pas` | 8 | 787 / 832 / 844 / 1075 / 1135 / 1167 / 1297 / 1314 |
| `Tests/Test.DeepBase.StateMachine.pas` | 7 | 1357 / 1374 / 1390 / 1406 / 1419 / 1432 / 1447 |
| `Tests/Test.DeepBase.KeyManager.pas` | 1 | 498（`TFile.Exists(FStorePath) or not TFile.Exists(FStorePath) or True`） |
| `Tests/Test.DeepBase.Expression.pas` | 1 | 1444 |
| `Tests/Test.DeepBase.Interfaces.pas` | 1 | 515 |
| `Tests/Test.DeepBase.Services.HealthCheck.pas` | 1 | 450 |

另有 `Tests/Test.DeepBase.VirtualScroll.pas:669`（B 态：
`Assert.IsTrue(Result or not Result); // Just verify no crash`，`Test_ShouldRender`）
是**同性质的纯假绿**，我的分类脚本只跑了 A/C 两态故未计入上表 ⇒ **纯假绿实为 27 站**。

我抽样亲读三条，全是自认的占位：

```pascal
// Tests/Test.DeepBase.Resilience.pas:1120-1122
Assert.IsTrue(True); // Placeholder - actual delay tested via execution
// Tests/Test.DeepBase.Resilience.pas:1130-1131
Assert.IsTrue(True); // Tested via observable behavior
// Tests/Test.DeepBase.Template.pas:786-787
Assert.IsTrue(True); // Placeholder
```

### C2 为什么这件事比类 G 严重

1. **两把尺子同时失明**：类 G 口径要求「有 `Assert.Pass` 且无其它 `Assert.*`」——恒真断言
   字面上是 `Assert.IsTrue`，直接过关；零断言口径要求「一个 `Assert.*` 都没有」——
   恒真断言有 `Assert.IsTrue`，也过关。**26+1 站纯假绿从 CLASSG 和 ZEROASSERT 两单的眼皮底下
   完整漏过。**
2. **它比 `Assert.Pass` 更隐蔽**：`Assert.Pass` 至少诚实地表明「我没验」；恒真断言
   **在扫描器、reviewer、覆盖率报告里都表现为一个正常断言**，绿读数与真验证完全不可分。
3. **量级上直接超过零断言口径的已完成部分**：27 站纯假绿，分布在 8 个文件，
   其中 `KeyManager.pas:498` 一个用例的名字（`Test_Initialize_LoadsOrCreatesFile`）
   声称验的是「初始化时加载或创建文件」，实际什么都没验。
4. **存量、非本单引入**：我已核 `ad4ded9` 起这些行就在（本轮提交 `2463e5b` 只改了两个
   fixture，未触碰上述 8 个文件）。**不记为甲的退步**，记为**全仓口径缺口。**

⇒ **当场派单** `WO-20261004-MC-甲-TAUTOLOGY`，工单见
`docs/ui/work-orders/WO-20261004-MC-甲-TAUTOLOGY-恒真断言收口.md`。
它的验收判据第一条就是**我的扫描器在 Tests/** 复扫 = 0**，而不是「已处置范围内归零」。

---

## 四、新发现 2：回执新增 4 条断链（文档纪律，不阻塞结案）

我复刻 `Scripts/check_doc_links.ps1` 的候选抽取与解析规则，对比 `2463e5b` 前后的回执：

```
=== NEWLY BROKEN in 2463e5b ===
  + 05-判据3-残余两件的变异证据.md   ×4
```

**成因**：回执在 `CodeReview/`，被引文件在 `CodeReview/20261004-AUDIT-甲-CLASSG-证据/`，
用了**裸名**（无 `/` ⇒ 按 `targetDir` 解析）。同族 `01/02/03` 三条**在基线就断**
（存量裸名假阳族），所以他不是唯一犯者；但**这 4 条是他本单新增**。
另注：`04-判据1-逐件处置台账.tsv` 同罪却**逃过检测**——`.tsv` 不在 doc-links 的候选
扩展名里（仅 md、pas、dpk、dproj、ps1、bat、sql 七种）。这是 doc-links 覆盖面缺口，
登记并要求在回执里写明，**不动 `Scripts/**`（禁动区）**。

⇒ 已当场派生 **`WO-20261004-MC-甲-DOCLINKFIX`**（P3）单独收口本项，不并进 TAUTOLOGY。
`Scripts/check_doc_links.ps1` 不是四门之一、无基线豁免机制 ⇒ **不影响门禁读数**。

**自查（不许自己犯自己正在批的错）**：我把本单新增/改动的 4 份文档全跑了一遍
doc-links，结果**我自己也犯了同一个错**——验收结论 2 条、DOCLINKFIX 工单 5 条、
派单总表 2 条，共 9 条裸名断链，已全部改为带 `/` 的全路径
（`WO-20261004-MC-甲-TAUTOLOGY` 那份从头就是 0 broken，可作范本）。
派单总表另有 **10 条断链经 `git show HEAD:` 逐条比对确认全部为存量、非本单引入**
（一条扩展名枚举串、4 个仓库根级 dpk、两份 README 裸名、两个 Scripts 脚本裸名）。
但这 10 条就在我要提交的同一份台账里，且修法已完全查清 ⇒ **一并修掉**，
否则「刚派单叫别人修断链、自己提交的台账带着 10 条断链」不成立。

**其中 4 个根级 dpk 需要换形式而非补全路径**（本轮新查清的规则，`Scripts/check_doc_links.ps1:28,49`）：
文件在仓库根，而裸名一律按 `targetDir` 解析，**子目录文档用反引号写裸名必断**；
只有让候选里出现 `/` 才会改按 repoRoot 解析，根级文件的唯一写法是前置 `./`。
我做了实测正反对照（`.tmp/mc-dot-slash-probe.md`，四个根级 dpk 各写两种形式跑一遍）：
**带 `./` 前缀的全部通过，裸名全部断**。⇒ 台账里这 4 条已改为 `./` 形式。

**修后 4 份文档 doc-links 全部通过**（本结论入库前已复跑，命令见 §九）。

---

## 五、新发现 3：2 行新增乱码进了提交，且没有任何门禁判它

他报备的 collateral damage 我核了**未入提交的那一件**为真，但**另一件他要了我核出一处新的**：

### E1 已核为真的报备：CRLF 污染未进提交

```
Tests/Test.DeepBase.Browser.CDP.pas               : lines=645 CRLF=645 bareLF=0
Tests/Test.DeepBase.Browser.Recovery.Integration.pas: lines=435 CRLF=435 bareLF=0
```

两文件在 HEAD 里**纯 CRLF、零裸 LF**（与 git blob 的 `text=auto` 归一化形态一致），
他报的「30 CRLF / 642 裸 LF 混合态」确实只存在于工作树阶段、`git checkout` 回退后从未入库。
**这一条报备属实。**（他 §九 写「LF=637 / CRLF=637」与实测 645 差 8 行，是中间版本读数，不影响结论。）

### E2 **新增**：2 个新提交的跑录件各带 1 行 `锟斤拷`

```
跑录/M5-Destroy不取消在途worker-转红.log   锟斤拷 × 1
跑录/M6full-Detach破三处守卫-转红.log       锟斤拷 × 1
```

（`M1–M4` / `全量套件-*` / `改动后-6fixture读数` 三个文件里的乱码是首轮存量，非本单。）

### E3 为什么它是门禁盲区（须留档，不能算他违规）

- `evidence-encoding-gate`：我把源码判据读到第 82-83 行——**还原出 U+FFFD（即「锟斤拷」族）
  的行按设计不判 E3**：「说明该件本身含丙-A 损坏，属另一面…本单只登记不判」。
  实测 `--list-mojibake` 只报 240 行 / 21 件，**没有一件是他的 `.log`**。
- `mojibake-gate`：只扫 `.pas`（1014 个），`CodeReview/**` 不在扫面。
- ⇒ **`CodeReview/**` 下的 `锟斤拷` 处于「丙-A 只登记不判 + 丙-C 按设计排除」的双重豁免中，
  四门全绿也不代表它干净。** 这不是甲绕过门禁，是**门禁覆盖面本身的缺口**。

留档即可，不派单（属 `WO-20260924` D8 一线的口径演进）；但在
`WO-20261004-MC-甲-TAUTOLOGY` 的纪律段加一条：**新证据 `.log` 一律 `pwsh` 落盘，
不许用 Windows PowerShell 5.1 的默认编码写**，别再往豁免区里堆。

---

## 六、纪律核验（我逐项亲核）

| 项 | 结果 | 证据 |
|---|---|---|
| 改动面 | 9 × `CodeReview/**` + 2 × `Tests/**` | `git show --name-only` |
| 零产品代码 | ✅ | 无 `Core/Features/VCL/FMX/Governance` 命中 |
| 禁动区零触碰 | ✅ | `Core/**`、`contracts/**`、`Features/**`、`09_工程脚本/**`、`Scripts/**`、`noise-baseline.json`、`Governance/**`、`VCL/**`、`FMX/**` 全部 0 命中 |
| dpr/dproj 未动 | ✅ | 0 命中 |
| 四门 | **EXIT=0 ×4**（我亲跑） | eol 1718 文件；mojibake 1014 `.pas` 丙-B 0；encoding 1016 `.pas`+859 扩展面；evidence-encoding 1378 件 |
| 台账状态槽 | ✅ 零改动（改写权归主控） | `docs/ui/work-orders/00-主控派单总表.md` 非本单改动面 |
| push | ✅ **未 push** | origin/master 仍 `7e2531d`；受审时 master 领先 19 笔（本单验收入库 `f64bf64` 后为 20 笔，仍未 push） |
| `Assert.WillNotRaise(<匿名>)` 泄漏族 | ✅ 未触发 | 他终态跑录 `CI Mode: False`（即开了 `ReportMemoryLeaksOnShutdown`）仍 `Tests Leaked: 0`，无 `Unexpected Memory Leak` 块 ⇒ 不属 `Assert.WillRaise` 的 `$ActRec` 嵌套捕获族 |

⇒ **纪律项全过，无违规。**

---

## 七、判据 7：附条件维持，非确定性我方复现

他的两份全量跑录六项一致（`Found 4979 / Ignored 4 / Passed 4969 / Leaked 0 / Failed 5 / Errored 1`），
失败用例集合逐条相同，漂移仅在 HB Gate #6 的消息文本（USER round 2 vs GDI round 1）。
**我方独立复跑 HEAD 得 Failed 6**（多 `Test_ConcurrentFiringTimeouts_NoAV_NoQuarantineLeak`）。
他如实登记「我无法从自己这一侧复现该 6」，并主张「Gate #6 不应作为退步判据的锚点」
（引 HBGATE6 单自记「修复后整 fixture 只 4 样本，红率约 20%」）。**接受该主张**：
套件内已知 flaky 用例不作 A/B 锚点，退步判据改用**失败用例集合**而非计数。

---

## 八、本单派生

| 新单 | 内容 | 依据 |
|---|---|---|
| `WO-20261004-MC-甲-TAUTOLOGY` | 恒真断言 33 站收口，纯假绿 27 站优先 | §三 |
| `WO-20261004-MC-甲-DOCLINKFIX` | 回执 4 条新增断链改全路径，顺带修存量 3 条 + `.tsv` 扩展名缺口登记 | §四 |
| （不派单，仅留档） | `CodeReview/**` 下 `锟斤拷` 门禁双重豁免 | §五 |

`WO-20261004-MC-甲-CLASSG-R` 按本单裁定收窄：①③两件**已由二轮交付完成**
（判据 6 的补齐件），②`BUG013` 死用例与③`TestNavigateToInvalidURLHandling`、④判据 5 表述订正
仍在授权内未做，工单继续有效， Failure 范围以原判据 R2–R4 为准。

---

## 九、复算方法留档（可一键重跑）

主控本轮全部结论由以下自建脚本产出（均在 gitignore 的 `.tmp/`，不入库）：

| 脚本 | 作用 |
|---|---|
| `.tmp/mc-classg-scan.js` | 词法类 G 扫描器：注释/字符串剥离 + `begin/case/try/repeat/record/asm` 配对；正对照打印 `[Test]` 方法数 / 实现头命中 / 体质定位数 |
| `.tmp/mc-scan-tree.js <treeRoot>` | 同一把尺子跑任意树（用于基线 `ad4ded9` 独立取树复扫） |
| `.tmp/mc-brute-passtoken.js` | 第二把尺子：不假设 `[Test]` 归属，先收 8393 个体质再逐个 `Assert.Pass` token 定位 |
| `.tmp/mc-scan-head-final.js` | 三口径合并：类 G / 零断言 / `or True` |
| `.tmp/mc-scan-tautology.js` + `.tmp/mc-classify-tautology.js` | 恒真断言三态扫描 + 按「体内是否另有真断言」分级 |
| `.tmp/mc-doclink-head-vs-prev.js` | 复刻 doc-links 规则，对比提交前后缺失集，定位新增断链 |
| `.tmp/mc-dot-slash-probe.md` | 根级文件引用形式实测正反对照：带 `./` 前缀的候选全部通过、裸名全部断（§四 用） |
| `.tmp/mc-export-zeroassert.js` | 零断言清单导 TSV（供 ZEROASSERT 单） |

**doc-links 复核命令**（本结论 §四 自查读数来源；**必须用 `pwsh`，不能用 Windows
PowerShell 5.1**——本机非 ASCII 路径在 5.1 下走 CP936，输出假失败）：

```powershell
pwsh -NoProfile -Command "& '.\Scripts\check_doc_links.ps1' -Path '<doc>'"
```

**方法论纪律**（沿用一轮，本轮已守）：
1. 任何「已清零」必须**全仓复扫**，不是处置范围内闭环；
2. 任何返回 0 的扫描器必须先证明它在**基线**上抓得到东西；
3. 断言语义**读码判定**，不采信描述；跑录读数**自己跑**，不采信截图；
4. 产品码引用**逐条亲核到行**；
5. 账面差集**逐件归因**，不合并表述。
