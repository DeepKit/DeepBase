# GB4 自测陷阱更正登记（WO-20261212-030 / 单开发）

登记时间：2026-12-12（本地）
登记人：单开发（原开发甲/乙合并线）
作用域：仅 GB4 runner 侧 DUnitX 回归测试 `Tests/Test.RunnerEmission.pas`；未改动
`Scripts/DeepBase.TestRun.Emission.psm1`、未改动任何 A2 分支文件、未写主仓工作树。

## 1. 首次全量单测结果（修前）

- 归档：`CodeReview/20261212-WO-20261212-030-GB1/gb4_runneremission_run.log`
- DUnitX XML：`TestResults/UnitTestResults-20261212-183810-非CI.xml`
- 汇总行：`<test-results name="DeepBaseTests" total="3" errors="0" failures="2" ignored="0" incomplete="0">`
- 失败项（XML `test-case` 节点逐条，均为本测试自身的断言极性/写法错误，被测模块逻辑正确）：

| file:line（被测模块） | 失败断言 | 现象 | 定性 |
| --- | --- | --- | --- |
| `Scripts/DeepBase.TestRun.Emission.psm1` 的 `Test-TestRunXmlTruncated`（语义 `$true` = 判为截断、`$false` = 完整） | `Test.RunnerEmission.pas:199` `CLEAN_TRUNCATED` | Expected `[True]` but got `[False]` | 测试断言极性写反（二值：写反，已修） |
| `Scripts/DeepBase.TestRun.Emission.psm1` 的 `Set-TestRunIdUnique` | `Test.RunnerEmission.pas` `RUN_ID_DUP_SECOND`（Case2） | Expected `[20261212-133350-CI-r3]` but got `[20261212-133350-CI-r2]` | 测试侧 PowerShell 数组字面量 `@($ci, $ci + "-r2")` 被解析成 `$ci` ＋ 一元正号(+"-r2") = 3 元素，去重集合缺 `-r2`（二值：测试缺陷，已修） |

说明：`MANIFEST_OK` / `MANIFEST_ROOTED_THROWN` / `ACQUIRED` / `HOLDER_RUNID` /
`STALE_SEEN` / `REMOVED_BY_OTHERS` 等 GB4 关键断言在修前即通过（XML 中对应 test-case
为 Success，见 `gb4_runneremission_run.log`）。

## 2. 三处更正内容（只改测试，不改被测模块）

1. `Test.RunnerEmission.pas:199` `CLEAN_TRUNCATED` 期望值 `True` → `False`；同 case 内
   `TRUNCATED` 期望值 `False` → `True`。理由：`Test-TestRunXmlTruncated` 的返回语义是
   `$true` = XML 被判定为截断、`$false` = XML 完整；完整 DUnitX XML 不得触发
   `XML-TRUNCATED` 误报（工单 §3.5-4）。
2. `Test.RunnerEmission.pas` `NOTSILENT_PRODUCTFAIL` 由「判定集必须为空」改为
   「判定集内必须不含 `SILENT-TERMINATION`，且必须含 `PRODUCT-FAILURE`」。理由：真实产品
   失败统计本身仍是 `PRODUCT-FAILURE` 判定，不能因抑制 `SILENT-TERMINATION` 而要求判定集为空，
   否则会把归因（§3.5-4）一并抹掉。
3. `Test.RunnerEmission.pas:240` 数组字面量 `@($ci, $ci + "-r2")` → `@($ci, ($ci + "-r2"))`。
   这是 PowerShell 数组字面量一元正号解析陷阱，已在代码旁加中文注释防止回退。

## 3. 更正后的判定

- 修后全量单测：见 `gb4_runneremission_run2.log`（与 `gb1_ci_fullunit_*.log` 同一
  `run_tests.ps1 -Type Unit -CI -Platform Win64` 入口）。
- 结论（二值）：GB4 runner 侧三例 DUnitX 用例 **修后全部通过** / **修前 2 例失败归因于测试
  自身缺陷**。被测模块 `Scripts/DeepBase.TestRun.Emission.psm1` 未因本次更正产生任何改动。