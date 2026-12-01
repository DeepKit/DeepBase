# HB 视觉体系 HACI 对齐与 Decision Surface 强化规范 (HB-HACI-Visual-Alignment)

> **任务编号**：`WO-HACI-MIN-ALIGN-001`  
> **文档性质**：HACI 最小原则工程映射规范（UI/交互语义校准，非控件重构）  
> **目标工程**：DeepBase HB 视觉组件库 (`Core/DeepBase.HB.*`, `VCL/DeepBase.VCL.HB.*`, `FMX/DeepBase.FMX.HB.*`)  
> **前置法源**：[`docs/ui/DeepBase-HB-AI-Choice-Interaction-Standard.md`](DeepBase-HB-AI-Choice-Interaction-Standard.md)、[`docs/ui/00-Index.md`](00-Index.md)  
> **面向受众**：DeepBase / HB 视觉系统开发 AI  

---

## 一、最高定位：强化 Decision Surface（决策表面）

在人机协同智能（HACI）框架中，界面的核心定位不是单纯的信息展示板，更不是冷冰冰的聊天窗口，而是**人机协同的决策表面（Decision Surface）**：

> **Decision Surface 是 Human 快速建立全局理解、审阅 AI 候选并实施法定裁决的唯一主入口。**

### 1.1 核心设计哲学
- **AI 多想一步，Human 少输一点**；
- **AI 显影推理与依据，Human 掌握裁决与方向**；
- **拒绝黑盒输出**：严禁 AI 静默执行后直接甩出不可解释的终态结果，剥夺 Human 的知情权与认知线索。

---

## 二、HB 协同交互链路检查与对齐

检查当前 HB 控件体系（以 `THbChoiceDeck`、`THbCard`、`THbTerminal` 为代表）是否完整表达以下 5 阶段链条：

```text
┌─────────────────┐
│ 1. 当前对象     │ (Current Object: 明确当前处理的上下文目标是什么)
└────────┬────────┘
         ▼
┌─────────────────┐
│ 2. AI 理解      │ (AI Understanding: 结构化呈现 AI 对当前状态的分析与意图提取)
└────────┬────────┘
         ▼
┌─────────────────┐
│ 3. 候选方案     │ (Candidates: 1–7 动态候选空间，推荐项高亮但不自动绑定)
└────────┬────────┘
         ▼
┌─────────────────┐
│ 4. 决策依据     │ (Evidence & Rationale: 为什么推荐此项？依据的数据与上下文)
└────────┬────────┘
         ▼
┌─────────────────┐
│ 5. Human 选择   │ (Human Choice: 1–7 快速裁决 / 8 换一批 / 9 覆写 / 0 返回)
└─────────────────┘
```

**检查结论**：
- 现有 `THbChoiceDeck` 已非常出色地承载了第 3、5 阶段（`1–7` 动态候选、`8` 换一批、`9` 人类覆写、`0` 返回）；
- 需要强化的薄弱环节在第 2、4 阶段：必须使“AI 理解摘要”与“候选依据（Rationale）”作为一等公民在 Decision Surface 原生透出，让用户在按下按键前一眼看懂“为什么 AI 给出这些选项”。

---

## 三、利用已有资产的最小优化方向（禁止造轮子）

**严禁引入沉重庞大的全新控件。** 优先基于既有成熟组件实施最小视觉语义升级：

1. **复用 `0–9` 选择协议**：保持已冻结的键位语义 100% 不变；
2. **复用 `Candidate First`**：推荐候选不等于既定事实，永远允许自由选择；
3. **复用 `9 Human Override`**：保持自由输入与框架否定（Frame Rejection）通道畅通；
4. **轻量增强**：在 `THbChoiceDeck` 头部、卡片（`THbCard`）或条目上，提供紧凑的 Context & Reason 提示区（如 `SecondaryText` / `Badge` / `Tooltip`）。

---

## 四、补充 AI 协作状态视觉语义 (AI Collaboration Lifecycle States)

为了彻底根除“AI 突然跳出结果，让人莫名其妙”的失序感，HB 界面必须向用户清晰呈现当前协同所处的 **6 种标准 AI 协作状态**：

| 状态标识 | 语义名称 | 界面视觉表现 | 允许的操作与交互边界 |
| :--- | :--- | :--- | :--- |
| **`DISCOVERING`** | **发现** | 微光脉冲、中立状态标签（“正在梳理上下文...”） | 用户可随时 `Esc` 或 `0 返回` 中断；不阻塞主界面。 |
| **`PROPOSING`** | **建议** | 骨架屏渐变过渡为候选条目，呈现推荐理由 | AI 计算完成，组装候选集，准备呈现。 |
| **`AWAITING_CHOICE`** | **等待确认** | `ChoiceDeck` 激活，高亮数字快捷键 `1–7`、`8`、`9`、`0` | **核心等待态**：焦点驻留，禁止超时自动提交，静待人类裁决。 |
| **`EXECUTING`** | **执行** | 微进度条、不可重复点击遮罩、明确动作提示 | 正在实施选定动作；支持通过急停开关（Kill Switch）紧急中止。 |
| **`COMPLETED`** | **完成** | 成功微勾（Checkmark）、简要执行回执卡片 | 动作落地，记录证据哈希；提供平滑流转到下一阶段的入口。 |
| **`FEEDBACK`** | **反馈** | 差异显影卡、反思卡片、偏好确认 | 呈现预期与现实的偏差（Difference），收集人类评价与经验沉淀。 |

> [!IMPORTANT]
> **视觉呈现纪律**：
> - 状态流转应当是轻盈平滑的，严禁整页全屏闪烁或频繁弹出阻塞型模态对话框（Modal Dialog）；
> - 状态变迁必须与数据层状态机严格绑定，杜绝“界面显示完成但实际后台执行挂死”的掩耳盗铃现象。

---

## 五、交付 HB 视觉体系开发 AI 的自查与最小优化清单

HB 开发 AI 在承接本规范时，应遵循以下工程约束：

### 5.1 开发 AI 必填自查表
- [ ] **代码现状核查**：审查 `DeepBase.HB.Core.pas`、`DeepBase.VCL.HB.Controls.pas` 及 `DeepBase.FMX.HB.Controls.pas`；
- [ ] **差距分析**：核对现有 ChoiceDeck 与 Card 组件是否具备设置 AI 状态（`StateBadge` 或 `StatusText`）与展示 `Rationale`（依据）的属性；
- [ ] **最小修改方案**：
  - 仅在现有数据结构上增加或对齐 `Reason` / `EvidenceSummary` 字段渲染；
  - 映射 6 种状态枚举（可映射到现有卡片或窗体的主题色/小图标中）；
  - **严禁修改既有按键分发逻辑**，确保 `0–9` 单测全量绿灯；
- [ ] **跨端一致性**：确保 VCL 端与 FMX 端 API 与视觉语义同步一致。

### 5.2 验收合格标志 (Acceptance Criteria)
1. **AC-HB-01**：在 Decision Surface 界面上能够完整看清“当前对象”、“AI理解”、“候选集”、“推荐依据”四要素；
2. **AC-HB-02**：界面具备清晰表达 6 种 AI 协作状态的能力，无黑盒突兀跳转；
3. **AC-HB-03**：现有 HB 视觉自动化测试与按键响应测试全绿，代码无架构分叉。
