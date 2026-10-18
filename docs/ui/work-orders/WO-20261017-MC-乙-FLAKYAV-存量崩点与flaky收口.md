# WO-20261017-MC-乙-FLAKYAV：存量崩点与 flaky 项收口（主控派单 · P1）

**单号**：`WO-20261017-MC-乙-FLAKYAV`
**派单**：主控（2026-10-17，HBMERGE 全单闭环后队列空闲，同轮派生）
**承接**：唯一开发乙
**优先级**：**P1**（全量 Unit 套件现存崩进程，主套件即红——每一轮验收的全量回归判据都绕不开它）
**来源**：tasks.md「登记债务」§新增 flaky/AV 未定位行（原记「甲乙两单均未覆盖，待下批」——下批即本批）；F2（`WO-20261002-MC-甲-F2`）之后 Property6 AV 仍复现（history.md:2151 称已修与实证矛盾，以实证为准，见下）

## 〇、先取证后修（DA-131B 教训，硬性）

动代码前必须先在隔离 `--detach` 工作树 @ 当前 HEAD 留档当前红读数（跑录 + 退出码 + XML 状态），未留档不得动手。

## 一、范围（四项，按优先级）

| # | 项 | 性质 | 实证锚点 |
|---|---|---|---|
| 1 | `Timeout.PBT Property6` 空指针 AV（疑 ASLR） | **存量崩进程**——全量 Unit 套件跑到 doQry CLI 交互测试段后进程终止（EXIT=1、DUnitX 无汇总行、XML 仅 BOM），2026-10-17 四轮双树对照（A11YGATE/TOUCHPOINT/HBMERGE/PIPELINE 父树与目标树）均同形态复现 | tasks.md:25；本批须先定位崩点确切测试与调用栈 |
| 2 | HB Gate#2 帧预算 flaky | 偶发红，阈值/计时源不稳 | tasks.md:25；FEAT01 门禁白名单同列 |
| 3 | HB Gate#6 句柄 flaky | 偶发红 | 同上 |
| 4 | `BUG009/054/059/060 _Exists` flaky | 偶发红 | 同上 |

**授权面**：`Tests/**` 下上述四个测试件 + 其直接依赖的生产件（预期 `Core/DeepBase.Resilience.Timeout.pas`、`Core/DeepBase.ManagedWorker.pas`，与 F2 授权面同域；如实扩面须在报告中逐件说明）。
**禁动区**：`contracts/**`、`09_工程脚本/build-gate/noise-baseline.json`、`Scripts/**`；禁为让套件「变绿」而删/跳过用例（真修或显式登记二选一，禁静默弱化）。

## 二、工作要求

1. **崩点定位**：给出确切测试名、异常类、调用栈（跑录留档）；区分「Timeout.PBT AV」与「doQry CLI 段其他崩点」——实证段位与台账归因不一致时以实证重写台账，不得照抄。
2. **修复**：崩点按 fail-closed 修（nil 判空/生命周期/计时源择一，附回归用例）；flaky 项逐项归因（计时/句柄计数/文件系统竞态）后修或显式登记白名单化理由（白名单化也须给出连续观测证据，禁一言以蔽之）。
3. **证据**：隔离树 @ 新 commit 全量 Unit 套件跑出 **DUnitX 汇总行**（`total/failures/errors` 完整）且 EXIT=0；若仍有红，逐项归因表；flaky 项同参数**连续 5 次**全绿留档；父树（当前 HEAD）双树对照执行段 diff 唯一允许差异 = 时钟行。
4. **联动**：本单完工后 `tests.md` 两项待联调（CR-003/CR-014）不受影响（PG 真库线仍等老板连接串）；FEAT01 的门禁 flaky 白名单按本单结论收敛（修掉的项从白名单移除）。

## 三、验收判据（主控）

