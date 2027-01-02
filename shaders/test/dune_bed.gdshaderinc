// All five terrain shaders read the same scans on the same world grid.
// The local erosion masks on rock, salt and mud stay in their own samplers.
uniform sampler2D sand : source_color, repeat_enable, filter_nearest_mipmap;
uniform sampler2D ripples : hint_normal, repeat_enable, filter_nearest_mipmap;
uniform sampler2D occlusion : repeat_enable, filter_nearest_mipmap;
uniform sampler2D roughness_map : repeat_enable, filter_nearest_mipmap;
uniform sampler2D sand_noise : repeat_enable, filter_nearest_mipmap;
uniform sampler2D bedrock : source_color, repeat_enable, filter_nearest_mipmap;
uniform sampler2D bedrock_surface : repeat_enable, filter_nearest_mipmap;
uniform vec4 sand_tint : source_color;
uniform float sand_scale;
uniform vec4 rover_tint : source_color;
uniform float normal_strength;
uniform vec2 wind_offset;
const vec2 WIND = vec2(0.94, -0.341);

vec2 wind_coords(vec2 p) {
	return vec2(dot(p, WIND), dot(p, vec2(-WIND.y, WIND.x)));
}

// Derive the bank mask for grids without authored bank weights.
vec4 dune_banks(vec3 location) {
	vec2 wear_uv = wind_coords(location.xz) * vec2(0.001, 0.0006) + wind_offset;
	float wear = textureLod(sand_noise, wear_uv, 0.0).r;
	return vec4(0.0, 0.0, smoothstep(0.54, 0.84, wear), 1.0);
}

