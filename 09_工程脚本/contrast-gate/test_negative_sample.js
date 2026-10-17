// 调色板对比度机械门禁负向样本测试（WO-20261017-HB-乙-A11YGATE）
//
// 目的：在受控隔离环境下构造确定性的合规与违规样本，
// 逐条证明调色板对比度门禁「确实会红、且拒绝假绿」：
//  ① 控制组：全量色对均达标（Ink ≥ 9:1, InkMuted ≥ 4.5:1）→ EXIT=0。
//  ② 负向样本 1（Ink 不足）：Ink 与 surface 对比度低于 9:1 → EXIT=1。
//  ③ 负向样本 2（InkMuted 不足）：InkMuted 与 surfaceAlt 对比度低于 4.5:1 → EXIT=1。
//  ④ 负向样本 3（多重违规）：Ink 与 InkMuted 均不足 → EXIT=1。
//  ⑤ fail-closed 结构缺失：缺少 inkMuted 字段 → EXIT=2。
//  ⑥ fail-closed 语法损坏：JSON 解析失败 → EXIT=2。
//  ⑦ fail-closed 空扫描拦截：无有效主题（0 套主题）→ EXIT=2。
//  ⑧ fail-closed 找不到文件：路径不存在 → EXIT=3。
//  ⑨ fail-closed 非法参数：未知参数 → EXIT=3（gate-args 共享拦截）。
//
// 用法: node test_negative_sample.js   （退出码 0=全部按预期）
'use strict';
const fs = require('fs');
const path = require('path');
const os = require('os');
const { execFileSync } = require('child_process');

const HERE = __dirname;
const CHECK = path.join(HERE, 'check_palette_contrast.js');

let failed = false;

function expect(code, label, run) {
  let got, out = '';
  try {
    got = run();
  } catch (e) {
    got = e.status === undefined ? 'throw:' + e.message : e.status;
    out = (e.stdout || '') + (e.stderr || '');
  }
  const ok = got === code;
  console.log(`${ok ? 'OK ' : 'BAD'} 期望 EXIT=${code} 实得 ${got}  — ${label}`);
  if (!ok) {
    failed = true;
    if (out) console.log('----输出----\n' + out.trim());
  }
}

function runGate(args) {
  try {
    execFileSync(process.execPath, [CHECK, ...args], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] });
    return 0;
  } catch (e) {
    return e.status === undefined ? 99 : e.status;
  }
}

const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'contrast-gate-test-'));

function makeMockPalettes(themeId, surface, surfaceAlt, ink, inkMuted, extra = '') {
  const filePath = path.join(tmpDir, `MockPalettes_${Math.random().toString(36).slice(2)}.pas`);
  const parts = [
    '{',
    `  "id": "${themeId}",`,
    '  "name": "Mock Theme",',
    '  "surface": {',
    `    "surface": "${surface}",`,
    `    "surfaceAlt": "${surfaceAlt}"`,
    '  },',
    '  "ink": {',
    `    "ink": "${ink}"` + (inkMuted ? ',' : ''),
  ];
  if (inkMuted) {
    parts.push(`    "inkMuted": "${inkMuted}"`);
  }
  parts.push('  }');
  if (extra) {
    parts.push(extra);
  }
  parts.push('}');

  const pasLines = parts.map(p => `    '${p}' +`).join('\n');
  const content = `unit DeepBase.HB.Palettes;
interface
implementation
const
  JSON_MOCK_THEME =
${pasLines.slice(0, -2)};
end.
`;
  fs.writeFileSync(filePath, content, 'utf8');
  return filePath;
}

// ── ① 控制组：合规样本（黑字白底，Ink=21:1, InkMuted=7.58:1）────────────────
const pControl = makeMockPalettes('clean-control', '#FFFFFF', '#F8FAFC', '#000000', '#475569');
expect(0, '① 控制组：全量色对达标 → EXIT=0', () => runGate(['--palettes', pControl]));

// ── ② 负向样本 1：Ink 对比度不足（Ink=#666666 on #FFFFFF ≈ 5.74:1 < 9:1）───────
const pBadInk = makeMockPalettes('bad-ink', '#FFFFFF', '#F8FAFC', '#666666', '#475569');
expect(1, '② 负向样本 1：Ink 对比度不足 (< 9:1) → 必红 EXIT=1', () => runGate(['--palettes', pBadInk]));

