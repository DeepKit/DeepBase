# DeepBase UI 文档索引

本目录包含 DeepBase 框架的所有 UI 相关设计文档。这些文档使用 Mermaid 图表生成，可在支持 Mermaid 的 Markdown 查看器中查看。

---

## 📑 文档列表

### **01 - 架构总览图** (`01-Architecture-Overview.md`)

**内容**：
- 整体架构概览（核心库、UI 控件、工具、云端服务）
- Tier 0/1/2 分层结构
- 模块依赖关系图
- 数据流向
- 编译依赖关系

**适用人群**：
- 项目经理：了解整体结构
- 架构师：理解设计决策
- 新加入开发者：快速上手

**图表数量**：5 个 Mermaid 图

---

### **02 - UI 控件体系结构图** (`02-UI-Controls-System.md`)

**内容**：
- 15 个 UI 控件的全景分类（MRU、i18n、Config、Selection、Utility）
- VCL 与 FMX 继承树
- 控件功能映射矩阵
- 控件与 Manager 的数据流
- 设计模式应用
- 控件功能对应表

**适用人群**：
- 前端开发者：选择合适控件
- UI 设计者：理解控件功能
- 集成工程师：规划集成策略

**图表数量**：5 个 Mermaid 图 + 1 个表格

---

### **03 - 数据流向与交互图** (`03-Data-Flow-Diagram.md`)

**内容**：
- 配置数据流（GetConfig/SetConfig）
- 国际化数据流（T/TN 翻译）
- 日志数据流（Log 记录）
- MRU 最近使用数据流
- 主题数据流
- 快捷键数据流
- 窗体状态数据流
- 完整应用启动流程

**适用人群**：
- Core 模块开发者：理解内部机制
- 性能优化工程师：识别瓶颈
- 集成测试人员：验证流程

**图表数量**：8 个 Mermaid 图

---

### **04 - 渐进式集成流程图** (`04-Integration-Workflow.md`)

**内容**：
- 8 步渐进式迁移流程详解
- 集成决策树（根据需求选择集成顺序）
- 集成检查清单（8 个阶段各 3 项检查）
- 风险评估与缓解方案
- 集成时间表（甘特图）
- 回滚计划与应急策略

**适用人群**：
- 项目经理：制定集成计划
- QA 工程师：验证各阶段
- 开发人员：按步骤实施集成

**图表数量**：6 个 Mermaid 图 + 1 个甘特图

---

## 🎨 图表渲染工具

这些文档支持以下工具查看和渲染：

1. **GitHub/GitLab**：原生支持 Mermaid 渲染
2. **VS Code**：安装 `Markdown Preview Mermaid Support` 扩展
3. **MkDocs**：配置 `pymdown-extensions` 的 superfences
4. **在线查看器**：https://mermaid.live
5. **导出图片**：
   ```bash
   npx @mermaid-js/mermaid-cli -i document.md -o document.png
   # 或使用 PlantUML 导出工具
   ```

---

## 📊 文档统计

| 文档 | 图表数 | 表格数 | 代码块 | 行数 |
|------|--------|--------|--------|------|
| 01-Architecture-Overview.md | 5 | 0 | 5 | ~216 |
| 02-UI-Controls-System.md | 5 | 1 | 6 | ~200+ |
| 03-Data-Flow-Diagram.md | 8 | 0 | 8 | ~165+ |
| 04-Integration-Workflow.md | 6 | 0 | 7 | ~200+ |
| **合计** | **24** | **1** | **26** | **~800** |

---

## 🔄 推荐阅读顺序

### 按角色分类：

**项目经理**：
1. 01-Architecture-Overview.md（整体认知）
2. 04-Integration-Workflow.md（制定计划）

**架构师**：
1. 01-Architecture-Overview.md（全貌）
2. 02-UI-Controls-System.md（组件设计）
3. 03-Data-Flow-Diagram.md（交互设计）

**前端开发者**：
1. 02-UI-Controls-System.md（控件库）
2. 03-Data-Flow-Diagram.md（数据流）
3. 04-Integration-Workflow.md（集成指南）

