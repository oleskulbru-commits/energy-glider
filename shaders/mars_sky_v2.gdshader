shader_type sky;

#include "res://shaders/mars_atmosphere.gdshaderinc"

void sky() {
	vec3 ray = EYEDIR;
	float altitude = max(0.0, ray.y);
	vec3 air = mix(zenith_color.rgb, horizon_color.rgb, exp(-6.4 * altitude));
	air *= mix(0.14, 1.0, smoothstep(-0.28, 0.0, ray.y));
	if (AT_CUBEMAP_PASS) {
		// Cool indirect light brings back the sail and the shaded faces of
		// the dunes in blue hour. Keep the night survival lighting intact.
		vec3 fill = vec3(dot(air, vec3(0.21, 0.72, 0.07))) * vec3(0.48, 0.92, 1.62);
		air = mix(air, fill, 0.84 * (1.0 - local_night));
		air *= 1.2 + 0.85 * (1.0 - smoothstep(0.0, 0.25, abs(sun_direction.y)));
		// Start lifting the shadows before the disc sets so the dunes
		// don't go black and then visibly brighten again during twilight.
		float fill_light = (1.0 - smoothstep(0.0, 0.11, sun_direction.y))
				* (1.0 - smoothstep(0.42, 1.0, local_night));
		air += mix(vec3(0.092, 0.086, 0.123), vec3(0.037, 0.081, 0.185), twilight) * fill_light;
	} else if (ray.y > -0.03) {
		air = solar_glow(ray, air);
		air = moons_and_stars(air, ray, POSITION.xz);
		if (altitude > 0.025) {
			vec4 ice = ice_clouds(ray, dot(ray, sun_direction), weather);
			air = air * (1.0 - ice.a) + ice.rgb;
		}
	}
	COLOR = AT_CUBEMAP_PASS ? air : hazy_sky(air, ray.y, local_night);
}
