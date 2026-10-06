# WO-20261006-MC-主控-CDPSKELETON CDP 适配器骨架事实钉死与方向裁定（P2）

**单号**：`WO-20261006-MC-主控-CDPSKELETON`
**派单**：主控自办（2026-10-06，由 `WO-20261004-MC-甲-CLASSG-R` 验收结论裁定二当场派生）
**优先级**：**P2** —— 不阻塞 CLASSG-R 返工，但**在它结案前，`CDPSession.Impl` 的 10 例一律不计入任何「已验证」计数**
**责任**：主控。

---

## 〇、事实：`TCDPWebSocketSession` 是未实现骨架

主控亲核 `Features/DeepBase.Browser.CDP.Adapter.pas`。除 `GetState`(:167) 与 `GetURL`(:284) 两个平凡取值器外，**其余成员全部是桩或恒定量**：

| 成员 | 行 | 实现体 | 判定 |
|---|---|---|---|
| `ConnectToBrowser` | :172 | HTTP `GET /json/version` 有真码；**WebSocket 连接整段在 `{$IFDEF USE_SYSTEM_WEBSOCKETS}` 内**，该宏从未定义 ⇒ 恒走 `{$ELSE}`：`FState := bssError; Result := False` | **恒 False** |
| `Disconnect` | :236 | 只置 `bssDisconnected`；`FWebSocket.Close` 在 IFDEF 内 | 半实现 |
| `IsConnected` | :245 | `{$ELSE}` 支 **硬编码 `Result := False`** | **恒 False** |
| `NavigateTo` | :254 | `if not IsConnected then Exit(False)`；越过守卫后 `Result := Assigned(Resp.Result)`，而 `SendCommand` 恒返 `nil.Result` | **恒 False** |
| `WaitForLoadState` | :289 | `Result := True` | **桩，恒 True** |
| `ExecuteScript` | :294 | `Result := Null` | 桩 |
| `GetElementBoxModel` | :299 | `Result := Rect(0, 0, 0, 0)` | 桩 |
| `QuerySelector` | :307 | `Result := nil` | 桩 |
| `CaptureScreenshot` | :311 | `Result := TMemoryStream.Create`（空流） | 桩 |
| `EnableNetworkInterception` | :316 | `Result := False` | 桩 |
| `SetRequestInterferenceEnabled` | :321 | `Result := False` | 桩 |
| `ProcessMessage` | :326 | 空实现 | 桩 |
| `SendCommand` | :330 | `Result.Result := nil; Result.Error := 'Not implemented';` | **桩（真相源头）** |

**`USE_SYSTEM_WEBSOCKETS` 全仓从未定义**：只出现于本单元自身 5 处 IFDEF（`:29/:39/:203/:239/:247`）；`Tests/DeepBaseTests.dproj:62,68` 的 `DCC_Define` 仅 `RELEASE` / `DEBUG`；全仓 `.dproj` / `.cfg` / `.inc` 均无定义。连带后果：`:39-42` 的 `IWebSocket` 是**空接口桩**，`System.Websockets` 从未 uses。

---

## 一、这件事为什么必须单独立单

### 1. 甲在 CLASSG-R 回执里把产品行为判断反了

`CodeReview/20261004-AUDIT-甲-CLASSG-R-交付回执.md` §3.2 写：「⇒ `NavigateTo('not-a-valid-url')` 在会话连通时**会返回 True**」。

**实测相反**：`NavigateTo` **永远返回 False**（`IsConnected` 恒 False 先拦下；即便越过，`SendCommand` 是桩也让它恒 False）。故：

- 负向断言 `Assert.IsFalse(NavigateTo('not-a-valid-url'))` 会**通过**，但理由是「什么都没实现」，不是「URL 校验起作用」；
- **正对照 `Assert.IsTrue(NavigateTo('about:blank'))` 才是会红的那一条**。

甲把两条的成败关系写反了。这不只是笔误——它说明「给一条永不执行的路径补 URL 校验」这个提议本身建立在错误的行为模型上。

### 2. 新注册的 fixture 10/10 用例结构上不可能失败

