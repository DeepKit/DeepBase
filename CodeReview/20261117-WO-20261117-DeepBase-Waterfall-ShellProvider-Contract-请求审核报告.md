# 20261117-WO-20261117-DeepBase-Waterfall-ShellProvider-Contract-请求审核报告

- **派单**：`docs/ui/work-orders/WO-20261117-DeepBase-Waterfall-ShellProvider-Contract-开发工单.md`
- **执行**：开发 AI。工单承接人栏仍是「待主控指定」，本文件名按工单 §8，不自称开发甲或开发乙。
- **HEAD**：`0514f6b0537894db50ad2cfcec806b4d4c5b6ea7`（`master`）
- **状态：`OPEN`**。不自报总体 PASS。WP1/WP2 聚焦测试 12/12 通过；具名 BOM/乱码脚本原不在仓库，2026-11-19 已落位并实跑闭合（见 §5.1）。O1/O3/O4/O5 保留 OPEN，归属见 §5.3。
- **结束时间**：2026-11-18 16:32:55 +0800（首版）；2026-11-19T10:18:22+0800（收官增补，见 §5）
- **仓库根**：`D:\_Progs\02Business\DeepBase`
- **证据目录**：`ci-logs/WO-20261117-DeepBase-Waterfall-ShellProvider-Contract/`

## §0 开工基线（未回滚）

工单 §6.3 写明这两份文件开工前已有本地改动，须先列出、不得覆盖或回滚。本轮没有改这两份实现，只让测试能编过并跑完。

| 路径 | 相对 HEAD | 本轮 |
|---|---|---|
| `VCL/DeepBase.VCL.HB.Waterfall.pas` | `+582/−40` 量级，`git diff --stat` 为 582 行插入、40 行删除 | 未改。sha256 `965d9ea4a85f95fdebc5ef8256beb47db20731463f10d65eba16500ee1c4870e`，62473 B，UTF-8 BOM |
| `VCL/DeepBase.VCL.DeepShell.MainForm.pas` | `git diff --stat` 为 60 行插入、1 个文件 | 未改。sha256 `0c396939e75a475e2158722163a4110fb18bed126df188c922a0b5eb766d32d1`，57589 B，UTF-8 BOM |

工作树里已经有的契约，与工单 §4.1 / §5.1 对齐：

- `THbFacetWaterfall.ReplaceCards`、`SetCardState`、`DataState`（`VCL/DeepBase.VCL.HB.Waterfall.pas` 的 interface 段）
- `UpdateCard` 同时写主题色和文字徽标（`当前` / `完成` 等），选中走 `SelectedCardId`，不代替 `State`
- `ReplaceCards` 拒绝空 Id、重复 Id、孤儿 `ParentId`、环、算不出的深度；拒绝时保留旧集合并 `Note`
- 同 Id 保留 `Collapsed` / `IsExpanded`；选中 Id 不在新集合里则清空
- `SetCardState` 找不到 Id 返回 False，诊断 `set-state-miss`
- `SetDataState` 调用既有 `THbDataState.Validate`。`HasData` 且精确计数 0 由 `Core/DeepBase.HB.DataState.Types.pas` 的 Rule 5 抛 `EHbInvalidDataStateException`
- `CaptureSnapshot` 写入 `card_states` 与 `data_state_*`；`RestoreSnapshot` 按 Id 写回
- `TDeepMainForm.UnregisterMainViewProvider` 按接口实例删除；同一实例重复 `RegisterMainViewProvider` 拒绝并诊断；当前视图的 Provider 与被注销实例相同时才 `ClearMainView`

`AddCard` 仍是单卡入口，每次调用仍 `RebuildWaterfall`。工单要求保留。

`Core/DeepBase.PluginManager.pas` 与 `Core/DeepBase.Plugins.*` 不在本轮 `git status` 变更里。旧 BPL 轨道未解冻。

未提交。工单没有把入库列为完成条件。

## §1 本轮改动的测试

三份测试文件开工时已是未跟踪。编译暴露三处写错，只改了测试，没有改断言去迎合错误实现。

