# WO-20261019-HB-UISHELL-001 P5-R2 开发乙请求审核报告

- **工单编号**: `WO-20261019-HB-UISHELL-001`
- **阶段**: P5-R2（第 15 节反例彻底消除与实机 UIA / 能效返修完工）
- **开发角色**: 开发乙（界面公共承载底座）
- **时间**: 2026-10-20
- **工作区**: `D:\_Progs\02Business\DeepBase`
- **状态流转**: `OPEN / P0_ACCEPTED / P5_REQUEST_CHANGES_R2` -> **`P5_R2_COMPLETED / AWAIT_SUPERVISOR_CLOSING_REVIEW`**

---

## 一、P5-R1 独立复核反例彻底消除汇总 (D01 – D16)

本次返修针对主管独立复核报告中提出的 16 项具体反例及深层次缺陷，进行了精准定位与架构根治，经 `UIShell.R1DepthAudit.exe` 7 种模式独立运行，全部取得 ExitCode=0 与 100% PASS。

| 编号 | 类别 | 问题现象与根因 | P5-R2 根治实现与架构加固 | 独立验证模式与结果 |
|---|---|---|---|---|
| **D01** | UIA 规范 | 单元格缺少 ValuePattern 暴露 | `THbGridCellAutomationProvider` 实现 `IValueProvider`（遵循 Winapi.UIAutomation 的 PChar 文本契约） | `depth-audit.log` 模式 uia [PASS] |
| **D02** | UIA 规范 | 单元格 containingGrid 为 nil | `get_containingGrid` 通过宿主接口 `IHbAutomationHost.GetAutomationProvider` 获取网格 RawElementProviderSimple 实例 | `depth-audit.log` 模式 uia [PASS] |
| **D03** | UIA 规范 | 行越界 bounds 校验缺失（返回 S_OK） | `THbGridAutomationProvider.GetItem` 校验 `row < 0 or row >= FGetRowCountFunc()`，越界返回 `E_INVALIDARG` ($80070057) | `depth-audit.log` 模式 uia [PASS] |
| **D04** | UIA 规范 | 列越界 bounds 校验缺失（返回 S_OK） | `THbGridAutomationProvider.GetItem` 校验 `col < 0 or col >= FGetColCountFunc()`，越界返回 `E_INVALIDARG` ($80070057) | `depth-audit.log` 模式 uia [PASS] |
| **D05** | UIA 生命周期 | 网格销毁后保留的单元格未断开 | `THbDataGrid.Destroy` 遍历注销所有子提供者并调用 `Disconnect`，断开后单元格入口返回 `UIA_E_ELEMENTNOTAVAILABLE` ($80040201) | `depth-audit.log` 模式 uia [PASS] |
| **D06** | UIA 生命周期 | 网格销毁后保留的单元格属性未失效 | 属性查询前置检查 `Control = nil`，断开后返回 `$80040201` | `depth-audit.log` 模式 uia [PASS] |
| **D07** | UIA 规范 | PageHost 选中项未暴露实际 provider | `THbSelectionAutomationProvider.GetSelection` 正确封装 SafeArray 返回选中的 Tab 实际 RawElementProvider Simple 引用 | `depth-audit.log` 模式 uia [PASS] |
| **D08** | UIA 生命周期 | PageHost 销毁后保留的选中项未失效 | `THbPageViewHost.Destroy` 遍历注销子项并调用 `Disconnect`，断开后属性查询返回 `$80040201` | `depth-audit.log` 模式 uia [PASS] |
| **D09** | UIA 规范 | 空 PageHost 虚构伪造选中项 | `GetSelection` 在选项为空时返回元素数为 0 的 SafeArray，不再强行制造伪项 | `depth-audit.log` 模式 uia [PASS] |
| **D10** | 内存生命周期 | COM 客户端释放接口后控件销毁崩溃 | 引入 `THbControlObserver`（TComponent 观察者）绑定控件 `FreeNotification`，控件释放与 COM 释放完全双向解耦，`Control.Free` 与 `Provider._Release` 安全隔离 | `depth-audit.log` 模式 lifetime [PASS] |
| **D11** | 主题渲染 | 列表初始实际渲染背景色异常 | `THbVirtualList.EnsureGdiResources` 正确初始化 GDI 画刷，绑定当前主题的 `Tokens.Surface` | `depth-audit.log` 模式 theme [PASS] |
| **D12** | 主题缓存 | 同 DPI 下主题覆盖切换缓存未失效 | `EnsureGdiResources` 缓存 `Tokens.Surface`, `Tokens.Primary`, `Tokens.FontFamily`，检测同 DPI 下主题覆盖并重建 GDI 资源 | `depth-audit.log` 模式 theme [PASS] |
| **D13** | 键盘交互 | 网格就地编辑无正常光标状态机 | `THbDataGrid` 引入完整就地编辑光标状态机（`SelStart`, `SelLength`），支持 `VK_LEFT`, `VK_RIGHT`, `VK_HOME`, `VK_END`, `VK_DELETE`, `VK_BACK`，字符在光标处精确插入，测试 A, B, 左移, X 得到 AXB | `depth-audit.log` 模式 keyboard [PASS] |
| **D14** | 多实例隔离 | 实例 A 销毁导致实例 B 提供者失效 | `THbDataGrid.UnregisterProvider` 仅清理自身实例关联的提供者，各实例间物理隔离 | `depth-audit.log` 模式 reuse [PASS] |
| **D15** | 内存生命周期 | COM 释放后工厂返回野指针缓存 (UAF) | `THbBaseAutomationProvider.Destroy` 通知宿主 `UnregisterProvider` 清空 `FExportedGridProvider`；工厂创建时做重用垫片，彻底消除野指针与 UAF | `depth-audit.log` 模式 cachelife [PASS] |
| **D16** | 隐私边界 | free search text 渗透进展示状态持久化 | 移除 `THbPageViewHost` 中 `FilterText` 在 `SaveStateToManager`/`LoadStateFromManager` 中的注册与写入，过滤词作为业务域查询隔离在持久化模式之外 | `depth-audit.log` 模式 snapshot [PASS] |

