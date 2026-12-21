shader_type spatial;

uniform sampler2D sand : source_color, repeat_enable, filter_nearest;
uniform sampler2D ripples : hint_normal, repeat_enable, filter_nearest;
uniform sampler2D weathering : repeat_enable, filter_nearest;
uniform vec4 sand_tint : source_color;
uniform float sand_scale;
uniform vec4 atmosphere; // RGB haze and its density

varying vec3 location;
varying vec3 surface_normal;

void vertex() {
	location = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	surface_normal = MODEL_NORMAL_MATRIX * NORMAL;
}

void fragment() {
	vec3 n = normalize(surface_normal);
	vec2 uv = vec2(location.x, -location.z) * sand_scale;
	vec3 base = texture(sand, uv).rgb * sand_tint.rgb;
	vec2 wave = texture(ripples, uv).rg * 2.0 - 1.0;
	vec3 detail = vec3(wave.x, 0.0, -wave.y);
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
		float sand_cover = 0.0;
		vec3 stone = vec3(0.0);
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
			// The same red sand drifts across the plates. Scoured areas expose
			// darker iron-rich rock without a separate colour band at the border.
			float drift = smoothstep(0.20, 0.78, grain + (COLOR.b - 0.5) * 0.30 + 0.14 * sin(p.y * 0.015));
			stone = base * mix(vec3(0.63, 0.48, 0.54), vec3(1.06, 1.15, 1.03), drift);
			stone *= 0.68 + 0.20 * COLOR.b + 0.28 * chip + 0.16 * dust;
			// Wind-scoured streaks and mineral veins in the worn top surface.
			float seam = 0.5 + 0.16 * sin(dot(p, vec2(-0.35, 0.42)) + 3.2 * bed)
					+ 0.13 * sin(p.y * 0.65 + sin(p.x * 0.59)) + 0.18 * (chip - 0.5);
			float crack = 1.0 - smoothstep(0.0, 0.016, abs(seam - 0.53));
			float branch = 1.0 - smoothstep(0.0, 0.018, abs(chip - 0.48));
			branch *= 1.0 - smoothstep(0.0, 0.10, abs(seam - 0.53));
			float near = 1.0 - smoothstep(12.0, 60.0, distance_m);
			stone *= 1.0 - (0.55 * crack + 0.25 * branch) * smoothstep(0.32, 0.60, grain) * near;
			stone *= 1.0 - 0.18 * smoothstep(0.58, 0.65, grain + 0.1 * (dust - 0.5));
			float exposed = 1.0 - smoothstep(0.61, 0.95, COLOR.g + 0.34 * (chip - 0.5));
			stone *= mix(1.0, 0.25 + 0.48 * strata + 0.48 * dust, exposed);
			sand_cover = 0.55 * drift * (1.0 - exposed) * (1.0 - wall);
		}
		if (COLOR.g > 0.0 && wall > 0.0) {
			// Weathered sandstone at the rim fades to dark umber at depth.
			float depth = max(0.0, face.y);
			float shelf = cell.y + 1.24 * bed + 0.31 * chip + 0.12 * dust;
			float layer = texture(weathering, vec2(face.x * 0.009, shelf * 0.19)).r;
			float ledge = texture(weathering, vec2(face.x * 0.016, shelf * 0.64)).r;
			float ridge = smoothstep(0.12, 0.83, layer + 0.34 * (ledge - 0.5) + 0.38 * (chip - 0.5));
			float recess = 1.0 - smoothstep(0.0, 0.10, abs(COLOR.g - 0.44));
			vec3 rock = mix(vec3(0.050, 0.013, 0.009), vec3(0.185, 0.060, 0.028), ridge);
			rock *= (0.28 + 0.47 * strata + 0.64 * dust) * (1.0 - 0.38 * recess) * exp(-depth * 0.14);
			stone = mix(stone, rock, wall);
			strata = mix(strata, ledge, 0.68 * wall);
			EMISSION = vec3(0.019, 0.007, 0.005) * smoothstep(1.0, 14.0, depth) * exp(-depth * 0.045);
		}
		if (COLOR.g == 0.0) {
			// Unplated terrain includes the distant spires and the chasm floor.
			stone = vec3(0.014, 0.005, 0.003) * (0.35 + chip + 0.52 * strata);
			blend = smoothstep(0.49, 0.89, coverage);
			vec3 ridge = mix(vec3(0.072, 0.020, 0.013), vec3(0.29, 0.086, 0.043), grain);
			ridge *= (0.55 + 0.24 * strata + 0.52 * chip) * (0.45 + 0.9 * max(n.y, 0.0));
			stone = mix(stone, ridge, smoothstep(19.0, 39.0, height));
			stone *= exp(-COLOR.b * 24.0);
			blend = max(blend, smoothstep(0.0, 0.05, COLOR.b));
		}
		stone *= 1.0 + 0.18 * splinter - 0.62 * joint;
		base = mix(base, stone, blend);
		vec3 rock_detail = vec3(chip - 0.5, strata - 0.5, dust - 0.5) * 0.45;
		detail = mix(detail, rock_detail, blend * (1.0 - sand_cover));
	}
	ALBEDO = base;
	NORMAL = mat3(VIEW_MATRIX) * normalize(n + detail - dot(n, detail) * n);
	ROUGHNESS = 0.96;
	SPECULAR = COLOR.g < 0.6 && COLOR.r > 0.58 ? 0.0 : 0.14;
	// At great depth, sky fog should not reveal the distant floor.
	float buried = smoothstep(5.0, 65.0, -location.y);
	float haze = (1.0 - exp(-atmosphere.a * length(VERTEX))) * (1.0 - buried);
	// Weight the two fog colours by opacity so the sky cannot make a bright band.
	vec3 tint = atmosphere.rgb * haze + vec3(0.005, 0.002, 0.003) * buried;
	FOG = vec4(tint / max(0.0001, haze + buried), haze + buried);
}
