# HB UISHELL R4-D — 开发乙 请求审核报告

| 项 | 值 |
|---|---|
| 工单 | `WO-20261024-HB-开发乙-UISHELL-R4-D性能与终态闭环执行单.md`（`ISSUED / OPEN / 原 R4 续办`） |
| 唯一契约 | `docs/ui/work-orders/WO-20261019-HB-UISHELL-001-界面公共承载底座下放与AXIS消费工单.md` §17.3（item L614）、§17.4 item 2（L620）、§17.6（L634） |
| 前置执行契约 | `WO-20261022-HB-乙-UISHELL-R4续办执行单.md`（24 行，"不另立 R5"） |
| 执行人 | DeepBase 开发乙 |
| 工单状态 | **REQUEST_REVIEW / OPEN**（D 未绿、H 未达 `FAIL=0`、F 环境门未完成，按 §4 禁止 CLOSE） |
| 代码提交 | 未提交（无 commit、无 push；本轮改动留在工作区，见 §7） |

> 本报告只陈述本机实测。外部检索通道不可用（`web_search` → HTTP 401 Authentication Fails；`web_fetch learn.microsoft.com/.../dwmflush` → "URL hostname resolves to a non-public IP address"），故不引用任何外部文档结论。

---

## 0. 结论速览

| 项 | 结论 | 关键证据 |
|---|---|---|
| **D** 性能 | **OPEN / 未达标**，根因已定位在显示通路，非产品工作量 | 正常轮 VL `p95=32.9314 ms`、GRID `p95=33.6620 ms`；产品工作 `p95` 仅 `12.7843 / 6.6188 ms`；1000 帧中 ≤16.7 ms 者 VL 1 帧、GRID 0 帧 |
| **H** 232 项终态 | **OPEN / 未达标**：`TOTAL=232 FAIL=2 EXIT=2`，两条红即 D 的两条性能断言 | `r4d-e7-baseline`、`r4d-e7-mutation` |
| **F** 环境门 | **BLOCKED（如实维持）**：单屏 96 DPI，`monitors=1` | `environment/display-capability.log` |
| 变异轮可证伪性 | **成立**：同一断言在 +25 ms 轮转红，非零退出 | VL work `p95` 12.78→38.04，GRID 6.62→30.70 |

**未做任何规避动作**：未降低/改写 `p95 ≤ 16.7 ms` 阈值，未过滤慢帧，未丢弃预热后样本，未减少负载，未仅移动探针计时边界，未做静默重基线。

---

## 1. D — 性能（工单 §1）

### 1.1 本轮落地的结构性改动

改动全部落在 `VCL/DeepBase.VCL.HB.VirtualList.pas` 的 `THbVirtualList.Paint` 及其资源生命周期内，属公共组件层结构性收敛，不是针对被测数字的调参：

| # | 改动 | 消除的开销 |
|---|---|---|
| E1 | 新增 7 个 `COLORREF` 缓存字段（`FGdiInk/InkMuted/Primary/Success/Danger/Warning/Info`），与 GDI 句柄同代失效 | 每帧 7 次 `AlphaColorToColor`+`ColorToRGB` 重复换算 |
| E2 | `EnsureGdiResources` 在令牌/PPI 变更时一次性算定上述 7 色 | 同上（迁出热路径） |
| E3 | `Paint` 的 7 个颜色局部变量改读缓存 | 同上 |
| E4 | `THbVisRow` 以 `RowSlot: THbVirtualListItem` 整条驻留，Phase 1 由逐字段复制（7 次字符串/动态数组赋值）改为一次记录赋值 | 每帧每行 7 次字段拷贝及其引用计数 |
| E5 | Phase 2b 拆为"选中行"与"仅焦点行"两个独立循环 | 逐行切换 `FHBrSoft`/`FHBrRowAlt` 与 `FHPnFocus`/`FHPnPrimary` |
| E6 | Phase 7 增加 `HasCustomActions` 预扫描，默认动作守卫与 `SelectObject(DC, FHFontSmallBold)` 提升到行循环外 | 每轮默认动作 × 每行的 `Length(...)=0` 判断与逐行 `SelectObject` |
| E7 | Phase 6 摘要色 `SetTextColor(DC, ColInkMuted)` 提升到 `SelectObject(DC, FHFontSmall)` 之后一次调用；tag 子分支仍自设 `ColInfo` 并在退出时还原 | 每行一次冗余 `SetTextColor` |

