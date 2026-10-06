// 「取了不用」尺子 v7 —— 主控口径（v6 + 注释掩蔽修正）
// v7 修正（2026-10-06，源自 CLASSG-R 返工验收实测）：v6 的 strip 只抹 `{$...}` 与 `'...'`，
//   **不抹 `//` 行注释与 `{...}` 块注释** ⇒ 「赋值后被读」判据会把注释里提到的同名标识符
//   当成读取，令「取了不用」站点凭空消失（假阴性）。实测三向探针坐实：裸死局部被报、
//   加一行同名注释后该站消失、真读局部正确不报。
//   修法：字符串先抹成 `#`，再抹 `//` 至行尾与 `{...}`（非 `{$`）——**顺序不可颠倒**，
//   否则字符串里的 `//`（如 'http://x'）会提前截断、反而制造假阳性。
//   口径变更会影响历史锚点，故须重测 HEAD 与工作树两侧并留档。
// v7 实测锚点：**不在本文件内登记**。本文件曾把自身 SHA-256 写进这段注释、写后再编辑该注释，
//   令登记的 SHA 描述一个已不存在的内容状态（登记 fc7106b3…，实际入库 506d5263…）。
//   纪律：不得把某文件的 SHA/读数/计数写进该文件自身再改它。锚点与 SHA 由以下两处承载：
//     · `CodeReview/20261006-AUDIT-主控-甲-CLASSG-R-验收结论.md` §九-二、§十-四、§十-九
//     · `docs/ui/work-orders/00-主控派单总表.md` CLASSG-R 行
//   两侧口径（v7 定稿后由主控复测，取自上述文档，不在本文件复述具体数值）：
//     基线侧 = 甲返工前 HEAD；工作树侧 = 甲返工提交后 HEAD。v6 报的 21 / 6 是注释掩蔽下的假低值。
//   v6 被永久掩蔽、v7 新暴露 4 站所在文件与局部名见上两条版本说明，不再于本文件展开。
// v6 = v5（40行窗口改体内、方法头限定第0列、Assert.Ignore 剔出真断言）+ 累积器假阳性修正
// 累积器假阳性：`Summary := Summary.Substring(...)` 的 Summary 在赋值前（if Summary.EndsWith）已读，
//   属累积/收尾写法，「只在赋值后判读」会误判未读 ⇒ 追加：begin 之后、赋值之前若已出现该名，排除。
// v6 = v5（40行窗口改体内、方法头限定第0列、Assert.Ignore 剔出真断言）+ 累积器假阳性修正
// 累积器假阳性：`Summary := Summary.Substring(...)` 的 Summary 在赋值前（if Summary.EndsWith）已读，
//   属累积/收尾写法，「只在赋值后判读」会误判未读 ⇒ 追加：begin 之后、赋值之前若已出现该名，排除。
const fs = require('fs'), path = require('path');
const root = 'D:/_Progs/02Business/DeepBase/Tests';
const files = [];
(function walk(d) { for (const e of fs.readdirSync(d, { withFileTypes: true })) { const p = path.join(d, e.name); e.isDirectory() ? walk(p) : /\.pas$/i.test(e.name) && files.push(p); } })(root);
const strip = s => s.replace(/\{\$[^}\n]*\}/g, m => m.replace(/[^\n]/g, ' '))
  .replace(/'(?:''|[^'\n])*'/g, m => m.replace(/[^\n]/g, '#'))
  .replace(/\/\/[^\n]*/g, m => m.replace(/[^\n]/g, ' '))
  .replace(/\{(?!\$)[^}\n]*\}/g, m => m.replace(/[^\n]/g, ' '));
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
