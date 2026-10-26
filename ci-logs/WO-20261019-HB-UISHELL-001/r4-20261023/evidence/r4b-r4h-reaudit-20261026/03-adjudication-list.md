# 待老板裁定清单（2026-10-26）

WO-20261019-HB-UISHELL-001。以下四项工程上无权自决，需一句话裁决即可继续。
本文件 0 个 Markdown 链接。

---

## ① R4-D5 高对比 OFF 转换的 4 条真实红

`UIShell.R4DpiThemeAudit` 48 项 FAIL=5，其中 4 条是真实红：

```
A-HC-06-AUTO-REVISION     automatic adaptation advanced the token revision (26 -> 26)
A-HC-20-AUTO-OFF          coordinator restored the user appearance when the system
                          switched high contrast off (appliedMode=ON)
A-HC-21-AUTO-OFF-REVISION restoration advanced the token revision (26 -> 26)
A-HC-26-IDEMPOTENT-OFF    repeated OFF is a no-op: revision unchanged (26),
                          transitions unchanged (3), no-op passes grew (15 -> 22)
```

现象：切**开**高对比时协调器正常（2 次转换、取色与对比度全对）；
切**关**时当次窗口内不转换，直到下一阶段才翻 `appliedMode=OFF`。
ON 方向对、OFF 方向迟滞，指向 `66a2c49` 状态节流 / `d480f0a` 确定式启动对下降沿的处理。

归属：这几条由 `57be76b`/`66a2c49`/`d480f0a`（R4-D5 外观协调器）引入，
不属本单 R4-A 门代码；但 §17.3 R4-F 要求「补实际主题字体/DPI/高对比」，故计为本单未清债务。

**请裁**：(a) 我直接修 OFF 下降沿（会动 R4-D5 代码，超出本单已交付范围）；
(b) 移交 R4-D5 责任方修，本单保持红并在交付状态里点名；
(c) 你正式接受为已知债务并给新口径。

---

## ② 多屏已可测 / 混合 DPI 仍不可测，且审计器断言已过期

审计器 `UIShell.R4DpiThemeAudit.dpr` L1278 写的是：

```pascal
Check('F-DPI-HW-MONITOR', MonitorCount = 1,
  Format('Physical monitor count: %d (single display detected)', [MonitorCount]));
```

即**只有恰好 1 台显示器才 PASS**，文案 "single display detected" 是硬编码。
本机现在实测 2 台物理显示器（`SM_CMONITORS=2`，`EnumDisplayMonitors=2`）：

```
monitor[0] 1920x1280 @96 DPI    monitor[1] 1920x1080 @96 DPI
```

所以：

- **多屏 / 跨屏拖拽：硬件上已可测**，审计器那两条写死 `SM_CMONITORS=1` 的 `[BLOCKED]` 结论已过期；
- **混合 DPI：仍不可测**——两台都是 96 DPI，要造混合 DPI 必须改系统显示缩放。

这条同时意味着 WO 的 not_verified 项「混合 DPI/多屏」应拆成两条不同口径记账。

**请裁**：(a) 我重写该节断言，把多屏部分真跑起来（仍不动 R4-D5 逻辑，只改审计器）；
(b) 维持现状，把「多屏可测但未测」如实记为新的未清项。

---

## ③ 全量 DUnitX 的 300 秒预算

上轮全量 5,384 例跑到 301.19 秒被 TIMEOUT 掐死，断在
`Crypto.PBT.Property8_EncryptDecryptRoundTrip`，`timed_out=true`。
「未结束全量」目前挂在 not_verified 上，而 AGENTS.md 要求「存在未清债务一律禁止宣告 CLOSE」。

**请裁**：(a) 放宽预算重跑一次；(b) 拆成多段跑并保留原始定义；
(c) 正式把「未结束全量」列为接受的 not_verified。

---

## ④ not_verified 清单算不算交付门槛

当前清单：真实 TIP/TSF 物理输入、混合 DPI/多屏、完整跨进程故障与真实断电、AXIS 生产装配。

如果这些是 CLOSE 的前置条件，本单结不了；如果是交付后事项，本单可结。
这是范围问题，不是能力问题。

**请裁**：逐条标「门槛」或「交付后」。

---

## 不需要你动手的部分（已闭合，仅供知晓）

- R4-A：唯一提交门六条入口在当前 HEAD `3a6f046` 重跑，`TOTAL=12 FAIL=0`、EXIT=0；
  门代码自 `886258b` 起逐字节未变（`evidence\r4a-closure-20261026\`）
- R4-B：长度前缀编码 + `FromRowIndexDisguised` 抛异常 + Grid 无身份宁可少选；`state` 20/0
- R4-C：唯一 `ExecuteBinding` 路径 + `RegistrationId` 执行前复核 + 回调在锁外；`command` 23/0
- R4-G：`desktop-choice` 4/0；7 模式零断言入口单独记 FAIL；`dualproc` 19/0
- R3 七模式合计 127 项全绿；P1 9/0、R1Boundary 5/0
- R4-E：37.0 Win64 工具链两条路径全绿、磁盘 vs manifest 14/14（`evidence\r4e-win64-retest-20261024\`）
