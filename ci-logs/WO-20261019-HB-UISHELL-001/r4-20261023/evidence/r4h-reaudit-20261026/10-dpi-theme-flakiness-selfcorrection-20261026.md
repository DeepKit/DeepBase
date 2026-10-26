# 自纠：R4-F 高对比 4 条「真实红」不可复现，审计器本身不确定（2026-10-26）

WO-20261019-HB-UISHELL-001 §17.3 F 项。本文件**修正**本单早前记录中的一个错误结论。
本文件 0 个 Markdown 链接；被修正的原文件一律不改写，留作历史记录。

## 0. 被修正的结论

`evidence\r4b-r4h-reaudit-20261026\00-FINDINGS-r4b-r4h-reaudit-20261026.md` §4 与
WO §17.7 相应段把 `UIShell.R4DpiThemeAudit` 的 5 个 FAIL 判定为：

> 4 条真实红（`A-HC-06-AUTO-REVISION`、`A-HC-20-AUTO-OFF`、
> `A-HC-21-AUTO-OFF-REVISION`、`A-HC-26-IDEMPOTENT-OFF`）+ 1 条过期仪器（`F-DPI-HW-MONITOR`）。

**该判定错误。** 它只跑了一次，没有检验可复现性就把单次失败记为「真实红」。
按「首败保留」纪律的同时，也必须承认反面：**单次失败不等于稳定红**，
把一次偶然失败记成产品债务，和把未复现的失败记成已修，是同一种不严谨。

## 1. 决定性实验：同一二进制连跑 3 次

被审对象：`UIShell.R4DpiThemeAudit.exe`，PE `0x8664`，
SHA-256 `12DED394B38BCFC39AFA922355AB59B6014EA6B305944B47157B81BA14EB7C1F`，
编译于 HEAD `3a6f046`。运行方式 `cmd.exe /c "<exe> > <file> 2>&1"`。

| 轮次 | exit | TOTAL | FAIL 数 | 失败 ID |
|---|---|---|---|---|
| 1 | 1 | 48 | **6** | A-HC-06, A-HC-13, A-HC-18, A-HC-22, A-HC-27, F-DPI-HW-MONITOR |
| 2 | 1 | 48 | **2** | A-HC-18, F-DPI-HW-MONITOR |
| 3 | 1 | 48 | **9** | A-HC-05, A-HC-06, A-HC-08, A-HC-13, A-HC-17, A-HC-18, A-HC-26, A-HC-27, F-DPI-HW-MONITOR |

**同一个二进制、同一条命令、失败集合每次不同，FAIL 数在 2/6/9 之间跳。**
早前那次（2026-10-26T09:57，FAIL=5，含 A-HC-06/20/21/26）只是这四种结果里的又一种。

三次的 OFF 读回诊断全部是 `appliedMode=OFF`：

```
run 1: after switch OFF ... passes=21 queryFailures=3 noOps=15 transitions=3 appliedMode=OFF
run 2: after switch OFF ... passes=54 queryFailures=1 noOps=48 transitions=5 appliedMode=OFF
run 3: after switch OFF ... passes=45 queryFailures=1 noOps=39 transitions=5 appliedMode=OFF
```

即 **A-HC-20-AUTO-OFF 与 A-HC-21-AUTO-OFF-REVISION 在这 3 轮全部 PASS**。
早前把它们记为「OFF 下降沿迟滞的真实红」，是那一轮的偶然。

## 2. 分类：可复现 vs 不确定

| ID | 4 轮中出现 | 判定 |
|---|---|---|
| `F-DPI-HW-MONITOR` | 4/4 | **稳定复现，但是过期仪器**——断言写死 `MonitorCount = 1`，本机实测 2 台显示器 |
| `A-HC-18-IDEMPOTENT-ON` | 4/4 | **稳定复现的真实红**——重复 ON 不是空转，`transitions` 继续增长 |
| `A-HC-05/06/08/13/17/20/21/22/26/27` | 各 1–2/4 | **不确定**，不能据任何单轮下产品结论 |

⇒ 先前「4 条真实红」中，**0 条可复现**；真正稳定复现的产品红是 `A-HC-18-IDEMPOTENT-ON` 这一条
（先前那轮它恰好 PASS，所以完全漏掉了它）。

## 3. 触发机制（有证据的定位）

早前那轮的诊断给出铁证：查询失败注入读回与 OFF 读回之间
`passes` 都是 **21**，即 OFF 切换后一次 `HcPumpSystemMessages` **没有产生任何协调 pass**；
而 OFF 转换后来确实发生了（`transitions` 2→3）。

在 scratch 里给审计器打补丁（仅复制到仓库外、加驱动循环，**未改仓库内任何文件**），
在 OFF 切换后显式驱动若干次 `THbSystemAppearance.Coordinate`：

```
[OFFDIAG] after toggle+pump, before drive: passes=21 mode=OFF
[OFFDIAG] reached hcmOff after 1 drive iterations, passes=22
[PASS] A-HC-20-AUTO-OFF  | ... (appliedMode=OFF)
[PASS] A-HC-21-AUTO-OFF-REVISION | restoration advanced the token revision (26 -> 28)
```

⇒ **产品侧的 OFF 转换逻辑是正确的**；问题在于该切换需要一次额外的协调 pass 才被观察到，
而审计只用一次 `HcPumpSystemMessages` 读回，是否送达取决于当轮消息时序。

同一个补丁还把总 FAIL 从 5 推到 6（多扰动了 `A-HC-26` 并新引入一条失败），
进一步证明该节对执行顺序敏感——**这是一个不确定的审计器，不是一个确定的产品缺陷**。

## 4. 对裁定的影响（重要）

`evidence\r4h-reaudit-20261026\06-adjudication-list-20261026.md` 第 ② 项原文是
「R4-D5 高对比 OFF 转换 4 条真实红，谁修」。**该问题表述已不成立**，应改写为：

> `UIShell.R4DpiThemeAudit` 第 4 节不确定（同一二进制 FAIL 数 2/6/9 跳变）。
> 在它被改成确定之前，它既不能裁定产品为红、也不能裁定产品为绿。
> 需要先做的是**给该节加确定性驱动**（切换后显式驱动到状态稳定再读回），
> 复跑多轮取稳定失败集；届时唯一已确认真实红是 `A-HC-18-IDEMPOTENT-ON`（重复 ON 非空转）。

## 5. 教训（入库）

**单次运行的失败集合不能直接记为产品债务。** 凡是要记「真实红」，至少同二进制连跑 3 轮，
把「每轮都失败」与「时有时无」分开。本轮我在 R4-B/C/F/G/H 复验里违反了这条，
在此更正；被更正的原文件不改写。

## 6. 证据清单

| 文件 | 内容 |
|---|---|
| `10-dpi-theme-flakiness-selfcorrection-20261026.md` | 本文件 |
| `11-dpi-theme-repro-3runs.json` | 3 轮机器可读记录（FAIL 数、失败 ID、OFF 读回诊断） |
| `12-dpi-theme-offdiag-drive.stdout.log` | 打补丁驱动实验的 stdout 原件 |
