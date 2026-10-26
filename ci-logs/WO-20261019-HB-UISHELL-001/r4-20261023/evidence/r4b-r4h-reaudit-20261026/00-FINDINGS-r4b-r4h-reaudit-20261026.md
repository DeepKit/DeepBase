# R4-B/C/F/G/H 逐项复验（2026-10-26，当前 HEAD `3a6f046`）

WO-20261019-HB-UISHELL-001 §17.3 B / C / F / G / H 四项。

## 0. 结论摘要

| 项 | 结论 | 证据 |
|---|---|---|
| R4-B 稳定身份与执行范围 | **闭合** | 代码级：长度前缀编码 + `FromRowIndexDisguised` 抛异常 + Grid 无身份宁可少选；运行级 `state` 模式 20/0 |
| R4-C 唯一命令执行门 | **闭合** | 代码级：唯一 `ExecuteBinding` 路径 + `RegistrationId` 执行前复核 + 回调在锁外；运行级 `command` 模式 23/0 |
| R4-F UIA/主题/原契约余项 | **部分闭合，4 条真实红** | 7 模式中 5 个相关模式全绿；`R4DpiThemeAudit` 48 项 **FAIL=5**，其中 4 条是 R4-D5 自动高对比 OFF 转换的真实红 |
| R4-G 运行入口与质量门禁 | **闭合** | `desktop-choice` 4/0；7 模式均显式声明 mode 参、零断言入口单独记为 `ENTRY \| missing mode argument` |
| R4-H 一次性复核与回写 | **未完成** | 210 项全量探针与外部双端链本轮未重跑（见 §5） |

本文件 0 个 Markdown 链接。原始证据一律不修改；冲突处以本文件为准，原文件留作历史状态记录。

## 1. 复验方法与可信度

编译与运行全部在**仓库外 scratch** 进行，工作树零写入：

```
call <studio>\bin\rsvars.bat && <studio>\bin64\dcc64.exe -B -Q -N0<scratch>\dcu -E<scratch>\out \
  -U"<repo>\Core;<repo>\VCL;<repo>\Features;<repo>\Persistence;<repo>\include" <entry>.dpr
```

- 编译器 `D:\Program Files (x86)\Embarcadero\Studio\37.0\bin64\dcc64.exe`，
  SHA-256 `BCCB18E940BFFECB9B1AE905F9F04E481A7A4EB37A1B6756C3D736A3EEDD8E39`，
  banner `Embarcadero Delphi for Win64 compiler version 37.0`
- 全部产物 PE Machine `0x8664`，逐个记录 SHA-256（见 `01-r3-modes-reaudit.json`）
- 运行统一 `cmd.exe /c "<exe> <mode> > <file> 2>&1"` 捕获 stdout；直接 PowerShell 管道在本沙箱被命名管道边界拦死，这是取证手段而非程序缺陷
- 判定不看退出码结案：同时满足 banner=37.0、编译 error_count=0、产物落盘且尺寸非平凡、PE=0x8664、运行退出码、stdout 与源码断言逐条对应

**为什么必须重跑**：`r4h-full-entry` 的旧证采集于 2026-10-23T15:22:48Z。自 `886258b` 至 HEAD 有 9 个提交改过被审源码（R4-D2/D3/D3A/D4/D5 系列）。旧证不能代表当前 HEAD。

## 2. R4-B：稳定身份与执行范围

### 2.1 代码级（`Core\DeepBase.HB.Selection.Types.pas`，16,496 B，SHA-256 `12C574F88CBE5D701F6DFC63BE47F321F225BFCA2FBCC97545D17F43E24E951B`）

**无歧义编码**——WO 要求「拒绝靠禁止某个合法分隔字符的局部补丁」。实现采用**长度前缀**分段，
不依赖任何分隔符，因此分隔符、空可选域、含分隔符的 Unicode 值都不可能串键：

```pascal
class function THbScopeKey.EncodeSegment(const AValue: string): string;
begin
  Result := IntToStr(Length(AValue)) + ':' + AValue;
end;

function THbScopeKey.KeyString: string;
begin
  Result := EncodeSegment(ScopeRef) + EncodeSegment(DataSourceRef) +
            EncodeSegment(ObjectRef) + 'v' + IntToStr(Version);
end;
```

