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
| 6 | B 类尺子 21 → 6 | 主控跑尺子（时 v6）= 6 站（A 1 / B 5），逐站一致；**但 v6 有注释掩蔽盲区，v7 修正后实为 25 → 10**（见 §九-2） | ⚠️ 尺子缺陷 |
| 7 | 尺子 SHA 未改 | 审计时 `94361b11…b4ba7f` 相符；**主控事后发现 v6 盲区、修为 v7 `fc7106b3…82e3549` 并同步订正两侧锚点**（见 §九-2） | ⚠️ 尺子缺陷 |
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

---

# 九、二轮：甲返工交付复算（2026-10-06，主控独立复跑）

**受审**：甲对 §六 F1–F7 的返工交付（仍为工作树未提交改动，18 个 `Tests/**` + 2 个 `CodeReview/**` + 2 个 `docs/**`），外加主控当日已裁定的 CDPSKELETON 选 B。

## 〇、总判

**仍不予通过（NOT ACCEPTED）。** F1–F7 **七项全部未达成**；CDPSKELETON 裁定 B 派生的 G9-3 / G9-4 两条也未应用。返工项由 4 项扩为 **F1–F9 共 9 项**。

---

## 一、F1–F7 逐项复跑

| 项 | 复跑读数 | 判定 |
|---|---|---|
| **F1** | **两处，均原文逐字节未动**：① 代码注释 `Tests/Regression/Test.Regression.BUG013_RSASignature.pas:154-155`；② **回执正文 `CodeReview/20261004-AUDIT-甲-CLASSG-R-交付回执.md:65`**（反引号内：`4×⌈256/3⌉ = 4×88 = 352`。344 是漏算 padding 的值）。**首轮结论只点了 ①，漏了 ②**——本轮补上，F1 范围扩为两处。两处共写：整文件 rg `CRLF\|76 字符\|折行\|换行` = **0 命中** ⇒ 真实来由（`TNetEncoding.Base64` 每 76 字符插 CRLF）在代码与回执里**都**无记载。352 断言值本身正确，予以保留 | 🔴 |
| **F2** | 回执 `:107` 仍写「⇒ `NavigateTo('not-a-valid-url')` 在会话连通时**会返回 True**」；`:299` 仍写「非法 URL 返回 True」。两处与首轮验收时逐字节相同 | 🔴 |
| **F3** | 回执 `:93` 仍写「**真跑出 10 个用例**（此前 0 个），满足工单 §三之附必做 4」。CDPSKELETON 已裁 B 且明定这 10 例「不计入任何已验证计数」⇒ 该表述**与主控裁定直接冲突** | 🔴 |
| **F4** | 证据目录现 4 件，最新 `B类处置台账.tsv` = 10-05 **23:05:21**，早于最新受审代码 `Tests/Test.DeepBase.Browser.Session.Impl.pas`（**23:25:00**）19 分 39 秒。回执 `:277` 文件清单列了 `证据/全量-Unit.log`，**该文件不存在**。`绿基线` 仍是 `--runlist` 过滤跑 15 例 | 🔴 |
| **F5** | `check_doc_links.ps1 -Path` 打回执 = **EXIT=1**。候选仍全部来自 `:290` 一行反引号引用的字样。**他对存量断链的披露准确**（仓根 `./ARCH-QUICKSTART.md` 全仓跑 EXIT=1、断链 8 条，数与构成主控独立复算逐条全对，且明写「我未改该文件、未把断链算进本单成绩」），但**他自己的新回执仍不过门禁** | 🔴 |
| **F6** | 回执 `:233`/`:241`/`:300` 仍写「51 条既存编译错 / 3 文件」；`rg "60\|WakeWord\|Speech"` 无一处登记 `Test.DeepBase.Speech.WakeWord.pas` 的 9 条 ⇒ R9 补给账未登记。**另有一笔小额计数不实**：回执称件③「AreEqual 泛型推断 **8 处**」，实测 `Tests/Test.DeepBase.Browser.CDPSession.Impl.pas` 的 `AreEqual<` = **6**；四个 ORPHANFIX fixture 合计也仅 6 + 1（`FMX.UpdateDialog`）= **7**，都不等于 8。另「顺带修掉 **5 处**潜伏编译错」与其自列的五类（`Implementation` ×2、`Assert.Greater/Less`、`AreEqual`、`Winapi.Windows`）相加 ≥ 11 也不自洽 | 🔴 |
| **F7** | **有推进但不达标**：§8.2 已把「四门」改成逐道写门名 + 各自 EXIT（四次以来第一次枚举，值得肯定）；但 **`contract-gate` 仍不在表内、其 EXIT=1 仍无披露**，`:19` 摘要行仍写「四门 EXIT=0」。主控亲跑：eol=0 / encoding=0 / mojibake=0 / evidence-encoding=0 / **contract-gate=1**（存量） | 🔴 ⇒ 本仓「四门」口径未枚举**第 3 次** |

