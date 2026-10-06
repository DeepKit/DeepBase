# WO-20261004-MC-甲-CLASSG-R 交付回执（二轮返工版）

**单号**：`WO-20261004-MC-甲-CLASSG-R`（P1 · 主控派单 2026-10-04；2026-10-05 增补 §三之附与件⑤；2026-10-06 二轮零信任验收后返工 F1–F9）
**开发**：AI 甲
**push**：**未 push**
**台账**：`docs/ui/work-orders/00-主控派单总表.md` 状态槽**零改动**（改写权归主控）

---

## 一、返工项 F1–F9 逐项交代

| 项 | 主控判据 | 我的处置 | 复算读数 |
|---|---|---|---|
| **F1** | Base64 推演订正**两处**（代码注释 + 回执正文），保留 352 断言值 | 两处都改成「344 无折行 + 4 个 CRLF = 352」，并写明来由是 `TNetEncoding.Base64.EncodeBytesToString` 每 76 字符折行；`⌈256/3⌉ = 86`（不是 88） | 本机独立探针：`SIG_BYTES=256 / WITH_BREAKS=352 / NO_BREAKS=344 / CRLF_COUNT=4`（§二） |
| **F2** | 回执产品行为结论写反了 | 改写：`SendCommand` 是桩 ⇒ `NavigateTo` **恒 False**，越过守卫先红的是**正对照** | §三.2 |
| **F3** | 删「真跑出 10 个用例」 | 删。改为如实登记「10 例全部结构上不可能失败，不计入任何已验证计数」 | §三.4 |
| **F4** | 补覆盖定稿代码的**全量** Unit 跑录并归档 | 全量 Unit 跑录（非 `--runlist` 过滤）`Found 4989 / Passed 4979 / Failed 5 / Errored 1`、编译错 0；时间戳 `17:56:53` 晚于全部受审 `Tests/**` 定稿（最新 `17:35:03`）；6 个非同过用例逐条与 HEAD 基线对照归因 | §八.1 |
| **F5** | 回执自身 doc-links EXIT=0 | 三处候选全部处理：仓根文档名加 `./` 前缀；两条不存在的路径改为**纯文字披露、不加反引号** | §八.3 |
| **F6** | R9 补给账：51/3 vs 60/4 + 两笔小额计数订正 | 差值如实登记（含我漏报的 `Speech.WakeWord` 9 条）；`AreEqual` 泛型 8 → **6**；「5 处潜伏编译错」→ **11 处 / 5 类**；另**新报 1 个文件 21 条**（`Test.SeedTool.pas`） | §九 |
| **F7** | 门禁逐道写门名 + `contract-gate` EXIT=1 披露 | 五道逐道列名与 EXIT，`contract-gate` 的存量红原文披露 | §八.2 |
| **F8** | 处置新暴露 3 站 | `Graph.pas:1194,1195`（`C2`/`C3`）补真断言；`SeedTool.pas:259`（`Encrypted1`）复原被截断注释吞掉的真断言 | §七.2 |
| **F9** | 应用 G9-3 / G9-4 | 两条 URL 断言改写为验「`NavigateTo` 恒 False」；`WaitForLoadState` 的恒反断言改写为验「恒 True」；两个用例改名带 `Contract` + `SkeletonNotFunctional` | §三.3 |

---

## 二、件② BUG013：截断归属、断言有牙齿、F1 订正

### 2.1 7 处截断的归属（`git blame` 实证）

| # | 位置 | 归属 |
|---|---|---|
| 1 | `:127` 注释被拦腰截断 | **我造成的**（CLASSG 一轮 `1101949` 按「删除冗余 Pass」把注释里的 `Assert.Pass(...)` 字样删掉） |
| 2-7 | `:109`、`:121`、`:125`、`:137`、`:147`、`:162` | **先于我存在**：属 `4ac3078e`（丙-C 2026-09-24 双编码恢复笔） |

`:127` 那行原本是 `// 由于没有实际的私钥，这里只验证概?  Assert.Pass('RSA 签名长度验证通过（需要实际私钥进行完整测试）');` —— `Assert.Pass` **写在注释里、从不执行**，所以该方法体 `Assert` 计数为 0。

我还在 CLASSG 一轮把 `:138` / `:149` 两个方法体内**唯一的** `Assert.Pass` 删了 ⇒ `Test_RSASign_IsDeterministic` 与 `Test_RSASign_DifferentContent_DifferentSignature` 双双变成零断言死测试。这两件不在工单点名范围，同属我造成的同类回归，已一并补真断言。

### 2.2 三处补真断言

私钥取 `Test.DeepBase.UpdateFixtures` 的 `TEST_PRIVATE_KEY_PEM`（PKCS#1，`LoadPrivateKeyPEM` 只解析 PKCS#1 RSAPrivateKey），三个用例共用实现段函数 `SignWithTestKey`。