不变量保持：`inherited;`、`DC := Canvas.Handle;`、`EnsureGdiResources;`、整面 `Rectangle(DC, 0, TopOffset, Width, Height);`、空态分支在背景/边框/页眉之后 `Exit;`、`if VisCount = 0 then Exit;`、Phase 1 仍填固定 `VisRows: array[0..63]`、`finally SelectObject(DC, OldFont/OldBr/OldPn); end;` 三段复原保持配平。

`THbDataGrid`（`VCL/DeepBase.VCL.HB.Grid.pas`）本轮**未改动**（mtime 仍为 2026-10-23 18:44），其数字作为同环境对照。

### 1.2 测量方法与口径

- 探针：`Tests/Probes/HB-UIShellProbe/HB.UIShellProbe.dpr`，2629 行，独立 `.dpr`，逐帧发射 `[PASS]/[FAIL]/[OBSERVE]/[BLOCKED] <ID> | <detail>` 与 `TOTAL/FAIL/EXIT`。
- 分段：输入派发 → 数据/选择更新 → 布局 → 绘制请求 → 呈现等待，共 5 段；`THbFrameStage` 4 成员，第 5 个上报量为 `Present`；不变量 `WorkMs = DispatchMs + ModelMs + LayoutMs + PaintReqMs + GSlowFrameMs`。
- 窗口：真实可见、`topmost`、**未抢前台**（`foreground_stolen=False`）；呈现边界为逐帧 `DwmFlush`（`dwm_flush_ok=True`）。
- 样本：1000 帧 / 组件，预热 60 帧，**未过滤**（CSV 与 JSON 的 `*_unfiltered` 均为 1000 条）。
- p95 口径：升序索引 `Floor(0.95*N)`。
- `MeasureFrameQuantumUs` / `FrameQuantumUs` / `P95WithinQuantum` **仅作诊断**，不参与 `Meas.P95Ms <= 16.7` 判定。

### 1.3 正常轮（`--slowframe-ms=0`）

证据根：`evidence/r4-20261024/r4d-e7-baseline/`
RunId：`20261025-172422-{8C0AF8F6-D983-442F-A493-B6219AD96CE1}`
退出码：**2**，`TOTAL=232 FAIL=2`，`RESULT: FAIL`

| 组件 | total p50 | **total p95** | total p99 | total max | **work p95** | present p95 | dispatch p95 | model p95 | layout p95 | **paint p95** |
|---|---|---|---|---|---|---|---|---|---|---|
| THbVirtualList（20k 行 / 28 DIP） | 31.2225 | **32.9314** | 58.0637 | 93.7165 | **12.7843** | 26.6021 | 0.9649 | 0.0006 | 0.2731 | **11.9398** |
| THbDataGrid（10k 行） | 31.2579 | **33.6620** | 63.0568 | 66.8787 | **6.6188** | 30.3592 | 1.2354 | 0.0006 | 0.1726 | **5.4144** |

与上一有效基线 `evidence/r4-20261024/baseline-quantum/`（同一 32 Hz 显示环境、`--slowframe-ms=0`）逐项对照：

| 组件 | 指标 | baseline-quantum | r4d-e7-baseline | 变化 |
|---|---|---|---|---|
| VL | total p95 | 32.7152 | 32.9314 | +0.22（同环境抖动） |
| VL | **work p95** | 13.1321 | **12.7843** | **−0.35（−2.6%）** |
| VL | present p95 | 26.3601 | 26.6021 | +0.24 |
| VL | paint p95 | 11.9137 | 11.9398 | +0.03 |
| GRID | total p95 | 32.4768 | 33.6620 | +1.19（未改动组件，同环境抖动） |
| GRID | **work p95** | 5.5897 | **6.6188** | +1.03（同上） |
| GRID | paint p95 | 4.6313 | 5.4144 | +0.78（同上） |

