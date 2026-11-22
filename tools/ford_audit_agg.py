import io, re, sys, collections
p = sys.argv[1]
L = io.open(p, encoding='utf-8', errors='replace').read().splitlines()
out = []
def P(*a): out.append(' '.join(str(x) for x in a))
minute = 0
rows = []
cur = {}
orders = collections.Counter(); jerk = collections.Counter(); chains = collections.Counter()
scans = collections.Counter(); moves = collections.Counter(); aba = collections.Counter()
tgt = collections.Counter(); probes = collections.Counter(); events = collections.Counter()
subs_worst = {}; over = collections.Counter(); deaths = collections.Counter()
stuck_k = collections.Counter(); split_k = collections.Counter()
errs = [l for l in L if 'SCRIPT ERROR' in l or l.startswith('ERROR') or 'Parse Error' in l]
for l in L:
    m = re.search(r'МИНУТА (\d+)', l)
    if m:
        if cur: rows.append(cur)
        cur = {'m': int(m.group(1))}
        w = re.search(r'стена (\d+) с', l); cur['wall'] = int(w.group(1)) if w else 0
        continue
    if not cur: continue
    m = re.search(r'бойцов: игрок (\d+) \(отр (\d+)\) / красный (\d+) \(отр (\d+)\) / орда (\d+) \(отр (\d+)\); тикают (\d+) из (\d+)', l)
    if m: cur['army'] = tuple(int(x) for x in m.groups())
    m = re.search(r'физтик ([\d.]+) мс, кадр логики ([\d.]+) мс; физкадр стены p50 ([\d.]+) / p95 ([\d.]+) / худший ([\d.]+)', l)
    if m: cur['tick'] = tuple(float(x) for x in m.groups())
    m = re.search(r'ПРИКАЗЫ (\d+) \(([\d.]+)/с\):(.*)', l)
    if m:
        cur['orders'] = int(m.group(1))
        for it in m.group(3).split(';'):
            mm = re.match(r'\s*(\S.*?)\|(\w+)\|st\d (\d+)', it)
            if mm: orders[mm.group(1) + '|' + mm.group(2)] += int(mm.group(3))
    if '!!! отряды, которых дёргают' in l:
        for it in l.split(':', 1)[1].split(';'):
            mm = re.match(r'\s*(\S+)\|отряд \d+ \((\w+)/(\d)\) (\d+)', it)
            if mm:
                jerk[mm.group(1) + '|' + mm.group(2) + '/' + mm.group(3)] += 1
    m = re.search(r'переносы точки > 3 м: \{(.*?)\}; возвраты A→B→A: \{(.*?)\}', l)
    if m:
        for k, v in re.findall(r'"([^"]+)": (\d+)', m.group(1)): moves[k] += int(v)
        for k, v in re.findall(r'"([^"]+)": (\d+)', m.group(2)): aba[k] += int(v)
    m = re.match(r'\s+×(\d+)\s+(\S.*)', l)
    if m and '<' in m.group(2):
        key = re.sub(r':\d+', '', m.group(2))
        chains[key[:110]] += int(m.group(1))
    m = re.search(r'СМЕНЫ ЦЕЛИ: взял (\d+), сменил (\d+), бросил (\d+), качнулся назад <3 с (\d+)', l)
    if m:
        cur['tgt'] = tuple(int(x) for x in m.groups())
    m = re.match(r'\s+((?:\w+ взял \d+ сменил \d+ бросил \d+ кач \d+;?\s*)+)', l)
    if m:
        for k, a, b, c, d in re.findall(r'(\w+) взял (\d+) сменил (\d+) бросил (\d+) кач (\d+)', l):
            tgt[k + ' взял'] += int(a); tgt[k + ' сменил'] += int(b); tgt[k + ' бросил'] += int(c); tgt[k + ' кач'] += int(d)
    m = re.search(r'СКАНЫ сетки (\d+) \(', l)
    if m:
        cur['scans'] = int(m.group(1))
        for k, v in re.findall(r'(\w+) (\d+);', l.split(':', 1)[1]): scans[k] += int(v)
    m = re.search(r'НАВИГАЦИЯ: NavPath (\d+) .*?провалено (\d+).*?худший ([\d.]+) мс', l)
    if m: cur['nav'] = (int(m.group(1)), int(m.group(2)), float(m.group(3)))
    if 'ПОДСИСТЕМЫ' in l:
        for k, a, b, c in re.findall(r'(\w+) ([\d.]+)/([\d.]+)/([\d.]+)', l):
            w = float(c)
            if w > subs_worst.get(k, (0, 0))[0]: subs_worst[k] = (w, cur['m'])
    if '!!! чаще раза в кадр' in l:
        for k, v in re.findall(r'(\w+) ([\d.]+)/кадр', l): over[k] += 1
    m = re.search(r'GC/ОБЪЕКТЫ:.*?объектов ([+-]\d+), узлов ([+-]\d+), сирот ([+-]\d+) \(всего узлов (\d+)\)', l)
    if m: cur['gc'] = (int(m.group(1)), int(m.group(2)), int(m.group(3)), int(m.group(4)))
    m = re.search(r'СОБЫТИЯ: \{(.*?)\}; вызволений (\d+), отказов от цели (\d+)', l)
    if m:
        for k, v in re.findall(r'"([^"]+)": (\d+)', m.group(1)): events[k] += int(v)
        events['вызволений'] += int(m.group(2)); events['отказов от цели'] += int(m.group(3))
    m = re.search(r'БРОД-АУДИТ мин \d+: бойцо-выборок залип (\d+), стоит у врага (\d+), мимо врага (\d+) \| пик значков: паника (\d+), «\?» (\d+), шок (\d+)', l)
    if m: cur['ford'] = tuple(int(x) for x in m.groups())
    m = re.match(r'\[ЗОНД (\w+)\]', l)
    if m:
        probes[m.group(1)] += 1
        if m.group(1) == 'stuck_running':
            mm = re.search(r'\((\w+), сторона (\d)\)', l)
            if mm: stuck_k[mm.group(1) + '/' + mm.group(2)] += 1
        if m.group(1) == 'squad_split':
            mm = re.search(r'\((\w+), сторона (\d)\)', l)
            if mm: split_k[mm.group(1) + '/' + mm.group(2)] += 1
