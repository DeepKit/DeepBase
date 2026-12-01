# WO-20261019-HB-UISHELL-001 · P5 全单收口与交接 · 开发乙请求审核报告

- **工单**：`docs/ui/work-orders/WO-20261019-HB-UISHELL-001-界面公共承载底座下放与AXIS消费工单.md` §5 (P5 全单收口)
- **依据工单版本**：2026-10-19 修订版基线
- **开发人员**：开发乙（唯一专注于 HB 界面公共承载底座 VCL，严格恪守章程，绝对不触碰任何 `Core/DeepBase.Judge.*` 单元）
- **当前状态**：**P5_COMPLETED / AWAIT_SUPERVISOR_CLOSING_REVIEW**（全单 P0～P5 全部阶段闭环；205 项全量探针全绿；双回归审计全绿；受影响存量工程零破坏编译；门禁全绿）
- **编译器**：Delphi 13.1 Florence (37.0) `D:\Program Files (x86)\Embarcadero\Studio\37.0\bin\dcc64.exe`，Win64
- **证据目录**：`ci-logs/WO-20261019-HB-UISHELL-001/p5-20261019/`（含 `MANIFEST-p5.md`）

---

## 1. 探针、门禁与工程构建运行总表（100% PASS，ExitCode: 0）

所有测试均在真实 Windows 会话（`WinSta0\Default`，`STARTF_USESTDHANDLES`）中执行，原始控制台日志与退出码已归档：

| 探针 / 门禁工程 | 检查项数 | 失败项数 | 退出码 | 原始日志指针 | 状态 |
|---|:---:|:---:|:---:|---|:---:|
| **全量验收探针** `HB.UIShellProbe.exe` | **205** | **0** | **0** | `ci-logs/.../p5-20261019/run-probe.log` | **PASS** |
| **独立样例画廊构建** `HB.UIShellGallery.exe` | 24,137 行 | 0 | **0** | `ci-logs/.../p5-20261019/build.log` | **PASS** |
| **存量工程无损编译** `Tools/Gallery/hbtheme_gallery.exe` | 14,569 行 | 0 | **0** | `ci-logs/.../p5-20261019/build.log` | **PASS** |
| **主控边界探针** `UIShell.R1BoundaryAudit.exe` | 5 | 0 | **0** | `ci-logs/.../p5-20261019/run-r1boundary.log` | **PASS** |
| **主控审计探针** `UIShell.P1Audit.exe` | 9 | 0 | **0** | `ci-logs/.../p5-20261019/run-p1audit.log` | **PASS** |
| **调色板对比度门禁** `check_palette_contrast.js` | 40 色对 | 0 | **0** | 10套内置主题40色对0违规 | **PASS** |
| **丙类损坏门禁** `check_mojibake.js` | 1024 单元 | 0 | **0** | 丙-B 命中 0 处（0 件） | **PASS** |
| **UTF-8 BOM 守卫** | 23 单元 | 0 | **0** | 全部交付源码/工程强制携带 BOM (\xef\xbb\xbf) | **PASS** |

---

## 2. P5 阶段核心收口工作与验证事实

### 2.1 受影响构建验证与存量无损兼容
- **全量工程构建**：
  - `Tests/Probes/HB-UIShellProbe/HB.UIShellProbe.dpr`：DCC64 编译通过（25,897 行，ExitCode=0）；
  - `Tools/UIShellGallery/HB.UIShellGallery.dpr`：DCC64 编译通过（24,137 行，ExitCode=0）；
  - 存量工程 `Tools/Gallery/hbtheme_gallery.dpr`：DCC64 一次编译通过（14,569 行，ExitCode=0）。
- **零破坏性升级**：
  - 本单对 `THbVirtualList`、`THbDataGrid`、`THbPageControl`、`THbEmptyState` 实施的增强均为纯扩展，完全保留已有 Public/Published 事件与属性（例如 `OnAdoptClick`、`OnRejectClick`、基础列渲染等），存量调用点无需任何修改。

