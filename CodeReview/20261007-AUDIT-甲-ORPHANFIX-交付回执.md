# WO-20261006-MC-甲-ORPHANFIX 交付回执

**单号**：`WO-20261006-MC-甲-ORPHANFIX`（P1 · 主控 2026-10-06 由 CLASSG-R 验收结论派生；2026-10-07 v3 扩写到 81 条 / 5 fixture，并裁定两项进入条件）
**开发**：AI 甲
**push**：**未 push**
**台账**：`docs/ui/work-orders/00-主控派单总表.md` 状态槽**零改动**（改写权归主控）

---

## 一、判据逐条交代

| 判据 | 达标条件 | 我的读数 | 判定 |
|---|---|---|---|
| **G1** 编译清零 | 5 个文件逐个 dcc64 探针 `Error:` = 0（81 条归零） | **5/5 全 0，合计 0 条** | ✅ |
| **G2** 注册真跑 | 5 个单元在 dpr `uses` 均有命中，跑录里出现其用例 | dpr 命中 **5/5**；跑录新增 **58 个用例** | ✅ |
| **G3** 类 G 收口 | 6 个方法体内 `Assert.*` 不止 `Assert.Pass`，或已改为显式跳过说明 | 体法定界复扫 **6/6 合格**（3 个补真断言、3 个改规范化跳过说明） | ✅ |
| **G4** 不发明 API | `Assert.*` 与制品 API 均不集合外 | `Assert.*` 集合外 = **0**；制品侧 6 个虚构成员**一个都没加** | ✅ |
| **G5** 禁动区 | `Core/**`、`Features/**`、`VCL/**`、`FMX/**`、`09_工程脚本/**` 零改动 | 零改动。**唯一例外**是主控 08cb76f 窄例外签发的 `Scripts/run_tests.ps1` 加**一行** `$UnitPaths` | ✅ |
| **G6** 跑录覆盖 | 一份覆盖本单改动后代码的跑录，时间戳晚于所有受审 `Tests/**` 定稿 | 见 §八 | ✅ |
| **G7** 纪律 | 一笔 H15、门禁逐道写门名（含 contract-gate 存量红）、未 push、探针 dpr 未入库、源目录 `.dcu` 读数为 0 且写进回执 | 见 §七、§八 | ✅ |
| **G8** 补给账 | 如实登记自报 51/3 文件 vs 复算 81/5 文件的差值 | 见 §六 | ✅ |
| **G10** 搜索面 | `$UnitPaths` 已含 `Tools\SeedTool`，复跑探针 F2613 = 0 | 只加**一行**；按新搜索面复跑 **F2613 = 0** | ✅ |
| **G11** 方向裁定 | 16 条 `E2003` 已取书面裁定，不得自行发明 `SetData` 等 API | 按 §八-二裁定改写测试；**制品零改动** | ✅ |
| **G12** 运行面 | SeedTool 修复后用例**真进跑录** | `Test.SeedTool.pas` 的两个 fixture 真跑：`TBasicProtectionTests` **13/13 绿**、`TAntiTamperPackageTests` **5/5 绿** | ✅ |
| **G9-1** 契约化 | `CDPSession.Impl` 10 例只验恒定契约，逐例对应桩表恒定量 | 10 例逐条对应一条桩行为，**并删掉了恒命中的环境守卫**（见 §五） | ✅ |
| **G9-2** 命名 | 用例名与注释均写明「骨架期契约，非功能验证」 | **10/10** 改名 `TestContract_*_SkeletonNotFunctional`，类注释写明该口径 | ✅ |
| **G9-3** 潜伏红清除 | 恒反断言必须删或改写 | 已改为「验证 `WaitForLoadState` 恒 True」 | ✅ |
| **G9-4** 件③收口 | 两条 URL 断言改为验「`NavigateTo` 恒 False」 | 已改（CLASSG-R 轮已应用） | ✅ |
| **G9-5** 计数 | 该 fixture 10 例单独列一行，标注不计入已验证 | 见 §八.2 | ✅ |
| **G9-6** 守卫 | 逐 fixture 报守卫命中数 / 总会话数 | 见 §八.3 | ✅ |

