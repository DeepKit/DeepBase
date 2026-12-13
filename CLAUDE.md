# CLAUDE.md

本文件用于约�?AI 辅助开发在 DeepBase 仓库中的默认行为。实际代码风格以仓库现有代码�?`.editorconfig` 为准�?
## EditorConfig

必须遵守仓库根目�?`.editorconfig`�?
- 全局使用 `utf-8`、`crlf`、文件末尾保留换行�?- 默认清理行尾空白；Markdown 文件例外，允许保留行尾空白�?- Delphi 相关文件 `*.pas`、`*.dpr`、`*.dpk`、`*.dfm`、`*.fmx` 使用 2 空格缩进，不使用 Tab�?- `*.md`、`*.json`、`*.yml` 使用 2 空格缩进�?- `*.ps1` 使用 4 空格缩进�?- `*.bat` 使用 `crlf` 行尾�?
## Delphi 代码风格

- 保持现有 Object Pascal 单元结构：文件头注释、`interface`、`implementation`、必要的 `initialization/finalization`�?- 命名遵循 Delphi 习惯：类�?`T*`，接�?`I*`，字�?`F*`，参数优先使�?`A*`，局部变量优先匹配周边代码风格�?- 不引入泛�?`Exception.Create`；业务错误优先使�?`Core/DeepBase.Exceptions.pas` 中的具体异常类，或模块内已有异常类型�?- 创建对象后使�?`try/finally` 释放；析构函数和持有字段按现有代码模式使�?`FreeAndNil`�?- FireDAC SQL 必须参数化；不要把用户输入或外部数据拼接�?SQL�?- 涉及 Windows API、Credential Manager、DPAPI、CNG 等平台能力时，使�?`{$IFDEF MSWINDOWS}` 并保留可编译的非 Windows 路径�?- 修改共享 schema、配置、LLM、安全、DoQry、对象池等公共模块时，需要补充或更新对应 DUnitX 回归测试�?
## 工作�?
- 搜索文件和文本优先使�?`rg`�?- 不回滚用户或其他任务留下的无关改动；只修改当前任务需要的文件�?- 常用单测命令�?
```powershell
powershell -ExecutionPolicy Bypass -File .\Scripts\run_tests.ps1 -Type Unit -CI -Platform Win64
```

- 文档链接修改后运行：

```powershell
powershell -ExecutionPolicy Bypass -File .\Scripts\check_doc_links.ps1 -Path <doc-path>
```

## SPW 完成门禁

DeepBase 的 AI 生产改动按 `$spw` 技能执行 H1–H4 确定性门禁与非平凡工作的 H5 只读异构观察。
本机当前状态（复算命令与输出见 `CodeReview/20261212-WO-20261212-030-GB5/`）：

- `register.ps1 -Check` 退出码 **0**，输出 `in sync`、`skills: 7`（无 `spw`）。
- `~/.claude/skills` 现有 junction：`ai-router`、`bcw`、`codebase-query`、`gbus`、`into`、`pg-query`、`ruizi`，**无 `spw`**。
- `D:\_Progs\00Common\skills\_registry\registry.json` 的 `exclude` 显式含 `"spw"`
  （与 `_registry`、`_shared`、`config`、`ai-workbench-router`、`WiseCore`、`ars`、`模型能力对比` 并列），
  `note` 字段为「skills 注册层。唯一源在 D:\_Progs\00Common\skills；极简静态底座（pg-query/gbus/bcw/ai-router），其余动态能力进 PG BCW-tool。」
- 技能源仍完整：`D:\_Progs\00Common\skills\spw\SKILL.md`（frontmatter `name: spw`，
  描述为「启动 SPW 软件生产工作台……执行 A0031 防绕过工程纪律」）与 `scripts/spw.py`
  （`SHA256=4B5FE8F6AD5A772FF37C4B354BD0897D13BF684E14E10173AFD883F12C92B739`，62603 字节）。

**二值结论**：`spw` 在本机为**已注册清单排除、未装 junction**，`$spw` 调用不可用 ⇒
**不得仅凭文字复核或模型成功请求宣布完成，不得凭非 `release_ready=true` 的证据包宣称可发布**。
执行面改用本文件下文的可复算子命令（§5 H6 等价降级口径），回单须写明「未安装，按降级口径执行」。