**判读**：E1–E7 使 VL 产品工作 p95 实质下降 0.35 ms（−2.6%），方向正确但幅度有限；total p95 由呈现等待（26.60 / 30.36 ms）主导，工作量的边际削减被 31.25 ms 的呈现量子吸收。GRID 数字上浮属未改动组件的同环境抖动（+1.03 ms work p95 同时出现在未触碰的组件上，不构成回归证据，但也**不能**据此宣称改善）。

### 1.4 变异轮（`--slowframe-ms=25`）

证据根：`evidence/r4-20261024/r4d-e7-mutation/`
RunId：`20261025-172544-{1B399728-E85A-4492-874F-393BD2C5C3D0}`
退出码：**2**，`TOTAL=232 FAIL=2`

| 组件 | total p95 | **work p95** | present p95 | 同轮工作 ≤16.7 ms 帧数 |
|---|---|---|---|---|
| VL | 64.3469 | **38.0421**（正常轮 12.7843，×2.98） | 32.8752 | 0 / 1000 |
| GRID | 63.2091 | **30.7048**（正常轮 6.6188，×4.64） | 33.5523 | 0 / 1000 |

同一断言（`input->presented p95 <= 16.7ms`）在变异轮以非零退出码转红 → **门禁仍然可证伪**，不存在"恒绿"或阈值被放宽的可能。

### 1.5 为什么 16.7 ms 在当前显示条件下结构上不可达

这是本单最重要的事实，全部来自本机现存证据：

1. **显示拓扑**（`evidence/r4-20261024/environment/env.txt`）：
   `GameViewer Virtual Display Adapter`（空）、`NVIDIA GeForce GTX 1650`（1920x1080@60）、`Microsoft Remote Display Adapter`（3840x2560@32）。有效合成速率为 **32 Hz**。
2. **会话内实测刷新周期**（`evidence/r4-20261024/environment/display-capability.log`）：
   `screen=2560x1707 monitors=1 dpi=96`、`monitor_handle_nonzero=True`、`dwm_cRefresh=2 qpcRefreshPeriod=312500 effective_hz=0.0064 cFrame=1`。
   `qpcRefreshPeriod=312500`（100 ns 单位）= **31.25 ms**。`effective_hz=0.0064` 无物理意义，本报告据此只说一句：**此 RDP 会话中 DWM 合成计时未提供可用刷新率**。
3. **本轮探针自算帧量子**（`frame_quantum_us`，诊断量）：VL 31302 / GRID 31203（正常轮）、31202 / 31211（变异轮）≈ **31.2 ms**，与 `qpcRefreshPeriod` 一致。
4. **逐帧分布直接证明量化**（`r4d-e7-baseline` CSV，8 ms 分箱，未过滤 1000 帧）：
   - VL：`[24,32)` 箱 **799** 帧、`[32,40)` 189 帧、`[56,64)` 8 帧、`[8,16)` 1 帧
   - GRID：`[24,32)` 箱 **785** 帧、`[32,40)` 189 帧、`[56,64)` 17 帧、`[64,72)` 5 帧
   - 即约 **80% 的帧被 1/2-vsync 量化进同一个 32 ms 桶**。
5. **工作量已远低于门限**（同 CSV）：VL `product_work` ≤16.7 ms 者 **987/1000** 帧，GRID **1000/1000** 帧；而 `total_to_present` ≤16.7 ms 者 VL **1/1000**、GRID **0/1000**。

**结论**：产品工作 p95（12.78 / 6.62 ms）已在门限之内，瓶颈 100% 落在呈现等待；呈现等待的下界由 31.25 ms 的显示量子决定。因此 `p95 ≤ 16.7 ms` 在当前显示条件下**结构上不可达**，与代码优劣无关。已归档的 60 Hz 夹具（`NVIDIA GTX 1650 1920x1080@60`）与当前 32 Hz 实测是**两个不同上下文**，不得互相引用为达标依据。

