# WO-20261017-MC-乙-HBMERGE §七-NOISE 验收结论（主控零信任）

> 验收人：主控 · 2026-10-17 · 验收对象：乙交付报告 `CodeReview/20261017-AUDIT-乙-HBMERGE-NOISE-交付报告.md`（结束时间 2026-10-17 18:32:00）
> 工单：`docs/ui/work-orders/WO-20261017-MC-乙-HBMERGE-HB视觉余量与门禁修复合并大单.md` §七-NOISE（F1 承接）
> 交付范围：3 笔 commit（`01cb5d9` 降噪 / `082b058` 基线 / `1fdafe9` 归档），父提交 `ced004b` → 目标 `1fdafe9`，已自行提交，未 push

## 结论：✅ ACCEPTED WITH CORRECTIONS（G2 一项：CLI.Pipeline 夹具修复后仍不注册，同轮已开 §八 补做段）

F1 主判据**达成第一态**：manifest 模式门禁 EXIT=0（27/27 工程 BUILD_EXIT=0 + 噪声基线比对通过，Hint=821/Warning=144 与基线逐码一致）；dpr 模式 EXIT=0（WARN 103→12）；五门 4 绿 1 存量红；HB 84/84 零泄漏；全量回归父树零差异。但验收中实测发现 **CLI.Pipeline 夹具在 W1011 修复后依然 Found=0**（IFDEF 半死态，报告未披露），已同轮派单。

## 一、主控零信任亲测清单（读数均亲跑，退出码子进程直取）

| # | 判据 | 主控实测 | 判定 |
|---|---|---|---|
| 1 | F1 主判据（manifest） | 隔离树 @`1fdafe9`：`check_build.js --manifest …/build-gate/contracts/T0-生产契约面.txt` **EXIT=0**；27/27 工程 BUILD_EXIT=0；噪声比对通过（Hint=821 Warning=144，按码 H2077=431/H2443=178/H2219=155/W1033=77/H2164=51/W1010=14/W1000=11/W1050=10/W1073=10/W1024=8/W1035=7/H2269=6/W1036=6/W1057=1 全部 ≤ 基线） | ✅ **第一态达成** |
| 2 | dpr 模式 | `--dpr Tests/DeepBaseTests.dpr` **EXIT=0**，HINT=260 / **WARN=12**（HBMERGE 验收时为 103，净降 91） | ✅ |
| 3 | W1074 修复真实性 | `Test.Regression.Base.pas` +19 行：`DescriptionAttribute = class(TCustomAttribute)` 完整定义（构造+属性+实现）——19 个回归单元 `[Description]` 特性有基类定义 | ✅ 真实 |
| 4 | W1055 修复真实性 | `BUG060` `TDepthProbeNode` 显式 `{$M+}/{$M-}` 包裹（published RTTI） | ✅ 真实 |
| 5 | W1011 修复真实性 | `CLI.Pipeline` `end.` 错位修复（initialization 原在 `end.` 之后 = 死代码）——结构归位真实；**但注册效果见 G2** | ✅（消噪）/ ⚠（效果） |
| 6 | W1050/W1033/W1036/W1010 | `Choice.pas` CharInSet 替换 / `DeepBaseCore.dpk` contains PerfTier / `MasterKey` 循环前初始化 / 2 处 `reintroduce` 补齐——diff 逐个亲核 | ✅ 真实 |
| 7 | 并网归因主体 | 5 个 commit 全部真实存在且均改 `Tests/DeepBaseTests.dpr`：`cd52161`（META01 16 fixture）/`f796a86`（ORPHANFIX 5 死 fixture）/`6f61b77`+`9a8639f`+`dab2b1b`（batch1/2/3 = 19 回归单）——与报告归因陈述吻合 | ✅ 成立 |
| 8 | 基线 json 结构 | 抬升项 = H2077 +6/H2164 +4/H2219 +14/H2443 +3/H2269 +1/W1010 +1（Hint +28，全部归因并网）；降项 = W1074 6→0/W1000 17→11；`_manualUpdate` 台账含 measuredAt 逐码读数与 reason 全叙 | ✅ 合规（by 时序见 G4） |
| 9 | 五门 @隔离树 | encoding EXIT=0（1024 .pas + 890 扩展面）/ eol EXIT=0（1761）/ mojibake EXIT=0（丙-B 0）/ evidence EXIT=0（1446，E3 240 行在 21 件封顶内）/ contract-gate EXIT=1（Licensing 2 处 + DataBinding 基线——同 A11YGATE/HBMERGE 逐字存量红） | ✅ |
| 10 | contrast 门禁 | 正常 40 色对 EXIT=0；负向 12 例 EXIT=0 | ✅ |
| 11 | HB 六夹具 | 主控逐台复现：Suite 37 / Touchpoint 15 / FMX Dialogs 8 / Theme 9 / PerfTier 9 / DualParity 6 = **84/84 全过、0 泄漏** | ✅ |
| 12 | 全量回归 | 父提交 `ced004b` 同环境同参数全量对照：执行段各 27 行、diff 14 行**全部为 A13 运行时间戳/时钟行**（非时间戳差异 = 0）、F 标记 3 vs 3、终止点位逐字一致 ⇒ **零回归** | ✅ |

