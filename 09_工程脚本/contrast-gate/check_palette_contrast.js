// DeepBase HB 调色板对比度机械门禁（WO-20261017-HB-乙-A11YGATE）
//
// 目的：把语义色对比度契约从文档文字变成机械门禁。
// 上游依据：`docs/29.ui.HB视觉基础设施-总设计与原生桌面全景架构书.md` §3.1
// 契约判据：
//   - Ink vs surface 均 ≥ 9:1
//   - Ink vs surfaceAlt 均 ≥ 9:1
//   - InkMuted vs surface 均 ≥ 4.5:1
//   - InkMuted vs surfaceAlt 均 ≥ 4.5:1
//
// ── SSOT 边界 ───────────────────────────────────────────────────────────────────
//   从 Core/DeepBase.HB.Palettes.pas 内 JSON 常量机械正则抽取十六进制色值，
//   严禁手工维护色表（防色表漂移）。
//   若扫描到 0 套主题、文件读取失败或 JSON 解析失败，一律 fail-closed 报 EXIT≠0。
//
// 用法: node check_palette_contrast.js [--root <dir>] [--palettes <file>]
// 退出码：0 全部达标；1 存在对比度不达标色对；2 结构非法/JSON解析失败/扫到0套主题；3 文件读取失败/参数非法。
'use strict';
const fs = require('fs');
const path = require('path');
const { parseGateArgs } = require('../gate-args');

const OPTS = parseGateArgs(process.argv.slice(2), {
  label: '调色板对比度',
  root: path.join(__dirname, '../..'),
  valued: ['palettes'],
});
if (OPTS.flags.has('help')) {
  console.log('用法: node check_palette_contrast.js [--root <dir>] [--palettes <file>]');
  process.exit(0);
}

const REPO = OPTS.root;
const PALETTES_REL = (OPTS.values.get('palettes') || [])[0] || 'Core/DeepBase.HB.Palettes.pas';
const PALETTES_FILE = path.resolve(REPO, PALETTES_REL);

// ── WCAG 2.1 相对亮度与对比度公式 ──────────────────────────────────────────────
const HEX_COLOR_REGEX = /^#[0-9A-Fa-f]{6}$/;

function srgbLuminance(hex) {
  if (typeof hex !== 'string' || !HEX_COLOR_REGEX.test(hex)) return 0;
  const clean = hex.slice(1);
  const r8 = parseInt(clean.slice(0, 2), 16) / 255;
  const g8 = parseInt(clean.slice(2, 4), 16) / 255;
  const b8 = parseInt(clean.slice(4, 6), 16) / 255;
  const toLinear = c => c <= 0.04045 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4);
  return 0.2126 * toLinear(r8) + 0.7152 * toLinear(g8) + 0.0722 * toLinear(b8);
}

function contrastRatio(hex1, hex2) {
  const l1 = srgbLuminance(hex1);
  const l2 = srgbLuminance(hex2);
  const lighter = Math.max(l1, l2);
  const darker = Math.min(l1, l2);
  return (lighter + 0.05) / (darker + 0.05);
}

// ── 读取与解析 ────────────────────────────────────────────────────────────────
let srcText;
try {
  srcText = fs.readFileSync(PALETTES_FILE, 'utf8');
} catch (e) {
  console.error(`调色板对比度门禁失败：读取文件失败 ${PALETTES_FILE} (${e.message})`);
  process.exit(3);
}

