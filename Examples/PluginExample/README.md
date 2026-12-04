# DeepBase Plugin Examples

完整开发与单 EXE 下游适配手册见：[`docs/54a.extend.插件开发与单EXE适配指南-plugin-guide.md`](../../docs/54a.extend.插件开发与单EXE适配指南-plugin-guide.md)。

## 示例文件

| 文件 | 插件形态 | 适用场景 | 依赖 |
| :--- | :--- | :--- | :--- |
| **`SampleTaskDll.dpr`** | 外部纯 C-ABI 1.2 DLL（`plkExternalDll`） | **单 EXE 静态宿主**动态扩展无界面业务 / 任务插件（放入目录重启或热启停生效） | 零 `ShareMem`、零 `-LU` 运行时包 |
| **`SamplePlugin.pas`** + **`SamplePluginPkg.dpk`** | 外部 Delphi BPL（`plkExternalBpl`） | 启用 `-LUrtl;vcl;DeepBaseCore` 运行时包的 Delphi 宿主 | 同版本 Delphi + 运行时包 + Authenticode 签名 |

---

## 1. 构建与使用纯 C-ABI 业务 DLL（推荐单 EXE 宿主）

### 编译（Win64，从仓库根目录）

```powershell
dcc64 -B -Q -UCore -EOutput Examples\PluginExample\SampleTaskDll.dpr
```

### 部署到单 EXE 宿主

将编译产物与由宿主私钥签署的 `plugins.manifest.json`（格式见 `docs/54a` §4 与 `Tests/Test.DeepBase.DllPlugin.pas`）放入应用 `Plugins\` 目录：

```text
MyApp/
├── MyApp.exe
└── Plugins/
    ├── plugins.manifest.json
    └── SampleTaskDll.dll
```

宿主配置 `TSignedManifestDllTrustVerifier` 并调用 `UBPlugins.LoadAllPlugins` 后即可自动验签加载，经 `UBPlugins.InvokePluginJson` 线程安全调用（支持 `ping`、`echo`、`config_roundtrip`、`config_read`、`call_host` 等示例动作，演示 ABI 1.2 `dbp_host_api` 日志、隔离配置与宿主服务反向调用）。

---

## 2. 构建外部 BPL 插件（仅限 `-LU` 运行时包宿主）

1. 使用与宿主相同版本的 Delphi 编译 `SamplePluginPkg.dpk`（依赖 `rtl`、`vcl`、`DeepBaseCore`）。
2. 使用受信任的代码签名证书对 `SamplePluginPkg.bpl` 进行 Authenticode 签名（`TDeepBasePluginManager.LoadPlugin` 默认走 `WinVerifyTrust` Fail-Closed）。
3. 将已签名 `SamplePluginPkg.bpl` 放入宿主 `Plugins\` 目录，重启后自动加载。
