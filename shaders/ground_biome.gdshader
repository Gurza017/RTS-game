// ═══════════════════════════════════════════════════════════════════════════
// ЗЕМЛЯ С БИОМОМ ПО БЕРЕГУ (ТЗ 13.11.2026, вечер)
// ═══════════════════════════════════════════════════════════════════════════
// Тот же тайл травы и та же пятнистость вершин, что у прежнего
// StandardMaterial рельефа (Main._build_flat_terrain): ALBEDO = текстура ×
// tint × COLOR. На правом берегу (зона орды, x правее оси русла) рисунок
// травы ПЕРЕКРАШИВАЕТСЯ по яркости в палитру выжженной земли: тёмное — в
// orc_dark, середина — в orc_mid, светлое — в orc_light. Узор «кучеряшек»
// тайла сохраняется, меняется только палитра. Шов лежит под руслом (ширина
// воды ~24 м, шов ±seam_w от оси) — на суше его не видно.
// Ось русла — та же формула, что Main.river_x (две гармоники).
shader_type spatial;

uniform sampler2D tex : source_color, filter_nearest;
uniform vec4 tint : source_color = vec4(0.62, 1.0, 0.52, 1.0);
uniform float biome_on = 1.0;
uniform float meander = -28.0;
uniform float meander_k = 0.0175;
uniform float meander2 = 5.0;
uniform float meander2_k = 0.045;
uniform float seam_w = 4.0;
uniform vec3 orc_dark : source_color = vec3(0.33, 0.17, 0.10);
uniform vec3 orc_mid : source_color = vec3(0.62, 0.36, 0.20);
uniform vec3 orc_light : source_color = vec3(0.84, 0.58, 0.33);
// ТЗ 14.11.2026, п. 1: 1 — правый берег тёмной травой того же тайла
// (зелёный × orc_grass_k), без рыжей палитры и пятен; 0 — палитра 13.11
uniform float orc_grass = 0.0;
uniform vec3 orc_grass_k : source_color = vec3(0.70, 0.80, 0.66);
// Яркость тайла травы: от lum_lo (тени) до lum_hi (блики)
uniform float lum_lo = 0.30;
uniform float lum_hi = 0.68;

varying vec3 wp;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

vec3 orc_palette(vec3 c) {
	float l = dot(c, vec3(0.299, 0.587, 0.114));
	float t = clamp((l - lum_lo) / (lum_hi - lum_lo), 0.0, 1.0);
	return t < 0.5 ? mix(orc_dark, orc_mid, t * 2.0) : mix(orc_mid, orc_light, (t - 0.5) * 2.0);
}

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash12(i), hash12(i + vec2(1.0, 0.0)), f.x),
		mix(hash12(i + vec2(0.0, 1.0)), hash12(i + vec2(1.0, 1.0)), f.x), f.y);
}

// Пятна зоны орды: выжженная земля (темнее, краснее) и пыльные проплешины
// (светлее, охра). Ступенями по пиксельной сетке тайла — как пиксель-арт, а
// не размытый градиент. ТА ЖЕ функция — в bank_wall.gdshader (шва нет)
vec3 orc_patches(vec3 col, vec2 xz) {
	vec2 pp = floor(xz / 0.0390625) * 0.0390625;   // пиксель тайла: 1.25 м / 32
	float n = 0.62 * vnoise(pp * 0.045) + 0.38 * vnoise(pp * 0.16 + 7.3);
	if (n < 0.34) {
		return col * vec3(0.80, 0.70, 0.66);       // выжженная земля
	}
	if (n > 0.66) {
		return mix(col, vec3(0.80, 0.68, 0.50), 0.32);   // пыль, охра
	}
	return col;
}

void fragment() {
	vec4 t = texture(tex, UV);
	vec3 green = t.rgb * tint.rgb * COLOR.rgb;
	float rx = meander * sin(wp.z * meander_k) + meander2 * sin(wp.z * meander2_k);
	float w = biome_on * smoothstep(-seam_w, seam_w, wp.x - rx);
	vec3 orc = w > 0.0 ? orc_patches(orc_palette(t.rgb), wp.xz) : vec3(0.0);
	if (orc_grass > 0.5) {
		orc = t.rgb * tint.rgb * orc_grass_k;
	}
	ALBEDO = mix(green, orc * COLOR.rgb, w);
	ROUGHNESS = 0.9;
}
