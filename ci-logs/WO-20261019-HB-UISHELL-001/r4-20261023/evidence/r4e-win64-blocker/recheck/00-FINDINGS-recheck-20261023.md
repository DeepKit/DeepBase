# R4-E Win64 工具链阻塞 — 复验记录（主控，2026-10-23）

- 证据根：`ci-logs/WO-20261019-HB-UISHELL-001/r4-20261023/evidence/r4e-win64-blocker/`
- 依据：`CodeReview/20261023-HB-UISHELL-R4-开发乙-请求审核报告.md` §五、原工单 §17.7
- 复验人：主控（工作区 `D:\_Progs\02Business\DeepBase`，用户 `fuyi-2u\fuyi.it`，完整性 Medium）

## 1. 复验方法与原始输出

逐条重跑 R4-E 的路径/许可/布局事实，直接退出码与原始日志归档于
`ci-logs/WO-20261019-HB-UISHELL-001/r4-20261023/evidence/r4e-win64-blocker/recheck/`。

- `00-recheck-cmd.txt`：本目录原始命令与输出
- `01-recheck-listing.txt`：安装树逐层枚举（`-Force`，含隐藏项）
- 未重跑 `msbuild`/`dcc -B`：首次日志 `msbuild_w64.log`、`license_test.log` 已归档且内容未被推翻，复验只重跑路径与权限事实

## 2. 关键事实复验结果

| 事实 | 报告口径 | 复验结果 |
|---|---|---|
| `bin\dcc64.exe` 是否满足官方门禁 | 不存在 / 布局非标准 | **不存在**。`D:\Program Files (x86)\Embarcadero\Studio\37.0` 现仅含 `bin64`、`CatalogRepository` 两个目录；`Test-Path ...\bin` = False |
| `bin64\dcc64.exe` | 存在（23040 B） | **不存在**。`bin64` 现存 23 项，`dcc*` 计数 0，`bds.exe` 亦不存在 |
| 真实安装 | symlink → `D:\Program Files\Embarcadero\Studio\13.2` | `13.2\bin` 现存 29 项，`dcc*` 计数 0，仅 `.bpl/.map/.bak`/`rsvars.bat`；`13.2\bin64` 现存 23 项，`dcc*` 计数 0 |
| 命令行编译 | 许可拒绝，exit 0 无产物 | 未重跑；`license_test.log` 原文一致（`dcc64/dcc32 -B`、`dcc64 -h` 均回 `This version of the product does not support command line compiling.`，EXIT=0，无 exe） |
| 官方门禁路径 | `bin\dcc64.exe` → MSB6004 | 未重跑；`msbuild_w64.log` 原文一致（`CodeGear.Delphi.Targets(434,5): error MSB6004`，EXIT=1） |
| 写入权限 | `bin\`/`bin64\` 非提权不可写 | 仍成立：`whoami` 无 High-Mandatory-Level，Administrators 组为 deny-only |

## 3. 与首次取证的差异（必须据实修正）

首次取证 `00-FINDINGS-win64-toolchain-blocker.md` 记录「`bin\dcc64.exe` ABSENT、`bin64\dcc64.exe` PRESENT(23040)」。
本次复验**两个路径下的 `dcc*.exe` 均不存在**。差异说明：

- 取证时间 2026-10-22T23:58:22Z；同日 07:11 本地时间 `bds.exe` 被替换为 `bds.exe.bak`（SHA256 已记录）。
- 本次 `bin`/`bin64` 均无 `bds.exe`（仅 `.bak`），且 `13.2\bin` 中出现 `GetItCmd.exe`、`LicenseManager.exe.bak`、`GetIt370.bpl.bak` 等新增残留。
- 推断：取证后安装目录发生过进一步改动（卸载/回滚/清理），编译器可执行文件已不在预期位置。
- **不修改**首次取证文件，保持原始记录；本文件是复验快照，两处并存由本文件说明，不构成第二套信息源。

## 4. 结论

R4-E 阻塞性质**不变且证据更强**：不仅是许可拒绝与布局非标准，本机当前**根本不存在可用的 `dcc64.exe`**。
「复制 `bin64\dcc64.exe` 到 `bin\dcc64.exe`」这一原 B 选项前提**已不成立**（源文件本身缺失），需老板重新裁定：

- **A**：注册正式 D13 许可并**完整修复/重装**安装，使 `bin\dcc64.exe` 存在且可执行 → 官方门禁可跑；
- **B'**：提权后从别处取得 37.0 `bin64\dcc64.exe`（或重装），置于 `bin\dcc64.exe`，再走 IDE 许可路径；
- **C**：指向别处真实正式安装。

在解阻前，`Scripts/build_packages_win64.ps1` 无法运行，Win64 官方包构建与公开包消费验证保持 BLOCKED，R4-E 必需债务未清，本单不 CLOSE。