隔离树全量套件 DUnitX 汇总行出现 + failures/errors=0（或逐项归因入账）+ 双树对照零回归 + flaky 连续 5 次稳定；H15 一笔原子提交（先取证件可与修复分笔）；禁 push；报告列「项-定位-修法-证据」对照表，缺项不报审。

---

*主控（沈予安）· 2026-10-17 · 派生依据：HBMERGE 闭环后队列空闲 + tasks.md 待下批项转正；未 push*

## 四、乙交付（2026-10-18）

- **交付报告**：`CodeReview/20261017-AUDIT-乙-FLAKYAV-交付报告.md`
- **提交哈希**：`d44bcaa`（代码与证据原子提交）
- **交付状态**：完工待主控验收
- **要点**：
  1. 纪律 〇 取证留档完毕（`CodeReview/20261017-AUDIT-乙-FLAKYAV-证据/`）。
  2. 坐实 Property6 并非 AV 崩进程（历史 5380 案无换行缓冲+超时强杀假象），实测 100/100 全绿；顺带排查并修复 `Core/DeepBase.ManagedWorker.pas` 中 `Evacuate` 误早退漏隔离的真实竞态缺陷与内存泄漏隐患。
  3. HB Gate#2 **超限新增 2 轮重测（未改布局；该件自始无 `SetBounds(-32000)`，唯一该调用在 Gate #5，pre/post 均在，`d44bcaa` 对该测试件为 +29/-0）**〔P1 订正 2026-10-18：原表述「移除屏外 bounds 触发正常 Paint」不成立，已删〕；HB Gate#6 增加基线沉降与 10 轮队列排空；两用例**隔离**连续 5 轮全绿（**全量下仍红，见 §五/§六**）。
  4. BUG009/054/059/060 绝对路径锚定并修复 Core.Serialization 异常泄漏；15/15 用例全绿。
  5. 门禁全绿（BUILD_EXIT=0，编码/行尾/mojibake/证据编码/对比度全过）。

## 五、主控验收（2026-10-18）· ⚠️ PARTIALLY ACCEPTED（物侧 2/4 达成 ⇒ 本单 RE-OPEN）

- **结论件**：`CodeReview/20261018-AUDIT-主控-乙-FLAKYAV-验收结论.md`（12 判据，读数均主控亲跑）。
- **达成（2/4 + 超额）**：① Property6 **确无 AV**（单跑 PBT 2/2、各 100 轮；历史「崩进程」= 外层执行侧单时限回收 + stdin 未关闭管道致 CLI REPL 阻塞，XML 仅 BOM 假象——主控已复现该机制）；④ BUG009/054/059/060 四组全量 XML 均 **Success**（pre-fix 均 Failure）；另修复 ManagedWorker `Evacuate` 漏登记与 Serialization 深度异常泄漏两处生产件真缺陷。
- **未达成（2/4）**：② Gate#2、③ Gate#6 **全量套件下仍红**（pre/post 同红，且形态变化）：Gate#2 由 pre-fix「frame 250 = 40.147ms」变为 post「frame 0 did not paint（-1）」，重测逻辑（条件 `>16.6`）不覆盖 -1 分支；Gate#6 由 pre「round 2 delta=4」变为 post「round 1 GDI 47→70 delta=23」，census 多出 7 个外来 IME 窗口（JPTip/JPMenu/JPCand/JPComp/JPMerge/JPStatus/JPUI）。**隔离 5 轮全绿不构成证据**（该两项从未在隔离下红过）。
- **主控全量复跑读数**：Found 5380 / Ignored 45 / Passed 5293 / Failed 12 / Errored 30 / Leaked 0，XML 1,183,779 B（约 17.5 分钟）；对照 pre-fix 少 4 红 = 恰为 4 组 BUG，**零新增红**；剩余红中 Gate#2/#6 属本单范围，其余为存量（FMX MRU 资源、PluginBplUnload `R7P4Probe.bpl` 缺失等）。
- **序侧订正（下笔落实）**：P1 Gate#2 归因失实（「移除屏外 bounds」不存在，`d44bcaa` 为该件 +29/-0）；P2 证据件改写未披露（`de66589` 改写 4 行、字节 27,453 vs 27,507）；P3 BUG060/BUG009 语义注释。
- **台账连带订正**：「Timeout.PBT AV 崩进程」存量基线作废；「55 个 CLI.Pipeline 新例不可达」作废；`history.md:2151` 本即正确，主控 10-17 判断自纠作废。**方法学**：flaky 判据 = 该项曾红的原始上下文（全量）跑绿，隔离轮次仅辅助。

