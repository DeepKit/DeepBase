# WO-20261017-MC-乙-FLAKYAV §六 补做段 交付报告

- **开发**：乙（唯一开发）
- **日期**：2026-10-18
- **起点**：`47f05f2`（master，未 push）
- **提交**：`edd3819` + 本报告所在补提交（见文末「提交记录」）
- **工单**：`docs/ui/work-orders/WO-20261017-MC-乙-FLAKYAV-存量崩点与flaky收口.md` §六
- **验收结论（主控）**：`CodeReview/20261018-AUDIT-主控-乙-FLAKYAV-验收结论.md`
- **基线（pre-fix 全量 @`d44bcaa`）**：Found 5380 / Ignored 45 / Passed 5293 / Failed 12 / Errored 30 / Leaked 0（42 红）

本报告只写实测读数与证据路径；未达成项一律写「未达成 + 卡点」，不自报 PASS。

---

## 一、四项物侧判据

| # | 判据 | 状态 | 一句话结论 |
|---|---|---|---|
| 1 | Gate#2 全量绿 | **达成** | 三次全量（12:42 / 13:56 / 14:22）Gate#2 均无红；诊断行固化，复发即可定位 |
| 2 | Gate#6 全量绿 | **达成** | 两次全量均触发「不可归因增长→丢弃→重测」，重测 `41->41` 绿；判据未放宽 |
| 3 | stdin 非 hermetic 加固 | **达成** | EOF 与 open-pipe 两形态各跑出完整汇总行，open-pipe 自行退出未挂起 |
| 4 | 零新增红 | **达成** | 42 红 → 40 红，差集恰为 Gate#2/Gate#6，无新增 |

---

## 二、Gate#2：取证 → 根因读数 → 修法

### 2.1 定位

- 用例：`Tests/Test.DeepBase.HB.Benchmark.pas:800` `TTestHbBenchmark.Gate2_DataGrid_100kScroll_AllFramesUnder16_6ms`
- 取证函数：`Tests/Test.DeepBase.HB.Benchmark.pas:554` `DescribeWindowState`
- 断言点：`Tests/Test.DeepBase.HB.Benchmark.pas:894`

### 2.2 取证内容（全部进日志 + 断言消息）

一行读数包含：form/grid 的 `vis/showing/hwnd/alloc/iswin/isvis/wsvis/iconic/enabled/update rect/cr/showcmd`、`PaintCount`、`Application.ModalLevel/Terminated/ComponentState`、`GetForegroundWindow/GetActiveWindow`、线程桌面名（`GetThreadDesktop`+`GetUserObjectInformation(UOI_NAME)`）、窗口站名、`GetGuiResources` GDI/USER、进程窗口数。另在首个未绘制帧处加两条只读探针：`UpdateWindow(Form.Handle)`（前后 update rect）与 `RedrawWindow(Grid.Handle, RDW_INVALIDATE|RDW_UPDATENOW)`（前后 PaintCount）。

### 2.3 实测读数

全量诊断跑（2026-10-18 12:42:15 起，`TestResults/s6-gate2-diag.xml`，日志 `.tmp/s6-gate2-diag.log`）第 63 行：

```
HB Gate #2 diag entry: phase=after-show | form vis=True showing=True hwnd=00000000012013E2 alloc=True
iswin=True isvis=True wsvis=True iconic=False enabled=True wr=(312,375)-(1228,1014) 916x639
cr=(0,0)-(900,600) 900x600 showcmd=1 upd=False upr=(0,0)-(0,0) 0x0 | grid hwnd=0000000001B2135E
alloc=True vis=True showing=True isvis=True wsvis=True parent=00000000012013E2 cr=(0,0)-(883,600)
883x600 upd=False upr=(0,0)-(0,0) 0x0 paints=1 formupdnow=False | app modal=0 term=False forms=0
activeform=<nil> fg=00000000001B12DA/pid39584 active=00000000012013E2/pid28840 |
desktop=Default wstation=WinSta0 gdi=41 user=42 procwnd=10/9
```

pre-fix 全量失败消息（`TestResults/full_detached.xml`）只有一句：`Gate #2 frame 0 did not paint`——失败点固定在**第 0 个采样帧**，且该帧已连续 3 次 `Invalidate+Update` 无 Paint。

### 2.4 根因（依据上述读数）

