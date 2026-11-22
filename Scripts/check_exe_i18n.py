#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
check_exe_i18n.py - 交付 EXE 中文 i18n 乱码守卫（DeepBase 编码防腐硬纪律）

依据 AGENTS.md 项目条款：中文 Delphi 源码必须带 UTF-8 BOM，编译后产物必须经
乱码扫描确保 0 乱码。BOM 丢失时 dcc64 按系统 ANSI(GBK) 读源码，中文会变成
固定 mojibake（如「当前」->「褰撳墠」）。本脚本对每个期望中文串做双向断言：

  1. 正向：该串以 UTF-16LE 原样出现在 EXE 中（源码中文被正确编译为宽字符串）
  2. 反向：该串按 GBK 误读得到的 mojibake 形态不在 EXE 中（没有发生 BOM 丢失误编译）

之所以不裸扫 U+FFFD 字节：x64 代码段里 call rel32 等指令天然包含 0xFD 0xFF
字节，全字节匹配必然误报；只有「正确串在 + 误读串不在」才是可复现的乱码判据。

用法：
  python Scripts/check_exe_i18n.py <exe路径> [--expect <中文串> ...] [--json]

  - <exe路径>：必填，要扫描的二进制产物
  - --expect <串>：可重复；中文串同时做正向命中和 mojibake 缺席校验
  - --json：以 JSON 输出结果

退出码：
  0 = 全部 --expect 串正向命中且 mojibake 缺席
  1 = 某个串正向缺失，或其 mojibake 形态出现（打印明细）
  2 = 参数错误 / 文件不可读
"""
from __future__ import annotations

import json
import sys
from pathlib import Path
from typing import List, Optional, Tuple


def parse_args(argv: List[str]):
    as_json = "--json" in argv
    expect: List[str] = []
    exe = None
    i = 0
    while i < len(argv):
        a = argv[i]
        if a == "--json":
            i += 1
            continue
        if a == "--expect":
            if i + 1 >= len(argv):
                raise ValueError("--expect 缺少参数")
            expect.append(argv[i + 1])
            i += 2
            continue
        if a.startswith("-"):
            raise ValueError("未知参数 %s" % a)
        if exe is not None:
            raise ValueError("只能指定一个 exe 路径")
        exe = a
        i += 1
    if exe is None:
        raise ValueError("缺少 exe 路径")
    return Path(exe), expect, as_json


def gbk_mojibake(text: str) -> Optional[str]:
    """源码 UTF-8 字节被 GBK 误读得到的字符串；不可误读则 None。"""
    try:
        moji = text.encode("utf-8").decode("gbk")
    except UnicodeDecodeError:
        return None
    return moji if moji != text else None


def check(data: bytes, expect: List[str]) -> Tuple[List[dict], bool]:
    rows: List[dict] = []
    ok = True
    for s in expect:
        hit_ok = s.encode("utf-16-le") in data
        moji = gbk_mojibake(s)
        moji_present = False
        if moji is not None:
            moji_present = moji.encode("utf-16-le") in data
        row_ok = hit_ok and not moji_present
        ok = ok and row_ok
        rows.append({
            "text": s,
            "utf16le_hit": hit_ok,
            "gbk_mojibake": moji,
            "mojibake_present": moji_present,
            "result": "OK" if row_ok else "FAIL",
        })
    return rows, ok


def main() -> int:
    try:
        exe, expect, as_json = parse_args(sys.argv[1:])
    except ValueError as exc:
        print("ERROR %s" % exc, file=sys.stderr)
        return 2
    if not exe.is_file():
        print("ERROR 文件不存在 %s" % exe, file=sys.stderr)
        return 2
    data = exe.read_bytes()
    rows, ok = check(data, expect)

    if as_json:
        print(json.dumps({
            "exe": str(exe),
            "bytes": len(data),
            "checks": rows,
            "result": "OK" if ok else "FAIL",
        }, ensure_ascii=False, indent=2))
    else:
        print("EXE %s (%d bytes)" % (exe, len(data)))
        for row in rows:
            flag = "OK  " if row["result"] == "OK" else "FAIL"
            moji = row["gbk_mojibake"] if row["gbk_mojibake"] is not None else "(该串无合法GBK误读形态)"
            print("%s %-8s utf16le命中=%-5s GBK误读=%r 误读出现=%s"
                  % (flag, row["text"], row["utf16le_hit"], moji, row["mojibake_present"]))
        print("RESULT %s" % ("OK" if ok else "FAIL"))
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
