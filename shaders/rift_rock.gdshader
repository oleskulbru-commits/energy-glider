shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled;

uniform sampler2D lips : filter_nearest, repeat_disable;
uniform vec2 across;

void vertex() {
	// UV2 stores the bank index and its precomputed sandstone offset.
	vec4 edge = texelFetch(lips, ivec2(int(UV2.x), int(UV.x)), 0);
	VERTEX = edge.xyz;
	VERTEX.xz += across * UV2.y * edge.w;
	VERTEX.y -= (UV2.x >= 2.0 && edge.w <= 0.0) ? 43.0 : UV.y;
}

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
	// At distance keep the strata and black depths but skip the moving fine sand.
	float detail = 1.0 - smoothstep(145.0, 280.0, length(VERTEX));
	if (detail > 0.0 && UV.y < 16.0) {
		float fall = sqrt(UV.y + 0.15) * 0.45;
		float x = UV.x + 0.23 * sin(UV.y * 0.62 + UV.x) + 0.12 * stone;
		float source = rock_noise(vec2(x * 0.34, (TIME - fall) * 0.34));
		float sheet = smoothstep(0.49, 0.84, source + 0.18 * (stone - 0.5));
		float threads = rock_noise(vec2(x * 7.0, (fall - TIME) * 7.0));
		float sand = sheet * (0.5 + 0.48 * threads) * (1.0 - smoothstep(7.0, 29.0, UV.y));
		ALBEDO = mix(ALBEDO, vec3(0.91, 0.47, 0.19) * (0.66 + 0.4 * grain) * exp(-UV.y * 0.11), sand * detail);
	}
	// Lose all detail well before the closing triangles at 43 m.
	ALBEDO *= 1.0 - smoothstep(5.0, 16.0, UV.y);
}
