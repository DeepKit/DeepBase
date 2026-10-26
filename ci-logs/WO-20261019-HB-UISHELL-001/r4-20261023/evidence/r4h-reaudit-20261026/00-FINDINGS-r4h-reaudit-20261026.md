# R4-H 一次性复核（2026-10-26，当前 HEAD `3a6f046`）

WO-20261019-HB-UISHELL-001 §17.3 H 项 — 交付前完整运行并保存直接退出码、超时、源码/编译器/EXE 哈希与全部轮次。

## 0. 结论

**R4-H 本轮可跑部分已跑完，门禁与 210 探针均在当前 HEAD 复跑通过；两条性能红保留为红。**

| 入口 | 结果 | 退出码 |
|---|---|---|
| 官方 Win64 包门禁 `-Profile All` | `packages=14 ok=14 fail=0 error=0 warning=86` | 0 |
| 210 项验收探针（现 275 项） | `TOTAL=275 FAIL=2` | 2 |
| 慢帧变异轮 `--slowframe-ms=25` | `TOTAL=275 FAIL=2` | 2 |
| R3 七模式 | 127 项全绿 | 全 0 |
| P1 / R1Boundary / QueryLock / desktop-choice | 9 / 5 / 1 / 4，全绿 | 全 0 |
| Controller V2（R4-A） | 12 项全绿 | 0 |
| 外部 UIA 双端链 | 18 项全绿，host exit 0 | 0 |
| R4DpiTheme | 48 项 FAIL=5（4 真实红 + 1 过期仪器） | 1 |
| 包消费端 `VclPackageConsumer` | 7 项 FAIL=1（ manifest 陈旧，非产品缺陷） | 1 |
| 全量 DUnitX | **未跑**（300s TIMEOUT 原始定义保留） | — |

本文件 0 个 Markdown 链接。原始证据一律不修改；冲突处以本文件为准，原文件留作历史状态记录。

## 1. 方法与可信度

全部在仓库外 scratch 编译运行，工作树零写入。编译器
`D:\Program Files (x86)\Embarcadero\Studio\37.0\bin64\dcc64.exe`，
SHA-256 `BCCB18E940BFFECB9B1AE905F9F04E481A7A4EB37A1B6756C3D736A3EEDD8E39`，
banner `Embarcadero Delphi for Win64 compiler version 37.0`。

```
call <studio>\bin\rsvars.bat && <studio>\bin64\dcc64.exe -B -Q -N0<scratch>\dcu -E<scratch>\out \
  -U"<repo>\Core;<repo>\VCL;<repo>\Features;<repo>\Persistence;<repo>\include" <entry>.dpr
```

探针运行（注意开关是 `--name=value`，不是 `--name value`；源码 `ProbeSwitchValue` L3872–3882 用 `--`+name+`=` 前缀匹配）：

```
<scratch>\out\HB.UIShellProbe.exe --log=<log> --scratch=<root> --evidence=<root> --run-id=r4h-20261026
<scratch>\out\HB.UIShellProbe.exe ... --run-id=r4h-slowframe25 --slowframe-ms=25
```

所有产物逐个记录 PE Machine（均 `0x8664`）与 SHA-256，见 `01-r4h-probe-and-package-reaudit.json`。
stdout 统一 `cmd.exe /c "<exe> … > <file> 2>&1"` 捕获。

## 2. 官方门禁复跑：14/14 全绿

`powershell -ExecutionPolicy Bypass -File .\Scripts\build_packages_win64.ps1 -Profile All`

```
gate exit=0  elapsed=184.6s
[SUMMARY] packages=14 ok=14 fail=0 error=0 warning=86
Win64 package build gate passed.
```

14 处 `Embarcadero Delphi for Win64 compiler version 37.0` 横幅；`error=0`；
961 文件 legacy rename residue 前置门禁通过。完整日志 `02-gate-all-20261026.log`（662 行）。

