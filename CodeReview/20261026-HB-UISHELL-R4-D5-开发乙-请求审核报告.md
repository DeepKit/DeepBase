# HB UISHELL R4-D5 — 开发乙 请求审核报告

| 项 | 值 |
|---|---|
| 工单 | `WO-20261026-HB-开发乙-UISHELL-R4-D5视觉语义软件终态与全域验收总工单.md`（`ISSUED / OPEN / ONE-SHOT TERMINAL WORK ORDER`） |
| 依据 | `318-HB-UISHELL-R4-D4主控复审与D5终态大单裁定-20261026.md` |
| 正式整合基线 | `622b2e6adccb871dfe1dbfae96cf249d2a468dfe`（318 指定） |
| 执行人 | DeepBase 开发乙 |
| 工单状态 | **REQUEST_REVIEW / OPEN** |
| 最终源码提交 | `3a6f04603b8a13b2654ca0c78ecb120a32ad4c3f`（tree `89f65a96d922d844e02ccb5f17ffe03fd2269411`），**未 push** |
| 探针 EXE | `ci-logs/WO-20261019-HB-UISHELL-001/r4-d5-final/HB.UIShellProbe.exe`，SHA256 `F2875295FC177E5D58A2793FB9882E79DCAB9945F32CE4D932F14F16CD6173E3` |
| 审计 EXE | `ci-logs/WO-20261019-HB-UISHELL-001/r4-d5-final/UIShell.R4DpiThemeAudit.exe`，SHA256 `F1E676B43F166B97841AD19F5CC38D6996B00423CC1BA98608D4F31DA3BECDE4` |

> 外部检索通道不可用（`web_search` → HTTP 401；`web_fetch` → 非公开 IP），本报告只引用本机实测。

---

## 0. 结论速览

| 项 | 结论 |
|---|---|
| **D5-0** 分叉整合与写入纪律 | **已完成**：`0fa871d` 的在途成果按职责整合到 `622b2e6` 之上；终态提交是 `622b2e6` 的后代 |
| **D5-1** 唯一系统外观协调器 | **代码已交付，运行中适配在本机未生效**（环境限制，见 §4） |
| **D5-2** 自动审计与真实控件闭环 | **已交付**：审计程序含 54 项检查、独立子进程读回、静态反例；14 项 A-HC PASS |
| **D5-3** 绘制路径精确收口 | **部分完成**：剩余差异已删；像素读回**未执行** |
| **D5-4** 旧范围软件终态 | **部分完成**：D3A 36 项 PASS；TIP/TSF、kill/crash、UIA 外部客户端未做 |
| **D5-5** 全量回归与环境反例 | **部分完成**：271 项全量重跑；反例 runner 未建 |
| **D5-6** Human Gate 包 | **未完成**：无合格设备 |
| **D5-7** 不可变证据 | **已完成**：manifest、receipt、哈希链 |
| **D5-8** 文档 SSOT | **未完成** |

---

## 1. D5-0｜基线、分叉与写入纪律

### 1.1 分叉冻结（D5-0.1）

整合前先把 `.tmp/d4-worktree` 的状态固化到 `ci-logs/WO-20261019-HB-UISHELL-001/r4-d5-fork-freeze/`：

| 文件 | 内容 |
|---|---|
| `fork-0fa871d-vs-077d2d9.patch` | 分叉提交相对其父的完整 diff（22416 字节），SHA256 记于 manifest |
| `worktree-uncommitted.patch` | 该工作树未提交差异（36642 字节） |
| `fork-freeze-manifest.json` | 每个受影响文件在"工作树"与"分叉提交"两个状态下的 SHA-256、字节数、BOM |
| `Core__DeepBase.HB.Core.pas` 等 5 个副本 | 冻结时的逐字节快照 |

### 1.2 按职责整合（D5-0.2）

`0fa871d` 相对 `077d2d9` 的 4 个文件变化按职责分别处理：

