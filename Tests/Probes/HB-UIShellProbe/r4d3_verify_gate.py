"""
r4d3_verify_gate.py - machine check of the D3-1 counterexample assertions.

For every round directory given, this tool asserts:
  * the environment gate is red ([FAIL] P0-ENV-01) when the round is a fault-injection or a
    naturally unqualified run,
  * the recorded disqualifying reasons contain the expected needle for that fault,
  * no product performance verdict is a PASS anywhere in the log
    ([PASS] P2-03-07 / [PASS] P3-11-06 must not appear),
  * the exit code recorded in the round's receipt matches the log's FAIL count
    convention (exit == FAIL, or 0 when nothing failed).

Exit code 0 only when every assertion holds.
"""
import argparse
import json
import pathlib
import re
import sys

EXPECTED_NEEDLES = {
    "env-fault-dwm": "DwmGetCompositionTimingInfo failed",
    "env-fault-qpf": "QueryPerformanceFrequency failed",
    "env-fault-modehz": "display refresh rate unknown",
    "env-fault-monitor": "measurement-window monitor read failed",
    "env-fault-quantum-fail": "measured frame quantum unknown",
    "env-fault-quantum-mismatch": "disagrees with derived refresh period",
    "env-fault-remote": "remote session",
    "normal": "remote session",  # this host is a remote session; the natural reason
    # The A/B baseline rounds run the pre-D3 probe, which has no environment gate at all;
    # its product verdicts are plain FAILs, so only the no-PASS and receipt checks apply.
    "legacy": None,
}

PRODUCT_IDS = ("P2-03-07", "P3-11-06")


def check_round(run_dir: pathlib.Path, scenario: str, failures: list, notes: list):
    logs = list(run_dir.rglob("probe.log"))
    if not logs:
        failures.append("%s: no probe.log" % run_dir)
        return
    text = logs[0].read_text(encoding="utf-8", errors="replace")

    gate_fail = re.search(r"\[FAIL\] P0-ENV-01", text)
    gate_pass = re.search(r"\[PASS\] P0-ENV-01", text)
    needle = EXPECTED_NEEDLES.get(scenario, "normal")
    if needle is None:
        notes.append("%s: scenario %s has no environment gate (pre-D3 probe); gate "
                     "assertions not applicable, checking no-product-PASS only"
                     % (run_dir.name, scenario))
    else:
        if not gate_fail:
            failures.append("%s: environment gate is not red (gate_pass=%s)" %
                            (run_dir.name, bool(gate_pass)))
        if needle not in text:
            failures.append("%s: expected disqualifying reason %r not recorded" %
                            (run_dir.name, needle))

    for pid in PRODUCT_IDS:
        # P2-03-07a / P3-11-06b are measurement-integrity checks with their own ids, so the
        # product verdict id must not be matched as a prefix of them.
        if re.search(r"\[PASS\] %s(?![A-Za-z0-9])" % pid, text):
            failures.append("%s: product verdict %s is a PASS" % (run_dir.name, pid))
        if not re.search(r"\[BLOCKED\] %s(?![A-Za-z0-9])" % pid, text) and \
                not re.search(r"\[FAIL\] %s(?![A-Za-z0-9])" % pid, text):
            failures.append("%s: product verdict %s is neither BLOCKED nor FAIL" %
                            (run_dir.name, pid))

    m = re.search(r"^TOTAL=(\d+) FAIL=(\d+)$", text, re.M)
    receipt_path = run_dir / "receipt.json"
    if m and receipt_path.exists():
        total, fail = int(m.group(1)), int(m.group(2))
        receipt = json.loads(receipt_path.read_text(encoding="utf-8"))
        if receipt.get("exit_code") != fail:
            failures.append("%s: receipt exit_code=%s but log FAIL=%d" %
                            (run_dir.name, receipt.get("exit_code"), fail))
        notes.append("%s: TOTAL=%d FAIL=%d exit=%s" % (run_dir.name, total, fail,
                                                       receipt.get("exit_code")))


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--scenario", action="append", required=True,
                    help="label=scenario, e.g. fault-dwm=env-fault-dwm")
    ap.add_argument("run_dir")
    args = ap.parse_args()

    mapping = {}
    for item in args.scenario:
        label, _, scenario = item.partition("=")
        mapping[label] = scenario

    run_dir = pathlib.Path(args.run_dir)
    scenario = mapping.get(run_dir.parent.name, mapping.get(run_dir.name, "normal"))
    failures, notes = [], []
    check_round(run_dir, scenario, failures, notes)

    for n in notes:
        print("NOTE " + n)
    for f in failures:
        print("FAIL " + f)
    print("GATE-VERIFY %s verdict=%s failures=%d" % (
        run_dir.name, "PASS" if not failures else "FAIL", len(failures)))
    return 0 if not failures else 1


if __name__ == "__main__":
    sys.exit(main())
