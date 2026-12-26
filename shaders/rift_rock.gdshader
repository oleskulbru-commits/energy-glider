shader_type spatial;
render_mode unshaded, cull_disabled;

float rock_noise(vec2 p) {
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	vec2 cell = floor(p);
	vec4 seed = dot(cell, vec2(13.71, 47.27)) + vec4(0.0, 13.71, 47.27, 60.98);
	vec4 v = fract(sin(seed) * 4375.21);
	return mix(mix(v.x, v.y, f.x), mix(v.z, v.w, f.x), f.y);
}

void fragment() {
	float stone = rock_noise(UV * vec2(0.68, 0.23));
	float grain = rock_noise(UV * 12.0);
	float strata = UV.y + 0.42 * sin(UV.x * 0.32) + 0.17 * stone + 0.07 * grain;
	float layer = rock_noise(vec2(UV.x * 0.11, strata * 3.4));
	float crack = smoothstep(0.14, 0.24, stone);
	vec3 sandstone = mix(vec3(0.11, 0.035, 0.017), vec3(0.5, 0.21, 0.092), layer);
	sandstone *= (0.42 + stone * 0.62 + grain * 0.36) * (0.52 + 0.48 * crack);
	sandstone += vec3(0.3, 0.16, 0.065) * (1.0 - smoothstep(0.0, 0.6, UV.y));
	ALBEDO = mix(vec3(0.002, 0.0008, 0.001), sandstone, exp(-UV.y * 0.29));
}
