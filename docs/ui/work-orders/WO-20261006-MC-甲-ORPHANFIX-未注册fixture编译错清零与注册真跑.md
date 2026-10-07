# WO-20261006-MC-甲-ORPHANFIX 未注册 fixture 编译错清零 + 注册真跑 + 类 G 收口（P1 · v2 扩写）

**单号**：`WO-20261006-MC-甲-ORPHANFIX`
**派单**：主控 2026-10-06 由 `WO-20261004-MC-甲-CLASSG-R` 验收结论当场派生
**优先级**：**P1** —— 甲已按下停并指名报主控，属已披露未决项；且 5 个 fixture 长期不编译＝四门与跑录对它们全盲。
**版本**：**v2（2026-10-06 主控三轮复算后扩写）** — 范围由 **60 条 / 4 fixture / 6 类 G** 扩为 **81 条 / 5 fixture / 6 类 G**，并新增 4 项进入条件（§六）。v1 内容全部保留有效。
**责任**：甲。**只改 `Tests/**`**。`Core/**`、`Features/**`、`VCL/**`、`FMX/**`、`09_工程脚本/**` 是禁动区，本单不得为让测试编译通过而改产品码。

---

## 〇、来源与甲的原报告

甲在 CLASSG-R 回执报：「`Browser.Session.Impl`(29 错) / `Browser.WebElement.Impl`(19 错) / `FMX.UpdateDialog`(3 错) 共 51 条既存编译错，前两处根因是拿 `Implementation` 当变量名（件③已修过同一病灶）；修它 + 注册进 dpr 超出 H15 授权。」

**主控复算结果：三个数字逐个精确命中，但范围漏了一整个文件。**

| 文件 | 甲报 | 主控 dcc64 探针实测 | 差 |
|---|---|---|---|
| `Test.DeepBase.Browser.Session.Impl.pas` | 29 | 29 | 0 |
| `Test.DeepBase.Browser.WebElement.Impl.pas` | 19 | 19 | 0 |
| `Test.DeepBase.FMX.UpdateDialog.pas` | 3 | 3 | 0 |
| **`Test.DeepBase.Speech.WakeWord.pas`** | **未报** | **9** | **+9** |
| **`Test.SeedTool.pas`** | **未报** | **21** | **+21** |
| 合计 | 51 / 3 文件 | **81 / 5 文件** | +30 |

`Speech.WakeWord` 与 HEAD **零 diff**（甲从未碰过它）。`Test.SeedTool.pas` 同理从未在任何 dpr/dproj 注册过。按 CLASSG-R 已立的 **R9 补给账纪律**，甲须在回执如实登记本次自报与复算的差值。

**v2 增补说明（2026-10-06 主控三轮）**：`Test.SeedTool.pas` 的第 5 个 fixture 身份由甲在 CLASSG-R 三轮报告里新报，他明说**没有擅自并进本单**（「ORPHANFIX 的 60 条清单是主控逐站钉死的」）——这个停工判断正确，予以肯定。主控按正对照纪律独立复算后确认 21 条为实，据此扩写本单。

**探针方法（甲可按此复算）**：写一个只 `uses` 目标单元的 console dpr，用 `Scripts/run_tests.ps1` 同一套 `-U` 搜索路径与 `-NS` 命名空间跑 `dcc64 -Q`，`grep -c 'Error:'` 计数。探针 dpr 放仓外临时目录，**不得入库、不得留在仓内**；跑完清理（主控实测 dcc64 会按 BUG-285 把依赖 DCU 写进 `Core/`、`Features/`、`VCL/` 源目录，须递归清掉，否则架构测试会红）。

---

## 一、81 条错误逐站清单（主控实测，甲逐条根因）

### 1. `Test.DeepBase.Browser.Session.Impl.pas` — 29 条

