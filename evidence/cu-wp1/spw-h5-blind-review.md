# SPW H5 Blind Review Receipt — CU-WP0 / CU-WP1 (V3.1)

- **Scope**: `3058e55bfd23e2702253d5411dde9471fbbd9baa..9a446c3e0c4b35b715f4cb09aad69173659558b9`
  - `05bd83f6b577a545ba9d504605f25589ddea6bd9` (`CU-WP0`): freeze V3.1 contract brief and 6 golden negative baselines
  - `4a906b65de147f350a2c8eed176fae9d82af4b72` (`CU-WP1`): 4 narrow units, JCS identity, dispatch ledger, Decisions #1/#2/#4
  - `9a446c3e0c4b35b715f4cb09aad69173659558b9` (`CU-WP1-SPW-H5-FIX`): remediation of Round-2 P1 findings and P2 items
- **Workorder SSOT**: `D:\_Progs\02Business\docs\WORKORDER_CU_V3_UNIFIED_CALIBRATION_BROKER_AND_PG_SYNC_20261222.md`
- **Worktree**: `D:\BCW\worktrees\deepbase-cu-wp1` (branch `feat/cu-wp0-wp1`)
- **`astra` / `*@hanbao-*` usage**: **0** (strictly prohibited and unused across all rounds)

## Review Rounds

| Round | Provider / Model | Status / Verdict | Thread Link |
|---|---|---|---|
| R1 | `codex` / `glm-5.4@zhipu` | Failed upstream (`503 Service Unavailable: Upstream rejected the health probe (401)`) | [SPW H5 Blind Review: CU-WP0/CU-WP1 (V3.1)](t3-thread://v2/2f545548-6bf9-4fff-adb0-11c9ce13273c/thread:delegated-task:command%3Amcp%3A1b79da37-9a8b-401c-908a-6e3ac4f3a043%3Adelegate-task%3Aspw-h5-cu-wp1-round1) |
| R2 | `codex` / `deepseek-v4.1-flash@code-free` | Completed — `VERDICT: FAIL` on `3058e55b..4a906b65` (P1 findings remediated in `9a446c3e`) | [SPW H5 Blind Review R2: CU-WP0/CU-WP1 (V3.1)](t3-thread://v2/2f545548-6bf9-4fff-adb0-11c9ce13273c/thread:delegated-task:command%3Amcp%3Adb058750-6850-45a5-a7f8-4206e11b444c%3Adelegate-task%3Aspw-h5-cu-wp1-round2) |
| R3 | `codex` / `deepseek-v4.1-flash@code-free` | Completed — **`VERDICT: PASS`** on `3058e55b..9a446c3e` (**0 P0, 0 P1, 15/15 items RESOLVED**) | [SPW H5 Blind Review R3 (Re-Check): CU-WP0/CU-WP1 (V3.1)](t3-thread://v2/2f545548-6bf9-4fff-adb0-11c9ce13273c/thread:delegated-task:command%3Amcp%3A754c787a-5e0c-4149-8643-df7523eb766e%3Adelegate-task%3Aspw-h5-cu-wp1-round3) |

## Round 3 Verification Summary (`VERDICT: PASS`)

- **Review mode**: strictly read-only in `D:\BCW\worktrees\deepbase-cu-wp1`; working tree clean.
- **P0 / P1 findings**: **0 P0, 0 P1**. No new regressions detected in `9a446c3e`.
- **15/15 items RESOLVED**:
  1. `BindingScopeKey` scoping + removed `publisher_ns` fallback (`Binding.pas:666-678, 797-799, 805, 818`; `Engine.pas:1327-1328, 1627-1628`)
  2. Atomic legacy schema migration, indexes created after migration (`ProfileStore.pas:338-440`)
  3. Mandatory `OwnerSid` & non-official `PublisherNs`; `gpsRevoked` reachable (`ProfileStore.pas:259-264, 823-828, 1023-1029`; `Binding.pas:561, 585`)
  4. `InstallPack` `user_self` verify + `(publisher_ns, slot_key)` watermarks (`ProfileStore.pas:597-604, 769-784, 1214-1224`)
  5. Default-on revocation enforcement early in `LocateCore` (`ProfileStore.pas:239`; `Engine.pas:1046-1052, 1539, 1556`)
  6. SID-scoped mutex + `LockFileEx` `.lock` (`DispatchLedger.pas:321-324, 352-384, 387-404`)
  7. `fencing_epoch` increment + stale-token rejection (`DispatchLedger.pas:736-819`)
  8. Clock rollback guard + expired-lease fencing in `TryEnterHumanPending` (`DispatchLedger.pas:646-675, 900-918`)
  9. `PRAGMA journal_mode=DELETE` on write; omitted on read (`DispatchLedger.pas:429-454`)
  10. UIA positive semantic identity fails closed (`CandidateProbe.pas:182-196`)
  11. `ProbeAllControls` populates `BindingGen` + `ExpectedTrustTier` (`CandidateProbe.pas:342-346`)
  12. Readback UIA empty -> `rboEmpty`; `try/except` -> `rboUnavailable` (`Readback.pas:392-424, 435-464`)
  13. Ledger P2s (`DispatchLedger.pas:1201-1210, 1241-1267, 1362-1370, 1392-1413, 1499-1510`)
  14. Tests & redlines: independent Python `cryptography` verification of `USER_SELF_ED25519_MANIFEST_PREFIXED_SIG` and `USER_SELF_ED25519_MANIFEST_RAW_SIG`; line counts (`Engine.pas=1857 < 1940`, `Calibration.pas=599 <= 600`, `ProfileStore.pas=1996 <= 2000`); UTF-8 BOM & 0 `U+FFFD`; zero test sabotage
  15. Refreshed `evidence/cu-wp1/*`: Runtime 13/13 0 warning, VCL direct 0 warning, DAG `finding_count=0`, i18n `RESULT OK`, `baseline-green` 6/6, `da001-negative` 69/69, `da003-webdom` 0 failed, `da004-websnap` 96/96, `dual-cli-concurrency` `fail=0`, HyperVTester Session-1 (`Into-R`) `62/62` passed (`errors=0 failures=0 ignored=0`)

## Pre-existing Non-Blocking Finding (Debt)

- `[P2]` `Features/DeepBase.Desktop.Actor.CandidateProbe.pas:189` — `TokenFoundIn(LCorpus, AControl.UiaAutomationId)` is tautological because `LCorpus` (lines 152-153) itself concatenates `AControl.UiaAutomationId`. Pre-existing in `4a906b65`, not introduced by `9a446c3e`. The R2 finding (empty/unavailable readback must fail closed) is resolved. Follow-up fix: search `AReadback.Text` (or `AMatchedOcrLabel + ' ' + AReadback.Text`) instead of `LCorpus`.
