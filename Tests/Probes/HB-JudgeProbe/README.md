# HB.JudgeProbe — WP1 非视觉验收探针

工单：`WO-20261018-HB-JUDGE-001`（WP1 · Core 类型化判读服务与最小编排）
性质：**离线可重复夹具**。只证明契约，不充当提供商实测（WP5）或产品可用性证据。

## 唯一验证入口

```bash
python run_judge_verification.py \
  --compiler "<dcc64.exe>" \
  --evidence-dir "<evidence-dir>" \
  [--mutants --mutant-dir "<mutant-dir>"] \
  [--desktop "winsta0\\default"]
```

- 入口按 `SOURCE_SET` 冻结源码闭包到 `run-NNN/frozen`，用 `-B` 重新构建两个真实入口：
  `HB.JudgeProbe`（两个参数：CoreDir、OutDir）与 `HB.JudgeConsumeSample`（一个参数：OutDir）。
- 子进程由入口内的原生 `CreateProcessW` 启动，`STARTUPINFO.lpDesktop` 是真实字段；
  Python `subprocess` 不转发该字段，故不得用于产品子进程。
- 结果协议只有一份：每次运行产生 `[PASS|FAIL] <id>` 逐条结果、`TOTAL=n FAIL=m`
  （消费样例为 `SCENARIOS=n FAIL=m`）和 `RESULT: PASS|FAIL`；校验 declared 总数/失败数
  与真实行数、RESULT、退出码、超时/原生状态一致。正常与变异共用同一份校验。
- 每次调用独占 `run-NNN`；失败的首跑不被后续成功覆盖；整轮失败也写 `run-summary.json`。
- 阶段记录 `record.json` 有执行级状态与最终分类两级，最终分类由消费者写回，
  不把底层 “COMPLETED” 当成 PASS。
- 变异只在基线 `PASS` 且协议合法时运行；否则三项均为 `NOT_RUN` 并记录原因。
  接受条件为精确单条 `PASS→FAIL`、标签匹配、其余结果不变、`140/1`、退出非 0。

## 自检与 CLI 矩阵

```bash
python Run-JudgeSelfCheck.py --compiler "<dcc64.exe>" --source-root "<repo>" --out "<dir>"
python Run-JudgeR14Matrix.py --compiler "<dcc64.exe>" --out "<dir>"
```

- 自检：24 项原检查加协议虚报、最终记录、桌面正/负回读；每个原生阶段记录都落最终分类。
- 矩阵：真实入口 140/0 与 11/0、三种真实变异、自检、合法/矛盾/虚报/缺汇总/超时/原生
  协议控制、启动/构建失败或超时加 `--mutants`、桌面查询失败/无效值/请求不符/不存在桌面，
  以及同一 EvidenceDir 先失败后成功。控制夹具与真实入口分栏标注。
- `Controls/` 下的控制编译器与协议控制程序**只测协议**，不代替真实入口；
  矩阵中的真实入口步骤另以真实源码强制构建。

## 桌面回读

`HB.JudgeDesktopProbe.dpr` 是 GUI 链接的 Delphi 探针，向 OS 查询自己实际所在的
窗口站/桌面并写入文件。`winsta0\default` 回读为 `WinSta0<TAB>Default`；
不存在的 `winsta0\mc-no-such-desktop` 以 `0xC0000142` 退出；查询失败、`None<TAB>None`、
空文件、错桌面均判回读失败。请求值从不代替回读值。

## 覆盖范围（与工单 WP1 验收逐条对应）

| 验收项 | 检查 | 要点 |
|---|---|---|
| V-1 | V-1.1/1.2 | 四个 Core 单元的 uses 白名单 + 源码无 `Vcl./FMX./Winapi./FireDAC.` 字样 |
| V-1 | V-1.3 | 扫描器本身正负校准（`Vcl.Controls` 必须被拒、纯 RTL 必须被收） |
| V-1 | V-1.4 | 提供商回调内可读服务状态（锁在 provider 调用外释放，不阻塞/不死锁） |
| V-2 | V-2.1–2.6 | Choice / Score / Noul 三类原语逐字返回；问题/判据/输入版本可回查 |
| V-2 | V-2.7 | 反射断言 `TDbJudgeRawResult` 无 probability/score/signal/effect 字段 |
| V-3 | V-3.1 | 提供商抛异常 → `jsTransportError` 观测，生命周期不丢，服务后续可用 |
| V-3 | V-3.2/3.3 | 无脚本应答、`jsTimeout`、`jsProviderRejected`（原因逐字保留） |
| V-3 | V-3.4/3.5/3.6 | 传输失败出人工路径；取消不算故障；`jsCancelled` 不并入传输错误 |
| V-4 | V-4.0–4.4 | 三类陈旧路径（代次被超 / 输入改版 / 上下文漂移）+ 审计留存 + 不被覆盖 |
| V-5 | V-5.0–5.6 | 40→7 有界收敛、保留/丢弃引用逐条可寻、陈旧排除计数、确定性复跑 |
| V-6 | V-6.1–6.5 | 无可靠候选复用冻结态（不硬凑）、材料预检阻断、无静默重试、计划排序 |
| V-7 | V-7.0–7.5 | 高分无授权不过门、有效既有授权不重签、过期/越域拒绝、陈旧拒绝 |
| 编排 | ORCH-1–5 | 同输入异标签上浮给人、一致不虚构矛盾、环路拒绝、未知依赖登记、预检确定 |

## 人工路径与授权边界（本探针坚持的语义）

- 机器观测**不**转换成 `TEhaiTraceRecord`：冻结的 meta-action 枚举只描述人的动作。
- 编排层**不**代选、**不**打分排序、**不**相乘概率、**不**自动消解矛盾。
- 授权判定只经产品侧 `IDbJudgeDomainGate`；Core 参考实现复用冻结的
  `TEhaiAuthorityBasis.Covers/IsValidAt`（fail-closed），不自造领域规则。

## 已知边界（not_verified）

- 未接入任何真实提供商：`TDbSimulatedJudgeProvider` 是确定性夹具。
- 未覆盖视觉宿主、真实窗口、DPI/焦点、产品三入口（属 WP2/WP3）。
- 未做跨平台（FMX）验证；本探针只证明 Win64 控制台下的非视觉契约。
- 桌面回读证明进程附着的工作站/桌面，不证明真实窗口、渲染或用户交互。
