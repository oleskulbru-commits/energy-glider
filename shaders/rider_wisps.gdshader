shader_type spatial;
render_mode cull_disabled;

#include "portrait_pixels.gdshaderinc"

uniform vec3 airflow;
uniform vec3 bun_offset;
uniform float flutter;
uniform float phase;
uniform bool portrait_finish = false;
varying vec2 rest_mm;

void vertex() {
	// Align the grain to the head's lip line before the wind displaces the tips.
	rest_mm = VERTEX.xy * 1000.0 - vec2(0.0, 1600.0 + MOUTH_MM);
	// UV.x is distance along the lock. Keep the root buried in the bun.
	float t = UV.x;
	mat3 to_local = transpose(mat3(MODEL_MATRIX));
	vec3 flow = to_local * airflow;
	float curl = sin(0.83 * phase - 5.0 * t + UV.y);
	float flick = 0.016 * curl + 0.006 * sin(1.31 * phase - 7.0 * t + UV.y);
	vec3 tip = flow * 0.042 + vec3(0.014 * curl, 0.063 + flick, 0.0) * flutter;
	VERTEX += to_local * bun_offset + tip * t * t;
}

void fragment() {
	ALBEDO = vec3(0.014, 0.007, 0.005) * (0.85 + 0.3 * UV.x);
	ROUGHNESS = 0.72;
	if (portrait_finish) {
		float detail = portrait_detail(rest_mm);
		float grain = portrait_grain(round(rest_mm / CELL_MM));
		ALBEDO *= 1.0 + (0.36 + 0.26 * grain) * detail;
	}
}
