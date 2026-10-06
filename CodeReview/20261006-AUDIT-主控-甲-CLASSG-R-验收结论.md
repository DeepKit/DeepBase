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
| 7 | 尺子 SHA 未改 | 审计时 `94361b11…b4ba7f` 相符；**主控事后发现 v6 盲区、修为 v7 `fc7106b3…82e3549` 并同步订正两侧锚点**（见 §九-2）。〔**该 `fc7106b3…` 登记值有误，三轮已订正为 `506d5263…94909a`，成因见 §十-四**〕 | ⚠️ 尺子缺陷 |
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

**修法（v7）**：字符串先抹成 `#`，再抹 `//` 至行尾与 `{$` 以外的 `{…}`。**顺序不可颠倒**——否则字符串里的 `//`（`'http://x'`）会提前截断、反而制造假阳性。尺子已修并入库，SHA256 `fc7106b3047a5e12cf0afabb4ea5b2b167f2e1c573c0717fdf1a4b75882e3549`。〔**该 SHA 为编辑定稿前所取、已作废；正确值 `506d5263fd546ccace539f1f67a6c896ba8fb4718dc812a789505aa3ba94909a`，成因见 §十-四**〕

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



---

# 十、三轮：甲对 F1–F9 的返工交付复算（2026-10-06，主控独立复跑）

**受审**：一笔 H15 提交 `68239a9`（甲 2026-10-06 18:32:25），26 文件 = 15 个 `Tests/**` + 11 个 `CodeReview/**`。**未 push**（`origin/master` 仍 `7e2531d`，本地领先 40 笔）。
**禁动区**：`Core/**`、`contracts/**`、`Features/**`、`09_工程脚本/**`、`Scripts/**`、`noise-baseline.json`、`Governance/**`、`VCL/**`、`FMX/**` —— `git show --name-only 68239a9` 逐件核过，**零触碰**。

## 〇、总判

**通过（ACCEPTED）。** F1–F9 九项**全部达成**，且除工单范围外另自主清掉 **13 站 B 类**（逐站辨核为真修，见 §二）。CLASSG-R 本单到此可以结案。

但本单结案**不等于**验收面干净：三项**新进入条件**当场登记转 `WO-20261006-MC-甲-ORPHANFIX`（见 §七），另有一笔**主控自己的登记错误**须重登（见 §四）。

---

## 一、F1–F9 逐项复跑

