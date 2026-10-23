#!/usr/bin/env bash
# R4-D falsifiability mutation test: run the SAME probe EXE with and without
# per-frame busy-wait injection. If the harness is honest, measured work-time
# must rise by ~the injected ms. Non-focus-stealing visible window (probe uses
# SW_SHOWNOACTIVATE + HWND_TOPMOST); does not touch global IME; clipboard guarded.
set -u
BASE="$(cd "$(dirname "$0")/.." && pwd)"          # .../r4-20261023
PROBE="$BASE/build/out/HB.UIShellProbe.exe"
LABEL="$1"        # e.g. baseline | inject25
SLOWMS="$2"       # 0 | 25
RUNDIR="$BASE/run/r4d-slowframe/$LABEL"
rm -rf "$RUNDIR"; mkdir -p "$RUNDIR/scratch" "$RUNDIR/evidence"
LOG_W="$(cygpath -w "$RUNDIR/probe.log")"
SCR_W="$(cygpath -w "$RUNDIR/scratch")"
EVI_W="$(cygpath -w "$RUNDIR/evidence")"
echo "=== RUN label=$LABEL slowframe-ms=$SLOWMS ==="
echo "probe=$PROBE"
echo "rundir=$RUNDIR"
START=$(date +%s)
# single-quote Windows paths so bash does not eat backslashes
timeout 600 "$PROBE" "--log=$LOG_W" "--scratch=$SCR_W" "--evidence=$EVI_W" "--slowframe-ms=$SLOWMS" > "$RUNDIR/stdout.log" 2>&1
EC=$?
END=$(date +%s)
echo "EXIT=$EC ELAPSED=$((END-START))s"
echo "--- stdout tail (TOTAL/FAIL) ---"
grep -aE "TOTAL=|FAIL=" "$RUNDIR/stdout.log" | tail -3
echo "--- frame-measurement work/present lines ---"
grep -aiE "work_ms|present_ms|p50|p95|slow_frame|measurement_path|window_topmost|foreground_stolen|P2-03-07|P3-11-06|P2-03-06" "$RUNDIR/probe.log" 2>/dev/null | head -40
echo "--- evidence json files ---"
find "$RUNDIR/evidence" -iname "*.json" 2>/dev/null | head
