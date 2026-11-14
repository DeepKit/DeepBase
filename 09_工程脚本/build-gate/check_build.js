// DeepBase 全库工程编译门禁（WO-20260923-AUDIT-甲-D3 建 .dpr 面；WO-20260923-AUDIT-甲-D4 补 .dpk 包工程面）
//
// 为什么必须有这道门、判定口径（隔离 --detach 工作树 @ 目标 commit）、两种模式的适用场景、
// 环境真相源与 .res/DCU 两个环境坑：见 README-编译门禁.md（本目录），此处不复述。
//
// 参数解析复用 09_工程脚本/gate-args.js，本文件不写第二套 arg()：
// 打回过的根因正是「校验侧接受、取值侧不认」⇒ 静默回落默认根，扫错目录还报绿。
//
// 契约分层（T0 生产面 / T1 观测面 / T2 待定面）由 contracts/ 下的外部声明文件决定，本文件里
// 不写任何路径白名单，也不存在「范围内跳过某个工程」的形态：门禁只认它将要编译的清单，
// 清单内每一个都判，红就红。范围划在哪是治理决定，范围内跳过谁是门禁 bypass —— 后者禁止。
'use strict';

const fs = require('fs');
const os = require('os');
const path = require('path');
const { spawnSync } = require('child_process');
const { parseGateArgs } = require('../gate-args.js');
const { gateSkipSet } = require('../gate-skip.js');
const { loadGateBaseline } = require('../gate-baseline.js');
const { guardedEmitBaseline } = require('../gate-emit-guard.js');

const HERE = __dirname;
const REPO_ROOT = path.resolve(HERE, '..', '..');

// 两个工程面：.dpr = 可执行程序，.dpk = 包（本仓的生产交付形态，BPL）。两面的枚举与判定完全同构。
const FACES = [
  { key: 'dpr', pattern: '*.dpr', ext: '.dpr', label: '.dpr' },
  { key: 'dpk', pattern: '*.dpk', ext: '.dpk', label: '.dpk' },
];
// 清单文件里的整面选择子：写 all-dpk 而不是抄 25 条路径，新增包自动进面，杜绝「清单漏更新」这种静默缩面。
const FACE_SELECTOR = new Map(FACES.map(f => [`all-${f.key}`, f]));

// 证据附件面（WO-20260926-AUDIT-甲-A6-01）。口径唯一一处在本文件，README §二 与契约注释只指向这里：
//   CodeReview/** 下的证据件（探针、夹具）不是工程真相源，不得被显式点名/清单条目拉进任何编译判定面。
// 这是机械强制，不是第二套路径白名单：白名单放行谁=门禁 bypass（禁止），本口径回答的是「证据目录根本
// 不是工程真相源」——与 BUILD_ARTIFACT_DIRS 屏蔽 CI 产物目录同类，判定路径上依然没有按工程放行形态。
const EVIDENCE_FACE_DIR = 'CodeReview';
const EVIDENCE_FACE_REJECT = '证据附件不得进生产编译面（口径唯一源：check_build.js 的 EVIDENCE_FACE_DIR，README §二 / T0 契约注释指向此处）';

// 与其余四道门共用 gate-skip 的目录名集（`Logs` 是本门专属：dcc64 的编译日志落处）。
// 这是「枚举面」的定义，不是「范围内放行谁」——判定面内每一个工程都编、都判，红就红。
// 同一集在【编译器搜索路径】上是同一语义的更硬一面（见 projectEnv 的 isArtifactDir）：
// 这些目录里的 .dcu/.dcp 是机器残留而非工程真相源，进了 -U/-O，编译结果就由机器状态决定。
const BUILD_ARTIFACT_DIRS = gateSkipSet('Logs');
// 源目录（BUG-285：dcc64 即使指定 -N0，也可能把早期依赖的 DCU 落进源目录，跑完须清掉【本次新产生】的那些）。
const SOURCE_DIRS = ['Core', 'Features', 'Persistence', 'VCL', 'FMX', 'Governance', 'Tests', 'Tools', 'Examples', 'DeepFlow', 'DeepBaseRun', 'doQry', 'ThirdParty'];
// 历史快照 .dpr 堆在证据/临时目录里，永远不可能整目录入库。把它们算进「磁盘 − git」
// 会让真实主树永久 fail-closed，主树从此只能靠 git archive 自证。豁免只限这五个根，
// 且必须打印计数；源目录以及任何未列入的路径仍走原 fail-closed，禁止静默放行。
const EXEMPT_SCAN_ROOTS = ['ci-logs', 'evidence', 'scratch', 'TestResults', '__history'];
// 无 .dproj 工程的缺省单元面：与 Scripts/run_tests.ps1 的 $UnitPaths 同构（相对 root 解析，故隔离工作树同样可用）。
const UNIT_DIRS = ['Core', 'Features', 'Persistence', 'VCL', 'FMX', 'Governance', 'doQry', 'ThirdParty/Payment', 'ThirdParty/Social', 'Tools/CLI', 'Tools/WebService', 'Tools/SeedTool', 'Tests', 'Tests/Regression', 'Tests/Integration', 'DeepFlow/Source/Core', 'DeepFlow/Source/AI', 'DeepFlow/Source/Roles', 'DeepFlow/Source/Workflow'];
// 无 .dproj 工程的缺省命名空间：外置到 contracts/ 声明文件（WO-20260924-AUDIT-甲-D7 段4），
// 与契约清单同族同位置。留在代码里时「门禁缺一个命名空间」会伪装成源码的 F2613 假红。
const NS_CONTRACT = path.join(HERE, 'contracts', '命名空间声明.txt');
const DUNITX_SOURCE = process.env.DEEPBASE_DUNITX_SOURCE || 'D:\\ProgramData\\delphi\\DUnitX\\Source';
const FALLBACK_BDS = 'D:\\Program Files (x86)\\Embarcadero\\Studio\\37.0';
// 编译噪声基线（WO-20260924-AUDIT-甲-D9 段4 / 外单 DB-006）：dcc64 报出的 Hint/Warning 按码计数。
// 目标是【不增长】而非清零——存量噪声是正当技术债，清零会伪装成「全绿」；只拦新增/增长，让
// 「噪声下降是修复的结果，不是视线的转移」可核。基线绑定【判定面身份】：只有同一面 emit 与 compare
// 的按码计数才可比，跨面（子集 vs 超集）只观测不判定。生产噪声基线取自全绿的 T0 生产契约面
// （--all 是超集、含 T1 观测面的在册红件，恒非全绿，不能作基线面）。
const NOISE_BASELINE = path.join(HERE, 'noise-baseline.json');

// 退出码：0=通过 / 1=门禁报红（有工程编译失败 或 全量面编译噪声相对基线增长）/ 2=枚举或输入面不可信
//         （readdir 失败、计数为 0、清单与索引不一致、包依赖成环、找不到编译器、清单/噪声基线读不到或不可信）/ 3=参数不合法
//         4=另一个门禁进程正在运行（R1-5 输出面互斥；不是编译失败，也不是扫描面不可信）
// 注意：单个工程是否「编译通过」只看 BUILD_EXIT=0；Hint/Warning 从不把一次成功的编译改判为编译失败（段4 口径=先报不修）。
//       噪声「增长」只影响门禁整体放行（EXIT 1），不改变任何工程的编译判定语义。
const EXIT_OK = 0, EXIT_BUILD_FAILED = 1, EXIT_SCAN_FAILED = 2, EXIT_BAD_ARGS = 3, EXIT_GATE_BUSY = 4;