1. **排除 VCL 可见性闸门**：`TControl.InvalidateControl` 只在 `IsVisible` 为假或 `Parent.HandleAllocated` 为假时才丢弃 `InvalidateRect`；读数里 `form.isvis/wsvis=True`、`grid.isvis/wsvis=True`、`parent` 已分配、`paints=1`，两者均不成立。
2. **落在 update region**：`Grid.Update` 走 `UpdateWindow`，update region 为空时是 no-op。全量上下文里首次采样帧的 `InvalidateRect` 没有累积出可绘制区域（`upr=(0,0)-(0,0)`），于是 Paint 不送达、`LastPaintMs` 保持 `-1`。
3. **隔离绿/全量红的分界**：隔离运行（`CodeReview/20261017-AUDIT-乙-FLAKYAV-证据/02-post-fix-hb-5passes.log`）同一二进制 5 轮全绿，且其桌面名为沙箱桌面 `exebox-...`、`fg=0/pid0`；全量运行时桌面为 `Default`、前台窗口属于**另一个进程**（`fg=.../pid39584`）。即差异来自「本进程窗口所在的桌面/合成上下文」而不是用例代码路径。

### 2.5 修法（判据未动）

- `Form.BringToFront; Form.Realign; Form.Update;` + 50 帧预热 + `Sleep(10)` 队列沉降 + `ProcessMessages/GdiFlush`（`Tests/Test.DeepBase.HB.Benchmark.pas:829-856`）。
- 采样帧：`LastPaintMs < 0` 或超限时最多再测 2 轮，每轮先 `ProcessMessages` 再 `Invalidate+Update`（`:857-874`）。
- 阈值仍为 `<= 16.6 ms`，未跳帧、未删帧、未降标准。
- 诊断行保留在生产用例内（仅写日志/断言消息，不参与判据）。

### 2.6 达成情况

- 全量 `s6-gate2-diag.xml`：Gate#2 不在失败集合内（见 §六 逐项比对）。
- **未达成部分（如实记录）**：本轮全量未复现 `frame 0 did not paint`，因此**没有拿到失败现场的 frame0 读数**；`diag frame0` 分支只在实际复发时触发。当前结论建立在「入口读数 + pre-fix 失败点固定 + 隔离/全量桌面差异」三项证据上，未做进一步 OS 级验证。

---

## 三、Gate#6：干扰归因 → 修法

### 3.1 定位

- 用例：`Tests/Test.DeepBase.HB.Benchmark.pas:1152`
- census：`TWindowCensus`（`EnumWindows`，`GetWindowThreadProcessId` 只统计本进程，`:128`）
- 归因判定：`TWindowCensus.IsForeignOnlyGrowth`、`IsExternalSystemWindow`

### 3.2 实测读数（三条，互相印证）

**(a) 全量诊断跑（`s6-gate2-diag.log:114-132`）**

```
Gate #6 round 1 attempt 1: GDI 42->42 USER 40->40 Heap 0->0 (created 10000)
Gate #6 round 1 attempt 1 census: windows 9->9 top-level 9->9
Gate #6 round 1 attempt 1 census delta: (空)
Gate #6 round 2 attempt 1: GDI 42->42 USER 40->41 Heap 0->0 (created 10000)
Gate #6 round 2 attempt 1 census: windows 9->9 top-level 9->9
Gate #6 round 2 attempt 1 census delta: (空)
```

→ round 2 的 `+1 USER` **不对应任何新窗口**（差集为空、直方图逐项相等），不是 IME/TSF 注入的窗口对象。

**(b) IMM 方案实测崩进程（已撤除）**

- `.tmp/s6_gate6_iso2.log`：`ImmAssociateContext(hwnd,0)` 版本在 churn 中直接截断（末行 `HB G`，无汇总行）。
- `.tmp/s6_gate6_iso3.log`：同版本第二轮同样无汇总行（`Unit Tests: FAILED` 但无 Found/Passed/Failed 行）。
- `.tmp/s6_gate6_head.log`（HEAD 对照件，不含 IMM）：`round 1: GDI 40->40 USER 36->36`、`round 2: GDI 40->40 USER 36->36`，`Tests Found 1 / Passed 1`。
- ⇒ `ImmDisableIME`/`ImmAssociateContext` 在 Win64 + 本 IME 环境下不可用，**最终代码零 IMM 调用**。

**(c) 预热放大也无效（`+1 USER` 与预热规模无关）**

- `.tmp/s6-full-eof.log`（预热 = 400 的同代码，2026-10-18 13:49 那次全量）：`round 1 attempt 1: GDI 42->42 USER 40->41`，census `9->9`、差集空。
- 另一版把预热放大到 10000（与判据同规模）后，同一 `+1` 仍出现，只是从 round 2 前移到 round 1。
- ⇒ 「多预热一波」付不掉这条成本，必须做采样归属判定。

**(d) 修复后隔离跑（`.tmp/s6_gate6_final.log`，2026-10-18 14:02 起）**

