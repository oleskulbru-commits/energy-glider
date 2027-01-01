shader_type spatial;

#include "res://shaders/test/terrain_normals.gdshaderinc"
#include "res://shaders/test/desert_sediment.gdshaderinc"

uniform sampler2D weathering : repeat_enable, filter_nearest;
uniform sampler2D salt_color : source_color, repeat_enable, filter_nearest_mipmap;
uniform sampler2D salt_surface : repeat_enable, filter_nearest_mipmap;
uniform sampler2D mud_color : source_color, repeat_enable, filter_nearest_mipmap;
uniform sampler2D mud_surface : repeat_enable, filter_nearest_mipmap;

#include "res://shaders/test/campaign_ground.gdshaderinc"
uniform float high_water;
uniform float lake_floor;
uniform bool weathered_crust = false;
#include "res://shaders/test/salt_light.gdshaderinc"
uniform sampler2D brine_sky : repeat_disable, filter_nearest;
uniform mat3 sky_view;
uniform bool sky_ready = false;
uniform vec3 brine_wind; // Integrated XZ drift and strength.
uniform vec4 board; // Ground position and contact-weighted heading.

varying vec2 ground;
varying float height_m;
varying vec4 regions;
varying float dune_wear;

void vertex() {
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	ground = world.xz;
	height_m = world.y;
	// Use the Dunes vertex mask on exposed sand. COLOR stores lake deposits.
	dune_wear = dune_banks(world).b * (1.0 - COLOR.r);
	regions = salt_regions(-world.x);
	// The cover grid is already rotated and scaled onto these vertices.
	// A little of the bank light reaches just beyond each contact shadow.
	float contact = UV.y * COLOR.r;
	float fringe = contact * (1.0 - contact);
	float depth = smoothstep(0.21, 0.41, lake_floor - world.y);
	float crust = smoothstep(0.12, 0.82, COLOR.g + 0.21 - 1.09 * COLOR.b);
	float mud = smoothstep(0.0, 0.38, COLOR.g) * (1.0 - smoothstep(0.70, 0.96, COLOR.b));
	float tone = mix(COLOR.r * mix(mud, 2.0, crust), 3.0 + depth, smoothstep(0.28, 0.66, UV2.x));
	vec3 bed = salt_bounce(regions) * bed_color(tone);
	float open = 0.15 + 0.065 * regions.x + 0.11 * regions.w;
	indirect.rgb = COLOR.r * (bed * (open + 0.36 * fringe) + works_sky * (0.12 + 0.17 * regions.w));
	indirect.a = 1.0 - contact * (0.78 + 0.14 * regions.z);
}

// Jitter the individual salt polygons independently of the tiled scans.
// The two nearest sites give both the seam distance and its cross slope.
vec2 site(vec2 id) {
	vec3 h = fract(id.xyx * vec3(0.1031, 0.1030, 0.0973));
	h += dot(h, h.yzx + 33.33);
	return 0.12 + 0.76 * fract((h.xx + h.yz) * h.zy);
}

vec3 joints(vec2 at) {
	vec2 cell = floor(at);
	vec2 local = fract(at);
	vec2 first = vec2(4.0);
	vec2 second = vec2(5.0);
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 offset = vec2(float(x), float(y));
			vec2 delta = offset + site(cell + offset) - local;
			float d = dot(delta, delta);
			if (d < dot(first, first)) {
				second = first;
				first = delta;
			} else if (d < dot(second, second)) {
				second = delta;
			}
		}
	}
	vec2 normal = normalize(first - second);
	return vec3(dot(first + second, -0.5 * normal), normal);
}

// Blend random slopes in world space so the wind carries continuous
// patches of ripples across the lake, independent of the salt scan tile.
vec2 brine_swell(vec2 p) {
	vec2 id = floor(p);
	vec2 t = smoothstep(vec2(0.0), vec2(1.0), fract(p));
	vec2 a = mix(site(id), site(id + vec2(1.0, 0.0)), t.x);
	vec2 b = mix(site(id + vec2(0.0, 1.0)), site(id + vec2(1.0)), t.x);
	return mix(a, b, t.y) - 0.5;
}