function usage() {
  console.log([
    '编译门禁 用法: node check_build.js (--all | --dpr <path>... | --dpk <path>... | --manifest <file>...) [--config debug|release] [--root <dir>] [--baseline <file>] [--emit-baseline] [--allow-narrow-root] [--help]',
    '',
    '  两种模式的适用场景、实测耗时与判定口径见 README-编译门禁.md（本目录）。',
    '',
    '  --all       判定面 = git 已跟踪的全部 .dpr + 全部 .dpk（无例外）。',
    '  --dpr/--dpk 显式点名工程（可重复）；--manifest 读外部契约清单（可重复，取并集）。',
    '              清单每行一个仓内相对路径，或整面选择子 all-dpr / all-dpk；# 起注释。',
    '  --baseline / --emit-baseline 编译噪声基线（段4）：--emit-baseline 从【当前判定面】写按码聚合的 Hint/Warning',
    '              基线（要求该面全绿，失败单元不计噪声、否则基线少计）。判定时仅当本轮判定面与基线记录面一致才比对，',
    '              只拦增长与新增码，不拦存量下降；跨面（如子集 vs 全量）计数不可比，仅观测不判定。',
    '              写入侧同五道门走 gate-emit-guard.js：只减不增（新增码/抬升拒绝）、非仓库根扫描拒绝、写前 .bak；',
    '              换判定面重生成基线属人工动作（先移除旧基线文件再 --emit-baseline），自动路径不得跨面改写。',
    '  三种范围声明互斥且必须给一种；本门禁 fail-closed，不提供「跳过并继续报绿」的任何形态。',
    '',
    'EXIT: 0=通过 1=编译失败或噪声增长 2=枚举/输入面不可信 3=参数不合法 4=另一个门禁进程正在运行',
  ].join('\n'));
}

function failScan(msg) {
  console.error('编译门禁失败(fail-closed)：' + msg);
  process.exit(EXIT_SCAN_FAILED);
}

function envAnchor() {
  return `TMP=${process.env.TMP || ''} TEMP=${process.env.TEMP || ''} TMPDIR=${process.env.TMPDIR || ''} os.tmpdir=${os.tmpdir()}`;
}

function failEnvironment(msg) {
  console.error(`编译门禁失败(环境)：${msg}（${envAnchor()}）`);
  process.exit(EXIT_SCAN_FAILED);
}

function assertWritableDir(dir, label) {
  let probe;
  try {
    fs.mkdirSync(dir, { recursive: true });
    probe = path.join(dir, '.deepbase-gate-writable-' + process.pid);
    fs.writeFileSync(probe, 'ok');
    fs.rmSync(probe, { force: true });
  } catch (e) {
    failEnvironment(`${label} 不可写 ${dir}：${e.code || e.message}`);
  }
}

// 缺省 debug：不传 --config 时与改前逐字相同，仍注入 -DDEBUG。release 不注入该定义，
// 用来把只在 DEBUG 才编进来的依赖（例如 Vcl.Forms）暴露出来。非法值 EXIT=3，不回落。
function resolveBuildConfig(opts) {
  const vals = opts.values.get('config') || [];
  if (vals.length > 1) {
    console.error('编译门禁失败：--config 只接受一次（debug|release）');
    process.exit(EXIT_BAD_ARGS);
  }
  const c = (vals[0] || 'debug').toLowerCase();
  if (c !== 'debug' && c !== 'release') {
    console.error(`编译门禁失败：--config 只接受 debug 或 release，收到 ${vals[0]}`);
    process.exit(EXIT_BAD_ARGS);
  }
  return c;
}

function exemptScanRoot(rel) {
  const top = rel.split('/')[0];
  for (const d of EXEMPT_SCAN_ROOTS) {
    if (top.toLowerCase() === d.toLowerCase()) return d;
  }
  return '';
}

// ---- R1-5：门禁输出面互斥 ----
// outRoot = <root>/.tmp/build-gate 对【所有】门禁进程共用，而 main() 每次启动都会
// fs.rmSync(outRoot/dcp|bpl)。两个进程并发跑门禁时，后启动者会清掉前者正在写入的
// .dcp/.bpl，产生 F2039「Could not create output file」假红且归因模糊。
// 这里用 .gate.lock 的 wx 原子创建做互斥：CLI 入口先占锁，第二进程直接以
// EXIT_GATE_BUSY(4) 退出，根本不进入清理/编译。所有退出路径（含各处 process.exit）
// 由 'exit' 钩子同步清锁；持有者被强杀留下的陈旧锁按 PID 存活检测回收。
// 只在 require.main === module 时生效：test_negative_sample.js 在进程内替换 fs 后
// 直接调用 main()，不占锁，负样本注入面不受影响。
let heldGateLock = '';

function isPidAlive(pid) {
  if (!Number.isInteger(pid) || pid <= 0) return false;
  try { process.kill(pid, 0); return true; }
  catch (e) { return e.code === 'EPERM'; } // 存在但无权限：仍算活着，不回收
}

function acquireGateLockOrExit(root) {
  const lock = path.join(root, '.tmp', 'build-gate', '.gate.lock');
  try { fs.mkdirSync(path.dirname(lock), { recursive: true }); }
  catch (e) { failEnvironment(`创建门禁锁目录失败：${e.code || e.message}`); }

  for (let attempt = 0; attempt < 2; attempt++) {
    let fd;
    try { fd = fs.openSync(lock, 'wx'); }
    catch (e) {
      if (e.code !== 'EEXIST') failEnvironment(`创建门禁锁失败 ${lock}：${e.code || e.message}`);
      let staleRaw = '';
      try { staleRaw = fs.readFileSync(lock, 'utf8').trim(); }
      catch { continue; }
      let owner = null;
      try { owner = JSON.parse(staleRaw); } catch { owner = null; }
      if (owner && isPidAlive(owner.pid)) {
        console.error(`编译门禁失败(并发)：另一个门禁进程正在运行（pid=${owner.pid}，锁 ${lock}）。` +
          `本次不启动，避免与共用输出面 ${path.dirname(lock)} 互毁；请等待其退出后重试。`);
        process.exit(EXIT_GATE_BUSY);
      }
      // 陈旧锁（持有者已不在 / 内容损坏）：只在内容仍未变时删，避免误删别人刚抢到的新锁
      try {
        if (fs.readFileSync(lock, 'utf8').trim() === staleRaw) fs.unlinkSync(lock);
      } catch { /* 已被其它进程清掉 */ }
      continue;
    }
    const payload = JSON.stringify({
      pid: process.pid, startedAt: new Date().toISOString(), argv: process.argv.slice(2),
    }) + '\n';
    try { fs.writeSync(fd, payload); }
    finally { fs.closeSync(fd); }
    heldGateLock = lock;
    return;
  }
  console.error(`编译门禁失败(并发)：无法取得门禁锁 ${lock}（持续被占用或回收竞态）`);
  process.exit(EXIT_GATE_BUSY);
}

function releaseGateLock() {
  const lock = heldGateLock;
  heldGateLock = '';
  if (!lock) return;
  try {
    const raw = fs.readFileSync(lock, 'utf8').trim();
    const owner = JSON.parse(raw);
    if (owner && owner.pid === process.pid) fs.unlinkSync(lock);
  } catch { /* 幂等：锁已不存在或内容已变 */ }
}