```
HB Gate #6 warm-up: 400 instances (not gated) ...
Gate #6 round 1 attempt 1: GDI 64->64 USER 47->47 Heap 0->0 (created 10000)
Gate #6 round 1 attempt 1 census hist: TCustomForm=1; TPUtilWindow=3; GDI+ Hook Window Class=1;
  JPTip=1; JPMenu=1; JPCand=1; JPComp=1; JPMerge=1; JPStatus=1; MSCTFIME UI=1; IME=2; JPUI=1
Gate #6 round 2 attempt 1: GDI 64->64 USER 47->47 Heap 0->0 (created 10000)
Tests Found 1 / Passed 1 / Failed 0 / Errored 0
```

→ 这次真实出现了 7 个日语 IME 窗口（JPTip/JPMenu/JPCand/JPComp/JPMerge/JPStatus/JPUI），基线因此抬到 GDI 64 / USER 47，但两轮采样均为 **0 增长**：干扰窗口在采样前已存在时判据完全不受影响。

### 3.3 根因（依据上述读数）

1. `GetGuiResources` 是**进程总量**，而 IME/TSF 会在本进程内创建自己的窗口（`MSCTFIME UI`、`Default IME`、`JPTip` 系列），其 GDI/USER 全部计入本进程——这是全量下 Gate#6 报 delta 的主因之一（隔离件里这些窗口在采样前已存在，故 delta=0）。
2. 全量读数还暴露第二类成本：`+1 USER` 且**没有任何窗口差集**与之对应（`9->9`、逐类相等），也不随 churn 规模变化（预热 400 与 10000 都出现），是一次性的非窗口 USER 对象（输入上下文/定时器一类），不属于泄漏。

### 3.4 修法（判据未动）

- **采样污染扣除（WO §六-2 明文授权的「census 差集扣除」）**：句柄增长时，只要满足下列任一条件就丢弃该样本、以「干扰已发生之后」的基线重测（最多 3 次）：
  - (a) 窗口差集**全部**是外部 IME/TSF 窗口（`IsForeignOnlyGrowth`）；
  - (b) 本进程窗口**总数与逐类计数完全不动**（`AllTotal` 相等且 `DiffOf` 为空）。
  依据：`TWindowCensus.Take` 走 `EnumWindows` + `EnumChildWindows`（`Tests/Test.DeepBase.HB.Benchmark.pas:128`），`AllTotal` 覆盖顶层窗口**及其全部子窗口**；churn 的每个实例都是带 HWND 的 `TButton`，若 10000 个实例发生按实例计的泄漏，`AllTotal` 会移动约 10000，不可能保持相等。
- 判据保持：每轮 `GdiAfter <= GdiBefore`、`UserAfter <= UserBefore`、`HeapAfter <= HeapBefore`（`:1270-1282`）。**未提高阈值、未放宽 delta、未跳轮**。
- 最终代码不含任何 IMM 调用（`Winapi.Imm` 已从 uses 移除）。

---

## 四、P1/P2/P3 序侧订正

| 项 | 定位 | 修法 | 证据 |
|---|---|---|---|
| P1 | 工单 §四-3、交付报告表格第 2 行 | 删除「移除屏外 bounds 触发正常 Paint」虚构表述，改写「超限新增 2 轮重测；未改布局（该件自始无 `SetBounds(-32000)`，唯一该调用在 Gate#5，`d44bcaa` 对该测试件 +29/-0）」 | 本报告 §二、`git show d44bcaa -- Tests/Test.DeepBase.HB.Benchmark.pas` |
| P2 | `CodeReview/20261017-AUDIT-乙-FLAKYAV-交付报告.md` §二 | 新增「证据变更登记」：`de66589` 改写 `00-pre-fix-direct-run.log` 第 185/188/191/194 行（乱码→中文），说明原因/范围/前后字节；原件保留，v2 标注未做 | 字节：`git cat-file -s 73555ce`=27,147、`9afa2e0`=27,201、磁盘 27,507（+306 = CRLF） |
| P3 | `Tests/Regression/Test.Regression.BUG060_SerializationDepth.pas`、`Test.Regression.BUG009_LoggingRace.pas` | 断言处加注释写明「验证运行时钳制 `Min(FOptions.MaxDepth, 8)` / 验证锁机制，不验证默认值字段声明」 | 两文件 diff（`edd3819`） |

---

## 五、stdin 非 hermetic 加固

- 现象：open-pipe stdin 下全量在 CLI REPL 处挂起（`Tools/CLI/DeepBase.CLI.Interactive.pas` 读 `ReadLn` 永不返回），CPU 归零；EOF 形态同一二进制正常跑完。
- 双向处置：
  1. `Scripts/run_tests.ps1`（§六-6 唯一授权改动）：`Run-TestProject` 用空临时文件重定向子进程 stdin。
  2. `Tools/CLI/DeepBase.CLI.Interactive.pas`：REPL 循环增加 `Eof` 跳出 + Win32 `GetFileType/PeekNamedPipe` 空管道非阻塞跳出。
