shader_type sky;
render_mode use_quarter_res_pass;

#include "res://shaders/mars_atmosphere.gdshaderinc"

// These fields drive continuous density, lighting and rain. Keep the
// separate nearest-sampled weather texture for the surfaces of the moons.
uniform sampler3D vapor : repeat_enable, filter_linear;
uniform sampler2D coverage : repeat_enable, filter_linear;
uniform sampler2D cloud_weather : repeat_enable, filter_linear_mipmap;
uniform mat4 cloud_view = mat4(0.0);
// Wind displacement XZ in metres, cloud scale and weather tile size.
uniform vec4 storm_map = vec4(0.0, 0.0, 560.0, 6144.0);
uniform vec2 rain_wind = vec2(1.0, 0.0);
uniform float moisture;
uniform float sheet_lightning;

vec3 atmosphere(vec3 ray, vec2 eye, float day) {
	float h = max(0.0, ray.y);
	float facing = smoothstep(-0.8, 0.8, dot(ray, sun_direction));
	float low = 1.0 - smoothstep(0.02, 0.33, sun_direction.y);
	vec3 shelf = mix(vec3(0.214, 0.123, 0.183), vec3(0.096, 0.306, 0.338), day);
	vec3 upper = mix(zenith_color.rgb, shelf, exp(-4.1 * max(0.0, h - 0.132)));
	vec3 haze = mix(vec3(0.617, 0.378, 0.309), vec3(0.52, 0.478, 0.447), day);
	float dusk = 1.0 - smoothstep(0.02, 0.165, sun_direction.y);
	haze = mix(haze, vec3(0.78, 0.196, 0.10), dusk * 0.83);
	haze += vec3(0.11, 0.022, 0.005) * low * facing;

	// Gusts raise and thicken the haze. At zero elevation even the
	// brightest airborne dust resolves to the color of the far dunes.
	float lift = dust_lift(ray.xz, eye);
	float height = h / (0.18 + 0.044 * dust_flow.z + 0.024 * facing + 0.032 * lift);
	vec3 air = mix(upper, haze, exp(-1.21 * height * height));
	air = mix(air, horizon_color.rgb, exp(-h * (12.9 - 3.0 * dust_flow.z - 3.8 * lift)));
	float offset = (h - 0.041 - 0.016 * lift) * 26.0;
	float stream = exp(-offset * offset) * smoothstep(0.0, 0.034, h);
	air += vec3(0.052, 0.034, 0.015) * stream * max(0.0, 0.9 * dust_flow.z + lift);
	vec3 night = mix(zenith_color.rgb, horizon_color.rgb, exp(-6.4 * h));
	return mix(air, night, smoothstep(0.2, 0.65, local_night)) * smoothstep(-0.28, 0.0, ray.y);
}

float storm(vec2 xz) {
	return textureLod(coverage, xz * (storm_map.z / storm_map.w), 0.0).a;
}

float folds(vec3 p) {
	vec3 a = sin(p + 0.73 * sin(p.yzx * 1.35));
	return dot(a, cos(p.zxy + 1.15 * a.yzx)) * 0.34;
}

// Shape a shallow, turbulent deck around the same maxima that darken the sand.
float density(vec3 p, float cover, float roll_strength) {
	vec3 q = p + vec3(0.0007, 0.0, 0.0014) * wind_seconds;
	float broad = folds(q * vec3(3.4, 3.46, 2.8) + vec3(0.31, 0.89, 0.73));
	float lobes = folds(q * vec3(7.5, 8.9, 8.6) + 0.54);
	q = vec3(dot(q, vec3(0.82, 0.238, 0.521)), dot(q, vec3(0.20, -0.969, 0.117)),
			dot(q, vec3(-0.531, -0.008, 0.84)));
	float rolls = textureLod(vapor, q * vec3(1.17, 1.73, 1.13) + 0.2, 0.0).r;
	float base = 0.695 + 0.035 * sin(p.z * 1.9 + p.x * 2.3);
	float depth = p.y - base;
	float profile = 0.11 * smoothstep(-0.055, 0.08, depth) - 0.84 * max(depth - 0.105, 0.0);
	return 0.23 * broad + 0.16 * lobes + roll_strength * (rolls - 0.5) + 0.33 * cover
			+ profile - 0.424 + moisture * 0.05 - 1.69 * max(0.0, -depth);
}