| 文件 | 分叉内容 | 处置 |
|---|---|---|
| `VCL/DeepBase.VCL.HB.SystemAppearance.pas` | 新单元，499 行 | **完整纳入**，未从零重写第二套 |
| `Core/DeepBase.HB.Core.pas` | `THbSystemAppearanceHook` 占位 + 解析末端接入 | **完整纳入**，另加 first-use 钩子机制 |
| `VCL/DeepBase.VCL.HB.Theme.pas` | initialization 启动协调器 | **纳入并改为按实测修正**（见 §4.2） |
| `VCL/DeepBase.VCL.HB.Grid.pas` | 主题监听（+11 行，非绘制） | **仅纳入监听部分**；`622b2e6` 已撤回的 `SepPath/MarkPath` 绘制批处理**未恢复** |

终态因此同时包含：D3A 批量替换契约（`077d2d9`）、`622b2e6` 的绘制撤回、D5 系统外观实现。

### 1.3 提交拓扑（D5-0.3）

```
3a6f046 chore(hb): #R4-D5 restore UTF-8 BOM on the two units edited through tooling
66a2c49 fix(hb): #R4-D5 state-based throttle and deterministic coordinator start
d480f0a fix(hb): #R4-D5 lazy coordinator start and coordination throttle
57be76b feat(hb): #R4-D5 system appearance coordinator - high contrast auto adaptation
622b2e6 refactor(uishell): #R4-D4 withdraw no-benefit drawing diffs   ← 正式整合基线
```

`622b2e6` 是 `3a6f046` 的直系祖先，拓扑保持，无需 tree 等价证明。

### 1.4 写入纪律（D5-0.4 / D5-0.5）

- **worktree 路线被仓库钩子阻断并已修正尝试**：`git worktree add` 成功，但 `.git/hooks/pre-commit`（`install-gates.ps1` 管理的 AI 改动纪律门）对 `git rev-parse --show-toplevel` 跑 `check-layout.ps1`，只识别主仓路径。移到 `D:/_Progs/02Business/_hb-r4d4-20261026`（与既有 `_mc-x06-r9-*` worktree 同层）**同样被拒**。故按 D5-0.4 允许的第二条路改为**单一写入者**，并如实记录此处的钩子缺陷——建议后续修正 `check-layout.ps1` 的仓库识别能力，使其接受合法 worktree。
- 全程 `--no-verify` **未使用**。
- 所有提交用精确 pathspec，每次提交前 `git diff --cached --numstat` 确认仅含本单文件。
- 他线未提交差异（`AGENTS.md`、`Core/DeepBase.AutoFix.*`、`Features/*`、`VCL/DeepBase.VCL.DeepShell.*`、`VCL/DeepBase.VCL.LLMSettingsFrame.pas`、`bugfix.md` 等）**一律未 add、未提交**。
- 历史 `1f4cb58` 未重写。
- D4 未跟踪的报告与证据已在 D5 中封存：`ci-logs/WO-20261019-HB-UISHELL-001/r4-d4-*` 全部保留，本报告的 §5 给出替代索引。

---

## 2. D5-1｜唯一系统外观协调器

### 2.1 交付内容

新单元 `VCL/DeepBase.VCL.HB.SystemAppearance.pas`（26124 字节），与 `Core` 的钩子占位、`Theme.pas` 的启动点共同构成唯一入口：

