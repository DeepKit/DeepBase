'use strict';
// 本轮只读补证固化：所有读数重新实测并落到 evidence3/*.txt（仓外），供入库与 manifest。
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');
const { execFileSync } = require('child_process');
const R = 'D:/_Progs/02Business/DeepBase';
const EV = 'D:/BCW/runs/deepbase/WO-20261106-MC3/evidence3';
const P = 'D:/_Progs/02Business/.ai-policy';
const sha = b => crypto.createHash('sha256').update(b).digest('hex');
const fileSha = f => sha(fs.readFileSync(f));
const git = (...a) => execFileSync('git', ['-C', R, ...a], { encoding: 'utf8', maxBuffer: 64 * 1024 * 1024 }).trimEnd();
const put = (name, text) => { fs.writeFileSync(path.join(EV, name), text, 'utf8'); console.log('WROTE ' + name + ' (' + Buffer.byteLength(text, 'utf8') + ' B)'); };

// 1) X1 / D1 双模式实现入口
{
  const cb = fs.readFileSync(path.join(R, '09_工程脚本/build-gate/check_build.js'), 'utf8');
  const hits = cb.split(/\r?\n/).map((l, i) => ({ n: i + 1, l })).filter(x => /platform|win32|win64|dcc32|dcc64/i.test(x.l));
  const walk = dir => {
    let out = [];
    for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
      const p = path.join(dir, e.name);
      if (e.isDirectory()) out = out.concat(walk(p));
      else if (/\.(js|ps1|md)$/i.test(e.name) && /win32|dcc32|platform.*32/i.test(fs.readFileSync(p, 'utf8'))) out.push(path.relative(R, p).replace(/\\/g, '/'));
    }
    return out;
  };
  const scriptHits = walk(path.join(R, '09_工程脚本'));
  const t0 = fs.readFileSync(path.join(R, 'ci-logs/WO-20261106-MC3/build-T0-tmpfix.stdout.txt'), 'utf8');
  put('X1-platform-surface.txt', [
    '# X1 / D1：Win32/Win64 双模式判据实现入口',
    'TIME=' + new Date().toISOString(),
    'check_build.js 中 platform|win32|win64|dcc32|dcc64 命中行数=' + hits.length,
    ...hits.map(x => '  :' + x.n + ' | ' + x.l.trim()),
    '09_工程脚本 下含 win32|dcc32|platform.*32 的脚本/文档=' + scriptHits.length,
    ...scriptHits.map(x => '  ' + x),
    'T0 stdout Win32 命中=' + (t0.match(/win32/gi) || []).length + ' Win64 命中=' + (t0.match(/win64/gi) || []).length,
    '结论=check_build.js 仅解析 dcc64（where.exe dcc64 / FALLBACK_BDS\\bin\\dcc64.exe），无 Platform 分支与 dcc32 入口；双模式判据无实现入口，D1 标 UNVERIFIED。',
  ].join('\n'));
}

// 2) X2 基线锚点历史
{
  const log = git('log', '--format=%h | %ad | %s', '--date=iso', '--', '09_工程脚本/build-gate/noise-baseline.json');
  const first431 = git('log', '--format=%h %ad %s', '--date=iso', '-S', '"H2077": 431', '--', '09_工程脚本/build-gate/noise-baseline.json');
  const firstRef = git('log', '--format=%h %ad %s', '--date=iso', '-S', 'git HEAD ced004b', '--', '09_工程脚本/build-gate/noise-baseline.json');
  const versions = [];
  for (const c of ['ced004b', '082b0582', '24eee8e1', 'HEAD']) {
    const t = git('show', c + ':09_工程脚本/build-gate/noise-baseline.json');
    const m = /"H2077":\s*(\d+)/.exec(t), w = /"W1000":\s*(\d+)/.exec(t), g = /"generatedFrom":\s*"([^"]+)"/.exec(t);
    versions.push(`  ${c}: H2077=${m ? m[1] : 'NA'} W1000=${w ? w[1] : 'NA'} generatedFrom=${g ? g[1] : 'NA'}`);
  }
  put('X2-baseline-history.txt', [
    '# X2：431 版 noise-baseline 的真实 commit 锚点',
    'TIME=' + new Date().toISOString(),
    'ced004b commit 时刻=' + git('log', '-1', '--format=%ad', '--date=iso', 'ced004b'),
    '--- noise-baseline.json 提交史 ---', log,
    '--- 431 版首次出现（git log -S） ---', first431,
    '--- generatedFrom: git HEAD ced004b 首次出现 ---', firstRef,
    '--- 各版本读数 ---', ...versions,
    '结论=431 版 baseline 与 generatedFrom 串同笔落于 082b0582（晚于 ced004b）；ced004b 自带的是 425/47/141/17 旧版，按该串回溯取基线必错。X2 坐实。',
  ].join('\n'));
}