vec4 storm_clouds(vec3 eye, vec3 ray, vec3 air, float day, float bright, float footprint) {
	const int STEPS = 52;
	// The 3D noise has no mip chain. As one pixel spans more of the
	// cloud deck, ease out fine erosion first, then the larger rolls.
	float rolls = mix(0.22, 0.045, smoothstep(0.015, 0.16, footprint));
	float erosion_strength = mix(0.122, 0.014, smoothstep(0.008, 0.078, footprint));
	float start = max(0.0, (0.53 - eye.y) / ray.y);
	float end = min(7.5, (1.43 - eye.y) / ray.y);
	float stride = max(0.0, (end - start) / float(STEPS));
	// Break up coherent sample rows on long grazing rays.
	float ripple = 0.12 * sin(116.0 * ray.x + 103.0 * ray.z + 3.0 * sin(80.0 * ray.y));
	float facing = max(0.0, dot(ray, sun_direction));
	float rim = pow(facing, 10.0);
	vec3 key = normalize(sun_direction + vec3(0.0, 0.23, 0.0));
	vec3 cold = mix(vec3(0.064, 0.032, 0.097), vec3(0.101, 0.139, 0.179), day);
	vec3 warm = mix(vec3(1.5, 0.319, 0.091), vec3(1.23, 1.015, 0.782), day);
	vec4 layer = vec4(0.0);
	for (int i = 0; i < STEPS; i++) {
		float d = start + (float(i) + 0.5 + ripple) * stride;
		vec3 p = eye + ray * d;
		float cover = storm(p.xz);
		if (cover < 0.28) { continue; }
		float field = density(p, cover, rolls) - 0.11 * (1.0 - smoothstep(1.2, 2.25, d));
		if (field <= -0.028 - 0.5 * erosion_strength) { continue; }
		float erosion = textureLod(vapor, (p + p.yzx * 0.49) * 2.38 + wind_seconds * 0.001, 0.0).r;
		field += (erosion - 0.5) * erosion_strength;
		float opacity = smoothstep(-0.028, 0.112, field) * smoothstep(0.28, 0.54, cover);
		opacity *= 1.0 - smoothstep(4.4, 7.5, d);
		if (opacity < 0.005) { continue; }
		// Keep subpixel noise out of the longer shadow samples.
		float nearshade = max(0.0, density(p + key * 0.135, cover, rolls * 0.56));
		vec3 far_point = p + key * 0.41;
		float farshade = max(0.0, density(far_point, storm(far_point.xz), rolls * 0.34));
		float sun = exp(-8.0 * nearshade - 5.75 * farshade - 3.4 * max(field, 0.0));
		float top = smoothstep(0.6, 1.4, p.y);
		vec3 tint = mix(cold * (0.71 + top), warm, sun * (0.4 + 0.52 * top));
		tint += warm * (0.36 + 0.53 * rim) * sun * sun;
		tint = mix(vec3(0.018, 0.025, 0.079) + sun * vec3(0.16, 0.06, 0.092), tint, bright);
		float core = smoothstep(0.86, 1.0, cover) * smoothstep(2.6, 4.4, d);
		tint += vec3(0.33, 0.34, 0.53) * sheet_lightning * core * (1.0 - sun);
		float scatter = smoothstep(2.36, 6.97, d) * 0.55 + 0.16 * (1.0 - smoothstep(0.12, 0.34, ray.y));
		tint = mix(tint, air, scatter);
		float alpha = 1.0 - exp(-17.0 * opacity * stride);
		layer += (1.0 - layer.a) * alpha * vec4(tint, 1.0);
		if (layer.a > 0.989) { break; }
	}
	return layer * smoothstep(0.096, 0.235, ray.y);
}

