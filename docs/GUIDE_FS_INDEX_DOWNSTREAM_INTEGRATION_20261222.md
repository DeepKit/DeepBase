# DeepBase 跨进程 NTFS 文件索引底座（`L1-WP8` / `DeepIndexSvc`）下游整合指南

> **状态**：**正式发布版（Gate-H5 已签发放行 · 2026-12-22）**。  
> **基线提交**：`DeepBase master @ b24f66ca4ed2e172c426ec69c492965ed151a2a9`（合入 `L1-WP8 @ a2b37d83` + `CU-WP0/WP1 @ 5be43fca`，`WO-DEEPBASE-L1-WP8 V3.1` 冻结契约）。  
> **适用对象**：`#04 DeepSync`、`#05 DeepLaunch`、`#07 DeepMoveC`、`bcw-tool`、`#16 AsTold`、`#09 DeepCharset`、`#15 DeepRW`、`#18 AsWish`、`#14 DueRun`。

---

## 1. 双层架构与零 UAC / 高性能 UAC 边界（Tier-0 vs Tier-1）

`DeepBase` 文件索引底座采用**严格双层设计**，零静态 Everything 依赖，零 `Vcl.*` / `Indy` / `Commerce` / `FileWatcher` 依赖：

| 层级 | 权限需求 | 组成单元 | 典型场景与语义边界 |
| --- | --- | --- | --- |
| **Tier-0（默认免 UAC 便携层）** | 标准用户（零弹窗） | `DeepBase.FS.FastScanner`（`ScanDirectoryEx`）+ `DeepBase.FS.Glob`（`TDbGlob`）+ `DeepBase.Text.Pinyin`；用户显式勾选时可选注入 `TDbEverythingSearchHook`（**仅限 `capSearch`**） | 绿色免安装默认冷启动、局部目录精确扫描；遇到 `scPartial` / 权限受限目录时 `SafeForReconcile = False`，绝不误删 |
| **Tier-1（显式 UAC 高性能共享服务层）** | 一次 UAC 提权安装为 `LocalSystem` 服务（`DeepBaseFsIndexSvc`） | 守护进程 `DeepIndexSvc.exe`（仅链接 `advapi32` / `kernel32` / `oleaut32` / `user32` 4 个系统 DLL）+ 命名管道 `\\.\pipe\DeepBase.FsIndex.v1` + `DeepBase.FS.IndexClient` / `deepindex_client.py` | 毫秒级全盘/子树文件名与拼音检索（Step 2 `vsBuildingSkeleton` 即刻可搜）、`scan_tree` 基线建表、USN 秒级 `changes` 增量同步、硬链接去重 `stats` |

### 安全铁律（Fail-Closed 非降级红线）

- 命名管道客户端固定使用精确访问掩码 **`$00100083`**（`SYNCHRONIZE | FILE_READ_DATA | FILE_WRITE_DATA | FILE_READ_ATTRIBUTES`），**严禁调用 `SetNamedPipeHandleState`**。
- `smService` 模式执行**两阶段 SCM PID 校验** + **受保护镜像路径与非重解析点校验**；`smSameUser` 仅限控制台调试模式（校验对端与当前进程同 SID）。
- 帧格式：4 字节小端 `uint32` 长度头 + 严格 UTF-8 JSON，单帧上限 **`262144` 字节（256 KiB）**，`hello` 请求上限 **`16384` 字节（16 KiB）**。
- **允许回退 `Tier-0` 的唯一条件**：`CanFallbackToTier0(ErrReason, AllowTier0Fallback)` 返回 `True`——即 **`ErrorReason in [erServiceNotInstalled, erServiceStopped]` 且 `AllowTier0Fallback = True`**。
- **严禁静默降级**：遇到以下任一错误必须立即中止并显式报告用户/调用方，禁止绕回 `Tier-0` 或 `EverythingHook`：
  - `erAccessDenied`
  - `erUntrustedServer`
  - `erServiceTransitioning`
  - `erVersionMismatch`
  - `erProtocolError`

---

## 2. 包归属与单向依赖白名单（`Scripts/v2/package-dag.json`）

下游仓**严禁反向修改 `DeepBase`**，按如下包边界与路径引用：

