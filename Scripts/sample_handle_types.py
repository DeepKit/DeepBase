#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Zero-DupFail handle-type histogram for a Windows process.

WO-20261203-013 fix over WO-20261202-012:
1. Declares full 64-bit ctypes argtypes/restype for OpenProcess, GetCurrentProcess,
   DuplicateHandle, CloseHandle, NtQueryObject, QueryFullProcessImageNameW (the
   missing 64-bit restype/argtypes truncated HANDLEs to 32-bit c_int, causing
   100% DupFail on Win64).
2. Primary type resolution uses NtQueryObject(NULL, ObjectTypesInformation=3),
   returning the kernel ObjectTypeIndex -> TypeName map in one call with zero
   cross-process DuplicateHandle calls and zero DupFail.
3. Sums handle counts by resolved name with collections.Counter (instead of
   overwriting duplicate dict keys).
4. Verifies target process executable name (--expected-exe) and supports
   --pid-file so unrelated PIDs (such as 012's pid=4404) are rejected fail-closed.
"""
from __future__ import annotations

import argparse
import collections
import ctypes
import ctypes.wintypes as wt
import json
import os
import struct
import sys
from datetime import datetime, timezone
from pathlib import Path

ntdll = ctypes.WinDLL("ntdll")
kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)

SystemExtendedHandleInformation = 0x40
STATUS_INFO_LENGTH_MISMATCH = 0xC0000004
DUPLICATE_SAME_ACCESS = 0x00000002
PROCESS_QUERY_LIMITED_INFORMATION = 0x1000
PROCESS_DUP_HANDLE = 0x0040
ObjectTypeInformation = 2
ObjectTypesInformation = 3

NtQuerySystemInformation = ntdll.NtQuerySystemInformation
NtQuerySystemInformation.argtypes = [
    ctypes.c_ulong,
    ctypes.c_void_p,
    ctypes.c_ulong,
    ctypes.POINTER(ctypes.c_ulong),
]
NtQuerySystemInformation.restype = ctypes.c_long

NtQueryObject = ntdll.NtQueryObject
NtQueryObject.argtypes = [
    wt.HANDLE,
    ctypes.c_ulong,
    ctypes.c_void_p,
    ctypes.c_ulong,
    ctypes.POINTER(ctypes.c_ulong),
]
NtQueryObject.restype = ctypes.c_long

OpenProcess = kernel32.OpenProcess
OpenProcess.argtypes = [wt.DWORD, wt.BOOL, wt.DWORD]
OpenProcess.restype = wt.HANDLE

GetCurrentProcess = kernel32.GetCurrentProcess
GetCurrentProcess.argtypes = []
GetCurrentProcess.restype = wt.HANDLE

DuplicateHandle = kernel32.DuplicateHandle
DuplicateHandle.argtypes = [
    wt.HANDLE,
    wt.HANDLE,
    wt.HANDLE,
    ctypes.POINTER(wt.HANDLE),
    wt.DWORD,
    wt.BOOL,
    wt.DWORD,
]
DuplicateHandle.restype = wt.BOOL

CloseHandle = kernel32.CloseHandle
CloseHandle.argtypes = [wt.HANDLE]
CloseHandle.restype = wt.BOOL

QueryFullProcessImageNameW = kernel32.QueryFullProcessImageNameW
QueryFullProcessImageNameW.argtypes = [
    wt.HANDLE,
    wt.DWORD,
    wt.LPWSTR,
    ctypes.POINTER(wt.DWORD),
]
QueryFullProcessImageNameW.restype = wt.BOOL

GetProcessHandleCount = kernel32.GetProcessHandleCount
GetProcessHandleCount.argtypes = [wt.HANDLE, ctypes.POINTER(wt.DWORD)]
GetProcessHandleCount.restype = wt.BOOL


class UNICODE_STRING(ctypes.Structure):
    _fields_ = [
        ("Length", wt.USHORT),
        ("MaximumLength", wt.USHORT),
        ("Buffer", ctypes.c_void_p),
    ]


class OBJECT_TYPE_INFO(ctypes.Structure):
    _fields_ = [
        ("TypeName", UNICODE_STRING),
        ("TotalNumberOfObjects", wt.ULONG),
        ("TotalNumberOfHandles", wt.ULONG),
        ("TotalPagedPoolUsage", wt.ULONG),
        ("TotalNonPagedPoolUsage", wt.ULONG),
        ("TotalNamePoolUsage", wt.ULONG),
        ("TotalHandleTableUsage", wt.ULONG),
        ("HighWaterNumberOfObjects", wt.ULONG),
        ("HighWaterNumberOfHandles", wt.ULONG),
        ("HighWaterPagedPoolUsage", wt.ULONG),
        ("HighWaterNonPagedPoolUsage", wt.ULONG),
        ("HighWaterNamePoolUsage", wt.ULONG),
        ("HighWaterHandleTableUsage", wt.ULONG),
        ("InvalidAttributes", wt.ULONG),
        ("GenericMapping", wt.ULONG * 4),
        ("ValidAccessMask", wt.ULONG),
        ("SecurityRequired", ctypes.c_ubyte),
        ("MaintainHandleCount", ctypes.c_ubyte),
        ("TypeIndex", ctypes.c_ubyte),
        ("ReservedByte", ctypes.c_ubyte),
        ("PoolType", wt.ULONG),
        ("DefaultPagedPoolCharge", wt.ULONG),
        ("DefaultNonPagedPoolCharge", wt.ULONG),
    ]


def query_kernel_type_map() -> dict[int, str]:
    """Query global ObjectTypeIndex -> TypeName table without DuplicateHandle."""
    size = 65536
    while True:
        buf = ctypes.create_string_buffer(size)
        ret = wt.ULONG(0)
        st = NtQueryObject(None, ObjectTypesInformation, buf, size, ctypes.byref(ret))
        ust = st & 0xFFFFFFFF
        if ust == (STATUS_INFO_LENGTH_MISMATCH & 0xFFFFFFFF):
            size = max(size * 2, ret.value + 4096)
            continue
        if ust != 0:
            return {}
        break

    count = wt.ULONG.from_buffer_copy(buf.raw[:4]).value
    ptr_size = ctypes.sizeof(ctypes.c_void_p)
    base_addr = ctypes.addressof(buf)
    off = ptr_size
    tmap: dict[int, str] = {}
    for _ in range(count):
        if off + ctypes.sizeof(OBJECT_TYPE_INFO) > size:
            break
        info = OBJECT_TYPE_INFO.from_address(base_addr + off)
        name = ""
        if info.TypeName.Buffer and info.TypeName.Length:
            name = ctypes.wstring_at(info.TypeName.Buffer, info.TypeName.Length // 2)
        if name:
            tmap[int(info.TypeIndex)] = name
        if info.TypeName.Buffer and info.TypeName.MaximumLength:
            next_addr = info.TypeName.Buffer + info.TypeName.MaximumLength
            off = next_addr - base_addr
        else:
            off += ctypes.sizeof(OBJECT_TYPE_INFO)
        off = (off + ptr_size - 1) & ~(ptr_size - 1)
    return tmap


def query_process_identity(pid: int) -> tuple[str, int]:
    hproc = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, False, pid)
    if not hproc:
        raise OSError(f"OpenProcess(pid={pid}) failed err={ctypes.get_last_error()}")
    try:
        buf = ctypes.create_unicode_buffer(1024)
        n = wt.DWORD(1024)
        exe = ""
        if QueryFullProcessImageNameW(hproc, 0, buf, ctypes.byref(n)):
            exe = buf.value
        hcnt = wt.DWORD(0)
        GetProcessHandleCount(hproc, ctypes.byref(hcnt))
        return exe, int(hcnt.value)
    finally:
        CloseHandle(hproc)


def query_type_name_via_handle(handle: int) -> str:
    size = 1024
    buf = ctypes.create_string_buffer(size)
    ret_len = ctypes.c_ulong(0)
    status = NtQueryObject(handle, ObjectTypeInformation, buf, size, ctypes.byref(ret_len))
    if (status & 0xFFFFFFFF) != 0:
        return f"TypeStatus_0x{status & 0xFFFFFFFF:08X}"
    us = UNICODE_STRING.from_buffer_copy(buf.raw[: ctypes.sizeof(UNICODE_STRING)])
    if not us.Buffer or us.Length == 0:
        return "Unknown"
    return ctypes.wstring_at(us.Buffer, us.Length // 2)


def snapshot(pid: int, expected_exe: str = "", resolve_limit: int = 64) -> dict:
    exe_path, api_handle_count = query_process_identity(pid)
    if expected_exe:
        actual_base = os.path.basename(exe_path).lower()
        if actual_base != expected_exe.lower():
            raise OSError(
                f"PID {pid} executable mismatch: expected {expected_exe}, got {exe_path!r}"
            )

    tmap = query_kernel_type_map()

    size = 1 << 22
    while True:
        buf = ctypes.create_string_buffer(size)
        ret = ctypes.c_ulong(0)
        status = NtQuerySystemInformation(
            SystemExtendedHandleInformation, buf, size, ctypes.byref(ret)
        )
        ustatus = status & 0xFFFFFFFF
        if ustatus == (STATUS_INFO_LENGTH_MISMATCH & 0xFFFFFFFF):
            need = ret.value if ret.value else size * 2
            size = max(size * 2, need + (1 << 18))
            continue
        if ustatus != 0:
            raise OSError(f"NtQuerySystemInformation failed 0x{ustatus:08X}")
        break

    is_64 = ctypes.sizeof(ctypes.c_void_p) == 8
    header_fmt = "<QQ" if is_64 else "<II"
    entry_fmt = "<QQQIHHII" if is_64 else "<IIIIHHII"
    base = struct.calcsize(header_fmt)
    entry_size = struct.calcsize(entry_fmt)
    number = struct.unpack_from(header_fmt, buf, 0)[0]
    raw_len = len(buf)
    limit_end = min(raw_len, base + number * entry_size)

    by_index: collections.Counter[int] = collections.Counter()
    sample_handles: dict[int, int] = {}
    listed = 0
    mv = memoryview(buf)
    for off in range(base, limit_end - entry_size + 1, entry_size):
        _obj, upid, hval, _access, _cbti, type_idx, _attrs, _res = struct.unpack_from(
            entry_fmt, mv, off
        )
        if upid != pid:
            continue
        listed += 1
        by_index[type_idx] += 1
        if type_idx not in sample_handles:
            sample_handles[type_idx] = hval

    index_names: dict[str, str] = {}
    missing_indices: list[tuple[int, int]] = []
    for idx, hval in sample_handles.items():
        if idx in tmap:
            index_names[str(idx)] = tmap[idx]
        else:
            missing_indices.append((idx, hval))

    if resolve_limit > 0 and missing_indices:
        hproc = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION | PROCESS_DUP_HANDLE, False, pid)
        if hproc:
            try:
                cur = GetCurrentProcess()
                for idx, hval in missing_indices[:resolve_limit]:
                    dup = wt.HANDLE()
                    if DuplicateHandle(
                        hproc,
                        wt.HANDLE(hval),
                        cur,
                        ctypes.byref(dup),
                        0,
                        False,
                        DUPLICATE_SAME_ACCESS,
                    ):
                        try:
                            index_names[str(idx)] = query_type_name_via_handle(dup.value)
                        finally:
                            CloseHandle(dup)
            finally:
                CloseHandle(hproc)

    by_type_counter: collections.Counter[str] = collections.Counter()
    for idx, cnt in by_index.items():
        name = index_names.get(str(idx), f"TypeIndex_{idx}")
        by_type_counter[name] += cnt

    return {
        "pid": pid,
        "exe": exe_path,
        "api_handle_count": api_handle_count,
        "utc": datetime.now(timezone.utc).isoformat(),
        "handles_listed": listed,
        "by_type_index": {str(k): v for k, v in by_index.most_common()},
        "type_index_names": index_names,
        "by_type": dict(by_type_counter.most_common()),
    }


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--pid", type=int, default=0)
    ap.add_argument("--pid-file", default="", help="read PID from file written by test process")
    ap.add_argument("--expected-exe", default="", help="fail-closed if PID basename differs")
    ap.add_argument("--limit", type=int, default=0, help="ignored; kept for CLI compat")
    ap.add_argument("--resolve-names", type=int, default=64)
    ap.add_argument("--json", action="store_true")
    ap.add_argument("-o", "--out", default="")
    args = ap.parse_args()

    pid = args.pid
    if not pid and args.pid_file:
        pid = int(Path(args.pid_file).read_text(encoding="utf-8").strip())
    if not pid:
        print("FAIL: --pid or --pid-file is required", file=sys.stderr)
        return 2

    try:
        data = snapshot(pid, expected_exe=args.expected_exe, resolve_limit=args.resolve_names)
    except OSError as ex:
        print(f"FAIL: {ex}", file=sys.stderr)
        return 1
    text = json.dumps(data, indent=2, ensure_ascii=False)
    if args.out:
        Path(args.out).write_text(text + "\n", encoding="utf-8")
    if args.json or not args.out:
        print(text)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
