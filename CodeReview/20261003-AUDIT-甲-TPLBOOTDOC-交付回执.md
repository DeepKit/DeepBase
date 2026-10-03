# `WO-20261003-MC-甲-TPLBOOTDOC` 交付回执

**单号**：`WO-20261003-MC-甲-TPLBOOTDOC`（P3 · README 失效引用与虚假声称修订）
**执行**：开发 AI 甲　**日期**：2026-10-03
**工作树**：`D:\_ProgData\DeepBase-1003\wt-tplbootdoc`（隔离）　**分支**：`wo/tplbootdoc`　**基线**：`7e2531d`
**结论**：判据 1–6 全部达成，判据 7 全项达成。一笔 H15 原子提交，**未 push**。

---

## 一、F1–F5 独立复算（非照抄，逐条亲跑）

完整命令与输出见 `CodeReview/20261003-AUDIT-甲-TPLBOOTDOC-证据/03-F1-F5独立复算.md`。

| # | 主控所述 | 本单复算 | 差异 |
| --- | --- | --- | --- |
| **F1** | 文件已不在库 | ✅ **成立**。`git ls-files --error-unmatch` → `error: pathspec ... did not match any file(s) known to git`，`EXIT=1`；`Test-Path Examples/Templates/Common` → `False`（`Common` 目录整体已随删除消失） | 无 |
| **F2** | README L4、L7–11 引用该文件 | ✅ **成立，但命中行比主控列的窄**。`git grep -n` 实测只命中 **L4、L7** 两行；L8–L11 是三条「默认策略」条目（`EnablePolicyDrivenSilentUpdate`/`SilentInstallPollIntervalMs`/`AutoTriggerExitInstall`），不含该文件名 | **订正**：主控「7–11 行」是区段圈选，`AutoUpdateBootstrap` 字符串命中数为 **2** |
| **F3** | 「已默认接入」声称本身不成立 | ✅ **成立**。①`StartTemplateAutoUpdate`/`StopTemplateAutoUpdate` 全仓 `git grep` 仅命中 3 个 `.md`（TPLBOOT 回执 / 台账 / 本工单），**零代码命中**；②三 `.dpr` 的 `uses` 段逐条读出（CRUDApp L7、DataAnalyzer L7、DocManager L3），**均不含** `Template.AutoUpdateBootstrap`，也不含任何 `DeepBase.VCL.AutoUpdater`；③**补充实测**：`TAutoUpdater` 全仓消费方只有 `DeepBaseVCL.dpk:30`、`DeepBaseVCL.dproj:171`、`VCL/DeepBase.VCL.Controls.pas:22,43` —— 模板工程连组件都没放 | 无（另补 ③ 一项更强证据） |
| **F4** | gate 基线残留 2 条 | ✅ **成立**。`pas_encoding_baseline.json:75`、`eol_baseline.json:108` 逐行确认 | 无。本单**未触碰**（禁动区） |
| **F5** | 还原清单该条随对象删除作废 | ✅ **成立**。`CodeReview/20260924-AUDIT-主控-乱码还原/还原清单.md:27-29` 为对象级条目（L6/L58 两条），对象已删 ⇒ 该条作废 | 无。本单**未触碰**（禁动区） |

**新增发现（主控未列，本单顺手修掉）**：`Examples/Templates/README.md` 本身是**双重编码损坏**件——UTF-8 BOM + GBK 内容字节，809 字节含 **12 处 U+FFFD**（不可恢复字符丢失），「模板工程说明」里的中文改写前本就是乱码。本次整篇重写时一并落成干净 UTF-8（`U+FFFD=0`、无 BOM、LF）。

---

## 二、改动清单（授权面内）

| 文件 | 性质 |
| --- | --- |
| `Examples/Templates/README.md` | **整篇重写**（809 B / 15 行 → 2508 B / 44 行） |
| `CodeReview/20261003-AUDIT-甲-TPLBOOTDOC-证据/01-全仓清查清单.md` | 新增（判据 4 清查） |
| `CodeReview/20261003-AUDIT-甲-TPLBOOTDOC-证据/02-TAutoUpdater实测属性取证.md` | 新增（判据 3 取证） |
| `CodeReview/20261003-AUDIT-甲-TPLBOOTDOC-证据/03-F1-F5独立复算.md` | 新增（判据 F1–F5） |
| `CodeReview/20261003-AUDIT-甲-TPLBOOTDOC-交付回执.md` | 新增（本件） |

