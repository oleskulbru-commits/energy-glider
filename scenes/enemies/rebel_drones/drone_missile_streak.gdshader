shader_type spatial;
render_mode blend_add, unshaded, cull_disabled, depth_draw_never;

#include "res://shaders/vfx_pixels.gdshaderinc"
#include "res://shaders/vfx_intensity.gdshaderinc"
varying flat vec2 streak_size;
uniform vec4 ColorParameter : source_color = vec4(0.45, 0.8, 1.6, 0.9);
uniform float GlowStrength = 3.0;
uniform vec2 SpeedXY = vec2(0.0, 1.0);
uniform sampler2D Base_Texture : repeat_enable, filter_nearest;
uniform sampler2D Streak_Mask : repeat_enable, filter_nearest;

void vertex() {
	// The drone engines use open cylinders. Follow the circumference and
	// the scaled length of each nozzle, keeping the texture scroll continuous.
	streak_size = vec2(TAU * length(VERTEX.xz), 2.0 * abs(VERTEX.y))
		* vec2(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz));
}

void fragment() {
	vec2 uv = vfx_uv(UV, streak_size, VFX_SOFT_TEXELS_PER_M);
	vec4 base_tex = texture(Base_Texture, uv + SpeedXY * TIME);
	vec4 mask_tex = texture(Streak_Mask, uv);
	vec3 energy = base_tex.rgb * mask_tex.rgb * ColorParameter.rgb * GlowStrength;
	float alpha = base_tex.a * mask_tex.a * ColorParameter.a;
	ALBEDO = energy;
	EMISSION = energy;
	ALPHA = alpha * VFX_TRAIL;
}
