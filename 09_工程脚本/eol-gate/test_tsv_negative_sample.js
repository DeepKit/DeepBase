#!/usr/bin/env node
// R-4.3 字节级 .tsv 门禁负向样本测试器（MC3 S26 裁定件 §5 派单 R-4）
// 断言五件事：
//   ① ≥2 例 CRLF .tsv 负样本在立法后仍被门禁抓到（EXIT≠0 + 点名）；
//   ② 全 LF 正对照 EXIT=0（防「永远红」假拦截）；
//   ③ 扫描计数 > 0 且与 .tsv 仓规模同量级（防 walk() 吞异常 / 扫 0 文件假绿 fail-open）；
//   ④ 参数与根目录 fail-closed 五类样本全部 EXIT=3；
//   ⑤ R-5 P-3（OPEN-8）：旧 SKIP 集内放 CRLF .tsv 不得被吞 —— 构建输出目录
//      （bin/、Output/）必须 EXIT=1 并点名；.tmp 探针区仍排除但必须有显式
//      SKIPPED_PROBE 告警（非静默）。
// 用法: node test_tsv_negative_sample.js  （EXIT=0 表示负向测试器自身通过）
const fs = require('fs');
const path = require('path');
const { spawnSync } = require('child_process');

const GATE = path.join(__dirname, 'check_tsv_eol.js');
const REPO = path.resolve(__dirname, '../..');
// 不用 os.tmpdir()：本机 os.tmpdir() = Z:\Temp，mkdtemp 报 EPERM（环境限制）。
// 负样本落在仓内 .tmp 探针区：被 .gitignore:138 .tmp/ 覆盖，不进交付面；
// 门禁 walk() 的 SKIP 显式跳过 .tmp，故默认根扫描不会把这些样本计入仓规模。
const SAMPLE_ROOT = path.join(REPO, '.tmp', 'mc3-s26-r4-probe', 'tsveol-samples');
fs.mkdirSync(SAMPLE_ROOT, { recursive: true });
let failed = false;

function check(ok, label, extra) {
  console.log((ok ? 'PASS  ' : 'FAIL  ') + label + (extra ? '  |  ' + extra : ''));
  if (!ok) failed = true;
}
function run(argv) {
  const r = spawnSync(process.execPath, [GATE, ...argv], { encoding: 'utf8', cwd: REPO });
  return { code: r.status, text: (r.stdout || '') + (r.stderr || '') };
}
function scanned(t) {
  const m = t.match(/SCANNED=(\d+)/);
  return m ? Number(m[1]) : -1;
}
function mk(name) {
  return fs.mkdtempSync(path.join(SAMPLE_ROOT, name + '-'));
}
function put(d, name, s) {
  fs.writeFileSync(path.join(d, name), Buffer.from(s, 'utf8'));
}
const LF_OK = 'col1\tcol2\n1\t2\n3\t4\n';

// ---------------------------------------------------------------- ① 正对照
{
  const d = mk('clean');
  put(d, 'Ok_A.tsv', LF_OK);
  put(d, 'Ok_B.tsv', LF_OK);
  put(d, 'Ok_C.tsv', LF_OK);
  const r = run(['--root', d]);
  check(r.code === 0, '正对照：3 件全 LF 应 EXIT=0', 'EXIT=' + r.code + ' SCANNED=' + scanned(r.text));
  check(scanned(r.text) === 3, '正对照扫描计数 = 3', 'SCANNED=' + scanned(r.text));
  try { fs.rmSync(d, { recursive: true, force: true }); } catch (e) { /* 系统 temp 清理失败不影响判据 */ }
}

// ------------------------------------------------- ② 负样本 ×2 + 单 CR 隐身样本
{
  const cases = [
    ['negA', 'Bad_CRLF.tsv', 'col1\tcol2\r\n1\t2\r\n3\t4\r\n', '全 CRLF'],
    ['negB', 'Bad_Mixed.tsv', 'col1\tcol2\r\n1\t2\n3\t4\r\n', 'CRLF/LF 混用'],
    ['negC', 'Bad_OneCR.tsv', 'col1\tcol2\n1\t2\r3\t4\n', '单个 CR（最易被归一隐身）'],
  ];
  for (const [tag, fname, body, label] of cases) {
    const d = mk(tag);
    put(d, 'Ok.tsv', LF_OK);
    put(d, fname, body);
    const r = run(['--root', d]);
    check(r.code === 1, '负样本[' + label + '] 应 EXIT=1', 'EXIT=' + r.code + ' SCANNED=' + scanned(r.text));
    check(r.text.includes(fname), '负样本[' + label + '] 必须点名 ' + fname);
    check(scanned(r.text) === 2, '负样本[' + label + '] 扫描计数 = 2（非 0 / 非吞异常）',
      'SCANNED=' + scanned(r.text));
    check(/CR=\d+/.test(r.text), '负样本[' + label + '] 给出字节级 CR 计数');
    console.log('      ' + r.text.trim().split('\n').slice(0, 5).join('\n      '));
    try { fs.rmSync(d, { recursive: true, force: true }); } catch (e) { /* ignore */ }
  }
}

