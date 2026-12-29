shader_type spatial;

#include "res://shaders/test/terrain_normals.gdshaderinc"
#include "res://shaders/test/desert_sediment.gdshaderinc"

#include "res://shaders/test/badlands_sandstone.gdshaderinc"

uniform sampler2D weathering : repeat_enable, filter_nearest;
uniform sampler2D sediment_mask : repeat_enable, filter_linear;
uniform sampler2D eroded_color : source_color, repeat_enable, filter_nearest_mipmap;
uniform sampler2D eroded_surface : repeat_enable, filter_nearest_mipmap;
uniform sampler2D scree_color : source_color, repeat_enable, filter_nearest_mipmap;
uniform sampler2D scree_surface : repeat_enable, filter_nearest_mipmap;

#include "res://shaders/test/campaign_ground.gdshaderinc"
uniform bool cliff_overlay = false;
uniform bool loose_rock = false;
uniform bool weathered = true;
// West distances of the three transitions. Zero keeps the short preview.
uniform vec3 region_edges;
uniform bool reverse_middle = false;
uniform bool distant_headlands = false;
instance uniform bool overhead_span = false;
uniform float exit_skyline_center;
uniform float entry_skyline_center = -256.0;

varying vec3 p;
varying vec3 surface_normal;
varying float local_y;

void vertex() {
	p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	surface_normal = MODEL_NORMAL_MATRIX * NORMAL;
	local_y = VERTEX.y * length(MODEL_MATRIX[1].xyz);
	// The camera and shadow passes must agree on the handoff. Two full
	// 256 m tiles are always resident, including when looking backwards.
	if (region_edges.x > 0.0 && !overhead_span) {
		vec2 eye = MAIN_CAM_INV_VIEW_MATRIX[3].xz;
		if (cliff_overlay) {
			// Retract the inset ledges into the walls before their tile retires.
			float distance_m = distance(eye, MODEL_MATRIX[3].xz);
			VERTEX *= 1.0 - smoothstep(325.0, 465.0, distance_m);
		} else {
			float range_m = distance(eye, p.xz);
			float mouth = min(abs(p.x - entry_skyline_center), abs(p.x - exit_skyline_center));
			float wings = 1.0 - smoothstep(1030.0, 1280.0, max(mouth, abs(p.z)));
			float end = max(p.x - entry_skyline_center, exit_skyline_center - p.x);
			float strip = (1.0 - smoothstep(512.0, 640.0, abs(p.z))) * (1.0 - smoothstep(1030.0, 1280.0, end));
			float coverage = max(wings, strip);
			float below = max(p.y + 80.0, 0.0);
			if (distant_headlands) {
				float visible = coverage * smoothstep(315.0, 410.0, range_m);
				visible *= 1.0 - smoothstep(1850.0, 2450.0, range_m);
				VERTEX.y -= (1.0 - visible) * below + 1.5;
			} else {
				// Match the coarse triangle before relinquishing the surface.
				float join = coverage * smoothstep(290.0, 430.0, range_m);
				VERTEX.y = mix(VERTEX.y, UV.x, join);
				VERTEX.y -= coverage * smoothstep(431.0, 486.0, range_m) * below;
			}
			// Keep the world-space strata level as the two grids converge.
			p.y = (MODEL_MATRIX * vec4(VERTEX, 1.0)).y;
		}
	}
	// Only the terrain carries the biome blend and gravel mask.
	if (cliff_overlay) {
		// MultiMesh stretches the unit face far more vertically than in
		// depth. Transform its smoothed normals with the inverse scale.
		mat3 axes = mat3(MODEL_MATRIX);
		vec3 scale_sq = vec3(dot(axes[0], axes[0]), dot(axes[1], axes[1]), dot(axes[2], axes[2]));
		surface_normal = normalize(axes * (NORMAL / scale_sq));
		COLOR = vec4(1.0, 0.0, 0.0, 1.0);
	}
}

// Rocky Sand appears in pockets on the banks. The scan's height channel
// favours exposed pebbles along the transition to the wind-rippled wash.
void add_gravel(float bank, inout vec3 base, inout vec3 detail, inout float roughness, inout float cavity) {
	vec2 uv = p.xz * texels_per_metre / vec2(textureSize(scree_color, 0));
	vec4 pebbles = texture(scree_color, uv);
	vec4 grains = texture(scree_surface, uv);
	float patch = texture(weathering, p.xz * 0.02).r;
	float amount = 0.85 * bank * smoothstep(0.31, 0.70, patch + (pebbles.a - 0.5) * 0.93);
	vec3 gravel = pebbles.rgb * vec3(2.7, 1.13, 0.54) * (0.32 + 0.76 * grains.a);
	base = mix(base, gravel, amount);
	detail = mix(detail, vec3(grains.r - 0.5, 0.0, 0.5 - grains.g) * 2.0, amount);
	roughness = mix(roughness, grains.b, amount);
	cavity = mix(cavity, 1.0, amount);
}

