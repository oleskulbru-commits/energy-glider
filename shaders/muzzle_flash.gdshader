shader_type spatial;
render_mode blend_add, unshaded, cull_disabled, depth_draw_never;

#include "res://shaders/vfx_pixels.gdshaderinc"
#include "res://shaders/vfx_intensity.gdshaderinc"
uniform sampler2D flash_tex : source_color, filter_nearest, repeat_disable;
uniform vec4 tint : source_color = vec4(1.0);
uniform bool particle_color = true;
uniform float emission_energy = 0.0;
varying flat vec2 size_m;

void vertex() {
	// Both the crossed planes and the cone have a two-metre UV footprint.
	size_m = 2.0 * vec2(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz));
	// Match the gun's sRGB particle ramp. The laser uses a fixed tint.
	if (!particle_color) {
		COLOR = vec4(1.0);
	} else if (!OUTPUT_IS_SRGB) {
		COLOR.rgb = mix(pow((COLOR.rgb + 0.055) / 1.055, vec3(2.4)),
				COLOR.rgb / 12.92, lessThan(COLOR.rgb, vec3(0.04045)));
	}
}

void fragment() {
	vec2 uv = vfx_uv(UV, size_m, VFX_SOFT_TEXELS_PER_M);
	vec4 flash = texture(flash_tex, uv) * COLOR * tint;
	ALBEDO = flash.rgb;
	EMISSION = tint.rgb * emission_energy;
	ALPHA = flash.a * VFX_DISCHARGE;
}
