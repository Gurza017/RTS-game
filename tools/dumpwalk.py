"""Разбор минидампа вылета .exe без символов: исключение, поток, стек,
кандидаты адресов возврата внутри шаблона Godot, дизассемблирование функций
по .pdata и строки, на которые они ссылаются (имя функции по подсказкам).
Запуск: python -I dumpwalk.py <dump> <template.exe> [глубина]"""
import sys, os, struct, re
sys.stdout.reconfigure(encoding='utf-8')
sys.path.append(os.path.expandvars(r'%APPDATA%\Python\Python312\site-packages'))
from minidump.minidumpfile import MinidumpFile
import pefile, capstone

dump_path, exe_path = sys.argv[1], sys.argv[2]
DEPTH = int(sys.argv[3]) if len(sys.argv) > 3 else 12

md = MinidumpFile.parse(dump_path)
exc = md.exception.exception_records[0]
_ec = exc.ExceptionRecord.ExceptionCode
_ec = _ec.value if hasattr(_ec, 'value') else int(_ec)
print("exception: code=0x%x addr=0x%x thread=%d" % (_ec, exc.ExceptionRecord.ExceptionAddress, exc.ThreadId))
params = exc.ExceptionRecord.ExceptionInformation
if params:
    print("  av: %s addr=0x%x" % ({0: 'read', 1: 'write', 8: 'exec'}.get(params[0], params[0]), params[1] if len(params) > 1 else 0))

# Модуль .exe
exe_mod = None
for m in md.modules.modules:
    if m.name.lower().endswith('.exe') and 'alfa' in m.name.lower():
        exe_mod = m
print("exe module: %s base=0x%x size=0x%x" % (exe_mod.name, exe_mod.baseaddress, exe_mod.size))
base = exe_mod.baseaddress
print("modules at fault addr:", [m.name for m in md.modules.modules if m.baseaddress <= exc.ExceptionRecord.ExceptionAddress < m.baseaddress + m.size])

# Потоки
threads = md.threads.threads
main_tid = threads[0].ThreadId
print("threads: %d, first (main?) tid=%d, exception tid=%d" % (len(threads), main_tid, exc.ThreadId))
th = [t for t in threads if t.ThreadId == exc.ThreadId][0]
reader = md.get_reader()
buff = reader.get_buffered_reader()

# Контекст: minidump парсит CONTEXT для amd64
ctx = th.ContextObject
rsp = rip = None
if ctx is not None:
    rsp = getattr(ctx, 'Rsp', None); rip = getattr(ctx, 'Rip', None)
    print("ctx: rip=0x%x rsp=0x%x rax=0x%x rcx=0x%x rdx=0x%x r8=0x%x r9=0x%x rdi=0x%x rsi=0x%x rbx=0x%x" % (
        ctx.Rip, ctx.Rsp, ctx.Rax, ctx.Rcx, ctx.Rdx, ctx.R8, ctx.R9, ctx.Rdi, ctx.Rsi, ctx.Rbx))
# Контекст В МОМЕНТ ИСКЛЮЧЕНИЯ лежит в потоке исключения (CONTEXT_AMD64 сырьём)
try:
    loc = exc.ThreadContext
    raw = open(dump_path, 'rb')
    raw.seek(loc.Rva)
    cxt = raw.read(loc.DataSize)
    regs = {n: struct.unpack_from('<Q', cxt, o)[0] for n, o in [('rax', 0x78), ('rcx', 0x80), ('rdx', 0x88), ('rbx', 0x90),
        ('rsp', 0x98), ('rbp', 0xa0), ('rsi', 0xa8), ('rdi', 0xb0), ('r8', 0xb8), ('r9', 0xc0), ('r10', 0xc8), ('r11', 0xd0),
        ('r12', 0xd8), ('r13', 0xe0), ('r14', 0xe8), ('r15', 0xf0), ('rip', 0xf8)]}
    print("crash ctx:", ' '.join('%s=0x%x' % (k, v) for k, v in regs.items()))
    rsp = regs['rsp']; rip = regs['rip']
