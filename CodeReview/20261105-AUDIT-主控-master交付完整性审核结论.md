# 2026-11-05｜主控审核结论：master 交付完整性（REQUEST_CHANGES / OPEN）

> 审核人：主控（沈予安）｜方法：git 对象、源码字节、原始 diff 只读复核；未运行编译器、测试、探针或桌面程序，未修改系统外观。
> 本结论与下一轮工单同轮落地；逐条状态以本件与新工单为准，不写入只读汇总视图。

## 一、实测基线（不采信自报）

| 项 | 实测值 | 取数方式 |
|---|---|---|
| 分支 / HEAD | `master` @ `5992abf6` | `git branch --show-current` / `git log -1` |
| HEAD 时刻 | 2026-10-31 14:24:28 +0800 | `git log -1 --format=%ci` |
| 10-31 之后提交 | **0** | `git log --since` |
| 暂存区 | **空（0）** | `git diff --cached --name-only` |
| 工作树已修改 | **43** 件（279 insertions / 71 deletions） | `git diff --stat` |
| 未跟踪 | **276** 件（CodeReview 30 / docs 34 / ci-logs 201 / 其他 11） | `git status --porcelain` |
| HEAD 的 `.dpr` 中 `MarkHostRunning` | **0 命中** | `git grep -l MarkHostRunning HEAD -- '*.dpr'` |
| 最后一份正式验收结论件 | `CodeReview/20261018-AUDIT-主控-乙-FLAKYAV-S6R1-验收结论.md`（10-18） | 目录按时间列举 |
| 在途权威单 | `D:\_Progs\02Business\DeepAxis\docs\WO-20261027-HB-开发乙-UISHELL-R4-D7软件终态与测试基础设施闭环总工单.md`，至 11-02 仍 `PARTIAL_ACCEPT / REQUEST_CHANGES / OPEN` | 实读 |
| 上位裁定 | `D:\_Progs\02Business\DeepAxis\docs\322-HB-D6与AXIS-R6C-R7主控复审及续办裁定-20261027.md`：D6 `PARTIAL_ACCEPT / REQUEST_CHANGES / OPEN`，7 条阻断 | 实读 |

## 二、裁定

**`REQUEST_CHANGES / OPEN`。不签 `SOFTWARE_CLOSED`，不授权 H5，不拆 D7 大单，不另起同仓写入者。**

物侧不合格三项 + 无主交付一项；序侧瑕疵记一笔即止，不升格为阻塞。

## 三、物侧不合格（按质量影响排序）

### P0-1 半装配宿主接线 + FMX 误插 VCL 单元（真缺陷，编译失败）

- 27 个 `.dpr` 在工作树被批量插入 `DeepBase.VCL.HB.SystemAppearance` 与 `THbSystemAppearance.MarkHostRunning`，缩进错乱；HEAD 中该调用 0 命中 ⇒ **已提交 API / 未提交调用方**的半装配状态。
- 实证编译冲突：`Examples/FMXDemo/FMXPlatformDemo.dpr:10`、`Tools/FMXGallery/hbtheme_fmx_gallery.dpr:13` 为纯 FMX 工程，被插入 VCL 单元；该单元 `VCL/DeepBase.VCL.HB.SystemAppearance.pas:32-37` uses `Winapi.Windows` / `Winapi.Messages` / `Vcl.Forms`，与 FMX 工程架构冲突。
- 另有盲替换进注释区：`Examples/AutoFixDemo/AutoFixDemo.dpr:5` 的调用被插进块注释文字，装配失效。
- 上位裁定 322 §2.2 已明确「工作树内一批未提交宿主补丁不算交付；其中包含 FMX 和注释区误插入风险，**禁止整批纳入**」。本结论维持该裁定。

### P0-2 UTF-8 BOM 剥离（真缺陷，二进制乱码）

