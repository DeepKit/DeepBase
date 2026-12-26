# Contract Brief — DeepBase Final Polish & Historical Debt Closeout

- **Base commit**: `5622dd594f33dc04bc11441ddb38b398f659c1b0` (`master`)
- **Worktree**: `D:\BCW\worktrees\deepbase-final-polish` (branch `feat/deepbase-final-polish`)
- **Main repo untouched**: `D:\_Progs\02Business\DeepBase`

## 7 Items in Scope (No New Production Files — Pure In-Place Closure)

1. **Colleague P2 pure-RTL semantic types** (`Core/DeepBase.HB.Semantics.Types.pas`):
   - `THbDetailLevel` (`hdlCompact`, `hdlStandard`, `hdlDetailed`) + `HbDetailLevelToLabel`
   - `THbInterruptPolicy` (`hipNever`, `hipSilentCue`, `hipSoftBanner`, `hipRequireAck`) + `HbInterruptPolicyAllowsPrompt`
   - `THbFocusAnchor` (`IsValid`, `ShouldReturnOnEscape`)
   - `THbResumeRef` (pure data record interoperating with `TIcsResumeAnchor`)
   - `THbProgressValue` (indeterminate `-1` and clamped determinate `0..100`)
2. **WebView2 `AcceleratorKeyPressed` & Esc deterministic focus return** (`VCL/DeepBase.VCL.HB.WebViewHost.pas`):
   - `ICoreWebView2AcceleratorKeyPressedEventHandler` subscribe/unsubscribe paired with `CloseController`
   - `FocusAnchor`, `FocusReturnTarget` (`FreeNotification`-safe), `OnAcceleratorKey`, `DispatchAcceleratorKey`
3. **Close `DEBT-20261221-ENVHASH-TITLE-CHURN`** (`Features/DeepBase.Desktop.Actor.Types.pas` + `Engine.pas`):
   - Preserve legacy `ComputeHash` 100% unchanged
   - Add `ComputeStableIdentityHash` (excludes volatile `Title`)
   - Add opt-in `TGuiActionEngine.IgnoreVolatileTitleChurn` (default `False`)
4. **Close `DEBT-20261204-DOCK-FMX-PLACEHOLDER`** (`FMX/DeepBase.FMX.HB.Dock.pas`):
   - Upgrade `THbFmxDockPanel` + add model-driven `THbFmxDockSite` over `THbDockLayoutModel` & `IHbDockPanelContent`
5. **Eliminate all 12 legacy `TPanel`s in `THbAIConsole`** (`VCL/DeepBase.VCL.HB.AI.pas`):
   - Drop `Vcl.ExtCtrls`; replace all 12 `TPanel`s with GDI+ `THbSurfaceContainer`
6. **Polish `DiffBasket` dialog keys, slim `Choice.pas < 2000` lines, stabilize `PageControl` VM test**:
   - `VCL/DeepBase.VCL.HB.DiffBasket.pas`: `DLGC_WANTARROWS or DLGC_WANTCHARS or DLGC_WANTALLKEYS`
   - `VCL/DeepBase.VCL.HB.Choice.pas`: reuse `THbGdiPlusScratchpad.Pen(...)` to eliminate per-frame `TGPPen.Create` blocks and slim below 2000 lines
   - `Tests/Test.DeepBase.HB.Suite.pas`: use `PC.PaintTo(Bmp.Canvas.Handle, 0, 0)` instead of live desktop `BitBlt`
7. **Tests & `docs/debt.md` append-only closeout**:
   - Extend `Test.DeepBase.HB.SemanticsP1.pas`, `Test.DeepBase.HB.WebViewHost.pas`, `Test.DeepBase.FMX.pas`, `Test.DeepBase.Desktop.Wp7c.pas`, `Test.DeepBase.ICS.Conformance.pas` (`P2-01`, `P2-02`)
   - Append `CLOSED` notes for `DEBT-20261204-DOCK-FMX-PLACEHOLDER` and `DEBT-20261221-ENVHASH-TITLE-CHURN` in `docs/debt.md`
