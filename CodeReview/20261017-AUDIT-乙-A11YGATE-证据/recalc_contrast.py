#!/usr/bin/env python3
"""
WO-20261017-HB-乙-A11YGATE 主控独立复算脚本（Python 独立实现）
用于对 Core/DeepBase.HB.Palettes.pas 内的 10 套内置主题的四色对进行 WCAG 相对亮度与对比度复算。
"""

import os
import re
import json
import sys

# Ensure UTF-8 stdout on Windows console/redirection
if hasattr(sys.stdout, 'reconfigure'):
    sys.stdout.reconfigure(encoding='utf-8')

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '../..'))
PALETTES_PATH = os.path.join(REPO_ROOT, 'Core', 'DeepBase.HB.Palettes.pas')

def srgb_luminance(hex_str: str) -> float:
    clean = hex_str.strip().lstrip('#')
    r8 = int(clean[0:2], 16) / 255.0
    g8 = int(clean[2:4], 16) / 255.0
    b8 = int(clean[4:6], 16) / 255.0

    def to_linear(c: float) -> float:
        return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4

    return 0.2126 * to_linear(r8) + 0.7152 * to_linear(g8) + 0.0722 * to_linear(b8)

def contrast_ratio(hex1: str, hex2: str) -> float:
    l1 = srgb_luminance(hex1)
    l2 = srgb_luminance(hex2)
    lighter = max(l1, l2)
    darker = min(l1, l2)
    return (lighter + 0.05) / (darker + 0.05)

def extract_themes_from_pas(pas_path: str):
    with open(pas_path, 'r', encoding='utf-8') as f:
        content = f.read()

    const_pattern = re.compile(r'JSON_([A-Z0-9_]+)\s*=\s*([\s\S]*?);')
    lit_pattern = re.compile(r"'((?:[^']|'')*)'")
    themes = []

    for match in const_pattern.finditer(content):
        const_name = match.group(1)
        body = match.group(2)
        literals = [m.group(1).replace("''", "'") for m in lit_pattern.finditer(body)]
        json_str = "".join(literals)
        theme_dict = json.loads(json_str)
        themes.append((const_name, theme_dict))

    return themes

def main():
    print("=" * 80)
    print("HB 调色板语义色对比度独立复算（Python · WCAG 2.1 相对亮度）")
    print(f"数据源：{PALETTES_PATH}")
    print("=" * 80)

    themes = extract_themes_from_pas(PALETTES_PATH)
    print(f"抽取内置主题数：{len(themes)}")
    print("-" * 80)

    header = f"| {'主题 ID':<16} | {'Ink/Surf (≥9.0)':<15} | {'Ink/Alt (≥9.0)':<15} | {'Muted/Surf (≥4.5)':<17} | {'Muted/Alt (≥4.5)':<16} | 结论 |"
    print(header)
    print("|" + "-" * 18 + "|" + "-" * 17 + "|" + "-" * 17 + "|" + "-" * 19 + "|" + "-" * 18 + "|------|")

    all_pass = True
    total_checks = 0

    for const_name, t in themes:
        tid = t.get('id', const_name)
        surf = t['surface']['surface']
        alt = t['surface']['surfaceAlt']
        ink = t['ink']['ink']
        muted = t['ink']['inkMuted']

        c_ink_surf = contrast_ratio(ink, surf)
        c_ink_alt = contrast_ratio(ink, alt)
        c_mut_surf = contrast_ratio(muted, surf)
        c_mut_alt = contrast_ratio(muted, alt)

        ok1 = c_ink_surf >= 9.0
        ok2 = c_ink_alt >= 9.0
        ok3 = c_mut_surf >= 4.5
        ok4 = c_mut_alt >= 4.5
        pass_theme = ok1 and ok2 and ok3 and ok4
        if not pass_theme:
            all_pass = False

        total_checks += 4
        s1 = f"{c_ink_surf:.2f}:1 {'[OK]' if ok1 else '[X]'}"
        s2 = f"{c_ink_alt:.2f}:1 {'[OK]' if ok2 else '[X]'}"
        s3 = f"{c_mut_surf:.2f}:1 {'[OK]' if ok3 else '[X]'}"
        s4 = f"{c_mut_alt:.2f}:1 {'[OK]' if ok4 else '[X]'}"
        status = "PASS" if pass_theme else "FAIL"

        line = f"| {tid:<16} | {s1:<15} | {s2:<15} | {s3:<17} | {s4:<16} | {status} |"
        print(line)

    print("-" * 80)
    print(f"总计检查：{len(themes)} 套主题，{total_checks} 个色对")
    verdict = "ALL PASSED (全部达标)" if all_pass else "FAILED (存在不达标项)"
    print(f"复算裁决：{verdict}")
    print("=" * 80)

    # Optional file output
    out_file = None
    if len(sys.argv) > 1 and not sys.argv[1].startswith('--'):
        out_file = sys.argv[1]
    elif '--out' in sys.argv:
        idx = sys.argv.index('--out')
        if idx + 1 < len(sys.argv):
            out_file = sys.argv[idx + 1]

    if out_file:
        with open(out_file, 'w', encoding='utf-8') as f:
            f.write("=" * 80 + "\n")
            f.write("HB 调色板语义色对比度独立复算（Python · WCAG 2.1 相对亮度）\n")
            f.write(f"数据源：{PALETTES_PATH}\n")
            f.write("=" * 80 + "\n")
            f.write(f"抽取内置主题数：{len(themes)}\n")
            f.write("-" * 80 + "\n")
            f.write(header + "\n")
            f.write("|" + "-" * 18 + "|" + "-" * 17 + "|" + "-" * 17 + "|" + "-" * 19 + "|" + "-" * 18 + "|------|\n")
            for const_name, t in themes:
                tid = t.get('id', const_name)
                surf = t['surface']['surface']
                alt = t['surface']['surfaceAlt']
                ink = t['ink']['ink']
                muted = t['ink']['inkMuted']

                c_ink_surf = contrast_ratio(ink, surf)
                c_ink_alt = contrast_ratio(ink, alt)
                c_mut_surf = contrast_ratio(muted, surf)
                c_mut_alt = contrast_ratio(muted, alt)

                ok1 = c_ink_surf >= 9.0
                ok2 = c_ink_alt >= 9.0
                ok3 = c_mut_surf >= 4.5
                ok4 = c_mut_alt >= 4.5
                pass_theme = ok1 and ok2 and ok3 and ok4

                s1 = f"{c_ink_surf:.2f}:1 {'[OK]' if ok1 else '[X]'}"
                s2 = f"{c_ink_alt:.2f}:1 {'[OK]' if ok2 else '[X]'}"
                s3 = f"{c_mut_surf:.2f}:1 {'[OK]' if ok3 else '[X]'}"
                s4 = f"{c_mut_alt:.2f}:1 {'[OK]' if ok4 else '[X]'}"
                status = "PASS" if pass_theme else "FAIL"
                f.write(f"| {tid:<16} | {s1:<15} | {s2:<15} | {s3:<17} | {s4:<16} | {status} |\n")
            f.write("-" * 80 + "\n")
            f.write(f"总计检查：{len(themes)} 套主题，{total_checks} 个色对\n")
            f.write(f"复算裁决：{verdict}\n")
            f.write("=" * 80 + "\n")
        print(f"\n[OK] 独立复算结果已写入：{out_file}")

    if not all_pass:
        sys.exit(1)

if __name__ == '__main__':
    main()
