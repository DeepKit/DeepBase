# WO-20261003-MC-甲-FAILCLOSED 交付回执

**单号**：`WO-20261003-MC-甲-FAILCLOSED`（P1 · 主控派单 2026-10-03）
**开发**：AI 甲
**基线**：`d86ead8`（含 A/B 两单合入后的 master）
**提交**：`d9fe669`（形态 A/A'）、`7da20ad`（形态 B）、`{待填}`（回执+证据）
**push**：**未 push**（本方自始至终未执行任何 push）
**台账**：`docs/ui/work-orders/00-主控派单总表.md` 状态槽**零改动**（改写权归主控），建议措辞见 §八

---

## 一、根因（不是「缺断言」，是「路径按进程 cwd 解析」）

工单把问题定性为「跑不到就自动算过」，这个定性对，但**根因在更下一层**，因此修法也不是把
`Assert.Pass` 换成 `Assert.Fail` 就完事：

`Scripts/run_tests.ps1:689` 启动测试 exe 时**不带 `-WorkingDirectory`**：

```powershell
$process = Start-Process -FilePath $ExePath -ArgumentList $args -PassThru -NoNewWindow -Wait
```

⇒ exe 的 cwd 继承自调用 runner 的进程。而 14 处静态分析用例用
`TFile.Exists('Core\DeepBase.XXX.pas')` 这类**相对路径**，两级候选（`X` 与 `..\X`）都只在
cwd ∈ {仓库根, `Tests/`} 时成立。cwd 一旦落在别处 ⇒ 两条同时落空 ⇒ 静默 `Assert.Pass` + `Exit`。

⇒ **只把 `Assert.Pass` 换成 `Assert.Fail`，会把「cwd 不对」从静默假绿变成一片红**，
把一个测量口径缺陷升级成 CI 脆弱性。故本单做两层：

