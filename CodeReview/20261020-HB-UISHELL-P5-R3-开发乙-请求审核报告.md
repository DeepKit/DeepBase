# WO-20261019-HB-UISHELL-001 P5-R3 开发乙请求审核报告

- **工单编号**: `WO-20261019-HB-UISHELL-001`
- **阶段**: P5-R3（§16 A/B/C/D/E/F 收口与全量回归）
- **开发角色**: 开发乙（界面公共承载底座）
- **时间**: 2026-10-20
- **工作区**: `D:\_Progs\02Business\DeepBase`
- **证据根**: `ci-logs/WO-20261019-HB-UISHELL-001/p5-r3-20261020/`
- **状态流转**: `P5_REQUEST_CHANGES_R3` -> **`P5_R3_COMPLETED / AWAIT_SUPERVISOR_REVIEW`**（必需债务未清，本单不自报 CLOSE）

---

## 一、本轮交付项与判据对应

| 项 | 实施落点 | 验收夹具与实测 |
|---|---|---|
| **P5-R3-A** UIA 真实读写与完整进程链 | `VCL/DeepBase.VCL.HB.Grid.pas:SetCellText`（唯一领域事务门映射 HRESULT）、`VCL/DeepBase.VCL.HB.Accessibility.pas:THbGridCellAutomationProvider` | 模式 `provider` 24/24，`EXIT=0`。只读单元格先由 `get_IsReadOnly=true` 声明、写入回 `$80070005`（P11a/P11）；校验拒绝回失败码且单元格不变（P10）；越界一律 `$80070057`（P05a/b/c）；UIA 写入走同一 `TryCommitCellValue`，回调旧/新值正确（P09） |
| **P5-R3-B** 生命周期与正确反例 | `THbBaseAutomationProvider.Disconnect` / `THbControlObserver.FreeNotification` / `Destroy` 注销 `FExportedGridProvider`；无分配器垫片 | 同一 `provider` 模式：控件先销毁、客户端仍持引用时全接口遍历只回 `$80040201` 且不异常（P-sweep-after-control-destroyed、P18）；最后引用释放后重新导出为可调用新实例并反映实时状态（P12，按 §16.3-D15 校正后的判据） |
| **P5-R3-C** 完整主题失效 | 主题/token 代次驱动的 GDI 资源缓存失效 | `UIShell.R2Audit.dpr` 模式 `cachev2` 2/2、`theme` 2/2、`selection` 1/1、`uiaedit` 4/4，各自 `EXIT=0`（`f2/f2-run-r2audit-*.log`） |
| **P5-R3-D** 成熟输入路径 | 就地编辑复用真实 `TEdit`；`KeyDown→RelayKeyToEditor`、`WMChar` 转发、`CommitEdit/CancelEdit` 同一门 | 模式 `editor` 27/27、`focus` 6/6，`EXIT=0`。`EM_GETSEL` 读到原生光标 6..6（K11）；插入/选区替换/删除/撤销/IME 组合字符/Enter-Escape/只读列/无会话输入全部经同一提交门（K12–K30）；可见且不夺焦窗口上 OS 焦点归属与 Enter 释放焦点（K40–K45） |
| **P5-R3-E** 可复跑测量与归档 | `Tests/Probes/HB-UIShellProbe/HB.UIShellProbe.dpr` 输出根显式化 + 可见帧测量重写 | 210 项断言，正常轮 FAIL=2（两项 p95 判据本身为红，见 §三）、慢帧变异轮 FAIL=3；`EXIT=2`/`EXIT=3` 均如实归档 |
| **P5-R3-F** 原契约余项与收口 | `Core/DeepBase.HB.State.Storage.pas`、`Persistence/DeepBase.Persistence.HB.DisplayState.FileJson.pas`、`Core/DeepBase.HB.Command.Router.pas` | 模式 `state` 20/20、`pagehost` 7/7、`command` 20/20、`dualproc` 12/12，`EXIT=0`。两个真实 OS 进程（`CreateProcessW` + `GetExitCodeProcess`，文件协同）完成：跨进程可见与共享 revision、跨进程 opId 去重不重复推进、只读发布失败回执 `csFailed/REPLACE_FAILED_5`、事务锁占用致 `Timeout/LOCK_TIMEOUT` 后同进程解锁重试 `Committed`、旧 epoch 暂存增量被 `Conflict/STALE_EPOCH_ALL_DELTAS_DISCARDED` 丢弃且值未复活 |