`09_工程脚本/**`、`Scripts/**`、`VCL/**`、`Tests/**`、`Core/**`、`Features/**`、`contracts/**`、`noise-baseline.json`、`CodeReview/20260924-AUDIT-主控-乱码还原/**` —— **零改动**。

---

## 三、改动前后片段对照

### 3.1 虚假声称（判据 2）

**前**（L3-L4）。原文件是 UTF-8 BOM + GBK 内容字节的双重编码件，本节按 GBK 字节解码还原可读部分；`<U+FFFD>` 处是**原文件里已不可恢复的字符丢失**（全文共 12 处），不是本次引入的：

```
本目录下<U+FFFD>?VCL 模板项目（`CRUDApp` / `DataAnalyzer` / `DocManager`）已默认接入
`Template.AutoUpdateBootstrap`，并启用 DeepBase 策略化静默更新编排<U+FFFD>?
```

**后**（L3-L6）：

```
本目录下为 VCL 模板项目：`CRUDApp` / `DataAnalyzer` / `DocManager`。

模板工程**不含**任何自动更新接线：三个 `.dpr` 的 `uses` 段与各自窗体/单元均不引用
自动更新单元。需要自动更新的宿主须自行接入，方式见下节。
```

### 3.2 失效引用（判据 1）

**前**（L7）：

```
- 自动更新入口：`Examples/Templates/Common/Template.AutoUpdateBootstrap.pas`
```

**后**（L40-L44，整节改写为「已移除」说明 + 指针，**不再出现该完整路径**）：

```
## 已移除

模板级自动更新引导单元 `Template.AutoUpdateBootstrap.pas` 已删除（裁决理由为零消费方 + 不可编译）。
本文档此前的自动更新入口说明与「默认策略」一节，均随该删除一并作废。
删除裁决与取证见 `CodeReview/20261003-AUDIT-甲-TPLBOOT-证据/TPLBOOT-交付回执.md`。
```

> 只保留**裸文件名**（无目录分隔符）——这是 `Scripts/check_doc_links.ps1` 对裸 `.pas` 名显式 `continue` 的既有形态（见判据 5）。正文不再出现任何指向已删文件的可解析相对路径。

### 3.3 6 个不存在属性的清除（判据 2）

**前**（L8-L11，「默认策略」整节）：

```
- 默认策略<U+FFFD>?  - `EnablePolicyDrivenSilentUpdate = True`
  - `SilentInstallPollIntervalMs = 30000`
  - `AutoTriggerExitInstall = True`
- <U+FFFD>?`installPolicy.mode = onExit/whenIdle`，会<U+FFFD>?staged 下载，再在安全窗口安装<U+FFFD>?
```

**后**：**整节删除**，README 中这 3 个属性名的命中数由 3 降为 **0**。
`installPolicy.mode` 亦随之从 README 消失。

> **一处口径澄清（避免把话说满）**：`installPolicy` 并非全仓不存在——它是**远端版本清单 JSON 的键**，由内层更新层解析：`Features/DeepBase.AutoUpdate.pas:305-325`（另 `Features/DeepBase.Updater.pas:664`），解析后写入 `TUpdateInfo.InstallPolicy`（`mode` / `allowSilent` / `backgroundDownload` / `idleWindowMinutes` / `forceRestart`）。它**不是** `TAutoUpdater` 的属性、也不是 `Config` 键，宿主无法在本地设置它 ⇒ 旧 README 把它和三个不存在的属性并列写在「默认策略」下，是把**远端清单契约**与**客户端可配项**混为一谈。删除该节后 README 不再暗示宿主能在本地配它。

**改写后阴性对照**：

```
git grep -c -E "EnablePolicyDrivenSilentUpdate|SilentInstallPollIntervalMs|AutoTriggerExitInstall|SilentInstallMainExePath|ShowDialogOnUpdate|Channel" -- Examples/Templates/README.md
EXIT=1   （零命中）
```

