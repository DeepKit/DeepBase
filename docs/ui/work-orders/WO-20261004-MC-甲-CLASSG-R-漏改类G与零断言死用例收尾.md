# WO-20261004-MC-甲-CLASSG-R CLASSG 收尾：2 处漏改类 G + 3 件遗留（主控派单 · P1）

**单号**：`WO-20261004-MC-甲-CLASSG-R`
**派单**：主控（2026-10-04，由 `WO-20261004-MC-甲-CLASSG` 零信任验收结论派生）
**优先级**：**P1** —— 判据 6 未通过，主套件里仍有输出绿色读数却什么都不验的用例
**前置**：`CodeReview/20261004-AUDIT-主控-甲-CLASSG-验收结论.md` §六、§二、§七

---

## 〇、纪律

1. 一笔 H15 原子提交，message 带单号，显式 pathspec，选项在 `--` 前，**禁 push**。
2. 台账状态槽改写权归主控，本单只写回执。
3. **本单只改测试夹具，不改产品代码**。产品侧问题指名文件并停下报主控。
4. 零信任：每件处置前先自行复扫全仓，**与主控清单不一致就报差异**，不得照抄。
5. 本单收尾后，判据 6 的判法是**全仓复扫归零**，不是「已处置范围内归零」。上一轮的错正在于只在自己改过的范围内闭环。

---

## 一、必做：2 处漏改的类 G（判据 6 直接失败项）

### 件 1 `Tests/Test.DeepBase.Browser.CDP.pas:549`

```pascal
procedure TAutomationCDPLifecycleTests.TestWaitForSelector_DestroyDuringPoll_DoesNotCrash;
begin
  LogTestStart('TestWaitForSelector_DestroyDuringPoll_DoesNotCrash');
  ...
    LAutoCDP.Free; LCDP.Free; Sleep(500);
    // If we reach here without crashing, the test passes
    Assert.Pass('Destroy during polling did not crash');   // ← 体质内唯一断言
  ...
end;
```

**要求**：把「没崩」变成可判定量。可接受方向（按可行性从高到低）：
1. 销毁前记录 `LCDP` 的轮询线程句柄，销毁后判定该句柄已 signaled / `WaitForSingleObject(h, 小超时) = WAIT_OBJECT_0` ⇒ 断言「轮询线程确实退出」；
2. 若产品侧无可观测量，退而断言对象状态域被置空（若存在此类字段）；
3. 只允许在上述两条都不通时改名 + 转 `Assert.Ignore`，**且必须在回执逐件说明为什么不能补真断言**。

### 件 2 `Tests/Test.DeepBase.Browser.Recovery.Integration.pas:400`

```pascal
procedure TRecoveryIntegrationTests.Test_StartStopHealthMonitor_NoLeak;
begin
  ...
    LMgr.StopHealthMonitor;
    // If StopHealthMonitor returns cleanly, the thread joined without leak.
    Assert.Pass('start/stop cycle completed without hang');   // ← 体质内唯一断言
  finally
    LMgr.Free;
  end;
end;
```

**要求**：同样把「没挂」变成可判定量——例如记录 monitor 线程句柄、`StopHealthMonitor` 后带超时等待其退出；或用产品的句柄/线程计数 API（若有）断言归零。

**两件的共同硬要求**：
- 两个 fixture **都已注册进 `Tests/DeepBaseTests.dpr`**，所以它们在每次全量套件里都会跑。补完必须让断言有牙齿。
- 每件都要做一次**变异测试**：反向改产品调用或改断言期望值，证明断言会由绿转红；跑录随附。

---

## 二、必做：`Test_RSASign_HasCorrectLength` 是零断言死用例，上轮处置无效

`Tests/Regression/Test.Regression.BUG013_RSASignature.pas`

- **基线实际状态**：`Assert.Pass` 写在 `//` **注释里**，从不执行 ⇒ 该方法体 `Assert` 计数为 **0**（主控已复核）。
- **上轮处置**：甲按「删除冗余 Pass」把注释里那段 `Assert.Pass(...)` 字样删掉，留下
  ```
  // 由于没有实际的私钥，这里只验证概?
  ```
  注释被拦腰截断、缩进被破坏（`//` 落到第 0 列）。**处置后该方法体仍然 0 个 `Assert`。**
