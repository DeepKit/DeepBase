# WO-20261004-MC-甲-CLASSG 零信任验收结论

- **验收对象**：开发甲交付 `WO-20261004-MC-甲-CLASSG`（3 笔提交 `1101949` 代码 / `66f448f` 证据 / `d61ec76` 回填，均未 push）
- **验收人**：主控
- **验收日期**：2026-10-04
- **验收方法**：不采信自报。全部判据用主控自写扫描器 / 亲读源码 / 独立复跑全量套件复算；甲的两份全量跑录逐字节比对。
- **总体结论**：**部分通过（不可全单验收）**。判据 1/3/4/5/8 通过；判据 2 按其自述为部分完成（一致）；**判据 6 不通过**；**判据 7 附条件通过**（数字对得上，但 A/B 基线本身非确定性，且我的独立复跑在 HEAD 上多 1 条失败）。

---

## 〇、先说工单自己写错的两个数（F1 订正）

工单 F1 写「84 个 `[Test]` / 37 文件」，甲复算后主张改为「73 / 32」。主控用**自写词法扫描器**在两棵树上各跑一遍，结论是：**两个官方数都不对，甲订正的方向对但他自己的数也不完整**。

| 口径 | 类 G 数 | 文件数 | 来源 |
|---|---|---|---|
| 工单 F1（我签发时） | 84 | 37 | 上一单 `判据7-类G-空壳断言全仓清点.tsv`，**被它的扫描器假阳性与漏计同时污染** |
| 甲基线 `d86ead8` 自报 | 73 | 32 | 甲的 73 件台账 |
| **甲基线 `d86ead8` 主控实测** | **78** | **37** | 主控同把扫描器在甲的基线树上复跑 |
| ad4ded9（我签发点）主控实测 | 78 | 37 | 与甲基线同值，树差异不改变类 G 计数 |
| **HEAD 主控实测** | **2** | **2** | 见判据 6 |

**精确对账（在甲自己的基线树 `d86ead8` 上）**：主控 78 件 vs 甲台账 73 件，差集 6 件：

| 差集件 | 归属 | 判定 |
|---|---|---|
| `BUG009\|Test_ConcurrentLogging_NoCorruption` | 甲列入判据 2「真缺陷补断言」而非判据 1 台账 | 已处理，口径差异 |
| `BUG059\|Test_UnauthorizedType_IsRejected` | 同上 | 已处理，口径差异 |
| `BUG060\|Test_DeepNesting_IsRejected` | 同上 | 已处理，口径差异 |
| `BUG073\|Test_MaliciousEventType_IsRejected` | 同上 | 已处理，口径差异 |
| `Browser.CDP\|TestWaitForSelector_DestroyDuringPoll_DoesNotCrash` | **无** | **漏改，见判据 6** |
| `Browser.Recovery.Integration\|Test_StartStopHealthMonitor_NoLeak` | **无** | **漏改，见判据 6** |

另有 1 件甲台账有、主控不判为类 G：`BUG013\|Test_RSASign_HasCorrectLength`——基线上它的 `Assert.Pass` 写在 `//` **注释里**，从来不曾执行，属「零断言」而非「类 G」。甲按「删除冗余 Pass」处置，见判据 6 的第三处。

⇒ 主控采纳的权威值是 **78 / 37**（在甲基线 `d86ead8` 上实测）。甲的 73 是「73 件台账」的范围值，不是全仓类 G 数；工单的 84 则同时含假阳性与漏计。

---

## 一、判据 1（逐件处置、零待定）✅

- 甲的 `04-判据1-逐件处置台账.tsv`：87 数据行 → 73 个 distinct `(file, test)` → 32 文件；处置分布 71 删除 / 10 转 `Assert.Ignore` / 5 需人工 / 1 已消除，文件行号与理由逐条在场。
- 主控独立复扫 HEAD：`positiveControls` = 395 文件 / 5781 个 `[Test]` 属性方法 / 5584 个实现体定位成功 / 24 种 `Assert.*` 调用，**正对照充分**（不是返回 0 的扫描器）。
- 结论：台账自身的完整性与可复核性达标。但其**覆盖面不足以支撑判据 6**（见下）。

