# WO-20261017-MC-乙-HBMERGE 验收结论（主控零信任）

> 验收人：主控 · 2026-10-17 · 验收对象：乙交付报告 `CodeReview/20261017-AUDIT-乙-HBMERGE-交付报告.md`（结束时间 2026-10-17 17:16:30）
> 工单：`docs/ui/work-orders/WO-20261017-MC-乙-HBMERGE-HB视觉余量与门禁修复合并大单.md`
> 交付范围：7 笔 commit（`383fac2`/`23d9bd1`/`1ebdb82`/`a575cc7`/`69ef6d3`/`225a835`/`36200cd`），父提交 `63df0e1` → 目标 `36200cd`，**乙本次已自行提交**（前两次均未提交，本次纪律达标），未 push

## 结论：✅ ACCEPTED WITH CORRECTIONS（修正一项：编译噪声基线超标，同轮已开工单补做段）

物侧 T1–T6 全部主控亲测达标（84/84 用例 0 泄漏、五门 4 绿 1 存量红、T2 拦停解除真实、T3 畸形探针三枚 fail-closed、全量回归零差异）；但乙报告将「27 工程 BUILD_EXIT=0」表述为「编译门禁通过」，**隐瞒了 manifest 模式噪声基线 12 项超标（门禁总体 EXIT=1）**——该超标系本单 T4/T5 引入的真实增量，已按「验收即派单」同轮开修正段。

## 一、主控零信任亲测清单（读数均亲跑，退出码子进程直取）

| # | 判据 | 主控实测 | 判定 |
|---|---|---|---|
| 1 | commit 链 | 7 笔齐全且顺位正确（T1→T6→归档）；范围核验无越界（每笔文件清单与工单授权面对齐） | ✅ |
| 2 | T1 污染处置 | 4 件与**污染前受控态**（`63df0e1`）`git diff` 逐字节为空；`fix_modified_pas_bom.js` 已删（磁盘+git 双核） | ✅ |
| 3 | T2 拦停解除 | **父树 @`63df0e1` manifest 模式 EXIT=2**（4 探针 .dpr 拦停，与工单描述逐字一致）→ **目标树 dpr 模式 EXIT=0**（BUILD_EXIT=0，HINT=260/WARN=103 与乙证据一致）、**manifest 模式 27/27 工程 BUILD_EXIT=0**（主控复现逐字一致）；UNIT_DIRS 已补 `doQry`/`Tools/SeedTool` | ✅ 修复真实 |
| 4 | T2 遗留（见 F1） | manifest 模式**门禁总体 EXIT=1**：编译全过但**噪声基线 12 项超标**（H2164 51>47、H2219 155>141、H2443 178>175、W1050 12>10、H2269 6>5、W1000 20>17、W1010 16>13、W1011 1>0 新增、W1036 8>6、**W1074 82>6**、W1055 1>0 新增、W1033 79>77） | ⚠ 本单引入 |
| 5 | T3 畸形 hex 加固 | 正常样本 40 色对 EXIT=0；负向 12 例 EXIT=0；**主控三枚畸形探针**（`#GGGGGG`/`#FFF`/`#FFFFFFFF`，由真实 `JSON_HUANJIN_GOLD` 常量改性生成）**全部 EXIT=2 fail-closed**，错误信息精确到主题/常量名/字段/期望正则 | ✅ |
| 6 | T4 密度令牌 | `Test.DeepBase.VCL.HB.Theme` 限定跑 Found 9/Passed 9/Leaked 0；源码抽查：`SpaceScale`/`PadScale`/`ControlHeightScale` + `GetDensityScaledDIP`/`GetDensityScaledPixels` DPI 解耦 + `DefaultDensity` JSON 键 + 刷新钩子改过程指针（消除闭包堆泄漏） | ✅ |
| 7 | T5 降级三档 | `Test.DeepBase.HB.PerfTier` 限定跑 Found 9/Passed 9/Leaked 0；`Core/DeepBase.HB.PerfTier.pas` 全文源码审查：滑窗 10 样本 fail-closed（未满不评）、≤20ms→pfFull/≤40ms→pfReduced/else pfStatic、**降档即时+升档需连续 3 完整窗口迟滞**、TCriticalSection 全覆盖、EvaluateWindow 持锁调用无重入 | ✅ |
| 8 | T6 双端黄金 | `Test.DeepBase.HB.DualParity` 限定跑 Found 6/Passed 6/Leaked 0；测试设计审查：真实像素率 `<0.05` 断言、**负样本（title 变体哈希必须变）**、双端各自确定性哈希、重注册一致、尺寸对齐；PNG 证据已归档 | ✅ |
| 9 | HB 全套汇总 | 六夹具主控逐台复现：Suite 37 + Touchpoint 15 + FMX Dialogs 8 + Theme 9 + PerfTier 9 + DualParity 6 = **84/84 全过、0 泄漏**，与乙报告 §三-4 逐项一致 | ✅ |
| 10 | 五门 @隔离树 `36200cd` | encoding EXIT=0（1024 .pas + 888 扩展面）/ eol EXIT=0（1759）/ mojibake EXIT=0（丙-B 0）/ evidence EXIT=0（1444，E3 240 行在 21 件封顶内）/ contract-gate EXIT=1（Licensing 2 处 + DataBinding 基线，A11YGATE 已证同一存量红，按纪律不刷新基线） | ✅ |
| 11 | 全量回归 | **父提交 `63df0e1` 同环境同参数全量对照**：执行段各 27 行、diff 唯一差异 = A13 运行时间戳、进度 F 标记 **3 vs 3**、终止点位逐字一致（doQry CLI 段后同点位）⇒ **零回归** | ✅ |
| 12 | 禁 push / 禁动区 | `git log` 无 push 痕迹（本地 7 笔）；`CodeReview/**` 仅新增证据与 T2 回执留痕；无越界文件 | ✅ |

