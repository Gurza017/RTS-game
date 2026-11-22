// ═══════════════════════════════════════════════════════════════════════════
// ПЕНА У УРЕЗА — СЛИТНОЙ ПОЛОСОЙ (ТЗ 13.11.2026, второй заход по реке)
// ═══════════════════════════════════════════════════════════════════════════
// Прежде пена была лоскутами первого кадра Water Foam плашмя через 6 м — а
// середина того кадра сплошной светлый квадрат (кадр 192 px — кольцо пены
// вокруг тайла 64 px), отсюда «туман квадратиками». Теперь — лента вдоль
// уреза (Main._spawn_river_foam), рисунок по МИРОВОЙ точке:
//   * прижатая к урезу полоса «дышит» (ширина гуляет по времени и вдоль русла);
//   * за ней — тонкие кольца, отходящие от берега и тающие (как кадры Water Foam);
//   * на сушу (на подножие стены) полоса заходит на ~0.2 м и растворяется.
// Анимация — участками, без тайлов и квадратов. При river_flow_fx = false
// пена неподвижна. Пиксели привязаны к сетке 1/16 м — в стиле пиксель-арта.
shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;

uniform float waterline = 11.8;     // |x − ось| уреза, м
uniform float meander = 10.0;
uniform float meander_k = 0.025;
uniform float meander2 = 0.0;      // излучина (Main.RIVER_MEANDER2)
uniform float meander2_k = 0.045;
uniform float ford_z = 0.0;
uniform float ford_half = 18.0;
uniform float flow_on = 1.0;
uniform float band_k = 0.45;       // непрозрачность прижатой полосы (была 0.82)
uniform vec3 foam : source_color = vec3(0.78, 0.94, 0.88);
uniform vec3 foam_hi : source_color = vec3(0.92, 1.0, 0.97);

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
	vec2 p = floor(wp.xz * 16.0) / 16.0;
	float n = p.x - (meander * sin(p.y * meander_k) + meander2 * sin(p.y * meander2_k));
	float s = p.y;
	float q = abs(n) - waterline;          // < 0 — вода, > 0 — суша
	float d = -q;
	float t = TIME * flow_on;
	// Прижатая полоса: ширина дышит волной вдоль русла
	float br = 0.5 + 0.5 * sin(t * 1.3 + s * 0.45 + 4.0 * vnoise(vec2(s * 0.25, t * 0.15)));
	float w = 0.28 + 0.32 * br + 0.22 * vnoise(vec2(s * 0.9, t * 0.3));
	float band = 1.0 - smoothstep(w * 0.55, w, d);
	// Заход на сушу — мягко
	band *= 1.0 - smoothstep(0.04, 0.2, q);
	// Кольца: отходят от берега и тают, у каждого участка своя фаза
	float ph = fract(t * 0.22 + vnoise(vec2(s * 0.18, 1.7)));
	float rd = w + 0.12 + 0.75 * ph;
	float ring = (1.0 - smoothstep(0.0, 0.09, abs(d - rd))) * (1.0 - ph)
		* smoothstep(0.35, 0.6, vnoise(vec2(s * 0.55, 9.1)));
	ring *= step(0.0, d) * flow_on;
	// К броду пена сходит на нет (там своя кайма у мели)
	float taper = smoothstep(ford_half, ford_half + 4.0, abs(wp.z - ford_z));
	// ТЗ 13.11.2026 (второе письмо, п. 5): сплошная светлая полоса читалась
	// «лентой» вдоль всего уреза — теперь она рвётся пятнами и вдвое прозрачнее
	float brk = mix(0.25, 1.0, smoothstep(0.35, 0.7, vnoise(vec2(s * 0.3, t * 0.08 + 3.3))));
	float a = max(band * band_k * brk, ring * 0.45) * taper;
	if (a < 0.02) {
		discard;
	}
	ALBEDO = mix(foam, foam_hi, band * (1.0 - smoothstep(0.0, w, d)));
	ALPHA = a;
}
