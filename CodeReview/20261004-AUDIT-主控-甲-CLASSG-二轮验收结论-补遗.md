# WO-20261004-MC-甲-CLASSG 二轮验收结论 补遗（归档跑录乱码裁定）

**单号**：对 `CodeReview/20261004-AUDIT-主控-甲-CLASSG-二轮验收结论.md` §五 的订正
**受审输入**：开发甲 2026-10-04 报「已入库证据文件存在先有 U+FFFD、再被转成 锟斤拷 的乱码」，
自报 7 文件 / 188 处，附成因链两段、承重 ASCII 完好论断、门禁探针实验与捕获链系统性缺陷
**裁定人**：主控
**日期**：2026-10-04
**前一版结论**：`CodeReview/20261004-AUDIT-主控-甲-CLASSG-二轮验收结论.md`

---

## 〇、裁定摘要

**甲的报备逐条复算后，数字偏小、结论偏轻；但主裁不变。**

| 项 | 甲自报 | 主控复算 | 裁定 |
|---|---|---|---|
| 乱码文件数 | 7 | **10** | 甲漏 3 件全量/合订读数 |
| 锟斤拷 处数 | 188 | **256** | 以 256 为准 |
| 7 个 FFFD 对应值 | 132/71/52/79/71/45/29 | **逐一吻合** | 甲的取证方法可信 |
| 成因链两段 | lossy 捕获 + GBK 转换 | **两段均坐实** | 接受 |
| 承重 ASCII 完好 | M5/M6full 干净 | **ASCII 与源逐字节一致** | 接受，比甲说得更硬 |
| 归档连带损伤 | 未提 | **ASCII 亦受损**（吃尾字符、变 `?`） | **本补遗新增，主控查得** |
| 可重切件数 | 7（自报） | **9**（+`改动后-6fixture读数`、`全量套件-改动后`） | 授权 9 件 |
| 源已丢失件数 | 未识别 | **1**（`全量套件-基线d86ead8.log`） | **不得重切，登记** |

**对 `WO-20261004-MC-甲-CLASSG` 结案裁定的影响：无。** 判据 3 的两份承重跑录
（M5-Destroy 转红、M6full 转红）的 ASCII 内容与源 `run.log` **完全一致**，其判别力不受损伤；
判据 6 的类 G 读数来自主套件 XML 而非这两份日志的乱码区。**结案继续有效。**

**但 §五 原文有三处必须订正**，且暴露出一个会打穿后续所有跑录的系统性缺陷，
故当场派生 `WO-20261004-MC-甲-RUNLOGCAP`。

---

## 一、订正 §五 的三处

### 订正 1：不是「2 行新增」，是「256 处 / 10 文件」

§五 E2 写「2 个新提交的跑录件各带 1 行 锟斤拷」，把 `M1–M4` / `全量套件-*` /
`改动后-6fixture读数` 记为「首轮存量，非本单」。这个记账本身没错，
但它导致我低估了同一个机制在全证据包内的作用面。按行计：

| 归档件 | 锟斤拷 处数 |
|---|---|
| `M1-BUG009-格式改为非JSON.log` | 55 |
| `M2-BUG059-改成白名单内类型.log` | 26 |
| `M3-BUG060-嵌套深度降到3.log` | 20 |
| `M3-BUG060b-published深度降到3.log` | 30 |
| `M4-BUG073-改用白名单前缀类型.log` | 27 |
| `M5-Destroy不取消在途worker-转红.log` | 18 |
| `M6full-Detach破三处守卫-转红.log` | 12 |
| `全量套件-基线d86ead8.log` | 24 |
| `全量套件-改动后.log` | 24 |
| `改动后-6fixture读数.log` | 20 |
| **合计** | **256** |

余 4 件（`M5-前置` / `M6-Detach破两处守卫` / `M7` / `终态`）实测 锟斤拷 = 0，与甲自报吻合。

### 订正 2：GBK 往返不只伤中文，也伤 ASCII

甲只察知「U+FFFD 变 锟斤拷」。主控逐行归一化比对源与归档的 ASCII 后，
发现**损伤溢出到 ASCII 区**，两种形态：

```
M1-BUG009-格式改为非JSON.log   L376
  源  : "  Message: Condition is False when True expected. [§ TInterlocked.CompareExchange §]"
  归档: "  Message: Condition is False when True expected. [§ TInterlocked.CompareExchange §"
  也无法在文本中显示，主控用字符替换占位        ^ 结尾 ] 被吃掉

M1-BUG009-格式改为非JSON.log   L379
  源  : "  Message: Expected [500] but got [0] § 0 + § 0 § 500"
  归档: "  Message: Expected [500] but got [0] § 0 + §?0 § 500"
                                                ^ ASCII 字符被替换成 ?
```

