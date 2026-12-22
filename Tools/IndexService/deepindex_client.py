"""Zero-dependency Python 3 client for DeepIndexSvc (WO-DEEPBASE-L1-WP8 V3.1).

Uses only Python standard library + ctypes (Win64 Overlapped byte-mode Named Pipe).
Security invariants:
  - Opens pipe with exact 0x00100083 (SYNCHRONIZE|FILE_READ_DATA|FILE_WRITE_DATA|
    FILE_READ_ATTRIBUTES) + FILE_FLAG_OVERLAPPED | SECURITY_SQOS_PRESENT |
    SECURITY_IMPERSONATION. NEVER calls SetNamedPipeHandleState.
  - Two-phase SCM verification in server_mode="service"; same-user SID check only
    in explicit server_mode="same_user" (console test mode).
  - Enforces 4-byte uint32 LE framing, <= 256 KiB, strict UTF-8 JSON, and end frame.
"""

from __future__ import annotations

import base64
import ctypes
from ctypes import wintypes
import json
import os
import struct
import time
from typing import Any, Callable, Dict, Generator, Optional

PROTO_VERSION = 1
MAX_FRAME_BYTES = 262144
DEFAULT_PIPE_NAME = r"\\.\pipe\DeepBase.FsIndex.v1"
DEFAULT_SERVICE_NAME = "DeepBaseFsIndexSvc"
CLIENT_ACCESS_MASK = 0x00100083

_OPEN_EXISTING = 3
_FILE_FLAG_OVERLAPPED = 0x40000000
_SECURITY_SQOS_PRESENT = 0x00100000
_SECURITY_IMPERSONATION = 0x00020000
_INVALID_HANDLE_VALUE = wintypes.HANDLE(-1).value
_ERROR_ACCESS_DENIED = 5
_ERROR_BROKEN_PIPE = 109
_ERROR_PIPE_BUSY = 231
_ERROR_IO_PENDING = 997
_ERROR_SERVICE_DOES_NOT_EXIST = 1060
_WAIT_OBJECT_0 = 0
_WAIT_TIMEOUT = 0x00000102
_SC_MANAGER_CONNECT = 0x0001
_SERVICE_QUERY_STATUS = 0x0004
_SC_STATUS_PROCESS_INFO = 0
_SERVICE_STOPPED = 1
_SERVICE_START_PENDING = 2
_SERVICE_STOP_PENDING = 3
_SERVICE_RUNNING = 4
_SERVICE_CONTINUE_PENDING = 5
_SERVICE_PAUSE_PENDING = 6
_PROCESS_QUERY_LIMITED_INFORMATION = 0x1000
_TOKEN_QUERY = 0x0008
_TOKEN_USER_CLASS = 1
_FILE_ATTRIBUTE_REPARSE_POINT = 0x0400


class DeepIndexError(RuntimeError):
    """Structured error aligned with DeepBase.FS.IndexContract.TDbFsErrorReason."""

    def __init__(self, reason: str, message: str, win32_error: int = 0) -> None:
        super().__init__(f"{reason}: {message}" if message else reason)
        self.reason = reason
        self.message = message
        self.win32_error = win32_error


class _OVERLAPPED(ctypes.Structure):
    _fields_ = [
        ("Internal", ctypes.c_size_t),
        ("InternalHigh", ctypes.c_size_t),
        ("Offset", wintypes.DWORD),
        ("OffsetHigh", wintypes.DWORD),
        ("hEvent", wintypes.HANDLE),
    ]


class _SERVICE_STATUS_PROCESS(ctypes.Structure):
    _fields_ = [
        ("dwServiceType", wintypes.DWORD),
        ("dwCurrentState", wintypes.DWORD),
        ("dwControlsAccepted", wintypes.DWORD),
        ("dwWin32ExitCode", wintypes.DWORD),
        ("dwServiceSpecificExitCode", wintypes.DWORD),
        ("dwCheckPoint", wintypes.DWORD),
        ("dwWaitHint", wintypes.DWORD),
        ("dwProcessId", wintypes.DWORD),
        ("dwServiceFlags", wintypes.DWORD),
    ]


