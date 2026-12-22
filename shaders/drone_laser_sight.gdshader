shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, skip_vertex_transform;

#include "res://shaders/sand_pixels.gdshaderinc"
instance uniform vec3 sand_flow = vec3(0.0);
instance uniform float power = 0.0;
instance uniform float flash = 0.0;

varying vec3 point;
varying float offset;
varying float pixel;

void vertex() {
	// The local Y axis spans exactly the segment sent to the sand shaders.
	point = MODEL_MATRIX[3].xyz + MODEL_MATRIX[1].xyz * VERTEX.y;
	vec3 eye = (VIEW_MATRIX * vec4(point, 1.0)).xyz;
	vec3 axis = MODELVIEW_MATRIX[1].xyz;
	vec3 side = cross(axis, eye);
	side /= max(length(side), 0.0001);
	pixel = max(0.0, -2.0 * eye.z / (VIEWPORT_SIZE.y * abs(PROJECTION_MATRIX[1][1])));
	offset = VERTEX.x * 1.45;
	VERTEX = eye + side * offset;
	point += mat3(INV_VIEW_MATRIX) * side * offset;
}

void fragment() {
	// Use the same downwind advection and gust map as AirborneSand.
	vec2 p = point.xz + point.y * vec2(0.68, -0.26) + offset * vec2(0.57, 2.1);
	float gust = sand_noise_at((point.xz - sand_flow.xy * 0.38) * 0.006);
	float cloud = sand_noise_at((p - sand_flow.xy * 0.52) * 0.037);
	float grit = sand_noise_at((p - sand_flow.xy * 0.68) * 0.103);
	float density = smoothstep(0.41, 0.66, 0.36 * gust + 0.51 * cloud + 0.13 * grit);
	density *= sand_flow.z;
	float r = abs(offset);
	float cell = abs(round(offset * VFX_TEXELS_PER_M)) / VFX_TEXELS_PER_M;
	float width = clamp(1.15 * pixel, 0.012, 0.14);
	// Preserve the thin sight line when its width falls below a sand texel.
	float core = (1.0 - smoothstep(0.0, width, cell)) * min(1.0, width * VFX_TEXELS_PER_M);
	float haze = exp(-r * (9.0 - 3.0 * density)) * (1.0 - smoothstep(0.42, 0.70, r));
	vec3 red = vec3(1.0, 0.028, 0.012);
	ALBEDO = red * power * (core * (0.068 + 1.28 * density) + haze * density * 0.58);
	ALBEDO += flash * (vec3(2.6, 1.6, 1.2) * core + red * 1.4 * haze);
	ALPHA = smoothstep(0.9, 3.5, -VERTEX.z);
}
