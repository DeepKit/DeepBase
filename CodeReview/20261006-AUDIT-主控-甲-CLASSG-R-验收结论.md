# WO-20261004-MC-甲-CLASSG-R 零信任验收结论（主控 2026-10-06）

**单号**：`WO-20261004-MC-甲-CLASSG-R`
**受审交付**：工作树未提交改动（21 个 `Tests/**` + 2 个 `CodeReview/**` + 2 个 `docs/**`），HEAD 仍 `5515b25`
**验收方式**：主控独立复算，**不采信甲自报数字**。全部判据由主控亲手跑出读数。
**结论**：**不予通过（NOT ACCEPTED）** —— 4 项返工 + 2 张当场派生新工单。

---

## 〇、总判

件⑤（本单 P1 源头）**已实质达成**：`Assert.Ignore` 全仓归零、18 站点逐文件分布与工单锚点完全一致、`CDPSession.Impl` 已注册且编译通过。件② BUG013 三条真断言有牙齿（352 一值经主控独立实测为**正确**）。

但**件③ 的验收陈述与产品实际行为不符**，且**全量 Unit 跑录缺失**。本单不得以现状态验收。

---

## 一、主控独立复算表（甲自报 vs 主控复算）

| # | 甲自报 | 主控复算 | 判定 |
|---|---|---|---|
| 1 | `Assert.Ignore` 全仓 = 0 | `rg -c "Assert\.Ignore" -g "*.pas"` = **0**（另查 `Assert\s*\.\s*Ignore`、`Assert.WillSkip` 均为 0） | ✅ |
| 2 | 18 站点全清 | 逐文件 `本条不构成验证` 计数 = CDPSession.Impl **1** + BUG013 **3** + Session.Impl **7** + WebElement.Impl **6** + UpdateDialog **1** = **18** | ✅ 分布逐文件相符 |
| 3 | 集合外 `Assert` API 8 站 | 主控自带注释剥离子法化尺子复扫 = **8**，集中在 4 个未注册 fixture | ✅ |
| 4 | 51 条既存编译错（3 文件） | 主控逐文件 dcc64 探针实测 = Session.Impl **29** + WebElement.Impl **19** + UpdateDialog **3** | ✅ **三个数字逐个精确命中** |
| 5 | （未报） | **`Speech.WakeWord` 9 条编译错，整个文件不在他的清单内** | 🔴 **漏报** |
| 6 | B 类尺子 21 → 6 | 主控跑 `classgr_ruler_takenotread.js` = 6 站（A 1 / B 5），逐站一致 | ✅ |
| 7 | 尺子 SHA 未改 | `94361b11…b4ba7f` 相符 | ✅ |
| 8 | M8 变异转红 | `Expected [257] but got [256]`、Failed 1 | ✅ |
| 9 | 绿基线 15/15 | Found 15 / Ignored 0 / Passed 15 / Failed 0 | ⚠️ 但为 `--runlist` 过滤跑，且**时间戳早于定稿** |
| 10 | 四门 EXIT=0 | eol / encoding / mojibake / evidence-encoding 主控亲跑均 **0** | ✅ |
| 11 | （未提） | **contract-gate EXIT=1**（存量红：`DeepBase.Licensing` 2 处 stable 破坏性变更 + `DeepBase.DataBinding` 不在基线） | 🔴 **披露不全** |
| 12 | 三份文档 doc-links OK | 他自己的**新回执** `CodeReview/20261004-AUDIT-甲-CLASSG-R-交付回执.md` **EXIT=1**，3 条断链 | 🔴 |
| 13 | 「真跑出 10 个用例」 | **10/10 全部结构上不可能失败** | 🔴 **表述失实** |

---

## 二、返工项（4 项，全部必修后才能验收）

### F1 件② 注释推演错误（数值对、理由错）

`Tests/Regression/Test.Regression.BUG013_RSASignature.pas:152-156` 写：

> `Base64：352 字符 —— 256 = 3×85+1，标准 Base64 需补 2 个 '='，故 4×⌈256/3⌉ = 4×88 = 352。工单原写的「344」是漏算 padding 的值，已实测证伪。`

