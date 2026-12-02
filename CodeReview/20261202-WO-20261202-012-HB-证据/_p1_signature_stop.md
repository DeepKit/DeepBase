# P1 MASTER-001 签名计时 — 停等报告

按工单停等条件：「存在秒级以上耗时或卡死 → 定位到具体调用，停，报主控」。

## 方法

`Scripts\probe_plugin_signature_timing.ps1`：P/Invoke `WinVerifyTrust`，标志与产品一致：

- `WTD_REVOKE_NONE`
- `WTD_CACHE_ONLY_URL_RETRIEVAL`（`Core\DeepBase.PluginManager.pas` VerifyPluginSignature）

三种输入 × 冷/热 × 10。拆分探针：`Scripts\probe_plugin_signature_timing_split.ps1`（VERIFY vs CLOSE）。

## 数据摘要

| 输入 | 冷 max (ms) | 热 max (ms) | status |
|---|---:|---:|---|
| 未签名夹具 `Tests\Regression\R7P4Probe.bpl` | 1 | 1 | `0x800B0100` TRUST_E_NOSIGNATURE |
| 系统已签名 `kernel32.dll` | **2671** | 12 | `0x00000000` |
| 不存在路径 | 0 | 0 | `0x80092003` |

完整表：`_signature_timing.csv` / `_signature_timing_summary.txt` / `_signature_timing_run.log`。

## 定位

拆分（同进程内冷→热）：

```
kernel32.dll  VERIFY=2980ms  CLOSE=0ms  status=0
kernel32.dll  VERIFY=11ms    CLOSE=0ms  status=0
R7P4Probe.bpl VERIFY=0~1ms   CLOSE=0ms  status=0x800B0100
```

**耗时在 `WinVerifyTrust` 的 `WTD_STATEACTION_VERIFY` 上**，不在 CLOSE。未签名夹具与缺失路径均亚毫秒，与 MASTER-001「插件签名挂死」原线索（未签名 BPL 加载路径）**不一致**；秒级出现在**已签名系统二进制的进程内首次 VERIFY**（疑似 cryptsvc/目录缓存一次性热身），随后同进程热路径约 10–12ms。

## 已完成（不停等部分）

- R7P4Probe 重建：`.text` 与仓内二进制一致（`.rsrc` 因编译时间戳不同，守卫只卡 CODE）。
- 守卫：`python Scripts/check_r7p4probe_fixture.py`（已挂 `Scripts\run_tests.ps1` Unit 编译前）。
- 证据：`_r7p4_compare.txt`、`_r7p4_rebuild1.log`。

## 未做（等裁定）

P2 句柄归因、P3 debt 关闭、P4 全量与提交。工作树有 P1 相关未提交改动，**未 commit**。

## 请主控裁定

1. 将「signed 冷启动一次性秒级」视为可接受平台热身，MASTER-001 线索对**未签名插件路径**关闭为不成立；或
2. 要求继续挖 cryptsvc / 目录缓存（仍属停等后的新指示）。
