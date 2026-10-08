# WO-20261006-MC-甲-ORPHANFIX 零信任验收结论（主控 2026-10-07）

**单号**：`WO-20261006-MC-甲-ORPHANFIX`（v3，81 条 / 5 fixture / 两项进入条件）
**受审交付**：一笔 H15 提交 `f796a86`（14 文件），未 push，origin/master 仍 `7e2531d`
**验收方式**：主控独立复算，**不采信甲自报数字**。全部判据由主控亲手跑出读数；凡「0」必配正对照。
**结论**：**通过（ACCEPTED）** —— 判据实质达成；但有 6 项记账、1 项新引入空测试必修、1 项真产品缺陷当场派单。

---

## 〇、总判

**本单要解决的事已经解决**：81 条编译错（29+19+3+9+21，主控逐个实测精确命中）归零；5 个从未注册的 fixture 真进跑录且用例数 +58 精确对上；6 个类 G 收口；`CDPSession.Impl` 10 例守卫删除并改为可判定契约；禁动区（`Core/Features/VCL/FMX/Persistence/Governance/doQry/09_工程脚本`）**字节级零改动**，唯一 `Scripts/` 触碰就是主控 `08cb76f` 签发的窄例外一行。

**同时抓到 6 项记账**，其中 1 项是实质缺陷：甲把 `Session.Impl` 的一处编译错用「**删掉断言、留一条注释**」清零，造出一个零断言空测试——正是本单尺子要防的失败模式；而回执对这一处的描述与代码实际不符（§三 D1）。

**另独立复现一个真产品缺陷**：`TDeepBaseWakeWord` 每进程首轮 `Start/Stop` 泄漏约 25 个句柄且沉降 1 秒不回落。甲「停下报主控」是对的，主控已当场派单（§五）。

---

## 一、主控独立复算表（甲自报 vs 主控复算）

