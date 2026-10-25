"""
r4d3_check_hc_restore.py - independent confirmation that the system high-contrast state was
restored (WO-20261025-HB-UISHELL-R4-D3 D3-3.1).

Runs as its own process, after the audit process has exited. It reads the original state the
audit recorded, queries the live system state itself, and writes its own receipt. Exit code
0 only when the live flags are exactly the recorded original flags.

Usage:
  python r4d3_check_hc_restore.py --state <hc_state.json> --out <receipt.json>
"""
import argparse
import ctypes
from ctypes import wintypes
import datetime
import hashlib
import json
import pathlib
import sys

SPI_GETHIGHCONTRAST = 0x0042
HCF_HIGHCONTRASTON = 0x1


class HIGHCONTRASTW(ctypes.Structure):
    _fields_ = [("cbSize", wintypes.DWORD),
                ("dwFlags", wintypes.DWORD),
                ("lpszDefaultScheme", wintypes.LPWSTR)]


def sha256_file(p: pathlib.Path) -> str:
    h = hashlib.sha256()
    with open(p, "rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest().upper()


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--state", required=True)
    ap.add_argument("--out", required=True)
    args = ap.parse_args()

    state = json.loads(pathlib.Path(args.state).read_text(encoding="utf-8"))
    hc = HIGHCONTRASTW()
    hc.cbSize = ctypes.sizeof(HIGHCONTRASTW)
    ok = ctypes.windll.user32.SystemParametersInfoW(
        SPI_GETHIGHCONTRAST, ctypes.sizeof(hc), ctypes.byref(hc), 0)

    receipt = {
        "schema": "r4d3-hc-restore-independent/v1",
        "checked_at": datetime.datetime.now().astimezone().isoformat(timespec="milliseconds"),
        "spi_gethighcontrast_ok": bool(ok),
        "recorded_original_flags": state.get("original_highcontrast_flags"),
        "recorded_original_active": state.get("original_highcontrast_active"),
        "recorded_restored_flags": state.get("restored_highcontrast_flags"),
        "live_flags": hc.dwFlags if ok else None,
        "live_highcontrast_on": bool(hc.dwFlags & HCF_HIGHCONTRASTON) if ok else None,
        "state_file": str(pathlib.Path(args.state).resolve()),
        "state_file_sha256": sha256_file(pathlib.Path(args.state).resolve()),
        "tool": {"path": str(pathlib.Path(__file__).resolve()),
                 "sha256": sha256_file(pathlib.Path(__file__).resolve())},
    }
    receipt["restored_exactly"] = bool(ok) and (
        hc.dwFlags == state.get("original_highcontrast_flags"))
    receipt["verdict"] = "RESTORED" if receipt["restored_exactly"] else "NOT_RESTORED"
    pathlib.Path(args.out).write_text(
        json.dumps(receipt, indent=2, ensure_ascii=False), encoding="utf-8")
    print("HC-RESTORE live_flags=$%x recorded=$%x -> %s" % (
        hc.dwFlags if ok else 0,
        state.get("original_highcontrast_flags") or 0,
        receipt["verdict"]))
    return 0 if receipt["restored_exactly"] else 1


if __name__ == "__main__":
    sys.exit(main())