// Reduce the wind detail in compacted material without rescaling the ripples.
void dune_bed(vec3 location, vec3 n, float distance_m, vec4 banks, float loose, float exposure,
		out vec3 base, out vec3 relief, out float roughness, out float cavity) {
	vec2 uv = vec2(location.x, -location.z) * sand_scale;
	base = texture(sand, uv).rgb;
	float fragments = 0.0;
	vec2 cell = vec2(0.0);
	vec2 ripple = texture(ripples, uv).rg * 2.0 - 1.0;
	relief = vec3(ripple.x, 0.0, -ripple.y) * normal_strength;
	roughness = texture(roughness_map, uv).r;
	cavity = texture(occlusion, uv).r;
	float visible = loose * (1.0 - smoothstep(145.0, 390.0, distance_m));
	if (visible > 0.0) {
		// Keep the pattern anchored across streamed chunks. The long ribbons
		// of sorted grains follow the wind, turning slightly on the slopes.
		float density = float(textureSize(sand, 0).x) * sand_scale;
		cell = (floor(location.xz * density) + 0.5) / density;
		vec2 direction = WIND;
		vec2 wind = wind_coords(cell);
		float facing = dot(n.xz, direction);
		float bed = 0.5 + 0.21 * sin(wind.x * 0.061 + wind.y * 0.021 + 6.28 * wind_offset.x)
				+ 0.17 * sin(wind.y * 0.097 + 0.034 * location.y + 6.28 * wind_offset.y);
		float sweep = textureLod(sand_noise, wind * vec2(0.007, 0.015) + wind_offset, 0.0).r - 0.5;
		float across = wind.y + 4.7 * sin(wind.x * 0.048 + 3.5 * bed) + 2.0 * facing + 2.5 * sweep;
		float swale = sin(0.23 * across + 0.035 * wind.x + 2.9 * bed);
		float trail = sin(0.55 * across + 0.078 * wind.x + 1.67 * swale);
		float deposit = 0.5 + 0.11 * swale + 0.07 * trail + 0.46 * (bed - 0.5)
				+ 0.82 * sweep - 0.56 * facing;
		// Red iron dust gives way to pale ochre where it collects in drifts.
		vec3 dust = mix(vec3(0.85, 0.71, 0.68), vec3(1.28, 1.42, 1.48),
				smoothstep(0.08, 0.92, deposit));
		base *= mix(vec3(1.0), dust, visible);
		// Keep the palest drifts and dark basalt out of the warmer midtones.
		float rover_weight = visible * smoothstep(0.65, 0.92, deposit);
		// Wind exposes cool sand below a thin, dusty lip. The sharper
		// hollows on the original dunes pick up some of the same grains.
		float lee = max(banks.r, 0.66 * smoothstep(0.16, 0.44, facing));
		float dark = smoothstep(0.12, 0.88, lee + 0.28 * sweep);
		float lip = smoothstep(0.19, 0.92, banks.g);
		float rock = 0.0;

		float near_detail = loose * (1.0 - smoothstep(38.0, 142.0, distance_m));
		if (near_detail > 0.0) {
			float hollow = textureLod(sand_noise, vec2(wind.x, across) * vec2(0.011, 0.043) + wind_offset, 0.0).r - 0.5;
			// Use the same 128 px mip as airborne sand for the fine grains.
			float grit = textureLod(sand_noise, cell * 0.17 + wind_offset, 2.0).r - 0.5;
			float grain = (textureLod(sand_noise, cell * 0.69 + wind_offset, 2.0).r - 0.5)
					* (1.0 - smoothstep(13.0, 55.0, distance_m));
			float crest = sand_crest(wind.x, across, bed, trail, hollow);
			// Fine sand collects on the lee. Coarse, darker grains and a
			// few stones remain in sheltered hollows at the foot of a dune.
			float trough = 0.44 - deposit + 0.90 * hollow + 0.48 * grit + 0.23 * grain;
			float coarse = exposure * smoothstep(0.14, 0.45, trough) * smoothstep(0.92, 0.995, n.y);
			float strength = near_detail * (1.0 - 0.82 * coarse) * smoothstep(0.9, 0.99, n.y);
			base *= 1.0 + near_detail * (0.35 * grit + 0.36 * grain) + 0.17 * crest * strength;
			// Exposed basaltic sand is darker and more neutral than the dust.
			base *= 1.0 - coarse * near_detail * vec3(0.58, 0.41, 0.20);
			rover_weight = max(rover_weight, coarse * near_detail);
			relief *= 1.0 - near_detail * (0.27 + 0.46 * coarse);
			relief.xz += direction * (0.17 * crest * strength);
			roughness = mix(roughness, 0.82, coarse * near_detail);
			fragments = coarse * loose * (1.0 - smoothstep(13.0, 42.0, distance_m));
			dark = max(dark, 0.46 * coarse * near_detail);
			// Fine branching ripples fall down the slip faces, transverse
			// to the shallower ripples crossing the windward side.
			float slide = near_detail * smoothstep(0.08, 0.78, lee);
			if (slide > 0.001) {
				float fan = wind.y + 0.32 * sin(0.35 * wind.x + 0.48 * across) + 0.83 * hollow;
				float ribs = sin(6.2 * fan + 3.3 * trail) + 0.62 * sin(9.3 * fan + 4.1 * swale);
				ribs *= (0.28 + 0.72 * smoothstep(-0.16, 0.24, hollow + sweep))
						* (1.0 - smoothstep(34.0, 105.0, distance_m));
				relief = mix(relief, vec3(-direction.y, 0.0, direction.x) * 0.12 * ribs, 0.78 * slide);
				base *= 1.0 + slide * (0.092 * ribs - 0.06 * crest + 0.36 * hollow);
				dark *= 1.0 - 0.31 * slide * smoothstep(0.0, 0.28, hollow + 0.35 * grit);
			}
			rock = exposure * smoothstep(0.28, 0.89, banks.b + 0.54 * hollow + 0.32 * grit + 0.16 * grain)
					* near_detail * smoothstep(0.93, 0.99, n.y);
			fragments = max(fragments, rock * (1.0 - smoothstep(18.0, 60.0, distance_m)));
		}
		vec3 tint = mix(sand_tint.rgb, rover_tint.rgb, rover_weight);
		tint = mix(tint, vec3(0.23, 0.68, 1.24), 0.94 * dark * visible);
		tint = mix(tint, vec3(1.65, 1.32, 1.26), lip * visible * 0.91);
		base *= tint;
		if (rock > 0.001) {
			// Use the cracked stone scan at the same texel density as the sand.
			vec2 rock_uv = vec2(location.x, -location.z) * density / vec2(textureSize(bedrock, 0));
			vec4 slab = texture(bedrock, rock_uv);
			vec4 wear = texture(bedrock_surface, rock_uv);
			float bare = smoothstep(0.02, 0.94, rock + (slab.a - 0.5) * 2.0 * rock * (1.0 - rock));
			float cap = smoothstep(0.28, 0.71, slab.a + 0.29 * sweep);
			vec3 shale = mix(vec3(0.38, 0.43, 0.57), vec3(1.54, 0.76, 0.48), cap);
			shale *= (0.034 + dot(slab.rgb, vec3(0.27, 0.52, 0.14))) * (0.49 + 0.56 * wear.a);
			base = mix(base, shale, bare);
			relief = mix(relief, vec3(wear.r - 0.5, 0.0, 0.5 - wear.g) * 1.52, bare);
			roughness = mix(roughness, wear.b, bare);
			cavity = mix(cavity, wear.a, bare);
		}
	} else {
		base *= sand_tint.rgb;
	}
	if (fragments > 0.01) {
		base = fine_gravel(cell, base, fragments);
	}
}
