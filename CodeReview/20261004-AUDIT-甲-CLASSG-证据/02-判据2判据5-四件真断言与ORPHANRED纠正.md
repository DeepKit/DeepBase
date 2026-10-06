# 判据 2 / 判据 5：10 件真缺陷之 4 件已补真断言 + 对 ORPHANRED 的两处结论纠正

## 一、总账

| # | 用例 | 文件 | 处置 | 补的真断言 | 修后读数 |
|---|---|---|---|---|---|
| 1 | `Test_ConcurrentLogging_NoCorruption` | `BUG009_LoggingRace.pas` | 补真断言 | 读回日志文件 + 逐行 JSON 解析 + 条目守恒 | ✅ 绿（`[RepeatTest(5)]` 5/5 绿） |
| 2 | `Test_UnauthorizedType_IsRejected` | `BUG059_JsonDeserializationType.pas` | 补真断言 | 白名单外类型必须抛 `ESerializationException` + 白名单内正对照 | ✅ 绿 |
| 3 | `Test_DeepNesting_IsRejected` | `BUG060_SerializationDepth.pas` | 补真断言 | 21 层嵌套对象图必须抛 `ESerializationException` | ✅ 绿 |
| 4 | `Test_MaliciousEventType_IsRejected` | `BUG073_EventTypeInjection.pas` | 补真断言 | `IsValidEventType` 三类反例 + `SubscribeByType` 强制点 | ✅ 绿 |
| 5–10 | 其余 6 件 | — | ⏳ 未开始 | — | — |

判据 1 要求 84 件零待定；本文件如实标注第 5–10 件未做，不假装全清。

## 二、四条断言各自的「测什么」与「怎么测」

### 1. BUG009 `Test_ConcurrentLogging_NoCorruption`

改前 body 只有一句注释「如果没有异常，测试通过」+ `Assert.Pass('并发日志写入完成，无数据损坏')`，
**全程没有读回日志文件校验任何一个字节**。

补的真断言（三条，缺一不可）：

1. **落盘存在性**：`<exe目录>\Logs\Log_<yyyy-MM-dd>.jsonl` 必须存在。
2. **无损坏**：本例写入的每一行都必须是**完整可解析的 JSON**（`TJSONObject.ParseJSONValue`）。
   写入若发生交错或截断，解析必失败。
3. **条目守恒**：`落盘行数 + 入队丢弃数 = 投喂数(500)`。

三处设计约束（都是查过产品实现后定的，不是猜的）：

| 约束 | 依据 |
|---|---|
| 日志目录是 `<exe 目录>\Logs`，**不是**构造参数 `DBPath` | `Core/DeepBase.Logging.pas:326` `FLogFileDir := TPath.Combine(ExtractFilePath(ParamStr(0)), 'Logs')` |
| **不用 `Sleep`**（工单禁止），改用「析构即确定性排空」 | `Destroy`：`FShuttingDown := True; FStopEvent.SetEvent; FWriteThread.WaitFor`（L357-359），且写线程在 Stop 后仍排干残余队列（CR-278，L394-403） |
| 每次调用用 `RunId`（GUID）标记 | 本用例带 `[RepeatTest(5)]`，且日志目录由全套件共用，不加标记无法区分本次/其它次/其它用例的写入 |
| 消息里用 `TThread.CurrentThread.ThreadID` 而非闭包捕获的循环变量 `I` | Delphi 匿名方法按引用捕获，`I` 会让 5 个线程读到同一下标（改前就有这个隐患） |

守恒式而非「必须恰好 500 行」：入队端在队列满时会丢弃（`EnqueueEntry`，L770-780），
而写线程只按批排空、**不丢弃**（L409-432）。默认容量 `DEFAULT_LOG_QUEUE_CAPACITY = 50000`
（`Core/DeepBase.Constants.pas:31`），500 条不会丢，但断言写成守恒式对容量变化仍成立。

### 2. BUG059 `Test_UnauthorizedType_IsRejected`

**改前 body 逐字只有**：

```pascal
  // 实际测试霢要序列化模块的具体实?
  Assert.Pass('未授权类型拒绝测试过代码审查确认');
```

