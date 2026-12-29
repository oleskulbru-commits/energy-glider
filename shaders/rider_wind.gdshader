shader_type spatial;
render_mode cull_disabled;

// Same surface pass as the rest of the glider, including dust and suit damage.
#include "glider_sand.gdshaderinc"

uniform sampler2D wind_mask : filter_nearest, repeat_disable;
uniform vec3 airflow; // World space, scaled to full riding wind.
uniform vec3 bun_offset;
uniform float flutter;
uniform float phase;
uniform float lift;

void vertex() {
	ivec2 cell = ivec2(VERTEX_ID % 128, VERTEX_ID / 128);
	vec4 weights = texelFetch(wind_mask, cell, 0);
	if (weights.r + weights.g > 0.0) {
		mat3 to_local = transpose(mat3(MODEL_MATRIX));
		vec3 flow = to_local * airflow;
		vec3 up = to_local[1];
		if (fabric) {
			// Two staggered waves move around the hood, cuffs and open hem.
			float wave = sin(phase - 9.0 * weights.b - 5.0 * weights.a);
			float ripple = sin(phase * 1.77 + 15.0 * weights.b - 12.0 * weights.a);
			float fold = (0.68 * wave + 0.32 * ripple) * flutter;
			vec3 tail = flow * (0.034 + 0.009 * wave);
			tail += up * (lift + 0.021 * fold);
			vec3 across = cross(flow, up);
			tail += across * (0.011 * ripple);
			vec3 sleeve = flow * 0.006 + up * (lift * 0.22 + 0.005 * fold);
			sleeve += across * (0.005 * ripple);
			VERTEX += weights.r * tail + weights.g * sleeve;
		} else {
			// The bun moves as a mass. The loose locks have much softer tips.
			vec3 sway = to_local * bun_offset;
			float flick = sin(phase * 1.24 + 11.0 * weights.b);
			VERTEX += weights.r * sway;
			VERTEX += weights.g * (sway * 0.6 + flow * 0.017 + up * (0.007 * flutter * flick));
		}
	}
}
