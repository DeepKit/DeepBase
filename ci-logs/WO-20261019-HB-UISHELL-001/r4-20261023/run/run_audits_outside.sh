#!/usr/bin/env bash
# Terminal-state re-run of the R4 audit suite with isolated work dirs OUTSIDE the
# repo (avoids the IDE/git/indexer handle contention that breaks the cross-process
# state backend's atomic write when cwd is inside the watched repo tree).
# Raw stdout/stderr + direct exit code per entry are archived back into the repo.
set -u
REPO="D:/_Progs/02Business/DeepBase"
BUILD="$REPO/ci-logs/WO-20261019-HB-UISHELL-001/r4-20261023/build/out"
WORK="/c/Users/fuyi.it/AppData/Local/Temp/hb-r4-audits"
ARCH="$REPO/ci-logs/WO-20261019-HB-UISHELL-001/r4-20261023/evidence/r4fg-audits-terminal"
rm -rf "$WORK" "$ARCH"; mkdir -p "$WORK" "$ARCH"

run_one() {
  local name="$1"; shift
  local exe="$1"; shift
  local dir="$WORK/$name"
  mkdir -p "$dir"
  cp "$BUILD/$exe" "$dir/$exe"
  echo "=== $name $exe $* ==="
  ( cd "$dir" && timeout 240 "./$exe" "$@" > "$WORK/$name.log" 2> "$WORK/$name.stderr.log" )
  local rc=$?
  echo "EXIT=$rc $name" | tee "$WORK/$name.exit"
  grep -aE "TOTAL=|FAIL=" "$WORK/$name.log" | tail -2
  # archive
  cp "$WORK/$name.log" "$ARCH/$name.log" 2>/dev/null
  cp "$WORK/$name.stderr.log" "$ARCH/$name.stderr.log" 2>/dev/null
  cp "$WORK/$name.exit" "$ARCH/$name.exit" 2>/dev/null
  echo
}

for mode in provider editor focus state pagehost command dualproc; do
  run_one "r3-$mode" "UIShell.R3Audit.exe" "$mode"
done
run_one "p1" "UIShell.P1Audit.exe"
run_one "r1-boundary" "UIShell.R1BoundaryAudit.exe"
run_one "desktop-choice" "UIShell.R4DesktopChoiceAudit.exe"
echo "=== archived to $ARCH ==="
ls "$ARCH" | head -40
