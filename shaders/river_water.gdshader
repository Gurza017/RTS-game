// ═══════════════════════════════════════════════════════════════════════════
// ГЛУБОКАЯ ВОДА РЕКИ (ТЗ 13.11.2026, вода): ТЕЧЕНИЕ, УРЕЗ, ПЕРЕХОД К БРОДУ
// ═══════════════════════════════════════════════════════════════════════════
// Меш строит Main._spawn_river (клетки рельефа 2.5 м), оттенок глубины — в
// вершинном цвете, как раньше. Всё остальное считается здесь по МИРОВОЙ точке,
// а не по клетке, — поэтому ни урез, ни рисунок не повторяют сетку:
//   * течение: светлые вытянутые разводы плывут вдоль оси русла
//     (x − meander·sin(z·k), z) — рисунок изгибается вместе с меандром;
//   * редкие блики-искры, плывущие быстрее разводов;
//   * светлая полоса у уреза (мель у берега) — по расстоянию от оси, плавно;
//   * у брода глубокая вода светлеет к его кромке — без шва по z.
// Сама линия «земля/вода» — пересечение зеркала с откосом по буферу глубины:
// земля под водой у берега рисуется (Main._ground_drowned), клеточного выреза нет.
// Игровая вода (is_water, wet_depth, ArmyCore.RiverWater) этим не задета.
shader_type spatial;
render_mode unshaded, cull_disabled;

uniform sampler2D water_tex : source_color, filter_nearest, repeat_enable;
uniform float has_tex = 1.0;
uniform float meander = 10.0;
uniform float meander_k = 0.025;
uniform float meander2 = 0.0;      // излучина (Main.RIVER_MEANDER2)
uniform float meander2_k = 0.045;
uniform float waterline = 11.8;     // |x − ось| уреза глубокой воды, м
uniform float ford_z = 0.0;
uniform float ford_half = 18.0;
uniform float flow_on = 1.0;        // perf_config.river_flow_fx
uniform float flow_speed = 0.35;    // м/с вдоль русла
uniform vec3 shallow : source_color = vec3(0.62, 0.90, 0.82);
uniform vec3 glint : source_color = vec3(0.86, 0.97, 0.98);
uniform float ripple = 2.0;         // perf_config.water_ripple

varying vec3 wp;

#include "res://shaders/water_ripple.gdshaderinc"

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash12(i);
	float b = hash12(i + vec2(1.0, 0.0));
	float c = hash12(i + vec2(0.0, 1.0));
	float d = hash12(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 base = has_tex > 0.5 ? texture(water_tex, UV).rgb : vec3(0.30, 0.62, 0.86);
	base *= COLOR.rgb;
	// Координаты русла: n — поперёк от оси, s — вдоль
	float n = wp.x - (meander * sin(wp.z * meander_k) + meander2 * sin(wp.z * meander2_k));
	float s = wp.z;
	float t = TIME * flow_speed * flow_on;
	// Разводы течения: шум, растянутый вдоль русла, два слоя с разной скоростью
	float r1 = vnoise(vec2(n * 0.55, (s - t) * 0.16));
	float r2 = vnoise(vec2(n * 0.9 + 17.3, (s - t * 1.4) * 0.28));
	float rip = smoothstep(0.66, 0.84, r1 * 0.6 + r2 * 0.4) * flow_on;
	vec3 col = mix(base, base * 1.12 + vec3(0.035), rip * 0.6);
	// Блики: тонкие чёрточки вдоль русла, плывут быстрее разводов (ТЗ 09.12.2026:
	// прежние кружки по клеткам 0.5 м — общий модуль water_ripple)
	float speck = wr_glints(vec2(s - t * 1.8, n), TIME, ripple) * flow_on;
	col = mix(col, glint, speck * 0.8);
	// Урез: у каменной стены (Main._spawn_bank_walls) — тень от неё на воде;
	// у брода стены нет, там прежняя светлая мель (второй заход 13.11.2026)
	float wob = 0.35 * sin(s * 0.41) + 0.25 * sin(s * 1.07 + 1.3);
	float to_shore = waterline - abs(n) + wob;
	float fd = abs(wp.z - ford_z) - ford_half;
	float wall = smoothstep(1.0, 6.0, fd);
	float shore = 1.0 - smoothstep(0.0, 2.2, to_shore);
	col = mix(col, shallow * 0.92, shore * 0.45 * (1.0 - wall));
	float shade = 1.0 - smoothstep(0.4, 2.0, waterline - abs(n));
	col *= 1.0 - 0.22 * shade * wall;
	// Подход к броду: глубокая вода светлеет к его кромке
	float near_ford = 1.0 - smoothstep(0.0, 7.0, fd);
	col = mix(col, shallow * 0.9, near_ford * 0.35);
	ALBEDO = col;
}