| 包 / 产物 | 单元 / 文件路径 | 关键依赖与隔离约束 |
| --- | --- | --- |
| `DeepBaseCore.dpk` | `Core/DeepBase.FS.IndexContract.pas` | 纯 RTL，零 `Winapi.*` / `Vcl.*` / `FMX.*` / `FireDAC*` / `System.Masks` |
| `DeepBaseCore.dpk` | `Core/DeepBase.FS.Glob.pas` | 纯 RTL，确定性 `O(N*M)` 迭代 DP 匹配（零回溯爆炸） |
| `DeepBasePlatform.dpk` | `Features/DeepBase.FS.IndexClient.pas` | 统一门面 `IDbFsIndexClient` / `TDbFsIndexClient`，零 `Vcl.*` |
| `DeepBasePlatform.dpk` | `Features/DeepBase.FS.FastScanner.pas` | `FindFirstFileExW` + `TDbScanCompletion`（零 `FileWatcher` 耦合） |
| `DeepBasePlatform.dpk` | `Features/DeepBase.Text.Pinyin.pas` | Win32 NLS 拼音匹配、复用 `TDbPinyinScratch` 与紧凑 `TDbPinyinNamePool` |
| `DeepBasePlatform.dpk` | `Features/DeepBase.IPC.NamedPipe.pas` | Overlapped 字节流命名管道、两阶段 SCM 鉴权 |
| `DeepBasePlatform.dpk` | `Features/DeepBase.WinService.Host.pas` | 显式启动模式（`--service` / `--console` / `--install` / `--upgrade` / `--uninstall` / `--status`） |
| `DeepBasePlatform.dpk` | `Features/DeepBase.FS.NtfsIndex.pas` | NTFS MFT / USN 枚举与内核句柄校验 |
| 独立服务 EXE | `Tools/IndexService/DeepIndexSvc.dpr` -> `BuildOutput\index-service\DeepIndexSvc.exe` | 静态闭合 62 单元、4 系统 DLL，零 `Vcl.*` / `Indy` / `Commerce` / `Everything` / `FileWatcher` |
| Python 3 客户端 | `Tools/IndexService/deepindex_client.py` | 零第三方依赖（仅 Python 3 标准库 + `ctypes` Win64 Overlapped Pipe） |

---

## 3. Delphi 标准接入范式

### 3.1 初始化 `IDbFsIndexClient`

```pascal
uses
  DeepBase.FS.IndexContract,
  DeepBase.FS.IndexClient;

function CreateDefaultIndexClient(AllowTier0: Boolean = True;
  const EverythingHook: TDbEverythingSearchHook = nil): IDbFsIndexClient;
var
  Opts: TDbFsIndexClientOptions;
begin
  Opts := TDbFsIndexClientOptions.DefaultService(AllowTier0);
  // 仅在用户显式勾选且提供回调时启用 Everything 搜索辅助（不影响 scan_tree / changes / stats）
  Opts.AllowEverythingForSearch := Assigned(EverythingHook);
  Result := TDbFsIndexClient.Create(Opts, nil, EverythingHook);
end;

// 控制台自测 / 同用户调试态（--console 启动）：
// Opts := TDbFsIndexClientOptions.DefaultSameUser('\\.\pipe\DeepBase.FsIndex.Test', False);
```

### 3.2 即时文件名 + 拼音检索（`Search` — `#05 DeepLaunch` / `bcw-tool`）

关键契约（`WO-DEEPBASE-L1-WP8 V3.1`）：
- **无全局 `TotalCount` 字段**：`TDbFsSearchResult` 刻意不提供总数，分页与预算状态仅读 **`HasMore`** 与 **`TruncatedByBudget`**（后端采用惰性 Top-K `Limit + 1` 句柄链 ACL 鉴权）。
- **Step 2 即刻可搜**：设 `AllowSkeletonPreview := True` 时，卷处于 `vsBuildingSkeleton` / `vsHydratingMeta` 阶段即可返回文件名/拼音命中；可通过 `Item.MetaAvailable` 决定是否暂缓显示文件大小与时间。
- **孤立 UTF-16 代理项无损还原**：设 `SupportsUtf16B64 := True`；当 `Item.NameEncoding = neUtf16LeB64` 时，用 `TryDecodeUtf16LeBase64(Item.PathUtf16B64, RawPath)` 还原原始 NTFS 名称。

