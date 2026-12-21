// ═══════════════════════════════════════════════════════════════════════════
// ПОЛОТНО РЕДАКТОРА КАРТ — ЖИВОЙ ВИД (ТЗ 10.12.2026; прежнее — 08.12.2026)
// ═══════════════════════════════════════════════════════════════════════════
// Клетки карты — из data-текстуры (RGBA8 на клетку): R — вид земли, G — вода
// (0 суша, 1 глубокая, 2 брод), B — пойма + 16·скала, A — высота (128 = 0,
// шаг 0.25 м). Плоскость полотна подразбита по клеткам: высота вершины —
// билинейно по клеткам (горы и низины видны объёмом), скала — гряда выше
// земли, вода и пойма — ниже. Земля — тайлы игры (трава, песок, камень, стена
// обрыва по крутизне), виды смешиваются плавно, без «лесенки» по клеткам;
// вдали тайл переходит в средний цвет (без ряби). Вода — с течением и
// бликами, как в партии (water_ripple), брод — мель над песком. Пойма —
// штриховка своего цвета с контуром; «Затопить» (flood_all / zone_flooded)
// показывает её залитой. Сетка, кольцо кисти и подкраска под кистью — здесь же.
shader_type spatial;
render_mode unshaded, cull_disabled;

uniform sampler2D data : filter_nearest, repeat_disable;
uniform vec2 origin = vec2(0.0);
uniform vec2 cells = vec2(1.0);
uniform float cell = 2.0;
uniform float grid_on = 1.0;
uniform vec3 brush = vec3(0.0, 0.0, 0.0);   // x, z, радиус (0 — нет)
uniform vec4 brush_fill = vec4(1.0, 0.95, 0.3, 0.0);   // подкраска под кистью (rgb, сила)
uniform float ripple = 2.0;                 // perf_config.water_ripple
uniform float relief = 1.0;                 // утрирование высоты рельефа
uniform vec4 zone_flooded = vec4(0.0);      // поймы 1..4, залиты ли на старте
uniform float flood_all = 0.0;              // предпросмотр: все поймы залиты

uniform sampler2D grass_tex : source_color, filter_nearest;
uniform sampler2D flat_tex : source_color, filter_nearest;
uniform sampler2D elev_tex : source_color, filter_nearest;
uniform sampler2D water_tex : source_color, filter_nearest, repeat_enable;
uniform float has_tex = 0.0;
uniform vec4 grass_rect = vec4(0.0, 0.0, 1.0, 1.0);
uniform vec4 sand_rect = vec4(0.0, 0.0, 1.0, 1.0);
uniform vec4 stone_rect = vec4(0.0, 0.0, 1.0, 1.0);
uniform vec4 wall_rect = vec4(0.0, 0.0, 1.0, 1.0);
uniform vec3 grass_avg = vec3(0.36, 0.56, 0.24);
uniform vec3 sand_avg = vec3(0.80, 0.72, 0.48);
uniform vec3 stone_avg = vec3(0.55, 0.55, 0.56);
uniform vec3 wall_avg = vec3(0.40, 0.38, 0.36);
uniform vec3 water_avg = vec3(0.30, 0.62, 0.86);
uniform vec3 grass_tint : source_color = vec3(0.62, 1.0, 0.52);
uniform vec3 sand_tint : source_color = vec3(1.0, 0.93, 0.78);
uniform float tile_m = 1.25;

#include "res://shaders/water_ripple.gdshaderinc"

varying vec3 wp;
varying vec3 nrm;
varying float hh;
varying float grad;

vec4 cell_at(ivec2 c) {
	return texelFetch(data, clamp(c, ivec2(0), ivec2(cells) - ivec2(1)), 0);
}

float cell_h(ivec2 c) {
	vec4 t = cell_at(c);
	float e = (t.a * 255.0 - 128.0) * 0.25;
	int zb = int(t.b * 255.0 + 0.5);
	int w = int(t.g * 255.0 + 0.5);
	if (zb >= 16) e += 1.8;
	if (w == 1) e -= 0.9;
	else if (w == 2) e -= 0.35;
	else if (zb % 16 > 0) e -= 0.3;
	return e;
}

