// ═══════════════════════════════════════════════════════════════════════════
// ПОЛОСКА ЗДОРОВЬЯ ИЗ АССЕТОВ menu ui (ТЗ 03.11.2026, п. 2)
// ═══════════════════════════════════════════════════════════════════════════
// Деревянная рамка BigBar_Base (склеенная UIAssets._composed_base: левая
// шапка + тайл середины + правая шапка) и красная заливка BigBar_Fill в её
// желобе. Квад ЕДИНИЧНЫЙ, настоящие ширина и высота — масштаб узла или
// экземпляра MultiMesh; шейдер сам режет рамку на три части по МЕТРАМ:
// шапки не тянутся, середина ПОВТОРЯЕТСЯ тайлом, поэтому одна и та же
// текстура годится и для полоски бойца, и для широкой полоски замка.
//
// Доля жизни: per_instance = 1 — из COLOR.r экземпляра (раскладка прежнего
// mm_hp_bar: ядро пишет её в float 12 слота), иначе — uniform frac.
// Заливка укорачивается СЛЕВА НАПРАВО, пустая часть желоба — тёмное дно рамки.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;
// Постройке UIAssets.styled_bar_material дописывает depth_test_disabled
// (как no_depth_test у прежней полоски: не тонуть в крыше)

uniform sampler2D base_tex : source_color, filter_nearest;
uniform sampler2D fill_tex : source_color, filter_nearest;
uniform vec2 base_px = vec2(112.0, 51.0);
uniform float cap_px = 24.0;
uniform float mid_px = 64.0;
uniform vec2 fill_y = vec2(11.0, 35.0);
uniform float inset_px = 11.0;
uniform float fill_px = 64.0;
uniform float per_instance = 1.0;
uniform float frac : hint_range(0.0, 1.0) = 1.0;

varying float v_frac;
varying float v_aspect;

void vertex() {
	v_frac = (per_instance > 0.5) ? COLOR.r : frac;
	// Билборд с СОХРАНЕНИЕМ МАСШТАБА, ось Y мировая (как у mm_hp_bar)
	vec3 scl = vec3(
		length(MODEL_MATRIX[0].xyz),
		length(MODEL_MATRIX[1].xyz),
		length(MODEL_MATRIX[2].xyz));
	v_aspect = scl.x / max(scl.y, 0.0001);
	vec3 cam_right = INV_VIEW_MATRIX[0].xyz;
	cam_right.y = 0.0;
	cam_right = normalize(cam_right);
	vec3 fwd = normalize(cross(cam_right, vec3(0.0, 1.0, 0.0)));
	mat4 world = mat4(
		vec4(cam_right * scl.x, 0.0),
		vec4(0.0, scl.y, 0.0, 0.0),
		vec4(fwd * scl.z, 0.0),
		MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = VIEW_MATRIX * world;
}

void fragment() {
	// Пиксели рамки: высота квада = base_px.y текселей, ширина — по аспекту
	float wq = v_aspect * base_px.y;
	float xp = UV.x * wq;
	float yp = UV.y * base_px.y;
	float bx;
	if (xp < cap_px) {
		bx = xp;
	} else if (xp > wq - cap_px) {
		bx = base_px.x - (wq - xp);
	} else {
		bx = cap_px + mod(xp - cap_px, mid_px);
	}
	vec4 col = texture(base_tex, vec2(bx / base_px.x, yp / base_px.y));
	// Заливка — в желобе и левее доли жизни
	float fx = xp - inset_px;
	float flen = wq - inset_px * 2.0;
	if (yp >= fill_y.x && yp < fill_y.y && fx >= 0.0 && fx < flen * clamp(v_frac, 0.0, 1.0)) {
		vec4 f = texture(fill_tex, vec2(mod(fx, fill_px) / fill_px,
			(yp - fill_y.x) / max(fill_y.y - fill_y.x, 1.0)));
		if (f.a > 0.5) {
			col = f;
		}
	}
	if (col.a < 0.5) {
		discard;
	}
	ALBEDO = col.rgb;
}
