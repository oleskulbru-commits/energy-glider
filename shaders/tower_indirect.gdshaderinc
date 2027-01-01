// Diffuse transfer stored at mesh corners, independent of the direct sun.
uniform vec3 tower_sky;
uniform vec3 tower_sand;
uniform vec3 tower_daylight;
uniform float tower_power;
// Linear ground colour and its weight against the original dune light.
// Shared by steel, solar panels, service bays and both radar meshes.
instance uniform vec4 tower_ground = vec4(0.0);

vec4 tower_indirect(vec4 encoded) {
	vec4 bounce = encoded * encoded;
	vec3 ground = mix(tower_sand, tower_daylight * tower_ground.rgb, tower_ground.a);
	vec3 light = tower_sky * bounce.r + ground * bounce.g;
	light += tower_power * (vec3(1.0, 0.42, 0.13) * bounce.b + vec3(0.08, 0.76, 1.0) * bounce.a);
	// Replace some of the environment fill on downward faces with ground light.
	// Recesses cut off from both the sky and ground stay dark.
	float access = clamp(0.12 + 0.95 * bounce.r + 0.48 * bounce.g, 0.12, 1.0);
	return vec4(light, access);
}
