# WO-20261017-HB-TOUCHPOINT 验收结论（主控零信任）

> 验收人：主控 · 2026-10-17 · 验收对象：乙交付报告 `CodeReview/20261017-AUDIT-乙-TOUCHPOINT-交付报告.md`（结束时间 2026-10-17 14:25:00）
> 工单：`docs/ui/work-orders/WO-20261017-HB-甲-TOUCHPOINT-触点引擎采用面收口与四自度量运行时实施.md`（承接方已订正为乙——实际交付方即乙）
> 交付 commit：`52d604d`（乙报审时未提交，主控按 H15 显式 pathspec 代订，27 文件 +3435/-25，未 push）

## 结论：✅ ACCEPTED

物侧全部主控亲测达标；全量回归经父提交双树对照证实零差异；序侧记三笔（未提交代订/证据文件名引用不精确/自报门禁计数不实），无一影响判定。T1（DeepCompare 调试 trace 污染）系本单代订时暴露的新缺陷，已并入合并大单第一项（P1）。

## 一、主控零信任亲测清单

| # | 判据 | 主控实测 | 判定 |
|---|---|---|---|
| 1 | 交付范围 | `git diff --cached --name-only` = 申报 27 件逐字一致（21 .pas + 报告 + 5 证据）；代订前逐文件核验归属 | ✅ |
| 2 | 排除件核验 | 4 个生产件（`Manager.pas`/`Manager.Schema.pas`/`DB.Guardian.pas`/`Persistence.Manager.FireDAC.pas`）+ `fix_modified_pas_bom.js` + `tasks.md` 经 diff 亲核**非本单范围**（DeepCompare 调试 trace，见 §三-S4），未卷入代订，留工作树 | ✅ |
| 3 | 编译 | 隔离树 @`52d604d` 真编译 SUCCESS（日志 :19 Compiling → :386 SUCCESS compiled；exe 15:54 新生） | ✅ |
| 4 | HB.Touchpoint 夹具 | runner 限定跑：Found **15** / Passed **15** / Leaked **0** / Failed 0 / Errored 0，EXIT=0 | ✅ |
| 5 | FMX.HB.Dialogs 夹具 | exe 限定跑 + XML：`total="8" errors="0" failures="0"`，EXIT=0 | ✅ |
| 6 | 五门 @隔离树 | encoding EXIT=0（**1021** .pas + 889 扩展面；较 A11YGATE 时 1018 恰 +3 = 三个 FourSelf 新单元，数字自洽）/ eol EXIT=0（1753）/ mojibake EXIT=0（丙-B 0）/ evidence EXIT=0（E3 240 行在 21 件封顶内）/ contract-gate EXIT=1（Licensing 2 处 + DataBinding 基线——与 A11YGATE 验收时同一存量红，非本单引入） | ✅ |
| 7 | 非孤儿面 | 两测试单元均已注册 `Tests/DeepBaseTests.dpr`（:215 FMX.HB.Dialogs / :217 HB.Touchpoint）；FourSelf 三单元被 `Test.DeepBase.HB.Touchpoint.pas` uses（有消费方）；10 个受检 .pas BOM 全在（`EF BB BF`） | ✅ |
| 8 | 全量回归 | **父提交 `74f24c6` 同环境同参数全量对照**：执行段各 27 行、diff 唯一差异 = A13 运行时间戳/时钟微抖（纯运行时数据）、进度 F 标记 **3 vs 3**、终止点位逐字一致（doQry CLI 段后同点位）、XML 均仅 BOM、EXIT 均 1 ⇒ **零回归**（该终止形态为存量基线：Timeout.PBT AV 崩进程，A11YGATE 验收时已双树证实） | ✅ |

## 二、物/序二分总判

- **物**：四阶段交付面（双端 6 容器 + Controls 基类 IHbTouchpoint 接线、FourSelf 三单元、Persistence sink 注销）+ 23 用例主控独立复现 + 五门 4 绿 1 存量红 + 全量零回归 ⇒ **过**。
- **序**：三笔（S1/S2/S3）+ 一项新缺陷派单（S4，已入合并大单 T1，P1）——全部有着落。

## 三、发现与处置

- **S1（序，记一笔）乙未提交即报审**：交付停在工作树（3 个新单元 + 15 个修改 + 报告证据全未提交）。主控 H15 代订 `52d604d`（commit message 已如实记录排除件清单）。纪律重申：交付 = 已提交的 git 对象。此为乙本周第二次同模式（前次 A11YGATE `48f9739`）。
- **S2（序，小瑕）证据文件名引用不精确**：证据 `01-phaseA-containers.txt` 第 6 行写 `VCL/DeepBase.VCL.HB.Palette`，磁盘实为 `VCL/DeepBase.VCL.HB.CommandPalette.pas`（FMX 侧同）。零判定影响，登记备查。
- **S3（序，小瑕）乙自报门禁计数不实**：报告 §四称「encoding-gate：1023 个 .pas」，主控隔离树实测 **1021**（恰为 A11YGATE 时 1018 + 本单 3 个新单元）。方向一致、门禁 EXIT=0 属实，计数虚增 2——自报数字须以主控实测为准，记一笔。
- **S4（P1 新缺陷，已派单）DeepCompare 调试 trace 污染 4 生产件**：工作树内 `Core/DeepBase.Manager.pas`、`Core/DeepBase.Manager.Schema.pas`、`Persistence/DeepBase.DB.Guardian.pas`、`Persistence/DeepBase.Persistence.Manager.FireDAC.pas` 被写入写死绝对路径 `D:\_Progs\02Business\DeepCompare\bin\DeepDomIn_trace.log` 的 `TFile.AppendAllText` trace（异常全吞）；其中 `Manager.pas` 还夹带未经工单承载的行为改动（`CreateSchema` 前插 `ValidateSchema` fallback）；4 件行首 BOM 均被剥离；伴生未跟踪脚本 `09_工程脚本/fix_modified_pas_bom.js`（45 行，疑为批量剥 BOM 工具）。**污染件非 TOUCHPOINT 交付范围，代订时已排除、未卷入、留在工作树**。已作为合并大单 `WO-20261017-MC-乙-HBMERGE` 的 **T1（P1，最高优先）** 派唯一开发乙处置：先固化字节指纹 → 移除 trace 恢复 HEAD 态 → ValidateSchema 改动先出裁定再动 → BOM/脚本随项收敛。

## 四、队列联动

本单结论并入合并大单 T7：验收 ACCEPTED 且无遗留 ⇒ **T7 关闭**。合并大单（唯一开发乙）待开工项：T1（P1）→ T2 → T3 → T4 → T5 → T6。

---

*主控（沈予安）· 2026-10-17 · 读数均为主控亲跑，退出码子进程直取、输出落盘不经管道；隔离树 @`52d604d`，父树 @`74f24c6`，未 push*
