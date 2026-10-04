# WO-20261004-MC-甲-TAUTOLOGY 恒真断言收口（主控派单 · P1）

**单号**：`WO-20261004-MC-甲-TAUTOLOGY`
**派单**：主控（2026-10-04，由 `WO-20261004-MC-甲-CLASSG` **二轮**零信任验收结论 §三 当场派生）
**优先级**：**P1** —— 这是**类 G 与零断言两把现役尺子都量不到**的第四种形态，
纯假绿 27 站已确认在所有现役口径下完整漏过
**前置**：`CodeReview/20261004-AUDIT-主控-甲-CLASSG-二轮验收结论.md` §三

---

## 〇、纪律

1. 一笔或分批 H15 提交，message 带单号，显式 pathspec，选项在 `--` 前，**禁 push**。
2. 台账状态槽改写权归主控，本单只写回执。
3. **本单只改测试夹具，不改产品代码**。产品侧问题指名文件并停下报主控。
4. **禁止用 `Assert.Ignore` 一把梭**。每件要么补真断言、要么显式删除、要么改名 + Ignore 并逐件说明为什么补不了。
5. 零信任：开工前自行复扫，与主控清单不一致就报差异，不得照抄。
6. **新证据 `.log` 一律用 `pwsh` 落盘**，不许用 Windows PowerShell 5.1 默认编码写——
   那正是本仓 `CodeReview/**` 下 `锟斤拷` 乱码长期堆积的成因（见验收结论 §五）。

---

## 一、问题定义：三种可判定恒真

某 `[Test]` 实现体内出现以下任一句法，该断言**永真**，读数与真验证完全不可分：

