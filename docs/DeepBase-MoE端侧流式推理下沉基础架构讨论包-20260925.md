# DeepBase MoE 端侧流式推理引擎下沉基础架构讨论包

> **文档状态**：讨论稿 / 待老板与架构师裁决  
> **归档位置**：`d:\_Progs\02Business\DeepBase\docs\DeepBase-MoE端侧流式推理下沉基础架构讨论包-20260925.md`  
> **提出日期**：2026-09-25  
> **技术对标**：开源项目 `FareedKhan-dev/kimi-k3-in-c`（C99 纯原生、零外部依赖、2.78T MoE 权重流式加载与内存预算硬控制）  
> **事实基线**：DeepBase `DeepBaseInference.dpk`（`DeepBase.Inference.Types / Runtime / Session / Service / IoC`）、`DeepBaseLLM.dpk`、HB 人机行为视觉系统

---

## 1. 执行摘要

在客户端桌面环境（普通办公终端、工控 PC、弱显卡或无独立显卡机器）运行现代大模型时，**显存与物理内存壁垒**是制约端侧自主智能落地的核心瓶颈。传统框架（如 PyTorch、标准 ONNX、vLLM）均基于“权重全量进显存/内存”的假设，在桌面端带来数百 MB 到数 GB 的依赖包体积与动辄数十 GB 的内存门槛。

开源项目 `kimi-k3-in-c` 验证了一种极具启发性的工程范式：**利用 MoE（Mixture of Experts）稀疏激活的数学特性，结合 NVMe 磁盘按需分页流式读取（Disk Streaming）、Packed 4-bit 低比特直接 GEMM 计算与动态 LRU 专家缓存，在仅 8.24 GB 内存的普通 CPU 机器上跑通了 2.78 万亿参数的超大规模模型**。

本讨论包建议：**不将该技术作为单点临时脚本引入，而是提炼其核心机制，下沉到 `DeepBaseInference.dpk` 作为 DeepBase 的端侧原生推理基础设施能力（Native MoE Streaming Provider）**。

### 核心结论与定位
1. **定位解耦**：
   - **严禁直接替换 HB 视觉交互链路**：HB 系统（人机行为感知-推理-行动闭环）要求百毫秒级到 1~2 秒级实时响应，当前万亿参数流式方案（5.6s ~ 26s/token）延迟过高，实时视觉链路仍保持“轻量端侧视觉小模型 + `DeepBaseLLM` 云端网关”路线。
   - **作为基础架构的双轮驱动引擎**：
     - **轻量端侧 MoE（2B~16B MoE）**：将流式分页与内存受控思想用于端侧小 MoE，内存压制在 1~2 GB 内，实现离线/弱网下的实时文本理解与结构化解析；
     - **超大规模离线批处理（Frontier MoE）**：针对客户内网合规、极端私有化、全量代码库离线重构审计等非实时场景，提供“无算力集群即可跑万亿模型”的兜底基础设施。
2. **纯粹性与单一真相源（SSOT）**：
   - 严格遵循 DeepBase 无依赖、不引入技术债的原则。底层计算核采用**纯 C99** 编写，编译为极轻量的 Native DLL（`DeepBaseMoE.dll`，约数百 KB），通过纯 C ABI 导出；
   - Delphi 宿主层完全复用现有 `IInferenceRuntime` 与 `IInferenceSession` 契约，上层调用方完全无感。

---

## 2. 标杆技术解构：`kimi-k3-in-c` 的核心工程机制

| 核心机制 | 技术原理 | 对 DeepBase 架构的移植价值 |
| :--- | :--- | :--- |
| **纯 C99 零依赖** | 无 PyTorch、无 BLAS、无 CUDA，仅标准 C 库与系统文件 I/O。二进制体积仅 ~176 KB。 | 与 Delphi 原生生态（Win32/Win64 Native DLL）天然契合，彻底规避 Python 虚拟环境与重型运行时依赖。 |
| **MoE 专家按需磁盘流式分页 (Disk Streaming)** | 稠密 Trunk 主干网络常驻内存，稀疏专家网络（如 896 专家中激活 16 个）通过高速 NVMe 顺序 I/O 实时换入换出。 | 打破“模型参数量受限于物理显存/内存”的铁律，建立端侧可预测的内存上限。 |
| **Packed 4-bit 矩阵乘法** | 权重以紧凑 4-bit 存储，GEMM 计算时直接解包计算，无需中间分配反量化的大块内存。 | 内存占用降低 75% 以上，大幅减少磁盘 I/O 吞吐带宽压力。 |
| **动态 LRU 专家缓存** | 建立专家权重驻留池，命中时零 I/O，未命中时逐出最旧专家。RAM 越大，吞吐越高。 | 优雅适配不同硬件配置终端，自适应缩放（8GB 到 64GB 硬件体验平滑过渡）。 |
| **内存预算刚性硬顶 (Budget Cap)** | 静态计算并严格锁定最大 Resident Set Size (RSS)，杜绝内存泄漏与系统级 OOM。 | 保证桌面软件（如 DeepCompare、DeepBase 宿主）运行极其稳定，绝不拖垮宿主操作系统。 |

