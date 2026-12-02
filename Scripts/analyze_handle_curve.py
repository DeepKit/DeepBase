#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Parse DiagnosticLogger HANDLE lines → curve CSV + judgment."""
from __future__ import annotations

import argparse
import csv
import re
from pathlib import Path

LINE_RE = re.compile(
    r"HANDLE seq=(?P<seq>\d+) where=(?P<where>\S+) count=(?P<count>\d+) "
    r"delta=(?P<delta>-?\d+) name=(?P<name>.*)$"
)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("log")
    ap.add_argument("--csv", required=True)
    ap.add_argument("--summary", required=True)
    args = ap.parse_args()
    rows = []
    for line in Path(args.log).read_text(encoding="utf-8", errors="replace").splitlines():
        m = LINE_RE.search(line)
        if not m:
            continue
        rows.append({k: m.group(k) for k in ("seq", "where", "count", "delta", "name")})
        rows[-1]["seq"] = int(rows[-1]["seq"])
        rows[-1]["count"] = int(rows[-1]["count"])
        rows[-1]["delta"] = int(rows[-1]["delta"])

    Path(args.csv).parent.mkdir(parents=True, exist_ok=True)
    with open(args.csv, "w", encoding="utf-8", newline="") as f:
        w = csv.DictWriter(f, fieldnames=["seq", "where", "count", "delta", "name"])
        w.writeheader()
        for r in rows:
            w.writerow(r)

    if not rows:
        Path(args.summary).write_text("NO_HANDLE_LINES\n", encoding="utf-8")
        return 1

    counts = [r["count"] for r in rows]
    deltas = [r["delta"] for r in rows[1:]]  # skip first synthetic 0
    pos = sum(1 for d in deltas if d > 0)
    neg = sum(1 for d in deltas if d < 0)
    zero = sum(1 for d in deltas if d == 0)
    start, end = counts[0], counts[-1]
    net = end - start
    max_up = max(deltas) if deltas else 0
    max_dn = min(deltas) if deltas else 0
    # Monotonic? non-decreasing with net growth and few negatives
    nondec = all(counts[i] <= counts[i + 1] for i in range(len(counts) - 1))
    if nondec and net >= 10:
        verdict = "LEAK_MONOTONIC"
    elif abs(net) <= 5 and pos > 0 and neg > 0:
        verdict = "PURE_FLUCTUATION"
    elif net > 5 and not nondec:
        verdict = "BOUNDED_ONE_SHOT_OR_MIXED"
    else:
        verdict = "PURE_FLUCTUATION" if abs(net) <= 8 else "BOUNDED_ONE_SHOT_OR_MIXED"

    growth = sorted(
        [r for r in rows if r["delta"] >= 3],
        key=lambda r: r["delta"],
        reverse=True,
    )[:20]

    lines = [
        f"samples={len(rows)}",
        f"start={start} end={end} net={net}",
        f"delta_pos={pos} delta_neg={neg} delta_zero={zero}",
        f"max_up={max_up} max_down={max_dn}",
        f"verdict={verdict}",
        "top_growth_points:",
    ]
    for r in growth:
        lines.append(
            f"  seq={r['seq']} delta={r['delta']} count={r['count']} name={r['name']}"
        )
    Path(args.summary).write_text("\n".join(lines) + "\n", encoding="utf-8")
    print("\n".join(lines))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