if cur: rows.append(cur)
P('ФАЙЛ', p, 'строк', len(L), 'минут', len(rows), 'ошибок', len(errs))
for e in errs[:10]: P('  ', e[:200])
P('\nПОМИНУТНО: мин | стена с | игрок/красный/орда (тикают из) | физтик мс, p50/p95/худший мс | приказов | сканов | цель взял/сменил/бросил/кач | залип/стоит у врага/мимо | паника/?/шок | узлов')
for r in rows:
    a = r.get('army', (0,)*8); t = r.get('tick', (0,)*5); g = r.get('tgt', (0,)*4); f = r.get('ford', (0,)*6); gc = r.get('gc', (0,)*4)
    P('%3d | %4d | %4d/%4d/%4d (%4d из %4d) | %5.2f, %5.1f/%5.1f/%6.1f | %6d | %6d | %4d/%4d/%4d/%3d | %5d/%5d/%5d | %2d/%2d/%2d | %6d' % (
        r['m'], r.get('wall', 0), a[0], a[2], a[4], a[6], a[7], t[0], t[2], t[3], t[4], r.get('orders', 0), r.get('scans', 0), g[0], g[1], g[2], g[3], f[0], f[1], f[2], f[3], f[4], f[5], gc[3]))
def top(title, c, n=18):
    P('\n' + title)
    for k, v in c.most_common(n): P('  %8d  %s' % (v, k))
top('ПРИКАЗЫ по «источник|род» (сумма верхних строк минут)', orders, 25)
top('ОТРЯДЫ, которых дёргают ≥ 1/с (отрядо-минут) по «источник|род/сторона»', jerk, 15)
top('ПЕРЕНОСЫ ТОЧКИ > 3 м по источникам', moves, 15)
top('ВОЗВРАТЫ A→B→A по источникам', aba, 10)
top('ЦЕПОЧКИ безымянных приказов и сбросов (сумма верхних строк минут, ×7)', chains, 22)
top('СКАНЫ СЕТКИ по местам', scans, 16)
top('ЦЕЛИ по родам', tgt, 30)
top('ЗОНДЫ (число сводок)', probes, 25)
top('БЕГ НА МЕСТЕ: сводок по «род/сторона»', stuck_k, 12)
top('РАЗРЫВ ОТРЯДА: сводок по «род/сторона»', split_k, 12)
top('СОБЫТИЯ', events, 30)
top('ПОДСИСТЕМЫ «чаще раза в кадр» (минут)', over, 12)
P('\nХУДШИЙ вызов подсистемы за партию (мс, минута)')
for k, v in sorted(subs_worst.items(), key=lambda x: -x[1][0])[:16]: P('  %8.1f мс  мин %2d  %s' % (v[0], v[1], k))
sys.stdout.buffer.write(('\n'.join(out) + '\n').encode('utf-8'))
