shader_type canvas_item;

#include "res://shaders/present_dither.gdshaderinc"

uniform bool dimmed = false;
uniform bool dither_sunset = false;
uniform sampler2D sunset : filter_nearest, repeat_disable;
uniform float live_mix : hint_range(0.0, 1.0) = 0.0;
void fragment() {
	vec4 tint = texture(TEXTURE, UV);
	if (live_mix > 0.0) {
		// Only the still is cropped. The live camera already fits the window.
		vec4 scene = texture(sunset, SCREEN_UV);
		if (dither_sunset) {
			scene.rgb = present_dither(scene.rgb, ivec2(FRAGCOORD.xy));
		}
		tint = mix(tint, scene, smoothstep(0.0, 1.0, live_mix));
	}
	COLOR = dimmed ? tint * vec4(0.43,0.45,0.53,1.0) : tint;
}
