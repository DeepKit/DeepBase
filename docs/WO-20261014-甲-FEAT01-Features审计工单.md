# WO-20261014-甲-FEAT01 Features F3–F9 与治理审计（派单：开发甲）

> 主控签发 2026-10-14。前置：20260902 审计"Features F3–F9 未审"缺口（tasks.md §二），9 月 A/B/C/D 战役仅部分覆盖，先清点再动手。

> **★ 承接改判（主控 2026-10-17 20:5x）**：原派开发甲，但甲自 10-14 后无任何交付（闲置 3 天，最后提交 `1d507de`）；结合老板 2026-10-17 指令「现在就一个开发」与当前队列已空的现实，本单承接**改判唯一开发乙**（原派单记录保留留痕）。乙须先做 `WO-20261017-MC-乙-FLAKYAV`（其门禁白名单与本单 flaky 项直接相关），完成后串行开工本单。

## 范围（按 20260825 交接优先级）

- F3 Commerce（支付/签名，交叉 BUG013/014）· F4 Desktop + Inference · F6–F7 IntentClarification · F8–F9 Speech · Governance / DeepFlow 独立审阅。

## 做法

1. 先出缺口清单：9 月战役已覆盖 vs 未覆盖到的方法级，清单贴工单附录，不做重复审计。
2. 未覆盖面按 08-24 CR 体例出报告（问题一句话 + 位置 + 触发条件），P0 立修、P1 建单。
3. 每个修复附 DUnitX 回归（合入 `Tests\Regression\` 并注册 dpr）；测试替身只许 mock 最深 seam。
4. 顺手带 F1 小修：`Core\DeepBase.Config.pas:265-273` 回填加 `ContainsKey` 复检（BUG-META-008 观察项）。

## 门禁

- `run_tests.ps1 -Type Unit -CI` 全绿（ flaky 白名单：Gate#2/#6、BUG009/054/059/060 `_Exists`、CR-606）；node 三门 + rename + sync 全 PASS；`git diff --check` 0。
- 不准全文件去尾随空格（保持手术刀 diff）；`.pas` CRLF + BOM；制品语义变更逐条写理由。

## 不做

- PG 联机（乙 PG01 等连接串中）；POSIX（挂起）；P3 背log（CR-404/405/406/407）不动。
