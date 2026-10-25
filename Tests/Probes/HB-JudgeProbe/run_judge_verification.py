"""WO-20261018-HB-JUDGE-001 R14 - one verification entry, one result protocol.

What changed in R14 (each item is measured, not asserted here):

  A. ONE result protocol. build_and_run produces an entry result with the
     build stage, the run stage, the parsed per-assertion verdicts and the
     validation of summary against those assertions. main, the mutant delta
     and the evidence writers consume ONLY that protocol. The old
     lost_failures / lost_passes fields and the implicit empty 'statuses'
     dictionary are gone.
  B. ONE consistency check for normal and mutant runs. A run is usable only
     when its declared count equals the real PASS+FAIL line count, its FAIL
     field equals the real FAIL line count, RESULT and exit agree with the
     verdicts, and it did not time out or die natively. "3 lines claiming
     140" is rejected on BOTH sides.
  C. A real native desktop. Python's subprocess.STARTUPINFO silently ignores
     lpDesktop (it is not one of the fields CPython forwards to
     CreateProcessW), which is why the previous child always landed on the
     inherited desktop. This entry calls CreateProcessW itself with a real
     STARTUPINFO.lpDesktop, and proves the choice with a GUI-linked Delphi
     probe that asks the OS which station/desktop IT is attached to. A failed
     readback is a failed precondition, never a warning.
  D. Every invocation owns run-NNN; the first failed attempt is never
     overwritten. A failed whole run still leaves run-summary.json.

The entry is a bounded verifier, not an execution platform. It never falls
back to a simulated model or a stale EXE.
"""

from __future__ import annotations

import argparse
import ctypes
import datetime
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import traceback
from ctypes import wintypes
from pathlib import Path

PROTOCOL_VERSION = 1
DESKTOP_DEFAULT = r"winsta0\default"

# The judge units also use DeepBase.EHAI.Types; the frozen tree keeps the
# repository layout so unit names resolve by directory.
SOURCE_SET = [
    "Core/DeepBase.EHAI.Types.pas",
    "Core/DeepBase.Judge.Types.pas",
    "Core/DeepBase.Judge.Provider.pas",
    "Core/DeepBase.Judge.Service.pas",
    "Core/DeepBase.Judge.Orchestration.pas",
    "Tests/Probes/HB-JudgeProbe/HB.JudgeProbe.dpr",
    "Tests/Probes/HB-JudgeProbe/HB.JudgeProbe.Types.pas",
    "Tests/Probes/HB-JudgeProbe/HB.JudgeProbe.Fixtures.pas",
    "Tests/Probes/HB-JudgeProbe/HB.JudgeProbe.Rework.pas",
    "Tests/Probes/HB-JudgeProbe/HB.JudgeConsumeSample.dpr",
    "Tests/Probes/HB-JudgeProbe/HB.JudgeDesktopProbe.dpr",
    "Tests/Probes/HB-JudgeProbe/Run-JudgeSelfCheck.py",
    "Tests/Probes/HB-JudgeProbe/run_judge_verification.py",
]

# Real per-entry argument contract. Probe: (core dir, output dir).
# ConsumeSample: (output dir).
ENTRIES = [
    {"name": "HB.JudgeProbe", "summary": r"TOTAL=(\d+) FAIL=(\d+)", "args": 2},
    {"name": "HB.JudgeConsumeSample", "summary": r"SCENARIOS=(\d+) FAIL=(\d+)",
     "args": 1},
]

# Both lock rollbacks live in Service.pas; only the fingerprint is in
# Orchestration.
MUTANTS = [
    {"id": "cancel-lock-inside", "file": "Core/DeepBase.Judge.Service.pas",
     "expect": "R3E"},
    {"id": "release-lock-inside", "file": "Core/DeepBase.Judge.Service.pas",
     "expect": "E12"},
    {"id": "drop-option-fingerprint",
     "file": "Core/DeepBase.Judge.Orchestration.pas", "expect": "J03"},
]

# Native NTSTATUS values are compared as UNSIGNED 32-bit values only.
NATIVE_STATUS = {0xC0000005, 0xC0000142, 0xC0000409, 0xC000013A}

ASSERTION_LINE = re.compile(r"^\[(PASS|FAIL)\]\s+(\S+)")
RESULT_LINE = re.compile(r"RESULT: (PASS|FAIL)")
NAME_OK = re.compile(r"^[A-Za-z0-9_.-]{1,128}$")

# ---------------------------------------------------------------------------
# Native process boundary (ctypes CreateProcessW, real lpDesktop)
# ---------------------------------------------------------------------------

_k32 = ctypes.WinDLL("kernel32", use_last_error=True)


class _STARTUPINFOW(ctypes.Structure):
    _fields_ = [
        ("cb", wintypes.DWORD),
        ("lpReserved", wintypes.LPWSTR),
        ("lpDesktop", wintypes.LPWSTR),
        ("lpTitle", wintypes.LPWSTR),
        ("dwX", wintypes.DWORD),
        ("dwY", wintypes.DWORD),
        ("dwXSize", wintypes.DWORD),
        ("dwYSize", wintypes.DWORD),
        ("dwXCountChars", wintypes.DWORD),
        ("dwYCountChars", wintypes.DWORD),
        ("dwFillAttribute", wintypes.DWORD),
        ("dwFlags", wintypes.DWORD),
        ("wShowWindow", wintypes.WORD),
        ("cbReserved2", wintypes.WORD),
        ("lpReserved2", ctypes.POINTER(ctypes.c_ubyte)),
        ("hStdInput", wintypes.HANDLE),
        ("hStdOutput", wintypes.HANDLE),
        ("hStdError", wintypes.HANDLE),
    ]


class _PROCESS_INFORMATION(ctypes.Structure):
    _fields_ = [
        ("hProcess", wintypes.HANDLE),
        ("hThread", wintypes.HANDLE),
        ("dwProcessId", wintypes.DWORD),
        ("dwThreadId", wintypes.DWORD),
    ]


