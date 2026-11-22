# WO-20261117 ｜ DeepBase Waterfall 向导契约与 Shell Provider 生命周期开发工单

- 日期：2026-11-17
- 状态：`ACCEPTED_WITH_OPEN / OPEN`
- 承接人：待主控指定
- 最新审核：[主控审核报告](D:/_Progs/02Business/DeepBase/CodeReview/20261118-WO-20261117-DeepBase-Waterfall-ShellProvider-Contract-主控审核报告.md)
- 封版进度：[20261119 基线封版裁定](D:/_Progs/02Business/DeepBase/CodeReview/20261119-WO-20261117-基线封版裁定.md)（O1/O2 闭合；O3 入库待授权，状态仍 `ACCEPTED_WITH_OPEN / OPEN`）
- 优先级：P1
- 关联需求：DeepAxis《界面优化指南》`DailyHostFrame`、步骤卡与功能模块内置注册；文档位于 `D:/_Progs/02Business/DeepAxis/docs/界面优化指南.md`。
- 本单只优化 DeepBase 公共契约，不改 DeepAxis 业务流程，不实现商业分发。

## 1. 背景与事实

DeepAxis 计划用 `THbFacetWaterfall` 承载人员名单和嵌套步骤卡，用 DeepShell `IShellMainViewProvider` 物化功能模块主视图。当前 DeepBase 源码存在四个直接缺口：

1. `VCL/DeepBase.VCL.HB.Waterfall.pas` 已定义 `THbWaterfallItemState.wisActive/wisCompleted`，但 `THbWaterfallCard.UpdateCard` 只消费 `IsExpanded/Depth/Title/Summary/Details`，未映射步骤状态。
2. `AddCard` 每调用一次就执行 `RebuildWaterfall`。DeepAxis 每次要装载人员、子步骤和多个分面，缺少一次提交完整集合的批量契约。
3. Waterfall 没有 `THbDataState` 属性，无法如实表达未加载、加载失败、真实空集和已核验数量；现有 `THbVirtualList` / `THbDataGrid` 已复用同一状态类型。
4. `VCL/DeepBase.VCL.DeepShell.MainForm.pas` 只有 `RegisterMainViewProvider`，没有对应注销路径；功能模块停用时无法移除 Provider，也无法确认当前视图是否必须关闭。

DeepBase 旧 BPL 轨道保持冻结：`Core/DeepBase.PluginManager.pas` 与 `Core/DeepBase.Plugins.*` 的生产禁用标记不变。本单不解冻该轨道。

## 2. 目标

1. Waterfall 能表达向导步骤状态，支持批量替换卡片和单卡状态更新。
2. Waterfall 使用既有 `THbDataState` 报告数据真实性，不把空列表伪装成零结果或成功。
3. DeepShell 主视图 Provider 具备最小注销与当前视图回收语义，可支撑内置功能模块停用。
4. 所有行为先落到可自动执行测试，再实现公共 API。

## 3. 非目标

- 不改 `DeepAxis.UI.*` Frame 和业务动作。
- 不设计外部插件包、签名、商店、BPL 装载或热升级。
- 不把 `IShellMainViewProvider` 扩展成商业权益或计费接口。
- 不重写 Waterfall 或 DeepShell；不做无关视觉重构。
- 不触碰 `Core/DeepBase.PluginManager.pas`、`Core/DeepBase.Plugins.*` 冻结面。

## 4. WP1 ｜ Waterfall 步骤状态与批量契约

### 4.1 契约要求

在 `THbFacetWaterfall` 增加最小公共能力，复用 `Core/DeepBase.HB.DataState.Types.pas` 的 `THbDataState`：

```pascal
procedure ReplaceCards(const ACards: TArray<THbWaterfallCardData>);
function SetCardState(const ACardId: string; AState: THbWaterfallItemState): Boolean;
property DataState: THbDataState read FDataState write SetDataState;
```

约束：

- `ReplaceCards` 是唯一批量写入口；一次调用完成解析 `ParentId/Depth/HasChildren`、重建左栏状态所需卡片数据与瀑布视图，不逐卡公开半成品。
- `AddCard` 保留为单卡兼容入口；若后续发现唯一真实调用方只剩迁移代码，删除路径由主控复核后另单处理。
- `SetCardState` 按 Id 精确更新；找不到 Id 返回 False 并产生诊断，不得静默成功。
- 卡片状态必须在视觉上可区分，且不得只靠颜色；至少映射主题色、文字徽标或状态文本其中两项。
- `wisActive` 表示当前步，`wisCompleted` 表示已完成；不得用选中状态代替步骤状态。
- `DataState` 与卡片集合语义一致：未加载、真实空集、读取失败、已核验有数据分别可表达；列表为空但 `DataState` 为 `HasData(0)` 属于失败。
- Snapshot 必须包含卡片状态；Restore 后状态、折叠/展开、聚焦和选区行为不得丢失或错位。
- 不引入新的状态枚举、第二套 DataState 或业务领域字段。

