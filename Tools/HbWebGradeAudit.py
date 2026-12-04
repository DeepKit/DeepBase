from __future__ import annotations

import json
import re
import sys
from pathlib import Path

CORE_GDI_GUARDED_UNITS = (
    'DeepBase.VCL.HB.Controls.pas',
    'DeepBase.VCL.HB.Cards.pas',
    'DeepBase.VCL.HB.CommandPalette.pas',
    'DeepBase.VCL.HB.Gate.pas',
    'DeepBase.VCL.HB.VirtualList.pas',
    'DeepBase.VCL.HB.ShareCard.pas',
)

_GDI_ROUNDRECT_RE = re.compile(
    r'\b(Winapi\.Windows\.RoundRect|Winapi\.Windows\.Ellipse|CanvasObj\.RoundRect|Bmp\.Canvas\.RoundRect)\s*\('
)
_INLINE_COMMENT_RE = re.compile(r'//.*$')


def _code_lines(text: str) -> list[tuple[int, str]]:
    lines: list[tuple[int, str]] = []
    in_brace_comment = False
    for lineno, line in enumerate(text.splitlines(), 1):
        out: list[str] = []
        i = 0
        n = len(line)
        while i < n:
            if in_brace_comment:
                if line[i] == '}':
                    in_brace_comment = False
                i += 1
                continue
            if line[i] == '{' and (i + 1 >= n or line[i + 1] != '$'):
                in_brace_comment = True
                i += 1
                continue
            if line[i:i + 2] == '//':
                break
            out.append(line[i])
            i += 1
        code = ''.join(out)
        if code.strip():
            lines.append((lineno, code))
    return lines


def _read_text(path: Path) -> str:
    return path.read_text(encoding='utf-8-sig', errors='replace')


def _read_text_if_exists(path: Path) -> str:
    if path.is_file():
        return _read_text(path)
    return ''


def audit_hb_webgrade(repo_root: str, max_delphi_loc: int = 3000) -> dict:
    root = Path(repo_root)
    vcl_dir = root / 'VCL'

    gdi_roundrect_hits: list[str] = []
    for name in CORE_GDI_GUARDED_UNITS:
        path = vcl_dir / name
        if path.is_file():
            for lineno, line in _code_lines(_read_text(path)):
                if _GDI_ROUNDRECT_RE.search(line):
                    gdi_roundrect_hits.append(f'{name}:{lineno}')

    screen_ppi_hits: list[str] = []
    for p in sorted(vcl_dir.glob('*.pas')):
        for lineno, line in _code_lines(_read_text(p)):
            if 'Screen.PixelsPerInch' in line:
                screen_ppi_hits.append(f'{p.name}:{lineno}')

    legacy_shell_bevel_hits: list[str] = []
    legacy_shell = vcl_dir / 'DeepBase.VCL.DeepShell.MainForm.pas'
    if legacy_shell.is_file():
        for lineno, line in _code_lines(_read_text(legacy_shell)):
            if 'bvLowered' in line:
                legacy_shell_bevel_hits.append(
                    f'DeepBase.VCL.DeepShell.MainForm.pas:{lineno}'
                )

    controls_txt = _read_text_if_exists(
        vcl_dir / 'DeepBase.VCL.HB.Controls.pas'
    )
    style_resolver_txt = _read_text_if_exists(
        root / 'Core' / 'DeepBase.HB.StyleResolver.pas'
    )
    cards_txt = _read_text_if_exists(
        vcl_dir / 'DeepBase.VCL.HB.Cards.pas'
    )
    fsh_txt = _read_text_if_exists(
        vcl_dir / 'DeepBase.VCL.FormStateHelper.pas'
    )

    disabled_alpha_dimming = (
        'BlendAlphaColor(ParentBg, Tokens.Primary' in controls_txt
        or (
            'THbStyleResolver.ResolveButton' in controls_txt
            and 'hbsDisabled' in style_resolver_txt
            and 'BlendAlphaColor(AParentBg, ATokens.Primary, 0.40)' in style_resolver_txt
        )
    )

    webgrade_primitives = {
        'DrawWebRoundedSurface': 'DrawWebRoundedSurface' in controls_txt,
        'DrawHbVectorIcon': 'DrawHbVectorIcon' in controls_txt,
        'THbFlexPanel': 'THbFlexPanel' in controls_txt,
        'CursorHandPoint': 'crHandPoint' in controls_txt,
        'DisabledAlphaDimming': disabled_alpha_dimming,
        'HoverTransition': 'FHoverProgress' in controls_txt,
        'AutoFitPadding': 'AutoFitPadding' in controls_txt,
        'CardElevationPaint': (
            'FElevation' in cards_txt and 'THbCard.Paint' in cards_txt
        ),
    }

    dpi_multimon_primitives = {
        'GetControlPPI': 'GetControlPPI' in controls_txt,
        'ChangeScale': 'ChangeScale' in controls_txt,
        'UpdateDpiMetrics': 'UpdateDpiMetrics' in controls_txt,
        'FormStateLogicalDip': all(
            k in fsh_txt for k in ('SavedPPI', 'WidthDip', 'HeightDip')
        ),
        'FormStateWorkareaClamp92': '0.92' in fsh_txt,
    }

    missing_bom_files: list[str] = []
    over_loc_files: list[str] = []
    for p in sorted(vcl_dir.glob('DeepBase.VCL.HB.*.pas')):
        raw = p.read_bytes()
        if any(b > 127 for b in raw) and not raw.startswith(b'\xef\xbb\xbf'):
            missing_bom_files.append(p.name)
        loc = len(raw.splitlines())
        if loc > max_delphi_loc:
            over_loc_files.append(f'{p.name}:{loc}')

    all_pass = (
        not gdi_roundrect_hits
        and not screen_ppi_hits
        and not legacy_shell_bevel_hits
        and not missing_bom_files
        and not over_loc_files
        and all(webgrade_primitives.values())
        and all(dpi_multimon_primitives.values())
    )

    return {
        'all_pass': all_pass,
        'max_delphi_loc': max_delphi_loc,
        'gdi_roundrect_hits': gdi_roundrect_hits,
        'screen_ppi_hits': screen_ppi_hits,
        'legacy_shell_bevel_hits': legacy_shell_bevel_hits,
        'missing_bom_files': missing_bom_files,
        'over_loc_files': over_loc_files,
        'webgrade_primitives': webgrade_primitives,
        'dpi_multimon_primitives': dpi_multimon_primitives,
    }


def main(argv=None) -> int:
    args = list(sys.argv[1:] if argv is None else argv)
    repo_root = args[0] if args else str(Path(__file__).resolve().parents[1])
    report = audit_hb_webgrade(repo_root)
    print(json.dumps(report, ensure_ascii=False, indent=2))
    return 0 if report['all_pass'] else 1


if __name__ == '__main__':
    raise SystemExit(main())
