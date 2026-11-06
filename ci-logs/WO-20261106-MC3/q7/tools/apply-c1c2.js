// MC3 / C1+C2 受控补丁：只改隔离 --detach 工作树，逐处打印 before→after，不静默修复。
'use strict';
const fs = require('fs');
const path = require('path');

const WT = 'D:/_Progs/02Business/wo-mc3-20261106-detach';
const DRAFT = 'D:/BCW/runs/deepbase/WO-20261106-MC3/draft';
const EV = 'D:/BCW/runs/deepbase/WO-20261106-MC3/evidence2';
const out = [];
const say = (s) => { out.push(s); console.log(s); };

function patch(rel, pairs) {
  const p = path.join(WT, rel);
  let s = fs.readFileSync(p, 'utf8');
  say('--- PATCH ' + rel + ' ---');
  for (const [oldStr, newStr, label] of pairs) {
    const n = s.split(oldStr).length - 1;
    if (n !== 1) throw new Error(`${rel} / ${label}: 期望 1 处命中，实测 ${n} 处，已中止（不静默改写）`);
    s = s.replace(oldStr, newStr);
    say(`  [${label}] 1 处命中并替换`);
  }
  fs.writeFileSync(p, s, 'utf8');
  say('  WROTE ' + rel + ' (' + Buffer.byteLength(s, 'utf8') + ' bytes)');
}

// ── C1：GATE_SKIP_DIRS 12 → 14，两门调用点仍 gateSkipSet() 零 extra ──
patch('09_工程脚本/gate-skip.js', [[
  "  'node_modules', '.tmp', '.superpowers', '.workbuddy', 'TestResults',\n]);",
  "  'node_modules', '.tmp', '.superpowers', '.workbuddy', 'TestResults',\n  'ci-logs', 'scratch',\n]);",
  'C1 补 ci-logs / scratch',
]]);

// ── 统一接线片段：GATE_CTX 在 require 段后即存在，早期 EXIT=3 也能输出 0 计数读数 ──
function header(gate) {
  return `const { emitScan } = require('../gate-scan');\n` +
    `// MC3 / C2：唯一读数上下文。放在 require 段之后，使参数解析/读目录/基线等早期 fail-closed\n` +
    `// 退出点也能产出 GATE_SCAN（0 计数是可见事实，不是「没扫过还报绿」）。\n` +
    `const GATE_CTX = {\n` +
    `  gate: '${gate}', root: '', baselinePath: '', extra: [],\n` +
    `  skipDirs: new Set(), skippedFileCount: 0, scannedPaths: [], violations: [],\n` +
    `};\n` +
    `function emitAndExit(code) {\n` +
    `  emitScan({\n` +
    `    gate: GATE_CTX.gate, exit: code, root: GATE_CTX.root,\n` +
    `    baselinePath: GATE_CTX.baselinePath, extra: GATE_CTX.extra,\n` +
    `    skipDirs: GATE_CTX.skipDirs, skippedFileCount: GATE_CTX.skippedFileCount,\n` +
    `    scannedPaths: GATE_CTX.scannedPaths, violations: GATE_CTX.violations,\n` +
    `  });\n` +
    `  process.exit(code);\n` +
    `}\n`;
}

// ── C2：编码门 ──
patch('09_工程脚本/encoding-gate/check_pas_encoding.js', [
  [
    "const { buildReverseTable } = require('../gb18030-reverse-table');\n",
    "const { buildReverseTable } = require('../gb18030-reverse-table');\n" + header('encoding'),
    'C2 引入 emitScan + GATE_CTX + emitAndExit',
  ],
  [
    "  var ROOT = opts.root;\n  var BASELINE_P = opts.baseline;\n}",
    "  var ROOT = opts.root;\n  var BASELINE_P = opts.baseline;\n  GATE_CTX.root = ROOT;\n  GATE_CTX.baselinePath = BASELINE_P;\n}",
    'C2 填 root / baselinePath',
  ],
  [
    "const skippedDirs = new Set();",
    "const skippedDirs = GATE_CTX.skipDirs;\nfunction countSkippedFiles(dir) {\n  let n = 0;\n  let ents;\n  try { ents = fs.readdirSync(dir, { withFileTypes: true }); } catch (e) { return 0; }\n  for (const e of ents) {\n    const p = path.join(dir, e.name);\n    if (e.isDirectory()) n += countSkippedFiles(p);\n    else if (e.isFile()) n++;\n  }\n  return n;\n}",
    'C2 skippedFileCount 计数器',
  ],
  [
    "    if (SKIP.has(e.name)) { skippedDirs.add(e.name); continue; }",
    "    if (SKIP.has(e.name)) { skippedDirs.add(e.name); GATE_CTX.skippedFileCount += countSkippedFiles(path.join(dir, e.name)); continue; }",
    'C2 walk 累加跳过文件数',
  ],
  [
    "const violations = [];\nconst files = walk(ROOT, []);",
    "const violations = GATE_CTX.violations;\nconst files = walk(ROOT, []);\nGATE_CTX.scannedPaths = files;",
    'C2 绑定 violations 与 scannedPaths',
  ],
  [
    "console.log(`编码门禁通过：",
    "emitAndExit(0);\nconsole.log(`编码门禁通过：",
    'C2 成功分支先 emit 再输出（占位，稍后移到末尾）',
  ],
]);

