#!/usr/bin/env bash
# Build remaining audit/gallery projects through the licensed Delphi IDE.
# bds -b builds and then keeps the IDE open in this install, so poll the .err
# log for the terminal Success/Error line and terminate the IDE afterwards.
set -u
BUILD_DIR="$(cd "$(dirname "$0")" && pwd)"
BDS="/c/Program Files (x86)/Embarcadero/Studio/37.0/bin/bds.exe"
PROJ_DIR="$(cygpath -w "$BUILD_DIR/proj")"
OUT_DIR="$BUILD_DIR/out"

declare -a NAMES=(UIShellP1Audit UIShellR1BoundaryAudit UIShellR4DesktopChoiceAudit HBUIShellGallery HBThemeGallery)
declare -a EXES=(UIShell.P1Audit.exe UIShell.R1BoundaryAudit.exe UIShell.R4DesktopChoiceAudit.exe HB.UIShellGallery.exe hbtheme_gallery.exe)

for i in "${!NAMES[@]}"; do
  name="${NAMES[$i]}"
  exe="${EXES[$i]}"
  err="$BUILD_DIR/proj/$name.err"
  log="$BUILD_DIR/ide-$name.log"
  rm -f "$err" "$log"
  powershell -NoProfile -Command "Get-Process bds -ErrorAction SilentlyContinue | Stop-Process -Force; Start-Sleep -Milliseconds 800" >/dev/null 2>&1
  ( "$BDS" -b "$PROJ_DIR\\$name.dproj" -ns >"$log" 2>&1 ) &
  bp=$!
  for _ in $(seq 1 240); do
    if [ -f "$err" ] && grep -qE '^(Success|Error|Fatal)' "$err"; then break; fi
    sleep 1
  done
  sleep 2
  powershell -NoProfile -Command "Get-Process bds -ErrorAction SilentlyContinue | Stop-Process -Force" >/dev/null 2>&1
  kill "$bp" 2>/dev/null
  wait "$bp" 2>/dev/null
  if [ -f "$err" ] && grep -q '^Success' "$err" && [ -f "$OUT_DIR/$exe" ]; then
    echo "BUILD_OK $name $exe $(stat -c %s "$OUT_DIR/$exe") $(grep '^Elapsed' "$err")"
  else
    echo "BUILD_FAIL $name"
    tail -6 "$err" 2>/dev/null
  fi
done