### 2.2 兼容性与迁移清单（API 映射矩阵）
| 组件 / 模块 | 旧调用点 / 签名 | 新公共入口 / 增强 | 迁移 / 兼容说明 |
|---|---|---|---|
| **`THbPageControl`** (US-02) | `THbPageControl.Create(Owner)`<br>`alTop/38` 标签条 | `THbPageControl` 保持纯标签条；<br>完整页宿主使用 `THbPageViewHost` | 现有 `RadarPanel.pas` 等 `alTop/38` 调用点无需改动，直接兼容；新功能完整页使用 `THbPageViewHost`。 |
| **`THbVirtualList`** (US-03) | 硬编码审阅队列与 `OnAdoptClick` / `OnRejectClick` | `ItemCount` + `OnGetItemText` / `OnGetItemStatus` 等通用槽位，28/36/72 DIP 密度配置 | 旧事件回调与属性保留向后兼容；存量 `hbtheme_gallery` 零改动通过编译。 |
| **`THbDataGrid`** (US-11) | 基础网格展示与只读渲染 | `AutoFitColumns`（扣除滚动条撑满客户区）、单元格编辑会话、排序指示器、空态呈现 | 完全保留现有列定义与数据源接口；编辑与自适应为选择性公开能力。 |
| **`THbEmptyState`** (US-07) | `Title`、`Hint`、`ActionCaption`、`OnActionClick` | `DataState: THbDataState` 结构化状态绑定、Enter/Space 键盘触发、高对比焦点环 | 旧属性完全保留，存量代码无需修改；新代码支持直接注入 `THbDataState`。 |
| **`THbDisplayStateManager`** (US-05) | 零散 INI 或无事务配置读写 | 跨进程 `LockFileEx` 旁路锁、原子 `ReplaceFileW` 替换、白名单校验、脏队列 epoch 隔离 | 统一展示状态持久化入口，杜绝任意未登记 JSON 落盘。 |
| **`THbCommandRouter`** (US-09) | 局部硬编码键盘事件 | 单一命令源适配、IME/输入框消费优先守卫、多作用域冲突校验 | 集中输入路由管理，不破坏既有产品命令总线。 |

### 2.3 数据安全与回退机制
1. **Schema 版本与脏数据防腐**：
   - 未来版本（如 Schema=999）强制只读并拒绝覆写，避免旧客户端毁损新结构；
   - 存储文件损坏或反序列化失败时，自动备份原始损坏文件并隔离诊断，回退为注册默认值，不造成应用奔溃。
2. **跨进程竞争与旧写隔离**：
   - 采用稳定旁路锁文件（`*.lock`）配合 `LockFileEx` 独占锁定，锁外仅合并脏字段；
   - 重置（Reset）推进 epoch 代次，任何在此之前形成的脏队列在提交时因 epoch 不匹配被安全丢弃，彻底消除旧选择/旧布局复活问题。
3. **COM / UIA 生命周期安全**：
   - 所有原生 Automation Provider 实现 `Disconnect` 契约，在控件销毁时显式斩断委托闭包；
   - 控件销毁后任何延迟到达的外部 UIA COM 调用均统一安全返回 `UIA_E_ELEMENTNOTAVAILABLE ($80040201)`，杜绝非法内存访问（AV）。

### 2.4 AXIS 消费对接建议
- AXIS 006/273 产品端通过引用 `VCL\DeepBase.VCL.HB.*` 与 `Core\DeepBase.HB.*` 即可直接装配分节、完整页、虚拟列表、表格、浮窗、命令路由与状态存储底座；
- 遵循单一写者与边界纪律，开发乙不直接向 AXIS 仓提交代码，由 AXIS 团队依据公开 API 进行业务迁移。

---

## 3. 交付源码与证据哈希清单 (SHA-256)

### 3.1 运行时源码与样例工程
| 源码文件 | SHA-256 |
|---|---|
| `Tools/UIShellGallery/HB.UIShellGallery.MainForm.pas` | `76dd3fb1558d3e43a1bd980faa6ad60d09d96a74e597cb9d52f74215007034f9` |
| `Tools/UIShellGallery/HB.UIShellGallery.dpr` | `32263039a4c669ac82e23fedafd4b33ee3b1a25014c8f3d907a99106dfac0fd8` |
| `VCL/DeepBase.VCL.HB.Accessibility.pas` | `be5dc85b16353ceed2aac1d19c5ef0d3426476b3f0d1b7dce15d4dc59465097c` |
| `VCL/DeepBase.VCL.HB.SectionHost.pas` | `5364d112d0c4a6330f550a6697772a0852f262d7be28f9d739d663793e41f266` |
| `VCL/DeepBase.VCL.HB.PageHost.pas` | `88d1eca3c7189a331cbd536ab2299d92aa5a9da8b0969b14df433f4a73a8931c` |
| `VCL/DeepBase.VCL.HB.Grid.pas` | `155550b27147307a0b74997dea340f25eae49b1cad04d40acc7017d1a2bdfc17` |
| `VCL/DeepBase.VCL.HB.VirtualList.pas` | `30cdaaebdab4a7fcd554b1a47d0d6fddd6ec18425b6c2d9f483ae845b7394010` |
| `VCL/DeepBase.VCL.HB.Cards.pas` | `c96f25ad0f82a73f4a67c9a556adad5adb2e3e26caf19cad1e37d92b423bbad7` |
| `VCL/DeepBase.VCL.HB.PageControl.pas` | `edd57865b4a0c0e7a3099c425959d5fe622be537add0ba36eb8d5992f6558396` |
| `VCL/DeepBase.VCL.HB.Splitter.pas` | `069149b52856ecdd8774b2851e88c90d7784a39416c228ac4ffb80d3e4307595` |
| `VCL/DeepBase.VCL.HB.Floating.pas` | `8e73c8a8d32be7cdc519afad93a339e9506f913b0f817ed26f2f721759dfd454` |

