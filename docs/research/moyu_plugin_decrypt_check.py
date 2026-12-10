#!/usr/bin/env python3
"""Static checks for task-66: PluginEnv.decryptData call site and class availability."""
from pathlib import Path
import re, struct

SMALI = Path('/tmp/plugin-smali/com/crawler/listener/plugins/common/SourceResponseDecryptor.smali')
DEX = Path('/tmp/moyu/classes.dex')
print('== SourceResponseDecryptor.decryptDataField ==')
if SMALI.exists():
    txt = SMALI.read_text(encoding='utf-8', errors='replace')
    hits = [i+1 for i, l in enumerate(txt.splitlines()) if 'PluginEnv;->decryptData' in l]
    print('PluginEnv.decryptData call lines:', hits)
    for ln in hits:
        print(txt.splitlines()[ln-1].strip())
    print('contains crypto/key strings:', bool(re.search(r'chacha|poly1305|AES|myts2026', txt, re.I)))
else:
    print('smali missing:', SMALI)
print('== main DEX class_defs ==')
if DEX.exists():
    d = DEX.read_bytes()[:0x80]
    print('magic', d[:8], 'class_defs_size', struct.unpack_from('<I', d, 0x60)[0])
    raw = DEX.read_bytes()
    print('HostPluginEnv string present:', b'HostPluginEnv' in raw)
else:
    print('dex missing:', DEX)
print('== JNI names/signatures ==')
so = Path('/tmp/moyu/lib/arm64-v8a/libmediacore.so')
if so.exists():
    d = so.read_bytes()
    for va in [0xc2a7, 0xba64, 0xc2bd, 0xcd2d]:
        print(hex(va), d[va:va+80].split(b'\0')[0].decode('utf-8','replace'))