class _SECURITY_ATTRIBUTES(ctypes.Structure):
    _fields_ = [
        ("nLength", wintypes.DWORD),
        ("lpSecurityDescriptor", wintypes.LPVOID),
        ("bInheritHandle", wintypes.BOOL),
    ]


GENERIC_READ = 0x80000000
GENERIC_WRITE = 0x40000000
FILE_SHARE_READ = 0x00000001
FILE_SHARE_WRITE = 0x00000002
CREATE_ALWAYS = 2
OPEN_EXISTING = 3
FILE_ATTRIBUTE_NORMAL = 0x80
STARTF_USESHOWWINDOW = 0x00000001
STARTF_USESTDHANDLES = 0x00000100
SW_HIDE = 0
WAIT_TIMEOUT = 0x102
CREATE_UNICODE_ENVIRONMENT = 0x00000400
FORMAT_MESSAGE_FROM_SYSTEM = 0x00001000
FORMAT_MESSAGE_IGNORE_INSERTS = 0x00000200
INVALID_HANDLE_VALUE = ctypes.c_void_p(-1).value

_k32.CreateFileW.restype = wintypes.HANDLE
_k32.CreateFileW.argtypes = [
    wintypes.LPCWSTR, wintypes.DWORD, wintypes.DWORD,
    ctypes.POINTER(_SECURITY_ATTRIBUTES), wintypes.DWORD, wintypes.DWORD,
    wintypes.HANDLE,
]
_k32.CloseHandle.argtypes = [wintypes.HANDLE]
_k32.CloseHandle.restype = wintypes.BOOL
_k32.CreateProcessW.restype = wintypes.BOOL
_k32.CreateProcessW.argtypes = [
    wintypes.LPCWSTR, wintypes.LPWSTR,
    ctypes.POINTER(_SECURITY_ATTRIBUTES),
    ctypes.POINTER(_SECURITY_ATTRIBUTES), wintypes.BOOL, wintypes.DWORD,
    wintypes.LPVOID, wintypes.LPCWSTR, ctypes.POINTER(_STARTUPINFOW),
    ctypes.POINTER(_PROCESS_INFORMATION),
]
_k32.WaitForSingleObject.restype = wintypes.DWORD
_k32.WaitForSingleObject.argtypes = [wintypes.HANDLE, wintypes.DWORD]
_k32.TerminateProcess.restype = wintypes.BOOL
_k32.TerminateProcess.argtypes = [wintypes.HANDLE, wintypes.UINT]
_k32.GetExitCodeProcess.restype = wintypes.BOOL
_k32.GetExitCodeProcess.argtypes = [wintypes.HANDLE,
                                    ctypes.POINTER(wintypes.DWORD)]
_k32.FormatMessageW.restype = wintypes.DWORD
_k32.FormatMessageW.argtypes = [
    wintypes.DWORD, ctypes.c_void_p, wintypes.DWORD, wintypes.DWORD,
    wintypes.LPWSTR, wintypes.DWORD, ctypes.c_void_p,
]


def _win_error_text(err: int) -> str:
    """Unicode system text; ctypes.FormatError decodes through ANSI."""
    buf = ctypes.create_unicode_buffer(2048)
    length = _k32.FormatMessageW(
        FORMAT_MESSAGE_FROM_SYSTEM | FORMAT_MESSAGE_IGNORE_INSERTS,
        None, err, 0, buf, len(buf), None)
    return buf.value.strip() if length else f"error {err}"


def utcnow() -> str:
    return datetime.datetime.now(datetime.timezone.utc).isoformat()


def sha256_file(path: Path) -> str:
    """Hash of the file ON DISK - never of a decoded string."""
    return hashlib.sha256(path.read_bytes()).hexdigest()


def normalise(status: int) -> int:
    return status & 0xFFFFFFFF


def _environment_block(env: dict | None):
    """Optional per-child environment (used by the control fixtures)."""
    if env is None:
        return None, None, 0
    merged = dict(os.environ)
    merged.update({str(k): str(v) for k, v in env.items()})
    text = "\0".join(f"{k}={v}" for k, v in merged.items()) + "\0\0"
    buf = ctypes.create_unicode_buffer(text, len(text) + 1)
    return buf, ctypes.cast(buf, wintypes.LPVOID), CREATE_UNICODE_ENVIRONMENT


def _create_file(path: Path, access: int, sa: _SECURITY_ATTRIBUTES):
    handle = _k32.CreateFileW(
        str(path), access, FILE_SHARE_READ | FILE_SHARE_WRITE,
        ctypes.byref(sa), CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, None)
    if handle in (None, INVALID_HANDLE_VALUE):
        raise ctypes.WinError(ctypes.get_last_error())
    return handle