| 形态 | 判据 | Tests/** 站数 |
|---|---|---|
| **A** | `… or True` | **2 站 / 2 文件** |
| **B** | `X or not X`（同一标识符互补） | **1 站 / 1 文件** |
| **C** | `Assert.IsTrue(True` / `Assert.IsTrue(not False` | **30 站 / 9 文件** |

**合计 33 站。**

---

## 二、为什么它是比类 G 更严重的盲区

1. **两把尺子同时失明**：类 G 口径要求「有 `Assert.Pass` 且无其它 `Assert.*`」——恒真断言
   字面上是 `Assert.IsTrue`，直接过关；零断言口径要求「一个 `Assert.*` 都没有」——
   恒真断言有 `Assert.IsTrue`，也过关。
2. **它比 `Assert.Pass` 更隐蔽**：`Assert.Pass` 至少诚实表明「我没验」；恒真断言在扫描器、
   reviewer、覆盖率报告里**都表现为一个正常断言**。
3. **规模直接对标 ZEROASSERT**：ZEROASSERT 是 102 站/50 文件，本单 33 站/9 文件——
   同一量级、同一性质，但**从两单的判据里同时逃脱**。

⇒ 本单是 ZEROASSERT 的**姊妹单**，不是重复单：ZEROASSERT 收「没有断言」，
本单收「有断言但恒真」。

---

## 三、清单：纯假绿 27 站（优先必做）

**纯假绿 = 该 `[Test]` 体质内，除该恒真断言外无任何其它 `Assert.*`。**

| 文件 | 站数 | 行号 | 形态 |
|---|---|---|---|
| `Tests/Test.DeepBase.Template.pas` | 8 | 787 / 832 / 844 / 1075 / 1135 / 1167 / 1297 / 1314 | C |
| `Tests/Test.DeepBase.Resilience.pas` | 7 | 1121 / 1131 / 1138 / 1145 / 1152 / 2461 / 2556 | C |
| `Tests/Test.DeepBase.StateMachine.pas` | 7 | 1357 / 1374 / 1390 / 1406 / 1419 / 1432 / 1447 | C |
| `Tests/Test.DeepBase.KeyManager.pas` | 1 | 498 | A+B（`TFile.Exists(FStorePath) or not TFile.Exists(FStorePath) or True`） |
| `Tests/Test.DeepBase.VirtualScroll.pas` | 1 | 669（`Test_ShouldRender`） | B（`Result or not Result`） |
| `Tests/Test.DeepBase.Expression.pas` | 1 | 1444 | C |
| `Tests/Test.DeepBase.Interfaces.pas` | 1 | 515 | C |
| `Tests/Test.DeepBase.Services.HealthCheck.pas` | 1 | 450 | C |
| **合计** | **27** | | |

主控已抽样亲读三条，源码注释**自认是占位**（可直接作为处置依据引用）：

```pascal
// Tests/Test.DeepBase.Resilience.pas:1120-1122
Assert.IsTrue(True); // Placeholder - actual delay tested via execution
// Tests/Test.DeepBase.Resilience.pas:1130-1131
Assert.IsTrue(True); // Tested via observable behavior
// Tests/Test.DeepBase.Template.pas:786-787
Assert.IsTrue(True); // Placeholder
```

`Tests/Test.DeepBase.KeyManager.pas:498` 是性质最坏的一件——用例名
`Test_Initialize_LoadsOrCreatesFile` 声称验「初始化时加载或创建文件」，实际什么都没验，
且它**是注册进 dpr 的**（`Tests/DeepBaseTests.dpr` 命中 2）。建议作为本单第一件。

---

## 四、清单：弱断言 6 站（第二优先）

**弱断言 = 所在 `[Test]` 内另有真断言，但该条恒真断言本身不贡献任何判别力。**

| 文件 | 行号 | 用例 |
|---|---|---|
| `Tests/Test.DeepBase.Resilience.CircuitBreaker.PBT.pas` | 194 | `Property3_StateTransitionsAreValid`（`LBreakerOpenObserved or (LBreaker.State <> csClosed) or True`） |
| `Tests/Test.DeepBase.Exception.pas` | 90 | `Test_Install_DoesNotCrash` |
| `Tests/Test.DeepBase.Expression.pas` | 1486 | `Test_Error_Position` |
| `Tests/Test.DeepBase.Speech.Voiceprint.pas` | 308 | `Test_DPAPIFileStorage_SaveLoadDeleteRoundTrip` |
| `Tests/Test.DeepBase.Speech.Voiceprint.pas` | 384 | `Test_Voiceprint_SurvivesRecreation` |
| （另 `Tests/Test.DeepBase.ManagedWorker.pas:161` 不在任何 `[Test]` 体内，**只登记不改**） | | |

处置方向：删除该恒真断言（保留其余真断言），或改为可判定的条件。
`CircuitBreaker.PBT.pas:194` 上方原注释已自认 "we don't assert on this strictly because
randomized sequences may stay closed" —— 那就**删掉这条伪断言**，别留一条恒真的冒充。

---

## 五、复扫方法与判据

**主控扫描器**（可一键重跑，脚本在 gitignore 的 `.tmp/`，复算规则见验收结论 §九）：
词法化（剥离注释/字符串）后匹配三种句法，**不依赖 `[Test]` 归属假设**；
再逐个判定所在体质内是否另有真断言。

**开工第一步**：自己先跑一遍三种形态的扫描，与 §三、§四 的 39 站对账。
**不一致就报差异，不得照抄。**

### 验收判据

| 判据 | 达标条件 |
|---|---|
| **T1 全仓恒真归零** | 主控在 HEAD 复扫 Tests/** 三种形态合计 = **0**（非「已处置范围内归零」） |
| T2 纯假绿 27 站清零 | §三表逐站有处置记录（补真断言 / 删除 / 改名+Ignore 并说明） |
| T3 弱断言 6 站清零或显式登记 | §四表逐站处置或给出保留理由 |
| T4 处置有牙齿 | 至少 3 件补了真断言的用例各附一份**变异测试跑录**，由绿转红 |
| T5 纪律 | 一笔/多笔 H15、四门 EXIT=0、零产品代码、未 push、台账状态槽零改动 |
| T6 新证据落盘规范 | 本单新增的跑录件经 `--list-mojibake` 复查**该件命中 0** |

---

## 六、不在本单

- 零断言用例（102 站/50 文件）⇒ 归 `WO-20261004-MC-甲-ZEROASSERT`。
- 类 G（已归零）⇒ 归 `WO-20261004-MC-甲-CLASSG` 二轮，已结案。
- `CodeReview/**` 下 `锟斤拷` 的门禁双重豁免 ⇒ 属 D8 一线口径演进，只在本单 §〇.6 加落盘规范，不另派。
- 回执 4 条新增断链 ⇒ 归 `WO-20261004-MC-甲-DOCLINKFIX`。
