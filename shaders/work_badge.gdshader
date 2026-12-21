// ЗНАЧОК РАБОТ НАД ПОСТРОЙКОЙ (ТЗ 07.12.2026, perf_config.bld_work_icon).
// Билборд: тёмная подложка со скруглением, иконка улучшения, неприметный серый
// кант и зелёная полоска готовности, которая растёт ПО КОНТУРУ от середины
// верхней кромки по часовой стрелке. Доля — uniform progress: перерисовки
// картинки на ЦП нет вовсе.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_test_disabled, depth_draw_never, blend_mix;

uniform sampler2D icon_tex : source_color, filter_linear_mipmap;
uniform float progress : hint_range(0.0, 1.0) = 0.0;
uniform float alpha : hint_range(0.0, 1.0) = 1.0;
uniform vec4 rim_col : source_color = vec4(0.46, 0.46, 0.48, 0.85);
uniform vec4 bar_col : source_color = vec4(0.36, 0.88, 0.34, 1.0);
uniform vec4 back_col : source_color = vec4(0.07, 0.07, 0.09, 0.72);
// Доли полуразмера квада
uniform float corner = 0.22;
uniform float rim_w = 0.085;
uniform float icon_pad = 0.20;

void vertex() {
	// Лицом к камере, размер — масштаб узла
	vec3 sx = vec3(length(MODEL_MATRIX[0].xyz), 0.0, 0.0);
	vec3 sy = vec3(0.0, length(MODEL_MATRIX[1].xyz), 0.0);
	mat4 bb = mat4(
		INV_VIEW_MATRIX[0] * sx.x,
		INV_VIEW_MATRIX[1] * sy.y,
		INV_VIEW_MATRIX[2],
		MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = VIEW_MATRIX * bb;
}

float sd_round_box(vec2 p, vec2 b, float r) {
	vec2 q = abs(p) - b + vec2(r);
	return length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - r;
}

void fragment() {
	// p: −1..1, y вверх
	vec2 p = vec2(UV.x * 2.0 - 1.0, 1.0 - UV.y * 2.0);
	float d = sd_round_box(p, vec2(0.96), corner);
	float aa = fwidth(d) + 0.0001;
	float inside = 1.0 - smoothstep(-aa, aa, d);
	if (inside <= 0.001) {
		discard;
	}
	vec4 col = back_col;
	// Иконка в поле внутри канта
	vec2 iuv = (p / (1.0 - icon_pad)) * 0.5 + 0.5;
	iuv.y = 1.0 - iuv.y;
	if (iuv.x >= 0.0 && iuv.x <= 1.0 && iuv.y >= 0.0 && iuv.y <= 1.0) {
		vec4 ic = texture(icon_tex, iuv);
		col.rgb = mix(col.rgb, ic.rgb, ic.a);
		col.a = max(col.a, ic.a);
	}
	// Кант: полоса rim_w у кромки
	float rim = smoothstep(-rim_w - aa, -rim_w + aa, d);
	if (rim > 0.0) {
		// Доля обхода контура: 0 — середина верхней кромки, по часовой
		float t = fract(atan(p.x, p.y) / 6.2831853 + 1.0);
		float done = step(t, progress) * step(0.0005, progress);
		vec4 rc = mix(rim_col, bar_col, done);
		col = mix(col, rc, rim * rc.a);
		col.a = max(col.a, rim * rc.a);
	}
	ALBEDO = col.rgb;
	ALPHA = col.a * inside * alpha;
}