按工单的合规路径，本轮做了两件事：(a) 继续结构性压缩真实工作→呈现链路（§1.1）；(b) 如实报告残余壁垒（本节）。

### 1.6 D 的其余要求

| 工单要求 | 状态 | 说明 |
|---|---|---|
| ≥5 个可区分分段 | **已满足** | 5 段，见 §1.2 与 CSV/JSON |
| 保留未过滤 1000 帧原始数据 | **已满足** | 4 个 CSV 各 1000 行，`*_unfiltered` 各 1000 条 |
| 定位共用根因并在公共组件结构性修复 | **部分满足** | 根因定位为显示通路（非代码）；代码侧结构性收敛已落地 E1–E7 |
| 正常轮两组件皆绿 | **未满足** | 见 §1.3 |
| 变异轮同一断言红 + 非零退出 | **已满足** | 见 §1.4 |
| 不重建 E 的 14 包身份链、不重复 UIA/40 项证明 | **已遵守** | 本轮未触碰 |
| 性能触及组件回归测试 | **部分满足** | 探针 232 项全量重跑即回归面；VL 相关 P2-03-* 与 P4-12-04 全 PASS，见 §2 |
| 原始 CSV / 标准流 / 退出码 / 环境 / 二进制哈希完整 | **已满足** | 见 §5、§6 |
| 6569 行首载 / 首帧过滤 | **已满足** | `P2-03-06` 22.13 ms、`P2-03-06b` 67.17 ms、`P2-03-06c` 32.01 ms（≤300 ms） |
| 200 键新实例 / 跨进程冷恢复 | **已满足** | `P1-05-16` 0 ms、`P1-05-16c` 4 ms（≤50 ms） |
| 预热堆基线/峰值/末值 + 独立 WorkingSet | **已满足** | `P2-03-08`：WS 21.91→22.25、peak 23.89 MB（≤2.0 MB 增长）；堆 4.49→peak 4.55→end 4.55 MB（探针已标注"逐帧采样，非同一量纲"） |
| `P5-R1-F`（1000 次创建但从不显示、零绘制的窗体；均值被误标为 p95） | **not_verified** | 本轮未重跑；需在后续轮次补齐 |

---

## 2. H — 232 项真实入口终态（工单 §2）

正常轮与变异轮均以 `HB.UIShellProbe.exe` 跑满 232 项：

| 轮次 | 证据根 | TOTAL | FAIL | EXIT |
|---|---|---|---|---|
| 正常轮（`--slowframe-ms=0`） | `r4d-e7-baseline` | 232 | **2** | **2** |
| 变异轮（`--slowframe-ms=25`） | `r4d-e7-mutation` | 232 | **2** | **2** |

两条红**全部且仅是** D 的两条性能断言：

- `P2-03-07` — 20k 行 / 28 DIP 可见路径 1000 帧滚动 `input->presented p95 <= 16.7ms`（VL 32.93 ms）
- `P3-11-06` — 10k 行虚拟网格可见路径 1000 帧滚动 `input->presented p95 <= 16.7ms`（GRID 33.66 ms）

其余 230 项全 PASS，其中与性能改动直接相关的回归项：

- `P2-03-05` 空列表呈现结构化 DataState Title — PASS
- `P2-03-07a` 被测路径为真实可见窗口且未抢前台 — PASS（`visible=True, foregroundStolen=False`）
- `P2-03-07b` 每帧确实绘制并跨过呈现边界 — PASS（`paints=1003, frames=1000, dwmFlush=True`）
- `P2-03-08` WorkingSet 增长 ≤2.0 MB — PASS
- `P3-11-06a` / `P3-11-06b` — PASS（`paints=1000, frames=1000, dwmFlush=True`）
- `P4-12-04` VirtualList US-05 状态持久化（恢复 `density=ldCompact, scroll=15`）— PASS
- `P4-12-12…15` Gallery 集成与干净拆除 — PASS

**未达 `TOTAL=232 FAIL=0 EXIT=0`**，因此 H 记 OPEN。40 项存量红与 300 s 全量超时按 §2 只引主控总表，**不构成本轮开发乙的修复项，也绝不冒充全库绿**。

