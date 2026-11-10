#!/usr/bin/env python
# S26 R-1 基线复算脚本（独立可重放，零写入）
# 用法: cd /d/_Progs/02Business/DeepBase && python ci-logs/WO-20261106-MC3/s26/r1-verify.py
# 唯一基准: ci-logs/WO-20261106-MC3/s20/d4-full-final2.xml = 5414 / 48
import xml.etree.ElementTree as ET
import hashlib
import os
import sys

ROOT = r'D:/_Progs/02Business/DeepBase'
XML = os.path.join(ROOT, 'ci-logs/WO-20261106-MC3/s20/d4-full-final2.xml')
BASE = os.path.join(ROOT, 'ci-logs/WO-20261106-MC3/s26/r1-baseline-48.txt')

r = ET.parse(XML).getroot()
cs = [e for e in r.iter() if e.tag.lower() == 'test-case']
ng = sorted(
    e.attrib['name'] + '\t' + e.attrib['result']
    for e in cs
    if e.attrib.get('result', '').lower() not in ('success', 'ignored', 'passed')
)
b = ('\n'.join(ng) + '\n').encode()
disk = open(BASE, 'rb').read()

print('XML            =', XML)
print('XML_SHA256     =', hashlib.sha256(open(XML, 'rb').read()).hexdigest())
print('ROOT_TOTAL     =', r.attrib.get('total'), '(套件层读数，不作总数判据)')
print('TOTAL_TEST_CASES =', len(cs))
print('NONGREEN       =', len(ng))
print('BASELINE_SHA256=', hashlib.sha256(b).hexdigest())
print('DISK_SHA256    =', hashlib.sha256(disk).hexdigest())
print('MATCH          =', b == disk)
print('EXPECTED       = 5414 / 48 / MATCH=True')
ok = (len(cs) == 5414 and len(ng) == 48 and b == disk)
print('VERDICT        =', 'PASS' if ok else 'FAIL')
sys.exit(0 if ok else 1)
