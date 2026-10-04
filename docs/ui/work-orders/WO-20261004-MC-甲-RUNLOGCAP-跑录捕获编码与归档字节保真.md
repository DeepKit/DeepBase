# WO-20261004-MC-甲-RUNLOGCAP 跑录捕获编码修复 + 归档字节保真（主控派单 · P1）

**单号**：`WO-20261004-MC-甲-RUNLOGCAP`
**派单**：主控（2026-10-04，由 `CodeReview/20261004-AUDIT-主控-甲-CLASSG-二轮验收结论-补遗.md` D3 派生）
**优先级**：**P1** —— 会打穿后续**所有**跑录取证；不修则每一份新证据都从出生起带伤
**前置**：`CodeReview/20261004-AUDIT-主控-甲-CLASSG-二轮验收结论-补遗.md`
**排序约束**：**必须先于 `WO-20261004-MC-甲-TAUTOLOGY` 产出任何新跑录执行完毕**
（TAUTOLOGY 的 P1 项要跑 fixture，若仍在旧捕获链上跑，新日志会继续带 U+FFFD）

---

## 〇、纪律

1. 一笔 H15 提交，message 带单号，显式 pathspec，选项在 `--` 前，**禁 push**。
2. 台账状态槽改写权归主控，本单只写回执。
3. **`.tmp/fc/run-fixtures.ps1` 在 gitignore 内，不入库**；本单受库的是
   本单受库的是 MANIFEST 件、必要时的 README 件、回执与证据——两类件路径见下方代码块：

   ```
   CodeReview/20261004-AUDIT-甲-CLASSG-证据/跑录/MANIFEST.md
   CodeReview/20261004-AUDIT-甲-CLASSG-证据/跑录/README.md
   ```
   若认为捕获链本身应纳入版本控制，**先在回执里提方案，等主控裁定**，不得自行移出 gitignore。
4. 不改 `Scripts/**`（禁动区）。本单发现的 `Scripts/**` 缺口只登记，不动手。

---

## 一、缺陷现场（主控已坐实，甲只报其一）

跑录捕获链在 `.tmp/fc/run-fixtures.ps1:26`：

```powershell
$runner = Join-Path $RepoRoot 'Scripts\run_tests.ps1'
$cliArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $runner, '-Type', 'Unit', '-OutputDir', 'TestResults')
$log = Join-Path $OutDir 'run.log'
& powershell @cliArgs *>&1 | Tee-Object -FilePath $log      # :26  ← 病灶
$code = $LASTEXITCODE
$txt = [System.IO.File]::ReadAllText($log)                  # 归一化把 U+FFFD 抹平
[System.IO.File]::WriteAllText((Join-Path $OutDir 'run-utf8.log'), $txt, (New-Object System.Text.UTF8Encoding($false)))
```

**三段损伤，逐段坐实**：

| 段 | 机制 | 后果 |
|---|---|---|
| ① 捕获即 lossy | 第 26 行起 **WinPS 5.1** 子进程，未钉 `[Console]::OutputEncoding`；控制台输出按错误代码页解码 | 中文在**落盘之前**已变成 U+FFFD，`run.log` 是 UTF-8 合法但内容已不可逆 |
| ② 归档 GBK 往返 | 读 `.log` 时按 GBK 解码再写回 | U+FFFD 三个字节被逐字节映射成 `锟斤拷`；实测 `CodeReview/20261004-AUDIT-甲-CLASSG-证据/跑录/` 下 **10 文件 / 256 处** |
| ③ ASCII 连带损伤 | 同一次 GBK 往返的边界效应 | **吃掉紧邻乱码的 ASCII 字符**（如 `[…CompareExchange §]` 的结尾 `]` 消失），并把部分字符换成 `?`。这一条甲未察知，由主控逐行 ASCII 比对查得 |

②③ 已造成 `WO-20261004-MC-甲-CLASSG` 证据包 9 件需重切、1 件源已丢失
（见补遗 §三 / §四 D1-D2）。①不修，**TAUTOLOGY 之后每一份跑录都会重演**。

