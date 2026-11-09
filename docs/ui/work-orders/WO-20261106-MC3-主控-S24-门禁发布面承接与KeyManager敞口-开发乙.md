# WO-20261106-MC3 §24｜门禁发布面承接与 master `SetInstance` 敞口｜开发乙

状态 **`ISSUED / 一次出件`**（W-1 载体已落地，其余与 W-1 同包送审；禁止中途再请审核）。编号段由主控本轮书面确认生效；
承接 `CodeReview/20261109-AUDIT-主控-MC3-S23让路裁定与飞行中态独立复核.md` §5，
以及 `TRANSFER-20261109-S23-A2-01`。

**收件人（主控本轮指定）**：开发乙 / **S22 主通道**（S23 唯一写入者，提交 `745a1133` / `83342ada`）。
**s22-d7 通道继续只读冻结**；`.tmp/mc3-s20` / `.tmp/mc3-s20b` 继续只读。
产品树：`D:/_Progs/02Business/DeepBase/.tmp/s20-r2` @ `7ecaec44`（父 `81147345`，4 件已入库，dirty=0）。`81147345` 是 12:44 时点读数。
生产 **`NO-GO` 维持**；真实凭据、人机门禁边界不变。**本单为产品干预线，须显式登记，不得记作纯内部优化。**

---

## §24.0-U 解锁（主控 2026-11-09）

S23 验收已出：`CodeReview/20261109-AUDIT-主控-MC3-S23验收结论.md`。合并路径与时刻如下，本单据此生效。

- **路径**：不合并 master，不强推 `wo/WO-20261106-MC3-s21-rebased`（停在 `70ed1154`）。先把产品树 4 件 WIP（3 个测试 `.pas` + `check_build.js`）提交到 `.tmp/s20-r2` 的**新提交**（父为 `81147345`），再 **加性** fetch 到主仓 `refs/audit/mc3-s24-gate`。`81147345` 历史不改写。
- **时刻**：本段写入即开工。master 合入时刻 **不定**，生产保持 `NO-GO`。

## §24.0 状态门（先读，硬约束）

1. 前置已由 §24.0-U 满足（S23 验收 + 合并路径与时刻）。本单生效，可以开工。不得合入 master。
2. 本单**不是** S23 的下游返修单，也不是改派：S23 唯一写入者身份与 A-9 冻结条款一字不变；
   在 S23 收尾期间不得并行执行本单任何一项。
3. **合入 master 属发布决策，本单不越线**：只要求在隔离候选树 / 加性载体上给出修复与证据，
   不要求也不得合入 master、不得强推既有 ref。
4. 主控不代写业务代码；通道不得自报 PASS，验收由主控独立复算。

---

## §24.1 背景与三处未闭合（实测锚点，禁止照抄自报）

| 面 | 实测 | 缺口 |
|---|---|---|
| master `e498a893` 门禁 | `09_工程脚本/build-gate/check_build.js` **771 行 / `65070d1c`**，`:675` 恒 `-DDEBUG`，全门禁目录 `-DRELEASE` **0 命中**，**无资源计数面** | §22.7 红条件未进发布面 |
| `70ed1154`（S21 既定交付候选） | **1073 行 / `7609995d`**，`resPlaceholder > 0` **仅日志不判红**；以 `{$IFDEF DEBUG}` 包住测试缝 | 同上 |
| 产品树 `81147345` | 原 **1096 行 / `44f4a726`**；S23 A-2 告警失真修正后 **1107 行 / `4596b56d`**，`:257`+`:284` 真判红 `failed > 0 ∨ resPlaceholder > 0` | **修复只在产品树**，master 与 `70ed1154` 均未获得 |
| master `Core/DeepBase.KeyManager.pas` | blob `4ff65ef2c389e5902d06b01dd49b622c78b53a9f`；全文 `IFDEF/IFNDEF/InstallInstance/FInstanceInstalled/IsInstalled/RequireAbsoluteStorePath/EnsureUnlocked` **0 命中**；`SetInstance` 声明 `:226` public、实现 `:914–924` 仅加锁**无守卫**、另有 `:289` 现存调用 | **P0 安全洞：无守卫的全局密钥源替换入口** |
| lineage | 主仓 `wo/WO-20261106-MC3-s21-rebased` 顶端 = **`70ed1154`（另一 lineage）** | **禁止强推覆盖**；只能加性 fetch 新 ref / `git bundle` + `bundle verify` |