def invoke_proc(label: str, argv: list[str], cwd: Path, out_dir: Path,
                timeout: int, desktop: str = DESKTOP_DEFAULT,
                reap_timeout: int = 30, env: dict | None = None) -> dict:
    """One bounded native process with a REAL STARTUPINFO.lpDesktop.

    The record always lands on disk. classification is an execution
    classification (COMPLETED / TIMED_OUT / NATIVE_EXCEPTION / SCRIPT_ERROR);
    it is never a provisional PASS - the caller finalizes it with
    finalize_record after parsing the entry's own result protocol.
    """
    out_dir.mkdir(parents=True, exist_ok=True)
    out_raw = out_dir / "stdout.raw.bin"
    err_raw = out_dir / "stderr.raw.bin"
    started = utcnow()
    rec: dict = {
        "label": label,
        "stage": label,
        "command": [str(a) for a in argv],
        "working_directory": str(cwd),
        "desktop_requested": desktop,
        "utc_start": started,
        "utc_end": None,
        "process_started": False,
        "process_id": None,
        "exit_code": None,
        "exit_unsigned": None,
        "exit_signed": None,
        "timed_out": False,
        "timeout_seconds": timeout,
        "reap_timeout_seconds": reap_timeout,
        "launch_error": None,
        "kill_error": None,
        "execution_status": None,
        "classification": None,
        "finalized": False,
        "stdout_bytes": 0,
        "stderr_bytes": 0,
        "stdout_sha256": "",
        "stderr_sha256": "",
        "environment_overrides": sorted(env) if env else [],
    }

    sa = _SECURITY_ATTRIBUTES(ctypes.sizeof(_SECURITY_ATTRIBUTES), None, True)
    hout = herr = hnin = None
    pi = _PROCESS_INFORMATION()
    process_handle = None
    try:
        hout = _create_file(out_raw, GENERIC_WRITE, sa)
        herr = _create_file(err_raw, GENERIC_WRITE, sa)
        hnin = _k32.CreateFileW(
            "NUL", GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE,
            ctypes.byref(sa), OPEN_EXISTING, 0, None)
        if hnin in (None, INVALID_HANDLE_VALUE):
            raise ctypes.WinError(ctypes.get_last_error())

        si = _STARTUPINFOW()
        si.cb = ctypes.sizeof(_STARTUPINFOW)
        si.dwFlags = STARTF_USESHOWWINDOW | STARTF_USESTDHANDLES
        si.wShowWindow = SW_HIDE
        # The field CPython's subprocess does not forward. This is the one
        # that decides which desktop the child is attached to.
        si.lpDesktop = desktop
        si.hStdInput = hnin
        si.hStdOutput = hout
        si.hStdError = herr

        env_buf, env_ptr, env_flags = _environment_block(env)
        cmdline = subprocess.list2cmdline([str(a) for a in argv])
        cmd_buf = ctypes.create_unicode_buffer(cmdline)
        ok = _k32.CreateProcessW(
            str(argv[0]), cmd_buf, None, None, True, env_flags, env_ptr,
            str(cwd), ctypes.byref(si), ctypes.byref(pi))
        if not ok:
            err = ctypes.get_last_error()
            rec["launch_error"] = f"WinError {err}: {_win_error_text(err)}"
            rec["execution_status"] = "LAUNCH_ERROR"
        else:
            process_handle = pi.hProcess
            rec["process_started"] = True
            rec["process_id"] = pi.dwProcessId
            wait = _k32.WaitForSingleObject(process_handle,
                                            max(1, int(timeout * 1000)))
            if wait == WAIT_TIMEOUT:
                rec["timed_out"] = True
                if not _k32.TerminateProcess(process_handle, 1):
                    err = ctypes.get_last_error()
                    rec["kill_error"] = f"terminate: WinError {err}: " \
                                        f"{_win_error_text(err)}"
                wait2 = _k32.WaitForSingleObject(
                    process_handle, max(1, int(reap_timeout * 1000)))
                if wait2 == WAIT_TIMEOUT:
                    rec["kill_error"] = (rec["kill_error"] or "") + \
                        "; reap timed out"
                    rec["execution_status"] = "REAP_TIMEOUT"
                else:
                    rec["execution_status"] = "TIMED_OUT"
            else:
                rec["execution_status"] = "EXITED"

            if rec["execution_status"] != "REAP_TIMEOUT":
                code = wintypes.DWORD(0)
                if _k32.GetExitCodeProcess(process_handle, ctypes.byref(code)):
                    value = normalise(code.value)
                    rec["exit_unsigned"] = value
                    rec["exit_code"] = value
                    rec["exit_signed"] = ctypes.c_int32(value).value
                else:
                    err = ctypes.get_last_error()
                    rec["kill_error"] = (rec["kill_error"] or "") + \
                        f"; GetExitCodeProcess: WinError {err}"
    except OSError as exc:
        rec["launch_error"] = rec["launch_error"] or \
            f"{type(exc).__name__}: {exc}"
        rec["execution_status"] = "LAUNCH_ERROR"
    finally:
        rec["utc_end"] = utcnow()
        if process_handle:
            _k32.CloseHandle(process_handle)
        if pi.hThread:
            _k32.CloseHandle(pi.hThread)
        for handle in (hout, herr, hnin):
            if handle not in (None, INVALID_HANDLE_VALUE):
                _k32.CloseHandle(handle)

    rec["stdout_bytes"] = out_raw.stat().st_size if out_raw.exists() else 0
    rec["stderr_bytes"] = err_raw.stat().st_size if err_raw.exists() else 0
    rec["stdout_sha256"] = sha256_file(out_raw) if out_raw.exists() else ""
    rec["stderr_sha256"] = sha256_file(err_raw) if err_raw.exists() else ""

    if rec["launch_error"]:
        rec["classification"] = "SCRIPT_ERROR"
    elif rec["execution_status"] == "REAP_TIMEOUT":
        rec["classification"] = "SCRIPT_ERROR"
    elif rec["timed_out"]:
        rec["classification"] = "TIMED_OUT"
    elif rec["exit_unsigned"] in NATIVE_STATUS:
        rec["classification"] = "NATIVE_EXCEPTION"
    else:
        rec["classification"] = "COMPLETED"
    _write_json(out_dir / "record.json", rec)
    return rec


def finalize_record(rec: dict, out_dir: Path, classification: str) -> dict:
    """Write the FINAL classification to the same stage record."""
    rec["classification"] = classification
    rec["finalized"] = True
    rec["utc_finalized"] = utcnow()
    _write_json(out_dir / "record.json", rec)
    return rec


def _write_json(path: Path, payload) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(payload, indent=2, ensure_ascii=False),
                    encoding="utf-8")


def read_text(path: Path) -> str:
    """Readable copy only; raw bytes stay in stdout.raw.bin / stderr.raw.bin."""
    if not path.exists():
        return ""
    return path.read_bytes().decode("utf-8", errors="replace")