主控逐例实测（`Tests/Test.DeepBase.Browser.CDPSession.Impl.pas`）：

| 用例 | 为什么不可能红 |
|---|---|
| `TestConnectionEstablishmentToChrome` :73 | `ConnectToBrowser` 恒 False ⇒ 恒走 `Assert.Pass` 支 |
| `TestConnectionFailureToInvalidPort` :92 | `Assert.IsFalse(Success)` 断言一个恒 False 的量 |
| `TestIsConnectedPropertyAfterDisconnect` :103 | `Assert.IsFalse(IsConnected)` 同理 |
| `TestNavigateToValidURL` :113 | 守卫 `:117` 恒命中 ⇒ `Assert.Pass` |
| `TestNavigateToInvalidURLHandling` :139 | 守卫 `:143` 恒命中 ⇒ **件③ 两条断言从未执行** |
| `TestGetURLAfterNavigation` :165 | 守卫 `:169` 恒命中 |
| `TestExecuteScriptBasicExpression` :187 | 守卫 `:191` 恒命中 |
| `TestScreenshotCaptureReturnsValidData` :210 | 守卫 `:214` 恒命中 |
| `TestWaitForLoadStateTimeout` :246 | 守卫 `:251` 恒命中 |
| `TestWaitForLoadStateSuccess` :276 | 守卫 `:280` 恒命中 |

**另有一条潜伏红**：`WaitForLoadState` 恒返 `True`，故 `TestWaitForLoadStateTimeout` 的 `Assert.IsFalse(Success, '短超时必须等不到')` **一旦越过守卫就会红**——它测的与它声称的正好相反。

**结论**：件③ 把 fixture 注册进 dpr，名义上「真跑 10 例」，实质是**往套件里加了 10 个必然全绿的用例，稀释了通过率而未增加任何验证**。

### 3. 一个口径边界（须记档）

主控的 `Assert` API 存在性尺子能抓到 `Assert.Greater`/`GreaterOrEqual`/`LessThanOrEquals` 这类集合外成员，但**抓不到 `SendCommand` 是桩、`WaitForLoadState` 恒 True 这类「签名对、行为假」**。**API 存在性门 ≠ 编译通过 ≠ 行为被验证**，三者是三道不同的关。

---

## 二、必做（主控自办）

### 1. 在派单总表与本单钉死事实

把 `Features/DeepBase.Browser.CDP.Adapter.pas` 记为**已知未实现骨架**，成员清单逐行留档（见 §〇 表），并写明：

- `USE_SYSTEM_WEBSOCKETS` 从未定义、`IWebSocket` 为空接口桩；
- 依赖 CDP 的用例在 WebSocket 路径打通前**不可能失败**；
- 该文件当前不在任何「已验证」计数内。

### 2. 方向二选一（须裁）

| 选项 | 做法 | 代价 | 主控倾向 |
|---|---|---|---|
| **A 补实现** | 打通 `USE_SYSTEM_WEBSOCKETS` + 真 `SendCommand`/`ProcessMessage`/`WaitForLoadState` 等，件③ 的两条断言随之可验 | 大。`Features/**` 是主控禁动区，须派甲；且属**产品能力投资**，不是测试返工 | **不急于选** |
| **B 降级为契约级断言** | 把 `CDPSession.Impl` 10 例改成只验「恒定契约」（`IsConnected` 恒 False、`NavigateTo` 恒 False 等），并在用例名与注释里写明「骨架期契约，非功能验证」 | 小，`Tests/**` 内可完成，可归入 ORPHANFIX 同批 | **倾向** |

**注意**：选项 A 是范围/投入决策（要不要真的做浏览器自动化），不是纯技术选型，**须报老板**；选项 B 是纯技术处置，主控可自决。**未裁定前，两条路都不开工。**

### 2-R. 裁定（主控 2026-10-06）：**选 B**

**裁 B，不裁 A。** 依据与边界：

