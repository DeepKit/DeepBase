# DeepBase 技术债登记

> 本文件只登记**范围外**发现的问题：本次任务不修，但必须留证。
> 登记规则见 `AGENTS.md`「改动纪律 / 覆盖条款」：只清理本次改动直接产生的无效代码，
> 范围外的规范问题记录到本文件，不改代码。
> 修复请另开工单，不要在本文件里顺手改。

## DEBT-20261127-OBJECTPOOL-TRYACQUIRE 全量套件在 ObjectPool 挂死

- **对象**：`Tests/Test.DeepBase.ObjectPool.pas:636`（`TTestAdvancedObjectPool.Test_TryAcquire_Failure`）。
- **现象**：2026-11-27 23:00 全量无过滤运行在此用例挂死（进程 `Responding=False`、CPU 876s、日志停止推进），被迫终止；终止前 3438 项通过、0 项 errored。
- **归因**：`TObjectPool<T>.TryAcquire` 原实现使用墙钟 `Now`/`MilliSecondsBetween` 测超时且对 `ATimeoutMs - LElapsedMs <= 0` 缺少下溢守卫（可转 `Cardinal` 变成 `INFINITE`），`Destroy` 置位 `FShutdown` 时亦未唤醒 `FAvailable`；同时 `Test_TryAcquire_Failure` 未覆写 `TPoolConfig.Default.AcquireTimeoutMs`（默认 `30000ms`），每次全量运行干等 30 秒。
- **结论文（WO-20261204-OPT / WP-OPT-2）**：`Core/DeepBase.ObjectPool.pas` 改用 `TStopwatch` 单调计时源、加 `LRemainingMs <= 0` 与 `FShutdown` 守卫、`Destroy` 唤醒 `FAvailable`；`Tests/Test.DeepBase.ObjectPool.pas` 为 `Test_TryAcquire_Failure` 设置 `150ms` 超时并补充零/负超时立即返回与并发释放唤醒单测。
- **状态**：CLOSED（WO-20261204-OPT / WP-OPT-2）。

## DEBT-20261026-D6-003 环境资格在同一天内两次运行间翻转

- **发现**：WO-20261026-HB-开发乙-UISHELL-R4-D6 收尾复跑时。
- **现象**：同一 Win64 探针二进制（PE machine = x64，SHA256 `9AC5C066…`），
  同一天内两次正常轮得到不同分层：
  - 18:07 轮：`measured frame quantum=16643 us`，`P0-ENV-01` **PASS**，
    `stratum=QUALIFIED_ACCEPTANCE`，`TOTAL=275 FAIL=2`（仅 `P2-03-07`、`P3-11-06`）。
  - 21:13 轮：`P0-ENV-01` **FAIL**，`TOTAL=271 FAIL=1`，两条性能断言转 BLOCKED。
- **归因**：不是产品回归（二进制与源码均未变），是本机合成管线的帧量子在两次运行间
  跨过了 16.7 ms 判据。DWM 报 60 Hz、`qpcRefreshPeriod=166666`（16.67 ms），
  但 `DwmFlush` 实测中位数在 16.6 ms 与 42 ms 之间波动。
- **影响**：presented 性能断言（16.7 ms）的终裁依赖一个本身不稳定的环境资格，
  因此该项只能在 H5 的专用时段裁定，不能在任意时刻的运行里下结论。
- **下一步**：H5 轮次需连续多次采样帧量子并记录分布，不能只取一次中位数；
  若分布跨判据，则该时段的性能结论必须判 BLOCKED 而不是取最好值。

## DEBT-20261026-D6-001 外部 UIA 宿主二进制不可稳定复现（未闭合）

- **发现**：WO-20261026-HB-开发乙-UISHELL-R4-D6 闭合 D6-4 时。
- **现象**：`UIShell.ExternalUiaClient.exe` 的 `F-UIA-02` 报"宿主未在超时内 READY"；
  直接运行宿主 exit `3221225477`（`0xC0000005`），输出停在 `TForm.CreateNew(nil)` 之前。
- **一次成功记录**：以 HEAD 原版源码重建宿主与客户端后，外部 UIA 客户端达到
  **`TOTAL=18 FAIL=0`、exit=0**（证据 `ci-logs/…/r4-d6-build/uia-run11/`）。
  同一次之后用**同一份 pristine 源码**重建，立即转为必崩。
- **已逐一否证的七类假说**：
  1. 编辑工具剥离 BOM 致注释乱码破坏代码 —— 还原 HEAD 原版 + 补 BOM 后仍崩。
  2. `CreateGridProvider` 调用时机 —— 移到 `F.Show` 后崩点前移到 `F.Show`；移回则崩在 provider。
  3. 客户端传给宿主的 stdin 句柄失效 —— 改为显式 `NUL` 设备后仍崩。
  4. `%TEMP%` 空 stdin 临时文件 / PATH 缺 BPL —— 预创建 stop 文件、bpl64 入 PATH 均仍崩。
  5. 他线脏文件 —— 13 个文件 stash 成 HEAD 后重跑仍崩。
  6. DCU 缓存污染 —— 清空输出目录全量重建后仍崩。
  7. 工作区路径差异 —— 在 linked worktree 内跑同样崩。
- **当前判断**：崩因在**构建产物本身的不确定性**（同一源码两次构建产出行为不同的二进制），
  不在本单可改的源码。**未修改任何产品源码**——两个 `.dpr` 最终与 HEAD 零差异。
- **下一步**：需在编译器侧定位。建议对两次构建的 `.dcu`/`.exe` 做逐字节 diff，
  并对崩现场用 madExcept 或 WER 取调用栈；若两次二进制确有差异，则问题在
  dcc64 的构建可复现性，应单开工单并附两次二进制的哈希。
- **影响面**：仅"独立进程 + 外部 UIA 客户端"链路。同源二进制内 UIA 覆盖稳定通过
  （`P1-10-04..08`、`P4-12-08..11` 共 17 项）。

## DEBT-20261026-D6-002 DUnitX 多 fixture `--run:` 过滤串使进程访问违例（根因已确认）