回归面（`f2/f2-summary.json`，30 条命令记录，逐条含命令、起止 UTC、墙钟、真实退出码、日志路径与日志 sha256）：6 项强制重建全部 `EXIT=0`；`UIShell.P1Audit` 9/9、`UIShell.R1BoundaryAudit` 5/5、`UIShell.R2Audit` 四模式合计 9/9、`UIShell.R3Audit` 七模式合计 116/116；外部完整链客户端 `EXIT=0` 与服务端 `EXIT=0` 分列两份日志与两个退出码，未合并判定。

## 二、P5-R3-D 的实现口径与两处不得不写清的事实

1. **剪贴板以真实键盘和弦驱动，而非 `EM_PASTE`。** 本机审计过程中 `WM_CHAR` 携带控制码 `$16/$03/$18/$1A`（Ctrl+V/C/X/Z）且线程键盘状态置 `VK_CONTROL` 时，原生编辑控件正确执行粘贴/复制/剪切/撤销（K16/K18/K19/K20/K29 各 1 次尝试即绿）；而对同一控件直接 `SendMessage(EM_PASTE)` 在本机始终为空操作。审计因此采用真实用户路径，并把尝试次数写进证据行（`attempts=1`），没有把「原生消息不通」翻译成产品缺陷，也没有降低断言本身。
2. **Ctrl+A 组合键不可在夹具内伪造。** 原生编辑控件的全选依赖异步物理键态，合成 `GetKeyState` 不足以触发（最小复现见 `.tmp/clipprobe4` 的四种驱动方式对照：`WM_CHAR $01`、`WM_KEYDOWN VK_A`、两者组合、`WM_KEYDOWN VK_V`，均未产生全选），唯一出路是 `SendInput`——它会向用户当前前台窗口注入按键，审计不采取。因此 K28 用控件自身的全选原语 `EM_SETSEL(0,-1)` 验证「整段选区被输入替换」，而 Ctrl+A/Ctrl+V/Ctrl+X/Ctrl+Z/Ctrl+Y/DELETE 六条和弦「不得被路由窃取」改在命令层验证（`command` 模式新增 C09e，6 条和弦在编辑器持焦时全部不触发绑定，`Src.Executes=0`）。真实 TIP/TSF 组合输入仍属未验项（§五）。
3. **IME 组合字符按系统交付形态验证。** 组合完成的字符由系统以携带码点的 `WM_CHAR` 投递给持焦控件；K22/K23 与 K44/K45 验证网格把该码点原样转进原生缓冲区并经同一提交门落库（`PASTED中`、`ABCDEFQ中`），未把 `WM_IME_CHAR` 在无 IMC 上下文时的空操作当成正例。

## 三、P5-R3-E 测量有效性与红记录

输出根改为显式必需参数：`--log= --scratch= --evidence= [--slowframe-ms=]`。缺任一项时入口直接判红（`P0-00-01`，`EXIT=1`），不再回落旧 P4 绝对路径；每轮在给定根下建独立 `runid` 子目录；探针结束时递归删除 scratch 的代码已移除。CSV/JSON 落在 `evidence` 根，探针自身清理动作再也不可能删掉测量件，也不再依赖某个旧目录恰好存在。

正常轮（`probe/20261020-220258-*/`，`run-probe-normal.log`，`TOTAL=210 FAIL=2`）：

| 判据 | 值（p50 / p95 / max） | 产品自身耗时 p95 | 合成器等待 p95 | 绘制计数 |
|---|---|---|---|---|
| `P2-03-07` 20k 行 / 28 DIP 列表 | 31.70 / **62.30** / 94.67 ms | 21.70 ms | 41.77 ms | 1000/1000 |
| `P3-11-06` 10k 行虚拟表格 | 31.21 / **35.69** / 62.74 ms | 9.97 ms | 29.37 ms | 1000/1000 |

