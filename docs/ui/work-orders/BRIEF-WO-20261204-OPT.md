# BRIEF-WO-20261204-OPT ｜ DeepBase 全库剩余优化与技术债收口本地契约

- **日期**：2026-12-04
- **基线 HEAD**：`c73c9597d89405527ee7d81f950fdf7a4fb89ff7`
- **执行模式**：封版睿智引擎 `ruizi.cmd` 经实测 `validate` / `start` 因外部模型供给池 `ALLOCATION_SEAT_MODEL_UNAVAILABLE`（`definition` 席无在线候选）受阻，按 `AGENTS.md` §连续执行纪律分层条款切换为《非睿智轻量门禁》（G1–G5），逐包独立精确提交、原始证据落盘、独立复核、全量 Win64 包构建 + 非 CI/CI 全量 Unit 门禁验收。
- **证据目录**：`CodeReview/20261204-WO-20261204-OPT-HB-证据/`
- **交付报告**：`CodeReview/20261204-WO-20261204-OPT-HB-交付报告.md`

## 目标与工作包拆解（WP-OPT-1 ~ WP-OPT-5）

1. **WP-OPT-1（P0 · 质量门禁修复与测试零污染收口）**
   - `Tools/HbWebGradeAudit.py` + `Tests/test_hb_webgrade_audit.py`：适配 `Core/DeepBase.HB.StyleResolver.pas` SSOT 抽取（修复 `DisabledAlphaDimming: false`），新增正/反事实单测，使 `HbWebGradeAudit.py` 返回 `EXIT=0 / all_pass=true`。
   - `Tests/Test.DeepBase.Speech.WakeWord.pas`：`AppendWakeWordEvidence` 改为仅在显式设置 `DEEPBASE_WAKEWORD_EVIDENCE_LOG` 时落盘，消除常规测试运行对受控文件 `_wakeword_sample_lines.log` 的脏工作树副作用。
2. **WP-OPT-2（P1 · `DEBT-20261127-OBJECTPOOL-TRYACQUIRE` 对象池超时与关停修复）**
   - `Core/DeepBase.ObjectPool.pas` + `Tests/Test.DeepBase.ObjectPool.pas` + `docs/debt.md`：
     - `TryAcquire` 超时计时改用 `System.Diagnostics.TStopwatch` 单调时钟；负/零剩余时间守卫防 `Cardinal` 下溢 `INFINITE`；检查 `FShutdown` 及时返回；
     - `Destroy` 置位 `FShutdown` 后唤醒 `FAvailable.SetEvent` 防等待线程挂死/UAF；
     - `Test_TryAcquire_Failure` 显式配置短超时避免每次全量空等 30s，补 `ATimeoutMs <= 0` 与关停唤醒单测，并闭合 `DEBT-20261127-OBJECTPOOL-TRYACQUIRE`。
3. **WP-OPT-3（P1 · `WO-20260929-AUDIT-乙-B12` 超时/TTL 墙钟改单调时钟）**
   - B12-01：`Features/DeepBase.Licensing.pas` `ConfirmPurchase` 墙钟 `SecondsBetween(StartTime, Now)` → `TStopwatch.StartNew` + 单元测试（含反事实）。
   - B12-02：`Features/DeepBase.Commerce.Idempotency.pas` `PurgeExpired` TTL 改用 `TStopwatch` 单调计时（保留 `CreatedAt`/`CompletedAt` 留痕）+ 单元测试（含时钟回拨/反事实）。
4. **WP-OPT-4（P2 · `WO-20260930-AUDIT-乙-B14` Core AutoFix 4 点 `+08:00` 时间框架收口 + Payment 调用点时间源可测性）**
   - B14-01：`Core/DeepBase.AutoFix.{HealthSignal,ErrorRecorder,SelfTerminator,ScenarioRunner}.pas` 4 处硬编码 `"+08:00"` 改为自洽本机偏移 ISO-8601（与 `Scripts/autofix/_common.ps1` 一致）并提供可注入偏移 seam + 4 夹具单测与 UTC+8 可咬住的反事实测试。
   - B14-02：`ThirdParty/Payment/DeepBase.Payment.{Stripe,WeChatPay}.pas` 生产调用点改读 `TDeepBaseTimeSource.Shared.Now`（保留 `ToUniversalTime`）+ `Tests/Test.DeepBase.Payment.pas` 调用点反事实测试（CF-5 必红）。
5. **WP-OPT-5（P2 · 测试工具链与包归属健康度收口）**
   - `Scripts/run_tests.ps1`（`DEBT-20261026-D6-002`）：多 fixture 过滤串自动拆分为单 fixture 独立子进程执行并汇总结果，彻底恢复 `-Module` 别名可用性，闭合 `DEBT-20261026-D6-002`。
   - 包归属收口：将已投产的 `Core/DeepBase.Security.UBS2.Migration.pas`、`Core/DeepBase.HB.FourSelf.{Evolution,Metrics,Scoring}.pas`、`VCL/DeepBase.VCL.HB.Fonts.pas` 补登至 `DeepBaseCore.dpk` / `DeepBaseVCL.dpk`（及对应 `.dproj`），确保 `build_packages_win64.ps1 -Profile All` 严格 `error=0 warning=0`。

## 验收门禁（G1–G5）

1. `python Scripts/check_pas_bom.py` → `BAD=0`
2. `python Tools/HbWebGradeAudit.py` → `all_pass=true, EXIT=0`
3. `pytest -q Tests/test_hb_webgrade_audit.py Tests/test_quality_gates.py` → 全绿
4. `pwsh -NoProfile -File Scripts/run_architecture_checks.ps1` → `EXIT=0`
5. `pwsh -NoProfile -File Scripts/build_packages_win64.ps1 -Profile All` → `packages=14 ok=14 fail=0 error=0 warning=0`
6. `pwsh -NoProfile -File Scripts/run_tests.ps1 -Type Unit`（非 CI）与 `-Type Unit -CI`（CI）→ `failures=0 errors=0 exit=0`
7. 静态门禁（`mojibake-gate`、`contrast-gate`、`evidence-encoding-gate`）→ 全绿；`build-ownership` 仅剩 D7 裁定保留的 `WebView2` 1 项。
8. 独立只读复核全部改动 diff；工作树干净（0 遗留脏文件 / `.tmp/` 清空）。
