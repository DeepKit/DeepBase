# DeepBase 技术债登记

> 本文件只登记**范围外**发现的问题：本次任务不修，但必须留证。
> 登记规则见 `AGENTS.md`「改动纪律 / 覆盖条款」：只清理本次改动直接产生的无效代码，
> 范围外的规范问题记录到本文件，不改代码。
> 修复请另开工单，不要在本文件里顺手改。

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
- **二分结论（`Scripts/r4d6_dunitx_segments.ps1`，16 个模块别名分段）**：
  崩溃集中在 **HB 模块**——该段编译出 41 MB EXE，DUnitX 启动即 `0xC0000005`，
  一个测试都没跑；其余 15 段都能到达 `Final Summary`。
- **两次控制实验（在合法 linked worktree `_hb-r4d6-gateprobe` 内做，不动主工作区）**：
  1. 基线 `622b2e6`（D5 协调器引入前）跑 HB 段 → **105/105 PASS，exit=0，零崩溃**。
     证明崩溃是 D5 之后引入，不是环境或 HB 测试本身的问题。
  2. D6 全量源码，仅把 `Theme.initialization` 里的 `THbSystemAppearance.EnsureStarted`
     一处调用去掉 → **105/105 PASS，exit=0**。证明崩溃在该调用链上。
  3. D6 全量源码，保留 `EnsureStarted` 但去掉其中的
     `Application.HookMainWindow(MainWindowHook)` → **105/105 PASS，exit=0**。
     证明崩点可定位到 `HookMainWindow` 或其后的执行路径。
- **控制实验 4（决定性）**：把主工作区当前的 `DeepBase.VCL.HB.SystemAppearance.pas` 与
  `DeepBase.VCL.HB.Theme.pas` 原样拷进**干净的** linked worktree（`_hb-r4d6-gateprobe`，
  HEAD = D6 head，`git status --porcelain` 为 0），跑 HB 段 →
  **105/105 PASS，exit=0，零崩溃**。
  同一份源码、同一编译器、同一模块别名，唯一差别是工作区是否干净。
  ⇒ **崩溃源不在本单改动的两个文件内，而在主工作区里其他未提交的修改。**
- **主工作区当前脏文件（`git status --porcelain`）**：46 个跟踪文件被修改，其中
  **18 个属他线未提交内容**（`Core/DeepBase.AutoFix.{CrashDumper,ErrorRecorder,ScenarioRunner}.pas`、
  `Features/DeepBase.Inference.{Runtime,Session}.pas`、`Features/DeepBase.Speech.TTS.StepFun.pas`、
  `VCL/DeepBase.VCL.DeepShell.{Localization,MainForm,Panels,Recent,Settings,ToolWindow}.pas`、
  `VCL/DeepBase.VCL.LLMSettingsFrame.pas`、`bugfix.md`、`docs/EHAI-HACI-Implementation-Mapping.md`、
  两张 DUALPARITY 证据 PNG）；另有 270 个未跟踪条目。
  这些内容按 D6-0.5 全程未 add、未提交、未修改。
- **已排除的候选（均在该文件单独拷入干净 worktree 后 HB 段 105/105 PASS）**：
  `VCL/DeepBase.VCL.DeepShell.{Localization,MainForm,Panels,Recent,Settings,ToolWindow}.pas`、
  `Core/DeepBase.AutoFix.{CrashDumper,ErrorRecorder,ScenarioRunner}.pas`、
  `Features/DeepBase.Inference.{Runtime,Session}.pas`、
  `Features/DeepBase.Speech.TTS.StepFun.pas`、`VCL/DeepBase.VCL.LLMSettingsFrame.pas`。
  DCU 残留也已排除：主工作区 `Tests/` 下 `.dcu` 实测为 0，`TestResults/dcu64` 的 456 个
  DCU 与 probe 的差异经单独拷入源码对照后不影响结果。
- **下一步**：剩余差异只有主工作区的 270 个未跟踪条目。按「未跟踪但会被 `-U` 命中的
  源码副本」优先：`Tests\.tmp`、`Tests\evidence`、`Tests\TestResults`、`ci-logs` 下的
  versioned-control-sources/snapshots（这些目录里存在既往轮次的 `VCL\` 与 `Core\`
  源码副本，`-U` 枚举一旦命中就会链接到过期实现）。用
  `git status --porcelain` 取未跟踪清单，按目录聚合后逐个从 `-U` 排除再跑 HB 段。
- **影响面**：HB 模块的 DUnitX 回归在主工作区不可执行；在干净工作树可执行且 105/105。
  主探针（`HB.UIShellProbe`，271/275 项 UISHELL 验收）在主工作区两个平台均正常跑完，
  不受影响。
