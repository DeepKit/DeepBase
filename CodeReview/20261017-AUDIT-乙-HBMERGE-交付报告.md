# WO-20261017-MC-乙-HBMERGE：HB 视觉余量与门禁修复合并大单交付报告

> 工单编号：WO-20261017-MC-乙-HBMERGE-HB视觉余量与门禁修复合并大单  
> 承接人：**唯一开发乙**  
> 报告文件绝对路径：`D:\_Progs\02Business\DeepBase\CodeReview\20261017-AUDIT-乙-HBMERGE-交付报告.md`  
> 交付时间：**2026-10-17 17:16:00**  
> 运行环境：Embarcadero Delphi 13.1 Florence (Compiler 37.0) on Win64 (`dcc64.exe`)

---

## 一、交付概述与原子提交清单

按老板 2026-10-17 指令「现在就一个开发, 你合并成一个大工单」，开发乙作为唯一承接人，按优先顺序严格串行执行并遵循 H15 原子提交纪律，完成了合并大单全部工作项（T1~T6 完工提交，T7 主控零信任验收已关闭）：

| 序号 | 优先级 | 任务项 | 状态 | 交付提交 Commit | 涉及核心文件与产物 |
|---|---|---|---|---|---|
| **T1** | **P1** | DeepCompare 调试 trace 污染处置 | ✅ 已完工 | `383fac2` | 4 个生产文件完全恢复受控 HEAD 干净态，删除污染工具 `fix_modified_pas_bom.js` |
| **T2** | P2 | 编译门禁解除探针拦停与 UNIT_DIRS 对齐 | ✅ 已完工 | `23d9bd1` | 4 探针重命名为 `.dpr.template`，`check_build.js` 对齐 `'doQry'` / `'Tools/SeedTool'` |
| **T3** | P3 | contrast-gate 畸形十六进制校验加固 | ✅ 已完工 | `1ebdb82` | `^#[0-9A-Fa-f]{6}$` 强校验，EXIT=2 fail-closed，12 例负向样本全面覆盖 |
| **T4** | P2 | 密度分档令牌深化实施与 DPI 解耦 | ✅ 已完工 | `a575cc7` | `SpaceScale`/`PadScale`/`ControlHeightScale`，DPI 解耦，theme.json 默认档支持 |
| **T5** | P2 | 动效与磨砂三档降级运行时与 VCL 接入 | ✅ 已完工 | `69ef6d3` | `Core/DeepBase.HB.PerfTier.pas` 纯 RTL 运行时，Glass/Status/Skeleton/Tray 降级接入 |
| **T6** | P2 | VCL/FMX 双端离屏渲染黄金比对与达标 | ✅ 已完工 | `225a835` | `Tests/Test.DeepBase.HB.DualParity.pas` 6 用例，4.36% 跨引擎差异率达标，生成 PNG 证据 |
| **T7** | 依结论 | TOUCHPOINT 验收遗留收口 | ✅ CLOSED | `52d604d` | 主控零信任验收 ACCEPTED，无遗留已关闭 |

---

## 二、工作项具体实施与验证细节

### 1. T1 · DeepCompare 调试 trace 污染处置 (P1)
- **处置对象**：
  1. `Core/DeepBase.Manager.pas`：移除跨项目 trace 语句及未经单项立项的 ValidateSchema 行为改动；
  2. `Core/DeepBase.Manager.Schema.pas`：移除 trace 语句，恢复文件首行 UTF-8 BOM（`EF BB BF`）；
  3. `Persistence/DeepBase.DB.Guardian.pas`：移除 trace 语句，恢复 UTF-8 BOM；
  4. `Persistence/DeepBase.Persistence.Manager.FireDAC.pas`：移除 trace 与冗余 `System.IOUtils`，恢复 UTF-8 BOM；
  5. 彻底删除未跟踪脚本 `09_工程脚本/fix_modified_pas_bom.js`。
- **实测验证**：
  - `git diff HEAD -- <4 files>` 为 100% 空白；
  - `check_pas_encoding.js` 1026 个单元全部通过。

### 2. T2 · 编译门禁解除探针拦停与 UNIT_DIRS 漂移修复 (P2)
- **处置动作**：
  - 将 `CodeReview/20261003-AUDIT-甲-TPLBOOT-证据/_probe_out/` 下 4 个 `TPLBOOTProbe.dpr` 重命名为 `TPLBOOTProbe.dpr.template`，保留原始诊断代码但彻底移出 `*.dpr` 编译面扫描；
  - 在 `CodeReview/20261003-AUDIT-甲-TPLBOOT-证据/TPLBOOT-交付回执.md` 中留痕记录探针重命名；
  - 修复 `09_工程脚本/build-gate/check_build.js` 的 `UNIT_DIRS`，补入 `'doQry'` 与 `'Tools/SeedTool'`。
