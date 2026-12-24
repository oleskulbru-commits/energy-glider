#include "res://shaders/sand_scattering.gdshaderinc"
#include "res://shaders/sand_whirlwind.gdshaderinc"
#include "res://shaders/sand_tunnel.gdshaderinc"

uniform float cell_m;
uniform vec2 wind_dir;
uniform vec3 drift;
uniform float travel;
uniform float strength = 0.0;
uniform sampler2D ground : repeat_enable, filter_linear;

// A full gust holds the outer sand in its lane. At the core the funnel
// always wins. Weak or dissolving gusts surrender their sand sooner.
float contested_pull(float pull, float gust) {
	return mix(pull, smoothstep(0.42, 0.96, pull), gust);
}

// Finite segments in world space. Only existing grains and wisps scatter light.
uniform int beam_count = 0;
uniform vec4 beam_origins[8]; // xyz = start, w = reciprocal squared length
uniform vec4 beam_vectors[8]; // xyz = displacement, w = power (negative for drone sights)

vec3 laser_scatter(vec3 point, float grain) {
	float strongest = 0.0;
	float crimson = 0.0;
	for (int i = 0; i < beam_count; i++) {
		vec3 offset = point - beam_origins[i].xyz;
		vec4 line = beam_vectors[i];
		float along = clamp(dot(offset, line.xyz) * beam_origins[i].w, 0.0, 1.0);
		vec3 gap = offset - line.xyz * along;
		float d2 = dot(gap, gap);
		if (line.w < 0.0) {
			// Red scatter is strongest in the narrow centre of a crossing wisp.
			float edge = max(0.0, 1.0 - d2 * 0.39);
			crimson = max(crimson, -line.w * edge * edge / (1.0 + 5.0 * d2));
			continue;
		}
		// A narrow yellow-hot track inside the softer red light in a gust.
		float falloff = max(0.0, 1.0 - d2 * 0.94);
		float light = falloff * falloff / (1.0 + 8.0 * d2);
		strongest = max(strongest, light * line.w);
	}
	vec3 copper = vec3(1.0, 0.135 + 0.21 * strongest, 0.028) * strongest * mix(14.0, 3.8, grain);
	return copper + vec3(1.0, 0.036, 0.014) * crimson * mix(18.0, 4.0, grain);
}

float height_at(vec2 xz) {
	vec2 uv = (xz / cell_m + 0.5) / vec2(textureSize(ground, 0));
	return textureLod(ground, uv, 0.0).r;
}