**后端开发者**（Core 模块）：
1. 01-Architecture-Overview.md（架构）
2. 03-Data-Flow-Diagram.md（数据模型）

**集成工程师**：
1. 04-Integration-Workflow.md（集成计划）
2. 02-UI-Controls-System.md（控件集成）
3. 03-Data-Flow-Diagram.md（数据验证）

**QA / 测试**：
1. 04-Integration-Workflow.md（检查清单）
2. 01-Architecture-Overview.md（系统理解）
3. 03-Data-Flow-Diagram.md（测试场景）

---

## 💡 使用建议

### 查看图表
- 使用支持 Mermaid 的 Markdown 阅读器（推荐 GitHub）
- 遇到渲染问题可复制代码块到 https://mermaid.live 在线查看

### 导出为图片
```bash
# 需要 Node.js 和 mermaid-cli
npm install -g @mermaid-js/mermaid-cli

# 导出单个文件
mmdc -i 01-Architecture-Overview.md -o 01-Architecture-Overview.png

# 批量导出
for file in *.md; do mmdc -i "$file" -o "${file%.md}.png"; done
```

### 更新维护
- 每次架构变更时应同步更新图表
- 保持版本号与主规范文档一?
- 检查链接引用的完整?

---

## 🔗 相关文档与 Efficient Human-AI Interaction 核心规范

> **【体系与规范定位声明】**  
> **Efficient Human-AI Interaction（高效 AI 人机交互体系）**定义 AI 与 Human 高效共同工作所需要的核心原则、交互规则、机器语义和产品实现边界。**Efficient Human-AI Interaction Specification（高效 AI 人机交互规范）**是其正式规范表达。**DeepBase** 是用于工程化实现和承载高效 AI 人机交互规范的 Delphi 软件框架。**HB** 是 DeepBase 中面向 Human 的统一人机交互承载与呈现基础设施，负责把高效 AI 人机交互体系中的语义、逻辑、状态、功能与交互行为，转化为 Human 可感知、可理解、可判断、可操作的交互。行为适配是 HB 的重要能力之一，但不是 HB 的全部。

### 高效 AI 人机交互规范分层结构（L1～L8）
- **L1：AI 人机认知哲学**：[`../EHAI.01.L1-人机认知哲学.md`](../EHAI.01.L1-人机认知哲学.md)（FROZEN v1.0 · P1~P12 认知哲学母源，源于 ASTO 理论）
- **L2：AI 交付原则**：[`../EHAI.02.L2-AI交付原则.md`](../EHAI.02.L2-AI交付原则.md)（FROZEN v1.0 · D1~D7 认知交付结构、四自质量检查框架）
- **L3：AI 人类介入原则**：[`../EHAI.03.L3-人类介入原则.md`](../EHAI.03.L3-人类介入原则.md)（FROZEN v1.0 · H/A/E 三轴模型、最小必要介入、承诺边界）
- **L4：通用 AI 交互协议**：[`../EHAI.04.L4-通用交互协议.md`](../EHAI.04.L4-通用交互协议.md)（FROZEN v1.0 · 判断协议、认知语素与选择语义）
- **L5：HB 人机行为适配基础设施**：[`../EHAI.05.L5-极简人类交互适配.md`](../EHAI.05.L5-极简人类交互适配.md)（FROZEN v1.0 · 认知投射与行为适配母稿）
- **L6：机器语义与介入基础设施**：[`../EHAI.06.L6-机器语义与介入.md`](../EHAI.06.L6-机器语义与介入.md)（FROZEN v1.0 · DeepBase 工程实现：DB-MSI）
- **L7：产品实现边界**：[`../EHAI.07.L7-具体实现边界.md`](../EHAI.07.L7-具体实现边界.md)（FROZEN v1.0 · 规范性产品绑定与符合性边界）
- **L8：现实效应与经验闭环**：[`../EHAI.08.L8-现实效应与经验闭环.md`](../EHAI.08.L8-现实效应与经验闭环.md)（FROZEN v1.0 · 现实效应回观与经验闭环）