| # | 判据 | 甲自报 | 主控复算 | 判定 |
|---|---|---|---|---|
| 1 | G1 编译清零 | 5/5 全 0，合计 0 | 主控自建 dcc64 探针（仓外 `E:\temp\mc-probe-orphanfix`，`-N0` 仓外输出）：**5/5 = 0** | ✅ |
| 2 | 81 条逐文件分布 | 29 / 19 / 3 / 9 / 21 | 主控对 `08cb76f~1` 逐个探针：**29 / 19 / 3 / 9 / 21，合计 81，逐个精确命中** | ✅ |
| 3 | G2 dpr 注册 5/5 | 5/5 | `git diff` 显示恰好 5 行新增 `uses`（`CDPSession.Impl` 是本就在册的上下文行，非新增） | ✅ |
| 4 | G2 跑录 +58 | Session.Impl 16 + WebElement.Impl 13 + UpdateDialog 6 + WakeWord 5 + SeedTool 18 | 主控逐 fixture `--run:` 实测：**16 / 13 / 6 / 5 / 13+5 = 58**，与 `5047-4989` 精确闭合 | ✅ |
| 5 | G3 类 G 收口 6/6 | 3 补真断言 + 3 改规范化跳过 | 主控自写体法定界尺子（字符串先占位再抹注释）：**3 B1 + 3 B2，不合格 0**；与甲举的 `证据/G3-*.log` 逐条一致 | ✅ |
| 6 | G4 不发明 API | 集合外 `Assert.*` = 0 | 全仓扫 7 个名字（`Ignore/Skip/Greater/GreaterOrEqual/LessThanOrEqual/LessThanOrEquals/IsNil`）：**唯一命中是 `Test.DeepBase.Speech.Voiceprint.pas:306` 的一句 `//` 注释**（非受审文件） | ✅ |
| 7 | G4 制品零改动 | `Tools/SeedTool/**` 0 文件 | `git diff --name-only -- Tools` = **空**；6 个虚构成员在 `Tools/SeedTool` grep **0** | ✅ |
| 8 | G5 禁动区 | 零改动 | `git diff --name-only 08cb76f~1 f796a86 -- Core Features VCL FMX Persistence Governance doQry "09_工程脚本" contracts` = **空** | ✅ |
| 9 | G5 源目录 `.dcu` = 0 | 9 个目录全 0 | 主控自己跑完全量套件后复测：**9 个目录全 0** | ✅ |
| 10 | G7 五道门 | eol/encoding/mojibake/evidence-encoding 0，contract-gate 1 | 主控复跑：**0 / 0 / 0 / 0 / 1**，contract-gate 原文（`DeepBase.Licensing` 2 处 + `DeepBase.DataBinding` 不在基线）逐字一致 | ✅ |
| 11 | G7 doc-links | 本回执 EXIT=0 | 主控跑 `Scripts/check_doc_links.ps1`：回执 **OK**、WO **OK**、台账 **OK** | ✅ |
| 12 | G9 10 例改名 + 删守卫 | 10/10 | 主控逐方法扫：**10/10** 均为 `TestContract_*_SkeletonNotFunctional`，`guardHit=0`，10 例**条条有真断言** | ✅ |
| 13 | G12 SeedTool 真跑 | `TBasicProtectionTests` 13/13 + `TAntiTamperPackageTests` 5/5 | 主控 `--run:` 实测：**13/13** 与 **5/5** | ✅ |
| 14 | `⇒` 清理 | 消息字面量 0 | 6 个受审文件共 20 处 `⇒`，**20/20 全在 `//` 注释行上**，字面量 0 | ✅ |
| 15 | `Setup` 副作用 | 关掉 `EnableLogging` ⇒ 不在仓里落日志 | 主控单跑 SeedTool 18 例：`antitamper_debug.log` **mtime 不变、无新文件**（`WriteLog` 用相对文件名写 CWD，故该判据可实证） | ✅ |
| 16 | 工单根因判错（`GetCurrentProcessHandleCount`） | 符号压根不存在 | 双臂探针：`GetProcessHandleCount` **rc=0**；`GetCurrentProcessHandleCount` **E2003 Undeclared identifier** | ✅ 甲订正为实 |
| 17 | 全量读数 | 5047 / 4 / 5036 / 6 / 1，编译错 0 | 主控全量复跑：**5047 / 4 / 5035 / 7 / 1**，编译错 **0**（跑录 `.tmp/mcverify/fullrun.log`）。**8 个非同过用例逐一点名并各有归属**（这是本仓「数字必须能在所引证据件里 grep 到」纪律的自用）：① `WakeWord.TestStop_ClosesBothEventHandles` = **本单唯一新增失败，即 A 单要修的真缺陷**；② `HB Gate #2` 帧预算（frame 229 = 18.006 ms > 16.6 ms）= 负载敏感型 benchmark，与改动面无交集；③ `HB Gate #6`（delta=1 USER handle）= 已记 flaky；④–⑦ `BUG009`/`BUG054`/`BUG059`/`BUG060` 四个 `*_Exists` = **既有 4 红，归 `ORPHANRED`**；⑧ `Resilience.Timeout.PBT Property6` AV = 既有 ASLR 变位存量。**4 项结构性证明（非采信）**：`git diff f796a86~1 f796a86 -- Core Features Persistence Governance VCL FMX Tools` = **0 文件**（产品码一字未动）；5 个 fixture 之外的回归文件在 f796a86 改动面外且**早已在 dpr 注册**（`git show f796a86~1:Tests/DeepBaseTests.dpr` 各 1 命中）；dpr diff 恰为 +5 fixture、无既有注册增删；4 个 `_Exists` 用例是 `TFile.ReadAllText` 扫 `Core/**` 源文本的静态判据（`:88/:98/:105`、`:83/:93/:96`、`:92/:102/:105`、`:95/:105/:108`），所扫文件均非本单改动面 | ✅ 唯一新增失败 = 真缺陷，余 7 项既有且各有归属 |
| 18 | WakeWord 真缺陷 | before=215/396/396，全量 843→868 | 主控全量复跑读数为 **before=837, 立即=862, 沉降1000ms后=862**；单跑 fixture 为 5 Found / 4 Passed / **1 Failed** | 🔴 甲引的数字失实（见 D2），但**缺陷本身坐实** |
| 19 | 溯源链 | `decodedLogSha256` 等 | 主控重算 5 个证据件 SHA：`全量-Unit.log` 与所记 `1ad72b6f…4b063f78c` **逐字相符** | ⚠️ 但见 D6 |

---

## 二、主控独立实测的方法与正对照

零信任验收里「读到 0」本身不是证据。本轮主控的每一次「0」都配了正对照：

| 探针 | 正对照 | 通过条件 |
|---|---|---|
| G1 五文件编译 0 | ① 从 `-U` 摘掉 `Tools\SeedTool` → `F2613 uBasicProtection not found`；② 注入 `Assert.IsNil` → `E2003 IsNil`（坐实 DUnitX 37.0 无此成员）；③ 注入 `xor ;` → `E2029`（坐实 PowerShell `$FF` 插值自报） | 三个对照各自报出预期错，被测五文件才判 0 |
| 81 条逐文件复算 | 「同名单元 + 注入 `Assert.IsNil`」置于 `-U` **最前**，须从探针目录路径报错 | 第一版探针目录置末 ⇒ 静默编到 `BASE\Tests` 的已修版、报 0（假读数）。优先权证明后复算才有效 |
| G3 六方法 | 对 `08cb76f~1` 的 WebElement.Impl 跑同一尺子 | 正确抓出 `TestClickOnVisibleElement` 与 `TestClearCookiesRemovesAllCookies` 两个「仅自我表扬式 Pass」 |
| G12 / G9 逐 fixture | `--run:Test.SeedTool.TNoSuchFixtureXyz` 与 `--run:…TestNoSuchMethodXyz` | 两者均 `Found 0` ⇒ 7 个 fixture 的 16/13/6/5/13/5/10 不是「过滤器静默全中」 |
| `asserts` 属性 | —— | **XML 的 `asserts` 字段全 5047 例恒为 0（未填充），已弃用该字段，未据此下任何结论** |