---

## 3. DeepBase 现状评估与集成架构设计

### 3.1 现有 `DeepBaseInference.dpk` 资产盘点
现有 `DeepBaseInference` 具有非常清晰的分层抽象：
- `DeepBase.Inference.Types.pas`：定义了 `IInferenceRuntime`、`IInferenceSession`、`TInferenceConfig`、`TInferenceProvider = (ipCPU, ipDirectML, ipCUDA)`；
- `DeepBase.Inference.Runtime.pas` / `Session.pas`：实现了基于 ONNX Runtime 的会话生命周期管理与张量输入输出封装；
- `DeepBase.Inference.IoC.pas`：通过容器统一注入与解析推理引擎；
- `DeepBase.Config.pas`：统一从 `{AppName}Config.db` 读取 `Inference.*` 配置项。

### 3.2 架构改造与扩展设计（无侵入、防分叉）

```
                  ┌──────────────────────────────────────────┐
                  │          上层业务 / HB 人机视觉系统         │
                  └──────────────────────────────────────────┘
                                        │
                                        ▼
                  ┌──────────────────────────────────────────┐
                  │       DeepBase.Inference.Service         │
                  │   (IInferenceRuntime, IInferenceSession) │
                  └──────────────────────────────────────────┘
                                        │
             ┌──────────────────────────┴──────────────────────────┐
             ▼                                                     ▼
┌───────────────────────────┐                       ┌─────────────────────────────┐
│ 现有: OnnxRuntime Provider │                       │ 新增: MoEStreaming Provider │
│ (CPU / DirectML / CUDA)   │                       │ (DeepBase.Inference.MoE.*)  │
└───────────────────────────┘                       └─────────────────────────────┘
                                                                   │
                                                                   ▼ [纯 C ABI / stdcall]
                                                    ┌─────────────────────────────┐
                                                    │     DeepBaseMoE.dll (C99)   │
                                                    │ - NVMe Expert Streamer      │
                                                    │ - Packed 4-bit GEMM Compute │
                                                    │ - LRU Expert Cache Manager  │
                                                    │ - Memory Budget Guard       │
                                                    └─────────────────────────────┘
```

#### 关键改动点：
1. **类型扩展（`DeepBase.Inference.Types.pas`）**：
   - 在 `TInferenceProvider` 枚举中扩展 `ipMoEStreaming`（或 `ipLocalMoE`）；
   - 增加 MoE 专属配置结构 `TMoEStreamConfig`（包含 `ModelWeightsPath`, `MaxMemoryBudgetMB`, `ExpertCacheSizeMB`, `DeviceIndex`）。
2. **底层 Native 动态库（`Libs/Native/DeepBaseMoE.dll`）**：
   - 将 `kimi-k3-in-c` 的纯 C 推理内核抽象为通用 MoE 流式计算引擎；
   - 导出无状态/可控生命周期的 C 函数指针：
     - `MoE_CreateContext(const char* model_path, const MoE_Config* cfg)`
     - `MoE_ForwardTokens(MoE_Context* ctx, const int* tokens, int len, float* logits)`
     - `MoE_DestroyContext(MoE_Context* ctx)`
     - `MoE_GetMemoryStats(MoE_Context* ctx, MoE_MemStats* stats)`
3. **Delphi 适配器实现（`Features/DeepBase.Inference.MoE.pas`）**：
   - 实现 `TMoEInferenceRuntime` 和 `TMoEInferenceSession`；
   - 完全遵循 `IInferenceSession` 契约，执行时将上层输入的 Token 序列送入 Native DLL，获取推理 Logits 并解码。
4. **统一配置源（`config.db`）**：
   - 保持单一真相源（SSOT），所有运行时参数统一收拢至配置数据库：
     - `Inference.Provider = 'moe_stream'`
     - `Inference.MoE.WeightsPath = 'D:\Models\Kimi-K3-4bit\'`
     - `Inference.MoE.MemoryBudgetMB = 8192`
     - `Inference.MoE.CacheCapacity = 32`

---

## 4. 业务场景划分与分级交付策略

为了防止技术沉迷导致的“拿大炮打蚊子”，必须将使用场景明确切分为两个明确层级：

