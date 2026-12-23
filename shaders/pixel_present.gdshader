shader_type canvas_item;
render_mode unshaded;

#include "res://shaders/present_dither.gdshaderinc"

void fragment() {
	vec3 color = texture(TEXTURE, UV).rgb;
	COLOR = vec4(present_dither(color, ivec2(FRAGCOORD.xy)), 1.0);
}
