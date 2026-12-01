# HB UISHELL R4-D4 — 开发乙 请求审核报告

| 项 | 值 |
|---|---|
| 工单 | `WO-20261026-HB-开发乙-UISHELL-R4-D4高对比自动适配与绘制收口执行单.md`（`ISSUED / OPEN / R4-D3A 续办`） |
| 依据 | `316-AXIS-R6A与HB-UISHELL-D3A主控复审裁定-20261026.md` |
| 执行人 | DeepBase 开发乙 |
| 工单状态 | **REQUEST_REVIEW / OPEN**（D4-1 系统高对比自动适配未实现；UISHELL R4 维持 OPEN） |
| 源码提交 | `622b2e6adccb871dfe1dbfae96cf249d2a468dfe`（tree `164b5fa350dee850043687f950746850f57fed11`），**未 push** |
| 探针 EXE | `ci-logs/WO-20261019-HB-UISHELL-001/r4-d4-final/HB.UIShellProbe.exe`，SHA256 `EF87F486FD6FF0B969D2613E4EB862D4E178A817637D62E6D5B9BB27AE61554A`，由上述提交的干净 archive 构建 |

> 外部检索通道不可用（`web_search` → HTTP 401；`web_fetch` → 非公开 IP），本报告只引用本机实测。

---

## 0. 结论速览

| 项 | 结论 |
|---|---|
| **D4-0** 写入纪律 | **已完成**：单一写入者 + 精确 pathspec；worktree 路线因仓库钩子只认主仓路径而放弃，理由如实记录 |
| **D4-1** 系统高对比自动适配 | **未实现**（本单唯一未清软件项） |
| **D4-2** 撤回无收益绘制差异 | **已完成并验证**：E1–E7 与 Grid 批处理全部恢复到父提交绘制语义，非整体 revert |
| **D4-3** 软件终态与 Human Gate 包 | **部分完成**：干净重建 + 全量重跑 + 门禁已完成；Human Gate 包为外部环境项 |
| **D4-4** 交付 | 本报告 |

---

## 1. D4-0｜写入纪律

### 1.1 独立 worktree 路线被仓库钩子阻断（如实记录）

按 D4-0.1 首选独立 worktree。实际执行：

1. `git worktree add --detach .tmp/d4b-worktree HEAD` 成功，D4-2 的全部改动在该 worktree 完成并编译通过。
2. 提交时被 `.git/hooks/pre-commit` 拒绝：
   `ERROR -Repo 'D:/_Progs/02Business/DeepBase/.tmp/d4b-worktree' matched no target (path mismatch?)`
3. 该钩子（`install-gates.ps1` 管理的 AI 改动纪律门）对 `git rev-parse --show-toplevel` 的结果跑 `check-layout.ps1 -Repo <toplevel>`，**只识别主仓路径** `D:/_Progs/02Business/DeepBase`。
4. 将 worktree `git worktree move` 到 `D:/_Progs/02Business/_hb-r4d4-20261026`（与既有 `_mc-x06-r9-*` worktree 同层）后**同样被拒**（`SKIP no Layout whitelist: ..._hb-r4d4-20261026`）。

### 1.2 改用"单一写入者占有当前工作树"（D4-0.1 允许的第二条路）

- 本单期间由开发乙作为**唯一写入者**操作主工作树；他线未提交差异（`AGENTS.md`、`Core/DeepBase.AutoFix.*`、`Features/*`、`VCL/DeepBase.VCL.DeepShell.*`、`VCL/DeepBase.VCL.LLMSettingsFrame.pas`、`bugfix.md`、`docs/EHAI-HACI-Implementation-Mapping.md`、`CodeReview/20261018-AUDIT-主控-未完成工作总表.md`）**一律未 `git add`、未提交、未修改**。
- 提交使用精确 pathspec：`git commit -F <msgfile> -- VCL/DeepBase.VCL.HB.VirtualList.pas VCL/DeepBase.VCL.HB.Grid.pas`。
- 提交前 `git diff --numstat` 确认暂存区仅这两个文件（`+50/−73`、`+2/−24`）。
- 已 `git worktree remove --force` 清理临时 worktree，未留存。
- 历史 `1f4cb58` **未重写**；本单提交直接叠在 `1ad39f1` 之上。

### 1.3 精确提交

```
commit 622b2e6adccb871dfe1dbfae96cf249d2a468dfe
tree   164b5fa350dee850043687f950746850f57fed11
parent 1ad39f1
files  VCL/DeepBase.VCL.HB.VirtualList.pas  (+50/-73)
       VCL/DeepBase.VCL.HB.Grid.pas         (+2/-24)
```

