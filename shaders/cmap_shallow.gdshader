// ═══════════════════════════════════════════════════════════════════════════
// МЕЛЬ СВОЕЙ КАРТЫ (редактор карт, ТЗ 08.12.2026): брод и подъём воды поймы
// ═══════════════════════════════════════════════════════════════════════════
// Меш — клетки карты под зеркалом (scripts/map/CustomWorld). Рисунок — по
// мировой точке: тайл Water.png, мягкая зыбь и тонкие блики-чёрточки, которые
// плывут вместе с водой (shaders/water_ripple.gdshaderinc, ТЗ 09.12.2026 —
// вместо квадратных искр, прыгавших раз в 0.67 с, и крупных пятен шума).
// Урез — по буферу глубины (зеркало ровное, берег наклонный); глубина воды в
// вершине лежит в COLOR.r (0 — урез, 1 — метр и глубже): светлая мель и пенная
// кайма у берега. alpha < 1 — мель брода
// (дно сквозь воду). Игровая вода (ArmyCore.CmWet) этим не задета.
shader_type spatial;
render_mode unshaded, cull_disabled;

#include "res://shaders/water_ripple.gdshaderinc"

uniform sampler2D water_tex : source_color, filter_nearest, repeat_enable;
uniform float has_tex = 1.0;
uniform vec3 tint : source_color = vec3(0.78, 0.90, 1.0);
uniform vec3 glint : source_color = vec3(0.90, 0.98, 0.99);
uniform vec3 shoal : source_color = vec3(0.55, 0.84, 0.86);
uniform float alpha = 0.5;
uniform float tile_m = 2.0;
// Течение: направление (нормируется) и скорость, м/с
uniform vec2 flow_dir = vec2(0.93, 0.37);
uniform float flow_speed = 0.32;
// perf_config.water_ripple: 0 — гладь, 1 — один слой бликов, 2 — два слоя и зыбь
uniform float ripple = 2.0;

varying vec3 wp;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 base = has_tex > 0.5 ? texture(water_tex, wp.xz / tile_m).rgb : vec3(0.30, 0.62, 0.86);
	base *= tint;
	// Координаты течения: x — вдоль, y — поперёк; вода едет непрерывно (TIME)
	vec2 dir = normalize(flow_dir);
	vec2 q = vec2(dot(wp.xz, dir) - flow_speed * TIME, dot(wp.xz, vec2(-dir.y, dir.x)));
	if (ripple > 1.5) {
		base *= 1.0 + 0.04 * wr_swell(q, TIME);
	}
	base = mix(base, glint, wr_glints(q, TIME, ripple) * 0.85);
	ALBEDO = base;
	// Мягкий край мели (ТЗ 16.12.2026, п. 5): COLOR.g — маска «брод ∪ русло»;
	// к песку берега мель тает, без маски (g = 1) — как прежде
	// К глубокой воде (её маска — в COLOR.b) мель густеет до непрозрачной и
	// ложится поверх кромки русла: песок уходит под воду плавно, без ножа
	float to_deep = smoothstep(0.12, 0.55, COLOR.b);
	// …а в глубине русла сходит на нет: край меша мели не виден лесенкой
	float fade_deep = 1.0 - smoothstep(0.45, 0.80, COLOR.b);
	ALPHA = mix(alpha, 0.80, to_deep) * smoothstep(0.30, 0.62, COLOR.g) * fade_deep;
}
