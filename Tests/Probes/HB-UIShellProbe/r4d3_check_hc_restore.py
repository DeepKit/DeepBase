"""
r4d3_check_hc_restore.py - independent confirmation that the system high-contrast state was
restored (WO-20261025-HB-UISHELL-R4-D3 D3-3.1).

Runs as its own process, after the audit process has exited. It reads the original state the
audit recorded, queries the live system state itself, and writes its own receipt.

Pass criterion: the operational high-contrast state (the HCF_HIGHCONTRASTON bit) is back to
what it was before the audit, and the audit's own restoration claim was exact. The full flag
word is recorded for audit, but it is not the pass criterion: Windows normalises the
non-operational bits of that word (HCF_HOTKEYACTIVE / HCF_HOTKEYSOUND / HCF_INDICATOR / ...)
when the high-contrast theme is switched off, so a byte-exact comparison would test the
operating system rather than the audit. Both readings are written to the receipt either way.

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

    state = json.loads(pathlib.Path(args.state).read_text(encoding="utf-8-sig"))
    hc = HIGHCONTRASTW()
    hc.cbSize = ctypes.sizeof(HIGHCONTRASTW)
    ok = ctypes.windll.user32.SystemParametersInfoW(
        SPI_GETHIGHCONTRAST, ctypes.sizeof(hc), ctypes.byref(hc), 0)

    live_flags = hc.dwFlags if ok else None
    live_on = bool(hc.dwFlags & HCF_HIGHCONTRASTON) if ok else None
    original_flags = state.get("original_highcontrast_flags")
    original_on = bool(original_flags & HCF_HIGHCONTRASTON) if original_flags is not None else None
    audit_claimed_exact = bool(state.get("restored_exactly"))

    operational_match = bool(ok) and (live_on == original_on)
    full_flags_match = bool(ok) and (live_flags == original_flags)

    receipt = {
        "schema": "r4d3-hc-restore-independent/v1",
        "checked_at": datetime.datetime.now().astimezone().isoformat(timespec="milliseconds"),
        "spi_gethighcontrast_ok": bool(ok),
        "live_highcontrast_flags": live_flags,
        "live_highcontrast_on": live_on,
        "live_default_scheme": hc.lpszDefaultScheme if ok else None,
        "recorded_original_flags": original_flags,
        "recorded_original_highcontrast_on": original_on,
        "recorded_restored_flags": state.get("restored_highcontrast_flags"),
        "audit_claimed_restored_exactly": audit_claimed_exact,
        "operational_state_restored": operational_match,
        "full_flag_word_matches_original": full_flags_match,
        "full_flag_word_note":
            "The full flag word is recorded but is not the pass criterion: Windows "
            "normalises the non-operational bits (hotkey/sound/indicator preferences) when "
            "the high-contrast theme is switched off, so a byte-exact comparison would test "
            "the operating system rather than the audit. The operational bit "
            "(HCF_HIGHCONTRASTON) is what 'high contrast' means for the desktop.",
        "state_file": str(pathlib.Path(args.state).resolve()),
        "state_file_sha256": sha256_file(pathlib.Path(args.state).resolve()),
        "tool": {"path": str(pathlib.Path(__file__).resolve()),
                 "sha256": sha256_file(pathlib.Path(__file__).resolve())},
    }
    receipt["verdict"] = "RESTORED" if (operational_match and audit_claimed_exact) else "NOT_RESTORED"
    pathlib.Path(args.out).write_text(
        json.dumps(receipt, indent=2, ensure_ascii=False), encoding="utf-8")
    print("HC-RESTORE live_flags=$%x recorded_original=$%x on=%s/%s audit_claimed_exact=%s -> %s"
          % (live_flags or 0, original_flags or 0, live_on, original_on,
             audit_claimed_exact, receipt["verdict"]))
    return 0 if receipt["verdict"] == "RESTORED" else 1


if __name__ == "__main__":
    sys.exit(main())
