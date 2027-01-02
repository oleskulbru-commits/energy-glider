shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_never, specular_disabled;
#include "res://shaders/wind_sand.gdshaderinc"

varying flat float dust;
varying flat float density;
varying flat vec2 offset;
varying flat float shade;
varying flat vec2 sprite_size;

void vertex() {
	// A group shares an origin and a wind speed. Its members sample
	// different parts of the same rolling gust, with finer, faster eddies.
	vec3 group = INSTANCE_CUSTOM.xyz;
	vec4 grain = fract(INSTANCE_CUSTOM.w * vec4(11.7, 31.3, 67.1, 137.9));
	dust = float(INSTANCE_CUSTOM.w < 0.125);
	vec3 anchor = MODEL_MATRIX[3].xyz;
	float speed = mix(0.42, 0.82, group.z);
	const float span = 44.0;
	vec2 relative = mod(group.xy * span + drift.xz * speed - anchor.xz, span) - span * 0.5;
	vec2 across = vec2(-wind_dir.y, wind_dir.x);
	float spin = group.x * TAU + travel * mix(0.19, 0.36, group.y);
	float along = (grain.x - 0.5) * 6.0 * wind_shape.x;
	float angle = spin - 0.78 * along + grain.y * 2.7;
	float flutter = sin(grain.z * TAU + travel * 0.63);
	float roll = angle + 0.32 * flutter;
	float radius = 0.36 + 0.87 * grain.z;
	float side = radius * cos(roll) + 0.65 * sin(spin * 0.64) + grain.y - 0.5;
	side *= wind_shape.w;
	vec2 xz = anchor.xz + relative + wind_dir * (along + 0.26 * flutter) + across * side;
	float ground_y = height_at(xz);
	float lee = clamp(height_at(xz - wind_dir * 3.0) - ground_y, 0.0, 1.0);
	float gust = smoothstep(-0.9, 1.0, sin(0.54 * spin + group.z * TAU));
	float swirl = 0.5 + 0.5 * sin(roll);
	float lift = (0.45 + gust * 1.95 + lee) * radius * swirl * wind_shape.z;
	float height = 0.10 + (0.24 * grain.w + lift + flutter * 0.09) * strength;
	vec3 center = vec3(xz.x, ground_y + height, xz.y);

	// Align flecks with the projected flow, including the updraft. Soft
	// patches of finer dust give depth to the spaces between grains.
	vec3 flow = vec3(wind_dir.x, 0.34 * cos(roll) * wind_shape.z, wind_dir.y);
	flow.xz -= across * (0.42 * sin(roll) * wind_shape.w);
	vec2 axis = (VIEW_MATRIX * vec4(flow, 0.0)).xy;
	float projected = length(axis);
	// Dust rolls gently even when viewed straight into the wind, where
	// the projected velocity of a single grain can flip direction.
	offset = grain.xy * 6.0 + vec2(0.029 * cos(angle), 0.023 * flutter);
	axis = projected > 0.001 ? axis / projected : vec2(1.0, 0.0);
	axis = mix(axis, normalize(vec2(1.0, 0.32 * cos(roll))), dust);
	vec2 scale = mix(vec2(0.016, 0.013), vec2(0.052, 0.039), grain.w);
	scale.x += 0.045 * projected;
	if (close_up_texels_per_m > 0.0) {
		// Keep individual flecks small as they pass between the lens and the rider.
		scale *= mix(0.38, 0.83, smoothstep(3.0, 14.0, distance(center, CAMERA_POSITION_WORLD)));
	}
	scale = mix(scale, vec2(3.3, 1.45) * wind_shape.xz * (0.7 + 0.82 * grain.w), dust);
	// Preserve the rounded mask of tiny grains without enlarging their quads.
	sprite_size = max(scale, vec2(5.0 / SAND_TEXELS_PER_M));
	vec2 local = (UV - 0.5) * scale;
	vec2 quad = mat2(axis, vec2(-axis.y, axis.x)) * local;
	VERTEX = center - anchor + mat3(INV_VIEW_MATRIX) * vec3(quad, 0.0);

	shade = grain.y;
	density = strength * (1.0 - smoothstep(13.0, span * 0.5, length(relative)));
	density *= mix(0.36, 1.0, gust) * wind_exposure(xz);
}

void fragment() {
	NORMAL = sand_ambient_normal(VIEW_MATRIX);
	vec2 p = sand_particle_uv(UV, sprite_size) - 0.5;
	float r = dot(p, p);
	float opacity = 0.63 * (1.0 - smoothstep(0.015, 0.24, r));
	vec3 tint = sand_grain(shade);
	if (dust > 0.5) {
		// The gust stretches each wisp. Keep its shape independent of the
		// sampling grid so a finer grid doesn't break it up into speckles.
		vec4 cloud = sand_cloud_at(offset + p * vec2(0.26, 0.19), mix(WIND_DUST, SALT_DUST, salt_fraction));
		opacity = (0.026 + 0.234 * cloud.a) * pow(max(1.0 - 4.0 * r, 0.0), 2.0);
		tint = cloud.rgb;
	}
	ALBEDO = tint * mix(wind_tint, vec3(1.0), salt_fraction);
	EMISSION = lit_dust(mat3(INV_VIEW_MATRIX) * -VIEW);
	if (beam_count > 0 && opacity > 0.001) {
		EMISSION += laser_scatter((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz, 1.0 - dust);
	}
	opacity *= soft_depth(SCREEN_UV, VERTEX.z, INV_PROJECTION_MATRIX, mix(0.07, 0.78, dust));
	ALPHA = sand_opacity * opacity * density;
	if (ALPHA <= 0.0) {
		discard;
	}
}