// Only the thin film is smooth enough to resolve the sky. Sample every
// reflected ray from the very same world texel as the mineral underneath.
vec3 reflected_sky(vec2 p, float y, vec3 eye, float grain, float footprint, out float weight) {
	vec2 wave_p = p - brine_wind.xy;
	vec2 q = vec2(dot(wave_p, vec2(0.88, 0.47)), dot(wave_p, vec2(-0.47, 0.88)));
	// Bend the short ripples around the swell. Fade each scale as the
	// ground covered by a screen pixel grows towards the horizon.
	vec2 swell = brine_swell(q * vec2(0.46, 0.27));
	vec2 chop = brine_swell(q * vec2(2.25, 0.97) + 1.9 * swell);
	swell *= 1.0 - smoothstep(0.75, 2.4, footprint);
	chop *= 1.0 - smoothstep(0.16, 0.66, footprint);
	float grit = (grain - 0.5) * (1.0 - smoothstep(0.05, 0.20, footprint));
	vec2 wave = (1.9 * swell + vec2(3.7, 2.6) * chop) * (0.0042 * brine_wind.z) + 0.008 * grit;
	vec3 incident = normalize(vec3(p.x, y, p.y) - eye);
	vec3 ray = reflect(incident, normalize(vec3(wave.x, 1.0, wave.y)));
	vec3 clip = sky_view * ray;
	vec2 uv = 0.5 + clip.xy / max(clip.z, 0.001);
	// Use the flat water angle for the horizon fade. A passing crest
	// should bend the image without switching the reflection on and off.
	weight = smoothstep(0.012, 0.087, -incident.y) * (0.40 + 0.45 * pow(1.0 - ray.y, 2.0));
	// Limit bloom without clipping the low sun's blue halo to white.
	vec3 sky = textureLod(brine_sky, uv, 0.0).rgb;
	float peak = max(sky.r, max(sky.g, sky.b));
	return sky * (1.7 / max(1.7, peak)) * vec3(0.84, 0.94, 0.98);
}