| 文件 | sha256 | 字节 |
|---|---|---|
| `Tests/Test.DeepBase.VCL.HB.Waterfall.Wizard.pas` | `8eed5f664baf33311c6b23ca06c78bb13e90637c56a00bb0653fdc2c43d9d669` | 12082，BOM |
| `Tests/Test.DeepBase.VCL.DeepShell.ProviderLifecycle.pas` | `9d4cd59faab916b627987ea8fd25c933a441e78d3f1fb3aa14e5baf0df0bc3ad` | 8403，BOM |
| `Tests/Test.WO20261117.WaterfallShell.dpr` | `4a3734497b6c4209db79a6d80484466c583b611f2192bd9f601b8be60b4eac9a` | 1200，BOM |

修正：

1. Waterfall 测试补 `Vcl.Controls`，否则 `alClient` 不在作用域。
2. `Assert.WillRaise` 的匿名方法在这个 dcc64 上对不上重载，先收成 `TProc` 再传入。异常类型仍是 `EHbInvalidDataStateException`。
3. `Length` 在 Win64 上与整型字面量推断失败，计数比较改为 `Integer(Length(...))`。期望值仍是 200。
4. Provider 测试补 `System.Classes`，否则 `TComponent` 不是类型。
5. `SetCardState_BadgeTextFitsAt96And144`：窗体 `Scaled=True` 时 `CurrentPPI` 读窗口 DPI，本机窗口是 96，`ScaleForPPI(144)` 后属性仍是 96（首跑失败：Expected 144 but got 96，`test.stdout` 已被成功那次覆盖，失败事实在此）。测试把窗体 `Scaled` 关掉后再 `ScaleForPPI`，`CurrentPPI` 才等于写入值，144 那一支才会进 `UpdateCard`。断言文本仍是「当前/完成」、宽度不少于文字宽、右缘不超过客户区。

## §2 编译与测试

命令在 `D:\_Progs\02Business\DeepBase` 执行。dcc64：`D:\Program Files (x86)\Embarcadero\Studio\37.0\bin\dcc64.exe`。`-U` 含 Core、Features、Persistence、VCL、FMX、Governance、doQry、ThirdParty、Tools、Tests、`D:\ProgramData\delphi\DUnitX\Source`。`-NS` 为 System/Vcl/Data/FireDAC/Winapi 等缺省集。`-N0` 为 `.tmp/WO-20261117-WaterfallShell/dcu`。`-E` 为证据目录。`-B -DDEBUG -Q`。

| 项 | 值 |
|---|---|
| 编译直接退出码 | 0 |
| 编译时刻 | 2026-11-18 16:30:49 – 16:30:53 |
| 编译日志末行 | `48975 lines, 4.50 seconds, 5913844 bytes code, 630912 bytes data.` |
| 日志内 `Error:` / `Fatal:` | 0 |
| 产物 | `Test.WO20261117.WaterfallShell.exe`，7197184 B，sha256 `8e2959e015755fc7f284cdcd95865d81457c294145cd88373a73aef668681cab` |
| 测试命令 | `Test.WO20261117.WaterfallShell.exe --xmlfile:results.xml --exitbehavior:Continue` |
| 测试直接退出码 | 0 |
| 测试时刻 | 2026-11-18 16:30:53 – 16:31:21 |
| stdout | Found 12，Ignored 0，Passed 12，Leaked 0，Failed 0，Errored 0 |
| XML | `results.xml` 3410 B，sha256 `ea43e295313cc2dbcc65b3d81a8b6e4f19e569d785df7c069055dec176ab4bfd`，`<test-case` 12，`<failure` 0 |

窗体 `Position=poDesigned`，坐标 `-32000,-32000`，`Visible=False`，`ShowMainForm=False`。没有做真实桌面点击。

用例：

- `ReplaceCards_KeepsInteractionAndRejectsBadInput`
- `ReplaceCards_RejectsDuplicateOrphanAndCycle`
- `SetCardState_IsObservableAndNotSelection`
- `SetCardState_BadgeTextFitsAt96And144`
- `DataState_FourStatesStayDistinct`
- `Snapshot_RestoresStateAndInteraction`
- `ReplaceCards_TwoHundredCardsMatchOrderAndDepth`（XML time 27.729 秒）
- `Unregister_RemovesProviderFromLaterOpen`
- `Register_SameInstanceOnce`
- `Unregister_ClosesOnlyThatProvidersView`
- `Unregister_FreesViewOnce`
- `Unregister_LastProviderLeavesDiagnosableShell`