三条未闭合项：`DEBT-20261109-S23-A2-001`（P1/OPEN 未进发布面）、
`DEBT-20261109-S23-A6-001`（P0 安全洞/产品干预，`发布面前置（未闭合）`）、
S23 报告 §8 `[OPEN] master 与 70ed1154 的 §22.7 / KeyManager 敞口未闭合`。

**适用面限定**：S22 W-4「Release 缺符号」判词**仅适用于候选树 `70ed1154` / `81147345`**，
在 master 不成立；不得把 A-6 降格为「S23 债候选」或「DEBUG 面残留」。

---

## §24.2 交付项（拿到就能开工）

### W-1 §22.7 红条件落发布门禁候选（P1）

1. 把 `failed > 0 ∨ resPlaceholder > 0` 真判红 + `primeTrackedProjectRes` 资源链 +
   A-2 告警失真修正，一并落到**发布门禁候选**，并**书面提出合并路径与时刻**（由主控裁定，本单不自行拍板）。
2. 告警失真修法维持：不再按 `basename(dpr,'.dpr') + '.rc'` 猜 `DeepPublisher.rc`，改为向 git 索引
   查该目录真实 tracked `*.rc` 并逐件点名；负向样本只在 `.tmp/` 跑。
3. F3 载体：**加性**收口 —— fetch 产品树分支到主仓新专用 ref，或出 `git bundle`（base `70ed1154`）
   + `bundle verify`；自述 SHA 须 `git branch -a --contains` 非空；载体 sha256 锚进
   `ci-logs/WO-20261106-MC3/s24/` 受控证据并附复现配方。**禁止强推覆盖 `wo/…-s21-rebased`**。
4. 三版门禁逐件给出：绝对路径 / 行数 / sha256 / `:675` 编译定义 / `-DRELEASE` 命中数，
   差异矩阵写进报告。

### W-2 master `SetInstance` 无守卫敞口（P0，安全属性）

1. 在**隔离候选树**给出守卫方案并跑正反例：`SetInstance` 须在授权前 fail-closed，
   不得允许任意调用替换全局密钥源；合法初始化路径不受影响。
2. 决定性证据（缺一不可）：
   - 负向：非授权调用 `SetInstance` 被拒，且 `FInstance` 未被替换（给运行期原文）；
   - 正向：既有 `:289` 调用链与全部 `KeyManager` 相关夹具仍通过；
   - **RELEASE 面**：`-DRELEASE` 编译下测试缝符号 / DCU **0 命中**（给编译 EXIT 与符号扫描原文）；
   - master `:226` public 声明面收窄或加守卫前后 diff 原件。
3. **产品干预显式登记**：在 `docs/debt.md` 追加新条（只加不改，不改历史段），
   写明「P0 安全洞 / 产品干预 / 发布面前置」；**不要求、不得合入 master**。
4. 禁止为兼容保留缺陷：禁加兼容层 / 开关 / fallback；`Covers()` 类授权空 Scope 必须 fail-closed。

### W-3 敞口面联合评估与出件（P0）

1. 给 master / `70ed1154` / `81147345` 三版门禁 + KeyManager 敞口的**联合差异矩阵**，
   逐件点名归属，禁止用「同型缺陷」一句话带过。
2. 证据全部落 `D:/_Progs/02Business/DeepBase/ci-logs/WO-20261106-MC3/s24/`：
   真实 EXIT、XML/log 原件、起止时刻、EXE/XML/补丁 sha256、负向与正向样本成对。
