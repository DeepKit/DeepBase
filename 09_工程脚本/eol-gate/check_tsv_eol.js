#!/usr/bin/env node
// R-4.3 字节级 .tsv 行尾门禁（MC3 S26 裁定件 §5 派单 R-4）
// 立法依据：.gitattributes `*.tsv text eol=lf`（2026-11-10 R-4.1 补漏）
//
// 为什么必须「字节级」而不是 git 口径：
//   立法后 CRLF 会在 git add 时被归一成 LF 再入 blob，`git diff` / `git show HEAD:<f>` /
//   `git ls-files --eol` 的 i/ 列都看不到工作树里的 CR —— 这就是「归一隐身」。
//   本门禁一律 fs.readFileSync 读工作树原始字节数 0x0D，不查任何 git 转换结果。
//
// 与既有 check_eol.js 的关系：既有门禁 walk() 只收 .pas/.md，**不扫 .tsv**；
//   本件是独立新增门禁，不改既有门禁、不改其基线、不动 43 件受控面。
//
// 用法: node check_tsv_eol.js [--root <dir>] [--quiet]
// EXIT: 0 全 LF 通过；1 发现 CR（逐件点名）；3 扫描自身失败（fail-closed，绝不放行）
const fs = require('fs');
const path = require('path');

function die3(msg) {
  console.error('TSV_EOL_GATE FAIL_CLOSED: ' + msg);
  process.exit(3);
}

// 严格参数解析：未知参数 / 缺值 / 裸位置参数一律 EXIT=3，不静默回落默认根。
let ROOT = path.resolve(__dirname, '../..');
let QUIET = false;
{
  const argv = process.argv.slice(2);
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a === '--quiet') { QUIET = true; continue; }
    if (a === '--root') {
      if (i + 1 >= argv.length || argv[i + 1].startsWith('--')) die3('--root 缺值或值形似参数');
      ROOT = path.resolve(argv[++i]);
      continue;
    }
    die3('未知参数或裸位置参数: ' + a);
  }
}

// .tmp 必须跳过：R-4 的 core.autocrlf 隔离复现探针会刻意生成 CRLF .tsv 副本，
// 它不是交付面文件，扫进来会把「复现样本」误报成仓内违规。
const SKIP = new Set([
  '.git', 'node_modules', '__pycache__', '.tmp',
  'BuildOutput', 'bin', 'Output', 'DCUOutput', 'dcu',
]);
const skippedDirs = new Set();

function walk(dir, out) {
  let ents;
  // fail-closed：readdir 失败不得静默返回空数组（否则扫到 0 个文件却报「通过」）。
  try {
    ents = fs.readdirSync(dir, { withFileTypes: true });
  } catch (e) {
    console.error('TSV_EOL_GATE 无法读取目录: ' + dir + ' (' + e.message + ')');
    process.exit(3);
  }
  for (const e of ents) {
    if (SKIP.has(e.name)) { skippedDirs.add(e.name); continue; }
    const p = path.join(dir, e.name);
    if (e.isDirectory()) walk(p, out);
    else if (e.isFile() && path.extname(e.name).toLowerCase() === '.tsv') out.push(p);
  }
  return out;
}

const files = walk(ROOT, []);
// 空扫描即失败：仓内必有 .tsv；扫到 0 个说明 root 指错或 SKIP 吃掉了证据树。
if (files.length === 0) {
  console.error('TSV_EOL_GATE 扫描 0 个 .tsv 文件（root=' + ROOT + '），按 fail-closed 拒绝放行。');
  process.exit(3);
}
files.sort();
console.log('SCANNED=' + files.length + ' ROOT=' + ROOT + ' SKIPPED_DIRS=' + skippedDirs.size);

function countCR(buf) {
  let n = 0;
  for (let i = 0; i < buf.length; i++) if (buf[i] === 0x0D) n++;
  return n;
}

const violations = [];
for (const f of files) {
  let buf;
  try {
    buf = fs.readFileSync(f);
  } catch (e) {
    console.error('TSV_EOL_GATE 无法读取文件: ' + f + ' (' + e.message + ')');
    process.exit(3);
  }
  const cr = countCR(buf);
  if (cr > 0) violations.push({ rel: path.relative(ROOT, f).replace(/\\/g, '/'), cr: cr });
}

console.log('CR_VIOLATIONS=' + violations.length);
for (const v of violations) console.log('  CR=' + v.cr + '  ' + v.rel);

if (violations.length) {
  if (!QUIET) {
    console.error('TSV_EOL_GATE 失败：' + violations.length + ' 件 .tsv 工作树字节含 CR（立法要求 LF）。');
    console.error('注：立法后 git 会归一隐藏这些 CR；以上为工作树原始字节读数，不得隐身。');
  }
  process.exit(1);
}
console.log('TSV_EOL_GATE PASS：检查了 ' + files.length + ' 个 .tsv 文件，工作树字节全 LF');
process.exit(0);
