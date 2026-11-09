# DeepBase 技术债登记

> 本文件只登记**范围外**发现的问题：本次任务不修，但必须留证。
> 登记规则见 `AGENTS.md`「改动纪律 / 覆盖条款」：只清理本次改动直接产生的无效代码，
> 范围外的规范问题记录到本文件，不改代码。
> 修复请另开工单，不要在本文件里顺手改。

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
- **待办**：DUnitX 侧的多 fixture 过滤缺陷需单独报修或升级；本单只做规避。
- **影响面**：`-Module <别名>` 形式的任何分段都不可用；`-Run <单个fixture>` 与
  全集直跑不受影响。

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