刷新后 `TestResults\bpl64` 共 15 个 BPL（门禁 14 个 + 既存 `DeepAxis`），
`DeepBaseVCL.bpl` 3,723,776 B、PE `0x8664`、mtime `2026-10-26T02:17:06Z`、
SHA-256 `D99BF5A7E270E02439FED7D757786BC05D40ED020CF4D2DD80CF8191C61FAD5D`。

## 3. 210 探针：275 项，2 红即保留红

```
TOTAL=275 FAIL=2   RESULT: FAIL   ExitCode=2
[FAIL] P2-03-07 - 20k rows / 28 DIP visible-path 1000 frames scrolling p95 <= 16.7ms
       (input->presented p95 17.40 ms, p50 16.64, p99 18.10, max 20.65;
        frame-quantum floor 16655; product work p95 6.17, presentation wait p95 13.07)
[FAIL] P3-11-06 - 10k rows virtual grid visible-path 1000 frames scrolling p95 <= 16.7ms
       (input->presented p95 18.58 ms, p50 16.62, p99 20.41, max 22.62;
        frame-quantum floor 16586; product work p95 3.06, presentation wait p95 16.50)
```

**未抹除、未抬目标、未重生成基线、未筛选分母。** 16.7ms 契约原样保留。
两条红的分解也一并记录：产品自身工作量分别只占 6.17ms / 3.06ms，其余是呈现等待
（13.07ms / 16.50ms），帧量子下限 16655us / 16586us —— 即 16.7ms 契约本身已贴近
一个 60Hz 帧量子，这一点对后续裁决「修还是认账」是关键输入。

### 3.1 可证伪性（变异轮）

`--slowframe-ms=25` 注入后：`TOTAL=275 FAIL=2`，P2-03-07 p95 升至 **49.36ms**、
P3-11-06 升至 **34.47ms**。测试对退租敏感，不是空过。

### 3.2 轮次间 divergence（如实记账，不藏）

上轮记录的慢帧变异轮是 `FAIL=3`，红项含 `P3-11-06b paints 792<1000`。
**本轮两轮的 `P2-03-07b` 与 `P3-11-06b` 均 PASS**：

```
[PASS] P2-03-07b - each measured frame really painted and crossed the presentation boundary (paints=1000, frames=1000, dwmFlush=True)
[PASS] P3-11-06b - each measured grid frame painted and crossed the presentation boundary (paints=1000, frames=1000, dwmFlush=True)
```

即 `paints 792<1000` **本轮未复现**。这可能是当时机器状态的偶发，也可能是时序敏感。
按「首败保留、不把未复现当已修」的纪律，此条记为**轮次间 divergence，未结论**，
不据此宣称该红已修，也不据此宣称它稳定。

### 3.3 探针体积已变

`TOTAL=275` 而非历史上的 210：后续 R4-D2/D3/D3A/D5 等提交向探针增加了条目。
WO 中「210 项」的历史口径保留，当前实测口径以 275 为准。

## 4. 两个必须记账的发现

### 4.1 陈旧 DCP 会让增量构建报出误导性的 E2003

第一次按 `evidence\r4e-consumer\consumer_build.cmd` 的配方重跑消费端时失败：

```
VCL\DeepBase.VCL.HB.SystemAppearance.pas(554) Error: E2003 Undeclared identifier: 'RegisterSystemAppearanceHook'
VCL\DeepBase.VCL.HB.SystemAppearance.pas(567) Error: E2003 Undeclared identifier: 'RegisterSystemAppearanceHook'
VCL\DeepBase.VCL.HB.Theme.pas(21) Fatal: F2063 Could not compile used unit 'DeepBase.VCL.HB.SystemAppearance.pas'
Fatal: F2220 Could not compile package 'DeepBaseVCL'
```

根因**不是源码缺陷**。已逐条核实：