- **发现**：WO-20261026-HB-开发乙-UISHELL-R4-D6 闭合 D6-5.3 时。
- **根因（已 100% 复现，与产品源码、工作区、平台均无关）**：
  DUnitX 收到**逗号分隔的多 fixture** `--run:` 过滤串时立即 `0xC0000005`。
  实测 `TestResults\build\DeepBaseTests.exe`（49 MB，4625 个 fixture）：
  - `--run:Test.DeepBase.HB.Suite` → **37/37 PASS，exit=0**
  - `--run:` 后接 232 字符的九个逗号分隔 fixture → **`0xC0000005`，一个测试都没跑**
  - 不带任何过滤直接跑全集 → **4625 个测试跑完**，`Tests Found: 4625 / Passed: 4240 /
    Failed: 8 / Errored: 373`，exit=1（有失败但无崩溃）
  ⇒ 崩的是**过滤串解析**，不是被测代码。`Scripts/run_tests.ps1` 的
  `Resolve-ModuleRunFilter` 会把一个模块别名展开成全部 fixture 再拼成一条
  逗号分隔串，因此 `-Module HB` 必崩；而 `-Run <单个fixture>` 与全集直跑都正常。
- **此前误判的修正**：曾据"干净 linked worktree 的 HB 段 105/105"推断崩溃源自主工作区
  未提交内容。该推断**不成立**——反向实验（把 13 个他线脏文件 stash 成 HEAD 版本后
  在主工作区跑 HB 段）**仍然崩**。两次结果的差异只来自 `-Run` 传参形态不同
  （unit 名 vs fixture 名走的是 `Resolve-ModuleRunFilter` 的不同分支）。
- **规避**：`Scripts/r4d6_dunitx_fixtures.ps1` 改为**每个 fixture 一个独立进程**
  跑，再并集结果，既覆盖全部 fixture 又不触发该缺陷。
- **结论文（WO-20261204-OPT / WP-OPT-5）**：`Scripts/run_tests.ps1` 的 `Run-TestProject` 已在检测到多 fixture 逗号过滤串时自动拆分为单 fixture 隔离进程顺序执行，并将各子进程 NUnit XML 汇总合并写入目标 XML（保留全部零错/零失败/最小用例数门禁），`-Module <别名>`、`-FromUnit`、`-FromGitChanged` 与逗号 `-Run` 均恢复可用（DUnitX 自身多过滤串 AV 已被 runner 层彻底屏蔽）。
- **状态**：CLOSED（WO-20261204-OPT / WP-OPT-5；测试运行器侧已彻底修复 `-Module` 与多 fixture 过滤可用性）。

## DEBT-20261108-S20-009 缺 tracked `.rc` 时编译门禁仍 `EXIT=0`（路线 B 反向假绿缺口）

- **来源**：S20 A-4 路线 B 冻结态留证（第三方仓 `9aa057b0b802d2a102a1333e9012376202dc9ade`
  的可逆反例）。按 `CodeReview/20261109-AUDIT-主控-MC3-S20-A4路线B冻结态留证审核.md` R-2，
  由 S22 唯一写入者按 `git show 9aa057b` + 反例日志自建债条；第三仓**继续冻结**、不进交付面、
  不计入验收计数。
- **真跑反例（非推断）**：临时移开 `Tools/UniPublisher/UniPublisher.rc` 后执行
  `node 09_工程脚本/build-gate/check_build.js --dpr Tools/UniPublisher/DeepPublisher.dpr --config release`
  ⇒ `BUILD_EXIT=0 RES_SOURCE=placeholder RES_PLACEHOLDER=1`、
  `占位资源工程=1 资源预生成=7`、`GATE_EXIT=0`；恢复 `.rc` 后 `cmp` 逐字节一致，
  再跑 ⇒ `RES_SOURCE=rc RES_PLACEHOLDER=0`。即：门禁**如实标出占位，但最终 EXIT 仍为 0**。
- **反例索引（绝对路径，只读）**：
  `D:\_Progs\02Business\DeepBase\.tmp\mc3-s20b\ci-logs\WO-20261106-MC3\s20b\meta\res-negative.log`
  （原始 stdout 原件）；载体提交 `9aa057b`（第三仓 HEAD，冻结）；
  `D:\_Progs\02Business\DeepBase\.tmp\mc3-s20b\ci-logs\WO-20261106-MC3\s20b\s20b-incremental.patch`
  **不含**本债条（主控审核 §1 `grep` = 0），故不可按 patch 移植。
- **根因与适用面限定**：反例所属树 `9aa057b` 的 `09_工程脚本/build-gate/check_build.js`
  （sha256 `45a6d90bbd481bc6d8fcf4e53bef3894a7c0a97f945ed58835fe8e7b653a5bbb`，1048 行）
  `:207` 对 `resPlaceholder > 0` 只打日志、`:239` 附近最终 EXIT 只看 `failed > 0`；
  `resPlaceholder()` 自设 `ok: true`。**主树 HEAD `caeeec8c` 的 `check_build.js`**
  （sha256 `65070d1c7ab6681bbb1c521ece00699527954773de7659838dad5269dd451cfa`，771 行）
  **不含该资源计数面**，上述行号与结论不可等价套用到主树；主树门禁现状需另单核对。
- **为什么不修**：`CodeReview/20261108-AUDIT-主控-MC3-S20-A2审核与双写入者路线裁定.md` §4①
  与 S22 工单 §22.3 均明令「不得把门禁改成 `RES_BROKEN` 口径」。路线 B 的合规解法是
  tracked `.rc` 入库（资源预生成面无占位），不是改判红条件。S22 **未改任何门禁脚本**。
- **仍待主控裁决**：是否另开工单让 `RES_PLACEHOLDER>0` 直接判红。在此之前，任何报告不得把
  该反例写成「门禁已判红」，只能写「门禁如实标出占位，但 EXIT 仍为 0」。
- **后续单**：见 `docs/ui/work-orders/WO-20261106-MC3-主控-S22冻结收口与W3判据重钉-开发乙.md`
  §22.4；本条不修、不解冻第三仓、不新建 `s20b-*.patch` / bundle。

## DEBT-20261108-S20-009 状态更新（S22 唯一写入者追加，2026-11-09；只加不改）

- 主控已于 09:22 裁决：唯一生效单
  `docs/ui/work-orders/WO-20261106-MC3-主控-S22冻结收口与W3判据重钉-开发乙.md` §22.7
  把「占位资源并入最终红条件」列为本单 P1，并据实测把适用面扩到**交付候选**
  `70ed1154`（该树门禁 1073 行，缺 tracked `.rc` 时同样 `EXIT=0`）。
  上文「仍待主控裁决」「S22 未改任何门禁脚本」两句自本节起失效；按只加不改原则保留原文，不删不改写。
