# WO-20261206-018：睿智工作流（Ruizi）Delphi 点分命名空间校验与大文件产码返修工单

- **工单编号**：`WO-20261206-018`
- **发起方**：DeepBase / HB 工程开发线（上游阻塞单：[WO-20261206-017](D:/_Progs/02Business/DeepBase/docs/ui/work-orders/WO-20261206-017-HB-DOCK返修与下游PrintEmo核心控件增强工单.md)）
- **责任方**：睿智工作流（Ruizi）封板引擎维护方
- **受影响封板入口**：`D:\BCW\runs\ruizi\release-20261206-agy\09_工程脚本\ruizi\ruizi.cmd`（及其同步入口 `release-8825`、`release-8834-cmdc`）
- **优先级**：**P0（完全阻断 DeepBase 正式 Delphi 仓通过睿智工作流跑单）**

---

## 一、现场阻断事实与证据

在 `D:\_Progs\02Business\DeepBase`（基线 `858a6e79`）使用新版封板入口 `ruizi.cmd` 执行 `WO-20261206-017`（WP1）三次实跑，全部在 `worker_execute` 阶段失败：

| 实验契约 | 运行目录 / Trace | 写入目标及体量 | 实测结果 |
|---|---|---|---|
| `WO-20261206-017-WP1` | `D:\BCW\runs\ruizi\tasks\wo20261206-017-wp1\run\run_state.json` | 3 文件（788 + 1897 + 1282 = 3967 行）+ 6 只读文件 | **300s `WORKER_transport_error`: `HTTPError: 504 Gateway Timeout`** |
| `WO-20261206-017-WP1A` | `D:\BCW\runs\ruizi\tasks\wo20261206-017-wp1a\run\run_state.json` | 2 文件（788 + 1282 = 2070 行） | **300s `WORKER_transport_error`: `HTTPError: 504 Gateway Timeout`** |
| `WO-20261206-017-WP1A-FLOAT` | `D:\BCW\runs\ruizi\tasks\wo20261206-017-wp1a-float\run\run_state.json` | 单文件 `VCL/DeepBase.VCL.HB.Floating.pas`（788 行） | 约 122s（`03:13:10 -> 03:15:12`）成功返回，随后被后置校验拒收：**`WORKER_RESULT_REJECTED` / `WORKER_CANDIDATE_SOURCE_SHAPE_INVALID`** |

---

## 二、逐项根因分析与改造要求

### P0-1：`_delphi_source_shape_is_valid` 误杀所有多段点分命名空间 Delphi 单元（100% 必现阻断）

- **问题代码位置**：`bcw_work_system/workers.py` L350–L366
  ```python
  if suffix == ".pas":
      return bool(
          re.match(r"(?is)^\s*unit\s+[A-Za-z_][A-Za-z0-9_]*\s*;", normalized)
          and re.search(r"(?im)^\s*interface\s*$", normalized)
          and re.search(r"(?im)^\s*implementation\s*$", normalized)
          and re.search(r"(?is)\bend\s*\.\s*$", normalized)
      )
  if suffix in {".dpr", ".dpk"}:
      return bool(
          re.match(
              r"(?is)^\s*(?:program|library|package)\s+[A-Za-z_][A-Za-z0-9_]*\s*;",
              normalized,
          )
          and re.search(r"(?is)\bend\s*\.\s*$", normalized)
      )
  ```
- **根因**：
  1. 正则仅匹配单段标识符 `[A-Za-z_][A-Za-z0-9_]*`，不允许点号 `.`。而现代 Delphi / DeepBase 全仓所有生产与测试单元均使用点分命名空间，如 `unit DeepBase.VCL.HB.Floating;`、`unit Core.Xxx;`、`unit Test.DeepBase.HB.Dock;`。
  2. 因此任何触及 `DeepBase` `.pas` 的 Worker 产码均必报 `WORKER_CANDIDATE_SOURCE_SHAPE_INVALID`（`"Delphi candidate 必须是完整 unit/program/library/package 源码"`）。
  3. 同时建议排查 `program`/`library`/`package`（L361）以及前导空白匹配对各种行尾/注释格式的鲁棒性。
- **修改要求**：
  1. 将 `.pas` 与 `.dpr`/`.dpk` 的标识符正则升级为完整 Delphi 点分限定标识符：
     `[A-Za-z_][A-Za-z0-9_]*(?:\.[A-Za-z_][A-Za-z0-9_]*)*`
  2. 同步补齐 `bcw_work_system/tests/test_workers.py` 正反例单测（合法点分单元 `unit DeepBase.VCL.HB.Floating;` 带 UTF-8 BOM 通过；截断单元、含 `\x00`、非 UTF-8 仍拒绝）。

---

### P0-2：`code_worker` 仅支持“单次全量吐出整文件 JSON”，无法承载 1500–3000 行生产/测试 Delphi 文件

- **问题代码位置**：
  - `bcw_work_system/code_worker/prompt/builder.py` L167–L181（强制返回单 JSON `"content":"完整UTF-8文本"`，且 `requests` 将同一次 `delegation` 的多输出打进同一 Prompt）
  - `bcw_work_system/workers.py` 与 `code_worker/engine.py`（当前默认 `deepseek-v4.1-flash@code-free` 产码速率实测约 `788 行 / 122s ≈ 6.5 行/秒`）
