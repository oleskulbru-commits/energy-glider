#include "res://shaders/mars_dust.gdshaderinc"
#include "res://shaders/horizon_haze.gdshaderinc"

uniform vec4 horizon_color : source_color = vec4(0.67, 0.64, 0.59, 1.0);

// Match the visible sky at the rim, including the low sun but excluding its
// disc. DistantDunes already accounts for night in the biome haze opacity.
vec3 distant_sky(vec3 ray, float blue) {
	vec3 rim = horizon_color.rgb;
	if (dust_sun.w > 0.0) {
		vec3 offset = ray - dust_sun.xyz;
		rim = mars_sun_haze(rim, blue, dot(offset, offset), MARS_LOW_SUN * dust_sun.w);
	}
	return hazy_sky(rim, ray.y, 0.0);
}
