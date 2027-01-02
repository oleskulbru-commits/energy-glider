shader_type spatial;

#include "glider_dust.gdshaderinc"
#include "goggle_display.gdshaderinc"

void fragment() {
	// The existing sky provides the mirror lighting. Shape the reflection
	// with a low dune silhouette in world space, without a second camera.
	vec3 ray = mat3(INV_VIEW_MATRIX) * reflect(-VIEW, normalize(NORMAL));
	float ridge = 0.029 * sin(7.0 * ray.x + 5.0 * ray.z) + 0.012 * sin(16.0 * ray.z - 11.0 * ray.x)
			+ 0.007 * sin(29.0 * ray.x + 17.0 * ray.z);
	float h = ray.y - ridge;
	float land = 0.065 + 0.084 * smoothstep(-0.32, 0.0, h);
	float sky = 0.22 + 0.32 * (1.0 - smoothstep(0.0, 0.38, h));
	float light = mix(land, sky, smoothstep(-0.006, 0.009, h));
	light += 0.23 * (1.0 - smoothstep(0.002, 0.023, abs(h - 0.016)));

	float edge = smoothstep(0.77, 1.04, UV.x);
	float dust = exposure * edge;
	ALBEDO = mix(vec3(0.72, 0.5, 0.33) * light * (1.0 - 0.74 * edge), settled_sand(), dust * 0.35);
	METALLIC = 0.98 - dust * 0.55;
	ROUGHNESS = 0.11 + 0.13 * edge + 0.47 * dust;

	EMISSION = display_colour(UV.x);
}