---

## 二、必做 A：修捕获链（根治 ①）

**两种可行路线，任选其一，但须在回执说明为何选它。**

**路线 1（推荐）——改 `pwsh` + 显式钉 UTF-8：**

```powershell
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
$OutputEncoding = [Console]::OutputEncoding
$log = Join-Path $OutDir 'run.log'
& pwsh -NoProfile -ExecutionPolicy Bypass -File $runner -Type Unit -OutputDir TestResults *>&1 |
    Tee-Object -FilePath $log
```

要求：写盘用 UTF-8 **无 BOM**（与 `.editorconfig` 的 `utf-8` 一致），
且在 `.tmp/fc/run-fixtures.ps1` 开头显式设置，不依赖调用方环境。

**路线 2（更彻底）——不采控制台输出，改从 `TestResults/UnitTestResults.xml` 取断言消息：**

DUnitX 的 XML 里有结构化断言消息，不经过控制台代码页，天然免疫 ①②。
若选此路线，须同时产出一份**人类可读**的 `.log`（由 XML 渲染，规则须写在脚本注释里），
并保证 MANIFEST 记录的 SHA256 指的是人类可读那份。

**验证要求（两种路线都要做）**：

1. 跑一个**含中文用例名或中文断言消息**的 fixture，证明 `run.log` 里中文不再变成 U+FFFD。
   若现成 fixture 没有中文，**新写一个最小中文 fixture 专门取证**（可放 `.tmp`，不入库），
   不得用"没有中文所以看不出问题"交差。
2. `run.log` 的 U+FFFD 计数 = 0。
3. **`run-utf8.log` 与 `run.log` 必须等价**——当前 `ReadAllText`/`WriteAllText` 归一化会把
   FFFD 抹平为 0，两者不等价（这是主控溯源时踩的坑，曾导致比值区间被打成 [0.00, 2.83]）。
   修后二者应逐字节一致；若不再需要这一层归一化，**删掉它**，别留一个会骗人的同名件。

---

## 三、必做 B：立归档字节保真纪律 + 执行 9 件重切

### B1 归档纪律（本单的核心产出）

所有进入 `CodeReview/**` 证据目录的**二进制或编码敏感件**（跑录 `.log`、XML、`.tsv` 等）：

1. **只许逐字节拷贝**，禁止任何读-解码-写往返。
   即 `Copy-Item -LiteralPath <源> -Destination <归档> -Force` 或 `fs.copyFileSync`；
   **不许** `Get-Content` / `ReadAllText` / `Set-Content` / `Out-File` / `>` 重定向 /
   PowerShell 管道落盘。
2. **随件 manifest**：MANIFEST 件记录每件的
   `归档文件名 | 源路径 | 源 SHA256 | 行数 | 锟斤拷 数 | U+FFFD 数`。
   源路径须精确到文件，且**只认 `run.log` 类原始捕获件，不认归一化后的派生件**。
3. **manifest 随归档件同一笔提交入库**。将来谁质疑某份跑录，看 manifest 即可，
   不必重跑溯源。
4. **不得 git rebase / amend 已入库的跑录提交**；重切走新提交，旧 blob 由 git 历史保全。

### B2 重切 `WO-20261004-MC-甲-CLASSG` 的 9 件

范围与源 SHA256 **以补遗 §三 表为准**（机器可读版：主控本机 `.tmp/log-source-map.json`，
内容与补遗 §三 一致，甲按表中路径自行复算 SHA256 比对）：

