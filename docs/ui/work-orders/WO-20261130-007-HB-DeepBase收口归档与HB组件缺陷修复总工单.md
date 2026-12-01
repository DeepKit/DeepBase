# WO-20261130-007 · HB · DeepBase 收口归档与 HB 组件缺陷修复总工单

- 派单人：主控AI
- 执行人：HB（DeepBase 工作台）
- 提交与归档责任人：主控AI（老板裁定 2026-11-30：DeepBase 的全部提交与归档由主控负责）
- 下发时间：2026-11-30（2026-12-01 合并重发，取代原 007 单行本）
- 优先级：P0
- 前置依赖：无
- 下游：DeepPulse `WO\WO-20261130-001` 钉住本单 A 部分归档后的 commit；DeepPulse P1–P3 依赖 B 部分
- 依据：`D:\_Progs\02Business\DeepPulse\WO\AUDIT-REVIEW-20261130-HB控制台优化方案.md`

## 一、目标

1. DeepBase 工作树收干净，形成可被下游钉住的 commit。
2. 修掉下游方案依赖的 HB 组件缺陷，文档示例与源码一致。

两部分有先后：**A 部分完成后主控提交归档，B 部分在干净树上开工。**

---

# A 部分 · 工作区收口与归档

## A1. 已核实事实（主控 2026-11-30 实测）

