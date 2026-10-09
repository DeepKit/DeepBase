# CodeReview/20261009-AUDIT-甲-EMPTYTEST-交付回执（P2 · 测试卫生，收口 D1/D5/D3）

**单号**：`WO-20261007-MC-甲-EMPTYTEST`
**交付**：甲 2026-10-09
**基线**：`f796a86`（ORPHANFIX 交付态）→ 本单 3 文件改动，未 push
**跑录**：与 WAKEWORDLEAK 同一次 4 fixture 跑录（`.tmp/fc/et-ww-fix1`，`Found 40 / Passed 40 / Failed 0`，见 §五）
**证据**：`CodeReview/20261008-AUDIT-甲-WAKEWORDLEAK-EMPTYTEST-证据/20261009-et-ww-fix1-*`（5 件，与 WAKEWORDLEAK 共用同一跑录）

---

## 一、D1：`Session.Impl.TestFindElementByCSSReturnsNonNullOnMatch`（实质缺陷）

**改前**：方法体判断区段只剩守卫 + 注释，真断言数 = 0（与工单 §二引文逐字一致）。

**改后**（`Tests/Test.DeepBase.Browser.Session.Impl.pas`）：走 §〇-选 1（骨架契约断言），并改名
`TestContract_FindElementByCSS_AlwaysDefaultStub_SkeletonNotFunctional`：

- 删掉 `if not FSession.IsOpen then Assert.Pass + Exit` 守卫。理由在注释里逐行写明：`TBrowseSessionImpl.IsOpen = FConnected and FCDPSession.IsConnected`（`Features/DeepBase.Browser.Session.pas:190`），而 `FCDPSession.IsConnected` 在 `USE_SYSTEM_WEBSOCKETS` 未定义时恒 False（`CDP.Adapter.pas:245-252` 的 `{$ELSE}` 支）⇒ 该守卫恒成立，断言挂它后面永不执行，与 CLASSG 要消的「类 G 恒绿」同型。
- 新断言 2 条：`Assert.IsFalse(Element.IsVisible)`（桩 `WebElement.pas:133-136` 硬编码 False）+ `Assert.IsTrue(Element.IsEnabled)`（桩 `:138-141` 硬编码 True）。方法体真断言数 = **2**。
- **与工单字面的偏离（E2 如实披露）**：工单 §二-选 1 写的是 `Assert.IsNotNull(Element)` + `IsFalse(IsVisible)`。`TWebWebElement` 是 **record**（`WebElement.pas:32`），DUnitX 的 `IsNotNull` 只收 `TObject`，照抄会重新引入编译错（E2010）。故用 `IsEnabled`（同文件的另一个恒定桩）替代 `IsNotNull`，判定力等价（都是「工厂恒返 Default 记录」的恒定量），理由已写进用例注释。`FindByCSS` 工厂语义（`:84-90`，`Default` + `FHandle := nil`、不做选择器筛选）同样在注释里钉住。

## 二、D5.1：`Test.SeedTool.Test_VerifyDataIntegrity_Invalid`（存量零断言）

走 §〇-选 1：把躺在 `//` 注释里的断言恢复成真断言
`Assert.IsFalse(TBasicProtection.VerifyDataIntegrity('Modified data', HMAC))`，
并把半截注释（`失?`）改通顺。制品语义：`SameText(CalculateHMAC(AData, APassword), AHMAC)`
（`Tools/SeedTool/uBasicProtection.pas:471-474`），与正对照 `Test_VerifyDataIntegrity_Valid` 构成正/负一对。

## 三、D5.2：`UpdateDialog.TestCancel_StopsDownload`（存量零断言）

走 §〇-选 2（规范化显式跳过），**不计入已验证**：

- 为什么不用选 1：`FIsDownloading` 只由产品真实方法置位（`FMX/DeepBase.FMX.AutoUpdater.pas:349`），随即进全局 `TUpdateManager` **异步**下载线程（`Features/DeepBase.Updater.pas:1512-1545`），失败回调又置回 False（`:354`）；「下载中」状态在无头单测里持续时间不可控，断言它要么恒红、要么靠 Sleep 糊。本 fixture 的 fake（`:99-129`）从不置位产品私有字段，无从观测。
- 新体只有一条 `Assert.Pass('跳过原因（无头单测不可判定，非验证）：…；本条不构成验证')`，前缀符合工单 §〇-2 的「跳过原因（…非验证）：…」格式。

