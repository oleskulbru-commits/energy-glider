shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, fog_disabled;

#include "res://shaders/vfx_pixels.gdshaderinc"
#include "res://shaders/vfx_intensity.gdshaderinc"

instance uniform float strength = 1.0;
varying flat vec2 diameter;

void vertex() {
	// Camera-facing contact glint. Keep the depth test against the wall and rider.
	diameter = vec2(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz));
	MODELVIEW_MATRIX[0] = vec4(diameter.x, 0.0, 0.0, 0.0);
	MODELVIEW_MATRIX[1] = vec4(0.0, diameter.y, 0.0, 0.0);
	MODELVIEW_MATRIX[2] = vec4(0.0, 0.0, 1.0, 0.0);
}

void fragment() {
	vec2 p = vfx_offset(UV - 0.5, diameter, VFX_FINE_TEXELS_PER_M) * 2.0;
	float r2 = dot(p, p);
	float halo = max(0.0, 1.0 - r2);
	float glint = max(0.0, 1.0 - abs(p.y) * 9.0 - abs(p.x) * 1.4);
	float core = max(0.0, 1.0 - r2 * 17.0);
	ALBEDO = vec3(1.0, 0.46, 0.11) * (0.55 * halo * halo * halo + glint)
			+ vec3(3.6, 3.2, 2.1) * core;
	ALPHA = strength * VFX_IMPACT;
}
