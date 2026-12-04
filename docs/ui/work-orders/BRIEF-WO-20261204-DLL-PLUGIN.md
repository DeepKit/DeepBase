# BRIEF · WO-20261204-DLL-PLUGIN · 单 EXE 外部纯 C ABI 业务/任务 DLL 插件支持

- 触发：老板确认（2026-12-04）— 下游程序均为单 EXE 静态编译；业务/任务型插件通过“放外部 `.dll` → 重启主程序（并保留运行期热启停）”动态扩展；UI 菜单/页面插件仍随主 EXE 重新发行。
- 选定设计：
  1. 外部 DLL 验签：自建 RSA-SHA256 签名清单（复用 `DeepBase.Manifest.Verifier` + SHA-256），同时兼容 `WinVerifyTrust`（二者满足其一即放行，均不满足 Fail-Closed）。
  2. 加载与更新：主路径为 `LoadAllPlugins` 重启自动发现 + 依赖拓扑排序，同时保留运行期 `EnablePlugin` / `DisablePlugin` / `ReloadDllPlugin` 热启停与重加载。
- 范围：
  - `include/deepbase_plugins_c.h`、`Core/DeepBase.Plugins.CAbi.pas`、`Scripts/check_cabi_pure_c.py`（ABI 1.2 `dbp_host_api` + `dbp_set_host_api`）
  - `Core/DeepBase.Plugins.CAbiLoader.pas`、`Core/DeepBase.Plugins.SafeGuard.pas`（解冻、修 Unicode `GetProcAddress`、`TwoPhaseFetch` 空输出、`dbp_set_host_api`）
  - `Core/DeepBase.Plugin.pas`、`Core/DeepBase.PluginManager.pas`（`plkExternalDll`、`IDeepBaseInvokablePlugin`、`IDeepBaseDllTrustVerifier`、`IDeepBaseHostCallService`、`TCAbiPluginAdapter`、`LoadDllPlugin`、`LoadAllPlugins` 扫描/拓扑排序/环检测、`EnablePlugin`/`DisablePlugin`/`ReloadDllPlugin`、`InvokePlugin`/`InvokePluginJson`）
  - `Core/DeepBase.Plugins.Verifier.pas`（解冻、新增 `TSignedManifestDllTrustVerifier` 复用 `TManifestVerifier` + SHA-256）
  - `DeepBaseCore.dpk`、`DeepBaseServices.dpk`（保持 `DeepBaseCore` 仅 `requires rtl`）
  - `Examples/PluginExample/SampleTaskDll.dpr`（零 `ShareMem` 纯 C ABI 业务/任务 DLL 模板）
  - `Tests/Regression/R7P4Probe.bpl`（随 `DeepBase.Plugin.pas` 同步重建）
  - `Tests/Test.DeepBase.DllPlugin.pas`、`Tests/DeepBaseTests.dpr`
- 不做：跨 DLL VCL UI 控件传递、进程外 `PluginHost`、`UpdateAgent`、修改已有接口 GUID 或 `TPluginInfo` 内存布局。
- 门禁与验收：
  1. `python Scripts/check_cabi_pure_c.py` EXIT=0
  2. `python Scripts/check_pas_bom.py --fix` BAD=0
  3. `python Scripts/check_r7p4probe_fixture.py` OK
  4. `pwsh -NoProfile -File Scripts/build_packages_win64.ps1 -Profile All` 14/14 ok, error=0 warning=0
  5. `Examples/PluginExample/SampleTaskDll.dpr` + `SamplePluginPkg.dpk` 均 Win64 零错零警告编译
  6. `Test.DeepBase.DllPlugin` + 既有插件测试全绿且 Leaked=0
  7. 独立异族/只读 Code Review 闭环 + 原始证据归档
- 独立只读 Code Review（2026-12-04）：发现 4 P1（`VerifyDllTrust` 未钉死回退、外部 DLL `get_config` 越权读、并发 `Invoke` 状态竞争、TOCTOU 与 ADS/符号链接）+ 4 P2（`call_host` 缓存键/泄漏、熔断器重置、未初始化 `Shutdown`、哈希 I/O 异常）+ P3 项，**全部修复并补充并发/读隔离/ADS 回归用例复验通过**；`TCAbiPluginAdapter` 与元数据解析抽至 `Core/DeepBase.Plugins.CAbiLoader.pas`，`Core/DeepBase.PluginManager.pas` 收敛至 2614 行（< 3000 行上限）。
- 实测证据：`CodeReview/20261204-WO-20261204-DLL-PLUGIN-证据/`（`bom_gate.log`、`cabi_gate.log`、`r7p4_gate.log`、`build_packages_all.log`、`plugin_tests_final.log`）
  - BOM：`FILES=989 BAD=0`
  - C-ABI 1.2 门禁：13 个导出函数逐参数 1:1 通过
  - R7P4Probe 夹具门禁：`RESULT OK`
  - 全量 14 包 Win64：`packages=14 ok=14 fail=0 error=0 warning=0`
  - 13 组插件/清单测试：`101/101 PASSED, Skipped=0, Failed=0, Errored=0, Leaked=0`
- 状态：**DONE**