---

## 二、主控尺子自身缺陷：v6 注释掩蔽盲区 ⇒ 两侧锚点订正

甲在二轮回执自报「我方尺子对 5 个 benchmark 站有注释掩蔽」。**该自报为实，且根因由他定位得对。** 主控三向探针独立坐实：

| 探针 | 结果 |
|---|---|
| 裸死局部（无同名注释） | 报 |
| 同一站加一行同名 `//` 注释 | **不报**（假阴性） |
| 真读局部 | 正确不报 |

根因：v6 的 `strip` 只抹 `{$…}` 与 `'…'`，**不抹 `//` 行注释与 `{…}` 块注释**；而「赋值后被读 / 赋值前已读」两条判据读的是**未剥离子**的原始行 ⇒ 注释里提到的同名标识符被当成读取，令「取了不用」站点凭空消失。

**修法（v7）**：字符串先抹成 `#`，再抹 `//` 至行尾与 `{$` 以外的 `{…}`。**顺序不可颠倒**——否则字符串里的 `//`（`'http://x'`）会提前截断、反而制造假阳性。尺子已修并入库，SHA256 `fc7106b3047a5e12cf0afabb4ea5b2b167f2e1c573c0717fdf1a4b75882e3549`。

**两侧锚点订正**（均为 2026-10-06 主控复跑）：

| 侧 | v6 报 | **v7 实为** | 差 |
|---|---|---|---|
| HEAD `79ba31a` | 21 站 / A 2 / B 19 | **25 站 / A 3 / B 22**（12 文件） | +4 |
| 工作树（甲返工态） | 6 站 / A 1 / B 5 | **10 站 / A 2 / B 8**（5 文件） | +4 |

**v6 的 21/6 不是甲少做了 4 站，是尺子漏了 4 站。** 新暴露的 4 站：

| 站 | 类 | 掩蔽者 | 现归属 |
|---|---|---|---|
| `Test.DeepBase.Graph.pas:1194 Test_Siblings` ← `C2` | B | 行尾 `// C2 and C3` | **无主** → F8 |
| `Test.DeepBase.Graph.pas:1195 Test_Siblings` ← `C3` | B | 同上 | **无主** → F8 |
| `Test.SeedTool.pas:208 Test_VerifyDataIntegrity_Invalid` ← `HMAC` | **A** | `// 修改数据后验证应该失?`——唯一真断言**整行**在 `//` 注释里 | **已有主**：ZEROASSERT `判据9-零断言用例全仓清单.tsv` 第 103 行 |
| `Test.SeedTool.pas:259 Test_Encrypted_Different_Each_Time` ← `Encrypted1` | B | 行尾 `// 解密后的数据应和原数据相同` | **无主** → F8 |

`Test.DeepBase.Graph.pas` 与 `Test.SeedTool.pas` **均不在甲本次 18 个 `Tests/**` 改动面内** ⇒ 这 3 站「无主」站不是他的返工残差，而是被主控尺子缺陷掩盖的历史存量。甲的 `B类处置台账.tsv`（28 行 = 表头 + 27 行）对 3 站**零命中**；ZEROASSERT 清单只覆盖第 3 站。

---

## 三、G9（CDPSKELETON 裁定 B）复跑：两条未应用

**G9-3 未应用** —— `Tests/Test.DeepBase.Browser.CDPSession.Impl.pas:264-266` 非但没删，反而**新增**了一条不可能通过的断言：

```pascal
Success := FSession.WaitForLoadState(2000);  // Short timeout
Assert.IsFalse(Success,
  '短超时（2000ms）必须等不到加载完成，WaitForLoadState 应返回 False');
```

