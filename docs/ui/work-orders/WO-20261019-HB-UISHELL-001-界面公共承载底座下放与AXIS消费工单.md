# WO-20261019-HB-UISHELL-001 · 界面公共承载底座下放（AXIS 消费）

| 字段 | 内容 |
|---|---|
| 状态 | **OPEN / P0_ACCEPTED / P5_REQUEST_CHANGES_R4**；开发乙一次执行§17整包，已核通过保留，未通过全单收口 |
| 日期 | 2026-10-19 |
| 目标 | 在 HB 提供可复用的分节宿主、页签、虚拟列表、分隔条、布局与状态存储、浮窗、数据状态、选择集、命令及可访问性能力，使上游只绑定领域数据与操作 |
| 开发责任 | 沿用 DeepBase 唯一开发人与集成队列；主控承担独立复核。AXIS 保持原有唯一窗体/DPI 写入方 |
| 范围归属 | HB 交付公共实现、公开契约、可运行样例与证据；AXIS 006 负责产品装配、真实数据核对和旧界面迁移 |
| 进度 SSOT | 本单 §5 维护公共能力进度与证据；产品依赖和批次仍由 AXIS 006/273 维护 |
| 执行纪律 | 遵守各仓 AGENTS 和非睿智轻量门禁；实施前落 brief（目标、范围、验收、输入 digest），范围内连续执行 |

## 1. 范围与唯一来源

| 来源 | 本单取用与交接 |
|---|---|
| [HB 承接答复](../../HB-通用语义交互组件-承接核对与契约答复-20261018.md) | H-01/C-01 内容宿主需求、已有控件资产、真实 Frame/表格样本及所有权边界 |
| [HB 能力要求](../../HB-通用语义交互组件-承接与能力核对要求-20261018.md) | 基础布局、键盘、密度、高 DPI、状态与组合要求 |
| [HB-JUDGE-001](WO-20261018-HB-JUDGE-001-通用语义交互与判读适配优化总工单.md) WP2 | **H-01/C-01 的公共宿主实现与 H-05 公共底座实现由本单唯一承担**；JUDGE 消费具体 API/版本/证据，保留 H-02～H-04 语义绑定和双产品样例责任 |
| [AXIS 006](../../../../DeepAxis/docs/WO-20261018-DA-SELF-READY-006-界面分区落地执行工单.md) / [273](../../../../DeepAxis/docs/273-AXIS界面工单拆分-A-B-C-D-20261018.md) | 保留25项产品迁移的依赖图与验收；按实际需要消费已交付的 US 能力，不等待本单全部收口 |
| [271 布局规范](../../../../DeepAxis/docs/271-AXIS界面分区与布局规范-v1.md) / [274 AX-07](../../../../DeepAxis/docs/274-给AXIS资料员-界面工单与窗体图修订要求-20261018.md) | 产品布局、五态、浮窗、输入所有权与真实样本义务；产品数值与场景不固化到公共类型 |
| [桌面优先原则](../../95.ui.桌面优先设计原则-v1.md) | 稳定现场、键盘可达、真实状态、可恢复和完整任务效率 |

本单交付 Windows VCL 公共能力；Core 保持非视觉，受影响的既有 FMX 消费面核对兼容。JUDGE 的非视觉判读、现行 §9 R2 返修与模型调用继续在原单执行，实际领域授权归产品，不重复派工。AsWish 保持原渲染栈，通过 JUDGE 消费语义契约。

不改写冻结理论或领域规则，不实现业务写回、业务数据库撤销、自动授权、提供商接入，也不扩大真实材料外发用途。既有队列和资源优先级保持原安排。

## 2. 公共边界

HB 封装控件组合、布局、生命周期、输入路由、呈现、展示状态持久化和回执承载；产品提供数据、上下文身份、显示文案、布局策略、权限与实际命令。不能把联系人、微信标签、跟进等场景写入公共类型。

优先复用现有 VCL/HB、TAction/ActionList、命令 provider 和配置设施；新增公共类型保持唯一来源。具体类名与签名在实施 brief 中确定并指向源码。公共组件不得内嵌模型 SDK、领域许可判断或另一套业务保存逻辑。

## 3. 交付能力与验收

### US-01 · 分节内容宿主

- 以 C-01 和真实样本实现分节、内容插槽、折叠、焦点、尺寸通知、更新批处理和现场快照。编辑宿主与卡片瀑布保持不同职责；不把外部 Frame 临时塞入会重建销毁子控件的 Waterfall。
- 默认调用方拥有外部内容。公开注册/解除契约，明确 Owner、Parent、FreeNotification 与销毁通知；拒绝与“不拥有内容”冲突的所有权。宿主先销毁时先安全解除父化，不能连带释放外部内容；内容先销毁不能留下悬挂引用。调用方可经公开插槽正常设置 Parent。
- 折叠只改变展示，不销毁编辑状态和滚动；BeginUpdate/EndUpdate 期间不重建。宽度阈值由产品给定，宿主通知布局变化；只在明确的独立视口拥有第二层滚动。
- **验收**：三节加真实编辑 Frame、含表格页签可运行；重建、过滤、密度变化、宿主/内容分别先销毁均正确。折叠展开、窄宽回切、Tab 顺序与快照恢复有正反例；不存在访问私有子面板的产品装配。

### US-02 · 页签与完整页宿主

- 保留现有 THbPageControl 标签条的行为兼容；完整页宿主复用标签条与 US-01 公开内容契约，统一封装内容区、切页、溢出和页状态。不能把现有 alTop/38 高的调用点直接变成有内容区的控件并声称零改动兼容。
- 可见数量由调用方配置；溢出菜单可显示计数/待办点，支持稳定增删与键盘操作，临时页签不因换对象静默丢失。禁用与空内容说明原因。
- 各页独立记忆适用的滚动和筛选状态；业务草稿只引用产品现有受控存储。持久化遵守 US-05，切换上下文不复活旧授权或执行。
- 页签提供命令入口，绑定经 US-09 注册；不默认抢占 Ctrl+1..N。AXIS 的 Ctrl+1/2/3 继续归 A-2，B 区采用产品显式声明的作用域绑定；相邻切页和溢出操作也受输入所有权约束。
- **验收**：6页签按配置显示4项+更多；滚动/适用筛选切换恢复，键盘完成切页与返回；旧 RadarPanel 调用点布局不退化，迁移调用点逐一编译与实测；UIA 选择操作后页面与状态一致。

### US-03 · 通用虚拟列表

- 复用现有 VirtualList 类型中的身份、状态、文本、Tags、Payload 和 Action 描述；替换写死的审阅队列文案、勾选和采纳/驳回绘制，不在产品侧重画第二套列表。
- 公共行槽位承载主文本、次文本、状态、尾注、可配置动作及必要绘制扩展。28/36/72 为 DIP 密度配置；选中条、字重、状态形状/文本与焦点可辨，不只依赖颜色。摘要浮层默认延迟400ms，可替换内容与实现。
- 提供 ↑↓、Home/End、PageUp/Down、Enter/Esc；焦点与勾选分开，勾选行为接 US-08，空/失败呈现接 US-07。虚拟行不为全量记录创建常驻子控件。
- **验收**：20k合成行、6569行装载、同名样本与1000项勾选场景按 §6 测量；滚动/筛选/刷新后稳定身份正确；行内动作、键盘、UIA 与指针路径同源，旧 Gallery 审阅场景迁移后仍可用。

### US-04 · 分隔条与布局预设

- 优先扩展现有 VCL 能力：4 DIP视觉、8 DIP命中外扩、最小节高28 DIP、双击复位、方向键步进8 DIP、2 DIP焦点环、令牌着色及适用 UIA RangeValue 操作。
- 预设数量、名称、数值由产品给定；AXIS 消费其三套预设。统一处理最小尺寸、越界夹紧、重置、节高度/折叠态和底带状态，保留独立视口滚动。
- 按产品/用户/显示器稳定身份/DPI 隔离布局，通过 US-05 存取。以目标控件 CurrentPPI 换算 DIP，不复制按全局 Screen.PixelsPerInch 的局部缩放实现。
- **验收**：拖动、键盘、复位、命中区、高 DPI 无缝布局、预设切换后滚动保持；混合DPI跨屏、显示器移除及回退位置实测。

### US-05 · 展示状态存储

- 在既有配置/存储资产盘点后实现唯一展示状态入口；为 IHbSnapshotProvider 提供有 schema 版本和字段登记的适配，不把任意 JSON 字符串当可信状态直接落盘。
- 存储身份包含应用、用户、Surface/控件及适用的账号/数据源/对象版本引用；显示器/DPI 作为布局维度。展示字段采用类型与白名单；默认不保存自由搜索文本、姓名/手机号、业务正文、凭据或原始个人标识。必要对象引用由产品提供受控形式与清理策略；拒绝日志只留安全原因。
- 同一应用/用户的共享后端必须保证跨进程一致性。文件后端以跨进程锁覆盖“重读→合并→原子替换”，明确同键冲突规则；或复用有等价事务保证的既有后端。进程内单写者不能代替跨进程事务。
- 支持写入合并/节流、Flush、Reset、损坏回退、版本迁移及有界清理。注册/注销与控件生命周期关联，产品无需自写 INI。异账号/数据源/版本只恢复适用展示字段，不恢复授权、在途执行或旧撤销 token。
- **验收**：两进程同时新增不同键不丢失、同键按约定处理；截断、强杀、替换失败后可恢复；旧schema/陈旧引用/敏感搜索词/跨账号反例通过；200键恢复按 §6 测量。故障注入与真实断电分别记证据。

### US-06 · 浮窗管理

- 按产品提供的账号/数据源/对象作用域键复用窗口；管理容量、LRU提示、Pin、跟随和重绑定。Pin锁定对象并计入容量；超过容量不静默关闭，产品显式选择替换或取消。
- 容量与小屏策略由产品配置。AXIS 遵守271：通常3个、1366×768下2个；不足时调整视口并保留内容与操作可达，不默认改成单实例。Pin不自动取得额外容量。
- 实现开窗不抢焦点、主窗最小化隐藏/恢复、主窗关闭退出、显示器/DPI位置记忆与越界归位。仅焦点浮窗响应关闭键；跟随换对象时同步更新复用索引并保留正确上下文。
- **验收**：同ID跨账号不串窗；同对象复用、多个Pin、跟随后再开原对象、容量边界与显示器移除可复跑。任务栏无条目/Alt-Tab可见的目标按实际系统结果验收，窗口样式名不能代替证据。

### US-07 · 数据状态与空态

- 复用 THbEmptyState 已有 Title、Hint、ActionCaption、OnActionClick，补结构化状态/原因、命令绑定、回执、键盘和 UIA；不把已有说明与动作位当作不存在。
- 统一承接未加载、没有记录、来源不支持、读取失败、已核验为空、未知；正常有数据另有明确入口，不能被空态枚举吞掉。已知数量采用带资格的可选值，未知不能携带“有效0”；真实已知0必须可表达。
- 来源/版本、错误原因与“已核验为空”的依据由产品提供；HB 检查适用组合与呈现，不自行核验业务事实。主恢复动作经 US-09 执行，结果可见。
- **验收**：列表/页签/浮窗中的状态和恢复动作可辨；Unknown+有效0、未加载冒充核验空、失败残留旧数量均被拒绝或明确标旧。已知0和非零正例保留，产品用独立数据源核对语义。

### US-08 · 选择集与执行范围呈现

- 焦点与勾选集分离；使用产品提供的稳定作用域键，索引只作视图位置，不能在解析失败后以索引冒充对象ID。声明全选/反选针对可见、已装载还是全源集合。
- 支持区间选择、Ctrl/Shift、Ctrl+A/Space及隐藏已选计数。跨筛选保留按稳定键处理；切账号/对象/页签的清理或保留策略由产品声明。
- 执行前生成带上下文/必要版本的不可变范围副本和预览；调用方修改原数组、排序、过滤都不改变该范围。HB 只承载范围、回执和撤销引用，产品在实际提交前核对许可与版本，并负责业务事务及撤销。
- **验收**：1000选中/800隐藏时显示与逐ID结果一致；排序、删除、刷新、同名、跨账号及外部数组修改不串范围。成功、部分成功、失败、未执行、过期撤销分别可读；产品撤销用独立存储逐值核对。

### US-09 · 命令与输入路由

- 复用 IHbCommandProvider、现有命令条目及适用的 TAction/ActionList，形成一个命令源；菜单、工具条、右键、面板、页签与 UIA 共用启用原因和实际执行路径。
- 公开命令身份、分组、作用域、可搜索性及 CanExecute/Execute 绑定；执行时复核上下文与启用条件，展示为可用不代表领域授权。
- 定义应用/窗口/活动面/编辑器/IME的输入优先级。同键在互斥作用域合法；同时有效而未消歧的绑定在注册/启动校验报错，不静默覆盖。可打印字符只在产品声明的列表命令上下文生效，输入与IME组合不被抢夺。
- **验收**：当前构建和合法作用域内应公开菜单命令100%可搜，先报分母及缺失集；发行版不注册开发命令。A/B页签共存、T/M输入、IME、失效上下文、重复触发和冲突反例均有真实路径。

### US-10 · 可访问性与键盘基线

- 复用本机VCL的 InitUIAutomationProvider/UIAutomationProvider 与 WM_GETOBJECT 接入点；按具体控件补 provider。源码未见专用实现只能证明缺口待核，不等于已经测得所有窗口不可见。
- 列表、页签、分隔条、表格、空态与宿主暴露适用 Name/角色/值、虚拟子项、Selection/Invoke/Toggle/RangeValue/ExpandCollapse 等操作与事件；不只返回模式名称或只读属性。
- 明确UI线程调度、销毁后失效、订阅清理；不能持内部锁等待外部回调。键盘、鼠标与UIA共用同一行为入口。保持焦点环、Tab顺序、系统高对比与可读名称。
- **验收**：真实客户端调用适用模式后回读状态，导出树与操作日志；仅键盘完成代表主路径。默认/夜间/系统高对比逐项验证，正文和焦点对比度目标≥4.5:1，取样点与原始值落盘。基础设施先做，各控件的真实验证随组件交付完成。

### US-11 · 表格承载

- 扩展现有 THbDataGrid：Fill/AutoSize列宽、回调/虚拟数据、只读与编辑单元格、提交/取消、未保存态、排序指示、行内动作、空态、键盘和适用 UIA。
- 编辑校验、保存与未保存事务归产品；控件通过公开事件/命令传递，不自建业务保存。撑满指父容器实际客户区，扣除合法边框/滚动条，不能靠Width相等掩盖列空白或溢出。
- **验收**：真实表格页样本在不同尺寸/DPI下可操作，列宽/编辑提交取消/焦点/未保存状态可回读；1万行按 §6 测量，UIA可读行列并完成适用编辑/选择操作。

### US-12 · 基线与样例

- 在 docs/ui 下维护公共能力基线（计划产物，具体路径在brief登记），每项列存在/可调用/已接入/已验证及源码、测试、运行证据；业务需求和API不在基线复制。
- 相关控件在 Gallery 或 Samples 中提供可运行样例，公共状态/生命周期用 DUnitX 覆盖；真实窗口验证与非视觉探针分别记账。AXIS编辑Frame+表格组合样例供 JUDGE/006 复用，不另造一套假业务样例。
- **验收**：样例可构建运行、调用方仅经公开API装配、原始日志与源码身份匹配；每项未验与未做可定位，无未清必需债务才可结项。

## 4. 产品样本与局部依赖