except Exception as e:
    print("crash ctx недоступен:", e)
if rsp is None:
    rsp = th.Stack.StartOfMemoryRange
# Стек читаем из памяти дампа от RSP момента вылета вверх (сколько есть)
stack_start = rsp
stack = b''
for want in (0x20000, 0x10000, 0x8000, 0x4000, 0x2000, 0x1000):
    try:
        buff.move(stack_start)
        stack = buff.read(want)
        break
    except Exception:
        continue
print("stack: 0x%x read=0x%x" % (stack_start, len(stack)))

pe = pefile.PE(exe_path)
text = [s for s in pe.sections if s.Name.startswith(b'.text')][0]
text_lo = base + text.VirtualAddress
text_hi = text_lo + text.Misc_VirtualSize
img = pe.get_memory_mapped_image()
imgbase = pe.OPTIONAL_HEADER.ImageBase

# .pdata → границы функций
funcs = []
for e in pe.DIRECTORY_ENTRY_EXCEPTION:
    funcs.append((e.struct.BeginAddress, e.struct.EndAddress))
funcs.sort()
import bisect
starts = [f[0] for f in funcs]
def func_of(rva):
    i = bisect.bisect_right(starts, rva) - 1
    if i >= 0 and funcs[i][0] <= rva < funcs[i][1]:
        return funcs[i]
    return None

def rd_str(rva, n=90):
    try:
        b = img[rva:rva + n]
    except Exception:
        return None
    s = b.split(b'\x00')[0]
    if len(s) >= 4 and all(32 <= c < 127 or c >= 128 for c in s):
        return s.decode('utf-8', 'replace')
    # UTF-16?
    w = b[:n]
    try:
        t = w.decode('utf-16-le', 'ignore').split('\x00')[0]
        if len(t) >= 4 and t.isprintable():
            return 'L"' + t + '"'
    except Exception:
        pass
    return None

cs = capstone.Cs(capstone.CS_ARCH_X86, capstone.CS_MODE_64)
cs.detail = True
def describe(rva, tag):
    f = func_of(rva)
    if f is None:
        print("  [%s] rva=0x%x: вне .pdata" % (tag, rva)); return
    print("  [%s] rva=0x%x in func 0x%x..0x%x (+0x%x, len 0x%x)" % (tag, rva, f[0], f[1], rva - f[0], f[1] - f[0]))
    code = img[f[0]:f[1]]
    strs, calls = [], []
    for ins in cs.disasm(code, imgbase + f[0]):
        if ins.mnemonic == 'lea' and 'rip' in ins.op_str:
            for op in ins.operands:
                if op.type == capstone.x86.X86_OP_MEM and op.mem.base == capstone.x86.X86_REG_RIP:
                    tgt = ins.address + ins.size + op.mem.disp - imgbase
                    s = rd_str(tgt)
                    if s: strs.append(s)
        if ins.mnemonic == 'call':
            m = re.match(r'0x([0-9a-f]+)$', ins.op_str)
            if m: calls.append(int(m.group(1), 16) - imgbase)
        if ins.address - imgbase == rva:
            print("     ТУТ: %s %s" % (ins.mnemonic, ins.op_str))
    strs = list(dict.fromkeys(strs))[:12]
    if strs: print("     строки:", strs)
    cs_hint = []
    for c in list(dict.fromkeys(calls))[:40]:
        cf = func_of(c)
        if cf is None: continue
        ccode = img[cf[0]:min(cf[1], cf[0] + 0x600)]
        for ins in cs.disasm(ccode, imgbase + cf[0]):
            if ins.mnemonic == 'lea' and 'rip' in ins.op_str:
                for op in ins.operands:
                    if op.type == capstone.x86.X86_OP_MEM and op.mem.base == capstone.x86.X86_REG_RIP:
                        s = rd_str(ins.address + ins.size + op.mem.disp - imgbase)
                        if s and s not in cs_hint: cs_hint.append('0x%x:%s' % (cf[0], s[:60]))
                        break
            if len(cs_hint) > 10: break
    if cs_hint: print("     вызываемые:", cs_hint[:10])

