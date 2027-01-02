shader_type spatial;

#include "res://shaders/test/terrain_normals.gdshaderinc"
#include "res://shaders/test/desert_sediment.gdshaderinc"

#include "res://shaders/test/badlands_sandstone.gdshaderinc"
#include "res://shaders/test/badlands_regions.gdshaderinc"
#include "res://shaders/test/badlands_light.gdshaderinc"

uniform sampler2D weathering : repeat_enable, filter_nearest;

#include "res://shaders/test/campaign_ground.gdshaderinc"
#include "res://shaders/test/terrain_skyline.gdshaderinc"

varying vec3 location;
varying vec3 surface_normal;
varying vec4 regions;

void vertex() {
	location = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	VERTEX.y = terrain_height(VERTEX.y, location.xz - MAIN_CAM_INV_VIEW_MATRIX[3].xz, true);
	regions = continuous_beds ? region_weights(location.xz) : vec4(0.0);
	surface_normal = MODEL_NORMAL_MATRIX * NORMAL;
	indirect = vec4(0.0, 0.0, 0.0, 1.0);
	if (continuous_beds && COLOR.r > 0.0) {
		// Fitted cliff profiles have their own bake. Ground and sand
		// banks store three occlusion ranges and a zero in the last byte.
		if (!skyline_patch && CUSTOM0.a > 0.0) {
			indirect = rock_irradiance(CUSTOM0, regions, normalize(surface_normal), 0.0);
		} else {
			float d = distance(MAIN_CAM_INV_VIEW_MATRIX[3].xyz, location);
			vec3 contact = skyline_patch ? vec3(0.0) : CUSTOM0.rgb * (1.0 - smoothstep(vec3(890.0, 310.0, 410.0),
					vec3(1210.0, 455.0, 590.0), vec3(d)));
			float cover = max(contact.r, max(contact.g, contact.b));
			float slope = 1.0 - smoothstep(0.42, 0.94, surface_normal.y);
			float shelter = min(1.0, cover + 0.28 * slope + 0.16 * COLOR.g);
			// Open flats keep their original illumination. A narrow fringe
			// of reflected light collects at the edge of each shadow.
			float fringe = (0.48 * cover + 0.12 * slope) * (1.0 - shelter);
			indirect.rgb = mineral_bounce(regions, shelter) * badlands_light[1] * fringe * COLOR.r;
			indirect.a = 1.0 - 0.82 * shelter * COLOR.r;
		}
	}
}

// Use the ground projection on sand. On cliffs, project onto the two
// upright planes as well so the grain keeps its scale down vertical walls.
float rock_noise(vec3 p, vec3 weights) {
	float top = texture(weathering, p.xz).r;
	if (weights.y > 0.99) {
		return top;
	}
	return dot(weights, vec3(texture(weathering, p.zy).r, top, texture(weathering, p.xy).r));
}

