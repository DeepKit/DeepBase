# WO-20261003-MC-甲-HBGATE6 交付回执 · 句柄泄漏断言稳定性

- **单号**：`WO-20261003-MC-甲-HBGATE6`（P2）
- **执行**：开发 AI 甲（子代理）
- **隔离工作树**：`D:\_ProgData\DeepBase-1003\wt-hbgate6`，分支 `wo/hbgate6`，基线 `7e2531d`
- **主工作树未被触碰**：`D:\_Progs\02Business\DeepBase` 全程只读（仅读取 `E:\temp\dbrun\fullrun-20261003.log` 作为派单前置证据）
- **未 push**（见 §7）

---

## 〇、一句话结论

**既不是 flaky，也不是 HB 真漏，而是 Gate #6 的测量口径缺陷**：它用进程级 `GetGuiResources` 在**未预热**的进程里断言「句柄不得增长」，于是把进程一次性首用成本读成泄漏。**已按判据 5 的 ② 号处置改用例**（加不判定预热轮 + 按队列状态确定性排空 + 断言消息附窗口普查），**阈值与「不得增长」判据一字未动**，阴性对照证明两条断言仍会响。

---

## 一、判据 1 · 判定 flaky 还是真漏

### 1.1 同一基线连续 5 次（整 fixture 作用域，修复前）

| # | 起止（本地） | 耗时 | runner EXIT | round 1 | round 2 | 结果 |
|---|---|---|---|---|---|---|
| 1 | 17:15:20→17:20:14 | 293.8 s | 0 | `GDI 66->66`(0) / `USER 48->46`(−2) | `GDI 66->66`(0) / `USER 46->46`(0) | PASS |
| 2 | 17:20:14→17:24:46 | 271.4 s | 0 | `GDI 42->42`(0) / `USER 37->36`(−1) | `GDI 42->42`(0) / `USER 36->36`(0) | PASS |
| 3 | 17:24:46→17:30:18 | 311.5 s | 0 | `GDI 42->42`(0) / `USER 37->36`(−1) | `GDI 42->42`(0) / `USER 36->36`(0) | PASS |
| 4 | 17:30:18→17:35:49 | 330.8 s | 0 | `GDI 42->42`(0) / `USER 37->36`(−1) | `GDI 42->42`(0) / `USER 36->36`(0) | PASS |
| 5 | 17:35:49→17:41:50 | 360.9 s | **1** | `GDI 42->42`(0) / `USER 37->36`(−1) | **`GDI 42->65`(+23)** / **`USER 36->46`(+10)** | **FAIL** |

单条后台作业顺序跑完（`run5.ps1`），CWD 每次显式钉到隔离树根（`run5/run*-cwd.txt`）。

### 1.2 关键读数：run5 复现了主控的形态

| 来源 | 作用域 | 轮 | GDI Δ | USER Δ | 先命中的断言 |
|---|---|---|---|---|---|
| 开发甲 @`d5c93a2`（派单所载） | fixture 隔离 | 2 | 0 | **+1** | USER |
| 主控全量 @`cf5da64`（派单所载） | 全量 4892 用例 | 1 | **+22** | **+10** | GDI |
| **本单 run5 @`7e2531d`** | **fixture 隔离** | **2** | **+23** | **+10** | **GDI** |

主控原始行 `E:\temp\dbrun\fullrun-20261003.log:361` 是 `Gate #6 round 1: GDI 42->64 USER 40->50` —— **USER 同样涨了 +10**，只是断言顺序让 GDI 那条先抛，把 USER +10 掩盖在同一行 stdout 里。
⇒ **两次「异构读数」同源，不是两种泄漏。** 且本单在 fixture 隔离作用域内复现了它，**排除了「全量套件跨 fixture 污染」这一解释**。

### 1.3 决定性第二组：Gate6 单独跑（修复前，12 次）

命令：`-Run "Test.DeepBase.HB.Benchmark.TTestHbBenchmark.Gate6_TenThousandInstances_ZeroGdiAndHeapLeak"`（DUnitX 的 `--run` 匹配 `test.FullName`，见 `DUnitX.Test.pas:234` + `DUnitX.Filters.pas:299`）

**12/12 次逐字节相同**：

```
Gate #6 round 1: GDI 35->40 USER 37->36 Heap 0->0 (created 10000)
Gate #6 round 1 census delta:            <空>
```

