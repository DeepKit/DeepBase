'use strict';
// Q7 决定性判据机器复算：只读 evidence3/ 下两份 stdout / exit / 复算清单，输出结构化判定。
const fs = require('fs');
const path = require('path');
const EV = 'D:/BCW/runs/deepbase/WO-20261106-MC3/evidence3';

function read(f) { try { return fs.readFileSync(path.join(EV, f), 'utf8'); } catch (e) { return null; } }
function codes(text) {
  const m = /按码=([^\r\n]+)/.exec(text || '');
  if (!m) return null;
  const o = {};
  for (const kv of m[1].split(',')) { const [k, v] = kv.split('='); if (k && v) o[k.trim()] = Number(v); }
  return o;
}
function linesWith(text, re) { return (text || '').split(/\r?\n/).filter(l => re.test(l)); }

const A = read('Q7-A-ced004b.stdout.txt'), B = read('Q7-B-b832fe57.stdout.txt');
const exA = (read('Q7-A-ced004b.exit.txt') || '').trim(), exB = (read('Q7-B-b832fe57.exit.txt') || '').trim();
const cA = codes(A), cB = codes(B);
const statA = linesWith(A, /编译门禁统计：判定面=/), statB = linesWith(B, /编译门禁统计：判定面=/);
const failA = linesWith(A, /BUILD_EXIT=[^0]/), failB = linesWith(B, /BUILD_EXIT=[^0]/);
const f2039A = (A || '').match(/F2039/g) || [], f2039B = (B || '').match(/F2039/g) || [];
const baseNoise = JSON.parse(fs.readFileSync('D:/_Progs/02Business/DeepBase/09_工程脚本/build-gate/noise-baseline.json', 'utf8')).noise;

console.log('=== Q7 决定性判据机器复算 ===');
console.log('A(ced004b) EXIT=' + exA + ' 判定面行=' + (statA[0] || 'N/A'));
console.log('B(b832fe57) EXIT=' + exB + ' 判定面行=' + (statB[0] || 'N/A'));
console.log('A 按码=' + JSON.stringify(cA));
console.log('B 按码=' + JSON.stringify(cB));
console.log('A BUILD_EXIT!=0 行=' + failA.length + ' F2039=' + f2039A.length);
console.log('B BUILD_EXIT!=0 行=' + failB.length + ' F2039=' + f2039B.length);
console.log('基线 noise(431版)=' + JSON.stringify(baseNoise));
if (cA && cB) {
  console.log('--- 四码增量（B - A）与（B - 基线） ---');
  for (const k of ['H2077', 'H2164', 'H2219', 'W1000']) {
    console.log(`  ${k}: A=${cA[k] || 0} B=${cB[k] || 0} Δ(B-A)=${(cB[k] || 0) - (cA[k] || 0)} 基线=${baseNoise[k]} Δ(B-基线)=${(cB[k] || 0) - baseNoise[k]}`);
  }
  console.log('--- A 是否复现 §11.2 期待的 431/51/155/11 ---');
  const expect = { H2077: 431, H2164: 51, H2219: 155, W1000: 11 };
  for (const [k, v] of Object.entries(expect)) console.log(`  ${k}: A=${cA[k] || 0} 期待=${v} ${cA[k] === v ? 'MATCH' : 'MISMATCH'}`);
  console.log('--- B 是否复现 §11.2 期待的 721/411/199/35 ---');
  const expectB = { H2077: 721, H2164: 411, H2219: 199, W1000: 35 };
  for (const [k, v] of Object.entries(expectB)) console.log(`  ${k}: B=${cB[k] || 0} 期待=${v} ${cB[k] === v ? 'MATCH' : 'MISMATCH'}`);
}
// §11.2 判据是【每工程 BUILD_EXIT=0 ∧ F2039=0】，不是门禁总 EXIT。
// 门禁总 EXIT=1 是噪声相对各自 baseline 增长的红（两树各自 baseline 不同，见 X2），不得据此判编译失败。
const ok = failA.length === 0 && failB.length === 0 && f2039A.length === 0 && f2039B.length === 0;
console.log('门禁总 EXIT(噪声红，非编译失败): A=' + exA + ' B=' + exB);
console.log('Q7_BINARY_GATE(每工程 BUILD_EXIT=0 ∧ F2039=0 两跑)=' + (ok ? 'SATISFIED' : 'NOT_SATISFIED'));
console.log('注：逐条 文件:行号 明细由 raw-hook 旁路观测器补齐，见 evidence3/raw-*；门禁自身 stdout 不含逐条行。');