void fragment() {
	vec3 n = normalize(surface_normal);
	vec3 plane = mat3(INV_VIEW_MATRIX) * terrain_face(VERTEX, NORMAL);
	float loose = mix(1.0, 0.48 * smoothstep(0.50, 0.86, plane.y), COLOR.r);
	GroundSand layer = ground_sand(location, n, length(VERTEX), COLOR.r, loose);
	vec3 base = layer.color;
	vec3 detail = layer.relief;
	float roughness = layer.roughness;
	float ground_ao = layer.cavity;
	if (COLOR.r > 0.0) {
		// Terrain red stores the region weight.
		float steep = 1.0 - smoothstep(0.5, 0.86, abs(plane.y));
		vec3 weights = rock_weights(mix(n, plane, 0.64 * steep));
		float bed = rock_noise(location / 330.0, weights);
		float chips = rock_noise(location / 44.0, weights);
		float distance_m = distance(CAMERA_POSITION_WORLD, location);
		float near_detail = sandstone_detail(distance_m);
		float grit = mix(0.5, rock_noise(location * sand_scale, weights), near_detail);
		float patch = bed * 0.59 + chips * 0.41;
		float blend = smoothstep(0.0, 1.0, COLOR.r + (bed - 0.5) * COLOR.r * (1.0 - COLOR.r));
		// Sand on gentle inclines and flat crowns reads as a way up, even
		// when the whole shelf is several stories above the basin.
		float face = smoothstep(0.026, 0.16, 1.0 - n.y);
		float gravel = smoothstep(0.52, 0.69, patch + (grit - 0.5) * 0.26);
		float rock = blend * max(max(face, steep), gravel * 0.68);
		if (continuous_beds) {
			// Coarse fragments near the wall give way to a fringe of sand.
			// Break up the boundary with the same grit used by the wash.
			float deposit = COLOR.g * (0.98 + 0.48 * (chips - 0.5));
			float scree = smoothstep(0.49, 1.06, deposit + 0.46 * (grit - 0.5));
			float drift = smoothstep(0.06, 0.57, deposit) * (1.0 - scree);
			rock = max(rock, max(COLOR.b * 0.82, 0.78 * scree * blend));
			rock *= 1.0 - 0.84 * drift * smoothstep(0.37, 0.92, n.y);
			base *= 1.0 + 0.10 * drift - 0.15 * scree;
			// Fine sand catches on the shallow ramps and plateau tops.
			float wear = (patch - 0.5) * 0.64 + drift * 0.14 + 0.24 * smoothstep(15.0, 42.0, location.y);
			base *= mix(vec3(1.0), regional_sand(mineral_field(location.xz) + wear, regions), blend);
			// Sand banks feather out around the coarse, wind-scoured
			// channel left by each rockfall. UV.x comes from the wall feet.
			float edge = (chips - 0.5) * 0.85 + (grit - 0.5) * 0.68;
			float fan = smoothstep(0.04, 0.95, abs(UV.x) * (1.0 + edge))
				* smoothstep(0.48, 0.9, plane.y);
			float bank = fan * step(0.0, UV.x) * smoothstep(0.48, 0.92, n.y);
			float channel = fan * step(UV.x, 0.0);
			rock = max(rock * (1.0 - 0.96 * bank), 0.47 * channel);
			base *= 1.0 + bank * vec3(0.19, 0.24, 0.22) - channel * 0.12;
			detail *= 1.0 - 0.52 * bank;
			// Sand blown up the climb fans out over the safe landing shelf.
			// Keep the edge irregular, without drawing a hard stripe on the sand.
			float sweep = smoothstep(0.02, 0.96, UV.y * (1.0 + 0.69 * edge))
				* smoothstep(0.56, 0.9, n.y) * (1.0 - steep);
			rock *= 1.0 - 0.97 * sweep;
			base *= 1.0 + vec3(0.84, 0.91, 0.79) * sweep;
			detail *= 1.0 - 0.54 * sweep;

			// Wind strips sand from the crests of low sandstone shelves.
			// The pale landings and sand fans stay clear of exposed rock.
			float floor_mask = blend * near_detail * (1.0 - sweep) * (1.0 - rock)
					* smoothstep(0.78, 0.98, n.y) * (1.0 - steep);
			if (floor_mask > 0.001) {
				vec2 cell = (floor(location.xz * texels_per_metre) + 0.5) / texels_per_metre;
				vec2 wind = vec2(dot(cell, vec2(0.96, 0.28)), dot(cell, vec2(-0.28, 0.96)));
				float hollow = texture(weathering, wind * vec2(0.019, 0.069)).r - 0.5;
				float grain = (texture(weathering, cell * sand_scale * 4.0).r - 0.5)
						* (1.0 - smoothstep(20.0, 95.0, distance_m));
				float across = wind.y + 3.4 * sin(0.069 * wind.x + 3.1 * bed) + 2.3 * chips;
				float trail = sin(0.53 * across + 0.071 * wind.x + 3.7 * bed);
				float bare = 0.77 * (chips - 0.5) + 0.69 * hollow + 0.093 * trail
						+ 0.20 * (grit - 0.5) + 0.11 * grain + 0.21 * channel - 0.30 * bank - 0.05;
				float crest = sand_crest(wind.x, across, bed, trail, hollow);
				float dust = floor_mask * (1.0 - smoothstep(-0.17, 0.08, bare));
				base *= 1.0 + dust * (vec3(0.05, 0.11, 0.13) + 0.17 * crest + 0.28 * grain);
				detail.xz += vec2(0.96, 0.28) * (0.20 * crest * dust);

				vec3 tint = mix(vec3(0.98, 1.24, 1.26), vec3(1.83, 2.25, 2.18),
						smoothstep(0.26, 0.73, bed + hollow));
				sandstone_pavement(location.xz, bare, floor_mask, tint, base, detail, roughness, ground_ao);
				float fragments = floor_mask * smoothstep(-0.14, 0.12, bare)
						* (1.0 - smoothstep(13.0, 42.0, distance_m));
				if (fragments > 0.01) {
					base = fine_gravel(cell, base, fragments);
				}
			}
		}

		// Windblown sand collects in the wash and breaks up the base of each cliff.
		vec3 silt = mix(vec3(0.63, 0.78, 0.85), vec3(1.02, 1.32, 1.45), bed);
		base *= mix(vec3(1.0), silt * (0.82 + 0.36 * grit), blend);
		if (rock > 0.0) {
			Sandstone stone = sample_sandstone(location, weights, 0.0, 0.0, near_detail);
			if (continuous_beds) {
				stone.albedo = regional_stone(stone, location, n, regions, 0.0, near_detail);
			}
			float stain = mix(0.62, 1.05, smoothstep(0.27, 0.74, patch));
			if (continuous_beds && COLOR.b > 0.5) {
				// The cliff profiles share the ground mesh. Alpha stores recess shade.
				stain = mix(stain, COLOR.a * 1.08, 0.78);
			}
			base = mix(base, stone.albedo * stain, rock);
			detail = mix(detail, stone.relief, rock);
			roughness = mix(roughness, stone.roughness, rock);
			ground_ao = mix(ground_ao, 1.0, rock);
			if (continuous_beds && UV.y < 0.0) {
				// The two opposing cut faces reveal the same mineral seams.
				float seam = sin(location.y * 0.89 + bed * 2.9 + chips * 0.72);
				float band = smoothstep(0.62, 0.95, seam + 0.42 * (grit - 0.5));
				base *= mix(vec3(1.0), mix(vec3(0.69, 0.54, 0.47),
					vec3(1.71, 1.87, 1.72), band), steep * -UV.y);
			}
		}
	}
	float drift_weight = apply_crossing(location, layer,
			base, detail, roughness, ground_ao);
	float contact = (1.0 - indirect.a) * (1.0 - drift_weight);
	AO = ground_ao * (1.0 - contact);
	ALBEDO = base * (1.0 - 0.27 * contact);
	EMISSION = base * ground_ao * indirect.rgb * (1.0 - drift_weight);
	ALBEDO *= badlands_sunlight(-VERTEX.z, contact);
	NORMAL = mat3(VIEW_MATRIX) * surface_relief(n, detail);
	ROUGHNESS = roughness;
	SPECULAR = mix(0.18, 0.2, drift_weight);
}
