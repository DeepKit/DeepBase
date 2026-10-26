# R4-A 收口核验（2026-10-26）：唯一领域提交门在所有入口路径成立

WO-20261019-HB-UISHELL-001 §17.3 A 项 — 「单一公开规则覆盖所有入口路径」。

## 0. 结论

**R4-A 闭合成立。** `THbDataGrid.TryCommitCellValue` 是单元格写入的唯一领域门；全部 6 条入口路径
（UIA 编程写入、显式 CommitEdit、编辑器回车、WM_CHAR 回车、StartEdit 切换、结构变化/清列/鼠标切格）
都经由它取到同一个决定。在当前 HEAD 上重跑控制器审计：**TOTAL=12 FAIL=0，进程 EXIT=0**，
E00–E04 全部 PASS。这不是自报，是可复跑的取证（见第 4 节命令）。

本文件 0 个 Markdown 链接，全部用普通路径书写；不引入 doc-link 检查义务。
原始证据一律不修改；与本文件冲突处，以本文件为准，原文件留作历史状态记录。

## 1. 源码身份（取证时刻，非历史快照）

- 文件：`VCL\DeepBase.VCL.HB.Grid.pas`
- 行数：1703
- SHA-256：`A7A8A09785013FAEEE6C040F873AA8D0F2DDDC8D26E52BB4BAD3DAE85046071D`
- 相对 HEAD `3a6f046` 工作区干净（`git status --porcelain` 对该路径为空，`git diff` 为空）
- HEAD：`3a6f046 chore(hb): #R4-D5 restore UTF-8 BOM on the two units edited through tooling`

**必须记录的时间线事实**：本单 R4-A 代码随 `886258b` 落地后，Grid.pas 又被后续 R4-D2 / R4-D4 / R4-D5
三个提交改动（`git diff 886258b..HEAD` 有 4 个 hunk，全部落在 L160–L365 的 type/var 声明与私有字段区）。
因此 `evidence\r4h-full-entry\controller_v2.stdout.log`（2026-10-23T15:22:48Z 采集，TOTAL=12 FAIL=0）
**不能**直接代表当前 HEAD 的门行为。本文件以在当前 HEAD 上重新编译并运行的结果取代它，
旧证保留不改。

**门代码未被动过的证明**：`git diff 886258b..HEAD -- VCL/DeepBase.VCL.HB.Grid.pas` 中检索
`TryCommitCellValue|TryLeaveEditSession|CommitEdit|StartEdit|CELL_OUT_OF_RANGE|CELL_READ_ONLY|CELL_VALIDATION_REJECTED|FOnCellValidate|FOnCellCommit|CancelEdit`
**零命中**。即：门逻辑自落地起逐字节未变，后续提交只改了周边绘制/协调器代码。

## 2. 唯一门本体（L785–L821）

```
function THbDataGrid.TryCommitCellValue(ARow, ACol: Integer; const ANewValue: string;
  out AFailure: string): Boolean;
```

判定顺序，三条互斥拒绝理由，`AFailure` 必填：

| 顺序 | 条件 | AFailure | 行 |
|---|---|---|---|
| 1 | 行列越界 | `CELL_OUT_OF_RANGE` | 792–796 |
| 2 | `FColumns[ACol].IsReadOnly` | `CELL_READ_ONLY` | 797–801 |
| 3 | `FOnCellValidate` 回传 `CanCommit=False` | `CELL_VALIDATION_REJECTED` | 804–810 |

通过后的写入语义（L812–820）：**先读旧值** `OldValue := BaseCellText(ARow, ACol)`，
再 `FUnsavedCells.AddOrSetValue(MakeCellKey(ARow, ACol), ANewValue)`，
再 `FOnCellCommit(Self, ARow, ACol, OldValue, ANewValue)`，再 `Invalidate`。
旧值在读之后、写之前捕获，所以提交回调永远不可能把新值当成旧值观察到。

类注释 L779–784 已把这条契约写明：UIA ValuePattern、编程 `SetCellText`、键盘提交路径
三条都调它，得到同一个决定。

## 3. 全部入口路径（逐条指到行）

| # | 入口 | 行 | 如何抵达唯一门 |
|---|---|---|---|
| 1 | `SetCellText`（UIA ValuePattern 写入） | 1650–1660 | 直接 `TryCommitCellValue` @1654；越界→`HRESULT($80070057)`，只读/校验拒绝→`HRESULT($80070005)`，**UIA 写入不被翻译成成功** |
| 2 | `CommitEdit`（显式提交） | 830–841 | 直接 `TryCommitCellValue` @836；失败则 `FEditState.FailureReason := Reason`，会话保持活跃 |
| 3 | `EditorKeyDown` 回车 | 1247–1258 | `VK_RETURN: CommitEdit` @1252 |
| 4 | `WMChar` 回车 | 1260–1276 | `13: CommitEdit` @1268 |
| 5 | `TryLeaveEditSession` | 849–854 | `Result := CommitEdit` @853；被 4 处调用：`StartEdit` @757、`SetRowCount` @507、`ClearColumns` @650、鼠标 cell-click @1110 |
| 6 | `SetCellText` 之外的编程路径 | — | 全部经上表 1–5 |