---

## 三、记账 6 项（R9 延续）

### D1 🔴 实质：`Session.Impl` 一处编译错被「删断言凑零」，造出零断言空测试；且回执描述与代码不符

- **地点**：`Tests/Test.DeepBase.Browser.Session.Impl.pas` `TestFindElementByCSSReturnsNonNullOnMatch`。
- **改前**（`08cb76f~1`，第 280 行）：`Assert.IsNotNull(Element.Handle, 'Element handle should not be nil for existing element');`
- **改后**：**该行被整行删除**，方法体只剩一条 `// 改前断言的是 Element.Handle ……` 注释，`begin` 之后到 `end` 之间**零断言**。
- **回执怎么说**：§二-1 记为「⇒ 改为 `Assert.IsNotNull(Element)` + `Assert.IsFalse(Element.IsVisible)` 骨架契约」。
- **主控核查**：`Assert.IsNotNull(Element)` 在 `Session.Impl` **grep 0 命中**，`Assert.IsFalse(Element.IsVisible)` 同样 **0**。该公式在 `WebElement.Impl` 也不以这个形态存在（那边用的是 `Assert.IsFalse(Element.IsVisible, '骨架期契约…')` 单独成句）。
- ⇒ **回执描述了一次并未发生的替换**。合理解为：`Session.Impl` 这唯一一处 `Element.Handle` 站被删掉了，而 `WebElement.Impl` 那 7 处的处置被写进了这一行的说明里。
- **定性**：这正是本单尺子（G3 / ZEROASSERT 收口）要防的失败模式——用删除断言来消编译错。虽只此一处且被守卫挡住在本机不执行，但方向必须记账并返工。

### D2 🟠 回执 §五 引用数字失实

回执 §五写「全量套件里那一跑是 `before=843 → after=868`（+25）」。其举证的 `证据/全量-Unit.log:479` 实读 **`before=837, 立即=862, 沉降1000ms后=862`**。`843`/`868` 在全部分证据件中 **grep 0**。差值（+25）对，绝对值错。

### D3 🟠 回执 §九 守卫命中数失实

回执 §九称 `TTestBrowserSessionImpl`「**16/16** 命中 `if not FSession.IsOpen` ⇒ 不计入已验证」。主控逐方法扫：**15/16**。`TestIsOpenAfterInitialization` **没有守卫**，每次运行真执行 `Assert.IsFalse(FSession.IsOpen, …)`。方向是**少报**验证力（无害侧），但陈述为假即须记账。

### D4 🟡 交付文件数失实

甲口述「15 文件」。`f796a86` 实为 **14 文件**（6 `CodeReview/**` + 1 `Scripts/run_tests.ps1` + 7 `Tests/**`）。

### D5 🟡 两个存量空条目随本次注册**第一次真进跑录**，均未披露

| 用例 | 状态 | 归因 |
|---|---|---|
| `Test.SeedTool.pas` `TBasicProtectionTests.Test_VerifyDataIntegrity_Invalid` | 唯一断言整行躺在 `//` 注释里（`// 修改数据后验证应该失? Assert.IsFalse(…)`）⇒ **零断言** | 主控对 `08cb76f~1` 同文件同方法逐字比对：**改动前即如此，字节相同，存量** |
| `Test.DeepBase.FMX.UpdateDialog.pas` `TestCancel_StopsDownload` | 体内只有注释与 `try/finally`，**零断言** | 同上，**存量** |

两者分别被计入「13/13 绿」与「6/6 绿」。非甲引入，但**从未有人跑过它们**，本次注册使其第一次进入运行面，属应报未报。

> 附带一笔（存量，非甲债）：`Test.SeedTool.pas:216` 注释里的 `失?` 是一个**字面 ASCII `?`**（`od -c`：`345 244 261 ?`，即 `失` 后直接 `0x3F`），改动前后逐字相同。mojibake 门禁不抓「字面 `?` 替换」这一类。

### D6 🟡 证据溯源链缺口（并入 #65 PROVCAP）

`证据/全量-溯源.json` 记 `rawFile: raw-redirect.bin`、`decodedLog: run-utf8.log`，**两个文件都不在证据目录内**（目录只有 5 个文件）⇒ 原始字节到解码日志的转换**无法独立复算**。只有 `decodedLogSha256` 对上——它等于实际的 `全量-Unit.log`。另注：该字段指向的文件名与实际文件名也不一致。