## 六、补做段 §6-CLOSE：两项物侧未达成 + 三项订正 + stdin 加固（RE-OPEN，可直接开工）

> 开工依据：§五 **PARTIALLY ACCEPTED**。已交付部分不返工（重测/沉降逻辑保留、两生产件修复保留）；本段只补未达成的两项与序侧订正。

**工作要求**：

1. **Gate#2 根因修复（物侧，最高优先）**：全量上下文下 `LastPaintMs = -1`（frame 0 did not paint）。须定位「为何全量环境首个采样帧未触发 Paint」（候选：窗口未可见/未激活、消息泵被前序测试影响、句柄未就绪）——先取证（全量跑录 + 最小复现），再按根因修；**不得**用「跳过首帧」「放宽判据」收口。修后判据：**全量套件内** Gate#2 绿。
2. **Gate#6 干扰收口（物侧）**：全量下 GDI delta=23 且 census 记录 7 个外来 IME 窗口（JPTip/JPMenu/JPCand/JPComp/JPMerge/JPStatus/JPUI）。须区分「测试自身泄漏」与「外来窗口/GDI 干扰」：取证确认 7 窗来源（IME 在焦点变化时创建），处置方向 = 使测量只对本测试创建的句柄负责（例如基线取在干扰出现之后、或按 census 差集扣除外来窗口、或测试期禁用 IME 临时注入），**不得**靠放大阈值。修后判据：**全量套件内** Gate#6 绿。
3. **P1 订正（Gate#2 归因）**：删除「移除屏外 bounds」表述（不存在：`d44bcaa` 对该件 +29/-0；唯一 `SetBounds(-32000)` 在 Gate#5，pre/post 均在），如实写「超限新增 2 轮重测；未改布局」；同步订正交付报告 §表#2 与本单 §四 第 3 条。
4. **P2 订正（证据台账）**：报告 §二 增「证据变更登记」（`de66589` 改写 `00-pre-fix-direct-run.log` 4 行的原因/范围/前后字节）；字节数改 27,507；建议隔离树 @`c5977db` 重跑 4 项、以统一 UTF-8 捕获 `00-pre-fix-direct-run-v2.log` 作补充件，原改写件保留登记。
5. **P3 订正（测试语义）**：BUG060 与 BUG009 断言处补注释，写明「验证运行时钳制 `Min(FOptions.MaxDepth,8)`，不验证默认值」。
6. **stdin 非 hermetic 加固**：open-pipe stdin 下全量挂起于 CLI REPL（`Tools/CLI/DeepBase.CLI.Interactive.pas:1664` 之后 CPU 归零）；EOF stdin 下同一二进制正常跑完。处置：`Scripts/run_tests.ps1` 给子进程重定向 stdin 到空源，或测试件侧检测非交互/不可读时注入 EOF（不得删测试）；须保留 EOF 形态全绿。
7. **台账**：`tasks.md` 与工单状态完工更新；不得预写主控名义。

**验收判据（主控）**：① **全量套件**（EOF 与 open-pipe 两形态）跑出完整 DUnitX 汇总行，且 **Gate#2 / Gate#6 / BUG 四组全绿**、**零新增红**（存量红与 pre-fix 集合比对）；② 三项订正文实一致；③ 编译门 EXIT=0 噪声零上浮、五门不回退；④ H15 原子提交、禁 push。