---

## 二、判据 2（真缺陷补真断言）⚠️ 部分 —— 与甲自述一致

- 工单「10 件真缺陷」应订正为 **5 件**：`TestIsVisibleWithRectValidation` 的 body 里有两条 `Assert.Greater`，本身是甲上一轮扫描器的假阳性，主控已亲读确认。
- 5 件中 4 件已补真断言（BUG009 / BUG059 / BUG060 / BUG073），1 件 `TestNavigateToInvalidURLHandling` 未做——**甲在回执 §八/§九 明确登记为未取得，未假装完成**。
- 主控亲读 4 条新断言，均为真检查且都带正对照（如 BUG059 补了白名单内 `TObject` 正对照，否则「一律拒绝」也能让主断言变绿）。
- 结论：**按甲自述的「部分」验收，不作全单扣分**；未做的 1 件转入新单。

---

## 三、判据 3（变异测试）✅

- 5 份变异跑录逐条核过：M1 ×5 全红、M2 / M3b / M4 均为 `Method did not throw any exceptions.`。
- M3 首跑失败清单恰为基线 3 条、被变异用例不在其中 ⇒ 甲自述「我差点交付一条永远为绿、却因错误原因而绿的断言」与落盘跑录**吻合**。
- 「属性必须 `published` 才有 RTTI」这一踩坑有 `Tests/Test.DeepBase.Serialization.pas` 与 `Core/DeepBase.Serialization.pas` 双向印证。
- 结论：这条判据是全单做得最扎实的一节。

---

## 四、判据 4（`LogTestEnd(..., True)` 硬编码）✅

- 签名已改为 `procedure TRegressionTestBase.LogTestEnd(const TestName: string);`（`Tests/Regression/Test.Regression.Base.pas:162`）。
- 主控 grep 全 `Tests/**`：两参数调用点 **0** 处。
- 结论：结构性消除成立，86 个调用点无法再手写撒谎。

---

## 五、判据 5（ORPHANRED 连带复核）✅

产品侧坐实（只读核）：
- `Core/DeepBase.Serialization.pas`：`ALLOWED_TYPES: array[0..9] of string`、`TSerializationContext.IsAllowedType`、4 个强制点（L1331 / L1714 / L1773 / L2039）、`L736 if FDepth >= Min(FOptions.MaxDepth, 8) then`。
- `Core/DeepBase.EventBus.pas`：`TEventBus.IsValidEventType` 为 public static，强制点在 `SubscribeByType`。

⇒ **R3「白名单防线不存在」翻为「改测试」、R4「MaxDepth 32 过高」判为假问题（被 `Min(MaxDepth, 8)` 钳死）均成立。**

**但甲说过头了一句**：他称「四个名字在产品里一个都不存在」。`AllowedTypes` 在 `Core/DeepBase.EventBus.pas` 真实存在。翻案结论不受影响，**表述须订正**——已在新单里指名。

---

## 六、判据 6（类 G 计数闭环）❌ **不通过**

甲自报「84 → 73 → 8 → 0」。主控独立扫描 HEAD：**类 G 残留 2 件**，且两处都亲读坐实。

### 残留 1：`Tests/Test.DeepBase.Browser.CDP.pas:549`
```pascal
procedure TAutomationCDPLifecycleTests.TestWaitForSelector_DestroyDuringPoll_DoesNotCrash;
...
  LAutoCDP.Free; LCDP.Free; Sleep(500);
  // If we reach here without crashing, the test passes
  Assert.Pass('Destroy during polling did not crash');   // ← 体质内唯一断言
end;
```

### 残留 2：`Tests/Test.DeepBase.Browser.Recovery.Integration.pas:400`
```pascal
procedure TRecoveryIntegrationTests.Test_StartStopHealthMonitor_NoLeak;
...
  LMgr.StopHealthMonitor;
  // If StopHealthMonitor returns cleanly, the thread joined without leak.
  Assert.Pass('start/stop cycle completed without hang');   // ← 体质内唯一断言
finally
  LMgr.Free;
end;
```