### 口径声明（WO-20261212-030 §3.10 第 1 条原文）

> spw 不进全局 junction 索引；作为 DeepBase 完成门禁的本地治理技能，由操作者在 agent host
> 手工登记；未登记期间，主控以工单 §5 H6 的等价确定性检查替代，并在回单显式写明
> 「未安装，按降级口径执行」。

### 可复算子命令（本仓 H1–H5）

以下命令均在 `D:\_Progs\02Business\DeepBase` 执行；`<manifest>` 为
`CodeReview\spw-manifest.json`。`spw` 未登记期间执行右列等价降级检查，回单须写明
「未安装，按降级口径执行」。

- **H1（完整性）**：`python -X utf8 D:\_Progs\00Common\skills\spw\scripts\spw.py verify --evidence <evidence.json>`，退出码 `0` = completed + PASS；`1` = completed + FAIL。本仓等价降级：交付报告逐条核对 H1–H5 门槛，缺一项即 `release_ready=false`。
- **H2（确定性）**：`python -X utf8 D:\_Progs\00Common\skills\spw\scripts\spw.py run --manifest <manifest.json> --output <evidence.json>`，离线模式（不带 `--online`）只跑 H1–H4，执行状态为 `degraded`；`execution_status` 须为 `completed` 或 `degraded` 才可用。本仓等价降级：GA1/GA2 的二元定性结论 + GB1 的 manifest 行与自检判定输出，缺即 `release_ready=false`。
- **H3（旁路）**：`python -X utf8 D:\_Progs\00Common\skills\spw\scripts\spw.py run --manifest <manifest.json> --online --output <evidence.json>` 须显式配置 ≥2 个不同模型家族。本仓等价降级：`Scripts/check_pas_bom.py`、`Scripts/check_doc_links.ps1`、`09_工程脚本/contrast-gate/check_palette_contrast.js`、`Tools/HbWebGradeAudit.py` 全部通过，缺即 `release_ready=false`。
- **H4（扫描）**：`python -X utf8 D:\_Progs\00Common\skills\spw\scripts\spw.py parsimony-scan`。本仓等价降级：GB2 清 DCU 两次编译告警集合 diff 为空，缺即 `release_ready=false`。
- **H5（异构观察）**：`python -X utf8 D:\_Progs\00Common\skills\spw\scripts\spw.py verify --evidence <evidence.json>` 读取 `h5_observation_verdict`；`h5_dispositions` 的 `rejected_false_positive` 须转 H2/H3/H4 资产后清除。本仓等价降级：交付前指明一次只读观察的执行者与结论；未安排时写「未安排 H5」并说明理由（本单为非功能治理单，由主控单模型复核）。

### 判定规则

- 不得仅凭文字复核或模型成功请求宣布完成；不得凭非 `release_ready=true` 的证据包宣称可发布。
- `completed`、`degraded`、`failed` 与 `PASS/FAIL` 分开记录。
- 未满足 H1–H4 任一条件 ⇒ `release_ready=false`，暂缓合入 master、暂缓结案。

### registry.json 处置建议（只写建议，本单不改 `00Common`）

- **本单建议：维持 `exclude` 含 `"spw"`，不得摘出。**摘出会把 12.5K 的
  `D:\_Progs\00Common\skills\spw\SKILL.md` 与 `_spw_h5.py`（79KB）/
  `_spw_verify.py`（42KB）/ `_spw_h4.py`（30KB）全量 junction 进每一个
  agent host（含与 DeepBase 无关的 `.trae` / `.workbuddy`）。
- 建议在 `note` 字段追加上面的口径声明句；任何实际修改由操作者执行，随后以
  `pwsh -NoProfile -File D:\_Progs\00Common\skills\_registry\register.ps1 -Check` 退出码 0 复算。
- 治理说明与复算证据：`docs/98.governance.SPW完成门禁口径与spw降级说明.md`、
  `CodeReview/20261212-WO-20261212-030-GB5/`。

## 会话章程与跨线移交

本仓开发会话的章程边界与跨线议题移交纪律，见 `AGENTS.md` 的「会话章程与跨线移交纪律」节（BOUNDARY-20260905-001）。