---

## 3. F — 环境门（工单 §3）

| 子项 | 状态 |
|---|---|
| 当前单屏 96 DPI 保持 BLOCKED | **维持 BLOCKED（如实）** |
| 合成 `WM_DPICHANGED` | **未做**（工单禁止） |
| 常数缩放 | **未做**（工单禁止） |
| 虚拟日志签押 | **未做**（工单禁止） |
| 高对比度切换后 HB 真实控件令牌重取/重绘读回 | **not_verified**：`evidence/r4-20261024/dpi-theme/` 在 2026-10-25T17:30 核查时**为空**，本轮未重跑 |
| 真实混合 DPI 双屏/等效正式桌面下的 `GetDpiForWindow`/`CurrentPPI`/系统消息/建议矩形/控件几何/跨屏往返/状态恢复 | **BLOCKED**：`monitors=1`、`dpi=96`，无第二块屏幕，无等效正式桌面 |

F 的环境门未完成，但按 §3 要求**未以停止 D/H 为代价**——D 与 H 的实测照常完成并如实上报。

---

## 4. 编码与字符集门禁

| 门禁 | 命令 | 退出码 | 结果 |
|---|---|---|---|
| 编码门禁（`G1…G6`） | `node 09_工程脚本/encoding-gate/check_pas_encoding.js` | **1** | 违规 **13 项，全部为存量**：`ci-logs/MC-THREE-LINE-20261019-194215/snapshots/axis/...` ×3、`ci-logs/WO-20261018-HB-JUDGE-001/review-20261019-102519/snapshot/Core/...` ×2、`Features/DeepBase.Inference.Runtime.pas`、`Features/DeepBase.Inference.Session.pas`、`Features/DeepBase.Speech.TTS.StepFun.pas`、`scratch/diag_paint.pas`、`scratch/test_batch.pas`、`scratch/test_breakdown.pas`、`scratch/test_charset.pas`、`VCL/DeepBase.VCL.LLMSettingsFrame.pas`，均为 `G3 缺UTF-8 BOM`。**本轮改动的 `VCL/DeepBase.VCL.HB.VirtualList.pas` 与 `Tests/Probes/HB-UIShellProbe/HB.UIShellProbe.dpr` 均不在违规清单内** |
| 乱码门禁 | `node 09_工程脚本/mojibake-gate/check_mojibake.js` | **0** | 通过（stdout 空、stderr 空） |

**重要更正**：上一轮的乱码门禁退出码为 2（`spawnSync git ENOENT`，fail-closed）。本机 `D:\Programs\MinGit\cmd\git.exe` 确实存在，将其加入 `PATH` 后重跑，门禁 **exit=0 转绿**。因此"环境导致的 fail-closed"这一条在本轮不再成立，此处如实更正。

仓库内另有存量噪声（`Tests/.../Acceptance/DeepBaseAcceptanceTest.dpr` 的 `G2` 等）与 57 个无 BOM 的 `.dpr`，均非本轮引入，只记录不改。

---

## 5. BOM 剥离事故（如实记录，共 4 次）

含中文的 Delphi 源码必须带 UTF-8 BOM。本轮该纪律被破坏 **4 次**，全部在写回 `VCL/DeepBase.VCL.HB.VirtualList.pas` 与 `evidence/r4-20261024/datastate-attrib/ds_attrib.dpr` 时发生：

1. `edit` 工具改写 `.pas` 后 BOM 被剥离（`head=123,32,61` = `{ =`）；
2. PowerShell `[System.IO.File]::WriteAllBytes` 路径改写后 BOM 被剥离；
3. `New-Object byte[] ($txt.Length+3)` 按**字符数**而非**字节数**分配目标数组，`[Array]::Copy` 抛 "Destination array was not long enough"，随后文件被写成 BOM + NUL 填充（55649 字节中 55110 个 NUL，CR=0/LF=0）；
4. `edit` 工具再次改写后 BOM 被剥离。

