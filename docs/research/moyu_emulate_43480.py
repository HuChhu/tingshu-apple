#!/usr/bin/env python3
# Emulate libmediacore.so encryptANative 0x43480 path (flag=0) and dump 0x503ec0.
import struct, sys
from pathlib import Path
from unicorn import Uc, UC_ARCH_ARM64, UC_MODE_ARM, UC_HOOK_CODE
from unicorn.arm64_const import UC_ARM64_REG_SP, UC_ARM64_REG_X29, UC_ARM64_REG_TPIDR_EL0
from elftools.elf.elffile import ELFFile

SO = Path('/tmp/moyu/lib/arm64-v8a/libmediacore.so')
if len(sys.argv) > 1: SO = Path(sys.argv[1])

def read_cstr(data):
    return data.split(b'\0',1)[0].decode('utf-8','replace')

with open(SO,'rb') as f:
    elf=ELFFile(f)
    segs=[]
    for s in elf.iter_segments():
        if s['p_type']=='PT_LOAD':
            segs.append((s['p_vaddr'], s['p_offset'], s['p_filesz'], s['p_memsz'], s['p_flags']))
    f.seek(0); raw=f.read()

mu=Uc(UC_ARCH_ARM64, UC_MODE_ARM)
for va,off,fsz,msz,fl in segs:
    base=va & ~0xfff
    end=(va+msz+0xfff) & ~0xfff
    while True:
        try: mu.mem_map(base,end-base)
        except Exception:
            # overlapping page range: map only if absent, ignore
            pass
        break
# Map again in exact order if first segment overlapped (Unicorn map is page-level; segments may touch)
for va,off,fsz,msz,fl in segs:
    data=raw[off:off+fsz]
    if len(data)<msz: data += b'\0'*(msz-len(data))
    mu.mem_write(va,data)

stack=0x70000000
mu.mem_map(stack,0x200000)
mu.mem_write(stack, b'\0'*0x200000)
tls=0x71000000
mu.mem_map(tls,0x1000)
mu.mem_write(tls, b'\0'*0x1000)
mu.reg_write(UC_ARM64_REG_SP, stack+0x100000)
mu.reg_write(UC_ARM64_REG_X29, stack+0x100000)
mu.reg_write(UC_ARM64_REG_TPIDR_EL0, tls)
# flag at 0x505ab0 = 0 (initial state)
mu.mem_write(0x505ab0, struct.pack('<I',0))

count=0
def hook(mu,address,size,user):
    global count
    count += 1
mu.hook_add(UC_HOOK_CODE, hook)
try:
    mu.emu_start(0x43480, 0x57fd0, count=200000)
except Exception as e:
    print('EMU_STOP',type(e).__name__,e)
print('instructions',count)
out=bytes(mu.mem_read(0x503ec0,64))
print('503ec0_hex',out.hex())
print('503ec0_utf8',read_cstr(out))
print('503e90_hex',bytes(mu.mem_read(0x503e90,32)).hex())