3. 出送审报告到 `D:/_Progs/02Business/DeepBase/CodeReview/20261109-WO-20261106-MC3-开发乙-S24-请求审核报告.md`
   （编号日期按实际出件日），结论写 `REQUEST_RULING`，**不自报 PASS**。

---

## §24.3 决定性判据（验收由主控独立复算，通道不得自报）

```
[判据 1] 三版门禁逐件实测齐备；发布面候选确获 failed>0 ∨ resPlaceholder>0 真判红 + 资源链；
         合并路径与时刻由主控书面确认（未确认 ⇒ 本项 NOT ESTABLISHED）
[判据 2] 负向样本 EXIT=1 且点名真实 Tools/UniPublisher/UniPublisher.rc；正向 EXIT=0；
         .rc 原位 sha256 前后一致
[判据 3] SetInstance 非授权调用被拒 + FInstance 未替换（运行期原文）；既有 :289 调用链不受影响；
         -DRELEASE 编译 EXIT=0 且测试缝符号/DCU 0 命中
[判据 4] F3：新增 ref / bundle 经 bundle verify = is okay；自述 SHA 的 branch -a --contains 非空；
         载体 sha256 锚进 s24 证据
[判据 5] 43 件受控子集 = 1805d2b0163d4225… / +279−71；四常量逐字节不变；
         git commit --only 显式 pathspec，前后各核 git diff --cached --name-only
[判据 6] 产品干预已登记；未合入 master；生产 NO-GO 维持
```

任一判据不成立 ⇒ 不得写总体「通过」，不得新增「预期红」桶。

---

## §24.4 不做 / 不得越线

- **不解冻** s22-d7 与第三仓；不改 43 件受控面与第 44 件 `docs/debt.md` 的历史段（只追加新条）；
  不改四常量、不改 `.gitignore`、不改 `noise-baseline.json`、不新增 skip 目录。
- 红条件本身**不回改**、不引入 `RES_BROKEN` 兼容态；**禁写**「门禁已修」「全库资源链收口」
  「§22.7 已 PASS 即已交付」；不得把 `5325/37` 或 `5415` 写成新基准 / 稳定线 / 已知可接受红线。
- 不修 48 例既有非绿；不做 Q10 / Gate6 / 口令清零 / 异体校验器 / GUI init-store；不读真实凭据；
  不动既有 `Assert.` 行；不放宽三断言反例。
- 不代写主控工单、不自任其他承接人；不冒认他通道 WIP。
- 禁止 `checkout --` / `restore` / `clean` / `reset --hard` 处置非本工单改动。

---

## §24.5 证据要求

每条结论须附**绝对路径 + sha256 + EXIT + 时刻 + 原件**；受控状态（`git ls-files` / blob==worktree /
`branch -a --contains`）必须实测，禁止以自报代替。负向样本必须与正向样本成对出现，
且负向样本只在 `.tmp/` 跑。报告不得只给源码 diff 而无运行期原文。

---

## §24.6 一次收口（主控 2026-11-09 15:1x；减少审核轮次）

本段是现行派工入口。不新开 S25，不建第三份判词，不改 `7b4742f3` 已入库判词的历史正文。

### 已裁定，禁止再送来问

1. 判词 2（`CodeReview/20261109-AUDIT-主控-MC3-S23-A8六行独立复算与S24解锁复核.md`）§2.4 / §2.5 保持 **15:02 历史留证**。其中「三件未入库」「原命令得 45 件」不代表当前态。当前态以验收件 §勘误与 15:11 复算为准：排除 `docs/debt.md` 后 43 件 / `1805d2b0…` / `+279−71`。**不另做订正提交。**
2. **合并路径与时刻已经确认**，判据 1 的「未确认 ⇒ NOT ESTABLISHED」就此关闭：
   - 发布门禁候选 = `refs/audit/mc3-s24-gate`，现为 `7ecaec44`，后续只允许在其上加新提交再加性 fetch 到**同一 ref 的快进**（父必须仍能 `--contains 81147345`）。
   - `wo/WO-20261106-MC3-s21-rebased` 停在 `70ed1154`，禁止强推。
   - master 合入时刻 **不定**。生产 **NO-GO**。本单不得合 master。
