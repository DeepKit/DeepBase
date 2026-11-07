#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Verify MANIFEST-s18-d7-blob-sha256.txt against committed blobs at current HEAD.

§18.2(1): a manifest must anchor committed blob bytes. sha256sum -c CANNOT be
used against the worktree here (core.autocrlf=true may normalize bytes), so this
script re-reads every object from version control with `git show HEAD:<path>`.

Run AFTER the H15 commit that admits the manifests. Emits an OK/FAIL line per
file plus totals, so the raw stdout can be archived as evidence.
"""
import hashlib
import subprocess
import sys
from pathlib import Path

# §18.2(2): pure LF stdout, CR=0, so the committed blob equals the worktree bytes.
sys.stdout.reconfigure(newline="\n")

ROOT = Path("D:/_Progs/02Business/DeepBase")
EVID = ROOT / "ci-logs/WO-20261106-MC3/q7/s16"
S16_REL = "ci-logs/WO-20261106-MC3/q7/s16"
MANIFEST = EVID / "MANIFEST-s18-d7-blob-sha256.txt"


def main():
    head = subprocess.run(["git", "-C", str(ROOT), "rev-parse", "HEAD"],
                          capture_output=True, text=True, check=True).stdout.strip()
    print(f"ANCHOR_HEAD={head}")
    print(f"MANIFEST={MANIFEST.name}")
    ok = fail = missing = 0
    for raw in MANIFEST.read_bytes().decode("utf-8").splitlines():
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        declared, name = line.split(None, 1)
        rel = name.lstrip("*")
        while rel.startswith("./"):
            rel = rel[2:]
        r = subprocess.run(["git", "-C", str(ROOT), "show", "HEAD:" + S16_REL + "/" + rel],
                           stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
        if r.returncode != 0:
            print(f"{rel}: MISSING_BLOB")
            missing += 1
            continue
        got = hashlib.sha256(r.stdout).hexdigest()
        good = got == declared
        ok += 1 if good else 0
        fail += 1 if not good else 0
        print(f"{rel}: {'OK' if good else 'FAIL'} declared={declared} blob={got}")
    print(f"LINES={ok + fail + missing} OK={ok} FAIL={fail} MISSING_BLOB={missing}")
    print("VERDICT=" + ("BLOB_MANIFEST_CONSISTENT" if fail == 0 and missing == 0
                        else "BLOB_MANIFEST_INCONSISTENT"))
    return 0 if (fail == 0 and missing == 0) else 1


if __name__ == "__main__":
    sys.exit(main())
