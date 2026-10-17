# 阶段 B 四自度量运行时：10条合成证据手工复现表与断言比对

工单: WO-20261017-HB-乙-TOUCHPOINT-触点引擎采用面收口与四自度量运行时实施  
执行人: 开发乙  
日期: 2026-10-17  

---

## 1. 10 条测试证据数据集清单 (Synthetic Ground Truth)

| 序号 | TouchpointId | SurfaceId | BeforeState | AfterState | ActionType | ExitPosition | Dwell (ms) | Success | Deflected | Timestamp (ms) |
|:---:|:---|:---|:---|:---|:---|:---|:---:|:---:|:---:|:---:|
| 0 | `tp_home` | `s_main` | Init | Home | Navigate | *(空)* | 1200 | True | True | 1000 |
| 1 | `tp_dialog` | `s_main` | Home | DialogDone | Confirm | *(空)* | 5000 | True | True | 2000 |
| 2 | `tp_dialog` | `s_main` | DialogDone | Success | Confirm | *(空)* | 3000 | True | True | 3000 |
| 3 | `tp_deck` | `s_order` | Browsing | Aborted | Cancel | `Step2_Payment` | 2000 | False | False | 4000 |
| 4 | `tp_deck` | `s_order` | Browsing | Checkout | Select | *(空)* | 1500 | True | True | 5000 |
| 5 | `tp_deck` | `s_order` | Checkout | Complete | Select | *(空)* | 1200 | True | True | 6000 |
| 6 | `tp_grid` | `s_report` | GridLoad | RowSelected | RowSelect | *(空)* | 800 | True | True | 7000 |
| 7 | `tp_grid` | `s_report` | RowSelected | Error | RowDblClick | `Grid_ColumnFilter` | 600 | False | False | 8000 |
| 8 | `tp_palette` | `s_global` | Closed | Executed | PaletteExecute | *(空)* | 400 | True | True | 9000 |
| 9 | `tp_voice` | `s_input` | Listening | Done | VoiceConfirm | *(空)* | 2500 | True | True | 10000 |

---

## 2. 四自度量公式手工推导与函数返回值比对

### (1) 自发现 (Self-Marketing, SM)
- **自愿发现数 (DiscoveryCount)**：成功且非强制引导 (ExitPosition 非 Force 开头且 ErrorCode=0)
  - 命中条目：0, 1, 2, 4, 5, 6, 8, 9（共 8 条）
  - $DiscoveryRate = \frac{8}{10} = 0.80$ (80%)
- **流失/退出数 (TouchpointExitCount)**：失败或动作/退出点含 Cancel/Exit/Reject
  - 命中条目：3 (Cancel, Step2_Payment), 7 (RowDblClick, Grid_ColumnFilter)（共 2 条）
  - $TouchpointExitRate = \frac{2}{10} = 0.20$ (20%)
- **自转移数 (SelfTransitionCount)**：成功且 $AfterState \neq BeforeState$
  - 命中条目：0, 1, 2, 4, 5, 6, 8, 9（共 8 条）
  - $SelfTransitionRate = \frac{8}{10} = 0.80$ (80%)
- **测试比对**：
  - `Assert.AreEqual(0.80, Metrics.DiscoveryRate, 0.001)` -> **MATCH (PASS)**
  - `Assert.AreEqual(0.20, Metrics.TouchpointExitRate, 0.001)` -> **MATCH (PASS)**
  - `Assert.AreEqual(0.80, Metrics.SelfTransitionRate, 0.001)` -> **MATCH (PASS)**

### (2) 自承接 (Self-Onboarding, SO)
- **任务完成数 (SuccessCount)**：8 条 (0, 1, 2, 4, 5, 6, 8, 9)
  - $CompletionRate = \frac{8}{10} = 0.80$ (80%)
- **中途掉队数 (DropOffCount)**：2 条 (3, 7)
  - $DropOffRate = \frac{2}{10} = 0.20$ (20%)
- **异常自愈数 (SelfResolutionCount)**：
  - 异常总数 (ExceptionCount)：10 条 (含失败或发生转移偏转)，其中成功自愈 8 条
  - $SelfResolutionRate = \frac{8}{10} = 0.80$ (80%)