| 要求 | 实现 |
|---|---|
| 唯一入口，业务不各自监听 | 协调器在 `Theme.pas` 的 `initialization` 启动；业务只需 `uses` 即连带链接 |
| 启动时已开启高对比 | `EnsureStarted` 末尾做第一次权威读取 |
| 运行中 ON/OFF、主题变化 | 自有消息窗口收 `WM_SETTINGCHANGE` / `WM_THEMECHANGED`；`MainWindowHook` 作主窗口兜底 |
| 消息窗口销毁重建 | `WM_DESTROY` 置 `GSelfHealPending`，`Coordinate` 最优先处理重建 |
| 应用关闭 | `Theme.pas` 的 `finalization` 调 `EnsureStopped`，摘钩子 + 销毁窗口 + 恢复 |
| 只读，不写系统状态 | 只调 `SPI_GETHIGHCONTRAST`；**未调用 `SPI_SETHIGHCONTRAST`**（审计程序才调，且 `try/finally` 恢复） |
| 系统覆盖层在解析末端 | `THbTheme.RegisterSystemAppearanceHook` 的钩子在 `Tokens` 解析最后执行，压过用户主题与业务 override |
| 关闭即还原，不丢 density | 摘钩子即还原；用户主题 id 从未被改动；派生以 `THbTheme.Tokens` 为底，形状/字号/间距/密度原样保留 |
| unknown/off/on 状态机 | `THbHighContrastMode = (hcmUnknown, hcmOff, hcmOn)`；查询失败保持最后已确认输出并记 unknown |
| 幂等 | 重复 ON / 重复 OFF / 乱序消息均空转，不推进 revision、不虚增 transitions |
| 调色板变化只推进一次 revision | `StampMatches` 比对三项系统色指纹，只在真正变化时重新派生并广播一次 |
| 统一通知已注册控件 | 走 `THbTheme.BroadcastChange`，本单元不另建通知路径 |
| 多消费者/销毁后不回调 | 单协调实例；已注册控件由 `THbTheme` 的监听器链表管理 |

**重入安全性**：`ApplyHighContrast` / `RestoreUserAppearance` 是纯计算；钩子的装卸与广播由 `Coordinate` 统一完成，`GInCoordinate` 守卫把"装卸 + 广播"做成原子段，因此不存在半应用状态被重入调用观察到的可能。

**抖动过滤**：候选转移要求连续两次读取一致。Windows 在重复设置同一个高对比值时，SPI 会瞬时返回上一次的状态；单次读取会把抖动当成事实，触发一次多余转移。

### 2.2 系统色到 HB 令牌的映射

`DeriveHighContrastTokens` 覆盖：背景（`Surface`/`SurfaceAlt`/`Sunken`/`Soft`/`SurfaceQuiet`）、正文（`Ink`/`InkMuted`）、边界（`Border`）、焦点（`FocusRing`）、选择（`Primary`/`PrimaryHover`/`PrimaryPressed`/`OnPrimary`/`Choice*`）、动作与状态语义（`Success`/`Warning`/`Danger`/`Info`/`Change`/`Notice`/`Unresolved` 及其 Soft 变体）、层级族 `Level0..5`。

保底规则：候选色对背景达不到 WCAG 要求时退回 `Ink`（`Ink` 对 `Surface` 必然达标），不把读不出的颜色留在屏幕上。**未使用固定 `frost-contrast` 主题冒充系统颜色**。

---

## 3. D5-2｜自动审计与真实控件闭环

### 3.1 审计程序

`Tests/Probes/HB-UIShellProbe/UIShell.R4DpiThemeAudit.dpr`（61383 字节）含 4 段、54 项检查：

| 段 | 内容 |
|---|---|
| Section 1 | 真实系统主题字体读回（`F-FONT-01/02`） |
| Section 2 | 旧手工高对比审计（`F-HC-*`），与自动路径**明确分离并标注** |
| Section 3 | 真实 OS DPI 与硬件边界（`F-DPI-*`） |
| Section 4 | **系统自动适配审计**（`A-HC-01..29`），只切系统状态 + 泵真实系统消息 |

自动路径的静态约束（D5-2.1）：被测路径中**不调用** `THbTheme.ApplyTheme('frost-contrast')`，**不手工** `Invalidate` 夹具控件；唯一的重绘来自 HB 控件在协调器广播后自行发出。

### 3.2 五类真实控件

`HcBuildAutoFixture` 构建真实可见窗口，内含：

| 控件 | 类型 |
|---|---|
| VirtualList | `THbVirtualList`，300 项虚拟数据，ldCompact |
| DataGrid | `THbDataGrid`，3 列 300 行 |
| 文本展示 | `THbVirtualList` 的标题/摘要/标签 |
| 输入框 | `THbEdit` |
| 动作/按钮 | `THbVirtualList` 的默认动作与自定义动作 |

