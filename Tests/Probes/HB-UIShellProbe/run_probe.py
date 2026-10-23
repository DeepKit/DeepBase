import ctypes
from ctypes import wintypes
import os
import sys

class STARTUPINFO(ctypes.Structure):
    _fields_ = [
        ('cb', wintypes.DWORD),
        ('lpReserved', wintypes.LPWSTR),
        ('lpDesktop', wintypes.LPWSTR),
        ('lpTitle', wintypes.LPWSTR),
        ('dwX', wintypes.DWORD),
        ('dwY', wintypes.DWORD),
        ('dwXSize', wintypes.DWORD),
        ('dwYSize', wintypes.DWORD),
        ('dwXCountChars', wintypes.DWORD),
        ('dwYCountChars', wintypes.DWORD),
        ('dwFillAttribute', wintypes.DWORD),
        ('dwFlags', wintypes.DWORD),
        ('wShowWindow', wintypes.WORD),
        ('cbReserved2', wintypes.WORD),
        ('lpReserved2', ctypes.c_char_p),
        ('hStdInput', wintypes.HANDLE),
        ('hStdOutput', wintypes.HANDLE),
        ('hStdError', wintypes.HANDLE),
    ]

class PROCESS_INFORMATION(ctypes.Structure):
    _fields_ = [
        ('hProcess', wintypes.HANDLE),
        ('hThread', wintypes.HANDLE),
        ('dwProcessId', wintypes.DWORD),
        ('dwThreadId', wintypes.DWORD),
    ]

class SECURITY_ATTRIBUTES(ctypes.Structure):
    _fields_ = [
        ('nLength', wintypes.DWORD),
        ('lpSecurityDescriptor', ctypes.c_void_p),
        ('bInheritHandle', wintypes.BOOL),
    ]

def run_probe(exe_path, log_path, timeout_ms=60000):
    sa = SECURITY_ATTRIBUTES()
    sa.nLength = ctypes.sizeof(SECURITY_ATTRIBUTES)
    sa.bInheritHandle = True
    sa.lpSecurityDescriptor = None

    GENERIC_WRITE = 0x40000000
    CREATE_ALWAYS = 2
    FILE_ATTRIBUTE_NORMAL = 0x80

    os.makedirs(os.path.dirname(os.path.abspath(log_path)), exist_ok=True)
    h_file = ctypes.windll.kernel32.CreateFileW(
        log_path, GENERIC_WRITE, 0, ctypes.byref(sa), CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, None
    )

    si = STARTUPINFO()
    si.cb = ctypes.sizeof(STARTUPINFO)
    si.lpDesktop = r'WinSta0\Default'
    si.dwFlags = 0x00000100 # STARTF_USESTDHANDLES
    si.hStdOutput = h_file
    si.hStdError = h_file

    pi = PROCESS_INFORMATION()

    res = ctypes.windll.kernel32.CreateProcessW(
        None, exe_path, None, None, True, 0, None, None, ctypes.byref(si), ctypes.byref(pi)
    )

    if not res:
        err = ctypes.windll.kernel32.GetLastError()
        ctypes.windll.kernel32.CloseHandle(h_file)
        raise RuntimeError(f"CreateProcessW failed with error {err}")

    wait_res = ctypes.windll.kernel32.WaitForSingleObject(pi.hProcess, timeout_ms)
    exit_code = wintypes.DWORD()
    ctypes.windll.kernel32.GetExitCodeProcess(pi.hProcess, ctypes.byref(exit_code))
    ctypes.windll.kernel32.CloseHandle(pi.hProcess)
    ctypes.windll.kernel32.CloseHandle(pi.hThread)
    ctypes.windll.kernel32.CloseHandle(h_file)

    return exit_code.value

if __name__ == '__main__':
    if len(sys.argv) < 3:
        print("Usage: python run_probe.py <exe_path> <log_path> [timeout_ms]")
        sys.exit(1)
    exe = sys.argv[1]
    log = sys.argv[2]
    timeout = int(sys.argv[3]) if len(sys.argv) > 3 else 60000
    code = run_probe(exe, log, timeout)
    print(f"{exe} -> {log} ExitCode={code}")
    sys.exit(code)
