// ═══════════════════════════════════════════════════════════════════════════
// ВОДА СВОЕЙ КАРТЫ (редактор карт, ТЗ 08.12.2026): водоём любой формы
// ═══════════════════════════════════════════════════════════════════════════
// Меш — клетки карты под зеркалом (scripts/map/CustomWorld). Рисунок — по
// мировой точке: тайл Water.png, мягкая зыбь и тонкие блики-чёрточки, которые
// плывут вместе с водой (shaders/water_ripple.gdshaderinc, ТЗ 09.12.2026 —
// вместо квадратных искр, прыгавших раз в 0.67 с, и крупных пятен шума).
// Урез — по буферу глубины (зеркало ровное, берег наклонный); глубина воды в
// вершине лежит в COLOR.r (0 — урез, 1 — метр и глубже): светлая мель и пенная
// кайма у берега. Мель брода —
// cmap_shallow.gdshader (полупрозрачная). Игровая вода (ArmyCore.CmWet) этим не задета.
shader_type spatial;
render_mode unshaded, cull_disabled;

#include "res://shaders/water_ripple.gdshaderinc"

uniform sampler2D water_tex : source_color, filter_nearest, repeat_enable;
uniform float has_tex = 1.0;
uniform vec3 tint : source_color = vec3(0.78, 0.90, 1.0);
uniform vec3 glint : source_color = vec3(0.90, 0.98, 0.99);
uniform vec3 shoal : source_color = vec3(0.55, 0.84, 0.86);
uniform float tile_m = 2.0;
// Течение: направление (нормируется) и скорость, м/с
uniform vec2 flow_dir = vec2(0.93, 0.37);
uniform float flow_speed = 0.32;
// perf_config.water_ripple: 0 — гладь, 1 — один слой бликов, 2 — два слоя и зыбь
uniform float ripple = 2.0;
// 1 — зеркало поймы: уступает руслу по COLOR.b (ТЗ 16.12.2026, п. 6)
uniform float yield_b = 0.0;
// Цвет воды у кромки маски (мель над песком): глубокая вода не обрывается у
// брода ножом, а светлеет к нему (ТЗ 16.12.2026, п. 5)
uniform vec3 edge_col : source_color = vec3(0.60, 0.74, 0.62);

varying vec3 wp;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	// Мягкий край зеркала (ТЗ 15.12.2026, п. 3): COLOR.g — маска клеток воды с
	// размытием (CustomWorld._mirror_mesh, soft_edge); ниже 0.48 — нет воды
	// (запас 0.02 — перекрытие со смежным зеркалом, а не щель)
	// Пойма (yield_b = 1): маска — пойма ∪ русло, а там, где рисует само русло
	// (его маска в COLOR.b), пойма уступает — стык без клина и без двойного слоя
	if (COLOR.g < 0.48 || (yield_b > 0.5 && COLOR.b >= 0.48)) {
		discard;
	}
	vec3 base = has_tex > 0.5 ? texture(water_tex, wp.xz / tile_m).rgb : vec3(0.30, 0.62, 0.86);
	base *= tint;
	// Координаты течения: x — вдоль, y — поперёк; вода едет непрерывно (TIME)
	vec2 dir = normalize(flow_dir);
	vec2 q = vec2(dot(wp.xz, dir) - flow_speed * TIME, dot(wp.xz, vec2(-dir.y, dir.x)));
	if (ripple > 1.5) {
		base *= 1.0 + 0.04 * wr_swell(q, TIME);
	}
	base = mix(base, glint, wr_glints(q, TIME, ripple) * 0.85);
	// Берег: светлая мель до метра глубины и пенная кайма у самого уреза —
	// кайма «дышит» и рвётся по синусам, клеток сетки не повторяет
	float dep = COLOR.r;
	base = mix(base, shoal, (1.0 - smoothstep(0.0, 1.0, dep)) * 0.30);
	float wob = 0.10 * sin(wp.x * 1.9 + TIME * 0.7) * sin(wp.z * 2.3 - TIME * 0.55) + 0.05 * sin((wp.x + wp.z) * 0.8 + TIME * 0.4);
	float rim = (1.0 - smoothstep(0.10, 0.34, dep + wob));
	float gap = 0.55 + 0.45 * sin(wp.x * 0.9 - TIME * 0.3) * sin(wp.z * 1.1 + TIME * 0.25);
	base = mix(base, vec3(0.96, 0.99, 1.0), rim * clamp(gap, 0.0, 1.0) * 0.62);
	float em = yield_b > 0.5 ? COLOR.g : max(COLOR.g, COLOR.b);
	float edge = 1.0 - smoothstep(0.48, 0.86, em);
	base = mix(base, edge_col, edge * 0.35);
	ALBEDO = base;
}