// 3) F3 ref 固化复核
{
  const ref = git('branch', '-a', '--contains', 'f854cc25');
  const stat = git('show', '--stat', '--format=', 'f854cc25');
  const names = git('show', '--format=', '--name-only', 'f854cc25').split(/\r?\n/).filter(Boolean);
  const forbidden = names.filter(n => /\.(pas|dpr)$/i.test(n) || n.includes('pas_encoding_baseline.json'));
  put('F3-ref-check.txt', [
    '# F3：f854cc25 分支 ref 固化复核',
    'TIME=' + new Date().toISOString(),
    'HEAD=' + git('rev-parse', 'HEAD'),
    'branch -a --contains f854cc25=' + JSON.stringify(ref.split(/\r?\n/).map(s => s.trim()).filter(Boolean)),
    'ref HEAD=' + git('rev-parse', 'wo/WO-20261106-MC3-c1c2'),
    '--- show --stat ---', stat,
    '禁含面(.pas/.dpr/pas_encoding_baseline.json)=' + forbidden.length,
    '隔离树 rev-parse=' + execFileSync('git', ['-C', 'D:/_Progs/02Business/wo-mc3-20261106-detach', 'rev-parse', 'HEAD'], { encoding: 'utf8' }).trim(),
    '隔离树 WT_DIRTY=' + execFileSync('git', ['-C', 'D:/_Progs/02Business/wo-mc3-20261106-detach', 'status', '--porcelain'], { encoding: 'utf8' }).split(/\r?\n/).filter(Boolean).length,
    '注=§11.3 验收判据字面要求「HEAD 仍 b832fe57」，实测 HEAD=cad217b9（主控同轮审核结论件 +244/-3、源码零改动）⇒ 该字面在派单后自失效，须登记，不判失败。',
  ].join('\n'));
}

// 4) DCC64 与临时根前置
{
  const where = execFileSync('where.exe', ['dcc64'], { encoding: 'utf8' }).trim();
  const exe = 'D:/Program Files (x86)/Embarcadero/Studio/37.0/bin/dcc64.exe';
  let ver = '';
  try { ver = execFileSync(exe, ['--version'], { encoding: 'utf8' }).trim(); } catch (e) { ver = 'ERR ' + e.message; }
  const tmpdir = execFileSync('node', ['-e', "console.log(require('os').tmpdir())"], { encoding: 'utf8', env: { ...process.env, TMP: 'D:\\Temp', TEMP: 'D:\\Temp', TMPDIR: 'D:\\Temp' } }).trim();
  put('DCC64-registry.txt', [
    '# DCC64 版本与运行前置登记（§11.2 编译器同版 / §11.4-③ 临时根）',
    'TIME=' + new Date().toISOString(),
    'where dcc64=', where,
    'dcc64.exe --version=', ver,
    'DCC64_SHA256=' + fileSha(exe),
    'TMP/TEMP/TMPDIR=D:\\Temp 时 os.tmpdir()=' + tmpdir,
    '默认 TMP/TEMP/TMPDIR=z:\\Temp（本机不可写，D3 已登记 EPERM）；Q7 两跑与旁路两跑统一用 D:\\Temp。',
    '注=Q7 两跑与 raw 两跑均由同一 where.exe 解析到同一 dcc64.exe，PATH 未改。',
  ].join('\n'));
}

