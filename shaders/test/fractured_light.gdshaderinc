#include "res://shaders/test/terrain_shadows.gdshaderinc"

// The night cycle reuses the directional source for moonlight.
float fault_daylight() {
	return smoothstep(-0.065, 0.24, fault_sun.y) * smoothstep(0.16, 0.48, atmosphere.r);
}

float fault_sunlight(float depth_m, float cover) {
	return distant_sunlight(depth_m, 0.62 * fault_daylight() * cover);
}

// Blender transfer in linear light: sky, reflected sand, opposite rock,
// unobstructed solid angle. Evaluate the changing palette once per vertex.
vec4 fault_light(vec4 transfer, vec3 normal) {
	float day = fault_daylight();
	float facing = clamp(dot(normal.xz, fault_sun.xz), -1.0, 1.0);
	float bounce = transfer.g * (0.68 + 0.32 * max(-normal.y, 0.0))
			+ transfer.b * (0.84 + 0.50 * max(-facing, 0.0));
	vec3 sky = vec3(0.36, 0.61, 1.0) * transfer.r * mix(0.023, 0.34, day);
	vec3 rust = vec3(1.48, 0.365, 0.127) * bounce * day;
	return vec4(sky + rust, 0.10 + 0.90 * transfer.a);
}

// Apply the same loss of reflected light to undercuts and detached pieces.
// Use local metres in the fragment stage, even on long low-detail triangles.
vec3 fault_fill(vec4 light, float depth) {
	return light.rgb * exp(-0.082 * depth);
}