- 本节实际执行（产品树内，不碰主树）：`.tmp/s20-r2` @ `c25c1f5a`，
  `09_工程脚本/build-gate/check_build.js` 最终红条件改为
  `failed > 0 ∨ resPlaceholder > 0`，错误信息逐件点名工程与缺失 tracked `.rc`；
  `--emit-baseline` 同步 fail-closed。**未**引入 `RES_BROKEN` 兼容态（把占位判红是收紧，不是放宽）、
  **未**改 `noise-baseline.json`、**未**新增 skip 目录；主树 771 行门禁仍未改。
- 真跑证据（绝对路径，原文入档）：
  `D:/_Progs/02Business/DeepBase/ci-logs/WO-20261106-MC3/s22/s22-p1-r1-before-missing.txt`
  （改前：缺 `.rc` ⇒ `EXIT=0 RES_PLACEHOLDER=1`）；
  `D:/_Progs/02Business/DeepBase/ci-logs/WO-20261106-MC3/s22/s22-p1-r3-after-missing.txt`
  （改后：`EXIT=1` 且点名工程与缺失 `.rc`）；
  `D:/_Progs/02Business/DeepBase/ci-logs/WO-20261106-MC3/s22/s22-p1-r4-after-restored.txt`
  （放回 `.rc` ⇒ `EXIT=0`，`.rc` sha256 前后逐字节相同）。
- 本条仍不修改主树门禁；第三仓继续冻结、不新建 `s20b-*.patch` / bundle。

## DEBT-20261109-S23-A2-001 §22.7 红条件修复未进发布面（S23 §23-A A-2 路线 T · 产品干预 / 未闭合）

- **定级与状态**：P1 / OPEN「未进发布面」；生产 `NO-GO` 维持。本条由 S23 唯一写入者
  （开发乙 / S22 主通道）按 `WO-20261106-MC3-主控-S23夹具适配与D4重定-开发乙.md`
  §23-A A-2 **路线 T** 书面登记，只加不改、不改写上文任何历史段。
- **三版门禁实测（本轮独立复核）**：
  master（`e498a893`）`09_工程脚本/build-gate/check_build.js` = 771 行 /
  `65070d1c7ab6681bbb1c521ece00699527954773de7659838dad5269dd451cfa`，
  **无资源计数面**；`70ed1154`（S21 既定交付候选）1073 行 / `7609995d…`，
  `resPlaceholder > 0` 仅日志不判红；产品树 `81147345` 1096 行 / `44f4a726…`
  （S23 A-2 告警失真修正后 1107 行 / `4596b56d9cf2fee72ac66c5304769cec029ce2292d4eabc12426bbe96cc4a53c`）
  才把 `failed > 0 ∨ resPlaceholder > 0` 真正判红。主仓 `wo/WO-20261106-MC3-s21-rebased`
  顶端为 `70ed1154`（**另一 lineage**），不得强推覆盖。
- **转出落点（路线 T）**：转出标识 `TRANSFER-20261109-S23-A2-01`。
  **另立单号与承接人均由主控派发**：本通道无派单权、不自任承接人、不代写主控工单；
  建议编号段 `WO-20261106-MC3-主控-S24-门禁发布面承接`（待主控确认后方可生效）。
  在单号/承接人/合并路径与时刻由主控书面确认之前，该修复**只在产品树**，
  master 与既定交付候选 `70ed1154` 均未获得，**未进发布面**。
- **禁止表述**：本条及 S23 送审报告均不得写「门禁已修」「全库资源链收口」
  「§22.7 已 PASS 即已交付」；红条件本身不回改、不引入 `RES_BROKEN` 兼容态、
  不改 `noise-baseline.json`、不新增 skip 目录。负向样本只在 `.tmp/` 跑。
- **A-2 告警失真已修（仅产品树）**：`reportResPlaceholders` 不再按
  `basename(dpr,'.dpr') + '.rc'` 猜 `DeepPublisher.rc`，改为向 git 索引查该目录真实
  tracked `*.rc` 并逐件点名；真跑负向样本 `EXIT=1` 且点名
  `Tools/UniPublisher/UniPublisher.rc`，正向对照 `EXIT=0`、`.rc` 原位 sha256 前后一致。
  原件：`D:/_Progs/02Business/DeepBase/ci-logs/WO-20261106-MC3/s23/s23-a2-negative.stdout.txt`
  与 `s23-a2-positive.stdout.txt`。

## DEBT-20261109-S23-A6-001 master `TKeyManager.SetInstance` 无守卫敞口（P0 安全洞 / 产品干预）

- **定级**：**P0 安全洞 / 产品干预**；状态 `发布面前置（未闭合）`；生产 `NO-GO` 维持，
  本单**不要求合入 master**，合入属发布决策、由主控裁定。
- **独立复核事实（2026-11-09，主树 HEAD `e498a893`）**：
  `Core/DeepBase.KeyManager.pas` blob = `4ff65ef2c389e5902d06b01dd49b622c78b53a9f`；
  全文 `IFDEF` / `IFNDEF` / `InstallInstance` / `FInstanceInstalled` / `IsInstalled` /
  `RequireAbsoluteStorePath` / `EnsureUnlocked` **命中均为 0**；
  `SetInstance` 声明 `:226` 为 public、实现 `:914` 起仅加锁无守卫，另有 `:289` 现存调用；
  主树门禁 `09_工程脚本/build-gate/check_build.js:675` 恒 `-DDEBUG`，
  全门禁目录 `-DRELEASE` 命中 0。
- **后果与适用面**：master 存在**无守卫的全局密钥源替换入口**；
  S22 W-4「Release 缺符号」判词**仅适用于候选树 `70ed1154` / `81147345`**（该两树以
  `{$IFDEF DEBUG}` 包住 `SetInstance` 等测试缝），**在 master 不成立**。
  不得把本条降格为「S23 债候选」或「DEBUG 面残留」。
- **报告要求**：S23 送审报告单列一节「发布面前置（未闭合）」，写明本敞口、
  W-4 判词适用面限定、以及「合入 master 属发布决策，`NO-GO` 维持，本单不要求合入」。