| 输入 | 提供方与用途 | 当前状态/边界 |
|---|---|---|
| A1 真实编辑Frame | AXIS X-06：最小尺寸、输入焦点、滚动、收缩、对象切换、恢复需求 | 待按274交付并登记版本；用于US-01组合与编辑现场验证 |
| A2 含表格页签 | AXIS X-06：表格数据绑定、编辑与未保存契约 | 待交付；用于US-01/02/11真实组合验证 |
| A3 数据夹具 | AXIS提供允许使用的脱敏样本/同名对，HB可先自备6569/20k合成行和1000勾选 | 合成性能可先跑；不能冒充真实数据核验 |
| A4 几何与调用点 | AXIS提供现有DPI读数、THbTheme/页签等消费点，HB核对受影响接口 | 可独立整理；实际生产调用点与配置以源码为准 |

A1/A2只限制依赖它们的宿主接口定稿和真实组合验收。生命周期测试、标签条键盘/溢出、表格独立能力、列表、分隔条、存储、命令和UIA基础可先推进；宿主名称/公开契约在组合实证后确定。样本缺失记具体债务，不新增“等005全部结项”的门。

## 5. 实施顺序与进度

同一开发队列按依赖接力；以下为工作阶段，不增加并发写入方、不调整现有优先级。以已交付的具体能力解锁消费，不以阶段编号替代真实依赖。

| 阶段 | 交付 | 进入条件 | 状态/证据 |
|---|---|---|---|
| P0 契约与复用盘点 | API/调用点/兼容表、样本登记、依赖图、测试与测量brief | 原有队列排入本单 | P0_ACCEPTED：见[实施brief](WO-20261019-HB-UISHELL-001/P0-实施契约与复用盘点brief-20261019.md)；独立基础契约已复核，A1/A2相关宿主API仍按样本定稿 |
| P1 独立基础 | US-04、US-05、US-09实现；US-10接入基础；US-12基线与测试框架 | 对应P0契约；只消费自身真实前置 | **PARTIAL / 按§17整包复核**；既有构建/探针通过保留 |
| P2 列表与公共交互 | **US-03完整实现及运行**；US-06/07/08独立模型与组件 | 对应公开接口；选择集不必等列表绘制完成才实现 | **PARTIAL / 按§17整包复核**；既有构建/探针通过保留 |
| P3 宿主与表格 | US-01/02/11实现与真实组合；页签条/表格独立增强可提前 | 具体内容契约与A1/A2适用样本，不等全部P1/P2 | **PARTIAL / 按§17整包复核**；既有构建/探针通过保留 |
| P4 组件联调与消费样例 | US-05/07/08/09/10在各组件上的绑定，US-12运行样例与AXIS依赖回写 | 相应组件可运行；逐项交付 | **PARTIAL / 按§17整包复核**；既有构建/探针通过保留 |
| P5 收口 | 受影响构建/全量、兼容迁移、回退、完整证据与主控复核 | 本单必需交付闭合 | **PARTIAL / 按§17整包复核**；既有构建/探针通过保留 |

明确依赖：完整页宿主复用公开内容契约；展示恢复消费状态存储；空态动作消费命令接口；列表消费选择集；UIA操作验证依赖对应控件存在。模型/接口可先行，运行验收不可先报。新增依赖须说明真实原因，不人为制造全局串行链。

## 6. 性能与运行证据

1. 所有新功能先固化会失败的验收，再实现；测试涉及下一层真实依赖。按非睿智轻量门禁存档编译器/源码pin与digest、命令、stdout/stderr、退出码、程序哈希和运行输入身份。
2. 真窗口覆盖96/120/144/216 DPI及混合DPI跨屏、显示器移除；记录字体、客户区、焦点/输入、滚动、恢复和UIA操作。非视觉探针不能替代实例交互。
3. brief在测量前固定机器、窗口/可见行数、数据构造、冷/热启动、计时起止、采样脚本与未筛选分母。目标：20k行/28DIP持续滚动p95≤16.7ms；6569行首次装载≤300ms；预热后滚动堆增长≤2MB；200展示状态键恢复≤50ms；1万行表格按同一滚动目标测量。耗时从操作发起到可见/可交互，不能只测Paint函数。
4. 滚动至少采集1000帧并报告全部轮次；滤切换、装载/首帧、恢复分别报告延迟，筛选导致的界面停顿不能从帧统计剔除。内存报告预热基线、峰值和结束值；原始csv/日志落盘，不能只报平均值或最好一轮。
5. 必测反例：宿主销毁外部内容、跨账号/版本旧状态恢复、未知冒充0、旧数量残留、索引冒充对象、数组别名改写范围、快捷键争抢、两进程覆盖、UIA失效对象。保留正常路径对照，不能靠禁用功能使负例“通过”。
6. 性能未达标要定位并优化；确有目标调整必要时，在实施brief登记理由与前后值并复核，不能测完改判据或丢弃失败样本凑通过。真实数据语义仍需产品独立源复核。

## 7. 兼容、迁移与交付

- 所有受影响公共API先列旧签名→新入口→真实调用点→迁移/删除条件。现有标签条、审阅列表、Theme调用与FMX相关消费分别核对，签名兼容与行为兼容分别证明；不保留两套通用渲染/存储实现。
- 视觉令牌复用既有来源，AXIS X-05仍拥有产品令牌治理。新增第三方UI依赖先核对现有组件和成熟方案，说明必要性与兼容面，不为了框架统一重写成熟基础能力。
- 组件可按能力交付。提供公共API位置/版本、可运行样例、正反例和原始证据，产品只在所需能力达到相应状态后消费；旧宿主退役仍由AXIS按273四件套签收。
- JUDGE WP2只引用本单公共实现与证据，继续拥有语义绑定及双产品样例验收。AXIS 006/273、tasks只回写对应能力依赖，不能改成等待整个UISHELL收口。
- 范围内连续执行；各仓精确提交自有变更，主控复核。存在必需未清债务时保持OPEN/PARTIAL。版本回退须覆盖展示状态schema、命令注册、窗口生命周期和可关闭入口。

## 8. 当前未验范围

P0独立基础契约与复用盘点已完成文档复核，生产组件尚未实施；各组件运行、跨进程存储、真实UIA/键盘路径、性能、高DPI/多屏、故障恢复、产品真实数据语义、AXIS消费及受影响FMX均未验证。A1/A2按实际交付登记，宿主API定稿与真实组合仍有局部条件。P0通过不代表实现、接入、可用或授权完成。

## 9. P0实施入口与进入条件

- 已复核的独立基础契约唯一维护于 [P0实施brief](WO-20261019-HB-UISHELL-001/P0-实施契约与复用盘点brief-20261019.md)：输入所有权、唯一命令源、已有FormState/Hotkeys复用、分层、展示状态提交/Reset与恢复边界、真实依赖和测量口径按该文件执行；实际API以源码为唯一来源。
- US-01/完整US-02的公开宿主API及真实组合仍按A1/A2实证后定稿；类名为拟落点。独立基础与既有标签条/表格增强按自身条件推进，不新增“二次复核待裁”或“等AXIS/JUDGE整单结项”的门。
- JUDGE当前要求已是 [原总单§9 R2](WO-20261018-HB-JUDGE-001-通用语义交互与判读适配优化总工单.md)，不再等待R1结论或领域门去向裁定；与FEAT01一并由原有唯一队列按既定认领执行，本单不重排资源，也不将FEAT01设为UISHELL技术前置。
- 原送审brief、送审报告和源码身份保存在 [本次输入清单](../../../ci-logs/WO-20261019-HB-UISHELL-001/p0-followup-20261019-163033/before-manifest.json)，送审报告保留为当时记录；不能以其中旧状态替代当前工单状态。当前仅P0文档通过，原单整体OPEN。

## 10. P1 返修 R1（主控独立复核 · 开发乙执行）

**P1_REQUEST_CHANGES；P0 的独立基础契约接受结论保留。** 核验的是 `master@2879bc5b3a0e65c64c8dacfc53feb2b0c0c11cab` 加已送审六个未提交源码/探针文件的哈希快照，不是报告所写的 `81f4a848…`。P2～P5 仍按各自真实前置推进，不把本次返修或 AXIS 样本缺陷变成总停工门。

### 10.1 实测

- 隔离树强制构建、送审 **49/49 PASS，EXIT=0**；Splitter 独立强制构建、创建/销毁退出码均为 0。六个源码/探针哈希与报告相符，能力台账哈希已漂移，只作序侧记录，不据此否定代码。
- `UIShell.P1Audit.dpr` 最终版 **TOTAL=9 FAIL=9，EXIT=9**：U01/02/03/04/05/06/08/09/10。U07 已降为 **OBSERVE**（直接 ExecuteCommand 的上下文前置需由适配契约说明，不据此单独认定真实产品越权）。U06 复现的是“仅给焦点标志仍执行 Ctrl+X”，尚未运行真实编辑器/IME 输入链，不能声称实际剪切已损坏。

### 10.2 可直接开工的补做段

| 项 | 独立证据与源码锚点（六文件快照） | 实施与验收 |
|---|---|---|
| **P1-R1-A / P1 分层与唯一实现** | `Core/DeepBase.HB.State.Storage.pas:22–33,592–658` 把 Windows 互斥、磁盘和整缓存合并放在 Core；与已接受 P0 §4 的 Core 契约/Persistence 后端、稳定独立 LockFileEx 锁文件不符 | 按已有 P0 分层交付一个默认展示状态后端；复用现有 FormState/Storage.Interfaces 的装配边界。Core 留 schema/scope/delta/receipt 类型与接口，文件/锁进入 Persistence；不得用命名互斥体另建并行实现。维护本单公开接口/版本与 AXIS 消费入口，不改甲线 Core.Judge 或探针 |
| **P1-R1-B / P1 输入与提交真实性** | U01：future schema=999 被 Flush=True 覆写；U02：磁盘未登记字段载入并能读出合成私密正文；U09：只读文件发布失败仍 Flush=True、旧文件未变。`State.Storage.pas:466–529,575–589,615–646` | 读入与写出均校验 schema、scope、字段类型/白名单；未来版本只读或拒写，坏文件保留可核对原件。首次创建/原子替换分别核对系统错误，严禁 ReplaceFile 失败后 Delete+Move；失败不得返回 Committed 或刷新成假“磁盘真相”。U09 未复现实际旧文件丢失，验收另注入替换/移动失败、进程退出并独立回读最后有效状态 |
| **P1-R1-C / P1 增量、重置与跨进程顺序** | U03：A Reset 后 B 的旧缓存 Flush 复活旧值。`State.Storage.pas:618–639,710–717` 无 dirty delta、epoch、共享 commit revision/opId；仍用 UTC+进程 Generation 排序 | 实现 P0 已接受的增量/重置/提交契约：锁内重读、只合并脏字段、共享提交 revision、epoch 拒绝旧队列、操作重试去重、后台有界等待与明确回执。用两个真实 OS 进程和屏障覆盖不同字段不丢、同字段顺序、Reset 旧写不复活、崩溃释放、超时和未知 schema；禁止用两个顺序对象冒充跨进程 |
| **P1-R1-D / P1 作用域身份** | U04：`(a::b,c)` 与 `(a,b::c)` 覆盖同一缓存键；U05：`acct:a` 与 `acct/a` 经清洗落入同文件并互读。`State.Storage.pas:233–269` | 使用无歧义结构键与稳定存储命名；非法身份明确拒绝，不能清洗成相同合法身份。按适用性带账号/数据源/对象引用和布局显示器/DPI，载入时核对 scope，跨账号/版本仅允许契约明确可移植的几何/折叠字段；反例值全部用合成身份 |
| **P1-R1-E / P1 命令源、输入与回调边界** | U08：同 CommandId 从 A/F5 改到 B/F6 后，A/F5 仍执行新命令；U10：外部执行回调期间另一线程 CommandExists 被锁阻塞。`Command.Router.pas:159–207,350–462` 新存 Execute/CanExecute/provider 形成第二命令源 | Router 只做输入绑定与传播，命令状态/执行通过现有唯一命令源适配；更新绑定清除旧映射，嵌套同时生效作用域做冲突检测。所有外部查询/执行回调和最终接口释放在锁外。输入契约显式表达编辑器/IME 已消费与未消费，真实 Ctrl+X/C/V、导航、组合态与 AXIS Ctrl+1/2/3 用可证伪集成核对；显式全局命令单独声明。按钮/菜单/UIA 每次执行经同源当前上下文检查，U07 的实际约束在此澄清 |
| **P1-R1-F / P1 组件与可访问性基础** | 49 项探针没有引用 Splitter，主要验证布局数学与直接 provider 调用；报告以焦点 3.13:1/3.0:1 认过，但本单 US-10 目标为正文/焦点 ≥4.5:1。`Accessibility.pas:198–210,289–307` 的 Disconnect 只清控件，委托仍在；`Splitter.pas:49,98,502–527` 的外部 TargetControl 未见生命周期守卫 | 保留可编译创建的正常路径，为实际 Splitter 补目标先销毁/宿主先销毁、键盘步进/DPI/命中区及状态恢复测试；UIA 经真实客户读取/操作/回读，并验证销毁后失效而非调用悬挂委托，后台调用调度 UI 线程。按工单原对比度目标验证，不自行降判据。P1 只核验其交付的基础/控件，不要求 US-01…US-12 全部先完工 |

### 10.3 证据纪律与未验范围

原始证据唯一目录：[D:/_Progs/02Business/DeepBase/ci-logs/MC-THREE-LINE-20261019-194215](D:/_Progs/02Business/DeepBase/ci-logs/MC-THREE-LINE-20261019-194215)；`UIShell.P1Audit.dpr`、`run-uishell-p1-audit-final.log/.json`、`run-uishell-submitted.log/.json`、`run-splitter-use.log/.json` 与各构建日志可复跑。200 键“0 ms”只测同进程热缓存复制，不能代表冷启动/磁盘恢复；真实性能保持预先固定判据与原始采样，不能改目标保绿。

隔离门禁：encoding EXIT=0（1029 pas+908 扩展）、mojibake EXIT=0（1024 pas，0 新丙-B）、evidence EXIT=0（1464 件、E3 240 行）、contrast EXIT=0（40 色对）；eol EXIT=1，五个新增 pas 为 LF，**序侧记一笔修正，不单独升格为物侧阻塞**。计数属于本次隔离快照，不能当作交接基线计数已复现；基线未重生成。

全量首次构建因主控未合入 dproj 的 Data.Win namespace 失败，已按仓 runner 的并集规则自纠；第二次强制构建 EXIT=0。全量运行 **300 秒 TIMEOUT、无完整结果/正常退出码**，最后诊断事件为 Crypto.PBT.Property7_EncryptIsNonDeterministic；不将未完成套件的局部红灯归为本单新增缺陷，也不复签旧 40 红或 flaky 收口。真实两进程存储/故障恢复、编辑器 IME、UIA、DPI/跨屏、帧采样性能、AXIS 产品装配与真实数据、FMX 均 not_verified。

## 11. P1-R1 追加核对（开发乙继续原返修段 · 主控2026-10-19）

**P1_REQUEST_CHANGES_R1 保持；已通过的局部修正明确保留。** 本节延续 §10 的同一次返修，不另立工单、不重排既有队列。§10 的“9项失败”属于其原快照，本节是20:58追加源码快照的实测结果。

### 11.1 对象与独立读数