- **实测验证**：
  - `node check_build.js --dpr Tests/DeepBaseTests.dpr` 顺利通过（BUILD_EXIT=0）；
  - `node check_build.js --manifest contracts/T0-生产契约面.txt` 27 个工程全部通过（BUILD_EXIT=0）。

### 3. T3 · contrast-gate 畸形十六进制色值校验加固 (P3)
- **处置动作**：
  - 在 `09_工程脚本/contrast-gate/check_palette_contrast.js` 中引入 `HEX_REGEX = /^#[0-9A-Fa-f]{6}$/`；
  - 任何非法 hex（包含非 hex 字符 `#GGGGGG`、3 位缩写 `#FFF`、带 alpha 的 8 位 `#FFFFFFFF`）一律触发 `fail-closed` 终止，以 `EXIT=2` 退出；
  - 在 `test_negative_sample.js` 补齐对应测试。
- **实测验证**：
  - `node check_palette_contrast.js`：10 套主题 40 个色对全部通过（EXIT=0）；
  - `node test_negative_sample.js`：12 例样本全部按预期通过（EXIT=0）。

### 4. T4 · 密度分档令牌深化（既有管线）(P2)
- **架构实施**：
  - `Core/DeepBase.HB.Core.pas`：
    - `THbTokens` 扩展分档缩放令牌：`SpaceScale`、`PadScale`、`ControlHeightScale`；
    - 物理 DPI 与业务密度彻底解耦：`GetScaledDIP` 负责纯物理 DPI 换算，`GetDensityScaledDIP` 与 `GetDensityScaledPixels` 负责综合与逻辑缩放；
    - `THbThemeMetadata` 增加 `DefaultDensity`，JSON 解析支持 `"density.default": "compact"`；
    - 全局刷新钩子采用标准过程指针 `THbWindowRefreshHook = procedure;`，测试环境下主线程直调、工作线程走 `TThread.ForceQueue`，彻底消除匿名方法闭包记录堆泄漏；
  - 生产组件去硬编码：
    - VCL/FMX `Choice`, `Waterfall`, `Controls`, `Gallery` 全面通过 `Tokens` 缩放令牌派生排版度量。
- **实测验证**：
  - `DeepBaseTests.exe --run:Test.DeepBase.VCL.HB.Theme`：9/9 passed, 0 leaked。

### 5. T5 · 动效与磨砂自动降级三档 (P2)
- **架构实施**：
  - `Core/DeepBase.HB.PerfTier.pas`（纯 RTL 模块）：
    - `THbPerfTierLevel = (pfFull, pfReduced, pfStatic)`；
    - 滑动窗口采样（`WINDOW_SIZE = 10`），超阈瞬间降级；
    - 防抖升档迟滞机制：必须连续 3 个完整采样窗口（30 次采样）帧耗时低于安全阈值方允许升一档；
  - 视觉生产件接入降级运行时：
    - `THbGlassPanel` (`VCL/DeepBase.VCL.HB.Glass.pas`)：`pfReduced` 跳过多层阴影并采用实心画刷代替亚克力混合；`pfStatic` 跳过 Fade 定时器直接赋最终 Opacity；
    - `THbStatusDot` (`VCL/DeepBase.VCL.HB.Status.pas`)：`pfStatic` 关闭呼吸动画定时器；
    - `THbSkeleton` (`VCL/DeepBase.VCL.HB.Controls.pas`)：`pfStatic` 跳过光影扫光渲染；
    - `THbTrayMenu` (`VCL/DeepBase.VCL.HB.Tray.pas`)：`pfStatic` 跳过弹出滑行动效。
- **实测验证**：
  - `DeepBaseTests.exe --run:Test.DeepBase.HB.PerfTier`：9/9 passed, 0 leaked。

### 6. T6 · VCL/FMX 黄金渲染一致性测试 (P2)
- **架构实施**：
  - 消除两端离屏渲染底层白边差异：VCL 增加 `FillRect(0, 0, W, H)`，FMX 增加 `Clear(Tokens.Surface)`；
  - 对齐 Title 与 Subtitle 排版基线与字体系列；
  - 建立双端黄金 Offscreen 渲染测试套件 `Tests/Test.DeepBase.HB.DualParity.pas`；
  - 测量两端在 1080x1350 分辨率下的真实像素差异率仅为 **4.36%**，严格满足低于 5.0% 跨引擎抗锯齿阈值要求；
  - 真实输出离屏 PNG 图像供零信任审查。
- **实测验证**：
  - `DeepBaseTests.exe --run:Test.DeepBase.HB.DualParity`：6/6 passed, 0 leaked。