3. 已落地、写进终稿即可，**不必为送审重做**：产品树 `7ecaec44`（父 `81147345`，dirty=0）、`s24-f3-carrier.bundle`、`s24-w1-sample-exits.txt` 的 `R0=0 / R1=1 / R2=0`。只有再改 `check_build.js` 时才重跑这对样本。

### 终稿只许一份

一次提交、一份报告：`CodeReview/20261109-WO-20261106-MC3-开发乙-S24-请求审核报告.md`。结论写 `REQUEST_RULING`。禁止 W-1、W-2 分开送审。

终稿必须同时带上：

| 块 | 内容 |
|---|---|
| A | 三版门禁矩阵：master `556b9ebd` 之后的当前 HEAD、`70ed1154`、候选 `7ecaec44` 或其子提交。每版写绝对路径、行数、sha256、`:675` 编译定义、`-DRELEASE` 命中数 |
| B | 候选上 `SetInstance` 守卫：负向运行期原文（调用被拒且 `FInstance` 未替换）、`:289` 正向、`-DRELEASE` 下测试缝符号/DCU 0 命中。改动只在候选树，不进 master |
| C | `docs/debt.md` 只追加产品干预条，不改历史段 |
| D | 守恒：`git diff --name-only` 排除 `docs/debt.md` 后 = 43 / `1805d2b0…` / `+279−71`；staged=0；worktree=16；四常量不变。本段入库后用这条命令，不要再减「在飞工单」 |

做不到的块写 `NOT_VERIFIED` 并列出缺的原件。禁止用总体「通过」盖住缺块。禁止写「门禁已修」「全库资源链收口」。

---

### §24.6-B 大工单（W-1 / W-2 / W-3 合并一次出件）

- 归属：主控 2026-11-09 15:2x 追加。**本段是工作树 WIP（` M`），本轮不补提交**；不新开 S25，不改 §24.6 已入库正文，不建第三份判词。
  - **主控 22:18 收编补注**：本段已由主控 H15 原子提交入库（不再是在飞 WIP），使派工入口不悬空；正文 B-1..B-5 一字不改，作为历史留证。残余项（判据 3 覆盖面收口、F3 载体补齐、勘误与可复跑性）由 `WO-20261106-MC3-主控-S25-KM夹具全覆盖与F3载体补齐-开发乙.md` 承接；S24 判词见 `CodeReview/20261109-AUDIT-主控-MC3-S24验收结论与S25派单.md`（`ACCEPTED_WITH_OPEN`）。
- **收件人：开发乙 / S22 主通道（唯一写入者）**。s22-d7 通道与 `.tmp/mc3-s20` / `.tmp/mc3-s20b` 维持只读冻结。
- **一次出件（硬约束）**：W-1 / W-2 / W-3 **禁止分开送审、禁止分批 REQUEST_RULING**。只允许一份终稿、一次冻结快照、一次送审。W-3 不是独立送审件，只是终稿里的出件段。
- 终稿路径：`D:/_Progs/02Business/DeepBase/CodeReview/20261109-WO-20261106-MC3-开发乙-S24-请求审核报告.md`（编号日期按实际出件日），结论写 `REQUEST_RULING`，**通道不自报 PASS**，验收由主控独立复算。
- 证据落点：`D:/_Progs/02Business/DeepBase/ci-logs/WO-20261106-MC3/s24/`；每条结论附绝对路径 + sha256 + EXIT + 起止时刻 + 原件。

#### B-1 已钉死，写进终稿即可，禁止再送来问、禁止为送审重做