| 用例 | 断言 |
|---|---|
| `Test_RSASign_HasCorrectLength` | 签名 256 字节 + Base64 352 字符 |
| `Test_RSASign_IsDeterministic` | 同私钥同内容两次签名 Base64 逐字节相同 |
| `Test_RSASign_DifferentContent_DifferentSignature` | 不同内容签名不同 |

**变异测试 M8**：把 256 改成 257 后 `Test_RSASign_HasCorrectLength` 转红（`Expected [257] but got [256]`，Failed 1）⇒ 断言有牙齿。跑录 `证据/M8-BUG013断言256改257-转红.log`。

### 2.3 F1：Base64 长度的真实来由（本机实测，非心算）

我原先写的推演「`4×⌈256/3⌉ = 4×88 = 352`，344 是漏算 padding」**两处都错**：

1. `⌈256/3⌉ = 86`，不是 88；`4×86 = 344`；
2. 差额 8 字符**不是 padding**，而是 `TNetEncoding.Base64.EncodeBytesToString` **每 76 字符插入一个 CRLF**：`344 + 4×2 = 352`。

**本机独立探针实测**（`E:\temp\opencode\b64probe`，仓外、用 256 字节确定性数据）：

```
SIG_BYTES  =256
WITH_BREAKS=352
NO_BREAKS  =344
CRLF_COUNT =4
```

代码注释（`Tests/Regression/Test.Regression.BUG013_RSASignature.pas:154-158`）与本回执 §二.2 两处已同步订正。**352 这个断言值是对的，保留**（`TEncodingUtils.Base64Encode` 的实现就是 `EncodeBytesToString`，见 `Core/DeepBase.Crypto.Encoding.pas`）。

### 2.4 途中实测到的 DUnitX / 编译器坑（登记防再踩）

| 坑 | 实测结论 |
|---|---|
| `TNetEncoding.Base64.Decode` | 按当前 ANSI 代码页解码，签名里的不可映射字符会抛 `No mapping for the Unicode character exists in the target multi-byte code page`；round-trip 断言因此只验长度 |
| `Assert.AreEqual` 两参数同型 | 泛型推断失败（E2532），须显式 `AreEqual<Integer>` / `AreEqual<string>` |
| `Assert.AreSame` / `AreNotSame` | 只接受 `TObject` 或 `IInterface`；传 `string` 是 E2250（我在探针里踩到过） |
| `Assert.Greater` / `Less` / `GreaterOrEqual` / `LessThanOrEquals` / `Ignore` / `Skip` | **DUnitX 37.0 的 Assert 类一个都没有**（40 个唯一成员，见 §六.1） |

---

## 三、件③ `CDPSession.Impl`：注册、F2/F3/F9 订正

### 3.1 为让该单元能编译而改的东西（F6 计数订正）

| 类别 | 处数 | 位置 |
|---|---|---|
| 保留字 `Implementation` 当标识符 | **2** | `RegisterTestFixture(Implementation)` → `(TTestCDPSessionImpl)`；删除 `var Implementation: TTestCDPSessionImpl;` |
| `Assert.Greater` / `Assert.Less` 不存在 | **2** | `:236` 截图大小、`:279` 耗时 |
| `AreEqual` 泛型推断失败（E2532） | **6** | `:128`、`:212`、`:242`、`:243`、`:244`、`:245` |
| `GetTickCount64` 未声明 → `uses Winapi.Windows` | **1** | `:23` |

**合计 11 处编译错 / 5 类。** 我在上一版回执里写「顺带修掉 **5 处**潜伏编译错」——那句话把**类别数**当成了**处数**，不自洽，予以订正。另 `AreEqual` 显式泛型站实测为 **6 处**（不是 8 处；另 1 处在 `Test.DeepBase.FMX.UpdateDialog.pas`，但那是既存代码、非我所加）。

修完后该 fixture 注册进 `Tests/DeepBaseTests.dpr:104`，**编译通过**（探针 `CDPSession.Impl 错误数 = 0`）。

### 3.2 F2：产品行为——`NavigateTo` 恒 False，不是「非法 URL 返回 True」

我上一版回执写「`NavigateTo('not-a-valid-url')` 在会话连通时**会返回 True**」，**方向错了**。主控亲核、我复核产品码 `Features/DeepBase.Browser.CDP.Adapter.pas`：

| 位置 | 事实 |
|---|---|
| `:330 SendCommand` | **桩**：`Result.Result := nil; Result.Error := 'Not implemented';`，无任何 IFDEF 包裹 |
| `:326 ProcessMessage` | 空实现 |
| `:245 IsConnected` | `{$ELSE}` 支（`USE_SYSTEM_WEBSOCKETS` 全仓未定义）**硬编码 `Result := False`** |
| `:220 ConnectToBrowser` | `{$ELSE}` 支 `FState := bssError; Result := False` ⇒ **恒 False** |
| `:261 NavigateTo` | `if not IsConnected then Exit(False)` ⇒ **恒 False** |