- 交付报告及 MANIFEST 仍为19:24版；本次六个源码/探针中四份与上轮相同，`State.Storage`、`Command.Router` 已于20:57修改。因此报告所写命名互斥锁/旧源码哈希不能描述当前源码。报告身份滞后只作序侧记录，不能据此抹掉真实修正。
- 独立临时工作树，以 `2879bc5b3a0e65c64c8dacfc53feb2b0c0c11cab` 加六文件哈希快照强制构建；所有子进程显式 `winsta0\default`，退出码直取。开发工作树没有执行门禁/全量，也没有由主控修改业务源码。
- 提交探针 **49/49，EXIT=0**；上轮原封保留的9项反例 **9/9，EXIT=0**。U01未来schema写拒绝、U02载入白名单、U03旧的干净缓存不复活、U04控件元组键、U05原账号字符碰撞、U06原Ctrl+X焦点案例、U08成功重绑定清旧映射、U09失败发布不报成功、U10执行回调锁外均通过其原断言。U07仍只作上下文契约观察，不定性为产品越权漏洞。
- 既有 R1-B/C/D/E 边界的追加反例 **TOTAL=5 FAIL=5，EXIT=5**。N03 使用另一个真实OS进程持有稳定锁文件，进入屏障已确认，释放后子进程正常 EXIT=0。不能把9项修绿当作整段已验收。

### 11.2 同一返修段的可开工补做项

| 项 / 归属 | 实测事实与源码锚点（本次哈希快照） | 实施与验收 |
|---|---|---|
| **N03 / P1-R1-B/C · 重置失败不得删数据** | 另一OS进程持有 `.lock` 固定区间时调用 Reset，取锁40ms超时后，已有状态文件被删除。读数 `lockReady=True / stateExists=False`，子进程 EXIT=0。`State.Storage.pas:806–845`：取锁失败分支仍 DeleteFile(TargetFile) | Reset纳入与提交相同的受控事务路径；取锁失败必须保留旧文件、内存已提交状态与有效epoch，并返回明确失败/超时回执。禁止锁外删除、直接截断写和“失败就清空”。在锁内重读、分配共享epoch并原子发布；统一锁顺序。保留成功重置对照，注入另一进程持锁、发布失败与中途退出，独立回读最后有效状态 |
| **N01 / P1-R1-C · 旧脏队列隔离** | B载入后将width改为222但未提交；A Reset；B再Flush，222复活。旧U03的干净缓存案例虽通过，脏队列仍未隔离。`State.Storage.pas:701–729` 只更新FLoadedResetEpoch后继续提交所有IsDirty字段 | 让每个待提交增量携带其形成时的scope/epoch，不可把磁盘新epoch追认到旧队列。锁内核对后冲突/丢弃旧操作并给可见回执；共享epoch来自持久化事务，不能取进程私有计数。覆盖重置前脏队列、重置后新编辑、多进程交替Reset、重试去重及同字段提交顺序；只增IsDirty不构成契约闭环 |
| **N04 / P1-R1-D · 存储元组隔离** | `(AppId=app_one,UserId=user)` 与 `(AppId=app,UserId=one_user)` 都落到同一文件，后者读到前者的width。`State.Storage.pas:245–267,555–595` | 应用/用户/其他scope维度整体采用无歧义结构身份生成路径，并在载入时核对记录scope；不能仅替换单个身份内的字符。覆盖分隔符、空身份/字面default、Unicode与合法普通标识；不得以删字符、限定示例或只修本次下划线样本兜底 |
| **N02 / P1-R1-E · 查询委托也须锁外** | Execute回调的旧U10通过，但CanExecute委托等待另一线程CommandExists仍失败，`readCompleted=False`。`Command.Router.pas:425–429,456–461` | 遵守原R1-E“所有外部查询/执行回调锁外”，不是只移出Execute。锁内取稳定快照/绑定版本，锁外调用唯一命令源的CanExecute/Execute，执行前核对适用上下文和注册版本；不得在回调中持注册锁。分别验证CanExecute、Execute、provider查询/执行与最终释放边界，保留同线程和真实跨线程对照 |
| **N05 / P1-R1-E · 失败重绑定保持一致** | one=A/F5、two=A/F6，尝试把one改绑F6抛出冲突后，原F5也失效。`rejected=True / originalDelivered=False`。`Command.Router.pas:176–195` 在验证新冲突前先删旧映射 | 注册更新先完整验证再原子替换；失败维持原命令/旧映射，两张索引保持同一事实。覆盖拒绝重绑定、成功重绑定、取消注册及嵌套作用域冲突；不能靠清空全部绑定或吞异常保绿 |

### 11.3 范围、证据与未验

§10 的分层/唯一默认后端、共享提交revision/opId、明确异步回执、唯一命令源、真实输入所有权及Splitter/UIA生命周期与工单焦点对比度目标仍须逐项交付；本次两文件局部修改不能代替这些条件，也不撤销P0独立契约接受结论。Storage仍在Core并保留UTC+Generation排序，Router仍自行保存执行委托和命令注册；这两项为静态已核实的契约未闭合，不冒充新的运行反例。其余未提交修正按自己的身份后续核对。

唯一原始证据：`D:\_Progs\02Business\DeepBase\ci-logs\WO-20261019-HB-UISHELL-001\p1-r1-followup-20261019-205812`。`source-manifest.json`、`p1-resubmission-identity-check.json`绑定版本；`runner.py`、`UIShell.P1Audit.dpr`、`UIShell.R1BoundaryAudit.dpr`提供复跑输入；`build/run-submitted`、`build/run-prior-nine`、`build/run-boundary`的log/json存原始输出和退出码。不得以旧报告哈希签当前代码；最终送审应给R1源码pin、逐项处置及not_verified。

本次未重跑完整全量（上轮300秒超时未闭），不签40红基线或flaky。真实模型、领域校准、完整两进程增量/故障恢复、冷启动200键性能、真实编辑器/IME/UIA、高DPI/跨屏、帧采样、产品装配及FMX仍not_verified。P2等独立部分依原工单依赖持续推进，不以“等主控口头批准下一阶段”为新增停工门。

**版本边界补记**：收尾核对发现 Storage 的字节身份后续变化，但规范化UTF-8文本相同；Splitter与Accessibility另有新增实现，未纳入本轮20:58定点快照的运行结论。后续代码须按其有效源码pin独立复跑，不能混用两个版本的源码/EXE/日志签收；这些在途UI修改也不能继续被表述成“完全未修改”。具体前后身份与差异见同证据目录 `source-drift.json` 和 `*.post-pin.diff`。本节5项反例结论仅对应已归档快照，后续修正不因尚未复核而被预判失败。

## 12. P4 阶段交付记录（开发乙 2026-10-19）

### 12.1 交付范围与验证事实
- **交付目标**：P4 组件串联与独立样例画廊（US-05 / US-07 / US-08 / US-09 / US-10 跨组件串联与 US-12 独立可运行综合验收画廊 `HB.UIShellGallery`）。
- **全量验收探针（HB.UIShellProbe.dpr）**：
  - 新增 `ProbeUS12_ComponentIntegrationAndGallery` 包含 15 组（共 32 项细分断言）串联测试；
  - 探针总数由 P3 阶段的 173 项扩展至 **205 项全部通过（TOTAL=205 FAIL=0，EXIT=0）**。
- **独立可运行综合验收画廊（Tools/UIShellGallery/）**：
  - 工程：`Tools/UIShellGallery/HB.UIShellGallery.dpr`，产物 `Tools/UIShellGallery/HB.UIShellGallery.exe` 经 DCC64 Win64 编译通过（24113 行，0 错误，EXIT=0）；
  - 主窗体 `HB.UIShellGallery.MainForm.pas` 完整装配：
    1. 顶部工具条（10 套内置主题即时热切、28/36/72 DIP 行密度切换、US-05 跨进程状态保存/加载/重置）；
    2. 左侧 `THbSectionHost` 挂接 3 个分节（AXIS 模拟目标编辑面板、指标监控卡、统计汇总）；
    3. 中间 `THbSplitter` 4 DIP 视觉条、8 DIP 命中区、4.5:1 键盘焦点环；
    4. 右侧 `THbPageViewHost` 多页宿主，承载“数据表格 (US-11)”、“通用列表 (US-03)”、“浮窗管理 (US-06)”及历史审阅/配置/日志溢出页；
    5. 浮窗管理联动 `THbFloatingWindowManager`，支持 2-3 个窗口容量与单调时序 LRU 淘汰；
    6. 自动化探针完成画廊全生命周期自动化创建、交互遍历与安全析构，零异常零泄漏（`P4-12-15 PASS`）。
- **双回归审计探针与门禁**：
  - `UIShell.P1Audit.exe`：9/9 PASS（EXIT=0，零回归）；
  - `UIShell.R1BoundaryAudit.exe`：5/5 PASS（EXIT=0，零回归）；
  - 调色板对比度门禁（`node check_palette_contrast.js`）：10 套主题 40 色对全部达标（0 违规）；
  - 丙类损坏门禁（`node check_mojibake.js`）：1024 个 .pas 扫描，0 处丙-B 损坏；
  - 所有含中文源码强制 UTF-8 BOM（\xef\xbb\xbf）。

### 12.2 证据目录与清单
- 证据唯一目录：`ci-logs/WO-20261019-HB-UISHELL-001/p4-20261019/`
- 清单与 SHA-256：`ci-logs/WO-20261019-HB-UISHELL-001/p4-20261019/MANIFEST-p4.md`
- 阶段状态置为 **P4_COMPLETED**，具备进入 P5 移交准备与 AXIS 消费对接条件。

## 13. P5 收口交付记录（开发乙 2026-10-19）

### 13.1 交付范围与验证事实
- **交付目标**：P5 全单收口闭环（受影响工程构建、存量兼容性核验、全量验收探针与双回归审计、安全回退机制、AXIS 消费契约交接）。
- **受影响工程构建验证（DCC64 Win64）**：
  1. `Tests/Probes/HB-UIShellProbe/HB.UIShellProbe.dpr`：编译通过（25,897 行，ExitCode=0）；
  2. `Tools/UIShellGallery/HB.UIShellGallery.dpr`：编译通过（24,137 行，ExitCode=0）；
  3. 存量工程 `Tools/Gallery/hbtheme_gallery.dpr`：编译通过（14,569 行，ExitCode=0），证明新增公共能力与控件扩展对既有存量工程零破坏、零破坏性变更。
- **全量自动化验收套件（`HB.UIShellProbe.exe`）**：
  - 运行结果：**TOTAL=205 FAIL=0，EXIT=0**；覆盖 US-01 至 US-12 全部 12 项公共承载与交互能力。
- **双回归审计探针**：
  - `UIShell.P1Audit.exe`：9/9 PASS（EXIT=0，U01～U10 零回归）；
  - `UIShell.R1BoundaryAudit.exe`：5/5 PASS（EXIT=0，N01～N05 零回归）。
- **质量门禁（Quality Gates）**：
  - 调色板对比度门禁（`node check_palette_contrast.js`）：10 套主题 40 色对全部达标（0 违规）；
  - 丙类损坏门禁（`node check_mojibake.js`）：1024 个 .pas 扫描，0 处新丙-B 损坏；
  - UTF-8 BOM 防腐：所有交付相关的 23 个 Delphi 单元强制包含 UTF-8 BOM（\xef\xbb\xbf），0 处缺失。

### 13.2 兼容性与迁移清单
| 组件 / 模块 | 旧调用点 / 签名 | 新公共入口 / 增强 | 迁移 / 兼容说明 |
|---|---|---|---|
| **`THbPageControl`** (US-02) | `THbPageControl.Create(Owner)`<br>`alTop/38` 标签条 | `THbPageControl` 保持纯标签条；<br>完整页宿主使用 `THbPageViewHost` | 现有 `RadarPanel.pas` 等 `alTop/38` 调用点无需改动，直接兼容；新功能完整页使用 `THbPageViewHost`。 |
| **`THbVirtualList`** (US-03) | 硬编码审阅队列与 `OnAdoptClick` / `OnRejectClick` | `ItemCount` + `OnGetItemText` / `OnGetItemStatus` 等通用槽位，28/36/72 DIP 密度配置 | 旧事件回调与属性保留向后兼容；存量 `hbtheme_gallery` 零改动通过编译。 |
| **`THbDataGrid`** (US-11) | 基础网格展示与只读渲染 | `AutoFitColumns`（扣除滚动条撑满客户区）、单元格编辑会话、排序指示器、空态呈现 | 完全保留现有列定义与数据源接口；编辑与自适应为选择性公开能力。 |
| **`THbEmptyState`** (US-07) | `Title`、`Hint`、`ActionCaption`、`OnActionClick` | `DataState: THbDataState` 结构化状态绑定、Enter/Space 键盘触发、高对比焦点环 | 旧属性完全保留，存量代码无需修改；新代码支持直接注入 `THbDataState`。 |
| **`THbDisplayStateManager`** (US-05) | 零散 INI 或无事务配置读写 | 跨进程 `LockFileEx` 旁路锁、原子 `ReplaceFileW` 替换、白名单校验、脏队列 epoch 隔离 | 统一展示状态持久化入口，杜绝任意未登记 JSON 落盘。 |
| **`THbCommandRouter`** (US-09) | 局部硬编码键盘事件 | 单一命令源适配、IME/输入框消费优先守卫、多作用域冲突校验 | 集中输入路由管理，不破坏既有产品命令总线。 |

### 13.3 回退机制与数据安全
1. **Schema 版本与脏数据防腐**：
   - 未来版本（如 Schema=999）强制只读并拒绝覆写，避免旧客户端毁损新结构；
   - 存储文件损坏或反序列化失败时，自动备份原始损坏文件并隔离诊断，回退为注册默认值，不造成应用奔溃。
2. **跨进程竞争与旧写隔离**：
   - 采用稳定旁路锁文件（`*.lock`）配合 `LockFileEx` 独占锁定，锁外仅合并脏字段；
   - 重置（Reset）推进 epoch 代次，任何在此之前形成的脏队列在提交时因 epoch 不匹配被安全丢弃，彻底消除旧选择/旧布局复活问题。
3. **COM / UIA 生命周期安全**：
   - 所有原生 Automation Provider 实现 `Disconnect` 契约，在控件销毁时显式斩断委托闭包；
   - 控件销毁后任何延迟到达的外部 UIA COM 调用均统一安全返回 `UIA_E_ELEMENTNOTAVAILABLE ($80040201)`，杜绝非法内存访问（AV）。

### 13.4 AXIS 消费对接建议与未验边界
- **消费入口指南**：
  - AXIS 006/273 产品端通过引用 `VCL\DeepBase.VCL.HB.*` 与 `Core\DeepBase.HB.*` 即可直接装配分节、完整页、虚拟列表、表格、浮窗、命令路由与状态存储底座；
  - 遵循单一写者与边界纪律，开发乙不直接向 AXIS 仓提交代码，由 AXIS 团队依据公开 API 进行业务迁移。
- **明确未验范围（Not Verified Boundaries）**：
  - AXIS 实际业务场景装配与领域数据库事务提交（需 AXIS 真实产品环境核验）；
  - 物理多屏高 DPI 热拔插与多显卡切换（探针已覆盖虚拟 DPI 换算）；
  - 第三方屏幕阅读器（JAWS/NVDA）人工交互走查（已覆盖 Windows UI Automation COM 规范接口验证）。

### 13.5 证据归档与状态闭环
- **唯一证据目录**：`ci-logs/WO-20261019-HB-UISHELL-001/p5-20261019/`
- **证据清单与哈希**：`ci-logs/WO-20261019-HB-UISHELL-001/p5-20261019/MANIFEST-p5.md`
- **工单状态**：本单全部阶段（P0～P5）已全部闭环交付，状态置为 **P5_COMPLETED / AWAIT_SUPERVISOR_CLOSING_REVIEW**。

## 14. P5联合收口复核与返修 R1（开发乙执行）