// argv 显式入参：注入式负样本（test_negative_sample.js ⑦/⓯/⓳-㉖）在【门禁自身进程】内替换 fs 后
// 调用本函数——main 挂在 require.main 守卫后，require 不触发判定，静默 EXIT=0 就是假绿。
function main(argv) {
  const opts = parseGateArgs(argv || process.argv.slice(2), {
    label: '编译',
    root: REPO_ROOT,
    baseline: NOISE_BASELINE,
    extra: ['all', 'emit-baseline', 'allow-narrow-root'],
    valued: ['dpr', 'dpk', 'manifest', 'config'],
  });
  if (opts.flags.has('help')) { usage(); process.exit(EXIT_OK); }

  const buildConfig = resolveBuildConfig(opts);
  const root = opts.root;
  if (!fs.existsSync(root) || !fs.statSync(root).isDirectory()) {
    failScan(`--root 不是存在的目录：${root}`);
  }

  // R1-5：CLI 入口先占锁，再进入任何 outRoot 清理/编译。负样本在进程内直接调 main() 时
  // require.main !== module，跳过本行，注入面不受锁影响。
  if (require.main === module) acquireGateLockOrExit(root);

  // dcc64 的中间文件落在系统临时目录。那里不可写时失败形态是 F2039，和源码编译失败同码。
  // 先把环境问题单独判成扫描失败，不让它伪装成「编译失败」。
  assertWritableDir(os.tmpdir(), '系统临时目录');

  // 判定面前置：--all 与 --dpr/--dpk/--manifest 互斥（同时给无法确定判定覆盖的是哪个面）。
  const declared = collectTargets(root, opts);

  // 反向闸门先于编译与工具链解析：这条红线不依赖 dcc64，也不该为一棵已经红的树付编译成本。
  rejectEvidenceFaceProjects(root);

  const tools = resolveToolchain();
  if (!tools.dcc64) failScan(`找不到 dcc64.exe（设 PATH 或环境变量 DCC64；缺省回退 ${FALLBACK_BDS}\\bin\\dcc64.exe）`);

  const outRoot = path.join(root, '.tmp', 'build-gate');
  // 每次跑先清空包输出面：残留 .dcp 会让「本轮没重建的依赖」被当成已解析，掩盖真实断裂。
  for (const sub of ['dcp', 'bpl']) {
    const target = path.join(outRoot, sub);
    try {
      fs.rmSync(target, { recursive: true, force: true });
    } catch (e) {
      failEnvironment(`清理 ${target} 失败：${e.code || e.message}`);
    }
  }
  const env = buildDefaultEnv(root, tools.bds, outRoot);

  const stats = new Map(FACES.map(f => [f.key, faceStat(f)]));
  let resGenerated = 0;
  let resPlaceholder = 0;
  const failures = [];
  const noise = new Map(); // 编译噪声：dcc64 报出的 Hint/Warning 按码聚合（段4 可观测性，全量面下比对基线）

  for (const face of FACES) {
    const targets = declared[face.key];
    const st = stats.get(face.key);
    st.total = targets.length;
    targets.forEach((rel, i) => {
      const ctx = projectEnv(root, rel, env, face);
      const res = compileOne(tools, root, rel, ctx, face, outRoot, buildConfig);
      const nh = sumCodes(res.codes);
      console.log(`[${face.key} ${i + 1}/${targets.length}] ${rel} CONFIG=${ctx.configTag} BUILD_CONFIG=${buildConfig} BUILD_EXIT=${res.exit} HINT=${nh.hints} WARN=${nh.warnings} RES_SOURCE=${res.resSource} RES_PLACEHOLDER=${res.resPlaceholder}`);
      for (const [code, n] of Object.entries(res.codes)) noise.set(code, (noise.get(code) || 0) + n);
      if (res.resGenerated) resGenerated++;
      if (res.resPlaceholder > 0) resPlaceholder++;
      if (res.exit === 0) { st.ok++; return; }
      st.failed++;
      st.items.push({ rel, exit: res.exit, firstError: res.firstError, killed: res.killed });
      console.error(`  ${rel} 编译失败：${res.firstError || '(无错误行，EXIT=' + res.exit + ')'}`);
      for (const w of ctx.warnings) console.error('  ' + w);
    });
  }

  // 声明未被判定面命中 = 路径拼错或工程已删。静默失效的声明比没有声明更糟（它给人「已经处理过」的错觉）。
  for (const proj of env.nsExtra.keys()) {
    if (!env.nsExtraUsed.has(proj)) {
      failScan(`命名空间声明未被本轮判定面命中（路径拼错、工程已删或不在范围内）：${proj}`);
    }
  }

  const staleRemoved = cleanSourceDcus(root, env.snapshotBefore);
  const trackedTotal = declared.trackedTotal;
  const judgedTotal = FACES.reduce((n, f) => n + stats.get(f.key).total, 0);

  for (const face of FACES) {
    const st = stats.get(face.key);
    // 被跳过 = 总数 - 成功 - 失败：恒为 0，本门禁不允许任何「跳过并继续」的形态，保留数字让「=0」成为可核事实。
    console.log(`编译门禁统计：${face.key.toUpperCase()}总数=${st.total} 成功=${st.ok} 失败=${st.failed} 被跳过=${st.total - st.ok - st.failed} 失败子路径=${env.scanFailures}`);
  }
  console.log(`编译门禁统计：判定面=${judgedTotal} 已跟踪=${trackedTotal} 清单来源=${declared.source} BUILD_CONFIG=${buildConfig} .res生成=${resGenerated} RES_PLACEHOLDER=${resPlaceholder} 编译器=${path.basename(tools.dcc64)} 陈旧DCU清理=${staleRemoved}`);
  if (resPlaceholder > 0) {
    console.log('资源链未验证：判定面内存在无 tracked .rc 的 {$R}（占位资源不得作为资源链通过依据）');
  } else {
    console.log('资源链已验证：判定面内没有占位资源');
  }
  const noiseTotals = sumCodes(Object.fromEntries(noise));
  console.log(`编译门禁统计：编译噪声 Hint=${noiseTotals.hints} Warning=${noiseTotals.warnings} 按码=${formatNoise(noise)}`);

  const failed = FACES.reduce((n, f) => n + stats.get(f.key).failed, 0);
  const reportFailures = () => {
    for (const face of FACES) for (const x of stats.get(face.key).items) {
      console.error(`  ${x.rel} EXIT=${x.exit}${x.killed ? ' (超时被终止)' : ''}  ${x.firstError}`);
    }
  };

  // 编译失败与噪声增长是两条正交的红（都记 EXIT 1）；噪声基线绑定【判定面身份】declared.source：
  // 只有同一面 emit 与 compare 的按码计数才可比。--all 是超集且在本仓含 T1 观测面的在册红件（恒非全绿），
  // 不能作基线面；生产噪声基线取自全绿的 T0 生产契约面（all-dpk + DeepBaseTests.dpr）。
  // 占位资源单独判红：编译过了也不能 EXIT=0。无 tracked .rc 的 {$R} 以前能和通过共存。
  const placeholderBlocked = resPlaceholder > 0;
  if (opts.flags.has('emit-baseline')) {
    if (failed > 0 || placeholderBlocked) {
      console.error(`编译噪声基线未写入：判定面「${declared.source}」有 ${failed} 个工程编译失败，RES_PLACEHOLDER=${resPlaceholder}。` +
        `失败单元不产出 Hint/Warning，占位资源也不是全绿面——基线必须来自编译与资源链都通过的判定面。` +
        `请用全绿判定面（如 --manifest contracts/T0-生产契约面.txt）重跑 --emit-baseline。`);
      reportFailures();
      process.exit(EXIT_BUILD_FAILED);
    }
    emitNoiseBaseline(opts.baseline, root, declared, noise, noiseTotals, { allowNarrowRoot: opts.flags.has('allow-narrow-root'), scanCount: judgedTotal });
    console.log(`编译噪声基线已写入：${opts.baseline}（判定面=${judgedTotal} 来源=${declared.source} 按码=${formatNoise(noise)}）`);
    process.exit(EXIT_OK);
  }
  if (failed > 0) {
    console.error('编译门禁失败：' + failed + ' 个工程编译不过');
    reportFailures();
    process.exit(EXIT_BUILD_FAILED);
  }
  if (placeholderBlocked) {
    console.error(`编译门禁失败：RES_PLACEHOLDER=${resPlaceholder}（占位资源不得与通过共存；补 tracked .rc 后才算资源链已验证）`);
    process.exit(EXIT_BUILD_FAILED);
  }
  const cmp = compareNoise(opts.baseline, noise, declared.source);
  if (!cmp.compared) {
    // 面不一致：跨面计数不可比，如实跳过（不报红也不冒充判过），与子集「仅观测」同调。
    console.log(`编译噪声基线未比对：本轮判定面「${declared.source}」≠ 基线记录面「${cmp.baselineSurface}」（跨面计数不可比）；噪声计数仅观测`);
  } else if (cmp.violations.length) {
    console.error('编译门禁失败：编译噪声相对基线增长（段4 口径=不增长，非清零；下降须来自真实修复）:');
    cmp.violations.forEach(v => console.error('  ' + v));
    process.exit(EXIT_BUILD_FAILED);
  } else {
    console.log(`编译噪声基线比对通过：判定面「${declared.source}」按码计数未超过 ${path.basename(opts.baseline)}`);
  }
  console.log(`编译门禁通过：${judgedTotal} 个工程全部 BUILD_EXIT=0（判定应来自隔离 --detach 工作树 @ 目标 commit）`);
  process.exit(EXIT_OK);
}

