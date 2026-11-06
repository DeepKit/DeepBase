'use strict';
// 判定「+22 模式」是否来自同一未改动单元被多个工程重复编译（计数放大），而非该单元自身新增 Hint。
const fs = require('fs');
const path = require('path');
const EV = 'D:/BCW/runs/deepbase/WO-20261106-MC3/evidence3';
const CODES = ['H2077', 'H2164', 'H2219', 'W1000'];
function norm(f) {
  let s = String(f).replace(/\\/g, '/').trim();
  const m = /wo-mc3-q7-(?:ced004b|b832fe57)\/(.+)$/i.exec(s);
  if (m) s = m[1];
  return s;
}
function load(dir) {
  const rows = [];
  for (const f of fs.readdirSync(path.join(EV, dir)).filter(x => x.endsWith('.raw.txt')).sort()) {
    const t = fs.readFileSync(path.join(EV, dir, f), 'utf8');
    for (const line of t.split(/\r?\n/)) {
      const m = /^(.+?)\((\d+)\)\s+(?:Hint|Warning):\s+([HW]\d{3,5})\b/.exec(line);
      if (m && CODES.includes(m[3])) rows.push({ file: norm(m[1]), code: m[3], eng: f });
    }
  }
  return rows;
}
const A = load('raw-ced004b'), B = load('raw-b832fe57');
function stat(rows) {
  const m = new Map();
  for (const r of rows) {
    const k = r.code + '|' + r.file;
    if (!m.has(k)) m.set(k, { n: 0, eng: new Set() });
    const v = m.get(k); v.n++; v.eng.add(r.eng);
  }
  return m;
}
const sa = stat(A), sb = stat(B);
const targets = [
  'Core/DeepBase.Logging.pas', 'Core/DeepBase.Diff.pas', 'Core/DeepBase.FeatureFlags.pas',
  'Core/DeepBase.Collections.pas', 'Core/DeepBase.Cache.pas', 'Core/DeepBase.Manager.pas',
  'Core/DeepBase.AutoFix.CrashDumper.pas', 'Core/DeepBase.AutoFix.ErrorRecorder.pas',
];
console.log('=== 重复编译次数取证（同一 code|file 出现在多少个不同工程 raw 中） ===');
for (const f of targets) {
  for (const c of CODES) {
    const k = c + '|' + f;
    const a = sa.get(k), b = sb.get(k);
    if (!a && !b) continue;
    console.log(`  ${c} ${f}: A 行=${a ? a.n : 0} 工程数=${a ? a.eng.size : 0} | B 行=${b ? b.n : 0} 工程数=${b ? b.eng.size : 0} | Δ行=${(b ? b.n : 0) - (a ? a.n : 0)} Δ工程=${(b ? b.eng.size : 0) - (a ? a.eng.size : 0)}`);
  }
}
console.log('--- 全量：每个 code|file 的 Δ工程数 分布（仅列 Δ行>0） ---');
const all = new Set([...sa.keys(), ...sb.keys()]);
const dist = new Map();
for (const k of all) {
  const a = sa.get(k) || { n: 0, eng: new Set() }, b = sb.get(k) || { n: 0, eng: new Set() };
  const d = b.n - a.n, de = b.eng.size - a.eng.size;
  if (d <= 0) continue;
  const key = 'Δ行=' + d + ' Δ工程=' + de;
  dist.set(key, (dist.get(key) || 0) + 1);
}
for (const [k, v] of [...dist.entries()].sort((x, y) => y[1] - x[1]).slice(0, 20)) console.log('  ' + k + ' → ' + v + ' 个 code|file');
console.log('--- 22 的倍数检验（Δ行>0 条目） ---');
let mult = 0, total = 0;
for (const k of all) {
  const a = sa.get(k) || { n: 0 }, b = sb.get(k) || { n: 0 };
  const d = b.n - a.n;
  if (d <= 0) continue;
  total++;
  if (d % 22 === 0) mult++;
}
console.log(`  Δ行>0 条目=${total}，其中 Δ行 是 22 的倍数=${mult} (${(100 * mult / total).toFixed(1)}%)`);
