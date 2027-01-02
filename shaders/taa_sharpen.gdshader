shader_type canvas_item;
render_mode unshaded, blend_disabled;

uniform sampler2D scene : hint_screen_texture, filter_nearest, repeat_disable;
#include "res://shaders/taa_sharpen.gdshaderinc"
#include "res://shaders/flight_blur.gdshaderinc"

uniform bool sharpen = true;

void fragment() {
	vec3 center = textureLod(scene, SCREEN_UV, 0.0).rgb;
	if (sharpen) {
		center = sharpen_scene(SCREEN_UV, SCREEN_PIXEL_SIZE, center);
	}
	COLOR = vec4(blur_flight(SCREEN_UV, SCREEN_PIXEL_SIZE, center), 1.0);
}