⇒ **越过守卫后先红的是正对照**（`Assert.IsTrue(NavigateTo('about:blank'))`），负向断言反而恒真。我把两条的成败关系写反了。

另：**产品当前没有任何 URL 合法性校验**（`NavigateTo` 只看 CDP 响应带不带 `result`），但**在 `SendCommand` 落地之前谈「URL 校验」没有意义**——那是一条永不执行的路径。已裁「不加 URL 校验」，归 `WO-20261006-MC-主控-CDPSKELETON`。**产品码本单零改动。**

### 3.3 F9：G9-3 / G9-4 已应用

**G9-4（件③ 两条 URL 断言）** —— 改写为验「`NavigateTo` 恒 False」这条骨架期契约，用例改名 `TestContract_NavigateTo_AlwaysFalse_SkeletonNotFunctional`（原名 `TestNavigateToInvalidURLHandling` 声称验功能处理，按裁定 B 必须改名，否则跑录统计仍会把它当功能用例计数）。

**G9-3（潜伏红）** —— 改前那条 `Assert.IsFalse(Success, '短超时（2000ms）必须等不到加载完成')` 已删除。`WaitForLoadState`（`:289-292`）是 `Result := True` 的恒真桩，那条断言一旦越过守卫就必红、且测的与声称的相反。改写为 `Assert.IsTrue(Success, '骨架期契约：WaitForLoadState 恒返回 True（桩实现）—— 若为 False，说明 CDP 适配器已落地实现，本用例须改写为功能验证')`，用例改名 `TestContract_WaitForLoadState_AlwaysTrue_SkeletonNotFunctional`。

改名后自洽性已验：全仓该单元内旧名残留 0 处；`Test.DeepBase.Browser.CDPSession.pas` 里的同名方法属**另一个单元的另一个类**（该单元未注册进 dpr），不构成冲突。

### 3.4 F3：「真跑出 10 个用例」已删除

`USE_SYSTEM_WEBSOCKETS` 全仓从未定义 ⇒ 10/10 用例**结构上不可能失败**：

| 组 | 例数 | 为什么不可能失败 |
|---|---|---|
| 带 `if not ConnectToBrowser then Assert.Pass + Exit` 守卫 | 7 | `ConnectToBrowser` 恒 False，本机 9222 未监听 ⇒ 恒走跳过支 |
| `TestConnectionEstablishmentToChrome` | 1 | `Success` 恒 False ⇒ 恒走 `Assert.Pass` 支 |
| `TestConnectionFailureToInvalidPort` | 1 | `Assert.IsFalse(Success)` 断言一个恒 False 的量 ⇒ 永不红 |
| `TestIsConnectedPropertyAfterDisconnect` | 1 | 同上 |

**如实登记：这 10 例不计入任何「已验证 / 已覆盖」计数。** 注册的价值是「至少现在会编译、且将来能红」，**不是**「验证过了」。G9-1 / G9-2 / G9-5 / G9-6（10 例全面契约化、逐 fixture 守卫命中数统计）属 `WO-20261006-MC-甲-ORPHANFIX` §五，本单只做 F9 指定的 G9-3 / G9-4。

---

## 四、尺子对账（v7 口径；v6 的 21→6 作废）

**尺子**：`CodeReview/_audit_recheck/classgr_ruler_takenotread.js`，**我未改一字**。

| 侧 | v6 报 | **v7 实为** |
|---|---|---|
| 基线（`79ba31a`，Tests/ 与 HEAD 零 diff） | 21 站 / A 2 / B 19 | **25 站 / A 3 / B 22** |
| 我的工作树（F8 处置前） | 6 站 / A 1 / B 5 | **10 站 / A 2 / B 8** |
| **我的工作树（F8 处置后 · 终态）** | — | **7 站 / A 2 / B 5** |

v6 的 `21/6` 是**尺子漏掩 4 站**（`strip` 只抹 `{$…}` 与 `'…'`，不抹行注释与块注释 ⇒ 注释里提到的同名标识符被当成读取），不是少做。v7 由主控修并入库。

**终态 7 站逐站归属**：

| 站 | 类 | 归属 |
|---|---|---|
| `Tests/Test.DeepBase.Payment.Integration.pas:257` `Test_Decrypt_KnownVector` ← `Decrypted` | A | **ZEROASSERT**（其判据9 清单第 77 行）⇒ 本单只登记交叉引用 |
| `Tests/Test.SeedTool.pas:208` `Test_VerifyDataIntegrity_Invalid` ← `HMAC` | A | **ZEROASSERT**（其判据9 清单第 103 行）⇒ 不在本单 |
| `Tests/Test.DeepBase.Performance.pas:380 / :396` ← `Value` | B | benchmark 防编译器消除赋值 ⇒ **登记保留**（工单口径：禁止补无意义断言充数） |
| `Tests/Test.DeepBase.PerformanceSuite.pas:551 / :577 / :604` ← `ReadData` | B | 同上 |

