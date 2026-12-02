# P7 worktree 盘点（只出表，不删除）

生成自 `git worktree list`；移除由主控在归属确认后执行。

| path | HEAD | branch | dir_exists | dirty | last_commit_time | suggest | owner_guess |
|---|---|---|---|---|---|---|---|
| `D:/_Progs/02Business/DeepBase` | `81556f8dd44e` | refs/heads/master | True | yes | 2026-12-02 17:19:49 +0800 | KEEP | DeepBase HB |
| `D:/_Progs/02Business/deeppulse-base-81556f8d` | `81556f8dd44e` | detached | True | no | 2026-12-02 17:19:49 +0800 | KEEP | DeepPulse 主控 |
| `D:/_Progs/02Business/deeppulse-base-ed342bc9` | `ed342bc90bd5` | detached | True | no | 2026-12-01 12:25:13 +0800 | KEEP | DeepPulse 主控 |
| `D:/_Progs/02Business/hb-r4d7-baseline` | `ddc7247a2cdb` | detached | True | no | 2026-10-27 17:42:47 +0800 | confirm-then-remove | HB R4D7 线 |
| `D:/_Progs/02Business/hb-r4d7-dev` | `54309a16be4a` | refs/heads/codex/hb-uishell-r4d7-delivery | True | yes | 2026-11-02 23:59:42 +0800 | confirm-then-remove | HB R4D7 线 |
| `D:/_Progs/02Business/wo-mc3-20261106-detach` | `f854cc25b158` | detached | True | yes | 2026-11-06 12:34:53 +0800 | confirm-then-remove | MC3 线 |
| `D:/_Progs/02Business/wo-mc3-20261113-r1-detach` | `b58bf5323889` | detached | True | no | 2026-11-14 18:30:24 +0800 | confirm-then-remove | MC3 线 |
| `D:/_Progs/02Business/wo-mc3-20261114-r2-detach` | `f40bf1a4b4f7` | detached | True | no | 2026-11-19 11:02:09 +0800 | confirm-then-remove | MC3 线 |
| `D:/_Progs/02Business/wo-mc3-q7-b832fe57` | `b832fe570059` | detached | True | no | 2026-11-06 12:39:24 +0800 | confirm-then-remove | MC3 线 |
| `D:/_Progs/02Business/wo-mc3-q7-ced004b` | `ced004b441fe` | detached | True | no | 2026-10-17 17:37:10 +0800 | confirm-then-remove | MC3 线 |
| `D:/_Progs/02Business/wo-mc3-s12-fix` | `b9c3506519c7` | detached | True | no | 2026-11-06 21:51:37 +0800 | confirm-then-remove | MC3 线 |
| `D:/_Progs/02Business/wo-mc3-s14-base` | `166ff80823a7` | detached | True | no | 2026-11-06 18:59:47 +0800 | confirm-then-remove | MC3 线 |
| `D:/_Progs/02Business/wo-mc3-s14-d4` | `b9c3506519c7` | detached | True | no | 2026-11-06 21:51:37 +0800 | confirm-then-remove | MC3 线 |
| `D:/_Progs/02Business/wo-mc3-s14-d4-base` | `166ff80823a7` | detached | True | no | 2026-11-06 18:59:47 +0800 | confirm-then-remove | MC3 线 |
| `D:/_Progs/02Business/wo-mc3-s14-q10` | `fe091f99fe9c` | detached | True | yes | 2026-11-07 12:19:05 +0800 | confirm-then-remove | MC3 线 |
| `D:/_Progs/02Business/wo-mc3-s14-q9` | `b86c7df08aaa` | refs/heads/wo/WO-20261106-MC3-s19-candidate | True | no | 2026-11-08 07:52:32 +0800 | confirm-then-remove | MC3 线 |
| `D:/_Progs/02Business/wo-mc3-s14-q9-base` | `166ff80823a7` | detached | True | no | 2026-11-06 18:59:47 +0800 | confirm-then-remove | MC3 线 |
| `D:/_Progs/02Business/wo-mc3-s19-clean` | `2edfbb9fd6b1` | detached | True | yes | 2026-11-08 07:06:33 +0800 | confirm-then-remove | MC3 线 |