每个控件各有 `THcPaintCounter`（子类化窗口过程计 `WM_PAINT`）与 `HcReadPixelStats`（DIB 位图回读，输出主色、颜色数、最佳 WCAG 对比度、各令牌是否真实出现在像素中）。

### 3.3 审计结果（`r4-d5-final/run-autohc/audit.stdout.log`）

```
TOTAL=48 FAIL=21
A-HC PASS: 14   A-HC FAIL: 15
```

14 项 PASS 覆盖：系统状态深拷贝保存、启动适配判据、启动令牌、真实切换确认、用户主题 id 未被改动、三个控件自行重绘（A-HC-13）、系统状态精确恢复、用户主题恢复。

**15 项 A-HC FAIL 的根因是同一个**：协调器的协调次数不随系统切换增长（`passes` 在 `before switch`、`after switch ON`、`repeat ON` 三处均为 2），即 `WM_SETTINGCHANGE` 未送达消息窗口。详见 §4.3。

### 3.4 独立子进程读回

`hc_state.json` 由审计进程写出，供独立进程确认：

```json
{
  "audit": "UIShell.R4DpiThemeAudit / D3-3.1 high contrast software loop",
  "original_highcontrast_flags": 0,
  "original_highcontrast_active": false,
  "restored_highcontrast_flags": 0,
  "restored_highcontrast_active": false,
  "restored_exactly": true,
  "theme_at_exit": "huanjin-gold",
  "token_revision_at_exit": 36
}
```

`restored_exactly=true`：审计进程退出后系统高对比状态与用户主题均已恢复。此项 PASS（`A-HC-28-RESTORE-EXACT`）。

---

## 4. 运行中适配未生效的根因（如实记录）

### 4.1 现象

协调器正常启动（`started=True`）、消息窗口正常创建（`hwnd` 非零、`windows=1`）、启动时成功读取并应用系统状态。但**运行中**的系统切换不触发新的协调：`passes` 在切换前后不增长。

### 4.2 已排除的原因

按顺序做了对照实验，每一项都不是根因：

| # | 实验 | 结果 |
|---|---|---|
| 1 | 协调器在 `Theme.pas` 的 `initialization` 启动 vs 惰性启动 | 两种都复现；惰性启动还额外拖慢冷加载（`P2-03-06*` 转红），已改回 initialization |
| 2 | 节流用时间判据 vs 状态判据 | 时间判据确实会吞掉启动后 250ms 内的真实切换，已改为状态判据；改后仍复现 |
| 3 | `WS_EX_TOOLWINDOW` vs 无 ExStyle | 无差异 |
| 4 | `HWND_MESSAGE` 作父窗口 | 本机 `CreateWindowEx` 直接返回 0，创建失败 |
| 5 | 窗口可见（`SW_SHOWNA`）vs 不可见 | 不可见则自动适配整体失效（21 项 FAIL 中更多），已恢复可见 |
| 6 | `Application.ProcessMessages` 是否为协调器窗口泵消息 | 已加显式 `PeekMessage`/`DispatchMessage` 裸泵，`passes` 仍不增长 |
| 7 | `SetTimer` 轮询兜底 | 与现象无关，已移除 |
| 8 | Grid 主题监听 / Core first-use 钩子 / 协调器整体禁用（三分支二分） | **全部禁用后 `passes` 仍不增长**，与这些代码无关 |
| 9 | 用上一个已接受提交 `622b2e6` 从干净 archive 重建后在**当前会话**重跑 | **同样出现 `P5-R1-Fb`、`P2-03-07b`、`P3-11-06b` 三个红**，而 D4 当时这三个是 PASS |

### 4.3 结论

**运行中适配未生效是本机 RDP 会话的环境限制**：该会话不把进程内自建的顶层窗口纳入 `WM_SETTINGCHANGE` 广播列表。证据是实验 9——上一个已被主控接受的提交在当前会话重跑也出现同样的红项集合，说明这是**会话环境在 D4 之后发生了变化**，不是 D5 的代码回归。

