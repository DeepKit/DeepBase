# `TAutoUpdater` 真实成员取证（判据 3 / 判据 5）

**取证对象**：`VCL/DeepBase.VCL.AutoUpdater.pas`（**只读**，本单未改动该文件一个字节）
**取证方式**：全文件通读 + `Select-String` 抽全部声明行 + `git grep` 阴性对照
**基线**：`7e2531d`，工作树 `D:\_ProgData\DeepBase-1003\wt-tplbootdoc`

---

## 一、类声明全貌（`:21-48` 原文逐行）

```pascal
type
  TAutoUpdater = class(TComponent)
  private
    FUpdateUrl: string;                                  // :24
    FAutoCheck: Boolean;                                 // :25
    FAutoUpdate: TDeepBaseAutoUpdate;                    // :26
    FCurrentVersion: string;                             // :27

    procedure CheckUpdate;                               // :29
  protected
    procedure Loaded; override;                          // :31
  public
    constructor Create(AOwner: TComponent); override;    // :33
    destructor Destroy; override;                        // :34

    /// <summary>
    /// 手动检查更新
    /// </summary>
    procedure Execute;                                   // :39

  published
    /// <summary>版本信息 JSON 的 URL（通常是 version.json 的完整地址）。</summary>
    property UpdateUrl: string read FUpdateUrl write FUpdateUrl;                                  // :43
    /// <summary>当前应用版本号（例如 '1.0.0'）。用于与远程版本比较。</summary>
    property CurrentVersion: string read FCurrentVersion write FCurrentVersion;                   // :45
    /// <summary>是否在 Loaded 时自动检查更新。</summary>
    property AutoCheck: Boolean read FAutoCheck write FAutoCheck default True;                    // :47
  end;
```

## 二、成员清单（**实测存在的全部**，无遗漏、无外部知识补齐）

| 可见性 | 成员 | 行号 |
| --- | --- | --- |
| `published` | `UpdateUrl: string` | `:43` |
| `published` | `CurrentVersion: string` | `:45` |
| `published` | `AutoCheck: Boolean`（`default True`） | `:47` |
| `public` | `constructor Create(AOwner: TComponent)` | `:33` / 实现 `:54` |
| `public` | `destructor Destroy` | `:34` / 实现 `:63` |
| `public` | `procedure Execute` | `:39` / 实现 `:82` |
| `protected` | `procedure Loaded`（`override`） | `:31` / 实现 `:69` |
| `private` | `procedure CheckUpdate` | `:29` / 实现 `:87` |
| `private` 字段 | `FUpdateUrl` / `FAutoCheck` / `FAutoUpdate` / `FCurrentVersion` | `:24-27` |

**对外可配置的 published 属性恰好 3 个**，与工单判据 3 所列一致：`UpdateUrl` / `CurrentVersion` / `AutoCheck`。

## 三、禁写属性阴性对照（逐个 grep，命中数必须为 0）

```
git grep -n -E "Channel|ShowDialogOnUpdate|EnablePolicyDrivenSilentUpdate|SilentInstallPollIntervalMs|AutoTriggerExitInstall|SilentInstallMainExePath" -- VCL/DeepBase.VCL.AutoUpdater.pas
EXIT=1   （1 = 零命中）
```

对照事实（说明「6 个属性全都不存在」在**本单元**层面对谁成立、对谁不成立）：

| 属性 | `TAutoUpdater`（VCL 包装） | 备注 |
| --- | --- | --- |
| `Channel` | ❌ 无 | 存在但**不在** `TAutoUpdater`：`Features/DeepBase.AutoUpdate.pas:140`（内层 `TDeepBaseAutoUpdate`）、`Features/DeepBase.Updater.pas:319`、`FMX/DeepBase.FMX.AutoUpdater.pas:108`。`TAutoUpdater.FAutoUpdate` 是 `private` 且**无任何 accessor**，宿主拿不到内层对象 ⇒ 经 `TAutoUpdater` 无法设 `Channel` |
| `ShowDialogOnUpdate` | ❌ 无 | 存在但不在本单元：`FMX/DeepBase.FMX.AutoUpdater.pas:117` |
| `EnablePolicyDrivenSilentUpdate` | ❌ 无 | 全仓无定义 |
| `SilentInstallPollIntervalMs` | ❌ 无 | 全仓无定义 |
| `AutoTriggerExitInstall` | ❌ 无 | 全仓无定义 |
| `SilentInstallMainExePath` | ❌ 无 | 全仓无定义 |

⇒ 补位文档中**只允许**写 `UpdateUrl` / `CurrentVersion` / `AutoCheck` 三个属性 + `Execute` 一个方法。

## 四、行为事实（`README` 行为约束小节的逐条出处）

| 事实 | 行号 | 原文 |
| --- | --- | --- |
| 构造时 `AutoCheck` 缺省为 `True`，`UpdateUrl`/`CurrentVersion` 缺省空串 | `:56-59` | `FAutoCheck := True; FUpdateUrl := ''; FCurrentVersion := '';` |
| `AutoCheck = True` 且非设计期时，`Loaded` 之后经 `TThread.ForceQueue` 发起一次检查 | `:72-79` | `if not (csDesigning in ComponentState) and FAutoCheck then TThread.ForceQueue(nil, procedure begin CheckUpdate; end);` |
| `Execute` 是「立即手动触发一次检查」的唯一 public 入口 | `:82-85` | `procedure TAutoUpdater.Execute; begin CheckUpdate; end;` |
| `UpdateUrl` 留空时回落到配置键 `App.UpdateUrl`，且要求 `DeepBase` 已初始化 | `:96-97` | `if (FAutoUpdate.UpdateUrl = '') and DeepBase.Manager.DeepBase.IsInitialized then FAutoUpdate.UpdateUrl := DeepBase.Manager.DeepBase.Config.GetConfig('App.UpdateUrl', '');` |
| 回落结果仍为空则直接返回，**不发任何请求** | `:99-100` | `if FAutoUpdate.UpdateUrl = '' then Exit;` |
| 版本号只来自 `CurrentVersion` 属性，留空按 `'0.0.0'` | `:103-106` | `if FCurrentVersion <> '' then … else FAutoUpdate.CurrentVersion := '0.0.0';` |
| **只读 `App.UpdateUrl` 一个配置键，不读 `App.Version`** | `:96-97`（全单元仅此一处 `GetConfig`） | 同上 |
| 仅回调 `Success = True` 才弹对话框 | `:109-117` | `procedure(Success: Boolean; const UpdateInfo: TUpdateInfo) begin if Success then TUpdateDialog.Execute(FAutoUpdate, UpdateInfo); end).Start` |
| 组件把请求交给 `TDeepBaseAutoUpdate`，自身不实现下载/安装 | `:60` / `:19` | `FAutoUpdate := TDeepBaseAutoUpdate.Create('', '');`，`uses … DeepBase.AutoUpdate` |

### 关键订正：旧 README 的 `App.Version` 条目是虚假声称

旧 README 写「`App.Version`：当前应用版本（如 `1.2.3`）」，暗示该配置键参与自动更新。

实测：**`TAutoUpdater` 从不读 `App.Version`**（`:96-97` 是全单元唯一的 `GetConfig` 调用，只取 `App.UpdateUrl`）。
全仓 `App.Version` 的另一处出现在 `DeepBaseRun/CtrlMain.pas:123,170`，那是 `DeepBaseRun` 自己的通用配置项枚举，与自动更新链路无关。
⇒ 版本比较**只能**通过 `CurrentVersion` 属性提供，留空则按 `'0.0.0'`。旧条目已在本次改写中订正为否定式陈述。
