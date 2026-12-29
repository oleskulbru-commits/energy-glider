shader_type spatial;
render_mode unshaded, fog_disabled, depth_draw_never;

#include "res://shaders/distant_atmosphere.gdshaderinc"

uniform float fog_density;
varying float height_m;

void vertex() {
	height_m = (MODEL_MATRIX * vec4(VERTEX, 0.0)).y;
}

void fragment() {
	// Match the air over the ridge. Denser, warmer dust obscures the feet
	// while the antenna catches the blue light around the setting sun.
	vec3 ray = mat3(INV_VIEW_MATRIX) * -VIEW;
	float scatter = mars_scatter(ray);
	vec3 sky = distant_sky(ray, scatter);
	float low = 1.0 - smoothstep(13.0, 65.0, height_m);
	vec3 dust = mix(horizon_color.rgb, sky, 0.88 - 0.26 * low);
	float depth = fog_density * length(VERTEX);
	float light = mix(0.72, 1.0, smoothstep(0.0, 0.75, scatter));
	ALBEDO = dust * light * (1.0 - exp(-depth)) * (1.0 - 0.32 * low);
	ALPHA = 1.0 - exp(-depth * (1.12 + 1.05 * low));
}
