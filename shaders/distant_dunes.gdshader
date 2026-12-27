shader_type spatial;
render_mode specular_disabled;

#include "res://shaders/sand_pixels.gdshaderinc"
// Relief defines mesh heights and normals, independent of the visible dust.
uniform sampler2D relief : repeat_enable, filter_linear;
uniform vec3 dust_flow = vec3(0.0); // Accumulated wind displacement in XZ, opacity.
uniform sampler2D sand_texture : source_color, filter_nearest_mipmap;
uniform vec4 sand_tint : source_color;
uniform float rim_extension;
uniform vec4 horizon_color = vec4(0.67, 0.64, 0.59, 1.0);
uniform vec4 fog_color = vec4(0.58, 0.6, 0.61, 1.0);
uniform float fog_density = 0.00085;
varying float distance_xz;
varying vec2 dune_xz;

// Long, wind-aligned crests turn into broad silhouettes near the skyline.
float dunes(vec2 p, float far_mix) {
	float swell = textureLod(relief, p / vec2(7200.0, 11900.0), 0.0).r;
	float ridge = textureLod(relief, p / vec2(2650.0, 5300.0) + 0.18 * swell, 0.0).r;
	float crest = 1.0 - abs(2.0 * ridge - 1.0);
	return mix(6.0 + 12.0 * swell + 14.0 * crest * crest,
			6.0 + 48.0 * swell * swell + 24.0 * crest * crest, far_mix);
}

void vertex() {
	vec2 p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
	dune_xz = p;
	vec2 offset = p - CAMERA_POSITION_WORLD.xz;
	float d = length(offset);
	float far_mix = smoothstep(960.0, 1770.0, d);
	float h = dunes(p, far_mix);
	const vec2 delta = vec2(16.0, 0.0);
	NORMAL = normalize(vec3(
			dunes(p - delta.xy, far_mix) - dunes(p + delta.xy, far_mix),
			2.0 * delta.x,
			dunes(p - delta.yx, far_mix) - dunes(p + delta.yx, far_mix)));
	distance_xz = d;
	// Rise from beneath the last playable dunes before the 512 m stream edge.
	// Keep the horizon mesh below deep fissures in the playable terrain.
	float base = mix(-90.0, -6.0, smoothstep(230.0, 320.0, d));
	VERTEX.y = mix(base, h, smoothstep(320.0, 510.0, d));

	// Stretch the last few rows out behind the beacons and meet the horizon
	// at any flight altitude, before reaching the camera's 4 km far plane.
	float rim = smoothstep(1790.0, 2180.0, d);
	VERTEX.xz += offset / max(d, 1.0) * (rim_extension * rim);
	VERTEX.y = mix(VERTEX.y, CAMERA_POSITION_WORLD.y + 0.55 * h, rim);
}

void fragment() {
	// The coarsest mip preserves the sand tint without distant shimmer.
	ALBEDO = sand_tint.rgb * textureLod(sand_texture, vec2(0.5), 8.0).rgb * 1.12;
	ROUGHNESS = 1.0;

	// Start with the environment's fog, then dissolve into its horizon color
	// before the closest edge of the 2304 m half-grid.
	// At a grazing MSAA edge the pixel center can lie outside a thin
	// triangle. Extrapolated negative distances overflow exp() and bloom white.
	float fog_distance = max(0.0, distance_xz);
	float amount = 1.0 - exp(-fog_density * fog_distance);
	float far_haze = smoothstep(1350.0, 2240.0, fog_distance);
	vec3 tint = fog_color.rgb;
	if (dust_flow.z > 0.0) {
		// The same gusts cross successive slopes. Keep their world coordinates
		// independent of the snapped mesh origin and the rotating wind direction.
		float veil = sand_noise_at((dune_xz - dust_flow.xy * 0.52) * 0.00054);
		float curls = sand_noise_at((dune_xz - dust_flow.xy * 0.94) * 0.0018);
		float dust = smoothstep(0.39, 0.73, 0.68 * veil + 0.32 * curls);
		dust *= smoothstep(405.0, 620.0, fog_distance) * (1.0 - smoothstep(1120.0, 1580.0, fog_distance));
		dust *= dust_flow.z * 0.72;
		// Muted dusty rose (#D99C82). FOG uses sRGB, unlike ALBEDO.
		vec3 powder = vec3(0.851, 0.612, 0.510) * (0.90 + 0.20 * curls);
		// Offset the blue daylight cast while keeping the dusk and night lighting.
		vec3 light = horizon_color.rgb * vec3(1.30, 1.07, 1.0);
		tint = mix(tint, powder * light, dust);
		amount = mix(amount, 1.0, dust * 0.65);
	}
	tint = mix(tint, horizon_color.rgb, far_haze);
	FOG = vec4(tint, mix(amount, 1.0, far_haze));
}