```pascal
var
  Client: IDbFsIndexClient;
  Req: TDbFsSearchRequest;
  Res: TDbFsSearchResult;
  Item: TDbFsSearchItem;
  DisplayPath: string;
begin
  Client := CreateDefaultIndexClient(True);
  Req := TDbFsSearchRequest.Default('bb'); // 命中 报表_2026.txt 等
  Req.RootPath := 'C:\Users';
  Req.Limit := 50;
  Req.UsePinyin := True;
  Req.AllowSkeletonPreview := True;
  Req.SupportsUtf16B64 := True;
  Req.Sort := ssRelevance;

  Res := Client.Search(Req);
  if not Res.Ok then
  begin
    // erAccessDenied / erUntrustedServer / erServiceTransitioning 等必须显式上报，禁降级
    raise Exception.CreateFmt('Search failed [%s]: %s',
      [FsErrorReasonToStr(Res.ErrorReason), Res.ErrorMessage]);
  end;

  for Item in Res.Items do
  begin
    if (Item.NameEncoding = neUtf16LeB64) and
       TryDecodeUtf16LeBase64(Item.PathUtf16B64, DisplayPath) then
      { 使用 DisplayPath }
    else
      DisplayPath := Item.Path;
  end;
  // 若 Res.HasMore = True 可提示继续收窄关键词；若 Res.TruncatedByBudget = True 提示预算截断
end;
```

### 3.3 增量同步与两阶段安全删除对账（`ScanTree` + `Changes` — `#04 DeepSync`）

**绝对红线**：禁止在 `ScanTree` 未完整成功前直接根据差集删除 SQLite 基线记录。必须先流式写入 `staging` 临时表，再检查 `SafeForReconcile` 与 `ResyncRequired`：

```pascal
// 步骤 A：全量建基线 -> 写入 SQLite file_states_staging
var
  ScanReq: TDbFsScanTreeRequest;
  ScanRes: TDbFsScanTreeResult;
begin
  ScanReq := TDbFsScanTreeRequest.Default(SyncRoot);
  ScanReq.IncludeFiles := True;
  ScanReq.IncludeDirs := True;
  ScanReq.ExcludeGlobs := TranslatedGlobs; // 经 DeepBase.FS.Glob.TDbGlob.IsValid 校验
  ScanReq.SupportsUtf16B64 := True;
  ScanReq.PolicyDigest := ComputeRuleDigest(TranslatedGlobs);

  ScanRes := Client.ScanTree(ScanReq,
    function(const Batch: TArray<TDbFsTreeItem>): Boolean
    begin
      StageBatchIntoSqlite(Batch); // 返回 False 可取消流
      Result := True;
    end);

  if not ScanRes.Ok then
    Exit; // 显式记录错误并保留旧基线

  // 两阶段安全删除守卫：仅当 Ok + SafeForReconcile + 未要求 Resync 时允许差集 DELETE
  if ScanRes.SafeForReconcile and (not ScanRes.ResyncRequired) then
  begin
    CommitStagingAndDeleteMissing(ScanRes.Cursor);
    SavedCursor := ScanRes.Cursor;
  end
  else
  begin
    UpsertStagingWithoutDeletes; // 仅增改，绝不清空/误删基线
    LogIncompleteReasons(ScanRes.CompletenessReasons);
  end;
end;

// 步骤 B：后续同步周期走 USN 秒级增量 Changes
var
  ChReq: TDbFsChangesRequest;
  ChRes: TDbFsChangesResult;
  ScopeDir: string;
begin
  ChReq := TDbFsChangesRequest.Default(SyncRoot, SavedCursor); // 自动继承 Cursor.PolicyDigest
  ChReq.MaxEvents := 1024;
  ChReq.SupportsUtf16B64 := True;
  // 如本地规则摘要变化可显式覆盖：ChReq.PolicyDigest := CurrentRuleDigest; 不一致将返回 ResyncRequired=True (erResyncRequired)

  ChRes := Client.Changes(ChReq);
  if (not ChRes.Ok) then
  begin
    if ChRes.ErrorReason = erResyncRequired then
      RunFullScanTreeBaseline
    else
      ReportHardError(ChRes.ErrorReason, ChRes.ErrorMessage);
    Exit;
  end;

  if ChRes.ResyncRequired or ChRes.RootIdentityChanged then
  begin
    // 服务升级旋转 ChangeLogEpochGuid、USN 环溢出或根目录被替换时自动重建基线
    RunFullScanTreeBaseline;
    Exit;
  end;

  ApplyDeltaEvents(ChRes.Events);
  for ScopeDir in ChRes.ReconcileScopes do
    TargetedFastScanScope(ScopeDir); // 局部脏子树定向补扫

  if ChRes.SafeForReconcile then
    SavedCursor := ChRes.Cursor;
end;
```