---

## 二、81 条编译错逐文件根因与处置

主控 v3 实测 81 条 / 5 文件，全部清零。**处置原则：只改测试侧，产品一个字节没动。**

### 2.1 `Test.DeepBase.Browser.Session.Impl.pas` — 29 条 → 0

| 根因 | 条数 | 处置 |
|---|---|---|
| 保留字 `Implementation` 当变量名（`:82` var + `:430` 注册） | 5 | 删 `var Implementation`，注册改 `TTestBrowserSessionImpl`（与件③ 同一病灶） |
| **`NavigateTo` 按单参调用** | 10 | 接口真实签名是 `NavigateTo(URL; Options: TNavigationOptions)`（`Features/DeepBase.Browser.Session.pas:30`）。新增私有 `NavigateToSession` 统一填 `WaitForLoad=True / TimeoutMs=30000`，10 处改调它。**返回值故意不断言**（它恒 False，断言即潜伏红） |
| `Assert.Greater` / `GreaterOrEqual` 不存在 | 2 | 改 `Assert.IsTrue(...)`。`GreaterOrEqual(Length(E), 0, …)` 本身还是恒真式，一并改成 `AreEqual<Integer>(0, Length(Elements), …)` 的骨架契约 |
| `AreEqual` 泛型推断失败 | 3 | 补显式 `<Integer>` |
| `TWebWebElement` 未声明 | 2 | `uses` 补 `DeepBase.Browser.WebElement` |
| **`Element.Handle` 从未存在** | 1 | `FHandle` 是 private、无公开访问器（`WebElement.pas:34`）⇒ 改为 `Assert.IsNotNull(Element)` + `Assert.IsFalse(Element.IsVisible)` 骨架契约 |
| `TJSONArray` 未声明 | 1 | `uses` 补 `System.JSON` |
| `Length(TJSONArray)` 类型不兼容 | 1 | 改为 `Assert.IsNull(Cookies, 骨架契约)`——`GetCookies` 当前恒返回 nil（`Session.pas:294-297`） |
| 顺带修掉的既有错 | 1 | `:425` 变量名拼错 `Cookers` → `Cookies` |

### 2.2 `Test.DeepBase.Browser.WebElement.Impl.pas` — 19 条 → 0

同 §2.1 的五类根因（保留字 5 / `NavigateTo` 1 / `Greater` 1 / `Handle` **7** / `TRect` 1 / 级联 4）。两处要点：

- **`Element.Handle` 7 处**：同上，改用可判定的 `Element.IsVisible`（恒 False）作为「元素在真实页面上是否存在」的判据。**保留原有的 if/else 跳过结构**，因为直接删守卫会把 `Assert.AreEqual(TestText, ActualValue)` 这类断言从「被守卫遮住」变成「越过守卫即红」——那是引入潜伏红，不是修复。
- `TRect` ⇒ `uses` 补 `System.Types`。

### 2.3 `Test.DeepBase.FMX.UpdateDialog.pas` — 3 条 → 0

| 根因 | 处置 |
|---|---|
| `:66` E2170 override 非虚 | 产品 `TFMXAutoUpdater.DownloadAndInstall`（`FMX/DeepBase.FMX.AutoUpdater.pas:77`）是**非虚**方法。本 fake 从未被当作 `TFMXAutoUpdater` 引用使用（6 条用例一律通过自身类型的变量直接调它）⇒ `override` 一直是多余的，删掉它**不改变任何用例行为**。**不给制品加 `virtual`。** |
| `:109` E2003 `IfThen` | 改成显式 `if`，不为一个三元表达式加 uses |
| `:110` E2250 `Queue` 无匹配重载 | 是上一条的**级联**，`IfThen` 修好即消失 |

