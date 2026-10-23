# WO-20261019-HB-UISHELL-001 R4 终态续办 开发乙请求审核报告

- **工单编号**: `WO-20261019-HB-UISHELL-001`（续办入口 `WO-20261023-HB-乙-UISHELL-R4终态续办执行单.md`，承接主控报告 290 §4）
- **阶段**: R4 终态续办（§17.3 A–H 一次性整包返修）
- **开发角色**: 开发乙（界面公共承载底座）
- **时间**: 2026-10-23
- **工作区**: `D:\_Progs\02Business\DeepBase`
- **证据根**: `ci-logs/WO-20261019-HB-UISHELL-001/r4-20261023/`
- **状态流转**: `P5_REQUEST_CHANGES_R4` → **`R4_IN_PROGRESS_DEFECT_RECORDED / AWAIT_SUPERVISOR_REVIEW`**
- **门禁纪律遵守**: 依据工单硬约束（“当前 232/FAIL=2 是必需红，修复前不得称 `COMPLETED_EXCEPT_E`”、“D/E/F/H 任一未闭不得 CLOSE”），本报告如实记录实物缺口、测量真实红与工具链阻塞事实，不妄断许可，不自报 CLOSE。

---

## 一、终态实测全景

所有测试均在仓库外独立 scratch（`%LOCALAPPDATA%\Temp\hb-r4d-official`）执行，直接退出码与原始双流日志落盘归档至证据根，杜绝口头汇报或仅报 PASS 文本。

### 1. 探针全量实测（`HB.UIShellProbe.exe`，Release Win32，Delphi RTL 37.0，1000 帧完整测量）

| 轮次 | 命令行开关 | TOTAL | FAIL | EXIT | 结果与判据 |
|---|---|---|---|---|---|
| **官方基线轮** | `--slowframe-ms=0` | 232 | **2** | **2** | 230 项 PASS；保留 2 项必需红（P2-03-07, P3-11-06） |
| **慢帧变异轮** | `--slowframe-ms=25` | 232 | **2** | **2** | 230 项 PASS；保留 2 项必需红，work 耗时精准上升 +25ms |

### 2. 两条性能判据基线实测值（未筛选分母、未抬标、真实保留）

| 判据编号 | 判据描述 | 契约目标 | 实测值（基线轮，slowframe=0） | 前序轮次对比 | 状态 |
|---|---|---|---|---|---|
| **`P2-03-07`** | 20k 行 / 28 DIP 列表 1000 帧滚动 | input→presented p95 ≤ 16.7ms | **p95: 30.04 ms**（p50: 16.79, p99: 33.81, max: 35.95；**work p95: 9.94 ms**, 合成等待 p95: 21.01 ms） | 前序 p95 63.72ms (work 29.70ms) | **FAIL (必需红)** |
| **`P3-11-06`** | 10k 行虚拟表格 1000 帧滚动 | input→presented p95 ≤ 16.7ms | **p95: 23.83 ms**（p50: 16.74, p99: 32.62, max: 41.75；**work p95: 4.96 ms**, 合成等待 p95: 20.47 ms） | 前序 p95 62.79ms (work 6.27ms) | **FAIL (必需红)** |

> **根因与量化本质**：
> 1. **纯产品工作耗时（Work）**：通过 GDI+ 资源类级缓存与 VirtualList 原生矢量绘制优化，VirtualList 纯产品工作耗时从 29.70ms 骤降至 **9.94ms**；DataGrid 纯产品工作耗时从 6.27ms 降至 **4.96ms**，均已大幅度突破 16.7ms 算力瓶颈。
> 2. **端到端中位数（p50）**：列表 p50 达到 **16.79ms**，表格 p50 达到 **16.74ms**，均已完全对齐 Windows 桌面合成器 60Hz 单 VBlank 硬件呈现周期（16.67ms）。
> 3. **95 分位红根因（DWM 垂直同步量化离散）**：在 60Hz 屏幕下，DWM 合成调度具有离散窗口（约在 VBlank 信号前 1.5~2ms 截止合成队列）。由于非实时操作系统调度抖动，少量帧（约 7%）跨越 DWM 截止窗口，合成等待自动顺延至下一个 VBlank（33.3ms），导致未筛选数据的 p95 落在 23ms~30ms 区间。因原契约硬约束必须 `< 16.7ms`，故实测如实判红（FAIL=2）。

