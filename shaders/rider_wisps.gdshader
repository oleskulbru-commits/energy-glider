shader_type spatial;
render_mode cull_disabled;

uniform vec3 airflow;
uniform vec3 bun_offset;
uniform float flutter;
uniform float phase;

void vertex() {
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
	// Offset the stepped riding highlight on each strand.
	float ring = floor(UV.x * 15.0 + 0.5);
	float glint = max(0.0, 1.0 - abs(ring - round(6.0 + UV.y)) * 0.25);
	ALBEDO = vec3(0.014, 0.007, 0.005) * (0.85 + 0.3 * UV.x) * (0.85 + 1.4 * glint);
	ROUGHNESS = 0.84 - 0.18 * glint;
}
