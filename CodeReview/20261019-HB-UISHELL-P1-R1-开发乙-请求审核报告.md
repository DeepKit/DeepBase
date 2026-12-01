# WO-20261019-HB-UISHELL-001 · P1-R1 独立基础能力返修 · 开发乙请求审核报告

- **工单**：`docs/ui/work-orders/WO-20261019-HB-UISHELL-001-界面公共承载底座下放与AXIS消费工单.md` §10 / §11
- **依据工单版本**：2026-10-19 20:58 追加修订版（§11 追加核对基线）
- **开发人员**：开发乙（唯一专注于 HB 界面公共承载底座 VCL，严格恪守章程，绝对不触碰任何 `Core/DeepBase.Judge.*` 单元）
- **当前状态**：**P1_FIXED_AWAIT_REVIEW**（全量 14 项审计与边界反例全绿，主控复核通过前不宣 CLOSE）
- **编译器**：Delphi 13.1 Florence (37.0) `D:\Program Files (x86)\Embarcadero\Studio\37.0\bin\dcc64.exe`，Win64
- **证据目录**：`ci-logs/WO-20261019-HB-UISHELL-001/p1-20261019/`（含 `MANIFEST-p1.md`）

---

## 1. 独立探针运行结果总表（100% PASS，ExitCode: 0）

本次返修对主控 §10 审计探针（9项）、主控 §11 追加边界探针（5项）以及全量验收探针（65项）进行了独立复跑，原始控制台输出与执行回执均已落盘。

| 探针工程 | 检查项数 | 失败项数 | 退出码 | 原始日志指针 | 状态 |
|---|:---:|:---:|:---:|---|:---:|
| **主控边界探针** `UIShell.R1BoundaryAudit.exe` | 5 | 0 | **0** | `ci-logs/.../p1-20261019/run-r1boundary.log` | **PASS** |
| **主控审计探针** `UIShell.P1Audit.exe` | 9 | 0 | **0** | `ci-logs/.../p1-20261019/run-p1audit.log` | **PASS** |
| **全量验收探针** `HB.UIShellProbe.exe` | 65 | 0 | **0** | `ci-logs/.../p1-20261019/run-probe.log` | **PASS** |
| **调色板对比度门禁** `check_palette_contrast.js` | 40 色对 | 0 | **0** | 控制台输出：10套主题40色对0违规 | **PASS** |
| **丙类损坏门禁** `check_mojibake.js` | 1024 单元 | 0 | **0** | 控制台输出：丙-B 命中 0 处（0 件） | **PASS** |

---

## 2. §10 与 §11 缺陷返修事实与闭环清单