# ---------------------------------------------------------------------------
# Result protocol: parse, validate, classify
# ---------------------------------------------------------------------------

def parse_results(text: str, summary_pattern: str) -> dict:
    statuses: dict[str, list[str]] = {}
    failed: list[str] = []
    pass_count = 0
    fail_count = 0
    error_lines = 0

    summary_re = re.compile(summary_pattern)
    summary_matches: list[tuple[int, int, int, str]] = []
    result_matches: list[tuple[int, str, str]] = []
    assertion_lines: list[tuple[int, str, str]] = []
    same_line_conflicts: list[str] = []
    summary_same_line = False
    result_same_line = False

    lines = text.splitlines()
    for line_no, line in enumerate(lines):
        m = ASSERTION_LINE.match(line)
        if m:
            verdict, ident = m.group(1), m.group(2)
            # An assertion line may carry a free descriptive tail, but never a
            # second protocol marker: "[PASS] x RESULT: PASS" would otherwise
            # bank one legal assertion and one legal result from a single line.
            tail = line[m.end():]
            tail_summary = summary_re.search(tail)
            tail_result = RESULT_LINE.search(tail)
            if tail_summary or tail_result:
                same_line_conflicts.append(
                    f"line {line_no + 1}: assertion line carries an embedded "
                    f"protocol marker: {line.strip()!r}")
                summary_same_line = summary_same_line or bool(tail_summary)
                result_same_line = result_same_line or bool(tail_result)
            assertion_lines.append((line_no, verdict, ident))
            statuses.setdefault(ident, []).append(verdict)
            if verdict == "PASS":
                pass_count += 1
            else:
                fail_count += 1
                failed.append(ident)
            continue

        summary_hits = list(summary_re.finditer(line))
        result_hits = list(RESULT_LINE.finditer(line))
        if not summary_hits and not result_hits:
            if line.startswith("[ERROR]"):
                error_lines += 1
            continue

        if line.startswith("[ERROR]"):
            error_lines += 1

        # A protocol line is exactly one protocol item and nothing else. Two
        # summaries, two results, a summary next to a result, or any appended
        # text make the line illegal as a whole: it is rejected, never
        # truncated to its legal prefix to sign a PASS.
        stripped = line.strip()
        well_formed = (
            (len(summary_hits) == 1 and not result_hits
             and stripped == summary_hits[0].group(0))
            or (len(result_hits) == 1 and not summary_hits
                and stripped == result_hits[0].group(0))
        )
        if not well_formed:
            same_line_conflicts.append(
                f"line {line_no + 1}: protocol line is not exactly one "
                f"protocol item: {stripped!r}")
            if summary_hits:
                summary_same_line = True
            if result_hits:
                result_same_line = True
        for sm in summary_hits:
            summary_matches.append((line_no, int(sm.group(1)), int(sm.group(2)), stripped))
        for rm in result_hits:
            result_matches.append((line_no, rm.group(1), stripped))

    first_summary_line = summary_matches[0][0] if summary_matches else None
    first_result_line = result_matches[0][0] if result_matches else None

    trailing_assertions = False
    if first_summary_line is not None and any(lno > first_summary_line for lno, _, _ in assertion_lines):
        trailing_assertions = True
    if first_result_line is not None and any(lno > first_result_line for lno, _, _ in assertion_lines):
        trailing_assertions = True

    summary_before_result = False
    if first_summary_line is not None and first_result_line is not None:
        summary_before_result = first_summary_line < first_result_line

    declared_count = summary_matches[0][1] if summary_matches else None
    declared_fail = summary_matches[0][2] if summary_matches else None
    result_str = result_matches[0][1] if result_matches else ""

    return {
        "pass_count": pass_count,
        "fail_count": fail_count,
        "line_count": pass_count + fail_count,
        "declared_count": declared_count,
        "declared_fail": declared_fail,
        "result": result_str,
        "statuses": statuses,
        "failed_ids": failed,
        "error_lines": error_lines,
        "summary_count": len(summary_matches),
        "result_count": len(result_matches),
        "trailing_assertions": trailing_assertions,
        "summary_before_result": summary_before_result,
        "summary_same_line": summary_same_line,
        "result_same_line": result_same_line,
        "same_line_conflict": bool(same_line_conflicts),
        "same_line_conflicts": same_line_conflicts,
        "summary_matches": summary_matches,
        "result_matches": result_matches,
    }


def validate_run(rec: dict, parsed: dict | None) -> dict:
    """One consistency contract shared by the baseline and the mutants.

    Protocol-only: a genuine failing run stays TEST_FAILED, never a protocol
    mismatch. Whether a baseline is CLEAN is decided by its classification.
    """
    if parsed is None:
        return {"ok": False,
                "checks": {"parsed": False},
                "failures": ["parsed"]}

    exit_unsigned = rec.get("exit_unsigned")
    fail_count = parsed["fail_count"]
    pass_count = parsed["pass_count"]
    summary_count = parsed.get("summary_count", 0)
    result_count = parsed.get("result_count", 0)

    checks = {
        "process_started": rec.get("process_started") is True,
        "process_exited": rec.get("execution_status") == "EXITED",
        "not_timed_out": not rec.get("timed_out"),
        "exit_recorded": exit_unsigned is not None,
        "exit_not_native": exit_unsigned not in NATIVE_STATUS,
        "summary_present": summary_count > 0 and parsed["declared_count"] is not None,
        "summary_unique": summary_count == 1,
        "declared_count_positive": (parsed["declared_count"] or 0) > 0,
        "declared_fail_present": parsed["declared_fail"] is not None,
        "assertions_present": parsed["line_count"] > 0,
        "no_trailing_assertions": not parsed.get("trailing_assertions"),
        "declared_count_matches_lines":
            parsed["declared_count"] == parsed["line_count"],
        "declared_fail_matches_lines":
            parsed["declared_fail"] == fail_count,
        "result_present": result_count > 0 and parsed["result"] in ("PASS", "FAIL"),
        "result_unique": result_count == 1,
        "summary_full_line": not parsed.get("summary_same_line"),
        "result_full_line": not parsed.get("result_same_line"),
        "summary_before_result": parsed.get("summary_before_result") is True,
        "result_matches_fail":
            (parsed["result"] == "PASS") == (fail_count == 0),
        "exit_matches_fail":
            (exit_unsigned == 0) == (fail_count == 0),
        "verdict_total_matches_summary":
            (pass_count + fail_count) == parsed["declared_count"],
    }
    failures = [name for name, ok in checks.items() if not ok]
    return {"ok": not failures, "checks": checks, "failures": failures}