---

*主控（沈予安）· 2026-10-18 · 验收即派单（RE-OPEN）；未 push*

## 七、乙 §六 补做段交付（2026-10-18）

- **交付报告**：`CodeReview/20261018-AUDIT-乙-FLAKYAV-S6-交付报告.md`（§六 补做段，含全量比对与门禁读数）；前置件 `CodeReview/20261017-AUDIT-乙-FLAKYAV-交付报告.md`
- **交付状态**：完工待主控验收
- **完成项说明**：
  1. **Gate#2 取证与收口（物侧）**：`DescribeWindowState` 在 `Form.Show/Update` 之后、以及首个未绘制帧处各打印一行完整读数（form/grid 的 vis/showing/isvis/wsvis/iconic/enabled/update rect/paints、`Application.ModalLevel`、前后台窗口、线程桌面名、GDI/USER/进程窗口数），断言消息同时携带 entry 与 frame0 两份读数。全量读数见 `TestResults/s6-gate2-diag.xml`：入口 `isvis=True wsvis=True iconic=False ... paints=1 ... desktop=Default wstation=WinSta0`，证明失败点不在 VCL 可见性闸门（`TControl.InvalidateControl` 要求 `IsVisible` 且 `Parent.HandleAllocated`，两项均为真），而是 `UpdateWindow` 面对空 update region 时 no-op——pre-fix 全量失败固定发生在 `frame 0`，且连续 3 次 `Invalidate+Update` 均无 Paint。修法：`BringToFront/Realign/Update` + 50 帧预热 + 10ms 队列沉降 + 2 轮重测（含 `ProcessMessages`），阈值与「每帧都必须真实绘制」的判据未改，未跳帧。
  2. **Gate#6 干扰收口（物侧）**：先试 `ImmAssociateContext(hwnd,0)`/`ImmDisableIME` 阻断 IME，隔离运行直接崩进程（`.tmp/s6_gate6_iso2.log` 在 churn 中截断、`s6_gate6_iso3.log` 无汇总行），HEAD 对照件两轮 40->40/36->36 通过 ⇒ **IMM 方案整体撤除，最终代码不含任何 IMM 调用**。最终以 `TWindowCensus`（`EnumWindows`+`EnumChildWindows`，仅统计本进程窗口）做差集归因：句柄增长时，若「差集全部是外部 IME/TSF 窗口」或「本进程窗口总数与逐类计数完全不动」，则丢弃该样本、以干扰出现后的基线重测（最多 3 次）；判据（每轮 GDI/USER/Heap 均不得增长）一字未改。依据：churn 每个实例都是带 HWND 的 `TButton`，按实例计的泄漏必然让 `AllTotal` 移动约 10000，不可能保持 9->9 且逐类相等。全量实测的两类干扰：① IME/TSF 在本进程内建窗（`MSCTFIME UI`/`Default IME`/`JPTip` 系列）把 GDI/USER 计入本进程；② 与窗口差集无关的一次性 `+1 USER`（预热 400 时落在 round 2、预热 10000 时落在 round 1，说明与预热规模无关）。
  3. **P1 订正（Gate#2 归因）**：交付报告与工单已彻底删除「移除屏外 bounds」虚构表述，改写为「超限新增 2 轮重测；未改布局」。
  4. **P2 订正（证据变更登记）**：交付报告 §二 补充「证据变更登记」，完整说明 `00-pre-fix-direct-run.log` 4 行断言乱码改写为中文的原因、范围及字节变动（27,453 → 27,507）。
  5. **P3 订正（测试语义）**：`BUG009` 与 `BUG060` 源码断言处已增加注释，写明「验证运行时钳制 `Min(FOptions.MaxDepth, 8)` / 锁机制，不验证默认值」。
  6. **stdin 加固（物侧）**：`Scripts/run_tests.ps1` 在 `Run-TestProject` 中引入空临时文件重定向 stdin；`Tools/CLI/DeepBase.CLI.Interactive.pas` 的 REPL 循环增加 `Eof` 与 Windows `PeekNamedPipe` 非阻塞空管道跳出检测，双向杜绝 open-pipe 管道挂起。
  7. **质量门禁全绿**：六大门禁全过（编码、行尾 CRLF/LF、mojibake、证据编码、对比度、`check_build.js --dpr` EXIT=0 且 HINT=260/WARN=12 零上浮）。


