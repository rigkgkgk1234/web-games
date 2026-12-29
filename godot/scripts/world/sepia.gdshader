shader_type canvas_item;
// 지난 일을 떠올리는 장면의 빛바랜 색: 밝기는 두고 색만 갈색으로 85%, 그 위에 옅은 노랑을 절반 곱함

uniform sampler2D screen : hint_screen_texture, filter_nearest;

float lum(vec3 c) {
	return dot(c, vec3(0.3, 0.59, 0.11));
}

vec3 with_lum(vec3 c, float l) {
	c += l - lum(c);
	float lo = min(c.r, min(c.g, c.b));
	float hi = max(c.r, max(c.g, c.b));
	if (lo < 0.0) {
		c = l + (c - l) * l / (l - lo);
	}
	if (hi > 1.0) {
		c = l + (c - l) * (1.0 - l) / (hi - l);
	}
	return c;
}

void fragment() {
	vec3 c = texture(screen, SCREEN_UV).rgb;
	c = mix(c, with_lum(vec3(160.0, 120.0, 80.0) / 255.0, lum(c)), 0.85);
	COLOR = vec4(mix(c, c * vec3(255.0, 230.0, 190.0) / 255.0, 0.5), 1.0);
}
