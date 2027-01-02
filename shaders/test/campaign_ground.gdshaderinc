#include "res://shaders/test/dune_bed.gdshaderinc"

// Per ground tile only. World X of the join, outgoing and incoming
// BiomeStretch.Biome ids, then the seeded phase. Zero disables the crossing.
instance uniform vec4 crossing = vec4(0.0);
instance uniform float crossing_reach = 0.0;
uniform sampler2D drift_rock : source_color, repeat_enable, filter_nearest_mipmap;
uniform sampler2D drift_rock_surface : repeat_enable, filter_nearest_mipmap;
uniform sampler2D drift_gravel : source_color, repeat_enable, filter_nearest_mipmap;
uniform sampler2D drift_gravel_surface : repeat_enable, filter_nearest_mipmap;
uniform sampler2D drift_salt : source_color, repeat_enable, filter_nearest_mipmap;
uniform sampler2D drift_salt_surface : repeat_enable, filter_nearest_mipmap;

// Continue the neighbouring scans at their normal texel density. Only dry
// deposits travel across a join. Water, cliffs and chasms stay on their mesh.
void mineral_layer(int kind, vec2 texel, float patch, float height_m,
		inout vec3 base, inout vec3 relief, inout float roughness, inout float cavity) {
	if (kind == 0) {
		return;
	}
	vec4 scan;
	vec4 surface;
	if (kind == 1) {
		vec2 uv = texel / vec2(textureSize(drift_rock, 0));
		scan = texture(drift_rock, uv);
		surface = texture(drift_rock_surface, uv);
		// The sandstone scan has a narrow height range. Expose its raised
		// shelves in patches, with paler bedding through the high spots.
		float ridge = 2.3 * (scan.a - 0.5) + 0.18 * (surface.a - 0.88);
		float shelf = smoothstep(-0.10, 0.13, ridge);
		scan.rgb *= mix(vec3(0.89, 1.12, 1.21), vec3(1.52, 2.16, 2.39), shelf)
				* (0.32 + 0.77 * surface.a);
		patch += ridge - 0.09;
	} else if (kind == 2) {
		vec2 uv = texel / vec2(textureSize(drift_gravel, 0));
		scan = texture(drift_gravel, uv);
		surface = texture(drift_gravel_surface, uv);
		scan.rgb *= vec3(2.7, 1.13, 0.54) * (0.32 + 0.76 * surface.a);
		patch -= 0.08;
	} else if (kind == 3) {
		vec2 uv = texel / vec2(textureSize(drift_salt, 0));
		scan = texture(drift_salt, uv);
		surface = texture(drift_salt_surface, uv);
		scan.rgb = (scan.rgb * vec3(1.90, 1.97, 2.09) + vec3(0.125, 0.134, 0.145))
				* (0.58 + 0.49 * surface.a);
		patch -= clamp(0.054 * (height_m - 8.5), -0.14, 0.33);
	} else {
		vec2 uv = texel / vec2(textureSize(bedrock, 0));
		scan = texture(bedrock, uv);
		surface = texture(bedrock_surface, uv);
		scan.rgb *= vec3(0.66, 0.51, 0.49) * (0.42 + 0.69 * surface.a);
	}
	float cover = smoothstep(0.18, 0.80, patch + 0.52 * (scan.a - 0.5));
	base = mix(base, scan.rgb, cover);
	relief = mix(relief, vec3(surface.r - 0.5, 0.0, 0.5 - surface.g) * 1.8, cover);
	roughness = mix(roughness, surface.b, cover);
	cavity = mix(cavity, surface.a, cover);
}

void mineral_mix(vec3 pos, float distance_m, inout vec3 base, inout vec3 relief,
		inout float roughness, inout float cavity) {
	float west = crossing.x - pos.x;
	float density = float(textureSize(sand, 0).x) * sand_scale;
	vec2 cell = (floor(pos.xz * density) + 0.5) / density;
	vec2 wind = wind_coords(cell);
	float bank = textureLod(sand_noise, cell * 0.0023 + wind_offset, 0.0).r - 0.5;
	float wash = textureLod(sand_noise, wind * vec2(0.006, 0.021) + wind_offset, 0.0).r - 0.5;
	float grit = (textureLod(sand_noise, cell * 0.15 + wind_offset, 2.0).r - 0.5)
			* (1.0 - smoothstep(24.0, 95.0, distance_m));
	float bend = sin(cell.y * 0.026 + crossing.w + 2.0 * bank);
	// A meandering front breaks into wind-sorted islands. The warp is
	// bounded so the deposits are entirely gone one tile into Dunes.
	float warp = 43.0 * bend + 106.0 * bank + 161.0 * wash + 65.0 * grit;
	float next = smoothstep(-93.0, 93.0, west + clamp(warp, -142.0, 142.0));
	vec2 texel = vec2(pos.x, -pos.z) * density;
	float patch = 0.66 + 0.86 * wash + 0.32 * bank + 0.36 * grit;
	vec3 incoming = base;
	vec3 bump = relief;
	float grain = roughness;
	float ao = cavity;
	if (next < 1.0) {
		mineral_layer(int(crossing.y), texel, patch, pos.y, base, relief, roughness, cavity);
	}
	if (next > 0.0) {
		mineral_layer(int(crossing.z), texel, patch, pos.y, incoming, bump, grain, ao);
		base = mix(base, incoming, next);
		relief = mix(relief, bump, next);
		roughness = mix(roughness, grain, next);
		cavity = mix(cavity, ao, next);
	}
}

// The two builders need identical shading at the mesh boundary. As the
// native terrain becomes exposed, hand control back to its regular shader.
float crossing_weight(vec3 pos, vec3 n, float coverage) {
	if (crossing.x == 0.0) {
		return 0.0;
	}
	float d = abs(pos.x - crossing.x);
	float native = max(smoothstep(0.03, 0.84, coverage), 1.0 - smoothstep(0.55, 0.88, n.y));
	return (1.0 - smoothstep(12.0, 156.0, d) * native)
			* (1.0 - smoothstep(0.68 * crossing_reach, crossing_reach, d));
}

struct GroundSand {
	float distance_m;
	vec3 color;
	vec3 relief;
	float roughness;
	float cavity;
	float transition;
};

// Keep a copy of the sand below the biome-specific surface. At a crossing
// we can then lay down the next minerals without evaluating the dunes twice.
GroundSand ground_sand(vec3 pos, vec3 n, float distance_m, float coverage, float loose, vec4 banks) {
	float weight = crossing_weight(pos, n, coverage);
	if (weight > 0.0 && distance_m < 142.0) {
		banks = mix(banks, dune_banks(pos), weight);
	}
	vec3 color, bump;
	float grain, ao;
	dune_bed(pos, n, distance_m, banks, mix(loose, 1.0, weight), 1.0, color, bump, grain, ao);
	return GroundSand(distance_m, color, bump, grain, ao, weight);
}

GroundSand ground_sand(vec3 pos, vec3 n, float distance_m, float coverage, float loose) {
	return ground_sand(pos, n, distance_m, coverage, loose, vec4(0.0));
}

float apply_crossing(vec3 pos, GroundSand layer,
		inout vec3 base, inout vec3 detail, inout float roughness, inout float cavity) {
	float weight = layer.transition;
	if (weight > 0.0) {
		mineral_mix(pos, layer.distance_m, layer.color, layer.relief, layer.roughness, layer.cavity);
		base = mix(base, layer.color, weight);
		detail = mix(detail, layer.relief, weight);
		roughness = mix(roughness, layer.roughness, weight);
		cavity = mix(cavity, layer.cavity, weight);
	}
	return weight;
}
