# WO-20261007-MC-甲-WAKEWORDLEAK 唤醒词首轮 Start/Stop 句柄不归还（P1 · 产品缺陷，主控已复现）

**单号**：`WO-20261007-MC-甲-WAKEWORDLEAK`
**派单**：主控 2026-10-07 由 ORPHANFIX 零信任验收结论当场派生
**优先级**：**P1** —— 这是本轮唯一一条**真产品缺陷**，且是由「测试终于真跑起来」暴露出来的第一例，说明 4 个 fixture 长期不编译期间这条泄漏一直在生产环境发生。
**责任**：甲。**本单是 `Features/**` 的定向授权**，只授权到 `Features/DeepBase.Speech.WakeWord.pas` 一个文件。

---

## 〇、为什么本单必须另签授权

ORPHANFIX 工单 §〇 铁律是「只改 `Tests/**`；`Core/**`、`Features/**`、`VCL/**`、`FMX/**`、`09_工程脚本/**` 是禁动区，本单不得为让测试编译通过而改产品码」。本缺陷的修复面**只可能在 `Features/**`**，所以甲在 ORPHANFIX 里「停下报主控」的处置是**正确的**，予以肯定。本单即为那一停的承接。

**授权范围硬限**：
- 只允许改 `Features/DeepBase.Speech.WakeWord.pas`（及其单元内可见的私有成员语义）。
- **不许**改 `Core/**`、`VCL/**`、`FMX/**`、`09_工程脚本/**`、`Scripts/**`、`contracts/**`、`Governance/**`。
- **不许**改 `Tests/Test.DeepBase.Speech.WakeWord.pas` 的断言阈值、用例名、或删掉任何用例来让这条红消失 —— 见 §四。
- 超出本文件即视为禁动区违例，按 R9 补给账登记。

---

## 一、缺陷事实（主控零信任复现，非采信自报）

**现象**：`TDeepBaseWakeWord` 在**每进程首轮** `Start`/`Stop` 之后，进程句柄数不回落，沉降 1000 ms 后读数不变。

| 读数来源 | before | 立即 | 沉降 1000 ms 后 | 增量 |
|---|---|---|---|---|
| **主控亲跑** | 804 | 829 | **829** | **+25（不回落）** |
| 甲自报 | 837 | 862 | **862** | **+25（不回落）** |

两侧增量**完全一致（+25）**，绝对值差属两次运行进程基线不同，不影响定性。

**证据件**：`CodeReview/20261007-AUDIT-甲-ORPHANFIX-证据/WakeWord句柄泄漏实测.log`
（`:384-385` 失败站点：`Test.DeepBase.Speech.WakeWord.TWakeWordHandleLeakTests.TestStop_ClosesBothEventHandles`，`Condition is False when True expected`）
主控独立复跑读数见 `CodeReview/20261007-AUDIT-主控-甲-ORPHANFIX-验收结论.md` §一。

**同 fixture 另 4 条全绿**：`TestStartAfterStop_DoesNotLeakHandles` / `TestMultipleStartStopCycles_NoHandleGrowth` / `TestStartWithoutWords_ReturnsFalseWithoutCreatingHandles` / `TestStopWhenNotRunning_DoesNotLeak`。
**⇒ 泄漏只发生在进程内首轮 `Start`**，后续轮次复用已经建好的共享识别器/音频栈，不再增句柄。这个「首轮才泄漏」的特征本身就是定位线索，不要当成噪声。

---

## 二、主控已排除的路径（不要重复排查）

| 路径 | 主控读数 | 结论 |
|---|---|---|
| `Stop` 归还自建的两个事件句柄 | `Features/DeepBase.Speech.WakeWord.pas:452-455` 确有 `CloseHandle(LDoneEvent)` / `CloseHandle(LStopEvent)`，且先把 `FThreadDoneEvent/FStopEvent := 0` 再取局部、`finally` 里 `FLock.Enter` 复位 | **已排除** —— 这两个不是泄漏源 |
| `Start` 的 stale 清理 | `:370-380` 对 `FStopEvent`/`FThreadDoneEvent` 非 0 即 `CloseHandle` 并置 0 | **已排除** |
| `Destroy` 兜底 | `:93-107` `Stop` 后再补 `CloseHandle` 两个事件 | **已排除** |
| 异步拆除残留 | 沉降 **1000 ms** 后读数不变（829 → 829） | **已排除** —— 不是「拆到一半」，是拆完仍不归还 |

**剩余疑点（主控观察，供甲起步、不视为定论）**：