float h_at(vec2 xz) {
	vec2 cf = (xz - origin) / cell - 0.5;
	ivec2 c0 = ivec2(floor(cf));
	vec2 f = fract(cf);
	float a = cell_h(c0);
	float b = cell_h(c0 + ivec2(1, 0));
	float c = cell_h(c0 + ivec2(0, 1));
	float d = cell_h(c0 + ivec2(1, 1));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

void vertex() {
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float h = h_at(w.xz) * relief;
	float dx = (h_at(w.xz + vec2(1.0, 0.0)) - h_at(w.xz - vec2(1.0, 0.0))) * relief * 0.5;
	float dz = (h_at(w.xz + vec2(0.0, 1.0)) - h_at(w.xz - vec2(0.0, 1.0))) * relief * 0.5;
	VERTEX.y += h;
	nrm = normalize(vec3(-dx, 1.0, -dz));
	// Крутизна без утрирования (м на м): обрыв — по правилу партии, а не по виду
	grad = length(vec2(dx, dz)) / max(relief, 0.01);
	wp = w + vec3(0.0, h, 0.0);
	hh = h_at(w.xz);
}

vec3 tile(sampler2D t, vec4 r, vec2 f) {
	return textureLod(t, mix(r.xy, r.zw, f), 0.0).rgb;
}

// Вес вида клетки: x песок, y выжженная, z тёмная, w камень; вода — отдельно
void kinds(vec4 t, out vec4 k, out vec2 wt, out float zn) {
	int g = int(t.r * 255.0 + 0.5);
	int w = int(t.g * 255.0 + 0.5);
	int zb = int(t.b * 255.0 + 0.5);
	k = vec4(0.0);
	if (zb >= 16 || g == 4) k.w = 1.0;
	else if (w == 2 || g == 1) k.x = 1.0;
	else if (g == 2) k.y = 1.0;
	else if (g == 3) k.z = 1.0;
	wt = vec2(w == 1 ? 1.0 : 0.0, w == 2 ? 1.0 : 0.0);
	zn = (zb % 16) > 0 ? 1.0 : 0.0;
}

void fragment() {
	vec2 cf = (wp.xz - origin) / cell;
	ivec2 ci = clamp(ivec2(floor(cf)), ivec2(0), ivec2(cells) - ivec2(1));
	vec4 t = texelFetch(data, ci, 0);
	int zb = int(t.b * 255.0 + 0.5);
	int zone = zb % 16;
	// Плавные веса по четырём клеткам вокруг точки
	vec2 cs = cf - 0.5;
	ivec2 c0 = ivec2(floor(cs));
	vec2 f = fract(cs);
	vec4 ka; vec2 wa; float za;
	vec4 kb; vec2 wb; float zbb;
	vec4 kc; vec2 wc; float zc;
	vec4 kd; vec2 wd; float zd;
	kinds(cell_at(c0), ka, wa, za);
	kinds(cell_at(c0 + ivec2(1, 0)), kb, wb, zbb);
	kinds(cell_at(c0 + ivec2(0, 1)), kc, wc, zc);
	kinds(cell_at(c0 + ivec2(1, 1)), kd, wd, zd);
	vec4 kk = mix(mix(ka, kb, f.x), mix(kc, kd, f.x), f.y);
	vec2 ww = mix(mix(wa, wb, f.x), mix(wc, wd, f.x), f.y);
	float zz = mix(mix(za, zbb, f.x), mix(zc, zd, f.x), f.y);
	// Тайлы игры вблизи, средний цвет вдали (без ряби на мелком масштабе)
	float fp = length(fwidth(wp.xz));
	float far = smoothstep(0.08, 0.35, fp / tile_m);
	vec2 tf = fract(wp.xz / tile_m);
	vec2 tf2 = fract(wp.xz / (tile_m * 2.0));
	vec3 gr = has_tex > 0.5 ? mix(tile(grass_tex, grass_rect, tf), grass_avg, far) : grass_avg;
	vec3 sd = has_tex > 0.5 ? mix(tile(flat_tex, sand_rect, tf), sand_avg, far) : sand_avg;
	vec3 st = has_tex > 0.5 ? mix(tile(elev_tex, stone_rect, tf2), stone_avg, far) : stone_avg;
	vec3 wl = has_tex > 0.5 ? mix(tile(elev_tex, wall_rect, tf2), wall_avg, far) : wall_avg;
	vec3 col = gr * grass_tint;
	col = mix(col, sd * sand_tint, kk.x);
	col = mix(col, gr * vec3(1.0, 0.62, 0.36), kk.y);
	col = mix(col, gr * vec3(0.43, 0.80, 0.34), kk.z);
	col = mix(col, st, kk.w);
	// Обрыв по крутизне — тайл стены
	// Обрыв (крутизна ≥ 0.45, как CLIFF_SLOPE партии) — тайл стены
	col = mix(col, wl, smoothstep(0.40, 0.52, grad) * (1.0 - ww.x));
	// Свет: склоны к солнцу светлее, теневые темнее — гора читается объёмом
	vec3 L = normalize(vec3(-0.45, 0.85, -0.35));
	float shade = 0.50 + 0.42 * max(dot(nrm, L), 0.0);
	col *= shade;
	// Высота — чуть светлее и теплее, низина — темнее (читается и без света)
	col *= 1.0 + clamp(hh * 0.045, -0.18, 0.22);
	// Чуть приглушить: без света сцены unshaded-полотно ярче травы партии
	col = mix(col, vec3(dot(col, vec3(0.30, 0.59, 0.11))), 0.14);
	// Горизонтали через 1 м (на ровной земле на нуле их нет): высота читается и
	// на пологом склоне, где свет почти не меняется
	float hr = round(hh);
	float cd = abs(hh - hr);
	float cw = max(fwidth(hh) * 1.1, 0.012);
	if (abs(hr) > 0.5 && ww.x < 0.3) {
		col = mix(col, col * (hr > 0.0 ? 0.62 : 0.80), (1.0 - smoothstep(0.0, cw, cd)) * 0.8);
	}
	// Пойма: штриховка своего цвета и контур (пока сухая)
	vec3 zcol = vec3(0.62, 0.34, 0.86);
	if (zone == 2) zcol = vec3(0.90, 0.42, 0.62);
	else if (zone == 3) zcol = vec3(0.30, 0.80, 0.78);
	else if (zone == 4) zcol = vec3(0.92, 0.72, 0.26);
	float flooded = 0.0;
	if (zone > 0) {
		flooded = max(flood_all, zone == 1 ? zone_flooded.x : (zone == 2 ? zone_flooded.y : (zone == 3 ? zone_flooded.z : zone_flooded.w)));
	}
	vec2 dir = normalize(vec2(0.93, 0.37));
	vec2 q = vec2(dot(wp.xz, dir) - 0.32 * TIME, dot(wp.xz, vec2(-dir.y, dir.x)));
	vec3 wbase = has_tex > 0.5 ? mix(texture(water_tex, wp.xz / 2.0).rgb, water_avg, far) * vec3(0.78, 0.90, 1.0) : water_avg;
	if (ripple > 1.5) wbase *= 1.0 + 0.04 * wr_swell(q, TIME);
	float gl = wr_glints(q, TIME, ripple);
	vec3 wcol = mix(wbase, vec3(0.90, 0.98, 0.99), gl * 0.85);
	// Глубокая вода — с плавным урезом и пенной каймой
	float deep = smoothstep(0.30, 0.62, ww.x);
	float rim = smoothstep(0.18, 0.42, ww.x) * (1.0 - smoothstep(0.42, 0.62, ww.x));
	// Брод — мель над песком (полупрозрачная)
	float ford = smoothstep(0.30, 0.62, ww.y) * (1.0 - deep);
	vec3 shallow = mix(col, wbase * vec3(0.95, 1.02, 1.05) + vec3(0.04), 0.34);
	shallow = mix(shallow, vec3(0.96, 0.99, 1.0), gl * 0.5);
	col = mix(col, shallow, ford);
	col = mix(col, wcol, deep);
	col = mix(col, vec3(0.94, 0.98, 1.0), rim * 0.45);
	if (zone > 0) {
		if (flooded > 0.5) {
			col = mix(col, wcol * vec3(0.92, 0.96, 1.0), 0.88);
		} else {
			float stripe = step(0.5, fract((wp.x + wp.z) * 0.22));
			col = mix(col, zcol, 0.22 + 0.20 * stripe);
		}
	}
	// Контур поймы: там, где доля «пойма» между 0.2 и 0.8
	float edge = 1.0 - smoothstep(0.0, 0.32, abs(zz - 0.5));
	col = mix(col, zone > 0 ? zcol * 1.15 : zcol, edge * step(0.01, zz) * 0.85);
	if (grid_on > 0.5) {
		vec2 g2 = fract(cf);
		vec2 gw = fwidth(cf) * 1.2;
		float line = max(1.0 - smoothstep(0.0, gw.x, g2.x), 1.0 - smoothstep(0.0, gw.y, g2.y));
		col = mix(col, vec3(0.0), line * 0.16 * (1.0 - far * 0.6));
	}
	if (brush.z > 0.0) {
		float d = distance(wp.xz, brush.xy);
		float inside = 1.0 - smoothstep(brush.z - 0.3, brush.z + 0.3, d);
		col = mix(col, brush_fill.rgb, inside * brush_fill.a);
		float ring = 1.0 - smoothstep(0.0, max(0.35, fp * 1.5), abs(d - brush.z));
		col = mix(col, vec3(1.0, 0.95, 0.35), ring * 0.95);
	}
	ALBEDO = col;
}