**四字段全等比较**，版本参与身份，`Version` 不同即不同键：

```pascal
class operator THbScopeKey.Equal(const A, B: THbScopeKey): Boolean;
begin
  Result := (A.ScopeRef = B.ScopeRef) and (A.DataSourceRef = B.DataSourceRef) and
            (A.ObjectRef = B.ObjectRef) and (A.Version = B.Version);
end;
```

**行号禁止伪装对象 ID**——不是返回空，而是直接抛异常，让误用在测试里立刻炸：

```pascal
class function THbScopeKey.FromRowIndexDisguised(AIndex: Integer): THbScopeKey;
begin
  raise EHbInvalidScopeKeyException.CreateFmt(
    'Disguising row index %d as object ID is rejected. A valid ObjectRef must be provided.', [AIndex]);
end;
```

`THbScopeKey.Create` 对空 `ObjectRef` 同样抛异常，`IsValid` 判据是 `Trim(ObjectRef) <> ''`。

### 2.2 调用方接线（`VCL\DeepBase.VCL.HB.Grid.pas`，54,517 B，SHA-256 `A7A8A09785013FAEEE6C040F873AA8D0F2DDDC8D26E52BB4BAD3DAE85046071D`）

`RowScopeKey`（L899–912）是「不能只修格式函数而遗漏调用方」的落点：它向数据所有者要身份，
**要不到就返回无效键**，绝不行号顶替：

```pascal
ObjectRef := '';
if Assigned(FOnGetRowIdentity) then
  FOnGetRowIdentity(Self, ARow, ObjectRef);
if Trim(ObjectRef) = '' then
  Exit; // 数据所有者没给身份就没有身份：宁可少选，也不用行号伪装对象ID
Result := THbScopeKey.Create(FRowScopeRef, FRowDataSourceRef, ObjectRef);
```

`SelectRow`（L914–942）只在 `Key.IsValid` 时才 `SetChecked`/`SetFocus`。
`SelectRange`（L944–）同样先取 `RowScopeKey`。

**与旧快照的对照**：`review-p5-r1-20261020-085554\snapshots\VCL\DeepBase.VCL.HB.Grid.pas` L641 一带
是 `THbScopeKey.Create('grid','row',IntToStr(ARowIndex))`——**行号直接当对象 ID**。
当前活源码已无此形态，R4-B 的调用方修复真实生效。

### 2.3 运行级

`UIShell.R3Audit.exe state` → `TOTAL=20 FAIL=0`，exit 0。
stdout 覆盖 S00–S03 及勾选/取消/范围快照 `ContainsKey` 互不串扰、返回数组改动不回写内部。

## 3. R4-C：唯一命令执行门

### 3.1 代码级（`Core\DeepBase.HB.Command.Router.pas`，23,486 B，SHA-256 `C19CF1BE20E595D1040654389BC8C363B9327390C43599094BF9203CBB202A19`）

**唯一执行路径**。三个外部入口全部汇聚到 `ExecuteBinding`，无第二条：

- `DispatchShortcut` L667 `Result := ExecuteBinding(Binding, Providers, '', AActiveScopeId);`
- `ExecuteCommand` L682 `Result := ExecuteBinding(Binding, Providers, APayload, '');`
- `ExecuteCommandInScope` L694 `Result := ExecuteBinding(Binding, Providers, APayload, AActiveScopeId);`

**判定顺序**（`ExecuteBinding` L605–633）：

```pascal
if not ABinding.ScopeApplies(AActiveScopeId) then Exit(False);
if not ABinding.SourceApplies(FIsReleaseBuild) then Exit(False);
Source := ABinding.Source;
if not Assigned(Source) then
begin
  if not BindingStillCurrent(ABinding) then Exit(False);
  Exit(ExecuteViaProviders(...));
end;
if not Source.CanExecute(ABinding.Item.CommandID) then Exit(False);
if (not BindingStillCurrent(ABinding)) or
   (not ABinding.SourceApplies(FIsReleaseBuild)) then Exit(False);
Source.Execute(ABinding.Item.CommandID, APayload);
Result := True;
```

**注册身份核对**（L566–579）：`BindingStillCurrent` 只读登记表，`Current.RegistrationId = ABinding.RegistrationId`
且 `RegistrationId <> 0`。注释 L562–564 明确：注销、同 ID 替换、**同源同 ID 同属性重登记**都拿新
`RegistrationId`，属性相等不作为旧绑定仍有效的证据——这正是 WO「可区分注册身份」的要求。

