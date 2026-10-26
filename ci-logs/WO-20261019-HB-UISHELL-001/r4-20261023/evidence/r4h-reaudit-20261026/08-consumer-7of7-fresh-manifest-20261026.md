# 包消费端 7/7 恢复（2026-10-26）：为本次门禁重建生成同刻 manifest

WO-20261019-HB-UISHELL-001 §17.3 E/H 项。本文件 0 个 Markdown 链接。

## 缘起

`00-FINDINGS-r4h-reaudit-20261026.md` §4.2 记录：2026-10-26 门禁重建后 `DeepBaseVCL.bpl`
SHA-256 变为 `D99BF5A7…FAD5D`，而消费端 `C-PKG-03` 比对的是 2026-10-23T22:00:27Z 冻结的
`..\r4e-win64-build\manifest-win64-14pkgs.json`（`24A819FF…C4E587`），故 `TOTAL=7 FAIL=1`。
当时判定为「构建时序而非产品缺陷，正确修法是为本次门禁重建生成同刻 manifest」。

本文件执行该修法。

## 做法

消费端 `UIShell.VclPackageConsumer.dpr` L107–108 支持 `--manifest=<path>` 开关，
因此**无需改动任何已归档 manifest**。按原 schema 生成本次门禁重建的同刻 manifest：

- `manifest-win64-14pkgs-20261026.json`（8,293 B，14 包，字段与
  `..\r4e-win64-build\manifest-win64-14pkgs.json` 完全一致：
  `name` / `base_name` / `bpl_path` / `bpl_size` / `bpl_time_utc` / `bpl_sha256` /
  `dcp_path` / `dcp_size` / `dcp_time_utc` / `dcp_sha256`）
- `generated_at_utc` 取门禁日志 `02-gate-all-20261026.log` 的落盘时刻，
  并附 `gate_summary` / `gate_exit` / `head_commit` 以便溯源
- 原 2026-10-23 manifest **原样保留不改**，作为那次构建的历史记录

## 结果

```
<repo>\TestResults\bpl64\UIShell.VclPackageConsumer.exe --manifest=<本目录>\manifest-win64-14pkgs-20261026.json

[PASS] C-PKG-01 | DeepBaseVCL.bpl loaded as dynamic runtime package; ModuleHandle=$00007FFBD6160000
[PASS] C-PKG-02 | Loaded module physical path verified: …\TestResults\bpl64\DeepBaseVCL.bpl
[PASS] C-PKG-03 | Loaded module SHA-256 (d99bf5a7…1fad5d) matches expected manifest SHA-256 (D99BF5A7…1FAD5D)
[PASS] C-GRID-01 | THbDataGrid consumed from DeepBaseVCL package: RowCount=15, ColCount=0
[PASS] C-VL-01 | THbVirtualList consumed from DeepBaseVCL package: Density=ldComfort, RowHeight=72 px
[PASS] C-SPLIT-01 | THbSplitter consumed from DeepBaseVCL package: MinSectionDIP=28.0 DIP clamp
[PASS] C-THEME-01 | DeepBase.VCL.HB.Theme service consumed from DeepBaseVCL package: Contrast Black/White=21.00:1
TOTAL=7 FAIL=0
run exit = 0
```

**消费端 7/7 恢复，进程 EXIT=0。** 未改断言、未改源码、未改旧 manifest。

## 对裁定的影响

`06-adjudication-list-20261026.md` 第 ③ 项（门禁重建后 manifest 陈旧）已由本文件执行并闭合，
不再需要老板裁决。该清单文件按「原始证据不改写」纪律保持原样；以本文件与 WO 正文为最新口径。

## 证据清单

| 文件 | 内容 |
|---|---|
| `08-consumer-7of7-fresh-manifest-20261026.md` | 本文件 |
| `manifest-win64-14pkgs-20261026.json` | 本次门禁重建的同刻 manifest（14 包） |
| `09-consumer-run-fresh-manifest.stdout.log` | 上述运行 stdout 原件 |