注释还写「改前此处写入 Success 后从未读取（取了不用，CLASSG-R 尺子站）」——即他把「取了不用」做成了**补一条断言**，方向相反：`WaitForLoadState` 恒返 `True`，该断言一旦越过 `ConnectToBrowser` 守卫就红。它现在不红只因守卫恒命中（本机 9222 未监听）⇒ **潜伏红**，与 G9-3「必须删或改写」相反。

**G9-4 未应用** —— `Tests/Test.DeepBase.Browser.CDPSession.Impl.pas:150-159` 仍保留两条功能性断言（`IsTrue(NavigateTo('about:blank'))` / `IsFalse(NavigateTo('not-a-valid-url'))`），注释仍称「确认这条会话本身是通的」。`NavigateTo` 恒 False（`SendCommand` 是桩）⇒ **越过守卫先红的是正对照**。裁定 B 要求改写为「验证 `NavigateTo` 恒 False 这条契约」，未做。

**其余 G9 状态**：G9-1 / G9-2 / G9-5 / G9-6 随 ORPHANFIX 单开工时一并验收（该单尚未开工；4 个 ORPHANFIX 单元在 `Tests/DeepBaseTests.dpr` 的 `uses` 命中数仍为 **0 / 0 / 0 / 0**，`CDPSession.Impl` = 1）。

---

## 四、予以肯定（不因整体不通过而抹掉）

| 项 | 主控复算 |
|---|---|
| 件②三条真断言 | 确有牙齿：256 字节 / 352 Base64 / 确定性与差异性三条，在 `{$IFDEF MSWINDOWS}` 内真执行 |
| 件②归属划分 | **精确**：`git blame` 显示 7 处截断站中仅 `:127` 属甲 `11019496`，另 6 处（`:109/:121/:125/:137/:147/:162`）属 `4ac3078e` 丙-C 2026-09-24 双编码恢复笔。**把非自己的债认出去，比把债认进来更值得记** |
| M8 变异 | 真红：`Expected [257] but got [256]`、Failed 1 |
| String.Replace 损伤回退 | 已回退；`Commerce` / `BUG324` 现为外科手术式小改 |
| 尺子缺陷自报 | 两次自报（String.Replace 17 站损伤、尺子注释掩蔽 5 站）**均为实，根因定位均正确** |
| ARCH-QUICKSTART 披露 | 8 条存量断链的数与构成**逐条复算全对**，并明确划清「未改该文件、未把断链算进本单成绩」 |
| 件⑤ | 18 站逐文件分布与工单锚点一致，`Assert.Ignore` 全仓 = 0 |
| 禁动区 | `Core/**` / `Features/**` / `VCL/**` / `FMX/**` / `09_工程脚本/**` / `Scripts/**` 零触碰 |
| 主控门禁亲跑 | eol / encoding / mojibake / evidence-encoding 均 **0**；**contract-gate = 1**（存量，非甲引入） |

---

## 五、主控自查留档（四笔）

1. 首轮：主控据「⌈256/3⌉×4 = 344」心算一度判定 352 断言必红，因亲手跑探针当场推翻自己 ⇒ Base64 长度类断言受 `TNetEncoding` 折行影响，**不得用通用语言心算代替本机实测**。
2. 本轮：**主控自己的尺子带着注释掩蔽盲区跑了两轮**，把 21/6 当锚点写进了台账与工单，直到甲自报才复算出来 ⇒ 「主控的尺子」不是免检对象。**凡口径变更必须两侧重测并留档新读数**——这与「不采信甲的自报」是同一条纪律：**自己的仪器也要按不信的方式验**。
3. 本轮（更小也更典型）：**主控在 F5 正文里复刻了 F5 本身**——为说明「仓根文件漏写 `./` 前缀会被 doc-links 当候选」，在 F5 行用反引号包了**那个不带点斜杠前缀的仓根文档名**（`ARCH` + `-QUICKSTART` + `.md` 三段拼接；此处刻意不重复写出，写出即自造断链），导致**主控自己的验收结论 doc-links EXIT=1**。修法是写成带 `./` 前缀的完整形式。⇒ **引述一个缺陷的形态时，反引号会把缺陷重新造一遍**；F5 的判据「不得用反引号包不存在的路径字样」对主控自己同等适用，且**主控文档也在自检范围内**（此前主控结论文档被默认排除在自检外，此例作废该默认）。
4. 本轮（收尾复核时补）：**F1 的扫描面漏了回执正文**——首轮只 grep 了 `Tests/**` 的代码注释就写「原文未动」，回执 `:65` 用反引号写着同一套错误推演却没进判据。⇒ 与「四门」口径未枚举同型：**一条判据若只写「哪里改」而不枚举文件面，复算就只扫那一处**。F1 已扩为两处；后续凡「订正某表述」类返工项，判据必须写成 `rg -g` 全仓（`Tests/**` + `CodeReview/**` + `docs/**`）复扫，并报命中数。