### 4.2 测试先行

新增聚焦测试，建议单元：

- `Tests/Test.DeepBase.VCL.HB.Waterfall.Wizard.pas`

必须覆盖：

1. `ReplaceCards` 按稳定 Id 保留折叠/展开、聚焦、选区和父子层级；异常输入不得破坏旧集合。
2. 重复 Id 拒绝；孤儿 `ParentId` 拒绝或按既有契约显式诊断，不得渲染错父级。
3. `SetCardState` 更新可观测状态；状态徽标在 96/144 DPI 下文字不截断。
4. `DataState` 四态文案由组件呈现或状态访问器可断言；空集合与真实空集分开。
5. Snapshot/Restore 对状态和交互状态往返一致。
6. 批量装载 200 张卡片后可见数量、顺序和深度与输入契约一致。

## 5. WP2 ｜ DeepShell MainView Provider 生命周期

### 5.1 契约要求

在 `TDeepMainForm` 增加最小注销能力：

```pascal
function UnregisterMainViewProvider(
  const AProvider: IShellMainViewProvider): Boolean;
```

约束：

- 按接口实例精确移除，不得只按 `ProviderId` 误删同名 Provider。
- 重复注册同一接口实例拒绝或幂等拒绝，并产生诊断；不允许多份注册。
- 移除时若 `FCurrentMainView` 由该 Provider 创建，先关闭当前主视图；非该 Provider 的当前视图不得被误关。
- 视图控件生命周期保持现状：由 Shell/Owner 释放，Provider 不在注销回调中释放宿主控件。
- 已移除 Provider 不再参与 `OpenView` 匹配；无 Provider 时保持明确诊断，不得崩溃。
- 本 WP 只处理 MainView Provider；Structure/Inspector/Settings 出现真实停用需求时另单扩展。

### 5.2 测试先行

新增聚焦测试，建议单元：

- `Tests/Test.DeepBase.VCL.DeepShell.ProviderLifecycle.pas`

必须覆盖：

1. 注册、打开、注销后再次 `OpenView` 不再命中该 Provider。
2. 同一接口重复注册被拒绝或幂等，且列表只有一份。
3. 当前视图由目标 Provider 创建时，注销后当前视图被关闭；其他 Provider 的视图保持不变。
4. Provider 返回的控件由宿主释放；注销不二次释放。
5. 注销最后一个 Provider 后 Shell 可继续运行并给出可诊断空态。

## 6. 实施纪律

1. 采用 TDD：先提交失败测试和契约断言，再实现；不改断言迁就实现。
2. 只修改本单列出的公共契约和必要测试；不重排无关代码，不格式化范围外文件。
3. 当前分支已有 `VCL/DeepBase.VCL.HB.Waterfall.pas` 和 `VCL/DeepBase.VCL.DeepShell.MainForm.pas` 本地改动。开工前必须列出与本单相关差异，经主控确认基线；不得覆盖、回滚或夹带他人改动。
4. 中文 Delphi 源码保持 UTF-8 BOM；编译前运行既有 BOM 守卫，编译后运行既有乱码扫描。
5. 保持现有公共 API 兼容；破坏性变更必须先在测试中证明调用方影响并经主控裁定。
6. 不在工单执行中重开旧 BPL 轨道，不引用被冻结单元。

## 7. 验收判据

- WP1、WP2 新增测试全部通过；失败/异常路径有独立断言。
- 受影响模块编译 `dcc64` 0 error；原始 stdout 与退出码留档。
- 测试输出 XML 与 stdout 原件留档；逐例结果可解析。
- 不引入新跳过用例；如有环境不可执行项，逐条登记 `NOT_VERIFIED`、缺件名和根因。
- Waterfall/DeepShell 快照与状态访问可在无干扰后台环境验证；真实桌面点击不在本单范围。
- 提供变更文件清单、输入基线、产物 SHA256、命令、时刻和退出码。
- 报告不得以总体 PASS 掩盖未验项；存在未清债务时状态只能为 `OPEN` 或 `ACCEPTED_WITH_OPEN`。

## 8. 证据落点

- 报告：`CodeReview/20261117-WO-20261117-DeepBase-Waterfall-ShellProvider-Contract-请求审核报告.md`
- 证据：`ci-logs/WO-20261117-DeepBase-Waterfall-ShellProvider-Contract/`
- 工单状态、测试总数、失败项与债务只在本单和验收报告中维护；不另建第二台账。

## 9. 完成定义

- Waterfall 可承载 DeepAxis 步骤向导的状态、批量装载和真实数据态。
- DeepShell Provider 可按内置功能模块边界注册与注销。
- 冻结 BPL 轨道未被启用。
- 全部验收证据可独立复跑，`not_verified` 清单闭合或明确移交后续工单。