没有新增忽略用例。NUnit 记录里 `asserts="0"` 是这份 logger 的计数，不是没断言：修正前 `SetCardState_BadgeTextFitsAt96And144` 曾失败。

exe 内 UTF-16LE 命中（`exe-strings.txt`）：`当前`、`完成`、`Unloaded`、`replace-rejected`、`duplicate main view provider rejected`。偏移都大于 0。

## §3 NOT_VERIFIED

| 项 | 缺件 | 根因 |
|---|---|---|
| 工单 §6.4 点名的 `python scripts/check_pas_bom.py --fix` | `scripts/check_pas_bom.py` | `Test-Path` 为 False。仓库里没有这个脚本 |
| 工单 §6.4 点名的 `check_exe_i18n.py` | `scripts/check_exe_i18n.py` | 同上 |

代替项只覆盖本轮这 5 份源：首 3 字节都是 `EF BB BF`。exe 字符串扫描见 §2，不是那支缺失脚本的输出。

`VCL/DeepBase.VCL.HB.Waterfall.dcu` 的 mtime 是 2026-11-17 22:50:59，不是本轮 `-N0` 产物。本轮没有删它。

## §4 仍请主控看的边界

1. 两份 VCL 实现是开工前的未提交差异。本轮没有经另一次书面基线确认就在其上跑测试。没有回滚，也没有把它们改写成另一套。
2. 代码与报告都还在工作树，未入库。
3. `AddCard` 的删除另单，本轮未做。
4. Structure / Inspector / Settings 的注销未做。
5. 真实桌面点击不在本单范围。
6. 200 张卡片那例 27.7 秒通过。没有为它改实现。

## §5 收官增补（2026-11-19，闭合 O2）

主控审核报告 `20261118-…-主控审核报告.md` 列 O1–O5 五项 OPEN。本增补只闭合执行人权限内的 **O2（守卫脚本缺失 → NOT_VERIFIED 第 1 项）**；O1/O3/O4/O5 归属见 §5.3，保持 OPEN，不自报 PASS、不签 ACCEPTED、不入库。

### §5.1 O2 闭合：具名守卫脚本落位并实跑

工单 §6.4 点名的两支脚本此前全仓不存在（磁盘/文本引用/git 历史三查均空，原报告 §3 以首三字节与 exe 字符串扫描替代）。本增补按 Gate 0 落位于 `Scripts/`（AGENTS.md Layout 白名单条目，未被忽略）：

| 脚本 | sha256 | 作用 |
|---|---|---|
| `Scripts/check_pas_bom.py` | `ee1971d323cb5a0e8073a9a8f2b6e33e3740c9744c221179b8fc64a9758c237f` | 编译前守卫：含中文 Delphi 源必须有 UTF-8 BOM；仅对 UTF-8 无 BOM 提供 `--fix`，GBK 等非 UTF-8 报人工转码，不自动改写 |
| `Scripts/check_exe_i18n.py` | `8b4043a674adfc8b033e2285d52e6f3cee821bf3be48573c3e31d9af3c0d0fcc` | 编译后守卫：期望中文串的 UTF-16LE 正向命中 + 其 GBK mojibake 形态缺席，双判据 |

`check_exe_i18n.py` 最初版本用裸字节扫 `FD FF` 报 U+FFFD，在 7,197,184 B 的 EXE 上命中 20 处；逐处反查确认全部是 x64 `call rel32` 指令负偏移 (`e8 ?? ?? fd ff`) 的代码段字节，属必然误报，已废弃该判据并改为上述双向断言。负向自测（构造只含 mojibake「褰撳墠」不含正确串「当前」的样本）返回 EXIT=1，证明守卫能真实抓到 BOM 丢失型乱码，不是恒绿桩。

正式实跑原始输出（Python 3.13.15）：