| 行 | 错误 | 主控观察 |
|---|---|---|
| :82 | E2029 ×2（`Identifier expected but 'IMPLEMENTATION'` / `Declaration expected but ':'`） | **保留字 `Implementation` 被当标识符用** |
| :84 | E2029 `Declaration expected but 'IMPLEMENTATION'` | 同上 |
| :143 :163 :186 :204 :224 :244 :275 :293 :309 :340 | E2035 `Not enough actual parameters` ×10 | **方法调用实参个数与产品签名不符**——不是语法问题，需逐个核产品签名 |
| :251 | E2003 `Greater` | **`Assert.Greater` 不存在**（DUnitX 37.0 仅 40 个唯一成员） |
| :257 :258 :259 | E2532 `Couldn't infer generic type argument for method 'AreEqual'` ×3 | 泛型推断失败，同件③已修过的病灶 |
| :267 :285 | E2003 `TWebWebElement` ×2 | 未声明标识符 |
| :280 | E2029 `')' expected but identifier 'Handle' found` | `Handle` 相关 |
| :298 | E2003 `GreaterOrEqual` + E2008 `Incompatible types` | **`Assert.GreaterOrEqual` 不存在** |
| :394 :410 | E2008 `Incompatible types` ×2 | 类型不匹配 |
| :399 | E2003 `TJSONArray` | 未声明标识符 |
| :421 | E2029 `'DO' expected but identifier 'Count' found` | 语句结构被上游错误带偏 |
| :430 | E2029 ×3（`IMPLEMENTATION`） | 保留字病灶的级联 |

### 2. `Test.DeepBase.Browser.WebElement.Impl.pas` — 19 条

| 行 | 错误 | 主控观察 |
|---|---|---|
| :72 | E2029 ×2（`IMPLEMENTATION`） | **同一保留字病灶** |
| :74 | E2029 `IMPLEMENTATION` | 同上 |
| :64 :66 :68 | E2065 `Unsatisfied forward or external declaration` ×3 | 上游 :72/:74 破坏的级联 |
| :83 | E2035 `Not enough actual parameters` | 产品签名不符 |
| :107 :124 :140 :156 :197 :248 :276 | E2003 `Handle` ×7 | 未声明标识符（疑缺 uses 或成员名错） |
| :292 | E2003 `TRect` | 未声明标识符 |
| :306 | E2003 `Greater` ×1 + E2066 `Missing operator or semicolon` | **`Assert.Greater` 不存在** |
| :309 :312 | E2029 ×2（`ELSE` / `'.'`） | 级联 |

### 3. `Test.DeepBase.FMX.UpdateDialog.pas` — 3 条

| 行 | 错误 | 主控观察 |
|---|---|---|
| :66 | E2170 `Cannot override a non-virtual method` | override 了一个非虚方法 |
| :109 | E2003 `IfThen` | 未声明标识符（`System.Math` 未被 uses） |
| :110 | E2250 `There is no overloaded version of 'Queue' that can be called with these arguments` | `Queue` 无匹配重载 |

### 4. `Test.DeepBase.Speech.WakeWord.pas` — 9 条（**甲整份漏报**）

| 行 | 错误 | 主控观察 |
|---|---|---|
| :68 :102 :138 :174 :194 | E2003 `GetCurrentProcessHandleCount` ×5 | 未声明标识符（`Winapi.Windows` 未被 uses） |
| :81 :122 :160 :202 | E2003 `LessThanOrEquals` ×4 | **`Assert.LessThanOrEquals` 不存在** |

**错误类型分布**：E2003 ×24／E2029 ×13／E2035 ×11／E2532 ×3／E2065 ×3／E2008 ×3／E2250 ×1／E2170 ×1／E2066 ×1，合计 **60**。

---

### 5. `Test.SeedTool.pas` — 21 条（**主控三轮正对照复算，甲整份漏报**）

**v2 新增。** 探针实测（正对照：`Test.DeepBase.Speech.WakeWord.pas` = 9 条 E2003，与上表第 4 行逐行号吻合；探针构造见 §〇 末）⇒ `Test.SeedTool.pas` = **21 条 `Error:` + 1 条 `Fatal:`**（`F2063 Could not compile used unit`，是下游后果，不计入 21）。

