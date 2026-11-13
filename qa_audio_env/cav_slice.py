# Нарезка галопа и клича (ТЗ 13.11.2026, кавалерия) из PCM, снятого qa_audio_env/Decode.gd.
# 1) godot --headless --path . -s res://qa_audio_env/Decode.gd -- src=res://assets/factions/humans/units/new units/Horseman/<файл>.mp3 out=<папка>/{dragon,pwlpl,charge}.wav
# 2) из <папки>: python -I <путь>/cav_slice.py "<проект>/assets/factions/humans/Sounds Human"
# Табун — петля pwlpl 0.10-8.00 с с кроссфейдом 0.25 с; одиночка — dragon 0.01-7.66 с (15 скачков по 0.51 с, разрез в паузе);
# удар копыт — pwlpl 1.00/3.55/5.45 с по 1.45 с; клич — 0.04-0.80 с, пересэмпл ×1.00/×0.91/×1.08; пик −3 дБ (одиночка −4)
import wave, array, math, sys, os
SR=44100
OUT=sys.argv[1]
def load(p):
    w=wave.open(p); a=array.array('h', w.readframes(w.getnframes())); return [x/32768 for x in a]
def save(name,x,peak_db=-3.0):
    pk=max(abs(v) for v in x); g=10**(peak_db/20)/pk
    a=array.array('h',[int(max(-1,min(1,v*g))*32767) for v in x])
    w=wave.open(os.path.join(OUT,name),'wb'); w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR); w.writeframes(a.tobytes()); w.close()
    print('%-26s %.3f s  gain %+.1f dB'%(name,len(x)/SR,20*math.log10(g)))
    return [v*g for v in x]
def seg(x,a,b): return x[int(a*SR):int(b*SR)]
def loop_xf(x,a,b,xf):
    # петля [a,b): хвост [b,b+xf) вплавлен в голову — стык без щелчка
    L=int((b-a)*SR); s=x[int(a*SR):int(a*SR)+L+int(xf*SR)]; n=int(xf*SR)
    out=s[:L]
    for i in range(n):
        t=i/n; out[i]=s[i]*math.sin(t*math.pi/2)+s[L+i]*math.cos(t*math.pi/2)
    return out
def fade(x,fi,fo):
    n1=int(fi*SR); n2=int(fo*SR); y=list(x)
    for i in range(n1): y[i]*=i/n1
    for i in range(n2): y[-1-i]*=i/n2
    return y
def resample(x,r):
    n=int(len(x)/r); y=[0.0]*n
    for i in range(n):
        p=i*r; k=int(p); f=p-k
        y[i]=x[k]*(1-f)+(x[k+1] if k+1<len(x) else 0)*f
    return y
d=load('dragon.wav'); p=load('pwlpl.wav'); c=load('charge.wav')
herd=save('cav_gallop_herd.wav', loop_xf(p,0.10,8.00,0.25))
lone=save('cav_gallop_lone.wav', loop_xf(d,0.01,7.66,0.03), -4.0)
for i,(a,b) in enumerate([(1.00,2.45),(3.55,5.00),(5.45,6.90)]):
    save('cav_gallop_burst_%d.wav'%(i+1), fade(seg(p,a,b),0.03,0.6))
cry=fade(seg(c,0.04,0.80),0.01,0.12)
for i,r in enumerate([1.0,0.91,1.08]):
    save('cav_charge_cry_%d.wav'%(i+1), resample(cry,r), -3.0)
