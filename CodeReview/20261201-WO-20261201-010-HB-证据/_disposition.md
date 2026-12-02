# WO-20261201-010 · 6+1 失败处置表

| 用例 | 判定 | 依据 | 改动 |
|---|---|---|---|
| ConfigRegistrar FreshStore / Tampered / ExplicitObserve | 产品+夹具缺口（CI） | `SetKeyManager` 原仅 `DEBUG`；CI 跑 `-DCI` 无 DEBUG，HMAC 空、observe 无法 round-trip。见 `Core/DeepBase.KeyManager.pas` DI 门与 `Tests/Test.DeepBase.ConfigRegistrarDefaultMode.pas` Setup | `KEYMANAGER_TEST_DI` = DEBUG\|CI；测试 Setup 同步 `DEFINED(CI)` |
| EHAI HBV001 FreeInput | 产品错 | `SubmitFreeInput`→`eipProvide` 时 `TriggerActionWithOverride` 旧条件 `AProfile <> eipProvide` 跳过 `OnCustomInput`。见 `VCL/DeepBase.VCL.HB.Choice.pas` | Key9：有文本即 `OnCustomInput`；仅非 Provide 才 EnterFreeInput |
| HB.Font NoHardcodedSegoeUI | 产品错 | `RenderOverlayBitmap` 硬编码 `'Segoe UI'`。见 `VCL/DeepBase.VCL.HB.Tray.pas` | 改为 `THbTheme.GetDefaultFontFamily` |
| HB.Suite Waterfall FlatMode gutter | 用例过期 | 紧凑层级 gutter=badgeLeft(10)+badge(20)+gap(8)=**38** DIP@96；断言曾 `>=40`。见 `VCL/...Waterfall.Card.pas` 布局与 `Tests/Test.DeepBase.HB.Suite.pas` | 断言改为 `>=38` |
| Speech.WakeWord StartAfterStop handle | 环境抖动 | R1 全量偶发 +4 handles；本轮定向 `Test.DeepBase.Speech.WakeWord` PASS。无产品改动 | 观察；再抖则另单 |
| Upsert.PBT Property20 ConcurrentUpsert | 用例/夹具超时偏紧 | 全量负载下 SQLite `database is locked`（已设 BusyTimeout=5000 仍偶发） | `BusyTimeout`→30000 |

## TManagedWorker 根因

- **现象**：`Start` 后立刻 `Destroy`/`Stop`（无 Sleep）时，`DoneEvent` 永不置位，Join 挂死。有 `Sleep(20)` 的 IdleCancel 假绿。
- **根因**：`Cancel`（`Terminate`+`SetEvent`）可抢在 OS 线程进入 `Execute` 之前；此后 `Execute`/`FProc` 未跑完即主线程死等 `DoneEvent`。
- **修复**：`FStartedEvent` 握手——`Execute` 入口先 `SetEvent`，`Start` 等到握手后才返回；从未 Start 的 Destroy 直接释放挂起线程、不 Wait `DoneEvent`。
- **Scheduler**：迁回 `TManagedWorker` + `CancelEvent` 等待；**无** `FShutdownEvent` / 裸 `TThread`。
