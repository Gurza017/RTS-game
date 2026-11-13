// ═══════════════════════════════════════════════════════════════════════════
// СКАЛИСТЫЙ БЕРЕГ (ТЗ 13.11.2026, вечер — вместо «бетонного канала»)
// ═══════════════════════════════════════════════════════════════════════════
// Лента вдоль уреза глубокой воды (Main._spawn_bank_walls), лежит на рельефе
// чуть выше травы. Снизу вверх (q — расстояние от уреза к суше):
//   * СКАЛЫ — процедурные: глыбы разного размера (ячейки Вороного по (s, q),
//     размер плывёт вдоль русла), у каждой свой тон, светлый верх и тёмный
//     низ, тёмные трещины-контуры, слоистость; высота обрыва гуляет вдоль
//     берега (wall_h × 0.65…1.35) — уступы и бухточки, а не ровная стена.
//     Прежде — тайл (6,5) повтором: одинаковые столбики, «бетонный канал»;
//   * КРОМКА ТРАВЫ — НАСТОЯЩИЙ ТАЙЛ (6,3) тайлсета: «кучеряшки» с тёмным
//     контуром и тенью, как на эталоне владельца; пиксели камня в нём
//     заменяются скалами, тайлы через раз зеркалятся (рисунок не повторяется
//     в лоб, швы при зеркале совпадают);
//   * выше — трава тем же тайлом и той же раскладкой UV, что у рельефа
//     (шва с землёй нет), и отрезано по волнистой линии.
// Правый берег (зона орды) — палитра выжженной земли: и трава кромки, и
// скалы (те же числа, что shaders/ground_biome и Main.ORC_*/ROCK_*).
// Всё по МИРОВОЙ точке, без клеток. К броду обрыв сходит на нет (taper).
// Игровая вода и навигация этим не задеты: это только картинка.
shader_type spatial;
render_mode cull_disabled;

uniform sampler2D atlas : source_color, filter_nearest, repeat_disable;
uniform vec2 grid = vec2(9.0, 6.0);        // тайлов в атласе по x/y
uniform vec2 edge_tile = vec2(6.0, 3.0);   // трава с кромкой над камнем
uniform vec2 grass_tile = vec2(1.0, 1.0);  // тайл травы рельефа (TILE_COLOR_LOW)
uniform vec2 grass_origin = vec2(-225.0, -126.5625);  // угол сетки рельефа
uniform vec2 grass_cell = vec2(1.25, 1.2408);         // подквад рельефа, м
uniform float tile_m = 1.25;               // метров на тайл (64 px)
uniform float wall_h = 1.3;                // средняя высота обрыва до кромки, м
uniform float waterline = 11.8;            // |x − ось| уреза, м
uniform float meander = 10.0;
uniform float meander_k = 0.025;
uniform float meander2 = 0.0;      // излучина (Main.RIVER_MEANDER2)
uniform float meander2_k = 0.045;
uniform float ford_z = 0.0;
uniform float ford_half = 18.0;
uniform vec4 grass_tint : source_color = vec4(0.62, 1.0, 0.52, 1.0);
uniform vec3 outline : source_color = vec3(0.09, 0.13, 0.12);
uniform float biome_on = 1.0;
uniform vec3 orc_dark : source_color = vec3(0.33, 0.17, 0.10);
uniform vec3 orc_mid : source_color = vec3(0.62, 0.36, 0.20);
uniform vec3 orc_light : source_color = vec3(0.84, 0.58, 0.33);
uniform vec3 rock_w_dark : source_color = vec3(0.25, 0.36, 0.38);
uniform vec3 rock_w_mid : source_color = vec3(0.40, 0.57, 0.58);
uniform vec3 rock_w_light : source_color = vec3(0.60, 0.78, 0.76);
uniform vec3 rock_e_dark : source_color = vec3(0.30, 0.16, 0.11);
uniform vec3 rock_e_mid : source_color = vec3(0.52, 0.31, 0.20);
uniform vec3 rock_e_light : source_color = vec3(0.76, 0.52, 0.34);