// ── ③ 负向样本 2：InkMuted 对比度不足（InkMuted=#AAAAAA on #F0F0F0 ≈ 2.05:1 < 4.5:1）
const pBadMuted = makeMockPalettes('bad-muted', '#FFFFFF', '#F0F0F0', '#000000', '#AAAAAA');
expect(1, '③ 负向样本 2：InkMuted 对比度不足 (< 4.5:1) → 必红 EXIT=1', () => runGate(['--palettes', pBadMuted]));

// ── ④ 负向样本 3：四色对全部违规 ──────────────────────────────────────────────
const pBadBoth = makeMockPalettes('bad-both', '#FFFFFF', '#FFFFFF', '#888888', '#888888');
expect(1, '④ 负向样本 3：多项色对全部违规 → 必红 EXIT=1', () => runGate(['--palettes', pBadBoth]));

// ── ⑤ fail-closed：缺少 inkMuted 字段 ─────────────────────────────────────────
const pMissingField = makeMockPalettes('missing-field', '#FFFFFF', '#FFFFFF', '#000000', null);
expect(2, '⑤ fail-closed 结构缺失：缺 inkMuted 字段 → 拒放行 EXIT=2', () => runGate(['--palettes', pMissingField]));

// ── ⑥ fail-closed：JSON 语法损坏 ──────────────────────────────────────────────
const pBadJson = path.join(tmpDir, 'BadJson.pas');
fs.writeFileSync(pBadJson, `unit Mock;
implementation
const
  JSON_BROKEN = '{ "id": "broken", "surface": {';
end.`, 'utf8');
expect(2, '⑥ fail-closed 语法损坏：JSON 解析失败 → 拒放行 EXIT=2', () => runGate(['--palettes', pBadJson]));

// ── ⑦ fail-closed：扫到 0 套主题 ─────────────────────────────────────────────
const pEmpty = path.join(tmpDir, 'Empty.pas');
fs.writeFileSync(pEmpty, `unit MockEmpty;
interface
implementation
end.`, 'utf8');
expect(2, '⑦ fail-closed 空扫描：扫到 0 套主题 → 拒放行 EXIT=2', () => runGate(['--palettes', pEmpty]));

// ── ⑧ fail-closed：指定文件不存在 ─────────────────────────────────────────────
const pNonExist = path.join(tmpDir, 'NonExistentFile.pas');
expect(3, '⑧ fail-closed 文件缺失：目标文件不存在 → 拒放行 EXIT=3', () => runGate(['--palettes', pNonExist]));

// ── ⑨ fail-closed：未知参数 ───────────────────────────────────────────────────
expect(3, '⑨ fail-closed 参数校验：未知参数 --badarg → 拒放行 EXIT=3', () => runGate(['--badarg']));

// ── ⑩ fail-closed：畸形十六进制色值（#GGGGGG）───────────────────────────────
const pMalformedHex = makeMockPalettes('malformed-hex', '#FFFFFF', '#F8FAFC', '#GGGGGG', '#475569');
expect(2, '⑩ fail-closed 畸形色值：非 hex 字符 #GGGGGG → 拒放行 EXIT=2', () => runGate(['--palettes', pMalformedHex]));

// ── ⑪ fail-closed：非法色值长度（#FFF 3位缩写色）─────────────────────────────
const pShortHex = makeMockPalettes('short-hex', '#FFFFFF', '#F8FAFC', '#000000', '#FFF');
expect(2, '⑪ fail-closed 畸形色值：3 位缩写色 #FFF → 拒放行 EXIT=2', () => runGate(['--palettes', pShortHex]));

// ── ⑫ fail-closed：非法色值长度（#FFFFFFFF 8位带alpha）────────────────────────
const pLongHex = makeMockPalettes('long-hex', '#FFFFFF', '#F8FAFC', '#000000', '#FFFFFFFF');
expect(2, '⑫ fail-closed 畸形色值：8 位带 alpha 色值 #FFFFFFFF → 拒放行 EXIT=2', () => runGate(['--palettes', pLongHex]));

// 清理临时文件
try {
  fs.rmSync(tmpDir, { recursive: true, force: true });
} catch (_) {}

if (failed) {
  console.error('\n负向样本测试失败！');
  process.exit(1);
} else {
  console.log('\n全部 12 例样本按预期通过（含控制组、3例核心负向、8例fail-closed防御）。');
  process.exit(0);
}
