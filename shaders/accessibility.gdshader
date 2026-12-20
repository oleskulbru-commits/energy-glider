shader_type canvas_item;
uniform sampler2D screen : hint_screen_texture, filter_nearest, repeat_disable;
uniform int mode;

void fragment() {
	vec3 c = textureLod(screen, SCREEN_UV, 0.0).rgb;
	// Shift contrast from the affected channel into the remaining pair.
	if (mode == 1) {
		c.gb += vec2(-0.20, 0.36) * (c.r - c.g);
	} else if (mode == 2) {
		c.rb += vec2(-0.22, 0.38) * (c.g - c.r);
	} else if (mode == 3) {
		c.rg += vec2(0.34, -0.22) * (c.b - c.g);
	}
	COLOR = vec4(clamp(c, vec3(0.0), vec3(1.0)), 1.0);
}
