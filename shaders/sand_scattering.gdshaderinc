#include "res://shaders/sand_pixels.gdshaderinc"

// Lighting and depth falloff are shared by suspended sand and kicked-up dust.
uniform float sand_opacity : hint_range(0.0, 1.0) = 0.70;
uniform sampler2D depth_tex : hint_depth_texture, repeat_disable, filter_nearest;

// Linear albedos. Wind carries copper grains (#D98955) and peach fines
// (#E8B18A). Local bursts override the ochre and dust per emitter.
const vec3 WIND_GRAIN = vec3(0.6939, 0.2502, 0.0908);
const vec3 WIND_DUST = vec3(0.8070, 0.4397, 0.2542);
instance uniform vec3 sand_soil = vec3(0.7305, 0.3095, 0.1384);
instance uniform vec3 sand_fines = vec3(0.8070, 0.4397, 0.2542);
// Independent of the boost/landing profiles. Only the salt course sets this.
instance uniform float salt_fraction = 0.0;
const vec3 SALT_GRAIN = vec3(0.69, 0.625, 0.55);
const vec3 SALT_DUST = vec3(0.91, 0.885, 0.84);

// Sample ambient light reflected by the dunes. Two-sided wind ribbons and
// camera-facing particles must agree even when their face winding differs.
vec3 sand_ambient_normal(mat4 view_matrix) {
	return -view_matrix[1].xyz;
}

vec3 sand_grain(float shade) {
	return mix(WIND_GRAIN, SALT_GRAIN, salt_fraction) * mix(0.55, 1.45, shade);
}

// Evaluate once per vertex. A stable permutation of 20 slots gives four
// dark grains, eleven midtones and five pale wisps, even in a dense boost.
vec3 spray_tint(int id, float age) {
	int slot = (id * 7 + 3) % 20;
	vec3 tint = mix(sand_soil, SALT_GRAIN, salt_fraction);
	vec3 fines = mix(sand_fines, SALT_DUST, salt_fraction);
	if (slot < 4) {
		tint *= mix(vec3(0.70, 0.50, 0.44), vec3(0.56), salt_fraction);
	}
	if (slot >= 15) {
		return fines;
	}
	// The coarsest material drops out first as the suspended dust spreads.
	return mix(tint, fines, smoothstep(0.12, 0.82, age));
}

vec4 sand_cloud_at(vec2 uv, vec3 tint) {
	float curl = sand_noise_at(uv);
	vec2 warped = uv * 2.1 + 0.066 * vec2(curl, -curl);
	float cloud = sand_noise_at(warped);
	float powder = sand_noise_at(warped * 5.0);
	float billow = smoothstep(0.35, 0.67, 0.48 * curl + 0.36 * cloud + 0.16 * powder);
	return vec4(tint * (0.69 + 0.62 * cloud), billow);
}

// Keep kicked-up billows independent of the sprite's pixel grid. Sample
// the broad layers at finer mips so large impacts retain crisp edges.
vec4 sand_cloud(vec2 offset, vec2 metres, vec3 tint) {
	vec2 uv = offset + metres * vec2(0.09, 0.125);
	float curl = textureLod(sand_noise, uv, 0.0).r;
	vec2 warped = uv * 2.1 + 0.066 * vec2(curl, -curl);
	float cloud = textureLod(sand_noise, warped, 1.0).r;
	float powder = sand_noise_at(warped * 2.5);
	float billow = smoothstep(0.35, 0.67, 0.56 * curl + 0.36 * cloud + 0.08 * powder);
	return vec4(tint * (0.69 + 0.62 * cloud), billow);
}

// Soften the intersection with the board, dune and nearby structures.
float soft_depth(vec2 uv, float view_z, mat4 inv_projection, float softness) {
	float depth = texture(depth_tex, uv).r;
	vec4 surface = inv_projection * vec4(uv * 2.0 - 1.0, depth, 1.0);
	float gap = view_z - surface.z / max(surface.w, 0.00001);
	return smoothstep(0.0, softness, gap) * smoothstep(0.6, 3.4, -view_z);
}

void light() {
	float backlight = pow(max(0.0, dot(-VIEW, LIGHT)), 5.0);
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * (0.44 + 0.44 * backlight) / PI;
}