- **要求**：恢复被截断的注释原貌，然后二选一：
  1. 用仓内已有的 RSA 测试密钥（注意仓库约定：`Crypto.RSA` 只解析 **PKCS#1 私钥 + SPKI 公钥**，测试私钥必须是 `BEGIN RSA PRIVATE KEY`）实测签名长度，断言落在 256（RSA-2048）或 512（RSA-4096）字节、Base64 后 344/684 字符；
  2. 若无可用密钥，转为 `Assert.Ignore('本环境无私钥，无法实测 RSA 签名长度')` 并**在回执说明**。
  3. **不允许**保留现在这个既截断又零断言的状态。

---

## 三、必做：`TestNavigateToInvalidURLHandling`（判据 2 唯一未做件）

工单判据 2 的 5 件真缺陷里唯一未处理的一件。回执已登记为未做。本单接手：
- `Success` 返回值被丢弃是真缺陷 ⇒ 补上对 `Success` 的断言，并配一个正对照（合法 URL 必须 `Success=True`），否则「一律 False」也能让断言绿。
- 若该用例依赖真实浏览器环境而本机不可用，转 `Assert.Ignore` 并在回执说明。

### 三之附、同族全仓扫描（2026-10-05 主控裁定增补，驳回甲的「无工单、无人认领」报告）

甲在 RUNLOGCAP-R2 回执里报「本件仍无工单、无人认领」。**该报告与台账不符**：本件就是本单 §三，判据 R4 的执行人就是甲本人。主控已复核工单原文与台账 #108 件③。甲不得以「无人认领」为由搁置。

同时，甲只报了这**一**件，但同族不止一件。主控用下面的尺子全仓复扫，实测 **6 站**（扫面 `Tests/**` 361 个 `.pas`）：

**尺子（可复算，脚本已由主控入库，甲跑它对账，不得自行另写一把）**：

脚本：`CodeReview/_audit_recheck/classgr_ruler_takenotread.js`（`node` 直跑，扫 `Tests/**`）。
**甲不需要、也不被授权新建尺子脚本**——已在 `.tmp/` 写的不算，`CodeReview/_audit_recheck/` 已由主控放好，跑它。

口径五步（脚本即此口径的落地，文字与代码不一致时以钉死后的代码为准）：

1. 词法化：剥 `{$...}` 编译指令与单引号字符串字面量。**字符串必须行内剥离**——Object Pascal 字符串字面量不可跨行，跨行正则会连代码一起吞掉。
2. 取 interface 段类声明中 `[Test]` 修饰的 `procedure/function` 名集合 T；implementation 段按 **第 0 列**的 `TClass.Method` 限定形定位实现体，用 begin/end 嵌套计数定界。
3. 取该体 `var` 段的局部名集合 L（**支持逗号多声明** `A, B: T;`）。
4. 体内 `局部 := X.Y(...)` 赋值后，该局部名**在其后的方法体内**不再出现 ⇒ 「取了不用」候选站；**并且**该局部名在 `begin` 之后、本次赋值之前也未出现（否则是累加器/收尾写法，排除）。
5. 分类：**A 假绿** = 该站所在 `[Test]` 体质内**零真断言**（`Assert.*` 中**剔除 `Assert.Ignore`**——它是环境守卫，那条分支根本没跑，不是验证）；**B 死局部** = 体质内有真断言，仅该局部为死变量。

**主控锚点（2026-10-05 HEAD）：21 站 / 10 文件，A 2 / B 19。**

**A 类（本单必须归零）2 站**：

| 文件:行 | 用例 | 局部 |
|---|---|---|
| `Tests/Test.DeepBase.Browser.CDPSession.Impl.pas:153` | `TestNavigateToInvalidURLHandling` | `Success` |
| `Tests/Test.DeepBase.Payment.Integration.pas:257` | `Test_Decrypt_KnownVector` | `Decrypted` |

**B 类（可删死局部 / 显式登记保留理由）19 站**：

