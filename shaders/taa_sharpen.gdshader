shader_type canvas_item;
render_mode unshaded, blend_disabled;

uniform sampler2D scene : hint_screen_texture, filter_nearest, repeat_disable;
#include "res://shaders/taa_sharpen.gdshaderinc"

void fragment() {
	vec3 center = textureLod(scene, SCREEN_UV, 0.0).rgb;
	COLOR = vec4(sharpen_scene(SCREEN_UV, SCREEN_PIXEL_SIZE, center), 1.0);
}
