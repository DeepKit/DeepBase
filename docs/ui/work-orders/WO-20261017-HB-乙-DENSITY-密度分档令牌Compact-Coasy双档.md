# WO-20261017-HB-乙-DENSITY：密度分档令牌（Compact/Cozy 双档）

> 签发：主控 · 2026-10-17 · 承接：乙（唯一开发，串行队列内执行）
> 上游依据：`docs/29.ui.HB视觉基础设施-总设计与原生桌面全景架构书.md` §2/§3；主控裁定「圆角不占布局空间，真正可优化的是密度分配」

## 一、目标

`THbTokens` 增加 **DensityProfile** 维度（`Compact` / `Cozy` 两档），整机密度一个开关切换；控件零硬编码，全部派生自 token。

## 二、现状锚点（改前必读）

- `Core/DeepBase.HB.Core.pas:103-105`：`RadiusS/M/L` 字段
- `Core/DeepBase.HB.Core.pas:394-396`：默认值 `6.0 / 12.0 / 20.0`
- `Core/DeepBase.HB.Core.pas:487-489`：`DpiScale` 缩放（密度档必须在 DPI 缩放**之后**叠加，顺序不可反）
- `Core/DeepBase.HB.Core.pas:850`：JSON 装载键（`radiusS` 等）——新档位键按同模式扩展
- 既有 DPI 测试：`Tests/Test.DeepBase.VCL.HB.Theme.pas`（Pass）

## 三、工作内容

1. `THbTokens` 增加 `Density: TDensityProfile`（`dpCompact`/`dpCozy`）+ 每个受密度影响的 token 给出两档值（间距、控件内边距、列表行高；圆角允许 Compact 档 `RadiusS→0`）
2. 缩放管线：`ScaleForDpi` 之后追加 `ApplyDensity` 一步；二者顺序在注释里写明 why（先物理适配后密度适配）
3. JSON 主题 schema 增加 `density` 键，缺省 `Cozy` 兼容旧主题文件
4. 应用侧切换入口：`THbTheme` 暴露运行时切档（切换后已开窗口需刷新——用既有 `TThread.ForceQueue` 纪律，禁 `Queue`/禁 UI 线程 `Sleep`）

## 四、验收判据（主控亲跑，非采信自报）

1. 单元测试：同 DPI 下 Compact 的行高/间距可测量地小于 Coasy；切档后 `Tokens.*` 派生值正确
2. 隔离 `--detach` 工作树 @ 目标 commit：编译门 + 既有 HB 测试全绿
3. 一个真实界面（建议 NavTree 240px⇄48px 或 VirtualList 万行场景）两档各跑一次，截图/行数对比证明密度差异肉眼可辨

## 五、证据要求

落 `CodeReview/20261017-AUDIT-乙-DENSITY-证据/`：diff、测试运行原始输出、两档对比日志。

## 六、边界

- 禁动：既有 token 默认值语义（旧主题文件不开 `density` 键时行为与今天逐字节一致）
- 禁硬编码：任何控件内出现字面量间距/圆角即打回
- 铁律：H15 原子提交；零级口径（隔离树 EXIT）；不 push