void fragment() {
	vec3 n = mat3(INV_VIEW_MATRIX) * NORMAL;
	vec3 pos = vec3(ground.x, height_m, ground.y);
	float loose = 1.0 - COLOR.r * dot(regions, vec4(0.46, 0.62, 0.18, 1.0));
	loose *= 1.0 - COLOR.r * smoothstep(0.30, 0.65, UV2.x);
	GroundSand layer = ground_sand(pos, n, length(VERTEX), COLOR.r, loose, vec4(0.0, 0.0, dune_wear, 0.0));
	vec3 base = layer.color;
	vec2 slope = layer.relief.xz * vec2(1.0, -1.0);
	float roughness = layer.roughness;
	float ground_ao = layer.cavity;
	float specular = 0.2;
	vec3 sky_light = vec3(0.0);
	float footprint = length(fwidth(ground));
	float slope_m = fwidth(height_m);
	if (COLOR.r > 0.0) {
		// 128 px of dune sand cover 5 m. Each 256 px scan covers 10 m.
		float density = float(textureSize(sand, 0).x) * sand_scale;
		vec2 p = (floor(ground * density) + 0.5) / density;
		vec2 tile = vec2(ground.x, -ground.y) * (density / float(textureSize(salt_color, 0).x));
		vec4 salt = texture(salt_color, tile);
		vec4 crystals = texture(salt_surface, tile);
		vec4 mud = texture(mud_color, tile);
		vec4 clay = texture(mud_surface, tile);

		// Elongated drifts of iron dust interrupt the crust. Preserve the
		// broad washes when individual cracks become smaller than a pixel.
		vec2 wind = vec2(dot(p, vec2(0.88, 0.47)), dot(p, vec2(-0.47, 0.88)));
		float patch = texture(weathering, p * 0.012).r;
		wind.y += 1.55 * sin(wind.x * 0.064 + 4.0 * COLOR.a) + 1.28 * (patch - 0.5);
		float streak = texture(weathering, wind * vec2(0.006, 0.031)).r;
		float powder = texture(weathering, p * sand_scale).r;
		float grain = 0.46 * patch + 0.36 * streak + 0.18 * powder;
		float streaks = smoothstep(0.64, 0.88, streak + 0.22 * (powder - 0.5) + 0.24 * (patch - 0.5));
		float silt = COLOR.b + 1.04 * (grain - 0.5) + 0.25 * (0.5 - salt.a) + 0.145 * streaks;
		float coverage = smoothstep(0.18, 0.78, COLOR.r + 0.5 * (grain - 0.5));
		float crust = smoothstep(0.12, 0.82, COLOR.g + 0.21 - 1.09 * silt);
		float drift = smoothstep(0.70, 0.96, silt + 0.18 * streak - 0.16 * COLOR.g);

		// Wind and erosion break up the high-water mark and the two lower
		// shorelines left as the water receded. Follow elevation, not radius.
		float depth = high_water - height_m + 0.13 * (grain - 0.5);
		float strand = min(abs(depth), min(abs(depth - 2.53), abs(depth - 3.09)));
		float lace = (1.0 - smoothstep(0.025, 0.115 + 0.3 * slope_m, strand))
				* smoothstep(0.24, 0.59, grain) * (1.0 - smoothstep(0.08, 0.35, slope_m));
		coverage = max(coverage, lace * smoothstep(0.0, 0.14, COLOR.r));
		crust = max(crust, lace * 0.92);
		float mineral = COLOR.a + (grain - 0.5) * 0.35;
		vec3 tint = mix(vec3(0.69, 0.78, 0.83), vec3(1.09, 1.03, 0.90),
				smoothstep(0.08, 0.48, mineral));
		tint = mix(tint, vec3(1.02, 0.69, 0.64), smoothstep(0.58, 0.92, mineral));
		vec3 chalk = salt.rgb * vec3(1.90, 1.97, 2.09) + vec3(0.125, 0.134, 0.145);
		chalk *= tint * (1.0 + 0.24 * lace);
		chalk *= mix(vec3(1.02, 1.03, 1.04), vec3(0.89, 0.65, 0.53), smoothstep(0.08, 0.68, silt));
		chalk *= (0.58 + 0.49 * crystals.a) * (0.87 + 0.24 * patch);
		vec3 earth = mud.rgb * vec3(1.32, 1.10, 0.94) * (0.45 + 0.60 * clay.a);
		earth *= 0.74 + 0.46 * streak + 0.32 * (mud.a - 0.5);
		vec3 bed = mix(earth, chalk, crust);
		vec2 relief = mix(clay.rg - 0.5, crystals.rg - 0.5, crust) * 1.12;

		// Thin salt rims trace the falling water level. Small islands of dry
		// crust interrupt the reflection, especially at the receding edges.
		float pool = UV2.x + 0.43 * (grain - 0.5) + 0.18 * (salt.a - 0.5);
		float damp = crust * smoothstep(0.04, 0.53, pool);
		float film = crust * smoothstep(0.40, 0.61, pool);
		float rim = 1.0 - smoothstep(0.018, 0.13, abs(pool - 0.385));
		bed = mix(bed, chalk * 1.32, 0.72 * rim * crust);
		float detail = 1.0 - smoothstep(0.12, 0.66, footprint);
		float shoulder_mask = 0.0;
		if (detail > 0.0 && crust > 0.0) {
			// Old plates and younger deposits meet in bands of wind-scoured
			// powder. Change the size of the cells, never the scan UV scale.
			float age = UV2.y + 0.26 * (patch - 0.5);
			float old = smoothstep(0.55, 0.87, age);
			float cell_m = age > 0.5 ? 4.65 : 1.85;
			vec2 warp = 0.29 * vec2(patch, streak) + 0.054 * vec2(powder, salt.a);
			warp += 0.046 * sin(p * vec2(1.24, 1.63) + p.yx * 0.79 + 2.0 * patch);
			vec3 seam = joints(p / cell_m + warp);
			float d = cell_m * seam.x;
			float shoulder = d - (0.04 + 0.048 * powder + 0.057 * old);
			float bank = 1.0 - smoothstep(0.01, 0.14 + 0.12 * old, abs(shoulder));
			float fissure = 1.0 - smoothstep(0.012, 0.042 + 0.042 * old, d);
			float exposed_rim = smoothstep(0.03, 0.17, abs(age - 0.5));
			float intact = crust * detail * exposed_rim * smoothstep(0.16, 0.55, 0.65 * patch + 0.35 * powder);
			float protrusion = intact * bank * (1.0 - smoothstep(0.49, 1.42, pool + 0.15 * powder));
			shoulder_mask = intact * bank;
			film *= 1.0 - protrusion;
			damp *= 1.0 - protrusion;
			bed = mix(bed, chalk * 1.15, 0.40 * (1.0 - exposed_rim) * crust);
			bed *= 1.0 + intact * ((0.38 + 0.20 * old) * bank - 0.88 * fissure);
			bed = mix(bed, base * 0.76, intact * fissure * smoothstep(0.16, 0.53, silt));
			relief += seam.yz * vec2(1.0, -1.0) * clamp(shoulder * 10.0, -0.68, 0.68) * bank * intact;
		}
		float lee = smoothstep(0.18, 0.92, UV.x + 0.48 * (grain - 0.5)) * coverage;
		float dry = clamp(mix(clay.b, crystals.b, crust), 0.56, 0.96);
		// Evaporation leaves raised, chalky margins around shallow patches
		// of iron-rich mud. Preserve the smooth brine, seams and shorelines.
		float weather = detail * crust * (1.0 - film) * (1.0 - 0.76 * damp);
		if (weathered_crust && weather > 0.001) {
			float hollow = texture(weathering, p * 0.048).r - 0.5;
			float fines = (texture(weathering, p * sand_scale * 4.0).r - 0.5)
					* (1.0 - smoothstep(0.025, 0.16, footprint));
			float across = wind.y + 2.3 * sin(wind.x * 0.066 + 3.2 * COLOR.a) + 1.7 * hollow;
			float trail = sin(0.56 * across + 0.087 * wind.x + 2.5 * patch);
			// Break the wind streaks into pockets along the height and AO
			// contours of the salt scan. The largest cells are the oldest.
			float erosion = 0.71 * hollow + 0.26 * (powder - 0.5) + 0.088 * trail
					+ 0.39 * (silt - 0.24) + 0.10 * (UV2.y - 0.5)
					+ 0.82 * (0.51 - salt.a) + 0.24 * (0.72 - crystals.a) + 0.12 * fines;
			// Chipped salt casts a narrow shadow on the inside of the lip.
			float chip = smoothstep(0.32, 0.75, powder + 1.3 * (salt.a - 0.51) + 0.55 * fines);
			float margin = 1.0 - smoothstep(0.0, 0.068, abs(erosion - 0.045));
			float lip = 1.0 - smoothstep(0.0, 0.042, abs(erosion - 0.113));
			float scoured = smoothstep(0.06, 0.24, erosion);
			float bare = weather * scoured * (1.0 - shoulder_mask) * (1.0 - max(lace, rim));
			vec3 clay_tint = mix(vec3(1.21, 1.46, 1.65), vec3(1.12, 0.89, 0.76),
					smoothstep(0.18, 0.66, silt));
			bed = mix(bed, earth * clay_tint, bare * 0.81);
			float edges = (0.37 * margin - 0.27 * lip) * (1.0 - shoulder_mask) + 0.24 * shoulder_mask;
			bed *= 1.0 + weather * (edges * (0.45 + chip) + 0.40 * fines + 0.53 * (crystals.a - 0.72));
			relief = mix(relief, (clay.rg - 0.5) * 1.65, bare * 0.64);
			dry = mix(dry, clay.b, bare);
			// Loose powder catches in the lee of the low mineral ridges.
			float crest = sand_crest(wind.x, across, patch, trail, hollow);
			float dust = weather * smoothstep(0.23, 0.63, silt) * (1.0 - scoured);
			bed *= 1.0 + 0.16 * dust * crest;
			relief += vec2(0.88, -0.47) * (0.16 * dust * crest);
		}
		bed = mix(bed, chalk * 1.34, lee);
		damp *= 1.0 - lee;
		film *= 1.0 - lee;
		relief *= 1.0 - 0.64 * lee;
		// Redistribute loose sand only on dry ground. Protect the brine,
		// raised salt rims and the white tails downwind of the machinery.
		if (region_fade > 0.0 && pool < 0.40) {
			// Fade out before the first reflective texel, even on a chipped rim.
			float bare = (1.0 - smoothstep(0.12, 0.40, pool)) * (1.0 - lee) * (1.0 - max(lace, rim));
			float channel = smoothstep(0.24, 0.71, silt + 0.33 * (streak - 0.5));
			float shore = 1.0 - dot(regions, vec4(1.0));
			// Shoreline drifts thin to powder, compact around the pumps, then
			// break into narrow streamers that disappear under the final lake.
			float deposits = channel * (0.63 * shore + 0.34 * regions.x + 0.75 * regions.y);
			if (regions.z > 0.0) {
				// Thin strands unravel along the wind on the garden shelves.
				// Lose the narrowest ridges first as they recede below a pixel.
				float curl = sin(0.96 * wind.y + 0.063 * wind.x + 3.6 * patch + 0.69 * powder);
				float strands = mix(0.44, smoothstep(-0.38, 0.65, curl), detail);
				deposits += regions.z * streaks * smoothstep(0.12, 0.54, silt) * (0.16 + 0.74 * strands);
			}
			float retained = dot(regions, vec4(0.58, 1.0, 0.34, 0.0)) + shore;
			drift = mix(drift, max(drift * retained, deposits), bare);
			float frost = regions.x * coverage * bare * (0.22 + 0.25 * powder);
			base = mix(base, chalk, frost);
			float packed = regions.y * coverage * bare;
			base = mix(base, earth * vec3(0.56, 0.51, 0.48), 0.54 * packed);
			slope *= 1.0 - 0.35 * frost - 0.54 * packed;
			roughness = mix(roughness, 0.78, packed);
		}
		float exposed = coverage * (1.0 - drift);
		base = mix(base, bed * (1.0 - 0.26 * damp - 0.24 * film), exposed);
		slope = mix(slope, relief * (1.0 - 0.81 * damp - 0.16 * film), exposed);
		roughness = mix(roughness, mix(dry, 0.47, damp), exposed);
		ground_ao = mix(ground_ao, 1.0, exposed);
		// The mirror already contains the sun. Fade out the mineral highlight
		// with wetness even beyond the mirror's range to avoid a second sun.
		specular = mix(specular, 0.16 * (1.0 - damp), exposed);
		if (sky_ready && film > 0.0 && -VERTEX.z < 210.0) {
			float weight;
			vec3 reflected = reflected_sky(p, height_m, CAMERA_POSITION_WORLD, powder, footprint, weight);
			weight *= film * exposed * (1.0 - smoothstep(89.0, 210.0, -VERTEX.z));
			// The deck blocks a sliver of sky directly below it. Release the
			// contact shadow as soon as the board leaves the hover band.
			vec2 under = p - board.xy;
			under -= board.zw * clamp(dot(under, board.zw), -1.15, 1.15);
			float shadow = dot(board.zw, board.zw) * (1.0 - smoothstep(0.03, 1.35, dot(under, under)));
			weight *= 1.0 - 0.59 * shadow;
			base *= 1.0 - 0.43 * shadow;
			sky_light = reflected * weight;
			base *= 1.0 - weight;
		}
	}
	vec3 bump = vec3(slope.x, 0.0, -slope.y);
	float drift_weight = apply_crossing(pos, layer,
			base, bump, roughness, ground_ao);
	float contact = (1.0 - indirect.a) * (1.0 - drift_weight);
	AO = ground_ao * (1.0 - contact);
	NORMAL = mat3(VIEW_MATRIX) * surface_relief(n, bump);
	ALBEDO = base * (1.0 - 0.54 * contact);
	// Reflection already owns part of the light budget. Only illuminate
	// the remaining diffuse base, keeping the reflected sun untouched.
	EMISSION = (sky_light + base * indirect.rgb * ground_ao * indirect.a) * (1.0 - drift_weight);
	ROUGHNESS = roughness;
	SPECULAR = mix(specular, 0.2, drift_weight);
}