| 文件:行 | 用例 | 局部 | | 文件:行 | 用例 | 局部 |
|---|---|---|---|---|---|---|
| `Regression/Test.Regression.BUG324_WorkerQueueCallbackSafety.pas:373` | `Test_OnJobRetrying_Exception_RetryStillHappens` | `LJobId` | | `Test.DeepBase.Commerce.pas:1071` | `Test_IcsTransport_NotCompiled_FailsFast` | `Transport` |
| `Test.DeepBase.Browser.Async.pas:40` | `Test_AsyncPattern_TTaskRun_TThreadQueue` | `LTask` | | `Test.DeepBase.Commerce.pas:1135` | `Test_VerifyAndConfirmPayment_RequiresRegisteredVerifier` | `Order` |
| `Test.DeepBase.Browser.CDPSession.Impl.pas:258` | `TestWaitForLoadStateTimeout` | `Success` | | `Test.DeepBase.Commerce.pas:2056` | `Test_SupabaseAdapter_DefaultConfig_BlockedAsServerOnlyPrototype` | `Storage` |
| `Test.DeepBase.Browser.Events.pas:61` | `Test_PublishAndSubscribe` | `LSub` | | `Test.DeepBase.Commerce.pas:2081` | `Test_FirebaseAdapter_DefaultConfig_BlockedAsServerOnlyPrototype` | `Storage` |
| `Test.DeepBase.Browser.Events.pas:86` | `Test_PublishByEventType` | `LSub` | | `Test.DeepBase.FeatureFlags.pas:1181` | `Test_GetFlag_ReturnsFlag` | `Flag` |
| `Test.DeepBase.Browser.Events.pas:110` | `Test_SubscribeWithFilter` | `LSub` | | `Test.DeepBase.Performance.pas:380` | `Benchmark_ConfigRead_Cached` | `Value` |
| `Test.DeepBase.Browser.Events.pas:137` | `Test_UnsubscribeAll` | `LSub` | | `Test.DeepBase.Performance.pas:396` | `Benchmark_ConfigRead_Uncached` | `Value` |
| `Test.DeepBase.Browser.Events.pas:155` | `Test_Publish_ConvenienceOverload` | `LSub` | | `Test.DeepBase.PerformanceSuite.pas:551` | `Test_SequentialRead_1KB` | `ReadData` |
| `Test.DeepBase.CLI.SSH.pas:876` | `Test_MaxConnections_LimitsPoolSize` | `Session` | | `Test.DeepBase.PerformanceSuite.pas:577` | `Test_SequentialRead_100KB` | `ReadData` |
| | | | | `Test.DeepBase.PerformanceSuite.pas:604` | `Test_SequentialRead_1MB` | `ReadData` |

> **B 类里的 benchmark 站**（`Performance.pas` / `PerformanceSuite.pas` 的 `Value` / `ReadData`）是**故意取了不用**——赋值只为让 benchmark 有活干，判别力在 `R.OpsPerSecond` 的阈值断言上。这类走「显式登记保留理由」，**不许补无意义断言充数**。

**两把尺子的边界（2026-10-05 甲对账后主控裁定，防止两单互相踩）**：

- **本单尺子的候选集 = 有「取了不用」站点的方法**；分类 A/B 是按该体质有没有真断言。
- **`ZEROASSERT` 尺子的候选集 = 方法体零真断言的方法**（不论有没有「取了不用」）。甲复跑得的「A 类 38 站」绝大多数**不是本族尺子的产物，是 ZEROASSERT 尺子的产物**——那 38 站是 ZEROASSERT 的地盘。
- 两单可**共用词法化与块定界代码**，但**判据不得重叠**：本单只治「取了不用」这一形态；「零真断言」归 ZEROASSERT。**不得以「本单要求 A 类归零」为由去改 ZEROASSERT 名下的方法**，那是扩单，需主控另行授权。

**A 类第二站已有主**：`Test_Decrypt_KnownVector` 在 `WO-20261004-MC-甲-ZEROASSERT` 的机读清单 `CodeReview/20261004-AUDIT-甲-CLASSG-证据/判据9-零断言用例全仓清单.tsv` **第 77 行**（该站同时是「零断言」+「取了不用」复合缺陷，且 fixture 已注册、在主套件里真跑并报告绿）。本单不处置它，但甲须在本单回执登记这条交叉引用。

**必做（本单范围内）**：

