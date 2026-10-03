# DeepBase 模板工程说明

本目录下为 VCL 模板项目：`CRUDApp` / `DataAnalyzer` / `DocManager`。

模板工程**不含**任何自动更新接线：三个 `.dpr` 的 `uses` 段与各自窗体/单元均不引用
自动更新单元。需要自动更新的宿主须自行接入，方式见下节。

## 自动更新接线

唯一可用的接线载体是 `VCL/DeepBase.VCL.AutoUpdater.pas` 里的非可视组件 `TAutoUpdater`。
它对外暴露的成员只有以下这些（成员清单以该单元源码为准，本文不重复其实现）：

| 成员 | 可见性 | 说明 |
| --- | --- | --- |
| `UpdateUrl: string` | published | 版本信息 JSON 的 URL |
| `CurrentVersion: string` | published | 当前应用版本号；留空时按 `'0.0.0'` 参与比较 |
| `AutoCheck: Boolean` | published | 默认为 `True`，即 `Loaded` 之后触发一次检查 |
| `Execute` | public | 立即手动触发一次检查 |

接入步骤：

1. 在主窗体上放一个 `TAutoUpdater`（窗体设计器），或在代码里 `TAutoUpdater.Create(Self)` 并自行释放。
2. 设 `UpdateUrl` 指向版本清单地址（例：`https://<host>/version.json`）。
3. 设 `CurrentVersion` 为当前应用版本号。
4. 需要由界面按钮触发时调用 `Execute`。

行为约束（逐条可在 `VCL/DeepBase.VCL.AutoUpdater.pas` 核对）：

- `AutoCheck = True` 时，组件在 `Loaded` 之后经 `TThread.ForceQueue` 发起一次异步检查；设计期状态（`csDesigning`）不触发。
- `UpdateUrl` 留空时回落到配置键 `App.UpdateUrl`（要求 `DeepBase` 已初始化）；回落结果仍为空则直接返回，不发任何请求。
- 仅当检查回调 `Success = True` 时才弹出更新对话框（`VCL/DeepBase.VCL.UpdateDialog.pas`）。
- 组件把内部更新请求交给 `TDeepBaseAutoUpdate`（`Features/DeepBase.AutoUpdate.pas`）执行，自身不实现下载与安装。

## 配置约定

自动更新只从配置读取 `App.UpdateUrl` 这一个键（见上）。

`App.Version` **不参与**自动更新：比较用的版本号只来自 `CurrentVersion` 属性，未设时组件内部按 `'0.0.0'` 处理。

## 已移除

模板级自动更新引导单元 `Template.AutoUpdateBootstrap.pas` 已删除（裁决理由为零消费方 + 不可编译）。
本文档此前的自动更新入口说明与「默认策略」一节，均随该删除一并作废。
删除裁决与取证见 `CodeReview/20261003-AUDIT-甲-TPLBOOT-证据/TPLBOOT-交付回执.md`。