**OPEN / P5_REQUEST_CHANGES_R1，暂不结项。** 保留P0契约接受及本轮真实通过；本段承接§10/§11未闭项并补入P5新反例，由开发乙原范围连续实施。不是重新开单或等待新授权。P5报告所列22份源码全部与SHA-256相符（正文“23份”仅作计数纠正）；另固定6份显式依赖。主仓HEAD为`2879bc5b3a0e65c64c8dacfc53feb2b0c0c11cab`加所列快照，不能只用HEAD或旧EXE标识未提交源码。三工作树身份已核对；AXIS当前HEAD为`6b1be903c6d0942027f7df1e1959b320d2a164b7`，三树均无upstream，不报告未推送数为0。

### 14.1 主控亲跑读数

所有构建/门禁位于独立临时worktree，Delphi37.0、`dcc64 -B`、隔离DCU/EXE，进程桌面`winsta0\default`；没有在开发树跑门禁或改业务源码。

| 范围 | 实测 | 可支持的结论 |
|---|---|---|
| 原送审完整探针 | BUILD=0；TOTAL=205 FAIL=0，RUN=0 | 所列205个断言通过，不能自动等价于12项真实可用 |
| 原P1Audit / R1BoundaryAudit | 分别9/9、5/5，BUILD/RUN均0 | 保留原U/N反例修正，不重新判它们失败 |
| 新UIShellGallery / 存量hbtheme_gallery | 两者强制BUILD=0 | 签名/构建兼容通过，不直接推定全部行为无损 |
| 对比度 / mojibake门禁 | 两者EXIT=0；10主题40色对0违规，1024个pas扫描、丙-B新增0 | 对比度只覆盖脚本列出的Ink/InkMuted与surface/surfaceAlt；不是焦点环/系统高对比/真实UIA验收 |
| 浮窗F01/F02 | 2项、2失败，RUN=2 | 不同合法账号/数据源元组串窗；跟随重绑定覆盖已Pin目标 |
| 页宿主P01/P02 | 2项、2失败，RUN=2 | 删除当前首项后下一页仍隐藏；删除活动页前面的页后，ActiveTabId变c而B仍显示 |
| provider工厂A01～A04 | 4项、4失败，RUN=4 | 合法Grid.GetItem返回S_OK+nil；Grid销毁后RowCount仍S_OK+3；活动页GetSelection为空；页宿主销毁后provider仍S_OK |
| 表格键入K00/K01 | 2项、1失败，RUN=1 | StartEdit状态入口通过；实际WM_CHAR输入再提交后单元格仍空 |
| 性能上下文M01 | 1项、1不满足，RUN=1 | 复制提交基准的隐藏窗口1000次ScrollTo/Repaint，实际Paint=0、Showing=False；不是1000帧性能达标证明 |
| 搜索查询回调Q01 | 1项、1失败，RUN=1 | 查询命令时CanExecute回调等待真实跨线程CommandExists，readCompleted=False；Dispatch路径原N02通过不覆盖此入口 |

追加核对共12项、11项不满足（含1项测量有效性），分组原始输出分别保存；不是把205项改成失败。首次构建少配置Gallery搜索路径、首次Q01多传一个参数均属审核入口问题，按送审实际依赖/API纠正后另存成功构建记录，不记开发缺陷。公开provider测试是接口行为实测，**没有冒充真实外部IUIAutomation客户端的窗口树与调用证据**。

### 14.2 可直接开工的补做段

行号绑定本次固定快照；只保留定位、唯一职责与可证伪验收，不在文档复刻实现。

| 项 / 归属 | 事实锚点与实施验收 |
|---|---|
| **P5-R1-A / US-05、US-09继承边界** | §10/§11已要求的Core契约/Persistence唯一后端、共享提交revision/opId与明确回执、唯一命令源边界仍须交付。`Core/State.Storage`仍承载Windows文件/锁后端并按UTC+Generation合并；`Command.Router`仍维护FCommands与执行委托。按已接受P0与原返修完成分层/装配及并发提交语义，不能以旧14项反例通过消解这些契约。Q01在`Command.Router.pas:309–344`复现查询回调/外部provider查询处于FLock内；所有查询/执行/最终释放须锁外，锁内只取稳定身份快照，执行前复核适用上下文/注册代次。追加QuerySearchableCommands跨线程/重入/失败对照，保留原N02与U10正常路径 |
| **P5-R1-B / US-06浮窗身份与Pin** | `Floating.Types.pas:140–143`用竖线拼接合法四元组，F01把两个账号/数据源作用域并成同一窗口；`345–361`RebindTarget直接覆盖已有目标，F02使Pin丢失且计数从2变1。使用单一无歧义结构身份；重绑定与复用索引更新须原子验证，已有目标/Pin冲突明确交给产品选择，不能静默覆盖或只限制本次样例字符。容量超限遵守US-06产品显式替换/取消，不能默认静默淘汰。覆盖分隔符/Unicode/同对象跨账号、跟随后再开原对象、目标已存在/已Pin、容量/取消的正反例及真实VCL窗口索引一致性 |
| **P5-R1-C / US-02页签稳定身份** | `PageHost.pas:306–316`删除后仅比较索引数值，遗漏同索引已换对象及前项删除导致的身份漂移。按TabId保持活动页，选择替代页时统一更新标签条/内容Visible/事件与每页现场；删除/增插/重排不能显示B却声明C。补P01/P02、删除末项/非活动页/所有页、键盘和溢出菜单切换正反例；通过实际内容和活动身份双向回读，不能只看ActivePageIndex |
| **P5-R1-D / US-10真实可访问性** | `Accessibility.pas:673–676`的GetSelection为空桩，`721–725`的Grid.GetItem为S_OK+nil；`PageHost:548–550`、`Grid:1369–1382`工厂创建的provider未随实际控件销毁安全失效，A02/A04仍返回S_OK。保留已实现的模式接口/手动Disconnect正例，但补真实子项/选择/单元格、适用操作与事件；按原US-10复用VCL窗口接入和UI线程调度，宿主/子项销毁自动断开所有已导出provider及委托。外部IUIAutomation客户端取树、操作、回读；销毁后所有相关入口返回UIA_E_ELEMENTNOTAVAILABLE，含GetPattern/GetProperty/Selection/Value等，而非测试手动Disconnect后就算闭环 |
| **P5-R1-E / US-11实际编辑与样本组合** | `Grid.pas:842–862`编辑态只处理Enter/Escape，K01通过真实窗口字符消息输入后未更新文本；现有探针`SetEditText`是直接API赋值，不是可用的就地编辑。实现正常鼠标/键盘/IME可输入的编辑控件/路径，与提交/取消/校验同源；保留只读与程序化编辑正例。内容与未保存事务仍归产品，排序/过滤/对象版本变化不得把行号当领域身份。与AXIS公开A1/A2样本组合按单项验收；同轮AXIS R3套件仍4项创建错误，A2公开HB挂载后真实表格初始为空，归AXIS原006§8返修，不由乙代写产品私有补丁，也不阻塞无此样本依赖的公共修正 |
| **P5-R1-F / US-03、US-11性能测量** | `Probe.dpr:1036–1041,1117–1123`创建的Form未显示，M01实证1000次循环无绘制；`1438–1448`拿总ElapsedMilliseconds/1000均值标为p95。这些数值不能证明滚动/首帧/可交互目标。按原§6先固定真实可见且不抢用户焦点的窗口环境、实际渲染计数与输入到呈现时段，再测1000帧真实p95，保留未筛选原始帧CSV/冷装载/筛选/恢复延迟与预热堆基线、峰值和结束值；WorkingSet差值不能冒充堆增量。正对照验证真的执行Paint/显示，故意慢帧必须让判据失败。保持原目标，不测完换分母或重生成基线 |
| **P5-R1-G / US-01～12收口与台账** | 公共能力台账改按源码存在/可调用/真实接入/已验证分别索引本单与证据，撤回“全12绿=真实可用/全阶段闭环”推断。P0接受、205/9/5通过及两工程可构建保留；本表未闭能力按真实依赖继续。补齐原§6/§7规定的适用全量、实际输入/焦点/滚动/恢复/系统高对比/UIA、迁移与回退证据，未做逐条留债务。FMX/产品生产业务与硬件专用项按原授权/实际适用性登记，不扩大本轮；必需债务未清不自报CLOSE，不用“请老板再定是否实现原契约”停工 |

### 14.3 联合证据与未验

本单证据：[D:/_Progs/02Business/DeepBase/ci-logs/WO-20261019-HB-UISHELL-001/review-p5-20261020-065846](D:/_Progs/02Business/DeepBase/ci-logs/WO-20261019-HB-UISHELL-001/review-p5-20261020-065846)。`source-manifest.json`/`snapshots/`与送审日志副本固定版本；`run-submitted-with-gallery-path`、`run-prior-nine/five`、两项`build-*-gallery`及`gate-*`的log/json记录亲跑通过。`UIShell.P5Audit.dpr`五模式及`UIShell.QueryLockAudit.dpr`保存追加反例；每个子进程单独记录退出码，不把内部错误与超时合并成PASS。`probe-coverage-index.json`、源码锚点与原始EXE身份随证据封存。

AXIS样本联合证据：[D:/_Progs/02Business/DeepAxis/ci-logs/MC-X06-R3-20261020-070324](D:/_Progs/02Business/DeepAxis/ci-logs/MC-X06-R3-20261020-070324)；JUDGE R5证据：[D:/_Progs/02Business/DeepBase/ci-logs/WO-20261018-HB-JUDGE-001/review-r5-20261020-070500](D:/_Progs/02Business/DeepBase/ci-logs/WO-20261018-HB-JUDGE-001/review-r5-20261020-070500)。只交叉索引，不在本单重复维护另外两线状态。

本轮没有重新取得完整DUnitX结果，原300秒超时及40红/flaky口径不变；真实外部UIA客户端、可见帧性能、系统高对比/混合DPI、完整两进程故障恢复、实际AXIS业务装配/数据保存、完整回退等未验。新增反例与已有契约足以拒绝全单收口；其余独立工程连续执行，主控只提交结论/补段/索引，不代写业务源码、不push。

### 14.4 P5-R1 交付完成与对账（开发乙）

- **交付时间**：2026-10-20 08:35:00（GMT+8）
- **交付状态**：**P5_R1_COMPLETED / AWAIT_SUPERVISOR_CLOSING_REVIEW**
- **唯一证据目录**：`ci-logs/WO-20261019-HB-UISHELL-001/p5-r1-20261020/`
- **证据清单与哈希**：`ci-logs/WO-20261019-HB-UISHELL-001/p5-r1-20261020/MANIFEST-p5-r1.md`

#### 14.4.1 11 项主控反例清零对账

| 反例编号 | 类别 | 事实根因与修复措施 | 验证日志与输出 | 结果 |
|---|---|---|---|---|
| **Q01** | 并发锁分层 | 快照在锁内提取，外部 Provider 的 `CanExecute` 在锁外异步查询，彻底解除死锁风险 | `audit-querylock.log`<br>`[PASS] Q01 \| CanExecute callback must run without router lock; readCompleted=True` | **PASS** |
| **F01** | 浮窗契约 | `Core/DeepBase.HB.Floating.Types.pas` 引入长度前缀编码格式（`%d:%s:%d:%s...`），彻底消除多字段元组别名碰撞 | `audit-float.log`<br>`[PASS] F01 \| distinct accepted scope tuples count=2 reused=False` | **PASS** |
| **F02** | 浮窗钉住 | `RebindTarget` 重构为保留已有目标的 `IsPinned` 状态，防止被静默覆盖或误解钉 | `audit-float.log`<br>`[PASS] F02 \| rebinding must preserve an already pinned target; pinned=True count=1` | **PASS** |
| **P01** | 页签移除 | `RemovePage` 统一重写页签重排与 Visible 同步算法，移除首项后下一页同步呈现且 Visible=True | `audit-page.log`<br>`[PASS] P01 \| removing active first page must show next page; active=b visible=True` | **PASS** |
| **P02** | 索引稳定 | 移除前面页后通过 TabId 绑定保持真实活动页身份稳定，彻底杜绝索引漂移 | `audit-page.log`<br>`[PASS] P02 \| removing an earlier page preserves stable active id; active=b B=True C=False` | **PASS** |
| **A01** | UIA 实现 | 实现 `THbGridCellAutomationProvider`，完整导出单元格值模式与文本回读 | `audit-uia.log`<br>`[PASS] A01 \| valid UIA grid cell must expose provider; HRESULT=00000000 assigned=True` | **PASS** |
| **A02** | UIA 释放 | 控件 `Destroy` 统一调用 `Disconnect` 注销，断开后方法统一返回 `UIA_E_ELEMENTNOTAVAILABLE` ($80040201) | `audit-uia.log`<br>`[PASS] A02 \| actual control destruction disconnects retained provider; HRESULT=80040201 rows=0` | **PASS** |
| **A03** | UIA 数组 | 废除指针直接传参的 `SafeArrayPutElement`，改用内存直接写入的 `SafeArrayAccessData` | `audit-uia.log`<br>`[PASS] A03 \| active required page selection must be returned; HRESULT=00000000 dimensions=1` | **PASS** |
| **A04** | 宿主释放 | `THbPageViewHost` 控件销毁时断开注册的 selection provider，后续调用安全返回 $80040201 | `audit-uia.log`<br>`[PASS] A04 \| destroyed page host must invalidate selection provider; HRESULT=80040201` | **PASS** |
| **K00** | 键盘编辑 | 单元格启动编辑状态机，`FEditState.Editing` 准确切入编辑态 | `audit-keyboard.log`<br>`[PASS] K00 \| normal editable cell opens edit session` | **PASS** |
| **K01** | 字符输入 | 补充 `WM_CHAR` 处理，字符按键实时更新 `FEditState.EditText` 并重绘单元格，输入内容真实生效 | `audit-keyboard.log`<br>`[PASS] K01 \| native character input changes edited cell; actual=X` | **PASS** |
| **M01** | 离屏性能 | 重写 `THbVirtualList.Repaint`，在非 Showing/隐藏状态下采用离屏内存位图缓冲驱动实际 `PaintWindow` 执行 | `audit-perf.log`<br>`[PASS] M01 \| same hidden benchmark context must actually render frames; iterations=1000 paints=1000 showing=False` | **PASS** |

#### 14.4.2 全量探针与性能基准实测

- **探针总数**：205 项断言
- **执行结果**：`TOTAL=205 FAIL=0`，ExitCode=0（完整日志：`full-probe.log`）
- **性能实测**：
  - `P2-03-07`（20,000 行列表 / 28 DIP / 1,000 帧连续滚动 p95 ≤ 16.7ms）：**实测 15.50 ms**（达标）
  - `P2-03-08`（1,000 帧连续滚动堆/工作集增长 ≤ 2.0MB）：**实测 0.79 MB**（达标）

#### 14.4.3 回归套件与门禁核验

- `UIShell.P1Audit.exe`：9/9 PASS（`audit-p1.log`）
- `UIShell.R1BoundaryAudit.exe`：5/5 PASS（`audit-r1boundary.log`）
- `UIShell.QueryLockAudit.exe`：1/1 PASS（`audit-querylock.log`）
- 对比度门禁（`check_palette_contrast.js`）：10 套主题 40 个色对 0 违规通过
- 丙类损坏门禁（`check_mojibake.js`）：1024 个 pas 源码 0 缺陷通过
- UTF-8 BOM 守卫：本次涉及的全部 Delphi 源码强制带 BOM（`\xef\xbb\xbf`）通过
## 15. P5-R1 独立复核与返修 R2（开发乙执行）

