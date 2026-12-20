shader_type canvas_item;
uniform sampler2D scene : hint_screen_texture, filter_linear_mipmap, repeat_disable;
uniform float fade = 0.0;
void fragment() {
	vec3 blurred = textureLod(scene, SCREEN_UV, 2.4 * fade).rgb;
	COLOR = vec4(mix(blurred, vec3(0.015, 0.027, 0.06), fade * 0.72), 1.0);
}
