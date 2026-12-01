# WO-20261019-HB-UISHELL-001 · P0 实施契约与复用盘点 · 开发乙请求审核报告

- 工单：`docs/ui/work-orders/WO-20261019-HB-UISHELL-001-界面公共承载底座下放与AXIS消费工单.md` §5 P0
- 依据工单版本：**2026-10-19 10:55 修订版**（SHA-256: `9A1B3AF4E4A751EF48D60F495F461B8820EF44FA477988FCD4E1FE40203BC021`，融合主控 10:44 审核提出的 US-R01～US-R12；修订版发布后截至本 brief 暂无二次复核记录，以此为 brief 契约法源）
- 认领范围：**P0 契约与复用盘点 brief（纯文档交付，不写生产代码）**
- 源码 pin：`81f4a8484ec852aae2951948fa6a2185a0f0bb64` (HEAD)
- 编译器：Delphi 13.1 Florence (37.0) `D:\Program Files (x86)\Embarcadero\Studio\37.0\bin\dcc64.exe`，Win64
- 交付物：[P0-实施契约与复用盘点brief-20261019.md](../docs/ui/work-orders/WO-20261019-HB-UISHELL-001/P0-实施契约与复用盘点brief-20261019.md)
  - 绝对路径：`D:\_Progs\02Business\DeepBase\docs\ui\work-orders\WO-20261019-HB-UISHELL-001\P0-实施契约与复用盘点brief-20261019.md`
  - 大小：28,950 字节
  - SHA-256：`1CF8C58892DF41E68F56B2B909D4DC50CF556E28953107A2EEA4BC84B203919B`
- **状态：P0_AWAIT_REVIEW**（主控复核通过前不是 CLOSE）

---

## 1. 核心交付与核对摘要

1. **12 项 US 现有实现全面盘点**：
   - 逐项明确分类（复用 / 改造 / 新建），并精准定位到现有 Delphi 单元与符号（如 `THbFacetWaterfall.RebuildWaterfall` L1303、`THbPageControl` L41、`THbVirtualList` L40、`THbDataGrid` L66、`THbEmptyState` L173、`IHbSnapshotProvider` L81 等）；
   - 给出拟建/扩展单元规划与架构职责划分，彻底消除平行轮子。
2. **所有权边界交接闭合**：
   - H-01/C-01 内容宿主与 H-05 布局底座唯一归本单 (`WO-20261019-HB-UISHELL-001`) 承担实现、维护与验收；
   - HB-JUDGE WP2 唯一定位为消费方，消费 UISHELL 公开 API 与证据，保留 H-02～H-04 语义绑定与双产品样例责任，彻底废除“在 JUDGE WP2 重复实现公共宿主”的双头架构；
   - AXIS 006 负责产品装配、25 项界面迁移与真实数据核对；AXIS 保持唯一窗体/DPI 写入方。
3. **风险最高项 US-05 冻结**：
   - 深入剖析 `DeepBase.Configuration.pas` 仅为配置源、缺少跨进程事务保证与白名单守卫的架构根因，断定其不能作为合格快照写入器；
   - 冻结三大并发机制：跨进程锁（`LockFileEx` / 命名互斥体）覆盖“重读 → 字段级合并 → `ReplaceFileW` 原子替换”；同键冲突仲裁规则采用字段级 LWW（UTC 时间戳 + Generation）；
   - 建立严格受控展示字段白名单，严禁保存自由搜索词、姓名/手机号、会话凭据与业务正文；异账号/数据源恢复只恢复几何与折叠状态，绝不复活权限、在途执行或旧撤销 Token。
4. **性能测量目标定界与 §6 纪律**：
   - 明确 20k 行持续滚动 p95≤16.7ms、6569 行装载≤300ms、堆增≤2MB、200 键恢复≤50ms、万行表格滚动 p95≤16.7ms 是**全新设定的工程目标，非当前现状**；
   - 固化 §6 纪律：先固化包含会失败断言的测量探针与真实环境再动手优化，严禁测完篡改判据或丢弃失败样本。
5. **外部样本债务与调用点兼容**：
   - AXIS A1/A2 样本缺失仅登记为依赖债务（`DEBT-UISHELL-A1/A2`），不新增“等 AXIS 全部结项”的总前置，P1 独立基础能力先行推进；
   - US-02 旧调用点（AXIS `RadarPanel.pas` L117, L1004-1018 `THbPageControl` alTop/38）保持标签条纯粹职责完全向后兼容，完整页宿主独立提供为 `THbPageViewHost`，跨仓改动归 AXIS，本单只记依赖与向后兼容契约。

---

## 2. 待主控裁定 / 跟踪事项留痕

1. **JUDGE R1 送审状态**：WP0/WP1 R1 送审报告已于 14:47 交付（88 项全绿、变异 7 项预期失败），当前等待主控复核意见（含 `TDbJudgeDomainGate` 是否应移出 Core）；若复核提出修改要求，优先返修 R1。
2. **UISHELL 修订版二次复核**：本 Brief 依据 2026-10-19 10:55 修订版建立；若主控出具二次复核结论，本 Brief 将相应同步订正。
3. **AXIS 真实 Frame/表格样本交付窗口**：待 AXIS X-06 交付真实 Frame 与含表格页签样本后，解锁 US-01/US-02/US-11 的真实组合与语义绑定验收。

---

## 3. 下一步动作

依照老板与主控已定执行队列：
`JUDGE §8（已完成送审） → UISHELL P0 brief（已交付送审） → FEAT01 → UISHELL P1`

在主控复核期间，开发乙将严格遵守连续执行纪律，不停等口头确认，立即进入在途工单 `docs/WO-20261014-甲-FEAT01-Features审计工单.md`，清点 Features 审计缺口清单。