// dcc64 噪声行的真实形态是 `<file>(<line>) Hint: H2443 ...` / `<file>(<line>) Warning: W1035 ...`：
// 严重级前面是【右括号 + 空格】，不是冒号。曾按 `: Hint:` 写正则→整条扫不中→恒报 Hint=0，
// 把「解析器漏读所有噪声」伪装成「全库零噪声」——正是本门禁链要堵的「校验放行、取值静默丢」型 fail-open。
// 故只锚定「严重级词 + 码」本身（Hint/Warning 后紧跟 H/W 数字码），不约束其左侧标点；
// Error/Fatal 的 E/F 码不匹配 [HW]，天然排除。
function parseNoise(out) {
  const codes = {};
  for (const line of out.split(/\r?\n/)) {
    const m = /\b(?:Hint|Warning):\s+([HW]\d{3,5})\b/.exec(line);
    if (m) codes[m[1]] = (codes[m[1]] || 0) + 1;
  }
  return codes;
}

function sumCodes(codes) {
  let hints = 0, warnings = 0;
  for (const [code, n] of Object.entries(codes)) {
    if (code[0] === 'H') hints += n; else if (code[0] === 'W') warnings += n;
  }
  return { hints, warnings };
}

function formatNoise(noiseMap) {
  const entries = [...noiseMap.entries()].filter(([, n]) => n > 0).sort((a, b) => b[1] - a[1] || (a[0] < b[0] ? -1 : 1));
  return entries.length ? entries.map(([c, n]) => `${c}=${n}`).join(',') : '(无)';
}

function gitHead(root) {
  const r = spawnSync('git', ['-C', root, 'rev-parse', 'HEAD'], { encoding: 'utf8' });
  return r.status === 0 ? r.stdout.trim() : 'unknown';
}

function emitNoiseBaseline(file, root, declared, noise, totals, emitOpts) {
  const doc = {
    generated: new Date().toISOString(),
    generatedFrom: `git HEAD ${gitHead(root)} 清单来源=${declared.source} 已跟踪=${declared.trackedTotal}`,
    surface: declared.source,
    _comment: 'DeepBase 编译噪声基线（WO-20260924-AUDIT-甲-D9 段4 / DB-006）。noise=各 Hint/Warning 码在【surface 记录的判定面】上的出现次数，门禁只拦增长不拦存量；比对要求当前判定面与 surface 一致（跨面计数不可比）。',
    noise: Object.fromEntries([...noise.entries()].filter(([, n]) => n > 0).sort()),
    totals,
  };
  // 跨面 = 与旧基线的条目根本不可比，而且一旦写入会让后续同面判定静默变成「跨面跳过」
  // （compareNoise 见面不一致即不比对 ⇒ 门禁无声失效）。换面重生成是人工动作，不由 emit 自动完成。
  let incomparable = null;
  if (fs.existsSync(file)) {
    try {
      const old = JSON.parse(fs.readFileSync(file, 'utf8'));
      if (old && old.surface && old.surface !== doc.surface) {
        incomparable = `判定面不一致：旧基线记录面「${old.surface}」≠ 本轮判定面「${doc.surface}」，跨面计数不可比；自动路径不得跨面改写基线（确要换面重生成：先人工移除旧基线文件，再 --emit-baseline）`;
      }
    } catch (e) { /* 旧基线不可解析交由守卫按 T2 语义拒绝（EXIT=2），此处不吞不判 */ }
  }
  guardedEmitBaseline({
    label: '编译噪声', baselinePath: file, root, repoRoot: REPO_ROOT,
    allowNarrowRoot: emitOpts.allowNarrowRoot, scanCount: emitOpts.scanCount,
    entryKeys: ['noise'], newBaseline: doc, incomparableReason: incomparable,
  });
}

// 只拦「增长」与「新增码」：current[code] > baseline.noise[code]（缺省 0）即红。存量下降/归零是正当目标，一律放行。
function compareAgainstBaseline(base, noise) {
  const violations = [];
  for (const [code, n] of noise) {
    if (n === 0) continue;
    const b = base[code] || 0;
    if (n > b) violations.push(`${code}: 当前 ${n} > 基线 ${b}${b === 0 ? '（基线中不存在此码 = 新增噪声）' : ''}`);
  }
  return violations;
}

// 读基线（不可信 → loadGateBaseline 内 process.exit(2)）；仅当基线记录面与本轮判定面一致才比对。
// 面不一致按「跨面计数不可比」如实跳过（不红），返回 compared=false 交由调用方打印观测说明。
function compareNoise(file, noise, currentSurface) {
  const baseline = loadGateBaseline({ file, label: '编译噪声', keys: { noise: 'object' } });
  if (baseline.surface && currentSurface && baseline.surface !== currentSurface) {
    return { compared: false, baselineSurface: baseline.surface, violations: [] };
  }
  return { compared: true, baselineSurface: baseline.surface || null, violations: compareAgainstBaseline(baseline.noise, noise) };
}

function faceStat(face) { return { key: face.key, total: 0, ok: 0, failed: 0, items: [] }; }

// ---- 目标清单：git 索引 ∩ 磁盘实扫，两面各自成立；多一个少一个都是红 ----
function collectTargets(root, opts) {
  const tracked = { dpr: [], dpk: [] };
  const scanned = { dpr: [], dpk: [] };
  const readdirFailures = [];
  for (const face of FACES) tracked[face.key] = gitTracked(root, face);
  walkProjects(root, scanned, readdirFailures);
  // 豁免根里未跟踪的工程随证据目录增减。它们不进 fail-closed，
  // 若仍计入扫描数，同一 HEAD 的读数会跟着归档变。已跟踪的留下，缺文件仍是 onlyGit。
  for (const face of FACES) {
    const gitSet = new Set(tracked[face.key]);
    scanned[face.key] = scanned[face.key].filter(p => gitSet.has(p) || !exemptScanRoot(p));
  }
  const totalTracked = tracked.dpr.length + tracked.dpk.length;

  for (const d of readdirFailures) console.error('  readdir 失败：' + d);
  if (readdirFailures.length > 0) {
    failScan(`readdir 失败子路径 ${readdirFailures.length} 个（部分扫描不得报绿）`);
  }

  // 先把豁免面从 onlyDisk 里拿开再判红。源目录和任何不在 EXEMPT_SCAN_ROOTS 的路径
  // 仍是原来的 fail-closed 文案；豁免计数必须在 failScan 之前打印，失败的那一轮也看得见。
  let exemptedDpr = 0;
  const exemptedDirs = new Set();
  const gitOnly = [];
  const diskOnly = [];
  for (const face of FACES) {
    const gitSet = new Set(tracked[face.key]), diskSet = new Set(scanned[face.key]);
    const onlyGit = tracked[face.key].filter(p => !diskSet.has(p));
    const onlyDisk = [];
    for (const p of scanned[face.key]) {
      if (gitSet.has(p)) continue;
      const exempt = exemptScanRoot(p);
      if (exempt) {
        if (face.key === 'dpr') {
          exemptedDpr++;
          exemptedDirs.add(exempt);
        }
        continue;
      }
      onlyDisk.push(p);
    }
    if (onlyGit.length > 0) gitOnly.push({ face, items: onlyGit });
    if (onlyDisk.length > 0) diskOnly.push({ face, items: onlyDisk });
  }
  console.log(`EXEMPTED_DIRS=${exemptedDirs.size} EXEMPTED_DPR=${exemptedDpr} SCANNED_DPR=${scanned.dpr.length} SCANNED_DPK=${scanned.dpk.length} TRACKED_DPR=${tracked.dpr.length} TRACKED_DPK=${tracked.dpk.length}`);
  if (gitOnly.length > 0) {
    const x = gitOnly[0];
    failScan(`git 索引里有、工作树里却没有的 ${x.face.label} 共 ${x.items.length} 个：\n  ${x.items.join('\n  ')}`);
  }
  if (diskOnly.length > 0) {
    const x = diskOnly[0];
    failScan(`未跟踪但存在的 ${x.face.label} 共 ${x.items.length} 个（绕开了编译判定，先 git add 或删除）：\n  ${x.items.join('\n  ')}`);
  }

  // --all 的 fail-closed：整个扫描面为空＝枚举坏了，不是「全都通过」。单面为 0 由统计行如实打印（DPK总数=0）。
  if (opts.flags.has('all') && totalTracked === 0) {
    failScan(`待编译 .dpr 计数为 0（.dpk 同为 0；空扫描不是通过）：root=${root}`);
  }
  const picked = pickScope(root, opts, tracked);
  const judged = picked.dpr.length + picked.dpk.length;
  if (judged === 0) failScan(`判定面为空（清单/点名解析后一个工程都没有）：source=${picked.source}`);
  if (picked.dpk.length) picked.dpk = orderByRequires(root, picked.dpk, tracked.dpk);
  return { ...picked, trackedTotal: totalTracked };
}

