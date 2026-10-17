# WO-20261017-HB-乙-DENSITY：密度分档令牌深化（Compact/Cozy 双档）

> 签发：主控 · 2026-10-17 · 承接：乙（唯一开发，串行队列内执行）
> 上游依据：`docs/29.ui.HB视觉基础设施-总设计与原生桌面全景架构书.md` §2/§3；主控裁定「圆角不占布局空间，真正可优化的是密度分配」
>
> **⚠ 订正记录（2026-10-17 主控自纠，签发后当日）**：本单首版前提「THbTokens 无密度维度」**不实**——`THbDensity` 双档管线自旧提交 `f6c61ca` 前即已端到端存在（枚举/JSON 键/SetDensity/运行切换/测试俱全）。首版工作内容会与既有实现冲突重复。本版保留单号与目标意图（密度分配优化），**重写现状锚点与工作内容**：从「新建密度档」改为「在既有管线上深化令牌化」。签发时未核密度锚点即落笔，记一笔。

## 一、目标（订正后）

在既有 `THbDensity` 双档管线上**深化**：把当前「单一 0.85 行高乘数」升级为**分档令牌族**（行高/间距/内边距/控件高度），密度适配与 DPI 适配解耦；JSON 支持按主题声明默认档；控件零硬编码，全部派生自 token。

## 二、现状锚点（改前必读，主控已亲核）

- `Core/DeepBase.HB.Core.pas:31`：`THbDensity = (hdComfortable, hdCompact)`——**既有双档枚举，非新增**
- `Core/DeepBase.HB.Core.pas:220/252/1088`：`FCurrentDensity` / `SetDensity` 声明与实现（含变更广播，:1270）
- `Core/DeepBase.HB.Core.pas:583`：默认档 `hdComfortable`
- `Core/DeepBase.HB.Core.pas:948-953`：JSON `density.rowHeightScale` 装载——**`density` 键已存在**
- `Core/DeepBase.HB.Core.pas:1209-1213`：紧凑档把 `RowHeightScale` **强制 0.85**（覆盖 JSON 值——单点硬编码乘数，令牌化的口子在这）
- `Core/DeepBase.HB.Core.pas:1226-1232`：`GetScaledDIP` 内折 0.85——**密度与 DPI 耦合在同一函数**，本单解耦对象
- 既有测试：`Tests/Test.DeepBase.VCL.HB.Theme.pas:128`（`SetDensity(hdCompact)`）、`Tests/Test.DeepBase.HB.Suite.pas:1277`（同）——**不得破坏，只能扩展**

## 三、工作内容

1. 令牌化：0.85 单乘数扩为分档令牌（至少 `RowHeightScale`/`SpaceScale`/`PadScale`；圆角允许 Compact 档 `RadiusS→0`），Compact 档各档值集中在 token/主题层定义，禁在控件或缩放函数里散落硬编码
2. 解耦：`GetScaledDIP` 只保留 DPI 适配；密度适配独立一步（顺序：**先物理适配后密度适配**，注释写明 why）
3. JSON：`density` 节扩展支持按主题声明**默认档位**（缺省 `hdComfortable`；旧主题文件不开该键时行为与今天逐字节一致）
4. 运行切换：`SetDensity` 已有广播（:1270），本单补已开窗口刷新落地——用既有 `TThread.ForceQueue` 纪律，禁 `Queue`/禁 UI 线程 `Sleep`
5. 测试：在既有两条 SetDensity 用例基础上扩展，覆盖新令牌与解耦后行为（同 DPI 下 Compact 可测量小于 Cozy）

## 四、验收判据（主控亲跑，非采信自报）

1. 单元测试：同 DPI 下 Compact 行高/间距/内边距可测量地小于 Cozy；切档后 `Tokens.*` 派生值正确；旧主题文件（无默认档声明）行为逐字节不变
2. 隔离 `--detach` 工作树 @ 目标 commit：编译门 + 既有 HB 测试全绿（Theme/Suite 两条 SetDensity 老用例不得红）
3. 一个真实界面（建议 NavTree 240px⇄48px 或 VirtualList 万行场景）两档各跑一次，截图/行数对比证明密度差异肉眼可辨

## 五、证据要求

落 `CodeReview/20261017-AUDIT-乙-DENSITY-证据/`：diff、测试运行原始输出、两档对比日志。

## 六、边界

- 禁动：既有默认档语义（旧主题文件不开新键时行为与今天逐字节一致）、既有两条 SetDensity 测试的语义
- 禁硬编码：任何控件内出现字面量间距/圆角即打回
- 铁律：H15 原子提交；零级口径（隔离树 EXIT）；不 push
