#!/usr/bin/env python3
"""Verify the documented PLAIN/CIPHER response format for Moyu V1.29.
This does not claim a key; it validates the 12-byte header + equal-length stream format.
"""
import base64, hashlib, json, re, sys

SAMPLE = '/root/workspace/tingshu-apple/docs/research/moyu-ptrace-plain-samples.txt'
text = open(SAMPLE, encoding='utf-8').read()
blocks = re.split(r'\n### ', text)[1:]
for b in blocks:
    name, rest = b.split('\n', 1)
    plain_line = next(l for l in rest.splitlines() if l.startswith('PLAIN: '))
    cipher_line = next(l for l in rest.splitlines() if l.startswith('CIPHER_B64: '))
    raw = plain_line[7:]
    try:
        plain = json.dumps(json.loads(raw), ensure_ascii=False, separators=(', ', ': ')).encode('utf-8')
    except Exception:
        plain = raw.encode('utf-8')
    cipher = base64.b64decode(cipher_line[11:])
    if len(cipher) != len(plain) + 12:
        raise SystemExit(f'{name}: format mismatch {len(cipher)} != {len(plain)}+12')
    nonce = cipher[:12]
    ks = bytes(a ^ b for a, b in zip(cipher[12:], plain))
    print(f'{name}: plain={len(plain)} cipher={len(cipher)} header=12 nonce={nonce.hex()} ks_sha256={hashlib.sha256(ks).hexdigest()}')
print('ALL PLAIN/CIPHER FORMAT CHECKS PASSED')
