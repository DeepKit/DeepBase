# 收口 CI 全套：首次启动被运行器自助门禁拒绝（-Run 标签触发 filtered-run 判定）

- 时间：2026-12-12 21:26
- 调用：run_tests.ps1 -Type Unit -CI -Platform Win64 -Run '030-GATE-CLOSE-CI'
- 结果：exit 1，未进入编译与测试阶段；exe mtime 仍为 12-12 20:01:37（未重建）。
- 抛错行（Scripts/run_tests.ps1:552-553）：
  "CI full gate does not allow filtered test runs. Use -AllowFilteredCI only for explicit targeted CI jobs."
- 根因：run_tests.ps1:547-550 的 $hasFilteredRun 把任何非空 -Run 视为 filtered；§6.12 的 run_id 可归约性
  由 manifest 的 branch/head 字段保证，不得以过滤门禁换可归因。
- 处置：去掉 -Run 重跑（自动 run_id = <timestamp>-CI），本文件 + 被拒绝日志
  gb5_close_ci_fullunit_REFUSED-ci-filter-gate.log（在 GB4 证据目录）一并归档留证。