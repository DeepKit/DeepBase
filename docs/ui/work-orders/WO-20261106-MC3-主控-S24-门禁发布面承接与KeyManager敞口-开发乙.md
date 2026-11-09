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
