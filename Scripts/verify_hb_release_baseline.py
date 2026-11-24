"""DeepBase VCL HB Win64 Release Baseline & Idle-CPU Verification Script.

Compiles `Tools/Gallery/hbtheme_gallery.dpr` and `Tools/UIShellGallery/HB.UIShellGallery.dpr`
in Win64 Release mode (`-$D- -$L- -$Y- -O+ -DRELEASE`) into an isolated temporary directory,
launches each binary, and measures:
  - EXE size (MB)
  - Working Set (RSS), Private Bytes, Unique Set Size (USS)
  - Windows GDI & USER handle counts (`GetGuiResources`)
  - Active idle CPU (%) and Minimized/background idle CPU (%)

Exit code 0 if all targets compile and pass optional threshold checks.
"""
from __future__ import annotations

import argparse
import ctypes
import json
import subprocess
import sys
import tempfile
import time
from ctypes import wintypes
from pathlib import Path
from typing import Any

import psutil

DCC64 = Path(r"D:\Program Files (x86)\Embarcadero\Studio\37.0\bin\dcc64.exe")
REPO_ROOT = Path(__file__).resolve().parents[1]
SUBS = ("Core", "VCL", "FMX", "Services", "Persistence", "Governance", "Features", "UI")
NS = (
    "Winapi;System.Win;Data.Win;Datasnap.Win;Web.Win;Soap.Win;Xml.Win;"
    "System;Xml;Data;Datasnap;Web;Soap;Vcl;Vcl.Imaging;Vcl.Touch;Vcl.Samples;Vcl.Shell;FMX"
)

user32 = ctypes.windll.user32
kernel32 = ctypes.windll.kernel32
PROCESS_QUERY_LIMITED_INFORMATION = 0x1000
SW_MINIMIZE = 6


def _get_gui_counts(pid: int) -> tuple[int, int]:
    handle = kernel32.OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, False, pid)
    if not handle:
        return -1, -1
    try:
        return int(user32.GetGuiResources(handle, 0)), int(user32.GetGuiResources(handle, 1))
    finally:
        kernel32.CloseHandle(handle)


def _find_top_windows(pid: int) -> list[int]:
    hwnds: list[int] = []
    cb_type = ctypes.WINFUNCTYPE(wintypes.BOOL, wintypes.HWND, wintypes.LPARAM)

    def _cb(hwnd: int, _lparam: int) -> bool:
        if not user32.IsWindowVisible(hwnd):
            return True
        win_pid = wintypes.DWORD(0)
        user32.GetWindowThreadProcessId(hwnd, ctypes.byref(win_pid))
        if int(win_pid.value) == pid:
            hwnds.append(int(hwnd))
        return True

    user32.EnumWindows(cb_type(_cb), 0)
    return hwnds