| 行 | 错误 | 根因 |
|---|---|---|
| `:190` | E2029 `')' expected but ';' found` | `Assert.AreEqual(64, Integer(Length(HMAC));` —— **少一个右括号** |
| `:222` | E2029 同上 | `Assert.AreEqual(64, Integer(Length(Hash));` —— 同上 |
| `:247` | E2029 同上 | 同上 |
| `:294` | E2003 `SetData` | **API 面失配** —— `TAntiTamperPackage` 无 `SetData` |
| `:297` | E2003 `SaveToFile` | 同上，无 `SaveToFile` |
| `:315` `:316` | E2003 `SetData` ×2 | 同上 |
| `:317` | E2003 `SaveToFile` | 同上 |
| `:324` | E2003 `LoadFromFile` | 无 `LoadFromFile` |
| `:325` | E2003 `GetData` + E2532 `Couldn't infer generic type argument for 'AreEqual'` | 无 `GetData`；E2532 是上一条的连带 |
| `:326` | E2003 `GetData` + E2532 同上 | 同上 |
| `:340` | E2003 `SetData` | 无 `SetData` |
| `:342` | E2003 `SaveToFile` | 无 `SaveToFile` |
| `:358` | E2003 `SetData` | 无 `SetData` |
| `:359` | E2003 `Timestamp` | 无 `Timestamp` |
| `:374` | E2003 `SetData` | 无 `SetData` |
| `:376` | E2003 `SaveToFile` | 无 `SaveToFile` |
| `:390` | E2003 `LoadFromFile` | 无 `LoadFromFile` |
| `:392` | E2003 `IsValid` | 无 `IsValid` |

**构成**：少括号 **3** 条 + `E2003 Undeclared identifier` **16** 条 + `E2532` **2** 条 = **21**。

**这 21 条不是同一类病灶，不可一把尺子修**：

- **3 条少括号**是机械语法错，直接补右括号即可。
- **16 条 `E2003` + 2 条 `E2532` 是 API 面失配**，须先裁方向（见 §六-2）。`Tools/SeedTool/uAntiTamperPackage.pas` 的 `TAntiTamperPackage` 真实公开面是：`Initialize` / `SetupDatabase` / `UpgradeDatabase` / `ClearTable` / `ReseedMinimal` / `CalculateSHA256`（`CalculateMD5` 已 deprecated）/ `EncryptImageData` / `DecryptImageData` / `VerifyImageIntegrity` / `SaveSecureImage` / `LoadSecureImage` / `HandleSecurityViolation` / `GetDefaultConfig`，以及两个自由函数 `HexToBytes` / `BytesToHex`。测试里调的 `SetData` / `SaveToFile` / `LoadFromFile` / `GetData` / `Timestamp` / `IsValid` **一个都不存在**。

**另有一条不在 21 条里、但会先拦住的搜索面问题**：`Test.SeedTool.pas:98` `uses uBasicProtection, uAntiTamperPackage;`，这两个单元在 `Tools/SeedTool/`，**不在 `Scripts/run_tests.ps1` 的 `$UnitPaths` 内**。探针实证：按现有搜索面跑只有 `F2613 Unit 'uBasicProtection' not found` 一条。⇒ 见 §六-1。

---

## 二、必做

### 1. 81 条编译错逐条根因并清零

**硬约束：不得发明 API。** 本单最危险的失效模式与 CLASSG-R 件⑤完全同构——「把不存在的方法写进去让编译过」。铁律：

- `Assert.*` 只能用 `DUnitX.Assert.pas` 实际声明的 **40 个唯一成员**（`Pass`/`Fail`/IsTrue/IsFalse/AreEqual/AreNotEqual/IsNotNull/WillRaise/ 等）。
- **`Ignore`/`Skip`/`Greater`/`GreaterOrEqual`/`LessThanOrEqual`/`LessThanOrEquals` 一个都不存在**，不得再出现。
- 修完主控会用 API 存在性尺子复扫（见 GATEAPICHK 工单），集合外即验收失败。