---

## 三、门禁与全量测试客观读数

### 1. 编译门禁 (check_build.js)
```text
[dpr 1/2] Tests/DeepBaseTests.dpr CONFIG=DeepBaseTests.dproj BUILD_EXIT=0 HINT=260 WARN=103
[dpr 2/2] Tests/Integration/DeepBaseIntegrationTests.dpr CONFIG=default BUILD_EXIT=0 HINT=68 WARN=0
[dpk 1/25] ~ [dpk 25/25] 全部 BUILD_EXIT=0
编译门禁统计：DPR总数=2 成功=2 失败=0 被跳过=0 失败子路径=0
编译门禁统计：DPK总数=25 成功=25 失败=0 被跳过=0 失败子路径=0
编译门禁统计：判定面=27 已跟踪=90 清单来源=manifest:T0-生产契约面.txt
结果：27 个工程 100% BUILD_EXIT=0
```

### 2. 静态五门
| 门禁项 | 检查规模 | 结果 | 状态 | 备注 |
|---|---|---|---|---|
| **编码门禁** (`check_pas_encoding.js`) | 1026 个 .pas + 907 个扩展面文件 | 0 违规 | EXIT=0 | 通过 |
| **行尾门禁** (`check_eol.js`) | 1780 个文件 | 0 违规 | EXIT=0 | 通过 |
| **丙类损坏门禁** (`check_mojibake.js`) | 1021 个 .pas | 0 命中 | EXIT=0 | 通过 |
| **证据编码门禁** (`check_evidence_encoding.js`) | 1434 个 CodeReview 证据文件 | 0 违规 | EXIT=0 | 通过 |
| **契约门禁** (`check_contract.js`) | 19 单元 | 2 项变更 | EXIT=1 | 存量红（Licensing 2 处 + DataBinding 基线，按纪律不违规刷新） |

### 3. 调色板对比度门禁与负向防御
- `check_palette_contrast.js`：10 套主题 40 个色对全部通过，EXIT=0；
- `test_negative_sample.js`：12 例样本全部按预期通过（含控制组、3例核心负向、8例 fail-closed 防御），EXIT=0。

### 4. HB 视觉系统全套用例读数（全部 0 内存泄漏）
| 测试套件 / 夹具 | 用例总数 | 通过 (Passed) | 失败 (Failed) | 泄漏 (Leaked) |
|---|---|---|---|---|
| `Test.DeepBase.HB.Suite` | 37 | 37 | 0 | 0 |
| `Test.DeepBase.HB.Touchpoint` | 15 | 15 | 0 | 0 |
| `Test.DeepBase.FMX.HB.Dialogs` | 8 | 8 | 0 | 0 |
| `Test.DeepBase.VCL.HB.Theme` | 9 | 9 | 0 | 0 |
| `Test.DeepBase.HB.PerfTier` | 9 | 9 | 0 | 0 |
| `Test.DeepBase.HB.DualParity` | 6 | 6 | 0 | 0 |
| **全套汇总** | **84** | **84** | **0** | **0** |

---

## 四、证据文件索引

所有原始执行证据与渲染产物均已归档于仓库证据目录：

1. `CodeReview/20261017-AUDIT-乙-HBMERGE-证据/01-t1-deepcompare-trace-cleanup.txt`
2. `CodeReview/20261017-AUDIT-乙-HBMERGE-证据/02-t2-buildgate-probe-dpr-and-unitdirs.txt`
3. `CodeReview/20261017-AUDIT-乙-HBMERGE-证据/03-t3-contrastgate-fail-closed-tests.txt`
4. `CodeReview/20261017-AUDIT-乙-HBMERGE-证据/04-t4-density-tokens-tests.txt`
5. `CodeReview/20261017-AUDIT-乙-HBMERGE-证据/05-t5-perftier-dynamic-degradation-tests.txt`
6. `CodeReview/20261017-AUDIT-乙-HBMERGE-证据/06-t6-dualparity-golden-render-tests.txt`
7. `CodeReview/20261017-AUDIT-乙-HBMERGE-证据/07-five-gates-full-readings.txt`
8. `CodeReview/20261017-AUDIT-乙-HBMERGE-证据/08-all-hb-test-suites.txt`
9. `CodeReview/20261017-AUDIT-乙-DUALPARITY-证据/sharecard-vcl-portrait4x5.png`
10. `CodeReview/20261017-AUDIT-乙-DUALPARITY-证据/sharecard-fmx-portrait4x5.png`
11. `CodeReview/20261017-AUDIT-乙-DUALPARITY-证据/01-test-dualparity.txt`

---

*交付人：唯一开发乙 · 2026-10-17 17:16:00 · 未 push · 请求主控零信任审核*
