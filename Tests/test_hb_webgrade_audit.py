"""Tests and counterfactual assertions for Tools/HbWebGradeAudit.py (WO-20261122-HB-WEBGRADE-001)."""
from __future__ import annotations

import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
if str(ROOT / "Tools") not in sys.path:
    sys.path.insert(0, str(ROOT / "Tools"))

import HbWebGradeAudit as audit  # noqa: E402

BOM = b"\xef\xbb\xbf"


def _make_clean_repo(tmp_path: Path) -> Path:
    vcl = tmp_path / "VCL"
    vcl.mkdir(parents=True, exist_ok=True)
    controls = (
        "unit DeepBase.VCL.HB.Controls;\n"
        "// 中文注释\n"
        "interface\n"
        "type\n"
        "  THbCustomControl = class\n"
        "    function GetControlPPI: Integer;\n"
        "    procedure ChangeScale(M, D: Integer; isDpiChange: Boolean); override;\n"
        "    procedure UpdateDpiMetrics(ANewPPI: Integer); virtual;\n"
        "    procedure DrawWebRoundedSurface;\n"
        "    procedure DrawHbVectorIcon;\n"
        "  end;\n"
        "  THbFlexPanel = class(THbCustomControl)\n"
        "  end;\n"
        "implementation\n"
        "// Cursor := crHandPoint;\n"
        "// FHoverProgress := 0.0;\n"
        "// FAutoFitPadding := False;\n"
        "// BlendAlphaColor(ParentBg, Tokens.Primary, 0.40);\n"
        "end.\n"
    )
    (vcl / "DeepBase.VCL.HB.Controls.pas").write_bytes(BOM + controls.encode("utf-8"))
    (vcl / "DeepBase.VCL.HB.Cards.pas").write_bytes(
        BOM
        + (
            "unit DeepBase.VCL.HB.Cards;\n"
            "implementation\n"
            "procedure THbCard.Paint;\n"
            "begin\n"
            "  // uses FElevation with DrawWebRoundedSurface\n"
            "  if FElevation > 0 then;\n"
            "end;\n"
            "end.\n"
        ).encode("utf-8")
    )
    for name in (
        "DeepBase.VCL.HB.CommandPalette.pas",
        "DeepBase.VCL.HB.Gate.pas",
        "DeepBase.VCL.HB.VirtualList.pas",
        "DeepBase.VCL.HB.ShareCard.pas",
    ):
        (vcl / name).write_bytes(
            BOM + f"unit {name[:-4]};\n// 中文\nend.\n".encode("utf-8")
        )
    (vcl / "DeepBase.VCL.FormStateHelper.pas").write_bytes(
        BOM
        + (
            "unit DeepBase.VCL.FormStateHelper;\n"
            "// SavedPPI WidthDip HeightDip 0.92\n"
            "end.\n"
        ).encode("utf-8")
    )
    (vcl / "DeepBase.VCL.DeepShell.MainForm.pas").write_bytes(
        BOM
        + (
            "unit DeepBase.VCL.DeepShell.MainForm;\n"
            "// THbTheme.Tokens applied, BevelOuter := bvNone\n"
            "end.\n"
        ).encode("utf-8")
    )
    return tmp_path


def test_audit_passes_clean_synthetic_repo(tmp_path: Path) -> None:
    repo = _make_clean_repo(tmp_path)
    report = audit.audit_hb_webgrade(str(repo), max_delphi_loc=3000)
    assert report["all_pass"] is True, report
    assert report["gdi_roundrect_hits"] == []
    assert report["screen_ppi_hits"] == []
    assert report["missing_bom_files"] == []
    assert report["over_loc_files"] == []
    assert report["legacy_shell_bevel_hits"] == []
    assert all(report["webgrade_primitives"].values())
    assert all(report["dpi_multimon_primitives"].values())


def test_counterfactual_detects_gdi_roundrect_and_ellipse(tmp_path: Path) -> None:
    repo = _make_clean_repo(tmp_path)
    (repo / "VCL" / "DeepBase.VCL.HB.VirtualList.pas").write_bytes(
        BOM
        + (
            "unit DeepBase.VCL.HB.VirtualList;\n"
            "begin\n"
            "  Winapi.Windows.RoundRect(DC, 0, 0, 10, 10, 4, 4);\n"
            "  Winapi.Windows.Ellipse(DC, 0, 0, 10, 10);\n"
            "end.\n"
        ).encode("utf-8")
    )
    report = audit.audit_hb_webgrade(str(repo))
    assert report["all_pass"] is False
    assert len(report["gdi_roundrect_hits"]) == 2


def test_counterfactual_detects_screen_pixelsperinch_and_missing_dpi_primitives(
    tmp_path: Path,
) -> None:
    repo = _make_clean_repo(tmp_path)
    (repo / "VCL" / "DeepBase.VCL.HB.NavTree.pas").write_bytes(
        BOM
        + (
            "unit DeepBase.VCL.HB.NavTree;\n"
            "begin\n"
            "  Result := APixels * (Screen.PixelsPerInch / 96.0);\n"
            "end.\n"
        ).encode("utf-8")
    )
    (repo / "VCL" / "DeepBase.VCL.FormStateHelper.pas").write_bytes(
        BOM + b"unit DeepBase.VCL.FormStateHelper;\nend.\n"
    )
    report = audit.audit_hb_webgrade(str(repo))
    assert report["all_pass"] is False
    assert any("DeepBase.VCL.HB.NavTree.pas" in h for h in report["screen_ppi_hits"])
    assert report["dpi_multimon_primitives"]["FormStateLogicalDip"] is False


