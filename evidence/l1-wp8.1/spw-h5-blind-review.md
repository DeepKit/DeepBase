# SPW H5 Blind Review Receipt — L1-WP8.1

- **Scope**: `57026eb68a35603b7c1f7a32644cee00f53d309c..0c0f8bafdab1d62966755d20e50ecb1ca41369b0`
  - `0d160ba89d263bdeefa479e3f1841cbe1952281c` (`L1-WP8.1`): P0 subtree-scoped `EngineChanges` & `EngineComputeReconcileScope` (`ClassifyParentLocked`), P1-1 `ScanTree` metadata round-trip, P1-2 `PolicyDigest` cursor round-trip (Delphi + Python + guide), unit/RPC/Python/VM gate tests & `evidence/l1-wp8.1/*`
  - `0c0f8bafdab1d62966755d20e50ecb1ca41369b0` (`L1-WP8.1-R2`): `ClassifyParentLocked` invariant documentation + mixed live/tombstone chains & deleted-outside-subtree test + R1 P2 5-area edge-case matrix + refreshed `evidence/l1-wp8.1/*`
- **Worktree**: `D:\BCW\worktrees\deepbase-l1-wp9` (branch `feat/l1-wp9`)
- **`astra` / `*@hanbao-*` usage**: **0** (strictly prohibited and unused)

## Review Rounds

