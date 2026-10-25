"""
r4d3_recalc.py - independent recomputation of the WO-20261025-HB-UISHELL-R4-D3 probe
statistics (D3-2.3).

This tool never trusts the probe's summary. For every round directory it:

  * re-reads the per-case CSV the probe exported and recomputes n / p50 / p95 / p99 / max /
    mean from the file on disk,
  * reconciles every single CSV value against the probe JSON's own unfiltered sample array,
  * reconciles the recomputed statistics against the probe JSON's summary fields,
  * for P5, verifies one row per instance, total = end - start per row, and that every
    instance painted at least once,
  * exits non-zero on any mismatch - a wrong sample count, a deleted row or a changed value
    all turn the gate red.

Usage:
  python r4d3_recalc.py <run_dir> [<run_dir> ...] [--expect-samples 1000]
                        [--json-tolerance 5e-5] [--summary-tolerance 1e-3]
"""
import argparse
import json
import math
import os
import pathlib
import sys


def percentile(sorted_vals, q):
    """The probe's convention: sorted[min(floor(q*n), n-1)]."""
    n = len(sorted_vals)
    if n == 0:
        raise ValueError("empty sample set")
    idx = min(int(math.floor(q * n)), n - 1)
    return sorted_vals[idx]


def stats(vals):
    s = sorted(vals)
    n = len(s)
    return {
        "n": n,
        "min": s[0],
        "max": s[-1],
        "mean": sum(s) / n,
        "p50": percentile(s, 0.50),
        "p95": percentile(s, 0.95),
        "p99": percentile(s, 0.99),
    }


def read_csv_rows(path: pathlib.Path):
    text = path.read_text(encoding="utf-8-sig")
    lines = [ln for ln in text.splitlines() if ln.strip() != ""]
    if not lines:
        return [], []
    header = lines[0].split(",")
    rows = [ln.split(",") for ln in lines[1:]]
    return header, rows


def close(a, b, tol):
    return abs(a - b) <= tol


