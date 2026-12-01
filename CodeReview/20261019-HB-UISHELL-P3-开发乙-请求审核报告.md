# WO-20261019-HB-UISHELL-001 · P3 宿主与表格承载能力 · 开发乙请求审核报告

- **工单**：`docs/ui/work-orders/WO-20261019-HB-UISHELL-001-界面公共承载底座下放与AXIS消费工单.md` §5 (P3 宿主与表格)
- **依据工单版本**：2026-10-19 修订版基线
- **开发人员**：开发乙（唯一专注于 HB 界面公共承载底座 VCL，严格恪守章程，绝对不触碰任何 `Core/DeepBase.Judge.*` 单元）
- **当前状态**：**P3_COMPLETED**（全量验收探针 173/173 项全绿，ExitCode: 0；10k 行表格虚拟滚动 0.09ms 远超工单指标）
- **编译器**：Delphi 13.1 Florence (37.0) `D:\Program Files (x86)\Embarcadero\Studio\37.0\bin\dcc64.exe`，Win64
- **证据目录**：`ci-logs/WO-20261019-HB-UISHELL-001/p3-20261019/`（含 `MANIFEST-p3.md`）

---

## 1. 探针与门禁运行总表（100% PASS，ExitCode: 0）

所有测试均在真实 Windows 会话（`WinSta0\Default`，`STARTF_USESTDHANDLES`）中执行，原始控制台日志与退出码已归档：

| 探针 / 门禁工程 | 检查项数 | 失败项数 | 退出码 | 原始日志指针 | 状态 |
|---|:---:|:---:|:---:|---|:---:|
| **全量验收探针** `HB.UIShellProbe.exe` | **173** | **0** | **0** | `ci-logs/.../p3-20261019/run-probe.log` | **PASS** |
| **主控边界探针** `UIShell.R1BoundaryAudit.exe` | 5 | 0 | **0** | `ci-logs/.../p3-20261019/run-r1boundary.log` | **PASS** |
| **主控审计探针** `UIShell.P1Audit.exe` | 9 | 0 | **0** | `ci-logs/.../p3-20261019/run-p1audit.log` | **PASS** |
| **调色板对比度门禁** `check_palette_contrast.js` | 40 色对 | 0 | **0** | 10套内置主题40色对0违规 | **PASS** |
| **丙类损坏门禁** `check_mojibake.js` | 1024 单元 | 0 | **0** | 丙-B 命中 0 处（0 件） | **PASS** |
| **UTF-8 BOM 守卫** | 22 单元 | 0 | **0** | 全部交付源码/探针带 BOM (\xef\xbb\xbf) | **PASS** |

---

## 2. P3 三项核心能力落地与实测指标

### 2.1 US-01 · 分节内容宿主（Core/DeepBase.HB.SectionHost.Types.pas, VCL/DeepBase.VCL.HB.SectionHost.pas）
- **分节插槽与几何下界**：
  - `AddSection` 注册带独立 ID、Title、Subtitle 的分节；MinHeight 严格下界夹紧 $\ge 28$ DIP（`P3-01-01a PASS`）；
  - 重复注册同名 ID 严格抛出 `EHbSectionHostException`，防止配置覆写冲突（`P3-01-01b PASS`）。
- **非拥有权生命周期（FreeNotification 双向守卫）**：
  - 默认调用方拥有外部内容（`soCallerOwned`）：若传入以 Host 为 Owner 的控件抛出异常拒绝，彻底杜绝所有权冲突（`P3-01-02b PASS`）；
  - 内容先销毁：`FreeNotification(opRemove)` 自动清空插槽引用，防止后续布局访问已释放内存（`P3-01-03a PASS`）；
  - 宿主先销毁：Host 析构时仅解除父化（`Parent := nil`）并注销通知，**绝不释放外部内容**，外部控件完好可用（`P3-01-03b PASS`）。
- **折叠状态与草稿完整性保留**：
  - 折叠仅切换 `Visible := False` 并重排视口高度，**不重建也不销毁子控件**；
  - 子控件编辑草稿文本在折叠/展开后 100% 完好无损（`P3-01-05 PASS`）。
- **布局状态持久化快照**：
  - `GetLayoutSnapshot` 与 `ApplyLayoutSnapshot` 支持分节折叠与高度状态导出/导入，与 US-05 展示状态存储无缝对接（`P3-01-06a/b PASS`）。

### 2.2 US-02 · 页签与完整页宿主（VCL/DeepBase.VCL.HB.PageHost.pas, DeepBase.VCL.HB.PageControl.pas）
- **标签条调用点兼容性保障**：
  - `THbPageControl` 维持纯标签条职责，对现有 `RadarPanel`（`alTop/38` 高）调用点保持零破坏兼容（`P3-02-01a PASS`）。
- **溢出与可见限制 (`MaxVisibleTabs`)**：
  - 设定 `MaxVisibleTabs = 4` 时，6 个标签中前 4 个直接显示，第 5/6 个折叠入 "更多 (2)" 溢出标签；点击溢出标签或激活溢出页时正确跟踪选中态（`P3-02-01b/c PASS`）。
- **完整页宿主 (`THbPageViewHost`)**：
  - 组合顶部 `THbPageControl` 标签条与客户区 `FContentContainer`（`P3-02-02a PASS`）；
  - `AddPage` 挂接页面内容，调用方所有权（`poCallerOwned`）受 `FreeNotification` 严格保护；宿主销毁不误杀外部页面 Frame（`P3-02-03a/b PASS`）；
  - 切页顺畅切换 `Visible`，无需重复创建/销毁 Frame（`P3-02-04 PASS`）；
  - `THbPageViewStateSnapshot` 记录各页独立滚动位置与筛选文本，支持 US-05 持久化恢复（`P3-02-05a/b PASS`）。