**锁内无外部回调**：`CanExecute`（L624）与 `Execute`（L631）都在 `ExecuteBinding` 里、在 `FLock` 之外调用；
`BindingStillCurrent` 自己 Enter/Leave，不进外部代码。外部回调要重入只能调公开的
`UnregisterCommand`/`RegisterCommand`，它们自己取锁。

**无无限重试**：全文件无重试循环；`ExecuteViaProviders`（L581–596）按注册顺序试源，
单源故障只 `except` 吞掉继续下一个，不重试同一源。

### 3.2 运行级

`UIShell.R3Audit.exe command` → `TOTAL=23 FAIL=0`，exit 0。含 C00/C01/C10/C11/C12/C20/C21。
C10/C11/C12 三条分别对应 `DispatchShortcut` / `ExecuteCommand` / `ExecuteCommandInScope` 三个入口
在 `CanExecute` 内注销后 `returned=False executes=0`——三条入口同源，无一旁路。

## 4. R4-F：4 条真实红（不得粉饰）

`UIShell.R4DpiThemeAudit.exe` → `TOTAL=48 FAIL=5`，**exit 1**。
48 项中 43 项 PASS。逐条判定 5 个 FAIL：

| ID | 性质 | 说明 |
|---|---|---|
| `F-DPI-HW-MONITOR` | **过期仪器，非环境封锁** | 见 §4.2 |
| `A-HC-06-AUTO-REVISION` | **真实红** | 自动适配未推进 token revision（26→26） |
| `A-HC-20-AUTO-OFF` | **真实红** | 系统关闭高对比后协调器未恢复用户外观（`appliedMode=ON` 未翻 off） |
| `A-HC-21-AUTO-OFF-REVISION` | **真实红** | 同上根因，恢复未推进 revision（26→26） |
| `A-HC-26-IDEMPOTENT-OFF` | **真实红** | OFF 幂等被破坏：transitions 2→3、noOps 15→22，说明 OFF 转换迟滞到「重复 OFF」窗口才发生 |

### 4.1 OFF 转换迟滞的证据链（stdout 原文）

```
after switch ON  coordinator: passes=15 noOps=13 transitions=2 appliedMode=ON   [A-HC-05 PASS]
after switch OFF coordinator: passes=21 noOps=15 transitions=2 appliedMode=ON   [A-HC-20 FAIL]
after switch OFF theme=huanjin-gold tokenRevision=26 surface=#000000 ink=#FFFFFF  [A-HC-21 FAIL]
repeat OFF       coordinator: passes=29 noOps=22 transitions=3 appliedMode=OFF  [A-HC-26 FAIL]
```

即：切到 ON 时协调器 2 次转换、正确适配（A-HC-05/07/08/09/10/11/13 全 PASS）；
切到 OFF 时**当次窗口内没有转换**（仍 `appliedMode=ON`、`transitions=2`），
直到「repeat OFF」阶段才翻到 `appliedMode=OFF`、`transitions=3`。
ON 方向正常、OFF 方向迟滞，根因指向 R4-D5 的状态节流（`66a2c49` state-based throttle）与确定式启动
（`d480f0a` deterministic coordinator start）对下降沿的处理，而非高对比取色本身
（A-HC-07/08/09 的 `GetSysColor` 读回与对比度全部正确）。

**归属**：这 4 条红位于 `57be76b`/`66a2c49`/`d480f0a` 引入的 R4-D5 外观协调器，不属本单 R4-A 门代码
（R4-A 门自 `886258b` 起逐字节未变，已另行取证）。但 §17.3 R4-F 明确要求「补实际主题字体/DPI/高对比」，
故这 4 条红构成本单的未清债务，按纪律保留为红，不抹除、不改写、不以限定跑代替。

### 4.2 `F-DPI-HW-MONITOR` 是过期仪器，且硬件边界已变

审计器源码 `UIShell.R4DpiThemeAudit.dpr` L1278：

```pascal
Check('F-DPI-HW-MONITOR', MonitorCount = 1,
  Format('Physical monitor count: %d (single display detected)', [MonitorCount]));
```

