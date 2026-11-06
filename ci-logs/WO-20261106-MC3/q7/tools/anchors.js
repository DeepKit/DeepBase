'use strict';
const { execFileSync } = require('child_process');
const R = 'D:/_Progs/02Business/DeepBase';
function show(rel) {
  return execFileSync('git', ['-C', R, 'show', 'HEAD:' + rel], { encoding: 'utf8', maxBuffer: 32 * 1024 * 1024 });
}
function lines(rel, specs) {
  const a = show(rel).split(/\r?\n/);
  for (const [from, to] of specs) {
    for (let n = from; n <= to; n++) console.log(`  ${rel}:${n} | ${a[n - 1] === undefined ? '<EOF>' : a[n - 1].trim()}`);
  }
}
function count(rel, re) {
  const a = show(rel).split(/\r?\n/);
  return a.filter((_, i) => re.test(a[i])).length;
}
function countRange(rel, from, to, re) {
  const a = show(rel).split(/\r?\n/);
  let n = 0;
  for (let i = from - 1; i < Math.min(to, a.length); i++) if (re.test(a[i])) n++;
  return n;
}
console.log('=== 10 条整改锚点现状 @ HEAD ' + execFileSync('git', ['-C', R, 'rev-parse', 'HEAD'], { encoding: 'utf8' }).trim() + ' ===');
lines('Governance/DeepBase.Governance.Lifecycle.pas', [[143, 146], [202, 206]]);
lines('Governance/DeepBase.Governance.ObserveGateResolver.pas', [[80, 82], [95, 98]]);
lines('Governance/DeepBase.Governance.Runtime.pas', [[98, 100]]);
lines('Governance/DeepBase.Governance.GateResolver.pas', [[96, 99]]);
const unlock = show('Features/DeepBase.Unlock.pas').split(/\r?\n/);
console.log('  A3 UNLOCK_SECRET 命中行: ' + unlock.map((l, i) => (/UNLOCK_SECRET|ComputeLegacyCheckChar|GenerateCode/.test(l) ? i + 1 : null)).filter(Boolean).slice(0, 12).join(','));
lines('Governance/DeepBase.Governance.ProjectionResolver.pas', [[88, 94], [99, 102]]);
lines('Core/DeepBase.Authorization.pas', [[1629, 1631], [1647, 1649], [1746, 1748]]);
console.log('  B2 Serialization 裸 [0] 计数=' + count('Core/DeepBase.Serialization.pas', /\[0\]/));
lines('Features/DeepBase.AntiTamper.pas', [[148, 152], [158, 168]]);
console.log('  B4 WorkerQueue except(1852..2100)=' + countRange('Core/DeepBase.WorkerQueue.pas', 1852, 2100, /except/));
console.log('  B5 HB.Core except(1432..1500)=' + countRange('Core/DeepBase.HB.Core.pas', 1432, 1500, /except/));
console.log('  C1 主树 gate-skip.js SKIP 项数=' + (show('09_工程脚本/gate-skip.js').match(/GATE_SKIP_DIRS = Object\.freeze\(\[([\s\S]*?)\]\)/) || [, ''])[1].split(',').map(x => x.trim()).filter(Boolean).length);
console.log('  C1 主树 ci-logs/scratch grep -c=' + count('09_工程脚本/gate-skip.js', /ci-logs|scratch/));
console.log('  C3 AGENTS.md:165 Python 引用=' + (show('AGENTS.md').split(/\r?\n/)[164] || '').match(/check_pas_bom\.py|check_exe_i18n\.py/g));
