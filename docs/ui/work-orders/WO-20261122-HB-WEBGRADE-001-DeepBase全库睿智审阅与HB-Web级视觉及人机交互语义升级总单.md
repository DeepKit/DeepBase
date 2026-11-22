# WO-20261122-HB-WEBGRADE-001 ｜ DeepBase 全库睿智审阅与 HB Web 级视觉、人机交互语义及多屏 DPI 自适应升级总单

- **状态**：`COMPLETED`（2026-11-22 全部 6 个睿智工作包均走完封版睿智工作流 `ruizi.cmd` + 真实 Delphi 13.1 Win64 `dcc64` 编译 + SPW H1–H5 三异族盲审签发 `issued` 证书 + 异族主审 `approve` 集成，待人类审阅后提交）
- **日期**：2026-11-22
- **目标仓库**：[`D:\_Progs\02Business\DeepBase`](file:///D:/_Progs/02Business/DeepBase)
- **执行引擎**：封版睿智工作流 [`D:\BCW\runs\ruizi\release-8825\09_工程脚本\ruizi\ruizi.cmd`](file:///D:/BCW/runs/ruizi/release-8825/09_工程脚本/ruizi/ruizi.cmd)（`dcd04b98`，支持大仓 $\le 1.6\text{s}$ 快照、`Search-Replace` 补丁、UTF-8 BOM 自动保留、9000/8787 免费优先 + `hanbao`/`duojie` 兜底、SPW H1–H5 异族盲审）
- **关联母规范**：
  - [`docs/29.ui.HB视觉基础设施-总设计与原生桌面全景架构书.md` (v3.3)](file:///D:/_Progs/02Business/DeepBase/docs/29.ui.HB视觉基础设施-总设计与原生桌面全景架构书.md)（§3.4 Web 级微质感管线 / §3.5 交互语义与 `THbFlexPanel` / §3.6 Per-Monitor v2 高 DPI 与多屏自适应）
  - [`docs/29.ui-runtime.md` (v2.2)](file:///D:/_Progs/02Business/DeepBase/docs/29.ui-runtime.md)（§6 Web 级矢量微质感管线与 Per-Monitor v2 动态 DPI 运行时契约）
  - [`docs/28.ui.HB视觉基础设施-下游软件集成统一指南.md` (v1.4)](file:///D:/_Progs/02Business/DeepBase/docs/28.ui.HB视觉基础设施-下游软件集成统一指南.md)（§6 四层多屏 DPI 自适应与 `THbFlexPanel` 集成规范）
  - [`docs/95.ui.桌面优先设计原则-v1.md`](file:///D:/_Progs/02Business/DeepBase/docs/95.ui.桌面优先设计原则-v1.md)（P9 系统公民）
  - [`docs/ui/HB-界面公共能力基线台账.md`](file:///D:/_Progs/02Business/DeepBase/docs/ui/HB-界面公共能力基线台账.md)
  - [`AGENTS.md`](file:///D:/_Progs/02Business/DeepBase/AGENTS.md)

---

## 0. 背景与源码级根因诊断

### 0.1 架构红线校准
- **Delphi 单文件行数阈值放宽至 3000 行**：按老板 2026-11-22 指令，`AGENTS.md` 中 Delphi（`.pas`/`.dpr`）单文件结构审查阈值由 2000 行放宽至 **3000 行**（当前全库除第三方 `Libs/JsonDataObjects.pas` 与自动生成 `Features/UIAutomationClient_TLB.pas`、探针 `HB.UIShellProbe.dpr` 外，全部核心业务与 HB 单元均在 3000 行以内，无需为凑行数做机械拆分）。
- **UTF-8 BOM 防腐硬纪律**：全库扫描发现 **55~68 个含非 ASCII（中文）字符的 `.pas`/`.dpr` 缺失 UTF-8 BOM（`\xef\xbb\xbf`）**，需统一纳入 `Scripts/check_pas_bom.py --fix` 防腐收口。

### 0.2 为什么当前 VCL/HB 界面“看起来像 90 年代传统软件”且“多屏/高 DPI 缩放下窗体与控件变化不合理”？（6 大源码级根因）

| 编号 | 根因分类 | 源码精确落点 | 视觉、交互与跨屏 DPI 劣化表现 |
| :---: | :--- | :--- | :--- |
| **RC-1** | **假矢量渲染（退化回 1990s Win32 GDI `RoundRect` / `Ellipse`）** | `VCL/DeepBase.VCL.HB.Controls.pas:1160,1169`<br>`VCL/DeepBase.VCL.HB.Cards.pas:452`<br>`VCL/DeepBase.VCL.HB.VirtualList.pas:88-103,1695,1892`<br>`VCL/DeepBase.VCL.HB.CommandPalette.pas:479,520`<br>`VCL/DeepBase.VCL.HB.Gate.pas:447`<br>`VCL/DeepBase.VCL.HB.ShareCard.pas` | 表面导入 `Winapi.GDIPOBJ`，实际 `Paint` 直接调 Win32 GDI `RoundRect(DC, 0, 0, Width, Height, ...)`：① **0 亚像素抗锯齿**，圆角边缘呈台阶状狗牙锯齿；② 贴 `0..Width/Height` 整数边界绘制，圆角四切点被窗口矩形削平；③ `ColorToRGB(AlphaColorToColor(...))` 强行剥离 Alpha 通道，半透明边框退化为死板实色粗框。 |
| **RC-2** | **人机交互语义断层（禁用态同色、无手型光标、全员粗体、0ms 生硬跳变）** | `VCL/DeepBase.VCL.HB.Controls.pas:1057-1060, 1183` | ① `THbButton` 的 `bkPrimary` 在 `csDisabled` 与 `csNormal` 下赋了完全相同的 `Tokens.Primary` + `Tokens.OnPrimary`，禁用后外观毫无变化；② 全系可点击控件未设 `Cursor := crHandPoint`；③ 所有按钮不论主次一律强制 `[fsBold]` + GDI `DrawTextW`，中文雅黑粗体发虚拥挤；④ Hover/Pressed 无 150ms 缓动过渡。 |
| **RC-3** | **空间层次与微质感缺失（`THbCard.Elevation` 空转）** | `VCL/DeepBase.VCL.HB.Cards.pas:74, 364-454` | `THbCard` 声明了 `property Elevation: Integer`，但在 `Paint` 中完全未消费 `FElevation`！缺少现代 Web（Shadcn/Linear）标志性的 **Ambient+Key 双层环境柔光阴影 + 1px Alpha 发丝边框 + 顶部 1px 微高光（Specular Rim）**。 |
| **RC-4** | **原生 VCL 灰底旧控件混排污染** | `VCL/DeepBase.VCL.DeepShell.MainForm.pas:87-114`<br>`VCL/DeepBase.VCL.HB.VirtualList.pas:80-82`<br>`VCL/DeepBase.VCL.HB.CommandPalette.pas:76`<br>`VCL/DeepBase.VCL.HB.Gate.pas:79` | `TDeepMainForm` 主壳仍暴露原生 `TPanel`、`TStatusBar`、`TMemo`、`TTreeView`、`TStringGrid`；`THbVirtualList` / `THbCommandPalette` / `THbGatePanel` 内部直接嵌了原生 `TPanel` + `TLabel`，破坏整体现代视觉一致性。 |
| **RC-5** | **缺少 Web Flexbox/Gap 布局容器与线性矢量图标** | `VCL/DeepBase.VCL.HB.*` 全系 | 缺少声明式 `THbFlexPanel`（`Direction`/`Gap`/`Padding`/`AlignItems`）与按钮 `AutoFitPadding`，界面靠手算 `Left/Top` 堆砌；缺少内置 1.5px 线性矢量图标（Lucide 风格），纯文字界面单调乏味。 |
| **RC-6** | **Per-Monitor v2 高 DPI 缩放与多显示器跨屏自适应断层（5 项子根因）** | **① 0 处覆写 `ChangeScale`/`WM_DPICHANGED`**：`VCL/DeepBase.VCL.*.pas` 全 86 个单元无一覆写 `ChangeScale` 或处理 `WM_DPICHANGED`<br>**② 构造函数一次性算死物理像素**：`THbCommandPalette:367`、`THbGatePanel:288`、`THbVirtualList`、`THbDataGrid`、`THbPageControl` 在 `Create` 中算死 `FRowHeight` / `FHeaderHeight`<br>**③ 18 处硬读主屏 `Screen.PixelsPerInch`**：`HB.Waterfall.pas`×8、`HB.Tray.pas`×4、`HB.Dialogs.pas`×2、`HB.NavTree.pas`×1、`HB.Splitter.pas`×1、`DeepShell.ToolWindow.pas`×2<br>**④ 原生子句柄未联动**：`THbEdit.FInnerEdit: TEdit`（`HB.Inputs.pas:114`）跨屏未重算 `Font.Height` 与垂直居中<br>**⑤ 窗体持久化裸物理像素**：`TFormStateHelper`（`FormStateHelper.pas:388-491`）直接读写物理像素 `Width`/`Height`，未保存 `SavedPPI` / 逻辑 DIP | ① 窗口从 100% 屏拖到 150%/200% 4K 屏时，`Paint` 里字体按新 `CurrentPPI` 放大，但行高、表头高、卡片高度仍锁死在 96-DPI 像素，导致**文字上下严重截断、行距挤压重叠**；<br>② 副屏打开弹窗、瀑布流或托盘菜单时，仍按主屏 `Screen.PixelsPerInch` 缩放，导致**副屏控件比例失真**；<br>③ 在 4K 200% 屏关闭软件、下次在 1080P 100% 屏启动（或反之）时，`TFormStateHelper` 直接套用旧物理像素，导致**窗口爆出屏幕边界或缩成邮票大小**。 |

---

## 1. 六大并进工作包（WP-1 ~ WP-6）实施计划

六个工作包在同一总单下按序闭环推进，每步均通过封版睿智工作流（`ruizi.cmd`）+ SPW 确定性门禁（`dcc64` 编译 / 探针 / 单测）+ H5 三异族盲审验收：

### WP-1：全库睿智自动化探针与 HB 深度审阅台账（`RZC-DEEPBASE-HB-AUDIT-001`）
- **目标**：构建可重复执行的确定性静态审计探针 `Tools/HbWebGradeAudit.py`（及配套 `Tests/test_hb_webgrade_audit.py` 反事实单测），对 `DeepBase` 全库做机器级扫描并产出审阅基线报告。
- **探针覆盖 6 项硬指标**：
  1. `GDI_JAGGED_CALLS`：精确定位 `VCL/DeepBase.VCL.HB.*.pas` 中所有残留的 `Winapi.Windows.RoundRect`、`Winapi.Windows.Ellipse`、Alpha 剥离点；
  2. `SEMANTIC_DEFECTS`：扫描 `csDisabled` 同色、缺失 `crHandPoint`、未消费的 `FElevation`、强制 `[fsBold]` 等交互语义缺陷；
  3. `LEGACY_VCL_MIXING`：扫描 HB 与 `DeepShell` 中混用的原生 `TPanel` / `TStatusBar` / `TStringGrid` / `TTreeView`；
  4. `DPI_MULTIMON_DEFECTS`：扫描 `VCL/` 下所有 `Screen.PixelsPerInch` 静态主屏读取点、`ChangeScale` 覆写缺失与 `TFormStateHelper` 裸像素持久化；
  5. `BOM_VIOLATIONS`：扫描全库含非 ASCII 字符但缺失 UTF-8 BOM 的 `.pas`/`.dpr`；
  6. `LOC_3000_GUARD`：按 3000 行新基线校验全库核心 `.pas` 单元。

### WP-2：Web 级亚像素矢量微质感合成管线（`RZC-DEEPBASE-HB-VECTOR-002`）
- **目标**：在 `VCL/DeepBase.VCL.HB.Controls.pas`、`VCL/DeepBase.VCL.HB.Cards.pas`、`VCL/DeepBase.VCL.HB.CommandPalette.pas`、`VCL/DeepBase.VCL.HB.Gate.pas`、`VCL/DeepBase.VCL.HB.VirtualList.pas`、`VCL/DeepBase.VCL.HB.ShareCard.pas` 中**彻底清零 Win32 GDI `RoundRect`**，升级为 Web 级亚像素 GDI+ 矢量合成管线。
- **核心改动**：
  1. **`THbCustomControl` 统一矢量绘制原语**：
     - 新增 `DrawWebRoundedSurface(AGraphics, ARect, ARadius, ABgColor, ABorderColor, AElevation, AIsDark)`：内置 `+0.5f` 像素中心缩进（杜绝 HWND 边界裁切）、**Ambient + Key 双层柔光阴影**、**1px Alpha 发丝边框**与**顶部 1px Specular 微高光**；
     - 采用 `SmoothingModeAntiAlias` + `PixelOffsetModeHalf` + `TextRenderingHintClearTypeGridFit` 与自然字重（主操作 SemiBold/Medium，次级操作 Regular）。
  2. **`THbButton.Paint`、`THbCard.Paint`、`THbCommandPalette.Paint`、`THbGatePanel.Paint` 重构**：
     - `THbCard` 真实兑现 `Elevation = 0..3` 的多层柔和阴影与微高光边缘；
     - `THbButton` 全面切换至亚像素抗锯齿圆角、柔和阴影与 ClearType 矢量文字。

### WP-3：人机交互语义与 150ms 微动效引擎（`RZC-DEEPBASE-HB-SEMANTICS-003`）
- **目标**：让每个交互控件具备现代 Web 级“可感知、有反馈、有呼吸”的交互语义。
- **核心改动**：
  1. **状态语义修正**：修复 `THbButton` 各 `Kind`（`bkPrimary` / `bkGhost` / `bkSoft` / `bkDanger` / `bkRecommended`）在 `csDisabled` 下的 40% Alpha 降噪与对比度收敛；
  2. **手型光标与焦点环语义**：所有可点击 HB 控件（`THbButton`、`THbDualButton`、`THbChip`、`THbCheckBox`、`THbToggleSwitch`）默认 `Cursor := crHandPoint`；键盘焦点环（`FocusRing`）支持外扩 2px 柔和光晕；
  3. **150ms 60fps 缓动过渡（Micro-Transition）**：在 `THbCustomControl` 内建轻量级 Hover/Press 进度插值因子 `FHoverProgress: Single`（`0.0..1.0`，复用 `THbPerfTier.CanAnimate`），背景色、边框色与微阴影随鼠标进出平滑插值；
  4. **`AutoFitPadding` 动态呼吸留白**：`THbButton` 与 `THbChip` 支持根据文本 + 图标测量宽度自动加上水平 `SpaceM`/`SpaceL` 留白，消除文字贴边与截断。

### WP-4：内置 1.5px 线性矢量图标与 Web Flex/Gap 布局器（`RZC-DEEPBASE-HB-LAYOUT-ICON-004`）
- **目标**：补齐现代 Web 界面两大视觉支柱——**精致线性矢量图标**与**Flex/Gap 几何栅格布局**。
- **核心改动**：
  1. **内置 Lucide 风格 1.5px 线性矢量图标引擎**：在 `THbCustomControl` / `VCL/DeepBase.VCL.HB.Controls.pas` 提供纯 GDI+ 矢量路径图标绘制 `DrawHbVectorIcon(AGraphics, AIconName, ARect, AColor, AStrokeWidth)`（内置 `search`、`check`、`close`、`plus`、`refresh`、`settings`、`sparkles`、`alert-triangle`、`info`、`chevron-right`、`chevron-down`、`filter`、`trash`、`external-link`、`user`、`shield` 等高频图标），`THbButton.IconName` / `THbEdit` / `THbEmptyState` 直接可用；
  2. **`THbFlexPanel` 声明式 Flex/Gap 容器**：支持 `Direction (fdRow, fdColumn)`、`Gap`（默认 `SpaceS = 8 DIP`）、`Padding`（默认 `SpaceM = 14 DIP`）、`AlignItems (faStart, faCenter, faStretch)`，子控件自动按 4px/8px 网格对齐排布。

### WP-5：`DeepShell` / `THbVirtualList` 原生旧控件清零与全库 UTF-8 BOM 防腐收口（`RZC-DEEPBASE-HB-SHELL-BOM-005`）
- **目标**：消除原生灰底控件破坏整体视觉的“短板效应”，并闭合全库含中文源码的 UTF-8 BOM 缺口。
- **核心改动**：
  1. `THbVirtualList` 顶部批量操作栏与自绘细滚动条（Overlay Thin Scrollbar）全面接入 HB Token 表面色与抗锯齿圆角；
  2. `TDeepMainForm`（`DeepShell`）顶栏、分割条、状态带全面应用 `THbTheme.Tokens` 表面与边框令牌；
  3. 执行 `python Scripts/check_pas_bom.py --fix`，修复全库缺失 `\xef\xbb\xbf` BOM 的 `.pas`/`.dpr` 文件，确保 100% 零违例。

### WP-6：Per-Monitor v2 高 DPI 缩放与多屏窗体/控件自适应根治（`RZC-DEEPBASE-HB-DPI-MULTIMON-006`）
- **目标**：彻底解决混合多屏（100% ⇄ 125% ⇄ 150% ⇄ 175% ⇄ 200% DPI）下跨屏拖拽、副屏弹窗与重启恢复时“窗体爆屏/缩成邮票、控件行高锁死裁切文字、反复跨屏尺寸漂移”问题。
- **核心改动**：
  1. **基类 `THbCustomControl` 动态 DPI 生命周期闭环（`VCL/DeepBase.VCL.HB.Controls.pas`）**：
     - 覆写 `ChangeScale(M, D: Integer; isDpiChange: Boolean)`，新增虚方法 `UpdateDpiMetrics(ANewPPI: Integer)`；
     - 所有几何度量（行高、表头高、Gap、Padding、圆角、缩进）一律以 **96-DPI `Single` 浮点 DIP** 存储，在 `UpdateDpiMetrics` 中按 `Round(Dip * ANewPPI / 96.0)` 单次幂等求值（严禁整数累乘 `M / D`），当 `AutoFitPadding = True` 时自动按新 PPI 重算控件最佳尺寸；
     - `THbFlexPanel.UpdateDpiMetrics` 按新 PPI 缩放 `Gap`/`Padding` 并执行单遍无闪烁 `Reflow`。
  2. **清零全库 18 处 `Screen.PixelsPerInch` 静态主屏耦合**：
     - 将 `VCL/DeepBase.VCL.HB.Waterfall.pas`（8 处）、`VCL/DeepBase.VCL.HB.Tray.pas`（4 处）、`VCL/DeepBase.VCL.HB.Dialogs.pas`（2 处）、`VCL/DeepBase.VCL.HB.NavTree.pas`（1 处）、`VCL/DeepBase.VCL.HB.Splitter.pas`（1 处）、`VCL/DeepBase.VCL.DeepShell.ToolWindow.pas`（2 处）中的 `Screen.PixelsPerInch` 全部替换为 `GetControlPPI`（基于控件所属窗体当前所在 `Monitor.PixelsPerInch` / `CurrentPPI`）。
  3. **复合控件与内嵌子句柄（`FInnerEdit`）跨屏实时重算**：
     - `THbCommandPalette`、`THbGatePanel`、`THbVirtualList`、`THbDataGrid`、`THbPageControl`、`THbFacetWaterfall`、`THbChoiceDeck` 覆写 `UpdateDpiMetrics(ANewPPI)`，跨屏时实时重算 `FRowHeight`、`FHeaderHeight`、`FIndentPx` 与滚动条宽度并触发 `Realign` / `Invalidate`；
     - `THbEdit`（`VCL/DeepBase.VCL.HB.Inputs.pas`）在 `UpdateDpiMetrics` 中同步更新内嵌 `FInnerEdit: TEdit` 的 `Font.Height` 与垂直居中 `Top`/`Height`。
  4. **窗体级 `TFormStateHelper` 逻辑 DIP 持久化与工作区 92% 安全夹紧（`VCL/DeepBase.VCL.FormStateHelper.pas`）**：
     - 保存窗体状态时持久化 96-DPI 逻辑尺寸 `WidthDip := Round(Width * 96.0 / CurrentPPI)`、`HeightDip := Round(Height * 96.0 / CurrentPPI)` 及 `SavedPPI`；
     - 恢复或跨屏收到 `WM_DPICHANGED` 时，按目标显示器 `Monitor.PixelsPerInch` 换算物理宽高，并按 `Monitor.WorkareaRect` 执行 **最大占比安全夹紧（宽/高 $\le 92\%$ 可用工作区，且不小于最小逻辑宽高）** 与边界内吸附。

---

## 2. 验收门禁与执行节奏

1. **编译与 BOM 硬门禁**：每次变更后 `Scripts/build_packages_win64.ps1 -Profile Runtime` 编译 12 个 Win64 包及 HB 测试/画廊工程 `0 Error / 0 Fatal`，`Scripts/check_pas_bom.py` 全库 `.pas`/`.dpr` UTF-8 BOM 达标率 **100%（`BAD=0`）**；
2. **反事实探针门禁（SPW H1–H3）**：
   - `HbWebGradeAudit.py` 断言核心原子/容器控件 `GDI_RoundRect == 0`、`csDisabled != csNormal`、`Cursor == crHandPoint`、`Elevation` 实绘生效；
   - 断言 `VCL/` 下 `Screen.PixelsPerInch` 残留为 `0`、`THbCustomControl.ChangeScale` + `UpdateDpiMetrics` 闭环生效；
   - 跨 DPI 往返缩放反事实单测：模拟 `96 PPI (100%) -> 144 PPI (150%) -> 168 PPI (175%) -> 192 PPI (200%) -> 96 PPI (100%)` 往返切换 50 次，断言控件尺寸、行高与窗体逻辑 DIP **0 像素累积漂移**，且跨屏恢复窗体尺寸恒在目标 `Monitor.WorkareaRect` 的 $92\%$ 安全界内；
3. **SPW H5 三异族盲审 + 异族主审**：每个 WP 经封版 `ruizi.cmd` 走完 `H1–H5`（签发 `issued` 证书）与异族主审签批。

---

## 3. 封版睿智工作流端到端交付与真实门禁回执（2026-11-22）

### 3.1 六大睿智流水线回执总表（`hy4-flash@8787` 生产 → 真实 `dcc64` H2 + H1/H3/H4 + H5 三异族盲审 → `gemini-4-neon-high@9000` 主审 `approve` → Integrator 字节无损落盘）

| 批次 | 覆盖范围 | 契约号 (`contract_id`) | Run ID | SPW 证书号 (`issued`) | 异族主审回执 (`approve`) | 关键改动与主审拦截修复 |
| :---: | :--- | :--- | :--- | :--- | :--- | :--- |
| **WP-1** | 6 维审计探针 [`Tools/HbWebGradeAudit.py`](file:///D:/_Progs/02Business/DeepBase/Tools/HbWebGradeAudit.py) | `RZC-DEEPBASE-HB-WP1-20261122` | `rr_deepbase_hb_wp1_20261122` | `spw_cert_0911ea8041b22450` | `rzrev_527be18437fa49278dc89138717bc80e` | 一次全绿；初跑红测精准捕获 13 处 GDI `RoundRect`/`Ellipse`、8 处 `Screen.PixelsPerInch`、2 处 `bvLowered` |
| **WP-2/3/4/6-Base** | 核心基座 [`VCL/DeepBase.VCL.HB.Controls.pas`](file:///D:/_Progs/02Business/DeepBase/VCL/DeepBase.VCL.HB.Controls.pas)（2775 行 $\le 3000$） | `RZC-DEEPBASE-HB-WP2-CONTROLS-R4` | `rr_deepbase_hb_wp2_controls_r4` | `spw_cert_732dd93c4762560c` | `rzrev_31490e6c9e794c7db08e8d62b6dfec32` | 新增 `GetControlPPI`/`ChangeScale`/`UpdateDpiMetrics`、`DrawWebRoundedSurface`、`DrawHbVectorIcon`(16 线性图标)、`FHoverProgress`(150ms 缓动)、`THbFlexPanel`、`AutoFitPadding`；主审 R3 拦下 `bkSoft`/`bkRecommended` 对比度错配与 `THbFlexPanel` Setter，R4 全修签批 |
| **WP-3A** | 表面层 [`Cards.pas`](file:///D:/_Progs/02Business/DeepBase/VCL/DeepBase.VCL.HB.Cards.pas) / [`CommandPalette.pas`](file:///D:/_Progs/02Business/DeepBase/VCL/DeepBase.VCL.HB.CommandPalette.pas) / [`Gate.pas`](file:///D:/_Progs/02Business/DeepBase/VCL/DeepBase.VCL.HB.Gate.pas) / [`ShareCard.pas`](file:///D:/_Progs/02Business/DeepBase/VCL/DeepBase.VCL.HB.ShareCard.pas) | `RZC-DEEPBASE-HB-WP3A-SURFACES-R5` | `rr_deepbase_hb_wp3a_surfaces_r5` | `spw_cert_a022df0a03d92675` | `rzrev_c5bb554cf5244f5cbb29355b91bc4230` | 四单元 GDI `RoundRect` 清零、`THbCard.Elevation` 实绘柔光阴影与微高光；主审 R2 拦下 `TCanvas.TextOut` 缺少 `bsClear` 导致暗色露底框与子面板主题未同步，同步修复 `release-8825` `adapter.py` 对 `.gitattributes eol=crlf` 的字节保真（`350edab`），R5 签批落盘 |
| **WP-3B** | 列表与主壳 [`VirtualList.pas`](file:///D:/_Progs/02Business/DeepBase/VCL/DeepBase.VCL.HB.VirtualList.pas) / [`DeepShell.MainForm.pas`](file:///D:/_Progs/02Business/DeepBase/VCL/DeepBase.VCL.DeepShell.MainForm.pas) | `RZC-DEEPBASE-HB-WP3B-VLIST-SHELL-R7` | `rr_deepbase_hb_wp3b_vlist_shell_r7` | `spw_cert_027f9f94b040f31c` | `rzrev_4eee9186ec144d2f96b3598dc36f51fd` | 清零 `VirtualList` 5 处 `RoundRect`/`Ellipse`、批量栏主题化与 `UpdateDpiMetrics`；清零 `TDeepMainForm` `bvLowered` 并落地 `ApplyHbShellTheme`；主审 R2/R5/R6 连续拦下 GDI/GDI+ 交错、Z-order 遮挡与 Pass C 漏选语义色，R7 签批落盘 |
| **WP-4 (WP-6A)** | DPI 控件层 [`Inputs.pas`](file:///D:/_Progs/02Business/DeepBase/VCL/DeepBase.VCL.HB.Inputs.pas) / [`NavTree.pas`](file:///D:/_Progs/02Business/DeepBase/VCL/DeepBase.VCL.HB.NavTree.pas) / [`Dialogs.pas`](file:///D:/_Progs/02Business/DeepBase/VCL/DeepBase.VCL.HB.Dialogs.pas) / [`Tray.pas`](file:///D:/_Progs/02Business/DeepBase/VCL/DeepBase.VCL.HB.Tray.pas) / [`DeepShell.ToolWindow.pas`](file:///D:/_Progs/02Business/DeepBase/VCL/DeepBase.VCL.DeepShell.ToolWindow.pas) | `RZC-DEEPBASE-HB-WP4-DPI-CTRL-20261122` | `rr_deepbase_hb_wp4_dpi_ctrl_20261122` | `spw_cert_f63a18b520b780be` | `rzrev_d992fdad7a2943c49fa8c7ac2d9dd61e` | 一次全绿；清零全 VCL 全部静态主屏 `Screen.PixelsPerInch`，`THbEdit.UpdateDpiMetrics` 联动 `FInnerEdit` 字号与垂直居中，补齐 `THbCheckBox`/`THbToggleSwitch` `crHandPoint` |
| **WP-5 (WP-6B)** | 复合控件与窗体持久 [`Grid.pas`](file:///D:/_Progs/02Business/DeepBase/VCL/DeepBase.VCL.HB.Grid.pas) / [`PageControl.pas`](file:///D:/_Progs/02Business/DeepBase/VCL/DeepBase.VCL.HB.PageControl.pas) / [`Waterfall.pas`](file:///D:/_Progs/02Business/DeepBase/VCL/DeepBase.VCL.HB.Waterfall.pas) / [`FormStateHelper.pas`](file:///D:/_Progs/02Business/DeepBase/VCL/DeepBase.VCL.FormStateHelper.pas) | `RZC-DEEPBASE-HB-WP5-DPI-COMP-R3` | `rr_deepbase_hb_wp5_dpi_comp_r3` | `spw_cert_8a0237b160caf990` | `rzrev_262fd75718794f97a18fffa38caf5cf0` | 纯 96-DPI 浮点 DIP + `ChangeScale`/`UpdateDpiMetrics` 零漂移；`TFormStateHelper` 透明持久化 `SavedPPI`/`WidthDip`/`HeightDip` 并按 92% `WorkareaRect` 夹紧；主审 R2 拦下 `THbFacetWaterfall.Resize` 重置未缩放 `FFacetWidth`，R3 修复签批 |

### 3.2 真实环境全量编译、BOM、审计与自动化回归证据
1. **6 维静态审计探针（`Tools/HbWebGradeAudit.py`）**：真仓实测 **`all_pass = true`（`EXIT=0`）** —— `gdi_roundrect_hits = []`（13 → 0）、`screen_ppi_hits = []`（8 → 0）、`legacy_shell_bevel_hits = []`（2 → 0）、`missing_bom_files = []`、`over_loc_files = []`、`webgrade_primitives` 8/8 全 `true`、`dpi_multimon_primitives` 5/5 全 `true`；`pytest Tests/test_hb_webgrade_audit.py` **6 passed**。
2. **全库 UTF-8 BOM 防腐收口（`Scripts/check_pas_bom.py`）**：全仓 **968 个** `.pas`/`.dpr`/`.dfm` 文件 **`BAD = 0`**（100% 合规，含修复历史 54 处缺失 BOM 及 1 处损坏注释 `Tests/Acceptance/DeepBaseAcceptanceTest.dpr`）。
3. **Delphi 13.1 Win64 `dcc64` 全量编译门禁（0 Error / 0 Fatal / 0 Leaked DCU）**：
   - 核心与 UI 包：`DeepBaseCore.dpk`、`DeepBaseServices.dpk`、`DeepBasePersistence.dpk`、`DeepBaseVCL.dpk`（29,950 行）、`DeepBaseFMX.dpk` **全部 `rc=0`**；
   - 画廊与测试工程：`Tools/Gallery/hbtheme_gallery.dpr`（16,086 行）、`Tools/UIShellGallery/HB.UIShellGallery.dpr`（28,286 行）、`Tests/DeepBaseTests.dpr`（446,511 行）、`Tests/Probes/HB-UIShellProbe/HB.UIShellProbe.dpr`、`Tests/Test.WO20261122.HbWebGrade.dpr` **全部 `rc=0`**；源目录残留 `.dcu = 0`。
4. **新增 WebGrade & 50 轮跨 DPI 零漂移反事实 DUnitX 套件（[`Test.DeepBase.HB.WebGrade.pas`](file:///D:/_Progs/02Business/DeepBase/Tests/Test.DeepBase.HB.WebGrade.pas)）**：**6/6 PASS（`Tests Leaked : 0`）**，实测 50 轮 `96→144→168→192→96` 往返 **0 像素漂移** 与 `TFormStateHelper` 4K→1080P 92% 夹紧全绿。
5. **存量全量 HB + FORMSTATE DUnitX 与 UIShell 270 项探针回归**：
   - `DeepBaseTests.exe`（HB + FORMSTATE）：**107/108 PASS（`Tests Leaked : 0`）** —— Gate #5 Resize 最差 `0.574 ms <= 16.6 ms`、Gate #6 万次控件创建销毁两轮均 `GDI 68->68 / USER 66->66 / Heap 0->0`（0 泄漏）、Gate #7 10 万次触点写入 P95 `0.0073 ms <= 2.0 ms`（唯一环境项为 `Gate1` 在当前 RDP 会话自启外部子进程受限）；
   - `HB.UIShellProbe.exe`：**270/270 产品、UIA、画廊与千帧性能断言全绿**（唯一环境项为 `P0-ENV-01` `SM_REMOTESESSION=1` 远程会话提示）。

---

## 3. 跨仓必保对接清单（来自 DeepAxis S11–S14 实机验收 · 2026-11-22 补录）

> 2026-11-22 10:52:18 本仓 `VCL/` 工作树重置回 `master`（`f40bf1a4`）时，一并回退了未提交的 `WO-20261117` 瀑布流契约以及 DeepAxis S11–S14 实机验通的 2 处 `DeepBase` 根因修复，导致下游 [`DeepAxis.dpr`](file:///D:/_Progs/02Business/DeepAxis/DeepAxis.dpr) 再次编译报错 `E2003 Undeclared identifier: 'DataState'`。请 `WO-20261122-HB-WEBGRADE-001` 执行线在 WP-2 / WP-3 / WP-6 中**务必一并保留并正式合入提交以下三项**（详见 [`DeepAxis S11–S14 实机报告 §八`](file:///D:/_Progs/02Business/DeepAxis/docs/WO-20261122-AXIS-S11-桌面实机缺陷修复开发指南与桌面复测计划.md)）：

1. **恢复并合入 `WO-20261117` 瀑布流与 Shell 契约**：保留 [`DeepBase.VCL.HB.Waterfall.pas`](file:///D:/_Progs/02Business/DeepBase/VCL/DeepBase.VCL.HB.Waterfall.pas) 上已由 `DeepAxis.UI.DailyHostFrame.pas` 与 `DeepAxis.UI.DailyHostFrameTests` 消费的公开接口（`property DataState: THbDataState`、`property ModeToolbarVisible: Boolean`、`ReplaceCards`、`SetCardState`、`CardStateSignals`、`VisibleCardIds`、`DiagnosticLines`、`StatusText`、`THbWaterfallItemState` 等；参考本仓既有 `CodeReview/20261119-WO-20261117-基线封版裁定.md` 与 `Tests/Test.WO20261117.WaterfallShell.dpr`）。
2. **`VCL/DeepBase.VCL.HB.Controls.pas`（`THbButton.Paint` GDI 选字与字色根因，归 WP-2）**：
   - 实机缺陷：修改 `Canvas.Font.*` 后直接调用 Win32 `DrawTextW(DC, ...)`，因 `TCanvas` 惰性同步未执行 `SelectObject`/`SetTextColor`，导致：① 按钮从 `bkPrimary` 动态切回 `bkSoft` 时文字残留白色不可读；② 首次绘制退回 `SYSTEM_FONT`，Unicode 符号（如 `▾`/`▼`）渲染成 `|` 缺字竖条。
   - 必保修法：在 `DrawTextW` 前显式 `OldFont := SelectObject(DC, Canvas.Font.Handle)` + `SetTextColor(DC, ColorToRGB(Canvas.Font.Color))` 并在 `try..finally SelectObject(DC, OldFont)` 还原（或统一改走 GDI+ ClearType 绘制时确保字族/字色每帧显式绑定）。
3. **`VCL/DeepBase.VCL.HB.Waterfall.pas`（S11–S14 四项实机修法，归 WP-2/WP-3/WP-6）**：
   - **正序排布**：`RebuildLeftRail` 与 `RebuildWaterfall` 在 `DisableAlign` 内设置 `Align := alTop` 时必须按单调递增 `LNextTop` 显式赋 `Top`，杜绝 VCL `alTop` 倒插导致分面栏和父子卡片上下倒置；
   - **深度角标真实着色**：`THbWaterfallSubPanel` 增加 `UseOwnColor: Boolean` 并在 `Paint` 时用 `ColorToRGB(Color)` 替代写死的 `Tokens.Surface`；`FPnlBadge.UseOwnColor := True`，配合背景亮度阈值 `LBadgeLum > 165` 自动切换深浅字色并在 `UpdateCard` 调 `FPnlBadge.Invalidate`；
   - **整卡点击转发与通用展开符号**：`THbWaterfallCard` 新增 `HandleChildClick` 并将 `FPnlBadge`/`FLblBadge`/`FLblTitle`/`FLblState`/`FLblSummary`/`FLblDetails` 的 `OnClick` 全部转发至 `Self.Click` + `Cursor := crHandPoint`；`FBtnFold`/`FBtnDetail` 统一 `Size := bsS`、`28×28 DIP`、`▼`/`▲`；
   - **窄窗防叠盖**：`THbFacetWaterfall.Resize` 将 `FPnlLeftRail.Width` 按容器宽度安全夹紧（如 `Min(FFacetWidthScaled, ClientWidth div 3)`），`FLblStatus` 采用 `Align := alClient` + `epEndEllipsis`，防止 900px 窄窗下分面栏压住工具条按钮。
