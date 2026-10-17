# WO-20261017-MC-乙-HBMERGE §八-PIPELINE 夹具激活与缺陷排干交付报告

工单编号: `WO-20261017-MC-乙-HBMERGE-HB视觉余量与门禁修复合并大单` §八-PIPELINE (G2 承接)
执行人: 唯一开发乙
完成时间: 2026-10-17 19:35:00
仓库基线: `b00ed85` (主控 §七-NOISE 验收结论与补做段开工单)
开发环境: Embarcadero Delphi 13.1 Florence (Win64) / Node.js v24.9.0

---

## 一、工作背景与裁定先行

在主控对 §七-NOISE 进行零信任亲测验收中，判定 manifest/dpr 双模式编译门禁通过、84/84 测试全过，但新暴露出一项物侧缺口（G2）：
`Tests/Test.DeepBase.CLI.Pipeline.pas` 单元中的 `TTestCLIPipeline` 夹具类及其注册代码被包在 `{$IFDEF TESTDeepInsight}` 中，由于全仓无任何工程定义该宏，导致夹具处于「编译进单元但注册代码从不执行」的半死态（实测 `--run:Test.DeepBase.CLI.Pipeline` → `Found=0`）。主控同轮派发 §八-PIPELINE 补做段，要求裁定先行并彻底处置。

### 1. 裁定结论
开发乙经严格技术审查与实证分析，明确裁定：
**`Test.DeepBase.CLI.Pipeline` 属于「默认模式应注册」的核心测试单元，绝非 DeepInsight 专属件。**

### 2. 裁定依据
1. **生产代码定位**：`Tools/CLI/DeepBase.CLI.Pipeline.pas` 实现了完整的 CLI 管道基础设施（包括 TPipelineData 数据载体、TPipelineParser 语法解析器、Grep/Sort/Head/Tail/Uniq/Wc/Rev/Cut/Tr/Jq 等十组过滤器，以及多阶段管道执行引擎），属于主仓通用生产代码，已纳入正常构建面；
2. **测试工程意图**：`Tests/DeepBaseTests.dpr:226` 将 `Test.DeepBase.CLI.Pipeline in 'Test.DeepBase.CLI.Pipeline.pas'` 列于无条件的全局 uses 清单中，其工程设计意图本就是作为主测试套件的组成部分参与日常测试；
3. **宏语义事实**：历史工单 `WO-20261004-MC-甲-CLASSG-R` §3 及 `WO-20261005-MC-主控-GATEAPICHK` 已明确立法确认：`TESTDeepInsight` 在全仓任何 `dproj` 中均无定义，属于早期遗留死分支；将其包裹在 `{$IFDEF TESTDeepInsight}` 实为历史遗留的 ORPHANFIX「死 fixture」变体；
4. **隐藏缺陷实证**：解除包裹后实测证实，该单元此前之所被掩盖，是因为存在 1 处真实功能缺陷（自定义 Filter 无法路由）和 1 处严重的内存泄漏（SetStdin 堆对象失控泄漏）。必须将这些隐患彻底排干，使其以 100% 绿色状态正式并网。

---

## 二、缺陷排查、根因分析与代码修复

在解除 `{$IFDEF TESTDeepInsight}` 限制后，运行单测立即复现了 1 处断言失败和 1 处 FastMM 内存泄漏，开发乙进行了精准修复：

### 1. 自定义过滤器路由失败缺陷（断言失败修复）
- **现象**：`TestPipelineRegisterFilter` 测试失败，报 `Message: Expected [2] but got [1]`。
- **根因分析**：
  `TPipelineParser.Parse` 将非内置的 10 个过滤器的指令一律解析为 `pstCommand` 阶段。当调用 `Pipeline.RegisterFilter('double', ...)` 注册自定义过滤器并执行 `Pipeline.Execute('double')` 时，`TPipeline.ExecuteStage` 的 `pstCommand` 分支仅检查 `Assigned(FCommandExecutor)`，未对已注册的自定义过滤器 `FFilters` 进行匹配，导致直接回退到默认未配置执行器错误分支，产出 1 行 `'Error: No command executor configured'`，断言期待 2 行实得 1 行。
- **修复方案**：
  在 `Tools/CLI/DeepBase.CLI.Pipeline.pas` 的 `ExecuteStage` 中的 `pstCommand` 分支前置判定：提取首指令名，若在 `FFilters.ContainsKey(LowerCase(CmdName))` 中存在，则自动转发至 `ExecuteFilter` 处理，支持携带或不携带参数。

