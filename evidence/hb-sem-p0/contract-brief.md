# Contract Brief — HB Semantics & P0 Gate Integration (`D1=A, D2=A, D3=A`)

- **Base commit**: `71585dc007c44ecfb48bd2768872a0e3f03be3de` (`master`)
- **Worktree**: `D:\BCW\worktrees\deepbase-hb-sem-p0` (branch `feat/hb-semantics-p0`)
- **Main repo untouched**: `D:\_Progs\02Business\DeepBase`
- **Approved decisions**:
  - `D1=A`: Supplement existing pure-RTL `EHAI` / `ICS` / `Gate.Verdict` types without duplicating existing enums/stamps.
  - `D2=A`: Defer P1 DB1 decoupling & `THbPendingEditGuard` to Phase 2 reusing `IDeepBaseConfig` and `DeepBase.HB.Reconcile`.
  - `D3=A`: Phase 1 delivers P0 only (semantic supplement + `PureToolMode` router enforcement + risk-tiered commitment gate UI + tests + SPW H5).

## Scope & Files

1. **New** `Core/DeepBase.HB.Semantics.Types.pas` (registered in `DeepBaseCore.dpk` and `Scripts/v2/package-dag.json` `ics.core`):
   - Gate 0:
     1. 复用检查：现有最近邻是 `Core/DeepBase.ICS.Provenance.pas:24-45` 与 `Core/DeepBase.ICS.Dependency.pas:21-26` 及 `Core/DeepBase.EHAI.Types.pas:42-145`（均已实际读取）。
     2. 不复用理由：需在不污染现有 `EHAI`/`ICS` 既有记录签名的前提下新增正交小枚举（`THbContentKind`、`THbActionRole`、`THbRiskLevel`、`THbConfirmRequirement`）以及组合型 `THbEpistemicProvenance`、`THbValidityGuard` 与 `EvaluateCommitmentGate`；`THbVerificationStatus` 直接别名复用 `TIcsVerifyResult`。
     3. 落位：本仓 Layout 顶层目录 `Core` 下的 `Core/DeepBase.HB.Semantics.Types.pas`。
2. **Modified** `Core/DeepBase.HB.CommandPalette.Types.pas` & `Core/DeepBase.HB.Command.Router.pas`:
   - Add `RequiresAI` / `ActionRole` on `THbCommandItem`, trailing default params on `RegisterCommand` / `RegisterCommandSource`.
   - Enforce `AssistanceMode` / `PureToolMode` on `QuerySearchableCommands`, `ExecuteBinding`, and `ExecuteViaProviders`.
3. **New** `VCL/DeepBase.VCL.HB.CommitmentGate.pas` (registered in `DeepBaseVCL.dpk` and `Scripts/v2/package-dag.json` `ui.vcl.hb`):
   - Gate 0:
     1. 复用检查：现有最近邻是 `VCL/DeepBase.VCL.HB.Dialogs.pas:48-158,530-820` 与 `VCL/DeepBase.VCL.HB.IcsWidgets.pas:42-160`（均已实际读取）。
     2. 不复用理由：`THbDialog` 使用原生 `TPanel` 且默认焦点在确定按钮、允许裸回车确认、未校验 `ObservableHash` / 理由长度 / `TGateVerdict`；本组件需零原生 `TPanel` 全矢量亚像素绘制、96-DPI 浮点 DIP 自适应，并直接消费 `THbCommitmentRequest` 输出 `TGateVerdict`。
     3. 落位：本仓 Layout 顶层目录 `VCL` 下的 `VCL/DeepBase.VCL.HB.CommitmentGate.pas`。
4. **New** `Tests/Test.DeepBase.HB.SemanticsP0.pas` (registered in `Tests/DeepBaseTests.dpr`) & extended `Tests/Test.DeepBase.ICS.Conformance.pas`:
   - Gate 0:
     1. 复用检查：现有最近邻是 `Tests/Test.DeepBase.HB.CommandRouter.pas:1-95` 与 `Tests/Test.DeepBase.VCL.HB.IcsWidgets.pas:1-130`（均已实际读取）。
     2. 不复用理由：`CommandRouter` 单测仅覆盖 `DisabledReason` 刷新，`IcsWidgets` 面向旧 ICS 套件；P0 覆盖纯 RTL 语义契约、路由器 `PureToolMode` 全路径拦截与 VCL 承诺门模态/键盘/高危焦点安全，独立成夹具便于单独回归。
     3. 落位：本仓 Layout 顶层目录 `Tests` 下的 `Tests/Test.DeepBase.HB.SemanticsP0.pas`。

## Acceptance Criteria

- `check_pas_bom.py`: `BAD=0`
- `odd-gate check-arch` & `package-dag.json`: `finding_count=0`
- `Scripts/build_packages_win64.ps1 -Profile All`: `packages=15 ok=15 fail=0 error=0 warning=0`, `[GB2] observed=0 baseline=0 new=0 gone=0`
- `Tests/Test.DeepBase.ICS.Conformance.dpr` CLI: `FAIL=0 RESULT=True`
- `check_exe_i18n.py` on `DeepBaseTests.exe`: `RESULT OK`
- HyperVTester isolated profile `deepbase.hb.sem.p0.gui.gate.v1`: `passed=true, exitCode=0, snapshotRestored=true, exeMatchesHost=true, errors="0" failures="0"`
- Non-`astra`/non-`@hanbao` cross-family SPW H5 blind review: `VERDICT: PASS`
- Linear history (`merges=0`), pushed ONLY to `E:\Backup\git-mirrors\DeepBase.git refs/heads/feat/hb-semantics-p0`