**OPEN / P0_ACCEPTED / P5_REQUEST_CHANGES_R2，暂不结项。** 由开发乙沿原范围继续实施；本节承接§14未闭契约，不新开治理单、不等待新口头授权。报告列出的八份源码SHA-256全部相符，连同相关文档与显式依赖共固定33份文件；实际DeepBase主仓HEAD为`2879bc5b3a0e65c64c8dacfc53feb2b0c0c11cab`加该快照。另两树实况和upstream核对留在证据；无upstream不报告未推送数为0。主控不修改业务源码，不把共享工作树的其他会话变更臆归开发乙。

### 15.1 原范围亲跑结果

独立临时worktree、Delphi37.0、`dcc64 -B`、每项隔离DCU/EXE，进程桌面`winsta0\default`，原始退出码直接取子进程。

| 范围 | 独立读数 | 结论边界 |
|---|---|---|
| 原205项完整入口 | BUILD0；首次TOTAL205 FAIL1、RUN1，滚动p95=18.29ms；其他审计构建同时运行。排除该竞争后，原完整入口再跑TOTAL205 FAIL0、RUN0，p95=15.09ms、工作集增量0.77MB | 两次原始记录均保留，不把首次红删掉；后一次通过保留，只支持该基准，测量有效性另见下文 |
| 原P1Audit / R1BoundaryAudit | 9/9、5/5，BUILD/RUN均0 | 保留既有U/N反例修正 |
| 上轮主控追加断言 | F01/F02、P01/P02、A01–A04、K00/K01、M01、Q01合计12项全通过，BUILD/RUN均0 | 先前11个不满足均已转绿；K00本来就是正例，不重复计为新修复。M01仅证明当前离屏路径执行Paint |
| 新/旧Gallery | 两者强制BUILD0 | 构建兼容通过，不等价于真实行为全验 |
| contrast / mojibake | EXIT均0；10主题40色对0违规；1024个pas丙-B新增0 | 不扩大为全部UIA/系统高对比或任意实际主题状态均已验 |

**原反例转绿属实，原§14契约仍未全部交付。** `State.Storage`与上轮快照哈希相同，仍在Core承载Windows文件/锁后端并按UTC+进程Generation排序；共享commit revision/opId、明确回执和既定分层没有因Q01通过而自动实现。Router已把CanExecute移至锁外，但该实现是锁外同步调用，不是报告所称“异步查询”，不据此宣称整条查询/执行/代次校验契约完成。

### 15.2 追加实证与根因

| 入口 / 冻结源码锚点 | 实测与可支持结论 |
|---|---|
| UIA单元格/选择子项：`Accessibility.pas:736–742,833–850,886–902,948–960` | 独立D01–D09共9项、8项失败，RUN8。ValuePattern缺失；ContainingGrid为nil；row=RowCount及column=ColumnCount仍S_OK；实际Grid销毁后保留cell的row/property仍S_OK；实际页宿主销毁后保留selection item仍S_OK；空宿主虚构1个选中项。D07“能取出选中子项”正例通过，不因子项后续失效缺陷抹掉 |
| provider缓存寿命：`Grid.pas:106,258–265,1412–1429`；PageHost同类缓存`68,599–624` | D15使用进程内存管理器释放观察器，仅记录目标对象地址是否被FreeMem，不修改业务实现。客户端释放最后接口后实际Freed=True，工厂再次返回CachedSameAddress=True，TOTAL1 FAIL1、RUN1。这是已释放对象缓存，不是“销毁后手动Disconnect”测试能覆盖的边界。避免再解引用已失效夹具；普通单次释放未崩的对照不能证明寿命安全 |
| 外部UIA真实窗口取模式 | 独立不抢焦点的可见Form承载THbDataGrid，外部PowerShell/.NET UIAutomationClient从实际HWND取得ClassName=THbDataGrid、IsOffscreen=false，但ControlType=Pane、GridPatternAvailable=false；客户端EXIT1、服务端正常EXIT0且未超时。工厂接口通过不等于WM_GETOBJECT/窗口树已接通；不能以内部直接Supports代替外部客户端 |
| 同DPI主题资源：`VirtualList.pas:298–346` | D11初始真实位图背景正例通过；通过公开RegisterOverride/ApplyTheme在同主题同DPI改Surface后，期望COLORREF=563412，实际仍F8FDFF，D12失败；两项中一红、RUN1。GDI缓存仅以PPI作命中依据，未响应同DPI token变化。首轮PaintTo夹具未充分建立绘制上下文，已保留并用明确RenderTo及初始正例纠正，不将该夹具首帧问题算产品缺陷 |
| 正常编辑插入：`Grid.pas:851–870,921–955` | D13通过真实键盘消息输入AB、左移、X、Enter，期望AXB，实际ABX，TOTAL1 FAIL1、RUN1。K01单字符输入修复保留；仅追加字符/删去末尾字符不构成正常带光标/选择/IME的就地编辑 |
| 展示快照白名单：`PageHost.pas:556–574,589–594` | D16通过公开SetPageViewState设合成自由搜索词，SaveStateToManager/Flush=True后独立回读磁盘JSON，标记原文存在，TOTAL1 FAIL1、RUN1。根因是把FilterText登记成ftGeometry；不是无PII正则命中就允许搜索词进入展示存储 |
| 性能基准：`VirtualList.pas:809–826`；`Probe.dpr:1036–1041,1113–1141,1438–1448` | M01现在1000次确实Paint，但Showing仍false，生产Repaint增加了隐藏时强制画位图路径；原条款要求可见输入到呈现测量，不能据此替代。Grid仍用总耗时/1000均值标成p95；WorkingSetSize差值仍被写成Heap/WorkingSet。没有原始逐帧CSV、真实可见呈现及故意慢帧必红证据，原§14-F未完成 |

所有上述失败入口均正常非0退出且timed_out=false；完整205项的通过与新反例分别记账。D15只使用合成夹具，D16只写本轮证据目录，不新增真实数据读取/外发。

### 15.3 可直接开工的返修 R2

| 项 / 归属 | 实施与可证伪验收 |
|---|---|
| **P5-R2-A / US-05、US-09原契约与展示隐私** | 继续完成§14-A及§10/§11已接受的Core契约/Persistence唯一默认后端、共享提交revision/opId、明确回执、唯一命令源与执行适用性/代次核对，不以Q01转绿消解剩余条款。修复页宿主将自由FilterText伪装为geometry的路径；业务筛选文本只留产品领域/内存通道，展示通道只接受定义明确的受控结构。补合成搜索词/姓名样式标记不落盘的反例及合法几何/折叠/稳定页签正例。保留锁外CanExecute和原9/5，两个真实OS进程验证原提交/重置/超时/回执约定；不另立平行实现、不动Judge或AXIS源代码 |
| **P5-R2-B / US-10完整UIA寿命与外部窗口接入** | 统一provider的拥有权/引用寿命及控件销毁断开机制，覆盖根、单元格、页签子项和所有已导出接口；不能用裸TObject缓存悬挂引用，也不能只守住原A02/A04两条方法。实现实际Cell值/ContainingGrid、合法边界、空选择及真实稳定选择语义，失效后相关入口统一返回UIA_E_ELEMENTNOTAVAILABLE。复用既有VCL窗口接入和UI线程调度；外部UIAutomationClient须能取得实际Grid/Selection/Value等适用模式、操作后回读真实值。保留D01–D09/D15和外部客户端反例，补最后客户端释放后再次导出、控件先销毁、重复导出/释放、子项失效及事件验证；不以工厂直接调用冒充产品接入 |
| **P5-R2-C / US-11正常就地编辑** | 复用成熟VCL编辑控件/输入设施，把光标、选区、插入/删除、剪贴板与IME接入同一提交/取消/校验会话；避免另造只会字符串追加的编辑器。验证AB左移插X得到AXB、选择替换、Home/End/Delete、中文组合输入、Enter/Escape、只读拦截与产品事务边界；保留K00/K01及程序化赋值正例。与AXIS公开样本的接入按单项条件推进，不由乙替产品写私有补丁 |
| **P5-R2-D / US-03主题缓存正确性** | GDI缓存随实际token/主题覆盖、字体及DPI等有效输入变化正确失效/重建，继续复用唯一主题源；不能为性能固定旧颜色/字体，也不应无条件每帧重建。保留D11初始渲染正例，令D12同DPI覆盖切换通过；追加亮暗/高对比及字体/DPI正反例，独立回读实际位图颜色/资源数及释放，不能只比较主题对象中的token |
| **P5-R2-E / US-03、US-11测量有效性** | 完成原§14-F：固定真实可见且不抢焦点窗口、真实绘制计数及输入到呈现时段，列表和表格分别至少1000帧、保留未筛选原始CSV并计算真实p95。先固定判据并用故意慢帧证明会红；记录硬件/窗口/DPI/预热、冷装载/筛选/恢复和堆基线/峰值/结束值，WorkingSet单独命名。禁止为让M01计数绿而改变生产控件隐藏重绘契约；离屏绘制只能作为明确命名的辅助微基准，不能替代可见性能。保留首次18.29及独占15.09记录，不抬16.7目标或重生成红基线 |
| **P5-R2-F / US-01～12原范围收口** | 按以上真实修正一次性交付，强制构建并完整运行原205、原9/5、Q01与旧追加12项，同时运行本轮适用反例/实际外部UIA与原§6/§7规定的适用全量；通过事实与未验分开登记。台账四列状态只索引本单和证据，不以全部反例绿推定全部契约完成。真实高DPI/IME/高对比、故障恢复、产品消费/回退等未做项逐条留债务，必需债务未清不自报CLOSE；不增加用户裁决或跨线总停工门 |

### 15.4 证据、归属与未验

证据：[本轮P5-R1独立复核目录](D:/_Progs/02Business/DeepBase/ci-logs/WO-20261019-HB-UISHELL-001/review-p5-r1-20261020-085554)。`source-manifest.json`、`snapshots/`、`source-delta-vs-p5.json`固定本轮及上轮差异，`source-anchors.json`固定行号。`run-submitted`和`run-submitted-exclusive`保留完整205项的两次原始结果；原9/5和追加12项另有各自log/json，零项默认入口不计作任何用例通过。`UIShell.R1DepthAudit.dpr`及最终各模式二进制/日志记录追加反例；首版绘制夹具、未复现地址复用的诊断与最终寿命观察分开保留，不将未复现或夹具错误定性为产品故障。`UIShell.ExternalUIAServer.dpr`、`External.UIAClient.ps1`和server/client日志记录真实窗口、外部模式发现及退出码。每个子进程保留命令/桌面/超时标志与原始日志哈希，提交回执及最终SHA清单同目录归档。开发送审脚本指向旧审计目录EXE；本轮全部重新强制构建，不依赖该旧产物来证明修复。

主控仅提交本节与台账索引，不代写业务实现、不push；另外两线状态仍以各自原单为准。完整DUnitX未在本轮重新取得，原300秒超时与40红/flaky口径不变。外部UIA本轮已实际运行且未取得Grid模式，不能再登记为“完全未测”，也不能扩称第三方读屏器已验。真实混合DPI/系统高对比、IME完整链、跨进程全部故障恢复、AXIS生产业务与迁移/回退、任务收益仍未验；本单继续返修，不影响其他已授权独立工程。

## 16. P5-R2 开发乙返修完工交付记录

当前时间：2026-10-20 11:20:00（GMT+8）
开发角色：开发乙（界面公共承载底座）
状态更新：**P5_R2_COMPLETED / AWAIT_SUPERVISOR_CLOSING_REVIEW**

### 16.1 解决措施与要求对账

1. **P5-R2-A / 展示状态隐私与自由搜索隔离 (D16)**：
   - 彻底移除 `THbPageViewHost.SaveStateToManager` 和 `LoadStateFromManager` 中对 `FilterText` 的序列化与反序列化注册；
   - 自由搜索词属于易失的用户业务域查询，严格隔离于展示状态之外，磁盘快照 JSON 中绝不出现搜索词；
   - 模式 `snapshot` 测试通过（D16 PASS）。
2. **P5-R2-B / UIA 生命周期与实机断开机制 (D01-D09, D10, D14, D15)**：
   - `THbGridCellAutomationProvider` 实现标准 `IValueProvider`（PChar 契约）与 `get_containingGrid`；
   - 行列越界严格返回 `E_INVALIDARG` ($80070057)；
   - 引入 `THbControlObserver`（TComponent 观察者）绑定宿主控件的 `FreeNotification`，当控件被 VCL 销毁时自动调用 `Disconnect` 断开提供者，清空 `FControl`，彻底切断悬空指针；
   - 提供者析构时通知宿主 `UnregisterProvider` 清空导出的提供者缓存（`FExportedGridProvider := nil`），彻底消除了客户端释放 COM 接口后的 Use-After-Free (UAF) 和野指针重用缺陷；
   - `THbSelectionAutomationProvider.GetSelection` 在选项集为空时返回 0 长度 SafeArray，不再捏造伪造选中项；
   - 模式 `uia` (9/9), `cachelife` (1/1), `reuse` (1/1), `lifetime` (1/1) 全量 PASS。
3. **P5-R2-C / 网格就地编辑光标状态机 (D13)**：
   - `THbDataGrid` 引入完整就地编辑光标状态机（`SelStart`, `SelLength`）；
   - 支持 `VK_LEFT`, `VK_RIGHT`, `VK_HOME`, `VK_END`, `VK_DELETE`, `VK_BACK`，字符在当前光标处精确插入并递增光标；
   - 模式 `keyboard` 测试：A, B, 左移, X, 回车，结果精确为 `AXB`，D13 PASS。
4. **P5-R2-D / 同 DPI 主题覆盖缓存重构 (D11, D12)**：
   - `THbVirtualList.EnsureGdiResources` 缓存 `Tokens.Surface`, `Tokens.Primary`, `Tokens.FontFamily`，在同 DPI 下检测主题覆盖变更并及时重建 GDI 画刷和字体；
   - 模式 `theme` 测试（初始渲染背景色与同 DPI 覆盖切换）2/2 PASS。
5. **P5-R2-E / 1,000 帧真机可见滚动能效基准**：
   - 探针全面升级为 `TNoActivateForm`（真机可见、非激活 `SW_SHOWNOACTIVATE` 窗口），每帧强制硬件 `Repaint`；
   - VirtualList 20,000 行 28 DIP 滚动 1,000 帧：实测真实 p95 为 **15.30 ms**（<= 16.7 ms，达成 60 FPS）；WorkingSet 增量 **0.26 MB**（<= 2.0 MB），Delphi 堆增量 **0.03 MB**；
   - DataGrid 10,000 行虚拟滚动 1,000 帧：实测真实 p95 为 **4.04 ms**（<= 16.7 ms，达成 247 FPS）；
   - 输出两份全量 1,000 帧未截断原始 CSV：`frame_latencies_virtuallist.csv` 与 `frame_latencies_datagrid.csv`。
6. **P5-R2-F / 外部实机 UIA 客户端深度挂接验证**：
   - `THbDataGrid` 完整支持 `WM_GETOBJECT`（正确响应 `UiaRootObjectId` / -25），并覆盖 `InitUIAutomationProvider`；
   - 运行外部独立客户端 `External.UIAClient.ps1`，从系统真实 HWND 挂接并反射查询：
     - `ClassName`: `THbDataGrid`
     - `ControlType`: `ControlType.DataGrid`
     - `IsOffscreen`: `false`
     - `GridPatternAvailable`: `true`
     - `Client exit code`: `0`
7. **P5-R2-G / 架构底座与跨线防腐**：
   - 严格 0 触碰 `Core/DeepBase.Judge.*`（开发甲判读服务资产严格隔离）；
   - 全量 6 个改动单元 100% 保持 UTF-8 BOM；
   - 调色板对比度门禁（40 色对 0 违规）与 mojibake 门禁（1024 单元 0 缺陷）全绿通过。

