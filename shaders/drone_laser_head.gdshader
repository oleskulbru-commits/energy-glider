shader_type spatial;
render_mode unshaded, blend_add, fog_disabled, cull_disabled, depth_draw_never, skip_vertex_transform;

#include "res://shaders/vfx_pixels.gdshaderinc"
#include "res://shaders/vfx_intensity.gdshaderinc"
varying flat vec2 sprite_size;
// End-on, the streak is foreshortened to a few pixels. Keep the point of
// contact visible against both the sunlit dunes and its own dust wake.
void vertex() {
	sprite_size = abs(VERTEX.xy) * 2.0;
	VERTEX = MODELVIEW_MATRIX[3].xyz + vec3(VERTEX.xy, 0.0);
}

void fragment() {
	vec2 p = abs(UV * 2.0 - 1.0);
	float r = length(p * vec2(2.45, 1.0));
	float arc = exp(-7.5 * r) + 0.16 * exp(-3.6 * r);
	float streak = exp(-p.x * 4.5 - p.y * 46.0);
	vec2 cell = vfx_uv(UV, sprite_size, VFX_FINE_TEXELS_PER_M) * 2.0 - 1.0;
	float spot = 1.0 - smoothstep(0.065, 0.19, length(cell * vec2(2.45, 1.0)));
	ALBEDO = vec3(5.6, 0.17, 0.028) * (arc + streak) * VFX_TRAIL
		+ vec3(6.0, 4.8, 3.9) * spot;
	ALPHA = (1.0 - smoothstep(0.75, 1.0, max(p.x, p.y))) * smoothstep(0.45, 2.1, -VERTEX.z);
}
