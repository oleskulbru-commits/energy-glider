shader_type spatial;
render_mode specular_disabled;

uniform sampler2D relief : repeat_enable, filter_linear;
uniform sampler2D sand_texture : source_color, filter_linear_mipmap;
uniform vec4 sand_tint : source_color;
uniform float rim_extension;
uniform vec4 horizon_color = vec4(0.67, 0.64, 0.59, 1.0);
uniform vec4 fog_color = vec4(0.58, 0.6, 0.61, 1.0);
uniform float fog_density = 0.00085;
varying float distance_xz;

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
	VERTEX.y = mix(-6.0, h, smoothstep(320.0, 510.0, d));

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
	float amount = 1.0 - exp(-fog_density * distance_xz);
	float far_haze = smoothstep(1350.0, 2240.0, distance_xz);
	vec3 tint = mix(fog_color.rgb, horizon_color.rgb, far_haze);
	FOG = vec4(tint, mix(amount, 1.0, far_haze));
}
