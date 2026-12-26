# SPW H5 Cross-Family Blind Review — DeepBase Final Polish

- **Verdict**: `VERDICT: PASS` (0 P0, 0 P1, 4 P2 minor/advisory)
- **Reviewer**: `codex` / `deepseek-v4.1-flash@code-free` (`astra` / `*@hanbao-*` usage: `0`)
- **Review Thread**: [SPW H5 Blind Review R1: DeepBase Final Polish](t3-thread://v2/2f545548-6bf9-4fff-adb0-11c9ce13273c/thread:delegated-task:command%3Amcp%3Ae850d039-534e-4d41-b718-dcd922278156%3Adelegate-task%3Aspw-h5-final-polish-round1)
- **Reviewed Range**: `5622dd594f33dc04bc11441ddb38b398f659c1b0..f2c2b03376c45f5c706adf26061702959b470921`
- **Worktree**: `D:\BCW\worktrees\deepbase-final-polish` (branch `feat/deepbase-final-polish`)
- **Review Mode**: Strictly read-only

## Findings (All P2 Minor / Advisory)

1. **P2 (Fixed in closeout commit)** — `docs/debt.md:368` cited `Test_Wp7c_IgnoreVolatileTitleChurn_PreservesLegacyAndBlocksRealDrift`, while the real test method in `Tests/Test.DeepBase.Desktop.Wp7c.pas` is `Test_Wp7c_TitleChurnOptIn_PreservesLegacyAndBlocksRealDrift`. Fixed in `docs/debt.md`.
2. **P2 (Non-blocking advisory)** — `FMX/DeepBase.FMX.HB.Dock.pas:263-275`: `DockPanel` overwrites `FPanels` when two distinct `THbFmxDockPanel` instances share an `InstanceId`. Guarding against colliding distinct instances is recommended if external callers ever supply duplicate IDs.
3. **P2 (Non-blocking advisory)** — `VCL/DeepBase.VCL.HB.AI.pas:161-173`: `THbSurfaceContainer.Paint` fills using `Width`/`Height` without clipping to `Canvas.ClipRect` (matching existing HB opaque surface pattern).
4. **P2 (Non-blocking advisory)** — `VCL/DeepBase.VCL.HB.DiffBasket.pas:473`: `WMGetDlgCode` includes `DLGC_WANTALLKEYS` alongside arrows/chars; verify Tab/Alt traversal if embedded inside a modal dialog in future integrations.

## Checked Areas Summary (10 / 10)

1. `Core/DeepBase.HB.Semantics.Types.pas` — Pure-RTL types, nil/empty-safe, presentation redaction preserved, zero DAG cycle.
2. `VCL/DeepBase.VCL.HB.WebViewHost.pas` — `FocusAnchor`, `FocusReturnTarget` `FreeNotification`, deterministic Esc return, accelerator handler subscribe/unsubscribe/detach ordering verified.
3. `Features/DeepBase.Desktop.Actor.Types.pas` & `Engine.pas` — Legacy `ComputeHash` untouched; `ComputeStableIdentityHash` drops only volatile `Title`; `IgnoreVolatileTitleChurn` defaults `False`; both `EnvDriftHash` call sites preserve drift gating.
4. `FMX/DeepBase.FMX.HB.Dock.pas` — Model-driven `THbFmxDockSite` delegates tree invariants & JSON round-trip to `THbDockLayoutModel`; vetoable close and deterministic teardown verified (with P2 #2 advisory).
5. `VCL/DeepBase.VCL.HB.AI.pas` — Zero `Vcl.ExtCtrls` / `TPanel` usage; 12 panels replaced with GDI+ `THbSurfaceContainer`; public API and `FDiffBasket` preserved.
6. `VCL/DeepBase.VCL.HB.DiffBasket.pas` — `WMGetDlgCode` flags verified (with P2 #4 advisory).
7. `VCL/DeepBase.VCL.HB.Choice.pas` — Scratchpad borrow-only reuse verified safe; shared `StringFormat` unmutated; file reduced below 2000 lines (`1987`).
8. `Tests/Test.DeepBase.HB.Suite.pas` — `PaintTo` executes real `THbPageControl.Paint` offscreen; line count reduced (`3048 -> 3043`).
9. Tests (`SemanticsP1`, `WebViewHost`, `FMX`, `Desktop.Wp7c`, `ICS.Conformance`) — Genuine deterministic assertions, zero anti-cheat tokens, archived XML shows 211/211 success with 0 failed/errored/leaked/ignored.
10. `docs/debt.md` & `evidence/final-polish/*` — Append-only debt notes preserved; evidence consistent with HEAD (15/15 packages 0 warnings, 119/119 ICS CLI, 69/69 DA001 CLI, i18n OK, VM gate 211/211, `exeMatchesHost=true`, `snapshotRestored=true`, BOM `BAD=0`, DAG `[]`). P2 #1 typo corrected in closeout commit.
