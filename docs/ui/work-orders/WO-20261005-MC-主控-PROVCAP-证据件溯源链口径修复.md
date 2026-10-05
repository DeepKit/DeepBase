# WO-20261005-MC-主控-PROVCAP 证据件溯源链口径修复（主控自办 · P2）

**单号**：`WO-20261005-MC-主控-PROVCAP`
**派单**：主控自办（2026-10-05，由 `CodeReview/20261005-AUDIT-主控-甲-RUNLOGCAP-验收结论.md` §三-3 派生）
**优先级**：**P2** —— MANIFEST 记的 SHA256 从仓库侧一个都复算不出来；本轮全部验收工作都因此多绕一道
**责任**：主控。**`.gitattributes` 是仓库级设置，本单不派甲、不派乙。**

---

## 〇、缺陷现场（主控新发现，甲未报告）

`.gitattributes:5` 是 `* text=auto`，而 `*.log` 不在任何显式清单里（清单只覆盖 .pas/.dpr/.dpk/.dfm/.fmx/.inc/.dproj/.groupproj/.sql/.bat/.cmd/.ps1 与 `.md/.json/.yaml/.yml/.sh/.js/.ts/.py/.txt/.xml/.html/.css` 及二进制）。

后果：`git show <rev>:<路径>` 返回 **LF 归一后的 blob**，工作树是 **CRLF**。主控对 `CodeReview/20261004-AUDIT-甲-CLASSG-证据/跑录/` 全量实测：

- **13/13 件 git blob SHA ≠ MANIFEST §三 记录的 SHA256**（该值 = 源 SHA = 工作树 SHA，甲逐字节拷贝**没错**，错在入库形态）；
- blob 内 CR = **0**，工作树 CR = **178–420**；
- `RUNLOGCAP-受控脚本实跑-溯源.json` 的 `decodedLogSha256` 同样只与工作树件一致（`19d4f897…`），blob 为 `bf72a7af…`（391 → 0 个 CR）；
- `raw-redirect.bin` **未归档** ⇒ `rawSha256` 从仓库侧不可复核。

甲自报「不影响内容」。内容确实无损（R1 已证 13/13 归档 == 源），但**溯源 SHA 的唯一目的就是可验证**——从仓库侧 `git show HEAD:<路径> | sha256sum` 复算不出 MANIFEST 记的任何一个值。这与本轮要修的病同类：门和工具以为自己看见了，其实没有。

---

## 一、必做 A：MANIFEST 补双口径（先做，零风险）

在证据跑录目录下的 MANIFEST §三 表后加口径说明，并**新增一列 `git blob SHA256`**（13 + 1 件全列）：

```
| 归档件 | 源路径 | 字节 | SHA256（工作树 = 源） | git blob SHA256 | 状态 |
```

说明文字须含三条：① 工作树 SHA 与源逐件相等（逐字节拷贝的判据）；② blob SHA 与工作树 SHA 之差纯为 CRLF→LF 归一，源出 `.gitattributes:5 * text=auto`，`*.log` 未在显式清单内；③ 差值行数 = 该件 CR 数，可逐件核对。

**同时订正 §三 标题的件数笔误**（2026-10-05 甲在 RUNLOGCAP-R2 §6.1 登记「残留待裁定」、交主控裁；主控裁定并入本单）：§三 标题现作「13 件全量溯源」，而全表实为 **14 数据行**（9 已重切 + 4 本就一致 + 1 源丢失）。甲的 14 个数据行本身逐行正确、已由主控三轮复算，仅标题件数差 1。本单既然要重写 §三 表头并新增一列，标题随之订正为 **14 件**，并在 §6.1 删除「残留待裁定」段（改为指向 §三 已订正）。

**这一步本身就让溯源链重新可验**——不必等 `.gitattributes`。

## 二、必做 B：证据件禁归一（评估后实施）

候选写法（**动 `.gitattributes` 前必须先做影响评估，不达标就不动**）：

```
# 审计证据：逐字节保真，禁 EOL 归一（WO-20261005-MC-主控-PROVCAP）
CodeReview/**/*.log  -text
CodeReview/**/*.bin  -text
```

必须逐条评估并写进回执：

