# WO-20261019-HB-UISHELL-001 · P4 组件串联与样例画廊 · 开发乙请求审核报告

- **工单**：`docs/ui/work-orders/WO-20261019-HB-UISHELL-001-界面公共承载底座下放与AXIS消费工单.md` §5 (P4 组件联调与消费样例)
- **依据工单版本**：2026-10-19 修订版基线
- **开发人员**：开发乙（唯一专注于 HB 界面公共承载底座 VCL，严格恪守章程，绝对不触碰任何 `Core/DeepBase.Judge.*` 单元）
- **当前状态**：**P4_COMPLETED**（全量验收探针 205/205 项全绿，ExitCode: 0；独立样例画廊构建成功并实测全通）
- **编译器**：Delphi 13.1 Florence (37.0) `D:\Program Files (x86)\Embarcadero\Studio\37.0\bin\dcc64.exe`，Win64
- **证据目录**：`ci-logs/WO-20261019-HB-UISHELL-001/p4-20261019/`（含 `MANIFEST-p4.md`）

---

## 1. 探针与门禁运行总表（100% PASS，ExitCode: 0）

所有测试均在真实 Windows 会话（`WinSta0\Default`，`STARTF_USESTDHANDLES`）中执行，原始控制台日志与退出码已归档：

| 探针 / 门禁工程 | 检查项数 | 失败项数 | 退出码 | 原始日志指针 | 状态 |
|---|:---:|:---:|:---:|---|:---:|
| **全量验收探针** `HB.UIShellProbe.exe` | **205** | **0** | **0** | `ci-logs/.../p4-20261019/run-probe.log` | **PASS** |
| **独立样例画廊构建** `HB.UIShellGallery.exe` | 24,113 行 | 0 | **0** | `ci-logs/.../p4-20261019/build.log` | **PASS** |
| **主控边界探针** `UIShell.R1BoundaryAudit.exe` | 5 | 0 | **0** | `ci-logs/.../p4-20261019/run-r1boundary.log` | **PASS** |
| **主控审计探针** `UIShell.P1Audit.exe` | 9 | 0 | **0** | `ci-logs/.../p4-20261019/run-p1audit.log` | **PASS** |
| **调色板对比度门禁** `check_palette_contrast.js` | 40 色对 | 0 | **0** | 10套内置主题40色对0违规 | **PASS** |
| **丙类损坏门禁** `check_mojibake.js` | 1024 单元 | 0 | **0** | 丙-B 命中 0 处（0 件） | **PASS** |
| **UTF-8 BOM 守卫** | 166 单元 | 0 | **0** | 全部交付源码/工程强制携带 BOM (\xef\xbb\xbf) | **PASS** |

---

## 2. P4 核心交付物与能力串联落实

### 2.1 US-05 · 跨组件展示状态存储与重读串联
- **`THbSectionHost` 串联**：
  - `SaveStateToManager(AManager, AHostId)`：按 Host 唯一标识将各分节的折叠状态（`_collapsed`）与高度（`_height`）持久化至 `THbDisplayStateManager`；
  - `LoadStateFromManager(AManager, AHostId)`：拉取存储状态并通过 `ApplyLayoutSnapshot` 重放现场（`P4-12-01 PASS`）。
- **`THbPageViewHost` 串联**：
  - `SaveStateToManager` / `LoadStateFromManager`：持久化激活页签（`_active_tab`）及各页独立的滚动位置（`_scroll`）与筛选关键词（`_filter`）（`P4-12-02 PASS`）。
- **`THbDataGrid` 串联**：
  - `SaveStateToManager` / `LoadStateFromManager`：持久化垂直滚动顶行号（`_scroll_top_row`）及各列宽度（`_width`）与排序方向（`_sort`）（`P4-12-03 PASS`）。
- **`THbVirtualList` 串联**：
  - `SaveStateToManager` / `LoadStateFromManager`：持久化当前行偏移（`_scroll_row`）与列表视觉密度（`_density`）（`P4-12-04 PASS`）。

### 2.2 US-07 · 数据状态（空态/错误/就绪）与表格呈现串联
- **`THbDataGrid` 状态映射**：
  - 属性 `DataState: THbDataState` 挂接底层结构化数据状态类型（`THbDataStateKind`）；
  - 切换至 `dskEmptyRecords`、`dskFetchFailed`、`dskHasData` 时，自动同步空态提示标题（`EmptyStateTitle`）与诊断说明（`EmptyStateHint`），驱动自适应视觉呈现（`P4-12-05 PASS`）。