**三件加重情节：**

1. **两个文件既不在甲的 32 文件清单里，也不在他的 73 件台账里，更不在上一单 84 行的清点表里**（主控 grep 三处，命中均为 0）。⇒ 这是**继承性漏计**：上一单的扫描器漏了它们，甲照单全收、没有接住。
2. **这两个 fixture 都注册在主测试工程里**（`Tests/DeepBaseTests.dpr` 的 uses 子句含 `Test.DeepBase.Browser.CDP` 与 `Test.DeepBase.Browser.Recovery.Integration`）⇒ 它们**真的在每次全量套件里跑，并输出绿色读数**。这正是本单要消灭的失败形态，却仍在主套件里。
3. **「0」这个终值不可信**：甲的判据 6 重扫只在已处置范围内闭环，没有做全仓复扫。

### 第三处同类问题：`Test_RSASign_HasCorrectLength` 至今什么都没验
- 基线：`Assert.Pass` 写在 `//` 注释里 ⇒ **零断言死用例**（主控扫描器剥注释，正确归类为零断言）。
- 甲的 diff：把注释里的 `Assert.Pass(...)` 字样删掉，留下
  ```
  // 由于没有实际的私钥，这里只验证概?
  ```
  ——注释被拦腰截断，缩进也被破坏（`//` 落到第 0 列）。
- 主控 grep 该方法体：`Assert` 计数 **0**。**它现在仍然什么都不验，且比处理前更难看。**

⇒ 判据 6 判定 **不通过**，残值 **2**（不是 0），另有 1 件零断言死用例未真正处置。

---

## 七、判据 7（主套件不退步）⚠️ 附条件通过

### 甲自报与主控独立复跑对照

| 读数 | 甲·基线 `d86ead8` | 甲·改动后 | **主控·HEAD 独立复跑** |
|---|---|---|---|
| Tests Found | 4979 | 4979 | **4979** |
| Tests Ignored | 4 | 4 | **4** |
| Tests Passed | 4969 | 4969 | **4968** |
| Tests Leaked | 0 | 0 | **0** |
| Tests **Failed** | 5 | 5 | **6** |
| Tests **Errored** | 1 | 1 | **1** |

差异集中在 1 条失败：
```
Test.DeepBase.Resilience.TTimeoutManagedWorkerStressTests.Test_ConcurrentFiringTimeouts_NoAV_NoQuarantineLeak
（无 Message 行）
```

### 主控的归因
- 该用例位于 `Tests/Test.DeepBase.Resilience.pas`，**不在 CLASSG 49 个改动文件之列**（`git show --name-only 1101949` 核过），甲不可能通过改它引入。
- 该用例是并发压测 + 精确计数相等断言（`Assert.AreEqual(WorkerThreads * Iterations * 2, Sink.Counter)`）+ 15s 隔离区排空等待，对负载敏感。
- **套件非确定性由甲自己的两份跑录即可证明**：HB Gate #6 在甲的基线跑录里是 `USER handle leak round 2`，在甲的改动后跑录里是 `GDI leak round 1`——同一条已知 flaky 用例在两次运行里失败模式都不同。主控的复跑里它是 `USER handle leak round 1`。
- 三次运行的失败集合：甲基线 5 / 甲改动后 5 / 主控 6（多出的那条甲两次都没红）。

### 结论
「与基线逐项一致」**仅在他自己的两次运行之间成立，不可作为稳定结论**。没有证据表明 CLASSG 引入了本判据下的回归；但「不退步」这个命题在非确定性套件上无法用两次 A/B 证明。判 **附条件通过**：可接受，但需在回执里把 A/B 的置信度写清楚，不可写成确定结论。

### 主控新发现（甲未披露）：改动后跑录的 FastMM 泄漏块变大
对比甲两份已提交跑录的关机 `Unexpected Memory Leak` 块：
- 改动后新增 `57 - 72 bytes: TBug073_EventTypeInjectionTest.Test_MaliciousEventType_IsRejected$ActRec x 1`（**BUG073 正是 CLASSG 改动文件之一**）；
- 改动后新增 `313 - 344 bytes: Unknown x 5`、`377 - 408 bytes: Unknown x 1` 两个桶；
- 改动后 `41 - 56 bytes` 的 `Unknown` 从 `x 7` 变 `x 14`。

