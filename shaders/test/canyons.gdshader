shader_type spatial;

#include "res://shaders/test/terrain_normals.gdshaderinc"
#include "res://shaders/test/terrain_shadows.gdshaderinc"
#include "res://shaders/test/desert_sediment.gdshaderinc"
#include "res://shaders/test/old_shore.gdshaderinc"

#include "res://shaders/test/badlands_sandstone.gdshaderinc"
#include "res://shaders/distant_atmosphere.gdshaderinc"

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
uniform vec4 region_edges;
uniform ivec3 interior_slots = ivec3(0, 1, 2);
uniform bool distant_headlands = false;
instance uniform bool overhead_span = false;
// Columns are sky, west opening and east opening, supplied by this world's clock.
uniform mat3 canyon_light = mat3(vec3(0.09, 0.15, 0.23), vec3(1.0, 0.51, 0.27), vec3(1.0, 0.51, 0.27));
uniform int shaft_count = 0;
uniform vec4 shafts[3]; // Same XZ, hit height and transmission as the dust.
uniform int reservoir_count = 0;
uniform vec3 former_reservoirs[3]; // World-space centres at high water.
uniform vec2 sun_slope;
uniform float exit_skyline_center;
uniform float entry_skyline_center = -256.0;

varying vec3 p;
varying vec3 surface_normal;
varying float local_y;
varying float lod_coverage;
varying vec4 indirect;
varying float bank_shade;

// Each instance shares the bake in local space. Resolve the two ends of
// the wash in world space so turning a piece also turns its light response.
vec4 bank_irradiance(vec3 point, vec3 n, vec4 t) {
	// R sky, G sand, B opposite wall, A open hemisphere.
	float underside = 1.0 - smoothstep(-0.78, 0.08, n.y);
	float foot = 1.0 - smoothstep(11.0, 68.0, point.y);
	float seam = 1.0 - smoothstep(-0.1, loose_rock ? 0.65 : 1.8, local_y);
	float access = smoothstep(0.03, 0.86, t.a);
	vec3 warm = mix(canyon_light[1], canyon_light[2], 0.5 + 0.45 * n.x);
	// Only the projecting lips get the strong return. The vertical beds
	// should meet the softer fill on the continuous wall behind them.
	float floor_light = t.g * (0.075 + 0.12 * foot + 0.57 * underside);
	floor_light *= 1.0 - 0.83 * smoothstep(48.0, 215.0, point.y);
	vec3 bounce = warm * (floor_light + 0.14 * t.b) * (1.0 - 0.70 * seam);
	vec3 sky = canyon_light[0] * t.r * (0.09 + 0.29 * max(0.0, n.y));
	float ambient = mix(0.19, 1.0, access) * (1.0 - 0.43 * seam);
	return vec4(bounce + sky, ambient);
}

