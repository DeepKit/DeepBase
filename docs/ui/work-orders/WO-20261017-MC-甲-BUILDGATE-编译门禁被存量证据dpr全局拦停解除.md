# WO-20261017-MC-甲-BUILDGATE：编译门禁自 10-03 起被存量证据 .dpr 全局拦停，解除

> 签发：主控 · 2026-10-17 · 承接：~~甲~~ **乙**（2026-10-17 午后合并订正：老板指令「现在就一个开发」，随合并大单改派唯一开发乙）
> **⚠ 已合并（2026-10-17 主控）**：本单已并入 `WO-20261017-MC-乙-HBMERGE-HB视觉余量与门禁修复合并大单.md`（T2），以合并单为执行正文，本单保留单号追溯。
> 上游依据：`09_工程脚本/build-gate/check_build.js`（EVIDENCE_FACE_DIR 口径，WO-20260926-AUDIT-甲-A6-01 立）

## 一、问题（主控实测，非推断）

`check_build.js --all`（及任何 `--dpr/--dpk` 范围化调用）在**编译之前**即 fail-closed EXIT=2：

```
编译门禁失败(fail-closed)：CodeReview/** 下出现已跟踪的真实 .dpr
（证据附件面不是工程真相源；探针/夹具按 .dpr.template 别名登记）：
  CodeReview/20261003-AUDIT-甲-TPLBOOT-证据/_probe_out/{F5-fixed,F5-head,NC1-typo,NC2-missing-uses}/TPLBOOTProbe.dpr（共 4 处目录 4 个文件，各目录另有 compile.log 不动）
```

- 主控双树对照：父提交 `8394cbb` 与目标 commit `48f9739` 输出**逐字一致** ⇒ 存量，非任何新单引入
- 入库源头：`cf5da64`（2026-10-03，TPLBOOT 交付）——该单把这 5 个探针 `.dpr` 连同 `compile.log` 作证据提交入库，撞上 09-26 立的证据面红线
- 后果：**全量编译门禁自 2026-10-03 起实际停摆**（零级口径的编译判定无法执行；本轮 A11YGATE 验收已被迫在一时性 scratch 树内 `--cached` untrack 这 5 件才能跑真编译）

## 二、工作内容

1. 将 5 个 `TPLBOOTProbe.dpr` 改名为 `TPLBOOTProbe.dpr.template`（门禁注释指定的别名登记形态；**内容逐字节不变**，只改扩展名）
2. 同目录 `compile.log` 等非 `.dpr` 证据件不动
3. 改名后主控亲跑 `check_build.js --all`（隔离树）确认越过证据面检查进入真实编译段（编译结果红绿另论，本单只负责解除拦停）；若编译段暴露存量红，逐件登记归属，**禁为转绿动基线**
4. TPLBOOT 验收结论/回执中引用这 5 个文件路径处，追加一行改名注记（不断链）

## 三、验收判据（主控亲跑）

1. 隔离 `--detach` 工作树 @ 目标 commit：`check_build.js --all` 的失败原因**不再是**「CodeReview/** 下出现已跟踪的真实 .dpr」
2. `git log --follow` 或 diff 证实 5 个文件内容零变化（纯扩展名变更）
3. 证据面 `git ls-files 'CodeReview/**/*.dpr'` = 0

## 四、边界

- 禁改门禁口径本身（EVIDENCE_FACE_DIR 是设计红线，禁为迁就证据件而软化）
- 禁动 5 个文件外的任何 TPLBOOT 证据内容
- 铁律：H15 原子提交；零级口径；不 push
