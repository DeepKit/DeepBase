# DeepBase 工作树 WIP 与基础设施挂账台账（2026-12-16）

- **依据工单**：[WO-20261216-057-HB-单开发-Release安全生产面收口与WIP落账工单.md](file:///D:/_Progs/02Business/DeepBase/docs/ui/work-orders/WO-20261216-057-HB-单开发-Release安全生产面收口与WIP落账工单.md)（WP-C / WP-D）
- **记录基线**：`master @ f298bf647a01ba84736396cd9dccbffff68a9c51`（承接 `edc54f89` → WP-A `f14668c4` → WP-B `f298bf64`）
- **原则**：只登记、不顺手改或混提交；每件给出「处置定性（已处置 / 留置 / 丢弃 / 待提交）+ 归属 + 理由与证据」。

---

## 一、8 件 Tracked WIP 逐件定性台账

| # | 文件路径 | 原 WIP 规模 | 处置定性 | 归属工单 / 来源 | 理由、验证与后续边界 |
| --- | --- | --- | --- | --- | --- |
| 1 | [`Core/DeepBase.KeyManager.pas`](file:///D:/_Progs/02Business/DeepBase/Core/DeepBase.KeyManager.pas) | `+16/-8`（无条件 `KEYMANAGER_TEST_DI`） | **已处置：丢弃 WIP**（回退至 `1330baf6`）+ WP-A `f14668c4` 订正 [`docs/debt.md`](file:///D:/_Progs/02Business/DeepBase/docs/debt.md#L356) | `DEBT-20261109-S23-A6-001` vs `ASY-W33-008` | **WP-A 选 `(a)` 维持编译门（不扩面优先）**：`SetKeyManager`（`L292, L332-341`）为 `interface` 公开入口且无条件签发 `KEYMGR_SCOPE_REPLACE` 调 `SetInstance`，若放开 Release 编译则生产二进制暴露第二密钥源入口。纯 Release 编译实证：`POS_EXIT=0` 且 `.map` 中 DI 符号 `MAP_DI_SYMBOL_HITS=0`；`SetInstance(nil)` / `SetKeyManager(nil)` 均报 `E2003`（`NEG1_EXIT=1`, `NEG2_EXIT=1`）。`ASY-W33-008` 应走测试侧 `-DCI` 或构造注入。 |
| 2 | [DeepBasePlatform.dpk](file:///D:/_Progs/02Business/DeepBase/DeepBasePlatform.dpk) | `+1`（收入 `OcrWinRt`） | **已处置：随 WP-B 提交**（[`f298bf64`](file:///D:/_Progs/02Business/DeepBase/DeepBasePlatform.dpk#L70)） | `WO-DA-M0-2` / `WO-20261216-057` 乙轨 | 随 `OcrWinRt` 三件（单元+测试×2）与契约简报一并经 `build_packages_win64.ps1 -Profile All -VerifyDeterminism`（14/14 OK、GB2 确定性 PASS）及 SPW H1–H4 全绿后单独提交。 |
| 3 | [AGENTS.md](file:///D:/_Progs/02Business/DeepBase/AGENTS.md) | `+55/-1` | **留置**（不得随业务单夹带） | `D:\_Progs\02Business\.ai-policy\sync-agents.ps1` + `WO-20261212-035` / `GUI 隔离铁律` | 包含 `COLLAB` 托管段、`GUI 测试隔离铁律` 与 `master-dedup-precheck` 本地块；`./AGENTS.md` 文件头明示由 `D:\_Progs\02Business\.ai-policy\sync-agents.ps1` 自动生成。须由治理/策略同步单统一审校提交，严禁功能单顺手提交。 |
| 4 | [`Core/DeepBase.HB.Dialogs.Types.pas`](file:///D:/_Progs/02Business/DeepBase/Core/DeepBase.HB.Dialogs.Types.pas) | `+5`（`RecommendCaption`） | **留置**（待消费单或清理单裁决） | `033` 冲突备存（`SectionHost-dirty.patch` 同源字段） | 仅为 `THbDialogOptions` 增加 `RecommendCaption: string`（`L74`）；全仓实查当前无任何生产或测试代码消费该字段。按「只登记不顺手改」留置，待后续对话框建议勾选项需求落单或专项清理单裁决。 |
| 5 | [`Features/DeepBase.HttpServer.pas`](file:///D:/_Progs/02Business/DeepBase/Features/DeepBase.HttpServer.pas) | `+19`（`WF-GW-05` `OnParseAuthentication`） | **留置（无中间件校验证据链，禁止直接提交）** | `WF-GW-05` HTTP 安全网关后续专项 | 安全链实查：① [`Features/DeepBase.HttpServer.pas`](file:///D:/_Progs/02Business/DeepBase/Features/DeepBase.HttpServer.pas#L1238-L1246) `DoParseAuthentication` 仅当 `TextIsSame(AAuthType, 'Bearer')` 时置 `VHandled := True` 且不写入 `VUsername/VPassword`；② [`ProcessRequest`](file:///D:/_Progs/02Business/DeepBase/Features/DeepBase.HttpServer.pas#L1282-L1291) 将 `RawHeaders` 复制到 `HeadersDict`（小写 key）并在路由命中时调用 [`RunMiddlewareChain`](file:///D:/_Progs/02Business/DeepBase/Features/DeepBase.HttpServer.pas#L1322)；③ 但本单元内置唯一鉴权中间件 [`TBasicAuthMiddleware`](file:///D:/_Progs/02Business/DeepBase/Features/DeepBase.HttpServer.pas#L908-L940) 仅认 `Basic `（遇到 Bearer 会回 `401`），单元内**无内置 Bearer 验证中间件**；④ 另一侧 `Tools/WebService/DeepBase.WebAPI.Core.pas:1445-1450` 自建独立 `TIdHTTPServer`（未挂 `OnParseAuthentication`，故 [`Test.Integration.WebAPI.pas`](file:///D:/_Progs/02Business/DeepBase/Tests/Integration/Test.Integration.WebAPI.pas#L348) 走 `X-Authorization`）；⑤ [`Tests/Test.DeepBase.HttpServer.pas`](file:///D:/_Progs/02Business/DeepBase/Tests/Test.DeepBase.HttpServer.pas) **尚无任何 `DoParseAuthentication` / Bearer 中间件鉴权实测用例**。依 WP-C.2 缺真实运行时测试证明「Bearer 绕过 Indy 后仍会被中间件校验并拦截非法/空凭据」前不得提交。 |
| 6 | [`Scripts/r4d6_dunitx_fixtures.ps1`](file:///D:/_Progs/02Business/DeepBase/Scripts/r4d6_dunitx_fixtures.ps1) | `+32/-14` | **留置** | `HyperVTester` 门禁脚本改造线 | 将旧 `r4d6` 驱动默认路由至 `hvrun.cmd`（仅显式 `-LocalUnsafe` 走本机），且 git 提示 `LF/CRLF` 混排；当前 `049/054/055/056` 分片均使用 [`Scripts/run_tests_hvrun_sharded.ps1`](file:///D:/_Progs/02Business/DeepBase/Scripts/run_tests_hvrun_sharded.ps1)，未消费本脚本。待基础设施门禁脚本单统一测试与标准化后提交。 |
| 7 | [`Scripts/run_tests.ps1`](file:///D:/_Progs/02Business/DeepBase/Scripts/run_tests.ps1) | `+190/-48` | **留置（定性前禁用作终验口径）** | `HyperVTester` 门禁脚本改造线 | 增加了 `-LocalUnsafe` / `-Owner` / `-RunList` 与 `D:\_Progs\02Business\docs\bin\hvrun.ps1` 路由逻辑，属门禁脚本自身重大改动；在专门脚本回归测试签核前，**禁止以本 WIP 版本作为终验口径**。**重要事实明示**：`WO-20261216-055` 与 `WO-20261216-056` 的 752/752 双口径终验均由已提交的 [`Scripts/run_tests_hvrun_sharded.ps1`](file:///D:/_Progs/02Business/DeepBase/Scripts/run_tests_hvrun_sharded.ps1)（`1b3f0ddd`）在标准 `deepbase.unit.ci.v1` / `deepbase.gui.gate.v1` 隔离池完成（见 [`TestResults/_runs/manifest.jsonl`](file:///D:/_Progs/02Business/DeepBase/TestResults/_runs/manifest.jsonl) `script="Scripts/run_tests_hvrun_sharded.ps1"`），**未受 `Scripts/run_tests.ps1` +190 行 WIP 影响**。 |
| 8 | [`docs/debt.md`](file:///D:/_Progs/02Business/DeepBase/docs/debt.md) | `+13`（`DEBT-20261210-HB-GDI-NONHB`） | **留置**（可归下一文档收口单提交） | `docs/97.ui` / 老板 2026-12-10 裁定 | 记录 4 处零 HB 引用的老 VCL 单元 `Canvas.(RoundRect|Ellipse)` 债务（`OPEN，不修`），属合法债务增补；本单按「只登记不顺手改」保留在工作树未与甲轨提交 `f14668c4` 混交，待文档收口单入库。 |

---

## 二、未跟踪文档与产出群落定性（不含寄生 CodeReview 后续件）

| 类别 | 路径 / 范围 | 处置定性 | 归属与说明 |
| --- | --- | --- | --- |
| **DA-M0-2 交付物**（4 件） | `Features/DeepBase.Desktop.Perception.OcrWinRt.pas`、`Tests/Test.DA.M0OcrWinRt.*`、`docs/specs/da-m0-2/contract-brief.md` | **已处置：随 WP-B 提交**（`f298bf64`） | 已完成 H1–H4 SPW 确定性门禁并回填最终 Digest，无遗留。 |
| **DA-M0-2 SPW 本地证据** | [`evidence/da-m0-2/spw-manifest.json`](file:///D:/_Progs/02Business/DeepBase/evidence/da-m0-2/spw-manifest.json)、[`evidence/da-m0-2/spw-evidence.json`](file:///D:/_Progs/02Business/DeepBase/evidence/da-m0-2/spw-evidence.json) | **留置本地物证**（保持未跟踪） | 记录 WP-B 重跑 H1–H4 的最新机器 JSON 物证（`SPW-20261216-155350`, `artifact_verdict=PASS`）。 |
| **HB 视觉上位规范**（2 件） | [`docs/96.ui.Windows-Delphi界面设计与检查指南.md`](file:///D:/_Progs/02Business/DeepBase/docs/96.ui.Windows-Delphi界面设计与检查指南.md)、[`docs/97.ui.HB视觉系统优化重构指南.md`](file:///D:/_Progs/02Business/DeepBase/docs/97.ui.HB视觉系统优化重构指南.md) | **留置（待文档收口单统一入库）** | Delphi 13.1 与 HB 视觉收敛纲领文档，被多张工单与 `docs/debt.md` 引用，建议单独文档提交入库。 |
| **历史工单与回单群**（39 件） | `docs/ui/work-orders/WO-20261207-020-*` 至 `WO-20261216-057-*` | **留置（待批量归档/入库裁决）** | 覆盖 020–057 派单与开发完成请求审核报告（注：本群落为合规工单与审核记录），待主控决定批量入库或迁移归档。 |
| **历史主控审核结论与证据目录**（24 项） | `CodeReview/20261210-WO-20261210-023-HB-Skia评估/`、`20261212-*`、`20261213-*`、`20261214-*` | **留置（只读审计物证）** | 对应 022–045 轮次主控审核结论、证据包与 033 冲突备份（已明确排除任何寄生后续件）；不得删改，待审计归档单统一处置。 |

---

## 三、WP-D：基础设施与历史遗留挂账（只登记，本单不实施）

1. **31 项 HyperVTester 客机环境红挂账（`16 Failure + 15 Error`，8 个夹具）**：
   - 完整逐例事实引用 [`WO-20261216-056` 审核报告 §四](file:///D:/_Progs/02Business/DeepBase/docs/ui/work-orders/WO-20261216-056-HB-单开发-Upsert修复与752终验完成请求审核报告.md)：
     - `TDllPluginEndToEndTests`（10 Error，客机缺 `dcc64.exe`）
     - `TPackageBoundaryTests`（9 Failure，客机仅同步运行子集、缺全量 `.dpk`/源码树）
     - `TTestRunnerEmission`（5 Error，依赖宿主机完整 `Scripts/` 与 git 树）
     - `TTestHbBenchmark`（2 Failure，Session-0 无真实前台窗口重绘）
     - `TTestHbFloatingAndMonitorGuard`（2 Failure，Session-0 非交互窗站）
     - `TTestHbSuite`（1 Failure，Session-0）
     - `TTestHbTouchpoint`（1 Failure，`Core` 路径布局差异）
     - `TTestHbFont`（1 Failure，客机精简系统缺 `Microsoft YaHei UI` 字体）
   - 若后续要求将标准隔离池从「0 非环境红（31 环境红）」推进到「隔离池全绿基线」，须**另立基础设施专项单**（同步标准 profile 资产、交互式桌面会话、YaHei UI 字体与 `dcc64` 镜像），**本单不实施**。
2. **`BUG007`（[`Tests/Regression/Test.Regression.BUG007_WhenReadyDeadlock.pas`](file:///D:/_Progs/02Business/DeepBase/Tests/Regression/Test.Regression.BUG007_WhenReadyDeadlock.pas)）**：
   - 已于 `edc54f89` 顺带补回 `[SetUp]` 特性，尚未写入 [`Tests/DeepBaseTests.dpr`](file:///D:/_Progs/02Business/DeepBase/Tests/DeepBaseTests.dpr) 启用；是否解除排除属 `ORPHANRED` 专项治理裁决，**本单不实施**。
