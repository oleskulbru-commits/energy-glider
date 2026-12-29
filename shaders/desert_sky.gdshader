shader_type sky;
render_mode use_half_res_pass;

#include "res://shaders/horizon_haze.gdshaderinc"

uniform vec4 zenith_color : source_color = vec4(0.06, 0.35, 0.64, 1.0);
uniform vec4 horizon_color : source_color = vec4(0.74, 0.89, 1.0, 1.0);
uniform vec4 cloud_shade : source_color = vec4(0.47, 0.58, 0.72, 1.0);
uniform vec4 cloud_light : source_color = vec4(1.0, 0.99, 0.96, 1.0);
uniform vec4 sun_color : source_color = vec4(1.0, 0.94, 0.85, 1.0);
uniform vec3 sun_direction = vec3(0.0, 0.53, 0.848);
uniform float local_night = 0.0;
uniform float star_gain = 1.0;
uniform float wind_seconds = 0.0;
uniform sampler2D weather : repeat_enable, filter_linear_mipmap;
uniform sampler3D cloud_noise : repeat_enable, filter_linear;

const vec2 WEATHER_SCALE = vec2(0.031, 0.05);

float cloud_field(vec3 p, float lod) {
	float cover = textureLod(weather, p.xz * WEATHER_SCALE + 0.45, lod).r;
	float billows = textureLod(cloud_noise, p * vec3(0.19, 0.43, 0.19), 0.0).r;
	return 0.59 * cover + 0.41 * billows;
}

vec4 clouds(vec3 ray, float facing, float daylight) {
	// A curved layer keeps the far banks legible without an infinitely dense horizon.
	float slope = sqrt(ray.y * ray.y + 0.006);
	vec3 step_dir = vec3(ray.x / slope, 1.0, ray.z / slope);

	// One half-resolution pixel spans much more cloud near the horizon.
	// Measure it before the march so all samples use stable texture filtering.
	vec2 footprint = fwidth(step_dir.xz);
	float texels = length(footprint * WEATHER_SCALE * vec2(textureSize(weather, 0)));
	float lod = log2(max(1.0, texels * 1.4));
	// The 3D noise has no mipmaps. Fade subpixel erosion and soften distant edges.
	float pixel_span = length(footprint);
	float detail_strength = 0.21 * (1.0 - smoothstep(0.016, 0.097, pixel_span));
	float edge_filter = 0.05 * smoothstep(0.046, 0.21, pixel_span);
	float edge_start = -0.02 - edge_filter;

	vec3 wind = vec3(0.013, 0.0, 0.004) * wind_seconds;
	vec3 scatter = vec3(0.0);
	float transmission = 1.0;
	// Integrate front to back. Sample toward the sun to find lit, exposed edges.
	const int STEPS = 16;
	for (int i = 0; i < STEPS; i++) {
		float height = (float(i) + 0.5) / float(STEPS);
		vec3 p = step_dir * (1.0 + 0.29 * height) - wind;
		float profile = 0.42 * (height - 0.36) * (height - 0.36);
		float shape = cloud_field(p, lod) - 0.553 - profile;
		// Skip only samples that cannot contribute, even at peak detail.
		if (shape <= edge_start - 0.5 * detail_strength) {
			continue;
		}
		if (detail_strength > 0.0) {
			float detail = textureLod(cloud_noise, p * 1.24 + wind * 0.14, 0.0).r;
			shape += detail_strength * (detail - 0.5);
		}
		float density = smoothstep(edge_start, 0.083 + edge_filter, shape);
		if (density == 0.0) {
			continue;
		}
		float shade = max(0.0, cloud_field(p + sun_direction * 0.14, lod) - 0.50 - profile);
		float exposure = exp(-15.0 * shade - density * 0.67);
		float rim = pow(facing, 7.0) * daylight * (1.0 - density);
		vec3 lit = mix(cloud_shade.rgb * (0.63 + height), cloud_light.rgb * 1.25, exposure);
		lit += cloud_light.rgb * rim * (0.4 + exposure);
		float opacity = density * 0.66;
		scatter += transmission * opacity * lit;
		transmission *= 1.0 - opacity;
		if (transmission < 0.003) {
			break;
		}
	}

	// Wispy, wind-sheared cirrus, moving independently above the thicker banks.
	vec2 uv = step_dir.xz * vec2(0.055, 0.15) - wind.xz * 0.027 + 0.38;
	uv.y += texture(weather, uv * 0.7).r * 0.09;
	float wisps = texture(weather, uv).r + 0.42 * texture(weather, uv * 3.6).r;
	float veil = smoothstep(0.72, 1.04, wisps) * 0.16;
	scatter += transmission * veil * cloud_light.rgb;
	transmission *= 1.0 - veil;
	float haze = smoothstep(0.02, 0.18, ray.y);
	return vec4(scatter, 1.0 - transmission) * haze;
}

