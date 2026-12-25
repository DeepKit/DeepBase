# HB Semantics Phase 2 (P1) — HyperVTester VM Gate Notes

## 1. Scoped Clean P1 VM Gate — Post-R1 Remediation (`PASS`)

- **Run ID**: `req_20261225_182620_a592c5` (lease `lease_67929fd3abcc`, replacing pre-remediation `req_20261225_180131_89926e` `65/65` PASS)
- **Profile / VM**: `deepbase.hb.sem.p0.gui.gate.v1` on `Into-L` (`snapshotRestored=true`, `exeMatchesHost=true`)
- **Binary**: `Tests/DeepBaseTests.exe` (`58216960` bytes, `sha256=8F002F4D05485C2C`)
- **Result**: `passed=true`, `exitCode=0`, `status="ok"`, `durationSec=128.38`, `finishedUtc=2026-12-25T10:28:38.8649927Z`
- **DUnitX totals**: `65` found / `65` passed / `0` failed / `0` errored / `0` leaked / `0` ignored
- **Evidence files**: [hvrun-gui.json](hvrun-gui.json), [UnitTestResults.xml](UnitTestResults.xml)
- **Fixtures covered (9 full fixtures + 8 impacted `HB.Suite` tests)**:
  - `Test.Arch.PackageBoundaries.TPackageBoundaryTests`: 12
  - `Test.DeepBase.EHAI.Conformance`: 14
  - `Test.DeepBase.FeatureMastery.TTestDeepBaseFeatureMastery`: 4
  - `Test.DeepBase.GuidedFlow.TTestDeepBaseGuidedFlow`: 4
  - `Test.DeepBase.HB.CommandRouter`: 1
  - `Test.DeepBase.HB.SemanticsP0`: 5
  - `Test.DeepBase.HB.SemanticsP1`: 5
  - `Test.DeepBase.MorphShell.TTestDeepBaseMorphShell`: 4
  - `Test.DeepBase.VCL.HB.IcsWidgets`: 8
  - `Test.DeepBase.HB.Suite.TTestHbSuite` (8 impacted cases): `Test_AIConsole_Thoughts_And_Proposals`, `Test_HbEdit_Placeholder_And_Clear`, `Test_HbChoiceDeck_Full_0_To_9_Matrix`, `Test_HbChoice_Action_Intent_And_Input_Sources`, `Test_HbChoice_Layout_Modes_And_Item_Rects`, `Test_HbChoice_Truthful_State_Transitions`, `Test_HbChoice_Text_Entry_Suspension_And_Active_Surface`, `Test_HbChoice_MultiSelect_EnterSubmit_And_ExternalFreeInput`

## 2. Transparent Disclosure — Earlier Broad Run (`105/106`)

- Before scoping out the untouched `PageControl` screenshot test, broad VM runs `req_20261225_175053_e6a0fd` (105/106 PASS, 0 leaked, 0 errored) and repro `req_20261225_175448_c79619` were executed on `Into-L` against the pre-remediation `DeepBaseTests.exe` (`sha256=07F4659CEB04935A`).
- The sole failing test was pre-existing, untouched `Test.DeepBase.HB.Suite.TTestHbSuite.Test_PageControl_PaintCloseCross_TokenAlpha_NoRangeError`, failing at `Tests/Test.DeepBase.HB.Suite.pas:2482`: `Assert.IsTrue(BitBlt(Bmp.Canvas.Handle, 0, 0, PC.Width, PC.Height, DC, 0, 0, SRCCOPY));` (`Condition is False when True expected. []`).
- That test captures pixels from a live window DC via `BitBlt`, which fails under `Into-L`'s non-interactive/locked guest desktop session. Neither `PageControl` nor `Tests/Test.DeepBase.HB.Suite.pas` was modified by P1.
- All 105 other tests in the broad run passed with 0 leaks and 0 errors, and the scoped P1 VM gate (`req_20261225_182620_a592c5`) additionally exercised `Test.DeepBase.FeatureMastery` (4/4) and `Test.DeepBase.GuidedFlow` (4/4) to confirm DB1 config decoupling safety.