1. **顺序**：`.gitattributes` 是 last-match-wins，此两行必须位于 `* text=auto`（:5）**之后**；
2. **不追溯**：加属性**不会**改动已有 blob，13 件必须**重新 add** 才会变成逐字节 blob。这一步的代价与新 blob 值须先算出再动；
3. **爆炸半径**：只命中 `CodeReview/**` 下的 `.log/.bin`。`.md/.json/.txt` **不受影响**（`*.md text eol=lf` 等仍生效），故 eol-gate 与 210 项 `md_crlf_exceptions` 基线**不受影响**——这一点必须实测证明，不能推理；
4. **反向风险**：今后 `CodeReview/**` 下的 `.log` 若被写成 CRLF，入库即 CRLF。这是**期望行为**（证据必须逐字节），但须在注释里写明，避免后人误以为是漏配；
5. **`.json` 是否纳入**：`RUNLOGCAP-受控脚本实跑-溯源.json` 当前被 `*.json text eol=lf` 归一。其自身 SHA 无第三方记录，暂**不纳入**；若后续要给证据 JSON 记自哈希，再纳入。

## 三、必做 C：重新入库并复算

若 §二 评估通过：

1. `git add --renormalize` 或等价显式重 add 那 13 件；
2. 逐件复算：`git show HEAD:<路径> | sha256sum` **必须等于** MANIFEST §三 记录值；
3. 四门 EXIT=0、扫面数不变、doc-links 通过；
4. 未 push。

若 §二 评估**不通过**：只落 §一（双口径），并在回执写明不通过的理由与替代方案，**不得为了让 blob 与 SHA 相符而放宽 MANIFEST 记录值**（那是把真相源改成失真值，方向反了）。

---

## 三之附、增补项 D：文件名三处不一致（2026-10-05 由 RUNLOGCAP-R 验收结论 §三-5 派生）

同一份原始字节溯源 JSON，仓内出现**两个名字**：

| 位置 | 写的名字 | 实际归档件 |
|---|---|---|
| 甲提交信息 `62a2cc8` | `capture-provenance.json` | — |
| MANIFEST §五:98 | `capture-provenance.json` | — |
| `Scripts/capture_test_run.ps1:149` 产出名 | `capture-provenance.json` | — |
| **实际归档件** | — | **`RUNLOGCAP-受控脚本实跑-溯源.json`** |

这是 RUNLOGCAP 已报过的「JSON 记名 vs 归档改名」**同类问题的第二次出现**（第一次是 `decodedLog` 记 `run-utf8.log`、归档改名）。

本项随 §一 双口径一并处置：双 SHA 表须逐件写**归档件的真实文件名**，并在表后注明脚本产出名与归档名不一致这一事实，由口径说明兜底，**不要求甲改 §五**（改 §五 属 RUNLOGCAP-R2 范围外）。

---

## 四、验收判据

| # | 判据 | 通过条件 |
|---|---|---|
| R1 | MANIFEST 双口径 | §三 有 `git blob SHA256` 列 + 三条口径说明，值全部正确；**§三 标题件数订正为 14 件**，§6.1「残留待裁定」段已删 |
| R2 | 仓库侧可复算 | 若实施 B：`git show HEAD:` 侧 13/13 等于记录值；若未实施：双口径足以让审核者解释差值 |
| R3 | 爆炸半径实测 | eol-gate 读数（含 210 项 baseline 豁免）与 mojibake/encoding 门读数**逐项不变** |
| R4 | 门禁 | 四门 EXIT=0；evidence-encoding 扫面数与 E3 命中数不变 |
| R5 | 纪律 | 1 笔 H15、message 带单号、显式 pathspec、未 push、零产品码 |
| R6 | 文档 | 回执与 MANIFEST 各跑一次 `Scripts/check_doc_links.ps1` 均 `Document references OK` |

---

## 五、不做的事

- 不改 13 件 `.log` 的任何一个字节（主控已复算归档 == 源，改动即毁）；
- 不因「manifestsha 对不上」而反向修改 MANIFEST 记录的工作树 SHA；
- 不给 `.json`/`.md`/`.txt` 加 `-text`（评估项，见 §二-5）；
- 不新增门禁（属 GATECAP）。
