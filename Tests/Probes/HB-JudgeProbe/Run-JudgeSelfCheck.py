"""WO-20261018-HB-JUDGE-001 R14 - self-check of the verification entry.

Two kinds of case, labelled so they cannot be confused:

  [UNIT]   pure checks of the entry's own protocol helpers.
  [NATIVE] real children through the entry's own invoke_proc; every one of
           these stage records is FINALIZED on disk, never left as a
           provisional PASS.

The original 24 checks keep their IDs. R14 adds:
  - the "3 lines claiming 140" control on the normal and the mutant side;
  - the old lost_* field contract must be absent;
  - final classification written to record.json;
  - GUI desktop positive/negative through the same native boundary.

The desktop probe is built with the compiler supplied by the caller. No case
in this file re-implements a process runner.
"""

from __future__ import annotations

import argparse
import json
import sys
import tempfile
import traceback
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from run_judge_verification import (  # noqa: E402
    DESKTOP_DEFAULT,
    build_desktop_probe,
    classify_entry,
    finalize_record,
    invoke_proc,
    mutant_delta,
    normalise,
    parse_results,
    read_text,
    readback_desktop,
    sha256_file,
    utcnow,
    validate_run,
)

PY = sys.executable
SUMMARY = r"TOTAL=(\d+) FAIL=(\d+)"
ORIGINAL_IDS = [
    "normalise.c0000142", "normalise.c0000005", "normalise.c000013a",
    "native.c0000142", "native.c0000005",
    "raw.cp936-stdout", "raw.cp936-stderr", "raw.byte-count-is-file-size",
    "launch.failure-recorded", "launch.failure-reason",
    "launch.failure-record-on-disk",
    "timeout.bounded", "timeout.classified",
    "success.clean", "reject.false-green", "reject.zero-items",
    "reject.no-summary", "reject.fail-then-pass",
    "mutant.accept-valid-migration", "mutant.reject-duplicate-verdicts",
    "mutant.reject-truncated", "mutant.reject-liar", "mutant.reject-unrelated",
    "mutant.reject-crash",
]

# R13-B: ntdll!RtlExitUserProcess is the real NTSTATUS path; kernel32 does not
# export it.
NATIVE_EXIT_TEMPLATE = (
    "import ctypes; "
    "ntdll = ctypes.WinDLL('ntdll'); "
    "ntdll.RtlExitUserProcess(ctypes.c_uint(0x{code:08X}))"
)


class Checker:
    def __init__(self) -> None:
        self.total = 0
        self.failed = 0
        self.lines: list[str] = []
        self.ids: dict[str, str] = {}

    def check(self, kind: str, cid: str, ok: bool, detail: str = "") -> None:
        self.total += 1
        if not ok:
            self.failed += 1
        tag = "PASS" if ok else "FAIL"
        self.ids[cid] = tag
        line = f"[{tag}] ({kind}) {cid}" + (f"  {detail}" if detail else "")
        print(line)
        self.lines.append(line)


def finalize_from_text(ck: Checker, rec: dict, out_dir: Path,
                       summary: str) -> tuple[dict, dict, str]:
    text = read_text(out_dir / "stdout.raw.bin")
    parsed = parse_results(text, summary)
    validation = validate_run(rec, parsed)
    classification = classify_entry(rec, parsed, validation, "selfcheck")
    finalize_record(rec, out_dir, classification)
    return parsed, validation, classification


def make_entry(pass_ids, fail_ids, total=None, declared_fail=None,
               result=None, exit_code=0, classification=None) -> dict:
    lines = [f"[PASS] {i}" for i in pass_ids]
    lines += [f"[FAIL] {i} | injected" for i in fail_ids]
    if total is None:
        total = len(lines)
    if declared_fail is None:
        declared_fail = len(fail_ids)
    if result is None:
        result = "FAIL" if fail_ids else "PASS"
    lines += [f"TOTAL={total} FAIL={declared_fail}", f"RESULT: {result}"]
    text = "\r\n".join(lines) + "\r\n"
    parsed = parse_results(text, SUMMARY)
    rec = {"process_started": True, "execution_status": "EXITED",
           "timed_out": False, "exit_unsigned": exit_code}
    validation = validate_run(rec, parsed)
    return {
        "schema": "hb-judge-entry-result/v1", "entry": "selfcheck-unit",
        "role": "selfcheck", "build": {}, "run": rec, "parsed": parsed,
        "validation": validation,
        "classification": classification or classify_entry(
            rec, parsed, validation, "selfcheck"),
    }


