# 跑录归档 MANIFEST —— 逐字节重切溯源

**授权**：主控 CLASSG 二轮裁定「一、重切授权：9 件，条件五条」（工单 RUNLOGCAP 前置）。
**执行**：AI 甲，2026-10-04。
**范围**：`CodeReview/20261004-AUDIT-甲-CLASSG-证据/跑录/` 全部 13 份归档日志。

---

## 一、五条必要条件合规声明

| 条件 | 执行方式 | 自检结果 |
|---|---|---|
| ① 只许逐字节拷贝，禁一切读-解码-写往返 | 一律 `[System.IO.File]::Copy(src, dst, true)`。全程未对任何一件做过「读文本→解码→写回」 | 9 件重切后 SHA256 与源 SHA256 **逐件相等**（§三；**口径限制见 §七** —— 该 SHA 为工作树形态，仓库侧不能直接复算） |
| ② 只认 `run.log`，不认 `run-utf8.log` | 源一律取 `run.log`。`run-utf8.log` 是 `[System.IO.File]::ReadAllText` + `WriteAllText` 的归一化产物，会把 U+FFFD 抹平，与 `run.log` **不等价**，故一律排除 | 9 件源全部为 `run.log`；`run-utf8.log` 未参与任何一件 |
| ③ manifest 随件入库记录源路径 + SHA256 | 即本文件，§三 给出 13 件全量溯源 | 13/13 有记录 |
| ④ 重切后自检并声明未改 ASCII | 见 §四 | 已声明，见 §四 |
| ⑤ 不得 rebase / amend 旧提交 | 全部为新增提交，未触碰 `2463e5b` 及其它历史提交 | 满足 |

## 二、损坏成因（一次说清，供后续门禁设计取用）

损坏**分两段**，都在我这一侧：

1. **有损段（不可逆，早于归档）**：`.tmp/fc/run-fixtures.ps1:26` 用 `& powershell`（Windows PowerShell 5.1 子进程）且未钉 `[Console]::OutputEncoding`，DUnitX 的中文在**落盘之前**就已被按错误代码页解码成 **U+FFFD 替换字符**。U+FFFD 不可逆，换任何解码策略都救不回来。
2. **遮蔽段（我造成的）**：归档时我又按 GBK 解码 `run.log` 再写 UTF-8，把 U+FFFD 变成了 `锟斤拷`。而 `evidence-encoding-gate` 的 E3 规则**按设计排除** `锟斤拷` 族、`mojibake-gate` **只扫 `.pas`** —— 四道门因此全绿。**即：门本来能看见的 U+FFFD，被我伪装成了门按设计不管的形态。**

**反向验证**：未重切的 4 件（`M5-前置` / `M6-仍绿` / `M7` / `终态`）当时也走过同一条 GBK 往返，但因**跑录输出中不含中文**，往返恰好无损，归档与源本就逐字节相等。⇒ 损坏只在含中文的输出上发生，与成因诊断吻合。

## 三、13 件全量溯源

`状态` 列：`已重切` = 本次逐字节重切；`本就一致` = 归档时已与源逐字节相等（输出无中文，往返无损）；`源丢失` = 无法重切。

