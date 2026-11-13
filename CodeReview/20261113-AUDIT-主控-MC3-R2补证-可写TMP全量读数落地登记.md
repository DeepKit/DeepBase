# MC3 · R2 补证：可写 TMP 全量 `--all` 读数落地登记

> **性质**：主控**证据登记件**，不是裁定件、不是工单、不是二次验收。
> **不改判词**：`CodeReview/20261113-AUDIT-主控-MC3-R2验收结论与R3同轮派单裁定.md` 的 `ACCEPTED_WITH_OPEN` 与 R3 五件任务**一律不变**；本件不改任何已提交文件正文、不新增编号工单、不刷清单、不申请发布。
> **触发**：R2 裁定件 `:81` 记载「主控另在可写 TMP 下发起全量复跑，结果另存 `.tmp/WO-20261113-MC3-mc/r2/mc-all-writabletmp.*`，**不列为本裁定判据**」。该后台任务现已完成，读数落地；原件位于 `.tmp/`（被忽略），按证据纪律须固化哈希，否则读数不入库即等于未交付。
> **时标（只认实测）**：产物 mtime `2026-11-13 12:48:07 +0800`；裁定件提交 `63bad970 @ 2026-11-13T12:31:51+08:00`；`caae41b9 @ 11:40:30`。任务 duration `33m10s`（`GQrSTf`）。

---

## §1 环境锚点（强制证据，口径 B）

| 项 | 实测值 |
|---|---|
| 命令 | `node 09_工程脚本/build-gate/check_build.js --all` |
| NODE_OPTIONS | **清空**（`env.pop('NODE_OPTIONS', None)`，去除 safe-delete shim） |
| TMP / TEMP / TMPDIR | 均 `C:/Users/fuyi.it/AppData/Local/Temp`（可写） |
| cwd | `D:/_Progs/02Business/DeepBase` 主树工作树 |
| 直接退出码 | **`EXIT=1`** |
| 耗时 | `1989.6 s` |
| 产物 | `.tmp/WO-20261113-MC3-mc/r2/mc-all-writabletmp.log` / `.json` |

---

## §2 主控复算读数（全部来自日志原件，非自报）

| 判据 | 实测 |
|---|---|
| `[dpr]` 编译行 | **91** |
| `[dpk]` 编译行 | **25** |
| 扫描行 | `EXEMPTED_DIRS=3 EXEMPTED_DPR=1729 SCANNED_DPR=1820 SCANNED_DPK=97 TRACKED_DPR=91 TRACKED_DPK=25` |
| 汇总行 | `编译门禁统计：判定面=116 已跟踪=116 清单来源=all BUILD_CONFIG=debug .res生成=4 RES_PLACEHOLDER=19 编译器=dcc64.exe 陈旧DCU清理=0` |
| 归因行 | `资源链未验证：判定面内存在无 tracked .rc 的 {$R}（占位资源不得作为资源链通过依据）` |
| 判红行 | `编译门禁失败：5 个工程编译不过` |
| **`:233/:234` 占位判红行** | **0 条**（`占位资源不得与通过共存` 未出现） |
| **`F2039` 出现次数** | **0** |

### 5 条编译失败原文（可写 TMP 下的修前基线，逐字抄录）

```
DeepFlow/Source/DeepFlow.dpr 编译失败：DeepFlow.dpr(8) Fatal: F1026 File not found: 'Source\Core\DeepFlow.Engine.pas'
Examples/MVVMDemo/MVVMDemo.dpr 编译失败：LoginViewModel.pas(66) Error: E2004 Identifier redeclared: 'System.Generics.Collections'
Examples/Templates/CRUDApp/CRUDApp.dpr 编译失败：Entity.Customer.pas(38) Error: E2250 There is no overloaded version of 'Create' that can be called with these arguments
Tests/Probes/HB-UIShellProbe/HB.UIShellProbe.dpr 编译失败：HB.UIShellProbe.dpr(67) Fatal: F2613 Unit 'HB.UIShellGallery.MainForm' not found.
Tools/Calibration/Calib.Record.dpr 编译失败：Calib.Record.dpr(23) Error: E2029 Identifier expected but 'RECORD' found
```

---

## §3 与 R2 送审读数逐项比对

| 行 | R2 `all-1.log` / `all-1.err` | 主控 `mc-all-writabletmp.log` | 判定 |
|---|---|---|---|
| `EXEMPTED_DIRS=` | 1 行 | 1 行 | **逐字节 EQ** |
| `编译门禁统计：判定面=` | 1 行 | 1 行 | **逐字节 EQ** |
| `资源链未验证：` | 1 行 | 1 行 | **逐字节 EQ** |
| `编译门禁失败：5 个工程编译不过` | 在 `all-1.err:6`（stderr） | 在合并流（stdout+stderr） | **内容一致，仅分流差异**，非口径冲突 |
| 5 条失败错误码/行号 | `all-1.err:1-5` | 本件 §2 | **逐字一致** |
| `[dpr]` 行数 | 91 | 91 | **一致** |

> 主控复算时曾出现 `编译门禁失败：` 行 `R2=0 / MC=1` 的表观 `NEQ`，经核 `all-1.err:6` 确认：R2 把 `console.error` 单独重定向到 `.err`，主控合并了两流。**属证据载体分流，不是读数不一致**；登记留痕，不追责、不改判词。

---

## §4 三条实质结论