**后果与处置**：
- 事故 3 直接导致 `dcc32` 报 `F2069 Line too long (more than 1023 characters)`（`compile-7.log`），即"编译失败"实为文件损坏，不是源码错误；
- 曾从 `git stash@{0}` 完整恢复前序工作（含 E1–E7 与 `BeginReplaceItems/EndReplaceItems`，diff 308 行），确认无产品代码丢失；
- 最终改为 **Python 字节级读写**（`open(p,'wb').write(b'\xef\xbb\xbf'+s.encode('utf-8'))`）完成改写，每次写后立即校验 `head=239,187,191` 与 `CR/LF` 计数；
- 结论：`VirtualList.pas` 末态 56914 字节、BOM 在、CRLF 1785 对；`ds_attrib.dpr` 末态 3557 字节、BOM 在。

**BOM 缺失会产出"看似合理实为虚假"的 FAIL 行**——这是本轮 `P2-07-07a`/`P2-07-07b`/`P2-03-05` 三条空态红在补回 BOM 后全部转 PASS 的原因。该三条属探针接线/BOM 伪象，契约正确性已由 §6 的 A–E 段独立证明。

---

## 6. DataState 归因探针（`ds_attrib`）：解决一项悬案

上一轮遗留未决问题：`emptystate_matches=1 expected=2`（更早一次构建给出 2/2）。

**定位**：`ds_attrib.dpr` D 段第二次比较只 `Emit` 而未 `Inc(Matches)`——**探针计数缺陷，非产品缺陷**。修正后补 BOM、重编译（`compile_exit=0`）、重跑（`run_exit=0`）：

```
A.Title.len=7            A.Title.cp=8FD8 6CA1 6709 6C89 7761 5BA2 6237   (还没有沉睡客户)
A.ActionCaption.len=7    A.ActionCaption.cp=53BB 9080 8BF7 670B 53CB 626B 63CF (去邀请朋友扫描)
B.Title.cp=672A 52A0 8F7D 6570 636E      B.ActionCaption.cp=7ACB 5373 52A0 8F7D   (未加载数据 / 立即加载)
C.unloaded.Title.cp=672A 52A0 8F7D 6570 636E   C.unloaded.ActionCommandId=cmd.data.load
C.emptyrecords.Title.cp=6682 65E0 8BB0 5F55   C.emptyrecords.Kind=1
D.assign_compare_title=True   D.assign_compare_actioncaption=True
D.emptystate_matches=2 expected=2
E.vl_kind=1   E.vl_title.cp=6682 65E0 8BB0 5F55   E.vl_actioncaption.cp=5237 65B0  (暂无记录 / 刷新)
```

结论：`THbEmptyState` 构造默认值、`CreateUnloaded` 赋值、工厂函数、`THbVirtualList` 构造期 DataState 全部一致且正确；空态文案来源清晰。日志：`evidence/r4-20261024/datastate-attrib/ds_attrib-2.log`。

---

## 7. 产物哈希与证据索引

### 7.1 二进制与源码

| 产物 | SHA256 |
|---|---|
| `ci-logs/WO-20261019-HB-UISHELL-001/r4-20261024/build/HB.UIShellProbe.exe`（本轮最终构建，`compile-8.log` exit=0） | `587936046DDF5E56D7566507A4F3B6F10F946875CCE5A39F1CD55BEB4E7C309F` |
| `evidence/r4-20261024/datastate-attrib/build/ds_attrib.exe` | 未单独记录（同轮 `compile_exit=0`、`run_exit=0`，源码哈希见 §7.2 说明） |
| `evidence/r4-20261024/environment/display-diagnose.exe` | `D92097BF…D639C2`（沿用上轮记录，本轮未重建） |

历史哈希（可追溯，**非**本轮最终二进制）：`2EBB94FA…2F9CF2`（compile-5）、`DE5675C2…293DCC`（BOM 修复前，产出虚假空态红）、`BE3DBAC5…8B3BB`（compile-6/7，失败）。

### 7.2 原始测量数据（未过滤 1000 帧）

