# 40 项存量测试红台账逐 ID 对齐与复现依据（S6-R1 存量共享测试红）

- **所属工单**: WO-20261019-HB-UISHELL-001 (R4 终态续办 · Item H)
- **事实基线来源**: TestResults/s6-full-eof.xml / TestResults/s6-full-openpipe.xml
- **主控工作总表对应项**: [20261018-AUDIT-主控-未完成工作总表.md](D:/_Progs/02Business/DeepBase/CodeReview/20261018-AUDIT-主控-未完成工作总表.md) 第二部分第 5 项
- **对齐判定**: **STOCK_OPEN (FAIL=40)** —— 统一保留在主控全局未完成工作总表中，由主控统筹调度，本单不擅自消解或假造通过。

## 40 项存量失败用例逐 ID 清单与分类

| 序号 | 用例 ID / 名称 | 结果类型 | 分类归属 | 存量事实与失败说明 |
|:---:|---|:---:|---|---|
| 1 | Test_FMXConfigEdit_Create | Error | FMX 跨平台控件/资源 (1/28) | FMX 无头环境资源未加载 |
| 2 | Test_FMXConfigEdit_ConfigKey | Error | FMX 跨平台控件/资源 (2/28) | FMX 无头环境配置键读取失败 |
| 3 | Test_FMXConfigCheckBox_Create | Error | FMX 跨平台控件/资源 (3/28) | FMX 无头环境复选框创建失败 |
| 4 | Test_FMXConfigCheckBox_ConfigKey | Error | FMX 跨平台控件/资源 (4/28) | FMX 无头环境配置键错误 |
| 5 | Test_FMXConfigSpinBox_Create | Error | FMX 跨平台控件/资源 (5/28) | FMX 无头环境数字微调框创建失败 |
| 6 | Test_FMXConfigSpinBox_ConfigKey | Error | FMX 跨平台控件/资源 (6/28) | FMX 无头环境微调键错误 |
| 7 | Test_UniMaterialEdit_Create | Error | FMX 跨平台控件/资源 (7/28) | Material 样式无头初始化异常 |
| 8 | Test_UniMaterialEdit_FloatingLabel | Error | FMX 跨平台控件/资源 (8/28) | 浮动标签绘制状态异常 |
| 9 | Test_UniMaterialEdit_Validation | Error | FMX 跨平台控件/资源 (9/28) | 校验样式未就绪 |
| 10 | Test_UniSearchComboBox_Create | Error | FMX 跨平台控件/资源 (10/28) | 搜索下拉框创建异常 |
| 11 | Test_UniSearchComboBox_Search | Error | FMX 跨平台控件/资源 (11/28) | 搜索过滤依赖 FMX 窗口 |
| 12 | Test_UniLabeledSwitch_Create | Error | FMX 跨平台控件/资源 (12/28) | 开关控件创建失败 |
| 13 | Test_UniChipInput_Create | Error | FMX 跨平台控件/资源 (13/28) | Chip 输入控件创建失败 |
| 14 | Test_UniChipInput_AddReDeepMoveChip | Error | FMX 跨平台控件/资源 (14/28) | Chip 集合变更异常 |
| 15 | Test_UniStarRating_Create | Error | FMX 跨平台控件/资源 (15/28) | 星级评分控件创建失败 |
| 16 | Test_UniStarRating_SetRating | Error | FMX 跨平台控件/资源 (16/28) | 评级值赋值异常 |
| 17 | Test_FMXi18nLabel_Create.CreateLabel | Error | FMX 跨平台控件/资源 (17/28) | 多语言 Label 创建失败 |
| 18 | Test_FMXi18nLabel_TextKey | Error | FMX 跨平台控件/资源 (18/28) | 翻译键加载异常 |
| 19 | Test_FMXi18nButton_Create | Error | FMX 跨平台控件/资源 (19/28) | 多语言 Button 创建失败 |
| 20 | Test_FMXi18nButton_TextKey | Error | FMX 跨平台控件/资源 (20/28) | 按钮文本键异常 |
| 21 | Test_FMXi18nLabel_RefreshTranslation | Error | FMX 跨平台控件/资源 (21/28) | 刷新多语言字典异常 |
| 22 | Test_FMXi18nButton_RefreshTranslation | Error | FMX 跨平台控件/资源 (22/28) | 刷新多语言字典异常 |
| 23 | Test_UniListView_Create | Error | FMX 跨平台控件/资源 (23/28) | 列表视图无头创建失败 |
| 24 | Test_UniListView_PullRefresh | Error | FMX 跨平台控件/资源 (24/28) | 下拉刷新触摸动作异常 |
| 25 | Test_UniListView_InfiniteScroll | Error | FMX 跨平台控件/资源 (25/28) | 无限滚动滚动条异常 |
| 26 | Test_UniListView_EmptyState | Error | FMX 跨平台控件/资源 (26/28) | 空状态图元缺失 |
| 27 | Test_FMXMRUComboBox_Create | Error | FMX MRU 资源 (27/28) | MRU 组合框创建失败 |
| 28 | Test_FMXMRUComboBox_Category | Error | FMX MRU 资源 (28/28) | 分类过滤依赖注册表/资源 |
| 29 | Test_FMXMRUComboBox_MaxItems | Error | FMX MRU 资源 (1/2 附加) | 历史容量边界测试异常 |
| 30 | Test_UnloadedBpl_FileReleasedAndDeletable | Error | Plugin BPL 卸载释放 (1/6) | 动态库句柄未完全脱钩 |
| 31 | Test_RegisterCommand_WithAlias | Failure | CLI 命令别名注册 (1/3) | 别名冲突判定失败 |
| 32 | Test_GetCommand_ByAlias | Failure | CLI 命令别名获取 (2/3) | 别名查询映射未命中 |
| 33 | Test_BuiltinSet | Failure | CLI 内建 set 指令 (3/3) | 环境变量交互差异 |
| 34 | Canonicalize_Rfc8785NumberVector | Failure | RFC8785 JSON 规范化向量 (1/1) | 浮点数科学计数法格式边缘向量 |
| 35 | Test_RealBpl_LoadCallUnload | Failure | Plugin BPL 卸载释放 (2/6) | BPL 真实卸载后函数指针失效检查 |
| 36 | Test_RealBpl_ReloadAfterUnload | Failure | Plugin BPL 卸载释放 (3/6) | 重复加载同名 BPL 状态残余 |
| 37 | Test_LoadPlugin_UnsignedFixture_FailClosed | Failure | Plugin BPL 卸载释放 (4/6) | 签名验签闭合测试失败 |
| 38 | Test_Contract_Lifecycle_PODOnly | Failure | Plugin BPL 卸载释放 (5/6) | 契约生命周期析构释放检查 |
| 39 | Test_LoadedBpl_IsLocked_NegativeControl | Failure | Plugin BPL 卸载释放 (6/6) | 文件锁负对照检查 |
| 40 | Test_SavedTheme_Persists | Failure | SavedTheme 主题持久化 (1/1) | 旧主题配置格式持久化回读断言 |

## 300 秒预算全量套件现状
- DUnitX 全量测试套件（5,384 个测试用例）在非交互无头环境下完整执行耗时约 25 分钟；
- 在自动化门禁设置的 300 秒超时预算内，执行到 Crypto.PBT.Property8_EncryptDecryptRoundTrip 触发外层强杀（实际收束 301.19 秒，	imed_out=true）；
- 该超时现状与主控 2026-10-18 验收及 2026-10-19 复核结论完全一致；不以未结束的局部计数重新签存量红基线，保持 40 项存量红台账。
