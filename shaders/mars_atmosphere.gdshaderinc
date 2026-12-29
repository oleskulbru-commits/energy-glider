#include "res://shaders/mars_dust.gdshaderinc"
#include "res://shaders/horizon_haze.gdshaderinc"

uniform vec4 zenith_color : source_color;
uniform vec4 horizon_color : source_color;
uniform vec4 cloud_shade : source_color;
uniform vec4 cloud_light : source_color;
uniform vec4 sun_color : source_color;
uniform vec3 sun_direction;
uniform vec3 phobos_direction;
uniform vec3 deimos_direction;
uniform float local_night;
uniform float twilight;
uniform float star_gain = 1.0;
uniform float wind_seconds;
uniform sampler2D weather : repeat_enable, filter_nearest_mipmap;
uniform vec3 dust_flow = vec3(0.0); // Accumulated ground wind XZ in metres, opacity.

// Project the two wind speeds from the distant dunes onto the lower sky.
// Smooth folds keep the edge steady between nearest-filtered sand texels.
float dust_lift(vec2 bearing, vec2 eye) {
	vec2 bank = bearing + (eye - dust_flow.xy * 0.52) * 0.00054;
	vec2 trails = bearing + (eye - dust_flow.xy * 0.94) * 0.00054;
	float curl = 0.65 * sin(dot(bank, vec2(8.1, 6.3))) + 0.34 * sin(dot(bank, vec2(15.2, -13.4)));
	return dust_flow.z * (curl + 0.20 * sin(dot(trails, vec2(-9.2, 34.0)) + 1.6 * curl));
}

// The same moving dust banks that raise the horizon attenuate the moons.
// Sample each sightline so a low moon disappears bottom first.
float moon_transmission(vec3 ray, vec2 eye) {
	float dust = max(0.0, dust_flow.z + 0.85 * dust_lift(ray.xz, eye));
	float depth = dust * (0.12 + 2.1 * exp(-16.0 * ray.y * ray.y));
	float daylight = smoothstep(0.0, 0.25, sun_direction.y);
	float clarity = mix(mix(0.40, 0.02, daylight), 0.94, local_night);
	return clarity * smoothstep(0.014, 0.14, ray.y) * exp(-depth);
}

// Sample the ice in sky space. Each sky supplies its own cloud sampler
// so the ice can move independently of the moons' surface sampling.
vec4 ice_clouds(vec3 ray, float facing, sampler2D ice_map) {
	float h = max(ray.y, 0.0);
	vec2 plane = ray.xz * 2.0 / (h + sqrt(h * h + 0.085));
	vec2 wind = vec2(0.866, 0.5);
	vec2 p = vec2(dot(plane, wind), dot(plane, vec2(-wind.y, wind.x)));
	vec2 low = p - vec2(0.0088, 0.0007) * wind_seconds;
	float banks = texture(ice_map, low * vec2(0.036, 0.055) + 0.43).r;
	// Bend the coordinates continuously. Warping by a nearest-filtered
	// texel instead makes a whole ribbon jump when that one texel changes.
	float fold = sin(low.x * 1.7 + low.y);
	float curl = sin(low.x * 2.6 - low.y * 3.9 + 1.6 * fold);
	float shear = sin(low.x * 9.3 + low.y * 11.2 + 2.4 * curl);
	low += vec2(0.02 * shear, 0.11 * fold + 0.055 * curl + 0.018 * shear);
	float sheet = texture(ice_map, low * vec2(0.040, 0.21) + 0.21).r;
	float streak = texture(ice_map, low * vec2(0.17, 0.82) - 0.35).r;
	float silk = texture(ice_map, low * vec2(0.29, 2.18)).r;
	float grain = texture(ice_map, low * vec2(1.9, 4.0)).r;
	// Lose microstructure in the dusty distance before a subpixel strand
	// can flash on and off. Keep the larger breaks between cloud banks.
	float detail = smoothstep(0.14, 0.48, h);
	grain = mix(0.50, grain, detail);
	silk = mix(0.50, silk, 0.34 + 0.66 * detail);
	float ice = 0.37 * banks + 0.30 * sheet + 0.20 * streak + 0.13 * silk;
	ice = smoothstep(0.488, 0.76, ice + (grain - 0.5) * 0.16);
	ice *= 0.22 + 0.70 * silk + 0.78 * grain;

	// Higher, slower ribbons cross the gaps and hold the last light as the
	// lower cloud bank goes into shadow, starting opposite the setting sun.
	vec2 high = p - vec2(0.0032, -0.0011) * wind_seconds;
	high.y += high.x * 0.23 + 0.09 * sin(high.x * 2.9) + 0.06 * sin(4.6 * high.y + high.x);
	float veil = texture(ice_map, high * vec2(0.037, 0.12)).r;
	float lace = texture(ice_map, high * vec2(0.22, 1.36) + 0.1).r;
	veil = smoothstep(0.51, 0.76, 0.68 * veil + 0.32 * lace);
	float low_alpha = 0.48 * ice * smoothstep(0.055, 0.24, h);
	float high_alpha = 0.16 * veil * smoothstep(0.025, 0.19, h);
	float edge = smoothstep(0.28, 0.74, 0.4 * sheet + 0.35 * streak + 0.25 * silk);
	float last_light = twilight * smoothstep(-0.35, 1.0, facing);
	vec3 bottom = mix(cloud_shade.rgb, cloud_light.rgb, (0.24 + 0.76 * edge) * (1.0 - 0.63 * twilight));
	vec3 top = mix(cloud_shade.rgb, cloud_light.rgb, 0.70 + 0.30 * lace);
	top *= 1.07 + 0.66 * last_light;
	bottom *= 1.08 + 0.35 * pow(max(0.0, facing), 5.0);
	return vec4(bottom * low_alpha + top * high_alpha * (1.0 - low_alpha),
			low_alpha + high_alpha * (1.0 - low_alpha));
}

