shader_type spatial;
render_mode unshaded, cull_disabled;

uniform float seconds;
uniform float speed;
varying vec3 tint;
void vertex() {
	vec4 seed = INSTANCE_CUSTOM;
	float t = max(0.0, seconds - 0.32 * seed.x);
	float theta = t * (seed.z * 20.0 - 9.0);
	mat2 tumble = mat2(vec2(cos(theta), sin(theta)), vec2(-sin(theta), cos(theta)));
	VERTEX.xy = tumble * VERTEX.xy;
	NORMAL.xy = tumble * NORMAL.xy;
	VERTEX *= smoothstep(0.0, 0.1, t) * (1.0 - smoothstep(1.65, 2.69, t));
	// Per-instance scale affects the stones, never their gravity or drift.
	vec3 direction = vec3(seed.w * 7.0 - 3.5, seed.z * 5.0 - 6.1,
			-(0.30 + 0.85 * seed.y) * speed - 0.9);
	vec3 fall = direction * t - vec3(0.0, 8.9 * t * t, 0.0);
	VERTEX += fall / length(MODEL_MATRIX[0].xyz);
	tint = mix(vec3(0.04, 0.015, 0.009), vec3(0.54, 0.24, 0.094), seed.y);
	tint *= 0.27 + 0.73 * max(0.0, NORMAL.y);
	tint *= 1.0 - 0.86 * smoothstep(0.72, 2.12, t);
}
void fragment() {
	ALBEDO = tint;
}