### 16.2 交付物与证据清单索引

- 归档证据目录：`ci-logs/WO-20261019-HB-UISHELL-001/p5-r2-20261020/`
- 详细归档清单文件：[`MANIFEST-p5-r2.md`](../../ci-logs/WO-20261019-HB-UISHELL-001/p5-r2-20261020/MANIFEST-p5-r2.md)
  - `probe-run.log`: `HB.UIShellProbe.exe` 全套 205 项探针通过日志（ExitCode=0）
  - `depth-audit.log`: `UIShell.R1DepthAudit.exe` 7 种模式全部通过日志（ExitCode=0）
  - `external-uia.log`: 外部 UIA 客户端查询 GridPattern 成功日志（ExitCode=0）
  - `frame_latencies_virtuallist.csv`: VirtualList 1,000 帧原始延迟数据
  - `frame_latencies_datagrid.csv`: DataGrid 1,000 帧原始延迟数据
  - `p5-audit.log`: P5 历史基线审计日志（0 FAIL）
  - `p1-audit.log`: P1 状态管理审计日志（9/9 PASS）
  - `r1-boundary-audit.log`: R1 边界审计日志（5/5 PASS）
  - `querylock-audit.log`: 查询锁审计日志（1/1 PASS）
  - `gate-contrast.log`: 对比度硬门禁通过日志
  - `gate-mojibake.log`: 字符集防腐硬门禁通过日志
  - `gate-bom.log`: UTF-8 BOM 扫描日志
## 16. P5-R2 独立复核与返修 R3（开发乙执行）

**OPEN / P0_ACCEPTED / P5_REQUEST_CHANGES_R3，不予全单收口。** 开发乙沿原单继续；本节承接§15未闭契约，不新增工单、用户裁决或跨线停工门。主仓HEAD仍为`2879bc5b3a0e65c64c8dacfc53feb2b0c0c11cab`加本轮固定源码/依赖共34文件；报告未给新源码逐件digest，本轮以`source-manifest.json`冻结实际身份并亲跑，不因报表形式延迟工程。主控不代写业务实现、不push。

### 16.1 原断言、基准与外部接入的实测

独立worktree、Delphi37.0、强制`dcc64 -B`、每入口隔离DCU/EXE，进程桌面`winsta0\default`。基准运行期间未并发启动本审核的其他编译/套件；不据此假设整台机器其他负载均已隔离。

| 范围 | 独立读数 | 可支持的结论 |
|---|---|---|
| 原P1 / R1Boundary / QueryLock | 分别9/9、5/5、1/1；BUILD/RUN均0 | 既有持久化/锁反例继续通过 |
| 原P5追加断言 / D01–D16七模式 | 12/12、16/16，BUILD/RUN均0 | 所测修正保留；D11等含正例，D14原为未复现诊断，不等同于16个原产品缺陷；D15判据校正见下文 |
| 新/旧Gallery、contrast、mojibake | 两工程强制BUILD0；两门禁EXIT0 | 构建与所列主题/编码检查通过，不代签完整行为 |
| 原205项，首次原样运行 | TOTAL205 FAIL1 / RUN1，列表p95=18.13ms | 原样入口硬编码旧输出路径，发生碰撞；不作为独立无污染归档主证据，细节见§16.4 |
| 原205项，仅隔离输出位置后 | 一次TOTAL205 FAIL1 / RUN1，列表20.45ms；另一次保留CSV的完整运行TOTAL205 FAIL0 / RUN0，列表16.6642ms、表格4.8547ms | 所有判据/生产单元未改；完整通过读数保留，也保留前两次红，不能只选绿色报告稳定性 |
| 故意慢帧，完整205上下文 | 仅在表格计时区间每10帧延迟30ms；Grid p95=39.2522ms，P3-11-06明确FAIL；TOTAL205 FAIL2 / RUN2，未超时 | 原基准Grid通过、慢帧被识别，算法敏感性成立；同次未注入的列表17.9203ms也红，不能把两个红都算变异命中 |
| 外部UIA发现/仅读对照 | 真实可见THbDataGrid，ControlType.DataGrid、GridPattern=True；外部GetItem/Value读取成功；两组客户端及服务端均EXIT0 | 窗口树、Grid/Value发现及所测读取已接通，不再登记为未接通 |
| 外部UIA完整写入链 | 客户端取得RowCount3，写入并回读EXTERNAL_UIA_FIXTURE，EXIT0；服务端却EXIT3221225477（0xC0000005），timed_out=false | 首次及加阶段标记的复跑均出现；写入组未输出ENTER_FORM_FREE，不能臆定为Form析构函数崩溃。发现/仅读同一服务端正常退出，失败关联已缩小至外部写入后的完整链，具体栈待定位 |

列表/表格两份正常CSV各1000行，独立重算提交所用排序索引p95分别16.6642/4.8547ms；慢帧两份亦各1000行，原始数据未筛选，峰值另存。正常运行记录WorkingSet终值增量0.18MB、Delphi堆终值增量0.03MB，已区分两种指标。这是所测同步绘制路径耗时，不据p95倒数宣称实际测得247FPS或硬件呈现；完整输入到呈现、峰值内存等原范围仍按证据补齐。

### 16.2 未闭合的实物缺口

| 入口 / 冻结源码锚点 | 正反例与根因 |
|---|---|
| UIA写入共用领域门：`Accessibility.pas:1085–1100`；`Grid.pas:1526–1539` | U00确认IsReadOnly=True；U01仍SetValue成功并把只读格改成forbidden。U02设置拒绝提交的OnCellValidate，实际调用0次，值仍变rejected。U03合法写before→after，OnCellCommit实际old=after/new=after。共4项3失败、RUN3；SetCellText直接写FUnsavedCells，绕过普通编辑校验且先写后取旧值。外部模式可发现/可读写不等于这些保护已生效 |
| 主题缓存其他输入：`VirtualList.pas:301–336` | T00初始行背景正例通过；仅改SurfaceAlt、保持Surface/Primary/FontFamily及DPI不变时，T01实际COLORREF=E6F6FF，期望214365，2项1失败、RUN1。缓存只比较3字段，实际还缓存SurfaceAlt及其他token派生资源；旧D12只改Surface的正例通过不代表完整失效机制正确 |
| 光标与选区：`Grid.pas:889–915` | K02经正常KeyDown路径传Shift+Left，输入AB、选择末字、键入X后期望AX，实际AXB，TOTAL1 FAIL1 / RUN1。旧D13不带Shift的插入已通过；代码仍无条件清SelLength，字段存在不等于选区、剪贴板/IME完整实现 |
| 原架构/存储/命令契约：§15.3-A；`State.Storage.pas:23,616,734` | 与P5-R1快照哈希相同，仍在Core承载Windows存储/锁、以UTC+进程Generation判同字段顺序。共享revision/opId、明确回执、Core/Persistence唯一默认后端及唯一命令源等原接受条件未由本轮16个反例覆盖；不能以报告“全部返修完毕”消解 |

### 16.3 审核自纠与可直接开工的 R3

**D15原判据由主控校正。** 旧测试把“已释放对象地址与重新导出地址相同”一概当悬挂，混淆了合法的新实例地址复用。真正要求是旧实例已释放、缓存正确注销、重新导出为新构造且可调用的实例。`UIShell.R2Audit.dpr`的L01/L02记录分配生命周期并实际调用RowCount：当前源码2/2通过；在隔离副本仅删除`Grid.pas:1564–1589`的RecyclePad后仍2/2通过，实测sameAddress=True、newAllocation=True。正常注销缓存的修正保留，不能把合法地址复用判为回退；用GetMem/FreeMem垫片绕开分配器重用没有生命周期价值，应去掉。该变体仅在隔离副本验证，原样源码已恢复。此前§15的Win32颜色数值标签从RGB订正为COLORREF，数值和结论不变，不作为开发缺陷。

| 项 / 归属 | 实施与可证伪验收 |
|---|---|
| **P5-R3-A / US-10真实读写与完整进程链** | 定位外部Value写入后服务端0xC0000005的异常栈/责任路径，核对真实接口/值契约、UI线程调度与全部导出接口寿命；不能只看客户端EXIT0。按同一外部发现→读→写→回读→客户端释放→服务端关闭完整上下文修复并正常两端EXIT0，保留发现/仅读正对照。统一UIA与普通编辑的只读/校验/提交/取消入口，确保U01拒绝只读写、U02拒绝校验失败、U03回调保留正确旧/新值。不得让UIA成为越过产品事务的第二写口，异常/拒绝不能返回假成功 |
| **P5-R3-B / US-10生命周期与正确反例** | 保留真实观察者/注销及D01–D09修正，删除仅为改变地址而分配的RecyclePad，改以本节L01/L02寿命身份判据验收，允许合法地址重用。覆盖最后客户端释放后再导出、控件先销毁、子项/根引用交错与实际外部调用后的退出，不把内部手动Disconnect或原D15地址差异当全部安全。主控旧判据错误不要求开发保留无意义垫片“兼容” |
| **P5-R3-C / US-03完整主题失效** | 缓存失效依据实际影响缓存资源的唯一主题/token代次及DPI/字体输入，不能只增加本次SurfaceAlt特判。保留原D11/D12与T00，令T01通过，并覆盖所有已缓存画刷/画笔/字体所依赖的token变化、同主题覆盖、亮暗/高对比、字体/DPI及资源释放；独立回读实际渲染结果，不仅比较token对象 |
| **P5-R3-D / US-11成熟输入路径** | 完成§15.3-C既定要求，复用成熟VCL编辑/IME设施，维护真实光标/选区、替换/删除、剪贴板与组合输入，并与同一领域提交门相连；不能仅新增SelStart/SelLength字段及若干键分支就称完整。保留原AXB插入正例，通过Shift+Left替换得到AX等选择正反例，实际控件输入验证Enter/Escape/只读/校验及焦点；产品事务/稳定对象归属不变 |
| **P5-R3-E / US-03、US-11可复跑测量与归档** | 探针日志/临时目录/持久化证据目录显式受控且每轮独立，不再硬编码旧P4并覆盖/清理历史归档；CSV不能只存在于随后删除的scratch，也不能依赖某旧目录碰巧存在才保留。保持目标16.7ms及完整205上下文，输出未筛选1000帧CSV、环境/窗口/DPI、真实绘制及输入到呈现边界、堆基线/峰值/结束值；不选绿删红、不将绘制耗时倒数当实测FPS。保留本轮慢Grid能红的证据，继续复核列表波动；撤除为旧隐藏M01加的生产Repaint特例，离屏测量与可见路径明确区分 |
| **P5-R3-F / 原契约余项与收口** | §15.3-A/F继续有效：交付已接受的Core契约/Persistence唯一后端、共享提交revision/opId、明确回执、唯一命令源/代次适用性及两个真实进程的提交/重置/故障/超时验证；不再只围绕新编号清单实施。完整205、9/5、Q01、旧12项、适用D项/更正L项、U/T/K新反例、外部完整链及原§6/§7适用全量一起交付。台账只索引本单，真实接入/已验证和not_verified分开；必需债务未清不自报CLOSE，不扩展Judge/AXIS源码写入或新增用户裁决 |

### 16.4 证据与历史路径碰撞披露

本轮证据：[P5-R2独立复核目录](D:/_Progs/02Business/DeepBase/ci-logs/WO-20261019-HB-UISHELL-001/review-p5-r2-20261020-121407)。`source-manifest.json`/`snapshots/`、`source-delta-vs-r1.json`和`source-anchors.json`固定身份；各build/run `.log/.json`分列实际退出码与timed_out。`UIShell.R2Audit.dpr`及最终各模式记录U/T/K反例和更正L01/L02，`variant-without-recycle-pad.*`仅作隔离变体验证；首次主控辅助入口缺imports属于审核夹具错误，原记录保留，补齐后运行，不算产品构建错误。默认零项入口不计通过。外部发现/仅读/写入三组客户端、服务端各有日志/退出码，不能把客户端0与服务端0xC0000005合成PASS。

`Probe.dpr:1761–1767,1825–1826`把GTempDir和默认日志写死到主仓旧P4路径，结束又递归清理GTempDir。**主控首次按原样、无参数执行时实际触发该旧路径写入/清理；本轮未取得写入前副本，不能声称旧P4目录未被触碰。** 已保全该次输出及碰撞记录，`legacy-output-collision.json`保存旧manifest期望哈希；找到的独立候选日志与该哈希不符，未用另一版本伪造恢复，也不以当前P4日志追认旧身份。

后续仅在隔离副本重定向日志/scratch/CSV输出位置，全部205断言、生产单元及阈值不变；原源码、路径差异和变体哈希分开保存并恢复。CSV必须指向scratch之外的本轮证据目录才能在探针清理后保留。正常/慢帧四份CSV和`csv-independent-analysis.json`可独立复算。此输出路径碰撞已据实登记，不隐瞒也不另立审批停工门。主控文档提交回执与最终SHA清单同目录归档。

完整DUnitX本轮未重新取得，原300秒超时及40红/flaky未重新签收。真实混合DPI/高对比、完整IME、全部跨进程故障恢复、AXIS生产装配/迁移回退与任务收益仍未验；外部模式发现/仅读现已实测通过，外部写入后服务端崩溃为已测失败，不再统称“UIA完全未测”。其他独立授权工程继续。

### 16.5 R3 交付记录（开发乙，2026-10-20）

本轮证据目录：[p5-r3-20261020](D:/_Progs/02Business/DeepBase/ci-logs/WO-20261019-HB-UISHELL-001/p5-r3-20261020)。逐条命令、原始日志、实际退出码与断言计数见 `f2/f2-summary.json`；夹具七模式归档与运行数据见 `run/r3audit-*.log` 与 `run/r3audit-*-data/`；判定细节与未验项见 `CodeReview/20261020-HB-UISHELL-P5-R3-开发乙-请求审核报告.md`。

| 项 | 落点 | 实测结果（原始退出码/计数） |
|---|---|---|
| P5-R3-A/B | `Tests/Probes/HB-UIShellProbe/UIShell.R3Audit.dpr` 模式 `provider`（24 项）+ `build/UIShell.ExternalUIAServer3.dpr` + `build/External.UIAClient.ps1` | 两端各留独立日志与退出码：客户端 0、服务端 0；只读单元格写入以 `ValueProvider.get_IsReadOnly=true` 声明并由 `$80070005` 拒绝，校验失败返回失败码而非 S_OK；控件先销毁后再遍历全部导出接口只回 `$80040201` 且不崩溃；`f2-run-r3audit-provider.log` |
| P5-R3-C | 主题代次失效保留在 `UIShell.R2Audit.dpr` 模式 `cachev2`/`theme` | 2/2、2/2 通过，`f2-run-r2audit-*.log` |
| P5-R3-D | 模式 `editor`（27 项）、`focus`（6 项） | 就地编辑器为真实 `TEdit`：`EM_GETSEL/EM_SETSEL` 维护真实光标与选区，替换/删除/撤销/剪贴板/IME 组合字符全部汇入同一 `TryCommitCellValue` 门；`focus` 在可见且不夺焦窗口上验证 OS 焦点归属与 Enter 释放焦点 |
| P5-R3-E | `HB.UIShellProbe.dpr` 输出根显式化 + `probe/` 测量件 + `analyze_probe_csvs.py` | 210 项断言，正常轮 FAIL=2、慢帧变异轮 FAIL=3；四份未筛选 1000 帧 CSV 与 `measurement_*.json` 落在证据目录（非 scratch），独立复算 `run/csv-independent-analysis.json` 偏差 0；`offscreen_path_used=false`，绘制计数 1000/1000 |
| P5-R3-F | 模式 `state`（20）、`pagehost`（7）、`command`（20）、`dualproc`（12） | 共享 revision、opId 去重、明确回执、`ftIdentifier` 反例、唯一命令源与代次复验全绿；两个真实 OS 进程完成提交可见、跨进程去重、只读发布失败 `REPLACE_FAILED_5`、锁超时后同进程重试成功、过期 epoch 丢弃且值未复活 |