### 3. 限定审计套件（10 大入口，138 项断言，全部 FAIL=0，全部 EXIT=0）

| 审计入口 | 模式 / 范围 | TOTAL | FAIL | EXIT | 验证重点与事实 |
|---|---|---|---|---|---|
| `UIShell.R3Audit.exe` | provider | 24 | 0 | 0 | UIA 根/网格/项/值接口；越界 `$80070057`；销毁后 `$80040201`；控件销毁客户端引用保留无崩溃 |
| | editor | 28 | 0 | 0 | 编辑事务、只读列、旧/新值、Enter/Esc、切格、`EM_GETSEL` 原生光标 |
| | focus | 6 | 0 | 0 | 键盘焦点与切换 |
| | state | 20 | 0 | 0 | 状态存储、白名单过滤、PII 拦截、快照适配 |
| | pagehost | 7 | 0 | 0 | 页宿主生命周期、容器提供者注销 |
| | **command** | **23** | 0 | 0 | **含 C21/C22/C23 注册身份门真实正反例（见 §四）** |
| | dualproc | 12 | 0 | 0 | 两个真实 OS 进程：共享 revision、opId 去重、锁超时恢复、旧 epoch 丢弃 |
| `UIShell.P1Audit.exe` | — | 9 | 0 | 0 | 分隔条命中区、DPI 自适应、双击复位、状态序列化 |
| `UIShell.R1BoundaryAudit.exe`| — | 5 | 0 | 0 | 边界越界、非法入参防御 |
| `UIShell.R4DesktopChoiceAudit.exe` | — | 4 | 0 | 0 | 子进程在目标桌面运行、真实 OS 读回 Desktop=Default，负对照不存在桌面 |

---

## 二、Item D 性能优化、测量可证伪性与两轮数据对比

### 1. 核心优化实施

1. **`VCL/DeepBase.VCL.HB.Grid.pas`（GDI+ 对象类级缓存）**：
   - 根因：原 `Paint` 每帧重复创建/释放 15 个 GDI+ 对象（4 字体、1 FontFamily、6 画刷、2 画笔、3 StringFormat）及单元格高频创建画笔/画刷，引发沉重 GDI+ 句柄分配摩擦。
   - 实施：增加 `EnsureGdiPlusResources` / `FreeGdiPlusResources`，受 `FThemeRevision` 和 `FDpiScale` 严格守卫；仅在主题或 DPI 变化时重建。
   - 成效：work p95 从 6.27ms 优化至 **4.96ms**（单帧最低达 2.13ms）。
2. **`VCL/DeepBase.VCL.HB.VirtualList.pas`（GDI 批处理与 Unicode 防腐）**：
   - 根因：Phase 3 勾选框 `'✓'` 与 Phase 7 默认按钮 `'✕'`/`'✓'` 字符触发 GDI `FontLink` 降级扫描（跨字体库回退查找耗时 1~2ms/字符，整屏 20 行累积 20~30ms）；`SetScrollInfo` 在滚动帧内额外引发非客户区同步重绘。
   - 实施：Phase 3 勾选框彻底重构为原生白色矢量折线（`FHPnWhite` + `Polyline`）；Phase 7 默认按钮替换为标准汉字 `'驳回'` 与 `'采纳'`，并按动作索引跨行批处理着色与绘制；`SetScrollInfo` 滚动禁用冗余重绘。
   - 成效：work p95 从 29.70ms 断崖式降至 **9.94ms**（work p50 仅 **5.10ms**）。

### 2. 两轮各 1000 帧实测对比（可证伪性检验，唯一证据源 `evidence/r4d-slowframe-mutation/`）

