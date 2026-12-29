#include "res://shaders/texel_density.gdshaderinc"

// Canyon Sandstone Rock and Layered Rock Cliff. Each scan has one sRGB
// albedo + height map and one linear normal XY + roughness + AO map.
uniform sampler2D crust_color : source_color, repeat_enable, filter_nearest_mipmap;
uniform sampler2D crust : repeat_enable, filter_nearest_mipmap;
uniform sampler2D bedding_color : source_color, repeat_enable, filter_nearest_mipmap;
uniform sampler2D bedding : repeat_enable, filter_nearest_mipmap;
uniform float texels_per_metre = WORLD_TEXELS_PER_M;
// Enabled by the eight-tower combat course on both terrain and rock batches.
uniform bool continuous_beds = false;
uniform vec2 mineral_phase = vec2(0.0);

// Matches badlands_cliff_beds.gd. The bed heights are in world metres, so
// a seam crosses intervening terrain and resumes on the next outcrop.
float bed_height(vec3 p) {
	return p.y + 3.6 * sin(p.x * 0.014 + p.z * 0.010)
			+ 2.4 * sin(p.z * 0.017 - p.x * 0.016) + 0.69 * sin(p.z * 0.060 + p.x * 0.049);
}

// Broad mineral changes across a valley. Ground, loose rock and cliffs all
// sample the same coordinates, independent of chunk boundaries and LOD.
float mineral_field(vec2 p) {
	return 0.5 + 0.29 * sin(dot(p, vec2(0.0052, 0.0081)) + mineral_phase.x)
			+ 0.21 * sin(dot(p, vec2(-0.013, 0.0062)) + mineral_phase.y);
}

vec3 sand_minerals(float wash) {
	// Iron-rich sand grades into golden ochre and pale wind-scoured silt.
	vec3 tint = mix(vec3(1.14, 0.98, 1.08), vec3(1.50, 1.97, 2.08), smoothstep(0.01, 0.59, wash));
	return mix(tint, vec3(1.67, 2.81, 4.61), smoothstep(0.56, 1.02, wash));
}

vec3 mineral_beds(vec3 rock, float mineral, float height, float basalt) {
	// Lower shale gives way to iron oxide, with pale, intermittent deposits
	// higher up. The thickness changes across the valley instead of repeating.
	float shale = 1.0 - smoothstep(3.0, 15.0, height - 10.0 * mineral);
	// A second dark exposure pinches out below the second ledge.
	float lens = 1.0 - smoothstep(0.4, 1.6 + 3.8 * mineral, abs(height - 31.0));
	shale = max(shale, 0.90 * lens * smoothstep(0.27, 0.86, mineral));
	float pale = smoothstep(44.0, 69.0, height + 23.0 * mineral);
	vec3 oxide = mix(vec3(0.98, 0.38, 0.68), vec3(1.19, 0.76, 0.70), mineral);
	vec3 tint = mix(oxide, vec3(1.47, 2.24, 3.05), pale * (0.41 + 0.59 * mineral));
	tint = mix(tint, vec3(0.28, 0.69, 1.92), max(shale, basalt));
	return rock * tint;
}

struct Sandstone {
	vec3 albedo;
	vec3 relief;
	float roughness;
	float erosion;
};

vec3 rock_weights(vec3 axis) {
	vec3 w = axis * axis;
	w *= w;
	return w / dot(w, vec3(1.0));
}

float sandstone_detail(float distance_m) {
	return 1.0 - smoothstep(45.0, 160.0, distance_m);
}