def check_frame_csv(run_dir: pathlib.Path, csv_path: pathlib.Path, json_path: pathlib.Path,
                    expect_samples: int, json_tol: float, summary_tol: float,
                    failures: list, notes: list):
    stem = csv_path.stem  # frame_latencies_<subject>
    subject = stem.replace("frame_latencies_", "")
    header, rows = read_csv_rows(csv_path)
    # Two probe generations exist in this work order's evidence chain: the R4-D2 probe
    # exported four columns, the R4-D3 probe exports the five-stage split. Both carry the
    # same three headline series with the same names, so both are reconciled.
    headline = {
        "total": (1, "total_unfiltered", "total_"),
        "work": (2, "work_unfiltered", "work_"),
        "presentation": (3, "presentation_unfiltered", "presentation_"),
    }
    stages = {
        "input_dispatch": (4, "input_dispatch_unfiltered", "input_dispatch_"),
        "data_selection_update": (5, "data_selection_update_unfiltered",
                                  "data_selection_update_"),
        "layout": (6, "layout_unfiltered", "layout_"),
        "paint_request": (7, "paint_request_unfiltered", "paint_request_"),
    }
    headline_cols = ["frame_index", "total_to_present_ms", "product_work_ms",
                     "presentation_wait_ms"]
    if header == headline_cols:
        cols = headline
    elif header == headline_cols + ["input_dispatch_ms", "data_selection_update_ms",
                                    "layout_ms", "paint_request_ms"]:
        cols = dict(headline)
        cols.update(stages)
    else:
        failures.append("%s: unexpected CSV header %s" % (subject, header))
        return
    if not json_path.exists():
        failures.append("%s: probe summary JSON missing (%s)" % (subject, json_path.name))
        return
    j = json.loads(json_path.read_text(encoding="utf-8-sig"))

    n = len(rows)
    if n != expect_samples:
        failures.append("%s: CSV sample count %d != expected %d" % (subject, n, expect_samples))
    if n != j.get("frame_count"):
        failures.append("%s: CSV sample count %d != probe frame_count %s"
                        % (subject, n, j.get("frame_count")))
    if any(len(r) != len(header) for r in rows):
        failures.append("%s: a CSV row does not have %d fields" % (subject, len(header)))
        return

    recomputed = {}
    for name, (idx, arr_key, prefix) in cols.items():
        vals = [float(r[idx]) for r in rows]
        recomputed[name] = stats(vals)
        arr = j.get(arr_key)
        if arr is None:
            failures.append("%s: probe JSON has no %s array" % (subject, arr_key))
            continue
        if len(arr) != n:
            failures.append("%s: %s array length %d != CSV rows %d"
                            % (subject, arr_key, len(arr), n))
            continue
        for i, (csv_v, json_v) in enumerate(zip(vals, arr)):
            if not close(csv_v, json_v, json_tol):
                failures.append("%s: %s row %d CSV %.6f != JSON %.6f"
                                % (subject, name, i + 1, csv_v, json_v))
                break
        for stat in ("min", "mean", "p50", "p95", "p99", "max"):
            key = prefix + stat + "_ms"
            if key not in j:
                # The probe writes the full min/mean/p50/p95/p99/max set for the three
                # headline series and p50/p95/max for the stage series; a headline series
                # missing any of them is a summary defect and must be reported.
                if name in ("total", "work", "presentation"):
                    failures.append("%s: probe JSON missing %s" % (subject, key))
                continue
            if not close(recomputed[name][stat], j[key], summary_tol):
                failures.append("%s: %s %s recomputed %.6f != probe %.6f"
                                % (subject, name, stat, recomputed[name][stat], j[key]))
    total_vals = [float(r[1]) for r in rows]
    within = sum(1 for v in total_vals if v <= 16.7)
    notes.append("%s: n=%d total p50=%.4f p95=%.4f p99=%.4f max=%.4f mean=%.4f <=16.7ms=%d"
                 % (subject, recomputed["total"]["n"], recomputed["total"]["p50"],
                    recomputed["total"]["p95"], recomputed["total"]["p99"],
                    recomputed["total"]["max"], recomputed["total"]["mean"], within))


def check_p5(run_dir: pathlib.Path, csv_path: pathlib.Path, json_path: pathlib.Path,
             expect_samples: int, json_tol: float, summary_tol: float,
             failures: list, notes: list):
    # start_ms and end_ms are each rounded to 4 decimals independently, so their difference
    # can differ from the (also rounded) total_ms by one unit in the last place on either
    # side. Anything beyond that is a real inconsistency.
    span_tol = 2.5e-4
    header, rows = read_csv_rows(csv_path)
    expected_header = ["instance_index", "visible", "paint_count", "start_ms", "end_ms",
                       "total_ms"]
    if header != expected_header:
        failures.append("p5: unexpected CSV header %s" % header)
        return
    if not json_path.exists():
        failures.append("p5: probe summary JSON missing (%s)" % json_path.name)
        return
    j = json.loads(json_path.read_text(encoding="utf-8-sig"))

    n = len(rows)
    if n != expect_samples:
        failures.append("p5: CSV sample count %d != expected %d" % (n, expect_samples))
    if n != j.get("samples") or n != j.get("iterations"):
        failures.append("p5: CSV sample count %d != probe samples/iterations %s/%s"
                        % (n, j.get("samples"), j.get("iterations")))

    totals, paints, visible = [], 0, 0
    for i, r in enumerate(rows):
        if len(r) != 6:
            failures.append("p5: row %d has %d fields, expected 6" % (i + 1, len(r)))
            return
        try:
            idx = int(r[0])
            vis = (r[1].strip().lower() == "true")
            pc = int(r[2])
            start = float(r[3])
            end = float(r[4])
            total = float(r[5])
        except ValueError as e:
            failures.append("p5: row %d unparseable (%s)" % (i + 1, e))
            return
        if idx != i + 1:
            failures.append("p5: instance_index %d out of sequence at row %d" % (idx, i + 1))
        if not close(total, end - start, span_tol):
            failures.append("p5: row %d total %.6f != end-start %.6f" % (i + 1, total, end - start))
        if pc < 1:
            failures.append("p5: row %d paint_count=%d - an instance that never painted"
                            % (i + 1, pc))
        totals.append(total)
        paints += pc
        if vis:
            visible += 1

    if visible != j.get("visible_count"):
        failures.append("p5: CSV visible %d != probe visible_count %s"
                        % (visible, j.get("visible_count")))
    if paints != j.get("paints_total"):
        failures.append("p5: CSV paints_total %d != probe paints_total %s"
                        % (paints, j.get("paints_total")))
    if j.get("paints_min_per_instance") is not None and j["paints_min_per_instance"] < 1:
        failures.append("p5: probe reports min paints per instance < 1")

    st = stats(totals)
    for stat in ("min", "mean", "p50", "p95", "p99", "max"):
        key = "total_%s_ms" % stat
        if key not in j:
            failures.append("p5: probe JSON missing %s" % key)
            continue
        if not close(st[stat], j[key], summary_tol):
            failures.append("p5: %s recomputed %.6f != probe %.6f" % (stat, st[stat], j[key]))
    notes.append("p5: n=%d visible=%d paints=%d p50=%.4f p95=%.4f p99=%.4f max=%.4f mean=%.4f"
                 % (st["n"], visible, paints, st["p50"], st["p95"], st["p99"], st["max"],
                    st["mean"]))