这条断言**只在恰好 1 台显示器时 PASS**；文案 `single display detected` 是硬编码，与实测值无关。
L1282–1283 两条 `[BLOCKED]` 文案同样把 `SM_CMONITORS=1` 写死。

本机当前实测（独立 `EnumDisplayMonitors` + `GetDpiForMonitor`）：

```
SM_CMONITORS=2   SM_CXVIRTUALSCREEN=5760   SM_CYVIRTUALSCREEN=1280
monitor[0] hmon=0x10001 rect=(0,0)-(1920,1280)     1920x1280 dpi=96x96
monitor[1] hmon=0x10003 rect=(3840,0)-(5760,1080)  1920x1080 dpi=96x96
```

**两台物理显示器，均为 96 DPI。** 因此：

- 「多屏 / 跨屏拖拽」**硬件上已可测**，审计器的 BLOCKED 结论已过期，需重写该节断言才能真正覆盖；
- 「混合 DPI」**仍不可测**——两台都是 96 DPI，要造出混合 DPI 必须改显示缩放设置。

审计器自身也自相矛盾：stdout L91 打印 `SM_CMONITORS = 2`，L93 却 FAIL 并称 "single display detected"。
这是仪器缺陷，记录在此，**不修改他人审计器源码**（属 R4-D5 范围）。

## 5. R4-G 与 R4-H

### 5.1 R4-G 已闭合部分

- `UIShell.R4DesktopChoiceAudit.exe` → `TOTAL=4 FAIL=0`，exit 0。真实启动桌面经 OS 字段传递 +
  子进程回读 + 同 GUI 正反对照（D01 `child-nonzero-exit` win32=1813 负对照）。
- 7 个 R3 模式入口均**显式要求 mode 参**：零参调用走 `Check('ENTRY', False, 'missing mode argument; every entry must declare assertions')`
  并计入 FAIL，即零断言入口被单独记录而非静默通过。
- `dualproc` 19/0：D07a 子进程持锁被强杀（`exit code=99`）、D08a 提交超时后 staged delta 回滚到
  已确认磁盘态（`current value=70007`）——首败保留，未把零观测自动重试成已修。
- 本机实测无焦点抢夺：所有运行均在仓库外 scratch、`cmd /c` 重定向，未向用户前台注入 SendInput，
  未改全局 IME，未覆盖剪贴板。

### 5.2 R4-H 未完成部分（明确记账，不谎报）

本轮**未**重跑：

1. 210 项全量探针 `HB.UIShellProbe.dpr`（176,924 B）——性能项需真实前台与 1000 帧 CSV，本轮未取；
2. 外部双端链 `UIShell.ExternalUiaClient.dpr` + `UIShell.UiaHost.dpr`；
3. 旧/新 Gallery 强建与 `UIShell.VclPackageConsumer` 包消费；
4. `UIShell.QueryLockAudit`（本目录未见该 dpr，需另行定位）；
5. 适用全量 DUnitX（300 秒 TIMEOUT 原始定义保留，上轮 301.19s 断在 `Crypto.PBT.Property8_EncryptDecryptRoundTrip`）。

这些是 R4-H 的剩余工作量，不是本轮的结论。

## 6. 待老板裁定清单

详见 `03-adjudication-list.md`。四项：

1. R4-D5 高对比 OFF 转换 4 条真实红——谁修、是否阻塞本单 CLOSE；
2. `F-DPI-HW-MONITOR` 过期仪器与「多屏已可测、混合 DPI 仍不可测」的新硬件事实——是否安排重写该节；
3. 300 秒全量预算是否放宽/拆分；
4. not_verified 清单（真实 TIP/TSF、混合 DPI、完整跨进程故障/真实断电、AXIS 生产装配）算不算交付门槛。

## 7. 证据清单

| 文件 | 内容 |
|---|---|
| `00-FINDINGS-r4b-r4h-reaudit-20261026.md` | 本文件 |
| `01-r3-modes-reaudit.json` | 11 个入口的编译/产物/运行/断言四要素机器可读记录 |
| `02-r4dpi-theme-reds-20261026.stdout.log` | `R4DpiThemeAudit` stdout 原件（100 行，含 5 条 FAIL 上下文） |
| `03-adjudication-list.md` | 待老板裁定清单 |
