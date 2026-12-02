#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Fast handle-type histogram for a PID via NtQuerySystemInformation.

WO-20261202-012: Sysinternals handle64.exe unavailable. Uses ObjectTypeIndex
counts (no DuplicateHandle/NtQueryObject per handle) so sampling stays cheap
during a live DeepBaseTests run. Optional --resolve-names maps a few indices.
"""
from __future__ import annotations

import argparse
import collections
import ctypes
import ctypes.wintypes as wt
import json
import sys
from datetime import datetime, timezone

ntdll = ctypes.WinDLL("ntdll")
kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)

SystemExtendedHandleInformation = 0x40
STATUS_INFO_LENGTH_MISMATCH = 0xC0000004
DUPLICATE_SAME_ACCESS = 0x00000002
ProcessQueryLimitedInformation = 0x1000
PROCESS_DUP_HANDLE = 0x0040
ObjectTypeInformation = 2

NtQuerySystemInformation = ntdll.NtQuerySystemInformation
NtQuerySystemInformation.argtypes = [
    ctypes.c_ulong,
    ctypes.c_void_p,
    ctypes.c_ulong,
    ctypes.POINTER(ctypes.c_ulong),
]
NtQueryObject = ntdll.NtQueryObject
DuplicateHandle = kernel32.DuplicateHandle
OpenProcess = kernel32.OpenProcess
CloseHandle = kernel32.CloseHandle
GetCurrentProcess = kernel32.GetCurrentProcess


class SYSTEM_HANDLE_TABLE_ENTRY_INFO_EX(ctypes.Structure):
    _fields_ = [
        ("Object", ctypes.c_void_p),
        ("UniqueProcessId", ctypes.c_size_t),
        ("HandleValue", ctypes.c_size_t),
        ("GrantedAccess", ctypes.c_ulong),
        ("CreatorBackTraceIndex", ctypes.c_ushort),
        ("ObjectTypeIndex", ctypes.c_ushort),
        ("HandleAttributes", ctypes.c_ulong),
        ("Reserved", ctypes.c_ulong),
    ]


class UNICODE_STRING(ctypes.Structure):
    _fields_ = [
        ("Length", wt.USHORT),
        ("MaximumLength", wt.USHORT),
        ("Buffer", ctypes.c_wchar_p),
    ]


def query_type_name(handle: int) -> str:
    size = 1024
    buf = ctypes.create_string_buffer(size)
    ret_len = ctypes.c_ulong(0)
    status = NtQueryObject(handle, ObjectTypeInformation, buf, size, ctypes.byref(ret_len))
    if status != 0:
        return f"type_status_0x{status & 0xFFFFFFFF:08X}"
    us = UNICODE_STRING.from_buffer_copy(buf.raw[: ctypes.sizeof(UNICODE_STRING)])
    if not us.Buffer or us.Length == 0:
        return "Unknown"
    return ctypes.wstring_at(us.Buffer, us.Length // 2)


def snapshot(pid: int, resolve_limit: int = 16) -> dict:
    size = 1 << 20
    while True:
        buf = ctypes.create_string_buffer(size)
        ret = ctypes.c_ulong(0)
        status = NtQuerySystemInformation(
            SystemExtendedHandleInformation, buf, size, ctypes.byref(ret)
        )
        ustatus = status & 0xFFFFFFFF
        if ustatus == (STATUS_INFO_LENGTH_MISMATCH & 0xFFFFFFFF):
            need = ret.value if ret.value else size * 2
            size = max(size * 2, need + (1 << 16))
            continue
        if ustatus != 0:
            raise OSError(f"NtQuerySystemInformation failed 0x{ustatus:08X}")
        break

    number = ctypes.c_size_t.from_buffer_copy(buf.raw[: ctypes.sizeof(ctypes.c_size_t)]).value
    entry_size = ctypes.sizeof(SYSTEM_HANDLE_TABLE_ENTRY_INFO_EX)
    base = ctypes.sizeof(ctypes.c_size_t) * 2
    by_index: collections.Counter[int] = collections.Counter()
    sample_handles: dict[int, int] = {}
    listed = 0
    for i in range(number):
        off = base + i * entry_size
        if off + entry_size > len(buf.raw):
            break
        e = SYSTEM_HANDLE_TABLE_ENTRY_INFO_EX.from_buffer_copy(buf.raw[off : off + entry_size])
        if e.UniqueProcessId != pid:
            continue
        listed += 1
        by_index[e.ObjectTypeIndex] += 1
        if e.ObjectTypeIndex not in sample_handles:
            sample_handles[e.ObjectTypeIndex] = e.HandleValue

    index_names: dict[str, str] = {}
    if resolve_limit > 0 and sample_handles:
        hproc = OpenProcess(ProcessQueryLimitedInformation | PROCESS_DUP_HANDLE, False, pid)
        if not hproc:
            raise OSError(f"OpenProcess failed err={ctypes.get_last_error()}")
        try:
            for idx, hval in list(sample_handles.items())[:resolve_limit]:
                dup = wt.HANDLE()
                if not DuplicateHandle(
                    hproc,
                    wt.HANDLE(hval),
                    GetCurrentProcess(),
                    ctypes.byref(dup),
                    0,
                    False,
                    DUPLICATE_SAME_ACCESS,
                ):
                    index_names[str(idx)] = "DupFail"
                    continue
                try:
                    index_names[str(idx)] = query_type_name(dup.value)
                finally:
                    CloseHandle(dup)
        finally:
            CloseHandle(hproc)

    by_type = {
        index_names.get(str(idx), f"TypeIndex_{idx}"): cnt
        for idx, cnt in by_index.most_common()
    }
    return {
        "pid": pid,
        "utc": datetime.now(timezone.utc).isoformat(),
        "handles_listed": listed,
        "by_type_index": {str(k): v for k, v in by_index.most_common()},
        "type_index_names": index_names,
        "by_type": by_type,
    }


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--pid", type=int, required=True)
    ap.add_argument("--limit", type=int, default=0, help="ignored; kept for CLI compat")
    ap.add_argument("--resolve-names", type=int, default=24)
    ap.add_argument("--json", action="store_true")
    ap.add_argument("-o", "--out", default="")
    args = ap.parse_args()
    try:
        data = snapshot(args.pid, resolve_limit=args.resolve_names)
    except OSError as ex:
        print(f"FAIL: {ex}", file=sys.stderr)
        return 1
    text = json.dumps(data, indent=2, ensure_ascii=False)
    if args.out:
        open(args.out, "w", encoding="utf-8").write(text + "\n")
    if args.json or not args.out:
        print(text)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
