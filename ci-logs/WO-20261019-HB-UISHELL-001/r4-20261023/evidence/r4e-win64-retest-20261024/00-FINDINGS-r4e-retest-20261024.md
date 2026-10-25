# R4-E · Delphi 37.0 Win64 工具链复测结论（2026-10-24）

复测令来源（老板原话）："37版本 编译器现在可以正常使用，你再测"

判定纪律：只认产物，不认退出码，不认自报。所有结论均可由下列原始证据文件独立复算。

---

## 0. 结论

**R4-E 的阻断已解除。37.0 Win64 工具链在 2026-10-24 实机状态下可用，命令行编译与 MSBuild 两条路径均为 GREEN。**

但 §17.7 L650 记录的**原始红/原始证据不删除、不改写**。它们是真实发生过的历史状态，只是描述的是 2026-10-23 22:45 之前的机器快照。本节只做追加式更正。

关键更正：R4-E 原先记录的三条 blocker 在本次复测中**全部不成立**——其中两条是我方判据错误，一条是快照过期。

---

## 1. 逐条驳回原三条 blocker

### ① "许可态 UNLICENSED（cglm.ini SkuId=0、无 serial/SLIP）" → 不成立

当前 `D:\Program Files (x86)\Embarcadero\Studio\37.0\bin\cglm.ini`（SHA256 `A587CA48…2E3F14`，快照 2026-10-24T16:32:53Z）：

```
[Embarcadero Serial Numbers]      ← 空段
[Embarcadero SLIP Files]
SLIPFile=                          ← 空值
[Embarcadero License Center]
ProductId=8224
SkuId=52                           ← 非注释，非 0
```

- 原记录 "SkuId=0" 与 ";SkuId=（被注释）" 两版均与当前文件不符。安装树会变动，许可态快照只在取样时刻有效。
- 更要紧的是：**判据本身用错了。** 序列号/SLIP 段为空**并不代表未授权**——37.x 的授权信息落在 `ProgramData\Embarcadero\.licenses`，`cglm.ini` 只是配置。
- 决定性证据（见 §2）：同一台机器、同一个 `bin\dcc64.exe`，编译出 PE `0x8664` 且**可执行并输出正确**。未授权编译器要么打印拒绝字符串，要么产出不可用的 stub。此处既无拒绝字符串，产物也真实运行——许可态为 ACTIVE。

### ② "dcc64.exe 在 bin64\ 而 targets/门禁要求 bin\（MSB6004）" → 不成立（我方判据错误 + 现状已复原）

**判据错误**：`bin\dcc64.exe` 是 Win32 宿主交叉编译器（PE Machine `0x014C`），它**本来就该是 0x014C**，产出的是 Win64 代码。我曾假设"`bin\dcc64.exe` 必须是 0x8664"，这个假设是错的，并据此误判工具链损坏。

```
bin\dcc64.exe     4,415,008 B  Machine 0x014C  sha256 7B46B599…AA1339  mtime 2026-03-06T15:57:22Z
bin64\dcc64.exe   3,925,536 B  Machine 0x8664  sha256 BCCB18E9…DD8E39  mtime 2026-03-06T17:37:02Z
```

两者都在、都可编译（§2、§3）。布局差异不是缺陷。

**现状已复原**：2026-10-23 记录的两条 MSBuild 用例均报
`error MSB6004: The specified task executable location "…\bin64\dcc64.exe" is invalid.`（case1/case2，exit 字节 `31 20 0D 0A` = `"1 "`）。