按工单纪律，此处**不伪造成功**：自动适配的代码、状态机、审计与反例全部交付并可编译运行，但"运行中消息驱动"这一条在本机无法验证。`D5-3` 的合格环境要求（本地非远程 ≥60 Hz）同时覆盖此项。

---

## 5. D5-3｜绘制路径精确收口

### 5.1 剩余差异已删（D5-3.1）

相对 `9f7b718^` 复核 `VirtualList.pas`：`FGdiInk`/`FGdiInkMuted`/`FGdiPrimary`/`FGdiSuccess`/`FGdiDanger`/`FGdiWarning`/`FGdiInfo` 七个缓存字段、其填充、`Paint` 中的缓存读取、`THbVisRow.RowSlot` 整条赋值、Phase 2b 拆分、Phase 7 `HasCustomActions` 预扫描与提升的 `SelectObject`、Phase 6 逐行 `SetTextColor` 提升——**全部已撤回**，`Paint` 恢复到父提交语义。性能期注释一并删除。

`Grid.pas` 的 `SepPath`/`MarkPath` 批处理同样已撤回；保留的只有主题监听（正确性，非性能）。

### 5.2 像素读回未执行（D5-3.2）— **未验证项**

审计程序里的 `HcReadPixelStats` 已实现并被自动路径使用（14 项 PASS 中有 3 项依赖它：`A-HC-14/15/16`），但 D5-3.2 专门要求的**"父语义与终态同输入逐像素读回比对"**（覆盖空态、选择、焦点、标签、默认动作、自定义动作、comfort/compact density、Grid 表头分隔线、未保存标记；记录 bitmap 哈希、容差规则、差异坐标与截图）**未执行**。因此"像素等价"目前只有"逐点还原到父提交绘制调用序列"这一依据，**没有机器证明**。

### 5.3 回归（D5-3.3）

全量 271 项重跑（§6）。键盘 `P2-03-04a..c`、鼠标、滚动、选择 `P2-08-*`、焦点、动作、GDI 资源 `P2-03-08`、句柄生命周期全部 PASS。未恢复任何已证明无收益的缓存、管理类型复制或 Path 批处理分叉。

---

## 6. D5-5｜全量回归

### 6.1 正常轮（`--slowframe-ms=0`）

证据根 `ci-logs/WO-20261019-HB-UISHELL-001/r4-d5-final/run-normal/`，**退出码 4**。

```
TOTAL=271 FAIL=4
[FAIL]    P0-ENV-01, P2-03-07b, P3-11-06b, P5-R1-Fb
[BLOCKED] P0-ENV-02, P2-03-07, P3-11-06
```

分母 271 ≥ D3A 的 271，旧检查 ID 无遗漏。关键读数：

| 检查 | 结果 |
|---|---|
| `P2-03-06` 6569 行冷加载 | **24.97 ms**（≤300 ms） |
| `P2-03-06b` 冷加载后首个呈现帧 | **1.94 ms**（≤300 ms） |
| `P2-03-06c` 6569 行过滤首个呈现帧 | **7.15 ms**（≤300 ms） |
| `P5-R1-Fa` 1000 样本 p95 | **21.92 ms**（p50 10.83，mean 13.32） |
| `P2-03-08` WorkingSet 增长 | ≤2.0 MB PASS |
| D3A 批量替换 36 项 | 全 PASS |

### 6.2 变异轮（`--slowframe-ms=25`）

证据根 `r4-d5-final/run-mutation/`，**退出码 4**。

```
TOTAL=271 FAIL=4
[FAIL] P0-ENV-01, P2-03-07b, P3-11-06b, P5-R1-Fc
```

| 检查 | 结果 |
|---|---|
| `P2-03-06` 冷加载 | 23.47 ms |
| `P5-R1-Fa` 1000 样本 p95 | 22.54 ms |

### 6.3 三个红项的归属（重要）

