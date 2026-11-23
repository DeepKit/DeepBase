# -*- coding: utf-8 -*-
"""TDD, Hygiene, and Counterfactual SPW gate suite for WO-20261123-HB-ARCH-ALG-OPT."""
from __future__ import annotations

import shutil
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
REPO_ROOT = Path(r"D:\_Progs\02Business\DeepBase")
DCC64 = Path(r"D:\Program Files (x86)\Embarcadero\Studio\37.0\bin\dcc64.exe")


def _read_candidate(rel: str) -> str:
    p = ROOT / rel
    if not p.is_file():
        p = REPO_ROOT / rel
    raw = p.read_bytes()
    assert raw.startswith(b"\xef\xbb\xbf"), f"Missing UTF-8 BOM on {rel}"
    text = raw.decode("utf-8-sig")
    assert len(text.splitlines()) <= 3000, f"LOC limit (3000) exceeded on {rel}"
    return text


def test_wp1_counterfactual_hb_core_caches_tokens_and_o1_listeners() -> None:
    txt = _read_candidate("Core/DeepBase.HB.Core.pas")
    assert "FCachedTokens" in txt and "FCachedTokensRevision" in txt, (
        "THbTheme must maintain a revision-keyed FCachedTokens snapshot to avoid per-Paint dictionary & density recomputation"
    )
    assert "class function IsDarkSurface: Boolean;" in txt, (
        "THbTheme must expose memoized IsDarkSurface to eliminate repeated RelativeLuminance Power(2.4) calls per Paint"
    )
    assert "FListenerSet" in txt, (
        "THbTheme must maintain O(1) FListenerSet hash index alongside FListeners list"
    )


def test_wp1_counterfactual_perftier_ignores_idle_gaps_and_wires_hover_tick() -> None:
    txt_pt = _read_candidate("Core/DeepBase.HB.PerfTier.pas")
    assert "IDLE_GAP_RESET_MS" in txt_pt, (
        "THbPerfTier.RecordTick must reset on idle gaps > IDLE_GAP_RESET_MS instead of recording multi-second idle pauses as frame lag"
    )
    txt_ctrl = _read_candidate("VCL/DeepBase.VCL.HB.Controls.pas")
    assert "THbPerfTier.RecordTick" in txt_ctrl, (
        "THbCustomControl.OnHoverAnimTimer must call THbPerfTier.RecordTick for closed-loop degradation"
    )


def test_wp1_counterfactual_controls_reuse_shared_stringformat_and_font_key() -> None:
    txt = _read_candidate("VCL/DeepBase.VCL.HB.Controls.pas")
    assert "THbTheme.IsDarkSurface" in txt, (
        "THbButton.Paint must use THbTheme.IsDarkSurface instead of per-frame RelativeLuminance"
    )
    assert "GStringFormatCenter" in txt and "Graphics.DrawString(FCaption, -1, Font, TextRect, GStringFormatCenter, TextBrush)" in txt, (
        "THbButton.Paint must reuse shared GStringFormatCenter instead of per-frame TGPStringFormat.Create/Free"
    )


def test_wp1_delphi_compile_check() -> None:
    assert DCC64.is_file(), f"dcc64 not found: {DCC64}"
    with tempfile.TemporaryDirectory(prefix="hb_opt_wp1_") as td:
        tmp = Path(td)
        out_dcu = tmp / "dcu"
        out_dcu.mkdir(parents=True, exist_ok=True)
        subs = ("Core", "VCL", "FMX", "Services", "Persistence", "Governance", "Features", "UI", "Tests")
        cand_dirs = [str(ROOT / s) for s in subs if (ROOT / s).is_dir()]
        repo_dirs = [str(REPO_ROOT / s) for s in subs if (REPO_ROOT / s).is_dir()]
        u_paths = ";".join(cand_dirs + repo_dirs)
        ns = "Winapi;System.Win;Data.Win;Datasnap.Win;Web.Win;Soap.Win;Xml.Win;System;Xml;Data;Datasnap;Web;Soap;Vcl;Vcl.Imaging;Vcl.Touch;Vcl.Samples;Vcl.Shell;FMX"
        target = ROOT / "VCL/DeepBase.VCL.HB.Controls.pas"
        if not target.is_file():
            target = REPO_ROOT / "VCL/DeepBase.VCL.HB.Controls.pas"
        cmd = [
            str(DCC64), "-B", "-Q", "--codepage:65001",
            f"-N0{out_dcu}", f"-U{u_paths}", f"-I{u_paths}", f"-R{u_paths}",
            f"-NS{ns}", str(target),
        ]
        cp = subprocess.run(cmd, cwd=str(tmp), capture_output=True, text=True, timeout=120)
        assert cp.returncode == 0, f"WP1 dcc64 compile failed:\n{cp.stdout}\n{cp.stderr}"