def check_run(run_dir: pathlib.Path, expect_samples: int, json_tol: float,
              summary_tol: float, failures: list, notes: list):
    # The probe writes its artifacts into <evidence>/<run_id>/; accept either that the
    # directory itself holds them or that it holds exactly one such subdirectory.
    art_dirs = []
    if list(run_dir.glob("frame_latencies_*.csv")) or list(run_dir.glob("p5_form_lifecycle.csv")):
        art_dirs.append(run_dir)
    subs = [d for d in run_dir.iterdir() if d.is_dir() and
            (list(d.glob("frame_latencies_*.csv")) or list(d.glob("p5_form_lifecycle.csv")))]
    art_dirs.extend(subs)
    if not art_dirs:
        failures.append("%s: no probe artifacts found" % run_dir)
        return
    for ad in art_dirs:
        for csv_path in sorted(ad.glob("frame_latencies_*.csv")):
            subject = csv_path.stem.replace("frame_latencies_", "")
            json_path = ad / ("measurement_%s.json" % subject)
            check_frame_csv(ad, csv_path, json_path, expect_samples, json_tol, summary_tol,
                            failures, notes)
        p5_csv = ad / "p5_form_lifecycle.csv"
        if p5_csv.exists():
            check_p5(ad, p5_csv, ad / "p5_form_lifecycle.json", expect_samples, json_tol,
                     summary_tol, failures, notes)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("run_dirs", nargs="+")
    ap.add_argument("--expect-samples", type=int, default=1000)
    ap.add_argument("--json-tolerance", type=float, default=5e-5)
    ap.add_argument("--summary-tolerance", type=float, default=1e-3)
    args = ap.parse_args()

    failures, notes = [], []
    for d in args.run_dirs:
        p = pathlib.Path(d)
        if not p.exists():
            failures.append("%s: directory does not exist" % d)
            continue
        check_run(p, args.expect_samples, args.json_tolerance, args.summary_tolerance,
                  failures, notes)

    for n in notes:
        print("NOTE " + n)
    for f in failures:
        print("FAIL " + f)
    print("RECALC verdict=%s failures=%d runs=%d" % (
        "PASS" if not failures else "FAIL", len(failures), len(args.run_dirs)))
    return 0 if not failures else 1


if __name__ == "__main__":
    sys.exit(main())