// Expose only the high parts of the sandstone through windblown sand.
// This scan's middle 80% spans 0.47-0.53, with pits in the AO channel.
// Sample continuous world UVs so mip selection stays stable at grazing angles.
void sandstone_pavement(vec2 position, float exposure, float strength, vec3 tint,
		inout vec3 base, inout vec3 detail, inout float roughness, inout float cavity) {
	vec2 uv = position * texels_per_metre / vec2(textureSize(crust, 0));
	vec4 slab = texture(crust_color, uv);
	vec4 surface = texture(crust, uv);
	float height = 2.3 * (slab.a - 0.50) + 0.18 * (surface.a - 0.88);
	float edge = exposure + height;
	float cover = strength * smoothstep(-0.075, 0.10, edge);
	vec3 relief = vec3(surface.r - 0.5, 0.0, 0.5 - surface.g) * 2.0;
	float seam = clamp(2.2 * (0.9 - surface.a) + 0.54 * length(relief), 0.0, 1.0);
	vec3 stone = slab.rgb * tint * (1.0 - 0.64 * seam);
	stone *= mix(0.80, 1.36, smoothstep(-0.10, 0.13, height));
	// Dark grains lodged in the shallow recess along the sand line.
	float lip = (1.0 - smoothstep(0.0, 0.042, abs(edge + 0.017))) * strength;
	base = mix(base, stone, cover) * (1.0 - 0.25 * lip);
	detail = mix(detail, relief, cover);
	roughness = mix(roughness, surface.b, cover);
	cavity = mix(cavity, 1.0, cover);
}

