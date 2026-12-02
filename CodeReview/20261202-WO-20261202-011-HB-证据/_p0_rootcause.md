# P0 Property20 根因

## 失败语句

`INSERT OR REPLACE INTO upsert_t(k, v, writer) VALUES(...)`  
（失败时也可能发生在并行 `TFDConnection.Open` 阶段，同文案 `database is locked`）

## 取证

| 文件 | 内容 |
|---|---|
| `_p0_busytimeout_probe.txt` | Params Open 后 `PRAGMA busy_timeout=0`；显式 `PRAGMA busy_timeout=5000` 后为 5000 |
| `_master_full_unit_noci.xml`（010-R1） | 非 CI 全量 Iter 29：`ESQLiteNativeException … database is locked` |
| `_p0_property20_after.log` | 修复后定向 PASS |

## 根因（夹具缺陷，非产品 Upsert SQL）

1. **FireDAC `Params['BusyTimeout']` 未武装 busy handler**（探针读数为 0）。与产品侧 `TJobQueue.EnsureSQLiteWriterPragmas` 注释一致。
2. **`TParallel.For` 内并行 Open** WAL/SHM 连接风暴，在 INSERT 前就抛 `database is locked`；加大 `BusyTimeout` 参数无效。
3. 延迟事务先读后写的假设：本夹具在修前是单语句 autocommit INSERT，无显式读；主因是 (1)(2)。`SharedCache=False` 避免 SQLITE_LOCKED（busy handler 不响应）。

## 修复落层

**测试夹具** `Tests\Test.DeepBase.DB.Upsert.PBT.pas`：

- `BusyTimeout` 恢复 **5000**；Open 后 `PRAGMA busy_timeout=5000`
- `SharedCache=False`
- 连接串行 Open，再用 `TCountdownEvent` 对齐后并行 INSERT OR REPLACE

产品 `INSERT OR REPLACE` 模式本身未改。
