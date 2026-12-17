# 契约简报：WO-DA-M0-2（DeepBase 下沉并常驻化 WinRT 离线 OCR 感知模块）

## Gate 0 留痕（新建准入，四行必填）

- 复用检查：现有最近邻是 `AsTold/src/drivers/AsTold.Driver.Ocr.WinRt.pas` 与 `Features/DeepBase.Desktop.Perception.ColorMatch.pas`。
- 不复用理由：`AsTold` 为下游仓不能被 `DeepBase` 反向引用，且其原实现每次识别新建短命 STA 线程并重建 `IOcrEngine`、缺 `TPixelBuffer` 直转、小图放大与中文空格归一化；下沉为 `DeepBase.Desktop.Perception.OcrWinRt.pas` 供 DA / `DeepUiMap` / `AsTold` 共用唯一真相源。
- 落位：`Features/DeepBase.Desktop.Perception.OcrWinRt.pas`、`DeepBasePlatform.dpk`、`Tests/Test.DA.M0OcrWinRt.pas`、`Tests/Test.DA.M0OcrWinRt.dpr`、`docs/specs/da-m0-2/contract-brief.md`、`evidence/da-m0-2/spw-manifest.json`，均属 `DeepBase/AGENTS.md` Layout 白名单。
- 人工确认：新建已获人工确认（老板 2026-12-15 选 A 批准按 DA v2.2 推进 M0-2/M0-3）。

## 1. 目标

在 `DeepBase/Features/` 新增常驻单实例 STA WinRT 离线 OCR 模块 `DeepBase.Desktop.Perception.OcrWinRt.pas` 并收入 `DeepBasePlatform.dpk`，实现：`TPixelBuffer` → top-down `BGRA8` 转换与可选反相、`<24px` 小图 2× 双线性放大、CJK 空格归一化、常驻 STA `IOcrEngine` 复用（无每次建线程/无 `FreeOnTerminate` UAF），并通过无弹窗纯 CLI DUnitX 真机内存图识别测试与反事实测试。

## 2. 非目标

- 不修改 `AsTold` 仓库源码（下游切换引用留待独立工单）。
- 不触碰本仓其他工作线未提交文件。
- 不执行 `git push`。

## 3. 范围

| 文件 | 说明 |
| --- | --- |
| `Features/DeepBase.Desktop.Perception.OcrWinRt.pas` | 新建常驻单实例 STA WinRT 离线 OCR 感知模块（零业务语义，同步登记入 `DeepBasePlatform.dpk`） |
| `Tests/Test.DA.M0OcrWinRt.pas` | 新建无窗 DUnitX 测试（BGRA 转换/反相、2× 放大、CJK 空格归一化、常驻 STA 多轮真机内存图 OCR 与反事实用例） |
| `Tests/Test.DA.M0OcrWinRt.dpr` | 新建纯控制台 DUnitX runner 入口（严禁弹窗/GUI） |

## 4. 验收标准

- [x] H1 编译门禁：`delphi_spw_gate compile` 对 `Tests/Test.DA.M0OcrWinRt.dpr` Win64 编译 0 错误。
- [x] H2 卫生门禁：`delphi_spw_gate hygiene` 检查上述文件 UTF-8 BOM（含中文必带 BOM）、CRLF、行数 <= 3000 全部通过。
- [x] H3 反事实真跑门禁：离屏控制台执行 `Test.DA.M0OcrWinRt.exe` 退出码 0，正例（含连续多轮调用复用常驻 STA 线程 + 内存绘制按钮文本真机识别）与反事实用例（非法尺寸/空缓冲/超限尺寸/未归一化中英混排/缺失 OCR 语言包降级）100% PASS。
- [x] H4 反旁路扫描与复杂度吝啬检查 PASS。

## 5. 风险

- 若运行机器未安装 Windows OCR 语言包，`Outcome` 应优雅降级为 `ocrDependencyUnavailable` 并返回明确 `InstallHint`，不崩溃不挂起；本机 Windows 10/11 已含 OCR 包时真机内存图断言必须通过。

## 6. 回滚

- 单次 `git checkout -- DeepBasePlatform.dpk` 并删除新建的 `OcrWinRt` 与测试文件（或提交后 `git revert`）。

## 7. 人工确认点

- [x] 提交前核验 `git diff --stat` 严格限于 §3 范围表（及 `DeepBasePlatform.dpk` 一行、`docs/specs/da-m0-2/contract-brief.md` 签核），并按需完成人工签核。

- 冻结 Digest：ddcdeb5ff69374f2d527da2adfd2b97e6263eb90f0de0b0f04f2977152e0ff4b
- 最终 Digest（SPW subject sha256）：7924dfcbdf5d737199b0306419079f9b1f560fd2b00a7c2803ee861c44706ab7