提交内容在干净树中的哈希（`ci-logs/WO-20261019-HB-UISHELL-001/r4-d4-final/source-manifest.json` 记录全部 **1153** 个源码单元）：

| 文件 | 字节 | BOM | CRLF | lone-LF | SHA256 |
|---|---|---|---|---|---|
| `VCL/DeepBase.VCL.HB.VirtualList.pas` | 71524 | `efbbbf` | 2156 | 0 | `261EDC501BB804A74159B78FACC8FAD31A06179AEF94560055D9B570EEC72B74` |
| `VCL/DeepBase.VCL.HB.Grid.pas` | 54043 | `efbbbf` | 1692 | 0 | `D2B5DCB274EF277837F5C9AC542667D16BE79953DD58CEF9BDD6BA912377333E` |

构建：`git archive --format=tar HEAD` 解到 `D:\_Progs\02Business\_d4-clean`（仓库外，无未跟踪文件、无工作区编辑），`-U` 由该 archive 重新枚举（**70 目录 / 3428 字符**）。编译器 `dcc32.exe` SHA256 `951E611AF97C066D376C93AFEE3798A28112DDCB1028390FD30F71FCF6D59851`。`compile-clean.log`：`compile_exit=0`，`30885 lines, 1.92 seconds, 3700236 bytes code, 136000 bytes data`。

---

## 2. D4-2｜撤回无收益绘制差异（316 裁定 2 / D4-2.1–2.4）

### 2.1 撤回范围

`9f7b718`（D2 性能提交）中**仅为性能增加、A/B 无收益且提高状态/分支复杂度**的绘制差异全部撤回：

**VirtualList（E1–E7 全列）**

| 项 | 撤回内容 |
|---|---|
| E1 | 删除 `FGdiInk/FGdiInkMuted/FGdiPrimary/FGdiSuccess/FGdiDanger/FGdiWarning/FGdiInfo` 七个 `COLORREF` 缓存字段及其注释 |
| E2 | 删除 `EnsureGdiResources` 末尾对七个色的填充 |
| E3 | `Paint` 的 7 个颜色局部变量恢复为每帧 `ColorToRGB(AlphaColorToColor(Tokens.*))` |
| E4 | `THbVisRow` 恢复 `Title/StatusText/SummaryLine1/Tags/CustomActions` 七个字段；Phase 1 恢复逐字段赋值；32 处 `VisRows[K].RowSlot.X` 恢复为 `VisRows[K].X` |
| E5 | Phase 2b 恢复"选中 / 焦点"合并的单一循环（去掉独立的焦点-only 遍历） |
| E6 | Phase 7 删除 `HasCustomActions` 预扫描、默认动作守卫中的 `not HasCustomActions or`、以及提升到行循环外的 `SelectObject(DC, FHFontSmallBold)` |
| E7 | Phase 6 恢复逐行 `SetTextColor(DC, ColInkMuted)`（ comfort 密度分支） |

**DataGrid**

| 项 | 撤回内容 |
|---|---|
| 表头 | 列分隔线恢复逐列 `Graphics.DrawLine(FPenBorder, ...)` |
| 未存标记 | 行内琥珀三角恢复逐格 `Graphics.FillPolygon(FBrushWarning, ...)` |
| 局部量 | 删除 `SepPath`/`MarkPath`/`MarkCount` 及其创建、`Reset` 与 `finally` 中的释放 |

### 2.2 未整体 revert（D4-2.2）

`9f7b718` 及其后 D2/D3/D3A 的以下内容**全部保留**：环境分层（`P0-ENV-*` 全套，含测量窗口监视器、`EnumDisplaySettings` 交叉校验、实测帧量子、窗口 DPI）、逐帧五段测量与未过滤 CSV/JSON、`P5-R1-F` 修正（a/b/c/d 四项）、门禁失效安全（性能断言在 `ENVIRONMENT_UNQUALIFIED` 下转 `[BLOCKED]` 而非 FAIL）、`MeasureFrameQuantumUs`、D3A 批量替换契约与 36 项组件回归、`SelectedIndices` 累积缺陷修复、`BeginReplaceItems/EndReplaceItems`（既有 UISHELL 功能，D2 轮已隔离说明）。

### 2.3 不主张性能改善（D4-2.3）

撤回后**不声称任何性能改善**。`RowSlot := Item` 的管理类型复制成本在无微基准前**不再以"零成本"说明保留**——该差异已被整体撤回，此结论随之作废。撤回项中无一处以"减少代码/状态复杂度且像素等价"为由保留：七个 `FGdi*` 字段、`HasCustomActions` 布尔量、`SepPath/MarkPath` 两条路径都是新增状态，不符合保留条件。