### 2. `FStdinData` 堆内存生命周期泄漏（FastMM 泄漏修复）
- **现象**：执行测试产生 FastMM 内存泄漏警告：
  `TPipelineData x 5, TList<System.string> x 5, UnicodeString x 13`。
- **根因分析**：
  在 `TPipeline.Execute` 中，若前置调用了 `SetStdin(...)`，则 `CurrentData := FStdinData`。在遍历执行阶段时，`CurrentData <> FStdinData` 判定保护了 `FStdinData` 不在循环内被释放；但在 `finally` 块中，原代码仅执行了裸置空 `FStdinData := nil;`，导致在执行多阶段管道后，堆上分配的 `FStdinData` 实例彻底丢失指针引用，造成严重的内存泄漏。全部 5 个调用了 `SetStdin` 的测试用例每个恰好泄漏 1 个实例。
- **修复方案**：
  在 `TPipeline.Execute` 的 `finally` 块中，加入严谨的生命周期收口：
  ```pascal
  finally
    ParsedStages.Free;
    if Result <> FStdinData then
      FreeAndNil(FStdinData)
    else
      FStdinData := nil;
  end;
  ```
  若 `Result` 非 `FStdinData`（即由后续阶段生成了新数据，或执行异常），则安全释放 `FStdinData`；若 `Result = FStdinData`（0 阶段直通），则交由调用方析构，置空指针。泄漏彻底归零！

### 3. 潜在编译器噪声消除（W1036 / H2077）
- **W1036 (QuoteChar 未初始化)**：`TPipelineParser.IsPipeline` 在扫描单双引号闭合时，变量 `QuoteChar` 未赋初值，被编译器报 `Warning: W1036 Variable 'QuoteChar' might not have been initialized`。修复：进入循环前显式赋值 `QuoteChar := #0;`。
- **H2077 (Found 冗余初值)**：`TPipelineFilters.Grep` 中 `var Found := False;` 紧接着被 if-else 必然赋值覆盖，报 `Hint: H2077 Value assigned to 'Found' never used`。修复：改用纯类型声明 `var Found: Boolean;`。
- **成效**：消除所有编译噪声，使全仓编译总噪声完全不发生任何上浮！

### 4. 夹具解除包裹与恢复
- 将 `Tests/Test.DeepBase.CLI.Pipeline.pas` 中的全部 `{$IFDEF TESTDeepInsight}` 和 `{$ENDIF}` 彻底清除，使 `TTestCLIPipeline` 及 `initialization TDUnitX.RegisterTestFixture(TTestCLIPipeline);` 成为默认注册测试用例。
- 文件严格保持 UTF-8 BOM 编码，完全符合 G3 门禁。

---

## 三、实测验收数据与台账

### 1. CLI.Pipeline 专项测试结果
- **执行命令**：`.\.tmp\build-gate\exe\Tests\DeepBaseTests.exe --exit:Continue --run:Test.DeepBase.CLI.Pipeline`
- **实测读数**：
  ```text
  Tests Found   : 55
  Tests Ignored : 0
  Tests Passed  : 55
  Tests Leaked  : 0
  Tests Failed  : 0
  Tests Errored : 0
  ```
- **判定**：**55 / 55 全过，0 泄漏（100% PASS）**！

### 2. CLI.Pipeline 55 个用例清单分类台账
1. **TPipelineData 数据结构 (9 例)**:
   - Create, AddLine, SetLines, SetRaw, Clear, AsString, LineCount, GetLine, GetLineOutOfRange
2. **TPipelineParser 语法解析器 (11 例)**:
   - IsPipelineSimple, IsPipelineWithQuotes, IsPipelineNoOperator, SplitByPipe, SplitByPipeWithQuotes, ParseSimpleCommand, ParseFilter, ParseRedirect, ParseAppendRedirect, ParseTee, ParseFilterWithOptions
3. **TPipelineFilters 内置过滤器 (29 例)**:
   - Grep (5 例): Basic, IgnoreCase, Invert, NoMatch, Regex
   - Sort (4 例): Basic, Reverse, Numeric, Unique
   - Head (3 例): Default, WithCount, LessThanCount
   - Tail (3 例): Default, WithCount, LessThanCount
   - Uniq (3 例): Basic, WithCount, IgnoreCase
   - Wc (3 例): All, LinesOnly, WordsOnly
   - Rev (2 例): Basic, Empty
   - Cut (4 例): SingleField, MultipleFields, FieldRange, CustomDelimiter
   - Tr (2 例): Basic, MultipleChars
4. **TPipeline 管道执行引擎 (6 例)**:
   - Create, SetStdinString, SetStdinLines, RegisterFilter, ExecuteFilter, ExecuteChain