`ΔGDI = +5` 恒定，窗口普查类构成 delta **恒为空**。
原始输出保存在提交 **`91222ab`**（`CodeReview/20261003-AUDIT-甲-HBGATE6-证据/census/c01..c12-raw.txt`）；该目录后续被修复后循环覆盖，故以提交号为准。

### 1.4 判据 1 结论

**不是随机 flaky**（12/12 逐字节相同 ⇒ 确定性）；**不是 HB 真漏**（见判据 2）。
真正成因分两层：

- **第一层（确定性，100% 复现）**：round 1 未预热，进程一次性首用成本（窗口类注册、GDI/USER 子系统初始化、CJK 字体触发的文本服务加载）落在测量窗口内。整 fixture 跑时 Gate1–Gate5 已把这笔账付掉，故 Δ=0；Gate6 单独跑时没人付，Δ 恒 +5。
- **第二层（间歇，约 20%）**：CJK 输入法/文本服务子系统的惰性拉起，`GDI +22/+23` 与 `USER +10` 同步抬升。

**工单给的「5 次全过 ⇒ 记为环境敏感」分支未被满足**（第 5 次红），故必须给出处置而非仅使能条件。

---

## 二、判据 2 · 泄漏点指名

**结论：Gate6 走的那条路径上，未发现 HB 侧的 USER/GDI 句柄构造/析构不平衡。不指名产品代码行，因为没有可指名的对象。**

### 2.1 逐对核验（行号）

| 阶段 | 行号 | 句柄变化 |
|---|---|---|
| `THbCustomControl.Create` | `VCL/DeepBase.VCL.HB.Controls.pas:457-480` | **0**（`DoubleBuffered := True` 在无句柄时只置标志位；`AddListener`(479) 进的是 `TList<TNotifyEvent>`，托管堆，不进 `GR_*OBJECTS`） |
| `THbButton.Create` | 同文件 `814-824` | **0** |
| `Parent := Form` | `Tests/Test.DeepBase.HB.Benchmark.pas`（churn 内） | **+1 USER**（建 HWND）+ 首次绘制的 **+1 GDI**（双缓冲位图） |
| `THbButton.Paint` | `905-1060` | **0**（全程只用库存对象 `GetStockObject(...)`：1009/1017/1021/1025/1029/1039/1040；`Canvas.Font` 的 HFONT 由 VCL `TCanvas` 析构 `DeleteObject`） |
| `Parent := nil; Free` | churn 内 | **−1 USER**、**−1 GDI** |
| `THbCustomControl.Destroy` → `DoDispose` | `599-603` / `590-597` | `RemoveListener`(595) 与 `AddListener`(479) 在 `Core/DeepBase.HB.Core.pas:1238-1257` 的 `FLock` 临界区内一一配对 |

**构造侧 0、`Parent:=` 侧 +2、`Free` 侧 −2 ⇒ 逐实例对称。**

### 2.2 三条独立反证

1. **量级不符**：真漏一个控件就是 ≥10000 量级。实测形态为 `+1` / `+5` / `+10` / `+22` / `+23`。
2. **GDI 在 15 个历史轮次全为 0**（见判据 4 的历史表）。若 `Paint` 或双缓冲有泄漏，不可能 15/15 轮为 0。
3. **方向不单调**：真泄漏是累积的，round 2 的 Δ 应 ≥ round 1。实测出现过 `round1=0 / round2=+23`（本单 run5）、`round1=0 / round2=+1`（乙 P1）—— 与累积泄漏矛盾。

### 2.3 运行时普查证据（含其盲区，如实标注）

自发性失败时 `census delta` **恒为空** ⇒ **不是 HB 控件的窗口泄漏**（阴性对照证明普查能抓到窗口泄漏：读到 `3 THbButton`）。

**但普查对 GDI 对象是盲的**（阴性对照次 B 注入 4 个真实泄漏的 GDI 位图，`GDI 40->44` 而 `census delta` 为空）。故 GDI 一侧的排除属**推断**而非直接枚举证明，由三条共同支撑：①12/12 次 Δ+5 恒定且预热后原样移入基线；②HB 控件的 GDI 对象随控件生命周期成对释放；③量级 5/22/23 而非 10000 级。

---

## 三、判据 3 · 测量口径核实（亲读用例全文）

亲读 `Tests/Test.DeepBase.HB.Benchmark.pas` 全 819 行 + VCL 侧 `THbButton`/`THbCustomControl` 构造析构链。