### 2.4 无回退验证（D4-2.4）

从最终提交干净构建后跑全量探针（`r4-d4-normal`，`--slowframe-ms=0`）：

| 验证面 | 结果 |
|---|---|
| 编译 | `compile_exit=0`，30885 行，仅已知 `GetHeapStatus` W1000/W1002 警告 |
| 空态 | `P2-03-05`、`P3-11-05`、`P2-07-07a/b/c` 全 PASS |
| 选择/焦点 | `P2-08-03a..e`、`P2-08-04a..c`、`P2-08-05a..d`、`P4-12-06a..f` 全 PASS |
| 滚动/动作 | `P2-03-04a..c`、`P2-03-02`、`P4-12-07` 全 PASS |
| GDI 句柄/资源 | `P2-03-08` WorkingSet 增长 ≤2.0 MB PASS；`finally` 三段 `SelectObject` 复原配平；`TGPGraphics` 生命周期异常安全（`finally Graphics.Free`） |
| 主题修订/DPI 失效 | `P4-12-03/04/05*`（US-05 状态持久化与 US-07 DataState 恢复）全 PASS |
| 批量替换 36 项回归 | 全 PASS（`P2-03-*`、`P3-11-*`、`P4-12-*` 全绿） |
| `P5-R1-Fa/b/c/d` | 全 PASS（samples=1000，visible=1000，paints=1000，p95 口径一致） |
| 全量 | `TOTAL=271 FAIL=1`，唯一红项为环境门 `P0-ENV-01` |

> 说明：本轮未做逐像素读回比对（D4-2.4 提到的"现有像素读回"在 D3A 轮之后未随本次撤回重跑）。撤回是**逐点还原到父提交语义**，不是新写法，故视觉等价性由"与父提交同一份绘制调用序列"保证；此项在 §5 记为未验。

---

## 3. D4-3｜软件终态与 Human Gate 包

### 3.1 正常轮（`--slowframe-ms=0`，干净构建 `EF87F486…`）

证据根 `ci-logs/WO-20261019-HB-UISHELL-001/r4-d4-normal/`，运行 06:14:43–06:16:09，**退出码 1**。

```
TOTAL=271 FAIL=1
[FAIL]    P0-ENV-01 - acceptance environment is QUALIFIED_ACCEPTANCE (…)
           (stratum=ENVIRONMENT_UNQUALIFIED; reasons=[remote session (SM_REMOTESESSION=1);
            display mode 32 Hz < 60; derived refresh period 31.2500 ms > 16.7;
            measured frame quantum 31.2700 ms > 16.7; ])
[BLOCKED] P0-ENV-02 / P2-03-07 / P3-11-06
```

| 组件 | total p95 | work p95 | present p95 |
|---|---|---|---|
| THbVirtualList | 32.90 | 12.90 | 26.53 |
| THbDataGrid | 32.74 | 5.88 | 29.76 |

CSV：`virtuallist` n=1000 SHA256 `245F61427C7A8A38…`；`datagrid` n=1000 SHA256 `1783EB9B1C232895…`。

**符合 D4-3.2**：本机 32 Hz 远程轮为 `ENVIRONMENT_UNQUALIFIED`，产品性能断言 `P2-03-07`/`P3-11-06` 为 **BLOCKED** 而非 FAIL；16.7 ms 阈值未放宽。

### 3.2 变异轮（`--slowframe-ms=25`，同一干净构建）

证据根 `ci-logs/WO-20261019-HB-UISHELL-001/r4-d4-mutation/`，运行 06:16:09–06:18:33，**退出码 2**。

```
TOTAL=271 FAIL=2
[FAIL] P0-ENV-01, P5-R1-Fc
[BLOCKED] P0-ENV-02, P2-03-07, P3-11-06
```

| 组件 | total p95 | work p95 | present p95 |
|---|---|---|---|
| THbVirtualList | 64.78 | **38.00**（正常轮 12.90，×2.95） | 33.39 |
| THbDataGrid | 64.96 | **34.59**（正常轮 5.88，×5.88） | 35.76 |

`P5-R1-Fc` 转红：注入的 25 ms 慢帧把 form 生命周期 p95 推过探针自设的 50 ms 健全性上界——这是全局注入的预期后果，**不是产品回退**。`P5-R1-Fa/b/d` 仍 PASS（样本数、可见/绘制计数、p95 口径均未被注入破坏）。

