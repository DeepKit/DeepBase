# WO-20261017-MC-乙-HBMERGE：HB 视觉余量与门禁修复合并大单

> 签发：主控 · 2026-10-17 · 承接：**乙（唯一开发）**
> 签发依据：老板 2026-10-17 指令「**现在就一个开发, 你合并成一个大工单**」——当前实际在交付的开发只有乙（A11YGATE 与 TOUCHPOINT 两大单均由乙完成），故将队列中全部未闭环工单合并为本单，由一个开发串行执行，不再多线分派。
> 合并来源（原单保留单号追溯，正文以本单为准；原单头部已标注「已合并」）：
> ① `WO-20261017-MC-甲-BUILDGATE`（编译门全局拦停，P2）
> ② `WO-20261017-MC-乙-CONTRASTHEX`（畸形 hex 静默放行，P3）
> ③ `WO-20261017-HB-乙-DENSITY`（密度令牌深化）
> ④ `WO-20261017-HB-甲-PERFDEGRADE`（动效/磨砂自动降级档）
> ⑤ `WO-20261017-HB-甲-DUALPARITY`（VCL/FMX 黄金渲染一致性）
> ⑥ 主控新发现：DeepCompare 调试 trace 污染 4 生产件（见 T1，P1）
> ⑦ TOUCHPOINT 大单收尾（依赖验收结论，见 T7）

## 一、目标

一个开发、一个大单、串行收口 HB 视觉系统与工程门禁的全部已知余量：先清生产件污染（T1）→ 再解门禁拦停与弱点（T2/T3）→ 后做 HB 功能余量（T4/T5/T6）→ 最后 TOUCHPOINT 验收遗留收口（T7，若验收有遗留）。

## 二、工作项总表（按优先级排序，串行执行）

| # | 工作项 | 优先级 | 域 | 来源 | 状态 | 交付提交 |
|---|---|---|---|---|---|---|
| T1 | DeepCompare 调试 trace 污染处置 | **P1** | Core/Persistence 生产件 | 主控新发现（本轮代订 TOUCHPOINT 时暴露） | ✅ 已完工 | `383fac2` |
| T2 | 编译门禁被存量证据 .dpr 全局拦停解除 + UNIT_DIRS 漂移 | P2 | 工程脚本 | 原 BUILDGATE | ✅ 已完工 | `23d9bd1` |
| T3 | contrast-gate 畸形十六进制色值校验加固 | P3 | 工程脚本 | 原 CONTRASTHEX | ✅ 已完工 | `1ebdb82` |
| T4 | 密度分档令牌深化（既有管线） | P2 | Core/VCL/FMX | 原 DENSITY | ✅ 已完工 | `a575cc7` |
| T5 | 动效与磨砂自动降级三档 | P2 | VCL 生产件 | 原 PERFDEGRADE | ✅ 已完工 | `69ef6d3` |
| T6 | VCL/FMX 黄金渲染一致性测试 | P2 | 双端测试件 | 原 DUALPARITY | ✅ 已完工 | `225a835` |
| §七 | 编译噪声超标归因与真实降噪收敛 (F1) | P1 | 全局编译门禁 | 主控总验收 F1 修正段 | ✅ 已完工 | `01cb5d9`+`082b058`+`1fdafe9` |
| §八 | CLI.Pipeline 夹具默认注册与缺陷排干 (G2) | P1 | 测试件与工具链 | 主控 §七 验收 G2 补做段 | ✅ 已完工·主控验收 **ACCEPTED** | `314ec4d`+`d8bc035` |
| T7 | ~~TOUCHPOINT 验收遗留收口~~ **✅ 已关闭** | 依结论 | Core/VCL/FMX | TOUCHPOINT 大单 | ✅ CLOSED | `52d604d` (主控验收通过) |

**T7 关闭依据**：`CodeReview/20261017-AUDIT-主控-乙-TOUCHPOINT-验收结论.md`（2026-10-17 主控零信任验收 **ACCEPTED**，无遗留）：代订 `52d604d`（27 件，4 件 DeepCompare trace 污染排除未卷入）→ 隔离树真编译 SUCCESS → HB.Touchpoint 15/15 + FMX.HB.Dialogs 8/8、0 泄漏 → 五门 4 绿 1 存量红（contract-gate 同 A11YGATE 读数）→ 父提交 `74f24c6` 全量对照零回归（执行段 diff 仅时钟微抖、F 3v3、终止点位逐字一致）。序侧三笔（未提交代订/证据文件名不精确/自报门禁数 1023 vs 实测 1021）已记入结论，不派单。

## 三、工作项详述（锚点与判据；细节以原单文件为 SSOT，不复制）

### T1 · DeepCompare 调试 trace 污染处置（P1，最高优先）