def make_custom_entry(text: str, summary_pattern: str = SUMMARY,
                      exit_code: int = 0) -> dict:
    parsed = parse_results(text, summary_pattern)
    rec = {"process_started": True, "execution_status": "EXITED",
           "timed_out": False, "exit_unsigned": exit_code}
    validation = validate_run(rec, parsed)
    return {
        "parsed": parsed,
        "validation": validation,
        "classification": classify_entry(rec, parsed, validation, "selfcheck"),
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--compiler", required=True)
    parser.add_argument("--source-root", default=None)
    parser.add_argument("--out", default=None)
    args = parser.parse_args()

    source_root = Path(args.source_root).resolve() if args.source_root else \
        Path(__file__).resolve().parents[3]
    out_dir = Path(args.out).resolve() if args.out else \
        Path(tempfile.mkdtemp(prefix="judge-selfcheck-"))
    out_dir.mkdir(parents=True, exist_ok=True)
    root = out_dir / "cases"
    root.mkdir(parents=True, exist_ok=True)
    ck = Checker()
    final_records: list[Path] = []
    result: dict = {
        "schema": "hb-judge-selfcheck-result/v1",
        "tool_sha256": sha256_file(Path(__file__).resolve()),
        "compiler": {"path": args.compiler,
                     "sha256": sha256_file(Path(args.compiler))
                     if Path(args.compiler).is_file() else ""},
        "source_root": str(source_root),
        "workdir": str(root),
        "utc_start": utcnow(),
        "utc_end": None,
        "total": 0,
        "fail": 0,
        "original_24": {},
        "desktop": {},
        "not_verified": [
            "Offline synthetic provider only; this self-check tests the "
            "verification entry, not product behavior or model quality.",
            "Desktop readback proves station/desktop attachment; it does not "
            "exercise a real window, DPI, focus, or a product entry.",
        ],
        "result": "FAIL",
        "script_error": None,
    }

    print(f"workdir : {root}")
    print(f"compiler: {args.compiler}")

    try:
        # ---------------- [UNIT] status normalisation ---------------------
        ck.check("UNIT", "normalise.c0000142",
                 normalise(-1073741502) == 0xC0000142,
                 f"got {hex(normalise(-1073741502))}")
        ck.check("UNIT", "normalise.c0000005",
                 normalise(-1073741819) == 0xC0000005,
                 f"got {hex(normalise(-1073741819))}")
        ck.check("UNIT", "normalise.c000013a",
                 normalise(-1073741510) == 0xC000013A,
                 f"got {hex(normalise(-1073741510))}")

        # ---------------- [NATIVE] genuine native exit statuses -----------
        out = root / "native-c0000142"
        rec = invoke_proc("native-c0000142",
                          [PY, "-c", NATIVE_EXIT_TEMPLATE.format(
                              code=0xC0000142)], root, out, 60)
        _, _, got = finalize_from_text(ck, rec, out, SUMMARY)
        final_records.append(out / "record.json")
        ck.check("NATIVE", "native.c0000142", got == "NATIVE_EXCEPTION",
                 "exit=%#010x -> %s" % (rec["exit_unsigned"], got))

        out = root / "native-c0000005"
        rec = invoke_proc("native-c0000005",
                          [PY, "-c", NATIVE_EXIT_TEMPLATE.format(
                              code=0xC0000005)], root, out, 60)
        _, _, got = finalize_from_text(ck, rec, out, SUMMARY)
        final_records.append(out / "record.json")
        ck.check("NATIVE", "native.c0000005", got == "NATIVE_EXCEPTION",
                 "exit=%#010x -> %s" % (rec["exit_unsigned"], got))

        # ---------------- [NATIVE] raw bytes survive the boundary --------
        out = root / "raw-cp936"
        rec = invoke_proc(
            "raw-cp936",
            [PY, "-c", "import sys; "
             "sys.stdout.buffer.write(b'\\xbf\\xd8\\xd6\\xc6\\r\\n'); "
             "sys.stdout.buffer.flush(); "
             "sys.stderr.buffer.write(b'\\xbf\\xd8\\xd6\\xc6\\r\\n'); "
             "sys.stderr.buffer.flush()"], root, out, 60)
        finalize_record(rec, out, "TRANSPORT_ONLY")
        final_records.append(out / "record.json")
        out_raw = out / "stdout.raw.bin"
        err_raw = out / "stderr.raw.bin"
        needle = b"\xbf\xd8\xd6\xc6\r\n"
        ck.check("NATIVE", "raw.cp936-stdout", out_raw.read_bytes() == needle,
                 f"{out_raw.read_bytes()!r}")
        ck.check("NATIVE", "raw.cp936-stderr", err_raw.read_bytes() == needle,
                 f"{err_raw.read_bytes()!r}")
        ck.check("NATIVE", "raw.byte-count-is-file-size",
                 rec["stdout_bytes"] == out_raw.stat().st_size,
                 "record=%d file=%d" % (rec["stdout_bytes"],
                                        out_raw.stat().st_size))

        # ---------------- [NATIVE] launch failure leaves a record --------
        out = root / "launch-failure"
        bogus = root / "not-an-executable.exe"
        bogus.write_bytes(b"this is not a PE file")
        rec = invoke_proc("launch-failure", [str(bogus)], root, out, 30)
        finalize_record(rec, out, "SCRIPT_ERROR")
        final_records.append(out / "record.json")
        ck.check("NATIVE", "launch.failure-recorded",
                 rec["classification"] == "SCRIPT_ERROR"
                 and not rec["process_started"],
                 "classification=%s" % rec["classification"])
        ck.check("NATIVE", "launch.failure-reason", bool(rec["launch_error"]),
                 str(rec["launch_error"]))
        ck.check("NATIVE", "launch.failure-record-on-disk",
                 (out / "record.json").exists())

        # ---------------- [NATIVE] timeout is bounded and recorded -------
        out = root / "timeout-case"
        rec = invoke_proc("timeout-case",
                          [PY, "-c", "import time; time.sleep(30)"],
                          root, out, 2)
        _, _, got = finalize_from_text(ck, rec, out, SUMMARY)
        final_records.append(out / "record.json")
        ck.check("NATIVE", "timeout.bounded", rec["timed_out"] is True)
        ck.check("NATIVE", "timeout.classified", got == "TIMED_OUT", got)

        # ---------------- [UNIT] success-condition contract --------------
        cases = [
            ("success.clean",
             make_entry(["A", "B"], []), "PASS"),
            ("reject.false-green",
             make_entry(["A"], ["B"], declared_fail=0, result="PASS",
                        exit_code=0), "PROTOCOL_MISMATCH"),
            ("reject.zero-items",
             make_entry([], [], total=0, exit_code=0), "PROTOCOL_MISMATCH"),
            ("reject.no-summary", {
                "parsed": parse_results("[PASS] A\r\n", SUMMARY),
                "validation": {"ok": False},
                "classification": "",
            }, "NO_SUMMARY"),
            ("reject.fail-then-pass",
             make_entry(["A", "B"], ["C"], declared_fail=1,
                        result="PASS", exit_code=0), "PROTOCOL_MISMATCH"),
        ]
        for cid, entry, want in cases:
            if cid == "reject.no-summary":
                rec = {"process_started": True, "execution_status": "EXITED",
                       "timed_out": False, "exit_unsigned": 1}
                parsed = parse_results("[PASS] A\r\n", SUMMARY)
                validation = validate_run(rec, parsed)
                got = classify_entry(rec, parsed, validation, "selfcheck")
            else:
                got = entry["classification"]
            ck.check("UNIT", cid, got == want, got)

        # ---------------- [UNIT] Protocol negatives (Probe & Consume) -----
        CONSUME_SUMMARY = r"SCENARIOS=(\d+) FAIL=(\d+)"

        # 1. Duplicate same summary (Probe TOTAL)
        dup_same_text = (
            "[PASS] A\r\n"
            "TOTAL=1 FAIL=0\r\nRESULT: PASS\r\n"
            "TOTAL=1 FAIL=0\r\nRESULT: PASS\r\n"
        )
        e = make_custom_entry(dup_same_text, SUMMARY, exit_code=0)
        ck.check("UNIT", "protocol.reject-duplicate-same-summary",
                 e["classification"] == "PROTOCOL_MISMATCH",
                 json.dumps(e["validation"]["failures"]))

        # 2. Master's counterexample: PASS then conflicting FAIL (Probe TOTAL)
        pass_fail_text = (
            "[PASS] ctl-a\r\n[PASS] ctl-b\r\n"
            "TOTAL=2 FAIL=0\r\nRESULT: PASS\r\n"
            "TOTAL=140 FAIL=1\r\nRESULT: FAIL\r\n"
        )
        e = make_custom_entry(pass_fail_text, SUMMARY, exit_code=0)
        ck.check("UNIT", "protocol.reject-pass-then-fail",
                 e["classification"] == "PROTOCOL_MISMATCH",
                 json.dumps(e["validation"]["failures"]))

        # 3. FAIL then PASS (Probe TOTAL)
        fail_pass_text = (
            "[PASS] ctl-a\r\n[FAIL] ctl-b\r\n"
            "TOTAL=2 FAIL=1\r\nRESULT: FAIL\r\n"
            "TOTAL=2 FAIL=0\r\nRESULT: PASS\r\n"
        )
        e = make_custom_entry(fail_pass_text, SUMMARY, exit_code=0)
        ck.check("UNIT", "protocol.reject-fail-then-pass",
                 e["classification"] == "PROTOCOL_MISMATCH",
                 json.dumps(e["validation"]["failures"]))

        # 4. Summary and RESULT contradict (Probe TOTAL)
        sum_res_mismatch = (
            "[PASS] ctl-a\r\n"
            "TOTAL=1 FAIL=0\r\nRESULT: FAIL\r\n"
        )
        e = make_custom_entry(sum_res_mismatch, SUMMARY, exit_code=0)
        ck.check("UNIT", "protocol.reject-summary-result-contradiction",
                 e["classification"] == "PROTOCOL_MISMATCH",
                 json.dumps(e["validation"]["failures"]))

        # 5. Trailing FAIL assertion after RESULT (Probe TOTAL)
        trailing_fail_text = (
            "[PASS] ctl-a\r\n"
            "TOTAL=1 FAIL=0\r\nRESULT: PASS\r\n"
            "[FAIL] ctl-trailing | appended after result\r\n"
        )
        e = make_custom_entry(trailing_fail_text, SUMMARY, exit_code=0)
        ck.check("UNIT", "protocol.reject-trailing-fail",
                 e["classification"] == "PROTOCOL_MISMATCH",
                 json.dumps(e["validation"]["failures"]))

        # 6. RESULT before summary (Probe TOTAL)
        res_before_sum_text = (
            "[PASS] ctl-a\r\n"
            "RESULT: PASS\r\n"
            "TOTAL=1 FAIL=0\r\n"
        )
        e = make_custom_entry(res_before_sum_text, SUMMARY, exit_code=0)
        ck.check("UNIT", "protocol.reject-result-before-summary",
                 e["classification"] == "PROTOCOL_MISMATCH",
                 json.dumps(e["validation"]["failures"]))

        # 7. Preserve legal duplicate assertion tags in sequence (Probe TOTAL)
        dup_tag_text = (
            "[PASS] ctl-a\r\n"
            "[PASS] ctl-a\r\n"
            "TOTAL=2 FAIL=0\r\nRESULT: PASS\r\n"
        )
        e = make_custom_entry(dup_tag_text, SUMMARY, exit_code=0)
        ck.check("UNIT", "protocol.allow-duplicate-tags-multiset",
                 e["classification"] == "PASS" and
                 e["parsed"]["statuses"].get("ctl-a") == ["PASS", "PASS"],
                 str(e["parsed"]["statuses"].get("ctl-a")))

        # 8. CONSUME isomorphic: clean legal pass (SCENARIOS)
        consume_clean_text = (
            "[PASS] S1.item\r\n"
            "SCENARIOS=1 FAIL=0\r\nRESULT: PASS\r\n"
        )
        e = make_custom_entry(consume_clean_text, CONSUME_SUMMARY, exit_code=0)
        ck.check("UNIT", "protocol.consume.accept-legal-pass",
                 e["classification"] == "PASS",
                 json.dumps(e["validation"]["failures"]))

        # 9. CONSUME isomorphic: duplicate summary (SCENARIOS)
        consume_dup_text = (
            "[PASS] S1.item\r\n"
            "SCENARIOS=1 FAIL=0\r\nRESULT: PASS\r\n"
            "SCENARIOS=1 FAIL=0\r\nRESULT: PASS\r\n"
        )
        e = make_custom_entry(consume_dup_text, CONSUME_SUMMARY, exit_code=0)
        ck.check("UNIT", "protocol.consume.reject-duplicate-summary",
                 e["classification"] == "PROTOCOL_MISMATCH",
                 json.dumps(e["validation"]["failures"]))

        # 10. CONSUME isomorphic: PASS then FAIL (SCENARIOS)
        consume_pass_fail_text = (
            "[PASS] S1.item\r\n"
            "SCENARIOS=1 FAIL=0\r\nRESULT: PASS\r\n"
            "SCENARIOS=11 FAIL=1\r\nRESULT: FAIL\r\n"
        )
        e = make_custom_entry(consume_pass_fail_text, CONSUME_SUMMARY, exit_code=0)
        ck.check("UNIT", "protocol.consume.reject-pass-then-fail",
                 e["classification"] == "PROTOCOL_MISMATCH",
                 json.dumps(e["validation"]["failures"]))

        # 11. CONSUME isomorphic: trailing FAIL (SCENARIOS)
        consume_trailing_text = (
            "[PASS] S1.item\r\n"
            "SCENARIOS=1 FAIL=0\r\nRESULT: PASS\r\n"
            "[FAIL] S2.item | appended after result\r\n"
        )
        e = make_custom_entry(consume_trailing_text, CONSUME_SUMMARY, exit_code=0)
        ck.check("UNIT", "protocol.consume.reject-trailing-fail",
                 e["classification"] == "PROTOCOL_MISMATCH",
                 json.dumps(e["validation"]["failures"]))

        # 12. CONSUME isomorphic: summary result contradiction (SCENARIOS)
        consume_contradiction_text = (
            "[PASS] S1.item\r\n"
            "SCENARIOS=1 FAIL=0\r\nRESULT: FAIL\r\n"
        )
        e = make_custom_entry(consume_contradiction_text, CONSUME_SUMMARY, exit_code=0)
        ck.check("UNIT", "protocol.consume.reject-summary-result-contradiction",
                 e["classification"] == "PROTOCOL_MISMATCH",
                 json.dumps(e["validation"]["failures"]))


        # 13. Same-line duplicate summary (Probe TOTAL): the master's P1
        # counterexample. Per-line search consumed only the first match, so
        # TOTAL=2 FAIL=0 was banked from a line carrying two declarations.
        sl_dup_summary_text = (
            "[PASS] ctl-a\r\n[PASS] ctl-b\r\n"
            "TOTAL=2 FAIL=0 TOTAL=140 FAIL=1\r\n"
            "RESULT: PASS\r\n"
        )
        e = make_custom_entry(sl_dup_summary_text, SUMMARY, exit_code=0)
        ck.check("UNIT", "protocol.reject-same-line-duplicate-summary",
                 e["classification"] == "PROTOCOL_MISMATCH",
                 json.dumps(e["validation"]["failures"]))

        # 14. Same-line duplicate RESULT (Probe TOTAL): the master's second P1
        # counterexample. result_count must be 2, not the single first match.
        sl_dup_result_text = (
            "[PASS] ctl-a\r\n[PASS] ctl-b\r\n"
            "TOTAL=2 FAIL=0\r\n"
            "RESULT: PASS RESULT: FAIL\r\n"
        )
        e = make_custom_entry(sl_dup_result_text, SUMMARY, exit_code=0)
        ck.check("UNIT", "protocol.reject-same-line-duplicate-result",
                 e["classification"] == "PROTOCOL_MISMATCH",
                 json.dumps(e["validation"]["failures"]))

        # 15. Same-line summary next to RESULT (Probe TOTAL): two distinct
        # protocol items concatenated on one protocol line.
        sl_sum_result_text = (
            "[PASS] ctl-a\r\n[PASS] ctl-b\r\n"
            "TOTAL=2 FAIL=0 RESULT: PASS\r\n"
        )
        e = make_custom_entry(sl_sum_result_text, SUMMARY, exit_code=0)
        ck.check("UNIT", "protocol.reject-same-line-summary-result",
                 e["classification"] == "PROTOCOL_MISMATCH",
                 json.dumps(e["validation"]["failures"]))

        # 16. Assertion appended after a legal RESULT on the same line
        # (Probe TOTAL): an anchored assertion cannot own the RESULT line, so
        # the line is neither an assertion line nor a complete RESULT line.
        sl_assert_after_result_text = (
            "[PASS] ctl-a\r\n[PASS] ctl-b\r\n"
            "TOTAL=2 FAIL=0\r\n"
            "RESULT: PASS [FAIL] ctl-x | appended\r\n"
        )
        e = make_custom_entry(sl_assert_after_result_text, SUMMARY, exit_code=0)
        ck.check("UNIT", "protocol.reject-same-line-assert-after-result",
                 e["classification"] == "PROTOCOL_MISMATCH",
                 json.dumps(e["validation"]["failures"]))

        # 17. Same-line same-value duplicates in the opposite order
        # (Probe TOTAL): no legal prefix may be truncated to sign a PASS.
        sl_dup_same_value_text = (
            "[PASS] ctl-a\r\n[PASS] ctl-b\r\n"
            "TOTAL=140 FAIL=0 TOTAL=2 FAIL=0\r\n"
            "RESULT: PASS\r\n"
        )
        e = make_custom_entry(sl_dup_same_value_text, SUMMARY, exit_code=0)
        ck.check("UNIT", "protocol.reject-same-line-duplicate-same-value",
                 e["classification"] == "PROTOCOL_MISMATCH",
                 json.dumps(e["validation"]["failures"]))

        # 18. CONSUME isomorphic: same-line duplicate summary (SCENARIOS)
        sl_consume_dup_summary_text = (
            "[PASS] S1.item\r\n"
            "SCENARIOS=1 FAIL=0 SCENARIOS=11 FAIL=1\r\n"
            "RESULT: PASS\r\n"
        )
        e = make_custom_entry(sl_consume_dup_summary_text, CONSUME_SUMMARY, exit_code=0)
        ck.check("UNIT", "protocol.consume.reject-same-line-duplicate-summary",
                 e["classification"] == "PROTOCOL_MISMATCH",
                 json.dumps(e["validation"]["failures"]))

        # 19. CONSUME isomorphic: same-line duplicate RESULT (SCENARIOS)
        sl_consume_dup_result_text = (
            "[PASS] S1.item\r\n"
            "SCENARIOS=1 FAIL=0\r\n"
            "RESULT: PASS RESULT: FAIL\r\n"
        )
        e = make_custom_entry(sl_consume_dup_result_text, CONSUME_SUMMARY, exit_code=0)
        ck.check("UNIT", "protocol.consume.reject-same-line-duplicate-result",
                 e["classification"] == "PROTOCOL_MISMATCH",
                 json.dumps(e["validation"]["failures"]))

        # 20. CONSUME isomorphic: same-line summary next to RESULT (SCENARIOS)
        sl_consume_sum_result_text = (
            "[PASS] S1.item\r\n"
            "SCENARIOS=1 FAIL=0 RESULT: PASS\r\n"
        )
        e = make_custom_entry(sl_consume_sum_result_text, CONSUME_SUMMARY, exit_code=0)
        ck.check("UNIT", "protocol.consume.reject-same-line-summary-result",
                 e["classification"] == "PROTOCOL_MISMATCH",
                 json.dumps(e["validation"]["failures"]))

        # 21. CONSUME isomorphic: assertion appended after a legal RESULT on
        # the same line (SCENARIOS)
        sl_consume_assert_after_result_text = (
            "[PASS] S1.item\r\n"
            "SCENARIOS=1 FAIL=0\r\n"
            "RESULT: PASS [FAIL] S2.item | appended\r\n"
        )
        e = make_custom_entry(sl_consume_assert_after_result_text, CONSUME_SUMMARY, exit_code=0)
        ck.check("UNIT", "protocol.consume.reject-same-line-assert-after-result",
                 e["classification"] == "PROTOCOL_MISMATCH",
                 json.dumps(e["validation"]["failures"]))

        # 22. CONSUME isomorphic: same-line same-value duplicates, reversed
        # order (SCENARIOS)
        sl_consume_dup_same_value_text = (
            "[PASS] S1.item\r\n"
            "SCENARIOS=11 FAIL=0 SCENARIOS=1 FAIL=0\r\n"
            "RESULT: PASS\r\n"
        )
        e = make_custom_entry(sl_consume_dup_same_value_text, CONSUME_SUMMARY, exit_code=0)
        ck.check("UNIT", "protocol.consume.reject-same-line-duplicate-same-value",
                 e["classification"] == "PROTOCOL_MISMATCH",
                 json.dumps(e["validation"]["failures"]))

        # 23. Control: a legal repeated assertion label on its own line stays a
        # multiset. Same-line rejection must never kill legal repeats.
        sl_control_repeat_text = (
            "[PASS] V-1.1    DeepBase.Judge.Types: no VCL/FMX or unknown units\r\n"
            "[PASS] V-1.1    DeepBase.Judge.Types: no VCL/FMX or unknown units\r\n"
            "TOTAL=2 FAIL=0\r\nRESULT: PASS\r\n"
        )
        e = make_custom_entry(sl_control_repeat_text, SUMMARY, exit_code=0)
        ck.check("UNIT", "protocol.allow-same-line-free-descriptive-tail",
                 e["classification"] == "PASS" and
                 e["parsed"]["statuses"].get("V-1.1") == ["PASS", "PASS"],
                 str(e["parsed"]["statuses"].get("V-1.1")))

        # 24. Control: a descriptive tail carrying no protocol marker is legal.
        sl_control_tail_text = (
            "[PASS] T02c-cancelled cancelled request is refused by the exported query\r\n"
            "TOTAL=1 FAIL=0\r\nRESULT: PASS\r\n"
        )
        e = make_custom_entry(sl_control_tail_text, SUMMARY, exit_code=0)
        ck.check("UNIT", "protocol.allow-descriptive-tail-without-marker",
                 e["classification"] == "PASS",
                 json.dumps(e["validation"]["failures"]))

        # ---------------- [UNIT] mutant contract -------------------------
        base = make_entry(["E12", "R3E", "J03", "J03b"], [])
        good = make_entry(["E12", "J03", "J03b"], ["R3E"], exit_code=1)
        d = mutant_delta(base, good, "R3E")
        ck.check("UNIT", "mutant.accept-valid-migration", d["accepted"],
                 json.dumps(d["checks"], ensure_ascii=False))

        # Legal protocol, but the target label holds BOTH verdicts.
        dup = make_entry(["E12", "R3E", "J03", "J03b"], ["R3E"],
                         exit_code=1)
        d = mutant_delta(base, dup, "R3E")
        ck.check("UNIT", "mutant.reject-duplicate-verdicts", not d["accepted"])

        trunc = make_entry(["E12"], ["R3E"], exit_code=1)
        d = mutant_delta(base, trunc, "R3E")
        ck.check("UNIT", "mutant.reject-truncated", not d["accepted"])

        liar = make_entry(["E12", "J03", "J03b"], ["R3E"], result="PASS",
                          exit_code=0)
        d = mutant_delta(base, liar, "R3E")
        ck.check("UNIT", "mutant.reject-liar", not d["accepted"])

        unrelated = make_entry(["E12", "R3E", "J03b"], ["J03"],
                               exit_code=1)
        d = mutant_delta(base, unrelated, "R3E")
        ck.check("UNIT", "mutant.reject-unrelated", not d["accepted"])

        crash = dict(good)
        crash["classification"] = "NATIVE_EXCEPTION"
        d = mutant_delta(base, crash, "R3E")
        ck.check("UNIT", "mutant.reject-crash", not d["accepted"])

        # ---------------- [UNIT] R14 protocol inflation ------------------
        inflated = make_entry(["A", "B", "C"], [], total=140, exit_code=0)
        ck.check("UNIT", "protocol.reject-3-lines-claim-140",
                 inflated["classification"] == "PROTOCOL_MISMATCH",
                 json.dumps(inflated["validation"]["failures"]))
        inflated_mutant = make_entry(["E12", "J03", "J03b"], ["R3E"],
                                     total=140, declared_fail=1,
                                     result="FAIL", exit_code=1)
        d = mutant_delta(base, inflated_mutant, "R3E")
        ck.check("UNIT", "mutant.reject-inflated-total",
                 (not d["accepted"]) and (d["checks"]["delta_available"] is False),
                 json.dumps(d["checks"], ensure_ascii=False))
        ck.check("UNIT", "protocol.no-lost-fields",
                 "lost_failures" not in d and "lost_passes" not in d,
                 ",".join(sorted(d.keys())))

        # ---------------- [NATIVE] final record semantics ----------------
        out = root / "final-record"
        rec = invoke_proc(
            "final-record",
            [PY, "-c", "print('[PASS] final-a'); print('TOTAL=1 FAIL=0'); "
             "print('RESULT: PASS')"], root, out, 60)
        ck.check("NATIVE", "record.execution-status-not-pass",
                 rec["classification"] == "COMPLETED",
                 "low-level=%s" % rec["classification"])
        parsed = parse_results(read_text(out / "stdout.raw.bin"), SUMMARY)
        validation = validate_run(rec, parsed)
        final_cls = classify_entry(rec, parsed, validation, "selfcheck")
        finalize_record(rec, out, final_cls)
        final_records.append(out / "record.json")
        on_disk = json.loads((out / "record.json").read_text(encoding="utf-8"))
        ck.check("NATIVE", "record.final-classification-on-disk",
                 on_disk["finalized"] is True
                 and on_disk["classification"] == "PASS",
                 "%s/%s" % (on_disk["finalized"], on_disk["classification"]))

        # ---------------- [NATIVE] same-GUI desktop readback -------------
        desk_root = root / "desktop"
        probe = build_desktop_probe(source_root, args.compiler, desk_root, 120)
        final_records.append(
            desk_root / "desktop-probe" / "build-stage" / "record.json")
        ck.check("NATIVE", "desktop.probe-built",
                 probe["build"]["classification"] == "PASS",
                 "classification=%s exit=%s" % (
                     probe["build"]["classification"],
                     probe["build"].get("exit_unsigned")))

        valid = readback_desktop(probe["exe"], desk_root / "valid",
                                 DESKTOP_DEFAULT)
        final_records.append(
            desk_root / "valid" / "desktop-readback" / "record.json")
        ck.check("NATIVE", "desktop.valid-readback", valid["readback_ok"],
                 "%s\\%s" % (valid.get("window_station"), valid.get("desktop")))

        bogus_desktop = r"winsta0\mc-no-such-desktop"
        missing = readback_desktop(probe["exe"], desk_root / "missing",
                                   bogus_desktop)
        final_records.append(
            desk_root / "missing" / "desktop-readback" / "record.json")
        ck.check("NATIVE", "desktop.bogus-desktop-rejected",
                 not missing["readback_ok"]
                 and (missing["record"] or {}).get("exit_unsigned")
                 == 0xC0000142,
                 "exit=%s" % (missing["record"] or {}).get("exit_unsigned"))

        none_values = readback_desktop(
            probe["exe"], desk_root / "none",
            DESKTOP_DEFAULT, env={"JUDGE_DESKTOP_PROBE_MODE": "none-values"})
        final_records.append(
            desk_root / "none" / "desktop-readback" / "record.json")
        ck.check("NATIVE", "desktop.none-values-rejected",
                 (not none_values["readback_ok"])
                 and (none_values["checks"].get("valid_names") is False),
                 "%r\\%r" % (none_values.get("window_station"),
                             none_values.get("desktop")))

        wrong = readback_desktop(
            probe["exe"], desk_root / "wrong",
            DESKTOP_DEFAULT, env={"JUDGE_DESKTOP_PROBE_MODE": "wrong"})
        final_records.append(
            desk_root / "wrong" / "desktop-readback" / "record.json")
        ck.check("NATIVE", "desktop.wrong-request-rejected",
                 (not wrong["readback_ok"])
                 and (wrong["checks"].get("matches_request") is False),
                 "%r\\%r" % (wrong.get("window_station"),
                             wrong.get("desktop")))

        # ---------------- [NATIVE] no provisional final records ----------
        unfinalized = [str(p) for p in final_records
                       if not p.exists()
                       or json.loads(p.read_text(encoding="utf-8"))
                       .get("finalized") is not True]
        ck.check("NATIVE", "record.all-finalized", not unfinalized,
                 ",".join(unfinalized))

        result["desktop"] = {
            "valid": valid["readback_ok"],
            "bogus_desktop_rejected": not missing["readback_ok"],
            "none_values_rejected": not none_values["readback_ok"],
            "wrong_request_rejected": not wrong["readback_ok"],
        }
    except Exception:
        result["script_error"] = traceback.format_exc()
        ck.check("SCRIPT", "selfcheck.script-error", False,
                 result["script_error"].splitlines()[-1])
        print(result["script_error"])

    result["total"] = ck.total
    result["fail"] = ck.failed
    result["original_24"] = {
        cid: ck.ids.get(cid, "MISSING") for cid in ORIGINAL_IDS}
    result["utc_end"] = utcnow()
    result["result"] = "PASS" if ck.failed == 0 and ck.total >= 24 else "FAIL"
    (out_dir / "selfcheck-summary.json").write_text(
        json.dumps(result, indent=2, ensure_ascii=False), encoding="utf-8")

    print("")
    print(f"TOTAL={ck.total} FAIL={ck.failed}")
    print(f"evidence: {out_dir}")
    print("RESULT: " + result["result"])
    return ck.failed


if __name__ == "__main__":
    sys.exit(main())
