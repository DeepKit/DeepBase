#!/usr/bin/env bash
# WO-20261106-MC3 / S16 / §16-A.2 Q12 总控：顺序三跑，避免两份全量重叠导致耗时干扰（S16-4 行纪律）
# 顺序：①默认 env 复现 Z:\Temp 拒绝访问(120s) ②隔离 env EOF 全量(240s) ③隔离 env open-pipe 全量(240s)
# 单一受控上限：两形态均 240s（< 工具单次 600s 上限）；每跑外层 GNU timeout 兜底 +70s。
# 全程不无限等待：运行器内部轮询 timeout_s 后 kill+wait；外层 timeout --kill-after 再兜底。
set -u

OUT_W='D:/_Progs/02Business/DeepBase/ci-logs/WO-20261106-MC3/q7/s16'
EXE_W='D:/_Progs/02Business/wo-mc3-s14-d4/.tmp/build-gate/exe/Tests/DeepBaseTests.exe'
EXE_P='/d/_Progs/02Business/wo-mc3-s14-d4/.tmp/build-gate/exe/Tests/DeepBaseTests.exe'
PY='/c/Users/fuyi.it/.workbuddy/binaries/python/versions/3.13.12/python'
R="$OUT_W/s16-q12-runner.py"

echo "RUN_ALL_START $(date '+%Y-%m-%d %H:%M:%S %z')"
echo "TREE=wo-mc3-s14-d4 @ b9c35065 (clean, 复用; 禁 worktree add)"
echo "EXE=$EXE_W"
if [ -f "$EXE_P" ]; then echo "EXE_EXISTS=yes bytes=$(wc -c < "$EXE_P")"; else echo "EXE_EXISTS=no"; fi
echo "SINGLE_CAP_S=240  TOOL_CAP_S=600"

# ① 复现：默认 env（TEMP=TMP=z:\Temp），EOF 形态 stdin，120s
timeout --kill-after=10s 190 "$PY" "$R" repro-z-120s repro_z "$EXE_W" "$OUT_W" 120 default
echo "REPRO_Z_DONE shell_rc=$? $(date '+%H:%M:%S')"

# ② 隔离修复后 EOF 全量（TEMP/TMP/TMPDIR=D:\Temp），同一上限 240s
timeout --kill-after=10s 310 "$PY" "$R" eof-240s eof "$EXE_W" "$OUT_W" 240 isolated
echo "EOF_DONE shell_rc=$? $(date '+%H:%M:%S')"

# ③ 隔离修复后 open-pipe 全量，同一上限 240s
timeout --kill-after=10s 310 "$PY" "$R" openpipe-240s openpipe "$EXE_W" "$OUT_W" 240 isolated
echo "OPENPIPE_DONE shell_rc=$? $(date '+%H:%M:%S')"

echo "RUN_ALL_END $(date '+%Y-%m-%d %H:%M:%S %z')"