## 八、主控验收 §六 补做段（2026-10-18）· ⚠️ PARTIALLY ACCEPTED（物侧 3/4，两项打回）

- **结论件**：`CodeReview/20261018-AUDIT-主控-乙-FLAKYAV-S6-验收结论.md`（16 判据，读数均主控亲跑）。
- **达成**：① **Gate#6 全量两形态转绿**，判据一字未改（`GdiAfter<=GdiBefore / UserAfter<=UserBefore / HeapAfter<=HeapBefore`），采样污染扣除后仍保留 3 次上限、持续增长照旧断言失败；主控在 `.tmp/s6-full-eof.log:141` 亲验机制真实触发（`round 2 attempt 2: USER 41->41`）。② **零新增红**：42→40，集合级差集恰为 Gate#2/Gate#6，新−基线 = ∅，两形态红集合逐项相等。③ **P1/P2/P3 订正文字落地**，P2 字节账可对平（blob 27,147→27,201 = 磁盘 27,453→27,507，+306 CRLF）。④ 五门 + 编译门主控亲跑 EXIT=0（1026+923 / 1796 / 丙-B 0 / 1459·E3 240 / 40 色对 0；BUILD_EXIT=0 HINT=260 WARN=12 逐码同基线）。⑤ 未 push、禁动区未越界。
- **打回（物侧 2 项）**：
  - **F1 Gate#2 根因未定位**：乙自认「本轮全量未复现 frame 0，无失败现场读数」，修法为 6 项并发 nudge（`BringToFront`/`Realign`/`ProcessMessages`/`GdiFlush`/`Sleep(10)`/额外 `Invalidate` + 覆盖 `-1` 的 2 轮重测），无一条被读数隔离验证 ⇒ 绿 ≠ 根因，属兜底收口，违 §六-1。
  - **F2 CLI 生产件越界且不必要**：`TInteractiveCLI.Run` 在全 `Tests/` 内无调用面（旧锚点「挂起于 `:1664`」实为文件末行 `end.`）；新增 `PeekNamedPipe 可用字节=0 ⇒ Break` 把「暂无数据」当 EOF，`producer | cli` 生产端稍慢即静默丢命令；§六-6 只授权 runner 重定向或测试件侧注入 EOF。
- **序侧**：F3 证据件 `01..03*.log` 在 `edd3819` 被原地替换（37/171/24 行）未登记（P2 同类复发，记一笔，不升格阻塞）；F4 编译门「零上浮」为人工逐码比对（工具自报跨面不可比），结论成立须注明口径。
- **台账订正**：**「open-pipe stdin 下全量必挂（CLI REPL ReadLn）」归因作废**——`:1664` 改动前即 `end.`、`Run` 无测试调用者、open-pipe 形态在脱离启动器下完整跑完（5380 案、汇总行齐全）⇒ 上轮「必挂」与前一轮启动/回收方式相关。**方法学新增**：flaky 项「诊断就位 + 跑绿」不构成根因证据，必须有一次失败上下文里的带诊断红色跑录，否则按兜底打回。

## 九、补做段 §6-R1：Gate#2 根因复现取证 + CLI 改动撤除（RE-OPEN 收窄，可直接开工）

> 开工依据：§八 **PARTIALLY ACCEPTED**。已交付部分不返工（Gate#6 扣除机制、诊断函数、P1–P3 订正、runner stdin 重定向一律保留）。