对 **E2035 `Not enough actual parameters`（11 条）**、**E2250 `Queue` 无匹配重载**、**E2170 override 非虚**、**E2008 类型不兼容（3 条）** 这几类，**必须先核产品码真实签名**，分清是「测试写错」还是「测试写的是产品从未提供过的 API」。**若属后者，不许改产品码凑编译**：停下报主控，按契约另派。

### 2. 修完注册进 `Tests/DeepBaseTests.dpr` 并真跑出用例

5 个单元当前在 dpr `uses` 中 **0 命中**（主控实测），从未编译 ⇒ 从未进任何跑录与门禁。修完后须注册，并跑出用例数。**注册但用例全绿而无一失败可能的，不计入「已验证」**（见 CLASSG-R 验收结论 F3 与 CDPSKELETON 单）。

### 3. 顺带收口件⑤处置新暴露的 6 个类 G

主控用**平衡 begin/end 的体法定界**（非 40 行窗口法）实测，件⑤把 `Assert.Ignore` 恢复成 `Assert.Pass` 后，这 6 个方法重新可见为空壳断言（体内除 `Assert.Pass` 外无任何 `Assert.*`）：

| 文件 | 方法 | 行 |
|---|---|---|
| `Session.Impl` | `TestGoBackFailsOnInitialNavigation` | :135 |
| `Session.Impl` | `TestClickViaCSSSelectorTriggersEvent` | :301 |
| `Session.Impl` | `TestAddCookieToBrowserContext` | :357 |
| `Session.Impl` | `TestClearCookiesRemovesAllCookies` | :381 |
| `WebElement.Impl` | `TestClickOnVisibleElement` | :211 |
| `UpdateDialog` | `TestDownloadAndInstall_MobilePlatform_OpensAppStore` | :249 |

这 6 个在 `1101949` 之前就是 `Assert.Pass` 空壳，被「不存在的 `Assert.Ignore`」掩盖；件⑤恢复可编译形态后才重新可见。**它们与 60 条编译错在同一批文件，一并收口，不另立单。**

### 4. 环境守卫型假绿须如实登记

这 5 个 fixture 大量使用「本机无浏览器 ⇒ `Assert.Pass` 跳过」型守卫（实测：`Session.Impl` 15 处、`WebElement.Impl` 13 处、`CDPSession.Impl` 14 处、`WakeWord` 1 处）。**注册后这类用例会稳定全绿而零验证**。甲须在回执逐个 fixture 报出「守卫命中的用例数 / 总会话数」，并说明哪些用例在本机与 CI 都不可能失败。

---

## 三、验收判据

