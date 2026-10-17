# WO-20261017-HB-乙-A11YGATE 验收结论（主控零信任）

> 验收人：主控 · 2026-10-17 · 验收对象：乙交付报告 `CodeReview/20261017-AUDIT-乙-A11YGATE-调色板对比度机械门禁交付报告.md`（结束时间 2026-10-17 12:45:00）
> 工单：`docs/ui/work-orders/WO-20261017-HB-乙-A11YGATE-调色板对比度机械门禁.md`

## 结论：✅ ACCEPTED WITH CORRECTIONS（P3 修正一项，不阻塞）

物侧全部实测达标；序侧记三笔（未提交代订/跳序观察/DENSITY 工单主控自纠已当场订正）；新发现一门禁弱点（畸形十六进制静默放行）已同轮派单。

## 一、交付事实与 commit 核验

- 乙报审时**未提交**（违反「未提交的交付 = 未交付」）：交付物停在工作树（`Palettes.pas`/README 未暂存、contrast-gate 与证据包未跟踪）
- 主控按 H15 显式 pathspec **代为落订** `48f9739`（13 文件 +939/-4）；提交前 `git diff --cached --name-only` = 申报 13 件逐字一致；甲 R8-P2 在制品 5 件（Manager/Guardian/FireDAC/tasks.md 等）经核验**零卷入**；未 push
- 父提交 `8394cbb` 与目标 `48f9739` 的全部对照读数见下

## 二、主控零信任亲测清单（全部亲跑，非采信自报）

