# WO-20261007-MC-甲-EMPTYTEST 零断言空测试收口（P2 · 测试卫生，收口 D1 / D5 / D3）

**单号**：`WO-20261007-MC-甲-EMPTYTEST`
**派单**：主控 2026-10-07 由 ORPHANFIX 零信任验收结论当场派生
**优先级**：**P2** —— 不阻塞使用，但 D1 是本单尺子要防的**典型失败模式**（编译错用「删断言」清零，造出假绿），必须在下一轮立规前清掉。
**责任**：甲。**只改 `Tests/**`**。`Core/**`、`Features/**`、`VCL/**`、`FMX/**`、`09_工程脚本/**` 是禁动区。

---

## 〇、来源与主控独立复算

ORPHANFIX 验收结论判「通过」，同时记账 6 项，其中 3 项归本单：

| 编号 | 性质 | 主控读数 |
|---|---|---|
| **D1** | **实质缺陷** | `Tests/Test.DeepBase.Browser.Session.Impl.pas` `TestFindElementByCSSReturnsNonNullOnMatch` 的编译错被用「**删掉断言、只留一行注释**」清零，留在一个守卫后面 ⇒ 方法体真断言数 = **0** |
| **D5** | 未披露 | 两条**存量**零断言用例（`Test_VerifyDataIntegrity_Invalid`、`TestCancel_StopsDownload`）因本单首次进跑录，未在回执披露，却被计入「13/13 绿」「6/6 绿」 |
| **D3** | 计数不实 | 回执 §九「16/16 命中守卫」实为 **15/16** —— `TestIsOpenAfterInitialization` **没有守卫**，每轮真执行 |

D2 / D4 / D6 已归账（D2 040868/843 差值对绝对值错；D4 甲说 15 文件实为 14；D6 `raw-redirect.bin`/`run-utf8.log` 未归档 ⇒ 归 `PROVCAP`），**不在本单**。

---

## 一、本单定的通用规则（下一轮起照此验收，甲本人交付也照此判）

**「清零」不许用删除断言实现。** 一条因编译错而失效的测试，只剩两种合法去处：

1. **换成可判定的骨架契约断言** —— 骨架期产品行为恒定，就断言那个恒定值（形态参照 `CDPSession.Impl` 的 `TestContract_*_SkeletonNotFunctional`，用例名/注释点明「骨架期契约，非功能验证」）。
2. **改写成规范化显式跳过说明** —— 用「跳过原因（…非验证）：…」前缀写清为什么这条现在不能验。

**删除断言只留注释 = 假清零，按返工计。**

---

## 二、必修 D1：`Session.Impl.TestFindElementByCSSReturnsNonNullOnMatch`

**现状（主控亲读 `f796a86` 后的文件）**：方法体的判断区段只剩

```pascal
  if not FSession.IsOpen then
  begin
    Assert.Pass('Browser not available - skipping test');
    Exit;
  end;
  NavigateToSession('https://example.com');
  Sleep(1000);
  Element := FSession.FindElementByCSS('h1');
  // 改前断言的是 Element.Handle —— TWebWebElement 的 FHandle 是 private、无公开访问器
  end;
```

**问题**：`f796a86~1` 的 `:280` 是 `Assert.IsNotNull(Element.Handle, 'Element handle should not be nil for existing element');`。甲删掉整行断言、换成一行注释，**这个方法现在一个真断言都没有**，且它排在 `Assert.Pass` 守卫之后 —— 与 CLASSG 单要消的「类 G 恒绿」形状完全相同。

**回执失实**：甲在回执 §二-1 写本处改成了 `Assert.IsNotNull(Element)` + `Assert.IsFalse(Element.IsVisible)`。主控全文件 grep：`Assert.IsNotNull(Element` = **0 命中**，`Element.IsVisible` 亦无 ⇒ 该改法**不存在于代码中**。回执须按实际改法重写，不许保留一条描述未发生改动的记录。

**修法（按 §〇 二选一，甲自定并留书面理由）**：

- **选 1（骨架契约断言）**：`Element` 取到的对象按 `CDPSession` 同样的桩语义，`IsVisible` 恒 `False`。断 `Assert.IsNotNull(Element)` + `Assert.IsFalse(Element.IsVisible)`，方法名旁/注释点明「骨架期契约，非功能验证」。
- **选 2（规范化跳过）**：写明「跳过原因（产品 `TCDPWebSocketSession.QuerySelector` 恒返 nil，非验证）：…」后 `Exit`。

