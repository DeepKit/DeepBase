# 契约简报：CU-WP0 + CU-WP1（V3.1 统一计算机使用底座、四窄单元拆分、JCS 结构化全表身份与参数化 `user_self`）

> 权威蓝图与老板 4 项锁定裁决唯一真相源：[WORKORDER_CU_V3_UNIFIED_CALIBRATION_BROKER_AND_PG_SYNC_20261222.md](file:///D:/_Progs/02Business/docs/WORKORDER_CU_V3_UNIFIED_CALIBRATION_BROKER_AND_PG_SYNC_20261222.md)
> 包依赖真相源：[package-dag.json](../../Scripts/v2/package-dag.json)
> 工作树：`D:\BCW\worktrees\deepbase-cu-wp1`（`feat/cu-wp0-wp1`，基线 `3058e55b`；严禁触碰主仓 `D:\_Progs\02Business\DeepBase`）

## Gate 0 新建准入三行声明（CU-WP0 + CU-WP1 全量新文件）

1. `docs/specs/cu-v3.1/contract-brief.md`
   - 复用检查：现有最近邻是 `docs/specs/da-m0-1/contract-brief.md` 与 `docs/specs/da-m0-2/contract-brief.md`。
   - 不复用理由：V3.1 CU-WP0/CU-WP1 为独立冻结契约与验收切片，不能覆盖历史 DA-M0 契约证据。
   - 落位：`docs`（`AGENTS.md` Layout 白名单 `docs` 条目）。
2. `Tests/DesktopActor/CuWp0.GoldenNegatives.json`
   - 复用检查：现有最近邻是 `Tests/DesktopActor/Da001.NegativeGateTests.dpr`。
   - 不复用理由：CU-WP0 须固化 6 组机器可读黄金负测样本（含 ABI 1.0/1.1、多槽同代、未知枚举、无 LLM 回读、Probe 四零、`local_dev` 生产拒收），供 CLI 探针与 DUnitX 共同加载。
   - 落位：`Tests`（`AGENTS.md` Layout 白名单 `Tests` 条目）。
3. `Tests/DesktopActor/CuWp0.GoldenBaselineProbe.dpr`
   - 复用检查：现有最近邻是 `Tests/DesktopActor/Da001.NegativeGateTests.dpr`。
   - 不复用理由：CU-WP0 须在零生产代码变更下输出 6 组基线红/绿对照（`--strict` 模式在 WP1 前报红，WP1 后全绿），不混入既有 DA-001 回归二进制。
   - 落位：`Tests`（`AGENTS.md` Layout 白名单 `Tests` 条目）。
4. `Tests/Test.DeepBase.Desktop.CuWp0Contract.pas`
   - 复用检查：现有最近邻是 `Tests/Test.DeepBase.Desktop.Wp7a.pas`。
   - 不复用理由：承载 CU-WP0 契约样本结构完整性与既有已绿不变量回归，与历史 L1-WP7A 夹具生命周期分离。
   - 落位：`Tests`（`AGENTS.md` Layout 白名单 `Tests` 条目）。
5. `Features/DeepBase.Desktop.Perception.Readback.pas`（CU-WP1）
   - 复用检查：现有最近邻是 `Features/DeepBase.Desktop.Perception.OcrWinRt.pas` 与 `Features/DeepBase.UIA.Engine.pas`。
   - 不复用理由：UIA -> WinRT OCR 三态回读（`rboOk`/`rboEmpty`/`rboUnavailable`、零 LLM）属于独立组合机制，放进 `OcrWinRt.pas` 会引入 UIA 依赖，放进 `Engine.pas` 会突破 1,940 行红线。
   - 落位：`Features`（`DeepBasePlatform.dpk` / `package-dag.json` `platform`）。
6. `Features/DeepBase.Desktop.Actor.Binding.pas`（CU-WP1）
   - 复用检查：现有最近邻是 `Features/DeepBase.Desktop.Actor.Types.pas` 与 `Features/DeepBase.Desktop.Actor.Engine.pas`。
   - 不复用理由：JCS 规范化身份、`TReleaseBinding`、7 态 `TGuiDriftDiagnose`、穷举信任档校验、`TUserSelfExecutionPolicy`、30 天撤销窗口、人工接管归因及自 Engine 迁出的辅助函数需零 FireDAC 纯契约边界，避免 Engine 膨胀。
   - 落位：`Features`（`DeepBaseDesktopActor.dpk` / `package-dag.json` `automation.actor`）。
7. `Features/DeepBase.Desktop.Actor.DispatchLedger.pas`（CU-WP1）
   - 复用检查：现有最近邻是 `Features/DeepBase.Desktop.Actor.ProfileStore.pas` 与 `Features/DeepBase.Desktop.Actor.Calibration.pas`。
   - 不复用理由：唯一持久派发权威 `cu_dispatch_ledger.db`（JCS 业务意图主键、`owner_token` + `fencing_epoch`、`human_pending`、跨进程互斥锁与统一取消/可配急停键）具独立写生命周期与故障域，不得混入只读画像缓存或校准库。
   - 落位：`Features`（`DeepBaseDesktopActor.dpk` / `package-dag.json` `automation.actor`）。
8. `Features/DeepBase.Desktop.Actor.CandidateProbe.pas`（CU-WP1）
   - 复用检查：现有最近邻是 `Features/DeepBase.Desktop.Actor.Engine.pas`（`BuildPreviewFrame` / `ProbeAndHoverStep`）。
   - 不复用理由：内存候选探测须在构造签名层排除 `IDesktopInputDevice` 与 `IClipboardGuard` 以证明四零不变量（零移鼠/零输入/零剪贴板/零写库），并将预览/显式单点悬停与 `authoring_hints.json` 生成从 `Engine.pas` 剥离。
   - 落位：`Features`（`DeepBaseDesktopActor.dpk` / `package-dag.json` `automation.actor`）。
9. `Tests/DesktopActor/CuWp1.TestKeys.inc`、`Tests/DesktopActor/CuWp1.DualCliConcurrencyProbe.dpr`、`Tests/Test.DeepBase.Desktop.CuWp1.pas`（CU-WP1）
   - 复用检查：现有最近邻是 `Tests/DesktopActor/Da001.TestKeys.inc`、`Tests/DesktopActor/Da003.WebDomAndStressTests.dpr`、`Tests/Test.DeepBase.Desktop.Wp7d.pas`。
   - 不复用理由：CU-WP1 须用独立于 `prod` 的 `user_self` 测试密钥对、独立双 OS 子进程抢占与崩溃围栏 CLI 探针，以及 V3.1 专属 DUnitX 回归夹具。
   - 落位：`Tests`（`AGENTS.md` Layout 白名单 `Tests` 条目）。

## 1. 目标

1. `CU-WP0`：零生产代码改动下冻结 V3.1 契约与 6 组黄金负测样本，记录 `3058e55b` 基线红灯证据。
2. `CU-WP1`：落地 `Actor.Binding`、`Actor.CandidateProbe`、`Actor.DispatchLedger`、`Perception.Readback` 四窄单元；修复穷举枚举默认落 `gttProd` 缺陷；全表升级 RFC 8785 JCS 结构化身份（禁 `|` 拼接）；落地老板 4 项裁决的底座契约与持久化（含 `consumer.db:gui_self_policy` 与 30 天官方撤销快照降级 `PreviewOnly`）；将 `Engine.pas` 瘦身至 `< 1,940` 行且 `Calibration.pas <= 600` 行。

## 2. 非目标

- 不触碰 `D:\_Progs\02Business\DeepBase` 主工作树、任何业务仓、WiseCore（`:8000`）或 DueRun（`:3777`）。
- 不实现 `CU-WP2..WP6`（`CalibrationBar` 改动、`DeepUiMap` 适配、`shared_cu.db` 切换、单会话 `Broker`、PG 网站 `012` 迁移）。
- 不合入 `master`（完成四件套报主控签字后合入）。

## 3. 范围表

| 阶段 | 文件 | 职责 |
| --- | --- | --- |
| CU-WP0 | `docs/specs/cu-v3.1/contract-brief.md` | 本契约简报 |
| CU-WP0 | `Tests/DesktopActor/CuWp0.GoldenNegatives.json` | 6 组黄金负测样本 JSON |
| CU-WP0 | `Tests/DesktopActor/CuWp0.GoldenBaselineProbe.dpr` | 纯控制台基线探针（`--strict`） |
| CU-WP0 | `Tests/Test.DeepBase.Desktop.CuWp0Contract.pas` + `Tests/DeepBaseTests.dpr` | DUnitX 契约基线夹具 |
| CU-WP1 | `Features/DeepBase.Desktop.Perception.Readback.pas` | 三态 `UIA -> WinRT OCR` 回读（零 LLM） |
| CU-WP1 | `Features/DeepBase.Desktop.Actor.Types.pas` | 穷举枚举、`TGuiDriftDiagnose`、JCS `ComputeSlotKey`、追加裁决码 |
| CU-WP1 | `Features/DeepBase.Desktop.Actor.Binding.pas` | JCS 身份/`TReleaseBinding`/策略/接管/30天窗口/迁出 Engine 辅助函数 |
| CU-WP1 | `Features/DeepBase.Desktop.Actor.DispatchLedger.pas` | `cu_dispatch_ledger.db` + fencing + `human_pending` + 统一取消/急停 |
| CU-WP1 | `Features/DeepBase.Desktop.Actor.CandidateProbe.pas` | 四零内存候选探测 + 显式单点悬停 + `authoring_hints.json` |
| CU-WP1 | `Features/DeepBase.Desktop.Actor.ProfileStore.pas` | 全表 JCS 身份、`user_self` 独立验证根、`gui_self_policy`、30天撤销窗口 |
| CU-WP1 | `Features/DeepBase.Desktop.Actor.Calibration.pas` | JCS 身份委派（保持 `<= 600` 行） |
| CU-WP1 | `Features/DeepBase.Desktop.Actor.Engine.pas` | 瘦身 `< 1,940` 行并接入四窄单元 |
| CU-WP1 | `DeepBasePlatform.dpk/.dproj`, `DeepBaseDesktopActor.dpk/.dproj`, `Scripts/v2/package-dag.json` | 包登记与 DAG 对齐 |
| CU-WP1 | `Tests/DesktopActor/Da001.TestKit.pas`, `CuWp1.TestKeys.inc`, `CuWp1.DualCliConcurrencyProbe.dpr`, `Tests/Test.DeepBase.Desktop.CuWp1.pas` | 测试夹具与双进程并发/崩溃探针 |

## 4. 验收标准

- `CU-WP0`：零生产 `.pas` 改动；`CuWp0.GoldenBaselineProbe.exe --strict` 输出 6 组样本红/绿证据（`evidence/cu-wp0/baseline-red.log`）。
- `CU-WP1`：
  - `Engine.pas < 1,940` 行（净减），`Calibration.pas <= 600` 行，`ProfileStore.pas <= 2,000` 行；
  - `package-dag.json` 校验 0 finding，Runtime/All 包 `0 error / 0 warning`；
  - `CuWp0.GoldenBaselineProbe.exe --strict` 全 6 组绿灯（exit 0）；
  - `CuWp1.DualCliConcurrencyProbe.exe` 双进程抢占与崩溃围栏仅 1 次 `dispatching`（exit 0）；
  - `Da001/Da003/Da004` CLI 回归全绿；
  - 洁净 Session-1 `hvrun.cmd -Profile deepbase.cu.wp1.gui.gate.v1 -Owner line1-cu-wp1` 全绿；
  - 非 `@hanbao` / 非 `astra` 异族只读 SPW H5 `PASS`。

## 5. 风险与回滚

- **风险**：JCS `slot_key` 与既有 `|` 拼接测试夹具的兼容性；`gui_profiles_cache` / `gui_calibration_leases` 新增列对旧测试 raw INSERT 的兼容性。通过全部新增列带 `DEFAULT` 值及 `LoadLeaseRow` 字段存在性判定消除。
- **回滚**：所有开发均在独立分支 `feat/cu-wp0-wp1` / 外置 worktree `D:\BCW\worktrees\deepbase-cu-wp1` 内，未合入 `master` 前可直接放弃或 `git revert` 对应切片提交。

- 冻结口径索引：详见 [WORKORDER_CU_V3_UNIFIED_CALIBRATION_BROKER_AND_PG_SYNC_20261222.md](file:///D:/_Progs/02Business/docs/WORKORDER_CU_V3_UNIFIED_CALIBRATION_BROKER_AND_PG_SYNC_20261222.md) 一、二、三、四节。
- 冻结基准：base=`3058e55bfd23e2702253d5411dde9471fbbd9baa` / spec=`CU-V3.1-WP0-WP1`
