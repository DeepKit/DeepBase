# WO-20261019-HB-UISHELL-001 R4 续办 开发乙请求审核报告

- **工单编号**: `WO-20261019-HB-UISHELL-001`（续办入口 `WO-20261022-HB-乙-UISHELL-R4续办执行单`）
- **阶段**: R4（§17.3 A–H 一次性整包返修）
- **开发角色**: 开发乙（界面公共承载底座）
- **时间**: 2026-10-23
- **工作区**: `D:\_Progs\02Business\DeepBase`
- **证据根**: `ci-logs/WO-20261019-HB-UISHELL-001/r4-20261023/`
- **状态流转**: `P5_REQUEST_CHANGES_R4` → **`R4_COMPLETED_EXCEPT_E / AWAIT_SUPERVISOR_REVIEW`**（R4-E 被本机工具链阻塞，必需债务未清，本单不自报 CLOSE）

---

## 一、终态实测（收尾前重跑，非自判 PASS）

所有数字来自收尾前在**仓库外** scratch（`%LOCALAPPDATA%\Temp`）重跑的直接退出码与原始日志，归档于证据根。仓库内 scratch 会因 IDE/git/索引器对跨进程状态后端独占临时文件的句柄争用产生 P1-05 磁盘族假红（见 §四.3），故官方测量一律仓库外执行、跑完拷回归档。

### 1. 探针全量（`HB.UIShellProbe.exe`，Release Win32，Delphi RTL 37.0）

| 轮次 | 命令 | TOTAL | FAIL | EXIT |
|---|---|---|---|---|
| 官方基线 | `--slowframe-ms=0` | 232 | **2** | 2 |
| 慢帧变异 | `--slowframe-ms=25` | 232 | **3** | 3 |

两条 FAIL 即**原始红，未抹除、未抬目标、未重生成基线、未筛选分母**：

| 判据 | 口径 | 实测（基线轮） |
|---|---|---|
| `P2-03-07` 20k 行 / 28 DIP 列表 1000 帧滚动 | input→presented p95 ≤ 16.7ms | p95 **63.72** ms（p50 31.43 / p99 95.05 / max 126.37；产品 work p95 29.70，合成等待 p95 48.93） |
| `P3-11-06` 10k 行虚拟表格 1000 帧滚动 | input→presented p95 ≤ 16.7ms | p95 **62.79** ms（p50 31.30 / p99 64.10 / max 116.78；产品 work p95 6.27，合成等待 p95 58.99） |

p95 在「输入动作→桌面合成器呈现（DwmFlush 返回）」口径下为红；产品 work 与合成等待按 SSOT 分列，不以 work 或 Paint 偷换端到端红，不宣称未测得的硬件 FPS。

### 2. 审计套件（10 入口，合计 **138** 项断言，**全部 FAIL=0，全部 EXIT=0**）

| 入口 | 模式 | TOTAL | FAIL | EXIT |
|---|---|---|---|---|
| `UIShell.R3Audit.exe` | provider | 24 | 0 | 0 |
| | editor | 28 | 0 | 0 |
| | focus | 6 | 0 | 0 |
| | state | 20 | 0 | 0 |
| | pagehost | 7 | 0 | 0 |
| | **command** | **23** | 0 | 0 |
| | dualproc | 12 | 0 | 0 |
| `UIShell.P1Audit.exe` | — | 9 | 0 | 0 |
| `UIShell.R1BoundaryAudit.exe` | — | 5 | 0 | 0 |
| `UIShell.R4DesktopChoiceAudit.exe` | — | 4 | 0 | 0 |

command 模式由本轮 20 → **23**：新增 C21/C22/C23（R4-C 注册身份真实正反例，见 §三）。

---

## 二、R4 A–H 逐项对应与判据