// ── C2：行尾门 ──
patch('09_工程脚本/eol-gate/check_eol.js', [
  [
    "const { guardedEmitBaseline } = require('../gate-emit-guard');\n",
    "const { guardedEmitBaseline } = require('../gate-emit-guard');\n" + header('eol'),
    'C2 引入 emitScan + GATE_CTX + emitAndExit',
  ],
  [
    "  var ALLOW_NARROW = opts.flags.has('allow-narrow-root');\n}",
    "  var ALLOW_NARROW = opts.flags.has('allow-narrow-root');\n  GATE_CTX.root = ROOT;\n  GATE_CTX.baselinePath = BASELINE_P;\n}",
    'C2 填 root / baselinePath',
  ],
  [
    "const skippedDirs = new Set();",
    "const skippedDirs = GATE_CTX.skipDirs;\nfunction countSkippedFiles(dir) {\n  let n = 0;\n  let ents;\n  try { ents = fs.readdirSync(dir, { withFileTypes: true }); } catch (e) { return 0; }\n  for (const e of ents) {\n    const p = path.join(dir, e.name);\n    if (e.isDirectory()) n += countSkippedFiles(p);\n    else if (e.isFile()) n++;\n  }\n  return n;\n}",
    'C2 skippedFileCount 计数器',
  ],
  [
    "    if (SKIP.has(e.name)) { skippedDirs.add(e.name); continue; }",
    "    if (SKIP.has(e.name)) { skippedDirs.add(e.name); GATE_CTX.skippedFileCount += countSkippedFiles(path.join(dir, e.name)); continue; }",
    'C2 walk 累加跳过文件数',
  ],
  [
    "const files = walk(ROOT, []);",
    "const files = walk(ROOT, []);\nGATE_CTX.scannedPaths = files;",
    'C2 绑定 scannedPaths',
  ],
  [
    "const violations = [];\nfor (const f of files) {",
    "const violations = GATE_CTX.violations;\nfor (const f of files) {",
    'C2 绑定 violations',
  ],
]);

// ── 统一替换所有 process.exit(...) → emitAndExit(...)，并把成功分支的 emit 移到末尾 ──
function replaceExits(rel) {
  const p = path.join(WT, rel);
  let s = fs.readFileSync(p, 'utf8');
  const before = (s.match(/process\.exit\(/g) || []).length;
  // 定义体内的 process.exit(code) 必须保留，否则无限递归
  const marker = '  process.exit(code);\n}\n';
  if (!s.includes(marker)) throw new Error(rel + ' 找不到 emitAndExit 定义体');
  s = s.replace(marker, '  __KEEP_EXIT__\n}\n');
  s = s.replace(/process\.exit\(/g, 'emitAndExit(');
  s = s.replace('  __KEEP_EXIT__\n}\n', marker);
  // 成功分支：把占位 emitAndExit(0) 从 console.log 之前移到末尾
  if (s.includes('emitAndExit(0);\nconsole.log(')) {
    s = s.replace('emitAndExit(0);\nconsole.log(', 'console.log(');
    s = s.trimEnd() + '\nemitAndExit(0);\n';
  } else {
    s = s.trimEnd() + '\nemitAndExit(0);\n';
  }
  fs.writeFileSync(p, s, 'utf8');
  say(`--- EXITS ${rel}: process.exit 原有 ${before} 处 → 统一 emitAndExit（保留定义体 1 处），成功分支末尾补 emitAndExit(0)`);
}
replaceExits('09_工程脚本/encoding-gate/check_pas_encoding.js');
replaceExits('09_工程脚本/eol-gate/check_eol.js');

// ── 新增共用模块与 manifest ──
fs.copyFileSync(path.join(DRAFT, 'gate-scan.js'), path.join(WT, '09_工程脚本/gate-scan.js'));
say('--- NEW 09_工程脚本/gate-scan.js （唯一 emitScan 实现）---');
const manifest = {
  schemaVersion: 1,
  _comment: 'MC3 / C2：编码门与行尾门共用 GATE_SCAN schema，唯一写入口 09_工程脚本/gate-scan.js；红(1/2/3)绿(0)同构。',
  gates: ['encoding', 'eol'],
  emitter: '09_工程脚本/gate-scan.js',
  skipSource: '09_工程脚本/gate-skip.js',
  baselines: {
    encoding: '09_工程脚本/encoding-gate/pas_encoding_baseline.json',
    eol: '09_工程脚本/eol-gate/eol_baseline.json',
  },
  fields: ['gate', 'exit', 'root', 'skipSetHash', 'skipDirs[]', 'skippedFileCount',
    'scannedFileCount', 'scannedPasCount', 'scannedByExt{}', 'scannedPathsHash',
    'baselineHash', 'violationCount', 'violations[]', 'scanId'],
  gate0: {
    reuseCheck: '既有 09_工程脚本/gate-skip.js:14 只定义「不进入哪些目录」，不记录「扫了什么/跳过多少/基线 hash」',
    noReuseReason: '职责不同：SKIP 集是枚举面开关，manifest 是读数契约声明；合并会让「跳过」与「已扫」互相伪装',
    placement: '09_工程脚本/ 既有门禁脚本目录，与 gate-skip.js / gate-args.js 同层',
  },
};
fs.writeFileSync(path.join(WT, '09_工程脚本/gate-scan-manifest.json'),
  JSON.stringify(manifest, null, 2) + '\n', 'utf8');
say('--- NEW 09_工程脚本/gate-scan-manifest.json （Gate 0 三行已随文件内 gate0 段登记）---');

fs.writeFileSync(path.join(EV, 'c1c2-patch-log.txt'), out.join('\n') + '\n', 'utf8');
say('=== PATCH LOG -> ' + path.join(EV, 'c1c2-patch-log.txt') + ' ===');
