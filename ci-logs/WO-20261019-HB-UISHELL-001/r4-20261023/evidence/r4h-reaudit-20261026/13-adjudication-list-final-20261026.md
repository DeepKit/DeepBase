# 待老板裁定清单（2026-10-26 最终版）

WO-20261019-HB-UISHELL-001。本文件是当前有效口径，取代此前两份清单
（`..\r4b-r4h-reaudit-20261026\03-adjudication-list.md` 与
`06-adjudication-list-20261026.md`）；那两份按「原始证据不改写」纪律原样保留。
本文件 0 个 Markdown 链接。

---

## ① 两条性能红：修、认账、还是交主控？

当前实测（HEAD `3a6f046`，未注入慢帧）：

| 红 | input→presented p95 | 产品自身工作量 p95 | 呈现等待 p95 | 帧量子下限 | 契约 |
|---|---|---|---|---|---|
| P2-03-07 | **17.3957 ms** | 6.1708 ms | 13.0708 ms | 16655 us | 16.7 ms |
| P3-11-06 | **18.5765 ms** | 3.0552 ms | 16.4978 ms | 16586 us | 16.7 ms |

产品自身计算只占 6.17/3.06ms，其余全是呈现等待；而 60Hz 帧量子下限 16655/16586us
**已经贴近甚至超过 16.7ms 契约本身**。

**请裁**：(a) 优化产品侧（但只占 1/3，天花板明显）；(b) 正式接受为已知债务并按帧量子事实
给新验收口径；(c) 交主控裁定。

---

## ② R4-F 高对比：审计器不确定（原「4 条真实红」已撤回）

早前记为「R4-D5 OFF 下降沿 4 条真实红」，**已自纠撤回**。同一二进制连跑 3 轮 FAIL 数
**6/2/9** 跳变，3 轮 OFF 读回全部 `appliedMode=OFF`。机制上 OFF 转换逻辑正确，
问题在审计只用一次 `HcPumpSystemMessages` 读回，是否送达取决于当轮消息时序。

**请裁**：(a) 由 R4-D5 责任方先把该节改成确定（切换后显式驱动到状态稳定再读回），
复跑多轮取稳定失败集，再谈谁修；
(b) 由我改审计器（只改 `UIShell.R4DpiThemeAudit.dpr` 的测量时序，不动 R4-D5 产品逻辑）；
(c) 维持现状，把「该节不确定」如实记为未清项。

**已确认真实红（与上述无关，3/3 复现）**：`A-HC-18-IDEMPOTENT-ON`——重复 ON 不是空转，
`transitions` 继续增长。早前那轮它恰好 PASS，所以被完全漏掉。

---

## ③ ~~门禁重建后 manifest 陈旧~~ —— 已闭合

已为 2026-10-26 门禁重建生成同刻 manifest，包消费端恢复 **7/7、EXIT=0**。
附带流程要求：**manifest 必须随每次门禁重建刷新**。

---

## ④ 全量 DUnitX 的 300 秒预算

上轮全量 5,384 例跑到 301.19 秒被 TIMEOUT 掐死，断在
`Crypto.PBT.Property8_EncryptDecryptRoundTrip`。

**本轮进展**：已确认**权威跑测器 `Scripts\run_tests.ps1 -Type Unit -CI -Platform Win64`
能编译通过**（`DeepBaseTests` 进程实测运行中）——早前我手搓 `dcc64 -U` 报的
`E2003 DeleteVariable` 是**我的构建错误，不是源码回归**（`DeleteVariable` 确实声明在
`DeepFlow.Workflow.Context.pas` L105）。全量运行结果见当轮取证。

**请裁**：(a) 放宽预算；(b) 拆成多段跑并保留原始定义；(c) 正式列为接受的 not_verified。

---

## ⑤ not_verified 算不算交付门槛

当前清单：真实 TIP/TSF 物理输入、完整跨进程故障与真实断电、AXIS 生产装配。
（「混合 DPI/多屏」已按实测拆分为两条，见 ⑥。）

**请裁**：逐条标「门槛」或「交付后」。

---

## ⑥ 多屏已可测 / 混合 DPI 仍不可测，且审计器断言已过期

`UIShell.R4DpiThemeAudit.dpr` L1278 写的是
`Check('F-DPI-HW-MONITOR', MonitorCount = 1, ...)`——**只有恰好 1 台显示器才 PASS**，
文案 "single display detected" 是硬编码；L1282–1283 两条 `[BLOCKED]` 也把 `SM_CMONITORS=1` 写死。

本机实测 2 台物理显示器（`SM_CMONITORS=2`、`EnumDisplayMonitors=2`）：

```
monitor[0] 1920x1280 @96 DPI    monitor[1] 1920x1080 @96 DPI
```

所以：**多屏/跨屏拖拽硬件上已可测**，那两条 BLOCKED 结论已过期；
**混合 DPI 仍不可测**——两台都是 96 DPI，须改系统显示缩放方能构造。

**请裁**：(a) 重写该节断言，把多屏部分真跑起来（只改审计器）；
(b) 维持现状，把「多屏可测但未测」记为新的未清项。

---

## 不需要你动手的部分（已闭合）

- R4-A：唯一提交门六条入口重跑 `TOTAL=12 FAIL=0`、EXIT=0；门代码自 `886258b` 起逐字节未变
- R4-B：长度前缀编码 + `FromRowIndexDisguised` 抛异常 + Grid 无身份宁可少选；`state` 20/0
- R4-C：唯一 `ExecuteBinding` 路径 + `RegistrationId` 执行前复核 + 回调在锁外；`command` 23/0
- R4-G：`desktop-choice` 4/0；7 模式零断言入口单独记 FAIL；`dualproc` 19/0
- R4-E：37.0 Win64 工具链两条路径全绿；门禁 2026-10-26 复跑 `packages=14 ok=14 fail=0`
- R4-H：275 项探针 `TOTAL=275 FAIL=2 EXIT=2`（两条即保留红）；外部 UIA 双端链 18/0；
  旧/新 Gallery 强建 exit 0；包消费 7/7
- R3 七模式 127 项全绿；P1 9/0、R1Boundary 5/0、QueryLock Q01 1/0

## 不在本单范围（澄清）

`BLOCKED-39X-DATA`（3.9.x 列签名待目标机 dump，占位 `e4a7b3c9f1`）经核查
**不属于本单**：本单 WO 全文对 `39x`/`WeChat39`/`SchemaAdapter` 零提及。
该债务属 `WO-20260902-002` FIX-D 与 `WO-20261018-HB-JUDGE-001`，登记在
`tasks.md` 与 `CodeReview\20261018-AUDIT-主控-未完成工作总表.md` 第 10 项，
**不构成本工单的交付门槛**，也无需在本单裁定。