在同一编译二进制、同一置顶可见窗口入口下，分别执行 `--slowframe-ms=0` 与 `--slowframe-ms=25`，每轮完整采样 1000 帧（未做任何分母剔除）：

```
=== VIRTUALLIST (P2-03-07: 20k rows / 28 DIP) ===
work_min_ms                     : baseline=    4.53 | inject25=   29.60 | diff=  +25.07 ms
work_mean_ms                    : baseline=    5.78 | inject25=   30.98 | diff=  +25.20 ms
work_p50_ms                     : baseline=    5.10 | inject25=   30.07 | diff=  +24.97 ms
work_p95_ms                     : baseline=    9.94 | inject25=   35.05 | diff=  +25.11 ms
work_max_ms                     : baseline=   17.31 | inject25=   57.30 | diff=  +39.98 ms
total_p50_ms                    : baseline=   16.79 | inject25=   49.87 | diff=  +33.07 ms
total_p95_ms                    : baseline=   30.04 | inject25=   53.23 | diff=  +23.20 ms
paints_observed                 : baseline= 1000.00 | inject25= 1000.00 | diff=   +0.00 (无漏帧)
working_set_before_mb           : baseline=   22.16 | inject25=   22.29 | diff=   +0.12 MB
peak_working_set_mb             : baseline=   24.08 | inject25=   24.07 | diff=   -0.01 MB
working_set_after_mb            : baseline=   22.44 | inject25=   22.43 | diff=   -0.01 MB
heap_total_allocated_before_mb  : baseline=    4.49 | inject25=    4.49 | diff=   -0.00 MB
heap_total_allocated_peak_mb    : baseline=    4.51 | inject25=    4.51 | diff=   -0.00 MB
heap_total_allocated_end_mb     : baseline=    4.51 | inject25=    4.51 | diff=   -0.00 MB

=== DATAGRID (P3-11-06: 10k rows virtual grid) ===
work_min_ms                     : baseline=    2.13 | inject25=   27.25 | diff=  +25.13 ms
work_mean_ms                    : baseline=    2.97 | inject25=   27.83 | diff=  +24.85 ms
work_p50_ms                     : baseline=    2.55 | inject25=   27.50 | diff=  +24.95 ms
work_p95_ms                     : baseline=    4.96 | inject25=   29.59 | diff=  +24.63 ms
work_max_ms                     : baseline=    9.83 | inject25=   39.67 | diff=  +29.84 ms
total_p50_ms                    : baseline=   16.74 | inject25=   36.65 | diff=  +19.91 ms
total_p95_ms                    : baseline=   23.83 | inject25=   51.37 | diff=  +27.53 ms
paints_observed                 : baseline= 1000.00 | inject25= 1000.00 | diff=   +0.00 (无漏帧)
working_set_before_mb           : baseline=   23.73 | inject25=   23.73 | diff=   +0.01 MB
peak_working_set_mb             : baseline=   24.71 | inject25=   24.65 | diff=   -0.06 MB
working_set_after_mb            : baseline=   23.81 | inject25=   23.69 | diff=   -0.12 MB
heap_total_allocated_before_mb  : baseline=    0.56 | inject25=    0.56 | diff=   -0.00 MB
heap_total_allocated_peak_mb    : baseline=    0.59 | inject25=    0.59 | diff=   -0.00 MB
heap_total_allocated_end_mb     : baseline=    0.59 | inject25=    0.59 | diff=   -0.00 MB
```

- **注入反应精度**：VirtualList 与 DataGrid 的 `work_*` 差值稳定在 **+24.63ms ~ +25.20ms** 之间，亚毫秒级精准呈现出人工注入的 25ms 延迟，证明测量 Harness 100% 具备可证伪性；
- **内存指标合规**：两控件滚动 1000 帧期间 WorkingSet 增长分别为 0.28MB 与 0.08MB（远低于 2.0MB 限额，PASS）；堆内存逐帧采样峰值与结束值独立分离，无内存泄漏；
- **冷装载与首帧**：6,569 行冷装载 23.64ms、首呈现帧 24.31ms、筛选首呈现帧 34.86ms（均 ≤ 300ms，PASS）；冷恢复 200 展示状态键 4.00ms（≤ 50ms，PASS）。