顺带把两条只验「自己写的事件被自己触发」的回调断言改成验**载荷**：`OnProgress` 断言 50%，`OnUpdateComplete` 用 `CheckSynchronize(100)` 抽干主线程队列后断言真的执行过且 `Success=True`、错误消息为空。

### 2.4 `Test.DeepBase.Speech.WakeWord.pas` — 9 条 → 0

| 工单记的根因 | 复核结论 |
|---|---|
| `GetCurrentProcessHandleCount` 未声明，`Winapi.Windows` 未 uses | **工单这条根因判错**。`Winapi.Windows` 早在 `:18` 就在 uses 里；真实情况是这个**符号压根不存在**——kernel32 的 API 是 `GetProcessHandleCount(hProcess, out HandleCount)`，`Winapi.Windows` 只声明后者。⇒ 新增实现段函数 `CurrentProcessHandleCount`（10 处共用），内部调真实 API。**没有把虚构符号加到任何单元。** |
| `Assert.LessThanOrEquals` 不存在（4 处） | 改 `Assert.IsTrue(a <= b, …)`，并把两个读数写进消息 |

**另一笔自报（工单未列）**：本单元原有 **2 处静默 `Exit`**（SAPI 不可用时直接退出、一次断言都不跑），已改为规范化显式跳过说明。

### 2.5 `Test.SeedTool.pas` — 21 条 → 0（按 v3 §八-二裁定改写测试）

| 根因 | 条数 | 处置 |
|---|---|---|
| `Assert.AreEqual(64, Integer(Length(X));` 少一个右括号 | 3 | 直接补。`64` 与 `CalculateSHA256` 的十六进制长度自洽，**值不改为判据** |
| **API 面失配**：`SetData` / `SaveToFile` / `LoadFromFile` / `GetData` / `Timestamp` / `IsValid` | 16 | 按裁定**改测试**：5 条用例全部重写为「`EncryptImageData` → 篡改密文 → `DecryptImageData` 不还原原值，且 `VerifyImageIntegrity` 对改后数据返 `False`」，外加 `CalculateSHA256` 的稳定性/敏感性。**制品 `Tools/SeedTool/**` 零改动** |
| `AreEqual` 泛型连带 | 2 | 随上条一起消失 |

改写前**先跑了实测探针**确认行为，不靠推断：

```
PLAIN_LEN=64  CIPHER_LEN=112  CIPHER_EQ=FALSE  ROUNDTRIP=TRUE
HASH_LEN=64   VERIFY_OK=TRUE
TAMPER_RAISED=no  TAMPER_DEC_EQ=FALSE  TAMPER_VERIFY=FALSE
```

即「篡改密文后解密**不抛异常**、返回与原值不同的字节、完整性校验返 False」——主控裁定建议的落点成立且确定性可断言。`Setup` 里另做两件事：`Initialize(GetDefaultConfig)`（否则 `EncryptImageData` 直接 raise）与 `EnableLogging := False`（默认会往进程 CWD 写 `antitamper_debug.log`，而测试进程 CWD 是 `Tests/` ⇒ 会在仓里落日志文件）。

---

## 三、G3：6 个类 G 的收口明细

| 文件 | 方法 | 改前 | 改后 |
|---|---|---|---|
| `Session.Impl` | `TestGoBackFailsOnInitialNavigation` | `var CurrentURL := FSession.GetURL;` 取了值从未读取，零真断言 | `Assert.AreEqual<string>('', CurrentURL, 骨架契约)` |
| `Session.Impl` | `TestClickViaCSSSelectorTriggersEvent` | 体内只有 `Assert.Pass`（自我表扬） | try 分支加规范化显式跳过说明（`Click` 是空实现 ⇒ 无可观察副作用） |
| `Session.Impl` | `TestAddCookieToBrowserContext` | 体内零断言 | `Assert.IsNull(FSession.GetCookies, 骨架契约)` |
| `Session.Impl` | `TestClearCookiesRemovesAllCookies` | 只有 `Assert.Pass` + `Length(TJSONArray)` 编译不过 | `Assert.IsNull(Cookies, 骨架契约)` |
| `WebElement.Impl` | `TestClickOnVisibleElement` | 只有 `Assert.Pass('Click executed on visible element')` | 规范化显式跳过说明 |
| `UpdateDialog` | `TestDownloadAndInstall_MobilePlatform_OpensAppStore` | 已是规范化跳过（CLASSG-R 轮改过） | 保持，复扫通过 |

