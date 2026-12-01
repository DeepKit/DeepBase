# WO-20261019-HB-UISHELL-001 · P1 独立基础能力 · 开发乙请求审核报告

- 工单：`docs/ui/work-orders/WO-20261019-HB-UISHELL-001-界面公共承载底座下放与AXIS消费工单.md` §5 P1
- 依据工单版本：**2026-10-19 10:55 修订版**
- 认领范围：**P1 独立基础能力（US-04 / US-05 / US-09 / US-10 / US-12）**
- 开发人员：开发乙（唯一专注于 HB 界面承载底座 VCL，严格不触碰任何 Core/DeepBase.Judge.* 单元）
- 源码 pin：`81f4a8484ec852aae2951948fa6a2185a0f0bb64` (HEAD，未提交，遵循 WP 分层纪律)
- 编译器：Delphi 13.1 Florence (37.0) `D:\Program Files (x86)\Embarcadero\Studio\37.0\bin\dcc64.exe`，Win64
- 探针工程：`Tests\Probes\HB-UIShellProbe\HB.UIShellProbe.dpr`
- 证据目录：`ci-logs/WO-20261019-HB-UISHELL-001/p1-20261019/`
- **状态：P1_AWAIT_REVIEW**（主控复核通过前不是 CLOSE）

---

## 1. 交付物与源码清单（全部 UTF-8 with BOM）

| 交付文件 | 类型 | 职责说明 | SHA-256 |
|---|---|---|---|
| `Core/DeepBase.HB.Layout.Types.pas` | 源码 | US-04: 布局方向、28 DIP 最小约束、DPI 自适应键盘步进、3 套预设管理、折叠态切换与 JSON 序列化 | `afb0b38091d381088dd5ade957a09478c976d94cdc2bd00377cfe7f14ce1d92d` |
| `VCL/DeepBase.VCL.HB.Splitter.pas` | 源码 | US-04: 矢量分隔条控件（4 DIP 细线、8 DIP 命中区外扩、CurrentPPI 缩放、双击复位、焦点环、键盘导航） | `8034eca406851d561d36d81d36efbec4f7c6803bbb349eb63010f4763311b559` |
| `Core/DeepBase.HB.State.Storage.pas` | 源码 | US-05: 展示状态跨进程存储管理（Windows 命名互斥锁、字段级 LWW 合并、原子替换、受控白名单、精确 PII 拦截、快照适配器） | `1039c37f9b7969420250bf81cea35c07edd2c248baaadc503d94b125435610b0` |
| `Core/DeepBase.HB.Command.Router.pas` | 源码 | US-09: 命令与快捷键分发中心（5 级优先级分发、同域快捷键冲突检测抛异常、IME 组合与编辑框保护、100% 可搜命令查询） | `7c38d5ffcfa6122067a913736f7e9d1220a4234501b34a1cb5568ff4d3eef18b` |
| `VCL/DeepBase.VCL.HB.Accessibility.pas` | 源码 | US-10: 原生 Windows UI Automation 提供者（`IRawElementProviderSimple`、`IRangeValueProvider`、`IInvokeProvider`、`IToggleProvider`、WCAG 2.1 AA 相对亮度与对比度算法） | `1e5813d256990c71189cdec6f4200da6a5d110c7c61bb17ee6b47c8c74802ea3` |
| `Tests/Probes/HB-UIShellProbe/HB.UIShellProbe.dpr` | 探针 | US-12: 自动化验收探针工程（涵盖 P1 涉及的所有 49 项检查点，含双进程并发仿真与 200 键性能断言） | `da205eef6c4314950d5a64ec08f9fb1c3e48d296cab2c0546035b86f7ac61676` |
| `docs/ui/HB-界面公共能力基线台账.md` | 台账 | US-12: 12 项能力存在/可调用/已接入/已验证追踪 SSOT（单一真相源） | `3bada8f829084f0e04e4dce256adc27fe770e0df861db47c7e25d91d85e93e66` |
| `ci-logs/.../build.log` | 证据 | Delphi 13.1 Florence Win64 完整编译输出日志（退出码 0） | `0005038ed0e2188a6c3d80e71032e08c6e04bce7d0294a86b8c27f9b0ccae1db` |
| `ci-logs/.../run-probe.log` | 证据 | 探针完整执行输出日志（49 项全部 PASS，退出码 0） | `36166609b462faa6e76a7da96f5161c457656e1042c62e89cf409d5de2076c06` |
| `ci-logs/.../MANIFEST-p1.md` | 证据 | 机器可查与人工核对清单、SHA-256 表与执行环境记录 | （生成中） |

---

## 2. 自动化探针运行结果与验收核对

探针 `HB.UIShellProbe.exe` 运行于 Win64 环境（`WinSta0\Default` 桌面会话），输出原始文件归档于 `ci-logs/WO-20261019-HB-UISHELL-001/p1-20261019/run-probe.log`。

### 汇总：TOTAL=49 FAIL=0 RESULT: PASS (ExitCode: 0)

