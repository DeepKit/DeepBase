# P4 遗留盘点（只登记，不改码）

## 1. `UnitTestResults.xml.final.xml` 与增量 XML

- **现状**：`Tests\DeepBaseTests.dpr` 增量诊断写 `--xmlfile`；stock NUnit 写同路径 + `.final.xml`，避免互相覆盖。
- **消费方**：`Scripts\run_tests.ps1` 门禁读 `TestResults\UnitTestResults.xml`（增量）的 `failures/errors`；未读 `.final.xml`。
- **结论**：已解决（009 交付路径）。指针：`DeepBaseTests.dpr` NUnit logger 注释；`run_tests.ps1` XML 门禁。

## 2. `--exitbehavior:Continue` 与进程退出码

- **现状**：`Continue` 避免 IDE/控制台 Readln；`AllPassed=False` 时 `ExitCode := 1`（`DeepBaseTests.dpr`）。历史上曾出现 console Failed 但 exit=0（009-002）。
- **门禁**：以 XML `failures/errors` 为准（009-R1）。
- **结论**：已解决（脚本门禁）。指针：`DEBT-20261201-009-002` CLOSED。

## 3. `Tests\Regression\R7P4Probe.bpl` 未签名

- **现状**：文件仍在仓内；MASTER-001 原始签名挂死线索**未证实**（009）。
- **结论**：未解决产品/资产问题 → 登记 debt（见 `docs\debt.md` DEBT-20261202-011-001），本单不改码。

## 4. `TManagedWorker.Evacuate` 从未 Start

- **现状**：`Evacuate` 对 `not FThread.Started` 直接 `FreeAndNil(FThread)` + `FFinished:=True`，不入隔离区永等（010-R1）。
- **结论**：已解决。指针：`Core\DeepBase.ManagedWorker.pas` Evacuate 分支；用例 `Order_CreateFreeNeverStarted_JoinsWithinTwoSeconds`。
