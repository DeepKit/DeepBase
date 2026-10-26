# 全量 DUnitX 运行状态（2026-10-26）：无人工上限时 43.7 分钟未完成

WO-20261019-HB-UISHELL-001 §17.3 H 项 —「适用全量」。
本文件记录本轮为取回该数据所做的运行及其结果。本文件 0 个 Markdown 链接。

## 1. 前置澄清：编译是通的，早前的 E2003 是我搞错的

本轮先用**权威跑测器**跑，而不是手搓 `dcc64`：

```
powershell -ExecutionPolicy Bypass -File .\Scripts\run_tests.ps1 -Type Unit -CI -Platform Win64
```

进程实测：`DeepBaseTests` pid=37932 已于 2026-10-26T10:32:06 启动并持续运行
（CPU 1245.5s、47 线程、工作集 141.9 MB）。⇒ **权威跑测器编译通过。**

早前我手搓 `dcc64 -B -Q -U"…" Tests\DeepBaseTests.dpr` 报的
`Test.DeepBase.DeepFlow.ContextResolve.pas(124) E2003 Undeclared identifier: 'DeleteVariable'`
等 11 个错误，是**我的构建错误，不是源码回归**。已逐条核实：

- `DeepFlow\Source\Workflow\DeepFlow.Workflow.Context.pas` L105 确有
  `procedure DeleteVariable(const AName: string);`，且位于 class 的 `public` 段（L92–121）；
- 主树内该单元名唯一（其余副本全在 `.tmp\*` 他人 worktree 下，不在我的搜索路径内）；
- 我的 `-U` 各目录内无 stray `.dcu`（`Tests`/`DeepFlow`/`Core`/`VCL`/`Features`/`Persistence`
  顶层 `.dcu` 计数均为 0）；
- 权威跑测器用同一份源码编译并跑起来了。

教训与上一轮 `RegisterSystemAppearanceHook` 完全同型：**手搓 `-U` 复现不出权威构建时，
先怀疑自己的构建，再怀疑源码。** 判定构建健康与否，只认权威跑测器与门禁脚本。

## 2. 运行状态：43.7 分钟未完成

| 观测项 | 值 |
|---|---|
| 启动 | 2026-10-26T10:32:06（本地） |
| 累计 CPU | 1313.3 s（终值） |
| 墙钟 | **54.6 min**（终值，人工终止） |
| 线程数 | 47 |
| 近 5 秒 CPU 增量 | 0.47 s（约 9%，已接近停滞） |
| `TestResults\UnitTestResults.xml` | 3 B，mtime 2026-10-26T02:32:07Z（= 启动同一秒），**自始至终被进程独占锁住** |
| `TestResults` 近 10 分钟新文件 | 无 |

中间观测（2026-10-26T11:16:56 本地， elapsed 43.7 min）：CPU 1245.5s、47 线程、
近 5 秒 CPU +1.06s、`UnitTestResults.xml` 仍 3 B 且被锁、近 10 分钟无新文件。
终值观测（elapsed 54.6 min）：CPU 1313.3s、近 5 秒 CPU +0.47s，XML 仍 3 B 且被锁。
两次观测形态一致：**进程活着、几乎不推进、零结果产出**。据此人工终止。

终止后读取 `TestResults\UnitTestResults.xml`：字节为 `EF BB BF`，即**只有一个 UTF-8 BOM，
3 字节，零条测试结果**；`TestResults` 与 `BuildOutput` 在该时段内均无其它新产物。
⇒ 54.6 分钟的运行**没有产出任何可判定的测试结果**。

**对比**：上轮记录的全量运行是「5,384 例、301.19 秒、`timed_out=true`，
断在 `Crypto.PBT.Property8_EncryptDecryptRoundTrip`」——那 301.19s 是**自设上限**，
不是套件自然结束。本轮撤掉该上限后，套件在 54.6 分钟时**一次结果都没产出**。

## 3. 这对裁定意味着什么

`13-adjudication-list-final-20261026.md` 第 ④ 项的选项需要按这个事实重述：

- 不是「要不要把 300 秒放宽到 400 秒」——从 301s 放到 43.7min 都不够；
- 真正的问题是：**这套件在本机要么极慢，要么在某些用例上挂住**
  （47 线程 + ~21% CPU + 零输出进展，形态更像后者）；
- 在定位到具体挂住点之前，任何「放宽预算」都只是把等待时间拉长。

**建议的下一步（无需老板裁定即可做）**：用 DUnitX 的 `-run`/`RunList`
按 fixture 分段跑，逐段记录耗时，找出耗时异常或挂住的段；
上轮已指到 `Crypto.PBT.Property8_EncryptDecryptRoundTrip`，可从该 fixture 起。

## 4. 状态记账

R4-H 的「适用全量」**仍未完成**，原因不是预算数字，而是套件本身在本机不收敛。
本条据实记入未清项，不谎报、不以限定跑代替完整套件。

## 5. 证据清单

| 文件 | 内容 |
|---|---|
| `14-full-dunitx-run-status-20261026.md` | 本文件 |
