# R-1｜48 例既有非绿逐例归因清单

判据面：Debug｜唯一基准 `ci-logs/WO-20261106-MC3/s20/d4-full-final2.xml` = **5414 / 48**（主控 d1d59e93 §1.2 钉死）
48 = Failure 16 + Error 32；Ignored 36 另计；非 Success 合计 84 不得混用为「非绿」；root total 5378 不作总数判据。
本表为**历史索引**，不作新基准 / 稳定线 / D4 判据基准；route-A 边界按 S21 W-7 撤回口径继续有效。

| # | result | 用例名 | 所属单元 | 首次出现 commit | 日期 | 类别 | 真机/凭据 | 归类依据 |
|---|---|---|---|---|---|---|---|---|
| 1 | Failure | `Test_RegisterCommand_WithAlias` | `Test.DeepBase.CLI.Interactive.pas` | `ca3364ee` | 2026-05-09 | 既有债 | 否 | 断言失败，判据基准 5414/48 面即红；非真机、非真实凭据 |
| 2 | Failure | `Test_GetCommand_ByAlias` | `Test.DeepBase.CLI.Interactive.pas` | `ca3364ee` | 2026-05-09 | 既有债 | 否 | 断言失败，判据基准 5414/48 面即红；非真机、非真实凭据 |
| 3 | Failure | `Test_BuiltinSet` | `Test.DeepBase.CLI.Interactive.pas` | `ca3364ee` | 2026-05-09 | 既有债 | 否 | 断言失败，判据基准 5414/48 面即红；非真机、非真实凭据 |
| 4 | Failure | `Canonicalize_Rfc8785NumberVector` | `Test.DeepBase.Config.Upload.pas` | `7cee34c0` | 2026-08-12 | 既有债 | 否 | 断言失败，判据基准 5414/48 面即红；非真机、非真实凭据 |
| 5 | Error | `Test_HBV001_FreeInputTextEntry_OwnsKeyboard_ShortcutSuspension` | `Test.DeepBase.EHAI.Conformance.pas` | `cca652c1` | 2026-09-14 | 环境依赖 | 否 | TEMP/SQLite 落点只读，测试无写权限；非真机、非真实凭据 |
| 6 | Error | `Test_FMXConfigEdit_Create` | `Test.DeepBase.FMX.pas` | `ca3364ee` | 2026-05-09 | 环境依赖 | 否 | FMX 窗体/样式资源未在测试宿主初始化；非真机、非真实凭据 |
| 7 | Error | `Test_FMXConfigEdit_ConfigKey` | `Test.DeepBase.FMX.pas` | `ca3364ee` | 2026-05-09 | 环境依赖 | 否 | FMX 窗体/样式资源未在测试宿主初始化；非真机、非真实凭据 |
| 8 | Error | `Test_FMXConfigCheckBox_Create` | `Test.DeepBase.FMX.pas` | `ca3364ee` | 2026-05-09 | 环境依赖 | 否 | FMX 窗体/样式资源未在测试宿主初始化；非真机、非真实凭据 |
| 9 | Error | `Test_FMXConfigCheckBox_ConfigKey` | `Test.DeepBase.FMX.pas` | `ca3364ee` | 2026-05-09 | 环境依赖 | 否 | FMX 窗体/样式资源未在测试宿主初始化；非真机、非真实凭据 |
| 10 | Error | `Test_FMXConfigSpinBox_Create` | `Test.DeepBase.FMX.pas` | `ca3364ee` | 2026-05-09 | 环境依赖 | 否 | FMX 窗体/样式资源未在测试宿主初始化；非真机、非真实凭据 |
| 11 | Error | `Test_FMXConfigSpinBox_ConfigKey` | `Test.DeepBase.FMX.pas` | `ca3364ee` | 2026-05-09 | 环境依赖 | 否 | FMX 窗体/样式资源未在测试宿主初始化；非真机、非真实凭据 |
| 12 | Error | `Test_UniMaterialEdit_Create` | `Test.DeepBase.FMX.pas` | `ca3364ee` | 2026-05-09 | 环境依赖 | 否 | FMX 窗体/样式资源未在测试宿主初始化；非真机、非真实凭据 |
| 13 | Error | `Test_UniMaterialEdit_FloatingLabel` | `Test.DeepBase.FMX.pas` | `ca3364ee` | 2026-05-09 | 环境依赖 | 否 | FMX 窗体/样式资源未在测试宿主初始化；非真机、非真实凭据 |
| 14 | Error | `Test_UniMaterialEdit_Validation` | `Test.DeepBase.FMX.pas` | `ca3364ee` | 2026-05-09 | 环境依赖 | 否 | FMX 窗体/样式资源未在测试宿主初始化；非真机、非真实凭据 |
| 15 | Error | `Test_UniSearchComboBox_Create` | `Test.DeepBase.FMX.pas` | `ca3364ee` | 2026-05-09 | 环境依赖 | 否 | FMX 窗体/样式资源未在测试宿主初始化；非真机、非真实凭据 |
| 16 | Error | `Test_UniSearchComboBox_Search` | `Test.DeepBase.FMX.pas` | `ca3364ee` | 2026-05-09 | 环境依赖 | 否 | FMX 窗体/样式资源未在测试宿主初始化；非真机、非真实凭据 |
| 17 | Error | `Test_UniLabeledSwitch_Create` | `Test.DeepBase.FMX.pas` | `ca3364ee` | 2026-05-09 | 环境依赖 | 否 | FMX 窗体/样式资源未在测试宿主初始化；非真机、非真实凭据 |
| 18 | Error | `Test_UniChipInput_Create` | `Test.DeepBase.FMX.pas` | `ca3364ee` | 2026-05-09 | 环境依赖 | 否 | FMX 窗体/样式资源未在测试宿主初始化；非真机、非真实凭据 |
| 19 | Error | `Test_UniChipInput_AddReDeepMoveChip` | `Test.DeepBase.FMX.pas` | `ca3364ee` | 2026-05-09 | 环境依赖 | 否 | FMX 窗体/样式资源未在测试宿主初始化；非真机、非真实凭据 |
| 20 | Error | `Test_UniStarRating_Create` | `Test.DeepBase.FMX.pas` | `ca3364ee` | 2026-05-09 | 环境依赖 | 否 | FMX 窗体/样式资源未在测试宿主初始化；非真机、非真实凭据 |
| 21 | Error | `Test_UniStarRating_SetRating` | `Test.DeepBase.FMX.pas` | `ca3364ee` | 2026-05-09 | 环境依赖 | 否 | FMX 窗体/样式资源未在测试宿主初始化；非真机、非真实凭据 |
| 22 | Error | `Test_FMXi18nLabel_Create.CreateLabel` | `Test.DeepBase.FMX.pas` | `ca3364ee` | 2026-05-09 | 环境依赖 | 否 | FMX 窗体/样式资源未在测试宿主初始化；非真机、非真实凭据 |
| 23 | Error | `Test_FMXi18nLabel_TextKey` | `Test.DeepBase.FMX.pas` | `ca3364ee` | 2026-05-09 | 环境依赖 | 否 | FMX 窗体/样式资源未在测试宿主初始化；非真机、非真实凭据 |
| 24 | Error | `Test_FMXi18nButton_Create` | `Test.DeepBase.FMX.pas` | `ca3364ee` | 2026-05-09 | 环境依赖 | 否 | FMX 窗体/样式资源未在测试宿主初始化；非真机、非真实凭据 |
| 25 | Error | `Test_FMXi18nButton_TextKey` | `Test.DeepBase.FMX.pas` | `ca3364ee` | 2026-05-09 | 环境依赖 | 否 | FMX 窗体/样式资源未在测试宿主初始化；非真机、非真实凭据 |
| 26 | Error | `Test_FMXi18nLabel_RefreshTranslation` | `Test.DeepBase.FMX.pas` | `ca3364ee` | 2026-05-09 | 环境依赖 | 否 | FMX 窗体/样式资源未在测试宿主初始化；非真机、非真实凭据 |
| 27 | Error | `Test_FMXi18nButton_RefreshTranslation` | `Test.DeepBase.FMX.pas` | `ca3364ee` | 2026-05-09 | 环境依赖 | 否 | FMX 窗体/样式资源未在测试宿主初始化；非真机、非真实凭据 |
| 28 | Error | `Test_UniListView_Create` | `Test.DeepBase.FMX.pas` | `ca3364ee` | 2026-05-09 | 环境依赖 | 否 | FMX 窗体/样式资源未在测试宿主初始化；非真机、非真实凭据 |
| 29 | Error | `Test_UniListView_PullRefresh` | `Test.DeepBase.FMX.pas` | `ca3364ee` | 2026-05-09 | 环境依赖 | 否 | FMX 窗体/样式资源未在测试宿主初始化；非真机、非真实凭据 |
| 30 | Error | `Test_UniListView_InfiniteScroll` | `Test.DeepBase.FMX.pas` | `ca3364ee` | 2026-05-09 | 环境依赖 | 否 | FMX 窗体/样式资源未在测试宿主初始化；非真机、非真实凭据 |
| 31 | Error | `Test_UniListView_EmptyState` | `Test.DeepBase.FMX.pas` | `ca3364ee` | 2026-05-09 | 环境依赖 | 否 | FMX 窗体/样式资源未在测试宿主初始化；非真机、非真实凭据 |
| 32 | Error | `Test_FMXMRUComboBox_Create` | `Test.DeepBase.FMX.pas` | `ca3364ee` | 2026-05-09 | 环境依赖 | 否 | FMX 窗体/样式资源未在测试宿主初始化；非真机、非真实凭据 |
| 33 | Error | `Test_FMXMRUComboBox_Category` | `Test.DeepBase.FMX.pas` | `ca3364ee` | 2026-05-09 | 环境依赖 | 否 | FMX 窗体/样式资源未在测试宿主初始化；非真机、非真实凭据 |
| 34 | Error | `Test_FMXMRUComboBox_MaxItems` | `Test.DeepBase.FMX.pas` | `ca3364ee` | 2026-05-09 | 环境依赖 | 否 | FMX 窗体/样式资源未在测试宿主初始化；非真机、非真实凭据 |
| 35 | Error | `BenchmarkTouchpointAggregation_100kRows_LatencyP95Under2ms` | `Test.DeepBase.HB.Benchmark.pas` | `99ec1e70` | 2026-09-04 | 环境依赖 | 否 | TEMP/SQLite 落点只读，测试无写权限；非真机、非真实凭据 |
| 36 | Failure | `Test_NoHardcodedSegoeUI_InVclHBUnits` | `Test.DeepBase.HB.Font.pas` | `ab6bb112` | 2026-09-04 | 既有债 | 否 | 断言失败，判据基准 5414/48 面即红；非真机、非真实凭据 |
| 37 | Failure | `Test_Core_AntiPollution_NoFireDACReferences` | `Test.DeepBase.HB.Persistence.pas` | `4397081b` | 2026-09-04 | 既有债 | 否 | 断言失败，判据基准 5414/48 面即红；非真机、非真实凭据 |
| 38 | Failure | `Benchmark_ConfigWrite` | `Test.DeepBase.Performance.pas` | `ca3364ee` | 2026-05-09 | 环境依赖 | 否 | 性能阈值 4K ops/sec 未达（时序类）；本单禁重跑 D4，数值 NOT_REVERIFIED；非真机、非真实凭据 |
| 39 | Failure | `Benchmark_ConfigWrite_Batch` | `Test.DeepBase.Performance.pas` | `ca3364ee` | 2026-05-09 | 环境依赖 | 否 | 性能阈值 4K ops/sec 未达（时序类）；本单禁重跑 D4，数值 NOT_REVERIFIED；非真机、非真实凭据 |
| 40 | Failure | `Test_RealBpl_LoadCallUnload` | `Test.DeepBase.PluginBplUnload.pas` | `029edb58` | 2026-09-21 | 环境依赖 | 否 | R7P4Probe.bpl fixture 路径硬编码到冻结树 .tmp/mc3-s20/Tests/Regression/；非真机、非真实凭据 |
| 41 | Failure | `Test_RealBpl_ReloadAfterUnload` | `Test.DeepBase.PluginBplUnload.pas` | `029edb58` | 2026-09-21 | 环境依赖 | 否 | R7P4Probe.bpl fixture 路径硬编码到冻结树 .tmp/mc3-s20/Tests/Regression/；非真机、非真实凭据 |
| 42 | Failure | `Test_LoadPlugin_UnsignedFixture_FailClosed` | `Test.DeepBase.PluginBplUnload.pas` | `029edb58` | 2026-09-21 | 环境依赖 | 否 | R7P4Probe.bpl fixture 路径硬编码到冻结树 .tmp/mc3-s20/Tests/Regression/；非真机、非真实凭据 |
| 43 | Failure | `Test_Contract_Lifecycle_PODOnly` | `Test.DeepBase.PluginBplUnload.pas` | `33109e76` | 2026-09-23 | 环境依赖 | 否 | R7P4Probe.bpl fixture 路径硬编码到冻结树 .tmp/mc3-s20/Tests/Regression/；非真机、非真实凭据 |
| 44 | Failure | `Test_LoadedBpl_IsLocked_NegativeControl` | `Test.DeepBase.PluginBplUnload.pas` | `33109e76` | 2026-09-23 | 环境依赖 | 否 | R7P4Probe.bpl fixture 路径硬编码到冻结树 .tmp/mc3-s20/Tests/Regression/；非真机、非真实凭据 |
| 45 | Error | `Test_UnloadedBpl_FileReleasedAndDeletable` | `Test.DeepBase.PluginBplUnload.pas` | `33109e76` | 2026-09-23 | 环境依赖 | 否 | R7P4Probe.bpl fixture 路径硬编码到冻结树 .tmp/mc3-s20/Tests/Regression/；非真机、非真实凭据 |
| 46 | Failure | `Test_SavedTheme_Persists` | `Test.DeepBase.Theme.pas` | `ca3364ee` | 2026-05-09 | 既有债 | 否 | 断言失败，判据基准 5414/48 面即红；非真机、非真实凭据 |
| 47 | Failure | `Test_SaveJob_PreExec_Exception_JobStillCompletes` | `Test.Regression.BUG324_WorkerQueueCallbackSafety.pas` | `dfa6b130` | 2026-07-15 | 既有债 | 否 | 断言失败，判据基准 5414/48 面即红；非真机、非真实凭据 |
| 48 | Failure | `Test_AllCallbacksThrow_JobStateCorrect` | `Test.Regression.BUG324_WorkerQueueCallbackSafety.pas` | `dfa6b130` | 2026-07-15 | 既有债 | 否 | 断言失败，判据基准 5414/48 面即红；非真机、非真实凭据 |

## 汇总

- 非绿总数 = **48**（Failure 16 / Error 32），无第 49 例。
- 类别：既有债 **9** / 环境依赖 **39** / 夹具缺口 **0** / 本单新引入 **0**。
- 「真机或真实凭据」列 48/48 = 否：失败实文中无设备、真机、API key、口令、网络凭据特征。
- 3 例时序/性能类（`BenchmarkTouchpointAggregation_100kRows_LatencyP95Under2ms`、`Benchmark_ConfigWrite`、`Benchmark_ConfigWrite_Batch`）本单禁重跑 D4，数值标 `NOT_REVERIFIED`，归类依据仍取基准 XML 实文。
- 复合名 1 例：`Test_FMXi18nLabel_Create.CreateLabel` 为 DUnitX `suite.method` 形式，按前缀 `Test_FMXi18nLabel_Create` 定位源码，已在 `probe` 字段登记。