// Transfer is diffuse irradiance. Apply it to the final textured albedo,
// leaving direct sun, normal detail and moving shadows to the engine.
vec4 canyon_irradiance(vec3 point, vec3 n, vec4 masks, vec4 baked, vec3 camera) {
	vec3 sky = canyon_light[0];
	vec3 sandstone_fill = (canyon_light[1] + canyon_light[2]) * 0.5;
	// The top of a rideable crossing shares the wash material and its
	// lighting. Only the cheeks and soffit need the roof transfer.
	if (overhead_span && (cliff_overlay || n.y < 0.86)) {
		vec4 t = baked * baked;
		float underside = 1.0 - smoothstep(-0.56, 0.45, n.y);
		float access = min(1.0, t.r * 1.65);
		vec3 bounce = canyon_light[1] * t.g + canyon_light[2] * t.b + sandstone_fill * (0.38 * t.a);
		// Both openings recede in a vault. Let blue sky light dominate
		// there, with just a trace of warm scatter from the banks.
		float pocket = 1.0 - smoothstep(0.04, 0.36, t.g + t.b + 0.38 * t.a);
		vec3 skylight = sky * (0.055 + 0.17 * pocket + 0.27 * access) * (1.0 - access);
		bounce *= mix(0.32, 1.0, underside) * (1.0 - 0.66 * pocket);
		vec4 roof = vec4(bounce + skylight, mix(0.23, 1.0, access));
		if (cliff_overlay) {
			return roof;
		}
		return mix(roof, vec4(0.0, 0.0, 0.0, 1.0), smoothstep(0.0, 0.86, n.y));
	}
	if (cliff_overlay) {
		return bank_irradiance(point, n, baked * baked);
	}
	if (distant_headlands || masks.r <= 0.0) {
		return vec4(0.0, 0.0, 0.0, 1.0);
	}
	float shade = 1.0 - masks.a;
	float mouth = 6.75 * shade * masks.a * masks.a;
	float low = 1.0 - smoothstep(12.0, 57.0, local_y);
	float wall = low * (1.0 - smoothstep(0.12, 0.84, n.y));
	float ambient = 1.0 - 0.79 * shade;
	vec3 spill = sandstone_fill * (0.082 * mouth + 0.115 * wall * masks.a);
	spill += sky * (0.29 * shade);
	// Resolve the broad pool on the wash vertices. Match the dust fade
	// and keep light off the ground beneath roofs and raised shelves.
	if (shaft_count > 0 && low > 0.0) {
		vec2 projected = point.xz - sun_slope * point.y;
		float pool = 0.0;
		for (int i = 0; i < shaft_count; i++) {
			vec4 beam = shafts[i];
			vec2 d = projected - beam.xy;
			vec2 slit = vec2(0.48 * d.x, d.y + 0.16 * d.x);
			float r2 = dot(slit, slit);
			float cover = smoothstep(-6.0, -0.5, point.y - beam.z);
			pool += beam.w * cover * (3.45 * exp(-r2 / 73.0) + 0.83 * exp(-r2 / 510.0));
		}
		float range_m = distance(camera, point);
		spill += sandstone_fill * pool * masks.a * low * (1.0 - smoothstep(212.0, 278.0, range_m));
	}
	return vec4(spill * masks.r, mix(1.0, ambient, masks.r));
}