| 项 | 主控复算读数 | 判定 |
|---|---|---|
| **F1** | 两处均已订正且有本机实测支撑：代码注释 `Tests/Regression/Test.Regression.BUG013_RSASignature.pas` 现写 `344 + 4×2 = 352`、`每 76 字符插入一个 CRLF`、`SIG_BYTES=256 / WITH_BREAKS=352 / NO_BREAKS=344 / CRLF_COUNT=4`；回执 `:53` 把旧写法只作自我订正引用（明写「我原先写的推演…两处都错」）。整文件 rg `CRLF\|76 字符\|折行\|换行` = **命中 2 处**（即这两处新记载），与二轮 0 命中相反 | ✅ |
| **F2** | 回执 §3.2 已订正。主控按产品源码独立复核裁定一的方向：`Features/DeepBase.Browser.CDP.Adapter.pas:245` IsConnected 在 `{$ELSE}` 支硬编码 `Result := False`、`:261` NavigateTo 首句 `if not IsConnected then Exit(False)`、`:330` SendCommand 是 `Result.Result := nil; Result.Error := 'Not implemented'` 的桩，且 `USE_SYSTEM_WEBSOCKETS` 全仓从未定义 ⇒ `NavigateTo` **恒 False**。会红的是正对照断言，不是负向断言 | ✅ |
| **F3** | 回执已不再声称「真跑出 10 个用例」，改为按 CDPSKELETON 裁定 B 的骨架期契约口径陈述 | ✅ |
| **F4** | 证据目录现有 `全量-Unit.log`，mtime **17:56:53**；主控逐个核 `Tests/**` 全部 `.pas` 与 `Tests/DeepBaseTests.dpr` 的 mtime，**最晚者为 `Test.DeepBase.Browser.CDPSession.Impl.pas` 17:35:03** ⇒ 跑录**晚于受审代码定稿 21 分 50 秒**，覆盖关系成立。读数：Found **4989** / Ignored 4 / Passed **4979** / Leaked 0 / Failed **5** / Errored **1**；4979+5+1+4 = 4989，自洽 | ✅ |
| **F5** | 主控亲跑 `check_doc_links.ps1 -Path` 打回执 = **EXIT=0**（判据按输出文本 `Document references OK`，不用 `$LASTEXITCODE`） | ✅ |
| **F6** | R9 补给账已登记：51/3 → **60/4**（含 `Speech.WakeWord` 9 条，与 ORPHANFIX 工单第 21 行逐站一致）；`AreEqual` 8 → **6**（实测 `CDPSession.Impl.pas` 的 `AreEqual<` = 6，一致）；「顺手修掉的编译错」5 处 → **11 处 / 5 类** | ✅ |
| **F7** | 回执 §8.2 逐道列五门名 + 各自 EXIT，并**逐字披露 `contract-gate` EXIT=1**（存量，非本轮引入）。主控今日亲跑复现：eol 0（1736 件）/ encoding 0 / mojibake 0 / evidence-encoding 0（1398 件，E3 240 行在存量 21 件封顶内）/ **contract-gate 1**（`DeepBase.Licensing` 两处未记 CHANGELOG 的 stable 签名变更 + `DeepBase.DataBinding` 不在基线内） | ✅ |
| **F8** | 基线侧 3 站无主项已处置：`Test.DeepBase.Graph.pas:1194,1195` ← `C2`/`C3` 与 `Test.SeedTool.pas:259` ← `Encrypted1`。主控逐站读 diff：Graph 站**改为逐个核对成员**（新增 4 条断言令 C2/C3 真正参与判别，而不是弃值）；SeedTool:259 **复原成真断言**（`Assert.AreNotEqual<string>(Encrypted1, Encrypted2)` + 两条 `AreEqual<string>`）——改前那两行因早期 encoding 损伤把换行吃掉、断言整行落进注释 | ✅ |
| **F9** | G9-3 / G9-4 **均已应用**：`Test.WaitForLoadStateTimeout` → `TestContract_WaitForLoadState_AlwaysTrue_SkeletonNotFunctional`（`:254`，原来那条 `Assert.IsFalse(Success, '短超时必须等不到加载完成')` 已换成契约型 `Assert.IsTrue` + `Elapsed < 5000`）；G9-4 落在 `TestNavigateToValidURL`（`:113`）体内，两处 `NavigateTo` 均改为 `Assert.IsFalse` 契约断言，并注明「URL 校验本身归 CDPSKELETON，已裁不加」 | ✅ |

---

## 二、工单外 13 站 B 类：逐站辨核为真修

尺子读数由基线 **25 站 / A 3 / B 22（12 文件）** 降到 **7 站 / A 2 / B 5（4 文件）**，消去 18 站。F8+F9 只解释其中 5 站，**余下 13 站不在 F1–F9 清单内**，是甲自主扩大范围清掉的。按「取了不用」尺子的失效模式，**第一嫌疑是改名移柱躲尺子**（把局部改个名让尺子看不出来），故逐站读 diff：

| 站 | 处置 | 辨核 |
|---|---|---|
| `Regression/Test.Regression.BUG324_WorkerQueueCallbackSafety.pas:373` ← `LJobId` | 弃值 + 注释 | 真修：本方法判别力在 `LCallCount >= 2`，`Enqueue` 返回值确无需 |
| `Test.DeepBase.Browser.Async.pas:40` ← `LTask` | 删局部 + 弃值 | 真修：`TTask.Run` 启动效果由 `LEvent` 等待与 R 断言承担 |
| `Test.DeepBase.Browser.Events.pas:61 / 86 / 110 / 137 / 155` ← `LSub` | 5 处删局部 + 弃值 | 真修：`ISubscription` 从未退订，确无需持有 |
| `Test.DeepBase.CLI.SSH.pas:876` ← `Session` | 删局部 + 弃值 | 真修：判别力在 `ActiveCount <= MaxConnections`；顺带把原来那句 `// Pool may return nil when full` 换成更完整的注释 |
| `Test.DeepBase.Commerce.pas:1071 / 1135 / 2056 / 2081` | 4 处删局部 + 弃值 | 真修：四例判别力全在各例的 `Assert.IsTrue(Raised)` |
| `Test.DeepBase.FeatureFlags.pas:1181` ← `Flag` | 删局部 + 弃值 | 真修：判别力在 `GetFlag('find-me') <> nil`（CR-4870 克隆语义） |

