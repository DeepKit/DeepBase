#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Verify MANIFEST-s18-blob-sha256.txt against committed blobs (not worktree bytes).

Why this exists: core.autocrlf=true normalizes CRLF on commit, so `sha256sum -c`
against the working tree cannot validate a blob manifest. This verifier uses
  git show HEAD:<S16_REL>/<name> | sha256sum
semantics instead, and prints sha256sum -c-like lines plus a summary.
"""
import hashlib
import subprocess
from pathlib import Path

ROOT = Path("D:/_Progs/02Business/DeepBase")
EVID = ROOT / "ci-logs/WO-20261106-MC3/q7/s16"
S16_REL = "ci-logs/WO-20261106-MC3/q7/s16"
MANIFEST = EVID / "MANIFEST-s18-blob-sha256.txt"


def main():
    rows = []
    for raw in MANIFEST.read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        h, name = line.split(None, 1)
        rows.append((h, name.lstrip("*")))

    ok = 0
    fail = 0
    for declared, name in rows:
        rel = S16_REL + "/" + name.lstrip("./")
        r = subprocess.run(["git", "-C", str(ROOT), "show", "HEAD:" + rel],
                           stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
        if r.returncode != 0:
            print(f"{name}: FAILED (git show exited {r.returncode})")
            fail += 1
            continue
        got = hashlib.sha256(r.stdout).hexdigest()
        if got == declared:
            print(f"{name}: OK")
            ok += 1
        else:
            print(f"{name}: FAILED (declared={declared} blob={got})")
            fail += 1
    print(f"COUNT={len(rows)} OK={ok} FAIL={fail} MODE=COMMITTED_BLOB")
    raise SystemExit(0 if fail == 0 else 1)


if __name__ == "__main__":
    main()