### 3.4 接线说明补位（判据 3）

**前**：无任何接线说明（原文只指向已删文件）。

**后**（L8-L32）新增三块，属性名**全部**取自 `VCL/DeepBase.VCL.AutoUpdater.pas` 实测：

| 成员 | 可见性 | 取证行号 |
| --- | --- | --- |
| `UpdateUrl: string` | published | `:43` |
| `CurrentVersion: string` | published | `:45` |
| `AutoCheck: Boolean`（`default True`） | published | `:47` |
| `Execute` | public | `:39` / `:82` |

并附「接入步骤」4 步 + 「行为约束」4 条，每条都在该单元里有对应行号（`:56-59`、`:72-79`、`:82-85`、`:96-97`、`:99-100`、`:103-106`、`:109-117`）。

### 3.5 顺手订正的第二处虚假声称（超出工单点名的 1 处）

**前**（L14）：「`App.Version`：当前应用版本（如 `1.2.3`）」——暗示该配置键参与自动更新。

**实测反证**：`TAutoUpdater` 全单元**只有一处** `GetConfig`（`:97`），只取 `App.UpdateUrl`；版本号只来自 `CurrentVersion` 属性，留空按 `'0.0.0'`（`:103-106`）。全仓 `App.Version` 的另一处在 `DeepBaseRun/CtrlMain.pas:123,170`，是 `DeepBaseRun` 自己的通用配置项枚举，与自动更新链路无关。

**后**（L34-L38）改为否定式陈述：

```
## 配置约定

自动更新只从配置读取 `App.UpdateUrl` 这一个键（见上）。

`App.Version` **不参与**自动更新：比较用的版本号只来自 `CurrentVersion` 属性，未设时组件内部按 `'0.0.0'` 处理。
```

---

## 四、判据逐条读数

| # | 判据 | 达成标准 | 本单读数 | 结论 |
| --- | --- | --- | --- | --- |
| 1 | README 引用订正 | 引用全移除或改「已移除」，不留断链 | 失效路径 `Examples/Templates/Common/Template.AutoUpdateBootstrap.pas` 在 README 中出现次数 **3 → 0**；仅存裸文件名 + 指向 TPLBOOT 回执的指针 | ✅ |
| 2 | 虚假声称订正 | 「已默认接入」等逐条改掉 | 「已默认接入」**1 → 0**；「默认策略」整节删除；`EnablePolicyDrivenSilentUpdate`/`SilentInstallPollIntervalMs`/`AutoTriggerExitInstall` 各 **1 → 0**；附带订正 `App.Version` 1 处。改写后 README 对 `已默认接入\|已接入\|开箱即用\|零配置` 的 `git grep` 命中数 = **0**（唯一残留的「默认策略」是 L43 对**旧文档小节名**的作废声明，非声称） | ✅ |
| 3 | 接线说明补位 | 指向 `VCL/DeepBase.VCL.AutoUpdater.pas`，只写实测存在的属性 | 3 个 published 属性 + 1 个 public 方法，与源码 `:39/:43/:45/:47` 逐字一致；6 个禁写属性 `git grep` 零命中（`Channel` 亦零命中） | ✅ |
| 4 | 全仓清查 | `*.md` 全扫，列清单逐条处置 | 7 条探针，37 个引用文件已分类；**11 个 `*.md` 文件逐条处置表** + **10 条虚假措辞逐条核对表** + 4 项额外核对（E-1～E-4）。授权面内命中 **1** 处（已处置）；面外 **3** 项登记上交（O-1～O-3）。详见 `01-全仓清查清单.md` | ✅ |
| 5 | doc-links | 新引入断链 **0** | **前**：`EXIT=1`，断链 1 条（`Examples/Templates/Common/Template.AutoUpdateBootstrap.pas`）。**后**：`EXIT=0`，`Document references OK: Examples/Templates/README.md`。**新引入断链 = 0** | ✅ |
| 6 | 基线零擅动 | `git diff --stat -- 09_工程脚本/` 为空 | **空**（该命令输出为空字符串） | ✅ |
| 7 | 四门 + 纪律 | 四门 EXIT=0；一笔 H15；禁 push；台账状态槽不改 | 见 §五 | ✅ |

