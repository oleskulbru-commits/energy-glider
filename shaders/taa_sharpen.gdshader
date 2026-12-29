shader_type canvas_item;
render_mode unshaded, blend_disabled;

uniform sampler2D scene : hint_screen_texture, filter_nearest, repeat_disable;

void fragment() {
	// Use one render pixel even when the HUD uses a different logical size.
	vec2 dx = vec2(SCREEN_PIXEL_SIZE.x, 0.0);
	vec2 dy = vec2(0.0, SCREEN_PIXEL_SIZE.y);
	vec3 center = textureLod(scene, SCREEN_UV, 0.0).rgb;
	vec3 neighbors = (
		textureLod(scene, SCREEN_UV + dx, 0.0).rgb +
		textureLod(scene, SCREEN_UV - dx, 0.0).rgb +
		textureLod(scene, SCREEN_UV + dy, 0.0).rgb +
		textureLod(scene, SCREEN_UV - dy, 0.0).rgb
	) * 0.25;
	// Limit each channel to six display levels around bright silhouettes.
	vec3 detail = clamp((center - neighbors) * 0.26, vec3(-0.024), vec3(0.024));
	COLOR = vec4(center + detail, 1.0);
}