varying vec3 wp;
varying vec2 bq;      // (длина дуги вдоль русла, отступ от уреза по перпендикуляру), м

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

vec2 hash22(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.xx + p3.yz) * p3.zy);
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

vec4 tile_px(vec2 tile, vec2 f) {
	// Полпикселя от края тайла — без подтяжки соседа атласа
	float e = 0.5 / 64.0;
	return texture(atlas, (tile + clamp(f, vec2(e), vec2(1.0 - e))) / grid);
}

vec3 orc_palette(vec3 c) {
	float l = dot(c, vec3(0.299, 0.587, 0.114));
	float t = clamp((l - 0.30) / 0.38, 0.0, 1.0);
	return t < 0.5 ? mix(orc_dark, orc_mid, t * 2.0) : mix(orc_mid, orc_light, (t - 0.5) * 2.0);
}

// Пятна зоны орды — ТА ЖЕ функция, что в ground_biome.gdshader
vec3 orc_patches(vec3 col, vec2 xz) {
	vec2 pp = floor(xz / 0.0390625) * 0.0390625;
	float n = 0.62 * vnoise(pp * 0.045) + 0.38 * vnoise(pp * 0.16 + 7.3);
	if (n < 0.34) {
		return col * vec3(0.80, 0.70, 0.66);
	}
	if (n > 0.66) {
		return mix(col, vec3(0.80, 0.68, 0.50), 0.32);
	}
	return col;
}

// Пиксель травы (тайла кромки или рельефа) в цвет своего берега
vec3 grass_col(vec3 c, float east, float vt, vec2 xz) {
	vec3 g = c * grass_tint.rgb;
	vec3 o = east > 0.0 ? orc_patches(orc_palette(c), xz) : vec3(0.0);
	return mix(g, o, east) * vt;
}

// Скалы: глыбы Вороного в координатах (вдоль русла, от уреза), м
vec3 rock_col(vec2 r, float east, float scale) {
	vec2 cs = vec2(0.95, 0.55) * scale;        // глыбы шире, чем выше
	vec2 g = r / cs;
	vec2 gi = floor(g);
	vec2 gf = fract(g);
	float f1 = 8.0;
	float f2 = 8.0;
	vec2 best = vec2(0.0);
	vec2 bid = vec2(0.0);
	for (int j = -1; j <= 1; j++) {
		for (int i = -1; i <= 1; i++) {
			vec2 o = vec2(float(i), float(j));
			vec2 c = o + 0.15 + 0.7 * hash22(gi + o);
			vec2 d = (gf - c) * cs;            // в метрах: трещины ровной толщины
			float dd = length(d);
			if (dd < f1) {
				f2 = f1;
				f1 = dd;
				best = d;
				bid = gi + o;
			} else if (dd < f2) {
				f2 = dd;
			}
		}
	}
	vec3 dark = mix(rock_w_dark, rock_e_dark, east);
	vec3 mid = mix(rock_w_mid, rock_e_mid, east);
	vec3 light = mix(rock_w_light, rock_e_light, east);
	float edge = f2 - f1;
	if (edge < 0.035) {
		return mix(outline, dark * 0.45, east);  // трещина
	}
	// Свет сверху (от суши): верх глыбы светлее, низ в тени
	float rad = max(f1, 1e-3);
	float up = clamp(best.y / (0.5 * cs.y), -1.0, 1.0);
	float side = best.x / (0.5 * cs.x);
	float lit = 0.55 * up + 0.15 * side + 0.35 * (1.0 - smoothstep(0.0, 0.5 * cs.y, rad));
	float tone = hash12(bid * 1.37 + 5.1);
	// Ступени палитры, как у пиксель-арта: тень / камень / свет / блик
	vec3 col;
	if (lit < -0.25) {
		col = dark;
	} else if (lit < 0.25) {
		col = mix(mid, dark, 0.35 * tone);
	} else if (lit < 0.62) {
		col = mid;
	} else {
		col = light;
	}
	// Своя порода у глыбы: чуть теплее/холоднее, светлее/темнее
	col *= 0.86 + 0.26 * tone;
	// Тёмный подкант у трещины снизу глыбы — объём
	if (edge < 0.07 && up < 0.0) {
		col = mix(col, dark, 0.6);
	}
	return col;
}

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	bq = UV2;
}