| 锚点 | 15:26 主控实测值 | 终稿处置 |
|---|---|---|
| 发布门禁候选 | `refs/audit/mc3-s24-gate = 7ecaec44ce78f5a02f2f11c815afd51b06eac44e`，父 `81147345`，产品树 `.tmp/s20-r2` dirty=0 | **只允许在该 ref 上加新提交再加性快进**；父须仍满足 `git branch -a --contains 81147345` 非空。不得改写 `81147345` 历史 |
| F3 载体 | `s24-f3-carrier.bundle` 319929 B / sha256 `3f4b30896e2b81f3a95de07aa5f1f632090e0c9826a23d3bcca0ddaa6a5e1846`；`git bundle verify = is okay`，含 ref `7ecaec44` | 直接引用原件，不出第二套载体 |
| W-1 三样本 | `s24-w1-sample-exits.txt`：**`R0_EXIT=0` / `R1_EXIT=1` / `R2_EXIT=0`**；R1 负向点名 `Tools/UniPublisher/UniPublisher.rc`（`RES_PLACEHOLDER=1`），R0/R2 `RES_SOURCE=rc`、`RES_PLACEHOLDER=0`、`.res` sha256 `281e6e83…` | 写入终稿即可，**不重做**；候选 `check_build.js` 15:26 复算仍 1107 行 / `4596b56d…` 未变 |
| 禁止强推 | `wo/WO-20261106-MC3-s21-rebased = 70ed1154`（另一 lineage） | 一字不改，禁止 force |
| 合入面 | master 合入时刻 **不定**；`branch -a --contains 7ecaec44` 仅 `audit/mc3-s24-gate`；生产 **NO-GO** | 本单不合 master、不申请合入 |

**唯一重跑条件**：只有再改 `09_工程脚本/build-gate/check_build.js` 时，才重跑 R0/R1/R2、重钉载体 SHA、重出三版门禁矩阵；未改则上述读数直接引用。

#### B-2 终稿同包交付（缺一即 `NOT_VERIFIED`，不得用总体「通过」盖住）

| 块 | 必须同包给出的内容 |
|---|---|
| **A 三版门禁矩阵** | master 当前 HEAD（`e3af4f9f` 或其后续）、`70ed1154`、候选 `7ecaec44` 或其快进子提交，**逐版**写绝对路径 / 行数 / sha256 / `:675` 编译定义 / `-DRELEASE` 命中数 / `failed>0 ∨ resPlaceholder>0` 真判红是否具备。基线（15:26 实测）：master 771 行 / `65070d1c` / 恒 `-DDEBUG` / `-DRELEASE` 0 命中 / **无资源计数面**；`70ed1154` 1073 行 / `7609995d` / `resPlaceholder>0` **仅日志不判红**；候选 1107 行 / `4596b56d` / `:275`+`:295` 真判红 + `primeTrackedProjectRes`。**必须逐版点名 master 与 `70ed1154` 仍未获得真判红**，不得用「同型缺陷」一句带过，不得含糊成「发布面已获得」 |
| **B 候选树 `SetInstance` 守卫** | 守卫方案与 diff 原件 + **负向运行期原文**（非授权调用被拒且 `FInstance` 未被替换）+ `:289` 既有调用链正向 + `-DRELEASE` 编译 `EXIT=0` 且测试缝符号 / DCU **0 命中**。改动只在候选树，**不进 master**；禁加兼容层 / 开关 / fallback，`Covers()` 类授权空 Scope 必须 fail-closed |
| **C `docs/debt.md`** | **只追加**产品干预条（P0 安全洞 / 产品干预 / 发布面前置），不改任何历史段。当前 166 行、末条 `DEBT-20261109-S23-A6-001` @`:150`；新条只能追加在文件尾。A-2 / A-6 两条既有债条状态不得改写 |
| **D 守恒与 F3** | `staged=0`；`worktree=16`；四常量逐字节不变；43 件受控子集 `1805d2b0…` / `+279−71`（命令见 B-3）；`refs/audit/mc3-s24-gate` 快进前后 `bundle verify = is okay`、载体 sha256 锚进 s24 证据；`git commit --only` 显式 pathspec，前后各核 `git diff --cached --name-only` |