| 归档件 | 源路径 | 字节 | SHA256（归档 = 源） | 状态 |
|---|---|---|---|---|
| `M1-BUG009-格式改为非JSON.log` | `<repo>/.tmp/fc/mutations/M1-BUG009-格式改为非JSON/run.log` | 53654 | `3545c1076feba6893f6fdf62ab5426e50b619fe80ded7d2bdd13fbee8a459e6e` | 已重切 |
| `M2-BUG059-改成白名单内类型.log` | `<repo>/.tmp/fc/mutations/M2-BUG059-改成白名单内类型/run.log` | 52618 | `5f9ce170dc5a565e9f7a495d4a0c4dcd3cee2e07e0141efe7b8fa43bc507fc68` | 已重切 |
| `M3-BUG060-嵌套深度降到3.log` | `<repo>/.tmp/fc/mutations/M3-BUG060-嵌套深度降到3/run.log` | 52365 | `2c3561698e200e47a7be2825dd1db9be5b6d7243ad3c73c8d08981187d4f995f` | 已重切 |
| `M3-BUG060b-published深度降到3.log` | `<repo>/.tmp/fc/mutations/M3-BUG060b-published深度降到3/run.log` | 52802 | `32a3c37cd864e4008d65d2f0dae260c41390125386e58f55a85fdf60f6771c57` | 已重切 |
| `M4-BUG073-改用白名单内类型.log` | `<repo>/.tmp/fc/mutations/M4-BUG073-改用白名单内类型/run.log` | 52611 | `df69ddc9123ea7845ea47575efb4ed5f11b55047fd88e750592f4777ac6788f6` | 已重切 |
| `M5-Destroy不取消在途worker-转红.log` | `<repo>/.tmp/fc/mut-M5b/run.log` | 52452 | `78a8a27930cd9ba95b72717e24e58f21ad4a5788379f1b2e7b0c92ff3e9b924f` | 已重切 |
| `M6full-Detach破三处守卫-转红.log` | `<repo>/.tmp/fc/mut-M6full/run.log` | 52330 | `dbc7d9980c4751ea43735cfc3c1e525cf16f64a773a583406e6b45762363b19a` | 已重切 |
| `全量套件-改动后.log` | `<repo>/.tmp/fc/full-classg/run.log` | 18608 | `9875dbcccbca0ad4349043b1bff4d686abab425ebc4b77907c349e2deba16026` | 已重切 |
| `改动后-6fixture读数.log` | `<repo>/.tmp/fc/classg-run7/run.log` | 52947 | `d4fe150ec75429d3e0e8aa9fb2e8df32e9551d60f78d4511e67e5b5d714619bf` | 已重切 |
| `M5-前置-两件补真断言全绿.log` | `<repo>/.tmp/fc/last2-run3/run.log` | 51619 | 与归档一致 | 本就一致 |
| `M6-Detach破两处守卫-仍绿.log` | `<repo>/.tmp/fc/mut-M6/run.log` | 51768 | 与归档一致 | 本就一致 |
| `M7-StopHealthMonitor去幂等守卫-转红.log` | `<repo>/.tmp/fc/mut-M7/run.log` | 54625 | 与归档一致 | 本就一致 |
| `终态-两件补真断言全绿.log` | `<repo>/.tmp/fc/final-green/run.log` | 51619 | 与归档一致 | 本就一致 |
| `全量套件-基线d86ead8.log` | **（已丢失）** | 19238 | `34026e1a3632500a671380b92955be06783acaa357a7ae907147b829687b0e4a` | **源丢失，未重切** |

### 关于 `全量套件-基线d86ead8.log`（唯一未修件）

- 全 `.tmp` 无同长源，**不可重切**。
- 残留 `锟斤拷` 24 处、`U+FFFD` 0 处。
- 它是**基线读数**，判据只用其中 ASCII 部分（`Found / Ignored / Passed / Leaked / Failed / Errored` 与失败用例名），**乱码不触及任何判据**。按主控裁定：**只在本 MANIFEST 标注，不作债**。

## 四、ASCII 自检声明（条件④）

比对基线 = 覆盖前的工作树字节；对照 = 重切后字节。逐件结论：

### 4.1 两件承重件：**ASCII 逐字节零改动** ✔

| 归档件 | 旧 ASCII 字节 | 新 ASCII 字节 | 结论 |
|---|---|---|---|
| `M5-Destroy不取消在途worker-转红.log` | 52294 | 52294 | **逐字节相等** |
| `M6full-Detach破三处守卫-转红.log` | 52228 | 52228 | **逐字节相等** |

判据 3 的承重读数（`Expected [3] but got [4]`、`Expected [8] but got [11]`）在这两件上**与源逐字节一致，重切零风险**。这独立复现了主控溯源表里的 `asciiOk: true`。

### 4.2 其余 7 件：ASCII 净 **+1 字节**，且差异全部是**修复**

差异仅两类，无第三类：

