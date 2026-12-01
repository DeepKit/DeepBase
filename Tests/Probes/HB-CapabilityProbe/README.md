# HB 能力探针

只读探针：把「公共接口能表达什么」变成可复现的原始输出，用于 HB 承接核对（H-02 / H-03 / H-04）。

- 不修改任何被核对单元，只调用公共 API 并打印结果。
- 不创建窗口，只引用 RTL 级 `Core` 单元，可在无 GUI 环境运行；因此**不覆盖**任何 VCL 控件的绘制、宿主、焦点与 DPI 行为。

## 构建与运行

```bat
cd Tests\Probes\HB-CapabilityProbe
"%BDS%\bin\dcc64.exe" -U"../../../Core" -E. HB.CapabilityProbe.dpr
HB.CapabilityProbe.exe
```

默认 `BDS=D:\Program Files (x86)\Embarcadero\Studio\37.0`。

运行后在当前目录生成 `capability-probe-20261018.txt`（UTF-8）。归档件在 `out/`。

## 探针点

| 编号 | 覆盖 |
|---|---|
| P-01/P-02 | `THbStepState` 取值个数与取值 |
| P-03 | 向导快照原始载荷 |
| P-04…P-07 | 快照顶层键；是否含 `step_state` / `object_ref` / `verified` |
| P-08 | 候选空间越界裁剪（key=8/9） |
| P-09 | 无可靠候选标记与消息可读回 |
| P-10/P-11 | 上下文漂移判定（含仅 `ScopeBoundary` 不同） |
| P-12 | 上下文绑定是否可表达版本/代次 |
| P-13/P-14 | `THbChoiceState` 取值个数与取值 |
| P-15 | 动作是否携带 `ContextId` / `Profile` / `OverrideKind` |
| P-16 | `THbWaterfallMode` 取值个数 |

二进制不随仓保存；需要时按上面命令重建。