- **采样点**：`GdiBefore`/`UserBefore` 在 676–677（`GetGuiResources(GetCurrentProcess, GR_GDIOBJECTS/GR_USEROBJECTS)`），`GdiAfter`/`UserAfter` 在原 718–719，`HeapBefore/After` 用 `AllocMemSize`（编译器标 `W1000 deprecated`）。
- **窗口内隔了什么**：25 批 × 400 个 `THbButton`（建/挂/绘/释），每批后 `Application.ProcessMessages`，前后各一组静置循环。
- **是否可能把框架自身或其他 fixture 的句柄算进来**：**能，这是结构性缺陷**。`GetGuiResources` 报的是**整个进程**总量；`Application.ProcessMessages` 排空的是**整线程消息队列**，不区分消息来源；固定的 `ProcessMessages + Sleep(1)` 是**基于时间**的「静置」，实际给后台工作递消息的机会。全量套件里 Gate6 之前有 **249 个 fixture**（取自 `p1-reporoot.xml` 的 `test-suite` 顺序）。
- **基线不受控**：同一命令、同一基线代码，`before` 值在 `GDI 36 / 42 / 66` 三档之间跳（本单两次跑实测 66 与 42，历史证据另有 36）。

完整认定见 `判据3-测量口径核实.md`。

---

## 四、判据 4 · 何时开始红（`git log -L` 实证，非猜测）

**答案：不是某次提交改坏的。Gate #6 的采样与两条断言自 2026-09-05 引入起字面未变。**

