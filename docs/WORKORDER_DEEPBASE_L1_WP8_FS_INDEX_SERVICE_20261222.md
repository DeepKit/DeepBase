# 工单：DeepBase L1-WP8 — 无 Everything 依赖的跨进程文件系统索引底座与共享服务（V3 终稿）

> **状态**：`ISSUED_V3_1`（外置隔离工作树 `D:\BCW\worktrees\deepbase-l1-wp8` 立即开工；**严禁直接改动主工作树 `D:\_Progs\02Business\DeepBase` 直至 `Gate-H5` 快进合入**） · **日期**：`2026-12-22`
> **底座基线**：`D:\_Progs\02Business\DeepBase`（`master @ 3058e55bfd23e2702253d5411dde9471fbbd9baa`，承接已落地的 `L1-WP6` `6455b757` / `L1-WP6.1` `2758b183` 与 `L1-WP7` `3058e55b`）
> **跨线门**：`L1-WP8A..G` 全量通过门禁并回交四件套报主控签发 **`Gate-H5`** 后，方解锁下游各仓独立接入单（`DeepLaunch`、`DeepMoveC`、`DeepSync` `DS-WP1B`、`bcw-tool` 及后续梯队）；其中 `DeepSync` 既有的 `P0-07 / P0-08` 缺陷已在独立工单 [WORKORDER_DEEPSYNC_DS_WP1_HOTFIX_AND_HIGHPERF_UAC_20261222.md](file:///D:/_Progs/02Business/DeepSync/docs/WORKORDER_DEEPSYNC_DS_WP1_HOTFIX_AND_HIGHPERF_UAC_20261222.md) 中并行止血修复（`DS-WP1A`），严禁未修先切或以旧 `DeepSync.Scan.exe` 作为正确性金标准。
> **V3.1 补丁（2026-12-22 主控拍板合入）**：① 原文重复的 `Gate-H4` 全部正名为 **`Gate-H5`**（避开 `L1-WP7` 已签发的 `Gate-H4`）；② 固化 **`Tier-0` 免 UAC 便携默认 + `Tier-1` 显式 UAC 极速服务** 双层产品架构（仅 `erServiceNotInstalled` / `erServiceStopped` 可路由至 `Tier-0` 加固 `FastScanner`，权限/伪服务/过渡态严禁降级旁路）；③ `search` 取消全局 `total_count`，改按排序名次惰性父链句柄 ACL 核验凑齐 `limit + 1` 即停；④ `vsSkeletonReady` 阶段即刻放开纯文件名/拼音交互搜索、Step 3 `IoPriorityHintLow` 限速与 `<= 100 MB / 1M objects` RSS 预算；⑤ 强制外置隔离工作树 `D:\BCW\worktrees\deepbase-l1-wp8` 执行，零干扰三线 `L3-WP5D` 编译。
> **两轮 `gpt-6.3-astra` 架构红队推演溯源（核心缺陷全量闭环入本 V3）**：
> - Round 1 `gpt-6.3-astra`（`8 P0 + 11 P1 + 3 P2` + `Cut/Defer` 清单）：[R1 Red-Team: DeepBase L1-WP8 FS Index Service (astra6.3)](t3-thread://v2/2f545548-6bf9-4fff-adb0-11c9ce13273c/thread:delegated-task:command%3Amcp%3A3b950ee9-9a1c-4f17-8fb2-a5bd9d46e15e%3Adelegate-task%3Adeepbase-l1-wp8-r1-astra63)
> - Round 2 `gpt-6.3-astra`（`BLOCK_WITH_RESIDUAL_P0` → `7 R2-P0 + 6 R2-P1` 二阶压测条款与 Windows SDK `winnt.h` 管道掩码核验已全量钉死入本 V3）：[R2 Convergence Review: DeepBase L1-WP8 V2 (astra6.3)](t3-thread://v2/2f545548-6bf9-4fff-adb0-11c9ce13273c/thread:delegated-task:command%3Amcp%3A809bcdab-baf9-4dd4-b371-bf7c61369be0%3Adelegate-task%3Adeepbase-l1-wp8-r2-astra63)

---

## §0 Gate 0 新建文件三行声明（本工单 + 9 组源码/脚本/测试资产，全部在现有 Layout 白名单内）

1. **`docs/WORKORDER_DEEPBASE_L1_WP8_FS_INDEX_SERVICE_20261222.md`（本工单）**
   - 复用检查：现有最近邻为 [WORKORDER_DEEPBASE_L1_WP7_WINDOW_BIND_AND_LIVE_CALIBRATION_20261221.md](file:///D:/_Progs/02Business/DeepBase/docs/WORKORDER_DEEPBASE_L1_WP7_WINDOW_BIND_AND_LIVE_CALIBRATION_20261221.md)。
   - 不复用理由：`L1-WP8` 为独立的文件系统索引底座与共享守护服务工单，生命周期、跨语言 IPC 安全契约与 `L1-WP7` 窗口校准完全正交，不得混写。
   - 落位：`docs`（`DeepBase/AGENTS.md` Layout 白名单目录）。
2. **`Core/DeepBase.FS.IndexContract.pas`（`L1-WP8A` 新建，`<= 900` 行，纯 RTL，零 `Winapi.*` / `Vcl.*`）**
   - 复用检查：现有最近邻为 [Core/DeepBase.FS.Glob.pas](file:///D:/_Progs/02Business/DeepBase/Core/DeepBase.FS.Glob.pas)。
   - 不复用理由：`DeepBase.FS.Glob` 专责纯路径 Glob 匹配；跨进程索引协议 DTO、128 位 `TDbFileId128`、4 字节长度帧编解码、能力位、完整性原因集合与 `IDbFsIndexClient` 接口须独立为无 Win32 依赖的共享契约单元。
   - 落位：`Core`（`DeepBaseCore.dpk` / `Scripts/v2/package-dag.json` `core.fs`）。
3. **`Features/DeepBase.Text.Pinyin.pas`（`L1-WP8B` 新建，`<= 900` 行，零 VCL）**
   - 复用检查：现有最近邻为下游 [DeepLaunch/src/Core/PinyinMatcher.pas](file:///D:/_Progs/02Business/DeepLaunch/src/Core/PinyinMatcher.pas)（依赖 Win32 `LCMapStringEx`）与本仓 [Features/DeepBase.FS.FastScanner.pas](file:///D:/_Progs/02Business/DeepBase/Features/DeepBase.FS.FastScanner.pas)。
   - 不复用理由：下游单元依赖 `LCMapStringEx` 不能进纯 RTL `Core/`，且存在 64 字符硬上限与热循环堆分配；须上沉至 `Features/` 为服务端唯一名池索引与 `DeepLaunch` 共同复用。
   - 落位：`Features`（`DeepBasePlatform.dpk` / `package-dag.json` `platform` / `capabilities.yaml` `platform.fs_index`）。
4. **`Features/DeepBase.WinService.Host.pas`（`L1-WP8B` 新建，`<= 500` 行，零 VCL）**
   - 复用检查：现有最近邻为下游 [DeepSync/src/core/uWindowsServiceHost.pas](file:///D:/_Progs/02Business/DeepSync/src/core/uWindowsServiceHost.pas) 与本仓 [Features/DeepBase.Desktop.Lifecycle.pas](file:///D:/_Progs/02Business/DeepBase/Features/DeepBase.Desktop.Lifecycle.pas)。
   - 不复用理由：下游宿主按父进程猜测启动模式且 `dwCheckPoint` 无周期心跳；本单元提供显式 `--service`/`--console`、可取消启停与心跳上报的通用 SCM 宿主原语。
   - 落位：`Features`（`DeepBasePlatform.dpk` / `package-dag.json` `platform` / `capabilities.yaml` `platform.fs_index`）。
5. **`Features/DeepBase.IPC.NamedPipe.pas`（`L1-WP8C` 新建，`<= 1200` 行，零 VCL）**
   - 复用检查：现有最近邻为下游 [DeepSync/src/core/uNamedPipeJsonTransport.pas](file:///D:/_Progs/02Business/DeepSync/src/core/uNamedPipeJsonTransport.pas) 与本仓 [Features/DeepBase.Everything.Ipc.pas](file:///D:/_Progs/02Business/DeepBase/Features/DeepBase.Everything.Ipc.pas)。
   - 不复用理由：`DeepSync` 管道为阻塞消息模式、无 `PIPE_REJECT_REMOTE_CLIENTS`、DACL 阻塞 `LocalSystem` 下的普通用户且 `Stop` 依赖自连 poke；新单元实现字节流 Overlapped 有界帧、`$00100083` 最小 DACL + Medium-IL SACL、SCM 握手与 `hello` 后模拟。
   - 落位：`Features`（`DeepBasePlatform.dpk` / `package-dag.json` `platform` / `capabilities.yaml` `platform.fs_index`）。
6. **`Features/DeepBase.FS.NtfsIndex.pas`（`L1-WP8D` 新建，`<= 1400` 行，零 VCL）**
   - 复用检查：现有最近邻为 [Features/DeepBase.FS.FastScanner.pas](file:///D:/_Progs/02Business/DeepBase/Features/DeepBase.FS.FastScanner.pas)。
   - 不复用理由：`FastScanner` 仅封装 `FindFirstFileExW` 无状态遍历；`FSCTL_ENUM_USN_DATA`（V2/V3）、`FileIdExtdDirectoryInfo` 批量目录边/元数据补全、`OpenFileById` 多链接权威校正与 `FSCTL_READ_USN_JOURNAL` 双水位原语需独立可注入后端接口 `INtfsVolumeBackend`。
   - 落位：`Features`（`DeepBasePlatform.dpk` / `package-dag.json` `platform` / `capabilities.yaml` `platform.fs_index`）。
7. **`Features/DeepBase.FS.IndexClient.pas`（`L1-WP8F` 新建，`<= 800` 行，零 VCL）**
   - 复用检查：现有最近邻为 [Features/DeepBase.Everything.Ipc.pas](file:///D:/_Progs/02Business/DeepBase/Features/DeepBase.Everything.Ipc.pas)。
   - 不复用理由：`Everything.Ipc` 仅对接外部 Everything `WM_COPYDATA`；统一门面 `TDbFsIndexClient` 须按能力路由至 `DeepIndexSvc` 管道并校验 SCM 服务身份，且不得以 Everything 冒充 `scan_tree`/`changes`/`stats`。
   - 落位：`Features`（`DeepBasePlatform.dpk` / `package-dag.json` `platform` / `capabilities.yaml` `platform.fs_index`）。
8. **`Tools/IndexService/*`（`L1-WP8C/8E/8F` 新建：`DeepIndexSvc.dpr`、`IndexSvc.Engine.pas`、`IndexSvc.Snapshot.pas`、`IndexSvc.RpcServer.pas`、`IndexSvc.Installer.pas`、各 Delphi 单元 `<= 1500` 行；`deepindex_client.py` `<= 600` 行）**
   - 复用检查：现有最近邻为 [Tools/UpdaterHelper/UpdaterHelper.dpr](file:///D:/_Progs/02Business/DeepBase/Tools/UpdaterHelper/UpdaterHelper.dpr) 与 [Tools/Tray/DeepBaseTray.dpr](file:///D:/_Progs/02Business/DeepBase/Tools/Tray/DeepBaseTray.dpr)。
   - 不复用理由：全盘内存索引状态、快照持久化、双队列 RPC 服务与零三方依赖 Python `ctypes` 客户端不得放入进程内共享库，须作为单机唯一独立服务二进制与跨语言客户端交付。
   - 落位：`Tools`（`DeepBase/AGENTS.md` Layout 白名单目录）。
9. **`Scripts/build_index_service_win64.ps1` 与 `Scripts/run_fs_index_hyperv_gate.ps1`（`L1-WP8F/8G` 新建）**
   - 复用检查：现有最近邻为 [Scripts/build_packages_win64.ps1](file:///D:/_Progs/02Business/DeepBase/Scripts/build_packages_win64.ps1) 与 [Scripts/run_da_hyperv_gate.ps1](file:///D:/_Progs/02Business/DeepBase/Scripts/run_da_hyperv_gate.ps1)。
   - 不复用理由：`build_packages_win64.ps1` 只编 `.dpk` 包且 `DeepBasePlatform.dpk` 含 `vcl/vclimg`，无法验证 `DeepIndexSvc.exe` 独立编译与零 VCL/Indy/Commerce/Everything 静态闭包；`run_da_hyperv_gate.ps1` 专责 DesktopActor 桌面门禁，索引服务需独立临时 NTFS VHDX 卷与双账号安全门禁入口。
   - 落位：`Scripts`（`DeepBase/AGENTS.md` Layout 白名单目录）。
10. **`Tests/Test.DeepBase.FS.Index*.pas`（`L1-WP8A..F` 按切片拆分：`IndexContract` / `NamedPipe` / `NtfsIndex` / `IndexEngine`，每单元 `<= 1500` 行）**
    - 复用检查：现有最近邻为 [Tests/Test.DeepBase.FS.ScanQuery.pas](file:///D:/_Progs/02Business/DeepBase/Tests/Test.DeepBase.FS.ScanQuery.pas)（已达 1373 行）。
    - 不复用理由：避免将合约、管道安全、NTFS 合成卷与引擎并发测试堆进单一超大测试文件突破红线。
    - 落位：`Tests`（`DeepBase/AGENTS.md` Layout 白名单目录）。

> 免停等与纪律提示：在 `DueRun` 事后跟踪模式下（`strict_permit=false`），`L1-WP8A..G` 切片合法落位文件直接推进并按切片精确提交，提交消息写清切片编号与 Gate 0 依据；严禁 `--no-verify`、严禁假绿测试、严禁在宿主机直接跑管理员/弹窗门禁。

---

## §1 首版硬范围边界（只做安全可证的最小闭环）

- **首版开放（V1 必交付）**：
  1. 单机唯一只读元数据守护服务 `DeepIndexSvc.exe`（`LocalSystem` 运行，零 VCL/Indy/Commerce/Everything 静态依赖）+ 零三方依赖 Python 3 客户端 `deepindex_client.py`；
  2. NTFS 固定卷 **两段式核安采集**：`FSCTL_ENUM_USN_DATA`（V2/V3 128 位 `FileId`）建骨架 + 并行 `GetFileInformationByHandleEx(FileIdExtdDirectoryInfo)` 补全多链接边与权威元数据 + `OpenFileById` 校正多硬链接冲突 + `FSCTL_READ_USN_JOURNAL` 实时增量；
  3. **`Object + Edge` 图模型**（原生支持硬链接多路径、无 8.3 DOS 重复项）+ 双水位冷建交接 + 绑定 `AppliedUsn` 的 CRC32C 原子快照；
  4. **零跨用户泄露的普通用户访问契约**：SCM 服务身份双向核验 + `hello` 后模拟调用者令牌 + 字节流 Overlapped Named Pipe（`$00100083` 最小 DACL + Medium-IL `NO_WRITE_UP` SACL + `PIPE_REJECT_REMOTE_CLIENTS` + `FILE_FLAG_FIRST_PIPE_INSTANCE`）+ 祖先链防重解析点逐级可见性校验；
  5. **5 个只读元数据 RPC**：`hello`、`search`（含服务端唯一名池拼音召回 + 文件/目录筛选 + 4 排序）、`scan_tree`（目录版本化稳定流 + `safe_for_reconcile` 契约）、`changes`（逻辑变更环 + 最小可验证父目录对账范围）、`stats(kind=tree|top_files|size_groups)`（诚实区分路径逻辑字节、唯一对象分配字节、可见外部硬链接、云占位与拒绝访问目录）；
  6. **双层产品运行模式（`Tier-0` 免 UAC 便携默认 + `Tier-1` 显式 UAC 极速服务）**：便携 ZIP 应用开箱即以 `Tier-0`（零 UAC、零服务依赖）运行，对显式指定目录调用已加固 `FastScanner`（`TDbScanCompletion` + 目录剪枝，零 `DeepBase.FileWatcher` 耦合）；仅当用户在产品内显式触发 UAC 安装/启用按钮或运行 `--install` 时，才切换至 `Tier-1` 极速 NTFS USN 共享服务模式（并配套干净 `--uninstall` 零残留卸载）。
- **首版明确删除（禁止夹带实现）**：
  - 原始物理卷 `\\.\X:` `$MFT` 簇解析（`FSCTL_GET_RETRIEVAL_POINTERS` 读扇区）与逐文件 `FSCTL_GET_NTFS_FILE_RECORD`；
  - 无调用者授权的全局查询、对外暴露裸 NTFS USN、服务端自动创建或扩容 USN Journal；
  - 任何写文件 / 删文件 / 搬迁 / 建 Junction RPC（`DeepMoveC` 迁移仍走其自有按需 UAC 代理）；
  - 无条件 Everything 回退（`scan_tree` / `changes` / `stats` 严禁走 Everything；权限拒绝严禁降级旁路）；
  - 普通应用启动时静默弹 UAC 自动安装或升级服务。
- **首版明确延期（V2+ 再议）**：
  - VSS 时间点快照、网络共享/SMB 实时监听、完整 ReFS 增量变更、通用 `FileWatcher` 抽象、服务端文件内容 hash、普通用户「可释放空间 `reclaimable_bytes`」估算、跨服务重启的持久化逻辑变更 WAL、跨卷事件身份连续性。

---

## §2 既有源码基线与跨仓事实核验

| 仓库 / 文件 | 已核验基线事实 | `L1-WP8` 处置方式 |
|---|---|---|
| [DeepBase/Core/DeepBase.FS.Glob.pas](file:///D:/_Progs/02Business/DeepBase/Core/DeepBase.FS.Glob.pas#L569) | 已落地纯 RTL Glob；单段模式（如 `bin`）仅匹配 basename（与 `DeepSync` [uFileScanner.pas:151](file:///D:/_Progs/02Business/DeepSync/src/core/uFileScanner.pas#L151) 任意分段匹配存在语义断层） | 保持为 `DeepBase` 权威 Glob；冻结相对根、目录尾斜杠、大小写与 include/exclude 优先级；下游替换前须过规则迁移差分测试（§6） |
| [DeepBase/Features/DeepBase.FS.FastScanner.pas](file:///D:/_Progs/02Business/DeepBase/Features/DeepBase.FS.FastScanner.pas#L278-L355) | 已落地 `FindFirstFileExW(LARGE_FETCH)`；但子目录失败可继续、[L334](file:///D:/_Progs/02Business/DeepBase/Features/DeepBase.FS.FastScanner.pas#L334) 身份获取失败仍入队、[L346](file:///D:/_Progs/02Business/DeepBase/Features/DeepBase.FS.FastScanner.pas#L346) `FindNext` 错误可被吞、无目录剪枝回调 | `L1-WP8A` 补齐 `TDbScanCompletion`（`scComplete/scPartial/scCancelled/scFailed`）、跟随模式身份失败拒绝递归与 `OnBeforeEnterDir` 剪枝 |
| [DeepBase/Features/DeepBase.Everything.Ipc.pas](file:///D:/_Progs/02Business/DeepBase/Features/DeepBase.Everything.Ipc.pas#L448) | 已落地 5-DWORD `LIST2` 零 DLL IPC；固定 `NameAscending` 排序 | 迁入 `capabilities.yaml` `platform.fs_index`；仅作为 `DeepLaunch` 显式可选用户态适配器保留 |
| [DeepBase/DeepBasePlatform.dpk](file:///D:/_Progs/02Business/DeepBase/DeepBasePlatform.dpk#L30-L40) & [package-dag.json](file:///D:/_Progs/02Business/DeepBase/Scripts/v2/package-dag.json#L5-L205) | `Platform.dpk` 依赖 `vcl/vclimg/Indy/Commerce`；`platform` 显式禁 `DeepBase.FileWatcher`；DAG 分三处登记（`scan_globs`、`core.fs`、`platform`） | 同步维护三处 DAG 与 `capabilities.yaml`；`DeepIndexSvc.dpr` 独立静态闭包编译并验 `.map` + PE 导入零 VCL/Indy/Commerce/Everything/FileWatcher |
| [DeepLaunch/src/Core/PinyinMatcher.pas](file:///D:/_Progs/02Business/DeepLaunch/src/Core/PinyinMatcher.pas#L48-L185) | 依赖 Win32 `LCMapStringEx`、64 字符/token 硬上限、单次查询堆分配 DP 数组 | 上沉 `Features/DeepBase.Text.Pinyin.pas`：放宽长度限制、复用 caller scratch buffer、构建紧凑唯一名池索引供服务端召回 |
| [DeepSync/src/core/uNamedPipeJsonTransport.pas](file:///D:/_Progs/02Business/DeepSync/src/core/uNamedPipeJsonTransport.pas#L151-L600) | 阻塞消息模式、`LocalSystem` 下 DACL 拒普通用户、无远程拒绝/首实例锁、无帧上限、自连 poke 停服、`FlushFileBuffers` 可挂死 | **不原样抽取**；仅保留 `ERROR_MORE_DATA` 等历史经验，在 `DeepBase.IPC.NamedPipe.pas` 按 §3.4/§3.5 重写 Overlapped 字节流架构 |
| [DeepSync/src/core/uSyncEngine.pas](file:///D:/_Progs/02Business/DeepSync/src/core/uSyncEngine.pas#L1074-L1522) | 实证两处严重缺陷：① `:1074` 假定 DFS 与 SQLite 路径序同序致误删；② `:1199` 满 5000 落盘清空后 `:1248` 全删任务基线致前 5000 条丢失 + `:1522` 写错仅告警 | **下游 `DeepSync` 阻塞前置单（§6.1）**；未修复前禁止用 `DeepSync.Scan.exe` 作为正确性金标准 |
| [DeepMoveC/uDiskAnalyzer.pas](file:///D:/_Progs/02Business/DeepMoveC/uDiskAnalyzer.pas#L182-L684) & [uMain.pas](file:///D:/_Progs/02Business/DeepMoveC/uMain.pas#L1084) | 递归 `TDirectory.GetFiles` + `TFile.GetSize`、漏根文件、无 reparse 防护；主进程坚持免提权启动 + 按需 UAC | 下游接入 `stats` RPC（§6.4），保持免提权启动与按需 UAC 边界 |
| [BetterCiv/asset_tree.py](file:///D:/_Progs/.BetterCiv/03_指挥脚本/asset_tree/asset_tree.py#L265-L1034) | 全扫含 Git/SKILL 拓扑；L1 增量在 `_run_l1_deepsync`（`:815`）13 次冷起 `DeepSync.Scan.exe`；`:516` `moved` 不更新后代；`:897` `UNIQUE` 重试漏收事件 | 下游接入点锁定 `_run_l1_deepsync` / `observe`（§6.3），由 `deepindex_client.py` 承接 |

---

## §3 终稿架构硬条款（V3 唯一真相源）

### 3.1 NTFS 两段式核安采集、`Object + Edge` 图模型与双水位冷建（闭合 `P0-01/02/03`, `R2-P0-03/04`, `R2-P1-02/03`）

1. **统一 128 位对象身份与图模型**：
   - `TDbFileId128 = packed record Lo, Hi: UInt64; end;`：`USN_RECORD_V2` 64 位 FRN（完整保留 16 位序列号）存为 `Lo=FRN, Hi=0`；`USN_RECORD_V3` 与 `FileIdExtdDirectoryInfo` 的 `FILE_ID_128` 原样无损存储，严禁截断。
   - **数据结构分离（SoA 紧凑列式存储）**：
     - `ObjectTable`（键 `(VolumeId, FileId128)`）：`Attributes`, `ReparseTag`, `EndOfFile`, `AllocationSize`, `LastWriteTimeUtc`, `MetaState (msProvisional | msHydrated | msDirty | msUnknownError)`, `IsDirectory`, `IsReparsePoint`, `IsCloudPlaceholder`（`RECALL_ON_DATA_ACCESS | RECALL_ON_OPEN | OFFLINE`，绝不主动召回云文件！）。
     - `EdgeTable`：`ParentObjIdx`, `ChildObjIdx`, `NameId`（指向去重唯一名池）, `EdgeState (esProvisional | esAuthoritative)`, `NextSiblingEdge`, `NextObjEdge`。硬链接表现为同一 `ChildObjIdx` 关联多条 `Edge`；DOS 8.3 别名不作为独立边。
2. **两段式双水位冷建（单卷）**：
   - **Step 1**：`FSCTL_QUERY_USN_JOURNAL` 获取 `VolumeGuid`、`VolumeSerial`、`JournalID`、`U0 = NextUsn`、`FirstUsn`、`LowestValidUsn`。
   - **Step 2（骨架枚举 · `vsSkeletonReady` 即刻可搜）**：`FSCTL_ENUM_USN_DATA`（FRN 续点与 USN 续点严格分离）建立 `msProvisional / esProvisional` 骨架；卷进入 `vsSkeletonReady`。**强约束（`R2-P1-02` + V3.1）**：`esProvisional` 边**绝不**进入 `scan_tree` / `stats` / `changes` / `safe_for_reconcile` 基线；但在交互式纯文件名/拼音 `search`（调用方仅声明 `capSearch`，且交互式检索默认 `allow_skeleton_preview=true`）中，卷达 `vsSkeletonReady` 即可立即服务并执行 `OpenFileById`/父链 `FILE_LIST_DIRECTORY` 可见性校验（强制标 `authoritative=false, meta_available=false`，未知 size/mtime 严禁置 `0`）。
   - **Step 3（并行权威目录补全 · `IoPriorityHintLow` 限速）**：后台线程须设置 `SetThreadPriority(THREAD_MODE_BACKGROUND_BEGIN)` / `FileIoPriorityHintInfo(IoPriorityHintLow)` 并按介质自适应限流（SSD `<= 4` worker，HDD 或队列繁忙降为 `1` worker）；从卷根以 `FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT` 并发调用 `GetFileInformationByHandleEx(FileIdExtdDirectoryInfo)`（严禁跨越 `FILE_ATTRIBUTE_REPARSE_POINT` 下降），以权威目录项替换该父目录下的全部 `esProvisional` 边，并裁剪未出现于实枚举的残留 provisional 边。任一目录枚举失败记录到 `FailedDirs`（隔离其 provisional 边不入完整统计/扫描，并加入 `crPartialIo`）。
   - **Step 4（多硬链接权威元数据校正 · `R2-P0-03`）**：NTFS 各硬链接目录项缓存的 size/mtime 不保证同步；凡 `ObservedEdgeCount > 1` 或多目录枚举回报 `(EndOfFile, AllocationSize, LastWriteTimeUtc)` 冲突的对象，必须通过 `OpenFileById(hVolume, FileId128, FILE_READ_ATTRIBUTES, ...)` + `GetFileInformationByHandleEx(FileStandardInfo / FileBasicInfo)` 取得唯一权威元数据，严禁「后扫目录线程覆盖前线程」。
   - **Step 5（闭合回放与发布）**：再次 `FSCTL_QUERY_USN_JOURNAL` 取 `U1 = NextUsn`，校验 **USN 连续性不变量（`R2-P0-04`）**：
     ```text
     JournalID unchanged
     AND max(FirstUsn, LowestValidUsn) <= ReplayStart
     AND ReplayStart <= NextUsn
     AND replay loop completed without ERROR_JOURNAL_ENTRY_DELETED / truncation / unsupported MajorVersion / I/O error
     ```
     幂等回放 `[U0, U1)`、仅重补脏目录，然后原子发布 `(VolumeGeneration += 1, AppliedJournalId = JournalID, AppliedUsn = U1)`。若任一连续性条件失败，不得提交 `AppliedUsn`，立即置卷降级或重跑冷建。
3. **实时 USN 消费与长期未关闭写入（`R2-P1-03`）**：
   - 订阅全量元数据与结构变更位：`FILE_CREATE | FILE_DELETE | RENAME_OLD_NAME | RENAME_NEW_NAME | HARD_LINK_CHANGE | BASIC_INFO_CHANGE | SECURITY_CHANGE | REPARSE_POINT_CHANGE | DATA_OVERWRITE | DATA_EXTEND | DATA_TRUNCATION | CLOSE`。
   - 因 NTFS 对连续同因写入（如长开日志文件）可能只发一次 `DATA_OVERWRITE` USN，收到非 `CLOSE` 写入事件时须将对象置 `msDirty` 并加入**有界周期复核表**（退避周期如 `2s -> 10s -> 30s`，队列设上限；超限时在响应 `completeness_reasons` 显式附加 `"metadata_dirty"`），直至 `USN_REASON_CLOSE` 刷净或明确降级，不得只靠单次 2s debounce。

### 3.2 原子快照、重启游标隔离、`scan_tree` 稳定枚举与无损文件名编码（闭合 `R2-P0-05/06`, `R2-P1-04/05`）

1. **原子快照与重启逻辑游标隔离（`R2-P0-05`）**：
   - 快照只持久化 **`AppliedUsn`**（已完全应用到序列化 `Object+Edge` 表的精确水位，严禁写未应用的卷头 `NextUsn`）、`FormatVersion`、`VolumeGuid`、`VolumeSerial`、`AppliedJournalId`、`FailedDirs`、对象/边/名池表及尾部 **CRC32C 校验和**；写入 `.snap.tmp` → `FlushFileBuffers` → 原子 `MoveFileExW(MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH)`。
   - 重启恢复时按 §3.1 Step 5 同一 `max(FirstUsn, LowestValidUsn) <= Snapshot.AppliedUsn <= Live.NextUsn` 校验并回放增量；任何校验失败或回放中断立即丢弃快照转冷建。
   - **重启游标铁律**：服务**每次进程启动均重新生成随机 `ChangeLogEpochGuid`**（与快照解耦，V1 不维护持久化逻辑 WAL）。重启后旧进程发出的全部逻辑 cursor 一律返回 `resync_required: true`。
   - **`changes` 游标精确语义**：固定读取半开区间 **`(cursor.seq, EndSeq]`**，即使可见事件为 0 条也必须返回更新后的 `cursor = EndSeq`；cursor 强绑定 `(VolumeGuid, RootFileId128, ChangeLogEpochGuid, CallerVisibilityContextId, PolicyDigest)`，未来序号、超出 ring 保留区间或任一绑定不符一律 `resync_required: true`。
2. **目录版本化稳定枚举 `scan_tree`（`R2-P0-06`，严禁跨锁复用可变数组偏移）**：
   - 索引变更与逻辑 ChangeLog 追加必须在**同一独占 `SRWLOCK` 事务**内原子生效；每次对目录 `D` 的子边增删改同步递增 `D.DirVersion`。
   - `scan_tree(root)` 流程：
     1. 短持共享 `SRWLOCK`，原子捕获 `(ChangeLogEpochGuid, StartSeq = ChangeLog.HeadSeq, RootFileId128)`，将 `RootFileId128` 压入局部工作栈（栈存 `FileId128`，绝不存可变数组下标！）。
     2. 弹出目录 `D`：短持共享 `SRWLOCK` 读取 `D.DirVersion` 并将 `D` 的直接子项快照拷入局部缓冲（若单目录超过阈值如 `> 4096` 项，按 `FileId128` 确定性有序分段拷贝并在锁内校验 `D.DirVersion` 未变；变更则重读该目录，最多重试 `MaxDirRetries = 3`）。
     3. 释放 `SRWLOCK` 后执行调用者可见性校验（§3.4）并按 `<= 256 KiB` 帧流式写出（受管道背压控制）。
     4. 发 `end` 帧前再次短持共享 `SRWLOCK` 复核：`ChangeLogEpochGuid` 未变、`RootFileId128` 未变、且 **`StartSeq >= ChangeLog.RingMinSeq`**（起点未滑出 ring 窗口）。
     5. `end` 帧返回 `cursor = (ChangeLogEpochGuid, StartSeq)` 及显式 **`completeness_reasons: string[]`** 与 **`safe_for_reconcile: boolean`**（`R2-P1-04`）。仅当 `complete=true`、起点仍在 ring 内、根身份未变、且 `completeness_reasons` 不含 `partial_io | skeleton_only | auth_retry_exhausted | dir_retry_exhausted | ring_overflow | cancelled | non_utf8_unsupported` 时，`safe_for_reconcile` 方可为 `true`。流结束绝不等同于可删除基线！
   - 消费者对账规约：先将 `scan_tree` 写入 staging → 立即调用 `changes(root, cursor=StartSeq)` 追赶写入同一 staging → 仅当追赶成功且 `safe_for_reconcile=true` 才原子提交替换基线。
3. **无损 NTFS UTF-16 名称编码（`R2-P1-05`）**：
   - 合法 Unicode 名称直出 UTF-8 `name`/`path`（默认 `name_encoding = "utf8"`）；若组件含孤立 UTF-16 代理码元（NTFS 合法但严格 UTF-8 不可直接表示），严禁静默替换为 `U+FFFD` 引发路径碰撞，必须输出 `path_utf16_b64`（精确 UTF-16LE Base64）+ `name_encoding = "utf16le_b64"`；若客户端未在 `hello` 声明 `supports_utf16_b64: true`，该响应须附加 `completeness_reasons += ["non_utf8_unsupported"]` 并置 `safe_for_reconcile = false`。

### 3.3 目录改名/移动/删失与最小可验证对账范围（闭合 `P0-04`, `R2-P0-07`）

- USN 事件入账时，以 `FileId128` 跨批配对 `RENAME_OLD_NAME` + `RENAME_NEW_NAME`（有界挂起表 + 事务/超时冲刷），**在入账时刻立即固化旧边与新边的路径及祖先身份**，绝不延迟到消费者拉取时按现存树反推历史作用域。
- 对 `changes(root, cursor)` 输出，**严禁要求消费者重扫已不存在的 `old_dir`**；按以下冻结矩阵输出**仍存在且可验证的最小父目录对账范围 `reconcile_scopes[]`**：

| 目录变化类型 | 服务发出的最小有效 `reconcile_scopes` / 动作 |
|---|---|
| 作用域内目录改名或移动 | `deduplicate([old_parent, new_parent])` |
| 外部目录移入作用域 | `[new_parent]` |
| 作用域内目录移出或删除 | `[old_parent]` |
| 配对失败 / 歧义 / `SECURITY_CHANGE` | 受影响且仍可验证的父目录（退化不猜测） |
| 对应父目录亦消失或不可验证 | 向上回溯至作用域内最近仍可验证祖先；无则整根 `resync_required: true` |
| 被监控 `root` 自身被替换/移动/删除（`RootFileId128` 变更） | 发出 `root_identity_changed`，**严禁**消费者自动继承或盲删旧基线 |

- 诚实性能口径：服务端事件生成为近似 O(1)，消费者恢复成本由被重扫的 `reconcile_scopes` 子树规模决定，不承诺端到端 O(1)。

### 3.4 零跨用户泄露的普通用户握手、管道安全与按调用者授权（闭合 `P0-05/06`, `R2-P0-01/02`, `R2-P1-01`）

1. **普通用户可执行的服务身份握手（`R2-P0-01`，零 `OpenProcessToken(SYSTEM)`、零调试特权）**：
   - 生产模式绑定 SCM 服务 `DeepBaseFsIndexSvc`（安装器确保 `Authenticated Users` / `Interactive` 具备 `SERVICE_QUERY_STATUS`）：
     1. `CreateFileW` 前调 `OpenSCManagerW(SC_MANAGER_CONNECT)` + `OpenServiceW(SERVICE_QUERY_STATUS)` + `QueryServiceStatusEx(SC_STATUS_PROCESS_INFO)`：要求 `dwCurrentState = SERVICE_RUNNING` 且 `dwProcessId <> 0`（记 `Pid1`）；启动/停止过渡态一律拒连报 `erServiceTransitioning`。
     2. 客户端以精确掩码 **`$00100083`**（`SYNCHRONIZE | FILE_READ_DATA | FILE_WRITE_DATA | FILE_READ_ATTRIBUTES`，**经 Windows SDK 10.0.26100.0 `winnt.h:14888,10206` 核验；无 `READ_CONTROL`、无 `FILE_APPEND_DATA/FILE_CREATE_PIPE_INSTANCE`、严禁调 `SetNamedPipeHandleState`**）+ `FILE_FLAG_OVERLAPPED | SECURITY_SQOS_PRESENT | SECURITY_IMPERSONATION` 打开 `\\.\pipe\DeepBase.FsIndex.v1`。
     3. 调 `GetNamedPipeServerProcessId(hPipe, PipePid)`，并二次 `QueryServiceStatusEx` 要求仍为 `SERVICE_RUNNING` 且 `Pid2 = Pid1 = PipePid`。
     4. 以 `OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION)` + `QueryFullProcessImageNameW` 核验可执行路径匹配管理员受保护目录 `%ProgramFiles%\DeepBase\IndexSvc\DeepIndexSvc.exe`（非重解析点）。
   - `--console` 测试模式仅在自定义 `--pipe-name` 且客户端显式启用 `ExpectedServerMode = smSameUser` 时，校验同用户 SID（当前用户读自身令牌合法）。
2. **管道创建与 `hello` 后模拟时序（`R2-P0-01`, `R2-P1-01`）**：
   - 首实例必带 `FILE_FLAG_FIRST_PIPE_INSTANCE | FILE_FLAG_OVERLAPPED | PIPE_ACCESS_DUPLEX`，模式 `PIPE_TYPE_BYTE | PIPE_READMODE_BYTE | PIPE_WAIT | PIPE_REJECT_REMOTE_CLIENTS`。
   - 显式 DACL：`SYSTEM` (`GENERIC_ALL`)、`Administrators` (`GENERIC_ALL`)、`Interactive` (`S-1-5-4` 或受控本地组，精确 **`$00100083`**)；显式 SACL 强制标签 **`S:(ML;;NW;;;ME)`**（Medium-IL `NO_WRITE_UP`，内核直接拦截 Low-IL / AppContainer）。
   - **强制模拟顺序**：`ConnectNamedPipe` 后，服务端必须先完成首帧有界 `hello`（`<= 16 KiB`, `<= 1000ms`）的 `ReadFile`，**随后立即**调用 `ImpersonateNamedPipeClient(hPipe)` → `OpenThreadToken` 校验 `TokenImpersonationLevel >= SecurityImpersonation` 且 `IntegrityLevel >= Medium` → `DuplicateTokenEx` 复制调用者令牌 → 立刻 `RevertToSelf`。任一步骤失败立即断连，**绝对禁止在 `SYSTEM` 上下文继续处理任何查询**。
   - 服务持久化快照、日志与缓存目录 `%ProgramData%\DeepBase\IndexSvc\` 设显式 DACL：`SYSTEM:F`、`Administrators:F`、`Users: NONE`。
3. **按调用者授权校验与缓存边界（`R2-P0-02`）**：
   - **权限语义严格区分**：本服务仅核验并暴露 **`name_listable`**（父目录授予调用者 `FILE_LIST_DIRECTORY`）与目录项元数据，**不推导也不代表** `content_readable`（文件级 `FILE_READ_DATA`）；全卷根 `search` 采用保守策略（要求从卷根到父目录逐级 `FILE_LIST_DIRECTORY`），因此可能比显式指定深层 `root`（`SeChangeNotifyPrivilege` 仅跳过中间遍历、仍验目标与子树 `FILE_LIST_DIRECTORY`）返回更少结果，属预期安全策略。
   - **缓存仅作候选预过滤，不承担最终授权证明**：
     - 连接级/令牌级缓存绑定完整令牌上下文（`TokenAuthenticationId + TokenModifiedId + IntegrityLevel + EnabledPrivilegesHash`，短 TTL `<= 5s`）与 **`(VolumeEpochGuid, DirFileId128, DirTopologyVersion, SecurityEpoch)`**（严禁仅绑定可复用的数组 `DirObjIdx`！任何目录移动递增 `DirTopologyVersion`，任何 `USN_REASON_SECURITY_CHANGE` 递增 `SecurityEpoch`）。
     - **严禁在 `SRWLOCK` 内执行磁盘/模拟 I/O**；锁外验证必须执行**防重解析点逐级组件打开**（从卷根或已验父句柄逐段带 `FILE_FLAG_OPEN_REPARSE_POINT | FILE_FLAG_BACKUP_SEMANTICS` 打开，校验 `FileAttributeTagInfo` 无未预期重解析点且 `FileIdInfo` 匹配 `(VolumeSerial, FileId128)`，禁止仅验叶子路径字符串）。
     - 交付敏感结果（`search` 最终 Top-K、`scan_tree`/`stats` 目录进入、`changes` 事件发送）前，在有界授权时间窗 `AuthDeadlineMs` 与重试上限 `MaxAuthRetries = 3` 内执行当前授权核验；耗尽返回 `crAuthRetryExhausted` + `safe_for_reconcile = false`，绝不无限循环。
   - **失败关闭与统计口径（`R2-P0-03`）**：
     - 无法证明可见一律不返回；**`search` 严禁计算全局 `total_count`**（避免对数千候选逐一 `CreateFileW` 父链核验击穿 `<20ms` 延迟）——在内存中完成打分排序与短 TTL 令牌目录预筛后，**按排序名次惰性执行防重解析点逐级句柄链 `FILE_LIST_DIRECTORY` 核验，凑齐 `limit + 1` 条可见结果（或触达 `AuthDeadlineMs` / `MaxAuthChecks` 预算）即停**，返回 `items[0..limit-1]` + `has_more: boolean` + `truncated_by_budget: boolean`；`changes` 中历史已删条目的旧父目录若无法验证可见性，严禁泄漏旧文件名，改为输出最近仍可验证祖先的 `reconcile_scopes`（或 `resync_required`）。
     - `stats` 对跨作用域硬链接只定义调用者可见口径：**`visible_external_hardlink_count`**（同一对象已确认对当前调用者可见且位于查询范围外的边数）与 **`visible_external_hardlink_bytes`**（按存在上述边的对象去重累计分配字节）；完整可见性不可证时标 `"unknown"` 或省略，严禁推断为 `0`，且 v1 服务端**不提供 `reclaimable_bytes`**。

### 3.5 Overlapped 有界流式协议、5 个 RPC、能力路由与服务端拼音（闭合 `P1-01/02/07/08`, `P2-01/02`）

1. **唯一冻结帧格式**：字节模式管道 + **`4-byte uint32 LE length` + 严格 UTF-8 JSON**（单帧上限 **`256 KiB`**，拒 `len=0`、超限帧、非法 UTF-8、缺失终帧）；流式包络固定 `begin(req_id, proto_ver, backend, generation, watermark_utc)` → `batch(seq, items[])` → `end(complete, safe_for_reconcile, completeness_reasons[], cursor, resync_required)`。
2. **并发与背压**：全链路 Overlapped I/O + `StopEvent` + `CancelIoEx`，连接/总时长/空闲时长三超时覆盖写与完整读（无 `FlushFileBuffers` 挂死、无 `Sleep(10)` 轮询）；分离 **快速交互队列（`hello` / `search`）** 与 **批量流队列（`scan_tree` / `changes` / `stats`）**，单连接在途窗口受管道背压限流，500k 条慢读内存有界不随结果总量线性增长。
3. **5 个 RPC**：`hello`（版本/能力/各卷状态协商，大版本不兼容直接拒绝）、`search`、`scan_tree`、`changes`、`stats(kind=tree|top_files|size_groups)`。所有 64/128 位 ID 与游标用无损字符串传输；时间统一 UTC FILETIME；结果必带后端标识、`generation`、`watermark_utc`、`completeness_reasons` 与 `safe_for_reconcile`。
4. **服务端拼音召回与可验证 SLA**：
   - `DeepBase.Text.Pinyin.pas` 预热版本化 LUT，在 `IndexSvc.Engine` 中对去重后的**唯一名池**（仅含汉字名称）预建紧凑首字母/音节索引，查询时使用调用者局部 scratch buffer 零堆分配匹配，过滤可见性后仅对最终 Top-K 重建完整路径。
   - 基准 SLA 矩阵（1M / 5M 合成对象，热态 Top-50 覆四排序 + 文件/目录 + 中文多音字 + 并发 500k 慢流 `scan_tree`）实测输出 `P50/P95/P99`、RSS 与冷建耗时；**内存预算硬目标为 `<= 100 MB` RSS / `1M` 索引对象**（紧凑 SoA 列式表 + UTF-8 连续 arena 字符串池 + 仅汉字唯一名池拼音索引）；`P95 < 20ms` 记为待证优化目标，不预先宣称。
5. **`IDbFsIndexClient` 按能力路由与 `Tier-0` / `Tier-1` 降级边界**：调用方声明所需能力集合（`capSearch / capPinyin / capScanTree / capChanges / capStats`）与 `allow_tier0_fallback: Boolean`；**仅当** `DeepIndexSvc` 确实返回 `erServiceNotInstalled` 或 `erServiceStopped` 且调用方允许 `Tier-0` 时，才路由显式 scope 请求至加固 `FastScanner`（以及调用方显式允许时，`capSearch` 可选走 `Everything.Ipc`）；**`ERROR_ACCESS_DENIED` / `erUntrustedServer` / `erServiceTransitioning` 一律失败关闭，严禁静默降级旁路**。

### 3.6 `DeepBase` 包边界、三处 DAG 同步、静态闭包与 SCM 生命周期（闭合 `P1-03/11`, `R2-P1-06`, `P2-03`）

- **三处 DAG + 单一能力域同步**：同步更新 `Scripts/v2/package-dag.json` 的 `scan_globs`、`core.fs` 与 `platform`（保持 `forbid_imports: ["DeepBase.FileWatcher"]` 不变）；在 `Scripts/v2/capabilities.yaml` 新建唯一归属域 **`platform.fs_index`**，将 `FS.FastScanner` 与 `Everything.Ipc` 从 `platform.desktop_input` 迁入（避免双归属）；同步更新 `DeepBaseCore.dpk/.dproj` 与 `DeepBasePlatform.dpk/.dproj`。
- **服务静态闭包独立编译**：`Scripts/build_index_service_win64.ps1` 独立编译 `Tools/IndexService/DeepIndexSvc.dpr` 并产出 `.map`；自动化检查同时验证 **`.map` 单元清单与 PE 导入表** 零 `Vcl.*`、零 `Indy`/`Id*`、零 `DeepBase.Commerce*`、零 `DeepBase.Everything*`、零 `DeepBase.FileWatcher`（不以 `build_packages_win64.ps1` 通过代替服务通过）。
- **SCM 与卷状态解耦**：显式参数 `--service`（非 SCM 启动立即报错退出）、`--console [--pipe-name ...] [--data-dir ...]`、管理员专用 `--install / --upgrade / --uninstall / --status`。`START_PENDING`/`STOP_PENDING` 周期递增 `dwCheckPoint`；管道与加载器就绪即转 `RUNNING`，各卷独立上报 `building_skeleton | hydrating_meta | replaying_usn | ready | degraded_partial | unavailable`。升级支持版本号校验、旧快照格式兼容/重建、失败回滚与卸载数据保留/清理显式选项。

---

## §4 七切片实施路径（严格限于 `D:\_Progs\02Business\DeepBase`）

| 切片 | 范围与交付物 | 强制退出门禁 |
|---|---|---|
| **`L1-WP8A`** | `Core/DeepBase.FS.IndexContract.pas`（冻结对象/边、游标、完整性理由集、`safe_for_reconcile`、无损 `utf16le_b64`、权限与对账契约）；加固 `Features/DeepBase.FS.FastScanner.pas`（`TDbScanCompletion`、跟随身份失败关闭、`OnBeforeEnterDir`）；三处同步 `package-dag.json` + `capabilities.yaml` `platform.fs_index` + `.dpk/.dproj`；`Tests/Test.DeepBase.FS.IndexContract.pas` | `odd-gate` / `package-dag` 0 finding；`DeepBaseCore` + `DeepBasePlatform` 0 warning；契约与 `FastScanner` 异常不误删单测全绿 |
| **`L1-WP8B`** | `Features/DeepBase.Text.Pinyin.pas`（迁自 `DeepLaunch`，去 64 字符上限、可复用 scratch buffer、唯一名池索引）；`Features/DeepBase.WinService.Host.pas`（显式 `--service`/`--console`、checkpoint 心跳、可取消 `StopEvent`）；单测 | 中文/多音字/超长名/零热堆分配测试；SCM 状态机注入测试全绿 |
| **`L1-WP8C`** | `Features/DeepBase.IPC.NamedPipe.pas`（字节流 Overlapped、4B-LE `<=256KiB` 帧、`$00100083` DACL + Medium-IL SACL + `PIPE_REJECT_REMOTE_CLIENTS` + `FILE_FLAG_FIRST_PIPE_INSTANCE`、SCM 双向握手、`hello` 后模拟）；`Tools/IndexService/deepindex_client.py`；`Tests/Test.DeepBase.FS.NamedPipe.pas` + Python 互操作测试 | Delphi↔Python 64 位 `ctypes` 双向 Overlapped 短读/短写/取消/巨帧/断连/假服务拒绝/低完整性拒绝全部实测 PASS；**未过不得开放服务** |
| **`L1-WP8D`** | `Features/DeepBase.FS.NtfsIndex.pas`（`INtfsVolumeBackend`、`FSCTL_ENUM_USN_DATA` V2/V3 128-bit、`FileIdExtdDirectoryInfo` 批量补全、`OpenFileById` 多硬链接冲突校正、`FSCTL_READ_USN_JOURNAL` 双水位 + `max(FirstUsn, LowestValidUsn)`）；`Tests/Test.DeepBase.FS.NtfsIndex.pas` | 纯无头合成卷全绿：V2/V3、截断、未知版本、FRN 序列号复用、3 硬链接冲突校正、同 `JournalID` 滚动截断（`LowestValidUsn <= Start < FirstUsn`）触发重建、长开写入周期复核 |
| **`L1-WP8E`** | `Tools/IndexService/IndexSvc.Engine.pas`（SoA `Object+Edge`、唯一名池拼音索引、非锁内防重解析点逐级可见性校验、逻辑变更环与父目录 `reconcile_scopes`、目录版本化 `scan_tree`）；`Tools/IndexService/IndexSvc.Snapshot.pas`（`AppliedUsn` + CRC32C 原子快照、重启新 `ChangeLogEpochGuid`）；`Tests/Test.DeepBase.FS.IndexEngine.pas` | 并发增删移/ACL 变更下稳定枚举与静止全扫集合完全一致；跨重启旧 cursor 100% 返 `resync_required`；断电/损坏快照故障注入回退冷建；孤立 UTF-16 代理码元零碰撞 |
| **`L1-WP8F`** | `Tools/IndexService/IndexSvc.RpcServer.pas`（快/慢双队列、5 个 RPC、`visible_external_hardlink_*`）；`IndexSvc.Installer.pas`（`--install/--upgrade/--uninstall/--status`、受保护目录 ACL）；`DeepIndexSvc.dpr`；`Features/DeepBase.FS.IndexClient.pas`；`Scripts/build_index_service_win64.ps1` | `DeepIndexSvc.exe` 独立编译 0 warning；`.map` + PE 导入 0 VCL/Indy/Commerce/Everything/FileWatcher；`IDbFsIndexClient` 按能力路由与拒旁路单测全绿 |
| **`L1-WP8G`** | `Scripts/run_fs_index_hyperv_gate.ps1`（独立 HyperVTester 门禁调度，**不走 `run_tests.ps1:1103` 直跑宿主机**）+ 1M/5M 合成压测与 500k 慢流内存基准 + 异族免费模型 SPW H5 只读盲审 | 先完成外部 `D:\_Progs\00Common\HyperVTester` 专用 profile `deepbase.fsindex.gate.v1`（受控部署动作：隔离临时 NTFS VHDX 卷 + 双本地账号 + 管理员权）登记，再跑通全部实盘/安全/SCM 门禁并输出四件套报主控签发 **`Gate-H5`** |

---

## §5 四层验收矩阵

1. **纯 CLI 无头单测（零管理员权、零宿主机 C: 依赖）**：
   - 协议与编解码：4B-LE 截断/0 字节/`>256KiB`/非法 UTF-8/缺 `end` 帧拒收、`utf16le_b64` 孤立代理无碰撞、`safe_for_reconcile` 与多原因 `completeness_reasons` 矩阵。
   - NTFS 合成卷与状态机：V2/V3 128-bit ID、3 硬链接跨 2 目录（搜出 3 条、唯一对象分配计 1 次、冲突属性走 `OpenFileById`）、同 `JournalID` 小日志滚动截断强制重建、重启刷新 `ChangeLogEpochGuid` 拒收旧 cursor、目录内/移入/移出/删父/改根 6 类 `reconcile_scopes`、并发变异目录版本化枚举（`[A,B,C]` 移走 `A` 绝不跳过 `B`）与静止全扫等价。
   - 拼音与 `FastScanner`：超 64 字符、多音字、唯一名池索引、零热堆分配；`FastScanner` 目录失败/跟随身份失败均标 `scPartial` 绝不误报 `scComplete`。
2. **跨语言管道安全与互操作测试（Delphi + Python 3 `ctypes`）**：
   - 标准用户 / 非提升管理员（Medium-IL）经 SCM 握手连接成功；Low-IL / AppContainer 拒绝；跨用户目录（`UserA` vs `UserB`）在 `search` / `scan_tree` / `changes` / `stats`（含已删事件与外部硬链接）零泄漏；`PIPE_REJECT_REMOTE_CLIENTS` 拒绝；未注册假服务管道进程拒收（`erUntrustedServer`）；服务重启过渡期拒收；`$00100083` 掩码下不调 `SetNamedPipeHandleState`；500k 条慢读、中途取消与服务停机内存有界且无挂死。
3. **HyperVTester 专用隔离池实盘验收（`deepbase.fsindex.gate.v1`，禁止宿主机实跑）**：
   - 外部前置动作：按 [PROFILES.md](file:///D:/_Progs/00Common/HyperVTester/docs/PROFILES.md#L49) 在 `HyperVTester` 登记带临时 VHDX NTFS 卷与双账号的专用 profile。
   - 实盘验证：真实 NTFS 卷建库 + 小容量 USN 日志滚动截断 + 真实硬链接/Junction/MountPoint/稀疏与压缩文件 + 移动十万文件目录跨 scope 与独立全扫差分一致 + 强杀服务快照恢复 + SCM `--install / --upgrade / --uninstall` 全生命周期 + 1M/5M 合成基准（记录冷建、`P50/P95/P99`、并发 500k 流 RSS）。
4. **收口四件套（报主控签发 **`Gate-H5`**）**：
   - Commit SHA（每切片 UTF-8 BOM + `odd-gate` 0 finding、无 `--no-verify`）+ CLI/Python/VM 原始日志 + 1M/5M 实测基准表（含 RSS `<= 100 MB / 1M` 核验）+ 异族免费/套餐模型 SPW H5 只读盲审回执 + `not_verified` 诚实清单。

---

## §6 下游阻塞前置与交接契约（`Gate-H5` 解锁清单，不并入 `DeepBase L1-WP8`）

以下四项均归属各自产品仓独立 WP，严禁在 `DeepBase L1-WP8` 内越仓修改；且第 1 项为 `DeepSync` 与 `bcw-tool` 切换的**硬阻塞前置**：

1. **`DeepSync` 独立止血与高性能 UAC 版工单（`DS-WP1`，并行推进中）**：
   - 权威工单：[WORKORDER_DEEPSYNC_DS_WP1_HOTFIX_AND_HIGHPERF_UAC_20261222.md](file:///D:/_Progs/02Business/DeepSync/docs/WORKORDER_DEEPSYNC_DS_WP1_HOTFIX_AND_HIGHPERF_UAC_20261222.md)。
   - `DS-WP1A`（与 `L1-WP8` 并行先行）：修复 [uSyncEngine.pas:1199,1248](file:///D:/_Progs/02Business/DeepSync/src/core/uSyncEngine.pas#L1199) 满 5000 条批刷清空后全删任务基线（`P0-08`）+ `:1522` 静默吞错 + `:1074` DFS 序与 SQLite 路径序错配误删（`P0-07`），抽出 `uSyncBaselineReconciler.pas` 将 `uSyncEngine.pas` 瘦身至 `< 2,850` 行，并完成 `4999 / 5000 / 5001 / 12005` 条与中途失败基线保护、`Glob` 规则差分及高性能 UAC 启停壳。
   - `DS-WP1B`（待 **`Gate-H5`** 签发后合龙）：接通 `DeepBase.FS.IndexClient`（`scan_tree` + `changes` + `reconcile_scopes` + `safe_for_reconcile`）并随包提供 `DeepIndexSvc.exe` 与一键 UAC 启停脚本。
2. **`DeepLaunch` 接入单**：删除本地 `PinyinMatcher.pas` 改引 `DeepBase.Text.Pinyin`；全盘 Provider 切入 `DeepBase.FS.IndexClient`（服务端拼音召回 + 客户端 Frecency 精排；保留 `DeepBase.Everything.Ipc` 为用户显式可选兼容适配器）。
3. **`bcw-tool`（`BetterCiv`）接入单**：在 [asset_tree.py:815,1024](file:///D:/_Progs/.BetterCiv/03_指挥脚本/asset_tree/asset_tree.py#L815) `_run_l1_deepsync` / `observe` 接入 `deepindex_client.py`（单连接多 scope、按 `(source_id, canonical_root, policy_digest, mode)` 隔离游标、首次 seed 零事件、L2 台账落盘后二阶段确认游标、同步修复 `:516` 目录移动后代更新与 `:897` `UNIQUE` 重试漏收事件；回退旧 CLI 时严格隔离两套基线进度）。
4. **`DeepMoveC` 接入单**：替换 [uDiskAnalyzer.pas:343](file:///D:/_Progs/02Business/DeepMoveC/uDiskAnalyzer.pas#L343) 与 `uDuplicateFileDetector.pas` 为 `DeepBase.FS.IndexClient` `stats(tree|top_files|size_groups)`，诚实展示路径逻辑字节、唯一对象分配字节、可见外部硬链接、云占位字节与拒绝访问目录数，严守 [uMain.pas:1084](file:///D:/_Progs/02Business/DeepMoveC/uMain.pas#L1084) 免提权启动与按需 UAC 边界。