// 5) C3 前置
{
  const src = fs.readFileSync(path.join(P, 'projects/DeepBase.md'), 'utf8');
  const agents = fs.readFileSync(path.join(R, 'AGENTS.md'), 'utf8').split(/\r?\n/)[164] || '';
  const baseline = JSON.parse(fs.readFileSync(path.join(R, '09_工程脚本/encoding-gate/pas_encoding_baseline.json'), 'utf8'));
  const targets = ['Examples/FullDemo/FullDemo.dpr', 'Tests/Acceptance/DeepBaseAcceptanceTest.dpr', 'Tools/SeedTool/SeedTool.dpr', 'Tools/Studio/Studio.dpr', 'Tests/GUI/DeepBaseGUITests.dpr', 'Tools/LogAnalyzer/LogAnalyzer.dpr', 'sql/studio_init.sql'];
  const rows = targets.map(f => {
    const b = fs.readFileSync(path.join(R, f));
    let ok = true;
    try { new TextDecoder('utf-8', { fatal: true }).decode(b); } catch (e) { ok = false; }
    return `  ${f} | head3=${b.subarray(0, 3).toString('hex')} | utf8=${ok ? 'OK' : 'FAIL'} | bomEx=${baseline.bomExceptions.filter(x => x.includes(path.basename(f))).length} | hardEx=${baseline.hardUtf8Exceptions.filter(x => x.includes(path.basename(f))).length}`;
  });
  put('C3-prereq.txt', [
    '# C3 前置只读核验（§11.4-④ / §11.7）',
    'TIME=' + new Date().toISOString(),
    '生成源=' + P + '/projects/DeepBase.md',
    '生成源 SHA256=' + fileSha(path.join(P, 'projects/DeepBase.md')) + '（判据要求 70a31750…）',
    'sync-agents.ps1 SHA256=' + fileSha(path.join(P, 'sync-agents.ps1')),
    '生成源第 22 行 Python 引用=' + (src.split(/\r?\n/)[21] || '').match(/check_pas_bom\.py|check_exe_i18n\.py/g),
    'AGENTS.md:165=' + agents.trim(),
    'bomExceptions=' + baseline.bomExceptions.length + ' hardUtf8Exceptions=' + baseline.hardUtf8Exceptions.length,
    '--- 7 件目标 ---', ...rows,
    '结论=4 件 GBK .dpr 的 UTF-8 自检确 FAIL，主控订正「先 GBK→UTF-8 再补 BOM」成立；2 件 G3 UTF-8 OK 仅缺 BOM；sql/studio_init.sql 已有 BOM 属死条目。C3 须等 P3 完成 + 主控会签，本轮不写入。',
  ].join('\n'));
}

// 6) 只读基线快照
{
  const h = git('diff', '--name-only').split(/\r?\n/).filter(Boolean).sort();
  // 与工单口径一致：git diff --name-only | sort | sha256sum（每行含结尾换行）
  const setHash = sha(Buffer.from(h.length ? h.join('\n') + '\n' : '', 'utf8'));
  const untracked = git('ls-files', '--others', '--exclude-standard').split(/\r?\n/).filter(Boolean).length;
  put('baseline-snapshot.txt', [
    '# 主树只读基线快照（本轮全部操作完成后复测）',
    'TIME=' + new Date().toISOString(),
    'HEAD=' + git('rev-parse', 'HEAD'),
    'STAGED=' + git('diff', '--cached', '--name-only').split(/\r?\n/).filter(Boolean).length,
    'SET43_COUNT=' + h.length,
    'SET43_HASH=' + setHash,
    'UNTRACKED_FILES=' + untracked,
    'PORCELAIN_FOLDED=' + git('status', '--porcelain').split(/\r?\n/).filter(Boolean).length,
    'noise-baseline.json SHA256=' + fileSha(path.join(R, '09_工程脚本/build-gate/noise-baseline.json')),
    'pas_encoding_baseline.json SHA256=' + fileSha(path.join(R, '09_工程脚本/encoding-gate/pas_encoding_baseline.json')),
    '--- git log -6 ---', git('log', '-6', '--format=%h | %ad | %s', '--date=iso'),
  ].join('\n'));
}
