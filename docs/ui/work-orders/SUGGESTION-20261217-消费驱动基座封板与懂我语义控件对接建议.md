# DeepBase 消费驱动基座封板与「懂我」通用语义控件对接建议

- **日期**: 2026-12-17
- **来源范围**: ODD 软件工程方法论升级阶段 1–2（只读调研，未改动 `DeepBase` 任何源码与 Git 状态）
- **当前基线快照（实测）**:
  - 分支与提交: `master @ e9fb7719`（近期已落盘 `f298bf64` OcrWinRt + `478d965c` FivePiece + `e9fb7719` DesktopActor）
  - 规模与债务: `.pas/.dpr` 共 **1,241** 个文件 / **643,142** 行（排除 `.tmp`、`ci-logs`、`artifacts`、`Libs`、`ThirdParty`）；非测试单元超过 **2,000** 行共 **24** 个；工作区尚有 **80** 个脏文件（详见 [wip-ledger-20261216.md](../wip-ledger-20261216.md) 与 [WO-20261216-057-HB-单开发-Release安全生产面收口与WIP落账工单.md](./WO-20261216-057-HB-单开发-Release安全生产面收口与WIP落账工单.md)，含 WP-D 31 条 HyperVTester 环境红项）。

---

## 1. 核心判断：不要全仓补完 64.3 万行，先以「消费子集」封板

上层主产品 `DeepAxis/src` 当前实际只依赖 `DeepBase` **67** 个独立单元（含代码限定符与注释路径令牌共 **72** 个引用，占全仓 `.pas/.dpr` 文件数不足 6%）。其余约 94% 能力在未出现真实第二个消费者阻塞前，不宜继续按「基座自完备」思维持续扩张或重构。

建议 `DeepBase` 专人负责人按 **消费驱动 + 棘轮封板** 收口：

1. **先落账 WIP 再打稳定消费标签**
   - 依据 [wip-ledger-20261216.md](../wip-ledger-20261216.md) 清理当前工作区脏文件与 WP-D（31 个 HyperVTester 缺配置环境红项）。
   - 在干净提交上打出消费锚点标签（如 `v2026.12-axis-base`），供 `DeepAxis` / `hj` / `DeepRW` 锁定版本，停止下游被动跟随底层高频重构。
2. **对已超过 2,000 行的 24 个大文件启用只减不增棘轮**
   - 在 `DeepBase` 修改历史大文件或增量切片时，可运行零网关门禁做本地基线防膨胀检查：
     ```cmd
     D:\_Progs\02Business\docs\bin\odd-gate.cmd check-arch --workspace "D:\_Progs\02Business\DeepBase" --ratchet-baseline --summary
     ```
     （针对已提交目录全量巡检时可补充 `--paths Core VCL`。）
   - 若行数为 `<= HEAD`，棘轮放行；一旦增量突破 `HEAD` 且高于阈值，门禁拒绝继续堆砌大文件，强制拆小单元。
3. **Pull-Only（按需修补）策略**
   - `DeepAxis` WP4 收尾、`hj` 与 `DeepRW` 研发期间，**原则上不改动 `DeepBase` 未消费模块**。
   - 仅当真实下游产品遇到确定性编译/运行/界面契约阻塞时，才发小型 `.1` 补丁工单，不借修补顺手重构接口。

---

## 2. DeepAxis 当前消费清单（共 67 个独立 `DeepBase.*` 单元）

以下为 `DeepAxis/src` 实测直接引用的全部 67 个 `DeepBase.*` 单元（Core/Platform 41 项 + VCL/HB 26 项；若计入限定成员调用与注释 `.pas` 路径共 72 个扫描引用），建议作为 `DeepBase` 优先封板与回归绿灯的边界：

### 2.1 Core / Platform / Crypto / Security / LLM / Judge / Persistence（41 项）