| 判据 | 达标条件 |
|---|---|
| G1 编译清零 | 主控对 **5** 个文件逐个跑 dcc64 探针，`Error:` 计数 = **0**（**5/5**，共 81 条归零） |
| G2 注册真跑 | **5** 个单元在 `Tests/DeepBaseTests.dpr` 的 `uses` 中均有命中，且跑录里出现它们的用例（报出 Found/Passed/Failed） |
| G3 类 G 收口 | 上述 6 个方法体内 `Assert.*` 不止 `Assert.Pass`，或已改为显式跳过说明；主控复扫 = 0 |
| G4 不发明 API | 主控 API 存在性尺子复扫 `Tests/**`，集合外标识符 = **0** |
| G5 禁动区 | `Core/**`、`Features/**`、`VCL/**`、`FMX/**`、`09_工程脚本/**` 零改动；未为凑编译改产品码 |
| G6 跑录覆盖 | 一份覆盖本单改动后代码的跑录，归档进证据目录，**时间戳须晚于所有受审 `Tests/**` 文件的定稿时间** |
| G7 纪律 | 一笔 H15、门禁逐道写门名（含 contract-gate 存量红须披露）、未 push、探针 dpr 未入库、**源目录 `.dcu` 读数为 0 且须把读数写进回执**（不得只写「已清」；主控侧 G7 于 2026-10-06 已核：两个探针 `-N0` 仓外输出，`Tools/SeedTool` 0 件、`Tests/**` 0 件、`E:/temp` 0 件 ⇒ 探针污染 0 件成立。另有一批 2026-10-06 23:10 诞生、**未归因**的 66 件 DCU 已被主控隔离至仓外，**不计入甲的成绩也不记甲的债**） |
| G8 补给账 | 回执如实登记自报 51/3 文件 vs 复算 81/5 文件的差值（延续 CLASSG-R R9） |
| G10 搜索面 | `Scripts/run_tests.ps1` 的 `$UnitPaths` 已含 `Tools\SeedTool`（主控复跑探针 = 0 条 F2613）；**注意这是 `Scripts/**` 属禁动区，甲不得自行修改，须停下报主控，由主控按 MC1 项 1 同例签发或改判** |
| G11 方向裁定 | `Test.SeedTool.pas` 的 16 条 `E2003` 在动工前已取到主控的书面方向裁定（按现有 `TAntiTamperPackage` API 重写测试 / 或另行派单补产品 API），**不得自行发明 `SetData` 等 API 凑编译** |
| G12 运行面 | SeedTool 修复后其用例**真进跑录**（报 Found/Passed），不能只让尺子站点消失。`Test.SeedTool.pas:208` ← `HMAC`（A 类，归 ZEROASSERT）与 `:259` ← `Encrypted1` 的修复在该文件编译不过前**一个都不会执行**，不构成运行面达标 |

---

## 四、不在本单

- 产品侧 `NavigateTo` 是否补 URL 校验 ⇒ 归 `WO-20261006-MC-主控-CDPSKELETON`，本单不碰产品码（**已裁：不加**）。
- 恒真断言 33 站 ⇒ 归 `WO-20261004-MC-甲-TAUTOLOGY`。
- 契约门禁 `contract-gate` 存量红 ⇒ 归既有跟踪项，本单只披露不平账。
- `Features/DeepBase.Browser.CDP.Adapter.pas` 补 WebSocket 实现 ⇒ **CDPSKELETON 已裁 B，A 线不在本单、亦未启动**；本单只承接其 §2-R 第 3 条的契约化改写。

---

## 五、CDPSKELETON 裁定 B 后并入本单的追加任务（2026-10-06 主控裁定）

主控已裁 `WO-20261006-MC-主控-CDPSKELETON` §2-R **选 B**（`CDPSession.Impl` 10 例降级为骨架期恒定契约断言）。改动面在 `Tests/**`，与本单同批同域，**并入本单，责任人为甲**。追加判据 **G9**：

| 项 | 要求 |
|---|---|
| G9-1 契约化 | 10 例改为**只验恒定契约**，逐例对应 §〇 桩表中的一个具体恒定量/恒 False/恒 True 行为，不得再出现「声称验功能」的用例名 |
| G9-2 命名 | 用例名与用例内注释均写明「骨架期契约，非功能验证」 |
| G9-3 潜伏红清除 | `TestWaitForLoadStateTimeout` 的 `Assert.IsFalse(Success, '短超时必须等不到')` **必须删或改写**——`WaitForLoadState` 恒返 True，该断言一旦越过守卫就红，且它测的与声称的相反；改写须明写「验证的是 `WaitForLoadState` 恒 True 这条契约」 |
| G9-4 件③收口 | 件③ 两条 URL 断言改写为验证「`NavigateTo` 恒 False」，不再暗示 URL 校验存在 |
| G9-5 计数 | 回执中该 fixture 10 例**单独列一行，标注「不计入已验证/已覆盖」**，不得混入本单「真跑出用例」的总数里充当验证成果 |
| G9-6 守卫 | 仍存在的「本机无浏览器 ⇒ `Assert.Pass`」守卫必须在回执逐个 fixture 报出「守卫命中数 / 总会话数」（见 §二-4） |