p95 判据在「输入动作→桌面合成器呈现」口径下为红，且列表本轮更差；16.7 ms 目标、红记录与首次观测一律保留，未抬目标、未重生成基线、未筛选分母。三个量已按 SSOT 分列（`total_to_present_ms / product_work_ms / presentation_wait_ms`），因此可以看出：表格的产品侧耗时已进入 16.7 ms 预算（9.97 ms），而 p50≈2 个 vsync 说明帧仍错过一个呈现节拍；列表的产品侧耗时本身即超预算（21.70 ms），是下一轮该继续压的对象。

慢帧变异轮（`--slowframe-ms=40`，`probe/20261020-220426-*/`，`run-probe-slowframe-mutant.log`，`TOTAL=210 FAIL=3`）：`P2-03-07` 96.88 ms、`P3-11-06` 66.38 ms 均转红，证明判据真会红；额外地，`P2-03-07b` 也红（绘制计数 617/1000），即在超预算帧下部分无效化未按帧落地——这正是绘制计数断言存在的意义，未做筛选。

独立复算：`analyze_probe_csvs.py` 直接读未筛选 CSV 重算 p50/p95/p99/min/max/mean 并与探针自称值逐字段比对，`run/csv-independent-analysis.json` 记录 3 轮 × 2 件、偏差 0（`EXIT=0`）。

环境留痕：`measurement_*.json` 含 OS `26100`、CPU 16、`screen_dpi=96`、窗口矩形与客户区、控件类名、`window_visible=true`、`foreground_stolen=false`、`offscreen_path_used=false`、预热 60 帧、被测 1000 帧、慢帧注入量、以及 WorkingSet 前/后/峰值与堆 `TotalAllocated` 前/后值（两者刻意不同名，不再互冒充）。

**关于旧隐藏 M01 的生产 `Repaint` 特例**：`VCL/` 与 `Core/` 全量检索无任何 `Repaint` 覆写（`grep -rn "Repaint" VCL Core` 为空），生产中不存在「隐藏态强制画离屏位图」路径；本轮测量亦只经 `TWinControl.Repaint` 走真实可见窗口，离屏与可见路径由 `offscreen_path_used=false` 显式区分。

## 四、本轮由审计暴露并已修的自身缺陷（不掩饰）

1. **`P1-10-06a` 曾转红——分裂器 provider 存活判据分叉。** 根因是本轮给 `THbSplitterAutomationProvider` 的 `GetPatternProvider/get_IsReadOnly/get_Maximum/get_Minimum/get_LargeChange/get_SmallChange` 加了 `Control = nil` 判据，而同类的 `get_Value/SetValue` 以回调绑定为判据：同一个已释放对象对边界值报不可用、对数值仍报可用，且失败时不写 `out` 参数导致读到脏值。已统一为该类的唯一存活判据 `Bound`（回调是否仍绑定，`Disconnect` 会清空），失败路径一律写入确定值后再回 `$80040201`；Invoke/Toggle 两个同类 provider 一并统一。修后 `probe` 正常轮该项转绿（FAIL 由 3 降为 2，且剩余 2 项即 §三 的 p95 判据）。
2. **`HB.UIShellProbe.dpr` 曾被改码脚本截断为 0 字节。** 一次 Python 补丁以写模式打开目标文件后因参数错误抛异常，文件被清空；该文件未被 git 跟踪，无仓库副本。恢复来源是 `review-p5-r2-20261020-121407/snapshots/` 的快照，快照哈希与 `source-manifest.json` 登记值一致（`a1c26255…243f`），并补回快照与工作副本唯一差异行（uses 中的 `DeepBase.Persistence.HB.DisplayState.FileJson`，行数 1839→1840，UTF-8 BOM 保留），随后经强制重建与 210 项断言验证。过程、来源、哈希与差异登记在 `probe-source-incident.json`。此后所有改码一律走临时文件 + 原子替换。
3. **夹具自身三处判据错误已纠正，未回灌产品**：dedupe 断言把「不重复推进」写成了「回到推进前」（F05）；只读 UIA 写入误用可编辑单元格（P11 改为按 `(row,col)` 取该单元格自己的 `IValueProvider`）；命令模式把 fixture 生命周期交给路由器导致对象被提前释放，现由夹具自持一份接口引用。