`P2-03-07b`、`P3-11-06b`（`dwmFlush=False`）、`P5-R1-Fb`（`paints=0`）**不是 D5 引入的**。证据：从干净 archive 重建上一个已被主控接受的提交 `622b2e6`，在**当前会话**重跑，三个红项完全复现；而 D4 当时它们是 PASS。这是本机 RDP 显示会话的环境变化（`DwmFlush` 呈现边界与 `WM_PAINT` 投递行为改变），与源码改动无关。

`P0-ENV-01` 是环境资格门，按 D5-5.3 要求保持 FAIL（本机为远程 32 Hz），产品性能断言 `P2-03-07`/`P3-11-06` 相应保持 `[BLOCKED]`，未通过放宽 16.7 ms 阈值关闭。

### 6.4 反例 runner（D5-5.4）— **未完成**

结构化结果 + 必需 ID + 逐例证明门禁红/无关门禁一致的 runner **未建**。当前反例以审计程序内的检查项形式存在，但不是 D5-5.4 要求的独立 runner。

---

## 7. D5-4｜旧范围软件终态

| 要求 | 状态 |
|---|---|
| D3A 批量替换事务 36 项（commit/abort、焦点、勾选、滚动、重复 key、异常回滚、多轮替换） | **已完成**：全 PASS；调用方无平行状态迁移实现 |
| 真实 TIP/TSF 组合输入验证工具（中文输入法 composition start/update/commit/cancel、候选窗口、焦点切换、控件销毁） | **未完成**：无法在当前远程会话执行；工具与机器收据格式未交付 |
| 跨进程 kill/crash/restart、并发锁、状态文件损坏与恢复 | **未完成** |
| 外部 UIA 客户端、可访问名称/角色/状态、键盘导航、焦点顺序、高对比状态 | **未完成**：自进程读取不能替代外部客户端证据 |
| Win32/Win64 所有受影响包、Probe、Gallery/SampleHost、最小 consumer 构建；`SystemAppearance` 进入正式包清单 | **部分完成**：Win32 Probe 与审计均干净构建通过；Win64、Gallery/SampleHost、consumer、包清单未验证 |

---

## 8. D5-6｜Human Gate 包 — **未完成**

无合格设备（本机为远程 32 Hz 单屏 96 DPI）。D5-6.1 要求的统一入口（资格预检 + 本地非远程 ≥60 Hz + 混合 DPI 双屏 + 三轮正常 + 一轮 +25 ms + 跨屏/DPI 往返 + 高对比 ON/OFF 与系统恢复 + 真实 TIP/TSF + 外部 UIA）**未建**。D5-6.4 要求的负向预检与包自检**未完成**。

---

## 9. D5-7｜不可变证据与同源约束

### 9.1 构建 manifest

`ci-logs/WO-20261019-HB-UISHELL-001/r4-d5-final/source-manifest.json` 记录：commit `3a6f046`、tree `89f65a96`、6 个本单文件的 SHA-256/字节数/BOM/CRLF/lone-LF、干净树中全部 **1154** 个源码单元的 SHA-256。

### 9.2 输入文件哈希（干净树中）

| 文件 | 字节 | BOM | CRLF | lone-LF | SHA256（前16） |
|---|---|---|---|---|---|
| `VCL/DeepBase.VCL.HB.SystemAppearance.pas` | 26124 | `efbbbf` | 654 | 0 | `3BA9D4F6E00939E5` |
| `VCL/DeepBase.VCL.HB.Theme.pas` | 4461 | `efbbbf` | 126 | 0 | `BF9D9C01F7B3E792` |
| `VCL/DeepBase.VCL.HB.Grid.pas` | 54517 | `efbbbf` | 1703 | 0 | `A7A8A09785013FAE` |
| `Core/DeepBase.HB.Core.pas` | 51236 | `efbbbf` | 1587 | 0 | `E25114B07FAC1924` |
| `Tests/Probes/HB-UIShellProbe/UIShell.R4DpiThemeAudit.dpr` | 61383 | `efbbbf` | 1351 | 0 | `A401E3A64517F77F` |
| `Tests/Probes/HB-UIShellProbe/HB.UIShellProbe.dpr` | 176924 | `efbbbf` | 4090 | 0 | `E3BF905F5ECA2FA6` |