**注意**：G9 的目的是**止住稀释**（不再让 10 个必然全绿的用例充当「验证」），**不是把 10 例变成「已验证」**。若甲把 10 例改写成全绿就计入「已验证」，即本次返工的目的落空。

### 5.1 开工前状态（2026-10-06 主控二轮复跑确认）

甲在 CLASSG-R 二轮回执交付的 `Tests/Test.DeepBase.Browser.CDPSession.Impl.pas` 中，**G9-3 与 G9-4 均未应用**，且 G9-3 的现状比裁定前更糟：

| 项 | 实测 | 性质 |
|---|---|---|
| G9-3 | `:264-266` 非但没删，反而**新增**了一条不可能通过的断言 `Assert.IsFalse(Success, '短超时（2000ms）必须等不到加载完成，WaitForLoadState 应返回 False')`，注释自陈「改前此处写入 Success 后从未读取（取了不用，CLASSG-R 尺子站）」 | 把「取了不用」做成了「补一条断言」，方向相反；`WaitForLoadState` 恒 True ⇒ **潜伏红**，只因 `ConnectToBrowser` 守卫恒命中（本机 9222 未监听）才不红 |
| G9-4 | `:150-159` 仍保留 `IsTrue(NavigateTo('about:blank'))` + `IsFalse(NavigateTo('not-a-valid-url'))` 两条功能性断言，注释仍称「确认这条会话本身是通的」 | `NavigateTo` 恒 False ⇒ 越过守卫先红的是**正对照**，与注释声称的相反 |

> **时点订正（2026-10-06 主控三轮复算）**：上表是 **开工前状态快照 @ `79ba31a`**，不是终态。甲在三轮以 `68239a9` 交付时**G9-3 / G9-4 均已应用**：
> - G9-3：`TestWaitForLoadStateTimeout` → `TestContract_WaitForLoadState_AlwaysTrue_SkeletonNotFunctional`（`:254`），那条 `Assert.IsFalse(Success, '短超时必须等不到')` 已换成契约型 `Assert.IsTrue(Success, '骨架期契约：WaitForLoadState 恒返回 True（桩实现）…')` + `Assert.IsTrue(Elapsed < 5000, …)`。
> - G9-4：落在 `TestNavigateToValidURL`（`:113`）体内，两处 `NavigateTo` 均改为 `Assert.IsFalse` 契约断言，并注明「URL 校验本身归 CDPSKELETON，已裁不加」。
>
> **仍未办的是 G9-2 的一半**：10 个方法里**只有 2 个**改名成 `TestContract_…_SkeletonNotFunctional` 形态，其余 8 个仍持功能名，且**结构上仍不可能失败**——典型是 `TestNavigateToValidURL`（`:113`）的 `if Success then AreEqual else Assert.Pass('Navigation failed (may be network issue)')`：`NavigateTo` 恒 False ⇒ 永远走 else ⇒ 恒绿。同类守卫 `Assert.Pass` 在 `CDPSession.Impl.pas` 共 9 处，其中**只有 1 处**带「跳过原因（…非验证）」规范前缀，另 8 处是自由文本（`:88`/`:119`/`:132`/`:179`/`:201`/`:224`/`:261`/`:292`）。⇒ 并入 G9-2 一并验收。

---

## 六、v2 新增进入条件（2026-10-06 主控三轮复算，CLASSG-R 已 ACCEPTED 后登记）

CLASSG-R 本单已结案（验收结论 §十），但三轮复算暴露出 4 项**新进入条件**。不并入 CLASSG-R 结案，全部转本单：

### 1. `Tools\SeedTool` 必须补进 `Scripts/run_tests.ps1` 的 `$UnitPaths`（阻塞项）