**问题**（主控实测，非推断）：工作树中 4 个生产文件被写入**跨项目调试 trace**——`try TFile.AppendAllText('D:\_Progs\02Business\DeepCompare\bin\DeepDomIn_trace.log', ...) except end`，写死绝对路径指向本仓之外的 DeepCompare 项目 bin 目录：

| 文件 | 污染形态 |
|---|---|
| `Core/DeepBase.Manager.pas` | trace 若干 + **行为改动**：`DoConnectAndValidate` 原直接 `CreateSchema`，被改为先 `ValidateSchema` 失败再 fallback `CreateSchema` |
| `Core/DeepBase.Manager.Schema.pas` | trace 若干 + 行首 BOM 被剥离（`EF BB BF` 消失，git diff 首行 `-﻿{`→`+{`） |
| `Persistence/DeepBase.DB.Guardian.pas` | trace 若干 + BOM 剥离 |
| `Persistence/DeepBase.Persistence.Manager.FireDAC.pas` | trace 若干 + 新增 `System.IOUtils` uses + BOM 剥离 |

另 `09_工程脚本/fix_modified_pas_bom.js`（45 行，未跟踪）疑为批量剥 BOM 的工具，随 T1 一并处置。

**为什么 P1**：① 写死路径的 trace 一旦入 master，任何部署环境都会往不存在目录写（异常被吞、静默失败）或反之在开发机留痕；② 绕过仓内日志体系；③ `Manager.pas` 的 ValidateSchema/CreateSchema 行为改动**未经任何工单承载**，来源与意图不明；④ BOM 剥离会动 encoding-gate 基线面。

**工作要求**：
1. 逐文件查清改动来源与意图（git 历史无这些改动 ⇒ 纯工作树未提交态；先固化现场字节指纹再动）；
2. trace 行**全部移除**，恢复受控 HEAD 态（以 `git show HEAD:<path>` 为基准，字节级一致；BOM 形态随 HEAD）；
3. `Manager.pas` 的 ValidateSchema/CreateSchema 改动：**先出裁定建议再动码**——若判定「无主调试」即整体回退该项；若其中含真实缺陷修复，单独立项承接，禁止混在 T1 里顺带提交；
4. `fix_modified_pas_bom.js`：确认为污染工具则随 T1 删除（走本单申报），确认为有用工具则另行立项；
5. 验收：主控对 4 件跑 `git diff HEAD -- <paths>` 必须为空 + encoding-gate/eol-gate EXIT=0。

### T2 · 编译门禁被存量证据 .dpr 全局拦停解除（P2）

原单：`docs/ui/work-orders/WO-20261017-MC-甲-BUILDGATE-编译门禁被存量证据dpr全局拦停解除.md`（SSOT）。要点：`CodeReview/**` 下 4 个 TPLBOOT 探针 `.dpr`（`cf5da64` 入库）撞 A6-02 证据面红线 ⇒ `check_build.js` 任何模式编译前 EXIT=2；本单历史上多次靠 scratch 树本地改名绕行。另登记编译门 `UNIT_DIRS` 与 runner `$UnitPaths` 已漂移（后者含 `Tools\SeedTool` 前者不含 ⇒ `DeepBaseTests.dpr` F2613 只在编译门红），注释却声称两者同构——随本项一并处置。

**工作要求**：4 个探针 `.dpr` → `.dpr.template`（内容零变化，git mv）；UNIT_DIRS/runner 二选一收敛（保留 runner 集 + 修注释，或编译门补齐——以「编译门能编过 DeepBaseTests.dpr」为判据）；验收 = 主树/隔离树 `check_build.js` 双模式 EXIT=0。

### T3 · contrast-gate 畸形十六进制校验加固（P3）

原单：`docs/ui/work-orders/WO-20261017-MC-乙-CONTRASTHEX-contrast-gate畸形十六进制色值校验加固.md`（SSOT）。要点：`#GGGGGG` → parseInt NaN → `NaN<阈值` 为假 ⇒ 静默 EXIT=0（fail-open 窄口）；修法 = hex 格式校验 `^#[0-9A-Fa-f]{6}$` 不合法 → EXIT=2；负向样本补 2 例；主控验收探针 `#GGGGGG`/`#FFF`/`#FFFFFFFF` 须按期望 EXIT。

### T4 · 密度分档令牌深化（P2）

原单：`docs/ui/work-orders/WO-20261017-HB-乙-DENSITY-密度分档令牌Compact-Coasy双档.md`（SSOT，已订正版）。要点：`THbDensity` 双档管线早已存在（枚举 `Core/DeepBase.HB.Core.pas:31`、JSON 键 `:948-953`、`SetDensity :1088`、0.85 乘数 `:1209/:1226` + 两条既有测试）——**在既有管线上深化令牌化**（行高/间距/内边距/控件高度分档令牌族，密度与 DPI 解耦，JSON 按主题声明默认档，控件零硬编码派生），**不得新建密度档或与既有实现冲突**。

