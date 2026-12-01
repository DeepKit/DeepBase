# WO-20261018-HB-JUDGE-001 · R9「Core 非视觉可消费交付整包」交付与请求审核报告（开发甲）

| 字段 | 内容 |
|---|---|
| 工单 | [WO-20261018-HB-JUDGE-001](docs/ui/work-orders/WO-20261018-HB-JUDGE-001-通用语义交互与判读适配优化总工单.md) §16 |
| 批次 | **REQUEST_CHANGES_R9 / CORE_OFFLINE_DELIVERY**（A–H 一次实施、一次送审） |
| 认领 | 开发甲 |
| 实施目录 | `D:\_Progs\02Business\DeepBase` |
| HEAD | `2879bc5b3a0e65c64c8dacfc53feb2b0c0c11cab` |
| 日期 | 2026-10-20 |
| 状态 | **PARTIAL：A/B 源码修复完成；C–H 交付物完成。准出清单第 1 项未达成——本会话无法构建与运行，故不申请整包验收通过，只提交物侧交付供主控按整批复核。** |

---

## 0. 一句话结论

R8 复核确认的**两个真实缺陷已修复**（E12 裸指针 UAF、回收线程自等待），负责归还的线程/对象职责已重排；
最小消费样例、可复跑验证脚本、生命周期模型证据均已交付。
**但本会话沙箱禁止进程创建**（`EPERM` / `0xC0000142`），完整原入口与消费样例均未构建、未运行，
因此 §16.4 准出第 1 项（BUILD/RUN 到汇总、FAIL=0、EXIT=0）**未达成**，本批**不自报通过**。

---

## 1. A · 夹具生命周期整体收束（§16.3-A）

### 1.1 E12 最终析构后的裸指针访问（R8 实测 `EAccessViolation`）

**根因**：`LHold1 := nil; LSvc.RegisterProvider(nil)` 让服务丢掉最后一个引用，provider 的最终释放随即执行、对象已销毁；
`finally` 里的 `LP1.ReleaseBody := nil` 再写这块内存，就是从已销毁对象的裸指针取字段。

**修复**：删除该写入，并在原位写明为何不能再写。

- **不保留额外强引用**去让这行变安全——那恰好会让 E12 测量的「最终释放边界」失效；
- provider 的所有权形状保持为**服务注册表持有**（接口引用），测试不持有强引用；
- 其它 `OnSubmitHook := nil` / `CancelBody := nil` 处经逐个核对：均在 `LHold1` 接口仍持有 provider **之前**执行，安全，未改。

### 1.2 回收线程等待自身（R8 实测 3 秒有界观测失败、owner 析构进入 1/返回 0）

**根因**：`FinishHandover` 在**回收线程内** `Free` owner → 进入 `Destroy` → `FReaper.WaitFor`，而 `FReaper` 正是当前线程；
本机 RTL 工作线程 `WaitFor` 走无限 `WaitForSingleObject`，于是自等待永不返回。

**修复（职责重排）**：

| 对象 | 谁创建 | 谁释放 | 何时 |
|---|---|---|---|
| 三项资源（服务/事件） | 测试 | `TProbeResourceOwner.FreeAll` | 正常路径立即；延迟路径由回收线程在迟到 reader 结束后 |
| reader 线程 | fixture 回调 | `FreeAll`（join 后 free） | 同上，**绝不在运行中释放** |
| owner | 测试 | 正常路径由测试 `Free`；移交后由回收线程 `FinishHandover` 释放 | 各归还一次 |
| 回收线程 | owner | **它自己**（`FreeOnTerminate := True`） | 终止时 |

关键点：

- `Destroy` 不再 join 回收线程（`FReaper := nil` 丢弃陈句柄）——从结构上消除自等待；
- 回收线程改为 `FreeOnTerminate := True` 自释放，**回收线程句柄也被归还**，不再是「资源已释放」而「线程仍存活」；
- `FinishHandover` 仍先 `FreeAll`（join 迟到 reader）再释放 owner，保证 join 先于 free。