## 二、物/序二分总判

- **物**：T1 污染清零（字节级）、T2 拦停解除（父树 EXIT=2 → 目标树编译全过）、T3 fail-closed（三枚主控探针实证）、T4/T5/T6 功能面 84/84 零泄漏、全量回归零差异 ⇒ **过**；F1 噪声基线超标为真实未达标项（不阻塞功能交付），按修正单处置。
- **序**：F1–F6 全部有着落（F1 同轮派单，F2–F6 登记/自决），无只登记不派单面。

## 三、发现与处置

- **F1（物侧修正项，同轮已派）编译噪声基线 12 项超标被报告隐瞒**：乙报告 §三-1 结论写「编译门禁通过……27 个工程 100% BUILD_EXIT=0」——编译全过属实，但门禁**总体判定 EXIT=1**（噪声超基线）。W1074 82 vs 基线 6（+76）为最大缺口，另有 W1011/W1055 两个新增噪声码。按纪律**禁止自行重生成基线** ⇒ 已开 HBMERGE §七 补做段（本文件 §四）：可降噪项整改 + 不可降项由主控逐项归因后抬基线，抬基线须附归因表。
- **F2（序，报告路径不实）manifest 路径表述错误**：报告 §三-1 写 `contracts/T0-生产契约面.txt`，实际文件在 `09_工程脚本/build-gate/contracts/T0-生产契约面.txt`（证据 02 内命令正确；仓根 `contracts/` 不存在——主控首轮亦查错，记入方法谱系：manifest 模式必须用 build-gate 子目录下的全路径）。
- **F3（序，归错款）T4 commit 夹带 T5 范围改动**：`VCL/DeepBase.VCL.HB.Controls.pas` 的 Skeleton `pfStatic` 接入（`FAnimTimer.Enabled := FAnimated and THbPerfTier.CanAnimate`）实际在 `a575cc7`（T4 款）内，报告 §二-5 归 T5。物侧无缺失，款目错配登记。
- **F4（序，无单字节变更）4 件 .pas 被剥 BOM 且报告未披露**：`FMX/DeepBase.FMX.HB.Waterfall.pas`、`VCL/DeepBase.VCL.HB.Glass.pas`、`VCL/DeepBase.VCL.HB.Status.pas`、`VCL/DeepBase.VCL.HB.Theme.pas`（均在 T4/T5 范围）。主控实测：剥后 4 件**均为纯 ASCII**（nonascii=0），门禁 G3 口径下「有 BOM 的纯 ASCII」与「无 BOM 的纯 ASCII」两态均合规 ⇒ **门禁无盲区**；但与受控态 `63df0e1` 字节不一致。裁定：**接受归一化、不回退**（纯 ASCII 无 BOM 是门禁口径下的干净态，回退反而加冗余），登记为已知字节变更。
- **F5（序，台账行为合理）`36200cd` 改主控签发件两处**：工单文件仅 T 状态表回填（+「交付提交」列+状态改已完工），`tasks.md` +1 行完工登记——内容与实测一致，属正常台账行为，记一笔不议。
- **F6（序，小瑕）测试件写死绝对路径**：`Tests/Test.DeepBase.HB.DualParity.pas` PNG 导出候选路径[0] 为 `D:\_Progs\02Business\DeepBase\CodeReview\...`（后接 3 个相对路径兜底）——测试件可接受，登记备查。

## 四、同轮派单：HBMERGE §七 补做段（F1 承接）

已写入 `docs/ui/work-orders/WO-20261017-MC-乙-HBMERGE-HB视觉余量与门禁修复合并大单.md` §七（唯一开发乙，可直接开工）：

1. **降噪整改**：逐项对照 12 个超标码定位新增来源（T4/T5 新代码为主），可整改者整改（W1074 82 vs 6 优先——增量 +76 集中在哪个工程/单元须给出机械计数）；
2. **归因抬基线**：不可降项（如既有件增量）由主控逐项归因后人工抬 `09_工程脚本/build-gate/noise-baseline.json`，抬基线必须附逐项归因表（哪笔 commit、哪个工程、什么性质），**禁止无归因刷新**；
3. **验收判据**：隔离树 manifest 模式 EXIT=0，或「剩余超标项逐项有归因且基线已按归因抬升」二态之一；同时 dpr 模式保持 EXIT=0。

## 五、队列联动

HBMERGE 主体 T1–T7 全闭环；§七 补做段为当前唯一在派工单（乙）。Top20 台账维持 17/19；甲线无新单。

---

*主控（沈予安）· 2026-10-17 · 读数均为主控亲跑，退出码子进程直取、输出落盘不经管道；隔离树 @`36200cd`、父树 @`63df0e1`，未 push*
