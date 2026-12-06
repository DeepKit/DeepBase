# WO-20261206-019：睿智工作流（Ruizi）主审 `WinError 206` 与既有文件换行保真返修工单

- **工单编号**：`WO-20261206-019`
- **发起方**：DeepBase / HB 工程开发线（现场运行：[WO-20261206-017-WP1A-V4](D:/BCW/runs/ruizi/tasks/wo20261206-017-wp1a-v4/run/run_state.json)）
- **责任方**：睿智工作流（Ruizi）封板引擎维护方
- **受影响封板入口**：`D:\BCW\runs\ruizi\release-20261206-agy\09_工程脚本\ruizi\ruizi.cmd`（及其同步入口）
- **优先级**：**P0（`WP1a-v4` 已完整通过 Worker + H1/H2/H3 + 3 路 H5 黑帽共审，100% 停在 `main_review`）**

---

## 一、积极进展与现场断点

`WO-20261206-018` 的点分命名空间识别与 `SEARCH/REPLACE` 补丁模式已验证生效：`WO-20261206-017-WP1A-V4` 已实跑通过：
- `worker_execute` & `worker_spw_repair_1`
- `spw_passed`：Delphi Win64 `H1.compile_and_test`（真 `dcc64` 编译 + DUnitX XML 实测）、`H2.hygiene`、`H3.counterfactual`、以及 3 路 H5 黑帽（`kimi-k3.1-pro`、`gpt-6.2-sol`、`mimo-v2.6-flash`）全部成功。

但随后在 `main_review` 节点（`checkpoint_id: rc_d585c0965400422ca74bb33510fedeae`）**连续 3 轮备用席位全部抛出同一错误并暂停**：
- `claude-sonnet-5-5-high@antigravity_cli` -> `[WinError 206] 文件名或扩展名太长`
- `claude-opus-5-5-high@antigravity_cli` -> `[WinError 206] 文件名或扩展名太长`
- `gemini-4-neon-high@antigravity_cli` -> `[WinError 206] 文件名或扩展名太长`

---

## 二、逐项根因分析与改造要求

### P0-1：`build_agy_cli_command` 将整份审核 Prompt 塞入 Win32 CLI 参数导致 `WinError 206`

- **问题代码位置**：
  - `bcw_work_system/agent_runtime/adapters/antigravity/adapter.py` L306：
    ```python
    cmd += ["--print", prompt]
    return cmd
    ```
  - `bcw_work_system/ruizi_model_call.py` L344–L361：直接 `_sp.run(cmd, ...)` 调用未改走 `stdin`。
- **根因**：
  Windows `CreateProcessW` 单条命令行上限固定为 **32,767 字符**。`ruizi_review_stage.py` L178–204 构造的 `main_review` prompt 包含完整 `Candidate Diff`，真实工程任务几乎必然超过 32KB，导致所有 `antigravity_cli` 模型（Claude/Gemini 主备链）在拉起子进程前即确定性失败（`WinError 206`）。
- **验证线索**：
  本机 `agy --help` 显示 `--print` 支持从 `stdin` 读取输入（`--input-format` 默认 `text`，另有 `stream-json` 从 `stdin` 读取）。
- **修改要求**：
  1. 在 `antigravity/adapter.py` 与 `ruizi_model_call.py` 中，改由 **`stdin` 传递 prompt**（特别是超过阈值如 `> 4000` 字符或统一改为通过 `stdin` 传给 `agy --print`），确保 Windows 命令行长度不受 diff 大小影响。
  2. 补齐长度 `> 40KB` prompt 调用 `agy_cli`（含真实 `subprocess.run(..., input=...)` 与命令行不含超长 prompt）的单元测试，彻底消灭 `[WinError 206]`。

---

### P0-2：`gateway_http` `_preserve_baseline_encoding` 在已有 LF 文件上误被 `.gitattributes` 强转 CRLF，导致 `candidate.diff` 膨胀为整文件替换

- **问题代码位置**：
  - `bcw_work_system/agent_runtime/adapters/gateway_http/adapter.py` L328–L349（特别是 L344）：
    ```python
    # RZ-8828-09: 对新建文件同样检查 .gitattributes 的 eol=crlf，避免 staging LF 与 git apply CRLF
    # 产生字节失配（INTEGRATION_BYTE_FIDELITY_LOST）。
    ...
    if (uses_crlf and not preserve_untouched_eol) or gitattr_crlf or (is_new_file and is_delphi):
        if "\n" in out:
            out = out.replace("\r\n", "\n").replace("\n", "\r\n")
    ```
- **实测证据**（来自 `WP1A-V4`）：
  - `DeepBase` 正式工作区 [Tests/Test.DeepBase.HB.Dock.pas](file:///d:/_Progs/02Business/DeepBase/Tests/Test.DeepBase.HB.Dock.pas) 磁盘真实换行：`bom=True, crlf=0, lf_only=1282`（全文件纯 LF）。
  - 经 `gateway_http` 应用 `SEARCH/REPLACE` 后落入 staging 的 `Tests/Test.DeepBase.HB.Dock.pas` 变成了：`bom=True, crlf=1389, lf_only=0`（整文件 LF 被翻转为 CRLF）。
  - 结果：`candidate.diff`（`render_candidate_diff` 对比磁盘原字节 `baseline.read_bytes()` 与候选字节）从 ~70 行真实增量暴涨为 **2,759 行 / 106,442 字节整文件重写**（既直接触发上面 `WinError 206`，还会触发 `max_commit_lines` 门禁误杀或污染仓库全量行尾/git blame）。
- **根因**：
  注释 L326 本意是仅对 **新建文件（`is_new_file`）** 检查 `.gitattributes` `eol=crlf`，但 L329 未限制 `if is_new_file` 且 L344 `or gitattr_crlf` 直接旁路了 `preserve_untouched_eol=True` 与已有磁盘基线实际换行。
- **修改要求**：
  1. `gitattr_crlf` 检查与强转逻辑仅应作用于 `is_new_file`（**对已存在文件，严格以基线磁盘真实字节 `raw_before` 的 EOL 为准，严禁把已有 LF 文件翻转为 CRLF**）。
  2. 补齐对应回归测试：`.gitattributes` 含 `*.pas eol=crlf` 时，对一个磁盘为纯 LF（带 UTF-8 BOM）的既有 `.pas` 文件做 `SEARCH/REPLACE`，`staging` 产物必须保持纯 LF + 原始 BOM，且 `candidate.diff` 仅含改动 hunk（而非全文件 `-`/`+`）。

---

## 三、返修完成验收标准

1. 完成上述 P0-1 与 P0-2 修复并全量跑通 `bcw_work_system` 单元测试；
2. 同步至封板入口 `release-20261206-agy`（及你们体系内其他需同步封板目录）；
3. 现场复验验证（推荐直接验证两项之一或两项都跑）：
   - `ruizi.cmd resume --run-dir D:\BCW\runs\ruizi\tasks\wo20261206-017-wp1a-v4\run` 验证大 prompt `main_review` 不再出现 `[WinError 206]`；或重新对 `DeepBase` 跑通一次包含**既有 LF 带 BOM `.pas` 文件（如 `Tests/Test.DeepBase.HB.Dock.pas`）** 的完整闭环（`worker` -> `spw_passed` -> `main_review` 通过），且 staging 中的 `Tests/Test.DeepBase.HB.Dock.pas` 维持 `crlf=0, lf_only>1280` 最小 diff。