// Wind shears the rain farther downwind as it falls. Only the coolest,
// densest parts of the deck precipitate. The dry air consumes it in midair.
float virga(vec3 eye, vec3 ray) {
	if (ray.y >= 0.63) { return 0.0; }
	float start = max(0.0, (0.21 - eye.y) / ray.y);
	float end = min(5.8, (0.78 - eye.y) / ray.y);
	float stride = max(0.0, end - start) / 24.0;
	float fall = 0.0;
	for (int i = 0; i < 24; i++) {
		float d = start + (float(i) + 0.5) * stride;
		vec3 p = eye + d * ray;
		vec2 source = p.xz - rain_wind * (1.8 * pow(max(0.0, 0.72 - p.y), 2.0));
		float core = smoothstep(0.88, 1.0, storm(source));
		if (core == 0.0) { continue; }
		float band = textureLod(cloud_weather, source * 0.115, 0.0).r;
		float tail = 0.21 + 0.19 * (1.0 - band);
		float fade = smoothstep(tail, tail + 0.15, p.y) * (1.0 - smoothstep(0.64, 0.79, p.y));
		fall += core * fade * smoothstep(0.37, 0.68, band) * (1.0 - smoothstep(3.1, 5.8, d));
	}
	// Thin, stretched filaments across the curtain. Sample on a cylinder
	// so looking through north never reveals an angular texture seam.
	vec2 bearing = normalize(ray.xz);
	float drop = max(0.0, 0.29 - ray.y);
	float curl = 0.011 * sin(24.0 * ray.y + 8.0 * bearing.y) + 0.004 * sin(59.0 * ray.y + 17.0 * bearing.x);
	vec2 streak = normalize(bearing - rain_wind * (0.17 * drop + 2.25 * drop * drop) + curl);
	vec2 drift = vec2(0.00054, 0.00083) * wind_seconds;
	float bands = textureLod(cloud_weather, streak * 0.92 + drift, 0.0).r;
	float thread = textureLod(cloud_weather, streak * 3.1 + drift, 0.0).r;
	float strands = smoothstep(0.29, 0.75, 0.60 * bands + 0.40 * thread);
	float tail = smoothstep(0.044 + 0.065 * (1.0 - bands), 0.144, ray.y);
	float density_fade = (1.0 - exp(-fall * stride * 3.8)) * (1.0 - smoothstep(0.32, 0.63, ray.y));
	return density_fade * (0.12 + 0.88 * strands) * tail;
}

void sky() {
	vec3 ray = EYEDIR;
	// TAA shifts EYEDIR every frame. Sample both cloud layers at stable
	// pixel centers. The salt-pool mirror shares this sky from a different eye.
	vec3 cloud_ray = ray;
	if (!AT_CUBEMAP_PASS && cloud_view[3].w > 0.0 && distance(POSITION, cloud_view[3].xyz) < 0.01) {
		vec2 screen = (SCREEN_UV - 0.5) * vec2(2.0, -2.0);
		cloud_ray = normalize((cloud_view * vec4(screen, -1.0, 0.0)).xyz);
	}
	if (AT_QUARTER_RES_PASS) {
		ray = cloud_ray;
	}
	float h = max(0.0, ray.y);
	float day = smoothstep(0.012, 0.39, sun_direction.y);
	float bright = 1.0 - smoothstep(0.0, 0.55, local_night);
	vec3 air = atmosphere(ray, POSITION.xz, day);
	if (AT_QUARTER_RES_PASS) {
		// Only the volume is integrated here. Keep the ice filaments, solar
		// disc, stars and nearest-sampled moon details at display resolution.
		// Measure the pixel at unit cloud height before neighbouring rays
		// can diverge at the horizon or inside the march.
		float footprint = length(fwidth(ray.xz / max(h, 0.096)));
		vec4 layer = vec4(0.0);
		if (!AT_CUBEMAP_PASS && h > 0.044) {
			vec3 eye = (POSITION + vec3(storm_map.x, 0.0, storm_map.y)) / storm_map.z;
			float rain = bright > 0.0 ? virga(eye, ray) * bright * mix(0.30, 0.78, moisture) : 0.0;
			vec3 shade = mix(vec3(0.113, 0.064, 0.182), vec3(0.094, 0.154, 0.184), day);
			if (h > 0.096) {
				layer = storm_clouds(eye, ray, air, day, bright, footprint);
			}
			layer = mix(layer, vec4(shade, 1.0), rain);
		}
		COLOR = layer.rgb;
		ALPHA = layer.a;
	} else {
		if (AT_CUBEMAP_PASS) {
			air *= 0.78 + 0.48 * (1.0 - smoothstep(0.0, 0.34, abs(sun_direction.y)));
			air += vec3(0.018, 0.045, 0.076) * (1.0 - local_night);
		} else if (ray.y > -0.03) {
			air = solar_glow(ray, air) + vec3(0.008, 0.045, 0.117) * twilight * smoothstep(0.0, 0.12, h);
			air = moons_and_stars(air, ray, POSITION.xz);
			if (h > 0.023) {
				vec4 fine = ice_clouds(cloud_ray, dot(cloud_ray, sun_direction), cloud_weather) * 0.53;
				air = air * (1.0 - fine.a) + fine.rgb;
				air = air * (1.0 - QUARTER_RES_COLOR.a) + QUARTER_RES_COLOR.rgb;
			}
		}
		COLOR = AT_CUBEMAP_PASS ? air : hazy_sky(air, ray.y, local_night);
	}
}
