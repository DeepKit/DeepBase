# WO-20261006-MC-甲-ORPHANFIX 未注册 fixture 编译错清零 + 注册真跑 + 类 G 收口（P1）

**单号**：`WO-20261006-MC-甲-ORPHANFIX`
**派单**：主控 2026-10-06 由 `WO-20261004-MC-甲-CLASSG-R` 验收结论当场派生
**优先级**：**P1** —— 甲已按下停并指名报主控，属已披露未决项；且 4 个 fixture 长期不编译＝四门与跑录对它们全盲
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
| 合计 | 51 / 3 文件 | **60 / 4 文件** | +9 |

`Speech.WakeWord` 与 HEAD **零 diff**（甲从未碰过它）。按 CLASSG-R 已立的 **R9 补给账纪律**，甲须在回执如实登记本次自报与复算的差值。

**探针方法（甲可按此复算）**：写一个只 `uses` 目标单元的 console dpr，用 `Scripts/run_tests.ps1` 同一套 `-U` 搜索路径与 `-NS` 命名空间跑 `dcc64 -Q`，`grep -c 'Error:'` 计数。探针 dpr 放仓外临时目录，**不得入库、不得留在仓内**；跑完清理（主控实测 dcc64 会按 BUG-285 把依赖 DCU 写进 `Core/`、`Features/`、`VCL/` 源目录，须递归清掉，否则架构测试会红）。

---

## 一、60 条错误逐站清单（主控实测，甲逐条根因）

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

## 二、必做

### 1. 60 条编译错逐条根因并清零

**硬约束：不得发明 API。** 本单最危险的失效模式与 CLASSG-R 件⑤完全同构——「把不存在的方法写进去让编译过」。铁律：

- `Assert.*` 只能用 `DUnitX.Assert.pas` 实际声明的 **40 个唯一成员**（`Pass`/`Fail`/IsTrue/IsFalse/AreEqual/AreNotEqual/IsNotNull/WillRaise/ 等）。
- **`Ignore`/`Skip`/`Greater`/`GreaterOrEqual`/`LessThanOrEqual`/`LessThanOrEquals` 一个都不存在**，不得再出现。
- 修完主控会用 API 存在性尺子复扫（见 GATEAPICHK 工单），集合外即验收失败。

对 **E2035 `Not enough actual parameters`（11 条）**、**E2250 `Queue` 无匹配重载**、**E2170 override 非虚**、**E2008 类型不兼容（3 条）** 这几类，**必须先核产品码真实签名**，分清是「测试写错」还是「测试写的是产品从未提供过的 API」。**若属后者，不许改产品码凑编译**：停下报主控，按契约另派。

### 2. 修完注册进 `Tests/DeepBaseTests.dpr` 并真跑出用例

4 个单元当前在 dpr `uses` 中 **0 命中**（主控实测），从未编译 ⇒ 从未进任何跑录与门禁。修完后须注册，并跑出用例数。**注册但用例全绿而无一失败可能的，不计入「已验证」**（见 CLASSG-R 验收结论 F3 与 CDPSKELETON 单）。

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

这 4 个 fixture 大量使用「本机无浏览器 ⇒ `Assert.Pass` 跳过」型守卫（实测：`Session.Impl` 15 处、`WebElement.Impl` 13 处、`CDPSession.Impl` 14 处、`WakeWord` 1 处）。**注册后这类用例会稳定全绿而零验证**。甲须在回执逐个 fixture 报出「守卫命中的用例数 / 总会话数」，并说明哪些用例在本机与 CI 都不可能失败。

---

## 三、验收判据

| 判据 | 达标条件 |
|---|---|
| G1 编译清零 | 主控对 4 个文件逐个跑 dcc64 探针，`Error:` 计数 = **0**（4/4） |
| G2 注册真跑 | 4 个单元在 `Tests/DeepBaseTests.dpr` 的 `uses` 中均有命中，且跑录里出现它们的用例（报出 Found/Passed/Failed） |
| G3 类 G 收口 | 上述 6 个方法体内 `Assert.*` 不止 `Assert.Pass`，或已改为显式跳过说明；主控复扫 = 0 |
| G4 不发明 API | 主控 API 存在性尺子复扫 `Tests/**`，集合外标识符 = **0** |
| G5 禁动区 | `Core/**`、`Features/**`、`VCL/**`、`FMX/**`、`09_工程脚本/**` 零改动；未为凑编译改产品码 |
| G6 跑录覆盖 | 一份覆盖本单改动后代码的跑录，归档进证据目录，**时间戳须晚于所有受审 `Tests/**` 文件的定稿时间** |
| G7 纪律 | 一笔 H15、门禁逐道写门名（含 contract-gate 存量红须披露）、未 push、探针 dpr 未入库、DCU 残留已清 |
| G8 补给账 | 回执如实登记自报 51/3 文件 vs 复算 60/4 文件的差值（延续 CLASSG-R R9） |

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

⇒ 本单开工时 G9-3 / G9-4 按上表原样执行，**不得沿用现有形态**。G9-1 / G9-2 / G9-5 / G9-6 随本单首次验收。