| 证据根 | 文件 | 行/条数 | SHA256 |
|---|---|---|---|
| `r4d-e7-baseline` | `frame_latencies_virtuallist.csv` | 1000 | `B231FB4FBCC0DA2E7591A14D37FDAE02C95BFCAD4BAA9575AA86CED44810571A` |
| `r4d-e7-baseline` | `frame_latencies_datagrid.csv` | 1000 | `29210EF8734257792D439BC981CF45FB0834879AC89ED13C3ACB2A4EB45F79EA` |
| `r4d-e7-mutation` | `frame_latencies_virtuallist.csv` | 1000 | `BCCBF92A5AACE66FEA7F0140AE863505958F690350ABC134D08370BE1DB4E7AF` |
| `r4d-e7-mutation` | `frame_latencies_datagrid.csv` | 1000 | `85AAB77C6CAAD27A50130141134FB2CC8C5E2CFB1592FC8D718E47DDD23F15A9` |

CSV 表头（8 列，与原四列在前一致）：
`frame_index,total_to_present_ms,product_work_ms,presentation_wait_ms,input_dispatch_ms,data_selection_update_ms,layout_ms,paint_request_ms`

每个 RunId 子目录另含 `measurement_virtuallist.json` / `measurement_datagrid.json`（约 95 KB），字段含 `subject, run_id, measured_at, measurement_path, offscreen_path_used, control_class, window_visible, window_topmost, foreground_stolen, window_rect, control_client, frame_count, warmup_frames, slow_frame_ms, paints_observed, dwm_flush_ok, total_*, work_*, presentation_*`、五段 `{p50,p95,max}_ms`、四个 `*_unfiltered` 数组（各 1000）、`frame_quantum_us`、`p95_p99_within_one_frame_quantum`。

### 7.3 证据根清单（`evidence/r4-20261024/`）

| 子目录 | 内容 | 本轮状态 |
|---|---|---|
| `r4d-e7-baseline` | 正常轮（`--slowframe-ms=0`） | **本轮新建，当前有效基线** |
| `r4d-e7-mutation` | 变异轮（`--slowframe-ms=25`） | **本轮新建** |
| `baseline-quantum` | 上一有效基线（BOM 正确 + 量子仪表） | 沿用为对照 |
| `baseline-bom` | BOM 修复后、量子仪表前 | 历史 |
| `baseline` | BOM 修复前（exit=5, FAIL=5） | 历史，含虚假空态红 |
| `mutation` | BOM 修复前二进制（exit=5） | 历史，已被 `r4d-e7-mutation` 取代 |
| `datastate-attrib` | DataState 归因探针 | **本轮更新**（`ds_attrib.dpr` 补 BOM + 修计数，`ds_attrib-2.log`） |
| `environment` | 显示能力/拓扑/环境快照 | **本轮更新**（`env.txt` 探针哈希改为最终构建并留存历史哈希） |
| `dpi-theme` | 上轮高对比度/DPI 主题取证 | **已空**（2026-10-25T17:30 核查无文件），见 §3 |

> 注：`evidence/r4d-dwm-evidence/`、`evidence/r4d-slowframe-mutation/` 在 2026-10-25T17:30 核查时**已不存在于磁盘**。本报告的所有 DWM/刷新率论断均改由现存证据承担：`environment/env.txt`（拓扑）、`environment/display-capability.log`（`qpcRefreshPeriod=312500`）、以及本轮 CSV 的 `frame_quantum_us` 与 8 ms 分箱分布。未引用任何已消失文件中的数据。

归档形状（每个轮次根目录）：3 个顶层日志（`probe.log`、`probe.stdout.log`、`probe.stderr.log`）+ RunId 子目录（2 CSV + 2 JSON）+ `scratch/<RunId>/`。

### 7.4 复现命令