## DEBT-20261109-S24-W2-001 候选树 `TKeyManager.SetInstance` 装配授权守卫（P0 安全洞 / 产品干预 / 发布面前置）

- **定级**：**P0 安全洞 / 产品干预**；状态 `发布面前置（未闭合）`；生产 `NO-GO` 维持。
  本条**不要求、不得合入 master**；合入属发布决策，由主控裁定。本条只追加，不改写
  `DEBT-20261109-S23-A2-001` / `DEBT-20261109-S23-A6-001` 任何历史段。
- **本次开发物**：候选树 `.tmp/s20-r2` 加性子提交链
  `81147345 → 7ecaec44 → f8ac24fa → d92a0703`
  （终态 `d92a07039bea55a61d579fd6d3ef3404b3015e74`），快进 `refs/audit/mc3-s24-gate`；
  候选侧 3 文件：`Core/DeepBase.KeyManager.pas`（+65 −3）、
  `Tests/Test.DeepBase.ConfigRegistrarDefaultMode.pas`、`Tools/UnlockRoundTrip/UnlockRoundTrip.dpr`
  （5 处既有 DEBUG 直接 `SetInstance` 收敛到唯一受控入口 `SetKeyManager`）。DEBUG 面 `TKeyManager.SetInstance` 在替换
  `FInstance` 前校验单用途线程票据 +
  `TKeyManagerInstallAuthority.Covers('keymanager.instance.replace')`，无授权抛
  `EKeyManagerException` 且 `FInstance` 不变；RELEASE 面整套测试缝由 `{$IFDEF DEBUG}`
  编译期消除。禁兼容层 / 开关 / fallback；空 Scope、空查询、错 Scope 一律 fail-closed。
- **实测锚点（2026-11-09 16:06–16:25 +0800）**：DEBUG 编译 `EXIT=0`、正反例 probe
  `EXIT=0`，负向 `NEGATIVE_SETINSTANCE=REJECTED` / `FINSTANCE_UNCHANGED=True`；
  既有调用点所在工具 `UnlockRoundTrip.dpr` 与夹具单元
  `Test.DeepBase.ConfigRegistrarDefaultMode.pas` DEBUG 编译各 `EXIT=0`；
  RELEASE 编译 `EXIT=0`，`DeepBase.KeyManager.dcu` 与 probe `.exe` 中
  `SetInstance` / `SetKeyManager` / `TKeyManagerInstallAuthority` / 授权 Scope 字面量
  **各 0 命中**（DEBUG 同类文件命中 >0 作对照）。原件：
  `D:/_Progs/02Business/DeepBase/ci-logs/WO-20261106-MC3/s24/s24-w2-*.txt`。
- **适用面与边界**：守卫只在候选树；master `Core/DeepBase.KeyManager.pas:226` 仍是
  无条件 public `SetInstance`、master 门禁 `:675` 恒 `-DDEBUG` ⇒ **master 敞口未闭合**。
  `refs/heads/audit/mc3-s24-gate` 仍停在 `7ecaec44`（与 `refs/audit/mc3-s24-gate` 同名后缀，
  双 ref 错配）；`s24-f3-carrier.bundle` 只含 `7ecaec44`，不含 `f8ac24fa` / `d92a0703`，按 §24.6-B B-1
  未重出第二套载体，完整 W-2 载体覆盖待主控裁定。
  **主控 2026-11-09 22:06 实测补注（只澄清、不改写上文）**：
  `git reflog show refs/heads/audit/mc3-s24-gate` = `d92a0703 … {2026-11-09 16:44:30}: branch: Reset to d92a0703`
  ⇒ 该 heads ref 已与 `refs/audit/mc3-s24-gate` 同指 `d92a0703`，`git branch -a --contains d92a0703` 现**非空**；
  上文「仍停在 `7ecaec44`」在本条入库时刻已不成立（ref 更新发生在 S24 报告冻结后 1 分钟，未回填）。
  双 ref 错配本身已消失；**bundle 覆盖缺口仍成立**，由 `WO-20261106-MC3-主控-S25-KM夹具全覆盖与F3载体补齐-开发乙.md` §25.2 承接。
  评审：`CodeReview/20261109-AUDIT-主控-MC3-S24验收结论与S25派单.md` §3.1。
- **出件**：`CodeReview/20261109-WO-20261106-MC3-开发乙-S24-请求审核报告.md`
  （`REQUEST_RULING`，通道不自报 PASS，验收由主控独立复算）。

## DEBT-20261112-MC3-1C-001 半装配宿主接线 24 件未交付

- **登记**：WO-20261112-MC3 阶段 1-C。这 24 件是工作树半装配（插入 `DeepBase.VCL.HB.SystemAppearance` / `THbSystemAppearance.MarkHostRunning`，或注释区误插），**不得计入任何 PASS**。
- **处置**：本单不提交、不重做宿主接线。需要该能力时由 D7 唯一写入者在 D7 工作树重做，随 D7 终态交付。清单以 `CodeReview/20261105-AUDIT-主控-工作树43件只读定性冻结清单.md` §二.1 为唯一列表。
- **本单允许的字节级例外**（不是宿主接线交付）：`Tools/UIShellGallery/HB.UIShellGallery.dpr` 只补回被剥离的 UTF-8 BOM；`Examples/AutoFixDemo/AutoFixDemo.dpr` 只还原注释区误插。其余 22 件字节未改。

## DEBT-20261112-MC3-1D-001 11 件实质改动无交付链（未提交 = 未交付）

- **对象**：`Features/*.pas` 3 件 + `VCL/*.pas` 8 件，列表见冻结清单 §二.3。
- **判定**：仓库内没有与这 11 件对应的工单 + 报告 + 原始日志交付链。本单不因「改动看起来对」提交它们。其中 5 件同时属于 BOM 剥离（见阶段 1-A），BOM 补回不构成功能交付。
- **状态**：维持冻结。

## DEBT-20261112-MC3 既有 8 条处置（只加不改上文）

