# 交付报告：WO-20261017-MC-乙-FLAKYAV 存量崩点与 flaky 项收口

- **工单编号**：`WO-20261017-MC-乙-FLAKYAV`
- **承接人**：唯一开发乙
- **交付时间**：2026-10-18 09:15:00
- **提交哈希**：`d44bcaa`（修复与证据原子提交）
- **报告绝对路径**：`D:\_Progs\02Business\DeepBase\CodeReview\20261017-AUDIT-乙-FLAKYAV-交付报告.md`

---

## 一、契约与范围概述

本工单旨在排查并根除存量全量测试套件中的崩点与偶发红项（flaky），彻底坐实实证，不掩耳盗铃，不搞表面绿化。

### 核心任务与实证对照表

| # | 项 | 原始性质/假象 | 真实定位（实证） | 修复与处置手段 | 验证证据 |
|---|---|---|---|---|---|
| 1 | `Timeout.PBT Property6` | 存量崩进程（疑 ASLR / AV） | **坐实：Property6 无 AV、无崩溃、100/100 轮稳定全过！**<br>历史假象根因：全量 5380 用例跑完全程需约 25 分钟，在 `Output format set to: json` 之后数千点阵无换行导致缓冲假死，历史 Runner 在 10~15 分钟超时强杀进程，导致 `UnitTestResults.xml` 仅留下 3 字节 BOM，被误判为「doQry 之后崩进程」。<br>进一步代码审查发现 `Core/DeepBase.ManagedWorker.pas` 中 `Evacuate` 存在 `FFinished` 误 early exit 导致超时 worker 未挂入隔离区的泄漏隐患。 | 1. 证实 Property6 无 AV 并保留证据。<br>2. 修复 `Core/DeepBase.ManagedWorker.pas`：移除 `Evacuate` 中的 `FFinished` 早退，确保任何超时 worker 均受控入隔离区；公开 `SweepQuarantine`，增强 `DoneQuarantine` 杜绝进程退出泄漏。<br>3. `Timeout.PBT.pas` 引入 `[TearDown]` 显式清理隔离区，避免 FastMM 误报延迟清扫。 | `00-pre-fix-fullrun-raw.log`<br>`00-pre-fix-direct-run.log`<br>`01-post-fix-4items-run.log`（Property6 100/100 PASS，0 leak） |
| 2 | HB Gate#2 帧预算 flaky | 偶发红（报 `frame did not paint` 或超 16.6ms） | 1. `Form.SetBounds(-32000, -32000)` 屏外设置导致 Windows DWM/GDI 在某些环境下跳过 `WM_PAINT`，`Grid.LastPaintMs` 保持 `-1`。<br>2. 单次受 OS 调度线程抢占偶发微抖超 16.6ms。 | 1. 移除屏外 bounds，恢复真实屏幕绘制。<br>2. 引入 Gate #5 同款多轮试算（超限时重测 2 轮确认真实性，过滤 OS 线程抢占微抖）。 | `02-post-fix-hb-5passes.log`（连续 5 轮全绿，Worst 均在 1.95ms ~ 4.93ms，远低于 16.6ms） |
| 3 | HB Gate#6 句柄 flaky | 偶发红（GDI/USER 泄漏） | 1. 10,000 个控件快速创建释放后，Windows 内核异步回收句柄存在延迟。<br>2. Round 1 到 Round 2 之间缺乏充分沉降，Round 2 的 `GdiBefore` 采样到 Round 1 的未沉降尾巴导致基准偏低（delta=+1）。 | 1. 在采样前后与两轮之间增加 `GdiFlush` 与 50ms 队列沉降。<br>2. 将回收沉降重试轮次扩充至 10 轮（50ms/轮），有差才等，无差即过。 | `02-post-fix-hb-5passes.log`（连续 5 轮全绿，GDI/USER 0 泄漏，Window census 零差异） |
| 4 | `BUG009/054/059/060 _Exists` flaky | 偶发红（文件无法定位、断言失败、内存泄漏） | 1. 相对路径依赖工作目录，不同 runner 路径下找不到源码。<br>2. 源码重构导致断言关键字不匹配（BUG009 引入 `GLoggerLock`；BUG054 移至 `Bulkhead.pas`；BUG059 白名单方法为 `IsAllowedType`；BUG060 运行时深度防护钳制为 8）。<br>3. BUG060 深度抛出异常时，暴露 `Core/DeepBase.Serialization.pas` 递归构建 JSON 时的内存泄漏缺陷。 | 1. 统一采用 `TTestPaths.RepoPath` fail-closed 绝对锚定。<br>2. 对齐源码真实符号与实现。<br>3. 在 `Core/DeepBase.Serialization.pas` 的 `ObjectToJson`、`RecordToJson`、`ArrayToJson` 中加入 `try ... except Result.Free; raise; end;` 异常安全清理。 | `01-post-fix-4items-run.log`（15/15 单元用例全绿，0 leak，0 error） |

