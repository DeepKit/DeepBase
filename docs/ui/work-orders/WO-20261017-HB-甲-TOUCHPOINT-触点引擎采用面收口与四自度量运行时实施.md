# WO-20261017-HB-乙-TOUCHPOINT：触点引擎采用面收口与四自度量运行时实施（大单）

> 签发：主控 · 2026-10-17 · 承接：**乙**（2026-10-17 午后订正：实际交付方为乙——交付报告 `CodeReview/20261017-AUDIT-乙-TOUCHPOINT-交付报告.md`（结束 14:25:00，未提交，主控已 H15 代订 `52d604d` 并隔离树实测：编译通过、HB.Touchpoint 15/15、FMX.HB.Dialogs 8/8、0 泄漏）；此前「甲已在码实施」的观察实为乙实施态，主控改判记录已订正）
> **⚠ 已合并（2026-10-17 主控）**：本单执行面已由乙交付完毕，并入 `WO-20261017-MC-乙-HBMERGE-HB视觉余量与门禁修复合并大单.md`（T7）做验收遗留收口；本单保留单号追溯。
> 上游依据：`docs/30.touchpoint.md` v2.1（触点观察契约与四自交付质量度量规范，九节结构）
> 定位声明（继承规范 §0）：触点是**交互适配观察点**，四自是 **AI 交付质量检查规则**——绝非商业操纵、绝非自营销诱导。一切埋点本地优先，禁上传。

## 一、目标与现状总判（主控 2026-10-17 零信任亲核）

**引擎已建成、采用面空转**。实测结论：

| 层 | 状态 | 锚点 |
|---|---|---|
| 触点接口/证据结构 | ✅ 已实施 | `Core/DeepBase.HB.Touchpoint.Types.pas:56-67`（`IHbTouchpoint`）/`:72-76`（`IHbTelemetrySink`） |
| 采样引擎（单例/环形缓冲/分级采样/Grid 聚合） | ✅ 已实施 | `Core/DeepBase.HB.Touchpoint.Engine.pas:57-120` |
| 生命周期接线 | ✅ 已实施 | `Core/DeepBase.HB.Lifecycle.pas:31/35` |
| SQLite WAL 持久化 Sink + 会话快照存储 | ✅ 已实施 | `Persistence/DeepBase.Persistence.HBTelemetry.FireDAC.pas:37-70` |
| 引擎单测（7 例：契约/分级/零开销/10 万次聚合/状态槽审计链/防污染） | ✅ 已注册真跑 | `Tests/Test.DeepBase.HB.Touchpoint.pas`（dpr:217） |
| **组件采用面** | ❌ **仅基类接线** | 仅 `VCL/DeepBase.VCL.HB.Controls.pas:101/103/537-550/582` 与 FMX 对应基类调用 `AttachTouchpoint/EmitTelemetry`；其余 ~23 个 VCL + ~17 个 FMX 业务组件（Dialog/VoiceDialog/FacetWaterfall/ChoiceDeck/Grid/CommandPalette/Cards/Inputs/NavTree…）**零触点**——引擎在生产里跑空转 |
| §3 证据驱动 UI 闭环（版本 diff/断点定位） | ❌ 未实施 | 全仓无实现 |
| §4 四自度量（从证据算指标） | ❌ 未实施 | 全仓无实现 |
| §8 黑盒打分模型 | ❌ 未实施 | 全仓无实现 |

**本单目标：把已建成的引擎接进真实组件，并让证据产出四自度量——行为层从「规范定稿」变为「运行可测」。**

## 二、工作内容（四阶段，每阶段独立可验收、独立提交）

### 阶段 A：关键容器触点采用面收口（VCL/FMX 双端对齐）

1. 接入范围按规范 §5 控件四自职责矩阵取关键容器：`THbDialog`/`THbVoiceDialog`/`THbFacetWaterfall`/`THbChoiceDeck`/`THbGrid`/`THbCommandPalette`（VCL 与 FMX 各一份，同源改造）
2. 每个容器实现 `IHbTouchpoint`（或经基类泛化）：`GetBeforeState/GetAction/GetAfterState` 反映真实状态机跃迁；`tlCritical` 触点（确认对话/提交/高危门禁）全量 11 字段，`tlStandard` 轻量 3 字段——分级由引擎既有策略执行，组件只声明级别
3. 退出流（`ExecuteNextAction`/`ExecuteFallbackAction`）接真实动作；fail-closed：未登记触点 `RecordTouchpoint` 拒绝上报（引擎既有行为，禁改）
4. 遥测 Sink 生产接线：应用退出/崩溃路径 best-effort Flush（既有 `FlushSink`/`CheckAutoFlush`），**local-first 铁律**：零 PII、零明文文本、禁任何网络上传代码路径

### 阶段 B：四自度量运行时（规范 §4 口径）

1. 纯函数度量模块（建议 `Core/DeepBase.HB.FourSelf.Metrics.pas`）：从 `TTouchEvidence` 聚合计算四自指标——自发现（SM：无提示探索率）、自承接（SO：零解释完成率）、自成长（SG：二次使用耗时衰减）、低客服（LS：错误自助化解率）；口径逐条对齐规范 §4.1-4.4，**禁自定义公式**
2. 每个指标配单测：构造证据序列 → 指标值手算可复现

### 阶段 C：证据驱动 UI 闭环（规范 §3）

1. 版本差异对比：两版证据集按触点 ID 求 diff（完成率/退出位置分布变化），输出人类可读报告（本地文件/界面，禁自动改 UI）
2. 断点定位：按退出位置聚类，输出 Top-N 卡点（例：80% 用户止步第二步）——定位报告，**决策留人**

### 阶段 D：黑盒打分模型（规范 §8 + `docs/31.hb-test.md`）

G0–G4 五级门禁打分输入来自阶段 B 指标；打分逻辑纯函数 + 单测；**打分只作 AI 交付质量检查，禁接任何营销/诱导决策**

## 三、验收判据（主控亲跑，非采信自报）

1. 阶段 A：`THbDialog` 真开一次确认对话 → SQLite WAL 库出现对应 `TTouchEvidence`（字段/级别正确）；崩溃路径 Flush 后数据不丢（best-effort 口径内）
2. 阶段 B：四指标单测全绿 + 主控抽样手算复现；证据含明文文本/手机号 → 落库前脱敏（既有 `EnableAutoMasking` 路径）断言有效
3. 阶段 C：构造两版合成证据集 → diff 报告正确卡点 Top-N；负例（同版本对比）输出「无显著变化」
4. 阶段 D：G0–G4 打分单测覆盖全档位；证据不足时 fail-closed（禁给合格分）
5. 每阶段：隔离 `--detach` 工作树 @ 目标 commit 编译门 + 既有 HB 测试全绿；VCL/FMX 双端各跑一次真触点

## 四、证据要求

每阶段独立落 `CodeReview/20261017-AUDIT-乙-TOUCHPOINT-阶段X-证据/`：diff、测试原始输出（重定向落盘）、SQLite 证据库查询结果、四指标手算复现表、diff 报告样例。

## 五、边界

- 禁越界：埋点仅观察，禁改写用户输入、禁拦截动作、禁「替用户决策」
- 禁上网：任何阶段不得出现网络上传代码路径（local-first 是铁律不是偏好）
- 禁私减字段：`tlCritical` 11 字段一个不能少；禁为跑通测试降级触点级别
- 铁律：H15 原子提交；零级口径（隔离树 EXIT）；不 push