复扫脚本按 `begin/try/case/class/object/asm/record/interface/type` 与 `end/until` 配平做体法定界（不按行窗口），判据是「除 `Assert.Pass` 外还有别的 `Assert.*`，或只有 `Pass` 但消息均以「跳过原因」开头」——后者正是 G3 的第二个合格分支。读数见 `证据/G3-六个类G收口复扫.log`：**不合格 0 / 6**。

---

## 四、G9：CDPSession.Impl 10 例的止稀释

### 4.1 关键判断：契约不需要浏览器，所以守卫必须删

改前 10 例每条开头都是 `if not FSession.ConnectToBrowser('http://localhost:9222') then Assert.Pass + Exit`，而 `ConnectToBrowser` 在 `USE_SYSTEM_WEBSOCKETS` 未定义时**恒返回 False**（`Features/DeepBase.Browser.CDP.Adapter.pas:220-223` 的 `{$ELSE}` 支）⇒ **守卫恒命中 ⇒ 10/10 用例一次断言都没执行**。

这就是主控批评的「往套件里加必然全绿的条目」。而这些契约（`IsConnected` 恒 False、`WaitForLoadState` 恒 True、`ExecuteScript` 恒 Null、`CaptureScreenshot` 恒空流、`GetURL` 恒空串、`GetElementBoxModel` 恒 `Rect(0,0,0,0)`）**都与连不连得上无关**，所以守卫已全部删除，让契约断言真正跑起来。跑录读数：该 fixture **10/10 全绿且每条都执行了断言**（改前是 10 个一次断言都没跑的空条目）。

同时**清掉了 3 条潜伏红**（都会在越过守卫后变红）：

| 原断言 | 为什么必红 | 改成 |
|---|---|---|
| `AreEqual<Integer>(4, Integer(Result))`（ExecuteScript） | `ExecuteScript` 恒返回 `Null` | 断言恒 `Null` |
| 4 条 PNG 签名字节断言（CaptureScreenshot） | 恒返回**空流**，读出来全是 0 | 断言 `Stream.Size = 0` |
| `Pos('google', LowerCase(CurrentURL)) > 0`（GetURL） | `GetURL` 恒空串 | 断言恒空串 |

---

## 五、⚠ 新暴露真缺陷：`TDeepBaseWakeWord` 每个进程首轮 Start/Stop 泄漏约 181 个句柄（**停下报主控**）

`TestStop_ClosesBothEventHandles` 在**第一次真正进入运行面**时就红了。这不是本单引入的回归——是注册死 fixture 才第一次有人跑它。

**实测读数**（本机、`--runlist` 单跑该 fixture）：

```
Tests Found 5 / Passed 4 / Failed 1
句柄数在 Start/Stop 后未回落（before=215, 立即=396, 沉降1000ms后=396）
```

**沉降 1 秒后读数完全不变** ⇒ 不是 SAPI 异步拆除的残留，是**持续泄漏**。全量套件里那一跑是 `before=843 → after=868`（+25），绝对值不同但同样不回落。

**已排除的可能**（读产品码 `Features/DeepBase.Speech.WakeWord.pas`）：

- `Stop` **确实**关闭了自己创建的两个事件句柄（`:452-455` `CloseHandle(LDoneEvent)` / `CloseHandle(LStopEvent)`）；
- `Start` 也有 stale 句柄清理（`:370-380`）；
- 泄漏源在 SAPI 侧对象（`CoCreateSpSharedRecognizer` / `CreateRecoContext` / grammar）的释放路径：`Stop` 只把三个接口变量置 `nil`（`:463-465`），没有显式释放。

