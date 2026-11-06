'use strict';
// Q7 逐条映射：把两跑 raw 明细解析成「文件:行号 + 码」，按码/文件聚合增量，
// 与 git diff ced004b..HEAD 的改动文件面求交，给出覆盖率与不可归因清单。
const fs = require('fs');
const path = require('path');
const { execFileSync } = require('child_process');
const EV = 'D:/BCW/runs/deepbase/WO-20261106-MC3/evidence3';
const R = 'D:/_Progs/02Business/DeepBase';
const CODES = ['H2077', 'H2164', 'H2219', 'W1000'];

function norm(f) {
  let s = String(f).replace(/\\/g, '/').replace(/^\.\//, '').trim();
  // dcc64 输出含全路径（两棵树前缀不同）；必须先剥到仓内相对路径，否则 A/B 同名单元无法对齐。
  const m = /wo-mc3-q7-(?:ced004b|b832fe57)\/(.+)$/i.exec(s);
  if (m) s = m[1];
  s = s.replace(/^[A-Za-z]:\/.*?\/wo-mc3-q7-(?:ced004b|b832fe57)\//i, '');
  return s;
}
function parseDir(dir) {
  const items = [];
  const files = fs.readdirSync(dir).filter(f => f.endsWith('.raw.txt')).sort();
  for (const f of files) {
    const text = fs.readFileSync(path.join(dir, f), 'utf8');
    for (const line of text.split(/\r?\n/)) {
      const m = /^(.+?)\((\d+)\)\s+(?:Hint|Warning):\s+([HW]\d{3,5})\b/.exec(line);
      if (!m) continue;
      items.push({ file: norm(m[1]), line: Number(m[2]), code: m[3], raw: line.trim(), src: f });
    }
  }
  return { files, items };
}
function byCodeFile(items) {
  const map = new Map();
  for (const it of items) {
    if (!CODES.includes(it.code)) continue;
    const k = it.code + '|' + it.file;
    map.set(k, (map.get(k) || 0) + 1);
  }
  return map;
}

const A = parseDir(path.join(EV, 'raw-ced004b'));
const B = parseDir(path.join(EV, 'raw-b832fe57'));
console.log('=== Q7 逐条 文件:行号 映射（旁路观测器原始双流） ===');
console.log('A raw 件数=' + A.files.length + ' 四码逐条行=' + A.items.filter(i => CODES.includes(i.code)).length);
console.log('B raw 件数=' + B.files.length + ' 四码逐条行=' + B.items.filter(i => CODES.includes(i.code)).length);

const ma = byCodeFile(A.items), mb = byCodeFile(B.items);
const keys = [...new Set([...ma.keys(), ...mb.keys()])].sort();
const deltas = [];
for (const k of keys) {
  const a = ma.get(k) || 0, b = mb.get(k) || 0;
  if (b - a !== 0) deltas.push({ code: k.split('|')[0], file: k.split('|')[1], a, b, d: b - a });
}

// diff 改动面（扩展名分列 + 文件集合）
const numstat = execFileSync('git', ['-C', R, 'diff', '--numstat', 'ced004b..HEAD', '--', '*.pas', '*.dpr', '*.dpk'], { encoding: 'utf8', maxBuffer: 32 * 1024 * 1024 });
const extStat = {};
const changed = new Set();
for (const l of numstat.split(/\r?\n/)) {
  const m = /^(\d+|-)\s+(\d+|-)\s+(.+)$/.exec(l);
  if (!m) continue;
  const f = m[3].replace(/\\/g, '/');
  const ext = (path.extname(f) || '(none)').toLowerCase();
  if (!extStat[ext]) extStat[ext] = { files: 0, added: 0, deleted: 0 };
  extStat[ext].files++;
  extStat[ext].added += m[1] === '-' ? 0 : Number(m[1]);
  extStat[ext].deleted += m[2] === '-' ? 0 : Number(m[2]);
  changed.add(f);
}
console.log('--- git diff ced004b..HEAD --numstat 按扩展名 ---');
for (const [e, v] of Object.entries(extStat).sort()) console.log(`  ${e}: files=${v.files} +${v.added}/-${v.deleted}`);
console.log('  改动文件总数=' + changed.size);

console.log('--- 四码按码汇总（逐条解析 vs stdout 按码行） ---');
for (const c of CODES) {
  const a = A.items.filter(i => i.code === c).length, b = B.items.filter(i => i.code === c).length;
  console.log(`  ${c}: A逐条=${a} B逐条=${b} Δ=${b - a}`);
}
console.log('--- 四码增量按文件聚合（仅列 Δ>0 或 Δ<0，按 |Δ| 降序前 40） ---');
const pos = deltas.filter(d => d.d !== 0).sort((x, y) => Math.abs(y.d) - Math.abs(x.d));
// 少数 dcc64 行只给 basename（如 Test.DeepBase.*.pas），用 basename 兜底匹配。
const changedBase = new Set([...changed].map(f => path.basename(f)));
const isHit = f => changed.has(f) || changedBase.has(path.basename(f));
let mapped = 0, unmapped = 0, mappedDelta = 0, unmappedDelta = 0;
for (const d of deltas) {
  const hit = isHit(d.file);
  if (d.d > 0) { if (hit) { mapped++; mappedDelta += d.d; } else { unmapped++; unmappedDelta += d.d; } }
}
for (const d of pos.slice(0, 40)) {
  console.log(`  ${d.code} ${d.d > 0 ? '+' : ''}${d.d} A=${d.a} B=${d.b} diff面=${isHit(d.file) ? 'IN' : 'OUT'} ${d.file}`);
}
console.log(`--- 归因覆盖率（Δ>0 条目，文件级） ---`);
console.log(`  IN_diff=${mapped} 条 / +${mappedDelta} 噪声行；OUT_diff=${unmapped} 条 / +${unmappedDelta} 噪声行`);
console.log(`  覆盖率=${(mappedDelta + unmappedDelta) ? (100 * mappedDelta / (mappedDelta + unmappedDelta)).toFixed(2) : 'N/A'}%`);
console.log('--- OUT_diff 明细（不可归因到 ced004b..HEAD 改动文件的增量） ---');
const outs = deltas.filter(d => d.d > 0 && !isHit(d.file)).sort((x, y) => y.d - x.d);
if (!outs.length) console.log('  (无)');
for (const d of outs.slice(0, 30)) console.log(`  ${d.code} +${d.d} A=${d.a} B=${d.b} ${d.file}`);
console.log('注：dcc64 逐条行含「同一单元被多个工程重复编译」的自然重复，故按码逐条数可能与 stdout 按码行同量级但不等；');
console.log('    行号受插入漂移影响，本表采用【文件级 + 码级】映射，不假设行号严格对齐。');