| 门禁 | 原始输出 | EXIT | 时刻 |
|---|---|---|---|
| BOM 守卫（5 份交付源） | `ci-logs/WO-20261117-DeepBase-Waterfall-ShellProvider-Contract/gate-bom-stdout.log`（stderr 0 B） | 0（FILES=5 BAD=0 FIX=False） | 2026-11-19 10:16:49–10:16:50 +0800 |
| 乱码守卫（交付 EXE + 10 个期望串） | `ci-logs/WO-20261117-DeepBase-Waterfall-ShellProvider-Contract/gate-i18n-stdout.log`（stderr 0 B） | 0（10 串全 OK，mojibake 全缺席） | 2026-11-19 10:16:50–10:16:51 +0800 |

乱码守卫输入 EXE sha256 `8e2959e015755fc7f284cdcd95865d81457c294145cd88373a73aef668681cab`，与 §2 及主控复核值一致。NOT_VERIFIED 第 1 项（正式 BOM/乱码门禁原始输出）由此闭合。

### §5.2 交付独立复跑复核

用证据目录既有交付 EXE 重跑（绝对路径 `--xmlfile`，相对路径会触发 DUnitX `EInOutError: Unable to create directory`，首次尝试 EXIT=2 未产 XML，改绝对路径后正常）：

| 项 | 值 |
|---|---|
| 命令 | `Test.WO20261117.WaterfallShell.exe --xmlfile:<绝对路径>/results-recheck.xml --exitbehavior:Continue` |
| EXIT | 0 |
| stdout | `ci-logs/WO-20261117-DeepBase-Waterfall-ShellProvider-Contract/recheck-test.stdout`：Found 12 / Ignored 0 / Passed 12 / Failed 0 / Errored 0 / Leaked 0 |
| XML | `results-recheck.xml` 3,410 B，sha256 `cece1463a5384166b59181dbd3fec91a487461e711c47819bae1c9314f8a8925`，12 `<test-case>` 全 `Success` |

全部关键哈希复算与 §0/§1/§2 登记值逐位一致：两份 VCL 实现 `965d9ea4…` / `0c396939…`，三份测试 `8eed5f66…` / `9d4cd59f…` / `4a373449…`，交付 EXE `8e2959e0…`，原 `results.xml` `ea43e295…`。200 卡用例本次 39.391 s（原 27.729 s），波动属既有 O4，仅判功能正确。

### §5.3 剩余 OPEN 归属（不越权处置）

| 项 | 状态 | 归属与理由 |
|---|---|---|
| O1 未签收实现基线 | **保留 OPEN** | 两份 VCL 实现是开工前未提交差异；逐段实现审阅与基线裁定属主控职权，执行人不自行签收。原报告 §0/§4 已如实披露，未回滚未改写 |
| O2 守卫脚本缺失 | **已闭合** | 见 §5.1 |
| O3 未入库 | **保留 OPEN** | 入库/合入须主控授权；本增补新增两支脚本与证据均留在工作树，未提交。工作树当前 `dirty` 混杂多单在制品，入库须主控指定 pathspec |
| O4 性能规模 | **保留 OPEN** | 200 卡用例仅判功能；真实规模性能主控已明确另单 |
| O5 局部能力 | **保留 OPEN** | 仅 MainView Provider 注销；Structure/Inspector/Settings 主控已明确另单 |
| NOT_VERIFIED #2 干净/已签收基线复跑 | **保留** | 依赖 O1 闭合，属主控职权 |
| NOT_VERIFIED #3 真实桌面点击 | **保留** | 工单 §7 明示不在本单范围 |
| NOT_VERIFIED #4 生产级性能 | **保留** | 同 O4，另单 |

### §5.4 结论

工单 §9 完成定义中「全部验收证据可独立复跑，not_verified 清单闭合或明确移交」——执行人权限内的 O2 已闭合、交付已独立复跑一致，其余 not_verified 已逐条明确归属（主控职权或另单）。WP1/WP2 功能判据、冻结 BPL 轨道未启用维持原报告结论不变。**报告状态仍为 `OPEN`（`ACCEPTED_WITH_OPEN` 由主控裁定），不自报 PASS、不签 ACCEPTED、不申请发布、不入库。**

本增补结束时间：2026-11-19T10:18:22+08:00
仓库根：D:\_Progs\02Business\DeepBase