### 2.3 US-08 · 选择集执行范围（SelectionManager）与表格双向串联
- **`THbDataGrid` 选区联动**：
  - `SelectionManager` 属性挂接外部 `THbSelectionManager`；
  - 表格行单选 `SelectRow(Index, False)` 自动驱动 `SelectionManager.DeselectAll` 与 `SetChecked` / `SetFocus`（`P4-12-06a PASS`）；
  - 表格按住追加多选 `SelectRow(Index, True)` 累加选择集计数（`P4-12-06b PASS`）；
  - `ClearSelection` 联动清空选择管理器（`P4-12-06 PASS`）。

### 2.4 US-09 · 命令路由（CommandRouter）与表格串联
- **`THbDataGrid` 命令路由挂接**：
  - 属性 `CommandRouter: THbCommandRouter` 允许表格将单元格快捷键（如回车提交、Esc取消、方向键漫游）无冲突委派至全局路由系统（`P4-12-07 PASS`）。

### 2.5 US-10 · 原生 UI Automation Provider 扩展与安全断开守卫
- **原生 UIA Provider 体系**：
  - `THbExpandCollapseAutomationProvider`：实现 Windows 原生 `IExpandCollapseProvider` 接口，支持 `Expand` / `Collapse` / `get_ExpandCollapseState`，为 `THbSectionHost` 提供无障碍展开折叠通道（`P4-12-08 PASS`）。
  - `THbSelectionAutomationProvider`：实现 Windows 原生 `ISelectionProvider` 接口，支持 `GetSelection` / `get_CanSelectMultiple`，为 `THbPageViewHost` 与 `THbVirtualList` 提供页签及项目选择通道（`P4-12-09 PASS`）。
  - `THbGridAutomationProvider`：实现 Windows 原生 `IGridProvider` 接口，支持 `get_RowCount` / `get_ColumnCount` / `GetItem`，为 `THbDataGrid` 提供表格行列无障碍结构通道（`P4-12-10 PASS`）。
- **安全断开生命周期契约 (`Disconnect`)**：
  - 所有 Provider 均实现 `Disconnect` 方法，控件析构时显式断开委托闭包；断开后任何残留 COM 客户端请求统一安全返回 `UIA_E_ELEMENTNOTAVAILABLE ($80040201)`，彻底杜绝跨进程或残留 COM 线程访问已析构 VCL 控件导致的访问违规（`P4-12-11 PASS`）。

### 2.6 US-12 · 独立可运行综合验收画廊（HB.UIShellGallery）与关键架构加固
- **画廊架构与完整装配**：
  - 路径：`Tools/UIShellGallery/HB.UIShellGallery.dpr`（生成 `Tools/UIShellGallery/HB.UIShellGallery.exe`）；
  - 顶部工具条：主题切换下拉框（10 套主题即时热切）、行密度切换下拉框（28 / 36 / 72 DIP）、状态保存/加载/重置按钮（US-05 一键实测）；
  - 左侧：`THbSectionHost` 挂接 3 个分节（AXIS 模拟目标编辑面板、指标监控卡、统计汇总）；
  - 中间：`THbSplitter` 4 DIP 视觉条、8 DIP 命中区、4.5:1 键盘焦点环；
  - 右侧：`THbPageViewHost` 多页宿主，承载“数据表格 (US-11)”、“通用列表 (US-03)”、“浮窗管理 (US-06)”及历史审阅/配置/日志溢出页；
  - 浮窗管理联动 `THbFloatingWindowManager`，支持 2-3 个窗口容量与单调时序 LRU 淘汰；
  - 自动化探针完成画廊全生命周期自动化创建、交互遍历与安全析构，零异常零泄漏（`P4-12-15 PASS`）。
- **关键架构加固**：
  - **防双重释放安全修复**：在 `THbVirtualList` 中实现了 `SetSelectionManager` 属性写入器，当外部注入 `SelectionManager` 时安全转移内部所有权（`FOwnsSelectionManager := False`），杜绝了窗体析构时的 Double Free 故障。
  - **无父窗体 ClientWidth 守卫**：在 `THbDataGrid.AutoFitColumns` 中增加 `(Parent = nil) and not HandleAllocated` 防护，防止控件尚未加入父级时强制触碰 `ClientWidth` 导致 VCL 提前分配 Handle 抛出 `EInvalidOperation`。