> `L1-WP8.1` 契约补充：`ScanTree` 完整透传 `TDbFsTreeItem` 的 `ParentFileId`、`IsReparsePoint`、`IsCloudPlaceholder`、`Attributes`、`EndOfFile`、`AllocationSize`、`LastWriteTimeUtc` 与 `MetaAvailable`（若旧线缆缺失 `meta_available` 但存在 `end_of_file` 则默认置 `True`）；`EngineChanges` 按 `Req.RootPath` 子树三态分类（`psInside` / `psProvablyOutside` / `psUnknown`）过滤整卷级杂音，子树外并发写入零事件、零外部 ACL 系统调用且不置 `ResyncRequired`；`TDbFsChangesRequest.PolicyDigest` 默认取自 `ACursor.PolicyDigest`，显式改换将触发 `erResyncRequired`。

### 3.4 空间占用与硬链接去重统计（`Stats` — `#07 DeepMoveC`）

- 支持三种模式：`skTree`（目录总计）、`skTopFiles`（最大文件 Top-N）、`skSizeGroups`（同大小分组供后续按需哈希）。
- **V1 刻意不提供 `ReclaimableBytes` 字段**（防止共享硬链接被误标为“删除即可腾出空间”）。UI 应清晰区分：
  - `PathLogicalBytes`：路径视图逻辑字节数之和（含硬链接重复计数）
  - `UniqueAllocatedBytes`：按 `(VolumeGuid, FileId128)` 去重后的实际分配字节数
  - `CloudPlaceholderBytes`：云盘占位文件字节数
  - `DeniedDirCount`：无权访问目录数（用于提示“统计不含受限目录”）
  - `VisibleExternalHardlinkKnown` / `VisibleExternalHardlinkCount` / `VisibleExternalHardlinkBytes`：可见外部硬链接信息

```pascal
var
  Req: TDbFsStatsRequest;
  Res: TDbFsStatsResult;
begin
  Req := TDbFsStatsRequest.Default('C:\Users\me\Downloads', skTree);
  Req.TopLimit := 100;
  Req.MinSizeBytes := 1048576;
  Res := Client.Stats(Req);
  if Res.Ok then
    ShowStats(Res.PathLogicalBytes, Res.UniqueAllocatedBytes,
      Res.CloudPlaceholderBytes, Res.DeniedDirCount);
end;
```

### 3.5 纯 `Tier-0` 目录扫描硬化（`DeepBase.FS.FastScanner.ScanDirectoryEx`）

脱离服务或作为 `ReconcileScopes` 局部补扫时，统一改用 `ScanDirectoryEx`（旧 `ScanDirectory` 仅返回 `Boolean`，新代码推荐读 `TDbScanSummary.Completion`）：