今日以**完全相同的 dproj 与完全相同的命令行**重跑（证据目录 `msbuild-recheck\`）：

| 用例 | 2026-10-23 | 2026-10-24 复测 |
|---|---|---|
| case1 `/p:DCC_PreferredToolArchitecture=x64` | exit 1 · MSB6004 | **exit 0** · 3 行 0.08s · 61048 bytes code |
| case2 `/p:DCC_ToolExe=…\bin64\dcc64.exe` | exit 1 · MSB6004 | **exit 0** · 3 行 0.08s · 61048 bytes code |

产物：`msbuild-recheck\out\W64Probe.exe` 81,408 B，PE Machine **0x8664**，SHA256 `8C00FD86…3957BA`。

MSB6004 是 MSBuild 针对 `ToolExe` 的**存在性/可执行性校验**（`CodeGear.Delphi.Targets:431` 的 `<DCC … ToolExe="$(DCC_ToolExe)"` 任务）。当时该文件不可用；今日同一路径 `Test-Path=True`、大小 3,925,536 B、可执行。故原红是**当时环境状态**，不是配置缺陷。

**另一条已经被推翻的旧结论**：`r4e-win64-gate\00-FINDINGS-r4e-gate.md` 记录的"对照组：bin64 dcc64 打印 *This version of the product does not support command line compiling*，exit 0，0 产物"——今日**无法复现**。两个 dcc64 在**不加载 rsvars.bat** 的裸命令行下都正常编译：

| 编译器 | 是否加载 rsvars | exit | 产物 |
|---|---|---|---|
| `bin64\dcc64.exe` | 否（裸） | 0 | `P64b.exe` 80,384 B |
| `bin\dcc64.exe` | 否（裸） | 0 | `P32h.exe` 80,384 B |
| `bin64\dcc64.exe` | 是 | 0 | `P64.exe` 80,384 B |

### ③ "用户所述 37.0\bin\dcc64.exe 为近空目录" → 不成立

`Test-Path` = True，4,415,008 B，SHA256 `7B46B599…AA1339`。原判断来自一次失效的目录探测。

---

## 2. 决定性证据：产物级写-编-跑闭环

不依赖任何包、不依赖 rsvars 之外的任何配置，用门禁实际解析到的那个编译器（`bin\dcc64.exe`，即 blocker ② 中被误判为"不可用"的那个）编译一个最小 Win64 程序并**真实执行**：

```
编译器 : D:\Program Files (x86)\Embarcadero\Studio\37.0\bin\dcc64.exe   (SHA256 7B46B599…AA1339)
命令   : call rsvars.bat && dcc64.exe -B -Q -N0<T> -E<T> Probe.dpr
输出   : Embarcadero Delphi for Win64 compiler version 37.0
         6 lines, 0.11 seconds, 60128 bytes code, 33544 bytes data.