**主控独立实测**（自写 Delphi 探针，加载仓内 `TEST_PRIVATE_KEY_PEM`、签同一串内容）：

```
SIG_BYTES=256
WITH_BREAKS=352
NO_BREAKS=344
CRLF_COUNT=4
```

- ⌈256/3⌉ = **86**，不是 88；4×86 = **344**。该算式本身算错。
- 352 的**真实来由**是 Delphi `TNetEncoding.Base64.EncodeBytesToString` **每 76 字符插入一个 CRLF**：344 + 4×2 = 352。
- 故「344 是漏算 padding」是**反的**——344 才是不含换行的标准 Base64 长度。

**必须**：订正注释为「344（无换行）+ 4 个 CRLF = 352」，并点明 `TNetEncoding.Base64` 的 76 字符折行行为。**保留 352 这个断言值**（它是对的），只改推演。

### F2 件③ §3.2 产品行为判断反了

`CodeReview/20261004-AUDIT-甲-CLASSG-R-交付回执.md` §3.2 写：「⇒ `NavigateTo('not-a-valid-url')` 在会话连通时**会返回 True**」。

**主控亲核产品码**（`Features/DeepBase.Browser.CDP.Adapter.pas`）：

- `:330 SendCommand` 是**桩**：`Result.Result := nil; Result.Error := 'Not implemented';`，无任何 IFDEF 包裹。
- `:326 ProcessMessage` 空实现。
- 故 `:273 Result := Assigned(Resp.Result)` **恒为 False** ⇒ `NavigateTo` 一旦越过 `IsConnected` 就**永远返回 False**。

即：**负向断言 `Assert.IsFalse(NavigateTo('not-a-valid-url'))` 会通过，但理由是「什么都没实现」，不是「URL 校验起作用」**；而**正对照 `Assert.IsTrue(NavigateTo('about:blank'))` 才是会红的那一条**。甲把两条的成败关系写反了。

**必须**：订正 §3.2，写明「`SendCommand` 为桩，`NavigateTo` 恒 False；一旦打通 WebSocket 路径，先红的是正对照」。

### F3 「真跑出 10 个用例」表述失实

主控实测：`USE_SYSTEM_WEBSOCKETS` **全仓从未定义**（只出现于 `Features/DeepBase.Browser.CDP.Adapter.pas` 自身 5 处 IFDEF；`Tests/DeepBaseTests.dproj:62,68` 的 `DCC_Define` 仅 `RELEASE`/`DEBUG`）。于是：

| 产品成员 | 实际行为 |
|---|---|
| `:247 IsConnected` | `{$ELSE}` 支 **硬编码 `Result := False`** |
| `:220 ConnectToBrowser` | `{$ELSE}` 支 `FState := bssError; Result := False` ⇒ **恒 False** |
| `:254 NavigateTo` | `if not IsConnected then Exit(False)` ⇒ **恒 False** |

据此，新注册 fixture 的 **10/10 用例全部结构上不可能失败**：

- 7 个带 `if not ConnectToBrowser then Assert.Pass + Exit` 守卫（`CDPSession.Impl:117/143/169/191/214/251/280`）——本机 9222 未监听，恒走跳过支；
- `TestConnectionEstablishmentToChrome:79` —— `Success` 恒 False ⇒ 恒走 `Assert.Pass` 支；
- `TestConnectionFailureToInvalidPort:95` —— `Assert.IsFalse(Success)` 断言一个恒 False 的量，**永不红**；
- `TestIsConnectedPropertyAfterDisconnect:103` —— 同理，**永不红**。

**必须**：回执删掉「真跑出 10 个用例」这类表述，改为如实登记「10 个用例全部结构上不可能失败；本机 9222 未监听，7 个走环境跳过支」。注册本身值得肯定（至少现在会编译、且将来能红），但**不得把「注册了」报成「验证了」**。

### F4 全量 Unit 跑录缺失（硬阻塞）