⇒ **本族（取了不用）候选已归零；余下 2 站 A 类均属 ZEROASSERT 名下、5 站 B 类为显式登记。**

### 4.1 ⚠ 尺子 SHA 与主控登记不符 —— 报主控（按 R6/R7，我不改尺子）

| 项 | 值 |
|---|---|
| 主控在工单/台账登记的 v7 SHA256 | `fc7106b3047a5e12cf0afabb4ea5b2b167f2e1c573c0717fdf1a4b75882e3549` |
| **实际入库内容的 SHA256**（`git cat-file blob a0180cdc…`，纯 LF、无 BOM，5231 字节） | **`506d5263fd546ccace539f1f67a6c896ba8fb4718dc812a789505aa3ba94909a`** |
| 工作区文件 SHA256（与 blob 逐字节相同） | 同上 `506d5263…` |
| 把同一内容转成 CRLF 后的 SHA256 | `d979ae9032f86d01eb1bbf62cd6675ff8856f8310793baa8751a6f0dd000abee` |
| v6（`8b975e1`）的 SHA256 | `94361b11554d25aa5a39430d0d2ecb152a24694a998852a20e6c490ab7b4ba7f`（与上一轮登记吻合） |

**三种读法（LF / CRLF / v6）都不等于 `fc7106b3…`**，且该文件自 `823eaa6` 起未被任何提交改动过（HEAD blob == `823eaa6` blob）。最可能是主控在 v7 编辑定稿前就取了 SHA。**请主控复核并重新登记**；我按纪律不动尺子、不凑数。

### 4.2 我自己尺子的三处缺陷（自报，第三轮仍有效）

1. **`var` 段扫描范围错**：从 `beginAt+1` 起扫，而方法顶层 `var` 在**声明行与 `begin` 之间** ⇒ 顶层 `var` 从未被读入，赋值目标在其中的整族漏站（直接导致我漏掉 2 个官方锚点）。
2. **不支持逗号多声明**（`LExpertA, LExpertEmpty: TPersonaProfile;`）。
3. **分类初版只统计赋值之后的 `Assert`**，把环境守卫误当验证。

第 4 条（我上一轮新报的）：**官方尺子与我的尺子都把注释当正文** —— 我给 5 个 benchmark 登记站加的说明注释里含变量名，尺子把注释里的名字当成「已读」，**5 个站从尺子上凭空消失**（读数一度变成 1 站）。已回退那两处注释，登记理由只写台账。**这条现已由主控在 v7 里根治**（先抹字符串再抹注释），我的教训是：**改尺子读数前必须先问「是我的尺子错，还是我改的东西让尺子看不见了」。**

---

## 五、件④ 判据 5 表述订正（F5 已闭环）

我在 FAILCLOSED / ORPHANRED 回执里写过「白名单相关的四个名字在产品里一个都不存在」。**这句话是错的**，逐个 `git grep -w` 复扫（限产品目录）后坐实：

| 名字 | 实际位置 | 状态 |
|---|---|---|
| `AllowedTypes` | `Core/DeepBase.EventBus.pas:1239`（另见 1268/1283/1285） | **真实存在** |
| `IsValidEventType` | `Core/DeepBase.EventBus.pas:260`（声明）/`:718`（守卫点）/`:1237`（实现） | **真实存在** |
| `ALLOWED_TYPES` | `Core/DeepBase.Serialization.pas:782`（另见 795/797） | **真实存在** |
| `IsAllowedType` | `Core/DeepBase.Serialization.pas:177`（声明）/`:779`（实现） | **真实存在** |
| `IsTypeAllowed` / `ValidateType` | — | 确实不存在（真名是 `IsAllowedType`） |

订正后的准确表述：**产品里有两道白名单，不是一道** ——

1. `Serialization`：`IsAllowedType` + `ALLOWED_TYPES`，在 **4 个反序列化入口** L1331 / L1714 / L1773 / L2039 强制；
2. `EventBus`：`TEventBus.IsValidEventType` + 白名单数组 `AllowedTypes`，对事件类型做「`T` 前缀可信 + 黑名单」校验，BUG073 仍被它守住。

ORPHANRED 的 R3「白名单防线不存在」**仍被推翻**（防线存在且被强制），但推翻它的理由不是「名字全错」，而是「`AllowedTypes` 属另一道防线、grep 找错了单元」。已同步订正至 `CodeReview/20261004-AUDIT-甲-CLASSG-交付回执.md` §七 与 `CodeReview/20261004-AUDIT-甲-CLASSG-证据/02-判据2判据5-四件真断言与ORPHANRED纠正.md`。

---

## 六、件⑤ `Assert.Ignore` 缺陷