探针实证：`Test.SeedTool.pas:98` `uses uBasicProtection, uAntiTamperPackage;`，两单元位于 `Tools/SeedTool/`，**当前 `$UnitPaths` 只含 `Tools\CLI` 与 `Tools\WebService`**。按现有搜索面编译，DUnitX 侧先撞 `F2613 Unit 'uBasicProtection' not found` ⇒ **注册动作本身就会失败**，G1/G2 两根判据都到不了。

**这条属 `Scripts/**` 禁动区，甲不得自行修改**。处置二选一，由主控裁定：
- (a) 主控仿 MC1 项 1（`./Scripts/run_tests.ps1` 搜索面补 `Governance`）同例签发一条搜索面增补；
- (b) 若判断 `Tools/SeedTool` 不应进测试搜索面（测试工程引生产资料是可争议的架构选择），则改判「Test.SeedTool 不注册、编译错不修，只静态登记为已知未注册 fixture」——**必须在台账写明裁它的理由，不能默不作声**。

### 2. 16 条 `E2003` 是 API 面失配，须先裁方向再修（前置项）

`TAntiTamperPackage` 没有 `SetData` / `SaveToFile` / `LoadFromFile` / `GetData` / `Timestamp` / `IsValid`。这不是「测试写错签名」，是**测试描述的产品能力不存在**。必须二选一并留书面记录：
- (a) **按现有 API 重写测试**：把注意力迁到 `EncryptImageData` / `DecryptImageData` / `CalculateSHA256` / `VerifyImageIntegrity` 上（这几个确有实现，可构成真断言）；
- (b) **产品补 API 后测试才有意义** ⇒ 停下派新单，本单不碰产品码。

**无论选哪条，都不许把 `SetData` 之类加进 `uAntiTamperPackage.pas` 凑编译** —— 那是「发明 API」，与本单 §二-1 铁律直接冲突。

### 3. G9-2 剩 8 例未应用（并入 §五 G9-2 一并验收）

见 §五-5.1 时点订正。除改名外，还须把这 8 例的**恒绿结构**处理掉：`TestNavigateToValidURL` 的 `if Success then … else Assert.Pass` 必须改成契约型或显式跳过说明；9 处守卫 `Assert.Pass` 统一带「跳过原因（…非验证）」规范前缀。

### 4. SeedTool 修复不自动产生运行面可验性（并入 G12）

`Test.SeedTool.pas:208` ← `HMAC`（A 类，归 ZEROASSERT `判据9-零断言用例全仓清单.tsv`）与 `:259` ← `Encrypted1` 的修复，在 CLASSG-R 里只让**尺子站点消失**（静态面达标）。该文件不编译 ⇒ 这两处的断言一个都不执行。本单验收必须看到它们**真进跑录**，否则 G1/G2 达标而运行面仍盲。

---

## 七、v2 汇总

| 维度 | v1 | **v2** |
|---|---|---|
| 编译错 | 60 条 | **81 条** |
| fixture | 4 个 | **5 个**（+ `Test.SeedTool.pas`） |
| 类 G | 6 个 | 6 个（不变） |
| 判据 | G1–G9 | **G1–G12**（+ G10 搜索面 / G11 方向裁定 / G12 运行面） |
| 新增阻塞 | — | `Tools\SeedTool` 搜索面（禁动区，须主控签发） |
| 新增前置 | — | SeedTool 16 条 `E2003` 的 API 方向裁定 |

---

## 八、两项进入条件的主控裁定（2026-10-07，v3）

> 甲在 `68239a9` 回执末句「ORPHANFIX 待主控发话即开工」。本节即「发话」：两项原挂起条件**均已裁**，不需要再等。

### 八-一、条件 A：`Tools\SeedTool` 加入 `./Scripts/run_tests.ps1` 的 `$UnitPaths` —— **裁：准，窄例外**