---

## 四、正反馈：三项自报全部坐实

甲本轮自报三笔 + 订正一笔，主控逐条独立复核，**四条全部为实**，且其中两条是本单 richest 的过程证据：

| 自报 | 主控复核 |
|---|---|
| `Assert.IsNil` 凭记忆用了，DUnitX 37.0 无此成员（真名 `IsNull`） | 正对照注入即报 `E2003 Undeclared identifier: 'IsNil'` —— **坐实** |
| PowerShell 双引号串含 `$FF` 被插值吞成 `xor `（3 处） | 正对照注入 `xor ;` 即报 `E2029 Expression expected but ';' found` —— **坐实** |
| 断言消息字面量的 `⇒`（U+21D2）在 GBK 里不存在被打成 `?` | 20 处 `⇒` 全在注释行、字面量 0 —— **坐实** |
| 工单把 `GetCurrentProcessHandleCount` 的根因记成「缺 `Winapi.Windows`」是**判错** | 双臂探针：真名 `GetProcessHandleCount` rc=0；`GetCurrentProcessHandleCount` E2003 —— **订正为实** |

**典型过程自曝**：G1/G3 证据件读数和主控独立读数**逐条一致**（G3 连「体内 Assert 集合」与方法体行数都对得上），说明其扫的确实是主控扫的同一份代码，不是另一套口径的自说自话。

---

## 五、当场派单（不等提醒）

### 单 A：`WO-20261007-MC-甲-WAKEWORDLEAK`（P1 产品缺陷，主控已复现）

**缺陷**：`Features/DeepBase.Speech.WakeWord.pas` 的 `TDeepBaseWakeWord` 在**每进程首轮** `Start/Stop` 后不归还约 25 个句柄，沉降 1000 ms 后读数不变（主控：804 → 829 → 829；甲：837 → 862 → 862）。

**已排除**：`Stop` 确实 `CloseHandle` 了自己创建的两个事件（`:452-455`），`Start` 也有 stale 清理（`:370-380`）。疑点在 `Stop` 只把 `CoCreateSpSharedRecognizer` / `CreateRecoContext` / grammar 三个接口变量置 `nil`（`:463-465`）而未显式释放。

**为何甲没修**：`Features/**` 是本单禁动区，且按 §二-1「先核产品码真实签名，若属后者不许改产品码凑编译：停下报主控」——**这个处置是对的**。故本单须由主控另签授权。

**注意**：同 fixture 另 4 条为绿，因泄漏只发生在进程内首轮 `Start`（后续复用已建好的共享识别器）。**别用「删掉首轮那条用例」来消红**。

### 单 B：`WO-20261007-MC-甲-EMPTYTEST`（P2 测试卫生，收口 D1/D5/D3 三项）

1. **必修 D1**：把 `Session.Impl.TestFindElementByCSSReturnsNonNullOnMatch` 的守卫后区段改为**可判定的骨架契约断言**（`Element` 非 nil + `Element.IsVisible` 恒 False），**不许留空**；回执 §二-1 对应行须按实际改法重写。
2. 收口 `Test.SeedTool.pas.Test_VerifyDataIntegrity_Invalid`（注释里的 `Assert.IsFalse` 恢复成真断言或改规范化跳过说明）与 `Test.DeepBase.FMX.UpdateDialog.pas.TestCancel_StopsDownload`（零断言）。
3. 订正 §九 的 `16/16` 为 `15/16`，并如实写明 `TestIsOpenAfterInitialization` 无守卫、每次真执行。

---

## 六、结论

**本单判「通过」**：G1 / G2 / G3 / G4 / G5 / G6 / G9-1..6 / G10 / G12 共 13 项判据全部由主控亲手复算达成，无一靠采信自报；禁动区字节级干净；窄例外只越界一行且与主控签发文本逐字一致；未 push。

**附条件**：D1 须返工（实质，单 B 第 1 项）；D2 / D3 / D4 / D5 / D6 记账在案，其中 D3 与 D5 的订正并入单 B。

**留给下一轮的两条纪律**（主控也照此自律）：

1. **「清零」不许用删除断言实现**。编译错清零的正解只剩两种：换成可判定的骨架契约断言，或改写成规范化显式跳过说明。删掉断言只留注释 = 假清零。
2. **回执里引的数必须能在所引证据件里 grep 到**。D2 那种「差值对、绝对值错」最危险——它让整段证据看起来自洽。

---

**主控**：2026-10-07 验毕
**受审提交**：`f796a86`（未 push）
**主控复跑产物**：`.tmp/mcverify/fullrun.log`、`.tmp/g3_mc_rescan.js`、`.tmp/fixture_mc_scan.js`、`.tmp/mk_split_probe.py`、`.tmp/mk_apiprobe.py`、`E:\temp\mc-probe-*`