```powershell
$dcc    = 'D:\Program Files (x86)\Embarcadero\Studio\37.0\bin\dcc32.exe'
$joined = [System.IO.File]::ReadAllText('D:\_Progs\02Business\DeepBase\.tmp\ulist.txt',
             [System.Text.UTF8Encoding]::new($false)).TrimEnd("`r","`n")   # 72 dirs / 3454 chars
$out    = 'D:\_Progs\02Business\DeepBase\ci-logs\WO-20261019-HB-UISHELL-001\r4-20261024\build'
& $dcc "-U$joined" -B -O"$out\dcu" "-E$out" 'Tests\Probes\HB-UIShellProbe\HB.UIShellProbe.dpr'

# 正常轮
Start-Process "$out\HB.UIShellProbe.exe" -ArgumentList @(
  "--log=<ev>\probe.log","--scratch=<ev>\scratch","--evidence=<ev>","--slowframe-ms=0") -NoNewWindow -Wait -PassThru
# 变异轮：--slowframe-ms=25
```

`-U` 必须是**单个**分号连接参数（`-U$joined`）； splat 数组会静默失败，命令行超长约 4 KB 会报 "An error occurred trying start process … 文件名或扩展名太长。"。枚举用 72 目录 / 3454 字符，跳过的模式：`\__history|\__recovery|\.git|\.tmp|ci-logs|scratch|dcu|DCUOutput|BuildOutput|\Output|TestResults|\bin64?$|\__astcache`。每次启动前必须打印 `$joined.Length`。

---

## 8. not_verified / 未决清单

1. **D 门限本身**：`p95 ≤ 16.7 ms` 在当前 32 Hz 显示通路上结构不可达（§1.5）。已做：结构性削减真实工作→呈现链路；已报：残余壁垒。**未做**：调阈值、滤慢帧、丢样本、减负载、移计时边界、静默重基线。
2. **`P5-R1-F`**：1000 次创建但从不显示、零绘制的窗体，均值被误标为 p95。本轮未重跑。
3. **F 高对比度令牌重取/重绘读回**：`dpi-theme/` 已空，本轮未重跑。
4. **混合 DPI / 跨屏**：无第二块屏幕，BLOCKED。
5. **GRID 侧结构性优化**：`THbDataGrid.Paint` 每帧新建 `TGPGraphics`（L1286）、整面双重填充+描边（L1292–1293）、全局 AntiAlias（L1288）、逐列 `DrawLine`、逐格 `SetRoundRectPath`——本轮**未改动**，正常轮 work p95 上浮 1.03 ms 更可能是同环境抖动，但需下一轮在 GRID 上落地同类优化后才能定论。
6. **代码提交**：本轮改动（`VCL/DeepBase.VCL.HB.VirtualList.pas`、`evidence/r4-20261024/datastate-attrib/ds_attrib.dpr`、`evidence/r4-20261024/environment/env.txt`）**未 commit、未 push**，留在工作区待主控 Code Review。`git status` 显示本仓另有他线未提交改动（`AGENTS.md`、`Core/DeepBase.AutoFix.*`、`Features/*`、`VCL/DeepBase.VCL.DeepShell.*` 等），**不属于本单，本报告不对其负责，也不应混入本单提交**。
7. **40 项存量红 / 300 s 全量超时**：按 §2 只引主控总表，不构成本轮修复项。

---

## 9. 自审（开发后检查）

- **是否引入架构分叉**：否。E1–E3 只是把既有每帧换算迁到既有 `EnsureGdiResources` 失效键之下；E4 是把既有逐字段拷贝换成既有记录的整条赋值；E5–E7 是既有循环的批处理化。未新增类型、未新增单元依赖、未改公共封装。
- **是否有无复用价值的 helper**：否。未新增任何函数/过程；`HasCustomActions` 是循环内布尔量，不是 helper。
- **是否过度兜底**：否。未加任何"以防万一"的分支。
- **是否夹带过程说明**：代码注释只写 why（为何迁出热路径、为何拆循环），未复述 what。
- **是否影响不变量**：空态 `Exit`、`VisCount=0` 的 `Exit`、`finally` 三段复原、整面背景、Phase 1 固定 64 槽全部保持。

---

## 10. 结束时间

**结束时间：2026-10-25T17:34:35+08:00（Asia/Shanghai）**

（本行时间戳在本报告定稿时由开发乙取自本机时钟；其后未再改动任何证据文件。）