// ------------------------------------------------------------ ③ fail-closed 组
{
  const missing = path.join(SAMPLE_ROOT, 'tsveol-missing-' + Date.now());
  let r = run(['--root', missing]);
  check(r.code === 3, 'fail-closed①：--root 指向不存在目录应 EXIT=3', 'EXIT=' + r.code);

  const empty = mk('empty');
  r = run(['--root', empty]);
  check(r.code === 3, 'fail-closed②：存在但 0 个 .tsv 的目录应 EXIT=3（空扫描不是通过）', 'EXIT=' + r.code);
  try { fs.rmSync(empty, { recursive: true, force: true }); } catch (e) { /* ignore */ }

  const argCases = [
    ['未知参数', ['--rot', '.']],
    ['已知参数缺值', ['--root']],
    ['裸位置参数', ['stray']],
    ['值形似参数', ['--root', '--root']],
  ];
  for (const [label, argv] of argCases) {
    const x = run(argv);
    check(x.code === 3, 'fail-closed③ 参数[' + label + '] 应 EXIT=3', 'EXIT=' + x.code);
  }
}

// ------------------------ ⑤ 旧 SKIP 目录内放 CRLF .tsv（R-5 P-3 / OPEN-8 加固）
{
  const cases = [
    ['skipBin', 'bin', 'Bad_In_Bin.tsv', '构建输出 bin/（旧 SKIP 集，现必须扫描）'],
    ['skipOut', 'Output', 'Bad_In_Output.tsv', '构建输出 Output/（旧 SKIP 集，现必须扫描）'],
  ];
  for (const [tag, sub, fname, label] of cases) {
    const d = mk(tag);
    put(d, 'Ok.tsv', LF_OK);
    fs.mkdirSync(path.join(d, sub));
    put(path.join(d, sub), fname, 'col1\tcol2\r\n1\t2\r\n');
    const r = run(['--root', d]);
    check(r.code === 1, '⑤[' + label + '] CRLF .tsv 不得被吞，应 EXIT=1', 'EXIT=' + r.code);
    check(r.text.includes(sub + '/' + fname), '⑤[' + label + '] 必须点名 ' + sub + '/' + fname);
    check(scanned(r.text) === 2, '⑤[' + label + '] 扫描计数 = 2（构建目录内 .tsv 也被计入）',
      'SCANNED=' + scanned(r.text));
    check(/BUILD_OUTPUT_DIRS_SCANNED=[1-9]/.test(r.text), '⑤[' + label + '] 显式给出构建目录扫描计数');
    console.log('      ' + r.text.trim().split('\n').slice(0, 4).join('\n      '));
    try { fs.rmSync(d, { recursive: true, force: true }); } catch (e) { /* ignore */ }
  }

  // .tmp 探针区仍排除（不误报 R-4 的刻意 CRLF 样本），但必须有显式告警
  const dt = mk('skipTmp');
  put(dt, 'Ok.tsv', LF_OK);
  fs.mkdirSync(path.join(dt, '.tmp'));
  put(path.join(dt, '.tmp'), 'Bad_In_Probe.tsv', 'col1\tcol2\r\n1\t2\r\n');
  const rt = run(['--root', dt]);
  check(rt.code === 0, '⑤[.tmp 探针区] 排除为 EXIT=0（不把探针样本误报为仓内违规）', 'EXIT=' + rt.code);
  check(scanned(rt.text) === 1, '⑤[.tmp 探针区] 扫描计数 = 1（仅 Ok.tsv）', 'SCANNED=' + scanned(rt.text));
  check(rt.text.includes('SKIPPED_PROBE=.tmp'), '⑤[.tmp 探针区] 必须显式 SKIPPED_PROBE 告警（非静默）');
  console.log('      ' + rt.text.trim().split('\n').slice(0, 3).join('\n      '));
  try { fs.rmSync(dt, { recursive: true, force: true }); } catch (e) { /* ignore */ }
}

// ------------------------------------- ④ 真实仓：扫描计数与规模同量级 + 存量不隐身
{
  const g = spawnSync('git', ['ls-files', '--', '*.tsv'], { encoding: 'utf8', cwd: REPO });
  const tracked = (g.stdout || '').trim().split('\n').filter(Boolean).length;
  const r = run([]);
  const n = scanned(r.text);
  const m = r.text.match(/CR_VIOLATIONS=(\d+)/);
  const viol = m ? Number(m[1]) : -1;
  console.log('      真实仓 git ls-files "*.tsv" = ' + tracked + ' 件');
  console.log('      ' + r.text.trim().split('\n').slice(0, 20).join('\n      '));
  check(n > 0, '真实仓扫描计数 > 0（无「扫 0 文件假绿」）', 'SCANNED=' + n);
  check(tracked > 0 && n >= tracked * 0.8 && n <= tracked * 5,
    '真实仓扫描计数与 .tsv 规模同量级', 'SCANNED=' + n + ' / tracked=' + tracked);
  check(viol >= 14, '14 件 wtCR>0 存量被逐件点名、不得隐身', 'CR_VIOLATIONS=' + viol);
  check(r.code === 1, '真实仓 14 件存量属预期红（派单禁全库 renormalize，本轮不修）', 'EXIT=' + r.code);
}

console.log(failed ? 'TSV_NEGATIVE_TEST: FAIL' : 'TSV_NEGATIVE_TEST: PASS');
process.exit(failed ? 1 : 0);