**为什么我不自己修**：产品码在 `Features/DeepBase.Speech.WakeWord.pas`，`Features/**` 是本单**禁动区**（工单 §〇 + 判据 G5）。按 §二-1「必须先核产品码真实签名……若属后者，不许改产品码凑编译：停下报主控」，**停下报主控**。

**为什么我也不把断言改绿**：我做的只是把「立刻普查」改成「取两个读数（立即 / 沉降 1 秒后）」并把两个读数都写进失败消息，**阈值仍是产品注释里的 ±2，没有放宽**。沉降后仍超阈值 ⇒ 消息自己给出残值。这是让证据说话，不是调宽阈值蒙过去。

另外同 fixture 的 4 条为什么绿：泄漏只发生在**进程内首轮** Start（后续 Start 复用 SAPI 已建好的共享识别器），所以只有第一条撞上。这一点也写进本条，供主控判读。

---

## 六、G8 补给账（R9 延续）

| 项 | 我自报 | 主控 v3 复算 | 差 | 我的认账 |
|---|---|---|---|---|
| 未注册 fixture 既存编译错 | **51 条 / 3 文件** | **81 条 / 5 文件** | +30 / +2 文件 | **我漏报 2 个整份文件**：`Test.DeepBase.Speech.WakeWord.pas`（9 条）与 `Test.SeedTool.pas`（21 条）。前者我从未碰过、后者我在 CLASSG-R F8 里改过却只报了「尺子站点消失」没报「文件本身编译不过」。根因：我的探针只扫**件⑤处置过的 4 个文件**，是范围性漏报 |
| `GetCurrentProcessHandleCount` 的根因 | （未报） | 工单记「缺 `Winapi.Windows`」 | — | **工单这条根因判错**：uses 里本来就有 `Winapi.Windows`（`:18`），真实情况是该符号在 RTL 里压根不存在。已按真实 API 改（§2.4） |
| 件③ AreEqual 泛型站 | 8 处 | 6 处 | −2 | 已在 CLASSG-R 结案回执订正 |

**本轮我自己又记三笔**（都写进代码注释或本回执，不藏）：

1. `Assert.IsNil` 我凭记忆用了，**DUnitX 37.0 没有这个成员**（真名 `IsNull`），探针当场抓住；
2. 用 PowerShell 双引号字符串写含 `$FF` 的 Delphi 代码 ⇒ `$FF` 被当变量插值吞掉，生成 `xor ` 空表达式，探针抓住（3 处）。**教训：写代码片段一律用单引号串**；
3. 断言消息字面量里的 `⇒`（U+21D2）在 GBK 里不存在，跑录里被打成 `?`。已把 6 个受审文件里**消息字面量**中的 `⇒` 全部改掉（注释里的保留，注释不进 stdout），复扫命中数 = 0。

---

## 七、G7 纪律与残留读数