def test_counterfactual_detects_missing_bom_over_3000_loc_and_legacy_bevel(
    tmp_path: Path,
) -> None:
    repo = _make_clean_repo(tmp_path)
    (repo / "VCL" / "DeepBase.VCL.HB.Gate.pas").write_bytes(
        ("unit DeepBase.VCL.HB.Gate;\n// 缺BOM中文\n" + "// line\n" * 3005).encode(
            "utf-8"
        )
    )
    (repo / "VCL" / "DeepBase.VCL.DeepShell.MainForm.pas").write_bytes(
        BOM + b"unit DeepBase.VCL.DeepShell.MainForm;\n  FTopPanel.BevelOuter := bvLowered;\nend.\n"
    )
    report = audit.audit_hb_webgrade(str(repo), max_delphi_loc=3000)
    assert report["all_pass"] is False
    assert "DeepBase.VCL.HB.Gate.pas" in report["missing_bom_files"]
    assert any("DeepBase.VCL.HB.Gate.pas" in x for x in report["over_loc_files"])
    assert len(report["legacy_shell_bevel_hits"]) == 1


def test_cli_returns_nonzero_on_failure_and_outputs_valid_json(
    tmp_path: Path, capsys
) -> None:
    repo = _make_clean_repo(tmp_path)
    rc_ok = audit.main([str(repo)])
    out_ok = json.loads(capsys.readouterr().out)
    assert rc_ok == 0
    assert out_ok["all_pass"] is True

    (repo / "VCL" / "DeepBase.VCL.HB.Cards.pas").write_bytes(
        BOM + b"unit DeepBase.VCL.HB.Cards;\n  Winapi.Windows.RoundRect(DC,0,0,1,1,2,2);\nend.\n"
    )
    rc_fail = audit.main([str(repo)])
    out_fail = json.loads(capsys.readouterr().out)
    assert rc_fail == 1
    assert out_fail["all_pass"] is False


def test_ignores_delphi_brace_block_comments_for_screen_ppi(tmp_path: Path) -> None:
    repo = _make_clean_repo(tmp_path)
    (repo / "VCL" / "DeepBase.VCL.HB.Splitter.pas").write_bytes(
        BOM
        + (
            "{\n"
            "  - CurrentPPI-based scaling (no global Screen.PixelsPerInch copy)\n"
            "}\n"
            "unit DeepBase.VCL.HB.Splitter;\n"
            "end.\n"
        ).encode("utf-8")
    )
    report = audit.audit_hb_webgrade(str(repo))
    assert report["screen_ppi_hits"] == []
    assert report["all_pass"] is True


def test_audit_passes_with_style_resolver_ssot(tmp_path: Path) -> None:
    repo = _make_clean_repo(tmp_path)
    controls_path = repo / "VCL" / "DeepBase.VCL.HB.Controls.pas"
    controls_src = controls_path.read_text(encoding="utf-8-sig").replace(
        "// BlendAlphaColor(ParentBg, Tokens.Primary, 0.40);",
        "// Style := THbStyleResolver.ResolveButton(Tokens, FKind, State, FHoverProgress, ParentBg);",
    )
    controls_path.write_bytes(BOM + controls_src.encode("utf-8"))
    core_dir = repo / "Core"
    core_dir.mkdir(parents=True, exist_ok=True)
    (core_dir / "DeepBase.HB.StyleResolver.pas").write_bytes(
        BOM
        + (
            "unit DeepBase.HB.StyleResolver;\n"
            "implementation\n"
            "  if AState = hbsDisabled then\n"
            "    Result.BgColor := BlendAlphaColor(AParentBg, ATokens.Primary, 0.40);\n"
            "end.\n"
        ).encode("utf-8")
    )
    report = audit.audit_hb_webgrade(str(repo))
    assert report["webgrade_primitives"]["DisabledAlphaDimming"] is True
    assert report["all_pass"] is True


def test_counterfactual_detects_missing_disabled_alpha_dimming(tmp_path: Path) -> None:
    repo = _make_clean_repo(tmp_path)
    controls_path = repo / "VCL" / "DeepBase.VCL.HB.Controls.pas"
    controls_src = controls_path.read_text(encoding="utf-8-sig").replace(
        "// BlendAlphaColor(ParentBg, Tokens.Primary, 0.40);",
        "// Style := THbStyleResolver.ResolveButton(Tokens, FKind, State, FHoverProgress, ParentBg);",
    )
    controls_path.write_bytes(BOM + controls_src.encode("utf-8"))
    core_dir = repo / "Core"
    core_dir.mkdir(parents=True, exist_ok=True)
    (core_dir / "DeepBase.HB.StyleResolver.pas").write_bytes(
        BOM
        + (
            "unit DeepBase.HB.StyleResolver;\n"
            "implementation\n"
            "  if AState = hbsDisabled then\n"
            "    Result.BgColor := ATokens.Primary;\n"
            "end.\n"
        ).encode("utf-8")
    )
    report = audit.audit_hb_webgrade(str(repo))
    assert report["webgrade_primitives"]["DisabledAlphaDimming"] is False
    assert report["all_pass"] is False
