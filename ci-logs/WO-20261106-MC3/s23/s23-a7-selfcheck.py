# -*- coding: utf-8 -*-
"""S23 §23-A A-7：活动清单自定位校验（任意 cwd，硬编码 r2，不用 glob 默认名）。

用法：python <本文件绝对或相对路径>
语义：按本文件所在位置定位活动清单 MANIFEST-s22-sha256-r2.txt，
      以清单目录为 cwd 调用 sha256sum -c，逐件复算 committed blob 锚定哈希；
      输出原文 + EXIT / OK / FAILED 计数，退出码透传 sha256sum。
约束：r1（MANIFEST-s22-sha256.txt）为历史失效清单，不在本脚本取值范围内。
"""
import pathlib
import re
import subprocess
import sys

MANIFEST = (pathlib.Path(__file__).resolve().parent.parent
            / 's22' / 'MANIFEST-s22-sha256-r2.txt')

if not MANIFEST.is_file():
    print('MANIFEST_MISSING=%s' % MANIFEST)
    sys.exit(2)

proc = subprocess.run(['sha256sum', '-c', MANIFEST.name],
                      cwd=str(MANIFEST.parent), capture_output=True, text=True)
raw = proc.stdout + proc.stderr
ok = len(re.findall(r': OK\s*$', raw, re.M))
failed = len(re.findall(r': FAILED', raw, re.M))
print(raw, end='')
print('MANIFEST=%s' % MANIFEST)
print('EXIT=%s / %d OK / %d FAILED' % (proc.returncode, ok, failed))
sys.exit(proc.returncode)