| Round | Provider / Model | Status / Verdict | Thread Link |
|---|---|---|---|
| R1 | `codex` / `deepseek-v4.1-flash@code-free` | Completed — `VERDICT: FAIL` (2 `[P1]` + 1 `[P2]`) on `57026eb6..0d160ba8` | [SPW H5 Blind Review R1: L1-WP8.1](t3-thread://v2/2f545548-6bf9-4fff-adb0-11c9ce13273c/thread:delegated-task:command%3Amcp%3A04232126-c793-4453-99f3-8d43f87078d6%3Adelegate-task%3Aspw-h5-l1-wp81-round1) |
| R2 | `codex` / `qwen3.8-flash-next@code-free` | Failed upstream — HTTP `503 Service Unavailable` (`free_pair_cooldown`, did not complete) | [SPW H5 Blind Review R2 (Re-Check): L1-WP8.1](t3-thread://v2/2f545548-6bf9-4fff-adb0-11c9ce13273c/thread:delegated-task:command%3Amcp%3A29b2d8cc-cbba-4af4-a962-e67d3af40776%3Adelegate-task%3Aspw-h5-l1-wp81-round2) |
| R2b | `codex` / `deepseek-v4.1-flash@code-free` | Completed — **`VERDICT: PASS`** (**0 P0, 0 P1, 0 P2, 6/6 checklist items PASS**) on `57026eb6..0c0f8baf` | [SPW H5 Blind Review R2b (Re-Check): L1-WP8.1](t3-thread://v2/2f545548-6bf9-4fff-adb0-11c9ce13273c/thread:delegated-task:command%3Amcp%3A29b2d8cc-cbba-4af4-a962-e67d3af40776%3Adelegate-task%3Aspw-h5-l1-wp81-round2b) |

## R1 Findings Disposition

- **R1 Finding #1 (`[P1]` `Tools/IndexService/IndexSvc.Queries.pas:666-755` — `NearestLiveIdx` on mixed live/tombstone chains)** — **RESOLVED (accepted)**: The inductive loop invariant holds (`UsedTombstone=False` preserves the live path from `NearestLiveIdx` up to `Cur`; `UsedTombstone=True` resets `NearestLiveIdx := Cur` to the parent endpoint). Reaching `RootIdx` guarantees the deepest node with an unbroken live chain to `RootIdx`. Verified by `Tests/Test.DeepBase.FS.IndexEngine.pas:680-804` (Cases 1, 2, 2b, 3) and `vm-tests.xml:48` / `fs-index-tests.log` (47/47).
- **R1 Finding #2 (`[P1]` `Tools/IndexService/IndexSvc.Queries.pas:666-755` — `psProvablyOutside` on missing edge / cycle / `Depth>=64`)** — **REBUTTAL ACCEPTED**: Returning `psProvablyOutside` on an unlinked node, cycle, or `Depth>=64` would cause `EngineChanges` to skip via `Continue` (`IndexSvc.Queries.pas:1009-1010`) and advance `Result.Cursor.Seq := LEndSeq` (`1063-1064`) past inside-subtree mutations with `ResyncRequired=False` (silent sync data loss), violating the frozen spec. Keeping `psUnknown` flows to fail-closed `ResyncRequired := True; Break` (`998-1006`, `779-785`). Deleted outside subtrees retain tombstone parent edges (`RemoveEdgeLocked`, `IndexSvc.Engine.pas:787-799`), so they still reach `VolRootIdx` and stay `psProvablyOutside` with 0 ACL calls (`Tests/Test.DeepBase.FS.IndexEngine.pas:729-739`); unlinked orphans fail closed (`891-903`).
- **R1 Finding #3 (`[P2]` 5 missing test cases)** — **RESOLVED**: `Tests/Test.DeepBase.FS.IndexEngine.pas:806-907` covers (a) volume-root `Z:\` query (`835-846`), (b) `Entry.Ambiguous=True` fail-closed (`867-877`), (c) zero-zero parents fail-closed (`879-889`), (d) `ckMetaChange` on `LRootId` does not set `RootIdentityChanged` (`848-865`), and (e) single ACL call with `NearestLiveIdx = OrigParentIdx` (`846`, `Checker.CallCount = 1`). Both new tests show `Success` in `vm-tests.xml:48-49`.

## Checklist Verification Summary (6/6 PASS)

1. **Git hygiene** — PASS: `git status --porcelain=v1` clean; `rev-list --merges --count 57026eb6..0c0f8baf` = `0`; only 2 linear commits (`0d160ba8`, `0c0f8baf`), scoped strictly to WP8.1 + 11 evidence files.
2. **P0 engine (`Tools/IndexService/IndexSvc.Queries.pas`)** — PASS: `ckOverflow` (`957-962`); `LRootOrAncChanged` excludes `ckMetaChange` (`969-972`); `ClassifyParentLocked` (`666-755`); `EngineComputeReconcileScope` (`757-807`); zero-ACL outside `Continue` (`1009-1010`); `VerifyInsideSide` (`828-889`) has no `Result` shadowing; `crAuthRetryExhausted` -> `ResyncRequired` (`1027-1028`, `1044-1045`); cross-boundary move test (`578-633`).
3. **P1-1 `ScanTree` metadata round-trip** — PASS: `Tools/IndexService/IndexSvc.RpcServer.pas:489-506` emits all fields incl. `attributes`, `meta_available`; `Features/DeepBase.FS.IndexClient.pas:619-641` parses `parent_file_id`, `is_reparse`, `is_cloud`, `attributes`, `end_of_file`/`allocation_size`/`last_write_utc`, `meta_available` (with `end_of_file` fallback at `640-641`); `Tests/Test.DeepBase.FS.IndexClient.pas:242-377` asserts round-trip.
4. **P1-2 `PolicyDigest` cursor round-trip** — PASS: `Core/DeepBase.FS.IndexContract.pas:330,696`; `IndexSvc.Queries.pas:906` compares `Req.Cursor.PolicyDigest <> Req.PolicyDigest`; `IndexClient.pas:701`; `RpcServer.pas:560-561`; `Tools/IndexService/deepindex_client.py:552-566`; `docs/GUIDE_FS_INDEX_DOWNSTREAM_INTEGRATION_20261222.md:166-168,197,340-341`.
5. **Code quality & anti-cheat** — PASS: all touched `.pas`/`.dpr` are pure ASCII (`nonAsciiBytes=0`, `U+FFFD=False`); `bom-check.log` `FILES=1062 BAD=0`; line counts match `line-counts.txt` (`Queries 1315`, `IndexEngine 909`, `RpcServer 815`, `IndexClient 864`, `IndexContract 1252`); zero `if False:` / `Ignore` / `skip` / `# type: ignore` in added test lines.
6. **Evidence consistency (11 files)** — PASS: `bom-check.log`, `dag-check.log` (`DAG checked=85 finding_count=0`), `build-index-service.log` (`CLOSURE_OK=True`, `0 warnings`), `build-all.log` (`packages=15 ok=15 fail=0 error=0 warning=0`, `[GB2] observed=0 baseline=0 new=0 gone=0`), `line-counts.txt`, `python-interop.log` (4/4 OK), `fs-index-tests.log` (47/47), `fsindex-gate-out.txt`, `hvrun-fsindex.json` (`passed=true`, `exeMatchesHost=true`, `vm=Into-R`), `vm-tests.xml` (47/47), `odd-gate-check-arch.log` (`checked_count=2`, `finding_count=0`). `git diff 0d160ba8..0c0f8baf` confirms R2 changed only comment lines in `IndexSvc.Queries.pas` and tests, so `build-all.log`/`dag-check.log` recorded at `0d160ba8` remain valid.

## Remaining Findings

None (`[P0]` / `[P1]` / `[P2]` = 0).
