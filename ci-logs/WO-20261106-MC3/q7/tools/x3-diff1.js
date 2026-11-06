'use strict';
const fs = require('fs'), path = require('path');
const { execFileSync } = require('child_process');
const WT = 'D:/_Progs/02Business/wo-mc3-20261106-detach';
const SKIP = new Set(require(WT + '/09_工程脚本/gate-skip.js').GATE_SKIP_DIRS);
const EXT = new Set(['.pas', '.dpr', '.dpk', '.dfm', '.fmx', '.md', '.sql']);
const out = [];
function walk(dir) {
  for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
    if (SKIP.has(e.name)) continue;
    const p = path.join(dir, e.name);
    if (e.isDirectory()) walk(p);
    else if (e.isFile() && EXT.has(path.extname(e.name).toLowerCase())) out.push(p);
  }
}
walk(WT);
const rel = p => path.relative(WT, p).split(path.sep).join('/');
const pas = out.filter(p => path.extname(p).toLowerCase() === '.pas').map(rel);
const tracked = execFileSync('git', ['-C', WT, 'ls-files'], { encoding: 'utf8', maxBuffer: 1e8 })
  .split(/\r?\n/).filter(f => /\.pas$/i.test(f));
const norm = s => s.toLowerCase();
const trackedSet = new Set(tracked.map(norm)), scannedSet = new Set(pas.map(norm));
const missing = tracked.filter(f => !scannedSet.has(norm(f)));
const extra = pas.filter(f => !trackedSet.has(norm(f)));
console.log('SKIP_SET=' + [...SKIP].sort().join(','));
console.log('SCANNED_PAS=' + pas.length + ' TRACKED_PAS=' + tracked.length);
console.log('TRACKED_BUT_NOT_SCANNED(' + missing.length + '):'); missing.forEach(f => console.log('  ' + f));
console.log('SCANNED_BUT_UNTRACKED(' + extra.length + '):'); extra.slice(0, 30).forEach(f => console.log('  ' + f));
console.log('SCANNED_TOTAL_FILES=' + out.length);
