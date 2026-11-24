"""WO-20261124-DB-WP1..WP4 DeepBase HB Package & Deep Adoption TDD Suite."""
from __future__ import annotations

import os
import re
import shutil
import subprocess
import tempfile
from pathlib import Path

REPO_ROOT = Path(r"D:\_Progs\02Business\DeepBase")
CAND_ROOT = Path.cwd().resolve()
RSVARS = Path(r"D:\Program Files (x86)\Embarcadero\Studio\37.0\bin\rsvars.bat")
MSBUILD = Path(r"C:\Windows\Microsoft.NET\Framework\v4.0.30319\MSBuild.exe")


def _read_cand(rel: str) -> str:
    p = CAND_ROOT / rel
    if not p.is_file():
        p = REPO_ROOT / rel
    raw = p.read_bytes()
    if rel.lower().endswith((".pas", ".dpr", ".dpk")):
        assert raw.startswith(b"\xef\xbb\xbf"), f"Missing UTF-8 BOM on {rel}"
    return raw.decode("utf-8-sig")


# --- DB-WP1: Package DPK Registration & Full Win64 Package Chain Build ---

def test_wp1_counterfactual_dpk_contains_all_new_units() -> None:
    core_dpk = _read_cand("DeepBaseCore.dpk")
    for unit in (
        "DeepBase.SecureMemory",
        "DeepBase.HB.StyleResolver",
        "DeepBase.HB.ViewportEngine",
    ):
        assert unit in core_dpk, f"DeepBaseCore.dpk must contain {unit}"

    vcl_dpk = _read_cand("DeepBaseVCL.dpk")
    for unit in (
        "DeepBase.VCL.HB.RenderInfra",
        "DeepBase.VCL.HB.GraphicControl",
    ):
        assert unit in vcl_dpk, f"DeepBaseVCL.dpk must contain {unit}"


def test_wp1_msbuild_win64_package_chain() -> None:
    assert RSVARS.is_file(), f"Missing {RSVARS}"
    assert MSBUILD.is_file(), f"Missing {MSBUILD}"
    # Build in formal repo ONLY after overlaying candidate .dpk into a temp copy?
    # Better: compile Core + VCL package chain using temp overlay of candidate .dpk files if in SPW workspace!
    if CAND_ROOT != REPO_ROOT and (CAND_ROOT / "DeepBaseCore.dpk").is_file():
        # Copy minimal dpk/dproj overlay into temp dir? MSBuild .dproj uses relative Core\ / VCL\ paths,
        # so verify via dcc64 package compile (-B) directly in temp dir against CAND_ROOT + REPO_ROOT!
        dcc64 = Path(r"D:\Program Files (x86)\Embarcadero\Studio\37.0\bin\dcc64.exe")
        assert dcc64.is_file()
        subs = ("Core", "VCL", "Services", "Persistence", "Governance", "Features", "UI", "LLM", "Inference", "Platform")
        u_dirs = [str(CAND_ROOT / s) for s in subs if (CAND_ROOT / s).is_dir()] + [
            str(REPO_ROOT / s) for s in subs if (REPO_ROOT / s).is_dir()
        ]
        with tempfile.TemporaryDirectory(prefix="db_dpk_spw_") as td:
            tmp = Path(td)
            dcu = tmp / "dcu"
            dcp = tmp / "dcp"
            bpl = tmp / "bpl"
            dcu.mkdir(); dcp.mkdir(); bpl.mkdir()
            for res_file in (*REPO_ROOT.glob("DeepBase*.res"), *REPO_ROOT.glob("DeepBase*.otares")):
                shutil.copy2(res_file, tmp / res_file.name)
            u_path = ";".join([str(dcp), str(dcu), str(tmp), *u_dirs, str(REPO_ROOT)])
            ns = "Winapi;System.Win;Data.Win;Datasnap.Win;Web.Win;Soap.Win;Xml.Win;System;Xml;Data;Datasnap;Web;Soap;Vcl;Vcl.Imaging;Vcl.Touch;Vcl.Samples;Vcl.Shell"
            for dpk_name in ("DeepBaseCore.dpk", "DeepBaseServices.dpk", "DeepBaseLLM.dpk", "DeepBaseFeatures.dpk", "DeepBaseVCL.dpk"):
                src_dpk = (CAND_ROOT / dpk_name) if (CAND_ROOT / dpk_name).is_file() else (REPO_ROOT / dpk_name)
                # Copy dpk into REPO_ROOT? Never mutate REPO_ROOT! Compile with -U pointing to REPO_ROOT and rewritten relative paths in tmp dpk
                txt = src_dpk.read_text(encoding="utf-8-sig")
                # Rewrite relative 'Core\...' / 'VCL\...' / 'Services\...' / 'LLM\...' / 'Features\...' paths to absolute REPO_ROOT (or CAND_ROOT if present)
                def _abs_in(m: re.Match[str]) -> str:
                    rel_p = m.group(1).replace("\\", "/")
                    cand_p = CAND_ROOT / rel_p
                    real_p = cand_p if cand_p.is_file() else (REPO_ROOT / rel_p)
                    return f"in '{str(real_p)}'"
                txt_abs = re.sub(r"in\s+'([^']+)'", _abs_in, txt)
                dst_dpk = tmp / dpk_name
                dst_dpk.write_bytes(b"\xef\xbb\xbf" + txt_abs.encode("utf-8"))
                build_flag = ["-B"] if dpk_name == "DeepBaseCore.dpk" else []
                cmd = [
                    str(dcc64), *build_flag, "-Q", "--codepage:65001",
                    f"-LE{bpl}", f"-LN{dcp}", f"-N0{dcu}",
                    f"-U{u_path}", f"-I{u_path}", f"-R{u_path}",
                    f"-NS{ns}", str(dst_dpk),
                ]
                cp = subprocess.run(cmd, cwd=str(REPO_ROOT), capture_output=True, text=True, timeout=240)
                assert cp.returncode == 0, f"{dpk_name} compile failed:\n{cp.stdout[-1500:]}\n{cp.stderr[-500:]}"
                for u in ("DeepBase.HB.StyleResolver", "DeepBase.HB.ViewportEngine", "DeepBase.VCL.HB.RenderInfra", "DeepBase.VCL.HB.GraphicControl"):
                    assert f"W1033 Unit '{u}'" not in cp.stdout, f"Implicit import W1033 for {u} in {dpk_name}"
        return

    # Formal workspace MSBuild full chain verification
    pkgs = ("DeepBaseCore.dproj", "DeepBaseServices.dproj", "DeepBaseLLM.dproj", "DeepBaseFeatures.dproj", "DeepBaseVCL.dproj")
    for proj in pkgs:
        cmd_str = f'call "{RSVARS}" && "{MSBUILD}" "{REPO_ROOT / proj}" /t:Build /p:Config=Debug /p:Platform=Win64 /v:minimal /nologo'
        cp = subprocess.run(["cmd.exe", "/c", cmd_str], cwd=str(REPO_ROOT), capture_output=True, text=True, timeout=240)
        assert cp.returncode == 0, f"MSBuild {proj} failed:\n{cp.stdout[-1500:]}\n{cp.stderr[-500:]}"
        for u in ("DeepBase.HB.StyleResolver", "DeepBase.HB.ViewportEngine", "DeepBase.VCL.HB.RenderInfra", "DeepBase.VCL.HB.GraphicControl"):
            assert f"W1033 Unit '{u}'" not in cp.stdout, f"Implicit import W1033 for {u} in {proj}"
