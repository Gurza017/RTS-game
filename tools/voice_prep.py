# -*- coding: utf-8 -*-
"""Подготовка голосовых сэмплов под банк игры (ТЗ 07.12.2026).

Без ffmpeg/numpy: читает WAV (PCM 16/24 бит и float32, любое число каналов),
сводит в моно, срезает тишину по краям, ставит пик на заданный уровень,
даёт короткие фейды и пишет PCM16. MP3/OGG сначала перевести в WAV
(qa_audio_env/Decode.gd или Audacity: Файл → Экспорт → WAV).

    python -I tools/voice_prep.py <вход.wav> <выход.wav> [peak_db=-3] [gate_db=-45] [fade_ms=8]

Пакетно (папка → папка, имена сохраняются):
    python -I tools/voice_prep.py --dir <папка_вход> <папка_выход> [те же ключи]

Имена для оповещений об улучшениях (AudioManager.UPG_VOICE_DIR):
    complete.wav — общая фраза «Upgrade complete»;
    smithy.wav, castle.wav, tower.wav, ballista.wav, storehouse.wav,
    sheep_pen.wav, barracks.wav, archery.wav, stable.wav, siege_workshop.wav —
    фраза по роду постройки (есть файл — звучит вместо общего возгласа).
"""
import array
import os
import struct
import sys
import wave


def read_wav(path):
    with open(path, "rb") as f:
        d = f.read()
    if d[:4] != b"RIFF" or d[8:12] != b"WAVE":
        raise ValueError("не WAV: " + path)
    pos, fmt, data = 12, None, None
    while pos + 8 <= len(d):
        cid = d[pos:pos + 4]
        sz = struct.unpack("<I", d[pos + 4:pos + 8])[0]
        if cid == b"fmt ":
            fmt = struct.unpack("<HHIIHH", d[pos + 8:pos + 24])
        elif cid == b"data":
            data = d[pos + 8:pos + 8 + sz]
        pos += 8 + sz + (sz & 1)
    if fmt is None or data is None:
        raise ValueError("нет чанков fmt/data: " + path)
    tag, ch, hz, _, _, bits = fmt
    if tag == 3 and bits == 32:
        a = array.array("f")
        a.frombytes(data[:len(data) // 4 * 4])
        smp = list(a)
    elif tag in (1, 0xFFFE) and bits == 16:
        a = array.array("h")
        a.frombytes(data[:len(data) // 2 * 2])
        smp = [x / 32768.0 for x in a]
    elif tag in (1, 0xFFFE) and bits == 24:
        smp = []
        for i in range(0, len(data) // 3 * 3, 3):
            v = data[i] | (data[i + 1] << 8) | (data[i + 2] << 16)
            if v & 0x800000:
                v -= 0x1000000
            smp.append(v / 8388608.0)
    else:
        raise ValueError("формат %d/%d бит не поддержан: %s" % (tag, bits, path))
    mono = [sum(smp[i:i + ch]) / ch for i in range(0, len(smp) - ch + 1, ch)]
    return mono, hz


def prep(src, dst, peak_db=-3.0, gate_db=-45.0, fade_ms=8.0):
    mono, hz = read_wav(src)
    if not mono:
        raise ValueError("пустой файл: " + src)
    pk = max(abs(x) for x in mono) or 1e-9
    gate = pk * (10.0 ** (gate_db / 20.0))
    a = 0
    while a < len(mono) and abs(mono[a]) < gate:
        a += 1
    b = len(mono)
    while b > a and abs(mono[b - 1]) < gate:
        b -= 1
    pad = int(hz * 0.01)
    a = max(a - pad, 0)
    b = min(b + pad * 4, len(mono))
    cut = mono[a:b]
    k = (10.0 ** (peak_db / 20.0)) / pk
    n = max(int(hz * fade_ms / 1000.0), 1)
    out = array.array("h")
    for i, x in enumerate(cut):
        g = k
        if i < n:
            g *= i / n
        if len(cut) - i <= n:
            g *= (len(cut) - i) / n
        out.append(int(max(-1.0, min(1.0, x * g)) * 32767))
    w = wave.open(dst, "wb")
    w.setnchannels(1)
    w.setsampwidth(2)
    w.setframerate(hz)
    w.writeframes(out.tobytes())
    w.close()
    rms = (sum(v * v for v in out) / max(len(out), 1)) ** 0.5 / 32768.0
    print("%s -> %s: %.2f с, пик %.1f дБ, RMS %.1f дБ" % (
        os.path.basename(src), os.path.basename(dst), len(cut) / hz, peak_db,
        20.0 * __import__("math").log10(max(rms, 1e-9))))


def main(argv):
    # python -I не читает PYTHONIOENCODING: русский вывод — явно в UTF-8
    try:
        sys.stdout.reconfigure(encoding="utf-8")
    except Exception:
        pass
    opts = {"peak_db": -3.0, "gate_db": -45.0, "fade_ms": 8.0}
    pos = []
    for a in argv:
        if "=" in a and a.split("=", 1)[0] in opts:
            opts[a.split("=", 1)[0]] = float(a.split("=", 1)[1])
        else:
            pos.append(a)
    if len(pos) == 3 and pos[0] == "--dir":
        os.makedirs(pos[2], exist_ok=True)
        for nm in sorted(os.listdir(pos[1])):
            if nm.lower().endswith(".wav"):
                prep(os.path.join(pos[1], nm), os.path.join(pos[2], nm), **opts)
        return 0
    if len(pos) != 2:
        print(__doc__)
        return 2
    prep(pos[0], pos[1], **opts)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