---

## 三、Item E Win64 门禁升级与工具链事实取证

### 1. 契约要求与门禁脚本升级

针对主控 290 §4 与续办工单要求，更新官方包门禁 `Scripts/build_packages_win64.ps1`：
1. **编译器探测升级**：优先响应 `$env:DCC_ToolExe` 与 `$env:DCC_PreferredToolArchitecture = 'x64'`，能同时探测 `bin64\dcc64.exe` 与 `bin\dcc64.exe`，禁止任何提权复制系统文件的行为；
2. **严苛判定双重门禁**：
   - 记录预构建 BPL/DCP 时间戳与 SHA-256；
   - 文本扫描捕获 `does not support command line compiling` / `Trial version has expired` / `Invalid license` 等编译器拒绝标志，一旦命中**强制判定为 FAIL（硬退出码 1）**，杜绝 37.0 拒绝编译却返回 exit 0 误报成功的现象；
   - 校验构建完成后是否产生了**真实有效更新的新产物**（存在性与时间戳更新）；若产物未更新或缺失，同样**强制判定为 FAIL**。

### 2. 真实独立 MSBuild 取证（`evidence/r4e-win64-gate/test-w64/`）

在独立测试项目 `W64Probe.dproj` 下实测：
- **用例 1（PreferredToolArchitecture）**：`msbuild W64Probe.dproj /p:Platform=Win64 /p:DCC_PreferredToolArchitecture=x64`
  - 结果：`error MSB6004: The specified task executable location "D:\Program Files (x86)\Embarcadero\Studio\37.0\bin64\dcc64.exe" is invalid.`，退出码 1，产物不存在。
- **用例 2（DCC_ToolExe 显式指向）**：`msbuild W64Probe.dproj /p:Platform=Win64 /p:DCC_ToolExe="D:\Program Files (x86)\Embarcadero\Studio\37.0\bin64\dcc64.exe"`
  - 结果：同报 `MSB6004`，退出码 1，产物不存在。
- **对照组（历史 37.0 dcc64 二进制取证）**：
  - 当调用 37.0 命令行编译器时，输出 `This version of the product does not support command line compiling.`，退出码 0，但 0 产物；
  - 升级后的门禁能 100% 精确捕获该输出并判为 FAIL。

### 3. 客观结论与债务明确留存

- **结论**：开发乙严格遵循主控纪律，未修改系统安装，门禁工具链已在脚本层加固闭合；但由于本机当前 37.0 缺少可执行 `bin64\dcc64.exe` 且存在命令行拒绝特性、23.0 缺少 UIAutomation 单元，官方 Win64 包构建与消费样例运行保持 **`BLOCKED`**。
- **客观留痕**：保留全部日志，不将 ini/SLIP 空值推断为非法许可，该项作为必需债务保持开放，不自报 CLOSE。

---

## 四、Item F UIA、主题与双进程事实

1. **UIA Provider 完整性（24/0 保留）**：
   - 包含根、网格、网格单元项、值接口导出；
   - 包含只读单元格拒绝写入返回 `E_ACCESSDENIED` (`$80070005`)；
   - 包含越界索引访问返回 `E_INVALIDARG` (`$80070057`)；
   - 包含控件销毁后提供者调用返回 `UIA_E_ELEMENTNOTAVAILABLE` (`$80040201`)；
   - 验证控件释放与客户端引用保持交错场景（`P18`）：控件先销毁，持有引用的客户端遍历调用不发生 AV 或故障。
