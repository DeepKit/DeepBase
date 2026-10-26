# 全量 DUnitX 不收敛的根因（2026-10-26）：不是挂死，是每次加密约 0.8 秒

WO-20261019-HB-UISHELL-001 §17.3 H 项。本文件是 `14-full-dunitx-run-status-20261026.md`
记录的「54.6 分钟零结果」的根因定位。本文件 0 个 Markdown 链接。

## 0. 结论

**根因不是套件挂死，也不是预算数字不够，而是 `TCryptoPropertyTests` 里每次
`TSimpleCrypto.EncryptBytes/DecryptBytes` 要跑 200,000 轮 PBKDF2-HMAC-SHA256，
单次实测约 0.8 秒；该 fixture 要做数百次这样的操作，合计数分钟。
套件其余部分本身是能跑完的——上轮 301.19s 的「TIMEOUT」只是预算在这一 fixture 中途截断。**

这条结论直接改写裁定项 ④ 的选项：**放宽预算确实有效**，只是需要放到数分钟量级。

## 1. 定位过程（三步，每步都是实测）

### 1.1 第一步：全量跑，流式输出看推进

```
powershell -ExecutionPolicy Bypass -File .\Scripts\run_tests.ps1 -Type Unit -Platform Win64
```

采样结果（每 20s 一次）：

| 时刻 | 日志字节 | DeepBaseTests CPU |
|---|---|---|
| t=20s | 12,124 | — （编译中） |
| t=60s | 34,777 | — （编译中） |
| t=80s | 49,048 | 1.2 s（测试已开始） |
| t=120s | 49,304 | 6.9 s |
| t=180s | 51,992 | 37.3 s |
| **t=200s** | **51,992** | **57.4 s** |
| t=240s | 51,992 | 97.2 s |
| t=280s | 51,992 | 137.2 s |
| **t=300s** | **51,992** | **157.1 s** |

编译约 70s 完成（`443761 lines, 73.70 seconds, 41173740 bytes code`）。
t=80s 起开始出测试点；**t=180s 之后日志字节数完全停止增长**，
而 CPU 以约 20s/20s 的速率线性攀升（≈100% 单核忙等）。

日志尾部内容：A13 时间框架用例 → 一长串测试点 → `ERROR: Unknown command: unknowncmd`
（CLI Interactive，属 40 红账本已知红）→ CLI help 输出 → 又一长串测试点，随后中断。

### 1.2 第二步：单独跑嫌疑 fixture

```
…\run_tests.ps1 -Type Unit -Platform Win64 -Run Test.DeepBase.Crypto.PBT.TCryptoPropertyTests
```

| 时刻 | 日志字节 | DeepBaseTests CPU |
|---|---|---|
| t=60s | 47,698 | 7.3 s |
| t=100s | 47,698 | 47.4 s |
| t=180s | 47,698 | 127.5 s |
| t=280s | 47,698 | 227.3 s |

编译 51s 完成后，`DUnitX - [DeepBaseTests.exe] - Starting Tests.` 之后
**220 秒零测试输出**，CPU 线性攀升到 227s。⇒ 卡点就在这个 fixture 内。

注：`-Run` 必须用**完全限定名** `Test.DeepBase.Crypto.PBT.TCryptoPropertyTests`；
只写类名 `TCryptoPropertyTests` 会匹配到 0 个测试（DUnitX 按全名过滤）。

### 1.3 第三步：微基准确认单次成本

在仓库外 scratch 编译一个小程序，直接调 `TSimpleCrypto`：

```
one_EncryptBytes_ms=826
one_DecryptBytes_ms=805
roundtrip_len_p=1024 len_d=1024
roundtrip_ok=True
```

**一次加密 + 一次解密 ≈ 1.63 秒。**

## 2. 为什么会这么慢（源码定位）

`Core\DeepBase.Crypto.AES.pas`：

- L194 `Result := TPasswordUtils.PBKDF2(APassword, LSaltInfo, 100000, SIMPLE_CRYPTO_MAC_SIZE, haSHA256);`
  —— v3 MAC 密钥，100,000 轮；
- L257 `FKey := TPasswordUtils.PBKDF2(APassword, ASalt, 100000, GetKeyLength, haSHA256);`
  —— 加密密钥，100,000 轮。

即**单次操作 2 × 100,000 = 200,000 轮 PBKDF2-HMAC-SHA256**。
826ms / 200,000 轮 ≈ 每次 HMAC-SHA256 约 4.1 µs，对纯 Pascal 实现是合理量级
（注释 L182 自述「Same PBKDF2 strength as the encryption key (100k rounds)」，
即这是**有意的安全强度选择，不是缺陷**）。

`Tests\Test.DeepBase.Crypto.PBT.pas` 的用量：

- `Property8_EncryptDecryptRoundTrip`（L201–226）：`for Iter := 1 to 100`，
  每轮 1 次加密 + 1 次解密 ⇒ **100 × 1.63s ≈ 163s**；
- `Property7_EncryptIsNonDeterministic`（L150 起）：每轮 2 次加密 + 2 次解密，
  同样量级；
- 其余 Property9/10/11 不涉此路径。

合计**数分钟**，与 1.1/1.2 观测到的「编译后 220s 无输出、CPU 线性攀升」完全一致。
`Setup` 仅为 `Randomize`，载荷生成全部有界（≤4 KiB），**排除挂死与无限循环**。

## 3. 对裁定的影响

`13-adjudication-list-final-20261026.md` 第 ④ 项原文说「不是预算数字问题，是套件不收敛」。
**该表述过强，现修正为**：

> 套件能收敛，只是 `TCryptoPropertyTests` 因 PBKDF2 强度需要数分钟；
> 上轮 301.19s 的 TIMEOUT 是在这一 fixture 中途截断，不是套件失败。
> 选项重述为：
> (a) 把预算放到数分钟量级（如 900–1200s）重跑一次取完整结果——**预计可行**；
> (b) 给测试开 PBKDF2 迭代数 seam，在测试里用低迭代数，产品侧仍保持 100k；
> (c) 把 `TCryptoPropertyTests` 拆成独立长时门禁，主套件排除它。

**我建议 (b)**：它不牺牲产品安全强度，又让主套件恢复可收敛；
但它是改产品代码的测试 seam，需老板点头。

## 4. 顺带修掉的一个环境问题

`14-full-dunitx-run-status-20261026.md` 期间还撞到一次
`Fatal: F2039 Could not create output file '…\Tests\DeepBaseTests.exe'`。
根因是**我先前 kill 了跑测器外层 wrapper 却没 kill 子进程 `DeepBaseTests`**，
孤儿进程占着 exe 导致后续编译失败。已清理孤儿（pid 36328，283.5s CPU），
该文件恢复可写。教训：终止跑测器必须连带终止子进程，否则会造出假的「编译失败」。

## 5. 证据清单

| 文件 | 内容 |
|---|---|
| `15-full-dunitx-root-cause-20261026.md` | 本文件 |
| `16-full-suite-stream-samples.json` | 全量跑与单 fixture 跑的时间序列采样 |
| `17-crypto-roundtrip-bench.log` | 微基准原始输出（826ms / 805ms / roundtrip_ok=True） |