## 四、D3 计数订正 + D1 回执失实重写

- 本回执采用 **`15/16`**：`[Test]` 16 个，`if not FSession.IsOpen then` 守卫 15 处（双亲手复算一致）；`TestIsOpenAfterInitialization`（`:127-131`）无守卫、每轮真执行 `Assert.IsFalse(FSession.IsOpen)`。**没有**为凑 16/16 给它加守卫。
- ORPHANFIX 回执 §二-1 曾写本处改成 `IsNotNull(Element)` + `IsFalse(IsVisible)` —— 主控 grep 0 命中，该改法**不存在于代码中**。以本回执 §一的实际改法为准，旧描述作废，不保留。

## 五、判据对照（E1–E8）

| 编号 | 判据 | 本单读数 |
|---|---|---|
| E1 | D1 方法体真断言 > 0 或规范化跳过在位 | 真断言 = 2（§一）；v7 尺子复扫由主控执行 |
| E2 | 改动与回执描述逐字一致 | 符号 `IsVisible/IsEnabled/FindByCSS/Default` 均可 grep；唯一偏离（IsNotNull→IsEnabled）在 §一单列披露 |
| E3 | `Test_VerifyDataIntegrity_Invalid` 恢复真断言或规范跳过 | 真断言恢复（§二），XML `result="Success"` |
| E4 | `TestCancel_StopsDownload` 同上 + 披露「存量 2 条零断言」 | 规范跳过在位（§三）；本回执即披露：存量零断言 2 条（§二 D5.1 已修入验证、§三 D5.2 仍不计入已验证） |
| E5 | `16/16`→`15/16`，无守卫者点名 | §四：`TestIsOpenAfterInitialization`（`:127-131`） |
| E6 | 交付面只 `Tests/**`（+`CodeReview/**`） | `git status`：`Tests` 3 文件 + 回执/证据；`Core/Features/VCL/FMX/09_工程脚本/Scripts/contracts/Governance/Tools/SeedTool` 零触碰；`Tests/Test.DeepBase.Speech.WakeWord.pas` 零触碰（那是 WAKEWORDLEAK 的活） |
| E7 | 三 fixture 全绿 | XML：`TTestBrowserSessionImpl` 16/16、`TBasicProtectionTests` 13/13（含 D5.1）、`TFMXUpdateDialogTests` 6/6（含 D5.2）全 `Success`；D1 新用例 `TestContract_FindElementByCSS_AlwaysDefaultStub_SkeletonNotFunctional` `Success` |
| E8 | 不回填派单总表状态槽 | 本回执只写证据，未碰台账 |

## 六、边界（工单 §五）

- ZEROASSERT / TAUTOLOGY 的其余零断言站**未扩单**：改这 3 处时未顺手改别处；`Assert.Pass` 存量（各 fixture 的环境守卫）未动。
- `Tests/Test.DeepBase.Speech.WakeWord.pas` 未碰。`Scripts/**` 未碰（`$UnitPaths` 沿用 ORPHANFIX 窄例外）。

## 七、跑录与补给账（R9）

- 自报：`Tests Found: 40 / Passed: 40 / Failed: 0 / Errored: 0`。
- 复算：XML 根 `total="40" errors="0" failures="0" ignored="0"`（16+6+5+13=40，`test-case` 逐条 `Success`）。**差值 0**。
- 披露：4 fixture 过滤跑，未跑全量；`Assert.*` 8 成员（AreEqual/AreNotEqual/IsFalse/IsNotEmpty/IsNotNull/IsNull/IsTrue/Pass）全在 DUnitX 37.0 允许集合内；源目录 `.dcu` 全 0；`dcc64` 3 单元 0 error 0 warning。

## 八、H15

`git log` 见 commit（本回执随单提交，一笔 H15，显式 pathspec 3 个 Tests 文件 + 本回执 + 证据，禁 push）。