---

## 二、外部实机 UIA 真实 HWND 挂接与模式验证

针对主管独立复核指出的「外部 PowerShell / .NET UIAutomationClient 从实机 HWND 获取为 `ControlType=Pane`、`GridPatternAvailable=false`」的阻断性缺陷：

1. **实机系统消息接通**:
   - `THbDataGrid` 完整实现并覆盖 `InitUIAutomationProvider: IRawElementProviderSimple` 与 `WMGetObject(var Message: TMessage) message WM_GETOBJECT`；
   - 正确识别并响应 64 位平台符号扩展的 `UiaRootObjectId` (`-25` / `$FFFFFFFFFFFFFFE7`)，调用 `UiaReturnRawElementProvider` 将服务端提供者挂入操作系统窗口树。
2. **外部独立客户端挂接测试**:
   - 服务端二进制: `UIShell.ExternalUIAServer.exe`（在真机非激活可见窗口 `WS_EX_NOACTIVATE` / `SW_SHOWNOACTIVATE` 下托管 `THbDataGrid`）
   - 客户端脚本: `External.UIAClient.ps1`（.NET `UIAutomationClient` 从系统真实 HWND 挂接）
   - **实测输出**:
     ```json
     {
       "Handle": 6228730,
       "ClassName": "THbDataGrid",
       "ControlType": "ControlType.DataGrid",
       "IsOffscreen": false,
       "GridPatternAvailable": true
     }
     ```
   - **退出码**: Client ExitCode = **0**
   - **证据归档**: `ci-logs/WO-20261019-HB-UISHELL-001/p5-r2-20261020/external-uia.log`

---

## 三、真机能效与 1,000 帧滚动基准数据

针对主管独立复核指出的「M01 必须真机可见呈现、提供未筛选逐帧 CSV、真实 p95 而非固定截断均值、区分 Heap 与 WorkingSet」的要求，探针套件升级采用 `TNoActivateForm`，全量执行真机可见绘制并完整落盘 CSV：