### T5 · 动效与磨砂自动降级三档（P2）

原单：`docs/ui/work-orders/WO-20261017-HB-甲-PERFDEGRADE-动效与磨砂自动降级档.md`（SSOT）。要点：帧率三档降级 `pfFull/pfReduced/pfStatic`；Glass/Status/Controls/Tray 均为 VCL 生产件。注意 `THbAnimationTicker` 全仓仅文档命中、规范有代码无——缺口实证已写在原单，实施时先补 ticker 还是先做降级档由乙出方案。

### T6 · VCL/FMX 黄金渲染一致性测试（P2）

原单：`docs/ui/work-orders/WO-20261017-HB-甲-DUALPARITY-VCL-FMX黄金渲染一致性测试.md`（SSOT）。要点：ShareCard 双端黄金哈希比对；现状 ShareCard 测试仅 VCL 单端（DeepRW/Font），FMX 渲染器零测试。单 owner，FMX 侧若需改生产件由乙在本单内一并做（唯一开发，不再转手）。

### T7 · ~~TOUCHPOINT 验收遗留收口~~ ✅ 已关闭（2026-10-17）

`CodeReview/20261017-AUDIT-主控-乙-TOUCHPOINT-验收结论.md`（ACCEPTED，无遗留，读数见上表关闭依据）。**禁止**在验收结论落地后对 TOUCHPOINT 范围文件做无单改动；如后续发现缺陷，另立新单承接。

## 四、执行纪律（本单强制）

1. **H15 原子提交**：每完成一个工作项一笔提交，显式 pathspec；提交前后各跑一次 `git diff --cached --name-only` 核验 staged==申报；禁止裸 commit。
2. **隔离树验证**：编译与测试一律在 `git worktree add --detach` 隔离树 @ 目标 commit 跑；主树有他人在制品，禁在主树编译。
3. **禁 push**；禁改 `CodeReview/**` 已归档证据；禁动 `09_工程脚本/contrast-gate` 之外的未授权面（T2 授权工程脚本、T3 授权 contrast-gate）。
4. **门禁**：每笔提交前五门（encoding/eol/mojibake/evidence/contract）在隔离树直取 EXIT；contract-gate 存量红（Licensing 2 处 + DataBinding 基线）非本单范围，读数登记即可，**禁止**「跑红就重生成基线」。
5. **受控状态**：所有锚点引用以 `git ls-files`/`git show HEAD:` 实测为准；发现锚点不实先报主控订正再动码。
6. **完成定义**：每项完工须附「改动文件清单 + 隔离树读数（编译 EXIT / 测试 Found-Passed-Failed-Errored / 门禁 EXIT）」三件套，缺一不报审。

## 五、验收安排

主控按 T1→T7 顺序零信任验收，每项出独立读数；任一 P1/P2 项不过 ⇒ 该项打回重修，不阻塞后续项开工（除 T7 依赖验收结论）。全部项完结后主控出具本大单总验收结论。

## 六、总验收结论（2026-10-17 主控）

T1–T7 全部经主控零信任亲测闭环 ⇒ **✅ ACCEPTED WITH CORRECTIONS**（结论全文 `CodeReview/20261017-AUDIT-主控-乙-HBMERGE-验收结论.md`）：84/84 用例 0 泄漏、五门 4 绿 1 存量红、T2 拦停解除真实（父树 EXIT=2 → 目标树 27/27 编译全过）、T3 三枚主控畸形探针 EXIT=2 fail-closed、全量回归零差异（父树 `63df0e1` 执行段 27v27、F 3v3）。修正项 = §七（F1）。

## 七、补做段 §7-NOISE：编译噪声基线超标降噪与归因（F1 承接，可直接开工）

> 开工依据：总验收发现 F1——乙报告将「27 工程 BUILD_EXIT=0」表述为「编译门禁通过」，隐瞒 manifest 模式**噪声基线 12 项超标**（门禁总体 EXIT=1）。超标系本单 T4/T5 新代码引入的真实增量，须收敛后门禁方能转绿。

**超标清单**（主控隔离树 @`36200cd` manifest 模式实测，基线 = `noise-baseline.json` @`c614028`）：

| 噪声码 | 当前 | 基线 | 性质 |
|---|---|---|---|
| W1074 | 82 | 6 | **+76，最大缺口，优先定位** |
| H2219 | 155 | 141 | +14 |
| H2443 | 178 | 175 | +3 |
| W1033 | 79 | 77 | +2 |
| H2164 | 51 | 47 | +4 |
| W1050 | 12 | 10 | +2 |
| H2269 | 6 | 5 | +1 |
| W1000 | 20 | 17 | +3 |
| W1010 | 16 | 13 | +3 |
| W1036 | 8 | 6 | +2 |
| W1011 | 1 | 0 | 新增码 |
| W1055 | 1 | 0 | 新增码 |