- 证据目录只有 `M8-…-转红.log`（22:34）、`绿基线-….log`（22:39）、`绿基线-溯源.json`，两份 log **均早于** `Tests/Test.DeepBase.Browser.CDPSession.Impl.pas` 定稿（22:45:15）。
- 且 `绿基线` 是 `--runlist` 过滤跑（15 例 = BUG013 5 + CDPSession 10），**不是全量**。
- 全仓**不存在**任何覆盖定稿代码的全量 Unit 跑录。

**必须**：补一份覆盖当前工作树的全量 Unit 跑录，并归档进证据目录。这是 R4④ 与 R6 的必要条件，不是可选项。

---

## 三、漏报：`Speech.WakeWord` 整份文件（甲第 4 次自报范围偏窄）

甲报「3 文件 51 条既存编译错」。主控逐文件探针实测：

| 文件 | 甲报 | 主控实测 | 差 |
|---|---|---|---|
| `Test.DeepBase.Browser.Session.Impl.pas` | 29 | 29 | 0 |
| `Test.DeepBase.Browser.WebElement.Impl.pas` | 19 | 19 | 0 |
| `Test.DeepBase.FMX.UpdateDialog.pas` | 3 | 3 | 0 |
| **`Test.DeepBase.Speech.WakeWord.pas`** | **未报** | **9** | **+9** |

`Speech.WakeWord` 的 9 条：`GetCurrentProcessHandleCount` 未声明 5 处（`:68/:102/:138/:174/:194`）+ `Assert.LessThanOrEquals` 不存在 4 处（`:81/:122/:160/:202`）。该文件与 HEAD **零 diff**——甲从头到尾没碰过它。

**真实总数 = 60 条 / 4 个文件**，非 51 条 / 3 个文件。

**注意一个口径盲区**：主控的 `Assert` API 存在性尺子只抓到其中 4 站（`LessThanOrEquals`）；另 5 站 `GetCurrentProcessHandleCount` **不是 Assert 族问题，尺子量不到**——它只能被编译器抓到。这坐实了 GATEAPICHK 工单「本门必须通吃全部集合外标识符」之外还需承认的边界：**API 存在性门不等于编译通过**。

已立 **R9 补给账**延续要求：甲须在回执如实登记本次自报（51/3 文件）与主控复算（60/4 文件）的差值。

---

## 四、裁定甲报请的两项

### 裁定一：51→60 条编译错 + 未注册 fixture ⇒ **接受停工，另派新单**

甲的授权边界判断**正确**：修 `Tests/**` 编译错 + 注册进 dpr 超出 CLASSG-R 授权（本单是「18 站点改写 + 件②③④」收尾）。停工并指名报主控，予以肯定。

主控当场派生：**`WO-20261006-MC-甲-ORPHANFIX`**（P1），范围：

1. 4 个未注册 fixture 的 **60 条**编译错逐条修复；
2. 修完注册进 `Tests/DeepBaseTests.dpr` 并真跑出用例；
3. **顺带收口本单件⑤处置新暴露的 6 个类 G**——主控实测（平衡 begin/end 的体法定界，非 40 行窗口法）：`Session.Impl` 4 个（`TestGoBackFailsOnInitialNavigation:135`、`TestClickViaCSSSelectorTriggersEvent:301`、`TestAddCookieToBrowserContext:357`、`TestClearCookiesRemovesAllCookies:381`）、`WebElement.Impl` 1 个（`TestClickOnVisibleElement:211`）、`UpdateDialog` 1 个（`TestDownloadAndInstall_MobilePlatform_OpensAppStore:249`）。这 6 个在 1101949 之前就是 `Assert.Pass` 空壳，被 `Assert.Ignore`（不编译）掩盖，件⑤恢复可编译形态后重新可见。
4. `CDPSession.Impl` 虽已注册，但见裁定二，其 10 例不构成验证，一并归入处置。

### 裁定二：件③ 两条断言无 Chrome + 产品是否补 URL 校验 ⇒ **不改产品；且比甲报的更深一层**

**产品侧不改**。主控亲核确认：`NavigateTo` 的 URL 不校验只是表象，**真正的问题是 `SendCommand` 是桩、`USE_SYSTEM_WEBSOCKETS` 从未定义**。在 `SendCommand` 落地之前给 `NavigateTo` 补 URL 校验，是给一条永不执行的路径加装饰——既无测试能验，也无调用方受益。