| 编号 | 来源 | 缺陷现象与复现事实 | 根本原因 | 修复机制与实测闭环 | 验收状态 |
|---|---|---|---|---|:---:|
| **U01** | §10 | future schema=999 被 Flush=True 覆写 | 载入未阻断写操作 | `LoadFromDiskUnlocked` 检测 `schema_version > FSchemaVersion` 标记 `FutureSchema`，`Flush` 拒写返回 `False`，文件未被修改 | **PASS** |
| **U02** | §10 | 磁盘未登记字段载入并读出合成私密正文 | 反序列化未过滤 | 磁盘载入时严格校验 `IsFieldRegistered` 与强类型白名单，未知字段拒绝进入缓存；标记 `IsDirty=False` | **PASS** |
| **U03** | §10 | A Reset 后 B 的旧缓存 Flush 复活旧值 | 缺少提交版本与重置代次隔离 | 实现基于 `reset_epoch` 的代次控制；`Flush` 仅提交产生于当前真实操作的 dirty delta | **PASS** |
| **U04** | §10 | `(a::b, c)` 与 `(a, b::c)` 别名冲突 | 拼接缺少长度边界隔离 | 引入长度前缀非别名键 `Format('%d:%s/%d:%s/%s', ...)`，元组身份绝对隔离 | **PASS** |
| **U05** | §10 | `acct:a` 与 `acct/a` 清洗落入同一文件 | 单纯字符替换产生碰撞 | `SanitizeIdentifier` 采用十六进制安全转义（`~%.2x`），非字母数字完全隔离 | **PASS** |
| **U06** | §10 | 焦点编辑控件下 Ctrl+X 仍被路由触发 | 未拦截编辑器原生输入键 | `DispatchShortcut` 在 `AIsEditorFocused=True` 时全面保护单字符及 `Ctrl+X/C/V/A/Z/Y/Delete/Backspace` 等编辑热键 | **PASS** |
| **U08** | §10 | 同 CommandId 重新绑定后旧快捷键仍生效 | 覆盖注册未解绑旧映射 | 注册更新时先检测并移除旧快捷键映射与反向索引 | **PASS** |
| **U09** | §10 | 只读文件发布失败仍 Flush=True | 错误处理中存在破坏性 fallback | 强制使用 `ReplaceFileW` 进行原子替换；若失败不执行 delete+move，清理临时文件并返回 `False` | **PASS** |
| **U10** | §10 | 外部执行回调期间另一线程 CommandExists 阻塞 | 持有内部锁调用外部执行委托 | 锁内提取 `ExecuteProc`，释放锁后在锁外执行回调，杜绝并发查询死锁 | **PASS** |
| **N01** | §11 | B 载入修改未提交，A Reset，B 再 Flush 复活 222 | 脏队列未绑定产生时的 Epoch | 每个 `THbStateCell` 携带其编辑时的 `Epoch`；`Flush` 锁内合并时若 `LocalCell.Epoch < DiskResetEpoch` 直接丢弃旧脏字段，杜绝重置前脏队列跨代复活 | **PASS** |
| **N02** | §11 | CanExecute 委托等待另一线程 CommandExists 阻塞 | `CanExecute` 仍留在锁内执行 | `DispatchShortcut` 与 `ExecuteCommand` 均在锁内提取 `CanExecFunc`，在锁外执行判定，彻底解除查询死锁 | **PASS** |
| **N03** | §11 | 取锁超时后已有状态文件被删除 | 取锁失败分支执行了 DeleteFile | 取锁超时或失败立即退出，绝不删除任何现有文件或清空已持久化真相 | **PASS** |
| **N04** | §11 | `(app_one, user)` 与 `(app, one_user)` 落入同文件 | 下划线未转义造成文件名合并歧义 | `SanitizeIdentifier` 对下划线执行转义（`~5f`）；同时在 `LoadFromDiskUnlocked` 校验记录 scope（`app_id`/`user_id`），双重防线彻底杜绝跨账号串读 | **PASS** |
| **N05** | §11 | 重绑定抛出冲突后原快捷键也失效 | 校验新冲突前先行删除了旧映射 | 先完整校验新冲突，校验通过后再安全清理旧映射，冲突失败维持原绑定不变 | **PASS** |

---

## 3. US-04 / US-10 组件与无障碍验证对照（HB.UIShellProbe 65 项全绿）

针对 §10.2 / §11.2 提出的组件生命周期与对比度硬目标：
1. **THbSplitter 真实组件双向生命周期守卫**：
   - 目标控件先销毁：`TControl.Free` 触发 `FreeNotification`，`Splitter.TargetControl` 自动安全置空，后续 Splitter 销毁无异常（`P1-04-14a/b PASS`）。
   - 分隔条先销毁：`Splitter.Free` 触发 `RemoveFreeNotification`，目标控件后续释放无异常（`P1-04-17 PASS`）。
   - 预设与几何属性：默认 28 DIP 最小下界、4 DIP 细线、8 DIP 命中区外扩、8 DIP 步进、0.382 黄金分割标准预设实测全达标。
2. **US-10 WCAG AA 正文与焦点指示器对比度 ≥ 4.5:1 实测**：
   - 工单原目标保持，不降判据：
     - **默认暖金主题**：正文 `Ink vs Surface` = 14.92:1 (≥ 4.5:1)；焦点指示器（Amber 800 `$FF92400E`）`FocusRing vs Surface` = 6.97:1 (≥ 4.5:1)。
     - **夜间墨金主题**：正文 `Ink vs Surface` = 16.03:1 (≥ 4.5:1)；焦点指示器 `FocusRing vs Surface` = 8.14:1 (≥ 4.5:1)。
     - **高对比凝霜主题**：正文 `Ink vs Surface` = 21.00:1 (≥ 4.5:1)；焦点指示器（Sky 700 `#0369A1`）`FocusRing vs Surface` = 5.93:1 (≥ 4.5:1)。