| 项 | 实施落点 | 终态夹具与实测 |
|---|---|---|
| **R4-A** 编辑事务与输入生命周期 / US-11 | `VCL/DeepBase.VCL.HB.Grid.pas`（唯一领域提交门；`WM_KEYUP` 转发修正 `LPARAM(Int32($C0000001))` 消除 ERangeError）、原生 `TEdit` 就地编辑复用 | `editor` 28/0、`focus` 6/0，EXIT=0。接受/拒绝/取消、只读列、旧/新值、未保存草稿归属、Enter/Escape、鼠标切格、焦点转移、行/列变化、同格重走同一公开规则；`EM_GETSEL` 读到原生光标；不以外部 UIA 通过代替普通编辑路径 |
| **R4-B** 稳定身份与执行范围 / US-08 | `THbScopeKey` 结构身份与集合键统一无歧义编码（不靠禁止合法分隔字符的局部补丁）；选择管理接线按对象 ID 不按行号 | 探针 `P2-08` 族全绿：勾选/取消/范围快照 `ContainsKey` 互不串扰，返回数组改动不回写内部，`TotalSelectedCount`/`HiddenSelectedCount` 随真实控件状态 |
| **R4-C** 唯一命令执行门 / US-09 | `Core/DeepBase.HB.Command.Router.pas`：`RegistrationId` 注册身份 + `BindingStillCurrent`（锁内只读核对）+ `ExecuteBinding`（`CanExecute` 在锁外调用，随后、`Execute` 之前再核身份） | `command` 23/0，EXIT=0。**C21/C22/C23 为本轮新增真实正反例**（§三）；保留 C01–C13（作用域/IME/编辑器优先/冲突/代次/锁外回调） |
| **R4-D** 可见性能与有效测量 / US-03、05、11 | `HB.UIShellProbe.dpr` 显式输出根 + 可见帧测量 + `--slowframe-ms` 注入 | 基线 FAIL=2 / 变异 FAIL=3（§四）；冷恢复 200 键 4ms（≤50ms）；工作集 before 20.04→after 20.30、peak 22.27MB（list），grid peak 23.52MB；首帧 ≤300ms；1000 帧 CSV 未筛选（virtuallist 单文件 3026 个原始逐帧样本） |
| **R4-E** 提交依赖与运行包交付 / US-12 | — | **BLOCKED**（§五）：本机 Win64 工具链三重阻塞，官方包门禁 `Scripts/build_packages_win64.ps1` 无法运行 |
| **R4-F** UIA、主题与原契约余项 | `VCL/DeepBase.VCL.HB.Accessibility.pas`、`Core/DeepBase.HB.State.Storage.pas`、`Persistence/...FileJson.pas` | `provider` 24/0（只读声明→`$80070005`、越界→`$80070057`、销毁后→`$80040201`、重导出可调用）；`state` 20/0、`pagehost` 7/0；`dualproc` 12/0（两个真实 OS 进程 `CreateProcessW`+`GetExitCodeProcess`：跨进程可见/共享 revision、opId 去重不重复推进、只读发布失败回执、锁超时后重试 Committed、旧 epoch 暂存增量 Conflict 丢弃不复活） |
| **R4-G** 运行入口与质量门禁 | `UIShell.R4DesktopChoiceAudit.dpr`（`GetThreadDesktop(GetCurrentThreadId)` 真实 OS 读回）；`UIShell.R3Audit.dpr` `TClipboardGuard` | `desktop-choice` 4/0：D00 子进程 OS 读回 desktop=Default（请求值不作证据）、D01 不存在桌面→无可用子进程（`child-nonzero-exit` win32=1813，负对照）、D02 子进程在目标桌面 create+show、D03 父进程同路读回。剪贴板：恢复原内容、不覆盖用户并发新复制、只记录格式/恢复元数据不归档正文；不向前台注入 SendInput、不改全局 IME；零断言/构建失败/原生异常/超时/断言失败分开记录，首败保留 |
| **R4-H** 一次性复核与回写 | 本报告 + 原工单 §17.7 回写 + 精确提交 | 独立树重跑探针 232 与 R3 七模式 + P1/R1Boundary/desktop-choice，保存直接退出码、源码/编译器/EXE 哈希、全部轮次；40 红与 300 秒事项原始定义保留 |