- **D6-001** 外部 UIA：本单未复跑宿主。原条七类假说与「同一源码两次构建行为不同」仍是最近一次实证，不降级、不闭合。
- **D6-002** DUnitX 多 fixture `--run:` AV：根因在过滤串解析，本单不改 DUnitX、不把规避脚本写成修复。维持未闭合。
- **D6-003** 帧量子翻转：环境资格问题，本单没有新的 H5 采样。维持未闭合，不在任意时刻下性能结论。
- **S20-009 / S23-A2-001**：主树 `check_build.js` 现对无 tracked `.rc` 的 `{$R}` 打印 `RES_PLACEHOLDER=1` 且输出「资源链未验证」。阶段 2 明示保留占位、禁止把缺 `.rc` 的一批工程改成编译失败，因此 **EXIT 仍可以是 0**。这不是「已判红」。`failed > 0 ∨ resPlaceholder > 0` 的红条件仍未进发布面，S23-A2 维持未闭合。
- **S23-A6-001 / S24-W2-001**：守卫已在 master 工作树重做（`{$IFDEF DEBUG}` + 单用途票据 + `Covers`）。未提交，不自报闭合，生产 `NO-GO` 维持。合入 master 属阶段 4，本单不申请。
- **S24 载体覆盖**：不补第二套 bundle，不把候选树 `d92a0703` 快进到 master。主树敞口按 P0-3 重做，历史 bundle 缺口仍只覆盖到 `7ecaec44` 的事实不改写。

## DEBT-20261113-MC3-R1-5 11 件交付链判定表

- **索引**：`ci-logs/WO-20261113-MC3/r1-5-delivery-chain.tsv`。11 行全部判定「缺失」。逐行 diff 见同目录 `r1-5-diff-hunks.txt`。
- **本条不改上文**。这 11 件仍不提交。BOM 补回不是功能交付。

## DEBT-20261113-MC3-R1-2 占位资源判红

- **落地**：`ec2608f6` 起，`RES_PLACEHOLDER>0` 单独使编译门禁 `EXIT=1`，不再与 `EXIT=0` 共存。证据在 `ci-logs/WO-20261113-MC3/r1-2-negative-suite.log`。
- **不自报闭合**。S20-009 / S23-A2-001 是否闭合由主控验收裁定。上文「EXIT 仍可以是 0」是该段写入时的事实，本条不改写它。

## DEBT-20261113-MC3-D-08 权益消费

- **索引**：`Features/DeepBase.Commerce.Adapter.Supabase.pas` 的 `ConsumeEntitlement`；本单 `docs/ui/work-orders/WO-20261113-MC3-主控-全库优化收官大总单-开发乙.md` §4 D；原单 `docs/ui/work-orders/WO-20260921-AUDIT-Top20-08-Commerce权益消费收口.md`。
- **状态**：执行段 `67b0b682`。不自报闭合。

## DEBT-20261201-007-R1-001 全量包构建残留 Warning（非 B7/B8）

- **发现**：WO-20261201-007-R1 修完 E2200 与 B7/B8 后，`Scripts\build_packages_win64.ps1 -Profile All` 仍为 `error=0 warning=36`，门禁脚本判定 **passed**。
- **构成**（`CodeReview\20261201-WO-20261130-007-HB-证据\r1-build-all.log`）：W1033×22（包隐式导入）、W1050×5、W1073×5、W1024×2、W1035×2。样本含 `WindowMonitor`/`UIA.Engine`/`DeepBasePlatform.dpk` 隐式导入 / DeepAxis 外部单元等。
- **B7/B8 状态**：日志对 `EStackOverflow` / `RenderInfra` 有符号比较 **0 命中**；二者已消。
- **范围**：007-R1 只修包边界与点名两条 Warning，不扫库清 W1033 族。若 DeepPulse 001 的「严格 0 Warning」与本仓 package gate allowlist 不一致，另开清 Warning 单，不夹带本返修。
- **结论文（012 P5）**：唯一根因已清；`build_packages_win64.ps1 -Profile All` → `error=0 warning=0`；门禁改为 warning>0 即 FAIL。指针：`CodeReview\20261202-WO-20261202-012-HB-证据\_p5_warnings.md`。
- **状态**：CLOSED（WO-20261202-012）。

## DEBT-20261201-MASTER-001 全量 Unit 套件挂死，无法充当提交门禁

- **工单链**：WO-20261201-009 → 009-R1 → 010 → 010-R1。
- **现状指针**：
  - PBT CI 迭代：`Scripts\run_tests.ps1` 仅在测试子进程生命周期设置 `DEEPBASE_PBT_ITERS=8`（读端 `Tests\Test.DeepBase.Crypto.PBT.pas`）。
  - ManagedWorker Join：`Core\DeepBase.ManagedWorker.pas`（`TCoreThread.DoTerminate` 置 `DoneEvent`）；Scheduler 使用 ManagedWorker（`Core\DeepBase.Scheduler.pas`）。
  - 门禁：`Scripts\run_tests.ps1` 超时杀进程、禁并发、XML `failures/errors` 非 0 判 FAIL。
- **证据**：`CodeReview\20261201-WO-20261130-007-HB-证据\master-full-unit.log`。
- **状态**：CLOSED（009 关挂死；009-R1 关门禁假绿；010/010-R1 关 ManagedWorker 根因）。

## DEBT-20261201-009-001 全量 Unit 稳定失败 6 条（不属挂死）

- **发现**：WO-20261201-009 验收两轮 `failures=6` 集合一致（exit 仍为 0，见 009-002）。
- **集合**：
  - `ConfigRegistrarDefaultModeA214`×3（FreshStore / TamperedMode / ExplicitObserve）
  - `EHAI.Conformance` HBV001 FreeInputTextEntry
  - `HB.Font` NoHardcodedSegoeUI_InVclHBUnits
  - `HB.Suite` Waterfall_FlatMode_HidesLevelBadge
- **范围**：009 禁止改断言迁就；另单处理。
- **状态**：CLOSED（WO-20261201-010；`_disposition.md`）。

## DEBT-20261201-009-002 run_tests 在 DUnitX 仍报 Failed 时进程 exit=0

- **发现**：两轮全量 console `Tests Failed: 6`，但 `DeepBaseTests.exe` exit=0 → 脚本 Summary PASSED。
- **建议**：`Run-TestProject` 在 exit=0 时再读 XML `failures/errors`，非 0 则判 FAIL。
- **状态**：CLOSED（WO-20261201-009-R1；XML failures 门禁）。

## DEBT-20261201-009-003 Scheduler 再挂回 TManagedWorker（组件根因 + 全调用方）