`Stop` 只把三个 COM 接口变量置 `nil`（`:463-465`），**没有任何显式释放或强制 flush**：

```pascal
FGrammar := nil;    // :463
FContext := nil;    // :464
FRecognizer := nil; // :465
```

而 `Start` 建立的链路是（`:383-413`）：
`CoCreateSpSharedRecognizer(FRecognizer)` → `FRecognizer.CreateRecoContext(FContext)` → `FContext.CreateGrammar(1, FGrammar)` → `FContext.SetInterest(...)` → 两个 `CreateEvent` → 一个 `TThread.CreateAnonymousThread(EventThreadProc)`（`FreeOnTerminate := True`，`:411-413`）。

**首轮才泄漏**的形态与「SAPI 共享识别器 + 音频输入栈的进程级首次初始化由 in-proc SAPI 服务器持有、接口置 nil 不足以拆掉它」相符，但**这只是假设，甲须自己证**。定位方向建议逐项二分：

1. 拆掉 `SetInterest` 是否就不涨（兴趣位可能拉起音频输入流）。
2. 不建 `EventThread` 是否就不涨（线程本身 + 其等待对象）。
3. 首轮 `Start` 前后在 `Start` 内部逐段取句柄读数，定位到具体哪一行后增量 +25。
4. 显式释放是否可归还：先释放 `FGrammar` 再 `FContext` 再 `FRecognizer`（置 `nil` 在 Pascal 侧通常等价于 `Release`，但**顺序与引用计数**须实测），必要时补 `FContext.SetNotifyWin32Event(0)` / 撤销兴趣位后再释放。
5. 仍有残留则判定为 SAPI in-proc 服务器行为：写出**书面结论** + 残留构成（`Handle` 名/类型），**停下报主控**，不要为了让测试变绿去改测试。

---

## 三、交付判据

| 编号 | 判据 | 验收方式 |
|---|---|---|
| W1 | `Tests/Test.DeepBase.Speech.WakeWord.pas` **5/5 全绿**，含 `TestStop_ClosesBothEventHandles` | 主控亲跑该 fixture，`--run:` 过滤，看 Found/Passed |
| W2 | 首轮 `Start`/`Stop` 后句柄增量 **≤ +2**（阈值是产品注释里既有的 ±2，**不许放宽**） | 复跑结果 + 失败消息残值 |
| W3 | 另 4 条不得因本单返工而退化 | 同跑录 |
| W4 | 交付面**只有** `Features/DeepBase.Speech.WakeWord.pas`（+ 回执/证据在 `CodeReview/**`） | 主控 `git show --stat` |
| W5 | 若判定「改不了、属 SAPI 固有行为」，须给出**书面定位**：哪一行建立的哪个对象导致哪类句柄残留，证据是逐段句柄读数 | 回执 + 证据件 |
| W6 | 不得出现「改测试阈值 / 删用例 / 加 `Assert.Pass` 守卫」三种消红手段的任何一种 | 主控 diff 逐行读 |

**另**：本单修完后，`TestStop_ClosesBothEventHandles` 才算**真验证**了一条产品性质，跑录里该用例须计入已验证计数（ORPHANFIX 期间它是红的，不计）。

---

## 四、三条禁止（主控零信任验收会逐条查）

1. **禁止删掉首轮那条用例**。同 fixture 另 4 条之所以绿，是因为泄漏只在首轮发生 —— 删掉首轮等于把唯一有判别力的用例删掉，恰好破坏本单元存在的意义。
2. **禁止调宽 ±2 阈值**，也禁止加 `Sleep` 更长来「等它回落」来糊过去（沉降 1000 ms 读数不变，等更久是伪饰）。
3. **禁止把问题推给「测试机环境」而不给证据**。若主张本机 SAPI/音频栈特殊，须给出对照：同一进程内三次连续 `Start/Stop` 的逐段读数表，证明增量集中在某一特定段落而非均匀分布。

---

## 五、归属与既有条款

- 本单**不属** ORPHANFIX 的返工项；ORPHANFIX 已在验收结论判「通过」，本单是 AC 之后的衍生单。
- 本单**不并入** `WO-20261003-MC-甲-HBGATE6`（那是门禁侧句柄断言稳定性问题，改动面与判据不同）。若甲认为二者根因同一，**停下报主控**，由主控裁是否合单，不得自行合并。

**主控**：2026-10-07 派单
**来源**：`CodeReview/20261007-AUDIT-主控-甲-ORPHANFIX-验收结论.md` §五-单 A