```pascal
uses
  DeepBase.FS.FastScanner,
  DeepBase.FS.Glob;

var
  Opts: TDbScanOptions;
  Sum: TDbScanSummary;
begin
  Opts := TDbScanOptions.Default;
  Opts.FollowReparsePoints := False; // 默认不穿透目录联接/符号链接，防环路与越界

  Sum := ScanDirectoryEx(RootDir, Opts,
    function(const Entry: TDbScanEntry): Boolean
    begin
      if TDbGlob.MatchesPath(Entry.Path, '**/node_modules/**') then
        Exit(True);
      CollectEntry(Entry);
      Result := True;
    end,
    function(const DirPath: string; ErrorCode: Cardinal): TDbScanErrorAction
    begin
      Result := seaSkipSubtree; // 任意跳错都会使 Sum.Completion 变为 scPartial
    end,
    function(const DirPath: string): Boolean
    begin
      // 返回 False 直接剪枝该子树，零递归进入
      Result := not TDbGlob.MatchesPath(DirPath, 'node_modules/');
    end);

  // 仅 scComplete 允许执行删除差集对账；scPartial / scCancelled / scFailed 必须 fail-closed
  SafeToDeleteMissing := (Sum.Completion = scComplete);
end;
```

### 3.6 零热分配拼音匹配（`DeepBase.Text.Pinyin`）

- 无汉字字符串**不会**写入 `TDbPinyinNamePool`（节省内存，支撑 `<= 100 MB / 1M` 对象预算）。
- 热循环内复用调用方持有的 `TDbPinyinScratch`：

```pascal
uses
  DeepBase.Text.Pinyin;

var
  Scratch: TDbPinyinScratch;
  Compiled: TDbPinyinCompiled;
  Kind: TDbPinyinMatchKind;
begin
  EnsurePinyinReady;
  Compiled := CompilePinyinText('报表_2026.txt');
  if MatchPinyinTokensScratch('bb', Compiled, Scratch, Kind) then
    { 命中：Kind = pmkAcronymPrefix / pmkWordBoundaryAcronym 等 };
end;
```

大量条目重复检索请使用 `TDbPinyinNamePool.AddName(NameId, Name)` + `MatchNameId(NameId, LowerQuery, Scratch, Kind)`（紧凑 `Word` 音节索引，无 64 字符/token 硬上限）。

### 3.7 旧通配符 / 正则规则向 `DeepBase.FS.Glob`（`TDbGlob`）迁移对照表

`TDbGlob.MatchesPath(Path, Pattern, IgnoreCase = True)` 语义严格如下（来源：`Core/DeepBase.FS.Glob.pas` 头文件契约）：

| 旧规则意图 | 旧写法示例 | `DeepBase.FS.Glob` 推荐写法 | 匹配说明 |
| --- | --- | --- | --- |
| 任意层级按后缀/文件名忽略 | `*.tmp`、`*.dcu` | `*.tmp`、`*.dcu` | 相对**单段**模式自动匹配 basename（任意深度） |
| 任意层级目录名忽略 | `node_modules\`、`build\` | `node_modules/`、`build/` 或 `bin/Win64/` | 相对**尾斜杠**模式匹配任意连续目录段及其子孙 |
| 任意层级目录通配 | `pytest-*\` | `pytest-*/` | 支持 `*`（单段内）、`?`（单字符）、`[a-z]`/`[!a-z]`/`[^a-z]` |
| 仅相对根开始的特定子路径 | `src\*.pas` | `src/*.pas` | 相对**多段且无尾斜杠**默认从 `Path` 起点锚定 |
| 任意位置的相对多段路径 | `*\docs\*.md` | `**/docs/**/*.md` | `**` 匹配 0 个及以上完整路径段 |
| 绝对盘符 / UNC 路径 | `C:\Temp\*`、`\\srv\share\log\` | `C:\Temp\*`、`\\srv\share\log/` | 自动锚定盘符或 UNC 前缀，内置归一化 `\\?\` |

入参前建议统一调用 `TDbGlob.IsValid(Pattern, ErrText)` 做规则静态校验。

---

## 4. Python 3 零依赖接入范式（`Tools/IndexService/deepindex_client.py`）

适用于 `bcw-tool`、`#14 DueRun` 等 Python 自动化工具（纯标准库 + `ctypes`）：

