shader_type sky;
render_mode use_half_res_pass;

#include "res://shaders/horizon_haze.gdshaderinc"

uniform vec4 zenith_color : source_color;
uniform vec4 horizon_color : source_color;
uniform vec4 cloud_shade : source_color;
uniform vec4 cloud_light : source_color;
uniform vec4 sun_color : source_color;
uniform vec3 sun_direction;
uniform float local_night;
uniform float star_gain = 1.0;
uniform float wind_seconds;
uniform sampler2D weather : repeat_enable, filter_linear_mipmap;

// Two thin, wind-sheared layers of high ice. The curved projection stays
// finite at the horizon and the mipmapped samples filter the distant wisps.
vec4 ice_clouds(vec3 ray, float facing) {
	float height = max(0.0, ray.y);
	vec2 ground = ray.xz * 2.0 / (height + sqrt(height * height + 0.085));
	vec2 wind = vec2(0.866, 0.5);
	vec2 p = vec2(dot(ground, wind), dot(ground, vec2(-wind.y, wind.x)));
	p.x -= wind_seconds * 0.009;

	// Broad folds break into fine strands along the prevailing wind.
	float coverage = texture(weather, p * vec2(0.036, 0.055) + 0.43).r;
	float curl = texture(weather, p * 0.060 + 0.18).r - 0.5;
	float shear = texture(weather, p * vec2(0.11, 0.24)).r - 0.5;
	vec2 ribbon = p + vec2(shear * 0.05, curl * 0.29 + shear * 0.034 + 0.11 * sin(p.x * 1.7 + p.y));
	float sheet = texture(weather, ribbon * vec2(0.040, 0.21) + 0.21).r;
	ribbon.y += 0.044 * (sheet - 0.5);
	float streak = texture(weather, ribbon * vec2(0.17, 0.82) - 0.35).r;
	float silk = texture(weather, ribbon * vec2(0.29, 2.18)).r;
	float crystals = texture(weather, ribbon * vec2(1.9, 4.0)).r;
	float grains = texture(weather, ribbon * vec2(3.2, 9.8)).r;
	float banks = 0.34 * coverage + 0.31 * sheet + 0.21 * streak + 0.14 * silk;
	float ice = smoothstep(0.468, 0.757, banks + 0.19 * (crystals - 0.5) + 0.11 * (grains - 0.5));
	ice *= 0.23 + 0.65 * silk + 0.82 * crystals;

	// A higher layer crosses the first one, lit for a little while after sunset.
	vec2 high = p * vec2(0.032, 0.13) + vec2(wind_seconds * 0.00015, curl * 0.1);
	high.y += p.x * 0.056;
	float veil = smoothstep(0.44, 0.78, texture(weather, high).r);
	float opacity = (0.47 * ice + 0.12 * veil) * smoothstep(0.028, 0.21, height);
	float pearl = smoothstep(0.29, 0.74, 0.40 * sheet + 0.35 * streak + 0.25 * silk);
	vec3 tint = mix(cloud_shade.rgb, cloud_light.rgb, 0.26 + 0.74 * pearl);
	tint *= 1.08 + 0.36 * pow(facing, 5.0);
	return vec4(tint * opacity, opacity);
}

// Keep the same star positions and brightness as the original desert sky.
float stars(vec3 ray) {
	vec2 p = ray.xz / (1.0 + ray.y) * 340.0;
	vec2 cell = floor(p);
	vec3 h = fract(cell.xyx * vec3(0.1031, 0.1030, 0.0973));
	h += dot(h, h.yxz + 33.33);
	h = fract((h.xxy + h.yzz) * h.zyx);
	vec2 delta = fract(p) - (0.25 + 0.5 * h.xy);
	return smoothstep(0.977, 1.0, h.z) * exp(-70.0 * dot(delta, delta));
}

vec3 solar_glow(vec3 ray, vec3 dust) {
	// Suspended dust leaves most of the sky warm, but scatters blue light
	// forward. The long path at dawn and dusk makes this much more visible.
	vec3 offset = ray - sun_direction;
	float distance_sq = dot(offset, offset);
	float low = 1.0 - smoothstep(0.035, 0.36, sun_direction.y);
	float light = (1.0 - local_night) * smoothstep(-0.10, 0.018, sun_direction.y);
	float blue = exp(-distance_sq * 21.0) * low * light;
	vec3 color = mix(dust, vec3(0.027, 0.30, 0.93), blue);
	vec3 radiance = mix(sun_color.rgb, vec3(0.45, 0.81, 1.0), low);
	float aureole = 0.19 * exp(-distance_sq * 8.0) + 1.05 * exp(-sqrt(distance_sq) * 24.0);
	float disk = 1.0 - smoothstep(0.013 * 0.013, 0.015 * 0.015, distance_sq);
	return color + light * (radiance * aureole + vec3(1.0, 0.98, 0.94) * disk * 5.2);
}

void sky() {
	vec3 ray = EYEDIR;
	if (AT_HALF_RES_PASS) {
		vec4 layer = vec4(0.0);
		if (!AT_CUBEMAP_PASS && ray.y > 0.0) {
			layer = ice_clouds(ray, max(0.0, dot(ray, sun_direction)));
		}
		COLOR = layer.rgb;
		ALPHA = layer.a;
	} else {
		float altitude = max(0.0, ray.y);
		vec3 air = mix(zenith_color.rgb, horizon_color.rgb, exp(-6.4 * altitude));
		air *= mix(0.14, 1.0, smoothstep(-0.28, 0.0, ray.y));
		if (AT_CUBEMAP_PASS) {
			// A little cool skylight in the lee of the dunes keeps the
			// rider's silhouette separate from the already iron-red sand.
			vec3 fill = vec3(dot(air, vec3(0.21, 0.72, 0.07))) * vec3(0.48, 0.92, 1.62);
			air = mix(air, fill, 0.84 * (1.0 - local_night));
			air *= 1.2 + 0.85 * (1.0 - smoothstep(0.0, 0.25, abs(sun_direction.y)));
		} else if (ray.y > -0.03) {
			air = solar_glow(ray, air);
			float night = 1.0 - smoothstep(-0.19, -0.015, sun_direction.y) * (1.0 - local_night);
			air += vec3(0.86, 0.91, 1.0) * stars(ray) * star_gain * night * smoothstep(0.04, 0.26, altitude);
			air = air * (1.0 - HALF_RES_COLOR.a) + HALF_RES_COLOR.rgb;
		}
		COLOR = AT_CUBEMAP_PASS ? air : hazy_sky(air, ray.y, local_night);
	}
}
