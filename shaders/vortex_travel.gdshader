shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled, shadows_disabled;

uniform float seconds;
uniform float progress;
uniform float motion = 1.0;

float hash(float i) {
	return fract(sin(i * 73.15) * 1738.37);
}

// Layers of tapering grains expand from the vanishing point at different speeds.
float grains(vec2 ray, float lanes, float time, float seed) {
	float lane = (atan(ray.y, ray.x) / TAU + 0.5) * lanes;
	float id = floor(lane);
	float random = hash(id + seed);
	float across = abs(fract(lane) - 0.2 - 0.6 * random);
	float depth = fract(time * (0.6 + random * 0.7) + hash(id + 7.0 * seed));
	float radius = length(ray);
	float trail = radius - (0.055 + depth * depth * 1.7);
	float a = 1.0 - smoothstep(0.0, (0.04 + 0.17 * radius) * (0.4 + random), abs(trail));
	return a * a * (1.0 - smoothstep(0.0, 0.15, across)) * smoothstep(0.065, 0.28, radius);
}

void fragment() {
	vec2 ray = (SCREEN_UV - vec2(0.5, 0.44)) * vec2(VIEWPORT_SIZE.x / VIEWPORT_SIZE.y, 1.0) * 2.0;
	float t = seconds * motion;
	float r = length(ray);
	float a = atan(ray.y, ray.x);
	float turns = 8.0 * log(r + 0.08) - t * 7.0;
	float walls = 0.5 + 0.5 * sin(turns + sin(a * 5.0 + t) + 0.6 * sin(a * 13.0 - turns));
	float sparks = grains(ray, 172.0, t * 1.35, 17.0) + grains(ray, 296.0, t * 0.83, 4.0) * 0.5;
	float glow = smoothstep(0.57, 1.0, progress);
	vec2 dust_uv = vec2(a * 45.0, log(r + 0.05) * 135.0 - t * 190.0);
	float dust = hash(dot(floor(dust_uv), vec2(17.0, 39.0)));
	vec3 color = vec3(0.009, 0.004, 0.008) + vec3(0.10, 0.032, 0.005) * walls * smoothstep(0.1, 1.3, r);
	color += vec3(0.54, 0.24, 0.045) * pow(dust, 12.0) * walls * smoothstep(0.1, 1.0, r);
	color += vec3(1.45, 0.61, 0.085) * sparks;
	color += vec3(1.4, 0.62, 0.17) * (0.08 + glow * 1.8) * exp(-r * (8.0 - 5.0 * glow));
	ALBEDO = color;
}