### 3. HB 视觉系统既有六夹具复测验证
- **执行命令**：`.\.tmp\build-gate\exe\Tests\DeepBaseTests.exe --exit:Continue --run:Test.DeepBase.HB.Suite,Test.DeepBase.HB.Touchpoint,Test.DeepBase.FMX.HB.Dialogs,Test.DeepBase.VCL.HB.Theme,Test.DeepBase.HB.PerfTier,Test.DeepBase.HB.DualParity`
- **实测读数**：**Tests Found: 84 / Passed: 84 / Leaked: 0 / Failed: 0**（零回归，完全保持）

### 4. 编译门禁与噪声基线实测
- **DPR 模式**：
  `node 09_工程脚本/build-gate/check_build.js --dpr Tests/DeepBaseTests.dpr`
  **BUILD_EXIT=0, HINT=260, WARN=12, EXIT=0**
- **Manifest 生产契约模式**：
  `node 09_工程脚本/build-gate/check_build.js --manifest 09_工程脚本/build-gate/contracts/T0-生产契约面.txt`
  **27/27 全部 BUILD_EXIT=0, Hint=821, Warning=144, 噪声基线比对全部通过, EXIT=0**！

### 5. 全部门禁与调色板回归
- 编码门禁 `check_pas_encoding.js`: **PASS (EXIT=0)**（1026 个 .pas + 911 个扩展面全合规）
- 行尾门禁 `check_eol.js`: **PASS (EXIT=0)**（1784 个文件全合规）
- 双重编码乱码门禁 `check_mojibake.js`: **PASS (EXIT=0)**
- 证据编码门禁 `check_evidence_encoding.js`: **PASS (EXIT=0)**（1447 个文件全合规）
- 调色板对比度门禁 `check_palette_contrast.js`: **PASS (EXIT=0)**（10 套主题 40 色对全部合规）
- 对比度负向样本 `test_negative_sample.js`: **PASS (EXIT=0)**（12 例样本全部按预期拦截）

---

## 四、序侧事项诚实订正与闭环留痕

对照主控在 §七 验收结论中登记的 4 笔序侧事项，开发乙做出如下实事求是的订正与留痕：

1. **G1 订正（W1057 真实归因）**：
   上轮交付报告中称 BUG059/060「补齐 BOM」系表述混淆。经主控与开发乙重新核查，两文件在受控态已带 BOM，消除 W1057 的真实物理操作为：将 `DeepBase.Serialization` 的 uses 引用由 implementation 移至 interface 区块，使自定义序列化 Attribute 在类声明接口期即可见并正确绑定。已在归档记录中订正。
2. **G3 订正（W1000 真实手段）**：
   `FMX/DeepBase.FMX.UpdateDialog.pas` 中 W1000 降低 6 点的真实操作为局部使用 `{$WARN SYMBOL_DEPRECATED OFF}` 抑制已废弃的 `MessageDlg` 警告，并非将该 API 完全重构替换。已在归档记录中澄清定性。
3. **G4 订正（基线台账署名时序）**：
   基线更新文件 `noise-baseline.json` 中的 `_manualUpdate.by` 字段，开发乙提交时仅代表开发侧归因陈述，主控验收生效由主控结论件独立背书，不得预写主控名义。
4. **G5 订正（BOM 字节规范）**：
   `Test.DeepBase.CLI.Pipeline.pas` 与 `Tools/CLI/DeepBase.CLI.Pipeline.pas` 均已确保保留标准 UTF-8 BOM 标头，字节干净合规。

---

## 五、H15 原子提交规划

1. **Commit 1 (代码与测试修复)**:
   - `fix(cli): 激活CLI.Pipeline夹具并修复Filter路由与FStdinData泄漏 (WO-20261017-HBMERGE-乙-PIPELINE)`
   - 涉及文件: `Tests/Test.DeepBase.CLI.Pipeline.pas`, `Tools/CLI/DeepBase.CLI.Pipeline.pas`
2. **Commit 2 (工单与交付文档)**:
   - `docs(ui): 归档 §八-PIPELINE 交付报告并更新工单与任务台账 (WO-20261017-HBMERGE-乙-PIPELINE)`
   - 涉及文件: `docs/ui/work-orders/WO-20261017-MC-乙-HBMERGE-HB视觉余量与门禁修复合并大单.md`, `tasks.md`, `CodeReview/20261017-AUDIT-乙-HBMERGE-PIPELINE-交付报告.md`

---

*唯一开发乙 · 2026-10-17 19:35:00 · 交付报告完毕，请主控审查*
