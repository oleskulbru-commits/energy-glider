// Scene-linear colours before the game camera's tone map. Feed this ramp
// heat, not opacity. A larger blast covers more ground at the same exposure.
const vec3 FIRE_EMBER = vec3(0.50, 0.041, 0.006);
const vec3 FIRE_ORANGE = vec3(1.12, 0.245, 0.026);
const vec3 FIRE_CORE = vec3(1.42, 0.755, 0.235);
const vec3 FIRE_FLASH = vec3(1.78, 1.17, 0.64);

vec3 fire_radiance(float heat) {
	vec3 body = mix(FIRE_EMBER, FIRE_ORANGE, smoothstep(0.0, 0.72, heat));
	return mix(body, FIRE_CORE, smoothstep(0.56, 1.0, heat));
}

// Extra headroom for explosions only. Lift the hot folds into bloom while
// keeping the cool edge, lingering fire and smoke at their usual exposure.
const float BLAST_GAIN = 2.1;

vec3 blast_radiance(float heat) {
	return fire_radiance(heat) * mix(1.0, BLAST_GAIN, clamp(heat, 0.0, 1.0));
}
