"""Build the P5-R3 delivery manifest (path, bytes, sha256) for the evidence directory."""

import hashlib
import os
import json

HERE = os.path.dirname(os.path.abspath(__file__))
SKIP_DIRS = {'dcu', 'dcu-r3', 'dcu-probe', 'tmp'}
SKIP_EXT = {'.exe', '.dcu', '.map', '.drc', '.o', '.ppu', '.identcache', '.local'}


def sha256(path):
    digest = hashlib.sha256()
    with open(path, 'rb') as handle:
        for chunk in iter(lambda: handle.read(1 << 20), b''):
            digest.update(chunk)
    return digest.hexdigest()


def main():
    entries = []
    for root, dirs, files in os.walk(HERE):
        dirs[:] = [d for d in dirs if d not in SKIP_DIRS]
        for name in files:
            path = os.path.join(root, name)
            ext = os.path.splitext(name)[1].lower()
            if ext in SKIP_EXT:
                continue
            rel = os.path.relpath(path, HERE).replace('\\', '/')
            entries.append({'path': rel, 'bytes': os.path.getsize(path), 'sha256': sha256(path)})
    entries.sort(key=lambda item: item['path'])
    out = os.path.join(HERE, 'MANIFEST-p5-r3.json')
    with open(out, 'w', encoding='utf-8') as handle:
        json.dump({'work_order': 'WO-20261019-HB-UISHELL-001', 'round': 'P5-R3',
                   'role': 'dev-B', 'files': entries}, handle, indent=2)
        handle.write('\n')
    print('manifest entries=%d -> %s' % (len(entries), out))


if __name__ == '__main__':
    main()