补的真断言：反序列化一个**不在白名单**的类型（`TUnauthorizedTypeProbe`）到
`ESerializationException`；并加**正对照**——白名单内的 `TObject` 必须能反序列化成功。
没有正对照的话，「一律拒绝」也能让主断言变绿，断言就没有牙齿。

### 3. BUG060 `Test_DeepNesting_IsRejected`

改前同款占位。补的真断言：构造 21 层自引用链（`TDepthProbeNode`），序列化必须抛
`ESerializationException`。

查实现时发现两件工单未提、且改变结论的事：

- **深度防护只在序列化路径**。`CheckDepth`（L733）只被 `EnterObject` 调用，而 6 处
  `EnterObject`/`LeaveObject` 调用点**全部在 `TSerializerBuilder` 内**（L1114/1338/1575/1720/1916/2053）
  ⇒ **反序列化路径没有深度防护**。所以本例必须走序列化，不能走反序列化。
- **有效上限是 8，不是 32**。`CheckDepth` 的判据是
  `if FDepth >= Min(FOptions.MaxDepth, 8) then raise ...`（L736）
  ⇒ `TSerializationOptions.Default` 里的 `MaxDepth := 32`（L577）是一个**被硬钳到 8 的死设置**，
  改成别的值不改变任何行为。

### 4. BUG073 `Test_MaliciousEventType_IsRejected`

补的真断言三层：

1. **正对照**：`IsValidEventType('TUser.Created')` 必须为真（否则「一律拒绝」也能变绿）。
2. **判定函数三类反例**：`MyApp.System.Cmd`（黑名单 system+cmd）、`Evil.Type.`（首尾点）、
   `Evil..Type`（连续点）。
3. **强制点**：`SubscribeByType('MyApp.System.Cmd', …)` 必须抛 `EArgumentException`
   （`Core/DeepBase.EventBus.pas:718-719`）。

一个容易踩空的设计点：黑名单**只作用于非白名单类型**（L1289 注释 + L1283-1287 先查白名单并
`Exit(True)`）。所以 `TSystem.Exec` 反而**合法**（以 `TSystem` 开头被白名单短路），
反例必须避开 `T` 前缀可信类型，否则测试会假红。

## 三、⚠ 对 ORPHANRED 的两处结论纠正（判据 5）

### R3 的「白名单防线不存在」是错的 —— 防线存在且被强制

`WO-20261003-MC-甲-ORPHANRED` §一 R3 的实测栏写「`Core/DeepBase.Serialization.pas` 含
`whitelist`/`AllowedTypes`/`IsTypeAllowed`/`ValidateType` → **0**」，据此判「白名单这道防线不存在」。

**订正（WO-20261004-MC-甲-CLASSG-R 件④）**：本节原写「它 grep 的四个标识符在产品里一个都不存在，因为真名不是它们」——**这句话本身是错的**。逐个复扫（`git grep -w`，限产品目录 `Core/ Features/ Persistence/ FMX/ VCL/ Governance/`）的真实结论：

| ORPHANRED grep 的 | 产品里实际的名字 | 证据 |
|---|---|---|
| `whitelist` | 只在注释里出现（小写词） | `Core/DeepBase.EventBus.pas:713` |
| `AllowedTypes` | **真实存在**（不是 `ALLOWED_TYPES`） | `Core/DeepBase.EventBus.pas:1239`（`IsValidEventType` 内的白名单数组局部量），另见 1268 / 1283 / 1285 |
| `IsTypeAllowed` | 不存在，真名 `IsAllowedType` | `Core/DeepBase.Serialization.pas:177`（声明）/ `:779`（实现） |
| `ValidateType` | 不存在，真名同上 | — |

即：**4 个名字里 2 个真实存在、2 个不存在**；而存在的那个（`AllowedTypes`）属**另一道**白名单，不是 `ALLOWED_TYPES` 的别名。

⇒ 结论（防线存在、R3 应翻转为「改测试」）**不变**，但支撑它的定位要按上面两条防线分别陈述，不能再说成「一个都不存在」。

真实实现（**存在，且在 4 个反序列化入口被强制**）：

