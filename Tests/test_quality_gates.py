from __future__ import annotations

import json
import shutil
import subprocess
from pathlib import Path

import pytest


REPO_ROOT = Path(__file__).resolve().parents[1]
SCRIPTS = REPO_ROOT / "Scripts"
PWSH = shutil.which("pwsh")

pytestmark = pytest.mark.skipif(PWSH is None, reason="pwsh is required for PowerShell quality gate tests")


PACKAGE_FILES = [
    "DeepBaseCore.dpk",
    "DeepBaseServices.dpk",
    "DeepBasePersistence.dpk",
    "DeepBaseFeatures.dpk",
    "DeepBaseVCL.dpk",
    "DeepBaseFMX.dpk",
]

PROJECT_FILES = [
    name[:-4] + ".dproj" for name in PACKAGE_FILES
]


def run_script(script: Path, *args: object) -> subprocess.CompletedProcess[str]:
    command = [PWSH, "-NoProfile", "-File", str(script), *[str(arg) for arg in args]]
    return subprocess.run(command, capture_output=True, text=True)


def read_report(path: Path) -> dict:
    return json.loads(path.read_text(encoding="utf-8-sig"))


def report_violations(report: dict) -> list[dict]:
    violations = report.get("Violations") or []
    if isinstance(violations, dict):
        return [violations]
    return list(violations)


def rule_names(report: dict) -> set[str]:
    return {str(violation.get("Rule")) for violation in report_violations(report)}


def create_minimal_layer_project(root: Path) -> None:
    for file_name in PACKAGE_FILES:
        unit_name = Path(file_name).stem
        (root / file_name).write_text(
            f"package {unit_name};\nrequires;\nend.\n",
            encoding="utf-8",
        )

    for file_name in PROJECT_FILES:
        (root / file_name).write_text(
            "<Project>\n"
            "  <PropertyGroup>\n"
            "    <DCC_Namespace></DCC_Namespace>\n"
            "    <FrameworkType></FrameworkType>\n"
            "  </PropertyGroup>\n"
            "  <ItemGroup>\n"
            "  </ItemGroup>\n"
            "</Project>\n",
            encoding="utf-8",
        )


def assert_no_powershell_parse_errors(result: subprocess.CompletedProcess[str]) -> None:
    combined = f"{result.stdout}\n{result.stderr}"
    assert "ParserError" not in combined


def test_security_patterns_passes_clean_repo_no_false_positives(tmp_path: Path) -> None:
    requested_clean_repo = Path(r"D:\_ProgsBusiness\DeepBase")
    clean_repo = requested_clean_repo if requested_clean_repo.exists() else REPO_ROOT
    report_path = tmp_path / "report.json"

    result = run_script(
        SCRIPTS / "check-security-patterns.ps1",
        "-SourcePath",
        clean_repo,
        "-ReportPath",
        report_path,
    )

    assert_no_powershell_parse_errors(result)
    assert result.returncode == 0, result.stdout + result.stderr
    report = read_report(report_path)
    assert int(report["ErrorCount"]) == 0


def test_security_patterns_counterfactual_catches_real_private_key_and_bare_delete(tmp_path: Path) -> None:
    workspace = tmp_path / "security-counterfactual"
    (workspace / "Core").mkdir(parents=True)
    (workspace / "Persistence").mkdir(parents=True)

    (workspace / "Core" / "real-key.inc").write_text(
        "-----BEGIN PRIVATE KEY-----\n"
        "MIIEvQIBADANBgkqhkiG9w0BAQEFAASCBKcwggSjAgEAAoIBAQ\n"
        "MIIEvQIBADANBgkqhkiG9w0BAQEFAASCBKcwggSjAgEAAoIBAQ\n"
        "-----END PRIVATE KEY-----\n",
        encoding="utf-8",
    )
    (workspace / "Persistence" / "BadDelete.pas").write_text(
        "unit BadDelete;\n"
        "interface\n"
        "implementation\n"
        "procedure Run;\n"
        "begin\n"
        "  Query.SQL.Text := 'DELETE FROM users;';\n"
        "end;\n"
        "end.\n",
        encoding="utf-8",
    )

    report_path = tmp_path / "report.json"
    result = run_script(
        SCRIPTS / "check-security-patterns.ps1",
        "-SourcePath",
        workspace,
        "-ReportPath",
        report_path,
    )

    assert_no_powershell_parse_errors(result)
    assert result.returncode == 1, result.stdout + result.stderr
    report = read_report(report_path)
    assert int(report["ErrorCount"]) >= 2
    assert {"SecretPrivateKey", "SqlDeleteWithoutWhere"}.issubset(rule_names(report))