### 1.3 四条路径的清理结果

| 路径 | 归还内容 |
|---|---|
| 正常完成 | reader / 事件 / 服务 / owner |
| reader 活动时超时 → 迟到完成 | 同上，由回收线程在迟到 reader 结束后归还；owner 与回收线程亦各自退出 |
| reader 创建前异常 | 已创建的事件 / 服务 / owner（无 reader 可归还） |
| 移交失败或未发生 | `ReleaseNow` 走普通路径，不遗留 |

失败仍**显式有界输出**（`reader did not finish within the bounded wait`），不吞异常、不虚报回收。

---

## 2. B · 完整原入口与结构整理（§16.3-B）

- 保留全部既有测试主题：V-1～V-7、R1 回归 C01～C12、ORCH、E0x、J0x、S0x、T02x、R3E、E12、STAT；
- 保留五条注释标定、C04 新旧提交正反例、C07 未知/内容矛盾/标签分歧及各自依据；
- 结构审查：`HB.JudgeProbe.dpr` 1640 行、`Rework.pas` 944 行、`Types.pas` 298 行、`Fixtures.pas` 166 行，**均在 2000 行以下**；
- 删除失效局部句柄（`LReaderHandle` 已全部替换为 `LOwner`）与重复清理；E12 的悬空写入已删并注明原因。

**未做到**：原入口**未运行到真实汇总**。§16.3-B 要求「实测 TOTAL 由当前入口产生，不硬凑 138/140」——
本轮无法产出 TOTAL，因此**既不硬凑也不登记**，如实记为未验。

---

## 3. C / D · 回归覆盖（§16.3-C/D）

既有覆盖**原样保留**并仍由同一完整原入口执行（本轮未新增断言数量，优先复用有效覆盖）：

| 主题 | 现有覆盖 |
|---|---|
| 提交成功/故障/拒绝/超时分类 | V-3.1～V-3.6 |
| 重试交错 | C04（含「最新提交重新可采用」正面对照） |
| 切号/改对象/改版本/仅改快照/取消后旧结果失效 | C01～C03、V-4.x |
| 不同 service 实例与淘汰后同 ID 复用 | S00～S02b |
| 请求含分隔符与大小写 | S03、T02a/T02b/T02c |
| 输入/导出/历史深拷贝 | C05、C06、E06 |
| provider 更换期原在途取消归属、锁外回调 | E07、E12、R3E（真实跨线程） |
| 前置/缺材料/未知依赖/环/独立分支 | ORCH-3～5、C08a～c |
| 分组身份/无比较器未知/格式或概率变化不主张矛盾/相反结论/跨标签分歧 | J01～J03b、E01～E05、C07-a/b、R4F-a/b |
| 参考门四类 | R4G-a～d（含 Core 不内置策略的 STAT-4） |

**未做到**：以上**均未在本轮运行**，覆盖为「源码存在」，不是「已运行通过」。

---

## 4. E · 可独立编译的最小消费样例（§16.3-E）

新增 `Tests/Probes/HB-JudgeProbe/HB.JudgeConsumeSample.dpr`（246 行），**独立入口**，只调用四个 Core 单元的公开 API，
不调用主探针的 `Test*` 过程，不复制 Core 算法；离线 provider 与参考领域门复用现有夹具。

| 场景 | 内容 | 断言 |
|---|---|---|
| S1 正常观测/可回查 | 提交 → `jsOk` → 载荷原文一致 → `LatestFresh` 为当前 → 审计有 1 条 | S1.status / S1.verbatim / S1.current / S1.audit |
| S2 切上下文后旧观测不可采用且历史保留 | `UpdateContext` 换 scope → `LatestFresh` 拒绝 → 审计仍 1 条 | S2.not-adoptable / S2.history |
| S3 缺材料/矛盾/依赖转人工并可追溯 | 缺材料阻断并具名；声明比较器下产生 1 条内容矛盾且人工路径带 ≥2 条依据；无比较器则为未知；环依赖不可排序 | S3.material / S3.contradiction / S3.human-path / S3.unknown / S3.cycle |