1. **VirtualList (20,000 行 / 28 DIP 紧凑密度 / 1,000 帧连续滚动)**:
   - 窗口状态: 真实可见、非激活 (`WS_EX_NOACTIVATE` / `SW_SHOWNOACTIVATE`)，每帧强制硬件 `Repaint`
   - 逐帧延迟 CSV: `ci-logs/WO-20261019-HB-UISHELL-001/p5-r2-20261020/frame_latencies_virtuallist.csv`（全量 1,000 帧原始记录）
   - 真实 p95 延迟: **15.30 ms**（门禁标准 <= 16.7 ms，达成 60 FPS 基准）
   - 内存指标区分:
     - WorkingSet 增量: **0.26 MB**（门禁标准 <= 2.0 MB）
     - Delphi 堆分配增量: **0.03 MB**
2. **DataGrid (10,000 行虚拟滚动 / 1,000 帧连续滚动)**:
   - 窗口状态: 真实可见、非激活 (`WS_EX_NOACTIVATE` / `SW_SHOWNOACTIVATE`)，每帧强制硬件 `Repaint`
   - 逐帧延迟 CSV: `ci-logs/WO-20261019-HB-UISHELL-001/p5-r2-20261020/frame_latencies_datagrid.csv`（全量 1,000 帧原始记录）
   - 真实 p95 延迟: **4.04 ms**（门禁标准 <= 16.7 ms，达成 247 FPS 基准）

---

## 四、全量回归验证与工程硬门禁总表

| 验证项 | 目标与执行范围 | 结果 | 退出码 | 证据日志 |
|---|---|---|---|---|
| **探针套件全量** | `HB.UIShellProbe.exe` (205 项全覆盖) | **205/205 PASS, 0 FAIL** | `0` | `probe-run.log` |
| **深度专项套件** | `UIShell.R1DepthAudit.exe` (7 种模式 D01..D16) | **ALL 7 MODES PASS** | `0` | `depth-audit.log` |
| **外部实机 UIA** | `UIShell.ExternalUIAServer.exe` + `External.UIAClient.ps1` | **GridPattern=True** | `0` | `external-uia.log` |
| **P5 历史基线** | `UIShell.P5Audit.exe` | **0 FAIL** | `0` | `p5-audit.log` |
| **P1 状态审计** | `UIShell.P1Audit.exe` (9 项) | **9/9 PASS** | `0` | `p1-audit.log` |
| **R1 边界审计** | `UIShell.R1BoundaryAudit.exe` (5 项) | **5/5 PASS** | `0` | `r1-boundary-audit.log` |
| **查询锁审计** | `UIShell.QueryLockAudit.exe` (1 项) | **1/1 PASS** | `0` | `querylock-audit.log` |
| **调色板对比度硬门禁** | `node 09_工程脚本/contrast-gate/check_palette_contrast.js` | **10 套主题 40 色对 0 违规** | `0` | `gate-contrast.log` |
| **字符集防腐硬门禁** | `node 09_工程脚本/mojibake-gate/check_mojibake.js` | **1024 个 .pas 扫描 0 损坏** | `0` | `gate-mojibake.log` |
| **UTF-8 BOM 守卫** | 全量已改动 Delphi 源码文件扫描 | **100% 具备 UTF-8 BOM** | `0` | `gate-bom.log` |

---

## 五、跨线隔离与会话章程合规声明

1. **开发甲资产 0 触碰**: 经 `git diff --stat Core/DeepBase.Judge.*` 校验，输出为 0 行变更，严格遵守开发甲/乙分工边界。
2. **字符集防腐硬纪律**: 所有修改及新增的 Delphi `.pas` 和 `.dpr` 文件首 3 字节强制包含 UTF-8 BOM (`\xef\xbb\xbf`)。
3. **无状态交付**: 所有产物均经过实机独立二进制构建与全量测试验证，已将全量原始证据归档在 `ci-logs/WO-20261019-HB-UISHELL-001/p5-r2-20261020/`。

请主控开展独立复核与验收裁决！