---

## 三、R4-C 注册身份门：本轮补的真实正反例（不以属性相等冒充证明）

续办单点名：「检查回调内同源同 ID 注销/重注册是否有可区分的注册身份，不以属性相等自动证明旧绑定仍有效；以真实正反例裁定」。

**实现**（`Core/DeepBase.HB.Command.Router.pas`）：每次 `RegisterCommandSource` 自增 `FNextRegistrationId` 并写入该次注册；同源、同 ID、同 caption/verb/scope/priority 的重新登记也拿到**新的 RegistrationId**。`ExecuteBinding` 在锁外调用 `Source.CanExecute`（外部回调可重入注册锁），返回后、`Source.Execute` 之前调用 `BindingStillCurrent`，按 `Current.RegistrationId = ABinding.RegistrationId` 判定——属性相等不作为旧绑定仍有效的证据。

**本轮新增夹具**（`UIShell.R3Audit.dpr` command 模式，给 `TFixtureSource` 加 `OnCanExecute` 钩子，在 `CanExecute` 内重入路由器）：

| 判据 | 场景 | 实测 | 裁定 |
|---|---|---|---|
| **C21**（负） | `CanExecute` 回调内对**同源同 ID 同属性**重新登记 | `reentered=True dispatched=False executes=0` | 旧快照因 RegistrationId 变化判失效，**Execute 未触发** |
| **C22**（负） | `CanExecute` 回调内**注销**该 ID | `unregistered=True dispatched=False executes=0` | 绑定已不存在，无陈旧执行 |
| **C23**（正） | `CanExecute` 回调内只改动**无关 ID**，当前绑定合法 | `touchedOther=True dispatched=True executes=1` | 合法当前绑定**照常执行**，证明身份门不是一律拦截 |

C12 仅证明回调期间注册锁未被持有（跨线程读完成）；C21/C22/C23 才真正裁定「陈旧快照不得执行、合法绑定不被误杀」。三条均绿，command 模式 23/0。

---

## 四、R4-D 测量可证伪性与红记录（唯一证据源 `evidence/r4d-slowframe-mutation/`）

### 1. 慢帧注入变异（同一 EXE，仅 `--slowframe-ms` 不同）

| 指标（virtuallist / P2-03-07） | baseline `0` | injected `25` | 差值 |
|---|---|---|---|
| work_min_ms | 13.24 | 38.21 | +24.97 |
| work_p50_ms | 17.54 | 40.50 | +22.96 |
| work_p95_ms | 34.70 | 52.50 | +17.80 |
| total_p50_ms | 32.00 | 62.63 | +30.63 |

| 指标（datagrid / P3-11-06） | baseline | injected | 差值 |
|---|---|---|---|
| work_p95_ms | 7.65 | 32.00 | +24.35 |
| total_p95_ms | 63.15 | 94.74 | +31.59 |
| paints / frames | 1000 / 1000 | **792 / 1000** | 掉帧 |

注入 +25ms/帧 → 实测 work 各分位上升 ≈ +25ms；FAIL 由 2 → 3，原本 PASS 的结构断言 **P3-11-06b（paints==frames）在负载下翻红**。证明断言可证伪、harness 非常绿。两条原始红在 baseline 与 injected 均保留。JSON 含 `work_unfiltered`/`presentation_unfiltered` 原始逐帧数组，未过滤。全程 `window_topmost=true`、`foreground_stolen=false`、`dwmFlush=true`（可见但不抢焦点）。

### 2. 冷恢复 / 工作集

冷恢复 200 键（磁盘 Load + BulkRestore）ok=True、4ms（≤50ms）；工作集 before 20.04→after 20.30、peak 22.27MB（list），grid peak 23.52MB；P2-03-06/06b/06c 首帧 ≤300ms。

### 3. 环境发现：scratch 必须仓库外（否则 P1-05 磁盘族假红）

