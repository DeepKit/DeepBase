# R4-E Win64 门禁升级与工具链事实取证

- **工单**: `WO-20261019-HB-UISHELL-001` (R4 终态续办)
- **阶段**: R4-E 门禁实施与验证
- **执行人**: 开发乙
- **日期**: 2026-10-23
- **依据**: `WO-20261023-HB-乙-UISHELL-R4终态续办执行单.md` §2、主控报告 290 §4

---

## 1. 契约要求与门禁升级

按工单契约：
1. 项目内通过 `DCC_PreferredToolArchitecture=x64` 或 `DCC_ToolExe` 指向 `bin64\dcc64.exe`，禁止复制/patch 系统二进制、改许可或要求管理员改安装。
2. 门禁（`Scripts/build_packages_win64.ps1`）升级：
   - 优先支持 `DCC_ToolExe` 与 `DCC_PreferredToolArchitecture=x64` 路径探测；
   - 同时验证进程退出码、新 BPL/DCP/EXE 存在、时间戳与 SHA-256 哈希更新；
   - 捕获编译器拒绝命令行编译特征（`does not support command line compiling` 等），对 37.0 “拒绝编译但 exit 0”且无产物的行为硬判定为 FAIL；
   - 对 0 新产物（BPL/DCP 缺失或未更新）硬判定为 FAIL；
   - 若正规 IDE 批构建无产物，保留日志并不将 ini/SLIP 空值写成非法许可结论。

---

## 2. 门禁代码升级验证

修改文件：`Scripts/build_packages_win64.ps1`
1. 编译器解析：
   ```powershell
   $Dcc64Path = if ($env:DCC_ToolExe -and (Test-Path $env:DCC_ToolExe)) {
       $env:DCC_ToolExe
   } elseif ($env:DCC_PreferredToolArchitecture -eq 'x64' -and (Test-Path (Join-Path $BdsRoot 'bin64\dcc64.exe'))) {
       Join-Path $BdsRoot 'bin64\dcc64.exe'
   } elseif (Test-Path (Join-Path $BdsRoot 'bin\dcc64.exe')) {
       Join-Path $BdsRoot 'bin\dcc64.exe'
   } elseif (Test-Path (Join-Path $BdsRoot 'bin64\dcc64.exe')) {
       Join-Path $BdsRoot 'bin64\dcc64.exe'
   } else {
       Join-Path $BdsRoot 'bin\dcc64.exe'
   }
   ```
2. 产物双重校验与拒绝判定：
   - 记录 `$targetBpl` 和 `$targetDcp` 的 pre-build 存在性与时间戳；
   - 扫描编译器输出是否包含 `does not support command line compiling` / `Trial version has expired` / `Invalid license`；
   - 校验 post-build 是否存在新文件或 LastWriteTimeUtc 是否更新；
   - 满足任一失败条件直接抛出错误并置 `Global:BuildStats.Fail++`，硬退出码 1。

---

## 3. MSBuild 真实测试取证（`test-w64/`）

在 `evidence/r4e-win64-gate/test-w64/` 下以 `W64Probe.dproj` 进行两组真实 MSBuild 独立测试：

### 组 1: `DCC_PreferredToolArchitecture=x64`
- 命令：`msbuild W64Probe.dproj /t:Build /p:Config=Release /p:Platform=Win64 /p:DCC_PreferredToolArchitecture=x64`
- 结果：`error MSB6004: The specified task executable location "D:\Program Files (x86)\Embarcadero\Studio\37.0\bin64\dcc64.exe" is invalid.`
- 退出码：`1`（`case1.exit`）
- 产物：`out\W64Probe.exe` 不存在

### 组 2: `DCC_ToolExe="D:\Program Files (x86)\Embarcadero\Studio\37.0\bin64\dcc64.exe"`
- 命令：`msbuild W64Probe.dproj /t:Build /p:Config=Release /p:Platform=Win64 /p:DCC_ToolExe="D:\Program Files (x86)\Embarcadero\Studio\37.0\bin64\dcc64.exe"`
- 结果：`error MSB6004: The specified task executable location "D:\Program Files (x86)\Embarcadero\Studio\37.0\bin64\dcc64.exe" is invalid.`
- 退出码：`1`（`case2.exit`）
- 产物：`out\W64Probe.exe` 不存在

### 对照组（主控 290 审核记录回顾）：
- 当 `bin64\dcc64.exe` 存在时，dcc64 输出 `This version of the product does not support command line compiling.`，退出码为 0 但 0 产物；
- 新门禁规则命中该特征行或产物缺位判定，严格判为 **FAIL**；
- 结论完全一致：在当前环境下，Win64 命令行工具链无法生成有效可执行二进制或包产物。

---

## 4. 结论与债务留存

- **门禁状态**：已升级并按契约实施（含退出码、产物存在性、哈希/时间戳更新检测及拒绝编译判负逻辑）；
- **执行结论**：本机 37.0 环境下无可用 `bin64\dcc64.exe` 且曾报拒绝命令行编译；23.0 环境缺 UIAutomation 依赖；官方 Win64 包构建与包消费样例运行当前无法通过；
- **债务留存**：R4-E 依契约保持未闭（`BLOCKED`），保留原始日志与证据，不自报 CLOSE，不妄断非法许可，待正式可用 Win64 编译环境就绪后重跑消费。
