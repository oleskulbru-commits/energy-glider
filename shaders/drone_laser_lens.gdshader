shader_type spatial;
render_mode unshaded, blend_add, fog_disabled, cull_disabled, depth_draw_never, skip_vertex_transform;

#include "res://shaders/vfx_pixels.gdshaderinc"
varying flat float diameter_m;
instance uniform float heat = 0.0;
instance uniform float discharge = 0.0;
instance uniform float cooling = 0.0;
varying float fade;

void vertex() {
	vec3 eye = MODELVIEW_MATRIX[3].xyz;
	float pixel = -2.0 * eye.z / (VIEWPORT_SIZE.y * abs(PROJECTION_MATRIX[1][1]));
	float size = (2.4 + 2.2 * discharge) * clamp(pixel / 0.064, 1.0, 2.0);
	diameter_m = size;
	VERTEX = eye + vec3(VERTEX.xy * size, 0.0);
	fade = smoothstep(0.9, 2.4, -eye.z);
}

void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	float r = length(p);
	vec3 red = mix(vec3(1.0, 0.014, 0.004), vec3(1.0, 0.20, 0.013), cooling);
	vec3 white = vec3(1.0, 0.89, 0.78);
	float cell_r = length(vfx_offset(p, vec2(0.5 * diameter_m)));
	float aperture = 1.0 - smoothstep(0.05, 0.15, cell_r);
	float rim = 1.0 - smoothstep(0.015, 0.048, abs(cell_r - 0.165));
	float streak = exp(-abs(p.y) * 72.0 - abs(p.x) * 3.9);
	ALBEDO = red * heat * (3.4 * exp(-r * 5.8) + 1.8 * rim + streak);
	ALBEDO += vec3(1.0, 0.33, 0.056) * aperture * heat * heat * 3.4;
	ALBEDO += discharge * (white * (aperture * 6.0 + streak * 4.0) + red * 4.0 * exp(-r * 4.7));
	ALPHA = fade * (1.0 - smoothstep(0.68, 1.0, r));
}
