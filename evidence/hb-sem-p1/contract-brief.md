# Contract Brief — HB Semantics Phase 2 / P1 (`D1=A, D2=A, D3=A, D4=A`)

- **Base commit**: `e7e917f599e0705a4a1266282716f3e91aa84e94` (`master`, includes `HB-SEM-P0`)
- **Worktree**: `D:\BCW\worktrees\deepbase-hb-sem-p0` (branch `feat/hb-semantics-p1`)
- **Main repo untouched**: `D:\_Progs\02Business\DeepBase` (fast-forwarded to `e7e917f5` and synced to local mirror only)

## Scope & Files

1. **Polish** `VCL/DeepBase.VCL.HB.CommitmentGate.pas` (all 4 R1 P2 notes): dynamic height on inline feedback, `LayoutChildrenForPPI(ANewPPI)`, dynamic reason-label text by `RiskLevel`, reset `FLastVerdict`/`FInlineFeedbackText` inside `SetLiveContext`.
2. **DB1 decoupling (`D2=A`)**: strip `DeepBase.Config` global singleton fallback from `Core/DeepBase.HB.MorphShell.Types.pas` and `Core/DeepBase.FeatureMastery.pas`, reusing `IDeepBaseConfig` with isolated in-memory dictionary fallback and `EphemeralMode` no-memory toggle (`GuidedFlow.Types.pas` already clean).
3. **`THbChoiceDeck` outcome & 9-key tri-state UI**: extend `Core/DeepBase.HB.Choice.Types.pas` (`ContentKind`, `Assumptions`, `ValidityGuard`) and `VCL/DeepBase.VCL.HB.Choice.pas` (`同框改写` / `推翻前提` `eokFrameRejection` buttons, `ContentKind` pill badge, folded/expanded `Assumptions`, `ValidityGuard` attached to dispatched actions).
4. **Standalone `THbDiffReviewBasket` (`Core/DeepBase.HB.DiffBasket.Types.pas` + `VCL/DeepBase.VCL.HB.DiffBasket.pas`) & embed in `VCL/DeepBase.VCL.HB.AI.pas`**:
   - Gate 0 (`Core/DeepBase.HB.DiffBasket.Types.pas`):
     1. 复用检查：现有最近邻是 `Core/DeepBase.HB.AI.Types.pas:56-65` 与 `Core/DeepBase.ICS.Protection.pas:24-60`（均已实际读取）。
     2. 不复用理由：`AI.Types.pas` 依赖 `DeepBase.HB.Core` 且缺少三桶分类、中性裁决、`NeedsRebase` 与保护区校验；新纯 RTL 单元复用 `TIcsProtectionMark`、`THbValidityGuard` 与 `TGateVerdict`，零主题引擎/UI/DB1 耦合。
     3. 落位：本仓 Layout 顶层目录 `Core` 下的 `Core/DeepBase.HB.DiffBasket.Types.pas`（登记至 `DeepBaseCore.dpk` 与 `package-dag.json` `ics.core`）。
   - Gate 0 (`VCL/DeepBase.VCL.HB.DiffBasket.pas`):
     1. 复用检查：现有最近邻是 `VCL/DeepBase.VCL.HB.AI.pas:43-70,595-663`（已实际读取）。
     2. 不复用理由：`THbAIConsole` 绑定聊天栏与原生 `TPanel` 且只有单向采纳按钮；需按全矢量 GDI+ 96-DPI 浮点 DIP 新建独立差异合并篮，再由 `THbAIConsole` 反向嵌入。
     3. 落位：本仓 Layout 顶层目录 `VCL` 下的 `VCL/DeepBase.VCL.HB.DiffBasket.pas`（登记至 `DeepBaseVCL.dpk` 与 `package-dag.json` `ui.vcl.hb`）。
5. **`THbEdit` native IME state & `THbPendingEditGuard` (`D2=A`)**:
   - `VCL/DeepBase.VCL.HB.Inputs.pas`: internal `THbImeAwareInnerEdit = class(TEdit)` handling `WM_IME_*` + `WM_KILLFOCUS`, exposing `IsImeComposing`, `OnImeStateChanged`, `SimulateImeComposition`, and forwarding `OnKeyDown`.
   - `Core/DeepBase.HB.Reconcile.pas`: `THbPendingEditGuard` built directly over `IHbReconcileGuard<string>` (`400ms` default quiet window, IME pause via `hlfImeComposing`, flush-before-switch to `OriginalTargetId`).
6. **Tests**:
   - Gate 0 (`Tests/Test.DeepBase.HB.SemanticsP1.pas`):
     1. 复用检查：现有最近邻是 `Tests/Test.DeepBase.HB.SemanticsP0.pas` 与 `Tests/Test.DeepBase.ICS.Conformance.pas`（均已实际读取）。
     2. 不复用理由：P1 覆盖承诺门 4 项打磨、配置脱库、`ChoiceDeck` 9 键三态、`DiffReviewBasket` 三桶/保护区/过期拦截、`THbEdit` IME 状态与 `THbPendingEditGuard` 防串台，独立成夹具便于单独回归。
     3. 落位：本仓 Layout 顶层目录 `Tests` 下的 `Tests/Test.DeepBase.HB.SemanticsP1.pas`。
