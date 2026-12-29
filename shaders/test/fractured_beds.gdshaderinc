// Strata are measured in metres. The same folded beds run through the
// exposed rims, outcrops and collapsed blocks. Thin seams soften at distance.
vec3 fault_beds(vec3 p, float wear, float distance_m) {
	float h = p.y + dot(p.xz, vec2(0.041, -0.023))
			+ 1.23 * sin(dot(p.xz, vec2(0.029, 0.044))) + 0.26 * (wear - 0.5);
	// Vary the thickness along the strike, letting a bed pinch out
	// completely before the next one surfaces in the same cliff.
	float lens = sin(dot(p.xz, vec2(0.075, -0.04)) + h * 0.14);
	float depth = abs(fract((h + 2.3 + 1.95 * sin(h * 0.23) + 1.1 * lens) / 21.5) - 0.5);
	float pale = (1.0 - smoothstep(0.016, 0.088 + 0.032 * lens, depth))
			* smoothstep(-1.1, 0.20, lens + wear - 0.5);
	float rust = smoothstep(0.11, 0.29, depth) * (1.0 - smoothstep(0.36, 0.51, depth));
	// Keep the same iron red as the canyon walls. Only the narrow,
	// resistant beds catch a lighter streak of sandstone.
	vec3 layer = mix(vec3(1.12, 0.48, 0.29), vec3(0.82, 0.24, 0.15), rust);
	layer = mix(layer, vec3(1.38, 0.86, 0.54), pale);
	float seam = abs(fract(h * 0.37 + 0.08 * sin(h * 0.83)) - 0.5);
	float fine = 1.0 - smoothstep(36.0, 168.0, distance_m);
	layer *= 1.0 - 0.31 * (1.0 - smoothstep(0.014, 0.062, seam)) * fine;
	layer += vec3(0.22, 0.13, 0.08) * fine * (1.0 - smoothstep(0.0, 0.012, abs(depth - 0.14)));
	return layer;
}

// Carry the dark shale and red dust from the dune pavement across the rims.
vec3 fault_crust(vec3 scan, float oxide) {
	float value = dot(scan, vec3(0.30, 0.55, 0.15));
	return (0.034 + 0.78 * value) * mix(vec3(0.68, 0.32, 0.27), vec3(1.50, 0.62, 0.34), oxide);
}

// Fallen fragments expose the same rock as the wall they split from.
vec3 fault_wall(vec3 scan, float coverage, vec3 beds) {
	float value = dot(scan, vec3(0.30, 0.55, 0.15));
	return (0.064 * coverage + 1.13 * value) * beds;
}

// Murray Buttes. Thin tilted sandstone sheets terminate against heavier
// beds. Follow the same bedding planes across the cliff and its outcrops.
vec3 sandstone_sheets(vec3 cell, float wear, float distance_m) {
	float visibility = 1.0 - smoothstep(42.0, 146.0, distance_m);
	if (visibility <= 0.0) {
		return vec3(1.0);
	}
	float along = dot(cell.xz, vec2(0.74, -0.67));
	float h = cell.y + 0.084 * along + 0.14 * (wear - 0.5);
	float fold = sin(0.21 * along + 0.8 * h);
	float section = smoothstep(-0.60, 0.23, fold + 1.9 * (wear - 0.5));
	float cut = h + 0.39 * fold + 0.22 * sin(0.64 * h - 0.33 * cell.z);
	float seam = fract(cut * 1.63);
	float recess = smoothstep(0.46, 0.85, seam) * (1.0 - smoothstep(0.85, 1.0, seam));
	float lip = 1.0 - smoothstep(0.0, 0.24, seam);
	float fine = sin(cut * 31.0 + 0.48 * along) * (1.0 - smoothstep(15.0, 44.0, distance_m));
	vec3 tone = vec3(1.03, 0.98, 0.95) * (1.0 - 0.36 * recess + 0.28 * lip + 0.08 * fine);
	return mix(vec3(1.0), tone, visibility * section);
}