1. **旧版丢失 1 个 `]`（`0x5D`）**，出现在失败消息的 `[ TInterlocked.CompareExchange ]` 结尾 —— 与主控实测一致。
2. **旧版把真实字节写成 `?`（`0x3F`）**，新版还原为真值。分布：M1 有 6 处、M4 有 2 处、M2 / M3 / M3b / `全量套件-改动后` / `改动后-6fixture读数` 各 1 处，还原值多为 `0x20`（空格），M4 另有 1 处为 `0x0D`。

⇒ 即：**GBK 往返不只把 U+FFFD 变成 `锟斤拷`，还连 ASCII 一起吃**。我在上一轮汇报里说的「承重 ASCII 完好」，对 M5 / M6full 单件成立，**作为族级断言是错的**（在 M1 / M2 / M4 上不成立）。此处按实测口径更正。

## 五、RUNLOGCAP：捕获链路修复与取证（工单 RUNLOGCAP）

### 5.1 缺陷定位（本机实测）

| 环节 | 事实 |
|---|---|
| 写方 | Delphi exe 按 **ACP = 936（GBK）** 写 stdout |
| 读方（旧） | PowerShell 文本管道按 `[Console]::OutputEncoding = 65001（UTF-8）` 解码 |
| 后果 | GBK 字节不是合法 UTF-8 ⇒ 解码不成立 ⇒ 产出 **U+FFFD**。**中文在落盘之前即被有损销毁，不可逆** |

⇒ 关键证据：真原始字节用**严格 UTF-8 解码会直接抛异常**（`Unable to translate bytes [CB] at index 51673`），坐实「写方不是 UTF-8」。

### 5.2 修法与落点

新增受控脚本 `Scripts/capture_test_run.ps1`（**不修 `.tmp/fc/run-fixtures.ps1`** —— `.gitignore:36` 的 `*.tmp` 匹配整个 `.tmp/` 目录，该脚本不受控，修在原地对他人无效，而 TAUTOLOGY 是主控侧在跑）。

四条约定：

1. stdout 在**进程级**重定向（`Start-Process -RedirectStandardOutput`），字节不经过 PowerShell 文本管道；
2. 全文只解码 **1 次**，码页取自 OS 的 ACP（经 `CultureInfo.TextInfo.ANSICodePage`；**不用** `[Text.Encoding]::Default`，.NET Core 下它是 UTF-8、取不到 ACP）；
3. **自检后落盘**：所选码页须「重新编码后逐字节还原原始字节」**且**「零 U+FFFD」，否则判失败；
4. 同时产出 `capture-provenance.json`（原始字节 SHA256 + 所用码页 + 各候选评分 + 往返结论），使证据可回溯到确切原始字节。

### 5.3 实跑取证（含中文的 fixture，M5b 变异）

用 `Tests/Test.DeepBase.Browser.CDP.TAutomationCDPLifecycleTests`（两条用例的断言消息均为中文），施加 M5b 变异使其转红：

| 捕获方式 | 中文断言消息 | 计数 |
|---|---|---|
| 旧（文本管道 + 按 65001 解） | **不可读** | U+FFFD 45 |
| 新（进程级重定向 + ACP936 单次解码） | **`宿主销毁后轮询线程仍在发 CDP 命令（销毁前 3 → 销毁后 4）：说明 Destroy 没有让在途 worker 停下来`** | 汉字 30 / U+FFFD 0 / 锟斤拷 0 |

读数 `Found 23 / Passed 22 / Failed 1`，与原 M5b 判定**一致** ⇒ 换捕获不改结论。
证据：`RUNLOGCAP-受控脚本实跑-中文可读.log` + `RUNLOGCAP-受控脚本实跑-溯源.json`。

### 5.4 守卫的真实边界（实测结论，不夸大）

守卫用**往返校验**（解码后按同码页再编码，必须逐字节还原），实测有牙齿：

| 输入 | 往返 | 判定 |
|---|---|---|
| 真 GBK 原始字节 + ACP936 | **True** | 放行 |
| 同一批字节 + UTF-8（码页错） | **False** | 拦下 |

但**抓不到**「上游已用文本管道解码过」的输入：ACP936 对任意字节几乎都是双射且极少产 U+FFFD，故一个已被上游毁掉的文件（UTF-8 + 45 U+FFFD）会被 ACP936 干净往返并放行。本脚本不消费他人产出的日志，而是自己先落原始字节（约定 1），上游解码环节不存在，故此缺口不影响其用途；**但若要拿它去校验别人已生成的日志，不可依赖本守卫**。

