# P5 · DEBT-20261201-007-R1-001 Warning 清零

## 结果

`Scripts\build_packages_win64.ps1 -Profile All` → `packages=14 ok=14 fail=0 error=0 warning=0`  
证据：`_p5_build_all_r2.log`

## 根因修复（唯一源，重复计入曾到 36）

| 原 Warning | 修复 |
|---|---|
| W1024 Waterfall.Card HbBlendColor | `Cardinal($FF) shl 24` |
| W1024 BCryptDecrypt InLen | `DWORD` 运算 |
| W1024 HB.Benchmark Primary | Cardinal 通道移位 |
| W1035 SQLiteReader.SafeQuery | 循环后 `Result:=nil` + raise |
| W1050 UIA.Engine | `CharInSet` |
| W1073 WindowMonitor | `UInt64(200)` 比较 |
| W1033 Platform Update.Contracts / Gate.Verdict | 显式 contains（Verdict → Core） |
| W1033 Browser WebElement / CDP.Adapter | 显式 contains |
| W1010 FMX.ConfigEdit DoExit/DoSwitch | 重命名为 HandleAutoSave* |

## 门禁

`Scripts\build_packages_win64.ps1`：`Warnings -gt 0` 与 error 一并判 FAIL（取消 warning 放行）。