（`§` 为主控比对时对非 ASCII 段的归一化占位符，非原文。）

差异行数分布：

| 归档件 | ASCII 差异行数 | 承重性 |
|---|---|---|
| `M1-BUG009-格式改为非JSON.log` | 7 | 判据 2 件，非承重 |
| `M2-BUG059-改成白名单内类型.log` | 2 | 判据 2 件，非承重 |
| `M3-BUG060-嵌套深度降到3.log` | 0 | — |
| `M3-BUG060b-published深度降到3.log` | 0 | — |
| `M4-BUG073-改用白名单前缀类型.log` | 3 | 判据 2 件，非承重 |
| `M5-Destroy不取消在途worker-转红.log` | **0** | **判据 3 承重件，ASCII 完好** |
| `M6full-Detach破三处守卫-转红.log` | **0** | **判据 3 承重件，ASCII 完好** |
| `全量套件-改动后.log` | 2 | 非承重 |
| `改动后-6fixture读数.log` | 2 | 非承重 |

**⇒ 损伤集中在判据 2 的五件与三份合订读数；判据 3 承重件 ASCII 零差异。**
这是「主裁不变」的技术根据：`M5` / `M6full` 里的 fixture 全限定名、
`Expected [3] but got [4]` 等承重串与源 `run.log` 逐字节一致。

### 订正 3：不是「2 行」免责，而是「双重豁免」仍无门禁判它

§五 E3 关于门禁盲区的结论**成立且范围更大**：`CodeReview/**` 下的 锟斤拷
既不在 `mojibake-gate` 扫面（只扫 `.pas`），又被 `evidence-encoding-gate` 的 E3 判据
按设计排除（还原出 U+FFFD 的行不判）。复跑门禁探针 `--all-worktree` → **EXIT=0**，
与甲报一致。这条仍只登记、不判甲违规。

---

## 二、成因链：甲报两段均坐实，另补第三段

| 段 | 位置 | 机制 | 状态 |
|---|---|---|---|
| ① 捕获即 lossy | `.tmp/fc/run-fixtures.ps1:26` | `& powershell @cliArgs *>&1 \| Tee-Object -FilePath $log` 起 WinPS 5.1 子进程且未钉 `[Console]::OutputEncoding`，中文在落盘前已按错误代码页解码成 U+FFFD | **坐实**（该文件在 gitignore，仅工作树证据） |
| ② 归档 GBK 往返 | 甲的转存动作 | 读 `.log` 时按 GBK 解码，UTF-8 合法的 U+FFFD 三个字节被逐字节映射成 `锟斤拷` | **坐实**（实测 256 处） |
| ③ **ASCII 连带损伤** | 同一次 GBK 往返 | 非法字节序列的边界效应吃掉紧邻 ASCII（结尾 `]`）并把部分字节换成 `?` | **本补遗新增** |

**注意 ③ 的性质**：它不是「乱码区变大」，而是**证据内容本身的缺失**。所以
「承重 ASCII 完好」这句话必须**逐件验**，不能作为族级断言——甲在报告里是对 M5/M6full
单独说的，用法正确；但若有人把它推广成「ASCII 都没事」，在 M1/M2/M4 上就是错的。

### 溯源只能认 `run.log`，不能认 `run-utf8.log`

`.tmp/fc/*/` 下另有 `run-utf8.log`，由 `[System.IO.File]::ReadAllText`/`WriteAllText`
归一化产生。该归一化会把 U+FFFD **抹平为 0**，与 `run.log` 不等价。
凡以 `run-utf8.log` 为锚的比值判据一律失效。**manifest 与重切指令只认 `run.log`。**

---

## 三、溯源表（三重判据唯一定源，9/14 件可重切)

ASCII 内容重合度**不能**作判据：同一套件的 ASCII 输出几乎一致（唯一有区分度的中文
恰是被毁的那部分），Jaccard 会把 14 份全判成并列。有效判据是
**目录同名 + 行数精确相等 + FFFD/锟斤拷 比值**（实测比值区间 **[2.40, 2.83]**，9 个有效锚点）。

