#include "res://shaders/mars_dust.gdshaderinc"
#include "res://shaders/horizon_haze.gdshaderinc"

uniform vec4 horizon_color : source_color = vec4(0.67, 0.64, 0.59, 1.0);
uniform bool terraform = false;
uniform vec4 mountain_fog : source_color = vec4(0.0); // Scene fog RGB, density per metre.

vec3 scattered_fog(vec3 tint, float blue, float distance_m) {
	float path = terraform ? smoothstep(380.0, 1660.0, distance_m) : smoothstep(390.0, 2010.0, distance_m);
	return mix(tint, vec3(0.20, 0.58, 0.94), blue * path);
}

// Match the visible sky at the rim, including the low sun but excluding its
// disc. DistantDunes already accounts for night in the biome haze opacity.
vec3 distant_sky(vec3 ray, float blue, float sun_visibility) {
	vec3 rim = horizon_color.rgb;
	if (dust_sun.w > 0.0 && sun_visibility > 0.0) {
		vec3 offset = ray - dust_sun.xyz;
		rim = mars_sun_haze(rim, blue, dot(offset, offset), MARS_LOW_SUN * dust_sun.w * sun_visibility);
	}
	return hazy_sky(rim, ray.y, 0.0);
}

vec3 distant_sky(vec3 ray, float blue) {
	return distant_sky(ray, blue, 1.0);
}

// Keep the sun behind solid canyon walls. Restore the sky glow as the
// last headlands disappear, before the skyline mesh ends at 2450 m.
float canyon_sun_visibility(float range_m) {
	return smoothstep(1900.0, 2380.0, range_m);
}

// Leave rock extinction to the scene. Only the low sun and the final fade
// into the sky need extra light. Writing FOG here would bypass scene fog.
void mountain_horizon(vec3 ray, float distance_m, float sun_visibility, inout vec3 stone, inout vec3 light) {
	if (distance_m <= 1600.0 && (dust_sun.w <= 0.0 || sun_visibility <= 0.0 || distance_m <= 380.0)) {
		return;
	}
	float veil = smoothstep(1600.0, 2380.0, distance_m);
	float blue = mars_scatter(ray) * sun_visibility;
	vec3 fog = mountain_fog.rgb;
	vec3 sky = distant_sky(ray, blue, sun_visibility);
	vec3 tint = mix(scattered_fog(fog, blue, distance_m), sky, veil);
	// The renderer multiplies emission by transmission T. Weight the tint
	// difference by (1-T)/T so it affects only the fog already on this ray.
	// Bound the correction in dense night fog beyond the visible skyline.
	float gain = exp(min(3.6, distance_m * mountain_fog.a)) - 1.0;
	stone *= 1.0 - veil;
	light = mix(light, sky, veil) + gain * (tint - fog);
}

void mountain_horizon(vec3 ray, float distance_m, inout vec3 stone, inout vec3 light) {
	mountain_horizon(ray, distance_m, 1.0, stone, light);
}
