# WO-20261004-MC-甲-DOCLINKFIX 回执裸名断链 + doc-links 扩展名缺口（主控派单 · P3）

**单号**：`WO-20261004-MC-甲-DOCLINKFIX`
**派单**：主控（2026-10-04，由 `WO-20261004-MC-甲-CLASSG` 二轮零信任验收结论 §四 派生）
**优先级**：**P3** —— 文档卫生，不影响任何门禁读数，但会持续制造悬空引用
**前置**：`CodeReview/20261004-AUDIT-主控-甲-CLASSG-二轮验收结论.md` §四

---

## 〇、纪律

1. 一笔 H15 提交，message 带单号，显式 pathspec，选项在 `--` 前，**禁 push**。
2. 台账状态槽改写权归主控，本单只写回执。
3. **只改 `CodeReview/**` 下的回执与证据文档；不改产品代码、不改 `Scripts/**`。**
   `Scripts/check_doc_links.ps1` 属禁动区，缺口的处置只登记、不动手。

---

## 一、必做：修 4 条新增断链

`CodeReview/20261004-AUDIT-甲-CLASSG-交付回执.md` 里 4 处引用
`` `CodeReview/20261004-AUDIT-甲-CLASSG-证据/05-判据3-残余两件的变异证据.md` ``（当前写作裸名，约在 15、177、276、395 行附近）。

**成因**：回执在 `CodeReview/`，被引文件在 `CodeReview/20261004-AUDIT-甲-CLASSG-证据/`。
`Scripts/check_doc_links.ps1` 的解析规则：反引号内含 `/` 的候选按 **repoRoot** 解析，
**裸名按 `targetDir`**（即回执所在目录）解析 ⇒ 解析进 `CodeReview/` 顶层而不是 `证据/` 子目录，文件不存在。

**修法**：改为带 `/` 的全路径 `CodeReview/20261004-AUDIT-甲-CLASSG-证据/05-判据3-残余两件的变异证据.md`。
**顺带**把同文件里同样是裸名的 `CodeReview/20261004-AUDIT-甲-CLASSG-证据/01-零信任复算差异.md`、
`CodeReview/20261004-AUDIT-甲-CLASSG-证据/02-判据2判据5-四件真断言与ORPHANRED纠正.md`、
`CodeReview/20261004-AUDIT-甲-CLASSG-证据/03-判据4-LogTestEnd硬编码处置方案.md` 一并改全路径（这 3 条是基线就存在的存量断链）。

---

## 二、登记项：`.tsv` 不在 doc-links 候选扩展名内

`04-判据1-逐件处置台账.tsv` 在同一份回执里被裸名引用了 4 次（55、127、394、395 行附近），
**却逃过了检测**——`Scripts/check_doc_links.ps1` 的候选正则只认
md、pas、dpk、dproj、ps1、bat、sql 七种扩展名，**`.tsv` 不在内**。
本仓的多份 TSV 清单（`04-…台账.tsv`、`00-类G权威清单.tsv`、`判据9-…清单.tsv`）
因此整体游离在断链检查之外。

**本单不改 `Scripts/**`（禁动区）**，只要求在回执里写明该缺口，并把上述 4 处
`.tsv` 引用也一并改全路径。

---

## 三、验收判据

| 判据 | 达标条件 |
|---|---|
| D1 | `check_doc_links.ps1 -Path 'CodeReview/20261004-AUDIT-甲-CLASSG-交付回执.md'` 输出 **0 条 broken** |
| D2 | 回执内 7 处（4 md + 3 存量 md）+ 4 处 tsv 引用全部为带 `/` 的全路径 |
| D3 | 纪律：一笔 H15、只动 `CodeReview/**`、零产品码、未 push |

**注意**：跑 doc-links 必须用 `pwsh`，不要用 Windows PowerShell 5.1——
本机非 ASCII 路径在 5.1 下会走 CP936 把中文路径吞成乱码，继而输出假失败（本单踩过）。