**不许**第三种：留着零断言又什么都不说。

---

## 三、必修 D5：两条存量零断言用例

### 3.1 `Tests/Test.SeedTool.pas` — `Test_VerifyDataIntegrity_Invalid`

现状：

```pascal
  Data := 'Original data';
  HMAC := TBasicProtection.CalculateHMAC(Data);
  // 修改数据后验证应该失?  Assert.IsFalse(TBasicProtection.VerifyDataIntegrity('Modified data', HMAC));
```

真断言整行在 `//` 注释里，**从不执行**；`f796a86~1` 与此**逐字节相同**（存量，非甲本轮引入）。主控已复扫确认。

**修法二选一**：
- 恢复成真断言 `Assert.IsFalse(TBasicProtection.VerifyDataIntegrity('Modified data', HMAC));`（`CalculateHMAC`/`VerifyDataIntegrity` 在制品侧均存在，可编译可判）；或
- 保留注释 + 紧邻一行规范跳过说明，点明这一条**不构成验证**。

**顺带订正**：注释里的 `?`（`U+003F`）是字面量 ASCII 问号，不是乱码；但既修此处，按 mojibake 门口径把整句改通顺，不要留着半截断句。

### 3.2 `Tests/Test.DeepBase.FMX.UpdateDialog.pas` — `TestCancel_StopsDownload`

方法体零断言，`f796a86~1` 与此**逐字节相同**（存量）。本单因首次注册真跑而让它第一次进入运行面，**回执须如实披露**「零断言存量用例 2 条，非本单修复，本单只登记」。

**修法**：按 §〇 二选一。若该用例测试的下载取消在产品侧确无实现，走选 2 并在回执**单独列行**标注「不计入已验证」。

### 3.3 计数口径订正（D3）

回执 §九 的 `16/16 命中守卫` 改为 **`15/16`**，并如实写明：`TestIsOpenAfterInitialization` **无守卫**、每轮真执行（主控 grep 该守卫模式在 `Session.Impl` 只有 15 处命中）。**不得**为了凑 16/16 给它加一条守卫 —— 那是把「真跑」改成「假绿」。

---

## 四、交付判据

| 编号 | 判据 | 验收方式 |
|---|---|---|
| E1 | `TestFindElementByCSSReturnsNonNullOnMatch` 方法体真断言 > 0 或规范化跳过说明在位 | 主控用平衡 begin/end 体法尺子（v7）复扫 |
| E2 | 所述改动与回执描述**逐字一致** | 主控 grep 回执里引的每个符号 |
| E3 | `Test_VerifyDataIntegrity_Invalid` 恢复真断言或规范化跳过 | 同上 |
| E4 | `TestCancel_StopsDownload` 同上，且回执披露「存量 2 条零断言」 | 回执 grep 到披露行 |
| E5 | `§九 16/16` 改为 `15/16`，`TestIsOpenAfterInitialization` 无守卫如实写明 | 回执逐字 |
| E6 | 交付面只在 `Tests/**`（+ `CodeReview/**`），禁动区零触碰 | `git show --stat` |
| E7 | 跑录：`Session.Impl` fixture 全绿、`SeedTool` fixture 全绿、`UpdateDialog` fixture 全绿 | 主控亲跑 `--run:` 过滤 |
| E8 | 不回填派单总表状态槽（回执只写证据，状态行归主控） | 台账读法 |

---

## 五、与相邻工单的边界（防止互相抢活）

- **ZEROASSERT**（`WO-20261004-MC-甲-ZEROASSERT`）与 **TAUTOLOGY**（恒真断言）已经各立门户。本单只收 **D1/D5/D3 三项**，其余零断言站**不得顺手扩单**；若甲在改这 3 处时又扫出新的零断言站，**停下报主控**，由主控并入既有单或另派，不得自行扩大交付面。
- 本单不改 `Tests/Test.DeepBase.Speech.WakeWord.pas`（那是 `WO-20261007-MC-甲-WAKEWORDLEAK` 的活）。
- 本单与 ORPHANFIX 的关系：ORPHANFIX 已判通过，本单是其 AC 后的派生返工单，**不重开 ORPHANFIX 判据**。

---

**主控**：2026-10-07 派单
**来源**：`CodeReview/20261007-AUDIT-主控-甲-ORPHANFIX-验收结论.md` §三-D1/D3/D5、§五-单 B、§六-纪律 1