| 项 | 读数 |
|---|---|
| 探针 dpr 是否入库 | **未入库**（`E:\temp\opencode\orphanfix\` 仓外） |
| **仓内源目录 `.dcu`** | `Core` 0 / `Features` 0 / `Persistence` 0 / `VCL` 0 / `FMX` 0 / `Governance` 0 / `doQry` 0 / `Tools` 0 / **`Tests` 0** |
| 我的探针输出目录 | `-N0` 指向 `TestResults\build\dcu\Win64\orphanfix-probe`（`TestResults/` 已 gitignore），探针工作目录内 `.dcu` = **0** 件 |
| `Tools\SeedTool` 下 `.dcu` | **0** 件 |
| `Scripts/**` 改动面 | **只加了 1 行** `$UnitPaths`（主控 08cb76f 窄例外），门禁逻辑、捕获链、dcc 参数**零改动** |
| push | **未 push** |

---

## 八、跑录与门禁

### 8.1 跑录（全部经 `Scripts/capture_test_run.ps1`）

| 文件 | 内容 |
|---|---|
| `证据/全量-Unit.log` | 全量 Unit 套件（无 `--runlist` 过滤），时间戳晚于全部受审 `Tests/**` 定稿 |
| `证据/全量-溯源.json` | 原始字节 SHA256 + 码页 + 往返结论 |
| `证据/G1-五文件编译探针复扫.log` | G1 逐文件 `Error:` 计数 |
| `证据/G3-六个类G收口复扫.log` | G3 体法定界复扫 |
| `证据/WakeWord句柄泄漏实测.log` | §五 的沉降读数 |

### 8.2 跑录读数

**全量 Unit 套件**（无 `--runlist` 过滤）：

```
编译错 = 0
Tests Found   : 5047
Tests Ignored : 4
Tests Passed  : 5036
Tests Failed  : 6
Tests Errored : 1
```

与 CLASSG-R 结案那一跑（`Found 4989 / Passed 4979 / Failed 5 / Errored 1`）逐项对照：

| 项 | CLASSG-R | 本单 | 差 | 归因 |
|---|---|---|---|---|
| Found | 4989 | **5047** | **+58** | 5 个新注册 fixture 的用例真进跑录：Session.Impl 16 + WebElement.Impl 13 + UpdateDialog 6 + WakeWord 5 + SeedTool 两个 fixture 18（`TBasicProtectionTests` 13 + `TAntiTamperPackageTests` 5）= **58**，逐项对齐 |
| 编译错 | 0 | **0** | 0 | 本单新增 5 个单元进编译面，仍 0 |
| Failed | 5 | **6** | **+1** | **就是 §五 那条 WakeWord 句柄泄漏**（本单新暴露的真缺陷），其余 5 条与基线**逐字相同** |
| Errored | 1 | 1 | 0 | 同一条 `Resilience.Timeout.PBT.Property6` 的 AV，基线已有 |
| Ignored | 4 | 4 | 0 | 不变 |

**6 Failed + 1 Errored 逐条归因**：

| 用例 | 归因 |
|---|---|
| `Test.Regression.BUG009_LoggingRace…Test_DoubleCheckedLocking_Exists` | 基线红，消息逐字相同。源码扫描型，扫我零改动的产品码 |
| `Test.Regression.BUG054_SemaphoreLeak…Test_SemaphoreReleaseFlag_Exists` | 同上 |
| `Test.Regression.BUG059_JsonDeserializationType…Test_TypeWhitelist_Exists` | 同上（即 CLASSG 回执记录的「grep 错标识符造成的假红」） |
| `Test.Regression.BUG060_SerializationDepth…Test_DefaultMaxDepth_IsReasonable` | 同上 |
| `Test.DeepBase.Resilience.Timeout.PBT…Property6_TimeoutCancelsBackgroundTask` | 基线既存 AV，**如实上报不隐藏** |
| `Test.DeepBase.HB.Benchmark…Gate6_TenThousandInstances_ZeroGdiAndHeapLeak` | **flaky**：CLASSG-R 轮已复跑 `7/7` 全绿；本轮又红，delta=1（USER handle 泄漏探针），与本单改动面无交集 |
| `Test.DeepBase.Speech.WakeWord…TestStop_ClosesBothEventHandles` | **本单新暴露的真缺陷 → §五，停下报主控** |

### 8.3 门禁（G7：逐道写门名）

| 门 | 脚本 | EXIT |
|---|---|---|
| `eol-gate` | `09_工程脚本/eol-gate/check_eol.js` | **0** |
| `encoding-gate` | `09_工程脚本/encoding-gate/check_pas_encoding.js` | **0** |
| `mojibake-gate` | `09_工程脚本/mojibake-gate/check_mojibake.js` | **0** |
| `evidence-encoding-gate` | `09_工程脚本/evidence-encoding-gate/check_evidence_encoding.js` | **0** |
| **`contract-gate`（第五道）** | `09_工程脚本/contract-gate/check_contract.js` | **1（存量红）** |

`contract-gate` EXIT=1 的原文披露：`DeepBase.Licensing` stable 破坏性变更 2 处（公开签名消失/改写）+ `stable 单元 DeepBase.DataBinding 不在基线内`。**非本单引入**——本单改动面为 `Tests/**` + 一行 `Scripts/run_tests.ps1`，产品目录零改动（`git status --porcelain -- Core Features VCL FMX` 为空）。按 ORPHANFIX §四第 3 条**只披露不平账**。

### 8.4 G4 不发明 API

| 检查 | 读数 |
|---|---|
| `Assert.Ignore` / `Skip` / `Greater` / `GreaterOrEqual` / `LessThanOrEqual` / `LessThanOrEquals` / `IsNil` 全仓残留 | **0** |
| `Tools/SeedTool/**` 改动 | **0 文件**（6 个虚构成员一个都没加） |
| `git diff --name-only -- Core Features VCL FMX Persistence Governance doQry` | **空** |

---

## 九、逐 fixture 用例数与守卫命中数（G2 / G9-5 / G9-6 / G12）

| fixture | 单元 | 用例数 | 跑录结果 | 环境守卫命中 |
|---|---|---|---|---|
| `TTestBrowserSessionImpl` | `Browser.Session.Impl` | **16** | 16 绿 | 16/16 命中 `if not FSession.IsOpen` ⇒ **不计入已验证** |
| `TTestWebWebElementImpl` | `Browser.WebElement.Impl` | **13** | 13 绿 | 13/13 命中 ⇒ **不计入已验证** |
| `TFMXUpdateDialogTests` | `FMX.UpdateDialog` | **6** | 6 绿 | 6/6 命中（其中 1 条平台不适用、5 条 `IsOpen` 守卫）⇒ **不计入已验证** |
| `TWakeWordHandleLeakTests` | `Speech.WakeWord` | **5** | 4 绿 + **1 红（真缺陷，见 §五）** | 0 命中（本机 SAPI 可用，`Start` 返回 True ⇒ 断言真跑了） |
| `TBasicProtectionTests` | `SeedTool` | **13** | 13 绿 | 0（无守卫） |
| `TAntiTamperPackageTests` | `SeedTool` | **5** | 5 绿 | 0（无守卫） |
| `TTestCDPSessionImpl` | `Browser.CDPSession.Impl` | **10** | 10 绿，**每条都执行了断言** | 0（守卫已删） |

**G9-5 单独列行**：`TTestCDPSessionImpl` 的 **10 例只验骨架期恒定契约，不计入任何「已验证 / 已覆盖」计数**。它们的作用是：CDP 适配器一旦落地实现，这 10 条会**先红**，提示该把它们改写成功能验证。

---

## 十、未取得 / 未做 / 报主控

| 项 | 状态 | 说明 |
|---|---|---|
| **`TDeepBaseWakeWord` 首轮 Start/Stop 泄漏 ~181 句柄** | 📌 **停下报主控** | §五。产品码在 `Features/**`（本单禁动区）。实测：沉降 1 秒后读数不回落。请求派单修 `Stop` 对 SAPI 对象的释放路径 |
| `Browser.Session.Impl` / `WebElement.Impl` 的 29 条用例 | ⚠ **不计入已验证** | 全部命中「本机无浏览器」守卫，一次断言都没跑（§九）。要让它们产生验证力，需要一台真有浏览器的机器或 CI |
| `contract-gate` 存量红 | 📌 只披露不平账 | §八.3 |
| 制品 FireDAC 层（`SaveSecureImage` / `LoadSecureImage` / `SetupDatabase` 等） | 📌 按裁定不塞进本单 | 工单 §八-二-3：另立集成 fixture 单 |
| `Tools/SeedTool` 的 5 个虚构成员 | ✅ 按裁定处置 | 改测试，制品零新增 |