1. 跑 `CodeReview/_audit_recheck/classgr_ruler_takenotread.js`，与上表 **21 站**对账；差值逐条报主控。**不得自行另写尺子**。
2. **A 类第一站（件③）必须归零**：补真断言 + 正对照，或转 `Assert.Ignore` 并说明为什么不能补。A 类第二站只登记交叉引用。
3. **B 类 19 站逐站给处置**（删死局部 / 显式登记保留理由），benchmark 类走登记。
4. **尺子口径必须与 `WO-20261004-MC-甲-TAUTOLOGY` 兼容**：TAUTOLOGY 治「有断言但恒真」，本单治「取了不用」，同属「看起来在验、实际不验」家族，共用同一套词法化与块定界规则。**两单不许产出两把互不相容的尺子**；若 TAUTOLOGY 单先跑完，复用其词法化实现并在回执说明。
5. **验收必须含 fixture 注册态**：本件修完后，`Test.DeepBase.Browser.CDPSession.Impl.pas` 要么注册进 `Tests/DeepBaseTests.dpr` 并实际跑出用例数，要么该用例转 `Assert.Ignore` 并说明。否则改完仍不进任何计数、四道门仍照不到——那等于没修。
6. 驳斥「与 GATECAP 同批」：GATECAP 是主控自办单，禁动区是 `09_工程脚本/**`，只立规则不产 `.pas` 修复；本缺陷的修复面在 `Tests/*.pas`，属甲。两者可共用尺子，不能共用交付物。

### 三之附补记、主控尺子自查（2026-10-05，甲对账打回后）

甲报「6 站不可复现、按工单三步实现得 68 站」。**甲的质疑成立，主控的第一版 6 站确实不可复现。** 主控逐层复算并自纠出自己尺子的三处缺陷，其中两处是甲指出方向的、一处是主控自查追加：

| # | 缺陷 | 方向 | 后果 |
|---|---|---|---|
| ① | 读检查用「后续 40 行」窗口 | **假阴性** | 跨方法边界，把下一个方法的同名局部误判成「已读」⇒ `Events.pas` 的 `LSub` 5 站只剩 1 站 |
| ② | `bodyEnd` 的「撞下一个方法头」用 `^\s*` | **假阳性** | 被表达式内的匿名 `procedure` 触发，方法体被截断 ⇒ `PBT.pas:249` 的 `LExpertEmpty` 实际在 L317/L320 被读，是幻影站 |
| ③ | 只在赋值之后判读 | **假阳性** | 累加器 `Summary := Summary.Substring(...)` 被误判未读 ⇒ `LockContention.pas:592` 幻影站 |
| ④ | `Assert.Ignore` 计入真断言 | **分类错** | 件③ 被从 A 类假绿降成 B 类死局部（甲指出，主控复核为实） |

修正后 = 上面五步口径，锚点 **21 站 / A 2 / B 19**。**第一版 6 站中 5 站存活、1 站（`PBT.pas:249`）经复算确认为幻影，已撤。** 甲复跑得 68 站与本单尺子的 21 站之差，主要是甲的候选集混入了 ZEROASSERT 尺子的 38 站（见上「两把尺子的边界」），加上甲自报的 var 段范围与逗号多声明两处缺陷。

**钉死的尺子代码已入库**：`CodeReview/_audit_recheck/classgr_ruler_takenotread.js`，SHA256 `94361b11554d25aa5a39430d0d2ecb152a24694a998852a20e6c490ab7b4ba7f`。**甲不必自行写尺子脚本，也不需要新的入库授权**——主控已放好，跑它。

---

## 四、必做：订正判据 5 的一处过头表述

甲的 FAILCLOSED/ORPHANRED 回执里写了「白名单相关的四个名字在产品里一个都不存在」。实际 `AllowedTypes` 在 `Core/DeepBase.EventBus.pas` **真实存在**（与 `Core/DeepBase.Serialization.pas` 的 `ALLOWED_TYPES` / `IsAllowedType` 是两个不同符号）。

- **本单不改产品代码**，只要求：在回执里写明订正后的准确表述（哪几个名字在哪几个文件里确证存在/不存在），并把该订正同步到 `CodeReview/20261004-AUDIT-甲-CLASSG-交付回执.md` 与 `CodeReview/20261004-AUDIT-甲-CLASSG-证据/02-判据2判据5-四件真断言与ORPHANRED纠正.md`。
- 若该订正影响 `WO-20261003-MC-甲-ORPHANREG` 的回填结论，指名文件报主控。

---

## 五、登记项（不在本单授权内，只记录不改）

### 1. `Assert.WillRaise(<匿名方法>)` 泄漏 `$ActRec`（低优先，属框架已知族）

