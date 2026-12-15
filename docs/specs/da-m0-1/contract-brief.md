# 契约简报：WO-DA-M0-1（DeepBase DA 底座 M0 底层 3 处实 Bug 修复与 CLI 回归门禁）

## Gate 0 留痕（新建准入，四行必填）

- 复用检查：现有最近邻是 `Tests/TestDeepBaseRSA.dpr`、`Tests/Test.DeepBase.Manifest.Verifier.pas`、`Tests/Test.DeepBase.Desktop.Perception.ColorMatch.pas`。
- 不复用理由：`Tests/DeepBaseTests.dpr` 绑定全量 VCL GUI 套件（受 GUI 隔离铁律禁止在宿主机直跑），且缺少 `WindowMonitor` 的无窗 CLI 单元测试；新建纯控制台 `.dpr` 与测试单元供 SPW H1/H3 确定性编译与零弹窗反事实真跑。
- 落位：新路径为 `Tests/Test.DA.M0Preflight.pas`、`Tests/Test.DA.M0Preflight.dpr`、`docs/specs/da-m0-1/contract-brief.md`、`evidence/da-m0-1/spw-manifest.json`，均属 `DeepBase/AGENTS.md` Layout 清单 `Tests` / `docs` / `evidence` 条目。
- 人工确认：新建已获人工确认（老板 2026-12-15 授权按 DA v2.2 方案与睿智工作流推进开发）。

## 1. 目标

修复 `DeepBase.Desktop.Actor`（v2.2 冻结方案）M0 阶段的 3 处底层实测 Bug：① `Core/DeepBase.Manifest.Verifier.pas` 两参重载 UTC 时区误用；② `Features/DeepBase.WindowMonitor.pas` `QueryFullProcessImageNameA` Unicode 乱码截断；③ `Features/DeepBase.Desktop.Perception.ColorMatch.pas` `BitBlt` 缺失 `CAPTUREBLT` 分层遮挡盲区；并落地纯 CLI 无弹窗 DUnitX 正例与反事实回归测试，全量通过 SPW H1–H4 确定性门禁。

## 2. 非目标

- 不触碰本仓库其他工作线未提交文件（`AGENTS.md`、`Core/DeepBase.HB.Dialogs.Types.pas`、`Core/DeepBase.KeyManager.pas`、`Features/DeepBase.HttpServer.pas`、`Scripts/*`、`docs/debt.md` 等）。
- 不在本单中新建 `DeepBaseDesktopActor.dpk`、不下沉 `OcrWinRt`、不创建模拟靶窗 `DeepUiTargetStub.exe`（归属后续 M0-2/M0-3 独立工单）。
- 不执行 `git push` 或远端发布。

## 3. 范围

| 文件 | 说明 |
| --- | --- |
| `Core/DeepBase.Manifest.Verifier.pas` | 修复两参重载 `VerifyManifest` 使用 UTC 时间（新增 `CurrentUtcTime` 类函数供调用与单测） |
| `Features/DeepBase.WindowMonitor.pas` | 修复 `QueryFullProcessImageNameA` 为 `QueryFullProcessImageNameW`；新增 `GetProcessNameByPID` 供无窗单测复用 |
| `Features/DeepBase.Desktop.Perception.ColorMatch.pas` | 新增 `CaptureRegion(ARect, AIncludeLayered)` 与 `ResolveBitBltRop`，补齐 `CAPTUREBLT` 分层抓取 |
| `Tests/Test.DA.M0Preflight.pas` | 新建无窗 DUnitX 正例与反事实测试单元（覆盖上述 3 处修复） |
| `Tests/Test.DA.M0Preflight.dpr` | 新建纯控制台 DUnitX  runner 入口（严禁弹窗/GUI） |

## 4. 验收标准

- [ ] H1 编译门禁：`delphi_spw_gate compile` 对 `Tests/Test.DA.M0Preflight.dpr` Win64 编译 0 错误。
- [ ] H2 卫生门禁：`delphi_spw_gate hygiene` 检查 5 个文件 UTF-8 BOM（含中文必带 BOM）、CRLF、行数 <= 3000 全部通过。
- [ ] H3 反事实真跑门禁：`delphi_spw_gate compile --run-exe` 离屏控制台运行 `Test.DA.M0Preflight.exe` 退出码 0，正例与反事实断言 100% 通过。
- [ ] H4 反旁路扫描与 `spw.py verify` 重哈希验证通过。

## 5. 风险

- `TColorMatcher.CaptureRegion(const ARect: TRect)` 默认改为包含 `CAPTUREBLT` 后，在极老 GDI 场景下对分层窗截图行为从“忽略分层窗”变为“忠实捕获屏幕上可见的分层窗”，符合桌面遮挡检测真实需求；原调用方如需忽略分层窗可显式调用 `CaptureRegion(ARect, False)`。

## 6. 回滚

- 触发条件：H1–H4 任一门禁失败或下游发现 `CAPTUREBLT`/UTC 回归冲突。
- 回滚动作：单次 `git checkout -- Core/DeepBase.Manifest.Verifier.pas Features/DeepBase.WindowMonitor.pas Features/DeepBase.Desktop.Perception.ColorMatch.pas` 并移除新建的 `Tests/Test.DA.M0Preflight.*`（或已提交后单次 `git revert <commit>`）。无不可逆数据迁移。

## 7. 人工确认点

- [ ] 若 H5 异族模型因网关供给波动需走人工签核，须由老板确认后执行 `spw.py attest-human`；本地精确提交前须确认 `git diff --stat` 严格落在 §3 范围表内。

- 冻结 Digest：e6c1a32d4d3f61a5e441e365f187ae7260b6995ba7d8213b73fa7d7b919c60bb
