// 「取了不用」尺子 v6 —— 主控最终口径
// v6 = v5（40行窗口改体内、方法头限定第0列、Assert.Ignore 剔出真断言）+ 累积器假阳性修正
// 累积器假阳性：`Summary := Summary.Substring(...)` 的 Summary 在赋值前（if Summary.EndsWith）已读，
//   属累积/收尾写法，「只在赋值后判读」会误判未读 ⇒ 追加：begin 之后、赋值之前若已出现该名，排除。
const fs = require('fs'), path = require('path');
const root = 'D:/_Progs/02Business/DeepBase/Tests';
const files = [];
(function walk(d) { for (const e of fs.readdirSync(d, { withFileTypes: true })) { const p = path.join(d, e.name); e.isDirectory() ? walk(p) : /\.pas$/i.test(e.name) && files.push(p); } })(root);
const strip = s => s.replace(/\{\$[^}\n]*\}/g, m => m.replace(/[^\n]/g, ' '))
  .replace(/'(?:''|[^'\n])*'/g, m => m.replace(/[^\n]/g, '#'));
function bodyEnd(lines, h) {
  let i = h, depth = 0, st = false;
  while (i < lines.length) {
    const t = lines[i], o = (t.match(/\b(begin|case|try)\b/gi) || []).length, c = (t.match(/\bend\b/gi) || []).length;
    if (!st) { if (o > 0) { st = true; depth = o; } }
    else { depth += o - c; if (depth <= 0) return i; }
    if (st && /^(procedure|function)\b/i.test(t)) return i - 1;
    i++;
  }
  return lines.length - 1;
}
const rows = []; let A = 0, B = 0; const fh = new Set();
for (const f of files) {
  const rel = path.relative(root, f).replace(/\\/g, '/');
  const lines = strip(fs.readFileSync(f, 'utf8').replace(/\r\n/g, '\n')).split('\n');
  const tests = new Set();
  for (let i = 0; i < lines.length; i++) {
    if (!/^\s*\[Test\]\s*$/.test(lines[i])) continue;
    let j = i + 1; while (j < lines.length && !/^\s*(procedure|function)\s/i.test(lines[j]) && !/^\s*\[/.test(lines[j])) j++;
    const m = lines[j] && lines[j].match(/^\s*(?:procedure|function)\s+(?:\w+\.)?(\w+)/i);
    if (m) tests.add(m[1]);
  }
  if (!tests.size) continue;
  for (let i = 0; i < lines.length; i++) {
    const m = lines[i].match(/^(?:procedure|function)\s+\w+\.(\w+)\s*[;:(]/i);
    if (!m || !tests.has(m[1])) continue;
    const s0 = i, e = bodyEnd(lines, i); i = e;
    const body = lines.slice(s0, e + 1).join('\n');
    const vmA = body.match(/\bvar\b([\s\S]*?)\bbegin\b/i); if (!vmA) continue;
    const locals = [...new Set((vmA[1].match(/\b([A-Za-z_]\w*)\s*(?::|,)/g) || []).map(s => s.replace(/\s*[:,]\s*$/, '')))];
    if (!locals.length) continue;
    const beginIdx = s0 + body.slice(0, body.indexOf('begin') + 5).split('\n').length - 1;
    const realAssert = /Assert\.(?!Ignore\b)\w+/.test(body);
    for (let k = beginIdx + 1; k <= e; k++) {
      const a = lines[k].match(/^\s+(\w+)\s*:=\s*[A-Za-z_]\w*(?:\.\w+)*\s*\(/);
      if (!a || !locals.includes(a[1])) continue;
      const v = a[1];
      if (new RegExp('\\b' + v + '\\b').test(lines.slice(k + 1, e + 1).join('\n'))) continue;   // 赋值后被读
      if (new RegExp('\\b' + v + '\\b').test(lines.slice(beginIdx + 1, k).join('\n'))) continue; // 赋值前已读（累加器）
      realAssert ? B++ : A++; fh.add(rel);
      rows.push(`${rel}:${k + 1}  ${m[1]}  <- ${v}  ${realAssert ? 'B' : 'A'}`);
    }
  }
}
console.log(`命中文件 ${fh.size}；总站 ${rows.length}；A(体质零真断言) ${A}；B(块内有真断言) ${B}`);
console.log(rows.join('\n'));
