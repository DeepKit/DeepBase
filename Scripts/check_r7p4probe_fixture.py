#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
check_r7p4probe_fixture.py - R7P4Probe.bpl stale-fixture guard (WO-20261202-012)

Rebuilds Tests/Regression/R7P4Probe.dpk into .tmp/r7p4/ and compares PE section
raw bytes (especially CODE/.text) against the committed fixture, ignoring the
COFF TimeDateStamp. Exit 0 = match; 1 = mismatch / rebuild failure.

Usage:
  python Scripts/check_r7p4probe_fixture.py [--no-rebuild] [--json]
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import struct
import subprocess
import sys
from pathlib import Path
from typing import Dict, List, Tuple


REPO = Path(__file__).resolve().parents[1]
DPK = REPO / "Tests" / "Regression" / "R7P4Probe.dpk"
COMMITTED = REPO / "Tests" / "Regression" / "R7P4Probe.bpl"
TMP_ROOT = REPO / ".tmp" / "r7p4"
TMP_DCU = TMP_ROOT / "dcu"
TMP_BPL_DIR = TMP_ROOT / "bpl"
REBUILT = TMP_BPL_DIR / "R7P4Probe.bpl"


def pe_sections(path: Path) -> Tuple[bytes, int, Dict[str, dict]]:
    data = path.read_bytes()
    if data[:2] != b"MZ":
        raise ValueError(f"not MZ: {path}")
    e_lfanew = struct.unpack_from("<I", data, 0x3C)[0]
    if data[e_lfanew : e_lfanew + 4] != b"PE\0\0":
        raise ValueError(f"not PE: {path}")
    coff = e_lfanew + 4
    num_sections = struct.unpack_from("<H", data, coff + 2)[0]
    timedate = struct.unpack_from("<I", data, coff + 4)[0]
    size_opt = struct.unpack_from("<H", data, coff + 16)[0]
    sec_off = coff + 20 + size_opt
    sections: Dict[str, dict] = {}
    for i in range(num_sections):
        off = sec_off + i * 40
        name = data[off : off + 8].split(b"\0", 1)[0].decode("ascii", "replace")
        vsize, va, rawsize, rawptr = struct.unpack_from("<IIII", data, off + 8)
        raw = data[rawptr : rawptr + rawsize]
        sections[name] = {
            "vsize": vsize,
            "va": va,
            "rawsize": rawsize,
            "rawptr": rawptr,
            "sha256": hashlib.sha256(raw).hexdigest(),
            "raw": raw,
        }
    return data, timedate, sections


def code_section_names(sections: Dict[str, dict]) -> List[str]:
    preferred = [n for n in (".text", "CODE", "code") if n in sections]
    if preferred:
        return preferred
    # Fallback: largest executable-looking section by raw size
    if not sections:
        return []
    return [max(sections.items(), key=lambda kv: kv[1]["rawsize"])[0]]


def find_dcc64() -> Path:
    bds = os.environ.get("BDS") or r"D:\Program Files (x86)\Embarcadero\Studio\37.0"
    cand = Path(bds) / "bin" / "dcc64.exe"
    if not cand.is_file():
        raise FileNotFoundError(f"dcc64 not found: {cand}")
    return cand


def rebuild() -> None:
    TMP_DCU.mkdir(parents=True, exist_ok=True)
    TMP_BPL_DIR.mkdir(parents=True, exist_ok=True)
    dcc = find_dcc64()
    u = f"{TMP_DCU};{REPO / 'Core'}"
    cmd = [
        str(dcc),
        "-B",
        "-Q",
        f"-N0{TMP_DCU}",
        f"-LE{TMP_BPL_DIR}",
        f"-LN{TMP_BPL_DIR}",
        f"-U{u}",
        f"-O{TMP_DCU}",
        str(DPK),
    ]
    proc = subprocess.run(cmd, cwd=str(REPO), capture_output=True, text=True)
    log = TMP_ROOT / "rebuild.log"
    log.write_text(
        "CMD: " + " ".join(cmd) + "\n" + proc.stdout + proc.stderr,
        encoding="utf-8",
    )
    if proc.returncode != 0 or not REBUILT.is_file():
        raise RuntimeError(
            f"rebuild failed exit={proc.returncode}; see {log}"
        )


def compare(committed: Path, rebuilt: Path) -> dict:
    a_data, a_ts, a_secs = pe_sections(committed)
    b_data, b_ts, b_secs = pe_sections(rebuilt)
    names = sorted(set(a_secs) | set(b_secs))
    per = {}
    for name in names:
        sa, sb = a_secs.get(name), b_secs.get(name)
        if sa is None or sb is None:
            per[name] = {"same": False, "reason": "missing"}
            continue
        per[name] = {
            "same": sa["raw"] == sb["raw"],
            "rawsize_a": sa["rawsize"],
            "rawsize_b": sb["rawsize"],
            "sha256_a": sa["sha256"],
            "sha256_b": sb["sha256"],
        }
    code_names = code_section_names(a_secs)
    code_ok = all(per.get(n, {}).get("same") for n in code_names)
    # Full file equal after zeroing COFF TimeDateStamp
    a_norm = bytearray(a_data)
    b_norm = bytearray(b_data)
    e_a = struct.unpack_from("<I", a_data, 0x3C)[0]
    e_b = struct.unpack_from("<I", b_data, 0x3C)[0]
    struct.pack_into("<I", a_norm, e_a + 8, 0)
    struct.pack_into("<I", b_norm, e_b + 8, 0)
    return {
        "committed": str(committed),
        "rebuilt": str(rebuilt),
        "size_a": len(a_data),
        "size_b": len(b_data),
        "timedate_a": a_ts,
        "timedate_b": b_ts,
        "code_sections": code_names,
        "code_section_match": code_ok,
        "timestamp_normalized_full_match": bytes(a_norm) == bytes(b_norm),
        "per_section": per,
    }


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--no-rebuild", action="store_true")
    ap.add_argument("--json", action="store_true")
    args = ap.parse_args()
    if not COMMITTED.is_file():
        print(f"MISSING committed fixture: {COMMITTED}", file=sys.stderr)
        return 1
    if not args.no_rebuild:
        try:
            rebuild()
        except Exception as ex:
            print(f"REBUILD_FAIL: {ex}", file=sys.stderr)
            return 1
    if not REBUILT.is_file():
        print(f"MISSING rebuilt: {REBUILT}", file=sys.stderr)
        return 1
    result = compare(COMMITTED, REBUILT)
    # Drop bulky nested if present
    if "sections" in result:
        result["section_names"] = list(result["per_section"].keys())
        del result["sections"]
    if args.json:
        print(json.dumps(result, indent=2, ensure_ascii=False))
    else:
        print(f"committed={COMMITTED} size={result['size_a']}")
        print(f"rebuilt={REBUILT} size={result['size_b']}")
        print(f"timedate committed={result['timedate_a']} rebuilt={result['timedate_b']}")
        print(f"code_sections={result['code_sections']} match={result['code_section_match']}")
        print(
            "timestamp_normalized_full_match="
            f"{result['timestamp_normalized_full_match']}"
        )
        for name, info in result["per_section"].items():
            print(f"  section {name}: same={info.get('same')} {info}")
        print("RESULT OK" if result["code_section_match"] else "RESULT MISMATCH")
    return 0 if result["code_section_match"] else 1


if __name__ == "__main__":
    sys.exit(main())