1. **B 属纯技术处置，在自决范围内** —— 改动面只在 `Tests/**`，不新增产品能力、不动 `Features/**`、不改任何对外契约。按本仓既有授权（纯技术选型主控自决、不上交老板），本项由主控直接裁定。
2. **不裁 A ≠ 判 A 不做，只判「现在不投入」** —— A 是产品能力投资（要不要真的做浏览器自动化），须报老板。今天**不启动 A**，但**本单不为 A 永久关门**：骨架事实已在 §〇 逐行留档，将来老板若要真做浏览器自动化，从本单 §〇 表直接接续即可，不需要重新考古。
3. **B 的执行边界（判据化的 B，不是「改绿就算」）**：
   - 10 例一律改为**只验骨架期恒定契约**：`IsConnected` 恒 False、`ConnectToBrowser` 恒 False、`NavigateTo` 恒 False（含越过守卫后的路径）、`SendCommand` 返 `Result.Error = 'Not implemented'`、`WaitForLoadState` 恒 True、`ExecuteScript` 恒 Null、`GetElementBoxModel` 恒 `Rect(0,0,0,0)`、`QuerySelector` 恒 nil、`CaptureScreenshot` 返空流。
   - **用例名与用例内注释必须写明「骨架期契约，非功能验证」**，不得沿用 `TestNavigateToValidURL` / `TestWaitForLoadStateSuccess` 这类**声称验功能**的名字——名字不改，读者与后续跑录统计仍会当成功能用例计数。
   - `TestWaitForLoadStateTimeout` 的 `Assert.IsFalse(Success, '短超时必须等不到')` 这条**必须删或改写**：`WaitForLoadState` 恒返 True，它一旦越过守卫就红，而它测的与它声称的正好相反。改写方向 = 明写「骨架期 `WaitForLoadState` 恒 True，故本断言验证的是这条恒定契约」。
   - 件③ 的两条 URL 断言（正对照 `IsTrue(NavigateTo('about:blank'))` / 负向 `IsFalse(NavigateTo('not-a-valid-url'))`）**一并改写为验证「`NavigateTo` 恒 False」这条契约**，不再暗示 URL 校验存在。
4. **产品侧口径不变**：`NavigateTo` **不加 URL 校验**。给一条永不执行的路径加校验，无人能验、无人受益。
5. **计数口径不变**：该 fixture 10 例**不计入任何「已验证/已覆盖」计数**。B 的目的是**止住稀释**（不再让 10 个必然全绿的用例充当「验证」），不是把 10 例变成「已验证」。

**接续归属（C4）**：B 的改动面在 `Tests/**`，与 `WO-20261006-MC-甲-ORPHANFIX` 同批同域，**并入该单**，不另立单；责任人 = 甲。主控已在该单 §四「不在本单」处反向注明本条归属，两单不得互相推空。

### 3. 裁定前的一律口径

- `CDPSession.Impl` 的 10 例**不计入任何「已验证/已覆盖」计数**；
- 跑录读数若含该 fixture，须单独标注「10 例骨架期不可能失败」；
- 产品侧 `NavigateTo` **不加 URL 校验**（给永不执行的路径加装饰，无人能验、无人受益）。

---

## 三、验收判据

| 判据 | 达标条件 |
|---|---|
| C1 事实留档 | 派单总表与本单均含 §〇 成员桩表 + `USE_SYSTEM_WEBSOCKETS` 未定义的实证（`dproj:62,68` 仅 `RELEASE`/`DEBUG`） |
| C2 方向已裁 | A / B 二选一已裁定并注明是否需报老板；**不得两条都不选也不说明** |
| C3 口径生效 | 台账与后续跑录中，该 fixture 10 例均标注「不计入已验证」 |
| C4 接续单已派 | 若裁 A ⇒ 派甲并写明 `Features/**` 改动边界；若裁 B ⇒ 并入 `WO-20261006-MC-甲-ORPHANFIX` 或另立，责任人明确 |

---

## 四、不在本单

- 4 个未注册 fixture 的 60 条编译错 + 注册 + 6 个类 G ⇒ 归 `WO-20261006-MC-甲-ORPHANFIX`。
- 甲在 CLASSG-R 的 7 项返工（F1–F7）⇒ 归 CLASSG-R 返工，本单只承接其裁定二的结论。
- `contract-gate` 存量红 ⇒ 归既有跟踪项。