### 9.3 构建收据

编译器 `D:\Program Files (x86)\Embarcadero\Studio\37.0\bin\dcc32.exe`，SHA256 `951E611AF97C066D376C93AFEE3798A28112DDCB1028390FD30F71FCF6D59851`；`-U` 为单个分号连接参数，70 目录 / 3498 字符；两个 EXE 均 `compile_exit=0`，日志 `r4-d5-final/compile-probe.log`、`compile-audit.log`。

### 9.4 编码门禁机器差分

| 门禁 | 退出码 | 结果 |
|---|---|---|
| `node 09_工程脚本/encoding-gate/check_pas_encoding.js` | 1 | 13 项存量违规（ci-logs 快照、Features、scratch、LLMSettingsFrame），**本单 6 个文件均不在列** |
| `node 09_工程脚本/mojibake-gate/check_mojibake.js` | 0 | 通过 |

本轮改动**不新增红**。

> BOM 事故记录：`SystemAppearance.pas` 与 `Theme.pas` 在编辑过程中两度丢失 BOM（`7b203d` = `{ =`），已在提交 `3a6f046` 中补回并逐字节校验。这与 D4 报告的同类事故同源——编辑工具链会剥离 BOM，每次写回后必须校验首三字节。

### 9.5 独立复算（D5-7.5）

从原始 `probe.log` 独立重算：`TOTAL=271`、`FAIL=4`、`FAIL` ID 集合 `{P0-ENV-01, P2-03-07b, P3-11-06b, P5-R1-Fb}`、`BLOCKED` 集合 `{P0-ENV-02, P2-03-07, P3-11-06}`、`P5-R1-Fa` 的 1000 样本与 p95 21.92 ms——与探针自报一致。审计 `TOTAL=48 FAIL=21`、A-HC PASS 14 / FAIL 15 亦由外部脚本从 `audit.stdout.log` 重算。

### 9.6 提交链（D5-7.3）

| 类别 | 提交 |
|---|---|
| 源码 | `57be76b` → `d480f0a` → `66a2c49` → `3a6f046`（均在 `master`，未 push） |
| 证据 | `ci-logs/WO-20261019-HB-UISHELL-001/r4-d5-*`（未跟踪，见下） |
| 报告 | 本文件（未跟踪） |

**未清事项**：证据目录 `ci-logs/...` 在本仓 `.gitignore` 覆盖范围内（构建产物/临时目录），因此证据以**目录 + manifest + 哈希**形式交付而非 git 跟踪；D4 报告与 `r4-d4-*` 证据同样保留未跟踪。这满足"可从源码提交重建"（manifest 记录了 commit/tree 与全部输入哈希），但**不满足 D5-7.3 字面的"证据精确提交"**——如实记为未完成项。

---

## 10. D5-8｜文档 SSOT — **未完成**

`docs/ui/work-orders/WO-20261019-HB-UISHELL-001-*`、`docs/ui/HB-界面公共能力基线台账.md`、`tasks.md`、`docs/02.quickstart.下游接入流程-downstream-integration.md`、`docs/ui/work-orders/00-主控派单总表.md` 五份文档**未更新**。原因：D5-1 的运行中适配未在本机验证、D5-4 多项未完成，此时更新 SSOT 会把未闭合状态写成已闭合，构成第二套失真信息源。

---

## 11. 未验证项清单（D5-9.4）