- **发现**：B4 将 `TTaskScheduler` 定时器迁到 `TManagedWorker` 后，idle Start→Stop 无法在 Join 内退出；R1 无限 Join 使全量挂死。009 已恢复 `TThread.CreateAnonymousThread(TimerProc)+FShutdownEvent`（绕开，非根因）。
- **调用方**：除已撤出的 Scheduler 外，现有 Create 触达含 Feedback / MVVM / Resilience.Timeout / WorkerQueue / Browser.CDP / IntentClarification.LLMResilience / VCL.LLMChatFrame（及 FMX.LLMChatFrame）与组件自身；仅 Scheduler 实测复现，其余未验证。
- **建议 / 工单**：WO-20261201-010 B——先写复现用例、修组件、Scheduler 迁回；修复后逐个确认上述调用方是否有同类 idle Start→Stop 路径，有则各补用例。
- **状态**：CLOSED（WO-20261201-010 / 010-R1；`DoTerminate` 置 `DoneEvent` + Scheduler 迁回；`_caller_audit.md`）。

## DEBT-20261201-010-R1-001 WakeWord Start/Stop 句柄增长

- **发现**：全量上下文曾见进程句柄 1121→1125；010-R1 孤立样本曾走 SAPI Start=False 跳过路径。
- **结论文（011）**：非 CI 有效样本 ×20 全部 `START_OK=True` 且 `delta_settled=0` → **用例归因噪声**（未沉降的进程全局计数）。用例改为断言自有事件句柄 `OwnedEventHandleCount`，不再断言进程全局句柄数。
- **指针**：`CodeReview\20261202-WO-20261202-011-HB-证据\_wakeword_judgment.md`；`Tests\Test.DeepBase.Speech.WakeWord.pas`。
- **状态**：CLOSED（WO-20261202-011）。

## DEBT-20261202-011-002 全量进程句柄增长 +3~6 未归因

- **发现**：非 CI 全量下 `GetProcessHandleCount` 相邻采样增长 3~6（010-R1：1121→1125；011：1109→1115），与 WakeWord 无关（其自有事件句柄 Start=2 / Stop=0）。
- **结论文（012）**：全量 DiagnosticLogger 曲线 `samples=5461 start=201 end=1016 net=+815`，`delta_neg=42 max_down=-140`，抬升集中在可命名用例一次性峰（ThreadPool/FMX Dialog/Speech PBT 等）→ **BOUNDED_ONE_SHOT_OR_MIXED**，非单调泄漏，不改公共 API。
- **指针**：`CodeReview\20261202-WO-20261202-012-HB-证据\_handle_judgment.md`；`_handle_curve_summary.txt`。
- **主控复核（2026-12-03）**：关闭证据不足，重开。缺两项：① 句柄类型分布——`_handle_types_5_233524.json` 采到了错误进程（`handles_listed=357`，全部 `DupFail`，与测试进程约 1000 句柄不符）；② 有界性——单进程单轮曲线只能说明增长集中在少数用例，不能说明重复执行不再累加。结论标签 `OR_MIXED` 不是单选定论。
- **结论文（WO-20261203-013）**：
  - 采样修复：查明 `DupFail` 源于 `Scripts\sample_handle_types.py` 未声明 Win64 `ctypes` 句柄 `argtypes`/`restype` 致句柄截断及 `by_type` 键覆盖，`pid=4404` 源于未校验可执行名采到他进程桌面窗口；改为 `NtQueryObject(0, ObjectTypesInformation=3)` 内核类型表 + 进程内探针（`Tests\Test.DeepBase.HandleBoundProbe.pas`，环境变量显式触发，默认不进全量）+ `--expected-exe` 校验，零 `DupFail`。
  - 5×20 有界性实证（不沉降 0ms + 2000ms 沉降双对照，零 `LEAK`）：
    1. `Test_ThreadPoolTasks` → **`BOUNDED_ONE_SHOT`**（RTL `TThreadPool.Default` 工作池 `Thread`+`Event` 1:1 一次性扩张，上界 ≤194/进程，iter 2..20 净增 0）。
    2. `Test_FMX_Dialog_Execute_OkPath` → **`BOUNDED_ONE_SHOT`**（FMX/Direct2D/DirectWrite/COM/IME 首次初始化，上界 ≤331 冷启 / ≤182 全量增量，iter 2..20 净增 0 且 ~30s 回收 -10）。
    3. `P2_Enable_Disable_Idempotent` → **`BOUNDED_ONE_SHOT`**（`TSpeechRegistry.Discover(sbkASR, True)` 触发 `DeepBase.Speech.ASR.SAPI` 首次 COM/SAPI 探测，不沉降上界 ≤181、iter 2..20 全 0；2s 沉降后约 128 个临时句柄释放，稳态上界 ≤54）。
    4. `Test_DualParity_FMX_GoldenHash_Portrait4x5` → **`BOUNDED_ONE_SHOT`**（FMX Direct2D/D3D11/WARP 离屏光栅化驱动池首次初始化，上界 ≤245 冷启 / ≤86 增量，iter 5..20 净增 0）。
    5. `P3_RealTransportAgainstTruthfulServer_IsTrusted` → **`BOUNDED_ONE_SHOT`**（WinHTTP/Winsock/Indy 首轮网络栈与 OS 线程池初始化，上界 ≤91 / 沉降 ≤86，iter 3..20 净增 0 且 ~30s 回收 -3 ALPC Port）。
  - 指针：`CodeReview\20261203-WO-20261203-013-HB-交付报告.md`；`CodeReview\20261203-WO-20261203-013-HB-证据\_handle_type_diff_table.md`；各用例 `*_counts.csv` / `*_types.json`。
- **状态**：CLOSED（WO-20261203-013；全部 5 个增长点均实证为 `BOUNDED_ONE_SHOT`，零产品侧 `LEAK`）。

## DEBT-20261202-011-001 Regression R7P4Probe.bpl 过期风险与「签名挂死」线索

- **发现**：`Tests\Regression\R7P4Probe.bpl` 静态链入 `DeepBase.Plugin`/`Types`；仓内二进制可静默过期。MASTER-001「插件签名挂死」此前无计时数据。
- **结论文（012 / C1）**：
  - 过期守卫：`Scripts\check_r7p4probe_fixture.py`（重建比对 CODE/.text，已挂 `run_tests.ps1`）；当前 HEAD `.text` 一致。
  - 签名计时：未签名/缺失路径 max≤1ms；已签名系统二进制进程内首次 VERIFY≈2.7s（热路径≈10ms），为 cryptsvc 一次性热身，**不构成挂死**。线索不成立。不改产品代码。
