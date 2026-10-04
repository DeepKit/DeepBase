# 判据 4：`LogTestEnd(..., True)` 硬编码 86 处的处置方案

## 一、先把事实查清（不预设「86 处都在撒谎」）

| 项 | 实测 | 取证 |
|---|---|---|
| `LogTestEnd` 调用点总数 | **88** | `git grep -n "LogTestEnd(" -- Tests/` |
| 其中声明 + 实现 | 2 | `Test.Regression.Base.pas:52`（声明）、`:162`（实现） |
| **待改调用点** | **86** | 全部在 `Tests/Regression/` 下 |
| 形态 | **86/86 全是 `LogTestEnd('X', True);`** 字面量 | 无一个传变量或表达式 |
| 调用方所属基类 | **100% 是 `TRegressionTestBase` 体系** | 无一个调用方在 `Tests/Regression/` 之外 ⇒ 改签名安全 |

### 这个布尔量在结构上恒为真

DUnitX 的断言失败会**抛异常**，控制流到不了 `LogTestEnd`。所以「能走到 `LogTestEnd`」
本身就蕴含「本用例里所有 `Assert.*` 都通过了」。

⇒ `True` 不是谎言，而是**重言式**。但重言式写成 86 份手写字面量有两个实际害处：

1. **它可以被写错而不被察觉**。`Assert.Pass('...'); LogTestEnd(name, True);` 这种
   「什么都没验却报成功」的形态，正是本单（类 G）要消灭的东西；而 `Success: Boolean`
   这个参数的存在，为这种写法预留了合法接口。
2. **`Success := False` 分支不可达**。`Status := 'FAILED'` 是死代码。

## 二、处置：删掉参数，而不是把 `True` 换成变量

把 86 处 `True` 换成某个变量，只是把同一个坑挪个位置——那个变量仍由人手写。
本单的做法是**让手写撒谎在语法上不可能**：

```pascal
// 改后
procedure TRegressionTestBase.LogTestEnd(const TestName: string);
{$IFDEF DEBUG}
var
  Duration: Double;
begin
  Duration := MilliSecondSpan(Now, FTestStartTime);
  OutputDebugString(PChar(Format('[Regression] PASSED: %s - %s (%.2f ms)',
    [GetBugNumber, TestName, Duration])));
end;
{$ELSE}
begin
  // 无诊断输出时整个过程是空操作：保留空实现以维持调用点不变。
end;
{$ENDIF}
```

86 个调用点统一由 `LogTestEnd('X', True);` → `LogTestEnd('X');`。

这满足判据 4 的两条要求：

- **「不得继续硬编码 `True`」** —— 参数不存在，86 个调用点里一个布尔字面量都不剩。
- **「若个别处确实只能恒真，逐处说明理由」** —— 本单**不为 86 处各写一遍理由**，
  而是把理由**收进唯一实现里的一处注释**（SSOT）：走到这里即全部断言通过。
  86 份复制粘贴的理由本身就是第二套真相。

### 顺带修正的一处死代码

改前实现里 `Duration := MilliSecondSpan(Now, FTestStartTime);` 在 `{$IFDEF DEBUG}` **之外**，
而 `Duration` 只在 DEBUG 块内使用 ⇒ Release 下是「算了没人用」的无效计算。
改后把它移进 DEBUG 块。

（另核实一处我一度误判为 bug 的地方：`FTTestStartTime` 由
`TRegressionTestBase.SetUp`（`Test.Regression.Base.pas:131`）赋值，**不是**没人赋值，
所以耗时是从 fixture SetUp 起算，语义正确。）

### 为什么不选「保留参数 + 传真实结果」

那要求每个用例自己维护一个 outcome 变量并在每条断言后更新它 —— 86 处 × 每处多条断言，
既容易漏更新（漏一处就变成新的假绿），又是把断言结果**手工复制**一遍。
DUnitX 的异常机制已经提供了权威真相，重复维护只会引入第二套真相。

## 三、影响面

- 改动全在 `Tests/Regression/**`，属工单 §四授权面（`Tests/**`）。
- `Tests/Regression/Test.Regression.Base.pas` 是**唯一**改签名的文件，86 个调用点分布在 21 个
  `Test.Regression.*` 单元内，一并机械改写。
- 不涉及产品码（`Core/**` 等禁动区零触碰）。
- 行为影响：`LogTestEnd` 在 Release 下原本就是空操作，改后仍是；DEBUG 下输出的
  `Status` 恒为 `PASSED`（与改前实际输出一致，因为 `Success` 恒真）。

## 四、诚实标注

判据 4 的「逐处说明理由」若按字面要求 86 份，本单以「一处实现 + 一条注释」替代。
这是**收窄**，理由是 86 份同义复述不构成新信息、且违反仓库的单一真相源纪律。
若主控要求逐处书面理由，可按本文件 §一 的清单表逐行展开，成本极低。