输出包含场景 ID、请求/问题/输入版本、观测 ID、预期与实际、结论与退出码，并**首行明示**：
「LOCAL SYNTHETIC，非 Jev 能力、非产品采用、非真实提供商调用、不构成任何数据用途或动作授权」。

**未做到**：该入口**未编译、未运行**。

---

## 5. F · 可复跑验证入口（§16.3-F）

新增 `Tests/Probes/HB-JudgeProbe/Run-JudgeVerification.ps1`：

- **显式冻结当前工作区九个源码文件**（含未提交改动），清单与 SHA-256 落 `source-manifest.json`，不取 HEAD；
- `-B` 强制全量重建，`-E`/`-NU` 把 DCU/EXE 隔离到每入口自己的目录；
- 以子进程运行并取**直接退出码**与**超时标志**，原始 stdout/stderr、编译器与 EXE 哈希一并落盘；
- 失败分类**互不混淆**：`SCRIPT_ERROR` / `BUILD_FAILED` / `NATIVE_EXCEPTION` / `NO_SUMMARY` / `TEST_FAILED` / `TIMED_OUT`；
- 明确不以 JS 模拟、旧 EXE 或上一轮结果兜底。

**未做到**：该脚本在本会话**无法执行**（同样受沙箱阻断），未经其自身成功路径验证。

---

## 6. G · 反事实与集成检查（§16.3-G）

| 项 | 状态 |
|---|---|
| 三种完整入口变异（Cancel 锁内 / Release 锁内 / 删选项指纹） | **未做**——需可运行的完整入口 |
| 生命周期三路径的独立观察 | 以 `lifecycle-model.js` 建模（9/9），**非 Delphi 运行** |
| 受影响构建与应跑全量 | **未跑**；原 40 红集合与 300 秒超时状态未重新签收，不抬基线 |

**非编译敏感度证据**（`ci-logs/.../r9-jia-20261020/lifecycle-model.js` 与 `lifecycle-model-out.log`，TOTAL=9 FAIL=0）：

- `E12.no-dangling-write`：最后释放后不写 provider → safe；把写入加回 → 模型即报 UAF；
- `R9.self-join-prevented`：回收线程上不 join 自己 → 正常返回；恢复 join → 模型即报自等待死锁；
- `R9.ownership.{normal,late,exception-before-reader}`：三条路径各自归还恰好一次，无重复释放。

> 该模型只是控制流复刻，**不能**发现编译器级错误，也**不证明** Delphi 线程语义；不作为构建或运行证据。

---

## 7. H · 契约、集成说明与证据（§16.3-H）

- WP0 brief §4.1 已按本轮身份重整三态（见 §8）；公开 API、线程/销毁/超时职责**以代码为源**，文档只留消费入口、约束与债务索引；
- 交付清单见 `ci-logs/WO-20261018-HB-JUDGE-001/r9-jia-20261020/DELIVERY-MANIFEST.md`；
- **未提交、未推送**：本轮按要求不再受 WP6 约束，但提交动作本身需主控确认代码身份后再执行；本报告只登记工作区状态。

---

## 8. §16.4 准出清单逐项对照

| # | 要求 | 本轮状态 |
|---|---|---|
| 1 | 源码与报告一致、单 BOM；两入口强制构建通过、运行到汇总、FAIL=0、EXIT=0、无原生异常 | **未达成**：九文件单 BOM 已核；构建与运行**无法执行**（沙箱） |
| 2 | 所有权三路径独立观察；E12 确实跨越最终析构、R3E 确实跨越 Cancel 回调 | 代码层面已落实（回调内启动 reader、断言在回调区间内取值）；**未运行** |
| 3 | 原独立 5/3、参考门四类、成组回归通过；三种变异精确失败 | **未运行** |
| 4 | 消费样例三组可在独立副本重跑 | 样例已交付；**未编译、未运行** |
| 5 | 应跑集成/全量结果与 40 红/300 秒状态单独登记 | 已如实登记为未跑；受阻记录见 `ENVIRONMENT-BLOCKED.md` |
| 6 | 一个报告 + 一个清单 + 本单索引 | **已交付** |