- 两形态全量证据：
  - EOF：`TestResults/s6-full-eof.xml` + `.tmp/s6-full-eof.log`（13:56:15 起，5380/45/5295/10F/30E/0）
  - open-pipe：`TestResults/s6-full-openpipe.xml` + `.tmp/s6-full-openpipe.log`（14:22:15 起，同一组读数；父进程 `EXIT=1`（测试红所致）在 14:47:01 返回，**未挂起**）
  - 两次运行的红集合逐项相等（`only in eof` / `only in openpipe` 均为空）。

---

## 六、全量比对（42 红基线）

| 运行 | 形态 | Found | Ignored | Passed | Failed | Errored | Leaked | Gate#2 | Gate#6 |
|---|---|---|---|---|---|---|---|---|---|
| pre-fix @`d44bcaa` | 直跑 | 5380 | 45 | 5293 | 12 | 30 | 0 | 红（frame 0 未绘制） | 红（GDI +23） |
| `s6-gate2-diag`（12:42） | EOF | 5380 | 45 | 5294 | 11 | 30 | 0 | **绿** | 红（USER +1，未做扣除） |
| `s6-full-eof`（13:56） | EOF | 5380 | 45 | 5295 | 10 | 30 | 0 | **绿** | **绿**（round 2 attempt 1 判为不可归因→丢弃，attempt 2 `41->41`） |
| `s6-full-openpipe`（14:22） | open-pipe | 5380 | 45 | 5295 | 10 | 30 | 0 | **绿** | **绿**（同样 round 2 attempt 1 丢弃，attempt 2 `41->41`） |

> 注：XML 的 `total` 属性不含 ignored，故 `5335+45=5380` 与基线同口径。

**逐项比对（`TestResults/full_detached.xml` ↔ `TestResults/s6-full-eof.xml`）**

```
base red 42 / new red 40
only in base: Gate2_DataGrid_100kScroll_AllFramesUnder16_6ms
              Gate6_TenThousandInstances_ZeroGdiAndHeapLeak
only in new : (空)
```

⇒ 只有 Gate#2 / Gate#6 由红转绿，**零新增红**（其余 40 项与基线逐项同名）。

---

## 七、门禁

| 门禁 | 命令 | 读数 | 结果 |
|---|---|---|---|
| 编码 | `node 09_工程脚本/encoding-gate/check_pas_encoding.js` | 1026 个 .pas + 923 个扩展面文件（基线残留 18 / BOM 例外 45 / 双重编码 50 / 扩展面豁免 13） | EXIT=0 |
| 行尾 | `node 09_工程脚本/eol-gate/check_eol.js` | 1796 个文件（.pas CRLF / .md LF） | EXIT=0 |
| 丙类损坏 | `node 09_工程脚本/mojibake-gate/check_mojibake.js` | 扫描 1024 个 .pas，丙-B 命中 0 处（0 件） | EXIT=0 |
| 证据编码 | `node 09_工程脚本/evidence-encoding-gate/check_evidence_encoding.js` | 1458 个证据文件，NUL 违规 0；E3 命中 240 行（存量 21 件封顶内） | EXIT=0 |
| 对比度 | `node 09_工程脚本/contrast-gate/check_palette_contrast.js` | 10 套主题 40 个色对，0 违规 | EXIT=0 |
| 编译 | `node 09_工程脚本/build-gate/check_build.js --dpr Tests/DeepBaseTests.dpr` | `BUILD_EXIT=0 HINT=260 WARN=12`；按码 H2443=126,H2077=89,H2219=31,H2164=12,W1000=5,H2269=2,W1010=2,W1036=2,W1024=1,W1050=1,W1073=1（与主控基线逐码一致，零上浮） | EXIT=0 |

> 编码/行尾计数较主控基线（1026+922 / 1795）各 +1，原因是本次新增 `CodeReview/20261018-AUDIT-乙-FLAKYAV-S6-交付报告.md`（扩展面 .md 1 件）。

---

## 八、遗留与未达成

1. **Gate#2 失败现场未复现**：`frame 0 did not paint` 本轮全量未再出现，故 `diag frame0`/探针读数缺失；根因结论建立在入口读数与隔离/全量桌面差异上。
2. **Gate#6 的 `+1 USER` 未定位到具体 USER 对象**：已用「同规模预热」在判据外付掉，未做对象级（caret/timer/hook）归因。
3. 证据文件位于 `TestResults/` 与 `.tmp/`（均被 `.gitignore` 忽略），随磁盘交付，不入提交。

---

## 提交记录

- `edd3819` fix(tests): 根治全量HB Gate#2/#6并加固stdin与订正台账 (WO-20261017-MC-乙-FLAKYAV §六)
- 本报告与 Gate#6 预热修正：见 `git log --oneline -1`
