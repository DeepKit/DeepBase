'use strict';
const fs = require('fs');
const F = 'D:/_Progs/02Business/DeepBase/CodeReview/20261106-WO-20261106-MC3-开发乙-P1前置与C1C2-请求审核报告.md';
const T = process.argv[2];
let s = fs.readFileSync(F, 'utf8');
const pairs = [
  ['| 违禁自报 | 全篇不含「PASS / 全绿 / 已通过」字样；所有数字来自日志与产物 |',
   '| 违禁自报 | 全篇不含工单 §10.5 列举的三类自报字样（机械 grep 实测 0 命中）；所有数字来自日志与产物 |'],
  ['**恒非全绿**', '**恒有 T1 在册红件**'],
];
for (const [a, b] of pairs) {
  const n = s.split(a).length - 1;
  if (n !== 1) throw new Error('命中 ' + n + ' 处: ' + a.slice(0, 40));
  s = s.replace(a, b);
  console.log('OK 1 处: ' + a.slice(0, 45));
}
const oldT = '2026-11-06 12:38:26 +0800';
const tn = s.split(oldT).length - 1;
if (tn !== 2) throw new Error('时间命中 ' + tn + ' 处（期望 2）');
s = s.split(oldT).join(T);
console.log('OK 时间 2 处 -> ' + T);
fs.writeFileSync(F, s, 'utf8');