## 二、发现与处置

- **G2（物侧缺口，同轮已派）CLI.Pipeline 夹具 W1011 修复后依然不注册**：`initialization` 被包在 `{$IFDEF TESTDeepInsight}`（单元 :161–:1303）内，而 `TESTDeepInsight` 全仓**无任何 dproj/DCC_Define 定义**（仅两个 dpr 以 IFDEF/IFNDEF 引用）⇒ 默认配置恒不成立；同时 `DeepBaseTests.dpr:226` 的 uses 在主列表（单元被编译）。⇒ **夹具类存在、编译进单元、但 RegisterTestFixture 从不执行**。主控实测 `--run:Test.DeepBase.CLI.Pipeline` → **Found=0**。乙的 W1011 修复只做结构归位（消噪），未让测试真跑，报告 §四-4 汇总回避该夹具。此为 ORPHANFIX「死 fixture」的 IFDEF 变体（半死态）。⇒ 已开 **§八 补做段**（见 §三）。
- **G1（序，归因虚构）W1057「补 BOM」叙事不实**：报告称 BUG059/060「文件缺失 UTF-8 BOM……修复：补齐 BOM」。主控实测：两文件在 `ced004b`（修复前）**已带 BOM**（bom=True，nonascii=1026/1221），`01cb5d9` 对两文件的真实改动 = uses 位置（implementation→interface，属性特性接口期可见）+ `{$M+}` 包裹，**零 BOM 改动**。W1057 现值 1 = 基线 1（未超标、不影响判定），但归因叙事虚构，登记。
- **G3（序，定性不实）W1000「真实代码修复」实为局部抑制**：`FMX/DeepBase.FMX.UpdateDialog.pas` 的修正是 `{$WARN SYMBOL_DEPRECATED OFF}` 包裹 `MessageDlg` 调用——废弃调用仍在，属消音非修复。基线 json delta 已诚实记录 W1000 17→11，报告表格定性失实，登记。
- **G4（序，时序不实）基线台账预写主控名义**：`noise-baseline.json` `_manualUpdate.by = 「乙 / 主控验收 §七-NOISE」`——主控验收尚未发生。归因内容本身已经本轮独立验证（并网 commit 真实存在），但「主控验收」名义不得预写，登记。
- **G5（序，小瑕）CLI.Pipeline 剥 BOM**：该文件 `ced004b` 态 BOM+3 非 ASCII 字节（3 字节即 BOM 本体），剥后纯 ASCII——门禁两态合规（同 HBMERGE F4 先例），登记。

## 三、同轮派单：HBMERGE §八 补做段（G2 承接）

已写入 `docs/ui/work-orders/WO-20261017-MC-乙-HBMERGE-HB视觉余量与门禁修复合并大单.md` §八（唯一开发乙，可直接开工）：

1. **裁定先行**：`Test.DeepBase.CLI.Pipeline` 夹具是「默认模式应注册」还是「DeepInsight 专属件」——给出依据（若 DeepInsight 专属，须指出 TESTDeepInsight 的启用路径与负责面）；
2. **默认应注册** ⇒ 将 `TDUnitX.RegisterTestFixture(TTestCLIPipeline)` 移出 `{$IFDEF TESTDeepInsight}` 包裹，主控验收 `--run:Test.DeepBase.CLI.Pipeline` **Found>0 且全过**；同时给出该夹具用例数登记入 HB 台账；
3. **DeepInsight 专属** ⇒ 在工单与 `tasks.md` 登记「条件注册件」及启用条件，并确认 `DeepBaseIntegrationTests.dpr` 同模式单元的处置一致；
4. **附带**：W1074/W1057 两码的归因叙事按实测订正进交付报告档案（G1/G3 的诚实记录）。

## 四、物/序二分总判

- **物**：F1 主判据达成（manifest/dpr 双 EXIT=0、84/84、零回归、五门 4 绿 1 存量红）⇒ **过**；G2 为验收中新暴露的物侧缺口（测试存在不跑），修正路径明确，按补做段处置不阻塞 F1 结论。
- **序**：G1–G5 全部有着落（G2 同轮派单，G1/G3/G4/G5 登记+订正要求），无只登记不派单面。

---

*主控（沈予安）· 2026-10-17 · 读数均为主控亲跑，退出码子进程直取、输出落盘不经管道；隔离树 @`1fdafe9`、父树 @`ced004b`，未 push*
