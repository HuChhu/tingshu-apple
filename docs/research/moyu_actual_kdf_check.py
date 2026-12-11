#!/usr/bin/env python3
"""Check the documented Moyu V1.29 response format and summarize 0x720f0 evidence.
Read-only: validates the two PLAIN/CIPHER pairs and inspects /tmp/libmediacore.dis if present.
"""
import base64, hashlib, json, re
from pathlib import Path

SAMPLES = Path('/root/workspace/tingshu-apple/docs/research/moyu-ptrace-plain-samples.txt')
DIS = Path('/tmp/libmediacore.dis')
text = SAMPLES.read_text(encoding='utf-8')
for block in re.split(r'\n### ', text)[1:]:
    name, rest = block.split('\n', 1)
    plain_raw = next(l[7:] for l in rest.splitlines() if l.startswith('PLAIN: '))
    cipher_b64 = next(l[11:] for l in rest.splitlines() if l.startswith('CIPHER_B64: '))
    try:
        plain_obj = json.loads(plain_raw)
        plain = json.dumps(plain_obj, ensure_ascii=False, separators=(', ', ': ')).encode()
    except Exception:
        plain = plain_raw.encode()
    cipher = base64.b64decode(cipher_b64)
    assert len(cipher) == len(plain) + 12, (name, len(cipher), len(plain))
    ks = bytes(a ^ b for a, b in zip(cipher[12:], plain))
    print(f'{name}: plain={len(plain)} cipher={len(cipher)} header=12 nonce={cipher[:12].hex()} ks_sha256={hashlib.sha256(ks).hexdigest()}')
print('PLAIN/CIPHER FORMAT OK')
if DIS.exists():
    lines = DIS.read_text(errors='replace').splitlines()
    start = next((i for i, l in enumerate(lines) if '   720f0:' in l), None)
    if start is not None:
        block = '\n'.join(lines[start:start+400])
        print('0x720f0 window lines:', len(block.splitlines()))
        print('0x720f0 has adrp 0x503000:', 'adrp\tx8, 0x503000' in block)
        print('0x720f0 has ldrb/strb:', 'ldrb' in block, 'strb' in block)
        print('0x720f0 indirect calls:', block.count('blr\tx8'))
        print('0x720f0 direct call 0x153cbb8:', 'bl\t0x153cbb8' in block)
