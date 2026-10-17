# WO-20261017-HB-乙-A11YGATE：调色板对比度机械门禁 交付报告

> 签发工单：`docs/ui/work-orders/WO-20261017-HB-乙-A11YGATE-调色板对比度机械门禁.md`  
> 执单角色：**开发乙**  
> 交付基线：`8394cbb`  
> 交付日期：2026-10-17  
> 门禁依据：`docs/29.ui.HB视觉基础设施-总设计与原生桌面全景架构书.md` §3.1 语义色契约（Ink ≥ 9:1, InkMuted ≥ 4.5:1）  

---

## 一、交付总览

| # | 任务项 | 交付物绝对路径 / 相对路径 | 验证结论 |
|---|---|---|---|
| **1** | 对比度机械门禁本体 | [check_palette_contrast.js](file:///d:/_Progs/02Business/DeepBase/09_工程脚本/contrast-gate/check_palette_contrast.js) | ✅ 机械抽取 SSOT，零手工色表，违规必拦，未通过报 EXIT=1，空扫报 EXIT=2 |
| **2** | 门禁负向样本测试 | [test_negative_sample.js](file:///d:/_Progs/02Business/DeepBase/09_工程脚本/contrast-gate/test_negative_sample.js) | ✅ 9 例样本全过（控制组=0，Ink不足=1，Muted不足=1，全违规=1，缺字段=2，坏JSON=2，空扫=2，文件缺失=3，坏参数=3） |
| **3** | 修复 5 处违规色值 | [DeepBase.HB.Palettes.pas](file:///d:/_Progs/02Business/DeepBase/Core/DeepBase.HB.Palettes.pas) | ✅ 4 套主题微调（Huanjin/DeepARW/TeaGreen/JadeEmerald），40 色对全部 100% 达标 |
| **4** | 门禁矩阵登记 | [README-门禁覆盖面.md](file:///d:/_Progs/02Business/DeepBase/09_工程脚本/README-门禁覆盖面.md) | ✅ 纳入静态门禁总表 §一 与 fail-closed 现状表 §三 |
| **5** | 完整审计证据包 | `CodeReview/20261017-AUDIT-乙-A11YGATE-证据/` | ✅ 源码、原始跑录、Python 独立复算、同屏对比图全量落盘 |

---

## 二、调色板对比度修复明细

根据 WCAG 2.1 相对亮度对比度公式：
$$L = 0.2126 \times R_{\text{linear}} + 0.7152 \times G_{\text{linear}} + 0.0722 \times B_{\text{linear}}$$
$$\text{Contrast Ratio} = \frac{L_1 + 0.05}{L_2 + 0.05} \quad (L_1 \ge L_2)$$

### 1. 修复前后 5 处色值变动与实测对比

| 主题 ID | 属性 | 修前色值 | 修前实测与判据 | 修后色值 | 修后实测与判据 | 视觉调整说明 |
|---|---|---|---|---|---|---|
| **huanjin-gold** | `inkMuted` | `#8A8175` | vs surf `#FFFDF8`: 3.77:1 ❌<br>vs alt `#FFF6E6`: 3.57:1 ❌ | `#766F64` | vs surf: **4.89:1** ✅<br>vs alt: **4.63:1** ✅ | 保持暖金底色相（H=36.7°），等比降低亮度至 42.7%，兼顾品牌温润感与弱化字可读性 |
| **deeparw-indigo** | `inkMuted` | `#64748B` | vs surf `#F8FAFC`: 4.55:1 ✅<br>vs alt `#F1F5F9`: 4.34:1 ❌ | `#5F6F85` | vs surf: **4.90:1** ✅<br>vs alt: **4.68:1** ✅ | 保持 Slate 靛灰冷调（H=214.7°），轻微加深，surface 与 surfaceAlt 两处均留出充裕安全裕量 |
| **tea-green** | `inkMuted` | `#687560` | vs surf `#F7F8F5`: 4.58:1 ✅<br>vs alt `#EDF0E9`: 4.24:1 ❌ | `#626E5A` | vs surf: **5.06:1** ✅<br>vs alt: **4.68:1** ✅ | 保持茶青草木色相（H=96.0°），微调加深至 4.68:1，不压临界线 |
| **jade-emerald** | `ink` | `#064E3B` | vs surf `#F0FDF4`: 9.28:1 ✅<br>vs alt `#DCFCE7`: 8.85:1 ❌ | `#054B39` | vs surf: **9.68:1** ✅<br>vs alt: **9.23:1** ✅ | 仅加深正文 Ink 3 点分量（G: 78→75），保持翠绿纯正生机感，双面稳过 9.0:1 严苛门槛 |

---

## 三、全量 10 套内置主题 × 4 色对复算台账（Python 独立复算逐值闭合）

数据源抽取自 [DeepBase.HB.Palettes.pas](file:///d:/_Progs/02Business/DeepBase/Core/DeepBase.HB.Palettes.pas)，由独立复算脚本 `recalc_contrast.py` 逐色对验证：

| # | 主题 ID | Ink vs Surface (≥9.0:1) | Ink vs SurfaceAlt (≥9.0:1) | InkMuted vs Surface (≥4.5:1) | InkMuted vs SurfaceAlt (≥4.5:1) | 结论 |
|---|---|---|---|---|---|---|
| 1 | `huanjin-gold` | **14.92:1** [OK] | **14.14:1** [OK] | **4.89:1** [OK] | **4.63:1** [OK] | 🟢 PASS |
| 2 | `huanjin-night` | **16.03:1** [OK] | **13.90:1** [OK] | **6.93:1** [OK] | **6.01:1** [OK] | 🟢 PASS |
| 3 | `deeparw-indigo` | **17.06:1** [OK] | **16.30:1** [OK] | **4.90:1** [OK] | **4.68:1** [OK] | 🟢 PASS |
| 4 | `admin-graphite` | **17.06:1** [OK] | **13.98:1** [OK] | **6.96:1** [OK] | **5.71:1** [OK] | 🟢 PASS |
| 5 | `jade-emerald` | **9.68:1** [OK] | **9.23:1** [OK] | **5.24:1** [OK] | **4.99:1** [OK] | 🟢 PASS |
| 6 | `rose-clay` | **14.23:1** [OK] | **13.02:1** [OK] | **7.30:1** [OK] | **6.68:1** [OK] | 🟢 PASS |
| 7 | `frost-contrast` | **21.00:1** [OK] | **20.07:1** [OK] | **7.58:1** [OK] | **7.24:1** [OK] | 🟢 PASS |
| 8 | `ocean-deep` | **17.05:1** [OK] | **14.46:1** [OK] | **6.03:1** [OK] | **5.12:1** [OK] | 🟢 PASS |
| 9 | `violet-dusk` | **16.64:1** [OK] | **14.59:1** [OK] | **6.70:1** [OK] | **5.88:1** [OK] | 🟢 PASS |
| 10 | `tea-green` | **11.67:1** [OK] | **10.80:1** [OK] | **5.05:1** [OK] | **4.68:1** [OK] | 🟢 PASS |

---

## 四、门禁机制与防御性设计

1. **SSOT 机械抽取**：
   - 门禁脚本通过 Pascal 词法块正则匹配 `JSON_[A-Z0-9_]+\s*=\s*([\s\S]*?);`，提取字符串字面量拼合为完整 JSON，现抽现算。
   - 杜绝手工色表，源码变更与门禁判定绝对同步。
2. **Fail-Closed 坚固防御**：
   - 若扫描到 0 套主题、目标文件不存在、JSON 解析语法失败、缺少 `surface/surfaceAlt/ink/inkMuted` 关键字段，一律报 `EXIT≠0`（EXIT=2 或 EXIT=3）。
   - 杜绝任何空跑假绿（fail-open）风险。
3. **负向测试全集通过**：
   - [test_negative_sample.js](file:///d:/_Progs/02Business/DeepBase/09_工程脚本/contrast-gate/test_negative_sample.js) 运行结果全部达标：
     ```text
     OK  期望 EXIT=0 实得 0  — ① 控制组：全量色对达标 → EXIT=0
     OK  期望 EXIT=1 实得 1  — ② 负向样本 1：Ink 对比度不足 (< 9:1) → 必红 EXIT=1
     OK  期望 EXIT=1 实得 1  — ③ 负向样本 2：InkMuted 对比度不足 (< 4.5:1) → 必红 EXIT=1
     OK  期望 EXIT=1 实得 1  — ④ 负向样本 3：多项色对全部违规 → 必红 EXIT=1
     OK  期望 EXIT=2 实得 2  — ⑤ fail-closed 结构缺失：缺 inkMuted 字段 → 拒放行 EXIT=2
     OK  期望 EXIT=2 实得 2  — ⑥ fail-closed 语法损坏：JSON 解析失败 → 拒放行 EXIT=2
     OK  期望 EXIT=2 实得 2  — ⑦ fail-closed 空扫描：扫到 0 套主题 → 拒放行 EXIT=2
     OK  期望 EXIT=3 实得 3  — ⑧ fail-closed 文件缺失：目标文件不存在 → 拒放行 EXIT=3
     OK  期望 EXIT=3 实得 3  — ⑨ fail-closed 参数校验：未知参数 --badarg → 拒放行 EXIT=3
     全部 9 例样本按预期通过（含控制组、2例核心负向、5例fail-closed防御）。
     ```

---

## 五、全量门禁与回归验证证据

1. **调色板对比度门禁（check_palette_contrast.js）**：`EXIT=0`
   ```text
   调色板对比度门禁通过：检查了 10 套主题共 40 个色对（Ink vs surface/surfaceAlt ≥ 9:1，InkMuted vs surface/surfaceAlt ≥ 4.5:1），0 项违规
   ```
2. **源码编码门禁（check_pas_encoding.js）**：`EXIT=0`
   ```text
   编码门禁通过：1020 个 .pas + 902 个扩展面文件
   ```
3. **行尾规范门禁（check_eol.js）**：`EXIT=0`
   ```text
   行尾门禁通过：检查了 1765 个文件（.pas CRLF / .md LF），跳过目录 11
   ```
4. **乱码破坏门禁（check_mojibake.js）**：`EXIT=0`
   ```text
   丙类损坏门禁通过：扫描 1016 个 .pas，丙-B 命中 0 处（0 件）
   ```
5. **证据编码门禁（check_evidence_encoding.js --all-worktree）**：`EXIT=0`
   ```text
   证据编码门禁通过：扫描 1425 个 CodeReview 证据文件，NUL 违规 0，全部为合法 UTF-8
   ```
6. **HB 主题回归单元测试（DUnitX）**：`PASS 11/11`
   - `Test.DeepBase.VCL.HB.Theme.TTestHbTheme`: 8 用例全部通过，0 泄漏，0 失败。
   - `Test.DeepBase.HBThemeListenerIdentity.TTestHBThemeListenerIdentityA210`: 3 用例全部通过，0 泄漏，0 失败。
7. **同屏对比截图**：
   - [before_after_comparison.png](file:///d:/_Progs/02Business/DeepBase/CodeReview/20261017-AUDIT-乙-A11YGATE-证据/before_after_comparison.png)（242 KB，直观呈现 4 主题修复前后排版与对比度徽章，证明视觉变化仅限次级正文/弱化字可读性清晰化，无品牌调性断裂）。

---

## 六、证据文件清单

- `CodeReview/20261017-AUDIT-乙-A11YGATE-证据/check_palette_contrast.js`
- `CodeReview/20261017-AUDIT-乙-A11YGATE-证据/test_negative_sample.js`
- `CodeReview/20261017-AUDIT-乙-A11YGATE-证据/contrast_gate_clean_output.txt`
- `CodeReview/20261017-AUDIT-乙-A11YGATE-证据/contrast_gate_pre_fix_output.txt`
- `CodeReview/20261017-AUDIT-乙-A11YGATE-证据/negative_sample_output.txt`
- `CodeReview/20261017-AUDIT-乙-A11YGATE-证据/recalc_contrast.py`
- `CodeReview/20261017-AUDIT-乙-A11YGATE-证据/recalc_contrast.txt`
- `CodeReview/20261017-AUDIT-乙-A11YGATE-证据/before_after_comparison.png`

---

交付人：**开发乙**  
请求审核时间：2026-10-17 12:45:00
