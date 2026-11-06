'use strict';
const fs = require('fs');
const F = 'D:/_Progs/02Business/DeepBase/CodeReview/20261106-WO-20261106-MC3-开发乙-P1前置与C1C2-请求审核报告.md';
const T = process.argv[2];
let s = fs.readFileSync(F, 'utf8');
const pairs = [
  ['| 主树 HEAD（收工） | `f23983d5`（详见 §7；报告提交后见 §7 追加行） |',
   '| 主树 HEAD（收工） | `f23983d5` → `aa3bebdd` → 校准修订笔（逐笔见 §7 / `git log` 实测） |'],
  ['| 结束时间 | 2026-11-06 12:36:18 +0800（见 §10，最终以收工复测校准） |',
   '| 结束时间 | ' + T + '（见 §10，收工复测已校准） |'],
  ['| `<报告提交>` | 见 §10 | 本报告入库 | 1 |',
   '| `aa3bebdd` | 12:37:54 +0800 | 本报告入库（初稿） | 1 / +209 |\n| `<校准修订笔>` | 见 §10 | 结束时间 / 提交链 / 收工复测校准 | 1 |'],
  ["**2026-11-06 12:36:18 +0800**（取自主机系统时钟 `date '+%Y-%m-%d %H:%M:%S %z'`；最终以收工复测后的校准值为准）。",
   "**" + T + "**（取自主机系统时钟 `date '+%Y-%m-%d %H:%M:%S %z'`；收工复测已校准，逐笔提交时刻仍只认 §7 `git log` 实测）。"],
];
for (const [a, b] of pairs) {
  const n = s.split(a).length - 1;
  if (n !== 1) throw new Error('命中 ' + n + ' 处，已中止: ' + a.slice(0, 60));
  s = s.replace(a, b);
  console.log('OK 1 处: ' + a.slice(0, 50));
}
fs.writeFileSync(F, s, 'utf8');
console.log('CALIBRATED_TIME=' + T);