```python
import sys
sys.path.insert(0, r"D:\_Progs\02Business\DeepBase\Tools\IndexService")

from deepindex_client import DeepIndexClient, DeepIndexError, decode_utf16le_b64

try:
    with DeepIndexClient() as cli:
        info = cli.hello(client_name="bcw-tool")

        # 1. 搜索（无 total_count，检查 has_more / truncated_by_budget）
        sres = cli.search("bb", root_path=r"C:\Users", limit=50, use_pinyin=True)
        for item in sres["items"]:
            path = (
                decode_utf16le_b64(item["path_utf16_b64"])
                if item.get("name_encoding") == "utf16le_b64"
                else item["path"]
            )
            print(path)

        # 2. 流式 scan_tree（生成器返回 end 帧元数据）
        gen = cli.scan_tree(r"D:\Workspace", exclude_globs=["node_modules/", "*.tmp"])
        items = []
        while True:
            try:
                batch = next(gen)
                items.extend(batch.get("items", []))
            except StopIteration as stop:
                end = stop.value or {}
                safe = bool(end.get("safe_for_reconcile"))
                cursor = end.get("cursor")
                break

        # 3. 增量 changes（policy_digest 默认沿用 cursor["policy_digest"]；变更时触发 resync_required）
        cres = cli.changes(r"D:\Workspace", cursor=cursor, max_events=1024, policy_digest=cursor.get("policy_digest"))

        # 4. 硬链接去重 stats（无 reclaimable_bytes）
        st = cli.stats(r"D:\Workspace", kind="tree")

except DeepIndexError as err:
    if err.reason in ("service_not_installed", "service_stopped"):
        # 允许回退本地 Tier-0 扫描
        fallback_local_scan()
    else:
        # access_denied / untrusted_server / service_transitioning / protocol_error 必须 fail-closed
        raise
```

> 同用户控制台测试示例：`DeepIndexClient(pipe_name=r"\\.\pipe\DeepBase.FsIndex.Test", server_mode="same_user")`。

---

## 5. 高性能 UAC 服务安装、升级、自检与卸载规范

受保护位置与运行目录：
- 服务名：**`DeepBaseFsIndexSvc`**
- 命名管道：**`\\.\pipe\DeepBase.FsIndex.v1`**
- 建议受保护安装路径：**`%ProgramFiles%\DeepBase\IndexSvc\DeepIndexSvc.exe`**（安装器校验目标路径安全属性，拒绝重解析点）
- 数据与快照目录：**`%ProgramData%\DeepBase\IndexSvc\`**（`coldbuild.log` 达到 `2 MiB` 自动轮转为 `.old`，防磁盘膨胀）

### `DeepIndexSvc.exe` CLI 命令全表（`DeepBase.WinService.Host.pas` + `DeepIndexSvc.dpr`）

| 命令 | 权限 | 行为说明 | 退出码 |
| --- | --- | --- | --- |
| `DeepIndexSvc.exe --install` | 管理员 (UAC) | 将服务注册为受保护路径 `LocalSystem` Windows Service 并启动 | `0` 成功 / `2` 失败 |
| `DeepIndexSvc.exe --upgrade` | 管理员 (UAC) | 刷盘快照后升级并重载（实测 `~1s` 恢复），**自动旋转 `ChangeLogEpochGuid`**，使客户端旧游标安全触发 `resync_required=true` | `0` 成功 / `2` 失败 |
| `DeepIndexSvc.exe --status` | 标准用户 | 查询服务运行状态与信息 | `0` / SCM 状态码 |
| `DeepIndexSvc.exe --uninstall` | 管理员 (UAC) | 停止并移除服务，保留快照数据 | `0` 成功 / `2` 失败 |
| `DeepIndexSvc.exe --uninstall --purge-data` | 管理员 (UAC) | 停止、移除服务并彻底清理 `%ProgramData%\DeepBase\IndexSvc\` 零残留 | `0` 成功 / `2` 失败 |
| `DeepIndexSvc.exe --service [--volumes C:,D:]` | SCM 专用 | 仅限 Windows SCM 拉起；非 SCM 启动立即非零退出，绝不静默回退控制台 | `0` / Win32 错误码 |
| `DeepIndexSvc.exe --console [--pipe-name <p>] [--data-dir <d>] [--volumes C:,D:]` | 当前用户 | 调试/隔离测试态，以 `smSameUser` 模式监听指定管道与卷列表 | `0` / 非零 |

### 应用内 UAC 提权交互规范（如 `#04 DeepSync` 高性能极速版）