| 归档件 | 源（`.tmp/fc/` 下） | 行数 | 锟斤拷 | FFFD | 比值 | ASCII | 源 SHA256 |
|---|---|---|---|---|---|---|---|
| `M1-BUG009-格式改为非JSON.log` | `mutations/M1-BUG009-格式改为非JSON/run.log` | 416 | 55 | 132 | 2.40 | 受损 | `3545c1076feba6893f6fdf62ab5426e50b619fe80ded7d2bdd13fbee8a459e6e` |
| `M2-BUG059-改成白名单内类型.log` | `mutations/M2-BUG059-改成白名单内类型/run.log` | 405 | 26 | 71 | 2.73 | 受损 | `5f9ce170dc5a565e9f7a495d4a0c4dcd3cee2e07e0141efe7b8fa43bc507fc68` |
| `M3-BUG060-嵌套深度降到3.log` | `mutations/M3-BUG060-嵌套深度降到3/run.log` | 401 | 20 | 52 | 2.60 | 受损 | `2c3561698e200e47a7be2825dd1db9be5b6d7243ad3c73c8d08981187d4f995f` |
| `M3-BUG060b-published深度降到3.log` | `mutations/M3-BUG060b-published深度降到3/run.log` | 405 | 30 | 79 | 2.63 | 受损 | `32a3c37cd864e4008d65d2f0dae260c41390125386e58f55a85fdf60f6771c57` |
| `M4-BUG073-改用白名单前缀类型.log` | `mutations/M4-BUG073-改用白名单前缀类型/run.log` | 405 | 27 | 71 | 2.63 | 受损 | `df69ddc9123ea7845ea47575efb4ed5f11b55047fd88e750592f4777ac6788f6` |
| `M5-Destroy不取消在途worker-转红.log` | `mut-M5b/run.log` | 399 | 18 | 45 | 2.50 | **完好** | `78a8a27930cd9ba95b72717e24e58f21ad4a5788379f1b2e7b0c92ff3e9b924f` |
| `M6full-Detach破三处守卫-转红.log` | `mut-M6full/run.log` | 395 | 12 | 29 | 2.42 | **完好** | `dbc7d9980c4751ea43735cfc3c1e525cf16f64a773a583406e6b45762363b19a` |
| `全量套件-改动后.log` | `full-classg/run.log` | 179 | 24 | 68 | 2.83 | 受损 | `9875dbcccbca0ad4349043b1bff4d686abab425ebc4b77907c349e2deba16026` |
| `改动后-6fixture读数.log` | `classg-run7/run.log` | 408 | 20 | 52 | 2.60 | 受损 | `d4fe150ec75429d3e0e8aa9fb2e8df32e9551d60f78d4511e67e5b5d714619bf` |
| `全量套件-基线d86ead8.log` | **无**（181 行 / KJK=24） | 181 | 24 | — | — | — | **源已丢失，不得重切** |

余 4 件 `M5-前置` / `M6-Detach破两处守卫` / `M7` / `终态` 的 锟斤拷 = 0，不须重切；
其中 `M5-前置` 与 `mut-M5/run.log` 行数不符（384 ≠ 392），已登记不追。

### 为什么「重切」在这里不是销毁证据

14 份归档件**全部在 git 内**，`CodeReview/20261004-AUDIT-甲-CLASSG-证据/跑录/` 工作树 clean。
重切前的那一版 锟斤拷 blob 被 git 历史钉死，`git show <recut-commit>^:<path>` 可取回。
**⇒ 授权重切不减少证据，只改乱码形态。** 这也是"允许重切"与"禁止重切"的分界：
凡 git 未跟踪的归档件，重切即真丢失，一律不许。

---

## 四、裁定与授权

### D1 授权重切 9 件

范围即 §三 表中 9 行（含承重件 `M5-Destroy…` / `M6full…`）。
**尽管这两件 ASCII 完好，仍列入**——理由：`锟斤拷` 在 Unicode 层面是错的，
留着会让后续任何自动化比对判"内容不同"，且重切对 ASCII 零改动、风险为 0。

**必要条件（缺一不验收）**：

1. **只许逐字节拷贝**：源 → 归档，禁止任何读-解码-写往返。
   即 `Copy-Item -LiteralPath <源> -Destination <归档> -Force` 或 `fs.copyFileSync`，
   **不许** `Get-Content` / `ReadAllText` / `Set-Content` / `Out-File` / `>` 重定向。
2. **源只认 `run.log`**，不认 `run-utf8.log`（见 §二）。
3. **manifest 随件入库**：在跑录目录下新建 MANIFEST 件（路径见下方代码块），记录 14 件各自的

   ```
   CodeReview/20261004-AUDIT-甲-CLASSG-证据/跑录/MANIFEST.md
   ```
   `归档文件名 | 源路径 | 源 SHA256 | 行数 | 锟斤拷 数 | FFFD 数`，
   与 §三 表一致。manifest 是对甲自报的主控背书替代物——将来谁质疑，
  看 manifest 即可，不必重跑溯源。
