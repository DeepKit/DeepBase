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

## DEBT-20261026-D6-001 外部 UIA 宿主"启动即崩"是工具链 BOM 剥离造成的假象（已闭合）

- **发现**：WO-20261026-HB-开发乙-UISHELL-R4-D6 闭合 D6-4 时。
- **现象**：`UIShell.ExternalUiaClient.exe` 的 `F-UIA-02` 报"宿主未在超时内 READY"，
  直接运行宿主则 exit `3221225477`（`0xC0000005`）。
- **根因**：本单用编辑工具改写这两个 `.dpr` 时**剥离了 UTF-8 BOM**。dcc32 按 ANSI(GBK)
  解析含中文的行内注释，注释字节被错读后破坏了后续代码行，产物在 `F.Show` 附近崩。
  这是本仓反复出现的同一坑（AGENTS.md「编码与字符集防腐硬纪律」）。
- **闭合证据**：把 `UIShell.UiaHost.dpr` 与 `UIShell.ExternalUiaClient.dpr` 还原成
  HEAD 原版（补回 BOM）后重新构建，外部 UIA 客户端
  **`TOTAL=18 FAIL=0`，exit=0**，18 项全部 PASS——含跨进程 GridPattern/ValuePattern
  读回、FocusChanged/PropertyChanged/StructureChanged 三类事件跨进程投递、
  Reverse/Forward 双向拆卸语义、宿主终止后 COM 引用安全失效
  （`UIA_E_ELEMENTNOTAVAILABLE`）。
  证据 `ci-logs/…/r4-d6-build/uia-run11/`。
- **教训（已落到本条，不再重复踩）**：任何 `.pas/.dpr` 写回后必须校验首三字节为
  `EF BB BF`；`edit`/`write` 工具与 PowerShell 字节数组脚本都会剥离 BOM。
- **影响面**：无。源码已与 HEAD 一致，未引入任何产品改动。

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