def classify_entry(rec: dict, parsed: dict | None, validation: dict,
                   role: str) -> str:
    if rec.get("launch_error"):
        return "SCRIPT_ERROR"
    if rec.get("timed_out"):
        return "TIMED_OUT"
    if rec.get("exit_unsigned") in NATIVE_STATUS:
        return "NATIVE_EXCEPTION"
    if parsed is None or parsed["declared_count"] is None:
        return "NO_SUMMARY"
    if not validation["ok"]:
        return "PROTOCOL_MISMATCH"
    if parsed["fail_count"] > 0:
        return "TEST_FAILED"
    return "PASS"


# ---------------------------------------------------------------------------
# Build + run one entry
# ---------------------------------------------------------------------------

def build_and_run(entry: dict, src_root: Path, out_dir: Path, compiler: str,
                  timeout: int, desktop: str,
                  role: str = "baseline") -> dict:
    """Build and run one entry; both stages share this one boundary."""
    core = src_root / "Core"
    probe = src_root / "Tests" / "Probes" / "HB-JudgeProbe"
    unit_path = ";".join(str(x) for x in (core, probe))
    build_dir = out_dir / "build"
    dcu_dir = out_dir / "dcu"
    build_dir.mkdir(parents=True, exist_ok=True)
    dcu_dir.mkdir(parents=True, exist_ok=True)
    dpr = probe / (entry["name"] + ".dpr")

    build_argv = [compiler, "-B", "-U" + unit_path, "-E" + str(build_dir),
                  "-NU" + str(dcu_dir), str(dpr)]
    # The toolchain is not the GUI under test: builds use the default
    # desktop, only the runtime children receive the requested one.
    build_rec = invoke_proc("build", build_argv, src_root,
                            out_dir / "build-stage", timeout, DESKTOP_DEFAULT)
    exe = build_dir / (entry["name"] + ".exe")
    if build_rec.get("launch_error"):
        build_class = "SCRIPT_ERROR"
    elif build_rec.get("timed_out"):
        build_class = "TIMED_OUT"
    elif build_rec.get("exit_unsigned") in NATIVE_STATUS:
        build_class = "NATIVE_EXCEPTION"
    elif build_rec.get("exit_unsigned") != 0:
        build_class = "BUILD_FAILED"
    elif not exe.exists():
        build_class = "BUILD_FAILED"
        build_rec["build_error"] = "dcc64 exited 0 but produced no exe"
    else:
        build_class = "PASS"
    if build_class == "PASS":
        build_rec["exe_sha256"] = sha256_file(exe)
    finalize_record(build_rec, out_dir / "build-stage", build_class)

    result = {
        "schema": "hb-judge-entry-result/v1",
        "protocol_version": PROTOCOL_VERSION,
        "entry": entry["name"],
        "role": role,
        "summary_pattern": entry["summary"],
        "build": build_rec,
        "run": None,
        "parsed": None,
        "validation": {"ok": False,
                       "checks": {"build_passed": build_class == "PASS"},
                       "failures": [] if build_class == "PASS"
                                   else ["build_passed"]},
        "classification": build_class,
    }
    if build_class != "PASS":
        _write_json(out_dir / "entry-result.json", result)
        return result

    run_out = out_dir / "run"
    run_out.mkdir(parents=True, exist_ok=True)
    if entry["args"] == 2:
        run_argv = [str(exe), str(core), str(run_out)]
    else:
        run_argv = [str(exe), str(run_out)]
    run_rec = invoke_proc(
        "run", run_argv, run_out, run_out, timeout, desktop,
        env={"JUDGE_ROLE": role, "JUDGE_ENTRY_NAME": entry["name"]})
    run_rec["exe_sha256"] = build_rec["exe_sha256"]

    if run_rec.get("launch_error"):
        parsed = None
        validation = {"ok": False,
                      "checks": {"process_started": False},
                      "failures": ["process_started"]}
    else:
        text = read_text(run_out / "stdout.raw.bin")
        parsed = parse_results(text, entry["summary"])
        validation = validate_run(run_rec, parsed)

    classification = classify_entry(run_rec, parsed, validation, role)
    finalize_record(run_rec, run_out, classification)

    result["run"] = run_rec
    result["parsed"] = parsed
    result["validation"] = validation
    result["classification"] = classification
    _write_json(out_dir / "entry-result.json", result)
    return result


# ---------------------------------------------------------------------------
# Mutants: consume the entry result protocol, never raw dicts
# ---------------------------------------------------------------------------