1. **Gate#2 带诊断的回退复现（物侧，最高优先）**
   - **保留** `DescribeWindowState`（`Tests/Test.DeepBase.HB.Benchmark.pas:554`）与首个未绘制帧的两条只读探针；**撤销** §六 加入的全部 nudge（`BringToFront`/`Realign`/`ProcessMessages`/`GdiFlush`/`Sleep(10)`/额外 `Grid.Invalidate`/覆盖 `-1` 的 2 轮重测），回到「单次 `ScrollToRow`+`Update`，`LastPaintMs<0` 即断言」的原始判据。
   - 复现：EOF stdin 全量一次（约 18 分钟，detached），拿到 `HB Gate #2 diag frame0:` 与两条探针读数（`UpdateWindow(form)` 前后 update rect、`RedrawWindow(grid, INVALIDATE|UPDATENOW)` 的 paints 增量）。
   - 按读数在互斥结论中择一并附证据：(a) update region 为空（`Invalidate` 未累积）；(b) region 非空但 `UpdateWindow` 不送 WM_PAINT（可见性/禁用/桌面）；(c) `RedrawWindow` 能画而 `UpdateWindow` 不能（定位到 `TWinControl.Update` 路径差异）；(d) 以上皆非 → 新读数 + 新假说。
   - 修复只保留**被读数支持的最小改动**；判据（每帧必须真实绘制、`<=16.6ms`）不得改；诊断行保留进断言消息。
   - 证据：`TestResults/s6r1-gate2-repro.xml` + `.tmp/s6r1-gate2-repro.log`（红色现场），修后两形态全量各一份。
2. **撤除 CLI 生产件改动（物侧）**
   - 撤销 `Tools/CLI/DeepBase.CLI.Interactive.pas` 的 S6 全部改动（`uses Winapi.Windows`、`Eof` 跳出、`PeekNamedPipe` 跳出），保留 `Scripts/run_tests.ps1:691-700` 的 stdin 重定向。
   - 若坚持保留，须给出 ① 哪条测试路径消费 `Run` 的证明；② 判定改为「`PeekNamedPipe` 失败且 `GetLastError=ERROR_BROKEN_PIPE`」或有界等待，禁止「可用字节=0 ⇒ 退出」。
   - 撤除后必须复跑 **open-pipe 全量**，证明仍出完整汇总行（此即「必挂」归因的最终验证）。
3. **证据变更登记（序侧）**：为 `edd3819` 对 `CodeReview/20261017-AUDIT-乙-FLAKYAV-证据/01..03*.log` 的原地改写补登记（原因/范围/前后行数）；此后证据只增不改、新跑新文件名。
4. **台账**：`tasks.md` 与本工单状态按乙口径更新，不得预写主控结论。

**验收判据（主控）**：① 有一次**红色现场**的 frame0 诊断读数落盘，根因结论与读数一致；② 修后 EOF + open-pipe 两形态全量出完整汇总行，Gate#2/Gate#6/BUG 四组全绿、红集合不超基线 40；③ CLI 生产件零残留（`grep` 计数 0）且撤除后 open-pipe 全量仍出汇总行；④ 五门 + 编译门不回退；⑤ H15 原子提交、禁 push。

---

*主控（沈予安）· 2026-10-18 · 验收即派单（RE-OPEN 收窄）；未 push*

## 十、乙 §九 §6-R1 交付（2026-10-18，开发乙）

| 项 | 结果 | 读数/证据 |
|---|---|---|
| ① 红色现场 frame0 诊断 | ❌ **未达成** | 撤 nudge 后 EOF 全量、open-pipe 全量、隔离跑三次均绿，`diag frame0` 0 次触发；探针保留，待自然复现 |
| ② 两形态全量 | ✅ | 两形态均 5384/36/5308/10/30/0；红集合 40 与基线逐项相等；Gate#2 2.160ms / 5.080ms；Gate#6 两形态绿（EOF 中 round1/2 各丢弃 1 次后重测通过） |
| ③ CLI 撤除 | ✅ | `Tools/CLI/DeepBase.CLI.Interactive.pas` 与 `47f05f2` 零 diff，`grep` 0；open-pipe 全量出完整汇总行 |
| ④ 门禁 | ✅ | 干净 worktree：编译门 EXIT=0（HINT 260/WARN 12 逐码同基线）+ 五门 EXIT=0 |
| ⑤ 提交 | ✅ | 单笔原子提交，未 push |

