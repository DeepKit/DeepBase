# WO-20261017-MC-乙-CONTRASTHEX：contrast-gate 畸形十六进制色值校验加固（P3）

> 签发：主控 · 2026-10-17 · 承接：乙 · 来源：A11YGATE 验收中发现（主控亲测），不阻塞 A11YGATE 验收结论
> **⚠ 已合并（2026-10-17 主控）**：本单已并入 `WO-20261017-MC-乙-HBMERGE-HB视觉余量与门禁修复合并大单.md`（T3），以合并单为执行正文，本单保留单号追溯。
> 上游依据：`WO-20261017-HB-乙-A11YGATE-调色板对比度机械门禁.md`

## 一、目标（一句话）

`check_palette_contrast.js` 现只校验「字段存在」，不校验「色值合法」——畸形十六进制（如 `#GGGGGG`）会 parseInt 出 NaN，`NaN < 阈值` 为假 ⇒ **静默放行 EXIT=0**。本单补上色值格式校验，畸形即 fail-closed。

## 二、现状锚点（主控已亲测）

- 实测证据：`#GGGGGG` 作 inkMuted → 门禁输出「检查了 1 套主题共 4 个色对，0 项违规」EXIT=0（NaN 链：`srgbLuminance` → NaN → `contrastRatio` → NaN → 比较为假）
- 改动文件：`09_工程脚本/contrast-gate/check_palette_contrast.js`
  - `:38-47` `srgbLuminance`（NaN 源头：`parseInt` 不校验）
  - `:93-96` 字段存在性校验处（hex 校验按同模式加在这里，报错信息同风格）
- 判定档位先例：缺字段/坏 JSON/0 套主题 = `EXIT=2`（结构非法档）——畸形色值属同类，**一并归 EXIT=2**

## 三、工作内容

1. 四个色值字段（`surface`/`surfaceAlt`/`ink`/`inkMuted`）逐一校验格式 `^#[0-9A-Fa-f]{6}$`；畸形即打印「主题名 + 字段名 + 实际值」并 `EXIT=2`
2. 负向样本 `test_negative_sample.js` 补 2 例：畸形 `ink`、畸形 `inkMuted`，均期望 `EXIT=2`
3. 顺带核验：3 位缩写色（`#FFF`）/8 位带 alpha（`#FFFFFFFF`）按「不支持即拒绝」处理（与现取 `slice(0,6)` 的隐容错划清界限，禁静默截断）

## 四、验收判据（主控亲跑）

1. 隔离 `--detach` 工作树 @ 目标 commit：`check_palette_contrast.js` EXIT=0（10 套主题 40 色对不退步）
2. 负向样本 11 例全过（原 9 例 + 新 2 例畸形色值，全部按期望 EXIT）
3. 主控自建探针复跑：`#GGGGGG`/`#FFF`/`#FFFFFFFF` 三个畸形值逐一实测 EXIT=2

## 五、边界

- 禁改：WCAG 公式、四色对判据（≥9:1/≥4.5:1）、既有 fail-closed 码语义
- 铁律：H15 原子提交；零级口径（隔离树 EXIT）；不 push