class _SID_AND_ATTRIBUTES(ctypes.Structure):
    _fields_ = [
        ("Sid", ctypes.c_void_p),
        ("Attributes", wintypes.DWORD),
    ]


class _TOKEN_USER(ctypes.Structure):
    _fields_ = [("User", _SID_AND_ATTRIBUTES)]


_k32 = ctypes.WinDLL("kernel32", use_last_error=True)
_adv = ctypes.WinDLL("advapi32", use_last_error=True)
_P = ctypes.POINTER
_H, _D, _B, _W, _VP = wintypes.HANDLE, wintypes.DWORD, wintypes.BOOL, wintypes.LPCWSTR, ctypes.c_void_p

def _sig(fn, args, res):
    fn.argtypes, fn.restype = args, res

_sig(_k32.CreateFileW, [_W, _D, _D, _VP, _D, _D, _H], _H)
_sig(_k32.CloseHandle, [_H], _B)
_sig(_k32.CreateEventW, [_VP, _B, _B, _W], _H)
_sig(_k32.ResetEvent, [_H], _B)
_sig(_k32.WaitForSingleObject, [_H, _D], _D)
_sig(_k32.ReadFile, [_H, _VP, _D, _P(_D), _P(_OVERLAPPED)], _B)
_sig(_k32.WriteFile, [_H, _VP, _D, _P(_D), _P(_OVERLAPPED)], _B)
_sig(_k32.GetOverlappedResult, [_H, _P(_OVERLAPPED), _P(_D), _B], _B)
_sig(_k32.CancelIoEx, [_H, _P(_OVERLAPPED)], _B)
_sig(_k32.WaitNamedPipeW, [_W, _D], _B)
_sig(_k32.GetNamedPipeServerProcessId, [_H, _P(wintypes.ULONG)], _B)
_sig(_k32.OpenProcess, [_D, _B, _D], _H)
_sig(_k32.GetCurrentProcess, [], _H)
_sig(_k32.QueryFullProcessImageNameW, [_H, _D, wintypes.LPWSTR, _P(_D)], _B)
_sig(_k32.GetFileAttributesW, [_W], _D)
_sig(_k32.LocalFree, [_VP], _VP)
_sig(_adv.OpenSCManagerW, [_W, _W, _D], _H)
_sig(_adv.OpenServiceW, [_H, _W, _D], _H)
_sig(_adv.CloseServiceHandle, [_H], _B)
_sig(_adv.QueryServiceStatusEx, [_H, _D, _VP, _D, _P(_D)], _B)
_sig(_adv.OpenProcessToken, [_H, _D, _P(_H)], _B)
_sig(_adv.GetTokenInformation, [_H, _D, _VP, _D, _P(_D)], _B)
_sig(_adv.ConvertSidToStringSidW, [_VP, _P(wintypes.LPWSTR)], _B)


def decode_utf16le_b64(b64_text: str) -> str:
    """Losslessly decode UTF-16LE base64 (preserving lone NTFS surrogates)."""
    raw = base64.b64decode(b64_text.encode("ascii"))
    if len(raw) % 2 != 0:
        raise DeepIndexError("protocol_error", "Odd byte length in utf16le_b64 payload")
    return raw.decode("utf-16-le", errors="surrogatepass")


def _normalize_exe_path(path: str) -> str:
    p = path.strip().replace("/", "\\")
    if p.startswith("\\\\?\\"):
        p = p[4:]
    return p.lower()


def _default_protected_exe() -> str:
    pf = os.environ.get("ProgramFiles") or r"C:\Program Files"
    return os.path.join(pf, "DeepBase", "IndexSvc", "DeepIndexSvc.exe")