| 归档件 | 源（`.tmp/fc/` 下） |
|---|---|
| `M1-BUG009-格式改为非JSON.log` | `mutations/M1-BUG009-格式改为非JSON/run.log` |
| `M2-BUG059-改成白名单内类型.log` | `mutations/M2-BUG059-改成白名单内类型/run.log` |
| `M3-BUG060-嵌套深度降到3.log` | `mutations/M3-BUG060-嵌套深度降到3/run.log` |
| `M3-BUG060b-published深度降到3.log` | `mutations/M3-BUG060b-published深度降到3/run.log` |
| `M4-BUG073-改用白名单前缀类型.log` | `mutations/M4-BUG073-改用白名单前缀类型/run.log` |
| `M5-Destroy不取消在途worker-转红.log` | `mut-M5b/run.log` |
| `M6full-Detach破三处守卫-转红.log` | `mut-M6full/run.log` |
| `全量套件-改动后.log` | `full-classg/run.log` |
| `改动后-6fixture读数.log` | `classg-run7/run.log` |

**承重件也要重切**（`M5-Destroy…` / `M6full…`）：这两件 ASCII 与源逐字节一致、不重切也不影响判据，
但 Unicode 层的 锟斤拷 是错的，留着会让后续任何自动化比对判"内容不同"。
重切对它们的 ASCII 零改动。

### B3 标注不可重切的那 1 件

`全量套件-基线d86ead8.log`（181 行 / 锟斤拷 = 24）**源已丢失**（全 `.tmp` 无同长 `run.log`）。
**不得重切、不得凭印象补内容**。只在 MANIFEST 件里标注「源已丢失，唯一版本，
乱码区不可复原」，并说明它是基线读数、乱码不触及判据。

---

## 四、登记项：`Scripts/**` 缺口（不动手）

1. `Scripts/check_doc_links.ps1` 的候选正则只认 md/pas/dpk/dproj/ps1/bat/sql 七种扩展名，
   `.tsv`、`.log` 游离在断链检查外。已由 `WO-20261004-MC-甲-DOCLINKFIX` 登记，本单不重复。
2. **新发现**：仓根级文件在子目录文档里必须写 `./` 前缀（如 `` ./DeepBaseFMX.dpk ``）
   才含路径分隔符、按 repoRoot 解析；裸名按 targetDir 解析必断。
   这是**全仓通用规则**，建议后续单独立项统一清理，本单只登记。
3. 跑录归档缺 manifest 这件事本身没有门禁把守——`mojibake-gate` 只扫 `.pas`，
   `evidence-encoding-gate` 的 E3 判据按设计排除还原出 U+FFFD 的行 ⇒ `CodeReview/**` 下的
   `锟斤拷` 处于**双重豁免**中，四门全绿不代表它干净。
   **建议后续由主控立项评估补一道 `CodeReview/**` 的归档件编码门禁**，本单不动 `Scripts/**`。

---

## 五、验收判据

| 判据 | 要求 |
|---|---|
| R1 捕变链已修 | `.tmp/fc/run-fixtures.ps1` 不再用裸 `powershell` 5.1 管道落盘；路线与理由写入回执 |
| R2 中文取证 | 有中文 fixture 的实跑证据，`run.log` U+FFFD = 0，中文原样可见 |
| R3 派生件等价或删除 | `run-utf8.log` 与 `run.log` 逐字节一致，或已删除；脚本注释说明 |
| R4 9 件重切完成 | 逐件 SHA256 与补遗 §三 源列一致、锟斤拷 = 0、行数一致 |
| R5 manifest 入库 | MANIFEST 覆盖 14 件（9 重切 + 4 原本干净 + 1 源丢失标注） |
| R6 承重件未被削弱 | `M5-Destroy…` / `M6full…` 的 fixture 全限定名与 `Expected [3] but got [4]` 类承重串仍与源一致（主控抽 1 件复核） |
| R7 纪律 | 一笔 H15、禁动区零触碰、未 push、非 `.md` 计数 0（manifest 若为 `.md` 则计入） |
| R8 回执自检声明 | 明写"我未修改任何 ASCII 字符"，并附自检命令与输出 |

---

## 六、不做的事

- 不改 `Scripts/**`、不改 `Core/**`、不改产品代码。
- 不把 `.tmp/fc/**` 移出 gitignore（需先提方案等裁定）。
- 不重跑 CLASSG 套件（本单只修工具与既有归档件，不重开判据）。
- 不删 `全量套件-基线d86ead8.log`。
