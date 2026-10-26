# 待老板裁定清单（2026-10-26 合并版）

WO-20261019-HB-UISHELL-001。本文件取代 `..\r4b-r4h-reaudit-20261026\03-adjudication-list.md`
（后者保持原样不改，作为 2026-10-26 上午的历史记录）；R4-H 复跑后新增两项裁决输入，
故合并重列。工程上无权自决，一句话裁决即可继续。本文件 0 个 Markdown 链接。

---

## ① 两条性能红：修、认账、还是交主控？（R4-H 提供了新的关键输入）

当前实测（`evidence/r4h-reaudit-20261026/`，HEAD `3a6f046`，未注入慢帧）：

| 红 | input→presented p95 | 产品自身工作量 p95 | 呈现等待 p95 | 帧量子下限 | 契约 |
|---|---|---|---|---|---|
| P2-03-07 | **17.3957 ms** | 6.1708 ms | 13.0708 ms | 16655 us | 16.7 ms |
| P3-11-06 | **18.5765 ms** | 3.0552 ms | 16.4978 ms | 16586 us | 16.7 ms |

**新输入**：产品自身的计算只占 6.17ms / 3.06ms，其余全是呈现等待；
而帧量子下限 16655us / 16586us 已经**贴近甚至超过 16.7ms 契约本身**。
也就是说 16.7ms 这个目标比一个 60Hz 帧量子还紧，正常情况下几乎不可能稳定达标。

**请裁**：(a) 我现在去优化产品侧（但产品侧只占 1/3，天花板明显）；
(b) 你正式接受为已知债务，并按帧量子事实给出新的验收口径；
(c) 原样交主控裁定。

---

## ② R4-D5 高对比 OFF 转换的 4 条真实红

`UIShell.R4DpiThemeAudit` 48 项 FAIL=5，其中 4 条真实红：

```
A-HC-06-AUTO-REVISION     automatic adaptation advanced the token revision (26 -> 26)
A-HC-20-AUTO-OFF          coordinator restored the user appearance when the system
                          switched high contrast off (appliedMode=ON)
A-HC-21-AUTO-OFF-REVISION restoration advanced the token revision (26 -> 26)
A-HC-26-IDEMPOTENT-OFF    repeated OFF is a no-op: transitions 2 -> 3, noOps 15 -> 22
```

切**开**时协调器正确（取色与对比度全对），切**关**时当次窗口内不转换，
迟滞到下一阶段才翻 `appliedMode=OFF`。ON 方向对、OFF 下降沿迟滞。

归属：由 R4-D5 外观协调器（`57be76b`/`66a2c49`/`d480f0a`）引入，
不属本单 R4-A 门代码；但 §17.3 R4-F 要求「补实际主题字体/DPI/高对比」，故计为本单未清债务。

**请裁**：(a) 我直接修 OFF 下降沿（会动 R4-D5 代码，超出本单已交付范围）；
(b) 移交 R4-D5 责任方修，本单保持红并在交付状态里点名；
(c) 正式接受为已知债务并给新口径。

---

## ③ 门禁重建后 manifest 陈旧，消费端 C-PKG-03 转红

2026-10-26 门禁重建后 `DeepBaseVCL.bpl` SHA-256 变为 `D99BF5A7…FAD5D`
（3,723,776 B、PE `0x8664`、mtime `2026-10-26T02:17:06Z`）。
消费端 `C-PKG-03` 比对的是 **2026-10-23T22:00:27Z 冻结的** manifest（`24A819FF…C4E587`），
故 `TOTAL=7 FAIL=1`。这是构建时序，不是产品缺陷；正确修法是为本次门禁重建生成同刻 manifest。

**请裁**：(a) 我为本次门禁重建生成同刻 manifest 并重跑消费端，恢复 7/7；
(b) 维持现状，把「manifest 需随每次门禁重建刷新」记为流程要求。

---

## ④ 全量 DUnitX 的 300 秒预算

上轮全量 5,384 例跑到 301.19 秒被 TIMEOUT 掐死，断在
`Crypto.PBT.Property8_EncryptDecryptRoundTrip`，`timed_out=true`。
AGENTS.md 要求「存在未清债务一律禁止宣告 CLOSE」，而这一项目前挂在 not_verified 上。

**请裁**：(a) 放宽预算重跑一次；(b) 拆成多段跑并保留原始定义；
(c) 正式把「未结束全量」列为接受的 not_verified。

---

## ⑤ not_verified 清单算不算交付门槛

当前清单：真实 TIP/TSF 物理输入、完整跨进程故障与真实断电、AXIS 生产装配。
（「混合 DPI/多屏」已于今日按实测拆分为两条，见 ⑥。）

**请裁**：逐条标「门槛」或「交付后」。

---

## ⑥ 多屏已可测 / 混合 DPI 仍不可测，且审计器断言已过期

审计器 `UIShell.R4DpiThemeAudit.dpr` L1278 写的是
`Check('F-DPI-HW-MONITOR', MonitorCount = 1, ...)`——**只有恰好 1 台显示器才 PASS**，
文案 "single display detected" 是硬编码；L1282–1283 两条 `[BLOCKED]` 也把 `SM_CMONITORS=1` 写死。

本机现在实测 2 台物理显示器（`SM_CMONITORS=2`、`EnumDisplayMonitors=2`）：

```
monitor[0] 1920x1280 @96 DPI    monitor[1] 1920x1080 @96 DPI
```

所以：**多屏/跨屏拖拽硬件上已可测**，那两条 BLOCKED 结论已过期；
**混合 DPI 仍不可测**——两台都是 96 DPI，要造混合 DPI 必须改系统显示缩放。

**请裁**：(a) 我重写该节断言，把多屏部分真跑起来（只改审计器，不动 R4-D5 逻辑）；
(b) 维持现状，把「多屏可测但未测」如实记为新的未清项。

---

## 不需要你动手的部分（已闭合，仅供知晓）

- R4-A：唯一提交门六条入口在当前 HEAD 重跑 `TOTAL=12 FAIL=0`、EXIT=0；
  门代码自 `886258b` 起逐字节未变（`evidence\r4a-closure-20261026\`）
- R4-B：长度前缀编码 + `FromRowIndexDisguised` 抛异常 + Grid 无身份宁可少选；`state` 20/0
- R4-C：唯一 `ExecuteBinding` 路径 + `RegistrationId` 执行前复核 + 回调在锁外；`command` 23/0
- R4-G：`desktop-choice` 4/0；7 模式零断言入口单独记 FAIL；`dualproc` 19/0
- R4-E：37.0 Win64 工具链两条路径全绿；门禁 2026-10-26 复跑 `packages=14 ok=14 fail=0`
- R4-H：210 探针 `TOTAL=275 FAIL=2 EXIT=2`（两条即保留红）；外部 UIA 双端链 18/0
- R3 七模式 127 项全绿；P1 9/0、R1Boundary 5/0、QueryLock Q01 1/0
