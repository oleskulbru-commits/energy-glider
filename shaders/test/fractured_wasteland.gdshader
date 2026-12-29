shader_type spatial;

#include "res://shaders/test/terrain_normals.gdshaderinc"
#include "res://shaders/test/desert_sediment.gdshaderinc"

#include "res://shaders/test/fractured_haze.gdshaderinc"
#include "res://shaders/test/fractured_beds.gdshaderinc"

uniform sampler2D weathering : repeat_enable, filter_nearest;
// Each scan pairs sRGB albedo + height with linear normal XY + roughness + AO.
// At dune density the 256 px tops repeat every 10 m and 192 px walls every 7.5 m.
uniform sampler2D plate_color : source_color, repeat_enable, filter_nearest_mipmap;
uniform sampler2D plate_surface : repeat_enable, filter_nearest_mipmap;
uniform sampler2D cliff_color : source_color, repeat_enable, filter_nearest_mipmap;
uniform sampler2D cliff_surface : repeat_enable, filter_nearest_mipmap;

#include "res://shaders/test/campaign_ground.gdshaderinc"
uniform bool active_faults = false;
uniform bool weathered_beds = false;

varying vec3 location;
varying vec3 surface_normal;

void vertex() {
	location = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	surface_normal = MODEL_NORMAL_MATRIX * NORMAL;
}