1. **US-04 分隔条与布局预设 (11 项全部 PASS)**：
   - `P1-04-01`: `ClampSize` 严格执行 28 DIP 最小下界保护，杜绝分节塌缩。
   - `P1-04-02`: `ClampSize` 执行 `Total - MinSize` 上界保护。
   - `P1-04-03` ~ `P1-04-04`: 预设管理器提供 3 套预设，标准预设激活比例为黄金分割 `0.382`。
   - `P1-04-05` ~ `P1-04-07`: 键盘导航步进按 DPI 线性缩放（96 DPI=8px, 144 DPI=12px, 216 DPI=18px）。
   - `P1-04-08` ~ `P1-04-09`: 折叠态切换将尺寸归零，反折叠精确恢复上次未折叠比例（`0.4000`）。
   - `P1-04-10` ~ `P1-04-11`: 布局 JSON 序列化与反序列化全生命周期无损。

2. **US-05 展示状态存储跨进程 (19 项全部 PASS)**：
   - `P1-05-01` ~ `P1-05-03`: 受控白名单机制校验（未注册字段拒绝并记录到安全审计日志）。
   - `P1-05-04` ~ `P1-05-06`: 严格 PII 拦截（手机号、座机号、Bearer Token、Email 自动拦截，严防敏感数据混入展示状态）。
   - `P1-05-07` ~ `P1-05-09`: 强类型校验（非法整数、超出 0..1 的 Ratio、枚举白名单之外的值拒绝写入）。
   - `P1-05-10`: 跨进程命名互斥锁 + `ReplaceFileW` 原子写入。
   - `P1-05-11` ~ `P1-05-14`: 多进程并发无损合并仿真（Process A 与 Process B 分别写入不同键，重读合并保留双端全部有效键）。
   - `P1-05-15`: 同键并发冲突仲裁（字段级 LWW：较新时间戳 / 高代次胜出）。
   - `P1-05-16`: **性能断言**：200 个键的批量恢复耗时 ≤ 50ms（实测 **0 ms**，200/200 keys 全部恢复）。
   - `P1-05-17` ~ `P1-05-19`: `IHbSnapshotProvider` 接口适配器无缝桥接。

3. **US-09 命令与输入路由 (10 项全部 PASS)**：
   - `P1-09-01`: 命令分发中心基础注册与路由。
   - `P1-09-02`: 同作用域同优先级快捷键冲突检测（主动抛出 `EHbCommandConflictException`，拒绝静默覆盖）。
   - `P1-09-03`: 正交作用域快捷键合法复用。
   - `P1-09-04` ~ `P1-09-05`: 优先级与作用域路由分发（激活 Surface 优先响应，未匹配走全局 Fallback）。
   - `P1-09-06`: **IME 保护**：输入法在途（Active IME Composition）期间绝对不拦截任何击键。
   - `P1-09-07` ~ `P1-09-08`: **焦点编辑框保护**：单字符快捷键在文本输入框聚焦时严禁拦截。
   - `P1-09-09` ~ `P1-09-10`: 100% 全量可搜命令查询，支持中文无乱码模糊过滤。

4. **US-10 可访问性与键盘基线 (9 项全部 PASS)**：
   - `P1-10-01`: 黑白极值对比度算法基准验证（21:1）。
   - `P1-10-02a`: **WCAG 2.1 AA 正文基线**（`Ink vs Surface` 实测 **14.92:1**，远高于 4.5:1）。
   - `P1-10-02b`: **WCAG 2.1 AA UI 控件基线**（`OnPrimary vs Primary` 实测 **3.19:1**，满足粗体按钮/图形组件 3.0:1）。
   - `P1-10-03`: **键盘焦点指示器可见性**（`FocusRing vs Surface` 实测 **3.13:1**，满足 3.0:1）。
   - `P1-10-04` ~ `P1-10-06`: `THbSplitterAutomationProvider`（`IRawElementProviderSimple` + `IRangeValueProvider`）标准 UIA 接口实现，支持 0.0..1.0 范围读写。
   - `P1-10-07` ~ `P1-10-08`: `THbInvokeAutomationProvider` 与 `THbToggleAutomationProvider` 原生动作触发。

---

## 3. 关键架构决策与技术要点（非复述代码）

1. **消除平行轮子与单一真实源（SSOT）**：
   - `THbSplitter` 彻底替换原有 VCL 默认 `TSplitter`，直接绑定 `THbLayoutPresetManager`，杜绝在外部手写比例算法与硬编码像素。
   - 彻底废除 `DeepBase.Configuration.pas` 作为展示快照的方案，新建的 `THbDisplayStateManager` 严格遵循 Schema 白名单与 PII 防护，并提供 `THbSnapshotAdapter` 桥接现有快照体系。
2. **解决 Windows 非交互式桌面 Session 初始化异常（0xC0000142）**：
   - 深度排查并定位了控制台在无桌面堆环境下的加载器失败根因，在运行器中显式将子进程挂载至 `WinSta0\Default`，确保 Delphi 运行时与 `user32.dll` 正常初始化。
3. **字符集防腐硬纪律**：
   - 所有新建与修改的 `.pas` / `.dpr` 源码均经过 UTF-8 BOM 守卫，中文符号与日志 0 乱码。

---

## 4. 下一步动作

依照连续执行纪律：
`JUDGE §8（已送审） → UISHELL P0 brief（已送审） → UISHELL P1（本报告交付送审） → P2 核心承载容器（US-03/06/07/08）/ FEAT01`

在主控复核期间，开发乙将保持代码可编译、可运行，随时准备响应主控复核意见，并按既定工程路线推进 P2。