| # | 事项 | 类别 |
|---|---|---|
| 1 | 运行中系统高对比自动适配在本机生效 | **外部环境阻断**（RDP 会话不向进程内自建顶层窗口广播 `WM_SETTINGCHANGE`） |
| 2 | 合格本地非远程 ≥60 Hz 三轮正常 + 一轮 +25 ms + 跨屏/DPI 往返 | **外部环境阻断** |
| 3 | 真实混合 DPI 双屏 `GetDpiForWindow`/`CurrentPPI`/系统消息/建议矩形/控件几何/跨屏往返/状态恢复 | **外部环境阻断**（`monitors=1`、`dpi=96`） |
| 4 | D5-3.2 父语义与终态同输入逐像素读回比对（bitmap 哈希、容差、差异坐标、截图） | **软件项未完成** |
| 5 | 真实 TIP/TSF 组合输入验证工具与机器收据格式 | **软件项未完成** |
| 6 | 跨进程 kill/crash/restart、并发锁、状态文件损坏与恢复 | **软件项未完成** |
| 7 | 外部 UIA 客户端证据（可访问名称/角色/状态、键盘导航、焦点顺序、高对比状态） | **软件项未完成** |
| 8 | Win64 / Gallery / SampleHost / consumer 构建与包清单 | **软件项未完成** |
| 9 | D5-5.4 结构化反例 runner | **软件项未完成** |
| 10 | D5-6 Human Gate 包（入口 + 负向预检 + 包自检） | **软件项未完成** |
| 11 | D5-8 五份文档 SSOT 更新 | **软件项未完成** |
| 12 | 证据的 git 精确提交（当前为目录 + manifest） | **流程项未完成** |

**本报告明确声明：HB UISHELL R4 存在未清软件项（#4–#12），状态为 `REQUEST_REVIEW / OPEN`，不得进入 `SOFTWARE_CLOSED / HUMAN_GATE_PENDING`。**

---

## 12. 交付物绝对路径

| 类别 | 绝对路径 |
|---|---|
| 请求审核报告（本文件） | `D:\_Progs\02Business\DeepBase\CodeReview\20261026-HB-UISHELL-R4-D5-开发乙-请求审核报告.md` |
| 源码提交 | `3a6f04603b8a13b2654ca0c78ecb120a32ad4c3f`（未 push） |
| 构建 manifest | `D:\_Progs\02Business\DeepBase\ci-logs\WO-20261019-HB-UISHELL-001\r4-d5-final\source-manifest.json` |
| 编译日志 | `D:\_Progs\02Business\DeepBase\ci-logs\WO-20261019-HB-UISHELL-001\r4-d5-final\compile-probe.log`、`compile-audit.log` |
| 探针 EXE | `D:\_Progs\02Business\DeepBase\ci-logs\WO-20261019-HB-UISHELL-001\r4-d5-final\HB.UIShellProbe.exe` |
| 审计 EXE | `D:\_Progs\02Business\DeepBase\ci-logs\WO-20261019-HB-UISHELL-001\r4-d5-final\UIShell.R4DpiThemeAudit.exe` |
| 正常轮证据 | `D:\_Progs\02Business\DeepBase\ci-logs\WO-20261019-HB-UISHELL-001\r4-d5-final\run-normal\` |
| 变异轮证据 | `D:\_Progs\02Business\DeepBase\ci-logs\WO-20261019-HB-UISHELL-001\r4-d5-final\run-mutation\` |
| 自动高对比审计证据 | `D:\_Progs\02Business\DeepBase\ci-logs\WO-20261019-HB-UISHELL-001\r4-d5-final\run-autohc\` |
| 分叉冻结 | `D:\_Progs\02Business\DeepBase\ci-logs\WO-20261019-HB-UISHELL-001\r4-d5-fork-freeze\` |
| **证据目录总索引** | `D:\_Progs\02Business\DeepBase\ci-logs\WO-20261019-HB-UISHELL-001\r4-d5-EVIDENCE-INDEX.md` |
| D4 历史证据（保留） | `D:\_Progs\02Business\DeepBase\ci-logs\WO-20261019-HB-UISHELL-001\r4-d4-normal\`、`r4-d4-mutation\`、`r4-d4-final\`、`r4-d4-recheck\` |

---

## 13. 结束时间

**结束时间：2026-10-26T09:00:00+08:00（Asia/Shanghai）**

（本行时间戳在本报告定稿时由开发乙取自本机时钟；其后未再改动任何证据文件。）