另有一处不在站点清单内的同类清理：`Test.DeepBase.Speech.Intent.LLMBackend.pas:166` 弃 `LResult`（该方法是 helper 非 `[Test]`，尺子本就不扫，故不构成站点）。

**未发现任何「改名移柱」**：13 站全部是「删掉死局部 / 弃掉无需的返回值」+ 注释点明本方法的判别力所在。这也与尺子 v7 的口径相容——v7 剥的是注释掩蔽，弃值后站点自然消失，不需要规避。

---

## 三、`Test.SeedTool` 21 条编译错：正对照复算，甲报为实

甲在三轮报告里新报第 5 个未注册 fixture（`Tests/Test.SeedTool.pas`，21 条既存编译错），并明说**没有擅自并进 ORPHANFIX**，因为 60 条清单是主控逐站钉死的。这是本轮最 consequential 的新主张，按正对照纪律复算。

**探针构造**（仓外 `E:/temp/mc-probe-seedtool/`）：最小 console `.dpr` `uses` 单个受检单元，`-U` 用 `Scripts/run_tests.ps1` `$UnitPaths` 全量、`-NS` 用命名空间契约 `default=` 行 ∪ dproj `DCC_Namespace` 的并集、`-N0` 出到仓外临时目录、`-Q`；退出码由 Python `subprocess.run(...).returncode` 直取，不过管道；跑完清理 BUG-285 泄漏到源目录的 DCU。

> **主控第一版判读是错的，留档**：我原先的过滤器要求行内含 `] `，而 dcc64 的行格式是 `…​.pas(68) Error: E2003 …`，没有 `] ` ⇒ **六个案件全部读到 0 行错**，据此一度得出「SeedTool 零编译错、甲主张为假」。是正对照把它抓回来的——**同一次运行里 WakeWord 也返回 rc=1 / 0 行错**，而它的 9 条错是工单逐站钉死的既成事实。过滤器错会让正对照和受验对象同时变绿，这正是「缺正对照的『扫过没有』无效」的机理。

**正对照**：`Test.DeepBase.Speech.WakeWord.pas`（ORPHANFIX 工单第 21 行 = 9 条，与 HEAD 零 diff）⇒ **9 条 E2003**，逐条行号与工单锚点吻合。探针有能力报错。

**受验对象**：`Tests/Test.SeedTool.pas`。

- 先按 `$UnitPaths` 原样跑 ⇒ `F2613 Unit 'uBasicProtection' not found`（该单元在 `Tools/SeedTool/`，**不在测试搜索面内**）。这一条本身就是发现，见 §七-1。
- 补 `Tools\SeedTool` 进 `-U` 后 ⇒ **21 条 `Error:` + 1 条 `Fatal:`（`F2063 Could not compile used unit`，下游后果）**。与甲报的 **21 条**一致。

**错误构成**（甲只说了形状，主控补全）：

| 类 | 条数 | 站点 |
|---|---|---|
| 少一个右括号 `E2029 ')' expected but ';' found` | 3 | `:190`、`:222`、`:247` |
| `E2003 Undeclared identifier` | 16 | `SetData`×6、`SaveToFile`×4、`LoadFromFile`×2、`GetData`×2、`Timestamp`×1、`IsValid`×1 |
| `E2532 Couldn't infer generic type argument for 'AreEqual'` | 2 | `:325`、`:326`（上一条 `GetData` 未解析的连带） |

三处少括号逐字复核为 `Assert.AreEqual(64, Integer(Length(Hash));` 形态：`:190` 实为 `Integer(Length(HMAC))`（甲写「3 处 `Assert.AreEqual(64, Integer(Length(Hash));`」把 HMAC 也说成 Hash，**形态与计数对、变量名表述糙**，不构成计数不实）。

**⇒ 甲的这一主张为实**：未注册且编译不过的 fixture 是 **5 个不是 4 个**，既存编译错是 **81 条不是 60 条**。ORPHANFIX 据此扩写（见 §七）。

---

## 四、尺子 v7 SHA 重登：甲报得对，错在主控

甲在三轮报告里报「登记的 v7 SHA 与实际入库内容不符」。复算：**他说得对，错在我这边。**