const constRegex = /JSON_([A-Z0-9_]+)\s*=\s*([\s\S]*?);/g;
const themes = [];
let match;
while ((match = constRegex.exec(srcText)) !== null) {
  const constName = match[1];
  const body = match[2];
  const stringLiterals = [];
  const litRegex = /'((?:[^']|'')*)'/g;
  let litMatch;
  while ((litMatch = litRegex.exec(body)) !== null) {
    stringLiterals.push(litMatch[1].replace(/''/g, "'"));
  }
  const jsonStr = stringLiterals.join('');
  let parsed;
  try {
    parsed = JSON.parse(jsonStr);
  } catch (err) {
    console.error(`调色板对比度门禁失败：常量 JSON_${constName} JSON 解析失败: ${err.message}`);
    process.exit(2);
  }

  const id = parsed.id || constName;
  const surface = parsed.surface && parsed.surface.surface;
  const surfaceAlt = parsed.surface && parsed.surface.surfaceAlt;
  const ink = parsed.ink && parsed.ink.ink;
  const inkMuted = parsed.ink && parsed.ink.inkMuted;

  if (!surface || !surfaceAlt || !ink || !inkMuted) {
    console.error(`调色板对比度门禁失败：主题 [${id}] (JSON_${constName}) 缺少必要色值字段 (surface/surfaceAlt/ink/inkMuted)`);
    process.exit(2);
  }

  const colorFields = [
    { key: 'surface', val: surface },
    { key: 'surfaceAlt', val: surfaceAlt },
    { key: 'ink', val: ink },
    { key: 'inkMuted', val: inkMuted },
  ];
  for (const cf of colorFields) {
    if (typeof cf.val !== 'string' || !HEX_COLOR_REGEX.test(cf.val)) {
      console.error(`调色板对比度门禁失败：主题 [${id}] (JSON_${constName}) 色值字段 [${cf.key}] 格式非法: "${cf.val}" (期望格式为 ^#[0-9A-Fa-f]{6}$)`);
      process.exit(2);
    }
  }

  themes.push({
    id,
    constName,
    surface,
    surfaceAlt,
    ink,
    inkMuted,
  });
}

if (themes.length === 0) {
  console.error(`调色板对比度门禁失败：未扫描到任何内置主题定义（扫到 0 套主题，fail-closed 拒绝）: ${PALETTES_FILE}`);
  process.exit(2);
}

// ── 检查 4 个色对对比度 ───────────────────────────────────────────────────────
// 判据：Ink vs surface/surfaceAlt 均 ≥ 9:1；InkMuted vs surface/surfaceAlt 均 ≥ 4.5:1
const CHECKS = [
  { name: 'ink vs surface', fgKey: 'ink', bgKey: 'surface', threshold: 9.0 },
  { name: 'ink vs surfaceAlt', fgKey: 'ink', bgKey: 'surfaceAlt', threshold: 9.0 },
  { name: 'inkMuted vs surface', fgKey: 'inkMuted', bgKey: 'surface', threshold: 4.5 },
  { name: 'inkMuted vs surfaceAlt', fgKey: 'inkMuted', bgKey: 'surfaceAlt', threshold: 4.5 },
];

const violations = [];
let totalPairsChecked = 0;

for (const theme of themes) {
  for (const chk of CHECKS) {
    totalPairsChecked++;
    const fg = theme[chk.fgKey];
    const bg = theme[chk.bgKey];
    const ratio = contrastRatio(fg, bg);
    // 浮点精度保护：取小数点后两位比较，若 ratio < threshold 则判定违规
    if (ratio < chk.threshold) {
      violations.push({
        id: theme.id,
        constName: theme.constName,
        checkName: chk.name,
        fgKey: chk.fgKey,
        fgVal: fg,
        bgKey: chk.bgKey,
        bgVal: bg,
        actual: ratio,
        threshold: chk.threshold,
        gap: chk.threshold - ratio,
      });
    }
  }
}

if (violations.length > 0) {
  console.error(`调色板对比度门禁失败，违规 ${violations.length} 项（共检查 ${themes.length} 套主题，${totalPairsChecked} 个色对）:`);
  for (const v of violations) {
    console.error(`  [${v.id}] ${v.checkName}: 实测值 ${v.actual.toFixed(2)}:1 < 判据 ≥${v.threshold}:1 (差 ${v.gap.toFixed(2)}) [${v.fgVal} on ${v.bgVal}]`);
  }
  process.exit(1);
}

console.log(`调色板对比度门禁通过：检查了 ${themes.length} 套主题共 ${totalPairsChecked} 个色对（Ink vs surface/surfaceAlt ≥ 9:1，InkMuted vs surface/surfaceAlt ≥ 4.5:1），0 项违规`);
process.exit(0);
