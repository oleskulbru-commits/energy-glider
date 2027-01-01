shader_type spatial;
render_mode specular_disabled;

#include "res://shaders/distant_atmosphere.gdshaderinc"
// Relief defines mesh heights and normals, independent of the visible dust.
uniform sampler2D relief : repeat_enable, filter_linear;
// A single cell in the 128 px air density field spans up to 14.5 m.
// Interpolate haze between cells while keeping the sand itself pixel sharp.
uniform sampler2D sand_noise : hint_default_black, repeat_enable, filter_linear_mipmap;
uniform vec3 dust_flow = vec3(0.0); // Accumulated wind displacement in XZ, opacity.
uniform sampler2D sand_texture : source_color, filter_nearest_mipmap;
uniform vec4 sand_tint : source_color;
uniform float rim_extension;
// Optional ellipse in world XZ, centre and radii. Disabled for normal streaming.
uniform vec4 resident_basin = vec4(0.0);
uniform float resident_floor = -6.0;
// West X, east X and half-width of the canyon's distant ground.
uniform vec3 canyon_bounds = vec3(0.0);
uniform vec4 fog_color = vec4(0.58, 0.6, 0.61, 1.0);
uniform float fog_density = 0.00085;
varying float distance_xz;
varying vec2 dune_xz;
varying float sun_visibility;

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
	float rise = smoothstep(320.0, 510.0, d);
	float floor_y = -6.0;
	if (resident_basin.z > 0.0 && resident_basin.w > 0.0) {
		// A low, fully loaded lake bed can still be visible far beyond 512 m.
		vec2 basin = (p - resident_basin.xy) / resident_basin.zw;
		float edge = smoothstep(0.84, 1.0, length(basin));
		rise *= edge;
		floor_y = mix(resident_floor, floor_y, edge);
	}
	VERTEX.y = mix(floor_y, h, rise);

	// Stretch the last few rows out behind the beacons and meet the horizon
	// at any flight altitude, before reaching the camera's 4 km far plane.
	float rim = smoothstep(1790.0, 2180.0, d);
	vec2 stretch = offset / max(d, 1.0) * (rim_extension * rim);
	VERTEX.xz += stretch;
	VERTEX.y = mix(VERTEX.y, CAMERA_POSITION_WORLD.y + 0.04 * h, rim);
	sun_visibility = 1.0;
	if (canyon_bounds.z > 0.0) {
		// The stretched horizon can project a bright ridge through the
		// riverbed long after the last playable tile. Test its final XZ.
		vec2 at = p + stretch;
		float inside = min(at.x - canyon_bounds.x, canyon_bounds.y - at.x);
		inside = min(inside, canyon_bounds.z - abs(at.y));
		// Feather the same occlusion over the dunes in front of the mouth.
		// Otherwise the sun paints a bright blue line under a shaded cliff.
		float range_m = d + rim_extension * rim;
		sun_visibility = mix(1.0, canyon_sun_visibility(range_m - inside),
				smoothstep(-960.0, -96.0, inside));
		float wash = smoothstep(0.0, 128.0, inside);
		// Keep the closing horizon ring above the camera beyond the skyline.
		wash *= 1.0 - smoothstep(2450.0, 3150.0, range_m);
		// The deepest scoured channel is at -6 m. Leave room beneath
		// its triangles so the horizon never shows through the sand.
		VERTEX.y = mix(VERTEX.y, min(VERTEX.y, -12.0), wash);
	}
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
	float far_haze = terraform ? smoothstep(1150.0, 2110.0, fog_distance)
			: smoothstep(1350.0, 2240.0, fog_distance);
	vec3 tint = fog_color.rgb;
	if (dust_flow.z > 0.0) {
		// The same gusts cross successive slopes. Keep their world coordinates
		// independent of the snapped mesh origin and the rotating wind direction.
		float veil = textureLod(sand_noise, (dune_xz - dust_flow.xy * 0.52) * 0.00054, 2.0).r;
		float curls = textureLod(sand_noise, (dune_xz - dust_flow.xy * 0.94) * 0.00135, 2.0).r;
		float field = 0.74 * veil + 0.26 * curls;
		float opacity = dust_flow.z * 0.72;
		if (terraform) {
			// Let the gusts cross the distant ridges before losing their
			// contrast in the same suspended dust as the sky.
			float dust = smoothstep(0.32, 0.72, field) * opacity;
			dust *= smoothstep(400.0, 670.0, fog_distance) * (1.0 - smoothstep(1560.0, 2150.0, fog_distance));
			vec3 powder = horizon_color.rgb * vec3(1.01, 0.976, 0.94) * (0.93 + 0.14 * curls);
			tint = mix(tint, powder, dust * 0.7);
			amount = mix(amount, 1.0, dust * 0.63);
		} else {
			float dust = smoothstep(0.39, 0.73, field) * opacity;
			dust *= smoothstep(405.0, 620.0, fog_distance) * (1.0 - smoothstep(1120.0, 1580.0, fog_distance));
			// Retain the muted dusty rose for the other sky presets.
			vec3 powder = vec3(0.851, 0.612, 0.510) * (0.90 + 0.20 * curls);
			vec3 light = horizon_color.rgb * vec3(1.30, 1.07, 1.0);
			tint = mix(tint, powder * light, dust);
			amount = mix(amount, 1.0, dust * 0.65);
		}
	}
	// Keep the nearest ridges warm. The farthest dust takes the color
	// of the sky behind it, including the blue around the low sun.
	vec3 ray = mat3(INV_VIEW_MATRIX) * -VIEW;
	float blue = mars_scatter(ray) * sun_visibility;
	tint = scattered_fog(tint, blue, fog_distance);
	if (far_haze > 0.0) {
		tint = mix(tint, distant_sky(ray, blue, sun_visibility), far_haze);
	}
	FOG = vec4(tint, mix(amount, 1.0, far_haze));
}