- `git log -L 651,741:Tests/Test.DeepBase.HB.Benchmark.pas` 的全部触及提交：`de0f6bc`(2026-09-21，仅加存活输出)、`c1052a2`(2026-09-20，`-w` diff 唯一 hunk 是**第 1 行加 UTF-8 BOM**)、`c0ed2ef`(2026-09-08，`-w` diff 三个 hunk 全落在 **563–640 行**，即 Gate #5 区段，**不在 Gate #6 的 651–741 内**)、`380ff13`(2026-09-06，**唯一一次动测量窗口**：加 2 组 `ProcessMessages + Sleep(1)`)、`d5889a7`、`0f1f640`(2026-09-05，Gate #6 引入)。
- **运行侧**：仓库内 8 次历史运行、15 个轮次全部读数已在 `判据4-何时开始红.md` 列出。其中 **USER Δ=+1 的红最早出现在 2026-09-21**（乙 P1 `wrongcwd`、乙 R6-N7 全量），**早于**主控 memory 记的 2026-10-01。
- **对 memory 的校正**：那条 memory 只说明 2026-10-01 **那一次**运行 `Failed 0`，不是 Gate #6 当时为绿的证据。
- **附带登记（乙域问题，不在本单授权面）**：`p1-run-reporoot.log` 的 Gate #6 采样行与 `p1-run-wrongcwd.log` 完全相同（`round2: GDI 36->36 USER 31->32`，必红），但 `p1-reporoot.xml` 记 **Success**、两个 log 的 SHA256 又不同 ⇒ 该 log 与该 XML 至少有一方不是同一次运行的产物。

---

## 五、判据 5 · 处置

**选定 ② 测量口径错 ⇒ 改用例。** 不选 ①（不指向产品代码泄漏）、不选 ③（实测证明「固定 fixture 顺序」不是变量：Gate6 单独跑反而 100% 复现）。

**没有加 `Retry`、没有 `Assert.Ignore`、没有 `SKIP`、没有放宽阈值、没有删用例。** `C_GATE6_INSTANCES = 10000`、两条 `Assert.IsTrue(... <= ...)`、Heap/GDI/USER 三个阈值全部原值。

改动（提交 `58406dc`）：

1. **不判定预热轮**（核心）：`C_GATE6_WARMUP = 400`，在第一次 `before` 采样**之前**跑完整一批，把进程一次性首用成本移出判定窗口。同一文件的 Gate #5 早就有正确写法（`// Warm-up across the measured size domain`），本次补齐。
2. **确定性排空替代固定 `Sleep(1)`**：按 `GetQueueStatus(QS_ALLINPUT)` 排空到队列真空，上限 64 轮防挂死。
3. **churn 抽成 `ChurnButtons(AForm, ACount)`**，预热轮与两个判定轮共用同一条代码路径，保证预热形状与被测形状严格一致。
4. **失败消息附窗口普查** `[census delta: ...]`。
5. 顺带修掉普查里 `Format('%+d %s', ...)` 在本单元作用域**静默返回空串**的真缺陷（定位过程见判据 6 §6.4）。

**修复效果的直接证据**：预热前 `GDI 35->40`（Δ+5）；预热后 `GDI 40->40`（Δ0），**同一笔 +5 原封不动移入基线**。不是把泄漏排除掉，是把同一笔成本归到了正确的一侧。

**不选 ③ 的理由与替代**：工单给的 ③ 形态是「独立进程 / 固定 fixture 顺序」。另起 probe exe 跑 Gate6 也能解决，但需新建 `Examples/**` 工程，**超出授权面**，且比预热轮重得多。

---

## 六、判据 6 · 阴性对照（两条断言都会响）

| 次 | 注入 | 读数 | 命中 |
|---|---|---|---|
| A | round 1 内 3 个 `THbButton`（`Parent := Form` + `Visible := False`，不释放） | `GDI 40->40`(0) / `USER 36->39`(**+3**) / census `3 THbButton` | `USER handle leak round 1 (before=36 after=39 delta=3) [census delta: 3 THbButton]` |
| B | round 1 内 4 个 `CreateCompatibleBitmap`（不 `DeleteObject`） | `GDI 40->44`(**+4**) / `USER 36->36`(0) / census 空 | `GDI leak round 1 (before=40 after=44 delta=4) [census delta: ]` |

注入数量与读数 delta **精确相等**（3→3、4→4）。原始输出 `negative-control-injected.txt`、`negative-control-injected-gdi.txt`。**注入代码与临时变量已全部还原**（见 `58406dc` 的文件内容）。

附带结论：①普查能检出窗口泄漏（读到 `3 THbButton`）；②**普查对 GDI 对象是盲的**（次 B 有真泄漏但 census 为空）—— 这一限制已写入判据 2 的结论表述。

---

## 七、判据 7 · 四门 + 纪律

### 7.1 四门（逐道门名 + EXIT）

| 门 | 命令 | EXIT |
|---|---|---|
| **eol** | `node 09_工程脚本/eol-gate/check_eol.js --root .` | **0** |
| **encoding** | `node 09_工程脚本/encoding-gate/check_pas_encoding.js --root .` | **0** |
| **mojibake** | `node 09_工程脚本/mojibake-gate/check_mojibake.js --root .` | **0** |
| **evidence-encoding** | `node 09_工程脚本/evidence-encoding-gate/check_evidence_encoding.js` | **0** |

读数落盘：`gates-final/exit-codes.txt`、`gates-final/summary.json`。

**过程中的一次真实红**：首次跑 `evidence-encoding` 得 EXIT=1 —— 因为我把**四门自身的 stdout（终端 GBK 字节流）用 `Tee-Object` 落成了 `.log`**，被该门正确判为双重编码证据。处置：改为只落盘 ASCII 的「门名+EXIT」，并 `git rm --cached` 取消跟踪那 4 个日志（提交 `bdb1d41`），复跑四门全 0。**如实登记，不隐藏。**

### 7.2 修复后回归验证

| 作用域 | 次数 | 结果 |
|---|---|---|
| Gate6 单条（隔离） | 6 | **5 PASS / 0 FAIL / 1 次编译器 ICE**（`Fatal: F2084 Internal Error: L1018`，dcc64 自身内部错误，非测试结果） |
| 整 fixture | 4 | **4 PASS / 0 FAIL**（全部 `Tests Failed : 0`、`runner_exit=0`，两轮均 `GDI 42->42 / USER 36->36`） |

合计 **9 次干净 PASS，0 次 FAIL**（修复前同口径是 5 次里红 1 次、隔离跑 12/12 全红）。

### 7.3 提交（每笔独立可回滚，显式 pathspec，选项在 `--` 前，均带工单号）

| 提交 | 内容 |
|---|---|
| `44402d7` | `docs(CodeReview)` 判据 1–4 取证（5 次跑形态、环境快照、口径认定、`git -L` 溯源） |
| `91222ab` | `test(Tests)` Gate6 加进程窗口普查诊断（不改阈值不改判据） |
| `58406dc` | `fix(Tests)` 加不判定预热轮 + 确定性排空队列 + 修 `Format('%+d')` 空串缺陷 |
| `bdb1d41` | `chore(CodeReview)` 取消跟踪四门自身的 GBK 控制台转储 |
| `（本次）` | `docs(CodeReview)` 交付回执 + 修复后验证 + 阴性对照文档 |

### 7.4 纪律确认

- **未 push**：`git log origin/wo/hbgate6..HEAD` 无上游；本单全程未执行任何 `git push`。
- **台账状态槽未改**：`docs/ui/work-orders/00-主控派单总表.md` **未**被本单修改（建议措辞见 `判据5-处置方案.md` §6，供主控自行取用）。
- **禁动区未动**：`Core/**`、`contracts/**`、`Features/**`、`09_工程脚本/**`、`Scripts/**`、`noise-baseline.json`、`Governance/**`、`VCL/**`、`FMX/**` 全部零改动。本单唯一的代码改动在授权面内的 `Tests/Test.DeepBase.HB.Benchmark.pas`。
- **明令禁止项自查**：无 `Assert.Ignore`、无 `SKIP`、无 `Retry`、无阈值放宽、无删用例；两次异构读数**未被**说成同一次运行，也**未被**一笔带过（§1.2 专门对照）。

---

## 八、未取项 / 残留（如实登记，不用推测顶替读数）

1. **整 fixture 修复后只取 4 个样本**（修复前 5 个样本里红 1，红率约 20%）。4 次全绿是好信号，但**不足以宣称间歇项被 100% 消除**。若主控要更高置信度，建议追加 5 次整 fixture 跑。
2. **第二层间歇事件（IME/文本服务）未被根除**。预热轮只把「首用」成本移出窗口；理论上「中途」才发生的同类成本仍可能落进窗口。本单**未**捕获到修复后仍出现该形态的样本，也**未**为其做进一步隔离。若再现，断言消息里的 `[census delta: ...]` 会直接给出窗口构成变化，据此分流（见 `判据5-处置方案.md` §5）。
3. **GDI 对象一侧没有直接枚举手段**。Windows 无用户态 GDI 对象枚举 API。判据 2 对 GDI 的排除是**推断**（三条支撑），不是直接证明。已按 §2.3 明确标注。
4. **DUnitX 的 `Unexpected Memory Leak / 41 - 56 bytes: UnicodeString x 19` 在 5/5 次运行都出现（含 4 次 PASS）**，与 Gate #6 失败**无关**。本单**未**追其根因（属托管堆、非句柄，不在本单范围），仅登记。
5. **修复后隔离跑的 1 次 `F2084` 编译器内部错误未追**。属 dcc64 自身不稳定性，非测试结果；已如实计入 7.2 而未剔除隐藏。
6. **`Format('%+d %s', ...)` 静默返回空串的 Delphi 层根因未追**（uses 里 `System.SysUtils` 与多个 `Vcl.*` 的符号解析歧义）。已用 `IntToStr` 拼接规避并留证定位过程；未进一步研究编译器符号解析。

---

## 九、证据目录

`CodeReview/20261003-AUDIT-甲-HBGATE6-证据/`

| 文件 | 内容 |
|---|---|
| `判据1-5次形态表.md` | 5 次连续跑形态表 + 环境条件 + 与主控读数对照 |
| `判据2-泄漏点指认.md` | 逐对句柄平衡表（含行号）+ 三条反证 + 普查盲区标注 |
| `判据3-测量口径核实.md` | 采样点、窗口内容、三条污染通道、基线漂移 |
| `判据4-何时开始红.md` | `git log -L` 溯源 + 15 个历史轮次全读数 |
| `判据5-处置方案.md` | 处置内容、为何不选①③、残留风险、台账建议措辞 |
| `判据6-阴性对照.md` | 两次注入的前后读数 + `Format` 空串缺陷的三步定位 |
| `判据5-修复后验证.md` | 修复后 9 次干净 PASS 的逐次读数 |
| `run5/` | 修复前整 fixture 5 次原始输出 + 每次 CWD 记录 |
| `census-prefix-fix/c01..c12-raw.txt` | **修复前** Gate6 单条 12 次原始输出（12/12 逐字节相同 `GDI 35->40`） |
| `census/c01..c06-raw.txt` | **修复后** Gate6 单条 6 次原始输出（5 PASS + 1 次 dcc64 ICE） |
| `fixed-wholefixture/w01..w04-raw.txt` | **修复后**整 fixture 4 次原始输出 |
| `negative-control-injected.txt` / `-gdi.txt` | 阴性对照两次的原始输出 |
| `00-环境快照.txt` | CPU / RAM / 会话 / 进程数 / 编译器 |
| `gates-final/` | 四门门名 + EXIT |
| `*.ps1` | 全部取证脚本（可复跑） |