1. **R2 送审读数在独立环境下复现**。`EXIT=1 / 91 dpr + 25 dpk / 判定面 116 / RES_PLACEHOLDER=19 / .res生成=4 / 扫描行 1729-1820-97-91-25` 与 `all-1.*` 全部吻合。R2 裁定件 `:40/:79` 关于「5 个既有编译失败 + 19 条占位」的读数基础**成立**，R3-1 / R3-2 的现状描述**成立**。
2. **`F2039 = 0` 坐实环境归因**。R2 裁定件 §4-③ 判「去 shim 但 TMP 不可写时 116 个失败里 110 个是环境性 `F2039 Could not create output file '*.drf'`」；本次仅把 TMP 换成可写目录、其余不变，`F2039` 归零、失败数收敛到 5 ⇒ **根因 = TMP 不可写，非源码缺陷、非开发乙引入**。小面对照（`--dpr DeepBaseRun.dpr` 可写 TMP 下 `BUILD_EXIT=0`）得到全量级印证。
3. **`:233` 判红分支确未走到**。源码 `check_build.js:228-231` 在 `failed > 0` 时 `reportFailures()` + `process.exit(EXIT_BUILD_FAILED)`，先于 `:233` 的 `placeholderBlocked` 分支；实测日志 `:197` 的「资源链未验证」是 `resPlaceholder > 0` 的**无条件归因打印**，不是判红。⇒ 裁定件 `:40` 与 R3 单 `:46` 的「`failed>0` 先退出，`placeholderBlocked` 分支本轮未走到」**表述成立，无需自纠**；「占位资源与通过共存」仍是主树实际状态，R3-2 不得降级。

---

## §5 边界与时标错配登记（只登记，不改任何已提交正文）

1. **裁定件 `:81` 的「（`@ caae41b9`）」不严谨**。产物 mtime `12:48:07` 晚于 `63bad970`（`12:31:51`），任务 duration `33m10s` 起于约 `12:15`，期间 HEAD 由 `caae41b9` 变为 `63bad970`（后者仅新增两件主控 md，不含门禁源码与 `Tests/**`）。⇒ 本次读数的严格身份是**主树工作树跨 commit 的长跑读数**，**不是** @ 单一 commit 的隔离 `--detach` 读数。裁定件正文不改，本条登记为准。
2. **R3-4 的隔离读数要求不解除**。R3 单 `:82` 要求「隔离 `--detach` 工作树 @ 最终 commit 的全量 `--all` 读数（隔离树、可写 TMP、去 shim、直接退出码、扫描计数、91 行编译行、逐件失败归属）」仍为开发乙必做项；本件读数**不得**替代、不得声称已满足。
3. **仍不列为 R2 判据**。裁定件 `:81` 原口径「不列为本裁定判据」保持不变；本件只固化证据、不回溯改变 R2 判词。
4. **序侧不追责**：产物落在 `.tmp/` 是主控自身取证选择，非开发乙交付缺口。

---

## §6 证据固化（原件被忽略，哈希入库）

`git check-ignore -v` 实测命中 `.gitignore:138 .tmp/`，原件不入库。按「未提交的交付 = 未交付」纪律，固化 sha256 全值与关键行于本件：

| 原件 | 字节 | sha256 |
|---|---|---|
| `.tmp/WO-20261113-MC3-mc/r2/mc-all-writabletmp.log` | 19,721 | `77a59e2b93b36e80a9b59336486add81c6418d4627fa40f647d9402178626407` |
| `.tmp/WO-20261113-MC3-mc/r2/mc-all-writabletmp.json` | 1,317 | `a498788be1aefb82b16aef4582e19aa702b786b57c9735a2d1d57b86086516a2` |

本件 §2 已抄录全部决定性行（扫描行、汇总行、归因行、判红行、5 条失败原文），可脱离原件复算。

---

## §7 对 R3 的增量交付（不改 R3 单正文）

- **R3-1** 决定性判据「主树 `--all` 在可写 TMP 下不再出现这 5 条错误行」的**修前基线原文**已在 §2 钉死，开发乙可直接取用，无需为取基线再跑一次 33 分钟全量。
- **R3-2 / R3-3 / R3-4 / R3-5** 判据、证据要求、环境锚点要求**一律不变**，R3 单 `WO-20261113-MC3-主控-全库优化总单-R3-返修单-开发乙.md` 仍可立即开工。
- **不新增工单、不新增编号、不 RE-OPEN**；本件是证据登记，不是派单。

---

## §8 状态守恒（本件提交前实测）

| 项 | 实测 |
|---|---|
| HEAD | `63bad970`（提交前） |
| staged | `0` |
| worktrees | `16` |
| dirty | `43` |
| 43 件路径集合 sha | `97765d7b…` |
| 四常量 | 未变（`noise-baseline.json` / `pas_encoding_baseline.json` / `.gitignore` / `AGENTS.md`） |
| `merge-base --is-ancestor d92a0703 master` | `EXIT=1` |
| D7 `5ec7c117` | 在 |
| `git grep TKeyManagerInstallAuthority HEAD -- Core/DeepBase.KeyManager.pas` | `EXIT=1`（守卫仍只在工作树） |

⇒ **`SetInstance` 真安全洞未交付、程序整体未变好、`NO-GO` 维持**。阶段 4 四条仍缺（合入 master 授权及时刻 / 48 例既有非绿 / 真机·安装包·签名·隐私文案 / NO-GO 解除）**原样挂账**，本轮未上推、未申请发布、不合 master、不签产品 `ACCEPTED`。

---

## §9 出件方式

H15 原子提交：仅本件一件，显式 pathspec；提交前后各核 `git diff --cached --name-only`；post-commit 复验 `blob==worktree`、F3 可达性、守恒六项。