// A sparse, direction-locked star field. Project onto the upper hemisphere.
float stars(vec3 ray) {
	vec2 p = ray.xz / (1.0 + ray.y) * 340.0;
	vec2 cell = floor(p);
	vec3 h = fract(cell.xyx * vec3(0.1031, 0.1030, 0.0973));
	h += dot(h, h.yxz + 33.33);
	h = fract((h.xxy + h.yzz) * h.zyx);
	vec2 delta = fract(p) - (0.25 + 0.5 * h.xy);
	return smoothstep(0.977, 1.0, h.z) * exp(-70.0 * dot(delta, delta));
}

void sky() {
	vec3 ray = EYEDIR;
	float facing = max(0.0, dot(ray, sun_direction));
	float daylight = smoothstep(-0.18, 0.02, sun_direction.y) * (1.0 - local_night);
	if (AT_HALF_RES_PASS) {
		vec4 layer = vec4(0.0);
		if (!AT_CUBEMAP_PASS && ray.y > 0.01) {
			layer = clouds(ray, facing, daylight);
		}
		COLOR = layer.rgb;
		ALPHA = layer.a;
	} else {
		// Only the broad sky gradient contributes to ambient light and reflections.
		float altitude = max(ray.y, 0.0);
		vec3 sky_color = mix(zenith_color.rgb, horizon_color.rgb, exp(-7.6 * altitude));
		sky_color *= mix(0.14, 1.0, smoothstep(-0.28, 0.0, ray.y));
		if (AT_CUBEMAP_PASS) {
			// Keep the rider and the lee sides of dunes readable in twilight.
			sky_color *= 1.2 + 0.85 * (1.0 - smoothstep(0.0, 0.25, abs(sun_direction.y)));
		} else if (ray.y > -0.03) {
			float twilight = 1.0 - smoothstep(-0.19, -0.015, sun_direction.y) * (1.0 - local_night);
			sky_color += vec3(0.86, 0.91, 1.0) * stars(ray) * star_gain * twilight * smoothstep(0.04, 0.26, altitude);
			float low_sun = 1.0 - smoothstep(0.0, 0.4, sun_direction.y);
			float halo = pow(facing, 11.0) * (0.09 + 0.90 * low_sun) + pow(facing, 160.0) * 1.35;
			float disk = 1.0 - smoothstep(0.021, 0.025, length(ray - sun_direction));
			vec3 fire = mix(sun_color.rgb, vec3(1.0, 0.21, 0.055), 0.68 * low_sun);
			sky_color += fire * halo * daylight;
			sky_color += mix(vec3(1.0, 0.85, 0.57), vec3(1.0, 0.56, 0.15), low_sun) * 6.0 * daylight * disk;
			sky_color += vec3(0.9, 0.12, 0.025) * exp(-altitude * 20.0) * pow(facing, 4.0)
					* smoothstep(-0.24, -0.06, sun_direction.y) * (1.0 - local_night) * low_sun;
			sky_color = sky_color * (1.0 - HALF_RES_COLOR.a) + HALF_RES_COLOR.rgb;
		}
		COLOR = AT_CUBEMAP_PASS ? sky_color : hazy_sky(sky_color, ray.y, local_night);
	}
}