即：**只有 `CommitEdit` 和 `SetCellText` 直接调门；键盘经 `CommitEdit`；会话切换/结构变化经 `TryLeaveEditSession`→`CommitEdit`。** 没有任何一条路径自行写 `FUnsavedCells` 或自行调 `FOnCellCommit`。

拒绝后草稿不丢的机制：`TryCommitCellValue` 返回 False 时 **不碰** `FEditState`（只在 `CommitEdit` 里
记录 `FailureReason`），于是 `IsEditing` 仍为 True、`FEditState.OriginalText`/`DraftText` 仍在原格，
后续任何入口想结束或替换会话都必须先过 `TryLeaveEditSession`，过不了就只能 `CancelEdit`
（有 `FOnCellCancel` 回调，不静默覆盖）或原样 `Exit`。

`SetRowCount` L507–508 与 `ClearColumns` L650–651 的结构性取消带注释说明理由：
结构变化后草稿在旧坐标无处可留，按明确取消回调通知，不静默覆盖。

## 4. 可复跑取证（当前 HEAD，非历史）

编译器：`D:\Program Files (x86)\Embarcadero\Studio\37.0\bin64\dcc64.exe`
（SHA-256 `BCCB18E940BFFECB9B1AE905F9F04E481A7A4EB37A1B6756C3D736A3EEDD8E39`，banner `version 37.0`）

```
call <studio>\bin\rsvars.bat && <studio>\bin64\dcc64.exe -B -Q -N0<scratch>\dcu -E<scratch>\out \
  -U"<repo>\Core;<repo>\VCL;<repo>\Features;<repo>\Persistence;<repo>\include" \
  <scratch>\UIShell.R3ControllerAuditV2.dpr
```

- 源码：`ci-logs\WO-20261019-HB-UISHELL-001\review-p5-r3-20261021-072353\UIShell.R3ControllerAuditV2.dpr`
  （SHA-256 `96862326D4851DA8BD0306B1FDF749D3450EAD065820B1392146ED4395CFB4CF`，复制到仓库外 scratch 编译）
- 编译：exit 0，0 error，`18146 lines, 3.74 seconds, 4645892 bytes code, 515576 bytes data.`
- 产物：`UIShell.R3ControllerAuditV2.exe`，5,663,232 B，PE Machine `0x8664`，
  SHA-256 `20D51A4E51F93471270ED41F3B1C46F9A2D4535B51C48C4728D17A169A537AA1`
- 运行：exit 0，stdout 见 `01-controller-audit-20261026.stdout.log`

```
[PASS] E00 | editable cell opens
[PASS] E01 | accepted commit succeeds
[PASS] E02 | rejected explicit commit retains draft
[PASS] E03 | switch cell after rejected commit must fail and preserve original draft; switched=False oldCell=draft-rejected
[PASS] E04 | reopening same cell must not discard rejected text; actual=same-cell-draft
... (C00–C21 见 stdout 原件)
TOTAL=12 FAIL=0
```

判定纪律：不看 exit code 结案。本条同时满足 banner=37.0、error_count=0、产物落盘且有非平凡尺寸、
PE Machine=0x8664、运行 exit 0 且 stdout 与源码内断言字符串逐条对应。

E03 是 R4-A 的**反例断言**：被拒绝后切到别的格必须失败（`switched=False`）、原格草稿必须还在
（`oldCell=draft-rejected`）、且不得发生第二次提交（`R.Commits=1`）。三者同时满足才 PASS。
E04 是第二条反例：同格重开不得丢弃被拒绝的文本。

## 5. 影响与遗留

- WO §17.3 A 项可由本条闭合；WO 正文只写最终结论，不写本文件的自更正叙事。
- C10/C11/C12/C20/C21 属 §17.3 C 项范围，本条顺带复跑通过，但 C 项的逐项核验另行落件。
- 仍属 not_verified 的项不变：真实 TIP/TSF 物理输入、混合 DPI/多显示器/高对比、
  完整跨进程故障与真实断电、未跑完的全量套件（300s TIMEOUT 定义保留）、AXIS 生产组装。
- 本单不自行宣告 CLOSE，交主控复验后由主控裁定。

## 6. 证据清单

| 文件 | 内容 |
|---|---|
| `00-FINDINGS-r4a-closure-20261026.md` | 本文件 |
| `01-controller-audit-20261026.stdout.log` | 审计 stdout 原件（13 行） |
| `02-controller-audit-20261026.exit` | 进程退出码字节 |
| `03-compile-20261026.log` | 编译原始输出（含 banner、hints、汇总行） |
| `04-source-identity.json` | 编译器/源码/产物的 SHA-256、尺寸、PE、时间戳与门代码未变证明 |