def mutant_delta(base: dict, mutant: dict, expect: str) -> dict:
    """Exactly one normal PASS -> FAIL migration, nothing else moves."""
    base_parsed = base.get("parsed")
    mutant_parsed = mutant.get("parsed")
    checks = {
        "baseline_clean": base.get("classification") == "PASS",
        "baseline_protocol_ok": bool(base.get("validation", {}).get("ok")),
        "mutant_protocol_ok": bool(mutant.get("validation", {}).get("ok")),
        "mutant_ran": mutant.get("classification") == "TEST_FAILED",
    }
    if not checks["baseline_protocol_ok"] or not checks["mutant_protocol_ok"]:
        checks["delta_available"] = False
        return {"migrated": [], "new_failures": [], "missing_ids": [],
                "unexpected_ids": [], "checks": checks,
                "accepted": False}

    base_status = base_parsed["statuses"]
    m_status = mutant_parsed["statuses"]
    ids = set(base_status) | set(m_status)
    migrated: list[str] = []
    new_fail_ids: list[str] = []
    missing: list[str] = []
    unexpected: list[str] = []

    for cid in sorted(ids):
        b = base_status.get(cid)
        m = m_status.get(cid)
        if b is None:
            unexpected.append(cid)
            continue
        if m is None:
            missing.append(cid)
            continue
        if b != m:
            migrated.append(cid)
            if m.count("FAIL") > b.count("FAIL"):
                new_fail_ids.append(cid)

    expect_passes = base_status.get(expect, []).count("PASS")
    expect_fails = base_status.get(expect, []).count("FAIL")
    mutant_passes = m_status.get(expect, []).count("PASS")
    mutant_fails = m_status.get(expect, []).count("FAIL")

    checks.update({
        "delta_available": True,
        "coverage_same": not missing and not unexpected,
        "only_expected_migrated": migrated == [expect],
        "exactly_one_fail_added": len(new_fail_ids) == 1,
        "new_fail_is_expected": new_fail_ids == [expect],
        "target_one_fail_added": mutant_fails == expect_fails + 1,
        "target_one_pass_consumed": (expect_passes > 0)
            and (mutant_passes == expect_passes - 1),
        "no_other_verdict_change": all(
            base_status.get(i) == m_status.get(i)
            for i in ids if i != expect),
        "fail_count_one": mutant_parsed["declared_fail"] == 1
            and mutant_parsed["fail_count"] == 1,
        "result_says_fail": mutant_parsed["result"] == "FAIL",
        "exit_nonzero": mutant.get("run", {}).get("exit_unsigned") != 0,
        "not_timed_out": not mutant.get("run", {}).get("timed_out"),
    })
    return {
        "migrated": migrated,
        "new_failures": new_fail_ids,
        "missing_ids": missing,
        "unexpected_ids": unexpected,
        "checks": checks,
        "accepted": all(checks.values()),
    }


def run_mutants(run_root: Path, frozen: Path, base: dict, entry: dict,
                compiler: str, timeout: int, desktop: str,
                mutant_dir: Path | None) -> dict:
    result: dict = {"status": "NOT_RUN", "reason": None, "items": []}

    if base.get("classification") != "PASS" or not base.get(
            "validation", {}).get("ok"):
        result["reason"] = (
            f'baseline {base.get("classification")} is not a usable baseline; '
            "mutants are NOT_RUN")
        for spec in MUTANTS:
            result["items"].append({
                "id": spec["id"], "file": spec["file"],
                "expect": spec["expect"], "status": "NOT_RUN",
                "reason": result["reason"], "delta": None,
                "entry_result": None,
            })
        return result

    if mutant_dir is None:
        result["reason"] = "--mutant-dir was not supplied; mutants are NOT_RUN"
        for spec in MUTANTS:
            result["items"].append({
                "id": spec["id"], "file": spec["file"],
                "expect": spec["expect"], "status": "NOT_RUN",
                "reason": result["reason"], "delta": None,
                "entry_result": None,
            })
        return result

    all_ok = True
    for spec in MUTANTS:
        m_root = run_root / ("mutant-" + spec["id"])
        m_src = m_root / "frozen"
        shutil.copytree(frozen, m_src)
        replacement = mutant_dir / (spec["id"] + ".pas")
        if not replacement.exists():
            item = {"id": spec["id"], "file": spec["file"],
                    "expect": spec["expect"], "status": "NOT_RUN",
                    "reason": f"missing replacement {replacement}",
                    "delta": None, "entry_result": None}
            result["items"].append(item)
            all_ok = False
            continue
        shutil.copyfile(replacement, m_src / spec["file"])
        m_out = m_root / "out"
        entry_result = build_and_run(entry, m_src, m_out, compiler, timeout,
                                     desktop, role="mutant")
        delta = mutant_delta(base, entry_result, spec["expect"])
        payload = {"id": spec["id"], "file": spec["file"],
                   "expect": spec["expect"], "replacement_sha256":
                       sha256_file(replacement),
                   "entry_result": entry_result, "delta": delta}
        _write_json(m_out / "delta.json", payload)
        status = "ACCEPTED" if delta["accepted"] else "REJECTED"
        if not delta["accepted"]:
            all_ok = False
        result["items"].append({
            "id": spec["id"], "file": spec["file"],
            "expect": spec["expect"], "status": status,
            "replacement_sha256": payload["replacement_sha256"],
            "delta": delta, "entry_result": entry_result,
        })
    result["status"] = "PASS" if all_ok else "FAIL"
    return result


# ---------------------------------------------------------------------------
# Desktop: build the GUI probe, launch it on the requested desktop, validate
# ---------------------------------------------------------------------------

