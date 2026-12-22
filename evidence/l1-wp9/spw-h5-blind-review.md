# SPW H5 Blind Review Receipt — L1-WP9 (L1-WP9A + L1-WP9B)

- **Scope**: `9b9c3161f1b99e0a49e3d29680c352a4240a1aed..2c83cc0c`
  - `391e9a1e` (`L1-WP9A`): CalibrationBar in-situ no-`Items[0]`-fallback + `RegisterHotKey` failure red alert + `CandidateProbe` non-tautological UIA check + `IndexSvc.Visibility` removal of `IsSystemBypassForTests` + regression tests
  - `2c83cc0c` (`L1-WP9B`): Clear 7 pre-existing FMX warnings (`DEBT-20261222-FMX-PROFILE-ALL-WARNINGS`), `build_packages_win64.ps1` sibling `.rc -> .res` compile for `{$R *.res}`, `docs/debt.md` close note, and `evidence/l1-wp9/*`
- **Worktree**: `D:\BCW\worktrees\deepbase-l1-wp9` (branch `feat/l1-wp9`)
- **`astra` / `*@hanbao-*` usage**: **0** (strictly prohibited and unused)

## Review Round

| Round | Provider / Model | Status / Verdict | Thread Link |
|---|---|---|---|
| R1 | `codex` / `deepseek-v4.1-flash@code-free` | Completed — **`VERDICT: PASS`** (**0 P0, 0 P1, 5/5 checklist items PASS**, 3 non-blocking P2 notes) | [SPW H5 Blind Review R1: L1-WP9 (WP9A+WP9B)](t3-thread://v2/2f545548-6bf9-4fff-adb0-11c9ce13273c/thread:delegated-task:command%3Amcp%3A17f2c619-133e-40d5-b721-c1b7ff8ae121%3Adelegate-task%3Aspw-h5-l1-wp9-round1) |

## Checklist Verification Summary (5/5 PASS)

1. **`VCL/DeepBase.VCL.HB.CalibrationBar.pas`** — PASS: `THbCalibrationMode = (cmInSitu, cmAuthoring)` defaults to `cmInSitu`; `TriggerHoverProbe('')` never falls back to `Items[0]` in `cmInSitu`; `RegisterHotKey` failure surfaced in red without crashing or swallowing; `IHbCalibrationController` (6 methods & GUID) and VM records unchanged; 678/700 lines; UTF-8 BOM preserved; zero `DeepBase.Desktop.Actor.*`/`TPanel`/`TStatusBar`/`TStringGrid`; zero GDI+ leaks.
2. **`Features/DeepBase.Desktop.Actor.CandidateProbe.pas`** — PASS: self-inclusive `LCorpus` tautology removed; `LObserved` built only from `AMatchedOcrLabel` and verified `rboOk` non-empty `AReadback.Text`; UIA branch fails closed; `Tests/Test.DeepBase.Desktop.CuWp1.pas:962-988` exercises negative mismatch, positive readback, positive OCR+readback, and negative unavailable readback (`Success` in `UnitTestResults.xml`).
3. **`Tools/IndexService/IndexSvc.Visibility.pas` & `Tests/Test.DeepBase.FS.IndexEngine.pas`** — PASS: `git grep IsSystemBypassForTests` returns 0 hits; production `TWin32ReparseSafeVisibilityChecker` fails closed; bypass moved to test-only `TTestBypassVisibilityChecker`; `fs-index-tests.log` 40/40 PASS (0 failed, 0 leaked); `build-index-service.log` `CLOSURE_OK=True` (0 warnings).
4. **FMX 7 warnings & `Scripts/build_packages_win64.ps1`** — PASS: `FormControls.pas:517-522` (2x `W1036`), `Platform.pas:133` & `Theme.pas:92` (2x `W1010` via `reintroduce`), `HotkeyEditor.pas:507-535,627-641,688-741` (3x `W1000` migrated to `TDialogService.MessageDialog` with `mbNo`/`mbNo`/`mbCancel` defaults); `build_packages_win64.ps1:269-291` compiles `.rc -> .res` via `brcc32.exe` fail-fast (`.res` gitignored); `docs/debt.md:382` append-only `CLOSED`; `build-all.log` `packages=15 ok=15 fail=0 error=0 warning=0`, `[GB2] observed=0 baseline=0 new=0 gone=0`.
5. **History, hygiene & evidence** — PASS: `rev-list --merges --count 9b9c3161..2c83cc0c == 0`; clean working tree; `bom-check.log` `FILES=1062 BAD=0`; `dag-check.log` `DAG checked=85 finding_count=0`; `odd-gate-check-arch.log` `ok=true, checked_count=10, finding_count=0`; `i18n-check.log` `RESULT OK`; `hvrun-session1.json` `passed=true, exitCode=0, snapshotRestored=true, exeMatchesHost=true`; `UnitTestResults.xml` `total="112" errors="0" failures="0" ignored="0"` (includes new `Wp7e`, `CuWp1`, and 70 FMX tests); zero banned test-sabotage tokens.

## Non-Blocking P2 Notes (Follow-up Debt)

- `[P2]` `VCL/DeepBase.VCL.HB.CalibrationBar.pas:465`: Direct retry call to `RegisterHoverHotkey` succeeding clears `FHotkeyAlertActive`/`FHotkeyAlertText` without resetting `FStatusText` if it still holds the old alert string (normal UI paths overwrite `FStatusText`).
- `[P2]` `VCL/DeepBase.VCL.HB.CalibrationBar.pas:662-670`: Alert paint branch renders `FStatusText` in red when `FHotkeyAlertActive=True`; if a hover probe overwrites `FStatusText` while hotkey alert remains active, the probe message displays in red alert style. Follow-up: render `FHotkeyAlertText` in the alert branch.
- `[P2]` `FMX/DeepBase.FMX.HotkeyEditor.pas:707-740`: Async `TDialogService.MessageDialog` callbacks capture `Self`/`FHotkeys` (matches existing `DeepBase.FMX.LogListView.pas:354` pattern); optional future hardening via cancellation token or `FreeNotification`.
