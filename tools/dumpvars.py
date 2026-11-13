"""Ищет на стеке потока исключения массивы Variant (24 байта: тип u32, пад,
16 байт данных) — стек VM GDScript лежит в alloca. Печатает прогоны >= MINRUN."""
import sys, os, struct
sys.stdout.reconfigure(encoding='utf-8')
sys.path.append(os.path.expandvars(r'%APPDATA%\Python\Python312\site-packages'))
from minidump.minidumpfile import MinidumpFile

md = MinidumpFile.parse(sys.argv[1])
rsp = int(sys.argv[2], 16)
span = int(sys.argv[3], 16)
MINRUN = int(sys.argv[4]) if len(sys.argv) > 4 else 4
b = md.get_reader().get_buffered_reader()
b.move(rsp)
stk = b.read(span)

T = {0: 'NIL', 1: 'BOOL', 2: 'INT', 3: 'FLOAT', 4: 'STRING', 5: 'V2', 6: 'V2I', 7: 'RECT2', 9: 'V3', 10: 'V3I',
     12: 'V4', 14: 'PLANE', 15: 'QUAT', 16: 'AABB', 17: 'BASIS', 18: 'XFORM', 20: 'COLOR', 21: 'SNAME', 22: 'NPATH',
     23: 'RID', 24: 'OBJ', 25: 'CALLABLE', 26: 'SIGNAL', 27: 'DICT', 28: 'ARRAY', 29: 'PBYTE', 30: 'PI32', 31: 'PI64',
     32: 'PF32', 33: 'PF64', 34: 'PSTR', 35: 'PV2', 36: 'PV3', 37: 'PCOL', 38: 'PV4'}

def ok(off):
    if off + 24 > len(stk):
        return False
    t, pad = struct.unpack_from('<II', stk, off)
    if t > 38 or pad != 0:
        return False
    d = stk[off + 8: off + 24]
    if t == 0:
        return d == b'\0' * 16
    if t == 1:
        v = struct.unpack_from('<Q', d)[0]
        return v in (0, 1)
    if t in (4, 21, 27, 28, 22) or t >= 29:
        p = struct.unpack_from('<Q', d)[0]
        return 0x10000 < p < 0x7fffffffffff and p % 8 == 0
    return True

def fmt(off):
    t = struct.unpack_from('<I', stk, off)[0]
    d = stk[off + 8: off + 24]
    n = T.get(t, str(t))
    if t == 1: return 'BOOL %d' % d[0]
    if t == 2: return 'INT %d' % struct.unpack_from('<q', d)[0]
    if t == 3: return 'FLOAT %.4f' % struct.unpack_from('<d', d)[0]
    if t == 5: return 'V2 (%.2f, %.2f)' % struct.unpack_from('<ff', d)
    if t == 9: return 'V3 (%.2f, %.2f, %.2f)' % struct.unpack_from('<fff', d)
    if t == 24:
        oid, ptr = struct.unpack_from('<QQ', d)
        return 'OBJ id=0x%x ptr=0x%x' % (oid, ptr)
    if t == 0: return 'NIL'
    return '%s 0x%x' % (n, struct.unpack_from('<Q', d)[0])

used = set()
for start in range(0, len(stk) - 24, 8):
    if start in used:
        continue
    run = []
    o = start
    while ok(o):
        run.append(o); o += 24
    nonnil = sum(1 for x in run if struct.unpack_from('<I', stk, x)[0] != 0)
    if len(run) >= MINRUN and nonnil >= 2:
        print('--- rsp+0x%x: %d вариантов' % (start, len(run)))
        for x in run:
            used.add(x)
            print('   rsp+0x%x  %s' % (x, fmt(x)))