- **根因与实测推导**：
  - 按 `WO-20261206-017` 工单要求，本仓受规则允许的 Delphi 单文件上限为 **3000 行**，当前待改文件真实行数如下：
    - `VCL/DeepBase.VCL.HB.Dock.pas`：**1897 行**
    - `VCL/DeepBase.VCL.HB.Controls.pas`：**2434 行**
    - `VCL/DeepBase.VCL.HB.Grid.pas`：**1455 行**
    - `Tests/Test.DeepBase.HB.Dock.pas`：**1282 行**
    - `Tests/Test.DeepBase.HB.Suite.pas`：**2312 行**
  - 按实测 122s/788 行估算，一旦单次请求要求整文件重写 1500–2434 行源码（更不用说 2~3 个文件合并在一个请求中），即会突破上游 300s 网关限制并返回 `504 Gateway Timeout`（或触发输出 Token 截断）。
- **修改要求（二选一或组合，推荐 1 + 2）**：
  1. **支持受控局部编辑/补丁输出模式（首选根本解）**：允许 `code_worker` 在输出协议中支持精确查找替换 hunks / unified diff（在 staging 侧按严格唯一匹配应用后生成完整 candidate 文件，再走 `validate_worker_result` 的全文件形态校验与边界检查），使修改 2400 行文件内的 50 行代码只需输出几十行变更（预期 <20s 完成），彻底消除 300s 超时与大模型长文本复述漂移。
  2. **多目标串行拆分 / 分项路由**：当 `items` 包含多个大文件时，按单个 target 拆分成独立 Worker 子调用或合理控制上下文，避免单个 HTTP 请求同时输出多个 >800 行全文件导致 504。

---

### P1-1：`delphi_spw_gate.py` 默认工具链探测与 DeepBase 仓库规则对齐

虽然上游可用调用侧 `--mode` 脚本与 `$env:RAD_STUDIO_RSVARS` 绕开，但内置 `--profile delphi` 开箱即用仍存在以下 3 处缺口：

1. **RAD Studio `rsvars.bat` 路径探测硬编码 `C:` 盘**：
   - 位置：`bcw_work_system/delphi_spw_gate.py` L24–L28 `_DEFAULT_RSVARS_CANDIDATES` 仅列出 `C:\Program Files (x86)\Embarcadero\Studio\...`，而本机 RAD Studio 37.0 安装在 `D:\Program Files (x86)\Embarcadero\Studio\37.0\bin\rsvars.bat`。
   - 建议：增加 `D:\Program Files (x86)\Embarcadero\Studio\{37.0,23.0,22.0}\bin\rsvars.bat` 探测，或读取注册表 `BDS\RootDir` 回退。
2. **UTF-8 BOM 卫生口径与本仓不一致**：
   - 位置：`bcw_work_system/delphi_spw_gate.py` L72 `if require_bom and ext in _DELPHI_BOM_EXTENSIONS and not raw.startswith(_UTF8_BOM):`。
   - 问题：`DeepBase` 官方守卫（`Scripts/check_pas_bom.py`）对**纯 ASCII `.pas`**（如当前 `VCL/DeepBase.VCL.HB.Dock.pas`）不强制 BOM，仅对**含中文字符的 `.pas/.dpr/.dfm`** 强制 UTF-8 BOM。当前无条件检查会导致未修改/纯 ASCII 文件在内置 `hygiene` 门禁误报失败。
   - 建议：支持 `--bom-policy cjk_only|always`（或对齐 `check_pas_bom.py` 口径）。
3. **内置 Delphi 编译路径/命名空间覆盖不足**：
   - 位置：`bcw_work_system/delphi_spw_gate.py` L29 `_DELPHI_SOURCE_SUBDIRS` 与 L175 `-NS`。
   - 建议：补充 DeepBase 实际用到的 `doQry`、`ThirdParty\Payment`、`ThirdParty\Social`、`Tools\...`、`Tests\Regression`、`Tests\Integration` 搜索路径策略，并在 `-NS` 中补充 `FireDAC;FireDAC.Comp;FireDAC.DApt;FireDAC.Stan`。

---

## 三、返修完成验收标准（必须真实端到端验证）

请睿智开发 AI 在修复后，直接以真实仓 `D:\_Progs\02Business\DeepBase`（基线 `858a6e79`）完成以下两条真实复验，不得仅用 mock 单元测试替代：

1. **点分命名空间单测 + 形态校验复验**：
   - `test_workers.py` 覆盖 `unit DeepBase.VCL.HB.Floating;` 与大文件局部补丁应用后完整形态校验，全量测试通过。
2. **真实 Delphi 仓 Canary 端到端闭环实跑通过**：
   - 以 `D:\_Progs\02Business\DeepBase` 为 `workspace`，运行至少包含 1 个点分命名空间中等文件（如 `VCL/DeepBase.VCL.HB.Floating.pas`，788 行）**以及** 1 个 >1500 行大文件（如 `VCL/DeepBase.VCL.HB.Dock.pas` 1897 行或 `VCL/DeepBase.VCL.HB.Controls.pas` 2434 行）的 Ruizi SPW 验证（如使用干跑/临时 Staging 分支或临时工作树，**禁止在未授权情况下污染 `DeepBase` 正式 `master` 分支**），完整跑通：
     `worker_execute`（无 504 / 无 `SOURCE_SHAPE_INVALID`）-> `dcc64` 编译通过 -> SPW H5 -> 主审通过。
3. **同步所有封板入口**：
   - 将修复同步至 `release-20261206-agy`（及按你们机制所需的 `release-8825` / `release-8834-cmdc`）并回报新的提交哈希与实测证据。