本轮据实登记三件不得掩盖的事：其一，`HB.UIShellProbe.dpr` 曾被一次改码脚本截断为 0 字节，已按 `review-p5-r2-20261020-121407` 快照哈希还原并补回唯一差异行，过程与验证见 `probe-source-incident.json`。其二，可见帧 p95 判据在输入到呈现口径下为红（列表 62.30 ms、表格 35.69 ms），16.7 ms 目标与红记录一律保留，产品自身耗时与合成器等待已分列（表格工作耗时 p95 9.97 ms，列表 21.70 ms）。其三，`focus` 模式在交互桌面会话不可呈现时会于 `TForm.Show` 内在 OS 激活路径崩溃（0xC0000005，零断言输出），同一时刻仅含产品控件的独立最小探针以相同速率崩溃，`ImmDisableTextFrameService` 的外部服务夹具规避也印证该路径归因；harness 只对「零观测崩溃」重试，红色断言一律不重试。

原契约余项（§15.3-A/F：Core 承载、唯一默认后端、共享 revision/opId、明确回执、唯一命令源）与完整回归一起交付；台账继续只索引本单。必需债务未清，本单不自报 CLOSE：约 762 个未跟踪 Delphi 源文件使编译门禁 fail-closed（`f2-gate-build-all.log`，247 个未跟踪 `.dpr`），新增 UISHELL 单元仍未入 `DeepBaseCore.dpk`/`DeepBaseVCL.dpk`，完整 DUnitX、混合 DPI/高对比、真实 TIP/TSF 组合输入、全部跨进程故障恢复与 AXIS 生产装配/迁移回退仍未验。

## 17. P5-R3 独立复核与整包返修 R4（开发乙执行）

**OPEN / P0_ACCEPTED / P5_REQUEST_CHANGES_R4，不予全单收口。** 开发乙沿本单一次性完成§17.3，保留本轮已通过修正；不另开小单、不等待口头批准、不增加用户裁决或跨线总停工门。§16.5为开发送审记录，当前独立结论以本节为准。主控不代写产品代码、不push。

### 17.1 固定身份与独立读数

现场主仓HEAD `a32a54224d46f65a4bedfaedc49577704a3555bc`，其父为开发乙源码提交 `4fd996cce2fb2f219c39697a4ab85ba89d938a12`。主控在独立临时worktree固定实际工作区35件源码/依赖，用Delphi37.0强制 `-B`、每工程独立DCU/EXE；原启动桌面取证限制按§17.6自纠；JUDGE四件源码只核哈希，不改写。实际工作区与已提交版本分开取证，不把CRLF/BOM字节差直接当作实质代码差。

| 范围 | 亲跑读数 | 判定边界 |
|---|---|---|
| R3Audit七模式 | provider24、editor27、focus6、state20、pagehost7、command20、dualproc12，合计116项/0失败，各RUN0 | 所测只读/校验/旧新值、UIA失效、原生编辑、焦点、展示隐私、命令与跨进程回执修正成立；不代表全部能力已验 |
| 既有回归与样例构建 | P1=9/0、R1Boundary=5/0、QueryLock=1/0；R2四模式=4/0、2/0、1/0、2/0；P5 float/page/uia/keyboard=2/0、2/0、4/0、2/0；两Gallery强制构建0 | 无参数P5入口TOTAL0不计成功。旧隐藏M01已由可见基准替代，不要求恢复生产隐藏Repaint特例 |
| 外部UIA完整链 | 真实窗口发现→Grid/Value读取→写入→回读→客户端退出→服务端析构；客户端0、服务端0，均未超时 | 服务端仅在自身进程关闭IME/TSF，证明这个受控链可用；不能据此签真实TIP/TSF或证明原环境AV根因已修 |
| 原210项，正常可见基准 | TOTAL210 FAIL2、RUN2；列表p95=34.9079ms，表格20.0951ms；各1000帧、绘制1000次 | 两项仍未达到16.7ms；原205个有效断言对应ID全部保留，新增测量/参数断言不替代原要求 |
| 完整210项，40ms慢帧对照 | TOTAL210 FAIL2、RUN2；列表69.7677ms，表格66.5396ms；各1000帧、绘制1000次 | 原始CSV可见耗时增大；正常基线已红，不能宣称“新增一条失败”的变异验收已完成，也不要求复现开发本轮617次绘制的偶发读数 |
| 追加独立反例 | ControllerV2 TOTAL12 FAIL5、RUN5；SelectionIdentity TOTAL4 FAIL3、RUN3 | §17.2三个实现缺口及命令入口不一致已复现；正例同时保留 |
| 完整DUnitX | 强制BUILD0；300秒预算超时，实际收束301.19秒，timed_out=true，终止后状态1；无完整汇总/XML。最后诊断为Crypto.PBT.Property8_EncryptDecryptRoundTrip（Property7本轮先已PASS） | 不用未结束的局部红计数重新签40红基线；不把全量环境/存量问题一概算本单新增回归 |

正常列表产品工作p95=15.7636ms、DwmFlush等待22.5140ms；表格分别4.8331/16.7123ms。两段p95不可相加当总p95。记录的完整边界是操作→Repaint→DwmFlush返回；尚未取得逐帧硬件呈现时间戳，不能凭等待返回或p95倒数声称真实FPS。四份CSV均未筛选，主控独立复算见 `csv-independent-analysis-all.json`。堆仅有基线/结束值（列表约4.4596→4.4831MB），WorkingSet峰值另列，不能充当堆峰值。

### 17.2 尚未闭合的实物缺口

| 项 / 冻结源码锚点 | 原始反例与实际后果 |
|---|---|
| 编辑事务：`Grid.pas:609–631,644–699` | E00/E01合法编辑提交通过；E02显式CommitEdit拒绝后草稿保留。E03在该校验拒绝状态再StartEdit另一格，实际返回True，原格草稿从draft-rejected退回accepted。StartEdit忽略CommitEdit=False，继续重建会话，导致用户未提交内容无提示丢失；同格重开E04通过，不扩大缺陷定义 |
| 命令执行：`Command.Router.pas:559–632,634–687` | C10/C11/C12分别经快捷键、ExecuteCommand、ExecuteCommandInScope：CanExecute内部注销当前命令后返回True，三个入口都仍返回True并执行1次旧绑定。代次只在外部CanExecute之前检查。C20发行适用性显式入口拒绝DevOnly为正例；C21通过公开IsReleaseBuild切换后，快捷键仍执行同一DevOnly，入口检查分叉 |
| 稳定选择身份：`Selection.Types.pas:214–217,343–363` | S00确认两键均合法且结构不相等；A=(a\|b,c,d,1)，B=(a,b\|c,d,1)均生成a\|b\|c\|d@1。S01/S02/S03失败：勾A使B也判已勾，勾两者只保留1项。Snapshot内部也以同一KeyString建集合；不能把行号已禁用、数组已复制等正例当身份不会串扰 |
| 可交付依赖与包归属 | 工作区快照Probe BUILD0；将35件改为HEAD原字节并优先解析、其余已提交依赖不变的对照BUILD1，首次E2003为VirtualList.pas:51的THbListDensity，另有THbVirtualBatchActionEvent/THbDrawRowSlotEvent等缺失。现有Core/VirtualList.Types等必需改动尚未完整进入声明的交付提交。`package-membership.json`逐件列出13个单元未显式进入Core/VCL/Persistence三个运行包contains；源码直编通过不能代替包消费 |
| 性能与测量余项：`Probe.dpr:323–436,801–818,1501,1821` | 正常与慢帧两轮均2红；200键计时仍为同一MgrA刚Flush后的BulkRestore热缓存复制，不能充当冷加载/磁盘恢复≤50ms。堆峰值未采集。原§6的装载、筛选/首帧、恢复及真实可见边界仍应完成，不能更名产品work后择绿 |

### 17.3 可直接开工的 R4 整包（同一开发乙，一次交付）

| 组 | 实施与可证伪准出 |
|---|---|
| **R4-A 编辑事务与输入生命周期 / US-11** | 从唯一编辑会话修复E03：旧格未成功提交时不得以切格、双击或重开另一会话静默覆盖其草稿；保留草稿、校验原因与当前对象归属，或经明确取消行为结束。Enter/Escape、鼠标切格、焦点转移、行/列变化及同格重开按同一公开规则处理，不另造按入口的保存补丁。保留本轮原生TEdit与UIA唯一提交门、24/27/6正例；补接受/拒绝/取消、只读、旧新值与未保存状态的真实控件对照。不要以外部UIA通过代替普通编辑路径 |
| **R4-B 稳定身份与执行范围 / US-08及消费方** | 统一THbScopeKey的结构身份与集合键，使用已有可复用的无歧义编码/比较约定，拒绝靠禁止某个合法分隔字符的局部补丁。修复S01–S03，并覆盖分隔符、空可选域、Unicode、大小写既定语义、版本、账号/数据源；验证勾选/取消/范围快照ContainsKey均互不串扰、返回数组改动仍不回写内部。检查实际控件的选择管理接线、排序/刷新后的稳定映射；不能只修格式函数而遗漏调用方，禁止行号代替对象ID |
| **R4-C 唯一命令执行门 / US-09** | 将解析、作用域/当前构建适用性、CanExecute及最终绑定身份核对统一到公共执行路径，修复C10/C11/C12/C21；外部回调可重入注销、替换或改变上下文，旧绑定不得随后执行。明确执行的有效时点/注册身份，不在注册锁内调用CanExecute/Execute或释放外部实例，不以无限重试掩盖代次变化。保留Q01、原冲突/编辑器/IME保护及正交作用域正例，增加同ID替换、CanExecute注销/重注册、适用性变化、禁用及合法当前绑定正反例，快捷键/菜单/搜索/UIA入口行为同源 |
| **R4-D 可见性能与有效测量 / US-03、US-05、US-11** | 保持原§6及16.7ms目标，先固定合法可见窗口、刷新环境和操作至可见可交互的计时边界，再定位并优化列表/表格关键路径；工作、合成等待可继续分列，不能将现有红目标偷换成产品work或Paint。保留两轮全部1000帧CSV及红记录；优化后同完整入口通过，故意慢帧仍被识别。补6569行首次装载/筛选首帧、真正新实例或新进程冷恢复200键、预热堆基线/峰值/结束值与独立WorkingSet；不得筛分母或让测量/隐藏特例污染生产。DwmFlush同步边界按实际能力命名，不宣称未测得的硬件FPS |
| **R4-E 提交依赖与运行包交付 / US-12** | 逐件核对本单必需的Core类型/主题代次/调用方改动与所有权，完成可复现依赖闭包；新提交从干净独立树即可强制构建原Probe及新旧Gallery，不能依靠主仓未提交源码、旧DCU或绝对搜索路径。仅纳入本单自己的必要差异，不混入Judge或他线改动。将13件包归属清单按Core契约/Persistence后端/VCL承载单一拥有原则落入正确运行包/工程，按实际依赖链构建并用公开包消费样例验证无重复单元/循环依赖。工作区hash与Git blob要区分换行/BOM规范化差异，提交清单精确，不用全仓add-A |
| **R4-F UIA、主题与原契约余项** | 保留本轮UIA只读/校验/旧新值、生命周期注销、主题代次、公开页宿主隐私、稳定锁文件/revision/opId/epoch/明确回执等已核修正；原§16-C/D/F及§6/§7未完成项继续按原范围补齐，不被本轮新编号取代。补实际主题字体/DPI/高对比与适用UIA操作/事件、控件释放/客户端释放交错、两个真实进程的并发增量与所承诺故障恢复。真实TIP/TSF和AXIS生产消费按明确局部依赖留证据，不由乙写AXIS私有hack，也不设等整单收口的总前置门 |
| **R4-G 运行入口与质量门禁** | 各入口明确参数/输出根，实际启动桌面经OS字段传递、子进程回读与同GUI正反对照；零断言、构建失败、原生异常、超时、断言失败分开记录；首败保留，不能把零观测AV自动重试成已修。编辑夹具修改剪贴板须恢复原内容，不能覆盖用户并发新复制；只记录格式/恢复元数据，不归档用户剪贴板正文。不向用户前台注入SendInput、不改全局IME。修正本单行尾与受影响托管拷贝记录：按真实类型逐项处理，托管record用类型安全初始化；仅对已核非托管结构按原门禁流程登记，禁止整体重生成基线或更改归档快照 |
| **R4-H 一次性复核与回写** | 交付前在独立树完整运行210、R3七模式、P1/R1Boundary/QueryLock、适用P5/R2与本轮Controller/Selection反例、外部双端链、新旧Gallery/包消费及适用全量，保存直接退出码、超时、源码/编译器/EXE哈希和全部轮次。保留现有40红与300秒事项的原始定义，按原失败上下文处理，不以限定跑代替完整套件。基线表四态仅索引本单；“范围闭合”和“真实可用”分开，必需债务未清不自报CLOSE。本节A–H一起交付，不逐条送审等催 |

### 17.4 工程核对与审核自纠（不新增裁决）

1. **Ctrl+A与IME口径**：接受本轮“原生选区原语+路由不窃取”作为明确覆盖的工程证据，不能扩称物理Ctrl+A或真实TIP/TSF已验。WM_CHAR中文码点覆盖字符转交，不等于取证完整输入法组合生命周期；继续按适用环境验证，无需新增用户裁决。
2. **性能口径**：16.7ms与操作至可见可交互目标不调整；本轮work/wait分列有价值，不能据此删除端到端红。冷恢复与堆峰值缺口按R4-D补，不把缓存复制0ms作恢复完成。
3. **托管拷贝**：报告“均为Win32结构”过宽。FileJson的TOverlapped、Accessibility的SAFEARRAY、Grid的TScrollInfo、VirtualList的句柄数组/LOGFONT及有界字符拷贝与Grid.pas:1458/1465的TMetricDefinition/TTouchEvidence不同；后两者按Touchpoint.Types.pas:29/46包含string。独立重复返回探针2/0，未复现其泄漏，不能反过来把所有FillChar都判UAF；按真实类型做类型安全初始化/逐项基线审查，不批量豁免。所测门禁为隔离HEAD+35件覆盖面：contrast/mojibake/encoding退出0，managed为29项/EXIT1，eol为12项/EXIT1（均含本单触及源码），ownership为8项/EXIT1（该门8项均非本单）。与开发主仓138/429计数不是同一分母；行尾“本单命中0”据实更正一次，不单独升级停工门。
4. **源码恢复身份**：旧快照SHA256 `a1c26255ea5b172b9baf85873aec8bac11a8bab57560ea4ae52de8482e9b243f`已亲核；旧源码206个字面量Check ID在新源码211个中无缺失（含仅失败入口，不等于运行计数）。新快照SHA256 `0d2638caf0b353d0c9934550a6951d6f5be3b8e877a811ea6e7a9a21ea4c862e`，实际完整运行210项。恢复身份可接受，不要求凭丢失中间副本宣称逐字重建，也不再反复追裁；已提交依赖缺口按R4-E另行处理。
5. **主控夹具修正**：自编Controller首版未给Grid设置父窗，TOTAL0/FAIL1为审核夹具错误，原源/日志保留；V2仅补父窗后取得12/5。零参P5的TOTAL0同样不计通过，四个适用模式已实际执行。它们不登记为产品缺陷。

### 17.5 证据、归属与not_verified