// 范围声明：--all（全量）/ --dpr+--dpk（点名）/ --manifest（外部契约清单）。三者互斥，必须给一种。
function pickScope(root, opts, tracked) {
  const named = [...(opts.values.get('dpr') || []), ...(opts.values.get('dpk') || []), ...(opts.values.get('manifest') || [])];
  if (opts.flags.has('all') && named.length > 0) {
    scopeError('--all 与 --dpr 互斥（--all 声明全量面，--dpr/--dpk/--manifest 声明子集，同时给无法确定判定覆盖的是哪个面）');
  }
  if (opts.flags.has('all')) {
    return { source: 'all', dpr: tracked.dpr, dpk: tracked.dpk };
  }
  if (!named.length) {
    scopeError('未指定编译范围。请给 --all（全量）、--dpr/--dpk <path>（点名）或 --manifest <file>（外部契约清单）。已按 fail-closed 拒绝放行。');
  }
  const set = new Set();
  const sources = [];
  for (const face of FACES) {
    for (const v of opts.values.get(face.key) || []) set.add(resolveProject(root, v, tracked, `--${face.key}`, face));
  }
  for (const v of opts.values.get('manifest') || []) {
    const abs = path.resolve(root, v);
    sources.push(path.basename(abs));
    for (const rel of readManifest(root, abs, tracked)) set.add(rel);
  }
  const list = [...set];
  return {
    source: sources.length ? 'manifest:' + [...new Set(sources)].join('+') : 'named',
    dpr: list.filter(p => p.toLowerCase().endsWith('.dpr')),
    dpk: list.filter(p => p.toLowerCase().endsWith('.dpk')),
  };
}

function scopeError(msg) {
  console.error('编译门禁失败：' + msg);
  process.exit(EXIT_BAD_ARGS);
}

// 点名的工程必须是本仓已跟踪的、且扩展名与所给参数一致：拼错的路径不会静默缩小扫描面，直接红。
// face 参数为显式点名时限定扩展名（--dpk 不接受 .dpr），清单里靠扩展名自己归面，故传 null。
function resolveProject(root, v, tracked, origin, face) {
  const abs = path.resolve(root, v);
  const rel = path.relative(root, abs).split(path.sep).join('/');
  if (rel === '' || rel.startsWith('..') || path.isAbsolute(rel)) {
    failScan(`${origin} 落在 --root 之外：${v}（root=${root}）`);
  }
  const got = FACES.find(f => rel.toLowerCase().endsWith(f.ext));
  if (!got) failScan(`${origin} 只接受 .dpr 或 .dpk 工程文件：${rel}`);
  if (face && got !== face) failScan(`${origin} 要的是 ${face.label}，给的是 ${got.label}：${rel}`);
  if (isEvidenceFacePath(rel)) {
    failScan(`${origin} 条目指向 ${EVIDENCE_FACE_DIR}/** 证据附件面：${rel}——${EVIDENCE_FACE_REJECT}`);
  }
  if (!tracked[got.key].includes(rel)) {
    failScan(`${origin} 不是本仓已跟踪的 ${got.label}：${rel}（拼错的根/路径不会静默缩小扫描面，直接红）`);
  }
  return rel;
}

// 路径是否落在证据附件面下（大小写不敏感，与扩展名判定同一口径）。
function isEvidenceFacePath(rel) {
  return rel.toLowerCase().startsWith(EVIDENCE_FACE_DIR.toLowerCase() + '/');
}

// 反向闸门（WO-20260926-AUDIT-甲-A6-02）：已跟踪的【真实 .dpr】出现在 CodeReview/** ⇒ EXIT=2 逐条点名。
// 与 resolveProject 的证据面拒绝正交：后者拦「声明把证据件拉进面」（A6-01），本闸门拦「证据目录里长出了
// 工程真相源」——--all 面无条件纳入已跟踪 .dpr，没有本闸门时这类混入会被真编进去（B2 三件探针的在册形态）。
// `.dpr.template` 别名不触发：它是证据件的既定登记形态，endsWith('.dpr') 天然为假，不进任何判定面。
// 独立于 collectTargets 再查一次是刻意冗余最后一环：判定必须对 --all/--manifest/点名三种模式都成立，
// 不依赖某个模式的枚举顺序；闸门自身枚举失败（git 不可用/输出不可信）⇒ 同样 fail-closed，禁 fail-open。
function rejectEvidenceFaceProjects(root) {
  const r = spawnSync('git', ['-c', 'core.quotePath=false', 'ls-files', '-z', '--', `${EVIDENCE_FACE_DIR}/**/*.dpr`, `${EVIDENCE_FACE_DIR}/*.dpr`],
    { cwd: root, encoding: 'utf8', maxBuffer: 32 * 1024 * 1024 });
  if (r.status !== 0) {
    failScan(`${EVIDENCE_FACE_DIR}/** 反向闸门枚举失败（EXIT=${r.status}，部分扫描不得报绿）：${(r.stderr || r.error && r.error.message || '').trim()}`);
  }
  const reports = r.stdout.split('\0').filter(Boolean)
    .filter(rel => !rel.toLowerCase().endsWith('.template'))
    .sort();
  if (reports.length === 0) return;
  failScan(`${EVIDENCE_FACE_DIR}/** 下出现已跟踪的真实 .dpr（证据附件面不是工程真相源；探针/夹具按 .dpr.template 别名登记）：` +
    `\n  ${reports.join('\n  ')}\n  ${EVIDENCE_FACE_REJECT}`);
}