def build_desktop_probe(frozen: Path, compiler: str, run_root: Path,
                        timeout: int) -> dict:
    probe = frozen / "Tests" / "Probes" / "HB-JudgeProbe"
    core = frozen / "Core"
    build_dir = run_root / "desktop-probe" / "build"
    dcu_dir = run_root / "desktop-probe" / "dcu"
    build_dir.mkdir(parents=True, exist_ok=True)
    dcu_dir.mkdir(parents=True, exist_ok=True)
    dpr = probe / "HB.JudgeDesktopProbe.dpr"
    argv = [compiler, "-B", "-U" + f"{core};{probe}", "-E" + str(build_dir),
            "-NU" + str(dcu_dir), str(dpr)]
    rec = invoke_proc("desktop-probe-build", argv, frozen,
                      run_root / "desktop-probe" / "build-stage", timeout,
                      DESKTOP_DEFAULT)
    exe = build_dir / "HB.JudgeDesktopProbe.exe"
    if rec.get("launch_error"):
        klass = "SCRIPT_ERROR"
    elif rec.get("timed_out"):
        klass = "TIMED_OUT"
    elif rec.get("exit_unsigned") in NATIVE_STATUS:
        klass = "NATIVE_EXCEPTION"
    elif rec.get("exit_unsigned") != 0:
        klass = "BUILD_FAILED"
    elif not exe.exists():
        klass = "BUILD_FAILED"
        rec["build_error"] = "dcc64 exited 0 but produced no exe"
    else:
        klass = "PASS"
    if klass == "PASS":
        rec["exe_sha256"] = sha256_file(exe)
    finalize_record(rec, run_root / "desktop-probe" / "build-stage", klass)
    return {"build": rec, "exe": str(exe) if klass == "PASS" else None}


def parse_desktop_names(text: str) -> dict:
    lines = [line for line in text.splitlines() if line.strip()]
    parts = lines[0].split("\t") if len(lines) == 1 else []
    station = parts[0].strip() if len(parts) == 2 else None
    desktop = parts[1].strip() if len(parts) == 2 else None
    valid_names = all(
        isinstance(v, str) and NAME_OK.match(v) and v.lower() != "none"
        for v in (station, desktop))
    return {"line_count": len(lines), "segments": len(parts),
            "window_station": station, "desktop": desktop,
            "valid_names": valid_names}


def validate_readback(rec: dict, text: str, requested: str) -> dict:
    names = parse_desktop_names(text)
    req = requested.split("\\")
    requested_ok = len(req) == 2 and all(NAME_OK.match(x) for x in req)
    matches = (requested_ok
               and (names["window_station"] or "").lower() == req[0].lower()
               and (names["desktop"] or "").lower() == req[1].lower())
    checks = {
        "process_started": rec.get("process_started") is True,
        "not_timed_out": not rec.get("timed_out"),
        "exit_zero": rec.get("exit_unsigned") == 0,
        "one_line_two_segments":
            names["line_count"] == 1 and names["segments"] == 2,
        "non_empty_names": bool(names["window_station"])
            and bool(names["desktop"]),
        "valid_names": names["valid_names"],
        "requested_name_valid": requested_ok,
        "matches_request": matches,
    }
    failures = [name for name, ok in checks.items() if not ok]
    return {
        "requested": requested,
        "sampled_by": "GUI-linked Delphi probe self-query",
        "window_station": names["window_station"],
        "desktop": names["desktop"],
        "checks": checks,
        "failures": failures,
        "readback_ok": not failures,
    }


def readback_desktop(probe_exe: str | None, run_root: Path, requested: str,
                     timeout: int = 30, env: dict | None = None) -> dict:
    out_dir = run_root / "desktop-readback"
    out_dir.mkdir(parents=True, exist_ok=True)
    out_file = out_dir / "desktop-probe.txt"
    if not probe_exe:
        return {"requested": requested, "readback_ok": False,
                "reason": "desktop probe was not built",
                "record": None, "checks": {}, "failures": ["probe_build"]}
    # A stale file from an earlier attempt must never answer this attempt.
    out_file.unlink(missing_ok=True)
    rec = invoke_proc("desktop-readback", [probe_exe, str(out_file)],
                      out_dir, out_dir, timeout, requested, env=env)
    text = ""
    if out_file.exists():
        try:
            text = out_file.read_text(encoding="utf-8")
        except UnicodeDecodeError:
            text = ""
    validation = validate_readback(rec, text, requested)
    finalize_record(rec, out_dir,
                    "READBACK_OK" if validation["readback_ok"]
                    else "READBACK_FAILED")
    validation["record"] = rec
    _write_json(out_dir / "desktop-readback.json", validation)
    return validation


# ---------------------------------------------------------------------------
# Entry point
# ---------------------------------------------------------------------------