- **为什么必须加**：不补就只有 `F2613 Unit 'uAntiTamperPackage' not found`，注册动作本身先失败，81 条里一条都动不了（主控探针实证，正对照 WakeWord 9 条同格式）。
- **先例**：`be03f2d`（WO-20261001-MC-MC1 项 1）已为 `Governance`/`doQry` 开过同样的窄例外，同为「只加一行搜索路径、不涉门禁逻辑」。
- **范围硬限**：只允许在 `$UnitPaths` 增 **一行** `Tools\SeedTool`；`Scripts/**` 其余部分（门禁、捕获链、dcc 参数）**一律不许动**。超出一行即视为禁动区违例，按 R9 补给账。

### 八-二、条件 B：16 条 API 面失配的方向 —— **裁：改测试，禁止给制品加 API**

**证据（主控复算，非采信自报）：**

| 查项 | 读数 |
|---|---|
| `TAntiTamperPackage` 成员形态 | `uAntiTamperPackage.pas:65-103` **全部为 `class function/procedure` 静态方法**，`class var FConfig/FInitialized` — **无任何实例成员、无实例状态** |
| 测试的用法 | `Package := TAntiTamperPackage.Create; Package.SetData('testKey','testValue'); Package.Timestamp > 0; Assert.IsFalse(Package.IsValid)` — **按「实例 + 实例状态」写** |
| `git log -S` 查 6 个 API 是否曾在 `Tools/SeedTool/` 存在 | `SetData` / `SaveToFile` / `GetData` / `IsValid` / `Timestamp` = **0 笔**；`LoadFromFile` 唯一命中是 **2025-12-11 文档提交 `946f56a`**（集成规范里提到，非代码） |
| ⇒ 定性 | **这 6 个成员从未存在过，测试自始即为虚构**。这是「测试写错了」，**不是产品回归**，不存在「补 API 才叫修」的道理 |

**制品真实 API 分两层，据此定改写落点：**

| 层 | 成员 | 依赖 |
|---|---|---|
| 无外部依赖 | `EncryptImageData` / `DecryptImageData` / `ComputeHMACSHA256` / `VerifyImageIntegrity` / `CalculateSHA256` / `CalculateMD5`(deprecated) / `SimpleXOREncrypt` / `SimpleXORDecrypt` / `DeriveKeyBytes` / `HexToBytes` / `BytesToHex` / `GetDefaultConfig` | 无 |
| 需 FireDAC | `SaveSecureImage` / `LoadSecureImage` / `SetupDatabase` / `UpgradeDatabase` / `ClearTable` / `ReseedMinimal` / `HandleSecurityViolation` | `TFDConnection` / `TFDTable` |

**裁定三条，按顺序执行：**

1. **机械错先修**：3 处 `Assert.AreEqual(64, Integer(Length(Hash));` 少右括号，与本方向裁定无关，直接补。`64` 与 `CalculateSHA256` 的十六进制长度自洽，**值不改为判据**。
2. **意图改写落到无依赖层**：测试的「建包 → 存盘 → 篡改 → 检出」意图，改由 `EncryptImageData` → 篡改密文 → `DecryptImageData` 不还原原值、且 `VerifyImageIntegrity` 对改后数据返 `False` 来承载；`'testKey'/'testValue'` 这类实例语义改写成字节数组入参。**不得保留任何 `Create` + 实例调用的形状。**
3. **禁止为迁就测试给制品添成员**：`SetData` / `SaveToFile` / `LoadFromFile` / `GetData` / `Timestamp` / `IsValid` 六个**一个都不许加**到 `Tools/SeedTool/**`。FireDAC 层若要覆盖，**另立集成 fixture 单**，不塞进本单——本单只做「编译得通 + fixture 注册真跑」。

### 八-三、其余两项进入条件状态（不变）

- `G9-2` 仍 **8 例未应用**（`TestNavigateToValidURL` 恒绿），判据见 §三 G9，不因本节放宽。
- `SeedTool.pas:208`（← `HMAC`，A 类）与 `:259` 的修复在文件编译不过前不产生运行时可验性 ⇒ **必须先过本节条件 B 再谈验收**。
