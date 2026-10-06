# WO-20261005-MC-主控-GATEAPICHK Assert 成员存在性门禁（主控自办 · P1）

**单号**：`WO-20261005-MC-主控-GATEAPICHK`
**派单**：主控自办（2026-10-05，由 `WO-20261004-MC-甲-CLASSG-R` 件⑤裁定派生）
**优先级**：**P1** —— 缺陷已在 HEAD 存在且会阻塞 CLASSG-R 件③；门一旦落后，同族还会再来
**责任**：主控。**`09_工程脚本/**` 是禁动区，本单不派甲、不派乙。**

---

## 〇、缺陷现场（主控已独立复算，非采信甲自报）

甲在 `1101949`（WO-20261004-MC-甲-CLASSG）把 15 处 `Assert.Pass` 改成了 **`Assert.Ignore`——一个不存在的 API**。两轮零信任验收 + 四道门全绿都没抓到，因为那 15 处所在 fixture 从未注册进 `Tests/DeepBaseTests.dpr` ⇒ 从未编译。本轮注册 `CDPSession.Impl` 后立刻暴露 `CDPSession.Impl.pas(144) Error: E2003 Undeclared identifier: 'Ignore'`。

**「API 不存在」的证据链（可复算）**：

| # | 事实 | 复算方式 |
|---|---|---|
| 1 | 全机仅两份 `DUnitX.Assert.pas`（**均在 D 盘**） | `find` 于 `D:\ProgramData\delphi\`、`D:\Program Files (x86)\Embarcadero\Studio\37.0\source\`、本仓 ⇒ 仅 `D:\ProgramData\delphi\DUnitX\Source\` 与 `D:\Program Files (x86)\Embarcadero\Studio\37.0\source\DunitX\` 两份 |
| 2 | 两份逐字节相同 | SHA256 均为 `765fd68099c4489e24756de963413b0bc6b6409974ec2db73d935180bb5f2b1d`（54469 字节） |
| 3 | 无 `Ignore` / `Skip` | `rg "\bIgnore\b|\bSkip\b"` 两份均空；规模为 **108 条 `class procedure/function` 声明行 = 40 个唯一成员名**（其余为 `overload`） |
| 4 | `Pass` 存在 | `DUnitX.Assert.pas:65 class procedure Pass(const message: string = '')` |
| 5 | `TestDeepInsight.DUnitX` 不是含 `Ignore` 的 fork | 只出现于 `Tests/DeepBaseTests.dpr:12-17/521/535` 的 `{$IFDEF TESTDeepInsight}` 内；`Tests/DeepBaseTests.dproj` 的 `DCC_Define` 仅 `RELEASE`/`DEBUG` ⇒ 该 IFDEF **从未定义，是死代码**；正常构建走 `{$ELSE}` 的 `DUnitX.TestFramework`，其 `uses` 含 `DUnitX.Assert`（L55） |
| 6 | 仓内无同名 `Assert` 类 | 全仓 `rg "class function/procedure Ignore"` 仅命中 `Core/DeepBase.StateMachine.pas:113/283` 的泛型状态机 `Ignore`，与 `Assert` 无关 |

**为什么四道门看不见**：四道门（eol / encoding / mojibake / evidence-encoding）判的都是**字节与编码**，没有一道判**符号存在性**。本仓 `Tests/**` 的 fixture 是否注册进 dpr 也无门把关（ORPHANREG 一线处置注册问题，本单不掺和）。

**同族不止 `Ignore`**：甲注册 `CDPSession.Impl` 后一并暴露 8 处潜伏编译错，其中 `Assert.Greater` / `Assert.Less` 同样不在 40 个成员内。**2026-10-06 主控用本口径 ad-hoc 预扫，实测仓内还有 8 站集合外标识符**：`Browser.Session.Impl:251 Greater` / `:298 GreaterOrEqual`、`Browser.WebElement.Impl:306,307 Greater`（×2）、`Speech.WakeWord:81,122,160,202 LessThanOrEquals`（×4）——**这 8 站全部落在未注册 fixture，且甲报的「51 条既存编译错」里没有 `Speech.WakeWord` 这一整个文件**。本门必须**通吃全部集合外标识符**，不是只盯 `Ignore`；且词法化必须剥 `//` 注释（否则 `Speech.Voiceprint:306` 注释里提到的 `Assert.Skip` 会造成 1 个假阳，主控第一版 ad-hoc 尺子即因此误报 9 站）。

---

## 一、必做：落 `Assert` 成员存在性门禁

### 1. 规则

扫 `Tests/**` 全部 `.pas`，收 `Assert\.\w+` 标识符集合 U；解析 `DUnitX.Assert.pas` 中 `TAssert`（`Assert` 在本仓 fixture 里以 `Assert.X` 直接调用，勿误取 `Core/DeepBase.StateMachine.pas` 的状态机 `Ignore`）实际声明的成员集合 M；判 `U ⊆ M`，不满足即 EXIT≠0 并列出差集。

### 2. 硬约束

- **必须先钉 DUnitX 源路径与 SHA256**：门内先断言所用 `DUnitX.Assert.pas` 的 SHA256 = `765fd68099c4489e24756de963413b0bc6b6409974ec2db73d935180bb5f2b1d`，不符即 EXIT≠0 并报「DUnitX 换版，须重新核定成员集合」——**防将来 IDE 升级后门静默失配**。
- **词法化**：字符串字面量与 `{$...}` 指令必须先抹平（沿用 `CodeReview/_audit_recheck/classgr_ruler_takenotread.js` 的 `strip` 写法：字符串用 `'(?:''|[^'\n])*'`，不可跨行；`{$...}` 保留换行）。
- **自带正反对照**：① 注入探针（临时写入一个含 `Assert.NotARealMethod` 的 `.pas`）必须被抓，跑完删除并取消暂存；② 干净 HEAD（处置后的 `Tests/**`）必须 EXIT=0。**两个方向都实测并留读数**。
- **成员集合解析须可复核**：`class procedure/function` 一条一行收名，输出成员数与 `rg -c "^\s+class (procedure|function)"` 的 108 一致。
- `.gitignore`/`.gitattributes` 属仓库级设置，本单不碰。

### 3. 与四门的接法

- 本门独立可跑（`node` 直跑），**先在 `CodeReview/_audit_recheck/` 放尺子并由主控亲跑出读数**，再评估是否收进 `09_工程脚本/` 的常规门禁批次。**未亲跑出双对照读数前，不得写入 CI 调用点。**

---

## 二、验收判据

| 判据 | 达标条件 |
|---|---|
| G1 正对照 | 注入 `Assert.NotARealMethod` 探针 ⇒ EXIT≠0 且差集含该名 |
| G2 负对照 | 干净扫面 ⇒ EXIT=0 |
| G3 集合一致 | 解析出的成员数 = 108；DUnitX 源 SHA256 与工单记录值相符 |
| G4 现网归零 | 对当前 `Tests/**`（甲按 CLASSG-R 件⑤处置后的工作树）EXIT=0；对 HEAD `8334367` 必须抓到 `Assert.Ignore`（15 站） |
| G5 纪律 | 一笔 H15、四门 EXIT=0、未 push；禁动区零触碰 |

---

## 三、不在本单

- 甲侧 18 处 `Assert.Ignore` 的站点改写 ⇒ 归 `WO-20261004-MC-甲-CLASSG-R` 件⑤。
- 三个 Browser fixture 未注册进 dpr ⇒ 归 `WO-20261003-MC-甲-ORPHANREG` 一线。
- 恒真断言（`or True` / `X or not X` / `Assert.IsTrue(True`）⇒ 归 `WO-20261004-MC-甲-TAUTOLOGY`，本门的成员集合判据量不到它。