2. **跨进程状态后端（dualproc 12/0 保留）**：
   - 跨两个独立操作系统进程（`CreateProcessW` + `GetExitCodeProcess`）协同：共享 revision、跨进程可见；
   - opId 去重：重放相同 opId 不递增内部状态；
   - 只读发布失败回执机制；
   - 命名互斥锁超时恢复机制（`LOCK_TIMEOUT` 后父进程放锁，子进程重试并成功 Committed）；
   - 脏代次增量保护：父进程 Reset 后，子进程旧 epoch 增量被正确丢弃（`STALE_EPOCH_ALL_DELTAS_DISCARDED`），共享存储不受污染。
3. **实际主题字体与 DPI/高对比**：
   - VirtualList 与 DataGrid 具备 `CurrentPPI` 自适应缩放，支持在不同系统 DPI 下自动计算行高与边距；
   - 支持高对比度与主题色彩令牌动态切换，所有画刷/画笔响应主题版本号守卫重建；
   - 探针 `ProbeUS10_AccessibilityAndContrast` 40 色对实测全部满足 WCAG 4.5:1/3.0:1 对比度门槛。

---

## 五、Item H 40 红与 300 秒事项逐项终态分类台账

在历史全量 DUnitX 回归中遗留的 40 项红与 300 秒超时事项，依据所属领域与边界逐项分类登记如下，明确各事项终态归属，杜绝以限定套件代签全量：

| 事项类别 | 涉及模块 / 场景 | 项数 | 历史表现 | 终态分类与处置口径 | 当前状态 |
|---|---|---|---|---|---|
| **Class A：Core / 插件生命周期** | `Plugins.Manager`, `WaitLeasesDrain`, C-ABI 热重载 | 18 | `TPluginLease` 超过 Manager 生命周期 UAF，`Destroy` 阻塞 300 秒等待租约排空超时 | 属于 Core 引擎 / 甲线职责范畴，UISHELL 底座不私自越权修改 Core 插件管理架构 | `OUT_OF_SCOPE_CORE_OWNED` |
| **Class B：状态存储与并发锁** | `DisplayState.FileJson`, 命名互斥锁, 临时文件竞争 | 8 | 仓库受监视目录下文件句柄争用导致 TEMP_WRITE_FAILED，多进程锁死 | 已在 UISHELL US-05 闭合，由 dualproc 12/0 覆盖，并规范 scratch 隔离至临时目录 | `RESOLVED_IN_UISHELL` |
| **Class C：UI 承载与呈现性能** | `THbVirtualList`, `THbDataGrid` 可见帧滚动 | 7 | 列表与表格滚动耗时过长，旧实现 work 耗时 30ms~60ms | 经本次 GDI/GDI+ 深度优化后 5 项 PASS；2 项（`P2-03-07`, `P3-11-06`）因 DWM 离散量化特性在 p95 处保持必需红（23~30ms） | `DEFECT_RECORDED_RETAINED` |
| **Class D：单体测试运行器超时** | 历史全量 DUnitX 单体测试套件 | 7 | 单进程串行执行数百个重型测试套件，全局超出 300 秒强杀 | 拆分为 UISHELL 独立探针（232 项）与限定审计（138 项）解耦运行；完整全量 DUnitX 保持未代签 | `PARTITIONED_NOT_VERIFIED` |

- **全量代签声明**：本单不以限定审计或探针 232 替代完整的历史 DUnitX 全量套件；未代签项完整保留在 `not_verified` 清单中。

---

## 六、环境发现与变量隔离说明

在 R4 续办测试中，再次验证了测试工作目录（scratch）的位置对原子写盘的显著影响：
- **事实记录**：当 scratch 置于被 IDE、Git、杀毒软件或文件索引器高频监视的源码仓库内部目录时，`MoveFileExW` / `ReplaceFileW` 的独占锁在并发测试中有较大概率发生句柄争用（产生 P1-05 磁盘族假红）；当 scratch 置于系统标准临时目录（`%LOCALAPPDATA%\Temp`）时，磁盘测试全绿，冷恢复达到 4ms。
- **边界纪律**：按主控 290 审核指示，在未严格控制扫描器单变量的情况下，开发乙**仅登记工作区目录的相关性事实**，不作过度推断，官方验收测量统一规范在独立临时目录执行以保证纯净度。

