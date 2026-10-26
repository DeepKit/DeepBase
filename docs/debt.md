# DeepBase 技术债登记

> 本文件只登记**范围外**发现的问题：本次任务不修，但必须留证。
> 登记规则见 `AGENTS.md`「改动纪律 / 覆盖条款」：只清理本次改动直接产生的无效代码，
> 范围外的规范问题记录到本文件，不改代码。
> 修复请另开工单，不要在本文件里顺手改。

## DEBT-20261026-D6-003 环境资格在同一天内两次运行间翻转

- **发现**：WO-20261026-HB-开发乙-UISHELL-R4-D6 收尾复跑时。
- **现象**：同一 Win64 探针二进制（PE machine = x64，SHA256 `9AC5C066…`），
  同一天内两次正常轮得到不同分层：
  - 18:07 轮：`measured frame quantum=16643 us`，`P0-ENV-01` **PASS**，
    `stratum=QUALIFIED_ACCEPTANCE`，`TOTAL=275 FAIL=2`（仅 `P2-03-07`、`P3-11-06`）。
  - 21:13 轮：`P0-ENV-01` **FAIL**，`TOTAL=271 FAIL=1`，两条性能断言转 BLOCKED。
- **归因**：不是产品回归（二进制与源码均未变），是本机合成管线的帧量子在两次运行间
  跨过了 16.7 ms 判据。DWM 报 60 Hz、`qpcRefreshPeriod=166666`（16.67 ms），
  但 `DwmFlush` 实测中位数在 16.6 ms 与 42 ms 之间波动。
- **影响**：presented 性能断言（16.7 ms）的终裁依赖一个本身不稳定的环境资格，
  因此该项只能在 H5 的专用时段裁定，不能在任意时刻的运行里下结论。
- **下一步**：H5 轮次需连续多次采样帧量子并记录分布，不能只取一次中位数；
  若分布跨判据，则该时段的性能结论必须判 BLOCKED 而不是取最好值。

## DEBT-20261026-D6-001 外部 UIA 宿主进程启动即崩溃

- **发现**：WO-20261026-HB-开发乙-UISHELL-R4-D6 闭合 D6-4 时。
- **现象**：`Tests/Probes/HB-UIShellProbe/UIShell.UiaHost.dpr` 编译通过（exit=0），
  启动后打印到 `PID:` 行即退出，退出码 `3221225477`（`0xC0000005` 访问违例）。
  窗体创建之前崩溃，未写出 `uia-host-ready.txt`。
- **连带**：`UIShell.ExternalUiaClient.dpr` 因此 `F-UIA-02` 超时 FAIL（宿主未 READY），
  外部 UIA 客户端链路当前不可用。
- **未修原因**：属 D6 范围外的独立缺陷，需单独定位；且 D6 交付不应带着未验证的修补。
- **影响面**：仅外部 UIA 审计工具。同源二进制内 UIA 覆盖不受影响
  （`P1-10-04..08`、`P4-12-08..11` 共 17 项 PASS）。
- **下一步**：单独工单，先用 Dr. Watson / madExcept 取崩溃调用栈，重点看
  `THbDataGrid.Create(F)` 与 `AddColumn` 之间的初始化顺序，以及
  `DeepBase.VCL.HB.SystemAppearance` 新入包后 `initialization` 阶段对 VCL 的依赖。

## DEBT-20261026-D6-002 DUnitX 全集单进程跑完后访问违例退出

- **发现**：WO-20261026-HB-开发乙-UISHELL-R4-D6 闭合 D6-5.3 时。
- **现象**：取消 300 s 超时后全量可跑完，最后一段测试点正常输出，随后进程以
  `-1073741819`（`0xC0000005`）退出，`Final Summary` 之前崩溃，汇总计数不可得。
- **与既有认知的关系**：`4e3aed7` 定位的是「每次加密约 0.8 s（2×100k 轮 PBKDF2）
  导致 300 s 超时前不收敛」，本次现象是**不同的第二个问题**：不是不收敛，是收敛后崩。
- **分段量化（`Scripts/r4d6_dunitx_segments.ps1`，16 个模块别名分段）**：
  主工作区 16 段全部跑完 = **1143 个测试、140 个红**；HB 段 DUnitX 启动即崩。
- **干净基线对照（决定性）**：同一脚本在合法 linked worktree
  `_hb-r4d6-gateprobe`（HEAD = D6 head，`git status --porcelain` 为 0）跑同样分段，
  已出的 15 段 = **1153 个测试、仅 1 个红**（THEME 段 1 个），HB 段
  `SUCCESS: All Unit Tests tests passed (Total: 105, Passed: 105)`。
  ⇒ **主工作区多出的 139 个红与 HB 段崩溃，全部由该工作区里的未提交内容引入，
  不是本单改动的源码所致。**
- **四次控制实验（均在干净 linked worktree 内做，不动主工作区）**：
  1. 基线 `622b2e6`（D5 协调器引入前）跑 HB 段 → 105/105 PASS，exit=0。
  2. D6 全量源码，仅去掉 `Theme.initialization` 里的 `EnsureStarted` 一处调用 → 105/105 PASS。
  3. 保留 `EnsureStarted`、去掉其中的 `Application.HookMainWindow(MainWindowHook)` → 105/105 PASS。
  4. 把主工作区当前的 `SystemAppearance.pas` 与 `Theme.pas` 原样拷入干净 worktree
     → 105/105 PASS。⇒ 崩溃源不在这两个文件内。
- **已排除的候选**（单独拷入干净 worktree 后 HB 段均 105/105 PASS）：
  `VCL/DeepBase.VCL.DeepShell.{Localization,MainForm,Panels,Recent,Settings,ToolWindow}.pas`、
  `Core/DeepBase.AutoFix.{CrashDumper,ErrorRecorder,ScenarioRunner}.pas`、
  `Features/DeepBase.Inference.{Runtime,Session}.pas`、
  `Features/DeepBase.Speech.TTS.StepFun.pas`、`VCL/DeepBase.VCL.LLMSettingsFrame.pas`。
  DCU 残留亦已排除（主工作区 `Tests/` 下 `.dcu` 实测为 0）。
- **已落地的产品改动**：兜底路径不再挂 `Application.HookMainWindow`，改由自有消息窗口内的
  5 秒低频自愈定时器承担。该改动不依赖任何主窗口存在，也不给宿主启动增加崩溃点。
- **下一步**：剩余差异只有主工作区的 270 个未跟踪条目。按「未跟踪但会被 `-U` 命中的
  源码副本」优先：`Tests\.tmp`、`Tests\evidence`、`Tests\TestResults`。
  **不修改、不回滚他线未提交内容**——那些内容属其他工作项，本单无权处置。
- **影响面**：主工作区内 HB 模块 DUnitX 回归不可执行、且 139 个红为环境性；
  干净工作树内 HB 段 105/105。主探针（`HB.UIShellProbe`，271/275 项 UISHELL 验收）
  在主工作区两个平台均正常跑完，不受影响。