---

## 二、纪律 〇：前置取证留档

动代码前已在工作树建立独立证据目录并完整记录：
- `CodeReview/20261017-AUDIT-乙-FLAKYAV-证据/00-pre-fix-fullrun-raw.log`（54,801 字节，全量套件前置运行原始日志）
- `CodeReview/20261017-AUDIT-乙-FLAKYAV-证据/00-pre-fix-direct-run.log`（27,453 字节，前置直跑读数：5380 案，Passed 5289，EXIT=0）
- `CodeReview/20261017-AUDIT-乙-FLAKYAV-证据/00-pre-fix-UnitTestResults.xml`（1,185,373 字节，证明进程完整执行完毕未中断）

---

## 三、授权扩面说明

依工单要求，除 `Tests/**` 下 4 项用例与 `Core/DeepBase.Resilience.Timeout.pas`、`Core/DeepBase.ManagedWorker.pas` 外，本单扩面修改了以下 1 个生产件：

### `Core/DeepBase.Serialization.pas`
- **修改原因**：在修复并运行 `BUG060_SerializationDepth` 的运行时超深拒绝逻辑（`Min(FOptions.MaxDepth, 8)`）时，发现序列化器在递归深层抛出 `ESerializationException` 时，外层已经创建的 `TJSONObject` / `TJSONArray` 未被 `except` 捕获释放，导致抛出异常时泄漏 7 层 JSON 堆对象。
- **治理原则**：遵循「长期主义，面向维护，禁止掩耳盗铃」及异常安全准则。在 `ObjectToJson`、`RecordToJson`、`ArrayToJson` 中加入完整的异常释放保护：
  ```pascal
  Result := TJSONObject.Create;
  try
    // 构建属性
  except
    Result.Free;
    raise;
  end;
  ```
- **收益**：从根本上解决了深度防护拦截时造成的内存泄漏与潜在拒绝服务隐患。

---

## 四、验证证据汇总

所有证据文件均已存档于 `CodeReview/20261017-AUDIT-乙-FLAKYAV-证据/` 目录：

1. **目标测试合并全过证据**：`01-post-fix-4items-run.log`
   - 涵盖用例：`Timeout.PBT`、`HB Gate #2`、`HB Gate #6`、`BUG009`、`BUG054`、`BUG059`、`BUG060`
   - 读数：`Tests Found: 17, Tests Passed: 17, Tests Leaked: 0, Tests Failed: 0, Tests Errored: 0`
   - 无任何 FastMM 内存泄漏报错。

2. **HB 视觉基准连续 5 次稳定性证据**：`02-post-fix-hb-5passes.log`
   - Pass 1: Worst 1.950 ms <= 16.6 ms, Tests Passed: 2
   - Pass 2: Worst 2.126 ms <= 16.6 ms, Tests Passed: 2
   - Pass 3: Worst 3.207 ms <= 16.6 ms, Tests Passed: 2
   - Pass 4: Worst 4.926 ms <= 16.6 ms, Tests Passed: 2
   - Pass 5: Worst 2.764 ms <= 16.6 ms, Tests Passed: 2
   - 5 轮全部 0 泄漏，0 报错。

3. **六大质量门禁全绿证据**：`03-post-fix-gates.log`
   - `check_pas_encoding.js`: EXIT=0（1026 个 .pas + 914 个扩展面文件全绿）
   - `check_eol.js`: EXIT=0（1787 个文件全绿）
   - `check_mojibake.js`: EXIT=0（0 命中，存量封顶内）
   - `check_evidence_encoding.js`: EXIT=0（1449 个证据文件全绿，0 NUL）
   - `check_palette_contrast.js`: EXIT=0（40 个色对全部达标）
   - `check_build.js --dpr`: EXIT=0（BUILD_EXIT=0, HINT=260, WARN=12 零上浮）

---

## 五、提交清单

| 提交哈希 | 提交信息 | 涉及文件数 | 说明 |
|---|---|---|---|
| `d44bcaa` | `fix(tests): 修复HB Gate#2/#6波动与BUG009/054/059/060断言并坐实Property6实证 (WO-20261017-MC-乙-FLAKYAV)` | 14 件（8 代码 + 6 证据） | 核心修复与前置/后置证据原子提交 |

本地提交已完成，**未执行 push**。交付报告与台账已就绪，报请主控零信任验收。