- 登记值 `fc7106b3…82e3549`（64 位十六进制 ⇒ 是**文件内容 SHA-256**，不是 git blob SHA-1）与三个读法都不符。
- 甲报的实际入库内容 SHA-256 = `506d5263fd546ccace539f1f67a6c896ba8fb4718dc812a789505aa3ba94909a`（主控 `sha256sum` 复算逐字相符；其 CRLF 归一化读法为 `20303062…d00a`，均非登记值）。
- 但 **`506d5263…` 也不是终态登记值**——那一版尺子头注释里还写着它自己的 SHA，正是病根本身。按同一纪律，主控本轮**把尺子头里的自记 SHA 与锚点数值整段撤掉**（只留指向验收结论与派单总表的承载说明），改后回归复跑读数不变（主树仍 7 站 / A 2 / B 5）。
- **终态登记值（v7-r2）= `dfcb17f89e957abb71b465da8c6d8eea1a84bf983e4f950d3918e646b2399863`**，由派单总表与 ORPHANFIX 承载。
- 文件 blob 自 `823eaa6` 起未被任何提交改动（`HEAD:…` == `823eaa6:…` == 工作树，git blob SHA `a0180cdc248d43ac5b7be578c428157d3433c599`）。

**成因**（主控自犯，与先前 push 计数衰减同一个病根）：我在 v7 编辑**定稿前**就取了 SHA，把该 SHA 写进 v7 的头注释里，然后再编辑那个头注释 ⇒ 一次「把某文件的读数记进该文件自身、再改该文件」。就此记下一条纪律：

> **不得把某个文件的 SHA / 读数 / 计数写进该文件自身，然后再编辑它。** 若必须自记，编辑定稿后**重新取一次值**并核对；或者把自记的读数放到**另一个文件**里（本次起尺子锚点改由验收结论与工单承载，尺子头注释只留口径说明，不复写自身 SHA）。

登记点按正确值重登：本结论 §九-2 与本节加订正戳（留历史，不静默改写）；`docs/ui/work-orders/00-主控派单总表.md` 与 ORPHANFIX 承载终态值；**尺子头自身不再复写自身 SHA**。

---

## 五、六个非同过用例复算：5 项存量红 + 1 项 flaky，均非本轮回归

全量跑录 6 个非同过（Failed 5 + Errored 1）。甲在**独立 HEAD 工作树**上复跑并留两份日志。主控逐条比对：

| 用例 | 全量跑录 | HEAD 基线复跑 | 判定 |
|---|---|---|---|
| `HB.Benchmark…Gate6_TenThousandInstances_ZeroGdiAndHeapLeak` | 红：`USER handle leak round 1 (before=40 after=41 delta=1)` | `HBGate6-复跑7例全绿.log` = Found 7 / Passed 7 / Failed 0 / Errored 0 | **flaky**，非回归 |
| `BUG009…Test_DoubleCheckedLocking_Exists` | 红 | 消息逐字节相同 | 存量红 |
| `BUG054…Test_SemaphoreReleaseFlag_Exists` | 红 | 消息逐字节相同 | 存量红 |
| `BUG059…Test_TypeWhitelist_Exists` | 红 | 消息逐字节相同 | 存量红 |
| `BUG060…Test_DefaultMaxDepth_IsReasonable` | 红 | 消息逐字节相同 | 存量红 |
| `Resilience.Timeout.PBT…Property6_TimeoutCancelsBackgroundTask` | AV（`00007FF6B080152A` / offset `234152A`） | AV（`00007FF71D1EF22A` / offset `233F22A`） | 同一根因，**地址与 offset 因 ASLR 不同** |

甲概括为「5 byte-identical + HB Gate6 flaky」。**计数略糙**：可称逐字节相同的是 **4** 条，Resilience PBT 那条的 Message 只是 AV 地址/偏移不同、根因同一（这属预期差异，不构成归因错误）。

---

## 六、主控亲跑门禁（今日，读数为交付件本身）