#### B-3 守恒命令（本段 WIP 期间「暂时再排除这一件工单 diff」）

本段追加后 S24 工单重新成为 ` M`，动态「全量 diff 减 1 件」口径**再次**被撑大（12:34 两件在飞工单之后第二次）。入库前必须用下面的临时口径，入库后恢复 §24.6 D 块的简单口径：

```bash
# 【当前】§24.6-B 未提交期间：排除第 44 件 + 本件在飞工单
git -c core.quotepath=false diff --name-only \
  | grep -v '^docs/debt.md$' \
  | grep -v '^docs/ui/work-orders/WO-20261106-MC3-主控-S24-' \
  | LC_ALL=C sort | sha256sum            # 期望 43 件 / 1805d2b0163d4225…
git diff --numstat | grep -v 'docs/debt.md$' | grep -v 'WO-20261106-MC3-主控-S24-' \
  | awk '{a+=$1;d+=$2} END{print a,d}'   # 期望 279 71

# 【本段入库后】恢复简单口径，不要再减「在飞工单」
git -c core.quotepath=false diff --name-only | grep -v '^docs/debt.md$' | LC_ALL=C sort | sha256sum
```

**口径是条件性的，不是恒定二选一**（与 `20261109-AUDIT-主控-MC3-S23验收终态独立复核与重复投递处置.md` §2 自纠 2 一致）：12:20 简单口径成立 → 12:34 两件在飞工单使其失效（45 件 / `d5a85c67…`）→ 15:09 `7b4742f3` 入库后回落 44、恢复简单口径 → 15:2x 本段 WIP 再次失效 → 本段入库后再次恢复。**43 件受控子集本体始终 `1805d2b0…` / `+279−71`，守恒从未被破坏。**

#### B-4 零信任披露（不静默修复）

1. §24.6 **已由 `e3af4f9f` @15:25:28 入库**；「工作树未提交」只指本段 B 追加，不是整节未交付。15:19 复核件 §3.5 记「§24.6 仍 ` M` 未生效」属其自身时点读数，已闭合。
2. 主树 HEAD 已由 `7b4742f3` → **`e3af4f9f`**；A 块「master 当前 HEAD」须填实际值，不得照抄 `556b9ebd` 或 `7b4742f3`。
3. 主树 `Tools/UniPublisher/` tracked **无任何 `.rc`**，候选树才有 `Tools/UniPublisher/UniPublisher.rc`。R1 负向样本在隔离 detach 树上跑，主树缺 `.rc` 是既定事实、不是本单缺陷；不得据此写「主树资源链缺失待修」。
4. `s24/` 8 件证据仍 `??`、无 S24 送审报告 ⇒ 物不回退、不抹除、不代交，由唯一写入者随终稿按显式 pathspec 入库。

#### B-5 不做 / 判词边界

- 沿用 §24.4 / §24.5 全部约束：不解冻第三仓、不改 43 件受控面与 `docs/debt.md` 历史段、不改四常量 / `.gitignore` / `noise-baseline.json`、不新增 skip、不动既有 `Assert.` 行、不放宽三断言反例、不读真实凭据。
- 红条件不回改、不引入 `RES_BROKEN` 兼容态；**禁写**「门禁已修」「全库资源链收口」「§22.7 已 PASS 即已交付」「总体通过」；不得把 `5325/37` 或 `5415` 写成新基准 / 稳定线 / 已知可接受红线；不得新增「预期红」桶。
- 做不到的块写 `NOT_VERIFIED` 并列出缺的原件。禁止 `checkout --` / `restore` / `clean` / `reset --hard` 处置非本单改动。
- 验收：终稿冻结提交后，主控按 §24.3 六判据 + §24.6 A–D + 本段 B-2 独立复算；判「未过 / 还有下一步」当场落 RE-OPEN 段或新单并提交。