def _query_service_pid(service_name: str) -> int:
    h_scm = _adv.OpenSCManagerW(None, None, _SC_MANAGER_CONNECT)
    if not h_scm:
        err = ctypes.get_last_error()
        reason = "access_denied" if err == _ERROR_ACCESS_DENIED else "internal_error"
        raise DeepIndexError(reason, f"OpenSCManagerW failed ({err})", err)
    try:
        h_svc = _adv.OpenServiceW(h_scm, service_name, _SERVICE_QUERY_STATUS)
        if not h_svc:
            err = ctypes.get_last_error()
            if err == _ERROR_SERVICE_DOES_NOT_EXIST:
                raise DeepIndexError("service_not_installed", "Service not installed", err)
            if err == _ERROR_ACCESS_DENIED:
                raise DeepIndexError("access_denied", "OpenServiceW access denied", err)
            raise DeepIndexError("internal_error", f"OpenServiceW failed ({err})", err)
        try:
            ssp = _SERVICE_STATUS_PROCESS()
            needed = wintypes.DWORD(0)
            if not _adv.QueryServiceStatusEx(
                h_svc, _SC_STATUS_PROCESS_INFO, ctypes.byref(ssp),
                ctypes.sizeof(ssp), ctypes.byref(needed),
            ):
                err = ctypes.get_last_error()
                reason = "access_denied" if err == _ERROR_ACCESS_DENIED else "internal_error"
                raise DeepIndexError(reason, f"QueryServiceStatusEx failed ({err})", err)
            if ssp.dwCurrentState == _SERVICE_STOPPED:
                raise DeepIndexError("service_stopped", "Service is stopped")
            if ssp.dwCurrentState in (
                _SERVICE_START_PENDING, _SERVICE_STOP_PENDING,
                _SERVICE_CONTINUE_PENDING, _SERVICE_PAUSE_PENDING,
            ):
                raise DeepIndexError("service_transitioning", "Service is transitioning")
            if ssp.dwCurrentState != _SERVICE_RUNNING or ssp.dwProcessId == 0:
                raise DeepIndexError("service_transitioning", "Service not running")
            return int(ssp.dwProcessId)
        finally:
            _adv.CloseServiceHandle(h_svc)
    finally:
        _adv.CloseServiceHandle(h_scm)


def _query_process_image_path(pid: int) -> str:
    h_proc = _k32.OpenProcess(_PROCESS_QUERY_LIMITED_INFORMATION, False, pid)
    if not h_proc:
        err = ctypes.get_last_error()
        raise DeepIndexError("untrusted_server", f"OpenProcess failed ({err})", err)
    try:
        buf = ctypes.create_unicode_buffer(1024)
        size = wintypes.DWORD(len(buf))
        if not _k32.QueryFullProcessImageNameW(h_proc, 0, buf, ctypes.byref(size)):
            err = ctypes.get_last_error()
            raise DeepIndexError("untrusted_server", f"QueryFullProcessImageNameW failed ({err})", err)
        return buf.value
    finally:
        _k32.CloseHandle(h_proc)


def _query_process_sid(h_proc: wintypes.HANDLE) -> str:
    h_tok = wintypes.HANDLE()
    if not _adv.OpenProcessToken(h_proc, _TOKEN_QUERY, ctypes.byref(h_tok)):
        err = ctypes.get_last_error()
        raise DeepIndexError("untrusted_server", f"OpenProcessToken failed ({err})", err)
    try:
        needed = wintypes.DWORD(0)
        _adv.GetTokenInformation(h_tok, _TOKEN_USER_CLASS, None, 0, ctypes.byref(needed))
        if needed.value == 0:
            raise DeepIndexError("untrusted_server", "GetTokenInformation size failed")
        buf = ctypes.create_string_buffer(needed.value)
        if not _adv.GetTokenInformation(h_tok, _TOKEN_USER_CLASS, buf, needed.value, ctypes.byref(needed)):
            raise DeepIndexError("untrusted_server", "GetTokenInformation failed")
        tu = ctypes.cast(buf, ctypes.POINTER(_TOKEN_USER)).contents
        sid_ptr = wintypes.LPWSTR()
        if not _adv.ConvertSidToStringSidW(tu.User.Sid, ctypes.byref(sid_ptr)):
            raise DeepIndexError("untrusted_server", "ConvertSidToStringSidW failed")
        try:
            return sid_ptr.value
        finally:
            _k32.LocalFree(sid_ptr)
    finally:
        _k32.CloseHandle(h_tok)


