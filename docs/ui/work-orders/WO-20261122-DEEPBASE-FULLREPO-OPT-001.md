# WO-20261122-DEEPBASE-FULLREPO-OPT-001 ｜ DeepBase 全库二期优化与并行工单收口总单

- **状态**：`IN_PROGRESS`
- **日期**：2026-11-22
- **签发**：老板授权（2026-11-22 17:58，全权收口所有并行工单、自主决定提交、启动封印睿智工作流全量执行批次 A+B+C+D，优先使用 `hy4-flash@8787`，并记录睿智工作流实测缺陷最终签发优化工单）
- **前置基线**：`53072f35`（`WO-20261122-HB-WEBGRADE-001` Phase-1 84 文件已提交落袋）
- **唯一执行链**：`D:\BCW\runs\ruizi\release-8825\09_工程脚本\ruizi\ruizi.cmd`（`ruizi.code_writer` -> `hy4-flash@8787` + SPW H1/H2/H3/H4/H5 + 异族主审核 + 逐字节集成）

---

## 1. 工作包清单与收口范围

| WP | 批次 | 目标 | 目标文件 | 核心验收门禁 |
| :--- | :--- | :--- | :--- | :--- |
| **WP-0** | 并行收口 | 恢复并合并 `WO-20261117` Waterfall 向导契约与 DeepShell MainViewProvider 生命周期（修复此前 Ruizi 脏工作区覆写导致的遗失），同时闭合 `WO-20261117` O3 入库 | `VCL/DeepBase.VCL.HB.Waterfall.pas`, `VCL/DeepBase.VCL.DeepShell.MainForm.pas` | `Test.WO20261117.WaterfallShell.exe` 12/12 + `check_exe_i18n.py` + `Test.WO20261122.HbWebGrade.exe` 6/6 + `HbWebGradeAudit.py` |
| **WP-A1** | Batch A | `Core/` 9 文件 11 处 `TThread.Queue -> TThread.ForceQueue` | `Core/DeepBase.{AutoFix,EventBus,FileWatcher,LLM.BillingClient,LLM.Manager,LLM,MVVM,TrayIcon,UITest.FmxProbe}.pas` | 9 单元真实 `dcc64` 编译 + 零 `TThread.Queue` |
| **WP-A2** | Batch A | `Features/` + `FMX/` 6 文件 13 处 `TThread.Queue -> TThread.ForceQueue` | `Features/DeepBase.{Browser.CDP,CloudSync,Speech.TTS.Edge,Speech.TTS.StepFun,WindowMonitor}.pas`, `FMX/DeepBase.FMX.AutoUpdater.pas` | 6 单元真实 `dcc64` 编译 + 零 `TThread.Queue` |
| **WP-A3** | Batch A | `VCL/` 7 文件 10 处 `TThread.Queue -> TThread.ForceQueue` + `FeedbackDialog` `Sleep()` 异步安全化（消除延迟关闭悬垂 `Self` UAF 与人为睡眠） | `VCL/DeepBase.VCL.{DeepShell.Commands,DeepShell.Events,DeepShell.Localization,DeepShell.Theme,FeedbackDialog,LLMSettingsFrame,UpdateDialog}.pas` | 7 单元真实 `dcc64` 编译 + 零 `TThread.Queue` + 零 `Sleep()` |
| **WP-A4** | Batch A | 根治质量门禁脚本假绿/误报（`check-layer-violations.ps1` / `check-entropy.ps1` / `check-security-patterns.ps1`）+ 反事实单测 | `Scripts/check-{layer-violations,entropy,security-patterns}.ps1`, `Tests/test_quality_gates.py` | PowerShell AST + `pytest Tests/test_quality_gates.py`（含 counterfactual） |
| **WP-B1** | Batch B | 根除 `Core/` 与 `Features/` LLM 单元 `Data.DB` 分层越界（引入 `ILLMRowSet` 纯 RTL 接口，FireDAC 适配留在 `Persistence/`） | `Features/DeepBase.LLM.{Types,Config}.pas`, `Core/DeepBase.LLM.{pas,Manager.pas,PromptTemplateManager.pas}`, `Persistence/DeepBase.Persistence.LLM.FireDAC.pas`, `Tests/Test.DeepBase.LLM{.Manager,}.pas` | 全部单元 `dcc64` 编译 + `check-layer-violations.ps1` `Errors=0` + LLM 单测全绿 |
| **WP-B2** | Batch B | 实现 `Governance/DeepBase.Governance.Validation.pas` 全部 8 条 P1 不变量（`INV-8..INV-15`），清零 `TODO(DATA2-032)` 并保持既有 `TSkeletonRuleTests` 兼容 + 新增全覆盖单测 | `Governance/DeepBase.Governance.Validation.pas`, `Tests/Test.DeepBase.Governance.Validation.P1Rules.pas` | `dcc64` 编译 + 零 `TODO(DATA2-032)` + 新旧单测全绿 |
| **WP-C1** | Batch C | 攻克 MC3 `R2-3` 性能债：重构 `TFireDACConfigStorage` 受控长生命周期预编译语句 + `TComponent.FreeNotification` 关停安全，不改变单写即时可见性、不改测试阈值 | `Persistence/DeepBase.Persistence.Config.FireDAC.pas` | `Benchmark_ConfigWrite` 与 `Benchmark_ConfigWrite_Batch` 实测双绿（$> 4,000\text{ ops/s}$）+ `Tests Leaked = 0` |
| **WP-D1** | Batch D | FMX HB 孪生 Web 级能力对齐（`DrawHbVectorIcon`、`THbFlexPanel`、`AutoFitPadding`、`IconName`、40% Alpha 禁用态、`THbCard` Elevation 阴影） | `FMX/DeepBase.FMX.HB.{Controls,Cards}.pas` | `DeepBaseFMX.dpk` 真实 `dcc64` 编译 + FMX HB 单测全绿 |

---

## 2. 执行与验收回执（实时回填）

*(各 WP 完成并提交后逐项回填 commit hash、SPW 证书、主审核回执及实测数据。)*
