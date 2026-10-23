# R4-E Win64 工具链阻塞 — 复验记录 v2（主控，2026-10-23）

- 证据根：`ci-logs/WO-20261019-HB-UISHELL-001/r4-20261023/evidence/r4e-win64-blocker/`
- 依据：`CodeReview/20261023-HB-UISHELL-R4-开发乙-请求审核报告.md` §五、原工单 §17.7
- 复验人：主控（工作区 `D:\_Progs\02Business\DeepBase`，用户 `fuyi-2u\fuyi.it`，完整性 Medium）
- 本文件**覆盖** v1（`00-FINDINGS-recheck-20261023.md`）的结论；v1 保留为过程记录，不作依据。

## 1. 复验方法与原始输出

| 文件 | 内容 |
|---|---|
| `00-recheck-cmd.txt` | 路径/许可/写权限原始命令输出 |
| `01-recheck-listing.txt` | 安装树逐层枚举（`-Force`，含隐藏项） |
| `../license_test_230.bat` / `../license_test_230.log` | Studio 23.0 `dcc64 -B/-h` 能力探针原文 |

未重跑 `msbuild`/37.0 `dcc -B`：首次日志 `msbuild_w64.log`、`license_test.log` 已归档且未被推翻。

## 2. 关键事实（全部有原始输出）

1. **37.0（13.2 / RTL 37.0，本单目标编译器）不存在可用 `dcc64.exe`。**
   `D:\Program Files (x86)\Embarcadero\Studio\37.0` 现仅含 `bin64`、`CatalogRepository` 两个目录；
   `bin` 不存在，`bin64` 不存在（本次枚举时）；`13.2\bin`(29 项)/`13.2\bin64`(23 项) 的 `dcc*` 计数均为 0，
   且两处均无 `bds.exe`（仅 `.bak`）。→ `Scripts/build_packages_win64.ps1:21` 门禁与
   `CodeGear.Delphi.Targets(434,5)` 的 `<DCC>` 均无法满足。

2. **本机存在另一套完整且已授权的命令行编译器：Studio 23.0（RAD Studio 12.0 Athens，RTL 29.0）。**
   全盘 `dcc64.exe` 搜索仅命中两处，均在 `D:\Program Files (x86)\Embarcadero\Studio\23.0\bin(64)`。
   `bin` 共 1570 项，`dcc64.exe` 4,185,576 B（2024-10-12），非 23040 B 启动器存根。
   `cglm.ini`：`ProductId=2029,4026,8223`、`;SkuId=`（注释未设）→ 与 37.0 的 `ProductId=8224 SkuId=0`（未许可）不同。

3. **23.0 `dcc64` 实测可编译并产出真 Win64 产物。**
   `license_test_230.log` 原文：`Embarcadero Delphi for Win64 compiler version 36.0`；
   `-B W64Probe.dpr` → `7 lines, 0.02 seconds, 60576 bytes code, 33648 bytes data.`，
   `DCC64_230_EXIT=0`，`W64Probe.exe EXISTS`。
   产物核验：80,896 B，SHA-256 `27CC2EDBB9A2B8CB0F5EE9D6D79553955AF2F4D4AC3ED61C7069A9C66BB65EFC`，
   PE Machine `0x8664`（AMD64），执行输出 `W64 OK 64-bit`，`RUN_EXIT=0`。
   `-h` 输出完整选项表（非 "does not support command line compiling."）。

## 3. 与首次取证的差异（据实修正）

首次 `00-FINDINGS-win64-toolchain-blocker.md` 记录「`bin\dcc64.exe` ABSENT、`bin64\dcc64.exe` PRESENT(23040)」。
本次复验两处 `dcc*.exe` 均不存在，且**新增关键事实**：37.0 目录在取证后被进一步清空/回滚
（`bds.exe` 亦消失，仅 `.bak`；`13.2\bin` 出现 `GetItCmd.exe`、`LicenseManager.exe.bak`、`GetIt370.bpl.bak` 等新残留）。
首次取证文件不修改，保持原始记录。

## 4. 结论与待老板裁定项

R4-E 阻塞性质**不变，但可用解集已改变**：37.0 命令行编译器在本机既缺文件又无许可，原「复制
`bin64\dcc64.exe` 到 `bin\dcc64.exe`」前提已不成立；同时本机**存在**一套已授权可用的 23.0 `dcc64`。

需老板裁定（三选一）：

- **A**：修复/重装 37.0 并注册正式许可，使 `bin\dcc64.exe` 存在且可执行 → 官方门禁按现脚本跑；
- **B''（新增）**：改走 23.0 工具链跑 Win64 官方包构建。代价：目标 RTL 由 37.0 降为 29.0，
  与本单 §17 声明的「Delphi 13.1/Compiler 37 Win64」不一致，需同时修正工单口径与
  `Scripts/build_packages_win64.ps1` 的 `$BdsRoot`/`$Dcc64Path`，并重新核验 HB 公共包在 29.0 下的兼容性；
  （注：23.0 `dcc64` 自报 `version 36.0`，与目录名 23.0 的 RTL 29.0 命名不同源，已按自报原文记录，不推断。）
- **C**：指向别处真实正式的 37.0+ 安装。

在解阻前，`Scripts/build_packages_win64.ps1` 无法按现口径运行，Win64 官方包构建与公开包消费验证保持 BLOCKED，
R4-E 必需债务未清，本单不 CLOSE。