### 6.1 事实与责任

**DUnitX 37.0 的 `Assert` 类没有 `Ignore`，也没有 `Skip`。** 证据链：

- 全机两份 `DUnitX.Assert.pas`（`D:\ProgramData\delphi\DUnitX\Source\` 与 Studio 37.0 `source\DunitX\`）SHA256 逐字节相同 `765fd68099c4489e24756de963413b0bc6b6409974ec2db73d935180bb5f2b1d`；
- 正则扫 `\bIgnore\b|\bSkip\b` 两侧均为空；
- 108 条声明行 = **40 个唯一成员名**（`Pass`/`Fail`/`IsTrue`/`IsFalse`/`AreEqual`/`AreNotEqual`/`AreSame`/`AreNotSame`/`IsNull`/`IsNotNull`/`WillRaise`/`WillNotRaise`/`InheritsFrom`/`IsType`/`Contains` 等），**集合外一律不存在**；
- `TestDeepInsight.DUnitX` 不是含 `Ignore` 的 fork（只在 `{$IFDEF TESTDeepInsight}` 内，而 dproj 的 `DCC_Define` 仅 `RELEASE`/`DEBUG`）。

**我在 `1101949`（CLASSG 一轮）把 15 处 `Assert.Pass` 换成了一个不存在的成员** —— 责任在我。两轮零信任验收 + 四道门全绿都没抓到，是因为那 15 处所在单元**从未注册进 dpr、从未编译**。

**R9 补给账（我自己的第二笔）**：HEAD 的 BUG013 该成员计数为 0（那 3 处在 `{$IFDEF MSWINDOWS}` 的 `{$ELSE}` 内，Win64 编译掉），我在本轮**新写**的 3 处是**新引入的**。我自报「我没动那 15 处、等裁定」的同一笔改动里，又新增了同一个不存在的 API。如实登记。

**我上一版回执里另一句错的**：「一旦这三个 fixture 被并入主测试工程，`Tests Ignored` 就会随之上升」——并入的那一刻就是编译失败，不会有任何计数变化。

### 6.2 处置（口径：`Assert.Pass` + 点明「跳过而非验证」，恢复 `1101949` 可编译形态）

| 文件 | 站点 |
|---|---|
| `Tests/Test.DeepBase.Browser.Session.Impl.pas` | 7 |
| `Tests/Test.DeepBase.Browser.WebElement.Impl.pas` | 6 |
| `Tests/Test.DeepBase.Browser.CDPSession.Impl.pas` | 1 |
| `Tests/Test.DeepBase.FMX.UpdateDialog.pas` | 1 |
| 本单新写的 3 处（BUG013 非 Windows 分支） | 3 |
| **代码站点合计** | **18** |
| `Tests/Test.DeepBase.Browser.Session.Impl.pas` 注释（说明为何回退） | 1 |

处置后 `git grep "Assert.Ignore" -- Tests` = **0 行**（连注释里也不出现该 token，避免将来的门禁按字面 grep 误判）。

**明确记录的代价**：这些「没验成」的情形**不进 `Tests Ignored` 计数**（DUnitX 37.0 无运行时 skip，无处可记），会混进 `Passed`。这是恢复可编译形态的已知代价。

### 6.3 编译验证（这 15 处所在单元有三个不在编译路径上 ⇒ 立探针）

| 探针 | 结果 |
|---|---|
| 改后 **15 条语句逐字**抽进只 `uses DUnitX.TestFramework` 的单元 | **0 错误** ⇒ 15 条语句语法与签名全部合法 |
| `Test.DeepBase.Browser.Session.Impl` | **29 条既存编译错** |
| `Test.DeepBase.Browser.WebElement.Impl` | **19 条既存编译错** |
| `Test.DeepBase.FMX.UpdateDialog` | **3 条既存编译错** |

这 51 条**全部先于本单存在、且都不在我改的行上**。根因分三类：前两个单元的 `var Implementation: ...`（保留字，与件③ 同一病灶）；`UpdateDialog` 的 override 非虚 + 缺 `System.Math` + `Queue` 无匹配重载。

**根因防再发由主控 GATEAPICHK 承担**（`Assert.X` × `DUnitX.Assert.pas` 成员集合比对 + SHA256 钉死）。**主控在 §三 已记一条更深的边界**：API 存在性门抓不到「签名对、行为假」，**API 存在性 ≠ 编译通过 ≠ 行为被验证**，三者是三道不同的关——本单的 `WaitForLoadState` 潜伏红正是第二道关漏掉的。

---

## 七、B 类处置台账

逐站台账见 `CodeReview/20261004-AUDIT-甲-CLASSG-R-证据/B类处置台账.tsv`（表头 + 32 行 = 官方 19 站 + 官方 A 类 1 站 + 我方差值 8 站 + 尺子 v7 新暴露 4 站；每行含处置方式、判别力所在与当前行号）。

处置分布（官方 19 站）：**删死局部 13 站、补真断言 1 站、登记保留 5 站**。另有我方尺子差值里的 1 站真死局部同口径处置，全单合计删死局部 14 站。

### 7.1 我自己制造并已修掉的一次误伤（自报）

我用 `File.ReadAllText(...).Replace(旧, 新)` 做批量替换，而 `Replace` **替换全部匹配**：

| 文件 | 我以为改的站数 | 实际改的站数 | 其中**误伤** |
|---|---|---|---|
| `Tests/Regression/Test.Regression.BUG324_WorkerQueueCallbackSafety.pas` | 1 | **10** | **9**（那 9 站随后都有 `GetJob(LJobId)`，删掉赋值会让 `LJobId` 未初始化即被读） |
| `Tests/Test.DeepBase.Commerce.pas` | 1 | **9** | **8**（那 8 站随后都有 `Order.OrderId` / `BeginPayment(Order.OrderId)` 等读取，会直接编译失败或行为错乱） |

发现方式：处置后清点各文件里「裸调用」总数，与 HEAD 版逐一对账，多出来的即为误伤。**已 `git checkout --` 回退这两个文件到 HEAD**，改用带唯一上下文的定点编辑重做，并复验：Commerce 的裸 `FService.CreateOrder(` 只多出我那 1 处（HEAD 另有 2 处既存裸调用）、BUG324 的裸 `FQueue.Enqueue(` 只多出我那 1 处（HEAD 为 0）。

**教训**：`String.Replace` 不是定点替换。凡要改「尺子点名的某一站」，必须带唯一上下文用定点编辑，或先断言匹配数 == 1 再落盘。

### 7.2 F8：新暴露 3 站的处置

主控尺子 v7 剥掉注释后暴露 3 站在我与本仓任何台账里都无主的站。两站的掩蔽者都是**行尾注释里提到同名变量**。

| 站 | 掩蔽者 | 处置 |
|---|---|---|
| `Tests/Test.DeepBase.Graph.pas:1194` `Test_Siblings` ← `C2` | 行尾 `// C2 and C3` | **补真断言**：`Sibs[0]`/`Sibs[1]` 逐个核对「是 C2/C3 之一」且 `AreNotSame(C1, …)` 排除自身 |
| `Tests/Test.DeepBase.Graph.pas:1195` `Test_Siblings` ← `C3` | 同上 | 同上（同一处改动一并覆盖两站） |
| `Tests/Test.SeedTool.pas:259` `Test_Encrypted_Different_Each_Time` ← `Encrypted1` | 行尾 `// 解密后的数据应和原数据相同` | **复原被截断注释吞掉的两条真断言**：`AreNotEqual<string>(Encrypted1, Encrypted2)` 与 `AreEqual<string>(Original, DecryptSensitiveData(Encrypted1))` |

`SeedTool` 那两条断言不是我发明的：HEAD 里它们**逐字**躺在注释尾巴上（早期 encoding 损伤把换行吃掉、断言整行落进 `//`），我照原样复原成代码。**未触碰** 同文件 `:203-211` 的 `Test_VerifyDataIntegrity_Invalid`（A 类、唯一真断言整行在注释里）—— 按裁定它归 ZEROASSERT 判据9 清单第 103 行，**不在本单**。

验证：`Test.DeepBase.Graph` 已注册进 dpr，全量跑录覆盖；另立探针单独编译该单元 **0 错误**。`Test.SeedTool` **未注册**（全仓任何 dpr/dproj 对它 0 命中）且有 **21 条既存编译错**（见 §九），故我改的那 3 条断言**无法用编译通过正面验证**；我改前改后各编译一次，**错误 multiset 完全相同（21 = 21，无新增无消失）**，并另立探针确认 `AreNotEqual<string>` / `AreEqual<string>` 两种形态在 DUnitX 37.0 下合法。

---

## 八、跑录与门禁

### 8.1 跑录（全部经 `Scripts/capture_test_run.ps1`，进程级重定向 + ACP 单次解码 + 往返守卫）

| 文件 | 内容 |
|---|---|
| `证据/全量-Unit.log` | **全量 Unit 套件**（无 `--runlist` 过滤）：`Found 4989 / Ignored 4 / Passed 4979 / Failed 5 / Errored 1`，编译错 **0** |
| `证据/全量-溯源.json` | 原始字节 SHA256 + 所用码页 + 往返结论 |
| `证据/HEAD基线-六个非同过用例复跑.log` | **在 HEAD（`575078b`）的独立 worktree 上**跑同一批 6 个 fixture 作基线对照：`Found 24 / Passed 19 / Failed 4 / Errored 1` |
| `证据/HBGate6-复跑7例全绿.log` | HB Gate6 那条 flaky 用例在本工作树复跑 `7/7` 全绿 |
| `证据/绿基线-BUG013五例与CDPSession十例.log` | `--runlist` 过滤跑 15 例（件②五例 + 件③注册后十例），定稿代码复跑 `15/15` 全绿 |
| `证据/M8-BUG013断言256改257-转红.log` | M8 变异转红 |

**时间戳合规**：受审 `Tests/**` 共 15 个文件，最新定稿 `2026-10-06 17:35:03`；归档的全量跑录 `2026-10-06 17:56:53`，**晚于全部定稿**。

#### 8.1.1 全量跑录的 6 个非同过用例 —— 逐条归因（不采信「与我无关」的断言，做了基线对照）

在**未含我任何改动的 HEAD** 上另起 worktree 跑同一批 6 个 fixture，读数与失败消息**逐字相同**的有 5 条：

| 用例 | 本工作树全量跑录 | HEAD 基线跑录 | 归因 |
|---|---|---|---|
| `Test.Regression.BUG009_LoggingRace…Test_DoubleCheckedLocking_Exists` | Failed | **Failed（消息逐字相同）** | 源码扫描型用例，扫的是我零改动的产品码 |
| `Test.Regression.BUG054_SemaphoreLeak…Test_SemaphoreReleaseFlag_Exists` | Failed | **Failed（逐字相同）** | 同上 |
| `Test.Regression.BUG059_JsonDeserializationType…Test_TypeWhitelist_Exists` | Failed | **Failed（逐字相同）** | 同上；这条就是 CLASSG 回执里记录的「grep 错标识符造成的假红」 |
| `Test.Regression.BUG060_SerializationDepth…Test_DefaultMaxDepth_IsReasonable` | Failed | **Failed（逐字相同）** | 同上 |
| `Test.DeepBase.Resilience.Timeout.PBT…Property6_TimeoutCancelsBackgroundTask` | Errored（AV） | **Errored（AV，同一偏移量级）** | 既存 AV，与本单无关；**如实上报，不隐藏** |
| `Test.DeepBase.HB.Benchmark…Gate6_TenThousandInstances_ZeroGdiAndHeapLeak` | Failed（USER handle delta=1） | Passed | **flaky**：本工作树复跑该 fixture `7/7` 全绿（`证据/HBGate6-复跑7例全绿.log`）。它探的是进程句柄泄漏，与本单改动面无交集 |

**结论**：全量跑录的 6 个非同过用例**全部先于本单存在或为环境抖动**，我的改动面（`Tests/**` + `CodeReview/**`）未新增任何失败。5 条源码扫描型用例与 1 条 AV 属既有跟踪项（AV 那条建议主控单派），**不在本单平账**。

### 8.2 门禁（F7：逐道写门名）

| 门 | 脚本 | EXIT |
|---|---|---|
| `eol-gate` | `09_工程脚本/eol-gate/check_eol.js` | **0** |
| `encoding-gate` | `09_工程脚本/encoding-gate/check_pas_encoding.js` | **0** |
| `mojibake-gate` | `09_工程脚本/mojibake-gate/check_mojibake.js` | **0** |
| `evidence-encoding-gate` | `09_工程脚本/evidence-encoding-gate/check_evidence_encoding.js` | **0** |
| **`contract-gate`（第五道，我上一版漏报）** | `09_工程脚本/contract-gate/check_contract.js` | **1（存量红）** |

**`contract-gate` EXIT=1 的原文披露**（主控与我复跑读数一致）：

```
契约门禁失败：扫描 19 单元，stable 破坏性变更 2 项:
  DeepBase.Licensing: 公开签名消失/改写 2 处（须记 CHANGELOG 并重新生成基线）:
      interface uses System.SysUtils, System.JSON, …, DeepBase.TimeGuard
      type TLicensingTier = (ltFree, ltPro)
  stable 单元 DeepBase.DataBinding 不在基线内（新纳入稳定的单元须发版时写入基线）
```

**非我引入**：我的改动面为 `Tests/**` + `CodeReview/**`，`Core/**`、`Features/**`、`VCL/**`、`FMX/**`、`09_工程脚本/**`、`Scripts/**` 零改动（`git status --porcelain` 对这些目录为空）。按 ORPHANFIX §四第 3 条，本单**只披露不平账**。

**「五门中四门 0、一门存量红 1」是本单的准确口径**；我上一版写「四门 EXIT=0」既未枚举门名、也没提第五道，是本仓「门禁口径未枚举」第 3 次，已订正。

### 8.3 doc-links（F5）

| 文件 | EXIT |
|---|---|
| 本回执 | **0** |
| `CodeReview/20261004-AUDIT-甲-CLASSG-交付回执.md` | **0** |
| `CodeReview/20261004-AUDIT-甲-CLASSG-证据/02-判据2判据5-四件真断言与ORPHANRED纠正.md` | **0** |
| `CodeReview/20261004-AUDIT-甲-CLASSG-R-证据/B类处置台账.tsv` | **0** |

**我上一版为什么不过**：正文用反引号包了三条 doc-links 候选 —— 一条仓根文档裸名（无路径分隔符 ⇒ 按回执所在目录解析）、两条**本就不存在**的路径（我只是在披露存量断链，反引号一包就被当成候选）。修法：仓根文档名加 `./` 前缀；不存在的两条改为**纯文字披露、不加反引号**，并同时给出它们的真实路径（`Persistence/DeepBase.ORM.pas` 与 `Core/DeepBase.Math.pas`）。

**该脚本默认目标（仓根 `./ARCH-QUICKSTART.md`）全仓跑仍是 EXIT=1、断链 8 条** —— 那是存量，**我未改该文件，也不把断链算进本单成绩**。

---

## 九、R9 补给账：我的自报 vs 主控复算（F6）

| 项 | 我上一版自报 | 主控复算 | 差 | 我的认账 |
|---|---|---|---|---|
| 未注册 fixture 既存编译错 | **51 条 / 3 文件** | **60 条 / 4 文件** | **+9** | **我漏报整份文件** `Tests/Test.DeepBase.Speech.WakeWord.pas`：`GetCurrentProcessHandleCount` 未声明 5 处 + `Assert.LessThanOrEquals` 不存在 4 处。该文件与 HEAD 零 diff，我从未碰过它，却没被我的探针扫到 —— 我的探针只针对**件⑤处置过的 4 个文件**，是范围性漏报，不是数字错 |
| 件③ `AreEqual` 泛型推断 | **8 处** | **6 处**（CDPSession.Impl 内） | −2 | 计数错，已按 6 处订正（§三.1） |
| 件③「顺带修掉的潜伏编译错」 | **5 处** | 五类相加 ≥ 11 | 不自洽 | 我把**类别数**当成了**处数**，实为 **11 处 / 5 类**，已订正 |

### 9.1 我本轮新报的一笔（此前无人提过）

`Tests/Test.SeedTool.pas` —— F8 要我处置 `SeedTool.pas:259`，我为此编译该单元，发现它**也从未注册进任何 dpr/dproj**（全仓 0 命中），且有 **21 条既存编译错**（与 HEAD 逐条相同，我未新增）：

- `E2029 ')' expected but ';'` ×3（`:190`、`:222`、`:247` —— 形如 `Assert.AreEqual(64, Integer(Length(Hash));` **少一个右括号**）
- `E2003 Undeclared identifier` ×15（`SetData` ×4、`SaveToFile` ×2、`LoadFromFile`、`GetData` ×2、`TBasicProtection.*` 等）
- `E2532` 泛型推断 ×1

⇒ **未注册且编译不过的 fixture 是 5 个，不是 4 个；既存编译错总数是 81 条，不是 60 条。** 归 `WO-20261006-MC-甲-ORPHANFIX`（其 §〇 需从 4 文件 60 条扩到 5 文件 81 条），**请主控据此扩单**。我没有擅自把它并进本单，因为 ORPHANFIX 的 60 条清单是主控逐站实测钉死的。

---

## 十、未取得 / 未做 / 报主控（诚实收窄）

| 项 | 状态 | 说明 |
|---|---|---|
| 件③ 两条断言的实跑验证 | ❌ **未取得，且结构上不可取得** | `ConnectToBrowser` 恒 False ⇒ 守卫恒命中。已按裁定 B 改写为契约断言，但**仍不计入已验证**（§三.4） |
| 产品侧 URL 校验 | 📌 **只报不改，已裁不加** | `Features/DeepBase.Browser.CDP.Adapter.pas:330 SendCommand` 是桩；已裁归 CDPSKELETON |
| 4 个未注册 fixture 的 60 条既存编译错 | 📌 **只报不改** | 已派 `WO-20261006-MC-甲-ORPHANFIX`（P1，责任人甲） |
| 第 5 个未注册 fixture（`Test.SeedTool.pas`）21 条 | 📌 **新报，请主控扩单** | §九.1 |
| 件⑤ 的 Ignored 计数 | ❌ **不可得** | DUnitX 37.0 无运行时 skip，这些「没验成」情形会混进 `Passed` |
| **尺子 v7 的 SHA256 与登记值不符** | 📌 **报主控** | §四.1：实际入库 `506d5263…`，登记 `fc7106b3…`，三种读法都不符，我按纪律不动尺子 |
| 我方尺子 36 站零真断言 | 📌 **判归 ZEROASSERT** | 按工单划界，本单不改 |
| `LLM.Manager:512` / `LLM:644` / `ORM:497` | ✅ **登记保留** | 值确实被读（nil-safe 的 `.Free`），不属「取了不用」，也不该删 |
| `IntentClarification.Round2.PBT:249` | ✅ **幻影站已撤** | 官方尺子认定 |