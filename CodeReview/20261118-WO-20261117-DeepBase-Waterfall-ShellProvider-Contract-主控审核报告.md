# 20261118 ｜ WO-20261117 DeepBase Waterfall / Shell Provider 主控审核报告

- 审核时间：2026-11-18
- 审核人：主控 AI
- 被审报告：[20261117 请求审核报告](D:/_Progs/02Business/DeepBase/CodeReview/20261117-WO-20261117-DeepBase-Waterfall-ShellProvider-Contract-请求审核报告.md)
- 判定：**`ACCEPTED_WITH_OPEN / OPEN / NOT_PRODUCTION_SEALED`**

## 1. 独立复核通过

1. 报告列出的两份 VCL 实现、三份测试、测试 EXE 与 XML SHA256 已复算一致。
2. 审核人独立运行交付 EXE：12/12 passed、0 failed、0 errored、0 leaked，exit 0。审核 stdout SHA256 `3D2D5DCD57577D6CF44E22E9EEE685331B416E78CC9AA3D457369F304E60869C`；审核 XML SHA256 `D6455F26060B3FFC7A6E87897650CCD0AD6B87C183EDEC4A7F32D18A3B3A976C`。
3. Waterfall 测试覆盖 `ReplaceCards` 稳定 Id 交互保持、空 Id/重复 Id/孤儿/环拒绝、`SetCardState` 视觉与选中正交、96/144 徽标不截断、四类 `THbDataState`、Snapshot Restore、200 卡批量；Provider 测试覆盖注销后不再派发、重复实例拒绝、同名不同实例保留、只关闭目标 Provider 当前视图、只释放一次、空 Provider 可诊断。
4. 实现核对：`ReplaceCards` 先校验空 Id、重复 Id、孤儿、环和未解析深度，全部拒绝时保留旧集合；稳定 Id 保留折叠/展开；缺失选区清除。`SetCardState` 按 Id 精确更新并诊断 miss。`DataState` 写入前校验，`HasData(0)` 拒绝。Shell `UnregisterMainViewProvider` 按接口实例删除并只清除对应当前视图；重复注册拒绝；同名不同实例保留。
5. `Core/DeepBase.PluginManager.pas` 与 `Core/DeepBase.Plugins.*` 不在变更清单；旧 BPL 轨道未解冻。

## 2. 基线与入库边界（必须保持 OPEN）

1. **O1 未签收实现基线**：两份 VCL 实现是开工前未提交工作树差异，本轮交付实际是“已有差异 + 新增契约测试”。工单 §6.3 要求开工前主控确认基线；该确认未见记录。报告如实披露，但仅测试通过不能把实现差异升格为已签收基线。入库前必须由主控另出差异审阅与基线裁定。
2. **O2 守卫脚本缺失**：工单点名的 `scripts/check_pas_bom.py` 与 `scripts/check_exe_i18n.py` 不存在。执行人用首三字节和 EXE 字符串扫描替代，披露属实，但正式验收门禁未闭合。
3. **O3 未入库**：代码、测试、工单、报告和证据均在工作树，未提交。合入/提交决策不在本单执行范围内。
4. **O4 性能与规模**：200 卡用例 27.729 秒通过，当前只判功能正确，不作为生产性能基线。真实规模性能须另测。
5. **O5 局部能力**：仅 MainView Provider 具备注销；Structure / Inspector / Settings 未处理。`AddCard` 单卡重建按工单保留，未删除。

## 3. NOT_VERIFIED

1. 正式 BOM/乱码门禁原始输出。
2. 干净或已签收 DeepBase 基线上的复跑。
3. 真实桌面点击。
4. 生产级批量规模与性能。
5. 主控对两份 VCL 未提交差异的逐段实现审阅。

## 4. 处置

1. 工单状态由 `PROPOSED / 待主控派工` 更新为 `ACCEPTED_WITH_OPEN / OPEN`，承接人仍保留为待补。
2. 新增测试与现有契约实现可继续被下游离屏使用；不得据此宣称 DeepBase 生产基线已封版或允许 AXIS 生产替换。
3. 入库/合入前先闭合 O1、O2；O3 属入库操作，须主控授权。
4. 性能与 Structure/Inspector/Settings 扩展另单。