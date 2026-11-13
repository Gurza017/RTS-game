// ═══════════════════════════════════════════════════════════════════════════
// ЛИСТАЮЩИЙСЯ ЭФФЕКТ В ОБЩЕМ MultiMesh: ПЫЛЬ, ОГОНЬ, БРЫЗГИ (ТЗ 03.11.2026)
// ═══════════════════════════════════════════════════════════════════════════
// Один экземпляр — одна вспышка (облачко пыли, язык пламени, всплеск). Лист —
// горизонтальная лента квадратных кадров (assets/environment/resources/Tools).
//
// ── КАДР ЛИСТАЕТ ШЕЙДЕР, А НЕ GDScript ──────────────────────────────────────
// Экземпляр пишется ОДИН раз — в миг рождения (scripts/fx/GroundFX.gd), дальше
// возраст считается от uniform `now` (часы партии, на паузе стоят). Покадровая
// работа на стороне скриптов — одна запись uniform на лист.
//
// ── ПАРАМЕТРЫ ЕДУТ В БАЗИСЕ ТРАНСФОРМА, А НЕ В COLOR/CUSTOM ─────────────────
// Билборду базис не нужен, а время рождения требует точности float32: цвет
// у GL Compatibility хранить его не обязан, custom_data там с открытым багом
// (см. mm_corpse.gdshader). Раскладка:
//   столбец 0 — (рождение, жизнь, размер в метрах)
//   столбец 1 — дрейф, м/с (выдох к концу жизни вдвое)
//   столбец 2 — (зеркало ±1, непрозрачность, рост к концу жизни ×)
//   начало    — точка на земле под облачком (низ квада)
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix, skip_vertex_transform, shadows_disabled;

uniform sampler2D sheet : source_color, filter_nearest;
uniform float frames = 8.0;
uniform float now = 0.0;
uniform float opacity = 1.0;
// Тон листа: пыль владельца нарисована белёсой и на траве читалась снегом —
// домножаем в землистый (GroundFX.DUST_TINT); огонь и брызги — как нарисованы
uniform vec3 tint : source_color = vec3(1.0);
// Подъём квада к камере (м): облачко у ног не уходит под грунт на склоне
uniform float lift = 0.05;
// ── УГАСАНИЕ ПО ЖИЗНИ, А НЕ ОБРЫВ (ТЗ 05.11.2026, второе письмо, п. 1) ──────
// Экземпляр жил с постоянной непрозрачностью и в последний кадр ПРОПАДАЛ:
// шлейф за бегущим читался серией щелчков, а не развеиванием. Теперь
// непрозрачность набирается до fade_in (доля жизни) и с fade_out плавно
// сходит в ноль к концу. Числа — на лист (GroundFX.SHEETS): пыль и дым
// тают с трети жизни, огонь и брызги — только у самого конца
uniform float fade_in = 0.08;
uniform float fade_out = 0.4;

varying float v_frame;
varying float v_alpha;
varying float v_flip;

void vertex() {
	vec3 p0 = MODEL_MATRIX[0].xyz;
	vec3 drift = MODEL_MATRIX[1].xyz;
	vec3 p2 = MODEL_MATRIX[2].xyz;
	float age = now - p0.x;
	float k = age / max(p0.y, 0.001);
	float alive = step(0.0, k) * step(k, 0.999);
	v_frame = floor(clamp(k, 0.0, 0.999) * frames);
	float kk = clamp(k, 0.0, 1.0);
	float env = smoothstep(0.0, max(fade_in, 0.001), kk)
		* (1.0 - smoothstep(fade_out, 1.0, kk));
	v_alpha = p2.y * alive * env;
	v_flip = p2.x;
	float s = p0.z * mix(1.0, p2.z, k) * alive;
	vec3 cam_right = normalize(INV_VIEW_MATRIX[0].xyz);
	vec3 cam_up = normalize(INV_VIEW_MATRIX[1].xyz);
	float ta = max(age, 0.0);
	vec3 c = MODEL_MATRIX[3].xyz + drift * ta * (1.0 - 0.5 * clamp(k, 0.0, 1.0))
		+ vec3(0.0, lift, 0.0);
	vec3 wp = c + cam_right * (VERTEX.x * s) + cam_up * ((VERTEX.y + 0.5) * s);
	VERTEX = (VIEW_MATRIX * vec4(wp, 1.0)).xyz;
	NORMAL = vec3(0.0, 0.0, 1.0);
}

void fragment() {
	vec2 uv = UV;
	if (v_flip < 0.0) {
		uv.x = 1.0 - uv.x;
	}
	uv.x = (uv.x + v_frame) / frames;
	vec4 t = texture(sheet, uv);
	float a = t.a * v_alpha * opacity;
	if (a < 0.02) {
		discard;
	}
	ALBEDO = t.rgb * tint;
	ALPHA = a;
}