> 旧名 `DeepBase-*-v1.md` 母稿及其历史版本已统一收进 [`../规范历史版本与对比库/`](../规范历史版本与对比库/)，
> 逐件封版时间与母本路径见该层 [README-版本对比台账.md](../规范历史版本与对比库/README-版本对比台账.md)；本索引只指现行名。

### HB 交互实现标准与下游接入资料
- **HB AI 选择式交互标准**：[`DeepBase-HB-AI-Choice-Interaction-Standard.md`](DeepBase-HB-AI-Choice-Interaction-Standard.md)（0–9 协议、1–7 多选扩展、Truthful State Machine）
- **AI 交付质量“四自”检查规范**：[`DeepBase-HB-AI-Delivery-Four-Self-Inspection-Standard.md`](DeepBase-HB-AI-Delivery-Four-Self-Inspection-Standard.md)（自营销/自承接/自成长/低客服验收标准、打分表与一票说明规则）
- **AI 偏好学习交互标准 [让我学习]**：[`DeepBase-HB-AI-Preference-Learning-Interaction-Standard.md`](DeepBase-HB-AI-Preference-Learning-Interaction-Standard.md)（4-A 交互母稿：偏好沉淀闭环、AI猜人确认、防过度泛化）
- **Core AI 人类判断记忆模型**：[人类判断记忆模型](../DeepBase-AI-Human-Judgment-Memory.md)（4-B 存储母稿：通用判断沉淀 Schema、场景指纹检索与注入）
- **通用大模型成本阶梯架构规范**：[成本阶梯架构规范](../DeepBase-AI-Cost-Optimization-and-Template-Tiering-Standard.md)（三级调用阶梯、本地模型暂缓；话术资产单一母稿在唤金 24）
- **HB 触点引擎与四自度量权威源**：[`../30.touchpoint.md`](../30.touchpoint.md)（触点契约、分级采样与四自验收 SSOT）
- **AsWish × 唤金共性现状资料包**：[`../archive/AsWish-HuanJin-DeepBase-HB-AI-Interaction-Commonality-Pack.md`](../archive/AsWish-HuanJin-DeepBase-HB-AI-Interaction-Commonality-Pack.md)
- **HB 通用语义交互组件设计资料包**：[`../HB-通用语义交互组件设计资料包-20261018.md`](../HB-通用语义交互组件设计资料包-20261018.md)（来源地图、两产品场景、组件/API/调用/证据与未验清单）
- **HB 交互样本与接入障碍补充包**：[`../HB-交互样本与接入障碍补充包-20261018.md`](../HB-交互样本与接入障碍补充包-20261018.md)（四个完整交互样本、未采用原因、依赖失效与恢复规则）
- **HB 承接核对与契约答复**：[`../HB-通用语义交互组件-承接核对与契约答复-20261018.md`](../HB-通用语义交互组件-承接核对与契约答复-20261018.md)（H-01–H-06 能力矩阵、最小公共契约、两份绑定样例、B-01 依赖答复）
- **EHAI 判读服务适配矩阵与语义摩擦登记**：[`../EHAI-判读服务适配矩阵与语义摩擦登记-20261018.md`](../EHAI-判读服务适配矩阵与语义摩擦登记-20261018.md)（`EHAI-NOTE-JUDGE-001` · 逐层适配矩阵、七项可恢复包络对照、E-1–E-8 摩擦与判定档位）
- **通用语义交互与判读适配优化总工单**：[WO-20261018-HB-JUDGE-001](work-orders/WO-20261018-HB-JUDGE-001-通用语义交互与判读适配优化总工单.md)（唯一总单，WP0～WP6；框架公共能力、AsWish 三入口、双产品试点与运行验收）
- **界面公共承载底座下放工单**：[WO-20261019-HB-UISHELL-001](work-orders/WO-20261019-HB-UISHELL-001-界面公共承载底座下放与AXIS消费工单.md)（OPEN；P0独立基础契约与盘点已复核，P1～P5未实施，真实组合保留A1/A2条件；实施入口与状态以原单为准）
- **HB Dock/悬浮/托盘 Flyout 面板平台底座（D0–D5 交付与契约索引）**：[`BRIEF-WO-20261204-DOCK.md`](work-orders/BRIEF-WO-20261204-DOCK.md)（对应工单 [`WO-20261204-DOCK-HB-面板平台底座工单.md`](work-orders/WO-20261204-DOCK-HB-面板平台底座工单.md)，涵盖 `Core/DeepBase.HB.Dock.Model.pas`、`Core/DeepBase.HB.Dock.Types.pas`、`VCL/DeepBase.VCL.HB.Dock.pas`、`VCL/DeepBase.VCL.HB.Floating.pas`、`VCL/DeepBase.VCL.HB.TrayFlyout.pas`、`VCL/DeepBase.VCL.HB.Splash.pas`、`VCL/DeepBase.VCL.HB.ToastStack.pas`）
- **HB 判读服务与承载边界规划**：[`../HB-判读服务与承载边界规划-20261018.md`](../HB-判读服务与承载边界规划-20261018.md)（判读服务 / 公共编排 / HB 承载三层划分、能力三态表、J-1–J-5 契约增量、C07 专项）
- **Jev 类判读适配·资料员交接索引**：[`../Jev判读适配-资料员交接-20261018/00-工程适配备忘与交接索引.md`](../Jev判读适配-资料员交接-20261018/00-工程适配备忘与交接索引.md)（当前工程状态、C01–C11 共同适配约束、四份接收方提示词入口、not_verified）
  - 01 给 HACI 资料员：[`工程观察与证据计划提示词`](../Jev判读适配-资料员交接-20261018/01-给HACI资料员-工程观察与证据计划提示词.md)（GG 五类案例的代码锚点、Q1–Q4 可证伪命题、三份反例要求）
  - 02 给 EHAI 资料员：[`逐层适配与一致性提示词`](../Jev判读适配-资料员交接-20261018/02-给EHAI资料员-逐层适配与一致性提示词.md)（逐层核对、E-1～E-8 当前登记与证据边界）
  - 03 给 DeepBase/HB 资料员：[`公共能力与承载交接入口`](../Jev判读适配-资料员交接-20261018/03-给DeepBase-HB资料员-公共能力与交互组件提示词.md)（现行 HB 规划、职责边界、C07 与证据范围）
  - 04 给 AXIS/AsWish 资料员：[`产品落点与试点提示词`](../Jev判读适配-资料员交接-20261018/04-给AXIS-AsWish资料员-产品落点与试点提示词.md)（各产品登记落点、领域绑定与试点计划）
  - 05 工程核对与待决事项：[`R-01–R-07`](../Jev判读适配-资料员交接-20261018/05-待裁定清单-20261018.md)（区分规范明文、工程契约、任务范围和真实数据授权；保留原文件名）
  - 06 跨域资料独立复核：[`核对结果与未验范围`](../Jev判读适配-资料员交接-20261018/06-跨域资料独立复核-20261018.md)

### 基础设计与集成指南
- 文档索引：`../00.00.DeepBase-文档索引-v1.0.md`
- 技术规范：`../03.03.DeepBase-4H-技术规范-v1.0.md`
- AI集成指南：`../02.quickstart.下游接入流程-downstream-integration.md`

---

## 📝 文档版本

| 版本 | 日期 | 文档数 | 变更 |
|------|------|--------|------|
| v0.3 | 2025-11-26 | 5 | 初版完成（包括索引） |

---

## 📞 反馈与建议

- 有问题？检查图表渲染器兼容性
- 图表不清晰？在 mermaid.live 上查看源代码
- 建议改进？提交 Issue 或 Pull Request

---

**最后更新**：2025-11-26  
**维护者**：DeepBase 开发团队  
**许可证**：与 DeepBase 相同