- HEAD `e0b3925b`（2026-11-30 22:16，Dev-B 持续在 master 提交 WO-DC 系列）。
- `git status --porcelain` 共 509 项：
  - 已跟踪修改 17 文件，+604 / −43：`Features\` ×5、`docs\` ×2、`VCL\` ×2（含 `DeepBase.VCL.HB.Terminal.pas`，+139 / −8）、`.dpk/.dproj` ×5、`CodeReview\`、`Tests\`、`ci-logs\`；
  - 未跟踪：`ci-logs\` 404、`CodeReview\` 41、`docs\` 33、`Tests\` 4、`Features\` 2、`scratch\`、`evidence\`、`DeepAxis\`、`.dsh-acl-recovery\`、`.dsh-acl-repair\`、`.workbuddy-ai\`、`capability-probe-20261018.txt`。
- 下游 DeepPulse 以绝对路径直编 DeepBase 源码（`DeepPulse\build.ps1:5`），编译物不对应任何 commit。

## A2. 做

1. 逐项分类全部条目，输出对账清单（条目数必须等于执行时 `git status --porcelain` 的实际数，并注明与 509 的差异来源）：
   - **入库**：源码、测试、文档、工程文件；
   - **不入库**：CI 日志、临时脚本、探针输出、ACL 修复残留、AI 工作目录 → 写入 `.gitignore` 或迁出仓库；
   - 每项标注来源 WO / 作者 / 是否仍在途。
2. 在途改动：属于未关闭 WO 的，须全量构建通过后方可入库；构建不过的单独列出并上报，不得夹带、不得回退他人改动。
3. 提交计划：按 DeepBase 自身 AGENTS.md 的提交粒度分组，给出每组文件清单与动名词 message。
4. 补 `.gitignore` 生成物规则。
5. 交付报告落 `D:\_Progs\02Business\DeepBase\CodeReview\20261201-WO-20261130-007-HB-交付报告.md`。

## A3. 不做

- **不得执行 commit、push、rebase、stash、reset、clean。** 提交与归档由主控执行。
- 不改任何源码逻辑（编译不过的在途改动只上报）。
- 不删除任何文件；该迁出的只迁出到仓库外并写明去向。

## A4. 验收（机器可查）

1. 分类清单条目数与 `git status --porcelain` 实际数一致，入库 + 不入库两类之和相等。
2. 全量构建原始输出：0 Error / 0 Warning / 0 Leaked DCU（按 DeepBase 自身 evidence 约定存档，路径写入报告）。
3. 提交计划覆盖全部「入库」项，无遗漏、无重复。
4. 主控按计划提交后 `git status --porcelain` 为空，由主控复核并把 commit hash 通知 DeepPulse 侧。

---

# B 部分 · HB 组件缺陷修复

行号来自评审席在脏树上的核查，动手前须在干净源码上实读确认；不属实则上报，不改。

## B1. 缺陷清单

| # | 缺陷 | 证据 | 下游需求 |
|---|---|---|---|
| B1 | `THbTrayIcon.BadgeCount` 只更新 Hint，`BreathingDot` 未绘制；另有主屏 PPI 回退逻辑 | `VCL\DeepBase.VCL.HB.Tray.pas:672-682、684-687`；PPI 回退 `:158-165` | 注意力收件箱未读角标 |
| B2 | `THbToastHost` 行为与文档不一致；工作树内有未提交改动 +139 / −8 | `VCL\DeepBase.VCL.HB.Terminal.pas`（HEAD 版约 :135、142、144） | Toast 提醒四态 |
| B3 | `THbCommandRouter` 的 `DisabledReason` 在注册时被清空，查询时不刷新，导致面板长期显示过期的禁用原因 | `Core\DeepBase.HB.Command.Router.pas:309、479` | 命令面板禁用态 |
| B4 | `THbVirtualList.ReplaceItems` 在虚拟回调数据源下直接抛异常，且未在文档中声明该限制 | `VCL\DeepBase.VCL.HB.VirtualList.pas:176、208、960-963` | 收件箱整表刷新 |
| B5 | `TManagedWorker.Destroy` 无超时等待，任务不可取消时销毁方永久阻塞 | `Core\DeepBase.ManagedWorker.pas:79-80` | 把 DB / COM / PG / HTTP 探测移出 UI 线程 |
| B6 | `THbShareCardRenderer.MaskSensitiveText` 只屏蔽连续数字，邮箱、路径、token、中文姓名不处理 | `VCL\DeepBase.VCL.HB.ShareCard.pas:81-99` | 分享卡片脱敏 |
| B7 | 编译 Warning：使用已弃用的 `EStackOverflow` | `Core\DeepBase.AutoFix.ErrorRecorder.pas:521` | 下游 0 Warning 门禁（DeepPulse 001 阶段 1） |
| B8 | 编译 Warning：有符号 / 无符号类型比较 | `VCL\DeepBase.VCL.HB.RenderInfra.pas:234` | 同上 |

B7、B8 来源：下游 2026-11-30 构建日志 `DeepPulse-build-2026-11-30.log`。A 部分归档后的干净树上重新构建，以实际输出为准；修复须消除根因，禁止用编译指令或类型强转压掉。

## B2. 文档与源码不一致

| # | 项 | 证据 |
|---|---|---|
| D1 | 文档示例对 `THbCommandPalette` 写 `AddItem`，源码是 `AddCommand` | `VCL\DeepBase.VCL.HB.CommandPalette.pas:89-90` |
| D2 | 文档示例把 `THbToastHost` 当过程或类方法调用，实为实例组件 + `ShowToast` | `VCL\DeepBase.VCL.HB.Terminal.pas:136、150-152` |
| D3 | 文档未说明 `ReplaceItems` 与 `AddItem` 的适用数据源（见 B4） | `VCL\DeepBase.VCL.HB.VirtualList.pas` |
| D4 | 文档未说明 `THbAnimationScheduler` 所在单元 | `VCL\DeepBase.VCL.HB.RenderInfra.pas:32、50-51` |
| D5 | 文档对 `BadgeCount` 的描述与实际渲染不符（见 B1） | `VCL\DeepBase.VCL.HB.Tray.pas:672-687` |
| D6 | 文档称 `THbGlassPanel` 的 Acrylic 为系统模糊，实为 Alpha 模拟，非 DWM 模糊 | `VCL\DeepBase.VCL.HB.Glass.pas:330-344` |
| D7 | `AutoFix.Install` 时机两处文档说法不一：一处要求在 `Application.Initialize` 之前，另一处顺序相反 | `docs\00.quickstart.AI集成总览-ai-one-file.md:70` 对 `docs\86.ops…:183-186` |
| D8 | 文档称「`DeepBase.AutoFix` 排 uses 首位」即覆盖启动期异常，实际钩子由显式 `AutoFix.Install` 安装，CrashDumper 的 initialization 为空 | `Core\DeepBase.AutoFix.pas:75-76`；`DeepBase.AutoFix.CrashDumper.pas:1149` |

## B3. 做

1. **B1–B8 逐项 TDD**：先写失败用例再修；每项一个独立可回滚的变更集，附根因说明，禁止兜底式修补。B2 先把工作树里的在途改动收编进 A 部分，再评估是否仍有缺陷。
2. **B4** 二选一：让 `ReplaceItems` 支持虚拟回调数据源，或在签名层与文档层明确拒绝。选后者须说明理由。
3. **D1–D8** 文档对齐源码。文档只写索引与唯一信息，不复述实现。
4. 交付报告列出每项的：根因、变更文件、测试输出路径、未解决问题。

## B4. 需先出方案、停等主控确认后再实现

- **G1 高风险命令的确认与审计能力**。现状：`THbCommandRouter` 在调用线程同步执行（`Router.pas:631`），没有权限、确认、审计概念（`CommandPalette.Types:23-33`），冲突检测只限同 scope + priority（`:232-236`）。下游方案要求「单一权限与确认规则」。请出设计：能力放 Router 还是独立单元、执行如何回到主线程、审计事件形状。**未获主控确认不得动手。**
- **G2 `THbToastHost` 的四态（`tkDanger` 等）与下游通知二态的映射**，若 B2 修复涉及公开签名变更，先出方案。

## B5. 不做

- 不新增下游没有真实使用方的 API。
- 不改与 B1–B8、D1–D8 无关的代码与文档；范围外问题写入交付报告「债务登记」节。
- **B 部分同样不得执行 commit**，由主控逐变更集复核后提交。

## B6. 验收（机器可查）

1. B1–B8 每项有修复前失败、修复后通过的测试输出；UI 类项至少有可重复的自动化断言（如渲染后的位图像素计数、Hint 文本、异常类型），不以截图自述代替。
2. 全量构建：0 Error / 0 Warning / 0 Leaked DCU，原始输出存档。
3. D1–D8：在 `docs\` 检索各错误示例（如 `AddItem` 用于 `THbCommandPalette`）命中为 0。
4. 变更集粒度符合 DeepBase AGENTS.md，每个可独立编译运行。

---

# 通用门禁与停等

- 非睿智轻量门禁 G1–G5：开工先落 `D:\_Progs\02Business\DeepBase\CodeReview\20261201-WO-20261130-007-HB-BRIEF.md`；build / test 原始输出存档，禁止仅自报 PASS；主控独立复核；未清债务禁止 CLOSE。
- 停等仅限：已跟踪修改被他人正在编辑或归属无法判定；B1–B8 任一项实读后不属实；G1 / G2 方案待确认；阻断性 blocker。
- 涉及凭据、PII 的改动（B6 脱敏规则）须在交付报告单列风险。