// Lighter, eroded rock breaks through at the ledges and upper rim.
// Use the 2:1 scan's actual dimensions on both walls and horizontal caps.
void eroded_beds(inout Sandstone stone, vec3 weights, float vein, float stain, float near_detail) {
	float chalk = 1.0 - smoothstep(0.45, 1.5, abs(vein - 32.0));
	chalk += 1.0 - smoothstep(1.7, 3.2, abs(vein - 69.0));
	float shelf = 1.0 - smoothstep(0.7, 3.2, abs(vein - 51.0 - 4.0 * stain));
	float worn = 0.61 * chalk + 0.42 * smoothstep(73.0, 110.0, vein) * smoothstep(0.30, 0.67, stain);
	worn += 0.45 * shelf * smoothstep(0.50, 0.72, stain);
	if (worn > 0.001) {
		vec2 scale = texels_per_metre / vec2(textureSize(eroded_color, 0));
		vec2 uv_x = vec2(p.z, -vein) * scale;
		vec2 uv_z = vec2(p.x, -vein) * scale;
		vec4 color = weights.x * texture(eroded_color, uv_x) + weights.z * texture(eroded_color, uv_z);
		vec4 sx = texture(eroded_surface, uv_x);
		vec4 sz = texture(eroded_surface, uv_z);
		vec4 surface = weights.x * sx + weights.z * sz;
		vec3 relief = vec3(weights.z * (sz.r - 0.5), surface.g - 0.5 * (weights.x + weights.z), weights.x * (sx.r - 0.5));
		if (weights.y > 0.002) {
			color += weights.y * texture(eroded_color, p.xz * scale);
			vec4 top = texture(eroded_surface, p.xz * scale);
			surface += weights.y * top;
			relief += weights.y * vec3(top.r - 0.5, 0.0, 0.5 - top.g);
		}
		float strength = clamp(worn * (0.47 + 0.68 * stain) * (0.76 + 0.40 * color.a), 0.0, 1.0);
		stone.albedo = mix(stone.albedo, color.rgb * vec3(2.42, 1.52, 0.98) * surface.a, strength);
		stone.roughness = mix(stone.roughness, surface.b, strength);
		stone.relief = mix(stone.relief, relief * 2.0, strength * near_detail);
	}
}

// Keep broad mineral bands visible when the fine scanned bedding fades.
// All heights are in world metres so layers cross chunk and mesh boundaries.
vec3 canyon_tint(float h, float vein, float stain, float steep, float near_detail) {
	vec3 color = mix(vec3(0.57, 0.57, 0.91), vec3(1.48, 1.08, 0.82), smoothstep(14.0, 34.0, vein));
	color = mix(color, vec3(2.0, 2.22, 2.05), smoothstep(62.0, 94.0, vein));
	// Keep the original pale ledge as a height cue. Above it, a thick
	// iron-rich bed gives way to lighter rock near the skyline.
	vec3 upper = mix(vec3(0.84, 0.55, 0.63), vec3(1.55, 1.49, 1.43), smoothstep(225.0, 360.0, vein));
	color = mix(color, upper, smoothstep(100.0, 154.0, vein));
	color *= 0.73 + 0.50 * stain;
	float seam = texture(weathering, vec2(h * 0.023, stain * 0.31 + max(h - 100.0, 0.0) * 0.003)).r;
	color *= mix(vec3(0.955, 0.735, 0.89), vec3(1.0, 0.94, 0.93), smoothstep(54.0, 93.0, vein));
	color *= mix(1.0, clamp(0.36 + 1.27 * seam, 0.65, 1.38), 0.94 - 0.64 * near_detail);
	if (weathered) {
		float runoff = texture(weathering, p.xz / 140.0 + vec2(0.0008, -0.0004) * p.y).r;
		float streak = smoothstep(0.50, 0.72, runoff) * steep * smoothstep(10.0, 34.0, p.y);
		color *= mix(vec3(1.0), vec3(0.51, 0.60, 0.70), streak);
	}
	return color;
}

// A single sample of the broadest noise spans 2.4 m. Interpolate the
// sediment mask between those samples on the sand texel grid. The colour,
// relief and grain maps stay nearest-filtered at their native density.
float deposit_mask(vec2 uv, float feather) {
	if (feather <= 0.001) {
		return texture(weathering, uv).r;
	}
	// The same noise texture has a second sampler just for these deposits.
	// Moving from the nearest texel centre to uv gives the original weights
	// on both axes with one bilinear lookup.
	vec2 size = vec2(textureSize(sediment_mask, 0));
	vec2 center = (floor(uv * size) + 0.5) / size;
	return texture(sediment_mask, mix(center, uv, feather)).r;
}