void vertex() {
	if (overhead_span && !cliff_overlay) {
		// Tuck the ends into the bank. The two flat surfaces otherwise
		// occupy the same depth for several metres at each abutment.
		VERTEX.y -= 0.06 * smoothstep(24.0, 42.0, abs(VERTEX.x));
	}
	p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	surface_normal = MODEL_NORMAL_MATRIX * NORMAL;
	local_y = VERTEX.y * length(MODEL_MATRIX[1].xyz);
	// Keep silt on elevated washes and tower shelves. Cliff strata and
	// sunlight still use actual world height, including on the skyline.
	if (!cliff_overlay && region_edges.x > 0.0) {
		if (distant_headlands) {
			local_y -= 64.0 * COLOR.g;
			COLOR.g = 0.0;
		} else {
			local_y = p.y - UV.x;
			// The high path occupies what used to be a wall. Feather out
			// the old bank's gravel, scour and contact tone across its tread.
			if (UV.y > 0.0) {
				COLOR.gb *= 1.0 - UV.y * (1.0 - smoothstep(11.0, 18.0, abs(p.z - UV2.y)));
			}
		}
	}
	lod_coverage = 1.0;
	// The camera and shadow passes must agree on the handoff. Two full
	// 256 m tiles are always resident, including when looking backwards.
	if (region_edges.x > 0.0 && !overhead_span) {
		vec2 eye = MAIN_CAM_INV_VIEW_MATRIX[3].xz;
		if (cliff_overlay) {
			// The origin is at the foot of each ledge. Fade the entire rock
			// together so its top and its contact with the wall stay fixed.
			float distance_m = distance(eye, MODEL_MATRIX[3].xz);
			lod_coverage = 1.0 - smoothstep(325.0, 465.0, distance_m);
		} else {
			float range_m = distance(eye, p.xz);
			float mouth = min(abs(p.x - entry_skyline_center), abs(p.x - exit_skyline_center));
			float wings = 1.0 - smoothstep(1030.0, 1280.0, max(mouth, abs(p.z)));
			float end = max(p.x - entry_skyline_center, exit_skyline_center - p.x);
			float strip = (1.0 - smoothstep(512.0, 640.0, abs(p.z))) * (1.0 - smoothstep(1030.0, 1280.0, end));
			float coverage = max(wings, strip);
			if (distant_headlands) {
				// Only bury the fixed outer skirt. Keep the distant wash solid
				// underneath the detailed grid before that grid starts fading.
				VERTEX.y -= (1.0 - coverage) * max(p.y + 80.0, 0.0) + 0.35;
				p.y = (MODEL_MATRIX * vec4(VERTEX, 1.0)).y;
				lod_coverage = smoothstep(315.0, 390.0, range_m);
			} else {
				lod_coverage = 1.0 - coverage * smoothstep(415.0, 486.0, range_m);
			}
		}
	}
	// Only the terrain carries the biome blend and gravel mask.
	vec3 probe = p;
	if (cliff_overlay) {
		// MultiMesh stretches the unit face far more vertically than in
		// depth. Transform its smoothed normals with the inverse scale.
		mat3 axes = mat3(MODEL_MATRIX);
		vec3 scale_sq = vec3(dot(axes[0], axes[0]), dot(axes[1], axes[1]), dot(axes[2], axes[2]));
		surface_normal = normalize(axes * (NORMAL / scale_sq));
		COLOR = vec4(1.0, 0.0, 0.0, 1.0);
		if (!loose_rock && !overhead_span) {
			// Local grade and westward slope at this rock's anchor.
			probe.y -= INSTANCE_CUSTOM.r + INSTANCE_CUSTOM.g * (MODEL_MATRIX[3].x - p.x);
		}
	}
	indirect = canyon_irradiance(probe, surface_normal, COLOR, CUSTOM0, MAIN_CAM_INV_VIEW_MATRIX[3].xyz);
	bank_shade = 0.0;
	if (cliff_overlay && !overhead_span) {
		if (!loose_rock) {
			local_y = probe.y;
		}
		bank_shade = 0.48 * (1.0 - indirect.a);
	} else if (!cliff_overlay && !overhead_span && !distant_headlands && COLOR.r > 0.0) {
		// On the terrain CUSTOM0 carries the fitted ground footprints.
		// Fade the decorative receivers along with their casting meshes.
		float range_m = distance(MAIN_CAM_INV_VIEW_MATRIX[3].xz, p.xz);
		float blocked = CUSTOM0.r;
		if (weathered) {
			blocked = max(blocked, max(CUSTOM0.g, CUSTOM0.b * (1.0 - smoothstep(285.0, 470.0, range_m))));
		}
		float shoulder = COLOR.b * (1.0 - smoothstep(15.0, 42.0, local_y));
		float contact = blocked * (1.0 - smoothstep(305.0, 430.0, range_m));
		float ground = smoothstep(0.18, 0.77, surface_normal.y);
		bank_shade = ground * (0.21 * shoulder + 0.74 * contact * (1.0 - 0.21 * shoulder));
		// A pillar blocks the side of the sky, not the overhead opening
		// of a vault. Keep sun shadows live and return a little warm light
		// from the rock. Let the existing ledge contact win at tight seams.
		if (CUSTOM0.a > 0.0) {
			float cover = CUSTOM0.a * (1.0 - smoothstep(300.0, 405.0, range_m));
			float foot = smoothstep(0.0, 0.52, cover);
			bank_shade = max(bank_shade, (0.36 + 0.26 * ground) * foot);
			indirect.a *= 1.0 - 0.62 * cover;
			indirect.rgb *= 1.0 - 0.86 * cover;
			indirect.rgb += (canyon_light[1] + canyon_light[2]) * (0.07 * cover * (1.0 - foot));
		}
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
	float skyline_range = distant_headlands ? distance(CAMERA_POSITION_WORLD.xz, p.xz) : 0.0;
	if (skyline_range >= 2450.0) {
		discard;
	}
	// A fixed screen-door pattern keeps surviving pixels in the opaque
	// depth and shadow passes. No animated noise or moving silhouettes.
	if (lod_coverage < 1.0) {
		float threshold = fract(52.9829189 * fract(dot(floor(FRAGCOORD.xy), vec2(0.06711056, 0.00583715))));
		if (lod_coverage <= threshold) {
			discard;
		}
	}
	vec3 n = normalize(surface_normal);
	// Smoothed normals point straight up on top of a narrow fin. Its
	// steep side triangles still need exposed rock.
	vec3 face = mat3(INV_VIEW_MATRIX) * terrain_face(VERTEX, NORMAL);
	if (!cliff_overlay && UV.y > 0.0) {
		// Blend with the continuous terrain normal below the tread. A
		// single steep triangle here would cut a dark line across the sand.
		float path = UV.y * (1.0 - smoothstep(12.0, 26.0, abs(p.z - UV2.y)));
		face = mix(face, n, path * (1.0 - smoothstep(28.0, 42.0, local_y)));
	}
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
	float bed_y = (loose_rock || overhead_span) ? p.y : local_y;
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
	vec4 zones = vec4(0.0);
	if (region_edges.x > 0.0) {
		zones = smoothstep(region_edges - vec4(95.0), region_edges + vec4(135.0), vec4(-p.x));
	}
	vec3 interior = zones.xyz - zones.yzw;
	float spires = interior[interior_slots.z];

	if (region > 0.0) {
		float distance_m = distance(CAMERA_POSITION_WORLD, p);
		float near_detail = sandstone_detail(distance_m);
		bool riverbed = region_edges.x > 0.0 && !cliff_overlay && !loose_rock && bed_y < 48.0;
		float floor_mix = riverbed ? region * smoothstep(0.72, 0.98, up)
				* (1.0 - smoothstep(28.0, 48.0, bed_y)) : 0.0;
		float wash = weathered ? floor_mix * near_detail : 0.0;
		vec2 cell = (floor(p.xz * texels_per_metre) + 0.5) / texels_per_metre;
		vec2 bed = wash > 0.001 ? cell : p.xz;
		float stain = deposit_mask(bed / 310.0, wash);
		float high = smoothstep(17.0, 36.0, bed_y);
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
			// A wind-scoured ribbon leads up onto the rock, with broken
			// edges in the same sediment noise as the two main channels.
			float path = abs(across.y + 5.0 * (stain - 0.5)) + 7.0 * (silt - 0.5);
			float pale_track = UV.y * floor_mix * (1.0 - smoothstep(4.0, 17.0, path));
			base *= 1.0 + vec3(0.34, 0.47, 0.45) * pale_track;
			rock *= 1.0 - 0.88 * pale_track;
			// Fine deposits trace both channels across the open pillar field.
			float pale_silt = 1.0 - smoothstep(3.0, 18.0, bank_distance + 8.0 * (silt - 0.5));
			base *= 1.0 + spires * floor_mix * (pale_silt * (0.36 + 0.38 * pale) - 0.08);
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
			// Pale, weather-resistant capstone above the amber pedestals.
			vec3 cap = mix(vec3(1.17, 0.91, 0.71), vec3(1.33, 1.24, 1.09), smoothstep(62.0, 92.0, vein));
			vec3 mineral = vec3(1.0 - zones.x) + red * interior[interior_slots.x]
					+ ochre * interior[interior_slots.y] + cap * spires + vec3(0.53, 0.47, 0.59) * zones.w;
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
			// The downstream face is on +X. Leave the wash beyond the dam
			// dry, even where its elevation matches the old lake level.
			for (int i = 0; i < reservoir_count; i++) {
				vec3 delta = p - former_reservoirs[i];
				if (!overhead_span && delta.y < 2.0 && delta.x < 72.0 && delta.x > -324.0) {
					float reach = (1.0 - smoothstep(168.0, 324.0, length(delta.xz)))
							* (1.0 - smoothstep(22.0, 72.0, delta.x));
					float bank = reach * steep * rock;
					float etch = old_shore(delta.y, 0.68 * stain + 0.32 * stone.erosion);
					base *= 1.0 - 0.16 * bank * (1.0 - smoothstep(-4.0, 0.0, delta.y));
					base = mix(base, base * 1.46 + vec3(0.20, 0.14, 0.096), bank * etch * (0.38 + 0.49 * silt));
				}
			}
			detail = mix(detail, stone.relief * 0.89, rock);
			roughness = mix(roughness, stone.roughness, rock);
			ground_ao = mix(ground_ao, 1.0, rock);
		}
	}
	float drift_weight = apply_crossing(p, layer,
			base, detail, roughness, ground_ao);
	// The banks cut off most of the daylight at the bottom of the wash.
	// Use the two opening energies together so the shade holds as the sun
	// crosses the canyon, and releases at twilight and in local darkness.
	float day = smoothstep(0.0, 1.0, 0.5 * (canyon_light[1].r + canyon_light[2].r));
	float shelter = region * day * (1.0 - drift_weight);
	float rim = smoothstep(52.0, 355.0, p.y);
	float wash_floor = (1.0 - smoothstep(12.0, 39.0, bed_y)) * smoothstep(0.42, 0.95, up);
	// Oxide dust on the silt keeps the track warm in blue sky light.
	vec3 oxide = vec3(1.58, 0.55, 0.31) * dot(base, vec3(0.36, 0.52, 0.12));
	base = mix(base, oxide, 0.80 * wash_floor * shelter);
	vec3 bed_light = mix(vec3(0.30, 0.26, 0.30), vec3(0.72, 0.66, 0.66), rim);
	bed_light = mix(bed_light, vec3(0.72, 0.62, 0.59), wash_floor);
	if (overhead_span) {
		bed_light = mix(bed_light, vec3(0.68, 0.59, 0.54), 1.0 - smoothstep(-0.45, 0.3, up));
	}
	base *= 1.0 - bank_shade * shelter;
	vec3 reflected = base * ground_ao * indirect.rgb;
	base *= mix(vec3(1.0), bed_light, shelter);
	AO = ground_ao * indirect.a * (1.0 - 0.28 * shelter * (1.0 - rim));
	ALBEDO = base;
	EMISSION = reflected * (1.0 - (overhead_span ? 0.23 : 0.46) * shelter);
	if (-VERTEX.z > terrain_shadow_fade.x && shelter > 0.0) {
		// Both terrain grids carry the local grade. Follow raised washes
		// and let the upper terraces and the two open mouths catch the sun.
		float inside = min(entry_skyline_center - p.x, p.x - exit_skyline_center);
		float cut = smoothstep(-180.0, 175.0, inside);
		float height = cliff_overlay ? p.y : bed_y;
		float basin = cut * (1.0 - smoothstep(18.0, 210.0, height));
		// Light travelling along the wash reaches farther than cross-light.
		float bias = abs(canyon_light[1].r - canyon_light[2].r);
		float across = 1.0 - smoothstep(0.52, 1.25, bias);
		// The Spires have wider gaps between their freestanding columns.
		float banks = basin * mix(0.34, 0.74, across) * (1.0 - 0.32 * spires);
		float far_cover = max(banks, 0.68 * (1.0 - indirect.a));
		ALBEDO *= distant_sunlight(-VERTEX.z, shelter * far_cover);
	}
	if (distant_headlands) {
		mountain_horizon(mat3(INV_VIEW_MATRIX) * -VIEW, length(VERTEX),
				canyon_sun_visibility(skyline_range), ALBEDO, EMISSION);
	}
	NORMAL = mat3(VIEW_MATRIX) * surface_relief(n, detail);
	ROUGHNESS = roughness;
	SPECULAR = mix(0.18, 0.2, drift_weight);
}