同一 EXE、同一 `--slowframe-ms=0`：scratch 在仓库内 `ci-logs/...` → FAIL=10（P1-05 磁盘持久化族全红，`state_*.json` 未写出仅留 0 字节 `.lock`）；scratch 在仓库外 Temp → FAIL=2（仅两条原始红，P1-05 全绿，冷恢复 4ms）。根因：`THbFileDisplayStateBackend.PublishSnapshotUnlocked`（`Persistence/DeepBase.Persistence.HB.DisplayState.FileJson.pas:324`）用 `TFileStream(fmCreate or fmShareExclusive)` 写 `.tmp` 再 `MoveFileExW/ReplaceFileW` 落盘；仓库目录被实时扫描产生句柄争用 → TEMP_WRITE_FAILED/MOVE_FAILED → Commit 非 csCommitted。**非代码回归、非原始红，是 scratch 置于受监视仓库目录内的环境伪影。** 仓库内 FAIL=10 那次保留在 `run/r4d-slowframe/baseline/` 作复现证据，不作官方基线。

---

## 五、R4-E 阻塞：本机 Win64 工具链三重事实（唯一证据源 `evidence/r4e-win64-blocker/`）

用户指令「D13 已是正式版，直接用 dcc64 编译，路径 `D:\Program Files (x86)\Embarcadero\Studio\37.0\bin\dcc64.exe`」——**该前提在本机不成立**，逐条实测：