def _freeze_sources(source_root: Path, run_root: Path) -> list[dict]:
    frozen = run_root / "frozen"
    manifest = []
    for rel in SOURCE_SET:
        src = source_root / rel
        if not src.exists():
            raise RuntimeError(f"missing source: {rel}")
        dst = frozen / rel
        dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(src, dst)
        manifest.append({"path": rel, "sha256": sha256_file(dst),
                         "bytes": dst.stat().st_size})
    _write_json(run_root / "source-manifest.json", manifest)
    return manifest


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source-root", default=None)
    parser.add_argument("--evidence-dir", default=None)
    parser.add_argument(
        "--compiler",
        default=r"D:\Program Files (x86)\Embarcadero\Studio\37.0\bin\dcc64.exe")
    parser.add_argument("--timeout", type=int, default=300)
    parser.add_argument("--desktop", default=DESKTOP_DEFAULT)
    parser.add_argument("--mutants", action="store_true")
    parser.add_argument("--mutant-dir", default=None)
    args = parser.parse_args()

    source_root = Path(args.source_root) if args.source_root else (
        Path(__file__).resolve().parents[3])
    source_root = source_root.resolve()
    if not Path(args.compiler).exists():
        print(f"FAIL[SCRIPT_ERROR] compiler not found: {args.compiler}")
        return 2

    evidence = Path(args.evidence_dir) if args.evidence_dir else (
        source_root / "ci-logs" / "WO-20261018-HB-JUDGE-001" /
        ("verify-" + datetime.datetime.now().strftime("%Y%m%d-%H%M%S")))
    evidence.mkdir(parents=True, exist_ok=True)
    evidence = evidence.resolve()

    # A call never reuses a run directory, so the first failed attempt is
    # never overwritten by a later success.
    index = 0
    while True:
        index += 1
        run_root = evidence / f"run-{index:03d}"
        if not run_root.exists():
            break
    run_root.mkdir(parents=True)

    summary: dict = {
        "schema": "hb-judge-run-summary/v1",
        "protocol_version": PROTOCOL_VERSION,
        "tool": "run_judge_verification.py",
        "tool_sha256": sha256_file(Path(__file__).resolve()),
        "source_root": str(source_root),
        "evidence_dir": str(evidence),
        "run_root": str(run_root),
        "requested_desktop": args.desktop,
        "compiler": {"path": str(args.compiler),
                     "sha256": sha256_file(Path(args.compiler))},
        "utc_start": utcnow(),
        "utc_end": None,
        "source_manifest": [],
        "companions": [],
        "desktop": None,
        "entries": [],
        "mutants": None,
        "failure_unit": "verification steps",
        "failures": 0,
        "not_verified": [
            "Offline synthetic provider only; no real provider, AXIS domain "
            "rule, real data, or business authorization is exercised.",
            "The entry measures the result protocol and lifecycle; it does "
            "not judge model quality or product effect.",
        ],
        "script_error": None,
        "result": "FAIL",
    }

    print(f"source root : {source_root}")
    print(f"evidence dir: {evidence}")
    print(f"run root    : {run_root}")
    print(f"desktop     : {args.desktop}")

    try:
        summary["source_manifest"] = _freeze_sources(source_root, run_root)
        frozen = run_root / "frozen"

        companions = []
        selfcheck = Path(__file__).resolve().parent / "Run-JudgeSelfCheck.py"
        if selfcheck.exists():
            companions.append({
                "path": "Tests/Probes/HB-JudgeProbe/Run-JudgeSelfCheck.py",
                "sha256": sha256_file(selfcheck)})
        if args.mutant_dir:
            mutant_dir = Path(args.mutant_dir).resolve()
            for spec in MUTANTS:
                mf = mutant_dir / (spec["id"] + ".pas")
                if mf.exists():
                    companions.append({
                        "path": f"mutants/{spec['id']}.pas",
                        "sha256": sha256_file(mf)})
        summary["companions"] = companions
        print(f"frozen {len(summary['source_manifest'])} file(s), "
              f"compiler {summary['compiler']['sha256'][:16]}")

        probe = build_desktop_probe(frozen, args.compiler, run_root,
                                    args.timeout)
        readback = readback_desktop(probe["exe"], run_root, args.desktop,
                                    min(args.timeout, 60))
        desktop_ok = (probe["build"]["classification"] == "PASS"
                      and readback["readback_ok"])
        summary["desktop"] = {
            "requested": args.desktop,
            "probe_build_classification": probe["build"]["classification"],
            "probe_build": probe["build"],
            "readback": readback,
            "ok": desktop_ok,
        }
        print("desktop readback: started=%s exit=%s station=%r desktop=%r "
              "ok=%s" % (
                  readback.get("record", {}).get("process_started")
                  if readback.get("record") else None,
                  readback.get("record", {}).get("exit_unsigned")
                  if readback.get("record") else None,
                  readback.get("window_station"), readback.get("desktop"),
                  readback["readback_ok"]))
        if not desktop_ok:
            print("FAIL[DESKTOP] readback precondition not satisfied: %s"
                  % ",".join(readback.get("failures", [])))
            summary["failures"] += 1

        baselines = {}
        for entry in ENTRIES:
            out_dir = run_root / "out" / entry["name"]
            rec = build_and_run(entry, frozen, out_dir, args.compiler,
                                args.timeout, args.desktop)
            baselines[entry["name"]] = rec
            summary["entries"].append(rec)
            run = rec.get("run") or {}
            parsed = rec.get("parsed") or {}
            print(f'{entry["name"]} build={rec["build"].get("exit_code")} '
                  f'classification={rec["classification"]} '
                  f'count={parsed.get("declared_count")} '
                  f'fail={parsed.get("declared_fail")} '
                  f'result={parsed.get("result")!r}')
            if rec["classification"] != "PASS":
                print(f'FAIL[{rec["classification"]}] {entry["name"]}')
                summary["failures"] += 1

        if args.mutants:
            mutant_dir = None
            if args.mutant_dir:
                mutant_dir = Path(args.mutant_dir).resolve()
            mutants = run_mutants(run_root, frozen,
                                  baselines[ENTRIES[0]["name"]],
                                  ENTRIES[0], args.compiler, args.timeout,
                                  args.desktop, mutant_dir)
            summary["mutants"] = mutants
            for item in mutants["items"]:
                if item["status"] == "NOT_RUN":
                    print(f'mutant {item["id"]}: NOT_RUN - {item["reason"]}')
                    continue
                delta = item["delta"]
                print(f'mutant {item["id"]}: status={item["status"]} '
                      f'migrated={delta["migrated"]} '
                      f'new_failures={delta["new_failures"]} '
                      f'missing={delta["missing_ids"]} '
                      f'unexpected={delta["unexpected_ids"]}')
            if mutants["status"] != "PASS":
                print(f'FAIL[MUTANTS] status={mutants["status"]}')
                summary["failures"] += 1

    except Exception:
        summary["script_error"] = traceback.format_exc()
        summary["failures"] += 1
        print("FAIL[SCRIPT_ERROR]")
        print(summary["script_error"])

    finally:
        summary["utc_end"] = utcnow()
        summary["result"] = "PASS" if (
            summary["failures"] == 0 and summary["script_error"] is None
        ) else "FAIL"
        _write_json(run_root / "run-summary.json", summary)

    print("")
    print(f"run summary: {run_root / 'run-summary.json'}")
    if summary["result"] == "PASS":
        print("RESULT: PASS")
        return 0
    print(f'RESULT: FAIL failures={summary["failures"]}')
    return 2 if summary["script_error"] else 1


if __name__ == "__main__":
    sys.exit(main())