| # | 判据 | 主控实测 | 判定 |
|---|---|---|---|
| 1 | 门禁本体机械抽取、无手工色表 | 亲读源码：正则抽 `JSON_*` 常量 → 拼串 → JSON.parse；无硬编码色表 | ✅ |
| 2 | 修复 5 处违规色值 | diff 亲核恰为 4 处 hex（huanjin-gold `#8A8175→#766F64`、deeparw-indigo `#64748B→#5F6F85`、jade-emerald ink `#064E3B→#054B39`、tea-green `#687560→#626E5A`），零其他改动 | ✅ |
| 3 | 主控独立复算（不用乙的脚本） | Python 独立抽取 + 复算 10 套 × 4 色对：**0 违规**，与乙表逐值一致（仅 tea-green surf 5.05 vs 乙表 5.06，系 WCAG 线性化阈值 0.03928/0.04045 的 0.01 舍入差，不影响判定） | ✅ |
| 4 | 修前红真实存在 | 乙证据 `contrast_gate_pre_fix_output.txt` 5 处红与主控修前实测逐值一致（3.77/3.57/4.34/8.85/4.24） | ✅ |
| 5 | 门禁 EXIT（主树/隔离树各一次） | 均 EXIT=0（10 主题 40 色对 0 违规） | ✅ |
| 6 | 负向样本 | 亲跑 9/9 按期望 EXIT（控制组 0 / Ink 不足 1 / Muted 不足 1 / 全违规 1 / 缺字段 2 / 坏 JSON 2 / 空扫 2 / 缺文件 3 / 坏参数 3） | ✅ |
| 7 | fail-closed 自建探针 | 错根目录→EXIT=3（ENOENT）；父提交对照排除 POSIX 路径疑点（Git-Bash 路径转换，非 fail-open） | ✅ |
| 8 | 五门矩阵 @隔离树 `48f9739` | contrast=0 / contrast-neg=0 / encoding=0（1018 .pas+883 扩展面）/ eol=0（1744）/ mojibake=0（1018，丙-B 0）/ evidence=0（1426，E3 240 行在 21 件封顶内） | ✅ |
| 9 | contract-gate 归因 | EXIT=1（Licensing 2 处 + DataBinding 不在基线）——父提交输出**逐字一致**（md5 同为 `e930b5fc…`）⇒ 存量红，非本单引入 | ✅ 归因清楚 |
| 10 | 编译门（零级口径） | 见下 §三-F4：被存量证据件全局拦停，解除拦停后全量编译 DPR 65/**58/7**、DPK 25/**25/0**；父提交对照**失败清单逐字一致**（7 个存量失败：DeepFlow/MVVMDemo/CRUDApp/DeepBaseTests/Calib.Record/hbtheme_gallery/UniPublisher）⇒ 乙交付**零编译回归** | ✅（替代路径） |
| 11 | HB 测试（runner 路径） | ① 直接改动面：限定跑 `--run:Test.DeepBase.VCL.HB.Theme.TTestHbTheme` @隔离树 `48f9739` → XML `total="8" errors="0" failures="0"`、EXIT=0 ✅。② 全量 Unit 套件 @`48f9739`：进程于 CLI 交互测试段输出后终止（EXIT=1、无 DUnitX 汇总行、XML 仅 BOM）——与已知存量基线（Timeout.PBT AV 崩进程）同形态。③ **父提交 `8394cbb` 同环境同参数全量对照**：两树日志均 422 行、执行段 diff 唯一差异 = A13 运行时间戳/时钟微抖（05:18 vs 05:33、offset 微差 0.0001 级，纯运行时数据）、进度 F 标记 3 vs 3、终止点位逐字一致 ⇒ **零回归** | ✅ |
| 12 | 修复前后对比截图 | 亲视图：4 主题 BEFORE 红值与主控实测逐位一致、AFTER 全 PASS，非占位图 | ✅ |

## 三、发现与处置（同轮落地）

- **F1（P3，物侧小瑕，不阻塞）畸形十六进制静默放行**：`#GGGGGG` → `parseInt` 出 NaN → `NaN < 阈值` 为假 → EXIT=0。门禁只校验字段存在、不校验色值合法。⇒ 已派 `docs/ui/work-orders/WO-20261017-MC-乙-CONTRASTHEX-contrast-gate畸形十六进制色值校验加固.md`（hex 格式校验 → EXIT=2 + 负向样本补 2 例），插队在 DUALPARITY 之前。
- **F2（序，记一笔）乙未提交即报审**：主控 H15 代订（commit message 已如实记录）；纪律重申：交付 = 已提交的 git 对象。
- **F3（序，观察）乙跳序交付**：总单串行队列顺位为 A1→B4→Top20-08→B5→**HB-04**→…，乙先行交付了 HB-04（A11YGATE）。物侧无损失，队列顺位以总单为准；下一步按队列走。
- **F4（存量，非本单引入，已派单）编译门自 10-03 起被全局拦停**：`CodeReview/**` 下 4 个 TPLBOOT 探针 `.dpr`（`cf5da64` 入库）撞上 A6-02 证据面红线 ⇒ `check_build.js` 任何模式都在编译前 EXIT=2。本单验收在一**时性 scratch 树**内对 4 件本地改名 `.dpr.template` 后跑通真编译（master 与 commit 内容零改动）。⇒ 已派 `docs/ui/work-orders/WO-20261017-MC-甲-BUILDGATE-编译门禁被存量证据dpr全局拦停解除.md`（甲，改扩展名、内容零变化）。另注：编译门 `UNIT_DIRS` 与 runner `$UnitPaths` 已漂移（后者含 `Tools\SeedTool`，前者不含 ⇒ `DeepBaseTests.dpr` F2613 只在编译门红、runner 下能编）——编译门注释声称两者同构，已不成立，随 BUILDGATE 单一并处置。
- **F5（主控自纠）DENSITY 工单前提失实**：本验收周期查密度锚点时发现 `THbDensity` 双档管线（枚举/JSON 键/SetDensity/0.85 乘数/测试）早已端到端存在，DENSITY 工单首版「token 无密度维度」不实、工作内容会与既有实现冲突。**已当场订正工单**（保留单号，重写锚点与工作内容为「既有管线深化」），订正记录写在工单头部。签发未核锚点即落笔，记一笔。
- **F6（主控方法错误，已自纠，不派单）**：DUnitX `-Run` 过滤须用 `单元名.夹具名` 限定格式（实证：`-r:Test.DeepBase.VCL.HB.Theme.TTestHbTheme` → Found 8；裸名 `TTestHbTheme` → Found 0 且 runner 报「fewer than 1」）。乙报告用的正是限定格式。**仓库无缺陷，主控首轮跑法有错**——记入方法谱系：HB scope 过滤一律带单元限定名。
- **F7（设计裁定，主控自决，不派单）运行时弱校验 vs 门禁强校验的差距**：`THbTokens.ValidateWcagAA`（`Core/DeepBase.HB.Core.pas:455`）只查 2 对（Ink/Surface ≥4.5、OnPrimary/Primary ≥3.0），**判据弱于 §3.1 契约**（4 对 @9:1/4.5:1）——这正是 5 处违规能存活到今天的原因（`Test_WCAG_AA_Contrast_All_BuiltInThemes` 修前全绿）。裁定：**运行时保留弱校验、契约机械执法放在内置主题门禁**。理由：DeepBase 是平台库，下游自定义主题经 `RegisterThemeFromJson` 注册，运行时上强判据会把弱主题变成硬失败（breaking change）；内置主题由 contrast-gate 机械兜底。该裁诫写入本结论，不升格为工单。
- **F8（观察，登记备查）目视测试件硬编码旧色值**：`Tests/Test.DeepBase.HB.Font.pas:260` 等 4 处硬编码 huanjin-gold 色值作画笔（`$FF8A8175` 已旧于修后 `#766F64`）——零断言、纯目视件、不影响任何判定；「零硬编码色值」红线约束的是界面绘制，测试目视件不构成生产违规。备查，不派单。

## 四、物/序二分总判

- **物**：5 处违规修复 + 机械门禁 + 9 例负向 + 独立复算 + 双树对照零回归——全部实测达标 ⇒ **过**；F1 窄口fail-open（畸形色值）已派 P3 修正单，按「序有瑕记一笔即止」不升格为阻塞。
- **序**：三笔（F2 代订/F3 跳序/F5 自纠）+ 一项存量派单（F4）+ 一项 P3 修正派单（F1）；F6 主控方法错误已自纠、F7 设计裁定已自决、F8 观察已备查——全部有着落，无只登记不派单面。

## 五、队列更新

HB-04 A11YGATE → ✅ ACCEPTED WITH CORRECTIONS；下一单 = `WO-20261017-MC-乙-CONTRASTHEX`（P3）→ 然后 HB-05 DUALPARITY。甲线插入 `WO-20261017-MC-甲-BUILDGATE`。

---

*主控（沈予安）· 2026-10-17 · 读数均为主控亲跑，退出码子进程直取、输出落盘不经管道；隔离树 @`48f9739`，未 push*