| 门 | EXIT | 末行读数 |
|---|---|---|
| eol | **0** | 行尾门禁通过：1736 个文件 |
| encoding | **0** | 编码门禁通过：1016 个 `.pas` + 877 个扩展面文件 |
| mojibake | **0** | 扫描 1014 个 `.pas`，丙-B 命中 0 处 |
| evidence-encoding | **0** | 扫描 1398 个 `CodeReview` 证据文件，E3 命中 240 行、在存量 21 件封顶内 |
| contract-gate | **1** | **存量红**：`DeepBase.Licensing` 两处未记 CHANGELOG 的 stable 破坏性变更 + `DeepBase.DataBinding` 不在基线内 |

取码方式：Python `subprocess.run(cmd, capture_output=True).returncode` 直取，**不过管道**；cmd 数组带 `09_工程脚本/…` 前缀。**注**：先按 `.tmp/gates.ps1`（PowerShell 5.1）跑了一次，`09_工程脚本` 被 CP936 吞成乱码路径、五门全是 `MODULE_NOT_FOUND`——改用 bash 直跑 node 后读到上表。这是已登记坑的又一次命中，纪律不变：**非 ASCII 路径不用 PowerShell 5.1 跑**。

其余独立读数：`Assert.Ignore` 在 HEAD **= 0**；`Tests/DeepBaseTests.dpr:104` 已注册 `Test.DeepBase.Browser.CDPSession.Impl`，该单元 `[Test]` = **10** 个；`AreNotSame`、`AreEqual<T>`、`AreNotEqual<T>` 在 `DUnitX.Assert.pas` 均真实存在（分别为 `:123-124` / `:82-83`）。

---

## 七、新进入条件：当场登记转 ORPHANFIX（不并入本单结案）

1. **`Tools\SeedTool` 必须补进 `Scripts/run_tests.ps1` 的 `$UnitPaths`**。探针实证：不补就只有 `F2613 Unit 'uBasicProtection' not found` 一条，**注册动作本身就会先失败**。原 ORPHANFIX 的「注册进 dpr」判据未覆盖搜索面，这是漏项。
2. **21 条里 16 条是 API 面失配，须先裁方向再修**。`Test.SeedTool.pas` 调用的 `SetData` / `SaveToFile` / `LoadFromFile` / `GetData` / `Timestamp` / `IsValid` 在 `Tools/SeedTool/uAntiTamperPackage.pas` 的 `TAntiTamperPackage` 上**一个都不存在**；真实公开面是 `EncryptImageData` / `DecryptImageData` / `CalculateSHA256` / `VerifyImageIntegrity` / `SetupDatabase` / `SaveSecureImage` / `LoadSecureImage` 等。⇒ 这不是机械修语法，须裁定「按现有 API 重写测试」还是「产品补 API」。
3. **`G9-2` 未应用**（不属 F9，归 ORPHANFIX）：10 个 CDPSession 方法里**只有 2 个**改名成 `TestContract_…_SkeletonNotFunctional` 形态，其余 8 个仍持功能名，且**结构上仍不可能失败**——典型是 `TestNavigateToValidURL`（`:113`）的 `if Success then AreEqual else Assert.Pass('Navigation failed (may be network issue)')`：`NavigateTo` 恒 False ⇒ 永远走 else ⇒ 恒绿。同类守卫 `Assert.Pass` 共 9 处，其中**只有 1 处**带规范前缀「跳过原因（…非验证）」，另 8 处是自由文本。
4. **`Test.SeedTool.pas:208` 与 `:259` 的修复在本轮不产生运行时可验性**：该文件不编译，`Assert.AreNotEqual<string>(Encrypted1, Encrypted2)` 等复原断言在 ORPHANFIX 落地前一个都不会执行。F8 让尺子站点消失是**静态面达标**，不等于运行面有牙。

据此 ORPHANFIX 由 **60 条 / 4 fixture / 6 类 G** 扩为 **81 条 / 5 fixture / 6 类 G**，并新增上述 1 的搜索面判据、2 的方向裁定前置、3 的 G9-2 全套、4 的运行面验收口径。

---

## 八、主控自查留档（第五笔起）