4. **重切后自检**：归档件 锟斤拷 数 = 0、U+FFFD 数与 manifest 的 FFFD 列一致、
   行数一致；并声明"我未修改任何 ASCII 字符"，由主控抽 1 件复核。
5. **不得改动 git 历史**：新提交，不 rebase、不 amend 已入库的跑录提交。

### D2 `全量套件-基线d86ead8.log` 不得重切

181 行 / 锟斤拷 = 24，全 `.tmp` 无同长 `run.log`，源已丢失。
**处置**：保留现状，在 MANIFEST 件里标注「源已丢失，唯一版本，乱码区不可复原」，
并在该件内容中不得再派生引用。它是基线读数，作用是证明"改动前就有这些红"，
乱码不触及判据，**不作债**。

### D3 派生 `WO-20261004-MC-甲-RUNLOGCAP`

修①捕获链（`run-fixtures.ps1:26`）并立归档纪律。**必须排在 TAUTOLOGY 产新证据之前**——
否则 TAUTOLOGY 会继续往豁免区里堆新的乱码日志。工单另立，见
`docs/ui/work-orders/WO-20261004-MC-甲-RUNLOGCAP-跑录捕获编码与归档字节保真.md`。

### D4 `WO-20261004-MC-甲-CLASSG` 结案裁定不变

依据 §一订正 2：判据 3 承重件 ASCII 零差异。其余判据不受影响。

---

## 五、答甲两问

**问 1：DOCLINKFIX 的裸名口径是否覆盖到他回执里那 4 条引用？**

不覆盖。他回执里被点的 `TestWaitForSelector_…` 等**用例名不带匹配扩展名**
（候选扩展名为 md/pas/dpk/dproj/ps1/bat/sql 七种），**不是 doc-links 的候选**。
`Scripts/check_doc_links.ps1` 的候选来源是反引号内带上述扩展名的串（`:25`）加 markdown 链接（`:18`），
且无路径分隔符的裸 `.pas` 一律跳过（`:48-51`）。
真正要点的是 4 条「05-判据3-….md」形态的裸名，**归 `WO-20261004-MC-甲-DOCLINKFIX` D1 判**。

顺带留档（对全仓有效）：**仓根级文件在子目录文档里必须写 `./` 前缀**
（如 `` ./DeepBaseFMX.dpk ``）才含路径分隔符、才会按 repoRoot 解析；裸名一律按 targetDir
解析必断。已实测正反对照验证。甲回执若还有裸 `.md`/`.ps1` 引用，DOCLINKFIX 一并清。

**问 2：可否与 TAUTOLOGY / DOCLINKFIX 同批走？**

**不可。** RUNLOGCAP 是前置：它修的是"生产证据的工具"。TAUTOLOGY 要产出新跑录，
若仍在旧捕获链上跑，新日志会继续带 U+FFFD；届时要么再重切一次，
要么让 TAUTOLOGY 的证据从出生起就带伤。**顺序：RUNLOGCAP → TAUTOLOGY / DOCLINKFIX。**

---

## 六、留档：复算脚本与产物

| 文件 | 用途 |
|---|---|
| `.tmp/mc-verify-archive-mojibake.js` | 证据目录 锟斤拷/U+FFFD 全量清点 + 承重串检查 |
| `.tmp/mc-match-log-sources.js` | 溯源 v3：目录同名 + 行数 + FFFD/KJK 比值（ASCII 重合度已证不可用） |
| `.tmp/mc-diff-ascii.js` | ASCII 逐行差异定位（§一订正 2 的证据） |
| `.tmp/mc-emit-source-map.js` | 产出 §三 溯源表（含 SHA256） |
| `.tmp/log-source-map.json` | 溯源表机器可读版，供甲重切时逐件核验 |

`.tmp/**` 在 gitignore 内，仅本机留档；真相源是 §三 表与 MANIFEST 件。

---

## 七、主控自纠（记录方法论，不作甲债）

本轮我犯了一个**方向完全相反**的错，值得留档：初次溯源时我的脚本只扫了
`.tmp/fc/*/run.log`，漏了 `.tmp/fc/mutations/*/run.log`，据此一度虚报
「6 份有乱码的归档日志找不到同长源」并准备下"源已丢失"的结论。
v3 把候选扩到全 `.tmp` 后，7 个 FFFD 数**与甲的自报逐一吻合**。
⇒ **在"我方独立复算"与"对方自报"冲突时，先把扫描面补全再判对方错。**
这与已被记录的 `zero-trust-verification-two-hard-criteria` 是同一枚硬币：
零信任不是只不信对方，也不信自己的扫描器。