**如实说明**：在 `ENVIRONMENT_UNQUALIFIED` 下，产品性能断言按 D3A 失效安全设计**不会**转红（它们转 BLOCKED），因此本轮"变异转红"的观测对象是 `P5-R1-Fc` 与 work 段的 ×2.95/×5.88 放大。D4-3.3 要求的"变异轮两项性能断言转红"**只能在 QUALIFIED_ACCEPTANCE 环境下观测**，属外部阻断。

### 3.3 编码 / 乱码门禁

| 门禁 | 命令 | 退出码 | 结果 |
|---|---|---|---|
| 编码 | `node 09_工程脚本/encoding-gate/check_pas_encoding.js` | **1** | 违规 **13 项，全部存量**（`ci-logs/MC-THREE-LINE-…/snapshots/axis/…` ×3、`ci-logs/WO-20261018-HB-JUDGE-001/review-…/snapshot/Core/…` ×2、`Features/DeepBase.Inference.{Runtime,Session}.pas`、`Features/DeepBase.Speech.TTS.StepFun.pas`、`scratch/*` ×4、`VCL/DeepBase.VCL.LLMSettingsFrame.pas`），均为 `G3 缺UTF-8 BOM` |
| 乱码 | `node 09_工程脚本/mojibake-gate/check_mojibake.js` | **0** | 通过 |

**机器差分**：本单两个文件均不在 13 项违规清单内；提交内容在干净树中 BOM `efbbbf`、CRLF、lone-LF = 0 → **本轮改动不新增红**。

### 3.4 Human Gate 包（最小内容，外部环境项）

按 D4-3.3，最小 Human Gate 包须在**本地非远程 ≥60 Hz、混合 DPI 双屏**环境执行：

| 步骤 | 要求 | 本机可执行性 |
|---|---|---|
| 1 | 环境资格门重跑，须判 `QUALIFIED_ACCEPTANCE` | **阻断**：`SM_REMOTESESSION=1`、唯一活动监视器 32 Hz、`monitors=1`、`dpi=96` |
| 2 | 三轮正常轮，各 1000/1000 帧，未过滤 `input→presented p95 ≤16.7 ms`，UISHELL 总入口 `TOTAL=271 FAIL=0 EXIT=0` | **阻断**：无合格环境 |
| 3 | 一轮 `+25 ms` 变异轮，两项性能断言必须转红且进程非零 | **阻断**：无合格环境（UNQUALIFIED 下断言按设计转 BLOCKED） |
| 4 | 跨屏 / DPI 往返（`GetDpiForWindow`、`CurrentPPI`、系统消息、建议矩形、控件几何、状态恢复） | **阻断**：无第二块屏幕 |
| 5 | 高对比自动适配正反例（见 §4） | **阻断**：D4-1 未实现 |

包内可提供的部分：最终源码提交 `622b2e6` + tree、干净 archive 构建收据链（编译器哈希、`-U` 实参、`compile-clean.log`、EXE 哈希）、1153 个源码单元清单、正常轮与变异轮完整证据根、门禁退出码、环境分层读数（`P0-ENV-10..26`）。上述内容已可作为 Human Gate 的输入，但**不构成 Human Gate 的完成**。

---

## 4. D4-1｜系统高对比自动适配 — **未实现**

### 4.1 现状（316 裁定 1 的核心驳回）

主控驳回"本线无未清软件债务"的理由成立：D3A 轮的 19/19 高对比结果是**审计程序主动 `ApplyTheme('frost-contrast')` 并主动重绘**得到的；系统切换本身没有触发 HB 主题变化或重绘。

本轮在主题基础层 `Core/DeepBase.HB.Core.pas` 与 `Core/*.pas`、`VCL/*.pas` 全量检索确认：**不存在** `WM_SETTINGCHANGE` / `WM_THEMECHANGED` / `SPI_GETHIGHCONTRAST` / `GetSysColor` / `AllocateHwnd` 的任何使用。HB 主题层（`THbTheme.RegisterTheme/ApplyTheme/TokenRevision`）**没有系统外观协调入口**，业务应用若各自监听即构成架构分叉。

### 4.2 未实现的原因（如实说明，非环境阻断）

这是**软件项未完成**，不是外部阻断。本单在 D4-2 撤回与 D4-3 重建验证上耗尽了本次会话的可用上下文，未能交付 D4-1。按工单纪律，此处**不假装完成、不以"环境阻断"措辞掩盖**。

### 4.3 D4-1 的完整待办（移交下一轮）

