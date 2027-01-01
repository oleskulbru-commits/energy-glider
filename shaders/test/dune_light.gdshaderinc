// CUSTOM0 on the ground and INSTANCE_CUSTOM on shale hold the same
// broad slope, signed curvature and regional sand colour. Relight them
// per vertex so the nearest-filtered grains retain their original contrast.
uniform mat3 dune_light = mat3(0.0);
varying vec4 dune_fill;

vec4 dune_return(vec4 probe, float cover) {
	vec2 slope = probe.rg * 2.0 - 1.0;
	float bowl = probe.b * 2.0 - 1.0;
	float hollow = max(bowl, 0.0);
	float rim = max(-bowl, 0.0);
	float facing = dot(slope, dune_light[2].xz);
	float lee = smoothstep(0.01, 0.19, -facing);
	float sunward = smoothstep(0.0, 0.26, facing);
	float pale = mix(probe.a, 1.0, 0.72 * cover);
	vec3 pigment = mix(vec3(0.78, 0.19, 0.085), vec3(1.0, 0.52, 0.24), pale);
	// Warm light skims the lip and returns from the opposite bank.
	// The open sky is most visible on the sheltered face above a hollow.
	vec3 warm = dune_light[0] * pigment * (0.035 + 0.34 * rim + 0.14 * sunward + 0.075 * hollow);
	vec3 cool = dune_light[1] * lee * (0.21 - 0.15 * hollow);
	float shade = (0.43 * hollow + 0.27 * lee) * dune_light[0].r;
	return vec4(warm * (1.0 - 0.72 * lee) + cool, shade);
}