该泄漏块在甲的**隔离 6-fixture 跑录**里同样复现（含 BUG073 的 `$ActRec`）。机制上与仓内既有形态一致：基线跑录里本就有 3 处 `$ActRec` 泄漏（`CreateIntentLLMBackend` / `Test_Backend_ChatFuncRaises_ExceptionPropagates` / `Test_ConcurrentRegisterAndParse`），而 `Assert.WillRaise(<匿名方法>)` 在 `Tests/**` 有 **133 处**既有用法。BUG059 / BUG060 同样被甲改写为 `WillRaise` 却不泄漏，差异点在 BUG073 的匿名方法还捕获了**另一个匿名方法**（`Handler`）形成嵌套捕获。

**主控退一步的定性（订正本条发现的分量）**：这个泄漏块只在**非 CI 跑录**里出现，而 `Scripts/run_tests.ps1:501-509` 对此有明文规定——非 CI 构建才加 `-DDEBUG` 让 Test DPR 打开 `ReportMemoryLeaksOnShutdown`；CI 构建不加，因为 **DUnitX 框架自身会保留缓存（`Assert.OnAssert` 匿名方法、RunResults JSON 元数据），那是框架泄漏而非业务代码泄漏（BUG-285）**。主控的独立全量复跑正是 `CI Mode: True`，故**没有**泄漏块——这不是数据缺失，是设计如此。

⇒ 因此 BUG073 的 `$ActRec` 应归入 **BUG-285 已知的 DUnitX 框架泄漏族**，与基线既有的 3 处 `$ActRec` 同类，**不是业务代码泄漏，也不影响任何门禁读数**（`Tests Leaked` 两次均 0）。它仍是一处**甲未披露的差值**，值得在基线上留档，但严重度远低于初判。已在 `WO-20261004-MC-甲-CLASSG-R` §五.1 按此定性登记。

---

## 八、判据 8（四门 + 纪律）✅

- **改动面**：3 笔提交合计 49 个 `.pas`（26 在 `Tests/`、23 在 `Tests/Regression/`）+ `CodeReview/**` 证据与回执。**`Tests/` 与 `CodeReview/` 之外零文件**，dpr 未动，零产品代码。禁动区 `Core/** contracts/** Features/** 09_工程脚本/** Scripts/** noise-baseline.json Governance/** VCL/** FMX/**` 零触碰。
- **四门**：主控复跑 eol 门禁 `EXIT=0`（检查 1714 文件）。
- **EOL 附带损伤核验**：`git ls-files --eol` + `git hash-object` 双向比对，`Tests/**` 下 5 个文件仍被 `git status` 标为 modified，但**内容与 HEAD 逐字节相同**（`git hash-object` = `git rev-parse HEAD:`），属 `attr/text eol=crlf` 与 LF 内容的老冲突，最后触碰者为 `69d5a86`（D6 审计线），**非 CLASSG 引入**；5 个文件均在 `eol_baseline.json` 的 `pas_lf_exceptions`(660) 内，门禁放行。
- **未 push**：`git log` 确认 `d61ec76` 为 HEAD，origin 未接收。
- 结论：纪律项达标。

---

## 九、主控独立扫出、甲与工单都没照到的口径盲区：**「零断言」比「类 G」更大**

| 口径（命名符合 `/^(Test|Property|Check|Verify|Ensure|Should)/i` 的用例） | 基线 `ad4ded9` | HEAD | 变化 |
|---|---|---|---|
| 类 G（唯一断言 = `Assert.Pass`） | 78 | **2** | −76 |
| 零 `Assert.*` 调用 | 48 | **102** | **+54** |
| **什么都不验的合计** | **126** | **104** | **−22** |

