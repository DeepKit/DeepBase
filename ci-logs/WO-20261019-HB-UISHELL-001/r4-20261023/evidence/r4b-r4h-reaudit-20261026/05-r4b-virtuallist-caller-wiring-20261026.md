# R4-B 补充取证：VirtualList 调用方接线（2026-10-26）

WO-20261019-HB-UISHELL-001 §17.3 B 项 —「检查实际控件的选择管理接线……
不能只修格式函数而遗漏调用方，禁止行号代替对象ID」。
早前 `00-FINDINGS-r4b-r4h-reaudit-20261026.md` §2.2 只核了 `Grid.pas` 的 `RowScopeKey`；
本文件补齐另一个实际控件 `VirtualList`。本文件 0 个 Markdown 链接。

## 1. 键构造：身份只来自条目自带 Id

`VCL\DeepBase.VCL.HB.VirtualList.pas`（71,524 B，SHA-256
`261EDC501BB804A74159B78FACC8FAD31A06179AEF94560055D9B570EEC72B74`）L751–756：

```pascal
function THbVirtualList.ItemScopeKey(const AItemId: string): THbScopeKey;
begin
  if Trim(AItemId) = '' then
    Exit(Default(THbScopeKey));
  Result := THbScopeKey.Create('virtuallist', 'local', AItemId);
end;
```

与 `Grid.RowScopeKey` 同一契约：**空 Id 即无身份，返回无效键让选择模型跳过，
而不是造一个行号键冒充对象**（源码注释 L748–750 亦如此声明）。

## 2. 调用方：14 处全部走 ItemScopeKey，无一行号顶替

对该文件检索 `ItemScopeKey|FSelectionManager\.|FromRowIndexDisguised|IntToStr`，
与选择模型相关的调用点为：

| 行 | 用途 |
|---|---|
| 534–541 | 焦点同步：`ItemScopeKey(Item.Id)` → `SetFocus` / `ClearFocus` |
| 776–790 | `SyncSelectionManagerContext`：`VisKeys` / `LoadKeys` 全部由 `Item.Id` 构造 |
| 1087, 1096 | 清理隐藏项勾选、`IsChecked(ItemScopeKey(It.Id))` |
| 1132–1139 | 按条目 Id 设/清焦点 |
| 1218–1219 | `SelectAll` 后逐条目 `IsChecked(ItemScopeKey(Item.Id))` |
| 1426–1436 | 勾选切换：`K := ItemScopeKey(Item.Id)` → `ToggleChecked(K)` |
| 1844 | 绘制期 `IsChecked(ItemScopeKey(Item.Id))` |

**全文无 `FromRowIndexDisguised` 调用，无 `THbScopeKey.Create(..., IntToStr(I))` 形态。**

## 3. 排序/刷新后的稳定映射（WO 明确要求的一项）

`SyncSelectionManagerContext` L758–790 是关键：它按**可见序号**取条目时，
先经 `FFilteredIndices[I]` 或 `ActualIdx` 解析出**真实条目下标**，再 `GetItem(ActualIdx, Item)`
取 `Item.Id` 构造键。即：

> 键跟着条目走，不跟着可见行走。搜索过滤、排序、刷新改变的是「第几行可见」，
> 不变的是「这个条目是谁」。

这正是「排序/刷新后的稳定映射」的落地处，也说明 R4-B 的修复**确实到达了调用方**，
没有停留在格式函数层。

## 4. 结论

R4-B 的两个实际控件（`Grid` 与 `VirtualList`）调用方接线均已核实：
身份一律来自数据所有者的对象 ID，缺失即无效键，绝不行号顶替；
过滤/排序后的可见序号与稳定身份分离。R4-B 闭合判据在此基础上补齐。

## 5. 证据清单

| 文件 | 内容 |
|---|---|
| `05-r4b-virtuallist-caller-wiring-20261026.md` | 本文件 |