```pascal
// Core/DeepBase.Serialization.pas:779
function TSerializationContext.IsAllowedType(AClass: TClass): Boolean;
const
  ALLOWED_TYPES: array[0..9] of string = (
    'TObject', 'TStringList', 'TList', 'TDictionary', 'TArray',
    'TDateTime', 'TDate', 'TTime', 'TGUID', 'TBytes'
  );
...
    if SameText(ClassName, ALLOWED_TYPES[I]) then   // 精确匹配
```

强制点 4 处，全部抛 `ESerializationException('Unauthorized type for deserialization: %s')`：
**L1331 / L1714 / L1773 / L2039**。

⇒ 本单补的真断言实测**绿**，独立证实防线有效。
⇒ **R3 的裁定方向应从「改产品」翻转为「改测试」**：`Test_TypeWhitelist_Exists` 那道红是
**grep 错标识符/错单元造成的假红**，不是产品缺陷。R3 需要重判。

事件类型那道防线（属 EventBus，与上面 Serialization 那道**不是同一物**）：

```pascal
// Core/DeepBase.EventBus.pas:1237 / 1239
class function TEventBus.IsValidEventType(const EventType: string): Boolean;
var
  AllowedTypes: TArray<string>;      // 白名单前缀（声明 L260、守卫点 L718）
```

BUG073 仍由 `IsValidEventType` 守住（见 `Core/DeepBase.EventBus.pas:716` 注释）。

### R4 的「默认深度 32 过高」是个假问题

`Test_DefaultMaxDepth_IsReasonable` 断言「源码不含 `MaxDepth := 32`」，因此长红。
但 `MaxDepth` 的唯一消费点是 `Min(FOptions.MaxDepth, 8)`（L736）⇒ **32 永远被钳到 8**。

⇒ 那道红**不表示深度防护缺失**（本单补的 `Test_DeepNesting_IsRejected` 实测绿，
证明 21 层确实被拒）。R4 该问的不是「32 是否过高」，而是
「`MaxDepth` 这个可配置项为何被硬编码 `Min(…, 8)` 架空」——这是**可维护性缺陷**，不是安全缺陷。
⇒ **R4 需要重判**，且该红与 R3 同属「测试侧断言方式错误」而非产品缺陷。

### R1（BUG009 `CompareExchange`）不受影响，但补测提供了新证据

本单给 BUG009 补的真断言实测**绿**：5 线程 × 100 条并发写入，逐行 JSON 全部可解析、
条目守恒成立 ⇒ **当前实现的并发正确性没有可观测缺陷**。
ORPHANRED R1「结构上无双检锁」的读数依然成立（`grep -c CompareExchange = 0`），
但「有没有实际竞争损害」现在有了一个此前不存在的实测答案：**没有**。
⇒ R1 若要改产品，理由只能是「双检锁是更稳健的结构」，不能声称「当前有竞争 bug」。

## 四、修后逐例读数（4 fixture / 14 用例）

```
Tests Found : 14    Tests Passed : 11    Tests Failed : 3    Tests Errored : 0
```

| 用例 | success | 说明 |
|---|---|---|
| `Test_ConcurrentLogging_NoCorruption-1-of-5` … `-5-of-5` | **True** ×5 | 本单新增 |
| `Test_DeepNesting_IsRejected` | **True** | 本单新增 |
| `Test_MaliciousEventType_IsRejected` | **True** | 本单新增 |
| `Test_UnauthorizedType_IsRejected` | **True** | 本单新增 |
| `Test_ThreadList_UsedForQueue` | True | 既有 |
| `Test_EventTypeWhitelist_Exists` | True | 既有 |
| `Test_BasicTypes_AreAllowed` | True | **仍是类 G**（见判据 1 未完成项） |
| `Test_DoubleCheckedLocking_Exists` | **False** | 既有红（R1，结构 grep） |
| `Test_TypeWhitelist_Exists` | **False** | 既有红（R3，**假红**：grep 错标识符） |
| `Test_DefaultMaxDepth_IsReasonable` | **False** | 既有红（R4，**假红**：32 是被钳死的设置） |

证据：`.tmp/fc/classg-run1/run-utf8.log`、`TestResults/UnitTestResults.xml`。