exit   : 0        elapsed : 0.21 s
产物   : Probe.exe  80,384 B  PE Machine 0x8664 (Win64)  SHA256 6A50299B…57FC785
执行   : exit 0   stdout = R4E-RETEST-PROBE-OK
```

证据文件：`03-probe-write-output-evidence.json`。

**这一步把"能编译"与"被授权"两件事同时钉死**：未授权编译器无法产出可运行的 Win64 PE。

### 规模上限不构成障碍

另编 18,019 行单元（6,000 组三语句）以排除"demo 版有小程序体上限"：

```
18,019 lines, 0.44 seconds, 211,080 bytes code
exit 0   Big.exe 231,424 B  PE 0x8664  执行输出 BIG-OK 71988000（正确）
```

### 许可态快照

`04-license-state-snapshot.json`：`@2026-10-24T16:32:53Z`，`ProductId=8224`、`SkuId=52`、`cglm.ini` SHA256 `A587CA48…2E3F14`、实证许可态 `ACTIVE`。

注：快照只在取样时刻有效，不得外推。

---

## 3. 官方门禁：14/14 GREEN

`Scripts\build_packages_win64.ps1`，Profile=All，2026-10-23T21:59:46Z 完成。原始日志 `..\r4e-win64-build\win64_package_build.log`（70,007 B）。

```
[SUMMARY] packages=14 ok=14 fail=0 error=0 warning=85
Win64 package build gate passed.
win64_package_build.exit = 30 0D 0A  (="0")
```

- 14 处 `Embarcadero Delphi for Win64 compiler version 37.0` 横幅。
- `[ARTIFACT] BPL generated` = 14，`[ARTIFACT] DCP generated` = 14。
- 29 个标记 = 14 `[BUILD] … START` + 14 `[BUILD] … OK` + 1 `[SUMMARY]`。
- 前置门禁：`Checking legacy rename residue and word corruption in 961 files … No legacy rename residue or word corruption found`。
- 每包代码量均为实数量级（Core 63,760 行 / 8.72s；VCL 892 行 / 2.45s / 2,184,172 bytes code），非 stub。

### 门禁解析分支读回

环境变量实测：`DCC_ToolExe=[]`、`DCC_PreferredToolArchitecture=[]`、`BDS=[]`（均未设置）⇒ 走默认 `BdsRoot`；`bin\dcc64.exe` / `bin64\dcc64.exe` / `bin\rsvars.bat` 均 `Test-Path=True` ⇒ **命中脚本 L23–33 的第 3 分支，解析为 `…\37.0\bin\dcc64.exe`**。

⇒ `DCC_ToolExe` / `DCC_PreferredToolArchitecture` **不是门禁的必需项**，它们是 MSBuild 侧的可选项。此前"门禁需要额外环境变量"的判断是错的。

### 三态 SHA 对照（含自我更正）

| 对照 | 结果 |
|---|---|
| **磁盘 ↔ manifest** | **14/14 全部一致** ← 权威事实 |
| 门禁日志 ↔ manifest | 4 一致 / 10 不同 |
| 磁盘 ↔ 门禁日志 | 与上者互补，同样 4/10 |

**自我更正（两次，均为我方判据错误，均已撤回）**：

1. 第一次我说"DeepBaseCore 冲突 + Services/Commerce/Platform/LLM 可疑"——错，那是把日志内联 SHA 与 manifest 混用后得出的。
2. 第二次我说"日志显示 10 个与 manifest 不同 ⇒ 真实分叉"——同一错误的翻版（比较器换了方向）。

**正确判定**：门禁日志的 `[ARTIFACT]` / `[BUILD] … OK` 行记录的是**每次编译当时的中间态**，而构建序列中后编译的包会把共享单元重新编进去；**只有 manifest 代表构建完成后的最终磁盘状态**。因此磁盘↔manifest 14/14 才是产物级事实。

支持该模型的证据：4 个一致项聚集在**较晚编译**的 Features / FMX / VCL（之后无依赖者再编译）加 Persistence；日志行号交错结构（Core START L11 → BPL L36 → OK L38，逐包如此）也符合"逐包即时出 SHA"的模型。

另有两点旁证，说明"日志 SHA 是中间态"是脚本的必然行为而非偶然：

- `Invoke-PackageCompile` 在**每个包编译完后删除 `*.dcu`**（L274–280），后编包必然重编共享单元。
- All profile 下 runtime 包用 `-B`（强建），**UI 包用 `-M`**（make，L306–310），两种模式交错。

⇒ **没有任何包损坏、缺失或分叉。** 原两份 finding 的"分叉"结论全部作废。

---

## 4. 消费侧与 Gallery 消费链

| 证据 | 结果 |
|---|---|
| `..\r4e-consumer\consumer_build.exit` | `30 0D 0A` = 0 |
| `..\r4e-consumer\consumer_run.exit` | `30 0D 0A` = 0 |
| consumer 运行 | TOTAL=7 FAIL=0（C-PKG-01/02/03、C-GRID-01、C-VL-01、C-SPLIT-01、C-THEME-01） |
| 加载的 BPL SHA | `24A819FF…E587`，与 manifest 中 DeepBaseVCL.bpl 一致 |
| `..\r4e-gallery-build\new_gallery_build.exit` | `30 0D 0A` = 0，33,886 行 / 3.42s / 5,128,588 bytes code |
| `..\r4e-gallery-build\old_gallery_build.exit` | `30 0D 0A` = 0，22,308 行 / 2.12s / 4,076,648 bytes data |

**消费侧加载的 BPL 哈希与 manifest 一致**，闭合了"包被真实消费"这一环。

---

## 5. 对工单的影响

- §17.7 L650 的 R4-E 三条 blocker **全部解除**，但原文不改写；本文件是追加式更正。
- `..\r4e-win64-gate\gate-minimal.exit`=1（503 B）确认为 **22:45 之前快照**：其内容是 `Win64 compiler not found: …\37.0\bin\dcc64.exe`，该 throw 位于脚本 L73–75，只有 `bin\` 与 `bin64\` 两个 dcc64 **都不存在**时才会触发。今日两者俱在。
- `packages=12 ok=12` 的旧记录被 `packages=14 ok=14` 取代。
- consumer BPL SHA 差异（06:00 的 `e74be278…` vs 本次 `24A819FF…`）系构建时序差异，非缺陷。

**本单不自报 CLOSE。** R4-E 证据已齐备，交主控复验。

---

## 6. 证据文件清单

| 文件 | 内容 |
|---|---|
| `00-FINDINGS-r4e-retest-20261024.md` | 本文件 |
| `03-probe-write-output-evidence.json` | 最小 Win64 编译-执行闭环（PE 0x8664 + 运行输出） |
| `04-license-state-snapshot.json` | `@2026-10-24T16:32:53Z` 许可态快照 |
| `msbuild-recheck\case1-preferred-x64.log` / `.exit` | MSBuild 用例 1 复跑（exit 0） |
| `msbuild-recheck\case2-explicit-exe.log` / `.exit` | MSBuild 用例 2 复跑（exit 0） |
| `msbuild-recheck\out\W64Probe.exe` | 81,408 B，PE 0x8664，SHA256 `8C00FD86…3957BA` |
| `..\r4e-win64-build\win64_package_build.log` | 门禁 14/14 原始日志 |
| `..\r4e-consumer\` / `..\r4e-gallery-build\` | 消费链与双 Gallery 原始证据 |

原始证据一律不修改；与本文件冲突处，以本文件为准并保留原文件作为历史状态记录。
