'use strict';
// Q7 旁路观测器：不修改 check_build.js / contracts / 源码 / 基线中的任何字节。
// 仅在本进程内包裹 child_process.spawnSync，把每次 dcc64 调用的原始 stdout+stderr 原样落盘，
// 以补齐 §11.2 要求的「逐条 文件:行号」——门禁自身 parseNoise() 聚合后丢弃了原始行。
const cp = require('child_process');
const fs = require('fs');
const path = require('path');

const OUT = process.env.MC3_RAW_DIR;
if (!OUT) throw new Error('MC3_RAW_DIR 未设置');
fs.mkdirSync(OUT, { recursive: true });

const orig = cp.spawnSync;
let seq = 0;
const index = [];

cp.spawnSync = function wrappedSpawnSync(cmd, args, opts) {
  const r = orig.call(this, cmd, args, opts);
  try {
    const name = String(cmd || '').replace(/\\/g, '/').toLowerCase();
    if (!name.endsWith('/dcc64.exe') && name !== 'dcc64.exe') return r;
    seq += 1;
    const list = Array.isArray(args) ? args : [];
    const proj = list.filter(a => /\.(dpr|dpk)$/i.test(String(a))).pop() || 'unknown';
    const base = path.basename(String(proj)).replace(/\.[^.]+$/, '');
    const tag = String(seq).padStart(2, '0');
    const file = `${tag}-${base}.raw.txt`;
    const text = (r && r.stdout ? r.stdout : '') + (r && r.stderr ? r.stderr : '');
    fs.writeFileSync(path.join(OUT, file), text, 'utf8');
    index.push({
      seq,
      file,
      project: String(proj).replace(/\\/g, '/'),
      exit: r && r.status === null ? 'null' : (r ? r.status : 'no-result'),
      bytes: Buffer.byteLength(text, 'utf8'),
      lines: text.split(/\r?\n/).length - 1,
    });
    fs.writeFileSync(path.join(OUT, '_index.json'), JSON.stringify(index, null, 2), 'utf8');
  } catch (e) {
    // 观测器失败不得改变被观测门禁的行为；仅留痕。
    try { fs.appendFileSync(path.join(OUT, '_hook-error.txt'), String(e) + '\n', 'utf8'); } catch (_) {}
  }
  return r;
};
