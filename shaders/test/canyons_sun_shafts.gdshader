shader_type fog;
#include "res://shaders/test/canyons_sun_slits.gdshaderinc"

uniform sampler2D weathering : repeat_enable, filter_nearest;
uniform vec3 eye;
uniform vec3 dust_albedo;

void fog() {
	vec3 p = WORLD_POSITION;
	vec2 projected = p.xz - sun_slope * p.y;
	float density = 0.0;
	float bounce = 0.0;
	for (int i = 0; i < shaft_count; i++) {
		float light = shaft_light(p, projected, shafts[i]);
		density += light;
		if (reflected_light && light > 0.0) {
			// The sunlit sand returns light into the dust just above the hit.
			bounce = max(bounce, 1.0 - smoothstep(2.0, 36.0, p.y - shafts[i].z));
		}
	}
	if (density > 0.0) {
		float distance_m = length(p - eye);
		float fade = smoothstep(8.0, 34.0, distance_m) * (1.0 - smoothstep(212.0, 278.0, distance_m));
		// Sample across the wash and up through the air. A little depth
		// skew keeps the gusts coherent through adjacent fog slices.
		vec2 uv = vec2(p.z + 0.15 * p.x, p.y + 0.07 * p.x - 0.14 * p.z);
		vec2 shift = vec2(drift.y + 0.15 * drift.x, 0.07 * drift.x - 0.14 * drift.y);
		vec2 texel = 1.0 / vec2(textureSize(weathering, 0));
		float billow = textureLod(weathering, (uv - shift * 0.58) * vec2(0.72, 1.24) * texel, 0.0).r;
		float wisp = textureLod(weathering, (uv - shift * 0.86).yx * vec2(2.23, 1.5) * texel, 0.0).r;
		// Keep the midpoint of the shaft brightness as the gusts pass.
		density *= fade * (0.39 + 0.69 * smoothstep(0.36, 0.68, billow + (wisp - 0.5) * 0.67));
	}
	DENSITY = SHAFT_INTENSITY * 0.0037 * density;
	ALBEDO = dust_albedo;
	EMISSION = scattered_light * (3.5 * bounce);
}