**处置口径**：

1. 产品码 `Features/**` 本单零改动，维持原状；
2. 甲「只报不改」的判断**正确**，予以维持；
3. CDP 整条链路是骨架这一事实，**当场派生 `WO-20261006-MC-主控-CDPSKELETON`**（主控自办，P2）——先把「`TCDPWebSocketSession` 是未实现骨架」这个事实在台账里钉死（含 `SendCommand`/`ProcessMessage`/`SetRequestInterferenceEnabled` 三处桩 + `USE_SYSTEM_WEBSOCKETS` 全仓未定义），再决定是补实现还是把 `CDPSession.Impl` 降级为「契约级断言」；
4. 在 CDPSKELETON 结案前，**`CDPSession.Impl` 的 10 例一律不计入任何「已验证」计数**，跑录读数须单独标注。

---

## 五、纪律记载

| 项 | 读数 |
|---|---|
| H15 | 甲尚未提交；**主控未代提交、未 push** |
| 禁动区 | 甲改动面全在 `Tests/**` + `CodeReview/**` + `docs/**`，`Core/**`/`Features/**` 零触碰 ✅ |
| 四门 | eol / encoding / mojibake / evidence-encoding 主控亲跑 EXIT=0 ✅ |
| **contract-gate** | **EXIT=1**（存量，非甲引入：工作树无 `Core/**` 改动）。但甲写「四门全 EXIT=0」**未枚举门名、也未提这道**，属「四门口径未枚举」本仓第 3 次 |
| doc-links | 甲 3 份受检文档 OK，**他自己的新回执 EXIT=1**，3 条候选全部来自反引号引用的路径字样：其一为仓根文件 ARCH-QUICKSTART 文档漏写 ./ 前缀（裸名按 targetDir 解析不到）；其二与 Core/DeepBase.ORM.pas、Features/DeepBase.Math.pas 两个**本就不存在**的路径相关——他只是在正文里点名这两条存量断链，反引号一包就被 doc-links 当作候选。**新回执不在他自己的受检清单内** |
| 尺子 | SHA256 未改，未出现第二把尺子 ✅ |

**主控自查**：本轮主控一度据「⌈256/3⌉×4 = 344」判定 352 断言必红、准备开返工项，**因坚持亲手跑探针而当场推翻自己的结论**。记此一笔：Base64 长度类断言在 Pascal 侧受 `TNetEncoding` 折行行为影响，**不得用通用语言心算代替本机实测**。

---

## 六、返工清单（甲）

- [ ] **F1** 订正 `Test.Regression.BUG013_RSASignature.pas` Base64 注释推演（保留 352，改理由为折行）
- [ ] **F2** 订正回执 §3.2 产品行为结论（写反了）
- [ ] **F3** 删改「真跑出 10 个用例」为如实登记 10/10 不可能失败
- [ ] **F4** 补覆盖定稿代码的全量 Unit 跑录并归档
- [ ] **F5** 回执补 doc-links：仓根文件加 `./`，勿用反引号包不存在的路径
- [ ] **F6** 按 R9 补给账：如实登记自报 51/3 文件 vs 复算 60/4 文件的差值
- [ ] **F7** 门禁结论逐道写门名（含 contract-gate 存量红）

---

## 七、当场派生工单

| 单号 | 责任人 | 优先级 | 来源 |
|---|---|---|---|
| `WO-20261006-MC-甲-ORPHANFIX` | 甲 | P1 | 裁定一（60 条编译错 + 4 fixture 注册 + 6 个类 G） |
| `WO-20261006-MC-主控-CDPSKELETON` | 主控 | P2 | 裁定二（CDP 链路是未实现骨架） |

---

## 八、不在本单

- 甲侧 18 站点改写已归零，本单不再重开。
- 恒真断言 33 站归 `WO-20261004-MC-甲-TAUTOLOGY`，本结论量不到。
- `contract-gate` 存量红归既有 contract-gate 跟踪项，本单只作披露不平账。
- `.gitignore`/`.gitattributes` 属仓库级设置，本单不碰。