### 场景 A：HB 行为视觉系统的端侧轻量协作（小 MoE）
- **模型体量**：2B ~ 16B 激活参数轻量 MoE 模型；
- **资源要求**：NVMe 空间 2~8 GB，物理内存预算 1.5 GB；
- **性能预期**：15 ~ 35 tokens/s；
- **业务价值**：当客户端网络中断或云端网关限流时，端侧本地接管基本的意图分流、DOM/OCR 语法树解析与安全脱敏，保证人机行为交互流水线不中断。

### 场景 B：离线深智批处理引擎（超大 MoE / Frontier）
- **模型体量**：类似 Kimi K3 的 2.78T 超大稀疏 MoE；
- **资源要求**：高速 NVMe 专用盘（1.5 TB+），物理内存预算 8 GB ~ 32 GB；
- **性能预期**：5s ~ 25s / token；
- **业务价值**：
  - **离线夜间批处理**：下班后对企业全量日志、海量复杂合同、全工程代码库执行深度重构分析；
  - **涉密物理隔离网**：在绝对无法连接外部云端的军工/政企物理隔绝场景下，交付具备万亿级推理能力的单机桌面软件。

---

## 5. 研发阶段规划与工作包（WP）分解

| 阶段 | 代号 | 目标与交付物 | 验收标准 (Gate) |
| :--- | :--- | :--- | :--- |
| **Phase 1** | `WP-MOE-01-NATIVE` | **C99 纯原生推理核心封装**<br>抽取 `kimi-k3-in-c` 的核心 GEMM、mmap 流式专家加载器与 LRU 缓存，编译出标准 Win64 `DeepBaseMoE.dll`。 | 1. 独立 C 测试套件全绿；<br>2. 验证纯 CPU 下严格内存上限（<8.5 GB）；<br>3. 验证与 PyTorch 参考输出字节级完全一致。 |
| **Phase 2** | `WP-MOE-02-DELPHI` | **DeepBaseInference 契约桥接**<br>实现 `DeepBase.Inference.MoE.pas`，挂载进 `DeepBaseInference.dpk`，完成 IoC 注册与 `config.db` 联动。 | 1. D13.1 编译器 64 位一次性无警告通过；<br>2. `Test.DeepBase.Inference.MoE.pas` 单元测试与边界测试通过；<br>3. 内存释放后 0 泄漏（FastMM4 校验通过）。 |
| **Phase 3** | `WP-MOE-03-SERVICE`| **异步批处理与上层编排适配**<br>在 `DeepBaseServices` 中增加异步推理作业队列（支持长耗时任务的取消、进度汇报与快照保存）。 | 1. 在桌面程序中后台长时间运行无界面冻结；<br>2. 异常退出时显式安全关闭文件句柄，无锁死。 |

---

## 6. 执行纪律与质量门禁（遵守 AGENTS.md 规则）

按照本仓《连续执行纪律》与《非睿智轻量门禁规范-v1》，该能力建设必须满足以下硬门禁：

1. **G1 - 契约先行 (Contract First)**：
   - 必须先锁定 C ABI 头文件（`deepbase_moe.h`）与 Delphi 接口单元（`DeepBase.Inference.MoE.Types.pas`），严禁未定接口先写实现。
2. **G2 - 单一真相源 (SSOT)**：
   - 内存预算、模型路径、线程数必须统一走 `DeepBase.Config` 从数据库获取，禁止硬编码常量。
3. **G3 - 零依赖与无状态交付 (Stateless Deliverable)**：
   - 产出的 DLL 不得链接任何额外的 VC++ Redistributable 动态运行时（统一静态链接或使用标准 MSVCRT），保持单 EXE/单 DLL 干净分发。
4. **G4 - 真实测试证据 (Evidence Preservation)**：
   - 测试必须运行实际推理断言，保存 `TestResults/dcc64-moe-evidence.txt` 原始日志，禁止口头汇报 PASS。
5. **G5 - 架构无分叉**：
   - 严禁为了该功能单独拆出平行的 Inference 体系，必须无缝融入已有的 `IInferenceSession` 接口网格。

---

## 7. 待裁决事项（决策点）

请老板与核心架构团队审阅并裁定以下事项：

- [ ] **决策项 1（路线批准）**：是否同意将“MoE 专家按需磁盘流式分页”列为 `DeepBaseInference` 的第二本地引擎路线（与现有 ONNX Runtime 并列）？
- [ ] **决策项 2（模型选型重心）**：第一阶段是将重点放在 **“端侧小钢炮（2B~16B MoE）的低内存实时化”**，还是直接攻关 **“万亿超大模型离线批处理（Kimi-K3 规模）”**？（推荐：首期聚焦端侧中小 MoE 验证工程闭环，二期开放超大权重载入）。
- [ ] **决策项 3（仓库落地位置）**：Native C 源码是否放置在 `DeepBase/Libs/Native/DeepBaseMoE/` 源码内直接通过脚本构建，还是建立独立子模块仓后仅将编译产物纳入？