def test_wp2_counterfactual_waterfall_uses_o1_hash_index_and_begin_end_update() -> None:
    txt = _read_candidate("VCL/DeepBase.VCL.HB.Waterfall.pas")
    assert "FCardIndexById" in txt and "FFacetIndexById" in txt, (
        "THbFacetWaterfall must maintain O(1) FCardIndexById and FFacetIndexById hash maps"
    )
    assert "DisableAlign" in txt and "EnableAlign" in txt, (
        "RebuildWaterfall/RebuildLeftRail must batch layout with DisableAlign/EnableAlign"
    )
    assert "procedure BeginUpdate;" in txt and "procedure EndUpdate;" in txt, (
        "THbFacetWaterfall must support BeginUpdate/EndUpdate batch rebuild coalescing"
    )


def test_wp2_counterfactual_selection_and_virtuallist_fast_paths() -> None:
    txt_sel = _read_candidate("Core/DeepBase.HB.Selection.Types.pas")
    assert "if FCheckedMap.Count = 0 then" in txt_sel, (
        "THbSelectionManager.VisibleSelectedCount must short-circuit in O(1) when FCheckedMap.Count = 0"
    )
    txt_vl = _read_candidate("VCL/DeepBase.VCL.HB.VirtualList.pas")
    assert "FSearchFilterLower" in txt_vl, (
        "THbVirtualList must precompute normalized FSearchFilterLower instead of per-row LowerCase(Trim(...)) + string concatenation"
    )


def test_wp2_hb_arch_alg_opt_delphi_runtime_suite() -> None:
    assert DCC64.is_file(), f"dcc64 not found: {DCC64}"
    dpr_src = ROOT / "Tests/Test.WO20261123.HbArchAlgOpt.dpr"
    if not dpr_src.is_file():
        dpr_src = REPO_ROOT / "Tests/Test.WO20261123.HbArchAlgOpt.dpr"
    assert dpr_src.is_file(), f"Test dpr not found: {dpr_src}"

    with tempfile.TemporaryDirectory(prefix="hb_opt_spw_") as td:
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

        cmd = [
            str(DCC64), "-B", "-Q", "--codepage:65001",
            f"-E{out_bin}", f"-N0{out_dcu}",
            f"-U{u_paths}", f"-I{u_paths}", f"-R{u_paths}",
            f"-NS{ns}", str(dpr_copy),
        ]
        cp = subprocess.run(cmd, cwd=str(tmp), capture_output=True, text=True, timeout=120)
        assert cp.returncode == 0, f"dcc64 compile failed:\n{cp.stdout}\n{cp.stderr}"

        exe = out_bin / "Test.WO20261123.HbArchAlgOpt.exe"
        assert exe.is_file(), "Compiled test exe missing"
        run_cp = subprocess.run([str(exe)], cwd=str(out_bin), capture_output=True, text=True, timeout=60)
        assert run_cp.returncode == 0, f"Runtime test failed (exit={run_cp.returncode}):\n{run_cp.stdout}\n{run_cp.stderr}"
        assert "ALL 15/15 HB ARCH/ALG/IMPL OPTIMIZATION TESTS PASSED" in run_cp.stdout, run_cp.stdout
