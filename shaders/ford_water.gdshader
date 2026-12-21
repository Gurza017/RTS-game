// ═══════════════════════════════════════════════════════════════════════════
// МЕЛКОВОДЬЕ БРОДА (ТЗ 24.09 п. 10, 29.09 блок 8, 13.11.2026 — вода)
// ═══════════════════════════════════════════════════════════════════════════
// Брод — светлая мель, и с 13.11 она ПОЛУПРОЗРАЧНА: сквозь воду виден песок
// дна (под бродом земля рисуется всегда — is_water считает брод сушей).
// Кромка воды у берега считается по мировой точке (расстояние от оси русла с
// мягкой волной), а не по клеткам меша — ступенек нет. К концам брода вода
// гуще и темнее: переход к глубокой реке без шва. Течение — те же разводы и
// блики, что у глубокой воды (river_water.gdshader), чуть быстрее на мели.
// render_priority −1 (ставит Main): брод рисуется раньше прочих прозрачных
// (тени, пыль), и они не тонут под ним. За концы брода меш заходит на
// FORD_BLEND_M над глубокой водой и тает волнистой линией (второй заход).
shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;

uniform sampler2D water_tex : source_color, filter_nearest, repeat_enable;
uniform float has_tex = 1.0;
uniform vec4 shallow : source_color;
uniform vec4 sand : source_color;
uniform float mix_k = 0.55;
uniform float meander = 10.0;
uniform float meander_k = 0.025;
uniform float meander2 = 0.0;      // излучина (Main.RIVER_MEANDER2)
uniform float meander2_k = 0.045;
uniform float edge = 10.9;          // |x − ось| кромки мели, м
uniform float ford_z = 0.0;
uniform float ford_half = 18.0;
uniform float alpha_mid = 0.58;     // прозрачность посреди брода
uniform float alpha_end = 1.0;      // у концов брода: непрозрачна — шов «песок/глубина» под ней не виден
uniform vec3 deep : source_color = vec3(0.30, 0.62, 0.66);
uniform float flow_on = 1.0;        // perf_config.river_flow_fx
uniform float flow_speed = 0.45;    // м/с вдоль русла
uniform vec3 glint : source_color = vec3(0.92, 0.99, 0.98);
uniform float blend_out = 3.0;     // затухание мели за концом брода, м (центр)
uniform float blend_w = 2.0;       // полуширина затухания, м
uniform float deep_edge = 12.2;    // кромка мели у конца брода — за урезом глубокой воды, м
uniform float ripple = 2.0;        // perf_config.water_ripple

#include "res://shaders/water_ripple.gdshaderinc"

varying vec3 wp;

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
	vec3 w = has_tex > 0.5 ? texture(water_tex, UV).rgb : vec3(0.30, 0.62, 0.86);
	float lum = dot(w, vec3(0.299, 0.587, 0.114));
	vec3 shallow_col = mix(sand.rgb, shallow.rgb, 0.72) * (0.84 + 0.36 * lum);
	vec3 col = mix(w, shallow_col, mix_k);
	float n = wp.x - (meander * sin(wp.z * meander_k) + meander2 * sin(wp.z * meander2_k));
	float s = wp.z;
	float t = TIME * flow_speed * flow_on;
	// Разводы течения
	float r1 = vnoise(vec2(n * 0.6, (s - t) * 0.18));
	float r2 = vnoise(vec2(n * 1.0 + 5.1, (s - t * 1.3) * 0.3));
	float rip = smoothstep(0.64, 0.82, r1 * 0.6 + r2 * 0.4) * flow_on;
	col = mix(col, col * 1.08 + vec3(0.05), rip * 0.6);
	// К концам брода — глубже: темнее и гуще
	float zf = smoothstep(ford_half - 7.0, ford_half, abs(wp.z - ford_z));
	col = mix(col, deep, zf * 0.8);
	// Кромка у берега: волна вдоль русла, плавное растворение
	float wob = 0.55 * sin(s * 0.37) + 0.35 * sin(s * 0.91 + 1.3);
	// К концу брода кромка мели плавно отходит к урезу глубокой воды и
	// накрывает ступеньку дна «песок/глубина» на границе брода (прямую по z)
	float ez = smoothstep(ford_half - 6.0, ford_half + 0.5, abs(wp.z - ford_z));
	float to_edge = mix(edge, deep_edge, ez) - abs(n) + wob * (1.0 - ez * 0.6);
	// У конца брода кромка резче: плотная мель до самого уреза, без просвета
	float a_edge = smoothstep(0.0, 1.8 * (1.0 - ez * 0.8), to_edge);
	// Пенная кайма по самой кромке — тонкая и светлая
	float rim = (1.0 - smoothstep(0.0, 0.9, abs(to_edge - 0.45))) * a_edge;
	// Блики
	float speck = wr_glints(vec2(s - t * 1.8, n), TIME, ripple) * flow_on;
	col = mix(col, glint, max(speck * 0.75, rim * 0.35));
	float a = mix(alpha_mid, alpha_end, zf);
	// Конец брода: мель продлена над глубокой водой (Main._spawn_river) и
	// тает по волнистой линии — без прямого шва по клеткам (второй заход 13.11)
	float zb = ford_half + blend_out + 1.5 * sin(n * 0.45 + 0.7) + 1.2 * (vnoise(vec2(n * 0.3, 2.3)) - 0.5);
	a *= 1.0 - smoothstep(zb - blend_w, zb + blend_w, abs(wp.z - ford_z));
	ALBEDO = col;
	ALPHA = clamp((a + speck * 0.2) * a_edge, 0.0, 1.0);
}