1. **过滤器造的正对照假绿**（§三）：我写的错误行过滤器与 dcc64 实际输出格式不符，把正对照和受验对象一起读成 0 错。教训与「`strings` 扫 `.dcu` 恒 0 命中」同型：**「0」永远先怀疑采集器**。已按「缺正对照的判断无效」补正对照后翻案。
2. **把 SHA 记进文件自身再改它**（§四）：`fc7106b3…` 是老内容的值。甲按 R6/R7 没动尺子、报给我，他没有错；这是我的第二次同类错误（前一次是 push 计数）。纪律已立：自记读数须定稿后重取，或放到别的文件。
3. **PowerShell 5.1 跑中文路径门禁**（§六）：明知 `09_工程脚本` 会遭 CP936，仍先按老脚本跑了一轮，五门 `MODULE_NOT_FOUND`。下次直接 bash 直跑。
4. **二轮 §5.1「G9-3/G9-4 未应用」是时点快照，不是终态**：该快照在三轮已被甲应用（§一 F9）。ORPHANFIX 工单里那段标注须写明「开工前状态快照 @79ba31a，三轮 68239a9 已应用，仅 G9-2 仍待办」，避免后续误读成未办。

---

## 九、本单状态

| 项 | 读数 |
|---|---|
| F1–F9 | **9/9 达成** |
| 工单外自主清理 | 13 站 B 类（逐站辨核为真修，零移柱） |
| 尺子锚点 | 基线 `79ba31a` = **25 站 / A 3 / B 22（12 文件）**；HEAD `68239a9` = **7 站 / A 2 / B 5（4 文件）**；工作树 = **7 / 2 / 5**（与 HEAD 一致，其余 6 个 `Tests/**` 改动来自跨线累积、不构成站点差） |
| 尺子 SHA | **`dfcb17f89e957abb71b465da8c6d8eea1a84bf983e4f950d3918e646b2399863`**（v7-r2，自记 SHA 已撤）。两个作废值：`fc7106b3…82e3549`（编辑定稿前所取）、`506d5263…94909a`（甲报的实际入库值，但那一版仍带自记 SHA） |
| 全量跑录 | 4989 / 4 ignored / 4979 passed / 5 failed / 1 errored；晚于代码定稿 21 分 50 秒 |
| 六非同过 | 4 逐字节存量红 + 1 ASLR 变体存量 AV + 1 flaky（HB Gate6 复跑 7/7 绿） |
| 门禁 | eol 0 / encoding 0 / mojibake 0 / evidence-encoding 0 / contract-gate 1（存量） |
| 禁动区 / push | 零触碰 / **未 push** |
| **结论** | **ACCEPTED —— CLASSG-R 结案**；3+1 项新进入条件转 `WO-20261006-MC-甲-ORPHANFIX` |

---

## 十、收尾自查：DCU 残留归因与处置（第六笔，追加于 §八 之后）

### 十-一、原检查自身被自己的输出驳回

§九 收尾时那条组合检查里，DCU 段的 `echo "(空=已清)"` 与同一命令 `find` 的输出**互相矛盾**：
`find` 打出 5 条 `Core/*.dcu`，紧跟其后的回显却断言该目录已清。**写死结论的检查行不是检查**——
它只在自己成立时才成立，一旦不成立就会把一个未经复核的结论留在交付件里。已按此改写为「先取读数、再下判断」。

### 十-二、全部读数（本节全部亲自复算，非采信任何一方自报）

| 项 | 读数 |
|---|---|
| 源目录 `.dcu` 总数（`Core` `Features` `Persistence` `VCL` `FMX` `Governance` `Tests` `Tests/Regression` `Tests/Integration` `Tests/Acceptance` `Tests/Architecture` `ThirdParty` `doQry` `Tools`） | **66 件**（Core 51 / Features 7 / VCL 8） |
| 其中 2026-10-05 23:59 之前已存在 | **0 件**（即全部为今日产物，源目录此前确为干净态） |
| `Tools/SeedTool/*.dcu` | **0 件** |
| `Tests/**` 下 `.dcu` | **0 件** |
| `.gitignore` | `*.dcu` 见第 2 行与第 113 行 ⇒ **入库影响 0** |
| 被 git 跟踪的 `.dcu` | **0 件** |

### 十-三、归因：我的两个探针可排除，但 23:10 那次编译归不了我