- 37 个改动过的 `.pas`/`.dpr` 中，28 个首三字节非 `efbbbf`；其中 **6 个是 HEAD 本有 BOM、被本次改动剥离**：
  `Features/DeepBase.Inference.Runtime.pas`、`Features/DeepBase.Inference.Session.pas`、`Features/DeepBase.Speech.TTS.StepFun.pas`、`Tools/UIShellGallery/HB.UIShellGallery.dpr`、`VCL/DeepBase.VCL.HB.PageControl.pas`、`VCL/DeepBase.VCL.LLMSettingsFrame.pas`。
- 中文不只在注释：`VCL/DeepBase.VCL.HB.PageControl.pas:584` 字符串字面量 `'更多: '`；无 BOM 时 dcc64 按系统 ANSI(GBK) 解码产生界面乱码。直接违反 AGENTS.md 项目专属硬纪律。
- 其余 7 个 HEAD 本就无 BOM 的文件属历史编码债，须分型登记，不得与本次剥离混为一谈、不得借机整批改写。

### P0-3 无主交付：`5992abf6` WO-20261031-DeepSync-AUTOFIX-DIFF

- 改 `Core/DeepBase.AutoFix.{CrashDumper,ErrorRecorder,ScenarioRunner,}.pas` 与 `Tests/Test.DeepBase.AutoFix.ErrorRecorder.pas`，**+1147 / -104 行**；commit body 仅一行标题，无正文、无证据链接。
- 全仓 md 与 `git grep HEAD` 检索 `WO-20261031` / `DeepSync-AUTOFIX-DIFF` **0 命中**：对应工单、交付报告、验收结论均不存在；10-31 之后无提交、无新增测试或门禁产物。
- 需补证据的两处实现（不作缺陷断言，按证据缺口处置）：`Core/DeepBase.AutoFix.CrashDumper.pas:643-646` 空 `except` 全吞异常且零记录；`Core/DeepBase.AutoFix.ErrorRecorder.pas:250-270` 三级 `ExceptProc` 兜底、`:262` 自承「理论分支」并调用 `ShowException`，而测试仅覆盖 Install 状态，两分支无注入测试与反例。
- 依 `Commit Claim ≤ Git Evidence`、`未提交的交付 = 未交付`：**该提交不计交付**；`ddc7247a`（#R4-D7 WM_TIMER 补 `Result := 0`）同样无独立交付报告，且其正文引用跨仓工单 `DeepTube/docs/71.workorder.P0收口-仓库与构建链.md §4`，只能作为 D7 输入保留，不据此关闭任何阻断。

## 四、序侧（记一笔，不阻塞）

三份台账滞后（`00-主控派单总表.md` 10-25、`20261018-AUDIT-主控-未完成工作总表.md` 10-19、`tasks.md` 10-26）；276 件未跟踪交付件与证据未入库；10-18 总表长期存量（FLAKYAV §6-R1 Gate#2 根因挂起、FEAT01 待开工、40 红存量、contract-gate 存量红）未滚动。均属记账与归档卫生，按「质量优先于记账」不升格为阻塞。

## 五、边界声明

- D7 大单 `PARTIAL_ACCEPT / REQUEST_CHANGES / OPEN`，322 所列 7 条阻断未清；本结论**不重新接受、不关闭、不拆分**该单，不另起 D7A/D7B、测试/证据/包构建/授权守卫小单。
- 主仓脏树 43 件系他人在制品（H2），本轮**只做只读定性与冻结登记**：不并入、不覆盖、不固化、不派清理；任何保留其能力的实现只能由 D7 唯一写入者在 D7 工作树内重做并随 D7 终态交付。
- H5 按 322 §4.4：软件项通过主控审核、AXIS 绑定并完成干净四构建后方由老板安排一次时段；**当前不请求授权，不自动执行、不占屏、不抢焦点**。
- 本轮不含战略、产品、跨仓或花钱决策，无需上报老板。

## 六、同轮派单

`D:\_Progs\02Business\DeepBase\docs\ui\work-orders\WO-20261105-MC-主控-无主交付与工作树半装配收口总单.md`

---

*主控（沈予安）· 2026-11-05 · 结论只依据本件列出的实测读数，不采信任何报告自述*
