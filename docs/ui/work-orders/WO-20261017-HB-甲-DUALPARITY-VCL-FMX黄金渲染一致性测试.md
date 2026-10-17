# WO-20261017-HB-乙-DUALPARITY：VCL/FMX 黄金渲染一致性测试

> 签发：主控 · 2026-10-17 · 承接：~~甲~~ **乙**（2026-10-17 午后合并订正：老板指令「现在就一个开发」，随合并大单改派唯一开发乙；FMX 侧生产件若需改动由乙在本单内一并做）
> **⚠ 已合并（2026-10-17 主控）**：本单已并入 `WO-20261017-MC-乙-HBMERGE-HB视觉余量与门禁修复合并大单.md`（T6），以合并单为执行正文，本单保留单号追溯。
> 上游依据：`docs/29.ui.HB视觉基础设施-总设计与原生桌面全景架构书.md` §2 成熟度矩阵（VCL/FMX 双端同源为 HB 基本纪律）；`Core/DeepBase.HB.ShareCard.Types.pas` 框架无关契约

## 一、目标

对 ShareCard 离屏渲染建立 **VCL/FMX 双端黄金哈希比对测试**：同一 `THbShareCardData` 输入，两端渲染出的位图逐像素一致（哈希相同）；防双端渲染路径漂移。这是 HB「一套视觉双端落地」从口号变机械判据的第一块砖。

## 二、现状锚点（改前必读，主控已亲核）

- 框架无关契约：`Core/DeepBase.HB.ShareCard.Types.pas`（51 行，`THbShareCardFormat` 三档 + `THbShareCardData` 14 字段，含 `WatermarkLocked`/`EnableAutoMasking`）
- 双端实现：`VCL/DeepBase.VCL.HB.ShareCard.pas` 与 `FMX/DeepBase.FMX.HB.ShareCard.pas`（`THbShareCardRenderer` 各一份，平行实现）
- **既有测试仅覆盖 VCL 单端**：`Tests/Test.DeepBase.HB.DeepRW.pas:66/72/199-229`（尺寸/脱敏/水印锁/PNG 导出）、`Tests/Test.DeepBase.HB.Font.pas:70/201`（PNG 导出）——grep 全 Tests 目录 ShareCard 仅此两个单元命中，**FMX 渲染器零测试**
- 缺口实证：无任何跨端哈希比对机制；FMX 端改了圆角/描边/字号，VCL 测试全绿也发现不了

## 三、工作内容

1. 固定黄金输入：在测试单元定义 2~3 组标准 `THbShareCardData`（覆盖亮/暗主题、三档格式各一），输入值写死禁随机
2. VCL 端黄金哈希：离屏渲染 → 取位图字节 → SHA-256，与登记在金块常量/金块文件中的期望哈希比对
3. FMX 端同输入同法渲染 → 哈希与 VCL 端金块比对（若双端 GDI 光栅化器输出存在**已知且可解释**的逐位差异，如抗锯齿边缘，须先量化差异率并报主控裁定阈值；禁默默放行）
4. 金块更新纪律：渲染输出变化必须走显式「金块重登记」动作并留痕（哪个 commit、为什么变、前后哈希），禁悄悄改期望值让测试变绿
5. 测试注册进 `Tests/DeepBaseTests.dpr`（既有 HB 测试工程），命名遵循既有 `Test_` 前缀惯例

## 四、验收判据（主控亲跑，非采信自报）

1. 主控亲手注入一次**已知渲染变更**（如临时改一端圆角常量）→ 哈希比对测试必须红（证明判据有效，非摆设）；复原后回绿
2. 隔离 `--detach` 工作树 @ 目标 commit：编译门 + HB 测试全绿；FMX 测试真跑（非跳过）
3. 双端各导出一张真实 PNG 落证据目录，主控肉眼复核一致性
4. 金块重登记机制本身有用例证明（改输入→按流程重登记→留痕可查）

## 五、证据要求

落 `CodeReview/20261017-AUDIT-乙-DUALPARITY-证据/`：diff、测试原始输出（含 FMX 端运行日志）、双端 PNG、金块哈希登记表、负向验证（注入变更变红）记录。

## 六、边界

- 禁随机输入、禁时间戳进黄金数据（`TimestampStr` 用固定字符串）
- 禁「已知差异」暗放行：任何放行必须量化 + 报主控裁定 + 写进工单结论
- 铁律：H15 原子提交；零级口径（隔离树 EXIT）；不 push
