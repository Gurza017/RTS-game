// ═══════════════════════════════════════════════════════════════════════════
// ПЕСЧАНАЯ КОСА БРОДА — НАКЛАДКОЙ ПОВЕРХ ТРАВЫ (ТЗ 13.11.2026, вода)
// ═══════════════════════════════════════════════════════════════════════════
// Раньше песок был тайлом КЛЕТКИ рельефа (2.5 м) вместо травы, и кромка косы
// шла лесенкой. Теперь трава лежит везде, а песок — отдельным мешем чуть выше
// с запасом в клетку, и кромку режет этот шейдер ПО ТОЙ ЖЕ ФОРМУЛЕ, что
// Main.ford_sand() (волна по z, затухание к концам брода), плюс мелкий шум —
// берег неровный, но без ступеней. Освещение — как у прежнего
// StandardMaterial3D (lit, roughness 0.95, оттенок SAND_TINT × вершинный цвет).
shader_type spatial;
render_mode cull_disabled;

uniform sampler2D sand_tex : source_color, filter_nearest, repeat_enable;
uniform vec4 tint : source_color = vec4(1.0, 0.93, 0.78, 1.0);
uniform float meander = 10.0;
uniform float meander_k = 0.025;
uniform float meander2 = 0.0;      // излучина (Main.RIVER_MEANDER2)
uniform float meander2_k = 0.045;
uniform float ford_z = 0.0;
uniform float ford_half = 18.0;
uniform float base_w = 12.5;        // RIVER_HALF_W + RIVER_BANK
uniform float spread = 5.52;        // 3 + FORD_BANK_CLEAR·0.6
uniform vec3 outline : source_color = vec3(0.09, 0.13, 0.12);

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
	float dz = abs(wp.z - ford_z);
	float wob = 1.6 * sin(wp.z * 0.37) + 1.1 * sin(wp.z * 0.91 + 1.3);
	float fade = clamp((ford_half + 3.0 - dz) / 5.0, 0.0, 1.0);
	float margin = base_w + (spread + wob) * fade;
	// Пиксельная сетка тайла (64 px на 1.25 м) — контур кромки ровно в пиксель
	float px = 1.25 / 64.0;
	vec2 pq = (floor(wp.xz / px) + 0.5) * px;
	float d = abs(pq.x - (meander * sin(pq.y * meander_k) + meander2 * sin(pq.y * meander2_k)));
	float jag = 0.45 * (vnoise(pq * 0.9) - 0.5) + 0.2 * (vnoise(pq * 3.1 + 11.0) - 0.5);
	// «Кучерявый» кант травы (второй заход 13.11.2026): трава рельефа
	// наползает на песок округлыми выступами, по кромке — тёмный контур и
	// тень на песке, как у травы над водой/камнем на референсе
	float curl = 0.16 * smoothstep(0.35, 0.8, vnoise(pq * 3.2 + 5.0));
	float lim = margin + jag - curl;
	if (dz > ford_half + 3.0 || d > lim) {
		discard;
	}
	vec3 col = texture(sand_tex, UV).rgb * tint.rgb * COLOR.rgb;
	float in_e = lim - d;
	if (in_e < 2.0 * px) {
		col = outline;
	} else {
		col *= mix(0.78, 1.0, smoothstep(2.0 * px, 8.0 * px, in_e));
	}
	ALBEDO = col;
	ROUGHNESS = 0.95;
}
