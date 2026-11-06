// DeepBase 门禁统一扫描读数（MC3 / C2：红绿共用同一 schema）
// 唯一写入口：编码门与行尾门都只调用本模块的 emitScan()，不得各自拼 GATE_SCAN 字符串。
// 背景：修前两门实测 GATE_SCAN 0/0 —— 违规集合可见但「扫了多少 / 跳过什么 / 基线是哪份」不可见，
// 导致 §3 D6「修前集合 = 修后集合」判据无法复算（E3）。本模块把读数补成结构化单行输出。
'use strict';

const crypto = require('crypto');
const fs = require('fs');
const path = require('path');
const { GATE_SKIP_DIRS } = require('./gate-skip');

function sha256(buf) {
  return crypto.createHash('sha256').update(buf).digest('hex');
}

// skipSetHash 输入 = GATE_SKIP_DIRS + 各门 extra，按字典序 JSON 序列化后取 UTF-8 字节 SHA-256。
// 口径唯一：extra 必须由调用点显式传入，禁止在公共集合里就地 add（gate-skip.js 已用 Object.freeze）。
function skipSetHash(extra) {
  const dirs = [...GATE_SKIP_DIRS, ...(extra || [])].slice().sort();
  return sha256(Buffer.from(JSON.stringify(dirs), 'utf8'));
}

// baselineHash = 基线文件 UTF-8 字节 SHA-256；读不到（如 --emit-baseline 修复路径）如实置 null，不伪造。
function baselineHash(file) {
  if (!file) return null;
  try { return sha256(fs.readFileSync(file)); }
  catch (e) { return null; }
}

function makeScanId(gate, exit, root, hash) {
  return sha256(Buffer.from(
    JSON.stringify([gate, exit, root, hash, process.pid, new Date().toISOString()]), 'utf8'
  )).slice(0, 16);
}

/**
 * 输出唯一一行 `GATE_SCAN {...}`，红（1/2/3）绿（0）同 schema。
 * scan = {
 *   gate, exit, root, baselinePath, extra[], skipDirs[], skippedFileCount,
 *   scannedPaths[], violations[]
 * }
 * 0 计数 fail-closed 分支也必须调用：scannedFileCount=0 是可见事实，不是「没扫过还报绿」。
 */
function emitScan(scan) {
  const paths = (scan.scannedPaths || []).slice().sort();
  const scannedByExt = {};
  for (const p of paths) {
    const ext = path.extname(p).toLowerCase() || '(none)';
    scannedByExt[ext] = (scannedByExt[ext] || 0) + 1;
  }
  const hash = skipSetHash(scan.extra || []);
  const payload = {
    gate: scan.gate,
    exit: Number(scan.exit),
    root: String(scan.root),
    skipSetHash: hash,
    skipDirs: [...(scan.skipDirs || [])].sort(),
    skippedFileCount: Number(scan.skippedFileCount || 0),
    scannedFileCount: paths.length,
    scannedPasCount: scannedByExt['.pas'] || 0,
    scannedByExt,
    scannedPathsHash: sha256(Buffer.from(paths.join('\n'), 'utf8')),
    baselineHash: baselineHash(scan.baselinePath),
    violationCount: (scan.violations || []).length,
    violations: scan.violations || [],
    scanId: makeScanId(scan.gate, Number(scan.exit), scan.root, hash),
  };
  console.log('GATE_SCAN ' + JSON.stringify(payload));
  return payload;
}

module.exports = { emitScan, skipSetHash, baselineHash };