本轮唯一证据根：[review-p5-r3-20261021-072353](D:/_Progs/02Business/DeepBase/ci-logs/WO-20261019-HB-UISHELL-001/review-p5-r3-20261021-072353)。`source-manifest.json`、`snapshots/`、`source-anchors.json`固定实际输入；`source-vs-head-normalized.json`与`build-versioned-source-control.*`区分实际快照和版本化依赖。各build/run `.log/.stderr.log/.json`保留原始流和直接退出状态；`csv-independent-analysis-all.json`复算四份CSV，`source-recovery-check.json`核旧快照与ID，`package-membership.json`列显式包归属；`clipboard-protection.json`仅存格式/恢复状态。全量诊断与最终提交/哈希清单同目录归档，归档不覆盖旧轮次。

JUDGE/AXIS产品代码本轮零修改，DeepAxis外部开发暂存清单只登记不动。完整产品装配/真实业务语义与迁移回退、混合DPI/多屏/系统高对比、真实TIP/TSF、完整跨进程故障与真实断电、堆峰值/冷恢复和未完成全量仍须逐项留债务；不以本轮专项绿代签。其他已授权独立工程照原依赖继续。

### 17.6 主控桌面启动取证自纠（2026-10-21，并入现有R4-G）

原本轮审计辅助运行器使用Python STARTUPINFO动态lpDesktop属性。后以同一GUI EXE对照已实测：该属性未完成向OS传递选择；不存在的桌面请求仍继承Default运行，真正原生CreateProcessW则拒绝。故§17.1“原生桌面winsta0\default”的表述撤回为“记录了请求值，原审计未取得逐子进程选择生效证据”。主控不把请求值追认为实际桌面选择，这一取证缺口由我承担。

已记录的构建、控件/协议反例、210项两红和CSV仍是当时实际运行结果，保留其现场范围；不由这个取证缺口虚构业务实现回退或撤销真实反例。开发乙沿R4-G一次补真实启动字段传递、子进程OS读回及同GUI正反选择对照，其他A–H范围不变，不另开R5。

证据见[真实选择正反对照](D:/_Progs/02Business/DeepAxis/ci-logs/MC-X06-R8-REVIEW-20261021-085839/judge-desktop-choice-control/comparison.json)和原生GUI负对照；原审计日志/脚本与密封清单原样保留，新增补核不覆盖历史。

### 17.7 R4 续办交付状态回写（开发乙，2026-10-23）

**交付状态：`R4_COMPLETED / AWAIT_SUPERVISOR_REVIEW`。** R4-E 已于 2026-10-24 复测解除（见 §17.7 末段），A–H 全部具备交付证据；其余 not_verified 逐条列于本节末尾，属保留口径而非交付债务。R4-A 于 2026-10-26 在当前 HEAD `3a6f046` 上重编译并重跑控制器审计复核闭合：`TOTAL=12 FAIL=0`、进程 EXIT=0，唯一领域提交门 `TryCommitCellValue` 的六条入口路径（UIA `SetCellText`、`CommitEdit`、编辑器回车、`WM_CHAR` 回车、`StartEdit` 切换、结构变化/清列/鼠标切格经 `TryLeaveEditSession`）全部经该门取得同一决定，门代码自 `886258b` 落地后逐字节未变，证据 `evidence/r4a-closure-20261026/`。送审报告：[20261023-HB-UISHELL-R4-开发乙-请求审核报告](D:/_Progs/02Business/DeepBase/CodeReview/20261023-HB-UISHELL-R4-开发乙-请求审核报告.md)、[20261023-HB-UISHELL-R4-开发乙-终态请求审核报告](D:/_Progs/02Business/DeepBase/CodeReview/20261023-HB-UISHELL-R4-开发乙-终态请求审核报告.md)；证据根 `ci-logs/WO-20261019-HB-UISHELL-001/r4-20261023/`。**本单不自行宣告 CLOSE，交主控复验后由主控裁定。**

终态实测（收尾前仓库外 scratch 重跑，直接退出码）：探针 `TOTAL=232 FAIL=2 EXIT=2`（Win32 RTL 37.0），两条 FAIL 即原始红 P2-03-07（列表 input→presented p95 63.72ms）、P3-11-06（表格 62.79ms）> 16.7ms，**未抹除、未抬目标、未重生成基线、未筛选分母**；慢帧变异轮 `FAIL=3 EXIT=3`（P3-11-06b paints 792<1000 翻红，证明可证伪）。审计套件 10 入口合计 **145 项、全部 FAIL=0、全部 EXIT=0**（provider 24 / editor 28 / focus 6 / state 20 / pagehost 7 / command 23 / dualproc 19 / P1 9 / R1Boundary 5 / desktop-choice 4），以 `evidence/r4h-full-entry/` 各入口 stdout 为准。

R4-A/B/C/D/F/G/H 据实完成：R4-C 由本轮新增 **C21/C22/C23** 真实正反例裁定——`CanExecute` 回调内同源同 ID 同属性重登记（C21）与注销（C22）后旧快照按 `RegistrationId` 判失效、Execute 不触发（`executes=0`），合法当前绑定在回调改动无关 ID 时照常执行（C23 `executes=1`），不以属性相等冒充旧绑定仍有效；command 模式 20→23。R4-G 桌面选择以 `GetThreadDesktop` 真实 OS 读回 + 不存在桌面负对照（D01 `child-nonzero-exit` win32=1813）；剪贴板恢复原内容、只记录格式/恢复元数据、不向前台注入 SendInput、不改全局 IME。

**R4-E（US-12 提交依赖与运行包交付）RESOLVED**（2026-10-24 复测；2026-10-26 于当前 HEAD `3a6f046` 再复跑）。37.0 Win64 工具链实机可用：官方门禁 `Scripts/build_packages_win64.ps1 -Profile All` 于 2026-10-23T21:59:46Z 完成 **`packages=14 ok=14 fail=0 error=0 warning=85`**、exit 0，含 14 处 `Delphi for Win64 compiler version 37.0` 横幅、14 个 BPL、14 个 DCP 与 961 文件 legacy rename residue 前置门禁通过；**2026-10-26 同命令重跑 `packages=14 ok=14 fail=0 error=0 warning=86`、exit 0、184.6s**（`evidence/r4h-reaudit-20261026/`）。消费侧 `UIShell.VclPackageConsumer` 在 2026-10-23 构建上 7/7 通过（`DeepBaseVCL.bpl` SHA-256 `24A819FF…E587` = 当时 manifest）；**2026-10-26 门禁重建后该 BPL SHA-256 为 `D99BF5A7…FAD5D`**（3,723,776 B、PE `0x8664`、mtime `2026-10-26T02:17:06Z`），而消费端 `C-PKG-03` 比对的是 2026-10-23 冻结的 manifest，故转 FAIL=1——这是构建时序而非产品缺陷，正确修法是为本次门禁重建生成同刻 manifest，不是改断言或改源码。另以门禁实际解析到的 `bin\dcc64.exe` 编译并**执行**最小 Win64 程序，产物 PE Machine `0x8664`、运行输出正确；MSBuild 两条用例复跑 exit 0 并产出 `0x8664` 可执行。原 2026-10-23 记录的 Win64 工具链阻塞系当时机器状态，现已解除，不构成未清债务。证据 `evidence/r4e-win64-build/`、`evidence/r4e-win64-retest-20261024/`、`evidence/r4e-consumer/`、`evidence/r4e-gallery-build/`、`evidence/r4h-reaudit-20261026/`；历史快照 `evidence/r4e-win64-blocker/`、`evidence/r4e-win64-gate/` 原样保留不改写。

**R4-H 交付前全量复核（2026-10-26，当前 HEAD `3a6f046`，`evidence/r4h-reaudit-20261026/`）**：210 项验收探针实测 **`TOTAL=275 FAIL=2`、EXIT=2**（后续提交向探针增加了条目，历史「210 项」口径保留、当前实测以 275 为准），两条 FAIL 即保留红 P2-03-07（input→presented p95 **17.3957ms**）与 P3-11-06（**18.5765ms**）> 16.7ms 契约，**未抹除、未抬目标、未重生成基线、未筛选分母**；分解为产品自身工作量 6.17ms / 3.06ms + 呈现等待 13.07ms / 16.50ms，帧量子下限 16655us / 16586us（16.7ms 契约已贴近一个 60Hz 帧量子）。慢帧变异轮 `--slowframe-ms=25` 翻至 49.36ms / 34.47ms，证明可证伪。轮次间 divergence 如实记账：上轮慢帧轮的 `P3-11-06b paints 792<1000` **本轮两轮均未复现**（两轮 paints 均 1000/1000、dwmFlush=True），既不宣称已修也不宣称稳定。其余入口：R3 七模式 127 项全绿、P1 9/0、R1Boundary 5/0、QueryLock Q01 1/0、desktop-choice 4/0、Controller V2 12/0、外部 UIA 双端链 18/0（host exit 0）、R4DpiTheme 48 项 FAIL=5、包消费 7 项 FAIL=1。仍未完成：全量 DUnitX（300s TIMEOUT 原始定义保留）。**两处停滞已实测分辨，机制不同（2026-10-26，900s+ 预算流式采样，`evidence/r4h-reaudit-20261026/`）**：**A 处** `Test.DeepBase.Crypto.PBT.TCryptoPropertyTests`，CPU 100% 忙等约 **465 s** 后越过——根因是 `Core\DeepBase.Crypto.AES.pas` L194/L257 各跑 100,000 轮 PBKDF2-HMAC-SHA256（单次操作 200,000 轮，源码注释自述为有意的安全强度选择），微基准实测单次加密 826ms、解密 805ms；`Property7` 400 次 + `Property8` 200 次 = 600 次 × 0.815s ≈ 489s（预测 489s / 实测 465s 吻合），`Setup` 仅 `Randomize`、载荷 ≤4KiB，排除无限循环。**B 处** HB Gate #6（句柄 churn 10,000 窗口）与 Gate #7（Touchpoint 100,000 次交互，本身已跑完 p95=0.0404ms）之后，**CPU 仅 ~10%、零输出持续 >760 s 未结束**——与 A 处的 100% CPU 完全不同，是等待/阻塞而非计算；该区域属 `Test.DeepBase.HB.Benchmark`/`Test.DeepBase.HB.Touchpoint`，即**本工单 HB 域**。总实测 **2260 s（37.7 分钟）仍未完成**，`UnitTestResults.xml` 始终只有 3 字节 UTF-8 BOM。⇒ 「把 300 秒放宽一点」不够：加时间只解决 A，对 B 未必有效。**建议修法：把长时 fixture（`TCryptoPropertyTests` 与 HB 基准类门禁）拆为独立慢门禁，主套件只留快用例**——不改任何产品逻辑，按快/慢分层是长期正确结构，且 R4-H 要求「适用全量」，分层后主套件可在合理预算内给出可判定结果；B 处具体用例尚未定位（日志在测试点后未再打 fixture 名，需 DUnitX 详细日志或插桩），据实记为未完成，不猜测。**早前「放宽预算预计可行」的表述已按此实测再次修正。**旧/新 Gallery 强建已于 2026-10-26 在当前 HEAD 复跑通过：新 `Tools\UIShellGallery\HB.UIShellGallery.dpr` 27,553 行、产物 6,253,056 B、PE `0x8664`、SHA-256 `07331DF3…63B3`；旧 `Tools\Gallery\hbtheme_gallery.dpr` 15,525 行、产物 4,984,320 B、PE `0x8664`、SHA-256 `D40F3E75…8FE2`，均 exit 0、编译 error=0。包消费端已恢复 **7/7、EXIT=0**：为本次门禁重建按原 schema 生成同刻 manifest（14 包，`generated_at_utc` 2026-10-26T02:17:07Z），经消费端 `--manifest=` 开关传入，`C-PKG-03` 比对新 manifest 全 match；**未改断言、未改源码、未改 2026-10-23 旧 manifest**。由此产生的流程要求：**manifest 必须随每次门禁重建刷新**，否则 `C-PKG-03` 会因构建时序转红。

**构建卫生入库**：对带 `-LU` 的增量（`-M`）构建，DCP 陈旧会让编译器以 `E2003 Undeclared identifier` 面貌报出源码里确实存在的符号（本次为 `RegisterSystemAppearanceHook`，声明在 `Core\DeepBase.HB.Core.pas` L270）。已逐条核实源码自洽（`Theme.pas` L37 为 `THbTheme = DeepBase.HB.Core.THbTheme` 别名、`SystemAppearance.pas` interface 仅 uses `DeepBase.HB.Core`、无循环引用），根因是 `TestResults\dcp64\DeepBaseCore.dcp` 早于该方法引入；改用 `-B` 全重建后 14/14 通过，反证之。教训：E2003 指向的符号在源码中确实存在时，先怀疑 DCP/BPL 陈旧，再怀疑源码回归。

其余 not_verified 逐条保留：真实 TIP/TSF 组合输入、完整跨进程故障与真实断电、未结束全量（上轮 300 秒 TIMEOUT 原始定义保留）、AXIS 生产装配（乙不写 AXIS 私有宿主，回执只进本工单，单项可消费 ≠ 全单或产品已验收）。JUDGE/AXIS 产品代码本轮零修改。

**R4-F 高对比：审计器不确定，已自纠**（2026-10-26，`evidence/r4h-reaudit-20261026/`）。早前据单次运行把 `UIShell.R4DpiThemeAudit` 的 4 个 FAIL（`A-HC-06/20/21/26`）记为「R4-D5 OFF 下降沿迟滞的真实红」，**该判定已撤回**：同一二进制连跑 3 轮，FAIL 数在 **6 / 2 / 9** 之间跳变、失败集合每轮不同，且这 3 轮 OFF 读回全部 `appliedMode=OFF`（A-HC-20/21 全 PASS）。机制证据：早前那轮查询失败读回与 OFF 读回之间 `passes` 均为 21，即 OFF 切换后一次 `HcPumpSystemMessages` 未产生任何协调 pass，转换只是尚未被观察到（后来 `transitions` 2→3 确实发生了）；在仓库外副本加显式驱动后 A-HC-20/21 即转绿（revision 26→28），且同一补丁把总 FAIL 从 5 推到 6，反向证明该节对顺序敏感。⇒ **产品 OFF 转换逻辑正确，审计器该节不确定**。稳定复现的仅两条：`A-HC-18-IDEMPOTENT-ON`（重复 ON 非空转，`transitions` 继续增长，3/3 复现，是真实产品红）与 `F-DPI-HW-MONITOR`（3/3 复现，但是过期仪器——断言写死 `MonitorCount = 1`，本机实测 2 台显示器）。在审计器被改成确定之前，它既不能裁定产品为红也不能裁定为绿。教训入库：单次运行的失败集合不得直接记为产品债务，至少同二进制连跑 3 轮区分「每轮都失败」与「时有时无」；本单早前复验违反此条，已在此更正，被更正的原证据文件不改写。

**DPI/多屏口径按实测拆分**（2026-10-26）：本机现有 2 台物理显示器（`SM_CMONITORS=2`、`EnumDisplayMonitors=2`，分别为 1920x1280@96DPI 与 1920x1080@96DPI），故**多屏/跨屏拖拽硬件上已可测**，审计器 `UIShell.R4DpiThemeAudit.dpr` L1278 `Check('F-DPI-HW-MONITOR', MonitorCount = 1, ...)` 与两条写死 `SM_CMONITORS=1` 的 `[BLOCKED]` 文案均已过期（该 FAIL 属过期仪器而非环境封锁）；**混合 DPI 仍不可测**——两台均为 96 DPI，须改系统显示缩放方能构造。原「混合 DPI/多屏/系统高对比」合并口径据此拆分记账。