### 判据 5 的诚实附注（不属于判据 5 范围，但如实报）

判据 5 的对象是改后的 `Examples/Templates/README.md`，读数 `EXIT=0`。

本单新增的两件**审计/取证**文档里仍有指向已删路径的引用，这是**故意**的——它们是「某文件被删除」这一事实的凭证，不是导航链接：

| 文件 | doc-links 读数 | 剩余条目 |
| --- | --- | --- |
| `02-TAutoUpdater实测属性取证.md` | `EXIT=0` | — |
| `01-全仓清查清单.md` | `EXIT=1` | 2 条，**全部**是 P1 取证命令里对已删路径的字面引用 |
| `03-F1-F5独立复算.md` | `EXIT=1` | 1 条，F1 取证命令里对已删路径的字面引用 |

已对这 3 件**逐条清理**过 4 处**真正的**假路径（我自己写文件时用的省略号 `WO-...-TPLBOOTDOC-...md`、`CodeReview/…-TPLBOOT-证据/…` 等），全部改成完整真实相对路径。剩余条目**没有**为转绿而删——checker 无法区分「该存在」与「被记载为已删除」，按工单明令**未改 checker**。

---

## 五、四门读数

| 门 | 命令 | 改前 | 改后 |
| --- | --- | --- | --- |
| eol | `node .\09_工程脚本\eol-gate\check_eol.js --root .` | `EXIT=0` | **`EXIT=0`** |
| encoding | `node .\09_工程脚本\encoding-gate\check_pas_encoding.js --root .` | `EXIT=0` | **`EXIT=0`** |
| mojibake | `node .\09_工程脚本\mojibake-gate\check_mojibake.js --root .` | `EXIT=0` | **`EXIT=0`** |
| evidence-encoding | `node .\09_工程脚本\evidence-encoding-gate\check_evidence_encoding.js --root .` | `EXIT=0` | **`EXIT=0`** |

doc-links：`EXIT=1` → **`EXIT=0`**（见 §四 判据 5）。

判据 6：`git diff --stat -- 09_工程脚本/` → **空**。

字节级自查：`Examples/Templates/README.md` = 2508 B、`U+FFFD=0`、BOM 无、`LF=44 / CRLF=0`（`.md` 需 LF，与仓内 `00-主控派单总表.md`、`TPLBOOT-交付回执.md` 约定一致）。

---

## 六、纪律

| 项 | 状态 |
| --- | --- |
| 提交形态 | **一笔 H15 原子提交**，显式 pathspec（见 §七） |
| push | **未 push**（`git log origin/wo/tplbootdoc..HEAD` 无远程推进；本单全程只在隔离树 `wt-tplbootdoc` 内作业） |
| 台账状态槽 | **未改**。`docs/ui/work-orders/00-主控派单总表.md` 零改动（`git diff --stat` 无该路径） |
| 主工作树 | **未触碰** `D:\_Progs\02Business\DeepBase`，未触碰其他隔离树 |
| 禁动区 | 零改动（含只读 `VCL/DeepBase.VCL.AutoUpdater.pas`，一个字节未改） |
| 「明令禁止」自查 | ① **未**恢复 `Template.AutoUpdateBootstrap.pas`；② README 中 6 个禁写属性（含 `Channel`）`git grep` 零命中；③ README 中「已默认接入/已接入/开箱即用/零配置」`git grep` 零命中 |

---

## 七、提交