void fragment() {
	// Свет — как у ровной земли: тайлсет нарисован «с уже положенными
	// тенями», и наклон откоса гнал кромку в тёмный градиент
	NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	// Координаты берега (UV2 ленты, Main._shore_ribbon): x — длина дуги вдоль
	// оси русла, y — отступ от уреза по перпендикуляру. Пиксельная сетка
	// тайла (64 px на tile_m) — в них же: узор идёт ВДОЛЬ изгиба русла
	float px = tile_m / 64.0;
	vec2 rq = floor(bq / px) * px + vec2(px * 0.5);
	float n = wp.x - (meander * sin(wp.z * meander_k) + meander2 * sin(wp.z * meander2_k));
	float s = rq.x;
	float q = rq.y;                            // 0 — урез, > 0 — к суше
	float east = biome_on * step(0.0, n);      // правый берег — зона орды
	float sd = s + east * 173.0;               // берега не повторяют друг друга
	// Обрыв сходит на нет к броду
	float taper = smoothstep(ford_half + 1.0, ford_half + 6.0, abs(wp.z - ford_z));
	// Высота обрыва гуляет вдоль берега: уступы и бухточки
	float hv = 0.65 * vnoise(vec2(sd * 0.16, 1.3)) + 0.35 * vnoise(vec2(sd * 0.55, 7.9));
	float h = wall_h * taper * (0.65 + 0.7 * hv);
	if (h < 0.05) {
		discard;
	}
	float band = 0.55 * tile_m;                // кромка травы — нижние 55 % тайла
	float top = h + band + 0.18 * (vnoise(vec2(sd * 1.1, 3.7)) - 0.5);
	if (q > top || q < -0.6) {
		discard;
	}
	float vt = 0.94 + 0.06 * sin(wp.x * 0.21 + wp.z * 0.33);
	vec3 col;
	bool rock = true;
	if (q >= h - 0.04) {
		// ── Кромка травы: тайл (6,3), низ тайла — к воде ─────────────────
		float v = 1.0 - (q - (h - 0.04)) / tile_m;
		float ti = floor(sd / tile_m);
		float u = fract(sd / tile_m);
		if (hash12(vec2(ti, 9.7 + east)) < 0.5) {
			u = 1.0 - u;                       // зеркало через раз
		}
		float v_cut = 0.62 + 0.05 * (vnoise(vec2(sd * 0.9, 2.2)) - 0.5);
		if (v < v_cut) {
			// Глубже в траву — тайл рельефа той же раскладкой, без шва
			vec2 g = fract((wp.xz - grass_origin) / grass_cell);
			col = grass_col(tile_px(grass_tile, g).rgb, east, vt, wp.xz);
			rock = false;
		} else {
			vec4 c = tile_px(edge_tile, vec2(u, v));
			float l = dot(c.rgb, vec3(0.299, 0.587, 0.114));
			bool stone = c.a < 0.5 || (c.b > c.g * 0.9 && l > 0.3);
			if (!stone) {
				col = grass_col(c.rgb, east, vt, wp.xz);
				rock = false;
			}
		}
	}
	if (rock) {
		float scale = mix(0.62, 1.1, vnoise(vec2(sd * 0.09, 4.4)));
		col = rock_col(vec2(sd, q), east, scale);
		// Слоистость породы — редкие тёмные прожилки поперёк обрыва
		float strata = fract(q * 2.1 + 0.8 * vnoise(vec2(sd * 0.35, 6.1)));
		if (strata < 0.045) {
			col *= 0.78;
		}
		// Тень от кромки травы на скале и мокрая подошва у воды
		col *= mix(0.6, 1.0, smoothstep(0.0, 0.28, h - q));
		col *= mix(0.72, 1.0, smoothstep(-0.05, 0.22, q));
	}
	ALBEDO = col;
	ROUGHNESS = 0.9;
}