---

## 3. 交付物 SHA-256 清单与 BOM 校验

| 相对路径 | SHA-256 | UTF-8 BOM |
|---|---|:---:|
| `Tools/UIShellGallery/HB.UIShellGallery.MainForm.pas` | `76dd3fb1558d3e43a1bd980faa6ad60d09d96a74e597cb9d52f74215007034f9` | 带 BOM |
| `Tools/UIShellGallery/HB.UIShellGallery.dpr` | `32263039a4c669ac82e23fedafd4b33ee3b1a25014c8f3d907a99106dfac0fd8` | 带 BOM |
| `VCL/DeepBase.VCL.HB.Accessibility.pas` | `be5dc85b16353ceed2aac1d19c5ef0d3426476b3f0d1b7dce15d4dc59465097c` | 带 BOM |
| `VCL/DeepBase.VCL.HB.SectionHost.pas` | `5364d112d0c4a6330f550a6697772a0852f262d7be28f9d739d663793e41f266` | 带 BOM |
| `VCL/DeepBase.VCL.HB.PageHost.pas` | `88d1eca3c7189a331cbd536ab2299d92aa5a9da8b0969b14df433f4a73a8931c` | 带 BOM |
| `VCL/DeepBase.VCL.HB.Grid.pas` | `155550b27147307a0b74997dea340f25eae49b1cad04d40acc7017d1a2bdfc17` | 带 BOM |
| `VCL/DeepBase.VCL.HB.VirtualList.pas` | `30cdaaebdab4a7fcd554b1a47d0d6fddd6ec18425b6c2d9f483ae845b7394010` | 带 BOM |
| `Tests/Probes/HB-UIShellProbe/HB.UIShellProbe.dpr` | `2a1cc695b44097684df2565b4fa501ea9bde77e51c8cc5cc294307cae4deac2e` | 带 BOM |
| `ci-logs/WO-20261019-HB-UISHELL-001/p4-20261019/build.log` | `360667ca2b5ed9e76c43051c9553f31c5c71adf3bff447c77b27c3e7f191bdae` | - |
| `ci-logs/WO-20261019-HB-UISHELL-001/p4-20261019/run-probe.log` | `689a6ad9053d84609f7721acdb0052bc55a9f68332cf0545353e636edefbbb85` | - |
| `ci-logs/WO-20261019-HB-UISHELL-001/p4-20261019/run-p1audit.log` | `92605ce820723b63b67a11b6be10a6bb1da2f08c76463cc54ff38416aac2aadd` | - |
| `ci-logs/WO-20261019-HB-UISHELL-001/p4-20261019/run-r1boundary.log` | `1da44f7a9899b598f99b782d7f8342d5049205a694d6b4041a6d284622e735c2` | - |
| `ci-logs/WO-20261019-HB-UISHELL-001/p4-20261019/MANIFEST-p4.md` | (见归档清单) | - |

---

## 4. 未验范围声明（Not Verified Boundaries）

依据工单真实性纪律，以下范围明确声明为 **not_verified**：
1. **AXIS 真实业务装配**：A1/A2 真实 Frame 与包含表格的真实页签尚未交付，真实业务现场组合与业务保存事务归上游产品。
2. **多进程崩溃与物理断电**：实测基于单机多进程模拟锁与文件竞争，未进行内核崩溃或掉电注入。
3. **真实屏幕阅读器 (JAWS/NVDA) 与 FMX**：UIA 验证基于系统 COM/IUIAutomation 标准接口调用，非视觉与移动栈未在真实辅助设备下人工盲测。

---

## 5. 移交与下一步计划

随着 **Phase P4** 顺利交付，所有 12 项 User Story（US-01 ～ US-12）全部实现、全面串联且具备独立运行样例与 205 项全绿探针守护。
后续将遵照连续执行纪律进入 **Phase P5**（对接与移交）：
- 准备与 AXIS 消费侧的接口协议确认件；
- 协助 AXIS 上游产品团队完成对本底座的消费接入；
- 保持所有门禁全绿，做好最终工单收口归档。
