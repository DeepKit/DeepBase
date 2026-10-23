#!/usr/bin/env bash
# Run R4 audit entries in isolated directories, preserving raw stdout/stderr and
# the direct process exit code of each entry.
set -u
REPO="D:/_Progs/02Business/DeepBase"
BUILD="$REPO/ci-logs/WO-20261019-HB-UISHELL-001/r4-20261023/build/out"
ROOT="$REPO/ci-logs/WO-20261019-HB-UISHELL-001/r4-20261023/run/r4-audits"
mkdir -p "$ROOT"

run_one() {
  local name="$1"; shift
  local exe="$1"; shift
  local dir="$ROOT/$name"
  mkdir -p "$dir"
  cp "$BUILD/$exe" "$dir/$exe"
  echo "=== $name $exe $*"
  ( cd "$dir" && timeout 240 "./$exe" "$@" > "$ROOT/$name.log" 2> "$ROOT/$name.stderr.log" )
  local rc=$?
  echo "EXIT=$rc $name" | tee "$ROOT/$name.exit"
  tail -5 "$ROOT/$name.log"
  echo
}

for mode in provider editor focus state pagehost command dualproc; do
  run_one "r3-$mode" "UIShell.R3Audit.exe" "$mode"
done
run_one "p1" "UIShell.P1Audit.exe"
run_one "r1-boundary" "UIShell.R1BoundaryAudit.exe"
run_one "desktop-choice" "UIShell.R4DesktopChoiceAudit.exe"