---

## 六、返工清单（二轮累计，追加至 §六）

- [ ] **F1** 订正 **两处** Base64 推演（`⌈256/3⌉=86 ⇒ 4×86=344` 无换行标准长度，352 = 344 + 4 个 CRLF，来由是 `TNetEncoding.Base64` 每 76 字符折行）——① `Test.Regression.BUG013_RSASignature.pas:154-155` 注释；② **回执 `:65` 正文**（首轮结论漏点，本轮补）。**保留 352 断言值**
- [ ] **F2** 订正回执 `:107` / `:299`：`SendCommand` 是桩、`NavigateTo` 恒 False，越过守卫先红的是正对照
- [ ] **F3** 删改回执 `:93`「真跑出 10 个用例」：10 例不计入任何已验证计数，且 10/10 结构上不可能失败
- [ ] **F4** 补覆盖定稿代码的**全量** Unit 跑录并归档；时间戳须晚于全部受审 `Tests/**` 定稿时间
- [ ] **F5** 修回执自身 doc-links：不得用反引号包不存在的路径字样（存量断链只作文字披露）
- [ ] **F6** 登记 R9 补给账：自报 51/3 文件 vs 复算 60/4 文件的差值，含 `Speech.WakeWord` 9 条；并订正两笔小额计数（件③「AreEqual 泛型推断 8 处」实为 CDPSession.Impl 内 6 处；「顺带修掉 5 处潜伏编译错」与自列五类相加 ≥11 不自洽）
- [ ] **F7** 门禁结论逐道写门名**并含 `contract-gate` 及其 EXIT=1 披露**；`:19` 摘要行同步
- [ ] **F8**（二轮新增）处置新暴露 3 站：`Test.DeepBase.Graph.pas:1194,1195` ← `C2`/`C3`、`Test.SeedTool.pas:259` ← `Encrypted1`。同族同尺子，归 CLASSG 家族框架下由甲处置、主控复扫。`Test.SeedTool.pas:208`（A 类）归 ZEROASSERT 判据9 清单第 103 行，**不在本单**
- [ ] **F9**（二轮新增）对 `Test.DeepBase.Browser.CDPSession.Impl.pas` 应用 G9-3 / G9-4：删或改写 `:264-266` 的 `Assert.IsFalse(Success,'短超时必须等不到')`；`:150-159` 两条 URL 断言改写为验证「`NavigateTo` 恒 False」契约；用例名与注释写明「骨架期契约，非功能验证」

---

## 七、二轮读数汇总

| 判据 | 要求 | 实测 |
|---|---|---|
| F1–F7 | 7/7 达成 | **0/7** |
| G9-3 / G9-4 | 已应用 | **均未应用** |
| B 类残差 | 名义 6 站 | **实测 10 站**（其中 3 站无主，1 站归 ZEROASSERT） |
| 锚点 | 25 → 6 | **25 → 10**（「21 → 6」作废） |
| 全量跑录 | 覆盖定稿代码 | **不存在**（回执清单里的 `证据/全量-Unit.log` 缺失） |
| doc-links（回执） | EXIT=0 | **EXIT=1** |
| 门禁 | 逐道列名 + contract-gate 披露 | 已列 4 道名，**contract-gate 未列未披** |
| 禁动区 | 零触碰 | ✅ 零触碰 |
| push | 未 push | ✅ 未 push。**领先笔数不作本单读数**——该数每入库一笔就 +1，写进已提交文档即开始腐坏（本表先后写过 35 / 36，两笔都是写完下一提交就作废）；需要时以 `git rev-list --count origin/master..master` 现取 |