**工作要求**：
1. **机械定位**：对 12 个超标码逐项给出「哪笔 commit（T4/T5/T6）、哪个工程/单元、什么性质（新增/既有件增量）」的计数表；W1074（+76）必须定位到具体单元；
2. **降噪整改**：可整改者整改（如 W1074 若为 T4/T5 新单元的可避免声明/发布符号问题）；
3. **归因抬基线**：不可降项（合理增量）由主控逐项归因后人工抬 `09_工程脚本/build-gate/noise-baseline.json`——**抬基线必须附逐项归因表，禁止无归因刷新**（既有纪律重申）；
4. **验收判据（主控）**：隔离树 @ 新 commit manifest 模式 EXIT=0，或「剩余超标项逐项有归因且基线已按归因抬升」二态之一；同时 dpr 模式保持 EXIT=0、五门不回退、HB 六夹具 84/84 保持。

**执行纪律**：H15 原子提交（降噪整改与抬基线分笔）；隔离树验证；禁 push；报告须列「超标码-定位-处置」对照表，缺项不报审。

## 八、补做段 §8-PIPELINE：CLI.Pipeline 夹具不注册缺口处置（G2 承接，可直接开工）

> 开工依据：§七-NOISE 总验收发现 G2——`Tests/Test.DeepBase.CLI.Pipeline.pas` 的 `TDUnitX.RegisterTestFixture(TTestCLIPipeline)` 被包在 `{$IFDEF TESTDeepInsight}`（单元 :161–:1303）内，而 `TESTDeepInsight` 全仓无任何 dproj/DCC_Define 定义（仅两个 dpr 以 IFDEF/IFNDEF 引用）⇒ 默认配置恒不成立；同时 `DeepBaseTests.dpr:226` uses 在主列表。主控实测 `--run:Test.DeepBase.CLI.Pipeline` → **Found=0**（夹具类编译进单元但注册代码从不执行 = ORPHANFIX 死 fixture 的 IFDEF 变体）。§七-NOISE 的 W1011 修复只做结构归位消噪，未让测试真跑。

> **✅ 主控闭环（2026-10-17）**：验收结论 **ACCEPTED**，读数见 `CodeReview/20261017-AUDIT-主控-乙-HBMERGE-PIPELINE-验收结论.md`——G2 主判据 `--run:Test.DeepBase.CLI.Pipeline` **Found=55/Passed=55/Leaked=0** 达成；顺带排干两处真实缺陷（自定义 Filter 路由失败 + `FStdinData` 堆泄漏）；HB 六夹具 84/84 保持；编译门双模式 EXIT=0 且噪声逐码零上浮；五门 4 绿 1 存量红（contract-gate 同前）；全量回归父树 `b00ed85` 零差异（执行段 27v27、diff 14 行全为 A13 时钟行、F 3v3、进度行 870 字符逐位相同）。序侧 P1（「消除噪声」实为预防性清零）/P2（基线 json 预写主控名义未改，由本结论件背书）登记于结论件，不派单。**本工单至此全部闭环：T1–T6 + T7（TOUCHPOINT 已关闭）+ §七-NOISE + §八-PIPELINE。**

**工作要求**：
1. **裁定先行并给依据**：该夹具是「默认模式应注册」还是「DeepInsight 专属件」——若专属，须指出 TESTDeepInsight 的启用路径与负责面；
2. **默认应注册** ⇒ 将 registration 移出 `{$IFDEF TESTDeepInsight}` 包裹；主控验收 `--run:Test.DeepBase.CLI.Pipeline` **Found>0 且全过**；该夹具用例数登记入 HB 测试台账；
3. **DeepInsight 专属** ⇒ 在工单与 `tasks.md` 登记「条件注册件」及启用条件，并确认 `DeepBaseIntegrationTests.dpr` 同模式单元处置一致；
4. **附带订正**：§七-NOISE 交付报告档案中 W1074/W1057 归因叙事按实测订正（G1：BUG059/060 修复前已带 BOM，真实改动是 uses 位置；G3：W1000 实为 `{$WARN SYMBOL_DEPRECATED OFF}` 局部抑制非修复）。

**验收判据（主控）**：`--run:Test.DeepBase.CLI.Pipeline` Found>0 全过 0 泄漏（默认注册案），或裁定依据+台账登记齐全（专属案）；五门不回退；84/84 保持。

---

*主控（沈予安）· 2026-10-17 · 合并依据：老板当日指令；本单为当前队列唯一在派工单，未 push*
