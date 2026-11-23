# -*- coding: utf-8 -*-
"""TDD, Counterfactual, and Gates #8/#9/#10 SPW suite for HB P0-P2 Architecture Refactor."""
from __future__ import annotations

import shutil
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
REPO_ROOT = Path(r"D:\_Progs\02Business\DeepBase")
DCC64 = Path(r"D:\Program Files (x86)\Embarcadero\Studio\37.0\bin\dcc64.exe")


def _read_cand(rel: str) -> str:
    p = ROOT / rel
    if not p.is_file():
        p = REPO_ROOT / rel
    raw = p.read_bytes()
    assert raw.startswith(b"\xef\xbb\xbf"), f"Missing UTF-8 BOM on {rel}"
    txt = raw.decode("utf-8-sig")
    assert len(txt.splitlines()) <= 3000, f"LOC limit (3000) exceeded on {rel}"
    return txt


def _compile_and_run(phase: str) -> str:
    assert DCC64.is_file(), f"dcc64 not found: {DCC64}"
    dpr_src = ROOT / "Tests/Test.WO20261123.HbP0P2Full.dpr"
    if not dpr_src.is_file():
        dpr_src = REPO_ROOT / "Tests/Test.WO20261123.HbP0P2Full.dpr"
    assert dpr_src.is_file(), f"Missing {dpr_src}"

    with tempfile.TemporaryDirectory(prefix=f"hb_{phase}_") as td:
        tmp = Path(td)
        out_bin = tmp / "bin"
        out_dcu = tmp / "dcu"
        out_bin.mkdir(parents=True, exist_ok=True)
        out_dcu.mkdir(parents=True, exist_ok=True)

        subs = ("Core", "VCL", "FMX", "Services", "Persistence", "Governance", "Features", "UI", "Tests")
        cand_dirs = [str(ROOT / s) for s in subs if (ROOT / s).is_dir()]
        repo_dirs = [str(REPO_ROOT / s) for s in subs if (REPO_ROOT / s).is_dir()]
        u_paths = ";".join(cand_dirs + repo_dirs)
        ns = "Winapi;System.Win;Data.Win;Datasnap.Win;Web.Win;Soap.Win;Xml.Win;System;Xml;Data;Datasnap;Web;Soap;Vcl;Vcl.Imaging;Vcl.Touch;Vcl.Samples;Vcl.Shell;FMX"

        dpr_copy = tmp / dpr_src.name
        shutil.copy2(dpr_src, dpr_copy)

        defines: list[str] = []
        if phase in ("p1", "all"):
            defines.append("-DTEST_P1")
        if phase in ("p2", "all"):
            defines.append("-DTEST_P2")
        cmd = [
            str(DCC64), "-B", "-Q", "--codepage:65001", *defines,
            f"-E{out_bin}", f"-N0{out_dcu}",
            f"-U{u_paths}", f"-I{u_paths}", f"-R{u_paths}",
            f"-NS{ns}", str(dpr_copy),
        ]
        cp = subprocess.run(cmd, cwd=str(tmp), capture_output=True, text=True, timeout=120)
        assert cp.returncode == 0, f"dcc64 compile failed:\n{cp.stdout}\n{cp.stderr}"

        exe = out_bin / "Test.WO20261123.HbP0P2Full.exe"
        run_cp = subprocess.run([str(exe), phase], cwd=str(out_bin), capture_output=True, text=True, timeout=60)
        assert run_cp.returncode == 0, f"Runtime failed (phase={phase}, exit={run_cp.returncode}):\n{run_cp.stdout}\n{run_cp.stderr}"
        return run_cp.stdout


# --- P0 Counterfactual & Runtime ---

def test_p0_counterfactual_anim_scheduler_and_scratchpad() -> None:
    infra = _read_cand("VCL/DeepBase.VCL.HB.RenderInfra.pas")
    assert "THbAnimationScheduler" in infra, "Missing THbAnimationScheduler"
    assert "THbGdiPlusScratchpad" in infra, "Missing THbGdiPlusScratchpad"
    assert "THbPaintScope" in infra, "Missing THbPaintScope"
    assert "timeBeginPeriod" not in infra, "Forbidden timeBeginPeriod(1) power drain"
    assert "SetClip" in infra, "THbPaintScope must apply rcPaint ClipRect via SetClip"
    assert "MainThreadID" in infra, "Scratchpad/Scheduler must assert main-thread ownership"

    style = _read_cand("Core/DeepBase.HB.StyleResolver.pas")
    assert "THbStyleResolver" in style and "ResolveButton" in style, "Missing Core THbStyleResolver SSOT"

    ctrl = _read_cand("VCL/DeepBase.VCL.HB.Controls.pas")
    assert "THbAnimationScheduler.Instance" in ctrl, "THbCustomControl hover must use THbAnimationScheduler"
    assert "THbStyleResolver.ResolveButton" in ctrl, "THbButton.Paint must delegate color state derivation to THbStyleResolver"


def test_p0_delphi_runtime() -> None:
    out = _compile_and_run("p0")
    assert "HB P0-P2 TESTS PASSED (phase=p0)" in out, out


# --- P1 Counterfactual & Runtime ---

def test_p1_counterfactual_graphic_control_shadow_text_defer() -> None:
    gc = _read_cand("VCL/DeepBase.VCL.HB.GraphicControl.pas")
    assert "THbGraphicControl = class(TGraphicControl" in gc, "THbGraphicControl must inherit from TGraphicControl (zero HWND)"
    assert "RelayoutMetrics" in gc, "THbGraphicControl must expose RelayoutMetrics DPI hook"

    infra = _read_cand("VCL/DeepBase.VCL.HB.RenderInfra.pas")
    assert "THbShadowCache" in infra and "AlphaBlend" in infra, "Missing 9-Slice THbShadowCache with AlphaBlend"
    assert "THbTextMeasureCache" in infra, "Missing bounded LRU THbTextMeasureCache"

    ctrl = _read_cand("VCL/DeepBase.VCL.HB.Controls.pas")
    assert "BeginDeferWindowPos" in ctrl, "THbFlexPanel.Reflow must batch TWinControl moves with BeginDeferWindowPos"


def test_p1_delphi_runtime() -> None:
    out = _compile_and_run("p1")
    assert "HB P0-P2 TESTS PASSED (phase=p1)" in out, out


# --- P2 Counterfactual & Full Gates #8/#9/#10 Runtime ---

def test_p2_counterfactual_viewport_engine_and_virtual_waterfall() -> None:
    ve = _read_cand("Core/DeepBase.HB.ViewportEngine.pas")
    assert "THbViewportEngine" in ve and "GetVisibleRange" in ve, "Missing Core THbViewportEngine"

    wf = _read_cand("VCL/DeepBase.VCL.HB.Waterfall.pas")
    assert "THbViewportEngine" in wf, "THbFacetWaterfall must integrate THbViewportEngine for virtualized viewport recycling"


def test_p2_full_gates_8_9_10_runtime() -> None:
    out = _compile_and_run("all")
    assert "P2_Gate8_1000CardWaterfall_HandleBudget" in out, out
    assert "P2_Gate9_500Frames_ZeroHandleLeak" in out, out
    assert "P2_Gate9_500Frames_ZeroHeapBlockGrowth" in out, out
    assert "P2_Gate9_500Frames_P95Under4ms" in out, out
    assert "HB P0-P2 TESTS PASSED (phase=all)" in out, out