// Crossfade the deposits in the wash where the two streams meet.
float river_silt(vec2 across, float warp, float feather) {
	vec2 v = across * 0.029 + warp;
	float u = p.x * 0.0045;
	float join = smoothstep(-12.0, 12.0, abs(across.x) - abs(across.y));
	if (join == 0.0 || v.x == v.y) {
		return deposit_mask(vec2(u, v.x), feather);
	}
	if (join == 1.0) {
		return deposit_mask(vec2(u, v.y), feather);
	}
	float a = deposit_mask(vec2(u, v.x), feather);
	float b = deposit_mask(vec2(u, v.y), feather);
	return mix(a, b, join);
}

void fragment() {
	vec3 n = normalize(surface_normal);
	// Smoothed normals point straight up on top of a narrow fin. Its
	// steep side triangles still need exposed rock.
	vec3 face = mat3(INV_VIEW_MATRIX) * terrain_face(VERTEX, NORMAL);
	float steep = 1.0 - smoothstep(0.50, 0.86, abs(face.y));
	float up = n.y;
	// At the mouths, the upper cliffs emerge before the sand gives way
	// on the floor. Expose the rock behind their projecting ledges.
	float region = smoothstep(0.0, mix(1.0, 0.25, smoothstep(28.0, 90.0, p.y)), COLOR.r);
	if (!cliff_overlay) {
		n = normalize(mix(n, face, 0.35 * steep * region));
	}
	// Even with the lowest stain, n.y <= 0.62 gives the rock mask at least
	// 0.30, past its 0.29 cutoff. Above 26 m the drift cannot expose sand.
	bool solid_rock = cliff_overlay || (region >= 1.0 && (steep >= 1.0 || n.y <= 0.62));
	GroundSand layer = GroundSand(0.0, vec3(0.0), vec3(0.0), 1.0, 1.0, 0.0);
	if (!solid_rock || loose_rock || p.y < 26.0 || crossing.x != 0.0) {
		float loose = mix(1.0, 0.44 * (1.0 - steep), region);
		layer = ground_sand(p, n, length(VERTEX), COLOR.r, loose);
	}
	vec3 base = layer.color;
	vec3 detail = layer.relief;
	float roughness = layer.roughness;
	float ground_ao = layer.cavity;
	vec3 zones = vec3(0.0);
	if (region_edges.x > 0.0) {
		zones = smoothstep(region_edges - vec3(95.0), region_edges + vec3(135.0), vec3(-p.x));
	}

	if (region > 0.0) {
		float distance_m = distance(CAMERA_POSITION_WORLD, p);
		float near_detail = sandstone_detail(distance_m);
		bool riverbed = region_edges.x > 0.0 && !cliff_overlay && !loose_rock && p.y < 48.0;
		float floor_mix = riverbed ? region * smoothstep(0.72, 0.98, up)
				* (1.0 - smoothstep(28.0, 48.0, p.y)) : 0.0;
		float wash = weathered ? floor_mix * near_detail : 0.0;
		vec2 cell = (floor(p.xz * texels_per_metre) + 0.5) / texels_per_metre;
		vec2 bed = wash > 0.001 ? cell : p.xz;
		float stain = deposit_mask(bed / 310.0, wash);
		float high = smoothstep(17.0, 36.0, p.y);
		float rock = smoothstep(0.04, 0.29, 1.0 - n.y + 0.16 * (stain - 0.5));
		rock = cliff_overlay ? 1.0 : region * max(max(rock, steep), 0.78 * high);
		float silt = deposit_mask(bed * vec2(0.003, 0.016) + 0.23 * stain, wash);
		vec3 dust = mix(vec3(0.79, 1.02, 1.16), vec3(1.25, 1.92, 2.17), silt);
		base *= mix(vec3(1.0), dust * (0.77 + 0.42 * stain), region);

		float scour = 0.0;
		float gravel_bar = 0.0;
		if (floor_mix > 0.0) {
			vec2 across = vec2(p.z) - UV2;
			float flow = river_silt(across, 0.24 * stain + 0.043 * silt, wash);
			float pale = smoothstep(0.34, 0.73, flow);
			vec3 sediment = mix(vec3(0.78, 0.73, 0.70), vec3(1.26, 1.34, 1.41), pale);
			float bank_distance = min(abs(across.x), abs(across.y));
			float thread = 1.0 - smoothstep(18.0, 72.0, bank_distance);
			float strength = floor_mix * thread * (0.42 + 0.39 * silt);
			base *= mix(vec3(1.0), sediment, strength);
			scour = floor_mix * COLOR.g * smoothstep(0.24, 0.48, 0.82 - flow + 0.35 * (silt - 0.5));
			rock = max(rock, scour);

			// Broken bars follow both dry channels through the bends. Leave
			// more pale silt on the inside and coarse gravel along their edges.
			wash *= 1.0 - rock;
			if (wash > 0.001) {
				float hollow = texture(weathering, cell * 0.042).r - 0.5;
				float grit = texture(weathering, cell * sand_scale).r - 0.5;
				float bend = bank_distance + 2.2 * sin(0.083 * cell.x + 2.1 * silt) + 2.2 * hollow;
				float trail = sin(0.61 * bend + 0.072 * cell.x + 2.5 * flow);
				float bar = 0.61 * (0.5 - flow) + 0.67 * hollow + 0.14 * trail
						+ 0.22 * grit + 0.08 * (1.0 - thread);
				float crest = sand_crest(cell.x, bend, silt, trail, hollow);
				float drift = wash * (1.0 - smoothstep(-0.18, 0.08, bar));
				base *= 1.0 + drift * (vec3(0.04, 0.09, 0.11) + 0.27 * crest + 0.41 * grit);
				detail.x += 0.33 * crest * drift;
				sandstone_pavement(p.xz, bar - 0.065, wash, vec3(1.26, 1.47, 1.68),
						base, detail, roughness, ground_ao);
				gravel_bar = wash * smoothstep(-0.04, 0.13, bar) * (1.0 - smoothstep(0.14, 0.27, bar));
				float gravel = wash * smoothstep(-0.16, 0.10, bar) * (1.0 - smoothstep(13.0, 42.0, distance_m));
				if (gravel > 0.01) {
					base = fine_gravel(cell, base, gravel);
				}
			}
		}
		float bank = max(gravel_bar, COLOR.b * region * near_detail * smoothstep(0.46, 0.9, up));
		if (weathered && bank > 0.001) {
			add_gravel(bank, base, detail, roughness, ground_ao);
		}
		if (rock > 0.001) {
			vec3 weights = rock_weights(mix(n, face, 0.5 * steep));
			Sandstone stone = sample_sandstone(p, weights, 0.0, loose_rock ? UV.y * 0.38 : 0.0, near_detail);
			float h = p.y + 2.3 * sin(p.x * 0.021 + p.z * 0.014) + 3.0 * (stain - 0.5);
			float vein = h + 1.3 * (stone.erosion - 0.5) + 1.55 * (silt - 0.5);
			stone.albedo *= canyon_tint(h, vein, stain, steep, near_detail);
			// Pale sandstone gives way to iron-rich fractures and dark walls.
			vec3 red = vec3(1.08, 0.84, 0.77);
			vec3 ochre = vec3(1.25, 0.65, 0.44);
			vec3 mineral = vec3(1.0 - zones.x) + (reverse_middle ? ochre : red) * (zones.x - zones.y)
					+ (reverse_middle ? red : ochre) * (zones.y - zones.z) + vec3(0.53, 0.47, 0.59) * zones.z;
			stone.albedo *= mineral;
			if (weathered) {
				eroded_beds(stone, weights, vein, stain, near_detail);
				// Bury low shelves and the feet of loose stones in the same sand.
				float drift = 1.0 - smoothstep(8.0, 17.0, vein + 3.0 * (stain - 0.5) - 1.8 * (stone.erosion - 0.5));
				if (loose_rock) {
					drift = max(drift, 1.0 - smoothstep(-0.1, 0.9, local_y));
				}
				rock *= 1.0 - drift * (1.0 - scour) * smoothstep(0.37, 0.92, up + 0.23 * (silt - 0.5)) * (cliff_overlay ? 0.42 : 0.74);
			}
			// Rock meshes store crevice shading in the first UV channel.
			if (cliff_overlay) {
				stone.albedo *= mix(1.0, clamp(UV.x, 0.22, 1.22), 0.84);
				stone.albedo *= 1.0 - 0.22 * clamp(1.0 - UV.x, 0.0, 1.0);
			} else {
				stone.albedo *= 1.0 - 0.28 * COLOR.g;
			}
			base = mix(base, stone.albedo, rock);
			detail = mix(detail, stone.relief * 0.89, rock);
			roughness = mix(roughness, stone.roughness, rock);
			ground_ao = mix(ground_ao, 1.0, rock);
		}
	}
	ground_ao *= (cliff_overlay || loose_rock) ? 1.0 : mix(0.42, 1.0, COLOR.a);
	float drift_weight = apply_crossing(p, layer,
			base, detail, roughness, ground_ao);
	AO = ground_ao;
	ALBEDO = base;
	NORMAL = mat3(VIEW_MATRIX) * surface_relief(n, detail);
	ROUGHNESS = roughness;
	SPECULAR = mix(0.18, 0.2, drift_weight);
}