- `Core\DeepBase.HB.Core.pas` L270 确有 `class procedure RegisterSystemAppearanceHook(AHook: THbSystemAppearanceHook); static;`，L1306 有实现；
- `VCL\DeepBase.VCL.HB.Theme.pas` L37 是 `THbTheme = DeepBase.HB.Core.THbTheme;` 别名；
- `VCL\DeepBase.VCL.HB.SystemAppearance.pas` 的 interface uses 只有 `DeepBase.HB.Core`（L34），不 uses Theme，无循环引用。

真正原因：`-LU"…;DeepBaseCore;…"` 让 dcc 采用 `TestResults\dcp64\DeepBaseCore.dcp` 的接口，
而该 DCP 是 **2026-10-23T22:00 左右**的产物，早于 `RegisterSystemAppearanceHook` 的引入。
旧接口没有该方法 → E2003。改用 `-B` 全重建（门禁正是这么做的）后 14/14 通过，反证了这一点。

**教训（入库备查）**：对带 `-LU` 的增量（`-M`）构建，DCP 陈旧会以「源码里符号不存在」的
面貌报错，极易误判成源码回归。凡遇 E2003 且符号在源码中确实存在，先怀疑 DCP/BPL 陈旧，
再怀疑源码。

### 4.2 门禁重建后 manifest 陈旧，消费端 C-PKG-03 转红

门禁 2026-10-26 重建后，`DeepBaseVCL.bpl` SHA 变为 `D99BF5A7…`。
消费端 `C-PKG-03` 与 **2026-10-23 冻结的** `manifest-win64-14pkgs.json` 比对，故转红：

```
[PASS] C-PKG-01 | DeepBaseVCL.bpl loaded as dynamic runtime package; ModuleHandle=$00007FFBD6410000
[PASS] C-PKG-02 | Loaded module physical path verified: …\TestResults\bpl64\DeepBaseVCL.bpl
[FAIL] C-PKG-03 | Loaded module SHA-256 (d99bf5a7…1fad5d) matches expected manifest SHA-256 (24A819FF…C4E587)
[PASS] C-GRID-01 / C-VL-01 / C-SPLIT-01 / C-THEME-01
TOTAL=7 FAIL=1
```

**这是构建时序，不是产品缺陷**：BPL 内容随源码变化而变化，2026-10-23 的 manifest
记录的是一次具体构建的快照。WO §17.7 中「消费侧加载的 `DeepBaseVCL.bpl` SHA-256
`24A819FF…E587` 与门禁 manifest 一致、7/7 通过」这句**只对 2026-10-23 那次构建成立**；
2026-10-26 重建后应读作 `D99BF5A7…` 且 C-PKG-03 需要一份随本次构建刷新的 manifest 才能转绿。

若要恢复 7/7，正确做法是**为本次门禁重建生成一份同刻 manifest**，而不是改断言或改源码。
本次未生成该 manifest（门禁脚本本身不产出 manifest），故据实记 FAIL=1。

## 5. R4-H 仍未完成项

1. 全量 DUnitX（300 秒 TIMEOUT 原始定义保留；上轮 5,384 例 301.19s 断在
   `Crypto.PBT.Property8_EncryptDecryptRoundTrip`）；
2. 旧/新 Gallery 强建（`Tools\UIShellGallery\HB.UIShellGallery.dpr`）本轮未单独跑；
3. 本次门禁重建的同刻 manifest 未生成。

## 6. 证据清单

| 文件 | 内容 |
|---|---|
| `00-FINDINGS-r4h-reaudit-20261026.md` | 本文件 |
| `01-r4h-probe-and-package-reaudit.json` | 各入口退出码/产物哈希/断言数的机器可读记录 + 刷新后 15 BPL 磁盘全貌 |
| `02-gate-all-20261026.log` | 门禁原始输出（662 行，含 14 横幅与 SUMMARY） |
| `03-consumer-run-20261026.stdout.log` | 包消费端运行 stdout 原件 |
| `04-probe-20261026.stdout.log` | 210 探针 stdout 原件（含两条红全文） |
| `05-probe-slowframe-20261026.stdout.log` | 慢帧变异轮 stdout 原件 |