Sandstone sample_sandstone(vec3 location, vec3 weights, float weathering, float basalt, float near_detail) {
	// Project in metres, independent of instance size and chunk boundaries.
	vec3 p = location * (texels_per_metre / float(textureSize(crust, 0).x));
	vec3 q = p + vec3(0.83, 0.71, -0.57) * weathering;
	vec4 rock = texture(crust_color, q.xz);
	vec4 surface = texture(crust, q.xz);
	// The scans' tangent Y points towards decreasing V.
	vec3 relief = vec3(2.0 * surface.r - 1.0, 0.0, 1.0 - 2.0 * surface.g);
	float wall = weights.x + weights.z;
	// Flats and gravel patches only need the two top samples.
	if (wall > 0.002) {
		vec2 uv_x = vec2(q.z, -q.y) + vec2(0.37, 0.16);
		vec2 uv_z = vec2(q.x, -q.y) + vec2(0.12, 0.57);
		rock = texture(crust_color, uv_x) * weights.x
				+ rock * weights.y + texture(crust_color, uv_z) * weights.z;
		vec4 cx = texture(crust, uv_x);
		vec4 cz = texture(crust, uv_z);
		surface = cx * weights.x + surface * weights.y + cz * weights.z;
		vec2 nx = cx.rg * 2.0 - 1.0;
		vec2 nz = cz.rg * 2.0 - 1.0;
		relief = weights.x * vec3(0.0, nx.y, nx.x) + weights.y * relief + weights.z * vec3(nz, 0.0);
	}

	vec3 rust = rock.rgb * vec3(1.05, 1.14, 1.03) * clamp(1.0 + 2.3 * (rock.a - 0.5), 0.63, 1.28);
	float elevation = continuous_beds ? bed_height(location) : 0.0;
	float cliff = wall * (1.0 - basalt);
	if (cliff > 0.002) {
		// The cliff scan runs vertically. Turn its U axis up the wall so the
		// beds wrap around corners at the same elevation, even on separate pieces.
		float h = p.y + dot(p.xz, vec2(0.026, 0.018)) + 0.14 * sin(p.x * 0.51 + p.z * 0.29)
				+ 0.037 * sin(p.x * 1.06 - p.z * 1.18);
		vec2 bed_x = vec2(h, p.z + 0.11 * p.y);
		vec2 bed_z = vec2(h, p.x + 0.11 * p.y);
		float along_x = weights.z / wall;
		vec4 bed = mix(texture(bedding_color, bed_x), texture(bedding_color, bed_z), along_x);
		vec4 bx = texture(bedding, bed_x);
		vec4 bz = texture(bedding, bed_z);
		vec4 strata = mix(bx, bz, along_x);
		vec3 ledges = vec3((1.0 - 2.0 * bz.g) * along_x, 2.0 * strata.r - 1.0,
				(1.0 - 2.0 * bx.g) * (1.0 - along_x));

		// Let the sandstone show through the brightest slabs and keep the
		// cliff's darker seams in the recesses. On distant mesas, emphasize
		// broader mineral bands instead of repeating each individual slab.
		float band = sin(2.35 * h + 0.75 * p.z - 0.64 * p.x);
		float wear = 0.09 * band + 0.07 * sin(1.4 * p.z + 1.28 * p.x - 0.67 * h);
		float exposed = smoothstep(-0.14, 0.16, wear + 2.5 * (0.50 - rock.a) + 0.56 * (0.50 - bed.a));
		float strength = cliff * mix(0.40, 1.0, near_detail);
		float layer = strength * mix(0.22, 0.71, exposed);
		vec3 sediment = bed.rgb * vec3(3.78, 1.65, 0.77) / (0.72 + 5.6 * bed.r);
		rust = mix(rust, sediment, layer);
		float oxide = 0.58 * band + 0.42 * sin(5.17 * h + 0.72 * band);
		rust *= 1.0 + cliff * mix(0.31, 0.09, near_detail) * oxide;
		if (continuous_beds) {
			float level = round(elevation / 18.0);
			float offset = elevation - 18.0 * level - 2.4 * sin(1.65 * level);
			float chipped = offset + 0.68 * (rock.a - 0.5) + 0.32 * (bed.a - 0.5);
			float cap = 1.0 - smoothstep(0.42, 1.12, abs(chipped + 0.44));
			float seam = 1.0 - smoothstep(0.14, 0.67, abs(chipped + 1.85));
			float soft = 1.0 - smoothstep(0.4, 3.8, abs(chipped + 3.4));
			// Thin angled beds terminate against the harder horizontal ledges.
			// Project in world space so stone and the fitted mesh share a cut.
			float strike = dot(location.xz, vec2(0.61, -0.79));
			float shear = sin(0.053 * strike + 0.19 * level);
			float slip = elevation + 0.23 * shear * offset + 0.19 * sin(strike * 0.44);
			float lines = sin(5.73 * slip + 1.7 * bed.a) * near_detail * (1.0 - cap);
			vec3 beds = vec3(0.48, 1.02, 1.17) * cap - vec3(0.33, 0.41, 0.42) * seam
					- vec3(0.08, 0.16, 0.19) * soft + 0.14 * lines;
			float lamina = sin(1.46 * elevation + 1.3 * rock.a + 0.4 * band);
			float iron = sin(0.58 * elevation + 0.46 * lamina);
			beds += 0.062 * lamina + vec3(0.066, 0.134, 0.147) * iron;
			// A chipped edge catches light next to the joint. Vary which
			// seams survive and fade the fine relief before it can shimmer.
			float split = sin(0.31 * strike + 0.067 * elevation + 1.5 * shear)
					+ 0.46 * sin(0.19 * location.z - 0.18 * location.x - 0.12 * elevation)
					+ 0.18 * (bed.a - 0.5);
			float groove = 1.0 - smoothstep(0.018, 0.095, abs(split));
			float edge = 1.0 - smoothstep(0.02, 0.084, abs(split - 0.115));
			float fracture = smoothstep(-0.25, 0.45, lamina * 0.38 + shear) * near_detail;
			beds += (0.19 * edge - 0.60 * groove) * fracture;
			ledges.y += 0.34 * lines;
			ledges.xz += vec2(0.61, -0.79) * (groove - edge) * fracture * 0.48;
			rust *= 1.0 + cliff * beds * (0.85 + 0.15 * band);
		}
		surface.ba = mix(surface.ba, strata.ba, layer);
		relief = relief * (1.0 - 0.48 * layer) + ledges * (0.68 * strength);
	}

	Sandstone stone;
	stone.albedo = rust * (0.14 + 1.03 * surface.a);
	if (continuous_beds) {
		float height = elevation + 4.0 * (rock.a - 0.5);
		stone.albedo = mineral_beds(stone.albedo, mineral_field(location.xz), height, basalt);
	} else {
		stone.albedo *= mix(vec3(1.0), vec3(0.43, 0.72, 0.95), basalt);
	}
	stone.relief = relief;
	stone.roughness = surface.b - 0.12 * basalt;
	stone.erosion = clamp(0.50 + 3.5 * (0.50 - rock.a) + 0.65 * (0.84 - surface.a), 0.0, 1.0);
	return stone;
}