float stars(vec3 ray) {
	vec2 p = ray.xz / (1.0 + ray.y) * 340.0;
	vec2 cell = floor(p);
	vec3 h = fract(cell.xyx * vec3(0.1031, 0.1030, 0.0973));
	h += dot(h, h.yxz + 33.33);
	h = fract((h.xxy + h.yzz) * h.zyx);
	vec2 delta = fract(p) - (0.25 + 0.5 * h.xy);
	return smoothstep(0.977, 1.0, h.z) * exp(-70.0 * dot(delta, delta));
}

// A recessed bowl and its raised rim perturb the normal, so their light
// and shadow swap sides as the sun passes. Only evaluated on moon texels.
vec2 crater(vec2 p, vec2 center, float radius) {
	vec2 v = (p - center) / radius;
	float d = dot(v, v);
	float bowl = 1.0 - smoothstep(0.55, 1.0, d);
	float rim = smoothstep(0.66, 1.0, d) - smoothstep(1.0, 1.52, d);
	return v * (0.66 * rim - 1.35 * bowl);
}

vec3 moon(vec3 sky_color, vec3 ray, vec2 eye, vec3 direction, bool phobos, inout float starlight) {
	// Apparent diameters of about 0.96 and 0.21 degrees in the riding camera.
	float radius = phobos ? 0.0084 : 0.0018;
	vec3 delta = ray - direction;
	// Measure the pixel footprint before neighboring rays can be culled.
	vec3 ray_dx = dFdx(ray);
	vec3 ray_dy = dFdy(ray);
	// Leave room for the limb when Deimos is only a couple of pixels wide.
	if (direction.y <= 0.0 || dot(delta, delta) > 4.0 * radius * radius) {
		return sky_color;
	}
	float pixel = max(length(ray_dx), length(ray_dy)) / radius;
	vec3 right = normalize(cross(direction, vec3(0.0, 1.0, 0.0)));
	vec3 up = cross(right, direction);
	vec2 xy = vec2(dot(delta, right), dot(delta, up)) / radius;
	// Keep the silhouette, craters and lighting at the camera's resolution.
	// Only the surface noise uses nearest texels, with mips for wider views.
	vec2 p = phobos ? vec2(0.94 * xy.x - 0.34 * xy.y, 0.34 * xy.x + 0.94 * xy.y)
			: vec2(0.89 * xy.x + 0.45 * xy.y, -0.45 * xy.x + 0.89 * xy.y);
	p.y *= phobos ? 1.27 : 1.19;
	p.y += 0.09 * p.x * p.x - 0.07 * p.x;
	p.x *= 1.0 + 0.12 * p.y;
	float rock_scale = 0.22;
	float lod = log2(max(1.0, pixel * rock_scale * float(textureSize(weather, 0).x)));
	float rock = textureLod(weather, p * rock_scale + vec2(0.31, 0.48), round(lod)).r;
	float d = dot(p, p) + (rock - 0.5) * (phobos ? 0.32 : 0.18);
	// d is squared distance, so +/- one pixel here spans a one-pixel limb.
	if (d > 1.0 + pixel) {
		return sky_color;
	}
	vec2 relief = crater(p, vec2(0.36, 0.19), phobos ? 0.40 : 0.20);
	if (phobos) {
		relief += crater(p, vec2(-0.42, -0.33), 0.18);
		relief += crater(p, vec2(-0.32, 0.52), 0.12);
	}
	vec2 slope = p + relief * (phobos ? 0.89 : 0.40) + (rock - 0.5) * vec2(0.56, -0.42);
	vec2 normal_xy = phobos ? vec2(0.94 * slope.x + 0.34 * slope.y, -0.34 * slope.x + 0.94 * slope.y)
			: vec2(0.89 * slope.x - 0.45 * slope.y, 0.45 * slope.x + 0.89 * slope.y);
	vec3 normal = normalize(right * normal_xy.x + up * normal_xy.y - direction * sqrt(max(0.001, 1.0 - d)));
	// Wrap a little grazing light over the limb. Otherwise the thin
	// crescents next to the setting sun are narrower than a single texel.
	float alignment = max(dot(direction, sun_direction), 0.0);
	vec3 key = normalize(sun_direction - direction * (0.58 * alignment));
	float lit = smoothstep(-0.17, 0.53, dot(normal, key));
	float bounce = max(0.0, dot(normal, normalize(-direction - up * 0.7)));
	float grain = 0.62 + 0.76 * rock;
	vec3 shadow = vec3(0.056, 0.046, 0.052) + vec3(0.12, 0.088, 0.065) * bounce;
	vec3 light = phobos ? vec3(1.08, 0.85, 0.59) : vec3(1.10, 0.96, 0.76);
	vec3 stone = mix(shadow, light, lit) * grain;
	// Sunlit air washes out the shadowed face before the bright crescent.
	float contrast = mix(0.72, 1.0, max(lit, local_night));
	float limb = 1.0 - smoothstep(1.0 - pixel, 1.0 + pixel, d);
	// Dust hides the rock without letting stars shine through it.
	starlight *= 1.0 - limb;
	return mix(sky_color, stone * sqrt(star_gain), moon_transmission(ray, eye) * contrast * limb);
}

vec3 moons_and_stars(vec3 air, vec3 ray, vec2 eye) {
	float night = 1.0 - smoothstep(-0.19, -0.015, sun_direction.y) * (1.0 - local_night);
	float starlight = star_gain * night * smoothstep(0.04, 0.26, ray.y);
	air = moon(air, ray, eye, deimos_direction, false, starlight);
	air = moon(air, ray, eye, phobos_direction, true, starlight);
	return air + vec3(0.86, 0.91, 1.0) * stars(ray) * starlight;
}

vec3 solar_glow(vec3 ray, vec3 dust) {
	vec3 offset = ray - sun_direction;
	float d2 = dot(offset, offset);
	float low = 1.0 - smoothstep(0.03, 0.35, sun_direction.y);
	float light = (1.0 - local_night) * smoothstep(-0.115, 0.018, sun_direction.y);
	vec3 radiance = mix(sun_color.rgb, MARS_LOW_SUN, low);
	vec3 air = mars_sun_haze(dust, mars_scatter(ray), d2, radiance * light);
	float disk = 1.0 - smoothstep(0.0102 * 0.0102, 0.0112 * 0.0112, d2);
	return air + light * vec3(1.0, 0.98, 0.94) * disk * 5.2;
}