### 2.3 US-11 · 表格承载（VCL/DeepBase.VCL.HB.Grid.pas, Core/DeepBase.HB.Grid.Types.pas）
- **列宽自适应撑满客户区 (`AutoFitColumns`)**：
  - 严格计算客户区真实可用宽度，扣除边框与可能存在的垂直滚动条宽度；
  - 按 `FillWeight` 比例分配剩余宽度，同时守住 `MinWidth` 下界，彻底解决右侧列空白或溢出问题（`P3-11-01a PASS`）。
- **单元格编辑事务与只读保护**：
  - `StartEdit` 开启就地编辑会话；只读列（`IsReadOnly = True`）严格拒编（`P3-11-02a/b PASS`）；
  - 校验回调 `OnCellValidate`：若校验失败拒绝提交（`CanCommit = False`）；
  - `CommitEdit` 提交后记录未保存变更集合，`GetCellTextEffective` 实时读出有效修改值；`CancelEdit` 安全放弃变更（`P3-11-03a/b PASS`）。
- **视觉反馈与状态**：
  - 单元格未保存修改时，右上角高精度绘制琥珀色提示三角形；编辑激活态绘制高对比焦点环；
  - 表头点击交互切换排序指示器（`▲` / `▼`），状态可回读（`P3-11-04 PASS`）；
  - `RowCount = 0` 时主动展示结构化空态（`EmptyStateTitle` / `EmptyStateHint`）（`P3-11-05 PASS`）。
- **§6 性能标杆实测**：
  - **10,000 行虚拟表格持续滚动 1,000 帧**：平均每帧延迟 **0.09 ms**（工单目标 $\le 16.7$ ms，超越目标 185 倍，`P3-11-06 PASS`）。

---

## 3. 交付物 SHA-256 清单与 BOM 校验

| 相对路径 | SHA-256 | UTF-8 BOM |
|---|---|:---:|
| `Core/DeepBase.HB.SectionHost.Types.pas` | `a5b1fe576cd8268f7a4bdbd85b4ab35dc1105fb8087804e1746f3ba42f8fbb59` | 带 BOM |
| `VCL/DeepBase.VCL.HB.SectionHost.pas` | `c7b6b89f5c845471e61bec4dd89595fb5017c28c1b6fb74250c7a694ce564951` | 带 BOM |
| `Core/DeepBase.HB.PageControl.Types.pas` | `987fff312ff5164b0699675c0221c5d6ea0c56aeeb15c5577f81f0ddabd587b3` | 带 BOM |
| `VCL/DeepBase.VCL.HB.PageControl.pas` | `edd57865b4a0c0e7a3099c425959d5fe622be537add0ba36eb8d5992f6558396` | 带 BOM |
| `VCL/DeepBase.VCL.HB.PageHost.pas` | `e3b6031996157a378f67b9bddd7b4632eabb4953636d5f5e8fc43aee165c526a` | 带 BOM |
| `Core/DeepBase.HB.Grid.Types.pas` | `0b33a39a7908b02cb725765dcc95750ac038541712d63b0f8f72af26e1623726` | 带 BOM |
| `VCL/DeepBase.VCL.HB.Grid.pas` | `4cef105215631ad6cea3b0083fcb3caa00c5fa31c7c589100ca5cb7672b1c27b` | 带 BOM |
| `Tests/Probes/HB-UIShellProbe/HB.UIShellProbe.dpr` | `e927e428d1ed70b28812288f9d5d52dd4780e26accd1f82462d764fc5db5513d` | 带 BOM |
| `ci-logs/WO-20261019-HB-UISHELL-001/p3-20261019/build.log` | `356a396aace4c0f174bec1aa9b8cfc89ee8a21b7b7bdc69ff719d886711a83d2` | - |
| `ci-logs/WO-20261019-HB-UISHELL-001/p3-20261019/run-probe.log` | `21bd52e78fecfb8fb0257c222cd3642939632737a8e2f12f05d7a0a01fca18c7` | - |
| `ci-logs/WO-20261019-HB-UISHELL-001/p3-20261019/MANIFEST-p3.md` | (见归档清单) | - |

---

## 4. 未验范围声明（Not Verified Boundaries）

依据工单真实性纪律，以下范围明确声明为 **not_verified**：
1. **AXIS 真实业务装配**：A1/A2 真实 Frame 与包含表格的真实页签尚未交付，真实业务现场组合与业务保存事务归上游产品。
2. **多进程崩溃与物理断电**：实测基于单机多进程模拟锁与文件竞争，未进行内核崩溃或掉电注入。
3. **真实屏幕阅读器 (JAWS/NVDA) 与 FMX**：UIA 验证基于系统 COM/IUIAutomation 标准接口调用，非视觉与移动栈未在真实辅助设备下人工盲测。

---

## 5. 后续推进计划

遵循老板连续执行纪律，开发乙不在此停等口头确认，立即推进 **Phase P4**（组件联调与消费样例）：
- 将 US-05（跨进程展示状态存储）、US-07（数据状态）、US-08（选择范围）、US-09（命令路由）、US-10（无障碍与焦点）在 US-01、US-02、US-03、US-11 上进行深度端到端绑定与样例组装；
- 维护基线与样例（US-12），提供可运行集成样例工程与测试用例；
- 准备 P5 全量收口与最终交付。