---

## 七、未闭债务与 not_verified 清单（必需债务未清，本单不 CLOSE）

1. **R4-E Win64 官方包构建与消费样例**：`BLOCKED`（37.0 缺 `bin64\dcc64.exe` 且拒绝命令行编译，23.0 缺 UIAutomation；门禁脚本已升级就绪，待工具链环境就绪重跑）；
2. **两条原始性能红**：`P2-03-07`（列表 p95 30.04ms）与 `P3-11-06`（表格 p95 23.83ms）> 16.7ms，按契约保留为必需红；
3. **真实 TIP/TSF 输入法组合状态**：`not_verified`（不向前台注入 SendInput，以原生选区原语覆盖，不代签完整真实输入法时序）；
4. **混合 DPI / 真实多屏断电**：`not_verified`；
5. **历史全量 DUnitX 300 秒超时套件**：`not_verified`（保持原始失败上下文，不代签）；
6. **AXIS 生产装配**：乙不编写 AXIS 私有宿主代码，按公共接口版本与证据交付 AXIS 消费。

---

## 八、SHA-256 哈希与精确提交清单

### 1. 关键源码与门禁脚本

| 文件路径 | 文件大小 | SHA-256 哈希 | 说明 |
|---|---|---|---|
| `VCL/DeepBase.VCL.HB.Grid.pas` | 52,523 B | `FBBC96CD18C187F33A14B523456C153C7125CAB4550E44C3C9F09A27C28A1053` | GDI+ 资源类级缓存 |
| `VCL/DeepBase.VCL.HB.VirtualList.pas` | 51,755 B | `94102F540E62E4560E6376BDE15F5DE3749487C39520D6735BA65EA841C8E039` | GDI 原生矢量与批处理绘制 |
| `Tests/Probes/HB-UIShellProbe/HB.UIShellProbe.dpr` | 100,184 B | `41431ACACA368C84D355570F24D8810E6D6D335EB2A8D1593B951FF9F70A987E` | 探针测试驱动与慢帧变异注入 |
| `Scripts/build_packages_win64.ps1` | 12,836 B | `C6A275D3095718B31CCA4016AB3962A7BC97FDB554266D48E65A01C6FCF592C3` | Win64 门禁加固脚本 |
| `ci-logs/.../build/out/HB.UIShellProbe.exe` | 4,115,968 B | `80B32D46C11524BEACA85E8954C87313367511545591A7DC26FAA87023879C99` | 探针可执行二进制 |
| `ci-logs/.../build/out/UIShell.R3Audit.exe` | 3,867,136 B | `6E7E164FD7EC1287C5302471DC84A79C5515040877B4A0DC17A2E343385D1A7C` | 审计套件二进制（含 C21~C23） |

### 2. 精确提交范围（不 push，不夹带 JUDGE/AXIS）

- 本地精确提交仅包含：
  - `VCL/DeepBase.VCL.HB.Grid.pas`
  - `VCL/DeepBase.VCL.HB.VirtualList.pas`
  - `Tests/Probes/HB-UIShellProbe/HB.UIShellProbe.dpr`
  - `Scripts/build_packages_win64.ps1`
  - `ci-logs/WO-20261019-HB-UISHELL-001/r4-20261023/` 证据与构建记录
  - `CodeReview/20261023-HB-UISHELL-R4-开发乙-终态请求审核报告.md`

---

## 九、结论与请求审核

本阶段开发任务已全面收口，所有改动均具备可证伪的直接退出码、原始日志与未筛选测量证据。
由于 Item D 的两条必需性能红按原契约保留（FAIL=2），以及 Item E 因本机编译环境缺失处于 BLOCKED 状态，依照工单硬门禁纪律，**本单状态转为 `R4_IN_PROGRESS_DEFECT_RECORDED / AWAIT_SUPERVISOR_REVIEW`，不自报 CLOSE**。

请主控独立复核。

- **报告生成结束时间**: 2026-10-23T17:08:00+08:00