print("\n=== точка вылета ===")
describe(exc.ExceptionRecord.ExceptionAddress - base, "crash")
if rip and rip != exc.ExceptionRecord.ExceptionAddress:
    describe(rip - base, "rip")

print("\n=== кандидаты адресов возврата в .exe на стеке (от RSP) ===")
off0 = rsp - stack_start
n = 0
for i in range(max(off0, 0), len(stack) - 8, 8):
    v = struct.unpack_from('<Q', stack, i)[0]
    if text_lo <= v < text_hi:
        rva = v - base
        f = func_of(rva)
        # настоящий адрес возврата: перед ним стоит call
        if f is None: continue
        print("rsp+0x%x: rva=0x%x func=0x%x+0x%x" % (i - off0, rva, f[0], rva - f[0]))
        n += 1
        if n >= DEPTH: break

print("\n=== функции со стека (строки-подсказки) ===")
seen_f = set()
cnt = 0
for i in range(max(off0, 0), len(stack) - 8, 8):
    v = struct.unpack_from('<Q', stack, i)[0]
    if text_lo <= v < text_hi:
        f = func_of(v - base)
        if f is None or f[0] in seen_f: continue
        seen_f.add(f[0])
        describe(v - base, "rsp+0x%x" % (i - off0))
        cnt += 1
        if cnt >= DEPTH: break
# Полный листинг вызывающей точку вылета функции (адрес возврата rsp+0)
v0 = struct.unpack_from('<Q', stack, 0)[0]
f0 = func_of(v0 - base) if text_lo <= v0 < text_hi else None
if f0 is not None and f0[1] - f0[0] <= 0x200:
    print("\n=== листинг вызывающей функции 0x%x ===" % f0[0])
    for ins in cs.disasm(img[f0[0]:f0[1]], imgbase + f0[0]):
        print("   0x%x: %s %s" % (ins.address - imgbase, ins.mnemonic, ins.op_str))

for a in sys.argv[4:]:
    if a.startswith('list='):
        rva0 = int(a[5:].split(',')[0], 16)
        f = func_of(rva0)
        if f is None: continue
        n0 = int(a.split(',')[1]) if ',' in a else 60
        print("\n=== листинг 0x%x (функция 0x%x..0x%x) ===" % (rva0, f[0], f[1]))
        k = 0
        for ins in cs.disasm(img[f[0]:f[1]], imgbase + f[0]):
            r = ins.address - imgbase
            if r < rva0 - 0x60: continue
            mark = ' <==' if r == rva0 else ''
            s = ''
            if ins.mnemonic == 'lea' and 'rip' in ins.op_str:
                for op in ins.operands:
                    if op.type == capstone.x86.X86_OP_MEM and op.mem.base == capstone.x86.X86_REG_RIP:
                        t = rd_str(ins.address + ins.size + op.mem.disp - imgbase)
                        if t: s = '   ; "%s"' % t[:50]
            print("   0x%x: %s %s%s%s" % (r, ins.mnemonic, ins.op_str, s, mark))
            k += 1
            if k >= n0: break

print("\n=== другие модули на стеке (первые) ===")
mods = sorted([(m.baseaddress, m.baseaddress + m.size, m.name) for m in md.modules.modules])
seen = 0
for i in range(max(off0, 0), len(stack) - 8, 8):
    v = struct.unpack_from('<Q', stack, i)[0]
    for lo, hi, nm in mods:
        if lo <= v < hi and nm != exe_mod.name:
            print("rsp+0x%x: %s+0x%x" % (i - off0, os.path.basename(nm), v - lo)); seen += 1; break
    if seen >= 8: break