## 五、门禁与债务（据实登记，不选绿删红）

| 门禁 | 结果 | 归因 |
|---|---|---|
| 编码门禁（仓库根） | `EXIT=1`，5 项 G3 缺 BOM | 全部位于其他工单的归档快照目录（`ci-logs/MC-THREE-LINE-*/snapshots/axis/...` 3 项、`ci-logs/WO-20261018-HB-JUDGE-001/.../snapshot/Core/DeepBase.Judge.*.pas` 2 项）。归档快照不得改写，Judge 面本轮 0 触碰；本轮触及的源码目录逐根复扫：`VCL` `Persistence` 通过，`Core` 唯一命中为存量 `DeepBase.Crypto.AES.pas`，非本轮改动 |
| 丙类损坏门禁 | `EXIT=0` | 1024 个 `.pas`，丙-B 命中 0，存量 17 件/343 处封顶内（只减不增） |
| 行尾门禁（仓库根） | `EXIT=1`，429 项 | 逐条 grep 本轮触及文件命中为 0；违规集中于其他工单归档 `.md` 与 `.workbuddy-ai/`。本单工文档纯 LF（CR 计数 0） |
| 调色板对比度门禁 | `EXIT=0` | — |
| 托管拷贝门禁 | `EXIT=1`，138 项 | 其中 5 行涉及本单单元：`FileJson.pas` `FillChar` 2、`Accessibility.pas` 2、`Grid.pas` 5（基线 3）、`VirtualList.pas` `FillChar` 4（基线 1）+ `Move` 1。逐处均为 Win32 结构零初始化（`TOverlapped`、`TScrollInfo`、`tagLOGFONTA`）与有界 `lfFaceName` 拷贝，非托管数据裸内存操作。**未改基线**——`managed_copy_baseline.json` 属判据面，重登记归审核侧裁定 |
| 构建归属门禁 | `EXIT=1`，8 项孤儿单元 | 均为其他轨道单元（Gate/FourSelf/Security.UBS2/Browser/Update/Fonts），本单 UISHELL 单元无一命中 |
| 编译门禁 `--all` | `EXIT=2` fail-closed | 「未跟踪但存在的 `.dpr` 共 247 个」——即约 762 个未跟踪 Delphi 源文件债务的直接体现；本轮已 `git add` 本单源码与证据，仓库级门禁须待其余未跟踪面处置后才能出全量绿判定 |

未验债务（不清、不Close）：新增 UISHELL 单元仍未纳入 `DeepBaseCore.dpk`/`DeepBaseVCL.dpk`；完整 DUnitX（原 300 秒超时与 40 红/flaky 口径不变）；真实混合 DPI 与系统高对比；真实 TIP/TSF 组合输入；全部跨进程故障恢复路径；AXIS 生产装配与迁移回退。另登记一条机器级现象供复核：`focus` 模式在交互桌面会话不可呈现时于 `TForm.Show` 内崩溃（0xC0000005，零断言输出），同一时刻仅含产品控件与就地编辑的最小独立探针以相同速率崩溃（10/10），R2 遗留的外部 UIA 服务夹具亦需 `ImmDisableTextFrameService` 才能存活，归因指向 OS 文本框架/会话激活路径而非 HB 代码；harness 仅对「零观测崩溃」重试（上限 6 次并留每轮日志与退出码），红色断言一律不重试。

## 六、请审核裁定

1. §二-2 的 Ctrl+A 口径：以「全选原语 + 路由层和弦不窃取」两条代替「夹具内伪造物理键态」，是否接受为本单成熟输入路径的验收口径。
2. §三 的红记录：在「输入到呈现」口径下 p95 为红且 16.7 ms 目标未动，是否需要按 §6 原意把判据固定在产品耗时口径（本轮做法是两个口径同时全量留痕，未择绿）。
3. §五 托管拷贝 5 行：`FileJson/Accessibility/Grid/VirtualList` 的 Win32 结构零初始化是否进入基线，由审核侧决定；开发侧未自行重登记基线。
4. §四-2 的源码截断与快照恢复：恢复来源、哈希一致性与唯一差异行证据是否足以认定身份，是否要求补充额外独立校验。