- `DeepBase.AIErrorHandler`
- `DeepBase.AutoFix`
- `DeepBase.Commerce.SafeClient`
- `DeepBase.Consts`
- `DeepBase.Crypto.Ed25519`
- `DeepBase.Crypto.JCS`
- `DeepBase.Crypto.RSA`
- `DeepBase.EHAI.Types`
- `DeepBase.Finalize`
- `DeepBase.HB`
- `DeepBase.HB.Choice.Types`
- `DeepBase.HB.Command.Router`
- `DeepBase.HB.CommandPalette.Types`
- `DeepBase.HB.Core`
- `DeepBase.HB.DataState.Types`
- `DeepBase.HB.Floating.Types`
- `DeepBase.HB.Grid.Types`
- `DeepBase.HB.Layout.Types`
- `DeepBase.HB.PageControl.Types`
- `DeepBase.HB.Palettes`
- `DeepBase.HB.Selection.Types`
- `DeepBase.HB.State.Storage`
- `DeepBase.HB.VirtualList.Types`
- `DeepBase.HB.VirtualTree.Types`
- `DeepBase.HB.Waterfall.Types`
- `DeepBase.InitializeOrRaise`
- `DeepBase.Judge.Provider`
- `DeepBase.Judge.Service`
- `DeepBase.Judge.Types`
- `DeepBase.LLM.Client`
- `DeepBase.LLM.Service`
- `DeepBase.LLM.Types`
- `DeepBase.Manager`（含 `DeepBase.Manager.DeepBase.OnLanguageChanged`）
- `DeepBase.Persistence.HB.DisplayState.FileJson`
- `DeepBase.Persistence.Manager.FireDAC`
- `DeepBase.PluginManager`
- `DeepBase.RuntimeContext`
- `DeepBase.SecureMemory`（含 `DeepBase.SecureMemory.SecureClearBytes`）
- `DeepBase.Security`
- `DeepBase.Security.DPAPI`
- `DeepBase.i18n`

### 2.2 VCL / DeepShell / HB UI Controls（26 项）

- `DeepBase.VCL.DeepShell`
- `DeepBase.VCL.DeepShell.Commands`
- `DeepBase.VCL.DeepShell.Events`
- `DeepBase.VCL.DeepShell.Intf`
- `DeepBase.VCL.DeepShell.Types`
- `DeepBase.VCL.HB`
- `DeepBase.VCL.HB.Cards`
- `DeepBase.VCL.HB.CommandPalette`
- `DeepBase.VCL.HB.Controls`
- `DeepBase.VCL.HB.Floating`
- `DeepBase.VCL.HB.Fonts`（含 `SetHbFontRole`）
- `DeepBase.VCL.HB.Grid`
- `DeepBase.VCL.HB.Inputs`
- `DeepBase.VCL.HB.PageControl`
- `DeepBase.VCL.HB.PageHost`
- `DeepBase.VCL.HB.Palettes`
- `DeepBase.VCL.HB.SectionHost`
- `DeepBase.VCL.HB.Splash`
- `DeepBase.VCL.HB.Splitter`
- `DeepBase.VCL.HB.Status`
- `DeepBase.VCL.HB.Text`
- `DeepBase.VCL.HB.Theme`
- `DeepBase.VCL.HB.VirtualList`
- `DeepBase.VCL.HB.VirtualTree`
- `DeepBase.VCL.HB.Waterfall`
- `DeepBase.VCL.LLMSettingsFrame`

> 注：以上清单中，`DeepBase.EHAI.Types`、`DeepBase.HB.*`、`DeepBase.Judge.*` 与 `DeepBase.VCL.HB.*` 已直接承担上游消费契约；此外下节列出 8 个已存在/配套的语义与调度单元（其中 `DeepBase.HB.Choice.Types` 已计入本节 67 项），均需保持签名稳定。

---

## 3. 「懂我」通用语义控件的演进建议：先两产品验证，再进基座