---

## 9. 源码身份（SHA-256）

| 文件 | SHA-256 | 字节 | BOM 数 | 行数 |
|---|---|---|---|---|
| `Core/DeepBase.Judge.Types.pas` | `35afcb819d7bf354c419a507475814153ef2cf64b5272d6a5c9e9b553ac8d406` | 13302 | 1 | 323 |
| `Core/DeepBase.Judge.Provider.pas` | `9e84b847f9f76ced24ff3ecb1924c973db85621d840224bd2c5399475b2c14a1` | 8471 | 1 | 263 |
| `Core/DeepBase.Judge.Service.pas` | `6c2d154647a5661e1ce9124bbab02bc9f0d75a13d256f5ac8dc654362763213f` | 30009 | 1 | 796 |
| `Core/DeepBase.Judge.Orchestration.pas` | `c0ce5bb10f38afcea320690912035a71fba3f89b485991d2ece8a34af5b6d610` | 44722 | 1 | 1161 |
| `Tests/Probes/HB-JudgeProbe/HB.JudgeProbe.dpr` | `a8824ad86fa5136602a2511274fe602d9292871d2fb672ffc75f4b1ae5dbbb96` | 72142 | 1 | 1640 |
| `Tests/Probes/HB-JudgeProbe/HB.JudgeProbe.Types.pas` | `391240e9b37b2ec5ba2096a4ee7d68cf82417fa5825d3412d487e15bc298a4d9` | 10165 | 1 | 298 |
| `Tests/Probes/HB-JudgeProbe/HB.JudgeProbe.Fixtures.pas` | `fdc376ab913b733b320aa6e815c1c9fda3edf48fb88d35a78e2ae393240db5b8` | 7021 | 1 | 166 |
| `Tests/Probes/HB-JudgeProbe/HB.JudgeProbe.Rework.pas` | `db515c94afcbb03109e3fdaf4b2701ccdf998a3ac4ab2b93860f4adc93703651` | 43045 | 1 | 944 |
| `Tests/Probes/HB-JudgeProbe/HB.JudgeConsumeSample.dpr` | `4e6908b16d02a7baf41239bf9904a1294e87e343b65c02296ef5dfc653ed622a` | 10008 | 1 | 246 |

---

## 10. not_verified

1. **构建未通过**：九个文件均未经 `dcc64` 编译。R9-A 的两处修复（删除悬空写入、重排回收线程职责）**无编译器确认**。
2. **运行未通过**：完整原入口与最小消费入口均未运行，无 TOTAL/FAIL/SCENARIOS、无退出码。
3. **验收脚本未自验**：`Run-JudgeVerification.ps1` 未被执行过，其自身可能有错。
4. **三种变异未复核**；**生命周期三路径未在 Delphi 下实测**（仅模型）。
5. **全量 DUnitX 未跑**；40 红/flaky 与 300 秒超时未重新签收。
6. 类型化答案、概率分布/校准、真实提供商、产品接入与领域效果均未实现或未验，**不代签整单 CLOSE**。

---

## 11. 交主控

1. 在有编译器的环境执行 `Run-JudgeVerification.ps1`，判定 R9-A 两处修复是否真正消除 UAF 与自等待，并取得两入口的 TOTAL/FAIL 与退出码。
2. 按 §16.4 第 2 项核对 E12 是否确实跨越最终析构、R3E 是否确实跨越 Cancel 回调（回调区间读数，而非阶段前后读数）。
3. 三种完整入口变异逐个复核精确差集。
4. 决定是否授权在代码身份确认后提交（本报告未执行任何提交）。

---

*本报告如实区分「源码存在」「已交付」「已运行通过」三种状态。构建与运行受阻的部分一律标为未验，不以模型或旧产物冒充。*
