#include "res://shaders/test/terrain_shadows.gdshaderinc"

// Sky, reflected daylight and the low sun's directional bias. All colour
// mixing happens per vertex. The scanned textures keep their own sampling.
uniform mat3 badlands_light = mat3(vec3(0.1, 0.19, 0.32), vec3(1.0), vec3(0.0));
uniform vec3 badlands_minerals[6];
varying vec4 indirect;

// The fitted mesa footprints and recessed beds already carry sky access.
// Let open sand and plateau tops keep their daylight at every distance.
float badlands_sunlight(float depth_m, float cover) {
	float day = smoothstep(0.0, 0.85, badlands_light[1].r);
	return distant_sunlight(depth_m, 0.56 * day * cover);
}

vec3 mineral_bounce(vec4 weights, float shelter) {
	// Reflectance in linear light. Windward's buff sand is the base region.
	vec3 buff = badlands_minerals[0];
	vec3 rust = badlands_minerals[1];
	vec3 silt = badlands_minerals[2];
	vec3 steps = mix(badlands_minerals[3], badlands_minerals[5], shelter);
	vec3 cinder = badlands_minerals[4];
	return buff * (1.0 - dot(weights, vec4(1.0))) + rust * weights.x +
			silt * weights.y + steps * weights.z + cinder * weights.w;
}

vec4 rock_irradiance(vec4 baked, vec4 weights, vec3 n, float foot) {
	// Square-root encoded sky, sand, low horizon and open hemisphere.
	vec4 t = baked * baked;
	float shade = 1.0 - smoothstep(0.055, 0.54, t.r);
	float lip = 1.0 - smoothstep(-0.62, 0.15, n.y);
	float access = smoothstep(0.025, 0.89, t.a);
	float floor_light = t.g * (0.29 + 0.54 * lip) + 0.34 * t.b;
	vec3 reflected = mineral_bounce(weights, shade) * badlands_light[1]
			* (floor_light * (1.0 + dot(n, badlands_light[2])));
	vec3 sky = badlands_light[0] * t.r * (0.18 + 0.16 * max(0.0, n.y));
	float ambient = mix(0.26, 1.0, access) * (1.0 - 0.18 * shade);
	return vec4((sky + reflected) * (1.0 - 0.72 * foot), ambient * (1.0 - 0.46 * foot));
}
