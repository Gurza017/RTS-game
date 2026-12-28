// ═══════════════════════════════════════════════════════════════════════════
// ЗЕМЛЯ СВОЕЙ КАРТЫ (редактор карт, ТЗ 08.12.2026)
// ═══════════════════════════════════════════════════════════════════════════
// Один индексированный меш на всю карту (scripts/map/CustomWorld.build_terrain).
// Тайл кладётся по МИРОВОЙ точке (fract(xz / tile_m) → клетка атласа), вид
// земли — весами в цвете вершины: r песок, g выжженная, b тёмная трава,
// a камень; обрыв (крутой склон) — тайл стены по нормали. Виды смешиваются
// плавно — шва по клеткам карты нет.
shader_type spatial;
render_mode cull_back;

uniform sampler2D grass_tex : source_color, filter_nearest;
uniform sampler2D flat_tex : source_color, filter_nearest;
uniform sampler2D elev_tex : source_color, filter_nearest;
uniform vec4 grass_rect = vec4(0.0, 0.0, 1.0, 1.0);
uniform vec4 sand_rect = vec4(0.0, 0.0, 1.0, 1.0);
uniform vec4 stone_rect = vec4(0.0, 0.0, 1.0, 1.0);
uniform vec4 wall_rect = vec4(0.0, 0.0, 1.0, 1.0);
uniform vec3 grass_tint : source_color = vec3(0.62, 1.0, 0.52);
uniform vec3 sand_tint : source_color = vec3(1.0, 0.93, 0.78);
uniform vec3 scorch_tint : source_color = vec3(1.0, 0.62, 0.36);
uniform vec3 dark_tint : source_color = vec3(0.43, 0.80, 0.34);
// Оттенок камня и стен обрыва: белый — рисунок как есть (настроение карты, CustomWorld)
uniform vec3 rock_tint : source_color = vec3(1.0, 1.0, 1.0);
uniform float tile_m = 1.25;
uniform float wall_from = 0.36;
uniform float wall_to = 0.44;

uniform vec3 wet_sand : source_color = vec3(0.80, 0.70, 0.52);

varying vec3 wp;
varying vec3 wn;
// Берег воды (ТЗ 15.12.2026, п. 3; CustomMap.bank_at): x — откос/дно воды,
// там тайла стены обрыва нет (он рисовал откос поймы каменной лесенкой);
// y — полоса мокрого песка вдоль уреза
varying vec2 bank;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wn = NORMAL;
	bank = UV2;
}

vec3 tile(sampler2D t, vec4 r, vec2 f) {
	return textureLod(t, mix(r.xy, r.zw, f), 0.0).rgb;
}

void fragment() {
	vec2 f = fract(wp.xz / tile_m);
	vec3 g = tile(grass_tex, grass_rect, f);
	float spot = 0.94 + 0.06 * sin(wp.x * 0.21 + wp.z * 0.33);
	vec3 col = g * grass_tint;
	col = mix(col, tile(flat_tex, sand_rect, f) * sand_tint, COLOR.r);
	col = mix(col, g * scorch_tint, COLOR.g);
	col = mix(col, g * dark_tint, COLOR.b);
	vec2 f2 = fract(wp.xz / (tile_m * 2.0));
	col = mix(col, tile(elev_tex, stone_rect, f2) * rock_tint, COLOR.a);
	float slope = length(normalize(wn).xz);
	col = mix(col, tile(elev_tex, wall_rect, f2) * rock_tint, smoothstep(wall_from, wall_to, slope) * (1.0 - bank.x));
	col = mix(col, tile(flat_tex, sand_rect, f) * wet_sand, bank.y * 0.85);
	ALBEDO = col * spot;
	ROUGHNESS = 0.9;
}