在甲的**隔离 6-fixture 跑录（非 CI）**里出现：
```
57 - 72 bytes: TBug073_EventTypeInjectionTest.Test_MaliciousEventType_IsRejected$ActRec x 1
```
**注意：主控的独立全量复跑是 `CI Mode: True`，没有泄漏块——这不是数据缺失。** `Scripts/run_tests.ps1:501-509` 明文规定：只有非 CI 构建才加 `-DDEBUG` 让 Test DPR 打开 `ReportMemoryLeaksOnShutdown`；CI 不加，因为 DUnitX 框架自身保留缓存（`Assert.OnAssert` 匿名方法、RunResults JSON 元数据），那是**框架泄漏而非业务代码泄漏（BUG-285）**。

`Tests Leaked` 在该跑录为 0，门禁读数未受影响。仓内既有同形态 3 处（`CreateIntentLLMBackend` / `Test_Backend_ChatFuncRaises_ExceptionPropagates` / `Test_ConcurrentRegisterAndParse`），`Tests/**` 有 133 处 `Assert.WillRaise(<匿名方法>)` 既有用法。BUG059 / BUG060 同样改写成 `WillRaise` 却不泄漏，差异在 BUG073 的匿名方法**还捕获了另一个匿名方法**（`Handler`）形成嵌套捕获。

⇒ 定性：属 BUG-285 已知的 DUnitX 框架泄漏族，**不是业务代码缺陷**。请核实并回报：该泄漏是否由嵌套匿名方法捕获造成；若改写成本低（不嵌套捕获的等价格局）就顺手改掉，否则在基线留档即可。**本单授权只改 `Tests/**`**，这属于测试夹具内改写，属授权范围。

### 2. `Tests/Test.DeepBase.Serialization.pas` 的测试模型用 `public` 属性 + `[Serialize]`

甲已登记未改。主控复核为实：该文件 12 处 `public` 属性、**0 处 `published` property`。按实测此形状序列化不了（RTTI 只发 published 成员）。属模型缺陷，留待下一轮「测试模型合规」单处理。

### 3. `Assert.Ignore` 全部落在不执行的代码路径

HEAD 共 15 处 `Assert.Ignore`：14 处在 3 个未注册进 dpr 的 Browser 单元（`CDPSession.Impl` / `Session.Impl` / `WebElement.Impl`），第 15 处在 `Tests/Test.DeepBase.FMX.UpdateDialog.pas` 且被 `{$IF DEFINED(IOS) OR DEFINED(ANDROID)}` 平台门挡掉。⇒ 一处都不在主套件里执行。这些单元本身未注册的问题归 `WO-20261003-MC-甲-ORPHANREG` 一线，本单只登记。

---

## 六、验收判据

| 判据 | 达标条件 |
|---|---|
| R1 全仓类 G 归零 | 主控复扫 HEAD，类 G = **0**（非「已处置范围内归零」） |
| R7 尺子钉死不可自改 | 甲复跑 `classgr_ruler_takenotread.js` 的脚本 SHA256 = 工单记录值，或已报主控说明为何不符；**不出现第二把尺子** |
| R2 两件漏改有牙齿 | 各附一份变异跑录，由绿转红 |
| R3 BUG013 死用例复活或显式 Ignore | 该方法体 `Assert` 计数 > 0，或为 `Assert.Ignore`；注释恢复原貌 |
| R4 `TestNavigateToInvalidURLHandling` 同族收口 | ① 件③补真断言 + 正对照，或转 `Assert.Ignore` 并说明；② B 类 19 站逐站有处置记录；③ 全仓复扫本族尺子（`classgr_ruler_takenotread.js`）A 类 = **1 站以内**（件③归零；`Test_Decrypt_KnownVector` 归 ZEROASSERT，本单只登记交叉引用），且与主控 21 站锚点对账差值已报；④ 该 fixture 已注册并跑出用例，或该用例转 Ignore 并说明 |
| R5 判据 5 表述订正 | 回执写明 `AllowedTypes` 在 `Core/DeepBase.EventBus.pas` 存在 |
| R6 纪律 | 一笔 H15、四门 EXIT=0、零产品代码、未 push。**尺子脚本零改动**（跑 `classgr_ruler_takenotread.js`，SHA256 与工单记录不符就要么报主控、要么自己复算说明，**不得自行改尺子凑数**） |

---

## 七、不在本单

- 零断言用例大盘子（HEAD 102 个 / 50 文件）⇒ 归 `WO-20261004-MC-甲-ZEROASSERT`。
- 3 个 Browser 单元未注册进 dpr ⇒ 归 ORPHANREG 一线。
- 任何 `Core/**` / `Features/**` 产品代码改动。