| 判据 | 结果 |
|---|---|
| 我的探针（`run_pair.py` POSCTRL 23:07:28 / `probe_seedtool.py` SEEDTOOL 23:08:28）落点 | `E:\temp\mc-probe-seedtool\*/dcu`，`-N0` 指定仓外输出目录 |
| 探针目录现状 | 仅剩两个 `.py`，`probe.dpr` 与 `dcu/` 已由脚本清理；`E:\temp` 全盘 `*.dcu` = **0 件** |
| 若探针泄漏，`Tools/SeedTool` 下应有 `.dcu` | **实测 0 件** ⇒ 探针未污染源目录 |
| 66 件的 birth time | 全部落在 **2026-10-06 23:10:01–05** 一个约 4 秒的编译突发内（`stat -c %w`） |
| 23:10:01–05 我的会话在做什么 | 会话时间线逐个对过：23:09:40 `git hash-object`、23:09:58 `git rev-parse HEAD:`、23:10:14 `sha256sum`、23:10:26 `ls .tmp/` + `git worktree list` —— **无任何编译命令** |
| 66 件的依赖闭包 | 含 `DeepBase.HB.Core`、`DeepBase.VCL.DeepShell.*`、`DeepBase.VCL.HB.*`、`DeepBase.LLM.*`，**不是**我两个探针（WakeWord 夹具 / SeedTool 夹具）的闭包 |
| 其他嫌疑 | 无 dcc64/bds/msbuild 进程；计划任务 `DeepCompareProbeTest` 已 Disabled 且末次运行 2026-09-16；`.git/hooks/post-checkout`、`post-commit` 均为 Qoder AI tracker、不编译；本仓当前仅本会话一个活跃会话文件 |

**结论分两层，不混写：**

1. **可证**：两个探针对源目录的污染为 **0**。⇒ ORPHANFIX v2 §三 G7「探针 dpr 未入库、DCU 残留已清」在本主控侧**成立**（仅约束主控自己的探针，不代甲背书）。
2. **不可证**：23:10:01–05 那次产生 66 件 DCU 的编译**归不了我，也没找到执行者**。按「我没找到 ≠ 不存在」的纪律，此处记为**未归因**，不写成「与我无关」，也不写成「甲所留」——两者都超出证据。

另记一笔异常：66 件的 mtime 在观察期内被反复改写（23:16:55 → 23:36:1x → 23:40:02–05 → 之后 40 秒三次采样稳定），birth 不变。改写方同样未归因。因 `.dcu` 被 ignore，该改写对入库与溯源链**无影响**；列为待观察项。

### 十-四、处置：隔离而非删除

- 66 件已 `shutil.move` 至 **`E:/temp/dcu-quarantine-20261006/`**（保留原相对路径），并落 `MANIFEST.tsv`（rel_path + bytes）⇒ **可逆、可点收**，不是 `rm -rf` 一把抹掉。
- 处置后源目录 `.dcu` = **0 件**，恢复到与今日之前一致的状态。
- `Tests/Architecture/Test.Arch.PackageBoundaries.pas:822-828` 的规则原文已核对：`Source directories must not contain .dcu artifacts` ⇒ 这 66 件若留着，构成本条红；现已不构成。

### 十-五、处置后复跑（不是「应该没问题」）

| 检查 | 读数 | 与处置前比 |
|---|---|---|
| 主控尺子 v7-r2 | `命中文件 4；总站 7；A 2；B 5` | **一致** |
| `git status --porcelain` | 25 条；5 条 ` M Tests/*.pas` 系 10-04 行尾态存量（`git diff --stat` 无内容差），非今日编辑 | **一致** |
| eol 门禁 | EXIT=0，1736 文件 | 一致 |
| encoding 门禁 | EXIT=0，1016 .pas + 877 扩展面 | 一致 |
| mojibake 门禁 | EXIT=0，丙-B 0 处 | 一致 |
| evidence-encoding 门禁 | EXIT=0，1398 件，E3 240 行在 21 件封顶内 | 一致 |
| contract-gate | EXIT=1（`DeepBase.Licensing` 2 处 stable 破坏 + `DeepBase.DataBinding` 不在基线） | 一致（存量红，非本轮引入） |

⇒ 隔离动作零回归；contract-gate 的 1 与 §六 记录同源，不因本节处置改变。

### 十-六、本节留下的两条纪律

1. **不要写死结论的检查行**。`echo "(空=已清)"` 与 `find` 同框输出即自证其伪。检查件必须「先出读数、后出判断」，判断由人（或独立步骤）基于读数下，不由 echo 下。
2. **归因要分层写**。「我的探针干净」与「这堆东西不是我留的」是两句不同强度的话。前者有证据，后者没有；把后者写成前者，就是又一次「我没找到 ≠ 不存在」。
