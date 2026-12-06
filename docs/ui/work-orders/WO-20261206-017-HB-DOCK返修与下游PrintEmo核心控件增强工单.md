# WO-20261206-017 · HB · `WO-20261204-DOCK` 返修收口与下游 PrintEmo 通用核心控件增强

- 提单方：PrintEmo（打印易）产品负责人，2026-12-06（经 Antigravity 逐源码核查后起草）
- 开发：HB
- 基准：DeepBase 主线 `088c220d`（`WO-20261205-016` 签收后 HEAD，开工时记录精确 commit）
- 优先级：**P0（WP1 DOCK 返修 + WP2 PageControl 关闭与几何接口）/ P1（WP3~WP5 通用控件增强）**
- 关联上游工单：
  - `CodeReview\20261204-WO-20261204-DOCK-HB-交付报告.md`（此前独立审核结论：`REQUEST_CHANGES`）
  - `D:\_Progs\02Business\PrintEmo\docs\工单\WO-20261206-0001-V1客户端全量生产闭环大工单.md`（下游消费方）
- 交付报告：`CodeReview\20261206-WO-20261206-017-HB-交付报告.md`
- 证据目录：`CodeReview\20261206-WO-20261206-017-HB-证据\`
- 预编译产出：`TestResults\dcu64\`（验收通过后同步重编就绪，供下游 PrintEmo 直连消费）
- 提交：全量门禁通过后由 HB 提交，主控事后独立复核

---

## 一、背景与目标

下游产品 PrintEmo V1.0 已完成主壳 `WO-20261205-0001` 闭单并进入全量生产闭环（`WO-20261206-0001`）。在真实落地与审核过程中，除 `WO-20261204-DOCK` 尚有 `REQUEST_CHANGES` 待返修外，还暴露了若干**具有跨产品通用价值的 HB VCL 控件缺口**（迫使下游写 hack 复制 HB 私有公式或拼凑替代控件）。

**本单目标（按工作包优先级推进）**：
1. **WP1（P0）**：彻底闭环 `WO-20261204-DOCK` 独立审核的全部 2 项 P1、2 项 P2、1 项 P3 问题，为 PrintEmo Phase 4 / V1.1 及其他下游提供可靠的多屏悬浮窗与停靠底座。
2. **WP2（P0）**：补齐 `THbPageControl` 原生关闭 `×` 绘制/命中/`OnTabClose` 触发、公开几何查询接口与可选每标签强调色条，消除下游复制私有 `GetTabRect` 公式的脆性 hack。
3. **WP3（P1）**：增强 `THbSectionHost` 向导瀑布流能力（单步聚焦、步骤徽章/摘要/完成态、Tab 入内与 `ChangeScale` DPI 适配），直接支撑分步向导类应用。
4. **WP4（P1）**：增强 `THbNavTree` Mini Rail 窄轨（图标+短字双行、底角固定组、主题动态刷新）与 `THbChip` 浅底主色字选中态变体（对齐 iOS 轻量化视觉）。
5. **WP5（P1）**：为 `THbDataGrid` 增加行级语义告警状态回调与非编辑态整表粘贴钩子/`ScrollToRow`，支撑高密度批量数据核对场景。

---

## 二、硬约束（违反即打回）

1. **严格向后兼容**：所有新增属性/回调必须有安全默认值，不得破坏既有宿主（DeepPulse、DeepAxis、Assayer、PrintEmo `WO-0001`）的既有行为与编译接口。
2. **严禁业务侵入**：所有增强均为通用 UI 框架能力，禁止出现 `PrintEmo` 专属业务名词、固定文案或写死行业场景色。
3. **严禁硬编码 RGB**：所有新增绘制（关闭按钮悬停、单步聚焦描边、完成态绿勾、软选中底色、表格告警行）一律走 `THbTheme.Tokens.*`（含 `ios-light` / `ios-dark` 及既有主题），满足 WCAG AA 对比度门禁。
4. **Per-Monitor V2 DPI 与零泄漏**：所有新增/修改控件必须正确响应 `CurrentPPI` / `ChangeScale` / `WM_DPICHANGED`，GDI/GDI+ 对象随主题与 DPI 变更安全释放，零泄漏。
5. **编码与构建门禁**：
   - 含中文 `.pas` 必须 UTF-8 BOM（`python scripts/check_pas_bom.py --fix` 输出 `BAD=0`）；
   - 全量包与单测编译 **0 Error / 0 Warning / 0 Hint**；
   - 非 CI 与 CI 单元门禁各一轮 `failures=0 errors=0`；
   - 更新 `TestResults\dcu64\` 并验证下游引用无接口断链。

---

## 三、工作包与具体要求

### WP1（P0）· 闭环 `WO-20261204-DOCK` 返修项（`VCL\DeepBase.VCL.HB.Floating.pas` 及 Dock 相关单元）

对应此前对 `CodeReview\20261204-WO-20261204-DOCK-HB-交付报告.md` 的 `REQUEST_CHANGES` 全部项：

1. **[P1-1] `THbFloatingForm` 关闭生命周期收敛**：
   - 覆写 `DoClose(var Action: TCloseAction)` 统一派发 `OnFloatingClose`；
   - 修复 `KeyDown` 响应 `VK_ESCAPE` 时与 `Close` 路径造成 `OnFloatingClose` / 关闭回调**双触发**的缺陷（加入重入/已关闭守卫，并补单测断言关闭回调仅触发 1 次）。
2. **[P1-2] `ShowNoActivate` 保留 `Topmost` Z 序**：
   - 修复 `ShowNoActivate` 固定传 `HWND_TOP` 导致覆盖已开启 `FOptions.Topmost` 的缺陷：若 `FOptions.Topmost` 为 `True` 须使用 `HWND_TOPMOST`（否则 `HWND_TOP`），并保持 `SWP_NOACTIVATE` 不抢焦点；补反事实测试断言 `SetTopmost(True)` 后调用 `ShowNoActivate` 仍具 `WS_EX_TOPMOST`。
3. **[P2-1] `WM_DISPLAYCHANGE` 多屏变化钳位**：
   - 在 `THbFloatingForm` / `THbFloatingWindowManager` 接入 `WM_DISPLAYCHANGE`（分辨率变更、拔副屏、主副屏重排），自动触发 `ClampToMonitor` / `ClampAllToMonitors`，确保悬浮窗永不丢失在屏外。
4. **[P2-2] 鼠标拖拽停靠与标签重排交互对齐**：
   - 明确补齐或以受控交互闭环完成鼠标拖拽停靠与标签拖拽重排（若其中某子项设计上仅保留 API 级，须在文档与单测边界如实标注，禁止在报告中超口径宣称）。
5. **[P3] 交付报告与门禁证据闭环**：
   - 报告中的测试数、编译日志、失败/警告数必须与原始落盘证据逐项一致，附可执行复现命令。

---

### WP2（P0）· `THbPageControl` 关闭按钮闭环、几何接口开放与场景强调色条（`VCL\DeepBase.VCL.HB.PageControl.pas` / `DeepBase.HB.PageControl.Types.pas`）

**现状核查**：当前 `AddTab(..., AClosable)` 虽预留了 18 DIP 宽度，但从未绘制 `×`、未做关闭区命中测试、从未触发 `OnTabClose`；且 `GetTabRect` / `GetTabAt` / `ScaleDIP` 均为 `private`，导致下游 PrintEmo 被迫在子类复制私有布局公式。

1. **原生可关闭标签闭环**：
   - 当 `Tab.Closable = True` 时，在标签右侧 18 DIP 关闭位绘制清晰 `×` 图标（支持默认态/悬停态/活动态主题色，高 DPI 矢量或居中绘制不偏移）；
   - `MouseMove` 跟踪关闭按钮悬停索引并在离开时刷新；
   - `MouseDown` 优先命中关闭按钮区域，命中后触发 `OnTabClose(Self, Index, CanClose)`（不误切活动标签）；`CanClose = True` 时移除标签或交由既有契约处理（并在文档明确 `RemoveTab` 责任归属，避免双删）；
   - 可选支持 `HideCloseWhenSingleTab: Boolean`（默认 `False` 保持兼容；开启时仅 1 个标签时不绘制也不响应关闭）。
2. **开放几何查询接口**（改为 `public` 或 `protected`，推荐 `public`）：
   - `function GetTabRect(Index: Integer): TRect;`
   - `function GetCloseButtonRect(Index: Integer): TRect;`（不可关闭或越界返回 `TRect.Empty`）
   - `function HitTestTab(X, Y: Integer): Integer;`（与 `GetTabAt` 统一）
   - 保证 `Paint` 与命中测试共用同一套几何计算，杜绝绘制与点击偏移。
3. **可选每标签顶部强调色条（`AccentColor`）**：
   - 在 `THbTabItemData` 增加 `AccentColor: TAlphaColor`（默认 `0`，不绘制，完全兼容旧调用）；提供 `SetTabAccentColor(Index: Integer; AColor: TAlphaColor)` 或 `AddTab` 重载；
   - 非 `0` 时在标签顶部绘制 `ScaleDIP(2.5)` 圆角/平齐强调色条：活动标签全色显示，非活动标签按低不透明度（如 ~40% 混色到标签底色）渲染，不抢活动焦点。

---

### WP3（P1）· `THbSectionHost` 瀑布流向导能力增强（`VCL\DeepBase.VCL.HB.SectionHost.pas` / `DeepBase.HB.SectionHost.Types.pas`）

**现状核查**：当前 `THbSectionHost` 已具备基础折叠、非所有权托管与上下键切换，但缺少分步向导所需的单步聚焦、步骤徽章/摘要/状态可视化及 `ChangeScale` DPI 响应。

1. **单步聚焦模式**：
   - 新增 `SingleFocusMode: Boolean`（published，默认 `False` 向后兼容）；为 `True` 时展开某段自动收起其余所有段，并只触发一次布局重算（内部 `BeginUpdate`/`EndUpdate` 防抖）。
2. **步骤元数据与状态展示**（扩展 `THbSectionDef` 与设置方法）：
   - `StepBadge: string`（如 `'1'`、`'2'`，为空时不画徽章）；
   - `SummaryText: string`（折叠态或标题右侧以 `InkMuted` 展示一行摘要）；
   - `StepState: THbSectionStepState = (ssNormal, ssActive, ssCompleted, ssWarning)`：`ssCompleted` 徽章渲染成功态绿勾（取自主题 Success token），`ssActive`/展开焦点段渲染克制的主色聚焦描边。
3. **键盘与 DPI 补齐**：
   - 覆写 `ChangeScale(M, D: Integer; isDpiChange: Boolean)`，DPI 变更时重算头部高度、滚动偏移与子内容区布局；
   - 补齐键盘体验：`↑`/`↓` 在段头间移动，`Enter`/`Space` 展开/收起，段展开后按 `Tab` 可顺畅进入段内首个可聚焦子控件。

---

### WP4（P1）· `THbNavTree` Mini Rail 增强与 `THbChip` 柔和选中态（`VCL\DeepBase.VCL.HB.NavTree.pas`、`VCL\DeepBase.VCL.HB.Controls.pas`）

**现状核查**：`THbNavTree` 在 `IsCollapsed=True` 下不支持图标+短字双行堆叠与底角固定项，且未订阅主题切换刷新字体；`THbChip.Selected` 仅支持强实心主色块，缺少 iOS 风格的柔和浅底选中态。

1. **`THbNavTree` Mini Rail 增强**：
   - 新增 `MiniRailShowCaption: Boolean`（默认 `False` 兼容旧窄轨），开启时在 `56 DIP` 窄轨中垂直居中绘制图标（或首字/图标符号占位）+ 小号短标题（约 9~10pt）；
   - 新增底角固定项分组 `AddFooterItem(const AId, ATitle: string; ...)`，独立停靠在左轨底部并带分割线（适合“生态/设置”等非工作区入口，不随主导航区混排）；
   - 订阅 `THbTheme.AddListener`（析构时 `RemoveListener`），主题切换时安全重建缓存画刷/字体并重绘。
2. **`THbChip` 选中样式变体**：
   - 新增 `SelectedStyle: THbChipSelectedStyle = (csSolid, csSoftTinted)`（默认 `csSolid` 兼容旧样式）；
   - `csSoftTinted` 在 `Selected = True` 时使用主色浅混底色（浅色/深色主题均通过 AA 文本对比度）+ 主色文字与轻边框，贴合 iOS 轻量分段/左轨高亮观感。

---

### WP5（P1）· `THbDataGrid` 行级语义高亮与整表粘贴钩子（`VCL\DeepBase.VCL.HB.Grid.pas`）

**现状核查**：`THbDataGrid` 已有虚拟行、Checkbox 与内联编辑，但缺少业务行级校验高亮与剪贴板整表粘贴事件入口。

1. **行级语义状态**：
   - 新增 `THbGridRowState = (grsNormal, grsWarning, grsError)` 与回调 `OnGetRowState(Sender: TObject; ARow: Integer; var AState: THbGridRowState)`；
   - `grsWarning` / `grsError` 使用主题 Warning/Danger 令牌绘制柔和行背景及左侧 3 DIP 状态色条（不压死文字对比度）。
2. **整表粘贴钩子与定位**：
   - 新增 `OnPasteText: THbGridPasteTextEvent`（`procedure(Sender: TObject; const AText: string; AStartRow, AStartCol: Integer; var Handled: Boolean) of object`），在非单元格编辑态按 `Ctrl+V` 读取剪贴板文本并派发，供下游执行多行解析与前导零保护；
   - 公开 `procedure ScrollToRow(ARow: Integer; ASelect: Boolean = True)`，便于下游实现“一键定位首个超框/缺图行”。

---

## 四、验收标准与必含反事实用例

1. **WP1（DOCK）**：
   - `THbFloatingForm` ESC 关闭仅触发 1 次 `OnFloatingClose`（单测）；
   - `SetTopmost(True)` + `ShowNoActivate` 后 `WS_EX_TOPMOST` 仍为真且不抢主窗焦点（反事实单测）；
   - 模拟 `WM_DISPLAYCHANGE`（屏外坐标）后窗口被自动钳回可见工作区（反事实单测）。
2. **WP2（PageControl）**：
   - `AClosable=True` 时 `GetCloseButtonRect(i)` 非空、命中触发 `OnTabClose` 且 `CanClose=False` 时标签保留（反事实）、`CanClose=True` 时正确关闭；`HideCloseWhenSingleTab=True` 时仅剩 1 标签 `GetCloseButtonRect(0)` 返回空；
   - `AccentColor` 渲染与无色条默认态回归通过。
3. **WP3（SectionHost）**：
   - `SingleFocusMode=True` 展开段 B 自动收起段 A；`SingleFocusMode=False` 允许双开（反事实）；
   - `ChangeScale(144, 96, True)` 与回缩 `ChangeScale(96, 144, True)` 后头高与布局无漂移。
4. **WP4（NavTree & Chip）**：
   - `AddFooterItem` 命中与主列表隔离、主题切换无 GDI+ 句柄泄漏；`csSoftTinted` 在 `ios-light`/`ios-dark` 下对比度达标。
5. **WP5（DataGrid）**：
   - `OnGetRowState` 返回 `grsError` 行正确绘制且不影响未回调默认行；`Ctrl+V` 触发 `OnPasteText`；`ScrollToRow` 越界索引安全钳位不抛异常（反事实）。
6. **全库门禁与下游验证**：
   - `check_pas_bom.py` `BAD=0`；
   - 全量编译 0 Error / 0 Warning / 0 Hint；非 CI 与 CI 全量单测 `failures=0 errors=0`；
   - 重新生成 `TestResults\dcu64\`，并在交付报告中记录新基准 commit，供 PrintEmo 验证 `build.bat` 零回归通过。
