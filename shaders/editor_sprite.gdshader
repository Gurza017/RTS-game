// ═══════════════════════════════════════════════════════════════════════════
// СПРАЙТ ОБЪЕКТА В РЕДАКТОРЕ КАРТ (ТЗ 10.12.2026)
// ═══════════════════════════════════════════════════════════════════════════
// Пачка одинаковых картинок одним MultiMesh: квад стоит на земле (низ — точка
// экземпляра), всегда лицом к камере (как спрайты партии под наклонной
// камерой: иначе сверху картинка сплющивается вдвое). Ширина и высота —
// масштаб экземпляра по X и Y; цвет экземпляра — оттенок (призрак кисти:
// зелёный — можно ставить, красный — нельзя). ghost > 0 — полупрозрачный.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_prepass_alpha;

uniform sampler2D tex : source_color, filter_nearest;
uniform float ghost = 0.0;

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	float sx = length(MODEL_MATRIX[0].xyz);
	float sy = length(MODEL_MATRIX[1].xyz);
	vec3 right = INV_VIEW_MATRIX[0].xyz;
	right = normalize(vec3(right.x, 0.0, right.z) + vec3(1e-5, 0.0, 0.0));
	vec3 up = normalize(INV_VIEW_MATRIX[1].xyz);
	vec3 wpos = origin + right * VERTEX.x * sx + up * VERTEX.y * sy;
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(wpos, 1.0);
}

void fragment() {
	vec4 c = texture(tex, UV);
	if (c.a < 0.45) {
		discard;
	}
	vec3 rgb = c.rgb * COLOR.rgb;
	if (ghost > 0.5) {
		rgb = mix(rgb, COLOR.rgb, 0.35);
		ALPHA = 0.62;
	}
	ALBEDO = rgb;
}
