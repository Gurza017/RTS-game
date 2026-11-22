using Godot;
using System;

// ── РАСЧЁТЫ ПРИКАЗА ИГРОКА (ТЗ 14.11.2026, ручка perf_config.order_batch) ──────
// Отдельный файл того же partial-класса ArmyCore: чистая математика без колонок
// армии, зовётся раз на клик. Разбор — SelectionManager (очередь раздачи).
public partial class ArmyCore
{
    /// Раздвижка коробок отрядов группы — ТОТ ЖЕ алгоритм, что
    /// SelectionManager._separate_boxes, бит в бит: a/c — смещения коробок
    /// поперёк/вдоль курса (float32, как PackedFloat32Array), hx/hy —
    /// полуразмеры; арифметика в double с записью в float32 — как у GDScript
    /// (локальные float там double, элементы массива — float32). Внутренний
    /// цикл пар (до 48 проходов × n²/2) на 43 отрядах стоил 10 мс кадра клика.
    /// Ответ — 2n чисел: сначала a, затем c
    public float[] SeparateBoxes(float[] a, float[] c, float[] hx, float[] hy,
        int passes, double gap, bool preferAcross)
    {
        int n = a.Length;
        double k = preferAcross ? 1.6 : 1.0;
        for (int p = 0; p < passes; p++)
        {
            bool moved = false;
            for (int i = 0; i < n; i++)
            {
                double hix = hx[i];
                double hiy = hy[i];
                for (int j = i + 1; j < n; j++)
                {
                    double dx = (double)a[j] - (double)a[i];
                    double dy = (double)c[j] - (double)c[i];
                    double nx = hix + (double)hx[j] + gap;
                    double ny = hiy + (double)hy[j] + gap;
                    double adx = Math.Abs(dx);
                    double ady = Math.Abs(dy);
                    if (adx >= nx || ady >= ny) continue;
                    double px = nx - adx;
                    double py = ny - ady;
                    if (px <= py * k)
                    {
                        double sx = adx > 0.01 ? Math.Sign(dx) : (j > i ? 1.0 : -1.0);
                        a[i] = (float)((double)a[i] - sx * px * 0.5);
                        a[j] = (float)((double)a[j] + sx * px * 0.5);
                    }
                    else
                    {
                        double sy = ady > 0.01 ? Math.Sign(dy) : -1.0;
                        c[i] = (float)((double)c[i] - sy * py * 0.5);
                        c[j] = (float)((double)c[j] + sy * py * 0.5);
                    }
                    moved = true;
                }
            }
            if (!moved) break;
        }
        var outv = new float[2 * n];
        Array.Copy(a, 0, outv, 0, n);
        Array.Copy(c, 0, outv, n, n);
        return outv;
    }
}