- 甲的 71 处「删除冗余 Pass」在消除类 G 的同时，**把其中一批降级成了零断言**——从「报一条无意义断言」变成「连断言都没有」，读数同样全绿。
- 这个盲区**不在本单授权清单内**，甲未处理属遵守纪律，主控不据此扣分；但必须另立单。
- 另：HEAD 全部方法体质内零 `Assert.*` 的有 183 个 / 102 文件（含非测试命名）。

**⇒ 「空壳化」总量只净减 22/126（−17%），而类 G 单项减了 97%。单看类 G 会严重高估本单成效。**

---

## 十、甲诚实收窄的项（不当成已完成，也不扣分）

1. **「Tests Ignored 上升」未取得**：`Tests Ignored` 两次均 4。主控查明真实原因比甲自述更宽——HEAD 共 15 处 `Assert.Ignore`，其中 **14 处在 3 个未注册进 dpr 的 Browser 单元**（`CDPSession.Impl` / `Session.Impl` / `WebElement.Impl`），第 15 处在 `Tests/Test.DeepBase.FMX.UpdateDialog.pas` 且被 `{$IF DEFINED(IOS) OR DEFINED(ANDROID)}` 平台门挡掉。⇒ **15 处 `Assert.Ignore` 在主套件里一处都不执行**，甲改写的 10 处转 Ignore 全在未注册文件里。甲的「3 个 browser fixture 未注册」为实，但覆盖面不止 3 个 fixture、而是全部 15 处。
2. **`TestNavigateToInvalidURLHandling` 未做**：为实，`Success` 取值被丢弃是真缺陷，已转入新单。
3. **判据 7 的 A/B 打折**：为实，见第七节。

---

## 十一、最终裁定

| 判据 | 裁定 |
|---|---|
| 1 逐件处置、零待定 | ✅ 通过（台账质量达标；覆盖面不足见判据 6） |
| 2 真缺陷补真断言 | ⚠️ 部分（5 件中 4 件，1 件未做——已登记） |
| 3 变异测试 | ✅ 通过 |
| 4 `LogTestEnd(..., True)` | ✅ 通过 |
| 5 ORPHANRED 连带复核 | ✅ 通过（R3/R4 翻案成立；「产品里一个名字都不存在」说过头，须订正） |
| 6 类 G 计数闭环 | ❌ **不通过**（HEAD 残 2，非 0；另有 1 件零断言死用例未真正处置） |
| 7 主套件不退步 | ⚠️ 附条件通过（数字在他两次运行间一致；独立复跑 Failed=6；A/B 基线非确定性；泄漏块差值未披露，但经查明属 BUG-285 已知的 DUnitX 框架泄漏族，不属业务代码泄漏） |
| 8 四门 + 纪律 | ✅ 通过 |

**本单不作全单验收。** 需甲做一件收尾（补齐 2 处漏改 + 1 处死用例 + 1 件未做），收尾单为 `WO-20261004-MC-甲-CLASSG-R`。零断言盲区另立 `WO-20261004-MC-甲-ZEROASSERT`。

---

## 十二、主控复算所用命令（可复核）

| 项 | 命令 |
|---|---|
| 类 G 扫描（HEAD） | `node .tmp/mc-classg-scan.js` → classG=2 / 5584 个体 / 24 种断言 |
| 类 G 扫描（甲基线 `d86ead8`） | `node .tmp/mc-scan-d86ead8.js` → 78 / 37 |
| 零断言扫描 | `node .tmp/mc-scan-zero.js` → 基线 48、HEAD 102（命名过滤后） |
| F1 精确对账 | `node .tmp/mc-f1-diff.js` → 我 78 = 他 73 + 判据2 四件 + 漏 2；他有 1 件分类差异 |
| eol 门禁 | `node 09_工程脚本/eol-gate/check_eol.js` → EXIT=0，1714 文件 |
| 全量套件（独立） | `Tests/DeepBaseTests.exe` CI 模式，日志 `.tmp/mc-fullsuite-classg.log` |
| EOL 假阳性排除 | `git ls-files --eol` + `git hash-object` 逐字节比对（5 文件与 HEAD 相同） |
