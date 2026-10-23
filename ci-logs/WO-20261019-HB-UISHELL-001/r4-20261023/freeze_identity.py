import hashlib
import json
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(r"D:/_Progs/02Business/DeepBase")
EVID = ROOT / "ci-logs/WO-20261019-HB-UISHELL-001/r4-20261023"
ORDER = ROOT / "docs/ui/work-orders/WO-20261022-HB-乙-UISHELL-R4续办执行单.md"
MAIN_ORDER = ROOT / "docs/ui/work-orders/WO-20261019-HB-UISHELL-001-界面公共承载底座下放与AXIS消费工单.md"
AUDIT = Path(r"D:/_Progs/02Business/DeepAxis/docs/286-HB与AXIS主控审核及续办派单-20261022.md")

FILES = [
    "Core/DeepBase.EHAI.Types.pas",
    "Core/DeepBase.HB.Command.Router.pas",
    "Core/DeepBase.HB.Core.pas",
    "Core/DeepBase.HB.Grid.Types.pas",
    "Core/DeepBase.HB.Palettes.pas",
    "Core/DeepBase.HB.VirtualList.Types.pas",
    "Core/DeepBase.HB.DataState.Types.pas",
    "Core/DeepBase.HB.Floating.Types.pas",
    "Core/DeepBase.HB.Layout.Types.pas",
    "Core/DeepBase.HB.SectionHost.Types.pas",
    "Core/DeepBase.HB.Selection.Types.pas",
    "VCL/DeepBase.VCL.HB.Cards.pas",
    "VCL/DeepBase.VCL.HB.Grid.pas",
    "VCL/DeepBase.VCL.HB.PageControl.pas",
    "VCL/DeepBase.VCL.HB.VirtualList.pas",
    "VCL/DeepBase.VCL.HB.Floating.pas",
    "VCL/DeepBase.VCL.HB.SectionHost.pas",
    "VCL/DeepBase.VCL.HB.Splitter.pas",
    "Tests/Probes/HB-UIShellProbe/HB.UIShellProbe.dpr",
    "Tests/Probes/HB-UIShellProbe/UIShell.R4Audit.dpr",
    "Tests/Probes/HB-UIShellProbe/UIShell.R4DesktopChoiceAudit.dpr",
    "Tools/UIShellGallery/HB.UIShellGallery.MainForm.pas",
    "DeepBaseCore.dpk",
    "DeepBaseCore.dproj",
    "DeepBaseVCL.dpk",
    "DeepBasePersistence.dpk",
]


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def git(*args: str) -> str:
    out = subprocess.run(["git", *args], cwd=ROOT, capture_output=True)
    return out.stdout.decode("utf-8", "replace").strip()


def blob_hash(path: Path) -> str:
    data = path.read_bytes()
    head = b"blob %d\0" % len(data)
    return hashlib.sha1(head + data).hexdigest()


def file_entry(rel: str) -> dict:
    p = ROOT / rel
    if not p.exists():
        return {"path": rel, "exists": False}
    data = p.read_bytes()
    return {
        "path": rel,
        "exists": True,
        "bytes": len(data),
        "sha256_worktree": sha256_bytes(data),
        "git_blob_sha1": blob_hash(p),
        "has_utf8_bom": data.startswith(b"\xef\xbb\xbf"),
    }


def doc_entry(p: Path) -> dict:
    if not p.exists():
        return {"path": str(p), "exists": False}
    data = p.read_bytes()
    return {
        "path": str(p),
        "exists": True,
        "bytes": len(data),
        "sha256": sha256_bytes(data),
    }


def main() -> int:
    now = datetime.now(timezone.utc).astimezone()
    status = git("status", "--porcelain")
    head = git("rev-parse", "HEAD")
    branch = git("rev-parse", "--abbrev-ref", "HEAD")
    diff = subprocess.run(
        ["git", "diff", "--"] + FILES, cwd=ROOT, capture_output=True
    ).stdout
    (EVID / "worktree.diff").write_bytes(diff)

    result = {
        "schema": "hb-uishell-r4-freeze/v1",
        "captured_at": now.isoformat(),
        "captured_at_utc": now.astimezone(timezone.utc).isoformat(),
        "workspace": str(ROOT),
        "git_head": head,
        "git_branch": branch,
        "delivery_identity": "DeepBase 开发乙 / WO-20261022-HB-乙-UISHELL-R4",
        "orders": [doc_entry(ORDER), doc_entry(MAIN_ORDER), doc_entry(AUDIT)],
        "files": [file_entry(rel) for rel in FILES],
        "worktree_diff_bytes": len(diff),
        "worktree_diff_sha256": sha256_bytes(diff),
        "status_entries": len([line for line in status.splitlines() if line.strip()]),
        "status_porcelain": status.splitlines(),
        "notes": [
            "sha256_worktree is the on-disk byte identity; git_blob_sha1 is the Git blob identity.",
            "A CRLF/BOM-only difference changes neither content identity silently: both are recorded.",
            "status_porcelain is the full workspace status, including other-line files that are not part of this delivery.",
        ],
    }
    out = EVID / "r4-freeze.json"
    out.write_text(json.dumps(result, ensure_ascii=False, indent=2), encoding="utf-8")
    print(json.dumps({
        "out": str(out),
        "head": head,
        "files": len(result["files"]),
        "diff_sha256": result["worktree_diff_sha256"],
        "status_entries": result["status_entries"],
    }, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    sys.exit(main())