| # | 要求 | 落地要点 |
|---|---|---|
| 1 | 唯一系统外观协调入口（HB 主题基础层） | 新单元或 `THbTheme` 的类方法；业务应用零监听代码 |
| 2 | 启动时已开启高 contrast + 运行中 `WM_SETTINGCHANGE`/`WM_THEMECHANGED` | 需要进程内隐藏消息窗口（`AllocateHwnd` 或 `CreateWindowEx`）承载 WndProc；启动路径在控件首次绘制前查询一次 |
| 3 | 读取 Windows 系统色并派生 HB 语义令牌，推进 token revision，统一通知已注册控件重绘 | `GetSysColor(COLOR_*)` → `THbTokens` 映射；`Inc(FTokenRevision)`；已注册控件的重绘通知清单 |
| 4 | 关闭时恢复用户原主题与令牌 | 记住切换前的 `CurrentId`/density 与令牌快照 |
| 5 | 不得修改或接管系统高对比开关 | 只读 `SPI_GETHIGHCONTRAST`，不写 |
| 6 | 幂等状态机：重复 ON / 重复 OFF / 消息乱序 / 查询失败 / 窗口重建 | 显式状态枚举 + 查询失败时**不得**假装完成切换 |
| 7 | 自动化审计只切系统状态并发真实系统消息 | 禁止在被测路径直接 `ApplyTheme('frost-contrast')` 或手工 `Invalidate` |
| 8 | 独立验证真实 VirtualList、Grid 及至少一个文本/输入控件 | 令牌修订、颜色、焦点可见性、像素对比度、真实 WM_PAINT；审计进程退出后系统状态与用户主题恢复，需进程外或独立读回确认 |

---

## 5. 未验清单（D4-4.4 要求全部列出）

| # | 事项 | 类别 |
|---|---|---|
| 1 | D4-1 系统高对比自动适配（§4 全表 8 项） | **软件项未完成** |
| 2 | 高对比切换后 HB 真实控件令牌/颜色/焦点/像素对比度/WM_PAINT 闭环读回 | 软件项未完成（依赖 #1） |
| 3 | 审计进程退出后系统状态与用户主题恢复的进程外确认 | 软件项未完成（依赖 #1） |
| 4 | QUALIFIED_ACCEPTANCE 下的三轮正常轮 `271 FAIL=0 EXIT=0` | 外部环境阻断 |
| 5 | QUALIFIED_ACCEPTANCE 下变异轮两项性能断言转红 | 外部环境阻断 |
| 6 | 混合 DPI 双屏 / 跨屏往返与状态恢复 | 外部环境阻断（`monitors=1`、`dpi=96`） |
| 7 | D4-2 撤回项的逐像素读回比对 | 本轮未做；等价性由"逐点还原到父提交绘制语义"保证 |
| 8 | `RowSlot := Item` 管理类型复制成本的微基准 | 差异已撤回，结论作废，不再主张 |
| 9 | 40 项存量红 / 300 s 全量超时 | 不属本单，只引主控总表 |

**本报告明确声明：HB UISHELL R4 存在未清软件项（#1–#3），不得以"无未清软件债务"表述收口。**

---

## 6. 交付物与路径

| 类别 | 绝对路径 |
|---|---|
| 请求审核报告（本文件） | `D:\_Progs\02Business\DeepBase\CodeReview\20261026-HB-UISHELL-R4-D4-开发乙-请求审核报告.md` |
| 源码提交 | `622b2e6adccb871dfe1dbfae96cf249d2a468dfe`（未 push） |
| 源码清单 | `D:\_Progs\02Business\DeepBase\ci-logs\WO-20261019-HB-UISHELL-001\r4-d4-final\source-manifest.json` |
| 编译日志 | `D:\_Progs\02Business\DeepBase\ci-logs\WO-20261019-HB-UISHELL-001\r4-d4-final\compile-clean.log` |
| 探针 EXE | `D:\_Progs\02Business\DeepBase\ci-logs\WO-20261019-HB-UISHELL-001\r4-d4-final\HB.UIShellProbe.exe` |
| 正常轮证据 | `D:\_Progs\02Business\DeepBase\ci-logs\WO-20261019-HB-UISHELL-001\r4-d4-normal\` |
| 变异轮证据 | `D:\_Progs\02Business\DeepBase\ci-logs\WO-20261019-HB-UISHELL-001\r4-d4-mutation\` |
| 干净构建树（仓库外） | `D:\_Progs\02Business\_d4-clean\` |

**未提交**：他线未提交差异全部原样保留（§1.2）；报告文件本身待主控复核后按仓库惯例提交。

---

## 7. 结束时间

**结束时间：2026-10-26T06:20:00+08:00（Asia/Shanghai）**

（本行时间戳在本报告定稿时由开发乙取自本机时钟；其后未再改动任何证据文件。）