def test_security_patterns_allows_multiline_delete_with_where_and_pem_parser(tmp_path: Path) -> None:
    workspace = tmp_path / "security-allowed"
    (workspace / "Core").mkdir(parents=True)
    (workspace / "Persistence").mkdir(parents=True)

    (workspace / "Core" / "Parser.pas").write_text(
        "unit Parser;\n"
        "interface\n"
        "implementation\n"
        "procedure TParser.Check;\n"
        "begin\n"
        "  if L.Contains('-----BEGIN PRIVATE KEY-----') then\n"
        "    ;\n"
        "end;\n"
        "end.\n",
        encoding="utf-8",
    )
    (workspace / "Persistence" / "SafeDelete.pas").write_text(
        "unit SafeDelete;\n"
        "interface\n"
        "implementation\n"
        "procedure Run;\n"
        "begin\n"
        "  Query.SQL.Text := 'DELETE FROM t ' +\n"
        "                    'WHERE id = :id';\n"
        "end;\n"
        "end.\n",
        encoding="utf-8",
    )

    report_path = tmp_path / "report.json"
    result = run_script(
        SCRIPTS / "check-security-patterns.ps1",
        "-SourcePath",
        workspace,
        "-ReportPath",
        report_path,
    )

    assert_no_powershell_parse_errors(result)
    assert result.returncode == 0, result.stdout + result.stderr
    report = read_report(report_path)
    assert int(report["ErrorCount"]) == 0


def test_layer_violations_counterfactual_fails_on_data_db_in_features(tmp_path: Path) -> None:
    workspace = tmp_path / "layer-counterfactual"
    (workspace / "Features").mkdir(parents=True)
    create_minimal_layer_project(workspace)

    (workspace / "Features" / "Bad.pas").write_text(
        "unit Bad;\n"
        "interface\n"
        "uses Data.DB;\n"
        "implementation\n"
        "end.\n",
        encoding="utf-8",
    )

    report_path = tmp_path / "report.json"
    result = run_script(
        SCRIPTS / "check-layer-violations.ps1",
        "-SourcePath",
        workspace,
        "-ReportPath",
        report_path,
    )

    assert_no_powershell_parse_errors(result)
    assert result.returncode == 1, result.stdout + result.stderr
    report = read_report(report_path)
    assert "FireDacOutsidePersistence" in rule_names(report)


def test_entropy_counterfactual_fails_when_layer_violation_present(tmp_path: Path) -> None:
    workspace = tmp_path / "entropy-counterfactual"
    scripts_dir = workspace / "Scripts"
    scripts_dir.mkdir(parents=True)
    (workspace / "Features").mkdir(parents=True)

    shutil.copy2(SCRIPTS / "check-entropy.ps1", scripts_dir / "check-entropy.ps1")
    shutil.copy2(SCRIPTS / "check-layer-violations.ps1", scripts_dir / "check-layer-violations.ps1")
    create_minimal_layer_project(workspace)

    (workspace / "Features" / "Bad.pas").write_text(
        "unit Bad;\n"
        "interface\n"
        "uses Data.DB;\n"
        "implementation\n"
        "end.\n",
        encoding="utf-8",
    )

    report_path = tmp_path / "report.json"
    result = run_script(
        scripts_dir / "check-entropy.ps1",
        "-OutputDir",
        tmp_path / "reports",
        "-ReportPath",
        report_path,
        "-SkipTests",
    )

    assert_no_powershell_parse_errors(result)
    assert "Layer check: FAILED" in result.stdout, result.stdout + result.stderr
    assert result.returncode == 1, result.stdout + result.stderr

    layer_report = read_report(report_path)
    assert int(layer_report["ErrorCount"]) > 0
    assert "FireDacOutsidePersistence" in rule_names(layer_report)