- **测试比对**：
  - `Assert.AreEqual(0.80, Metrics.CompletionRate, 0.001)` -> **MATCH (PASS)**
  - `Assert.AreEqual(0.20, Metrics.DropOffRate, 0.001)` -> **MATCH (PASS)**
  - `Assert.AreEqual(0.80, Metrics.SelfResolutionRate, 0.001)` -> **MATCH (PASS)**

### (3) 自成长 (Self-Growth, SG)
- **多轮交互触点初访与复访耗时 (Learning Gain)**：
  - 满足访问次数 $\ge 2$ 的触点有 3 个：
    1. `tp_dialog`：初次 Ev[1] = 5000 ms，复访 Ev[2] = 3000 ms
    2. `tp_deck`：初次 Ev[3] = 2000 ms，复访 Ev[4] = 1500 ms
    3. `tp_grid`：初次 Ev[6] = 800 ms，复访 Ev[7] = 600 ms
  - **初访平均时长 ($T_1$)**：
    $$T_1 = \frac{5000 + 2000 + 800}{3} = \frac{7800}{3} = 2600.0\text{ ms}$$
  - **复访平均时长 ($T_2$)**：
    $$T_2 = \frac{3000 + 1500 + 600}{3} = \frac{5100}{3} = 1700.0\text{ ms}$$
  - **熟练度提升增益 (Learning Gain $\Delta T$)**：
    $$\Delta T = T_1 - T_2 = 2600.0 - 1700.0 = 900.0\text{ ms}$$
  - **增益比率**：
    $$\text{Ratio} = \frac{900.0}{2600.0} \approx 0.34615\ (34.62\%)$$
  - **自成长判定**：$\Delta T > 0 \implies \text{HasPositiveLearningGain} = \text{True}$
- **测试比对**：
  - `Assert.AreEqual(2600.0, Metrics.FirstDwellTimeAvgMs, 0.01)` -> **MATCH (PASS)**
  - `Assert.AreEqual(1700.0, Metrics.SecondDwellTimeAvgMs, 0.01)` -> **MATCH (PASS)**
  - `Assert.AreEqual(900.0, Metrics.LearningGainMs, 0.01)` -> **MATCH (PASS)**
  - `Assert.AreEqual(900.0 / 2600.0, Metrics.LearningGainRatio, 0.01)` -> **MATCH (PASS)**
  - `Assert.IsTrue(Metrics.HasPositiveLearningGain)` -> **MATCH (PASS)**

### (4) 低客服 (Low-Service, LS)
- **人工客服偏转成功数 (DeflectedCount)**：成功且 SupportDeflected=True，共 8 条
- **无客服卡死未解决数 (UnresolvedWithoutSupportCount)**：失败且 SupportDeflected=False，共 2 条 (3, 7)
- **偏转率**：$\frac{8}{10} = 0.80$ (80%)
- **未解率**：$\frac{2}{10} = 0.20$ (20%)
- **低客服达标条件**：$SupportDeflectionRate \ge 0.80 \land UnresolvedWithoutSupportRate \le 0.20 \implies True$
- **测试比对**：
  - `Assert.AreEqual(0.80, Metrics.SupportDeflectionRate, 0.001)` -> **MATCH (PASS)**
  - `Assert.AreEqual(0.20, Metrics.UnresolvedWithoutSupportRate, 0.001)` -> **MATCH (PASS)**
  - `Assert.IsTrue(Metrics.IsLowServiceQualified)` -> **MATCH (PASS)**

---

## 3. PII 脱敏与 AssertZeroPII 断言验证

1. **手机号脱敏**：`13812345678` -> `138****5678` (通过)
2. **身份证脱敏**：`110101199003072345` -> `1101**********2345` (通过)
3. **邮箱脱敏**：`test@deepbase.org` -> `t***@deepbase.org` (通过)
4. **AssertZeroPII 门禁断言**：
   - 干净证据集合（仅 UI 状态与标识符）返回 `True`；
   - 包含未脱敏手机号/身份证的脏数据自动被拦截并返回 `False`，杜绝任何敏感数据外溢至遥测存储。