| 项 | 值 |
| --- | --- |
| 分支 | `wo/tplbootdoc` |
| 父提交 | `7e2531d`（= 本单开工基线） |
| 提交标题 | `docs(Examples/Templates): 移除已删自动更新引导单元的失效引用与「已默认接入」虚假声称` |
| pathspec | `Examples/Templates/README.md`、`CodeReview/20261003-AUDIT-甲-TPLBOOTDOC-交付回执.md`、`CodeReview/20261003-AUDIT-甲-TPLBOOTDOC-证据/01-全仓清查清单.md`、`…/02-TAutoUpdater实测属性取证.md`、`…/03-F1-F5独立复算.md` |
| 笔数 | **1**（`git rev-list --count 7e2531d..HEAD` = 1） |
| 本单提交哈希 | **本文件在提交之内，无法包含自身哈希**（与 `CodeReview/20261003-AUDIT-甲-TPLBOOT-证据/TPLBOOT-交付回执.md` 同一约定：该回执亦未内嵌自身哈希）。取哈希命令：`git log -1 --format=%H 7e2531d..HEAD`。实际哈希随本单交付回报一并给出 |
| push | **未 push** |

---

## 八、上交主控的登记项（建议措辞）

| # | 事项 | 位置 | 建议 |
| --- | --- | --- | --- |
| O-1 | **UPDENDPOINT 活工单仍把已删文件写成「HEAD 不可编译」** | `docs/ui/work-orders/WO-20261003-MC-甲-UPDENDPOINT-独立下载域过更新端点门禁收口.md` 的 `G3`（`:103`）、`G4`（`:104`）、`D1`（`:154`） | 三处补时态订正：「该文件已于 `cf5da64` 删除，HEAD 不存在」，**不得**改动其裁决结论（Z2 若要成立须另造载体、不得恢复该文件） |
| O-2 | gate 基线 2 条指向已删路径的休眠条目 | `09_工程脚本/encoding-gate/pas_encoding_baseline.json:75`、`09_工程脚本/eol-gate/eol_baseline.json:108` | 工单 §四.1 已声明主控自办，本单只登记 |
| O-3 | 还原清单该条作废登记 | `CodeReview/20260924-AUDIT-主控-乱码还原/还原清单.md:27-29` | 工单 §四.2 划归 A3 范围，本单只登记 |
| O-4 | **台账 TPLBOOTDOC 行状态槽** | `docs/ui/work-orders/00-主控派单总表.md:106` | 建议措辞：`✅ 已验收` + 一句零信任复算摘要（`git ls-files --error-unmatch` EXIT=1；三个 `.dpr` `uses` 段逐条读出均不含该单元；README 断链 1→0；四门 EXIT=0；`09_工程脚本/**` 零改动）+ **一处对主控 F2 的订正**：命中行实为 L4、L7 两行，非 L4、L7–11 |

---

## 九、未核项（如实登记，不推测顶替）

| # | 未核项 | 原因 |
| --- | --- | --- |
| U-1 | `Examples/Phase1Demo/README.md` 声称 `TLogListView`「每 2s 自动刷新」 | 不属判据 4 点名的 4 个措辞，且超出本单授权面的问题域；未取证故未断言 |
| U-2 | `Examples/FullDemo/README.md` 声称的 7 组控件（`TLogListView`/`TMRUComboBox`/`TLicenseStatusPanel` 等）是否真实存在 | 同上 |
| U-3 | 其余 `Examples/**/*.md` 的编码损坏 | 本单只重写授权面内且被点名的 `Examples/Templates/README.md`；其余 14 件属 `WO-20260922-AUDIT-乙-P2` / `WO-20260922-AUDIT-甲-A3` 的编码还原域。实测：15 件 `Examples/**/*.md` 中 5 件仍含 U+FFFD（`FullDemo` 25、`MultiLanguageDemo` 5、`Templates/CRUDApp` 24、`Templates/ECommerceApp` 29、`Templates/RealtimeChatApp` 36），**本单未动**，已在此登记 |
| U-4 | 三个模板工程当前能否编译通过 | 本单是纯文档单，工单 §环境事实明写「不需要编译」；未取编译读数，不作任何「模板可编译/不可编译」的断言 |
| U-5 | `Examples/Templates/ECommerceApp` 与 `RealtimeChatApp` 的可构建性 | 二者目录下**无 `.dpr`**（各只有 2 个 `.pas` + `README.md`：`ECommerce.Entities.pas`/`ECommerce.Services.pas`、`Chat.Services.pas`/`Chat.Types.pas`）。其 README 未声称可编译，故未处置；仅登记供后续判断 |