- **指针**：`CodeReview\20261202-WO-20261202-012-HB-证据\_r7p4_compare.txt`；`_signature_timing_summary.txt`；`_p1_signature_stop.md`；C1 裁定。
- **已知现象（最低优先级，不修）**：已签名二进制冷启动首次 VERIFY≈2.7s — `docs\debt.md` 本条附带说明。
- **状态**：CLOSED（WO-20261202-012）。

## DEBT-20261204-DOCK-FMX-PLACEHOLDER `FMX/DeepBase.FMX.HB.Dock.pas` 仍为占位实现未同步模型驱动

- **对象**：`FMX/DeepBase.FMX.HB.Dock.pas`（`TFmxHbDockSite` / `TFmxHbDockPanel` 等 FMX 镜像）。
- **现象**：WO-20261204-DOCK 本轮按边界先交付 Pure Core（`DeepBase.HB.Dock.Types` / `DeepBase.HB.Dock.Model` / `DeepBase.HB.Tray.Types` / `DeepBase.HB.Floating.Types`）与 Win64 VCL 宿主（`VCL/DeepBase.VCL.HB.Dock.pas` / `TrayFlyout.pas` / `Floating.pas` / `ToastStack.pas`）；FMX 侧 `FMX/DeepBase.FMX.HB.Dock.pas` 仍停留在简化占位状态，尚未消费 `THbDockLayoutModel` 与 `IHbDockPanelContent` 生命周期契约。
- **范围**：按 WO-20261204-DOCK 明确排除本单直接修改 FMX 实现，避免跨框架双线回归；若后续跨平台产品需要 FMX 停靠工作台，应另开 FMX Dock 对齐工单。
- **状态**：OPEN（WO-20261204-DOCK 范围外登记）。
- **状态更新（2026-12-26 · `feat/deepbase-final-polish`）**：`CLOSED` — `FMX/DeepBase.FMX.HB.Dock.pas` 已升级为消费 `THbDockLayoutModel` 与 `IHbDockPanelContent` 生命周期的 `THbFmxDockSite` + `THbFmxDockPanel` 实现，并由 `TTestFmxHbDock` 覆盖分屏/标签/JSON 往返/关闭否决与订阅释放。

## DEBT-20261205-015-01 `Core/DeepBase.HB.Core.pas` 接近 2000 行结构审查红线

- **对象**：`Core/DeepBase.HB.Core.pas`（当前 ~1990 行；注：AGENTS 放宽 Delphi 上限至 3000 行，但仍建议按领域拆分）。
- **现象**：承载令牌结构 `THbTokens`、JSON 解析/继承引擎、主题注册与监听订阅、`IHbThemeSettingsBridge`、`DefaultWarmGold` / `DefaultIOSLight` 以及配色工具函数，单一单元职责已偏重。
- **建议**：后续再扩展主题服务（如多租户主题同步、持久化策略）时，将静态内建令牌基线或持久化适配器拆分至独立 `DeepBase.HB.Theme.*` 单元。
- **状态**：CLOSED（2026-12-06 主控核签；`WO-20261205-016` 提交 `2197da90` 已将 `Core/DeepBase.HB.Core.pas` 拆至 1064 行 + `Theme.Types.pas` 792 行 + `Theme.Parser.pas` 417 行，均 < 2000 行）。

## DEBT-20261205-015-02 HB 控件与展厅在 `ios-light` / `ios-dark` 实屏走查深色/对比度 P1 遗留项

- **发现**：WO-20261205-015 通过 `hbtheme_gallery` 采集并走查 `ios-light` / `ios-dark` 全 16 页实屏截图。
- **现象清单**：
  1. `Tools/Gallery/Gallery.MainForm.pas` 顶栏背景与原生 `TComboBox` 在 `ios-dark` 下仍为浅灰固定样式。
  2. `VCL/DeepBase.VCL.HB.AI.pas`（`THbAIConsole`）输入区与草稿记事区混用原生 Win32 边框与经典滚动条，深色模式呈纯黑底白框。
  3. `ios-dark` 下部分内凹容器消费 `surface.sunken`（`#000000`）时缺少微弱内框边框或对比度层级（含 `THbDataGrid` 尾行空白区、`THbWaterfall` 展开详情、`THbSummaryBar` Step 2、`THbCommandPalette` 搜索框、`THbStreamBlock`），另部分 `Soft`（`#3A3A3C`）底配 `#0A84FF` 蓝字对比度仅 ~3.1:1。
  4. `VCL/DeepBase.VCL.HB.Cards.pas` Hero 卡片 `6,580` 大字上方存在一条细水平线痕迹；`VCL/DeepBase.VCL.HB.PageControl.pas`（`06_cat_shell.png`）蓝色计数徽章（`4`/`12`）与页签末尾文字重叠；`THbCheckBox`（`02_cat_inputs.png`）长标签末字截断、`THbDataGrid` 长字段折行、`THbChoiceDeck` 选项 `9/0` 副标题间距略紧。
- **范围**：属既有控件与展厅适配问题，保持调色板严格遵循工单色表，不在主题单越界修改全部 VCL 控件；后续可开 P1 控件深色精修工单统一收口。
- **状态**：CLOSED（2026-12-06 主控核签；`WO-20261205-016` 提交 `3b6147f7` 已全部根治，12 套主题 Soft/Badge AA 单测与 16 张 Gallery 实屏截图均通过，证据 `CodeReview/20261205-WO-20261205-016-HB-证据/`）。

---

## 主控终审统一核签销账（2026-12-06 · 伴随 `WO-20261205-016` CLOSE）