结合 `D:\_Progs\05docs\15-产品设计方法论-懂我设计与验收规范.md`（核心铁律：**「至少两个真实产品验证共性后，再考虑公共实现；不建设隐性用户画像系统」**，以及 `首用 / 少问 / 误解 / 无AI` 四项体验测试），对 `DeepBase` 的建议如下：

1. **禁止在 `DeepBase` 预研抽空建设通用「懂我语义大引擎」**
   - `DeepBase` 内已存在一批可直接承载交互态的原型/半成品原语：
     - [DeepBase.HB.Choice.Types.pas](file:///D:/_Progs/02Business/DeepBase/Core/DeepBase.HB.Choice.Types.pas)
     - [DeepBase.HB.GuidedFlow.Types.pas](file:///D:/_Progs/02Business/DeepBase/Core/DeepBase.HB.GuidedFlow.Types.pas)
     - [DeepBase.HB.MorphShell.Types.pas](file:///D:/_Progs/02Business/DeepBase/Core/DeepBase.HB.MorphShell.Types.pas)
     - [DeepBase.Judge.Orchestration.pas](file:///D:/_Progs/02Business/DeepBase/Core/DeepBase.Judge.Orchestration.pas)
     - [DeepBase.VCL.HB.Choice.pas](file:///D:/_Progs/02Business/DeepBase/VCL/DeepBase.VCL.HB.Choice.pas)
     - [DeepBase.VCL.HB.GuidedFlow.pas](file:///D:/_Progs/02Business/DeepBase/VCL/DeepBase.VCL.HB.GuidedFlow.pas)
     - [DeepBase.VCL.HB.MorphShell.pas](file:///D:/_Progs/02Business/DeepBase/VCL/DeepBase.VCL.HB.MorphShell.pas)
     - [DeepBase.VCL.HB.Waterfall.Card.pas](file:///D:/_Progs/02Business/DeepBase/VCL/DeepBase.VCL.HB.Waterfall.Card.pas)
   - 近期只需保持这些已有单元稳定可编译、不随意改名或推倒重来，**不要**在缺乏两个真实产品共性证伪之前继续在 `DeepBase` 叠新抽象。

2. **让 `AsWish` 协议思维先在 `hj` 与 `DeepRW` 两个真实产品中跑通**
   - `AsWish` 的 [AsWish-SoIs语义帧协议-v0.3.1.md](file:///D:/_Progs/02Business/AsWish/docs/interface/AsWish-SoIs语义帧协议-v0.3.1.md) 已明确定义了值得复用的跨项目最小语义契约：
     - `SoIsFrameEnvelope` 帧信封
     - 四态视图（`normal / loading / empty / error`）与显式可验证边界（`authority_meta`、`blind_spots`）
     - 三层薄接口：`IFrameSurface`、`IProposalEngine`、`IRealityVerifier`
   - 后续协作分工：**产品侧** 先用 `DeepAxis/hj`（高频消费/日常界面）与 `DeepRW`（科研闭环：`Requirement -> Question -> Protocol -> Task -> Material -> Claim -> EvidenceLink -> Risk -> HumanDecision -> Artifact`）分别验证「低打扰提案 / 可纠正反馈 / 无AI降级 / 证据回链」的实际语义帧结构。
   - **基座侧** 等两个产品跑出真实共性字段与交互模式后，再按小切片 PR 回收到 `DeepBase.HB.*` / `DeepBase.VCL.HB.*`，并通过 HyperVTester 池门禁验收。

---

## 4. 下一步建议动作（供 DeepBase 负责人确认）

1. 完成当前 `wip-ledger-20261216.md` 8 项 WIP 落账，解决 WP-D HyperVTester 环境红项（严禁绕过隔离池在宿主机直跑 GUI 测试）。
2. 在清洁提交上标记 `v2026.12-axis-base` 消费锚点。
3. 冻结第 2 节 67 个已消费单元的接口签名，后续仅响应来自 `DeepAxis` / `hj` / `DeepRW` 的显式阻塞 `.1` 工单。