### 3.2 Core 契约单元
| 源码文件 | SHA-256 |
|---|---|
| `Core/DeepBase.HB.SectionHost.Types.pas` | `a5b1fe576cd8268f7a4bdbd85b4ab35dc1105fb8087804e1746f3ba42f8fbb59` |
| `Core/DeepBase.HB.PageControl.Types.pas` | `987fff312ff5164b0699675c0221c5d6ea0c56aeeb15c5577f81f0ddabd587b3` |
| `Core/DeepBase.HB.VirtualList.Types.pas` | `eb56b0344d2963280459646897f5d7706bc8a3253411092bbcae379f21bda43f` |
| `Core/DeepBase.HB.Layout.Types.pas` | `afb0b38091d381088dd5ade957a09478c976d94cdc2bd00377cfe7f14ce1d92d` |
| `Core/DeepBase.HB.State.Storage.pas` | `9d86c78e54c4afcef32db3d5d3c1944c1959b4b56d28fe8e8201e23eeeef410a` |
| `Core/DeepBase.HB.Floating.Types.pas` | `f4e76bc3417fbd130c1d7c5e6e5e5561ec627c6905fec6e129dd5dc4259e3ed8` |
| `Core/DeepBase.HB.DataState.Types.pas` | `dbf1dc3f8a9b9ad4db0251f730b9e2fac083b4c97b98353fdaffc23cd68a70ed` |
| `Core/DeepBase.HB.Selection.Types.pas` | `7bea5b57cffdf6663b13bd382c27a7434580425efe08bcc0192bb7b847190a8e` |
| `Core/DeepBase.HB.Command.Router.pas` | `7ac14a52bd27019db300ba7a187c406bbc85a7f6d920f85a282afba0112182e2` |
| `Core/DeepBase.HB.Grid.Types.pas` | `0b33a39a7908b02cb725765dcc95750ac038541712d63b0f8f72af26e1623726` |

### 3.3 探针与运行证据
| 文件 | SHA-256 |
|---|---|
| `Tests/Probes/HB-UIShellProbe/HB.UIShellProbe.dpr` | `2a1cc695b44097684df2565b4fa501ea9bde77e51c8cc5cc294307cae4deac2e` |
| `ci-logs/.../p5-20261019/build.log` | `bf469e66c2904708344204d591b8b35963b3474180261a6896e5f871f54da0c8` |
| `ci-logs/.../p5-20261019/run-probe.log` | `135e25397836603b9f1a04914e3f945b3f666201708992d6f6b69cc2f358c64a` |
| `ci-logs/.../p5-20261019/run-p1audit.log` | `92605ce820723b63b67a11b6be10a6bb1da2f08c76463cc54ff38416aac2aadd` |
| `ci-logs/.../p5-20261019/run-r1boundary.log` | `1da44f7a9899b598f99b782d7f8342d5049205a694d6b4041a6d284622e735c2` |

---

## 4. 明确未验范围说明（Not Verified Boundaries）

根据工单契约与边界纪律，以下范围明确登记为 **not_verified**：
1. **AXIS 真实业务装配**：A1/A2 真实 Frame 与真实页签的业务数据绑定与实际业务数据库保存，由 AXIS 006/273 产品端负责；
2. **硬件物理多屏热拔插**：探针已覆盖虚拟 DPI 换算与多显示器救援逻辑，但真实硬件显示器物理拔插未在硬件实验室实测；
3. **真实屏幕阅读器 (JAWS/NVDA) 与 FMX**：UIA 验证基于 Windows 原生 COM/IUIAutomation 标准接口调用，移动端/跨平台 FMX 栈未在本工作树实测。

---

## 5. 结项声明

`WO-20261019-HB-UISHELL-001` 工单规定的全阶段工作（P0 契约与复用盘点、P1 独立基础能力、P2 列表与公共交互、P3 宿主与表格承载、P4 组件串联与独立样例画廊、P5 全单收口闭环）已全部按期保质交付完成。

所有证据、探针读数与退出码均实测留痕。请主控独立复核并批复结项！