### 5.5 门禁面缺口（仍然存在）

证据门只查 E1(NUL)，U+FFFD 属合法 UTF-8 ⇒ 门**看不见**这类损伤（探针实测：UTF-8 原始 + 45 处 U+FFFD ⇒ `evidence-encoding-gate EXIT=0`）。`Scripts/capture_test_run.ps1` 是**流程层面**的兜底，不是门禁；是否新增门禁规则由主控裁定。

## 六、重切后的计数与门禁读数

### 6.1 计数（**已订正**）

| 项 | 数 |
|---|---|
| 已重切 9 件的 `锟斤拷` | **232 处 → 0 处** |
| 未重切 4 件的 `锟斤拷` | **24 处**（全部来自 `全量套件-基线d86ead8.log`；另 3 件本就为 0） |
| 全部 13 件合计 | **256 处 → 24 处** |

逐件（重切前，从 git blob 直接计数，非手算）：

| 归档件 | `锟斤拷` | 状态 |
|---|---|---|
| M1-BUG009 | 55 | 已重切 |
| M2-BUG059 | 26 | 已重切 |
| M3-BUG060 | 20 | 已重切 |
| M3-BUG060b | 30 | 已重切 |
| M4-BUG073 | 27 | 已重切 |
| M5-Destroy…转红 | 18 | 已重切 |
| M6full…转红 | 12 | 已重切 |
| 全量套件-改动后 | 24 | 已重切 |
| 改动后-6fixture读数 | 20 | 已重切 |
| **已重切 9 件小计** | **232** | |
| 全量套件-基线d86ead8 | 24 | 源丢失，未重切 |
| M5-前置 / M6-仍绿 / M7 / 终态 | 0 / 0 / 0 / 0 | 本就一致（输出无中文） |
| **未重切 4 件小计** | **24** | |

⚠️ **本文件此前三处写作「9 件 188 处」，是错的。** 188 是只加了 7 个变异件
（55+26+20+30+27+18+12），**漏计** `全量套件-改动后` 24 与 `改动后-6fixture读数` 20。
正确值为 **232**。已由主控独立复算确认。

### 6.2 `U+FFFD` 如实可见的 9 组计数

132 / 71 / 52 / 79 / 71 / 45 / 29 / 68 / 52（合计 599），与 §三 表中逐件一致。

### 6.3 门禁读数

- 9 件 `锟斤拷` 由 232 处降为 **0 处**。
- `evidence-encoding-gate`：重切**不会**把门打红 —— 已用探针文件实测（UTF-8 原始 + 45 处 U+FFFD）`EXIT=0`，门只查 E1(NUL)，U+FFFD 属合法 UTF-8。**但也正因如此，门看不见这类损伤** —— 见 §5.5。

## 七、溯源 SHA 的口径限制（主控发现，本文件此前未记录）

§三 表中的 SHA256 一律是**工作树形态**的哈希。`.gitattributes:5` 是 `* text=auto`，
而 `*.log` / `*.json` 未列入任何显式 EOL 规则 ⇒ **git 入库时把行尾归一为 LF**。

实测（跑录目录 16/16 件）：

| 项 | 实测 |
|---|---|
| 工作树 SHA256 == blob SHA256 | **0 / 16** |
| 工作树 CR 数 | 178 – 420 |
| blob CR 数 | **全部为 0** |

⇒ **内容无损**（归一化只改行尾），但 **§三 的 SHA256 无法从仓库侧直接复算** ——
必须先把 blob 的 LF 还原成 CRLF 才能得到表中的值。

⚠️ 我此前写的「不影响内容」**低估了后果**：字节级同一性保证**不随一次 checkout 存活**。
取证口径的统一方案由主控另立 **PROVCAP** 裁定；本文件按主控指示**只登记事实、不自行选定口径**。

附：`RUNLOGCAP-受控脚本实跑-溯源.json` 里的 `rawSha256` 指向 `.tmp/` 下的
`raw-redirect.bin`，该文件按设计不入库，故那一项**在仓库侧同样无法复算**。