void fragment() {
	vec3 plane = mat3(INV_VIEW_MATRIX) * terrain_face(VERTEX, NORMAL);
	vec3 n = normalize(surface_normal);
	float loose = mix(1.0, (weathered_beds ? 0.82 : 0.46) * smoothstep(0.50, 0.92, n.y), COLOR.r);
	GroundSand layer = ground_sand(location, n, length(VERTEX), max(COLOR.r, step(0.001, COLOR.b)), loose);
	vec3 base = layer.color;
	vec3 detail = layer.relief;
	float roughness = layer.roughness;
	float ground_ao = layer.cavity;
	float below_lip = 0.0;
	// Red is biome coverage, green identifies each face and blue varies by slab.
	if (COLOR.r > 0.0) {
		// Use the dune texel grid for all procedural detail. On vertical rock,
		// UV is measured in metres around the rim and down the cliff.
		float density = float(textureSize(sand, 0).x) * sand_scale;
		vec3 cell = (floor(location * density) + 0.5) / density;
		vec2 face = (floor(UV * density) + 0.5) / density;
		vec2 p = cell.xz + vec2(0.31, -0.48) * cell.y;
		// Broad colour changes span multiple tiles without enlarging texels.
		float bed = 0.5 + 0.19 * sin(dot(p, vec2(0.16, 0.08)) + sin(p.y * 0.27))
				+ 0.16 * sin(dot(p, vec2(0.05, -0.21)) + 1.4 * sin(p.x * 0.13));
		// Let the finest grit lose contrast on the skyline so individual
		// nearest samples don't sparkle in motion.
		float distance_m = length(VERTEX);
		float grit = 1.0 - smoothstep(20.0, 95.0, distance_m);
		float chip = mix(0.5, texture(weathering, p * sand_scale).r,
				1.0 - 0.7 * smoothstep(55.0, 220.0, distance_m));
		float dust = mix(0.5, texture(weathering, p * sand_scale * 4.0).r, grit);
		float grain = 0.64 * bed + 0.28 * chip + 0.08 * dust;
		float coverage = COLOR.r + 0.46 * (grain - 0.5) * (4.0 * COLOR.r * (1.0 - COLOR.r));
		float blend = smoothstep(0.28, 0.93, coverage);
		float height = cell.y + 3.0 * bed + 0.6 * chip;
		float strata = texture(weathering, vec2(height * sand_scale, bed * 0.12)).r;
		vec3 rock_detail = vec3(chip - 0.5, strata - 0.5, dust - 0.5) * 0.35;
		vec3 stone = vec3(0.0);
		float stone_ao = 1.0;
		// A fracture starts on the shoulder and runs down through the beds.
		// Follow the perimeter UV around corners without switching projections.
		float joint = 0.0;
		float splinter = 0.0;
		if (COLOR.g > 0.0 && COLOR.g < 1.0 && face.y > -3.0) {
			float offset = 0.54 * chip + 0.12 * dust + 0.38 * strata;
			float fault = texture(weathering, vec2((face.x + offset) * 0.045, COLOR.b + face.y * 0.008)).r - 0.49;
			float visible = smoothstep(-2.3, -0.17, face.y + 0.65 * (chip - 0.5));
			visible *= smoothstep(0.32, 0.64, 0.52 * bed + 0.48 * chip + 0.07);
			visible *= 1.0 - smoothstep(34.0, 130.0, distance_m);
			joint = (1.0 - smoothstep(0.006, 0.034, abs(fault))) * visible;
			splinter = (1.0 - smoothstep(0.0, 0.056, abs(fault - 0.043))) * visible;
		}
		// Wind deposits sand unevenly along the uppermost rock bed.
		float rim = face.y + (chip - 0.52) * 0.67 + (dust - 0.5) * 0.27;
		float wall = COLOR.g >= 0.99 ? 0.0 : smoothstep(-0.19, 0.16, rim);
		if (COLOR.g > 0.0 && wall < 1.0) {
			// A single phase per plate. Change grain direction on alternate blocks.
			float plate_tile = density / float(textureSize(plate_color, 0).x);
			vec2 top_uv = vec2(location.x, -location.z) * plate_tile + COLOR.b * vec2(3.37, -2.51);
			float facing = COLOR.b > 0.5 ? -1.0 : 1.0;
			top_uv *= facing;
			vec4 cap = texture(plate_color, top_uv);
			vec4 slab = texture(plate_surface, top_uv);
			vec2 slope = (slab.rg * 2.0 - 1.0) * facing;
			float apron = 1.0 - smoothstep(0.62, 0.98, COLOR.g);
			float chipped = 1.0 - smoothstep(0.12, 0.94, slab.a);
			float fissure = clamp(chipped + 0.55 * length(slope), 0.0, 1.0);
			float oxidized = smoothstep(0.17, 0.80, 0.60 * bed + 0.40 * COLOR.b + 0.26 * (chip - 0.5));
			vec3 basalt;
			vec3 sand_bed;
			float gravel = 0.0;
			float drift;
			// Sand travels along the plate, collecting in sheltered pockets.
			float sweep = sin(0.23 * p.x - 0.55 * p.y + sin(0.19 * p.x) + 3.6 * bed);
			// The uphill lip catches lighter dust. The approach is in mesh alpha.
			float approach = (1.0 - COLOR.a) * (0.76 + 0.24 * sweep);
			if (active_faults) {
				// Follow the dune wind as it sweeps the edges clear of sand.
				vec2 wind = wind_coords(cell.xz);
				float bend = sin(wind.x * 0.046 + sin(0.058 * wind.y));
				float across = wind.y + 5.1 * bend + 2.6 * bed;
				float swale = sin(across * 0.16 + 1.7 * sin(wind.x * 0.022));
				float trail = sin(across * 0.53 + 1.9 * swale + 0.058 * wind.x);
				float cover = 0.512 + 0.142 * swale + 0.078 * trail + 0.21 * (COLOR.b - 0.5)
						+ 0.49 * (bed - 0.5) + 0.17 * (chip - 0.5) + 0.39 * (0.5 - cap.a);
				float scour = 1.0 - smoothstep(0.3, 3.2 + 4.0 * bed, -face.y);
				cover -= 0.38 * scour + 0.47 * dot(n.xz, WIND);
				cover -= 0.13 * smoothstep(0.08, 0.37, length(n.xz));
				drift = smoothstep(0.39, 0.59, cover) * (1.0 - 0.96 * apron);
				// The shared dune shader already supplies ripples, iron dust and
				// sheltered dark grains. Vary the depth of the deposit here.
				sand_bed = base * (0.91 + 0.19 * smoothstep(0.32, 0.86, cover));
				basalt = fault_crust(cap.rgb, oxidized) * (0.87 + 0.26 * chip);
				basalt *= (1.0 - 0.60 * fissure) * (1.0 - 0.32 * apron);
				if (weathered_beds) {
					// Exposed sandstone pavement breaks through the sand in low,
					// pale steps. Scour follows the height in the existing cap scan.
					float hollow = texture(weathering, cell.xz * sand_scale * 0.21).r - 0.5;
					float ledge = 0.13 * (cap.a - 0.5) + 0.15 * (chip - 0.5) + 0.81 * hollow
							+ 0.10 * sin(across * 0.94 + 0.37 * wind.x + 3.1 * bed) - 0.045 * trail;
					float bare = smoothstep(-0.04, 0.092, ledge);
					float deposits = cover - 0.34 * ledge + 0.06 * (dust - 0.5);
					gravel = smoothstep(0.0, 0.24, hollow + 0.52 - deposits) * (1.0 - approach)
							* (1.0 - smoothstep(13.0, 42.0, distance_m)) * (1.0 - apron);
					drift = smoothstep(0.36, 0.59, deposits) * (1.0 - 0.96 * apron);
					basalt *= mix(vec3(0.83, 0.90, 1.05), vec3(1.24, 1.27, 1.28), bare);
					float edge = 1.0 - smoothstep(0.0, 0.032, abs(ledge + 0.034));
					basalt *= 1.0 - 0.33 * grit * edge;
				}
				// Narrow, broken tension cracks die out under the sand. Keep
				// their width well below that of a traversable opening.
				if (grit > 0.0 && drift < 0.99) {
					float trace = across + 0.56 * wind.x + 1.6 * chip + 0.26 * dust;
					float line = abs(fract(trace * 0.107 + COLOR.b) - 0.5);
					float cracked = grit * smoothstep(0.42, 0.73, bed + 0.25 * scour);
					basalt *= 1.0 - 0.67 * cracked * (1.0 - smoothstep(0.003, 0.013, line));
				}
			} else {
				basalt = cap.rgb * mix(vec3(0.56, 0.48, 0.49), vec3(0.86, 0.55, 0.42), oxidized);
				basalt *= (0.79 + 0.40 * chip) * (1.0 - 0.74 * fissure) * mix(1.0, 0.71, apron);
				float deposit = 0.59 * bed + 0.18 * chip + 0.08 * dust + 0.15 * COLOR.b
						+ 0.10 * sweep + 0.68 * (0.50 - cap.a);
				drift = mix(0.045, 0.94, smoothstep(0.37, 0.71, deposit));
				drift *= 1.0 - 0.89 * apron;
				drift *= 1.0 - 0.56 * fissure;
				sand_bed = base * (0.79 + 0.29 * chip);
			}
			drift = mix(drift, 0.94, approach * (1.0 - apron));
			basalt *= 1.0 + approach * apron * vec3(1.32, 1.01, 0.61);
			stone = mix(basalt, sand_bed, drift);
			if (gravel > 0.01) {
				stone = fine_gravel(cell.xz, stone, gravel);
			}
			stone *= 1.0 + vec3(0.32, 0.49, 0.54) * approach;
			rock_detail = mix(vec3(slope.x, 0.0, slope.y), detail, drift);
			roughness = mix(slab.b, layer.roughness, drift);
			stone_ao = mix(1.0, layer.cavity, drift);
			// Steep shoulders on the long course expose the same rock as
			// the cap. Keep the blend continuous across triangle boundaries.
			if (weathered_beds && n.y < 0.96 && face.y > -7.0) {
				float rim_mix = (1.0 - smoothstep(0.71, 0.96, n.y))
						* (1.0 - smoothstep(3.5, 7.0, -face.y)) * (1.0 - approach);
				vec2 axis = n.xz * n.xz;
				float wx = axis.x / max(0.001, axis.x + axis.y);
				vec3 t = location * plate_tile;
				vec4 sx = texture(plate_surface, t.zy);
				vec4 sz = texture(plate_surface, t.xy);
				vec4 side = mix(sz, sx, wx);
				vec3 scan = mix(texture(plate_color, t.xy).rgb, texture(plate_color, t.zy).rgb, wx);
				vec3 relief = mix(vec3(sz.rg - 0.5, 0.0), vec3(0.0, sx.gr - 0.5), wx);
				vec3 rock = fault_crust(scan, oxidized) * (0.56 + 0.53 * side.a);
				stone = mix(stone, rock, rim_mix);
				rock_detail = mix(rock_detail, relief * 1.9, rim_mix);
				roughness = mix(roughness, side.b, rim_mix);
				stone_ao = mix(stone_ao, 1.0, rim_mix);
			}
		}
		if (COLOR.g > 0.0 && wall > 0.0) {
			// Perimeter distance, then depth, in metres. The shoulder shares
			// the chipped lip of the original mesh and deep fades stay intact.
			float depth = max(0.0, face.y);
			below_lip = depth;
			// Preserve the bevels in the coverage mask for each rock layer.
			if (active_faults) {
				n = normalize(mix(n, plane, 0.56 * smoothstep(0.0, 1.9, depth)));
			}
			float wall_tile = density / float(textureSize(cliff_color, 0).x);
			vec2 side_uv = UV * wall_tile + COLOR.b * vec2(1.37, 1.78);
			float hand = COLOR.b > 0.5 ? -1.0 : 1.0;
			side_uv.x *= hand;
			vec4 rock = texture(cliff_color, side_uv);
			vec4 cliff = texture(cliff_surface, side_uv);
			vec2 slope = cliff.rg * 2.0 - 1.0;
			vec3 tangent = normalize(vec3(-n.z, 0.0, n.x) + vec3(0.0001, 0.0, 0.0));
			vec3 relief = tangent * (hand * slope.x) + vec3(0.0, slope.y, 0.0);
			float recess = 1.0 - smoothstep(0.0, 0.12, abs(COLOR.g - 0.44));
			vec3 basalt;
			if (active_faults) {
				vec3 layer = fault_beds(cell, chip, distance_m);
				if (weathered_beds && depth < 23.0) {
					layer *= mix(sandstone_sheets(cell, chip, distance_m), vec3(1.0), smoothstep(11.0, 23.0, depth));
				}
				basalt = fault_wall(rock.rgb, 1.0, layer) * (0.64 + 0.52 * cliff.a);
				basalt *= (0.76 + 0.46 * strata) * (1.0 - 0.45 * recess);
				// Dark dyke beneath the windblown cap. Sparse mineral seams
				// follow the fractured wall and taper out across the softer beds.
				float basement = smoothstep(3.0, 12.0, depth - 4.0 * bed + chip);
				basalt *= mix(vec3(1.0), vec3(0.60, 0.67, 0.81), basement);
				float vein = abs(fract((face.x + 0.29 * depth + 0.58 * chip + 0.23 * strata)
						* 0.064 + COLOR.b) - 0.5);
				float mineral = (1.0 - smoothstep(0.002, 0.014, vein)) * smoothstep(0.47, 0.69, grain);
				basalt += vec3(0.35, 0.27, 0.16) * mineral * smoothstep(0.7, 3.0, depth)
						* (1.0 - smoothstep(31.0, 105.0, distance_m));
				// Sunlit beds are exposed on high scarps. Light falls away
				// below the local sheet, independently of how high the rim is.
				float dim = smoothstep(7.0, 43.0, depth);
				basalt *= exp(-depth * 0.022) * mix(vec3(1.0), vec3(0.55, 0.68, 0.91), dim);
				// Broken vertical joints carry past the last detailed mesh ring.
				float cleft = texture(weathering, vec2(face.x * 0.024, face.y * 0.0037) + COLOR.b).r;
				basalt *= mix(1.0, 0.42 + 0.91 * smoothstep(0.19, 0.72, cleft), dim);
				float shelf = smoothstep(0.23, 0.68, n.y) * smoothstep(0.24, 1.8, depth);
				basalt *= mix(0.48, 1.12, smoothstep(-0.5, 0.24, n.y));
				basalt = mix(basalt, base * (0.53 + 0.43 * chip) * exp(-0.058 * depth),
						0.42 * shelf * smoothstep(0.31, 0.71, grain));
				basalt *= 1.0 + (1.0 - COLOR.a) * exp(-depth) * vec3(1.0, 0.86, 0.60);
			} else {
				float oxide = (1.0 - smoothstep(0.0, 4.6, depth)) * (0.37 + 0.62 * chip);
				basalt = rock.rgb * mix(vec3(0.54, 0.49, 0.52), vec3(1.23, 0.84, 0.66), oxide);
				basalt *= (0.15 + 0.94 * cliff.a) * (0.60 + 0.72 * rock.a) * (0.85 + 0.32 * bed);
				basalt *= (1.0 - 0.32 * recess) * exp(-depth * 0.145);
			}
			stone = mix(stone, basalt, wall);
			rock_detail = mix(rock_detail, relief * 0.82, wall);
			roughness = mix(roughness, cliff.b, wall);
			stone_ao = mix(stone_ao, 1.0, wall);
			EMISSION = vec3(0.009, 0.004, 0.004) * smoothstep(1.0, 14.0, depth) * exp(-depth * 0.045);
			if (active_faults) {
				// Diffuse light from the narrow opening catches the tops of
				// broken teeth but leaves their undersides in shadow.
				float open = smoothstep(-0.51, 0.62, plane.y + slope.y * 0.21);
				float bounce = smoothstep(3.0, 14.0, depth) * smoothstep(0.035, 0.32, atmosphere.r);
				EMISSION += basalt * vec3(0.82, 0.65, 0.61) * bounce * (0.11 + open * 1.19) * cliff.a;
			}
		}
		if (COLOR.g == 0.0) {
			below_lip = COLOR.b * 200.0;
			roughness = 0.96;
			// Unplated terrain includes the distant spires and the chasm floor.
			stone = vec3(0.014, 0.005, 0.003) * (0.35 + chip + 0.52 * strata);
			blend = smoothstep(0.49, 0.89, coverage);
			vec3 ridge = mix(vec3(0.072, 0.020, 0.013), vec3(0.29, 0.086, 0.043), grain);
			ridge *= (0.55 + 0.24 * strata + 0.52 * chip) * (0.45 + 0.9 * max(n.y, 0.0));
			stone = mix(stone, ridge, smoothstep(19.0, 39.0, height));
			stone *= exp(-COLOR.b * 24.0);
			blend = max(blend, smoothstep(0.0, 0.05, COLOR.b));
			// Where the seam emerges from the dunes, expose the same cliff
			// material on the excavated edge instead of stretching the sand.
			if (active_faults && COLOR.b > 0.0 && cell.y > -40.0) {
				float depth = COLOR.b * 200.0;
				float cut = smoothstep(0.0, 1.1, depth);
				vec2 uv_wall = vec2(abs(plane.x) > abs(plane.z) ? location.z : location.x, -location.y);
				vec3 rock = texture(cliff_color, uv_wall * density / float(textureSize(cliff_color, 0).x)).rgb;
				vec3 wall_stone = (0.04 + rock) * fault_beds(cell, chip, distance_m);
				stone = mix(stone, wall_stone * exp(-0.103 * depth), cut);
			}
		}
		stone *= 1.0 + 0.18 * splinter - 0.62 * joint;
		base = mix(base, stone, blend);
		detail = mix(detail, rock_detail, blend);
		roughness = mix(layer.roughness, roughness, blend);
		ground_ao = mix(ground_ao, stone_ao, blend);
	}
	float drift_weight = apply_crossing(location, layer,
			base, detail, roughness, ground_ao);
	AO = ground_ao;
	ALBEDO = base;
	NORMAL = mat3(VIEW_MATRIX) * surface_relief(n, detail);
	ROUGHNESS = roughness;
	SPECULAR = mix(COLOR.g < 0.6 && COLOR.r > 0.58 ? 0.0 : 0.14, 0.2, drift_weight);
	// This replaces scene fog. Only the ground material fades at a crossing.
	FOG = active_faults ? fault_dust(CAMERA_POSITION_WORLD, location, below_lip, weathering)
			: fractured_haze(location.y, length(VERTEX));
}