def _measure_target(repo_root: Path, name: str, dpr: Path, tmp_root: Path, sample_sec: float) -> dict[str, Any]:
    out_bin = tmp_root / name / "bin"
    out_dcu = tmp_root / name / "dcu"
    out_bin.mkdir(parents=True, exist_ok=True)
    out_dcu.mkdir(parents=True, exist_ok=True)

    base_u = ";".join(str(repo_root / s) for s in SUBS if (repo_root / s).is_dir())
    u_paths = f"{base_u};{dpr.parent}"
    cmd = [
        str(DCC64), "-B", "-Q", "--codepage:65001",
        "-$D-", "-$L-", "-$Y-", "-O+", "-DRELEASE",
        f"-E{out_bin}", f"-N0{out_dcu}",
        f"-U{u_paths}", f"-I{u_paths}", f"-R{u_paths}",
        f"-NS{NS}", str(dpr),
    ]
    cp = subprocess.run(cmd, cwd=str(dpr.parent), capture_output=True, text=True, timeout=240)
    if cp.returncode != 0:
        return {
            "name": name,
            "ok": False,
            "error": f"dcc64 failed (rc={cp.returncode}): {cp.stdout[-800:]}\n{cp.stderr[-400:]}",
        }

    exe = out_bin / f"{dpr.stem}.exe"
    size_mb = round(exe.stat().st_size / (1024 * 1024), 2)
    proc = subprocess.Popen([str(exe)], cwd=str(out_bin))
    try:
        time.sleep(2.5)
        p = psutil.Process(proc.pid)
        p.cpu_percent(interval=None)
        time.sleep(sample_sec)
        cpu_active = round(float(p.cpu_percent(interval=None)), 2)
        mi = p.memory_full_info()
        gdi, usr = _get_gui_counts(proc.pid)

        # Also measure minimized/background CPU to confirm zero background timer wakeups
        for hwnd in _find_top_windows(proc.pid):
            user32.ShowWindow(hwnd, SW_MINIMIZE)
        time.sleep(0.8)
        p.cpu_percent(interval=None)
        time.sleep(sample_sec)
        cpu_minimized = round(float(p.cpu_percent(interval=None)), 2)

        return {
            "name": name,
            "ok": True,
            "exe_mb": size_mb,
            "rss_mb": round(mi.rss / 1048576.0, 2),
            "private_mb": round(mi.private / 1048576.0, 2),
            "uss_mb": round(mi.uss / 1048576.0, 2),
            "gdi_handles": gdi,
            "user_handles": usr,
            "idle_cpu_pct": cpu_active,
            "minimized_cpu_pct": cpu_minimized,
        }
    finally:
        proc.terminate()
        try:
            proc.wait(timeout=3)
        except Exception:
            proc.kill()


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Verify DeepBase VCL HB Win64 Release baseline metrics")
    parser.add_argument("--repo", default=str(REPO_ROOT), help="DeepBase repository root")
    parser.add_argument("--sample-sec", type=float, default=1.5, help="CPU sampling window in seconds")
    parser.add_argument("--json", action="store_true", help="Emit JSON output")
    parser.add_argument("--check-thresholds", action="store_true", help="Fail if idle/minimized CPU exceeds gates")
    args = parser.parse_args(argv)

    repo = Path(args.repo).resolve()
    if not DCC64.is_file():
        print(f"ERROR: dcc64.exe not found at {DCC64}", file=sys.stderr)
        return 2

    targets = [
        ("hbtheme_gallery", repo / "Tools/Gallery/hbtheme_gallery.dpr"),
        ("HB.UIShellGallery", repo / "Tools/UIShellGallery/HB.UIShellGallery.dpr"),
    ]
    results: list[dict[str, Any]] = []
    with tempfile.TemporaryDirectory(prefix="hb_rel64_base_") as td:
        tmp = Path(td)
        for name, dpr in targets:
            results.append(_measure_target(repo, name, dpr, tmp, args.sample_sec))

    failures: list[str] = []
    for row in results:
        if not row.get("ok"):
            failures.append(f"{row['name']}: {row.get('error')}")
            continue
        if args.check_thresholds:
            if row["name"] == "HB.UIShellGallery" and row["idle_cpu_pct"] > 1.0:
                failures.append(f"HB.UIShellGallery idle_cpu_pct={row['idle_cpu_pct']} > 1.0")
            if row["minimized_cpu_pct"] > 1.5:
                failures.append(f"{row['name']} minimized_cpu_pct={row['minimized_cpu_pct']} > 1.5")

    if args.json:
        print(json.dumps({"ok": not failures, "results": results, "failures": failures}, ensure_ascii=False, indent=2))
    else:
        for row in results:
            if not row.get("ok"):
                print(f"FAIL {row['name']}: {row.get('error')}")
            else:
                print(
                    f"RELEASE {row['name']}: EXE={row['exe_mb']:.2f}MB "
                    f"RSS={row['rss_mb']:.2f}MB Private={row['private_mb']:.2f}MB USS={row['uss_mb']:.2f}MB "
                    f"GDI={row['gdi_handles']} USER={row['user_handles']} "
                    f"ActiveCPU={row['idle_cpu_pct']:.1f}% MinCPU={row['minimized_cpu_pct']:.1f}%"
                )
        for f in failures:
            print(f"GATE FAIL: {f}", file=sys.stderr)
    return 1 if failures else 0


if __name__ == "__main__":
    raise SystemExit(main())