1. 默认安装/首启保持**零 UAC `Tier-0`**；仅在用户主动点击「启用高性能极速模式（需管理员权限）」或运行随包 `enable-highperf-uac.cmd` 时，调用 `ShellExecuteExW` 动词 `'runas'` 拉起 `DeepIndexSvc.exe --install`。
2. 用户点击 UAC「否」（`ERROR_CANCELLED = 1223`）时，平滑保持 `Tier-0`，**严禁报错崩溃或死循环重新弹框**。
3. 必须随包附带「停用/卸载高性能服务」入口或 `disable-highperf-uac.cmd`（调用 `--uninstall` / `--uninstall --purge-data`），保障随时可零残留退回绿色便携态。
4. 实测内存参考（`L1-WP8G` 压测）：`1M` 对象常驻 RSS 增量 **`88.59 MB`**（`92.9 B/obj`，优于 `<= 100 MB / 1M` 红线）；`5M` 对象 RSS 增量 **`369.28 MB`**（`77.4 B/obj`）；500k 慢速流式读取内存增量仅 `1.22 MB ~ 4.60 MB`。

---

## 6. 分梯队下游应用接入清单与验收门禁

### 第一梯队（直接重大收益）
- **`#04 DeepSync`（`DS-WP1B`）**：在 `uSyncHighPerfEngine.pas` 挂载 `TDbFsIndexClient`（`ScanTree` -> `file_states_staging` + `SafeForReconcile` 删除守卫；`Changes` + `ReconcileScopes` + `ResyncRequired` 全量回退），打包 `DeepIndexSvc.exe` + `enable-highperf-uac.cmd` / `disable-highperf-uac.cmd`，保留默认零 UAC 便携路径。
- **`#05 DeepLaunch`**：搜索热路径改接 `Client.Search`（`AllowSkeletonPreview=True`、`UsePinyin=True`、不展示虚构总数，支持 `HasMore`）；未装服务时静默回退现有 `Tier-0` / 可选 `EverythingHook`。
- **`#07 DeepMoveC`**：大目录分析切入 `Client.Stats(skTree | skTopFiles | skSizeGroups)`，展示 `UniqueAllocatedBytes` 与 `DeniedDirCount`，严禁计算或承诺 `ReclaimableBytes`。
- **`bcw-tool`（Python 工具集）**：直接引入 `Tools/IndexService/deepindex_client.py` 替代全盘递归 `os.walk` / `rglob`。

### 第二梯队（按需复用窄原语）
- **`#16 AsTold`**：文件类原子接 `ScanDirectoryEx` / `TDbFsIndexClient.Search`，杜绝跨盘全量盲扫。
- **`#09 DeepCharset`**：批量转码枚举迁移至 `ScanDirectoryEx` + `TDbGlob`，保留 `scPartial` 告警。
- **`#15 DeepRW`**：语料/文献目录扫描接 `ScanDirectoryEx` + `TDbGlob`，可选接 `Stats(skSizeGroups)`。
- **`#18 AsWish`**：资产检索复用 `DeepBase.Text.Pinyin`（`TDbPinyinScratch`）与 `TDbGlob`。
- **`#14 DueRun`**：周期性巡检/磁盘扫描脚本复用 `deepindex_client.py`（注意严禁重启宿主机现役 `:3777` 守护）。

### 验收门禁（铁律）
1. **禁止宿主机桌面弹 UAC 或跑 GUI/服务安装测试**：一切 `DeepIndexSvc.exe --install / --upgrade / --uninstall` 实机联调与 GUI 回归必须走 `D:\_Progs\02Business\docs\bin\hvrun.cmd` 四机隔离池（`deepbase.fsindex.gate.v1`、`deepsync.gui.gate.v1` 等）。
2. 下游单测需覆盖三类负测：`erServiceNotInstalled` / `erServiceStopped` 正常回退 `Tier-0`；`erAccessDenied` / `erUntrustedServer` / `erServiceTransitioning` 严格 Fail-Closed；`SafeForReconcile = False` 或 `scPartial` 绝不触发 SQLite 删除。
3. 静态依赖复查：下游编译不得拉入 `Everything*.dll` 或因 `DeepBase.FS.IndexClient` 意外引入 `Vcl.*` / `Indy`。