1. **许可态 = UNLICENSED/Trial**：`cglm.ini` ProductId=8224 SkuId=0，`[Embarcadero Serial Numbers]` 空，`SLIPFile=` 空，License 目录空，无 Studio `.slip`。`dcc64.exe -B`、`dcc32.exe -B`、`dcc64.exe -h` 一律回 `This version of the product does not support command line compiling.`（exit 0、无 exe）。命令行编译被许可拒绝，非我可修。
2. **安装布局非标准 + 无提权**：真实安装 `C:\Program Files (x86)\Embarcadero\Studio\37.0`（symlink）→ `D:\Program Files\Embarcadero\Studio\13.2`。`dcc64.exe` 在 `bin64\dcc64.exe`，而 `CodeGear.Delphi.Targets(434)` 的 `<DCC>` 任务与官方门禁 `Scripts/build_packages_win64.ps1:21` 都要求 `$(BDS)\bin\dcc64.exe` → msbuild 报 `MSB6004`。`bin\`/`bin64\` 非提权不可写（`whoami=fuyi.it`，token 无 High-Mandatory-Level；`cp bin64\dcc64.exe bin\` → Permission denied），无法修复布局。
3. **用户所述路径为近空目录**：`D:\Program Files (x86)\Embarcadero\Studio\37.0\bin\dcc64.exe` 不存在，该处仅 `cglm.ini` + 2 个 Path txt。

**可用路径**：IDE 许可构建 `bds.exe -b`（Win32）正常——它把 `bin\dcc32.exe` 作为持许可子进程调起，本轮 R3Audit 即由此重建（`Success`，15.5s）。`bds -b` Win64 因 `<DCC>` 找不到 `bin\dcc64.exe` 而无 `.err`/无 log/无 exe（IDE headless 吞错）。

**结论**：官方 Win64 包门禁与「干净独立树强制构建 Probe/新旧 Gallery + 公开包消费样例验证无重复单元/循环依赖」在本机**无法执行**。需老板择一解阻（详见证据 `00-FINDINGS-win64-toolchain-blocker.md` §7）：
- **A**：注册真实正式 D13 许可（serial/SLIP）并修复安装使 `dcc64.exe` 位于 `bin\dcc64.exe` → 官方门禁可跑；
- **B**：授予管理员提权将 `bin64\dcc64.exe` 复制到 `bin\dcc64.exe` → 可尝试 `bds -b` Win64（IDE 许可路径，类比可用的 Win32），无需命令行许可；
- **C**：若别处存在真实正式安装，指向它。

R4-E 为**必需债务，未清，本单不 CLOSE**。13 件包归属清单的 Core 契约/Persistence 后端/VCL 承载单一拥有原则落位与公开包消费验证，待 Win64 工具链解阻后补。

---

## 六、门禁纪律遵守情况（据实）

- **修复先写可证伪测试**：R4-C 先加 C21/C22/C23 真实正反例再裁定；R4-D 以 A/B 慢帧变异证明 harness 会红。
- **不抢焦点 / 不改全局 IME / 不覆盖用户剪贴板**：探针 `window_topmost=true`+`SW_SHOWNOACTIVATE`、`foreground_stolen=false`；剪贴板守卫恢复原内容、只记录格式/恢复元数据；不向前台注入 SendInput。
- **原红不抹除**：P2-03-07 / P3-11-06 两条 16.7ms 端到端红保留，未抬目标、未重生成基线、未筛选分母。
- **零断言/异常/超时分开记录，首败保留**：各入口独立目录、独立 `.log/.stderr.log/.exit`，直接退出码逐条归档。
- **精确提交、不 push、不夹带 JUDGE/AXIS**：见 §八提交清单。

---

## 七、保留债务与 not_verified（必需债务未清，不自报 CLOSE）

1. **R4-E Win64 官方包构建与消费**：BLOCKED（许可 + 布局 + 提权三重），§五。
2. **两条原始性能红**：P2-03-07（列表 input→presented p95 63.72ms）、P3-11-06（表格 62.79ms）> 16.7ms，保留为红。
3. **真实 TIP/TSF 组合输入**：not_verified（不向前台注入 SendInput，物理 Ctrl+A 等和弦不可在夹具内伪造；已以原生选区原语 + 路由不窃取 + WM_CHAR 中文码点转交覆盖工程口径，不扩称完整输入法生命周期已验）。
4. **混合 DPI / 多屏 / 系统高对比、完整跨进程故障与真实断电**：部分覆盖（dualproc 12/0 为两真实进程协同 + 锁超时 + 旧 epoch 丢弃），混合 DPI/高对比与真实断电仍 not_verified。
5. **未结束全量**：上轮 300 秒 TIMEOUT 事项原始定义保留，本轮不以限定跑代签完整 DUnitX 全量。
6. **AXIS 生产装配**：乙不写 AXIS 私有宿主；按具体 US 公开版本与证据交 AXIS 消费，回执只进原工单；单项可消费 ≠ 全单或产品已验收。

---

## 八、哈希与提交清单

### EXE（`build/out/`）

| 文件 | SHA256 |
|---|---|
| HB.UIShellProbe.exe | `4cf1ef41820994c8d4b7c777a1d0165fb2570459564e037c3784c9bcbe048a03` |
| UIShell.R3Audit.exe（本轮重建，含 C21/C22/C23） | `6e7e164fd7ec1287c5302471dc84a79c5515040877b4a0dc17a2e343385d1a7c` |
| UIShell.P1Audit.exe | `553dbba535a64778b745b65b5b8454873e8087d4108250a9a78041f58d878bff` |
| UIShell.R1BoundaryAudit.exe | `92df83b5c15358fbad13ed4bcb964c06d99fb31473aefffc9836eda4638806b3` |
| UIShell.R4DesktopChoiceAudit.exe | `b0e7685e68f06772d443f42bf7002378552bc89d521981913d94abfff20cbf3e` |
| HB.UIShellGallery.exe | `43ba1ecd075704419fb63d87d881411e06bd7984d3999fec881b990ef621bc7e` |
| hbtheme_gallery.exe | `5d2b455c025a90a99e565778604a0247b532b0c6078e229afa81024f5489abfc` |

### 源码 / 包

| 文件 | SHA256 |
|---|---|
| VCL/DeepBase.VCL.HB.Grid.pas | `ee4a65b258748c290824b597ef6063b7bab85c7632d93eb3951755687665f45c` |
| VCL/DeepBase.VCL.HB.VirtualList.pas | `9471870c8ec6b9642879d36d90a49b14c8c35c25c5f92783a7f9012a1c513439` |
| Core/DeepBase.HB.State.Storage.pas | `4b8cabc2e421c0af6ab3bfa616116817ee2cbe4ddade01f38a7dc5bee7e08bf7` |
| Core/DeepBase.HB.Command.Router.pas | `c19cf1be20e595d1040654389bc8c363b9327390c43599094bf9203cbb202a19` |
| Persistence/DeepBase.Persistence.HB.DisplayState.FileJson.pas | `e8598d7aa0f0a9384e7f6a628f9c5d7c94db5cb5071ceddfd69dcb3d30a94f05` |
| Tests/Probes/HB-UIShellProbe/HB.UIShellProbe.dpr | `94de2850e941a7e1e5be8e30bc5a300d789582bd1ace7c56485df3d1f4a19fc5` |
| Tests/Probes/HB-UIShellProbe/UIShell.R3Audit.dpr（本轮编辑） | `89691e873f00de649b806ec0b540a7bbd654b2460f402678f25b7ef9731b4907` |
| Tests/Probes/HB-UIShellProbe/UIShell.R4DesktopChoiceAudit.dpr | `0462c6d87f12c0c3ce6080555ffdb58a81ee7aa6e0603d6f0f8a0cb56c413c8e` |
| DeepBaseCore.dpk | `5b17b25e73e71a07750dde819e7aaaf5aed9f00151085d1e0769476d3a50fc43` |
| DeepBasePersistence.dpk | `1d9d05aca5feb1e3b644552e2a2b809dec0272b2630484eaf1f5b3a8c15452e3` |
| DeepBaseVCL.dpk | `b4445784442616c7e0e8c7283ff099d618bc8965e0b4f57453e7e03980e5d674` |

编译器：Delphi RTL 37.0（Studio 37.0 / 13.2），Win32 经 `bds.exe -b`（IDE 许可）；`bds.exe` SHA256 `8c21c26ea2b388be541a017828b64f80a9379896b5db3dcab923cee83fd10e30`（今日 07:11 替换，与 `bds.exe.bak` `76996c15bef67dcd25fbbff7fc6aa028f789f666bbf5316b7442f448241cd16c` 不同）。

### 提交范围（精确，不 push，不夹带 JUDGE/AXIS）

本单完整依赖：R4-C 路由身份门与审计正反例（`Core/DeepBase.HB.Command.Router.pas`、`Tests/Probes/HB-UIShellProbe/UIShell.R3Audit.dpr`）、在途保留修复（Grid/VirtualList/State.Storage/FileJson/探针 dpr/桌面选择审计）、三个 `.dpk` 包归属、本报告、原工单 §17.7 回写、`ci-logs/.../r4-20261023/` 证据。不含 JUDGE/AXIS 文件，不含他线改动。

---

## 九、证据索引（唯一源，不复述数据）

- 探针终态：`run/probe-r4d-normal/`（console.log `TOTAL=232 FAIL=2`、exit.txt `EXIT=2`）
- 慢帧变异：`evidence/r4d-slowframe-mutation/`（`00-FINDINGS-r4d.md` + `baseline-slowframe0/` + `inject-slowframe25/`）
- 审计终态：`evidence/r4fg-audits-terminal/`（10 入口 `.log/.stderr.log/.exit`，全 EXIT=0）
- R4-E 阻塞：`evidence/r4e-win64-blocker/`（`00-FINDINGS-win64-toolchain-blocker.md` + 许可/msbuild/bds 对照 log）
- 重建脚本：`build/build_remaining.sh`、`run/run_audits_outside.sh`、`run/run_slowframe.sh`

---

**结束时间（UTC）**: 2026-10-23T00:41:00Z
**结束时间（本地）**: 2026-10-23 08:41:00
**提交**: `a91e97150f40318f40f3d4a6e764114c1b77c653`（master，本地，未 push）
