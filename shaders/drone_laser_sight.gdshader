shader_type spatial;
render_mode unshaded, blend_premul_alpha, fog_disabled, depth_draw_never, cull_disabled, skip_vertex_transform;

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
	// Cover the nearest pixel even between samples at the far end of the sight.
	float width = clamp(pixel, 0.012, 0.38);
	float core = 1.0 - smoothstep(width - 0.5 * pixel, min(width + 0.5 * pixel, 0.70), r);
	float haze = exp(-r * (9.0 - 3.0 * density)) * (1.0 - smoothstep(0.42, 0.70, r));
	// A tinted core reads against bright sky even in clear air. Only the
	// scattered glow and discharge add light without covering the background.
	float lit = smoothstep(0.0, 0.025, power);
	vec3 red = vec3(1.0, 0.028, 0.012);
	vec3 light = red * (core * (0.21 * lit + power) + power * density * (core * 1.28 + haze * 0.58));
	light += flash * (vec3(2.6, 1.6, 1.2) * core + red * 1.4 * haze);
	float fade = smoothstep(0.9, 3.5, -VERTEX.z);
	ALBEDO = light * fade;
	ALPHA = core * lit * fade;
}