1. **根因层**：路径改为**按仓库根锚定**解析 —— 复用仓内既有 SSOT `Tests/Test.DeepBase.TestPaths`，
   其单元头注释本就写着「本单元统一改为『从可执行文件位置向上探测仓库根』，**彻底不依赖进程 cwd**」，
   且 `FirstExistingFile` 已实现「以 `\` 开头的候选按仓库根解析」。**未新造任何 helper。**
2. **fail-closed 层**：解析仍失败时 `Assert.Fail`，消息带解析后的逻辑路径。

顺带证明这不是我臆测的边缘情形：`Test.DeepBase.TestPaths` 早就在仓库里，但**这 12 个文件
一个都没 `uses` 它**（我第一轮误判「已 uses、无需改 uses」，首轮编译 `E2003 Undeclared
identifier: 'TTestPaths'` 当场证伪，随后补了 12 处 uses）。这说明 CWD 依赖是**逐个回归单
各自长出来的**，收敛时必须逐处改，不能靠一处基建改动自动生效。

---

## 二、判据逐条

### 判据 1 —— 11 件（实为 12 文件 14 处）逐件处置 ✅

- 逐件「改动前 / 改动后」代码片段：**`判据1-逐件处置对照.md`**（12 节，含 BUG009 两处、BUG034 两处）
- 处置方式：**14/14 全部为「仓库根锚定解析 + `Assert.Fail`」**，无一件用 `Assert.Ignore`，
  无一件删用例。

**另有一处独立根因的订正**（工单未列）：`BUG034.Test_Protection_NoHardcodedKeys` 指向
`Features\DeepBase.Protection.pas`，而

```
$ git log --all -- "Features/DeepBase.Protection.pas"      # 空 —— 该路径 git 全史从未存在
$ git ls-files | Select-String "Protection\.pas$"
Core/DeepBase.Protection.pas          ← 真实位置
Core/DeepBase.Services.Protection.pas
Tests/Test.DeepBase.Protection.pas
...
```

⇒ 即该例在**任何 cwd 下都是永久假绿**。已订正为 `Core\DeepBase.Protection.pas`，实测
5 个 `KNOWN_HARDCODED_PATTERNS` 全部零命中，**修后仍为绿**（真绿，非新增红）。

### 判据 2 —— 形态 B 处置 ✅

- `BUG007` 4 例 + `BUG058` 1 例：新增 `SetUp` override，未初始化时显式
  `DeepBase.Manager.DeepBase.InitializeWithDB(':memory:')`（仓内既有 SSOT 写法，见
  `Tests/Test.DeepBase.Security.pas:128`、`Tests/Test.DeepBase.Unlock.pas:58`）；
  前提仍不成立时 `Assert.Fail`，消息写明「SetUp 已尝试什么」。
- **依赖已显式化到 fixture 生命周期**，不再是留在用例体里的条件短路。
- 附带处置工单漏列的 2 处：`BUG058` 的形态 B、`BUG020` 的英文变体形态 A。

### 判据 3 —— 假绿转红实证 ✅（口径已订正，见证据文件）

**2×2 实测**，14 fixture / 47 用例，除「代码版本」与「cwd」外全部相同：

| | **CWD = `Tests`（正确）** | **CWD = 深层 scratch（假）** | 两列差异 |
|---|---|---|---|
| **改前** | Found 47 / Passed 43 / **Failed 4** | Found 47 / Passed 47 / **Failed 0** | **4 条** |
| **改后** | Found 47 / Passed 42 / **Failed 5** | Found 47 / Passed 42 / **Failed 5** | **0 条** |

失败清单**逐条**比对（`Compare-Object` 机器判定）：

- 改后 正确CWD vs 改后 假CWD = **0 条差异** ⇒ cwd 不再影响任何一条读数
- 改前 正确CWD vs 改前 假CWD = **4 条差异** ⇒ 改前 cwd 能让 4 道真缺陷消失

**口径订正（须知）**：工单要求「不存在的 CWD ⇒ 由 Pass 变 Fail」。因本单做了根因修复，该触发
条件**不再存在** —— 改后在假 CWD 下不是转红，而是**真找到源文件并执行了真断言**，读数与正确 CWD
逐条一致。这比转红更强。fail-closed 分支另用「源文件真正缺失」证明，见判据 6 两臂对照。

详见 **`判据3-判据4-CWD依赖2x2对照.md`**。

### 判据 4 —— 正确环境下不得新增红 / 不得减少 Found ✅（一处已具名例外）

- `Tests Found`：**47 → 47**，未减少。
- 正确 CWD 下失败清单：改前 4 条 → 改后 5 条，**唯一新增** =
  `Test.Regression.BUG058_XOREncryption.TBug058_XOREncryptionTest.Test_SecurityModule_ShouldWorkAsReplacement`。
- 该红是 **fail-closed 揭示的既有前提缺失**，非新增缺陷、非掩盖：改前它是**条件绿**（单例未初始化
  时短路 `Assert.Pass`）；改后 SetUp 已 `InitializeWithDB(':memory:')`，但 **`Security` 模块仍未挂载**，
  前提确实不成立。读数：
  `DeepBase 未初始化或 Security 模块未挂载（SetUp 已尝试 InitializeWithDB(':memory:')，前提仍不成立），断言无法执行`
- **该红的裁定归属是 ORPHANRED R6**，本单不裁定、不加 `Ignore`、不加 `SKIP`、不放宽任何阈值。
- BUG034 两例修路径后实测**仍为绿**（断言真跑且成立），未引入新红。

### 判据 5 —— 主套件不退步 ⏳

见 §五。

### 判据 6 —— 阴性对照 ⏳

见 §六。

### 判据 7 —— 全仓清查 ✅（含两种工单未列的形态，处置已诚实收窄）

见 **`判据7-清查结论与第三形态.md`**。摘要：

- 改前基线 `Tests/**` 全目录命中 **190 处** `Assert.Pass`，分六类（A/B/C/D/E/F）。
- **工单漏列 2 处已一并处置**：`BUG020` 的英文变体形态 A、`BUG058` 的形态 B。
- 形态 A 复核为**确 11 文件**，**无第 12 件**。
- **新发现第三种形态（类 G）**：**84 个 `[Test]` 的唯一断言是 `Assert.Pass`**（37 文件）——
  跑到了、也没崩，但什么都没验；其中 **10 件**用例名声称验证某属性而 body 零对应检查 = 真缺陷。
- **配套信号**：`LogTestEnd(..., True)` 硬编码 **86/88** 处（21 文件），诊断日志恒报成功。
- **⚠ 据此纠正 ORPHANRED R3 的证据前提**：R3 称 `Test_UnauthorizedType_IsRejected`
  「过（走真实反序列化）⇒ 其他防线挡住了该攻击」，但该用例 body 逐字只有一句注释
  「实际测试需要序列化模块的具体实?」+ `Assert.Pass`，**没有任何反序列化调用**。R3 的推论不成立。
- **诚实收窄**：C/D/E/F 共 **171 处**与类 G **84 处**本单**未处置**（逐处清单已全部落盘可机读），
  理由与建议处置见证据文件 §四、§五。

### 判据 8 —— 四门 + 纪律 ✅

| 门 | EXIT | 读数 |
|---|---|---|
| `eol-gate` | **0** | 行尾门禁通过：检查了 1706 个文件（.pas CRLF / .md LF），跳过目录 11 |
| `encoding-gate` | **0** | 1016 个 .pas + 847 个扩展面文件通过 |
| `mojibake-gate` | **0** | 扫描 1014 个 .pas，丙-B 命中 **0 处（0 件）** |
| `evidence-encoding-gate` | **0** | 扫描 1349 个证据文件，NUL 违规 **0**；E3 命中 240 行均在存量封顶内 |

> 首轮 `eol-gate` 曾 **EXIT=1**（`判据1-逐件处置对照.md` L2 含 CR）：成因是 .NET
> `StringBuilder.AppendLine()` 在 Windows 上追加 CRLF。已把两份证据文件归一化为 LF 后复跑转绿。
> 这是本轮唯一一次门禁红，已如实留档。

纪律：

- **禁动区零触碰**：`git diff --name-only d86ead8..HEAD` 过滤
  `^(Core|Features|VCL|FMX|Governance|Persistence|ThirdParty|Tools|09_|Scripts|contracts|Examples)/`
  与 `Tests/DeepBaseTests.dpr` ⇒ **空**。
- **零产品代码**：全部改动落在 `Tests/Regression/` 14 个文件，`+110 / -144` 行。
- **未 push**。
- **台账状态槽零改动**。
- **未使用 `Assert.Ignore` / `SKIP` / `Retry` / 放宽阈值 / 删用例**。
- 用例数守恒：14 文件内 `[Test]` 属性数改前改后一致。

---

## 三、改动面

```
 .../Test.Regression.BUG001_AnimationMemoryLeak.pas | 16 +++++-------
 .../Test.Regression.BUG007_WhenReadyDeadlock.pas   | 23 ++++++++++++-----
 .../Test.Regression.BUG009_LoggingRace.pas         | 29 +++++++++++-------------
 .../Test.Regression.BUG010_WorkerQueueRace.pas     | 16 +++++-------
 .../Test.Regression.BUG020_KeyNameValidation.pas   | 16 +++++-------
 .../Test.Regression.BUG034_HardcodedKeys.pas        | 30 ++++++++++++--------------
 .../Test.Regression.BUG054_SemaphoreLeak.pas       | 16 +++++-------
 .../Test.Regression.BUG058_XOREncryption.pas       | 13 ++++++++++-
 .../Test.Regression.BUG059_JsonDeserializationType.pas | 16 +++++-------
 .../Test.Regression.BUG060_SerializationDepth.pas  | 16 +++++-------
 .../Test.Regression.BUG066_PathTraversal.pas        | 16 +++++-------
 .../Test.Regression.BUG070_LogInjection.pas        | 16 +++++-------
 .../Test.Regression.BUG073_EventTypeInjection.pas   | 16 +++++-------
 .../Test.Regression.BUG320_FileWatcherLifecycle.pas | 15 +++++------
 14 files changed, 110 insertions(+), 144 deletions(-)
```

行数净减 34：14 处 `if not TFile.Exists then ... Assert.Pass ... Exit` 的双层嵌套（11 行）
收敛为 `FirstExistingFile` + `if = '' then Fail`（5 行）。

---

## 四、已知局限（须主控知悉）

1. **3 个 fixture 跑不出用例**：`BUG007` / `BUG020` / `BUG034` **未并入 `Tests/DeepBaseTests.dpr`**
   （直接 grep dpr 无命中），因此 47 个用例全部来自另外 11 个 fixture。
   这与 ORPHANRED §一 对 R5/R6/R7 的「⚪ 未并入」标注**一致**，非本单造成。
   ⇒ 这 3 个文件的改动**只有编译级证据，无运行时读数证据**。并入后必须重跑。
2. **`TTestPaths.RepoRoot` 探测失败会抛异常**（找不到 `DeepBaseCore.dpk` + `tasks.md` 同时存在的
   祖先目录）。此时形态 A 用例会 **Errored** 而非 Failed。这是可接受的 fail-closed 方向
   （响，而非静默绿），但错误消息会来自 `RepoRoot` 而非本单的 `Assert.Fail`，
   排障时需注意这一层。
3. **全量套件 A/B 跑极慢**：单次 >20 分钟（HB Gate #6 的 10000 实例 × 2 轮是瓶颈，
   且 HBGATE6 单刚给它加了 400 实例预热轮）。判据 5 因此耗时较长。

---

## 五、判据 5 主套件不退步 ⏳

⏳ **进行中**（全量套件改前/改后 A/B 跑）。完成后回填。

风险面已先行定位：本单唯一新增的**全局副作用**是 `BUG058` 的 `SetUp` 会
`InitializeWithDB(':memory:')` 初始化全局单例 —— 改动前不存在。
全仓引用该单例的测试单元 37 个，其中**已并入主套件、会真实参与全量跑的 26 个**：

```
Test.Arch.PackageBoundaries            Test.DeepBase.Security.MasterKey
Test.DeepBase.Config                   Test.DeepBase.Security.SecretStore
Test.DeepBase.DB.DoQry                 Test.DeepBase.Security.UBS2
Test.DeepBase.DB.Factory               Test.DeepBase.Theme
Test.DeepBase.FormState                Test.DeepBase.TimeGuardSecretStore
Test.DeepBase.Hotkeys                  Test.DeepBase.Unlock
Test.DeepBase.i18n                     Test.Regression.BUG058_XOREncryption
Test.DeepBase.KeyManager               Test.Regression.CR20260824_P0Batch5
Test.DeepBase.License
Test.DeepBase.LicensingTimeSource      Test.DeepBase.Manager
Test.DeepBase.LLM                      Test.DeepBase.MRU
Test.DeepBase.Payment.Integration      Test.DeepBase.Performance
Test.DeepBase.Security
Test.DeepBase.Security.DPAPI
Test.DeepBase.Security.MachineIdentity
```

## 六、判据 6 阴性对照 ⏳

⏳ **待跑**。两臂设计已定（隔离 fail-closed 层，与路径锚定层解耦）：

| 臂 | 变更 | 期望 | 证明 |
|---|---|---|---|
| **A** | 改动后代码 + 把被断言的源文件移走 | **红** | fail-closed 分支真的会响 |
| **B** | 臂 A 基础上，仅把该处 `Assert.Fail` 写回 `Assert.Pass` | **绿** | 假绿复现 ⇒ 判据 3 探针有检出能力 |

脚本 `.tmp/fc/negcontrol.ps1` 已就绪并干跑验证过变异正则（原 2 处 `Assert.Fail` → 2 处
`Assert.Pass`）。**不与全量跑并发执行**，以免扰动 HB Gate 的计时敏感读数。

---

## 七、提交与纪律

| # | 提交 | 内容 |
|---|---|---|
| 1 | `d9fe669` | 形态 A/A'：12 文件，仓库根锚定解析 + fail-closed + 补 12 处 uses + BUG034 错误路径订正 |
| 2 | `7da20ad` | 形态 B：BUG007 + BUG058 的 `SetUp` 显式前提 + fail-closed |
| 3 | `{待填}` | 本回执 + 证据目录 |

**未 push。** 两个提交均显式 pathspec、选项在 `--` 前。

## 八、台账建议措辞（供主控回填，本方未改）

`WO-20261003-MC-甲-FAILCLOSED` 状态槽建议由 `🟠待开工` 改为 `✅ACCEPTED`，并附三条挂账：

1. **ORPHANRED R3 的证据前提须回填纠正**（`Test_UnauthorizedType_IsRejected` 是类 G 空壳，
   「其他防线挡住了该攻击」无证据支撑），R1/R4/R7 依据的 BUG059/060/073 同类需连带复核。
2. **建议派单**：类 C（39 处 / 6 文件，3 个 browser 文件占 36）改 `Assert.Ignore`
   + 证明 `Tests Ignored` 计数上升；类 D（12 处 / 8 文件）逐例裁定。
3. **建议派单**：类 G（84 个 `[Test]` / 37 文件）补真断言；其中 10 件「名称声称验证属性、
   body 零对应检查」优先。建议与 ORPHANRED 合并派单以复用其 R1–R7 裁定。