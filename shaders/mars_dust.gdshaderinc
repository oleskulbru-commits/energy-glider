// World-space direction and strength of the low sun, per environment.
// The same forward-scattering lobe continues from the sky through the sand.
uniform vec4 dust_sun = vec4(0.0);
const vec3 MARS_LOW_SUN = vec3(0.45, 0.81, 1.0);

float mars_scatter(vec3 ray) {
	if (dust_sun.w <= 0.0) {
		return 0.0;
	}
	vec3 offset = ray - dust_sun.xyz;
	float d2 = dot(offset, offset);
	return dust_sun.w * (0.62 * exp(-d2 * 27.0) + 0.38 * exp(-d2 * 5.0));
}

// Scattered light continues across the horizon. Only the sky adds the disc.
vec3 mars_sun_haze(vec3 dust, float scatter, float d2, vec3 radiance) {
	float halo = 0.16 * exp(-d2 * 7.0) + 0.96 * exp(-sqrt(d2) * 27.0);
	return mix(dust, vec3(0.032, 0.30, 0.87), scatter) + radiance * halo;
}

vec3 lit_dust(vec3 ray) {
	return vec3(0.025, 0.12, 0.32) * mars_scatter(ray);
}