def encode_frame(obj: Dict[str, Any], max_bytes: int = MAX_FRAME_BYTES) -> bytes:
    """Encode JSON dict as 4-byte LE uint32 length + strict UTF-8 payload."""
    payload = json.dumps(obj, ensure_ascii=False, separators=(",", ":")).encode("utf-8", errors="strict")
    if not payload or len(payload) > max_bytes:
        raise DeepIndexError("protocol_error", f"Frame size out of bounds: {len(payload)}")
    return struct.pack("<I", len(payload)) + payload


class DeepIndexClient:
    """Thread-affine Win64 Overlapped Named Pipe client for DeepIndexSvc."""

    def __init__(
        self,
        pipe_name: str = DEFAULT_PIPE_NAME,
        server_mode: str = "service",
        service_name: str = DEFAULT_SERVICE_NAME,
        expected_image_path: Optional[str] = None,
        idle_timeout_ms: int = 15000,
        total_timeout_ms: int = 60000,
        connect_timeout_ms: int = 2000,
        scm_probe: Optional[Callable[[str], int]] = None,
        image_probe: Optional[Callable[[int], str]] = None,
    ) -> None:
        if server_mode not in ("service", "same_user"):
            raise ValueError(f"Unsupported server_mode: {server_mode}")
        self.pipe_name = pipe_name
        self.server_mode = server_mode
        self.service_name = service_name
        self.expected_image_path = (
            _default_protected_exe() if (expected_image_path is None and server_mode == "service")
            else expected_image_path
        )
        self.idle_timeout_ms = idle_timeout_ms
        self.total_timeout_ms = total_timeout_ms
        self.connect_timeout_ms = connect_timeout_ms
        self._scm_probe = scm_probe or _query_service_pid
        self._image_probe = image_probe or _query_process_image_path
        self._handle: Optional[int] = None
        self._req_counter = 0
        self.server_pid = 0
        self.hello_info: Dict[str, Any] = {}

    def __enter__(self) -> "DeepIndexClient":
        self.connect()
        return self

    def __exit__(self, exc_type: Any, exc: Any, tb: Any) -> None:
        self.close()

    def close(self) -> None:
        if self._handle is not None:
            _k32.CloseHandle(wintypes.HANDLE(self._handle))
            self._handle = None

    def connect(self) -> None:
        if self._handle is not None:
            return
        pid1 = 0
        if self.server_mode == "service":
            pid1 = self._scm_probe(self.service_name)
        deadline = time.monotonic() + self.connect_timeout_ms / 1000.0
        while True:
            h = _k32.CreateFileW(
                self.pipe_name,
                CLIENT_ACCESS_MASK,
                0,
                None,
                _OPEN_EXISTING,
                _FILE_FLAG_OVERLAPPED | _SECURITY_SQOS_PRESENT | _SECURITY_IMPERSONATION,
                None,
            )
            if h and h != _INVALID_HANDLE_VALUE:
                break
            err = ctypes.get_last_error()
            if err == _ERROR_ACCESS_DENIED:
                raise DeepIndexError("access_denied", "Pipe access denied", err)
            if err == _ERROR_PIPE_BUSY:
                if time.monotonic() >= deadline:
                    raise DeepIndexError("timeout", "Pipe busy timeout", _WAIT_TIMEOUT)
                rem_ms = max(1, int((deadline - time.monotonic()) * 1000))
                _k32.WaitNamedPipeW(self.pipe_name, min(200, rem_ms))
                continue
            reason = "untrusted_server" if self.server_mode == "service" else "service_stopped"
            raise DeepIndexError(reason, f"Pipe open failed ({err})", err)

        try:
            pipe_pid = wintypes.ULONG(0)
            if not _k32.GetNamedPipeServerProcessId(wintypes.HANDLE(h), ctypes.byref(pipe_pid)):
                err = ctypes.get_last_error()
                raise DeepIndexError("untrusted_server", f"GetNamedPipeServerProcessId failed ({err})", err)
            srv_pid = int(pipe_pid.value)
            if self.server_mode == "service":
                pid2 = self._scm_probe(self.service_name)
                if pid2 != pid1 or pid2 != srv_pid:
                    raise DeepIndexError("untrusted_server", "SCM PID mismatch against pipe server")
                if self.expected_image_path:
                    img = self._image_probe(srv_pid)
                    attrs = _k32.GetFileAttributesW(img)
                    if attrs != 0xFFFFFFFF and (attrs & _FILE_ATTRIBUTE_REPARSE_POINT):
                        raise DeepIndexError("untrusted_server", "Server image is a reparse point")
                    if _normalize_exe_path(img) != _normalize_exe_path(self.expected_image_path):
                        raise DeepIndexError("untrusted_server", "Server image path mismatch")
            else:
                self_sid = _query_process_sid(_k32.GetCurrentProcess())
                h_srv = _k32.OpenProcess(_PROCESS_QUERY_LIMITED_INFORMATION, False, srv_pid)
                if not h_srv:
                    err = ctypes.get_last_error()
                    raise DeepIndexError("untrusted_server", f"OpenProcess failed ({err})", err)
                try:
                    srv_sid = _query_process_sid(h_srv)
                finally:
                    _k32.CloseHandle(h_srv)
                if self_sid.lower() != srv_sid.lower():
                    raise DeepIndexError("untrusted_server", "Same-user SID mismatch")
            self._handle = h
            self.server_pid = srv_pid
        except Exception:
            _k32.CloseHandle(wintypes.HANDLE(h))
            raise

    def _remaining_ms(self, deadline: float) -> int:
        rem = int((deadline - time.monotonic()) * 1000)
        if rem <= 0:
            raise DeepIndexError("timeout", "Pipe I/O deadline exceeded", _WAIT_TIMEOUT)
        return min(self.idle_timeout_ms, rem)

    def _read_exact(self, n: int, deadline: float) -> bytes:
        if self._handle is None:
            raise DeepIndexError("protocol_error", "Pipe is not connected")
        ev = _k32.CreateEventW(None, True, False, None)
        if not ev:
            raise DeepIndexError("internal_error", "CreateEventW failed")
        try:
            out = bytearray()
            ovl = _OVERLAPPED()
            ovl.hEvent = ev
            h = wintypes.HANDLE(self._handle)
            while len(out) < n:
                need = n - len(out)
                buf = ctypes.create_string_buffer(need)
                got = wintypes.DWORD(0)
                _k32.ResetEvent(ev)
                ovl.Offset = 0
                ovl.OffsetHigh = 0
                ok = _k32.ReadFile(h, buf, need, ctypes.byref(got), ctypes.byref(ovl))
                if not ok:
                    err = ctypes.get_last_error()
                    if err != _ERROR_IO_PENDING:
                        raise DeepIndexError("protocol_error", f"ReadFile failed ({err})", err)
                    wait_ms = self._remaining_ms(deadline)
                    w = _k32.WaitForSingleObject(ev, wait_ms)
                    if w != _WAIT_OBJECT_0:
                        _k32.CancelIoEx(h, ctypes.byref(ovl))
                        _k32.GetOverlappedResult(h, ctypes.byref(ovl), ctypes.byref(got), True)
                        raise DeepIndexError("timeout", "Pipe read timed out", _WAIT_TIMEOUT)
                    if not _k32.GetOverlappedResult(h, ctypes.byref(ovl), ctypes.byref(got), False):
                        err2 = ctypes.get_last_error()
                        raise DeepIndexError("protocol_error", f"GetOverlappedResult read failed ({err2})", err2)
                if got.value == 0:
                    raise DeepIndexError("protocol_error", "Unexpected EOF on pipe", _ERROR_BROKEN_PIPE)
                out.extend(buf.raw[: got.value])
            return bytes(out)
        finally:
            _k32.CloseHandle(ev)

    def _write_all(self, data: bytes, deadline: float) -> None:
        if self._handle is None:
            raise DeepIndexError("protocol_error", "Pipe is not connected")
        ev = _k32.CreateEventW(None, True, False, None)
        if not ev:
            raise DeepIndexError("internal_error", "CreateEventW failed")
        try:
            ovl = _OVERLAPPED()
            ovl.hEvent = ev
            h = wintypes.HANDLE(self._handle)
            view = memoryview(data)
            sent = 0
            while sent < len(data):
                chunk = bytes(view[sent:])
                put = wintypes.DWORD(0)
                _k32.ResetEvent(ev)
                ovl.Offset = 0
                ovl.OffsetHigh = 0
                ok = _k32.WriteFile(h, chunk, len(chunk), ctypes.byref(put), ctypes.byref(ovl))
                if not ok:
                    err = ctypes.get_last_error()
                    if err != _ERROR_IO_PENDING:
                        raise DeepIndexError("protocol_error", f"WriteFile failed ({err})", err)
                    wait_ms = self._remaining_ms(deadline)
                    w = _k32.WaitForSingleObject(ev, wait_ms)
                    if w != _WAIT_OBJECT_0:
                        _k32.CancelIoEx(h, ctypes.byref(ovl))
                        _k32.GetOverlappedResult(h, ctypes.byref(ovl), ctypes.byref(put), True)
                        raise DeepIndexError("timeout", "Pipe write timed out", _WAIT_TIMEOUT)
                    if not _k32.GetOverlappedResult(h, ctypes.byref(ovl), ctypes.byref(put), False):
                        err2 = ctypes.get_last_error()
                        raise DeepIndexError("protocol_error", f"GetOverlappedResult write failed ({err2})", err2)
                if put.value == 0:
                    raise DeepIndexError("protocol_error", "Zero bytes written on pipe", _ERROR_BROKEN_PIPE)
                sent += put.value
        finally:
            _k32.CloseHandle(ev)

    def send_frame(self, obj: Dict[str, Any], max_bytes: int = MAX_FRAME_BYTES) -> None:
        raw = encode_frame(obj, max_bytes=max_bytes)
        deadline = time.monotonic() + self.total_timeout_ms / 1000.0
        self._write_all(raw, deadline)

    def recv_frame(self, max_bytes: int = MAX_FRAME_BYTES, deadline: Optional[float] = None) -> Dict[str, Any]:
        dl = deadline if deadline is not None else (time.monotonic() + self.total_timeout_ms / 1000.0)
        hdr = self._read_exact(4, dl)
        (length,) = struct.unpack("<I", hdr)
        if length == 0 or length > max_bytes:
            raise DeepIndexError("protocol_error", f"Invalid frame length: {length}")
        payload = self._read_exact(length, dl)
        try:
            text = payload.decode("utf-8", errors="strict")
            obj = json.loads(text)
        except (UnicodeDecodeError, json.JSONDecodeError) as exc:
            raise DeepIndexError("protocol_error", f"Invalid UTF-8 JSON frame: {exc}") from exc
        if not isinstance(obj, dict):
            raise DeepIndexError("protocol_error", "Frame root must be a JSON object")
        return obj

    def _next_req_id(self) -> str:
        self._req_counter += 1
        return f"py-{self._req_counter}"

    def _stream_rpc(self, op: str, body: Dict[str, Any]) -> Generator[Dict[str, Any], None, Dict[str, Any]]:
        self.connect()
        req = dict(body)
        req["op"] = op
        req["req_id"] = self._next_req_id()
        req["proto_ver"] = PROTO_VERSION
        deadline = time.monotonic() + self.total_timeout_ms / 1000.0
        self._write_all(encode_frame(req), deadline)
        saw_begin = False
        while True:
            frame = self.recv_frame(deadline=deadline)
            kind = frame.get("frame")
            if kind == "begin":
                saw_begin = True
                continue
            if kind == "batch":
                if not saw_begin:
                    raise DeepIndexError("protocol_error", "Received batch before begin")
                yield frame
                continue
            if kind == "end":
                if not saw_begin:
                    raise DeepIndexError("protocol_error", "Received end before begin")
                if frame.get("ok") is False and frame.get("error_reason") not in (None, "", "none"):
                    raise DeepIndexError(str(frame["error_reason"]), str(frame.get("error_message", "")))
                return frame
            raise DeepIndexError("protocol_error", f"Unexpected stream frame: {kind!r}")

    def hello(self, client_name: str = "deepindex_client.py", capabilities: Optional[list[str]] = None) -> Dict[str, Any]:
        self.connect()
        caps = capabilities if capabilities is not None else ["search", "pinyin", "scan_tree", "changes", "stats"]
        req = {
            "op": "hello",
            "req_id": self._next_req_id(),
            "proto_ver": PROTO_VERSION,
            "client_name": client_name,
            "capabilities": caps,
            "supports_utf16_b64": True,
        }
        deadline = time.monotonic() + self.total_timeout_ms / 1000.0
        self._write_all(encode_frame(req, max_bytes=16384), deadline)
        resp = self.recv_frame(deadline=deadline)
        if not resp.get("ok", False):
            raise DeepIndexError(
                str(resp.get("error_reason", "internal_error")),
                str(resp.get("error_message", "hello rejected")),
            )
        self.hello_info = resp
        return resp

    def search(self, query: str, root_path: str = "", limit: int = 50, **kwargs: Any) -> Dict[str, Any]:
        body: Dict[str, Any] = {
            "query": query,
            "root_path": root_path,
            "limit": limit,
            "include_files": kwargs.get("include_files", True),
            "include_dirs": kwargs.get("include_dirs", True),
            "sort": kwargs.get("sort", "relevance"),
            "use_pinyin": kwargs.get("use_pinyin", True),
            "allow_skeleton_preview": kwargs.get("allow_skeleton_preview", True),
            "supports_utf16_b64": True,
        }
        items: list[Dict[str, Any]] = []
        gen = self._stream_rpc("search", body)
        while True:
            try:
                batch = next(gen)
                items.extend(batch.get("items", []))
            except StopIteration as stop:
                end = stop.value or {}
                end["items"] = items
                return end

    def scan_tree(
        self, root_path: str, include_files: bool = True, include_dirs: bool = True,
        exclude_globs: Optional[list[str]] = None, policy_digest: str = "",
    ) -> Generator[Dict[str, Any], None, Dict[str, Any]]:
        body = {
            "root_path": root_path,
            "include_files": include_files,
            "include_dirs": include_dirs,
            "exclude_globs": exclude_globs or [],
            "policy_digest": policy_digest,
            "supports_utf16_b64": True,
        }
        return (yield from self._stream_rpc("scan_tree", body))

    def changes(
        self,
        root_path: str,
        cursor: Dict[str, Any],
        max_events: int = 1024,
        policy_digest: Optional[str] = None,
    ) -> Dict[str, Any]:
        body: Dict[str, Any] = {
            "root_path": root_path,
            "cursor": cursor,
            "max_events": max_events,
            "supports_utf16_b64": True,
        }
        if policy_digest is not None:
            body["policy_digest"] = policy_digest
        events: list[Dict[str, Any]] = []
        gen = self._stream_rpc("changes", body)
        while True:
            try:
                batch = next(gen)
                events.extend(batch.get("items", []))
            except StopIteration as stop:
                end = stop.value or {}
                end["events"] = events
                return end

    def stats(self, root_path: str, kind: str = "tree", top_limit: int = 100, min_size_bytes: int = 0) -> Dict[str, Any]:
        body = {
            "root_path": root_path,
            "kind": kind,
            "top_limit": top_limit,
            "min_size_bytes": str(min_size_bytes),
            "supports_utf16_b64": True,
        }
        items: list[Dict[str, Any]] = []
        gen = self._stream_rpc("stats", body)
        while True:
            try:
                batch = next(gen)
                items.extend(batch.get("items", []))
            except StopIteration as stop:
                end = stop.value or {}
                end["items"] = items
                return end