// 外部契约清单：每行一个仓内相对路径或整面选择子（all-dpr / all-dpk），# 起注释，空行忽略。
// 读不到 / 零条目 / 条目不在索引里，一律 EXIT=2 —— 「清单写错」绝不能变成「少编译几个还报绿」。
function readManifest(root, abs, tracked) {
  let txt;
  try {
    txt = fs.readFileSync(abs, 'utf8');
  } catch (e) {
    failScan(`--manifest 读不到：${abs}（${e.code || e.message}）`);
  }
  const out = [];
  for (const raw of txt.split(/\r?\n/)) {
    const line = raw.replace(/#.*$/, '').trim();
    if (!line) continue;
    const face = FACE_SELECTOR.get(line.toLowerCase());
    if (face) {
      // 整面声明落空同样红：清单说「判定全部 ${face.label}」，而索引里一个都没有，说明枚举/仓库面不可信。
      if (tracked[face.key].length === 0) {
        failScan(`清单声明的整面 ${line} 计数为 0（${face.key.toUpperCase()}总数=0，整面声明落空不是「那一面全过」）：${abs}`);
      }
      out.push(...tracked[face.key]);
      continue;
    }
    out.push(resolveProject(root, line, tracked, `--manifest ${path.basename(abs)}`, null));
  }
  if (out.length === 0) failScan(`--manifest 清单为空（0 个工程）：${abs}——空清单不是「全都通过」，直接红`);
  return out;
}

// 包工程的编译顺序：requires 决定谁先编。按全部已跟踪 .dpk 建图取拓扑序，再过滤到判定面，
// 这样子集跑与全量跑得到同一条相对次序；缺依赖不会因「本轮没编」而变成 F2613 假红。
function orderByRequires(root, selected, allDpks) {
  const byName = new Map(allDpks.map(p => [pkgName(root, p).toLowerCase(), p]));
  const deps = new Map();
  for (const rel of allDpks) {
    const names = new Set(requiresOf(root, rel).map(d => byName.get(d)).filter(d => d && d !== rel));
    names.delete(rel);
    deps.set(rel, [...names]);
  }
  const order = [], done = new Set(), temp = new Set();
  const visit = (node, chain) => {
    if (done.has(node)) return;
    if (temp.has(node)) failScan(`包依赖成环（requires 无法定序）：${[...chain, node].join(' -> ')}`);
    temp.add(node);
    for (const d of deps.get(node) || []) visit(d, [...chain, node]);
    temp.delete(node);
    done.add(node);
    order.push(node);
  };
  for (const rel of allDpks) visit(rel, []);
  const wanted = new Set(selected);
  return order.filter(p => wanted.has(p));
}

function requiresOf(root, rel) {
  let txt;
  try { txt = fs.readFileSync(path.join(root, rel), 'utf8'); } catch { return []; }
  const stripped = txt.replace(/\{[\s\S]*?\}/g, ' ').replace(/\(\*[\s\S]*?\*\)/g, ' ');
  const m = /\brequires\b([\s\S]*?);/i.exec(stripped);
  if (!m) return [];
  return m[1].split(',').map(s => s.replace(/^['"]|['"]$/g, '').replace(/@[\d.]+$/, '').trim().toLowerCase()).filter(Boolean);
}

function gitTracked(root, face) {
  const r = spawnSync('git', ['-c', 'core.quotePath=false', 'ls-files', '-z', '--', face.pattern], { cwd: root, encoding: 'utf8', maxBuffer: 32 * 1024 * 1024 });
  if (r.status !== 0) {
    failScan(`git ls-files 失败（EXIT=${r.status}）：${(r.stderr || r.error?.message || '').trim()}`);
  }
  return r.stdout.split('\0').filter(Boolean).sort();
}

function walkProjects(root, acc, readdirFailures) {
  const stack = [root];
  while (stack.length) {
    const dir = stack.pop();
    let entries;
    try {
      entries = fs.readdirSync(dir, { withFileTypes: true });
    } catch (e) {
      readdirFailures.push(`${dir} (${e.code || e.message})`);
      continue;
    }
    for (const e of entries) {
      const abs = path.join(dir, e.name);
      if (e.isDirectory()) {
        if (BUILD_ARTIFACT_DIRS.has(e.name)) continue;
        stack.push(abs);
        continue;
      }
      if (!e.isFile()) continue;
      const lower = e.name.toLowerCase();
      for (const face of FACES) {
        if (lower.endsWith(face.ext)) acc[face.key].push(path.relative(root, abs).split(path.sep).join('/'));
      }
    }
  }
  for (const face of FACES) acc[face.key].sort();
}

// ---- 编译环境：缺省面（仓内构建脚本同构）+ 每个工程 .dproj 自己的面 ----
// resolve 后的目录是否落在仓内构建产物树下（目录名口径 = BUILD_ARTIFACT_DIRS，与其余四道门同一真相源）。
// 只判「仓内相对路径的段名」，仓外路径（BDS、DUnitX）不适用这条口径。
function isArtifactDir(root, abs) {
  const rel = path.relative(root, abs);
  if (!rel || rel.startsWith('..') || path.isAbsolute(rel)) return false;
  return rel.split(path.sep).some(seg => BUILD_ARTIFACT_DIRS.has(seg));
}

function resolveToolchain() {
  let dcc64 = null;
  if (process.env.DCC64 && fs.existsSync(process.env.DCC64)) dcc64 = process.env.DCC64;
  if (!dcc64) {
    const where = spawnSync('where.exe', ['dcc64'], { encoding: 'utf8' });
    if (where.status === 0) dcc64 = where.stdout.split(/\r?\n/).find(Boolean) || null;
  }
  if (!dcc64) {
    const fb = path.join(FALLBACK_BDS, 'bin', 'dcc64.exe');
    if (fs.existsSync(fb)) dcc64 = fb;
  }
  const bds = dcc64 ? path.resolve(path.dirname(dcc64), '..') : FALLBACK_BDS;
  let brcc32 = path.join(bds, 'bin', 'brcc32.exe');
  if (!fs.existsSync(brcc32)) {
    const where = spawnSync('where.exe', ['brcc32'], { encoding: 'utf8' });
    brcc32 = where.status === 0 ? (where.stdout.split(/\r?\n/).find(Boolean) || '') : '';
  }
  return { dcc64, bds, brcc32 };
}

// 命名空间声明文件：default 行给无 .dproj 工程的缺省 -NS，其余每行给单个工程补命名空间。
// fail-closed 与 readManifest 同调：读不到、无 default 行、空值、多行 default 一律 EXIT=2，
// 「声明文件写坏了」绝不能退化成「安静地少给几个命名空间然后报红/报绿都不对」。
function readNamespaceContract(abs) {
  let txt;
  try {
    txt = fs.readFileSync(abs, 'utf8');
  } catch (e) {
    failScan(`命名空间声明读不到：${abs}（${e.code || e.message}）`);
  }
  let base = null;
  const byProject = new Map();
  for (const raw of txt.split(/\r?\n/)) {
    const line = raw.replace(/#.*$/, '').trim();
    if (!line) continue;
    const sep = line.indexOf('=');
    if (sep < 0) failScan(`命名空间声明行缺 '='：${abs} → ${line}`);
    const key = line.slice(0, sep).trim().toLowerCase();
    const value = line.slice(sep + 1).split(';').map(s => s.trim()).filter(Boolean).join(';');
    if (!value) failScan(`命名空间声明等号后为空：${abs} → ${line}`);
    if (key === 'default') {
      if (base !== null) failScan(`命名空间声明有多行 default：${abs}`);
      base = value;
      continue;
    }
    byProject.set(line.slice(0, sep).trim().split(path.sep).join('/').toLowerCase(), value);
  }
  if (base === null) failScan(`命名空间声明没有 default 行：${abs}`);
  return { base, byProject };
}

function buildDefaultEnv(root, bds, outRoot) {
  const ns = readNamespaceContract(NS_CONTRACT);
  const dirs = UNIT_DIRS.map(d => path.resolve(root, d));
  // 与 compile_packages_win64.ps1 的 $LibPaths 同构：RTL/VCL 的 .dcu 在这里，缺了它们会把好工程误判成 F2613。
  dirs.push(path.join(bds, 'lib', 'Win64', 'release'), path.join(bds, 'lib', 'Win64', 'debug'), DUNITX_SOURCE);
  // 本轮包输出面：后面的包 requires 前面的包，dcc64 在单元/对象搜索路径上找 .dcp，缺了就会 F2613 假红。
  dirs.push(path.join(outRoot, 'dcp'));
  return {
    root,
    bds,
    searchPaths: dirs.join(';'),
    ns: ns.base,
    nsExtra: ns.byProject,
    nsExtraUsed: new Set(),
    scanFailures: 0,
    snapshotBefore: snapshotSourceDcus(root),
  };
}

// 从工程自己的 .dproj 取 DCC_UnitSearchPath / DCC_Namespace（全部配置取并集）：
// 取并集是为了让红只可能来自代码，而不是「门禁恰好挑了一个没配路径的配置」这种假红。
function projectEnv(root, rel, env, face) {
  const projDir = path.dirname(path.join(root, rel));
  const fileBase = path.basename(rel, face.ext);
  const dproj = path.join(projDir, fileBase + '.dproj');
  const warnings = [];
  const base = { cwd: projDir, warnings, projDir, fileBase };
  const extra = env.nsExtra.get(rel.toLowerCase());
  if (extra) env.nsExtraUsed.add(rel.toLowerCase());
  // 声明只补不减：允许工程补命名空间，不允许它反过来裁减缺省集——否则「声明」就成了缩面手段。
  // 无声明时原样返回，保证 -NS 串与外置前逐位相同。
  const mergeNs = (own) => {
    if (!extra) return own;
    return [...new Set(own.split(';').concat(extra.split(';')))].join(';');
  };
  if (!fs.existsSync(dproj)) {
    return { ...base, name: pkgName(root, rel), configTag: 'default', searchPaths: env.searchPaths, ns: mergeNs(env.ns) };
  }
  const xml = fs.readFileSync(dproj, 'utf8');
  const dirs = new Set();
  const namespaces = new Set();
  for (const m of xml.matchAll(/<DCC_UnitSearchPath>([\s\S]*?)<\/DCC_UnitSearchPath>/g)) {
    for (const raw of decodeXml(m[1]).split(';')) {
      const e = raw.trim();
      if (!e || /^\$\(DCC_UnitSearchPath\)$/i.test(e)) continue;
      if (e.includes('$(') && !/\$\((BDS|CDIR|SourceDir|OutputDir)\)/i.test(e)) {
        warnings.push(`  未展开的搜索路径变量（该工程的第三方依赖未随仓提供，变量原样保留）：${e}`);
        continue;
      }
      const expanded = e.replace(/\$\(BDS\)/gi, env.bds).replace(/\$\(CDIR\)|\$\(SourceDir\)/gi, projDir);
      const abs = path.resolve(projDir, expanded.replace(/\\/g, path.sep));
      // 构建产物目录不得进编译器搜索路径（WO-20261001-MC-MC2）。dproj 把本机构建输出目录声明进
      // DCC_UnitSearchPath（20+ 个 .dpk 声明 TestResults\dcp32/dcp64，DeepBaseCommerce.dproj
      // 还声明 TestResults\dcu32/dcu64），而本门把这些声明目录排在源码目录之前 ⇒ 机器上残留的
      // 陈旧 .dcu/.dcp 先于源码解析，把「接口早已搬迁」的旧声明带进制程作用域，编译结果由机器
      // 残留决定而不是由源码决定。坐实实例：9387222 把 SecureZeroMemory 两个重载从 Security.pas
      // 搬入 SecureMemory.pas 后，TestResults\dcp64\DeepBaseCore.dcp（9/14，搬迁前）仍带旧接口，
      // 19/25 个 dpk 在 Core\DeepBase.Security.DPAPI.pas(554) 报 E2251，而同源码隔离树 27/27 绿。
      // 这与本门自己的口径正相反（README §五：包产物重定向 + 每轮抹平，防的正是同一件事），
      // 声明目录成了从后门把陈旧产物放回来的入口，故按五门共用的目录名集整段剔除。
      // 只剔 dproj 声明目录：env.searchPaths 末尾的本轮 outRoot/dcp 必须留着，否则包间 requires 无从解析。
      if (isArtifactDir(root, abs)) continue;
      dirs.add(abs);
    }
  }
  for (const m of xml.matchAll(/<DCC_Namespace>([\s\S]*?)<\/DCC_Namespace>/g)) {
    for (const raw of decodeXml(m[1]).split(';')) {
      const e = raw.trim();
      if (e && !/^\$\(DCC_Namespace\)$/i.test(e)) namespaces.add(e);
    }
  }
  return {
    ...base,
    name: pkgName(root, rel),
    configTag: fileBase + '.dproj',
    searchPaths: [...dirs, env.searchPaths].join(';'),
    ns: mergeNs(namespaces.size ? [...namespaces].join(';') : env.ns),
  };
}

// dcc64 展开 {$R *.res} 时的 `*` 取的是【声明的包名】（.dpk）或工程名（.dpr），两者通常同名不同源：
// dclDeepBaseFMX 之类设计包的 requires 会把资源要成 DeepBaseFMX.res。按声明取，别按文件名猜。
function pkgName(root, rel) {
  const fallback = path.basename(rel, path.extname(rel));
  const ext = path.extname(rel).toLowerCase();
  const keyword = ext === '.dpk' ? 'package' : (ext === '.dpr' ? 'program' : '');
  if (!keyword) return fallback;
  try {
    const m = new RegExp('\\b' + keyword + '\\s+([A-Za-z_][\\w.]*)\\s*;', 'i')
      .exec(fs.readFileSync(path.join(root, rel), 'utf8'));
    if (m) return m[1];
  } catch { /* 读不到就退回文件名，真实红会由编译本身暴露 */ }
  return fallback;
}

function decodeXml(s) {
  return s.replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"').replace(/&apos;/g, "'").replace(/&#(\d+);/g, (_, c) => String.fromCharCode(Number(c))).replace(/&amp;/g, '&');
}

// ---- 单文件编译 ----
function compileOne(tools, root, rel, ctx, face, outRoot, buildConfig) {
  // dcc64 不会自己建嵌套输出目录（F2039 Could not create output file），每个工程的子目录先建出来。
  const sub = rel.split('/').slice(0, -1).join('_') || '_';
  const dcuOut = path.join(outRoot, 'dcu', face.key, sub);
  const exeOut = path.join(outRoot, 'exe', sub);
  fs.mkdirSync(dcuOut, { recursive: true });
  fs.mkdirSync(exeOut, { recursive: true });

  const src = fs.readFileSync(path.join(root, rel), 'utf8');
  const resInfo = ensureProjectRes(tools, root, src, ctx, outRoot);

  const args = ['-Q', '-B'];
  // debug 才注入 -DDEBUG（位置与改前一致：紧跟 -B）；release 不定义它。-B 两种配置都保留。
  if (buildConfig !== 'release') args.push('-DDEBUG');
  args.push('-U' + ctx.searchPaths, '-NS' + ctx.ns, '-N0' + dcuOut);
  if (face.key === 'dpk') {
    // 包输出必须重定向：不指定 -LN/-LE 时 dcc64 把 .dcp/.bpl 落在 .dpk 自己的目录里，脏工作树，
    // 而且下一轮会被当成「已解析的依赖」，把真断裂掩成假绿。
    const dcpOut = path.join(outRoot, 'dcp'), bplOut = path.join(outRoot, 'bpl');
    fs.mkdirSync(dcpOut, { recursive: true });
    fs.mkdirSync(bplOut, { recursive: true });
    args.push('-O' + ctx.searchPaths, '-LN' + dcpOut, '-LE' + bplOut);
  } else {
    args.push('-E' + exeOut);
  }
  args.push(path.join(root, rel));

  const r = spawnSync(tools.dcc64, args, {
    cwd: ctx.cwd,
    encoding: 'utf8',
    maxBuffer: 32 * 1024 * 1024,
    timeout: 10 * 60 * 1000,
  });
  const out = (r.stdout || '') + (r.stderr || '');
  const firstError = firstErrorLine(out) || (r.error ? 'spawn 失败: ' + r.error.message : '');
  return {
    exit: r.status === null ? (r.signal ? 124 : 1) : r.status,
    firstError,
    killed: !!r.signal,
    resGenerated: resInfo.made > 0,
    resPlaceholder: resInfo.placeholder,
    resSource: resInfo.source,
    codes: parseNoise(out),
  };
}

// `{$R *.res}` 的 `*` 取工程/包名。同名 tracked .rc 才是资源链真源。没有 .rc 时仍补空占位，
// 让失败停留在「占位」而不是 E1026；RES_PLACEHOLDER>0 在汇总处单独判红，不能和 EXIT=0 共存。
function ensureProjectRes(tools, root, src, ctx, outRoot) {
  const none = { made: 0, placeholder: 0, source: 'none' };
  const refs = [...src.matchAll(/\{\$R\s+([^}\s]+)\}/gi)]
    .map(m => m[1])
    .filter(t => /\.(res|otares)$/i.test(t));
  if (refs.length === 0) return none;
  if (!tools.brcc32) {
    for (const t of refs) ctx.warnings.push('  缺 brcc32.exe：无法补生成 ' + t + '（E1026 属环境缺失，非代码断裂）');
    return { made: 0, placeholder: refs.length, source: 'placeholder' };
  }
  let made = 0;
  let placeholder = 0;
  let fromRc = 0;
  const workTree = isGitWorkTree(root);
  for (const ref of refs) {
    const ext = ref.replace(/^.*?(\.\w+)$/, '$1').toLowerCase();
    // `*` 展开成 program/package 声明名。DeepPublisher.dpr 的声明是 UniPublisher，
    // 跟踪的 .rc 仍用工程文件名，两边都要认，否则真源编进了编译器不读的文件。
    const fileName = ref.startsWith('*') ? ctx.name + ext : ref.replace(/^\*\./, ctx.name + '.');
    const target = path.join(ctx.projDir, fileName);
    const declaredRc = fileName.replace(/\.(res|otares)$/i, '.rc');
    const rcNames = [declaredRc];
    const stemRc = ctx.fileBase + '.rc';
    if (stemRc.toLowerCase() !== declaredRc.toLowerCase()) rcNames.push(stemRc);
    let trackedRc = '';
    let rcName = declaredRc;
    for (const candidate of rcNames) {
      const rcAbs = path.join(ctx.projDir, candidate);
      const rcRel = path.relative(root, rcAbs).split(path.sep).join('/');
      const hit = projectRcSource(root, rcAbs, rcRel, workTree);
      if (hit) { trackedRc = hit; rcName = candidate; break; }
    }
    if (!trackedRc) {
      // 无真源：已有的 .res 可能是上次的 32 字节占位，不能据此宣称资源链已验证。
      placeholder++;
      if (fs.existsSync(target)) continue;
      const scratch = path.join(outRoot, 'res');
      fs.mkdirSync(scratch, { recursive: true });
      const rc = path.join(scratch, ctx.fileBase + ext + '.rc');
      fs.writeFileSync(rc, '// 门禁补生成的空资源件（等价于 IDE 新建工程时的 <project>.res 占位）\r\n', 'utf8');
      const r = spawnBrcc(tools, ctx.projDir, fileName, rc);
      if (r.status !== 0 || !fs.existsSync(target)) {
        ctx.warnings.push('  brcc32 生成 ' + fileName + ' 失败 EXIT=' + r.status + '：' + ((r.stdout || '') + (r.stderr || '')).trim().split(/\r?\n/).filter(Boolean).pop());
        continue;
      }
      made++;
      continue;
    }
    // 有 tracked .rc 就覆盖生成，避免磁盘上残留的空占位挡住真源。
    // brcc32 把 -fo 参数里的盘符冒号吃掉，绝对路径会编出 32 字节空资源，所以参数必须相对 cwd。
    const r = spawnBrcc(tools, ctx.projDir, fileName, trackedRc, { tracked: true });
    if (r.status !== 0 || !fs.existsSync(target)) {
      ctx.warnings.push('  brcc32 编译 ' + rcName + ' 失败 EXIT=' + r.status + '：' + ((r.stdout || '') + (r.stderr || '')).trim().split(/\r?\n/).filter(Boolean).pop());
      placeholder++;
      continue;
    }
    if (fs.statSync(target).size <= 32) {
      // 空资源头是 32 字节。brcc32 读不到 .rc 时仍 EXIT=0，不能把空文件当成真源。
      placeholder++;
      ctx.warnings.push('  brcc32 产出的 ' + fileName + ' 只有空资源大小，资源链未验证');
      continue;
    }
    fromRc++;
    made++;
  }
  const source = fromRc > 0 && placeholder === 0 ? 'rc' : (placeholder > 0 ? 'placeholder' : 'none');
  return { made, placeholder, source };
}

function pathHasDotTmpSegment(abs) {
  return String(abs).split(/[\\/]/).some(seg => seg.toLowerCase() === '.tmp');
}

// brcc32 5.40 把目录段 `.tmp` 当成自己的临时后缀：cwd 或 .rc 落在这种目录下时
// 仍 EXIT=0，但写出 32 字节空资源。tracked 真源会被上面的尺寸守卫记成占位，
// 样本仓若建在主仓 .tmp 里就假红。改道到不含该段的临时目录再把 .res 拷回。
function spawnBrcc(tools, cwd, outName, rcPath, opts) {
  const rcArg = path.isAbsolute(rcPath) ? path.relative(cwd, rcPath) : rcPath;
  const rcAbs = path.resolve(cwd, rcArg);
  const outAbs = path.resolve(cwd, outName);
  if (opts && opts.tracked && (pathHasDotTmpSegment(cwd) || pathHasDotTmpSegment(rcAbs))) {
    return spawnBrccAwayFromDotTmp(tools, rcAbs, outAbs);
  }
  return spawnSync(tools.brcc32, ['-fo' + outName, rcArg], { cwd, encoding: 'utf8' });
}

function brccStageDir() {
  const local = process.env.LOCALAPPDATA ? path.join(process.env.LOCALAPPDATA, 'Temp') : '';
  const seen = new Set();
  for (const c of [os.tmpdir(), process.env.TEMP || '', process.env.TMP || '', local]) {
    if (!c || pathHasDotTmpSegment(c)) continue;
    const key = c.toLowerCase();
    if (seen.has(key)) continue;
    seen.add(key);
    try {
      fs.mkdirSync(c, { recursive: true });
      return fs.mkdtempSync(path.join(c, 'deepbase-brcc-'));
    } catch { /* 不可写或本身含 .tmp，换下一个 */ }
  }
  return '';
}

function spawnBrccAwayFromDotTmp(tools, rcAbs, outAbs) {
  const stage = brccStageDir();
  if (!stage) {
    const anchor = `TMP=${process.env.TMP || ''} TEMP=${process.env.TEMP || ''} TMPDIR=${process.env.TMPDIR || ''} os.tmpdir=${os.tmpdir()}`;
    return { status: 1, stdout: '', stderr: `brcc32 在路径段 .tmp 下会写出 32 字节空资源且 EXIT=0；没有不含 .tmp 的可写临时目录可改道（${anchor}）` };
  }
  try {
    const rcName = path.basename(rcAbs);
    const outName = path.basename(outAbs);
    fs.copyFileSync(rcAbs, path.join(stage, rcName));
    const r = spawnSync(tools.brcc32, ['-fo' + outName, rcName], { cwd: stage, encoding: 'utf8' });
    const stagedOut = path.join(stage, outName);
    if (r.status === 0 && fs.existsSync(stagedOut)) fs.copyFileSync(stagedOut, outAbs);
    return r;
  } finally {
    fs.rmSync(stage, { recursive: true, force: true });
  }
}

function isGitWorkTree(root) {
  const r = spawnSync('git', ['-C', root, 'rev-parse', '--is-inside-work-tree'], { encoding: 'utf8' });
  return r.status === 0 && r.stdout.trim() === 'true';
}

// 工作树里只认 git 已跟踪的同名 .rc。归档检出没有 .git，文件能出现在工程目录里就是当时的跟踪内容。
function projectRcSource(root, rcAbs, rcRel, workTree) {
  if (!fs.existsSync(rcAbs)) return '';
  if (!workTree) return rcAbs;
  const listed = spawnSync('git', ['-C', root, '-c', 'core.quotePath=false', 'ls-files', '-z', '--', rcRel], { encoding: 'utf8' });
  if (listed.status !== 0) return '';
  const hit = listed.stdout.split('\0').filter(Boolean);
  return hit.includes(rcRel) ? rcAbs : '';
}

function firstErrorLine(out) {
  for (const line of out.split(/\r?\n/)) {
    if (/(?:^|\s)(?:Fatal|Error):/.test(line)) return line.trim();
  }
  return '';
}

// ---- BUG-285：只清【本次编译新落进源目录】的 .dcu，已存在的（含被跟踪的）一律不动 ----
function snapshotSourceDcus(root) {
  const seen = new Set();
  for (const d of SOURCE_DIRS) collect(path.join(root, d), '.dcu', seen);
  return seen;
}

function collect(dir, ext, acc) {
  let entries;
  try { entries = fs.readdirSync(dir, { withFileTypes: true }); } catch { return; }
  for (const e of entries) {
    const abs = path.join(dir, e.name);
    if (e.isDirectory()) { if (!BUILD_ARTIFACT_DIRS.has(e.name)) collect(abs, ext, acc); }
    else if (e.name.toLowerCase().endsWith(ext)) acc.add(abs);
  }
}

function cleanSourceDcus(root, before) {
  const now = new Set();
  for (const d of SOURCE_DIRS) collect(path.join(root, d), '.dcu', now);
  let n = 0;
  for (const f of now) {
    if (before.has(f)) continue;
    try { fs.unlinkSync(f); n++; } catch { /* 删不掉不影响判定，已在计数中体现 */ }
  }
  return n;
}

if (require.main === module) {
  // 同步清锁：main() 各处 process.exit 都会触发 exit 事件，锁不会残留。
  process.on('exit', releaseGateLock);
  main();
}

module.exports = { main, parseNoise, sumCodes, compareAgainstBaseline, compareNoise };