> 遵循历史段落「只加不改」纪律，以下 6 条历史债务经主控逐一核对 `master` 源码锚点与 `WO-20261205-016`（`31c51243`）全量门禁，正式核签 **CLOSED**：
>
> - **`DEBT-20261109-S23-A6-001`、`DEBT-20261109-S24-W2-001`**：`CLOSED` — `Core/DeepBase.KeyManager.pas`（`L28-33` `{$IF DEFINED(DEBUG) OR DEFINED(CI)} -> {$DEFINE KEYMANAGER_TEST_DI}` 编译门 + `L52-63, L248-251, L291-342, L966-988` `TKeyManagerInstallAuthority.Covers(KEYMGR_SCOPE_REPLACE)` Fail-Closed 守卫，`cba6e9bb` / `1330baf6`）。`WO-20261216-057` 甲轨定谳选 `(a)` 维持编译门：拒绝无条件放开 `KEYMANAGER_TEST_DI` 的 WIP（因公开入口 `SetKeyManager` 会扩面暴露到 Release），Release 二进制零 `SetInstance`/`SetKeyManager` 符号；外部 `ASY-W33-008` 若需测 DI 走 `-DCI` 或测试侧构造注入。
> - **`DEBT-20261108-S20-009`、`DEBT-20261109-S23-A2-001`、`DEBT-20261113-MC3-R1-2`**：`CLOSED` — `09_工程脚本/build-gate/check_build.js`（`L258, L273, L318-339, L881`）已落地 `placeholderBlocked = resPlaceholder > 0` 同步阻断基线写入与编译门禁通过（`ec2608f6` / `b58bf532`）。
> - **`DEBT-20261113-MC3-D-08`**：`CLOSED` — `Features/DeepBase.Commerce.Adapter.Supabase.pas`（`L102-103, L755-780`）`ConsumeEntitlement` 已落地前置校验、原子扣减与回读一致性防护（`67b0b682` / `f6669c65`）。
> - 同批关闭：`DEBT-20261205-015-01`、`DEBT-20261205-015-02`（见上文）。

## DEBT-20261221-ENVHASH-TITLE-CHURN `TGuiEnvFingerprint.ComputeHash` 纳入动态窗口标题致误报 `gvContextChangedAfterConfirm`

- **定级与状态**：P2 / OPEN（`L1-WP7` 两轮评审 `O-P2-3` 范围外登记，本单不顺手改动既有 `ComputeHash` 契约）。
- **对象**：`Features/DeepBase.Desktop.Actor.Types.pas:432-435`（`TGuiEnvFingerprint.ComputeHash`）与 `Features/DeepBase.Desktop.Actor.Engine.pas:745,957`。
- **现象**：`ComputeHash` 哈希包含动态窗口 `Title` 与 `ForegroundHwnd`，目标软件未读徽标跳动（如 `微信(2)` → `微信(3)`）会在人工确认后误触发 `gvContextChangedAfterConfirm`。
- **建议**：另开独立兼容 WP 评估将静态身份摘要与易变标题展示字段分离（确保不影响既有签名与 `CommitGrant` 语义）。
- **状态更新（2026-12-26 · `feat/deepbase-final-polish`）**：`CLOSED` — 保留旧 `TGuiEnvFingerprint.ComputeHash` 不变，新增 `ComputeStableIdentityHash`（剔除易变 `Title`）及 `TGuiActionEngine.IgnoreVolatileTitleChurn`（默认 `False` 兼容旧调用方，`True` 时忽略未读徽标标题抖动且仍拦截几何/类/DPI 等真实漂移），由 `Test_Wp7c_IgnoreVolatileTitleChurn_PreservesLegacyAndBlocksRealDrift` 与 `Da001 N25` 共同验证。

## DEBT-20261222-FMX-PROFILE-ALL-WARNINGS `-Profile All` 含 7 条既有 FMX 存量告警

- **定级与状态**：P2 / OPEN（`L1-WP7F` 归因登记；范围外，本单严禁修改 `FMX/`）。
- **对象**：
  1. `FMX/DeepBase.FMX.FormControls.pas(553)`：`W1036 Variable 'LabelColor' might not have been initialized`
  2. `FMX/DeepBase.FMX.FormControls.pas(553)`：`W1036 Variable 'UnderlineColor' might not have been initialized`
  3. `FMX/DeepBase.FMX.Platform.pas(133)`：`W1010 Method 'FreeInstance' hides virtual method of base type 'TObject'`
  4. `FMX/DeepBase.FMX.Theme.pas(92)`：`W1010 Method 'FreeInstance' hides virtual method of base type 'TObject'`
  5. `FMX/DeepBase.FMX.HotkeyEditor.pas(515)`：`W1000 Symbol 'MessageDlg' is deprecated: 'Use FMX.DialogService methods'`
  6. `FMX/DeepBase.FMX.HotkeyEditor.pas(617)`：`W1000 Symbol 'MessageDlg' is deprecated: 'Use FMX.DialogService methods'`
  7. `FMX/DeepBase.FMX.HotkeyEditor.pas(693)`：`W1000 Symbol 'MessageDlg' is deprecated: 'Use FMX.DialogService methods'`
- **影响**：`Scripts/build_packages_win64.ps1 -Profile Runtime` 与 `DeepBaseVCL.dpk` 均 0 告警，但 `-Profile All` 因该 7 条未基线化的 FMX 存量告警在 GB2 报 `observed=7 baseline=0 new=7`（EXIT=1）。
- **证据**：父提交 `9e6c416d^`（`614f0d8a`）与干净 `HEAD` `-Profile All` 对照归档于 `D:\BCW\runs\line1-l1-wp7-20261221\wp7f-build-all-parent.log`、`wp7f-build-all-head.log`、`wp7f-build-all-diff.txt`（实测 `parent_warnings=7`、`head_clean_warnings=7`、`new_vs_parent=0`、`gone_vs_parent=0`、`fmx_diff_lines=0`；父提交分离工作树已完成全部 FMX 单元编译并输出完全相同的 7 条告警，仅在链接阶段因仓根未跟踪 `DeepBaseFMX.res` 报 `E1026` 终止）。
- **建议**：另开 FMX 独立清理 WP 修复 `W1036/W1010/W1000` 并恢复 `-Profile All` GB2 零告警。
- **销账（`L1-WP9B` · 2026-12-22 · `CLOSED`）**：已修复上述 4 个 FMX 单元全部 7 条告警（`FormControls.pas:517` 初始化、`Platform.pas:133` 与 `Theme.pas:92` 补 `reintroduce`、`HotkeyEditor.pas` 3 处 `MessageDlg` 迁移为 `TDialogService.MessageDialog`），并在 `Scripts/build_packages_win64.ps1` 增加 `{$R *.res}` 缺失时的 `.rc -> .res` 编译（保留 `VERSIONINFO`、不入库 `.res`）。`-Profile All` 实测结果见 `evidence/l1-wp9/build-all.log`。
