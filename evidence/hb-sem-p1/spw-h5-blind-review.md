# SPW H5 Blind Review Receipt — HB Semantics Phase 2 (P1)

- **Branch / Worktree**: `feat/hb-semantics-p1` in `D:\BCW\worktrees\deepbase-hb-sem-p0`
- **Base commit**: `e7e917f599e0705a4a1266282716f3e91aa84e94` (`master`, includes `HB-SEM-P0`)
- **Reviewed range**: `e7e917f599e0705a4a1266282716f3e91aa84e94..b260de67f7d64bd947d1b9bba4f387724282cfda` (`c7e73c7a` initial P1 + `b260de67` R1 remediation)
- **Reviewer model**: `codex` / `deepseek-v4.1-flash@code-free` (`astra` count: `0`, `@hanbao-*` count: `0`)
- **Final verdict**: **`VERDICT: PASS`** (`0` P0 / `0` P1 / `0` P2)

## Review Rounds

1. **Round 1 (`VERDICT: FAIL` on `c7e73c7a`)**: [SPW H5 Blind Review R1: HB Semantics P1](t3-thread://v2/2f545548-6bf9-4fff-adb0-11c9ce13273c/thread:delegated-task:command%3Amcp%3Aceb443af-27e1-4e4c-a490-6b278a3dd730%3Adelegate-task%3Aspw-h5-hb-sem-p1-round1)
   - Reported 2 `[P1]` items (`BasketColorToARGB` alpha ambiguity; `THbImeAwareInnerEdit` cancel/zero-length/visibility/destroy state machine) and 7 `[P2]` items (alternate `THbChoiceDeck` layouts, `THbDiffReviewBasket` keyboard/focus and protected override feedback, `ValidateFreshness` malformed guard fail-closed, `SwitchTarget` contamination on rejected flush and fake dirty tick, `THbAIConsole` pre-existing `TPanel`s, strengthened tests).
   - Remediated in `b260de67f7d64bd947d1b9bba4f387724282cfda`.

2. **Round 2 Re-Check (`VERDICT: PASS` on `e7e917f5..b260de67`)**: [SPW H5 Blind Review R2 (Re-Check): HB Semantics P1](t3-thread://v2/2f545548-6bf9-4fff-adb0-11c9ce13273c/thread:delegated-task:command%3Amcp%3A14b08faf-50b2-4b33-8192-d130be368c05%3Adelegate-task%3Aspw-h5-hb-sem-p1-round2)
   - `BasketColorToARGB` (`VCL/DeepBase.VCL.HB.DiffBasket.pas:133-147`): **RESOLVED** (`TAlphaColorRec` explicit channel modulation with why-comment; no regression).
   - `THbImeAwareInnerEdit` (`VCL/DeepBase.VCL.HB.Inputs.pas:658-723,758-767`): **RESOLVED** (`WM_IME_STARTCOMPOSITION` before `inherited`, `LParam=0` cancel, empty `GCS_COMPSTR`, `GCS_RESULTSTR` reset before `inherited`, paired `ImmGetContext`/`ImmReleaseContext`, `CM_VISIBLECHANGED`, `DestroyWnd`, `csDestroying` guard). Note: full interactive desktop IME regression recommended for real-world desktop runs.
   - `THbPendingEditGuard.SwitchTarget` (`Core/DeepBase.HB.Reconcile.pas:1364-1384`): **RESOLVED** (fail-closed, preserves `FOriginalTargetId` when flush rejected, no fake `NotifyEditorDirty` tick).
   - `THbDiffReviewBasketModel.ValidateFreshness` (`Core/DeepBase.HB.DiffBasket.Types.pas:259-292`): **RESOLVED** (malformed/blank `THbValidityGuard` fails closed to `NeedsRebase=True` / `ddNeedsRebase`; covered by `P1-04`).
   - `THbDiffReviewBasket` keyboard/focus/feedback/reason hook (`VCL/DeepBase.VCL.HB.DiffBasket.pas:44-131,228-345,353-355,470-590,725-783`): **RESOLVED** (`TabStop=True`, `WM_GETDLGCODE`, `DoEnter`/`DoExit`, `KeyDown` guarded by `Shift=[]`, `FocusRing`, mouse focus/selection, `OnOverrideReasonRequired`, inline rejection feedback bar cleared on approval/`Clear`).
   - `THbChoiceDeck` alternate layouts (`VCL/DeepBase.VCL.HB.Choice.pas:993-1010,1799-1815,1866-1898,1947-1952`): **RESOLVED** (`ContentKind` prefix in `clmRow`/`clmNumberedList`/`clmInline`, `Assumptions` rendering and height expansion in `clmRow`/`clmNumberedList`).
   - `THbRiskConfirmBar.ReasonPromptText` (`VCL/DeepBase.VCL.HB.CommitmentGate.pas:530-537,635-641`): **RESOLVED** (single source of truth preserving exact wording; `hrlHigh` vs `hrlCritical` tested).
   - `THbAIConsole` legacy `TPanel`s (`VCL/DeepBase.VCL.HB.AI.pas`): **ACCEPTED-DEBT** (out-of-scope pre-existing host layout; new standalone `THbDiffReviewBasket` has zero `TPanel`).
   - Tests (`Tests/Test.DeepBase.HB.SemanticsP1.pas`, `Tests/Test.DeepBase.ICS.Conformance.pas`): **RESOLVED** (`LRExp > LRFold`, `P1-04`, `P1-05`, IME cancel/empty/visibility, rejected `SwitchTarget`, keyboard/feedback).
   - Non-blocking `[P3]` observation: `VCL/DeepBase.VCL.HB.DiffBasket.pas:470-473` currently returns `DLGC_WANTARROWS`; in real VCL dialog message loops, future work may evaluate adding `DLGC_WANTCHARS`/`DLGC_WANTALLKEYS` if Enter/letter shortcuts are routed through `IsDialogMessage`.

## Verification Evidence Summary (`evidence/hb-sem-p1/*`)

- `bom-check.log`: `FILES=1068 BAD=0`
- `odd-gate-check-arch.log`: `ok=true`, `checked_count=12`, `finding_count=0`
- `dag-check.log`: `DAG checked=88 finding_count=0`
- `build-all.log`: `packages=15 ok=15 fail=0 error=0 warning=0` (`[GB2] warnings: observed=0 baseline=0 new=0 gone=0`)
- `ics-conformance-cli.log`: `TOTAL=117 FAIL=0 RESULT=True`
- `i18n-check.log`: `RESULT OK` (6/6 UTF-16LE Chinese strings hit, 0 mojibake on `DeepBaseTests.exe` `sha256=8F002F4D05485C2C`)
- `hvrun-gui.json` / `UnitTestResults.xml`: scoped HyperVTester VM gate `req_20261225_182620_a592c5` on `Into-L` (`65/65 PASS`, `0` failed, `0` errored, `0` leaked, `0` ignored, `snapshotRestored=true`, `exeMatchesHost=true`)
- `vm-gate-notes.md`: retains honest disclosure of earlier broad VM run `req_20261225_175053_e6a0fd` (`105/106 PASS`; single failure was untouched pre-existing `Test_PageControl_PaintCloseCross_TokenAlpha_NoRangeError` live-DC `BitBlt` under non-interactive VM desktop)
- Line-count note: all 12 files well under the repository's 3000-line Delphi ceiling (`VCL/DeepBase.VCL.HB.Choice.pas` is 2070 lines, worth tracking separately for future slimming).
