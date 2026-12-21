shader_type canvas_item;
// КВАДРАТНЫЙ РАДАР ПРОГРЕССА (ТЗ 14.11.2026, п. 3 и 12): невыполненная доля
// иконки — затемнённое размытие того, что под ней, сектором по часовой
// стрелке от «двенадцати часов», вписанным в квадрат кнопки. Без кольца и луча.
uniform sampler2D screen_tex : hint_screen_texture, filter_linear;
uniform float progress = 0.0;
uniform float dim = 0.62;
uniform float blur_px = 2.5;

void fragment() {
	vec2 p = UV - vec2(0.5);
	// Угол от верха по часовой (ось y экрана смотрит вниз): 0..1
	float t = fract(atan(p.x, -p.y) / 6.2831853 + 1.0);
	if (t < progress) {
		discard;
	}
	vec2 d = SCREEN_PIXEL_SIZE * blur_px;
	vec3 c = texture(screen_tex, SCREEN_UV).rgb * 4.0;
	c += texture(screen_tex, SCREEN_UV + vec2(d.x, 0.0)).rgb * 2.0;
	c += texture(screen_tex, SCREEN_UV - vec2(d.x, 0.0)).rgb * 2.0;
	c += texture(screen_tex, SCREEN_UV + vec2(0.0, d.y)).rgb * 2.0;
	c += texture(screen_tex, SCREEN_UV - vec2(0.0, d.y)).rgb * 2.0;
	c += texture(screen_tex, SCREEN_UV + d).rgb;
	c += texture(screen_tex, SCREEN_UV - d).rgb;
	c += texture(screen_tex, SCREEN_UV + vec2(d.x, -d.y)).rgb;
	c += texture(screen_tex, SCREEN_UV + vec2(-d.x, d.y)).rgb;
	c /= 16.0;
	// ТЗ 19.12.2026 (второй заход): широкое второе кольцо размытия снято — оно
	// съедало рисунок значка. Размытие узкое (blur_px 1), зато невыполненный
	// сектор темнее (dim 0.50) и чуть контрастнее: тени уходят глубже светов
	c = mix(c, c * c * (3.0 - 2.0 * c), 0.5);
	COLOR = vec4(c * (1.0 - dim), 1.0);
}
