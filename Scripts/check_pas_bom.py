#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
check_pas_bom.py - 中文 Delphi 源码 UTF-8 BOM 守卫（DeepBase 编码防腐硬纪律）

依据 AGENTS.md 项目条款：所有含中文的 Delphi 源码（.pas/.dpr/.dfm）必须带
UTF-8 BOM（EF BB BF），否则 dcc64 按系统 ANSI(GBK) 编译会产生二进制乱码。
本脚本在编译前运行，对交付件定点校验，可选 --fix 仅为「UTF-8 无 BOM」补 BOM；
GBK 等非 UTF-8 编码不做自动转码，报 NON_UTF8 交人工处理，避免破坏源文件。

用法：
  python Scripts/check_pas_bom.py [--fix] [--json] [路径 ...]
  - 不传路径：扫描仓库 Core/Features/Persistence/VCL/FMX/Governance/doQry/Tests
    下的 .pas/.dpr/.dfm（含历史欠账，会如实报出）
  - 传文件：仅校验该文件
  - 传目录：递归校验其中的 .pas/.dpr/.dfm

退出码：
  0 = 全部合规（含中文文件均带 BOM；纯 ASCII 文件不要求 BOM）
  1 = 存在缺 BOM 的含中文文件，或非 UTF-8 编码待人工转码
  2 = 参数错误 / 文件不可读
"""
from __future__ import annotations

import json
import sys
from pathlib import Path
from typing import Iterable, List

BOM = b"\xef\xbb\xbf"
SOURCE_SUFFIXES = (".pas", ".dpr", ".dfm")
DEFAULT_DIRS = (
    "Core", "Features", "Persistence", "VCL", "FMX",
    "Governance", "doQry", "Tests",
)


def is_cjk(ch: str) -> bool:
    o = ord(ch)
    return (
        0x3400 <= o <= 0x4DBF    # CJK 扩展 A
        or 0x4E00 <= o <= 0x9FFF  # CJK 统一表意文字
        or 0xF900 <= o <= 0xFAFF  # CJK 兼容表意文字
    )


def classify(raw: bytes) -> str:
    """返回 bom / utf8-no-bom / non-utf8 / ascii。"""
    if raw.startswith(BOM):
        return "bom"
    try:
        text = raw.decode("utf-8")
    except UnicodeDecodeError:
        return "non-utf8"
    return "utf8-no-bom" if any(is_cjk(c) for c in text) else "ascii"


def iter_targets(args: Iterable[str]) -> List[Path]:
    roots: List[Path] = []
    if not args:
        root = Path(__file__).resolve().parents[1]
        roots = [root / d for d in DEFAULT_DIRS]
    else:
        roots = [Path(a) for a in args]
    out: List[Path] = []
    for r in roots:
        if r.is_file():
            if r.suffix.lower() in SOURCE_SUFFIXES:
                out.append(r)
        elif r.is_dir():
            for p in r.rglob("*"):
                if p.is_file() and p.suffix.lower() in SOURCE_SUFFIXES:
                    out.append(p)
        else:
            raise FileNotFoundError(str(r))
    return sorted(set(out))


def main() -> int:
    fix = "--fix" in sys.argv[1:]
    as_json = "--json" in sys.argv[1:]
    args = [a for a in sys.argv[1:] if a not in ("--fix", "--json")]
    try:
        targets = iter_targets(args)
    except (FileNotFoundError, OSError) as exc:
        print("ERROR %s" % exc, file=sys.stderr)
        return 2

    rows = []
    bad = 0
    for p in targets:
        try:
            raw = p.read_bytes()
        except OSError as exc:
            print("ERROR unreadable %s: %s" % (p, exc), file=sys.stderr)
            return 2
        state = classify(raw)
        action = ""
        if state == "utf8-no-bom" and fix:
            p.write_bytes(BOM + raw)
            state, action = "bom", "FIXED"
        elif state == "utf8-no-bom":
            bad += 1
            action = "MISSING_BOM"
        elif state == "non-utf8":
            bad += 1
            action = "NON_UTF8_NEEDS_MANUAL_CONVERT"
        rows.append({"file": str(p), "state": state, "action": action})

    if as_json:
        print(json.dumps(rows, ensure_ascii=False, indent=2))
    else:
        for row in rows:
            if row["action"]:
                print("%-20s %-32s %s" % (row["state"], row["action"], row["file"]))
        print("FILES=%d BAD=%d FIX=%s" % (len(rows), bad, fix))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