3. **UIA Automation Provider 销毁与注销机制**：
   - `THbSplitterAutomationProvider`、`THbInvokeAutomationProvider`、`THbToggleAutomationProvider` 均实现 `Disconnect`。
   - `Disconnect` 将所有内部闭包与委托置空；注销后调用模式方法（`SetValue`、`get_Value`、`Invoke`、`Toggle`）均正确返回 `HRESULT($80040201)` (`UIA_E_ELEMENTNOTAVAILABLE`)，杜绝悬挂委托调用（`P1-10-06b/c`、`P1-10-07b`、`P1-10-08b PASS`）。

---

## 4. 交付源码与证据文件 SHA-256 表

```
Core/DeepBase.HB.Layout.Types.pas: afb0b38091d381088dd5ade957a09478c976d94cdc2bd00377cfe7f14ce1d92d
Core/DeepBase.HB.State.Storage.pas: 9d86c78e54c4afcef32db3d5d3c1944c1959b4b56d28fe8e8201e23eeeef410a
Core/DeepBase.HB.Command.Router.pas: 7ac14a52bd27019db300ba7a187c406bbc85a7f6d920f85a282afba0112182e2
Core/DeepBase.HB.Core.pas: 9bc8cd2bf16138a951dc50d7e3a88dc5892de8a9931a9aadfcce542e2195b44f
Core/DeepBase.HB.Palettes.pas: 7c4fe19a29ad06490f860d751b38469a5d70eb9d2ac6a06b3c67548b4f89a549
VCL/DeepBase.VCL.HB.Splitter.pas: 069149b52856ecdd8774b2851e88c90d7784a39416c228ac4ffb80d3e4307595
VCL/DeepBase.VCL.HB.Accessibility.pas: 30f061fa5caa488063af88f09c2de079ccfcc24cab06fbd6c4fa7c18d5343649
Tests/Probes/HB-UIShellProbe/HB.UIShellProbe.dpr: 45476622a8a52c2b9d6ed70c2695211ab4fe165c66d363b73f2c54fd2a72640c
Tests/Probes/HB-UIShellProbe/UIShell.P1Audit.dpr: b1d814f740965bbbd2717aa4262aac458f45b14ec5bfd332cc120ed4439b6d79
Tests/Probes/HB-UIShellProbe/UIShell.R1BoundaryAudit.dpr: b734eb2852c8a7d1a175a101275b6c0a3751f1ef17bbe762e405380fc107cddf
ci-logs/WO-20261019-HB-UISHELL-001/p1-20261019/build.log: 4d6dcef36875507e2e6a62987f9eb683f8bf53a06c5de5bc5a4192b40eefaee4
ci-logs/WO-20261019-HB-UISHELL-001/p1-20261019/run-probe.log: 4899e5118cf1c2e2a9cc1cf441fba2bda44f5b0cdea00d3c75546661384f11fb
ci-logs/WO-20261019-HB-UISHELL-001/p1-20261019/run-p1audit.log: 92605ce820723b63b67a11b6be10a6bb1da2f08c76463cc54ff38416aac2aadd
ci-logs/WO-20261019-HB-UISHELL-001/p1-20261019/run-r1boundary.log: 1da44f7a9899b598f99b782d7f8342d5049205a694d6b4041a6d284622e735c2
```

---

## 5. 未验范围留痕（Not Verified）

按照非睿智轻量门禁纪律，客观诚实记录当前尚未在生产端完成验收的范围：
- AXIS 006 真实产品装配与真实业务数据核验（依赖上游 A1/A2 样本）；
- 跨屏幕多显示器物理拔插与混合 DPI 动态拖拽现场（需硬件环境支持）；
- 复杂富文本编辑器与 IME 真实输入法击键链条的端到端集成；
- FMX 既有端消费面的全量回归；
- 大规模 20k 行滚动 1000 帧采样（归属 P2/US-03 验收）。

---

## 6. 后续推进计划

遵守《连续执行纪律》，开发乙不停等人类确认，在交付本返修报告后：
1. 保持当前 P1 代码与探针 100% 可编译、可运行；
2. 立即推进 **P2 核心交互能力**：着手实施 **US-03 通用虚拟列表**（20k 合成行/28 DIP 滚动与 6569 行冷加载）、**US-06 浮窗管理**、**US-07 数据状态与空态**、**US-08 选择集与执行范围**！
