shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never;

#include "res://shaders/fire_light.gdshaderinc"
#include "res://shaders/vfx_intensity.gdshaderinc"
#include "res://shaders/vfx_pixels.gdshaderinc"

uniform sampler2D fire_tex : filter_nearest, repeat_disable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform float proximity_fade_distance = 1.0;
uniform float fire_white_point : hint_range(0.1, 1.0) = 1.0;
varying flat vec2 size_m;

void vertex() {
	float c = cos(INSTANCE_CUSTOM.x);
	float s = sin(INSTANCE_CUSTOM.x);
	vec2 scale = vec2(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz));
	MODELVIEW_MATRIX[0] = vec4(c, -s, 0.0, 0.0) * scale.x;
	MODELVIEW_MATRIX[1] = vec4(s, c, 0.0, 0.0) * scale.y;
	MODELVIEW_MATRIX[2] = vec4(0.0, 0.0, 1.0, 0.0);
	size_m = 2.0 * abs(VERTEX.xy) * scale;
}

void fragment() {
	// Both fire masks have opaque black backgrounds. Move their coverage
	// into alpha so dozens of overlapping puffs still have one hot core.
	float mask = texture(fire_tex, vfx_uv(UV, size_m, VFX_SOFT_TEXELS_PER_M)).r;
	float heat = min(mask / fire_white_point, 1.0) * mix(0.60, 1.0, COLOR.a);
	ALBEDO = fire_radiance(heat) * min(COLOR.rgb, vec3(1.0));
	float depth = textureLod(depth_tex, SCREEN_UV, 0.0).r;
	#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	depth = depth * 2.0 - 1.0;
	#endif
	vec4 surface = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	float gap = VERTEX.z - surface.z / max(surface.w, 0.00001);
	ALPHA = smoothstep(0.09, 0.94, mask) * COLOR.a * smoothstep(0.0, proximity_fade_distance, gap) * VFX_TRAIL;
}
