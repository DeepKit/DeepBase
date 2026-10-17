# WO-20261017-HB-乙-PERFDEGRADE：动效与磨砂自动降级档

> 签发：主控 · 2026-10-17 · 承接：~~甲~~ **乙**（2026-10-17 午后合并订正：老板指令「现在就一个开发」，随合并大单改派唯一开发乙）
> **⚠ 已合并（2026-10-17 主控）**：本单已并入 `WO-20261017-MC-乙-HBMERGE-HB视觉余量与门禁修复合并大单.md`（T5），以合并单为执行正文，本单保留单号追溯。
> 上游依据：`docs/29.ui.HB视觉基础设施-总设计与原生桌面全景架构书.md` §1.1/§1.2（`MotionGoldMaxRatio < 8%`、低配 60fps / 高刷 120fps）

## 一、目标

建立**帧率实测驱动的自动降级档**：检测到掉帧时自动关闭 Acrylic 磨砂、呼吸/扫光动效与多道投影，降级为静态纯色 + 直角；帧率恢复后逐级升回。降级过程对调用方零感知（组件属性不变，仅内部渲染路径切换）。

## 二、现状锚点（改前必读，主控已亲核）

- `VCL/DeepBase.VCL.HB.Glass.pas:41` `THbGlassPanel`：`FAcrylic` 默认 `True`（:43/:69/:90），`FAnimTimer` 30ms 步进（:47/:97-100/:183-197），`Paint` 内 3 道投影循环（:230-247）+ 磨砂填充（:252-265）——**永远全效果渲染，无降级路径**
- `VCL/DeepBase.VCL.HB.Status.pas:54-59` `FPulse`/`FAnimTimer`/`FAnimPhase`；:233-236 呼吸光环（`Sin(FAnimPhase)` 驱动）；:180 定时器启用条件
- `VCL/DeepBase.VCL.HB.Controls.pas:350-368` `THbSkeleton` 扫光动画（`FAnimated` 默认 `True`，:2109）
- `VCL/DeepBase.VCL.HB.Tray.pas:127-147` `BreathingDot` 呼吸点
- 规范位：`docs/29...书.md:44` 全局动效调度器 `THbAnimationTicker`（**规范有、代码无**——主控 grep 全仓仅文档命中，运行时不存在该类）；`:53` 动效克制红线
- **缺口实证**：VCL 目录 grep `Motion|帧率|降级` 零命中——当前无任何帧率检测与降级机制

## 三、工作内容

1. 新增帧率采样器（建议 `Core/DeepBase.HB.PerfTier.pas`，纯 RTL 双端共享）：以既有动效定时器为采样源，滑动窗口统计帧间隔，输出三档 `pfFull` / `pfReduced`（关磨砂与投影，保留淡入淡出）/ `pfStatic`（关全部动效，磨砂改纯色）
2. 降级决策 fail-closed：采样不足（窗口未满）时维持当前档，禁猜测升档；升档需连续 N 个窗口达标（迟滞防抖），降档可即时
3. `THbGlassPanel` 接降级档：`pfReduced` 跳过多道投影循环与磨砂分支直接纯色填充；`pfStatic` 时 `FadeIn/FadeOut` 一步到位（`FOpacity := FTargetOpacity`，不开定时器）
4. `THbStatusDot` 呼吸光环、`THbSkeleton` 扫光、`THbTrayMenu` 呼吸点按同一降级档关闭动效（保留静态视觉）
5. 禁止为兼容保留旧路径开关；降级档状态可查询（`THbPerfTier.Current`），便于测试与遥测

## 四、验收判据（主控亲跑，非采信自报）

1. 单元测试：注入合成帧序列（稳定 120/60/30/15fps 四组）→ 档位切换正确；升档迟滞（单次达标不升）与降档即时各有用例；采样不足时不猜档
2. `pfReduced`/`pfStatic` 下 `THbGlassPanel.Paint` 实测不创建磨砂画笔/不跑投影循环（计数器或探针断言，非目测）
3. 隔离 `--detach` 工作树 @ 目标 commit：编译门 + 既有 HB 测试全绿（Glass/Status/Skeleton 用例不得红）
4. 真机演示：远程桌面或限帧环境下截图对比 Full vs Static 两档，证明降级真实发生

## 五、证据要求

落 `CodeReview/20261017-AUDIT-乙-PERFDEGRADE-证据/`：diff、帧率合成测试原始输出、降级前后 Paint 探针计数、两档对比截图。

## 六、边界

- 禁动：动效定时器既有 `TThread.ForceQueue` 纪律与 UI 线程禁 `Sleep` 铁律（`docs/29...书.md` §1.2-5）
- 禁硬编码阈值散落：帧率阈值/窗口大小/迟滞次数集中定义在 perf 单元，控件只读档
- 铁律：H15 原子提交；零级口径（隔离树 EXIT）；不 push
