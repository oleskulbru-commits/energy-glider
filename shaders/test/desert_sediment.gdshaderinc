// World metres on the dune texel grid. A scalloped crest and a shorter
// lee slope carry the fine sand normal in the local direction of travel.
float sand_crest(float along, float across, float bed, float trail, float hollow) {
	float curl = sin(0.79 * across + 0.33 * along + 2.8 * bed);
	float phase = 2.23 * along + 1.47 * curl + 1.95 * trail + 1.6 * hollow;
	return sin(phase + 0.62 * sin(phase));
}

// The smallest fragments are part of the surface. Randomise the centre,
// skew and size within each cell, keeping their edges on the dune texel grid.
vec3 fine_gravel(vec2 position, vec3 ground, float amount) {
	vec2 grid = position * 1.74;
	vec3 seed = fract(floor(grid).xyx * vec3(0.1031, 0.1137, 0.0973));
	seed += dot(seed, seed.yzx + 33.33);
	vec3 pick = fract((seed.xxy + seed.yzz) * seed.zyx);
	vec2 p = fract(grid) - 0.5 + 0.58 * (pick.xy - 0.5);
	p.x += (pick.y - 0.5) * p.y;
	float radius = 0.046 + 0.116 * pick.z * pick.z;
	float edge = max(abs(p.x) + 0.28 * abs(p.y), abs(p.y) * 1.33 + 0.22 * abs(p.x));
	float chip = 1.0 - smoothstep(radius * 0.68, radius, edge);
	float shade = 1.0 - smoothstep(radius, radius + 0.052, edge);
	float top = smoothstep(-radius, radius, p.y - p.x);
	vec3 stone = mix(vec3(0.046, 0.034, 0.028), vec3(0.34, 0.21, 0.13), top * (0.5 + pick.x));
	return mix(ground * (1.0 - 0.42 * shade * amount), stone, amount * chip);
}