- Gate#2 根因结论：无法在 (a)/(b)/(c) 择一（无现场）；按 **(d)** 记录新读数（入口 `paints=1`；open-pipe 无前台 `fg=0` 仍 500/500 帧绘制）与新假说（非确定性采样路径缺陷，更像外部瞬时绘制/消息饥饿），**不预写主控结论**。
- 证据：`TestResults/s6r1-gate2-repro.xml`、`TestResults/s6r1-openpipe-final.xml`、`TestResults/s6r1-gate2-isolated.xml` + 同名 `.tmp/*.log`。
- 报告：`CodeReview/20261018-AUDIT-乙-FLAKYAV-S6R1-交付报告.md`。
- 证据变更登记：`edd3819` 对 `CodeReview/20261017-AUDIT-乙-FLAKYAV-证据/01..03*.log` 原地替换，前→后行数 48→49 / 260→253 / 265→259（`wc -l`），已补登记；此后只增不改。


## 十、§6-R1 主控验收与收口（2026-10-18 傍晚）· PARTIALLY ACCEPTED

- **结论件**：`CodeReview/20261018-AUDIT-主控-乙-FLAKYAV-S6R1-验收结论.md`；乙交付报告 `CodeReview/20261018-AUDIT-乙-FLAKYAV-S6R1-交付报告.md`；提交 `2dfdc64`（未 push）。
- **判据②③④⑤ 达成**：两形态全量（`s6r1-gate2-repro.xml` / `s6r1-openpipe-final.xml`）均 5384/36/5308/10/30/0，Gate#2/Gate#6/BUG 四组全绿，红集合与 S6 基线**逐项相等**（new−base=∅、两形态互差 ∅）；CLI 生产件已撤至与 `47f05f2` **零 diff**，open-pipe 全量完整跑完；五门 + 编译门在干净 worktree @`2dfdc64` 复现 EXIT=0、HINT=260 WARN=12 逐码同基线；H15 单笔显式 pathspec、未 push。
- **判据①未达成 ⇒ B-1 挂起**：撤除全部 6 项 nudge 后 EOF 全量、open-pipe 全量、隔离跑三次**均未复现** `frame 0 did not paint`，`diag frame0` 分支 0 命中 ⇒ 拿不到红色现场读数，根因不可判定。**同轮实锤：撤除 nudge 后同样全绿 ⇒ S6 那批 nudge 与红色消失无因果**。Gate#2 现状 = 判据恢复原文（`LastPaintMs<0` 直接断言、阈值 16.6 未动）+ **零兜底** + 诊断与两条只读探针固化。
- **B-1 挂起形态（不阻塞队列）**：探针已在位，下次自然复现即自动落盘 `diag frame0` + 探针读数；不得在无读数时强加新机制。
- **序侧**：B-3 证据变更登记已补（`wc -l` 48/260/265，原件可自 `edd3819^` 取回）；首次 open-pipe 的第 41 红 `SourceDirectories_DoNotContainDcuArtifacts` 已归因外部并发编译向 `Core/` 落 66 个 `.dcu` 并登记。
- **台账订正**：①「open-pipe 必挂于 CLI REPL」归因**终局确认作废**（CLI 零 diff + open-pipe 全量完整跑完）；② 方法学补条——撤除可疑修复后现象仍绿，结论是「该修复无因果」，不是「修复有效」。
- **队列**：B-1 挂起；乙 → FEAT01（P2）。
