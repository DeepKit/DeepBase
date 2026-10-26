# R4-D6 证据目录索引

本目录记录 WO-20261026-HB-开发乙-UISHELL-R4-D6 执行期间产生的证据目录。
`r4-d6-audit-silentQ/`、`r4-d6-silent-run1..3/`、`r4-d6-probe-normal/`、`r4-d6-probe-mutation/`、
`r4-d6-gates/`、`r4-d6-freeze/` 是终态证据；`r4-d6-audit-diag*` 与 `r4-d6-audit-silent..P`
是调试过程，保留以供追溯，**不得**当作终验载体。

## 终态证据

| 目录 | 用途 |
|---|---|
| `r4-d6-freeze/` | D6-0.1 基线冻结：master HEAD/tree、裁定基线、D5 终点、脏树与未跟踪清单、272 个 D5 文件的 SHA-256 |
| `r4-d6-gates/` | D6-0.4 五类门禁用例：主工作树正例、合法 worktree 正例、篡改 AGENTS 红、非法顶层红、无关目录；`install-gates` 装前/装后 |
| `r4-d6-audit-silentQ/` | D6-Q/D6-2 终态静默审计：`TOTAL=7 FAIL=0`，退出码 0，H5_NOT_AUTHORIZED receipt |
| `r4-d6-silent-run1..3/` | D6-1.7 跨轮确定性：同二进制连续三轮，ID 集合签名均为 `81d51e6d4c10c0ef` |
| `r4-d6-probe-normal/` | D6-5.2 正常轮：`TOTAL=271 FAIL=2 EXIT=2` |
| `r4-d6-probe-mutation/` | D6-5.3 变异轮：`TOTAL=271 FAIL=2 EXIT=2` |
| `r4-20261024/build/` | `compile-d6.log`、`HB.UIShellProbe.exe`、`UIShell.R4DpiThemeAudit.exe` 及哈希 |

## 调试过程目录（非终态）

| 目录 | 内容 |
|---|---|
| `r4-d6-audit-silent/` … `r4-d6-audit-silentP/` | 反例脚本与断言的迭代：seam 读数耗尽语义、稳定窗与节流的先后次序、调色板指纹同源、`RevBefore` 取值时机、注入时钟统一 |
| `r4-d6-audit-diag*/` | 针对上述迭代的逐次状态诊断输出（`[seam]`/`[diag]`/`[d5]` 系列），已从终态代码中移除 |

## 结论

终态只采信上表「终态证据」一节。调试目录的存在理由是：稳定窗与节流的相对次序、
调色板指纹的取数同源性、注入时钟与生产时钟的统一，这三处都只有通过逐次对照才定位，
这些目录的原始输出是那份结论的唯一依据。
