shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_never, specular_disabled;

uniform float field_width;
uniform bool distant = false;
#include "res://shaders/wind_sand.gdshaderinc"

varying vec2 stream_uv;
varying float density;
varying flat float lifted;

void vertex() {
	// The lower streams spread over the surface. The others curl
	// upwards, carrying more sand where the wind crosses a convex ridge.
	lifted = float(INSTANCE_ID % 2 == 0);
	float seed = INSTANCE_CUSTOM.z;
	float transport = mix(0.18, 0.42, INSTANCE_CUSTOM.w);
	vec3 anchor = MODEL_MATRIX[3].xyz;
	vec2 relative = mod(INSTANCE_CUSTOM.xy * field_width + drift.xz * transport
			- anchor.xz, field_width) - 0.5 * field_width;
	vec2 center = anchor.xz + relative;
	vec2 across = vec2(-wind_dir.y, wind_dir.x);
	float len = distant ? mix(18.0, 36.0, seed) : mix(7.0, 21.0, seed);
	float width = distant ? mix(3.2, 6.4, INSTANCE_CUSTOM.w) : mix(0.75, 2.65, INSTANCE_CUSTOM.w);
	len *= wind_shape.x;
	width *= wind_shape.y;
	float along = (UV.x - 0.5) * len;
	float side = UV.y - 0.5;
	float phase = seed * TAU + along * (distant ? 0.19 : 0.46) - travel * 0.16;
	float bend = (0.32 * sin(phase) + 0.14 * sin(phase * 1.8 + seed)) * wind_shape.w;
	vec2 xz = center + wind_dir * along + across * (bend + side * width * mix(1.0, 0.48, lifted));

	float floor_y = height_at(xz);
	float upwind = height_at(xz - wind_dir * 4.0);
	float downwind = height_at(xz + wind_dir * 4.0);
	float crest = smoothstep(0.03, 0.7, 2.0 * floor_y - upwind - downwind);
	float wake = clamp(upwind - floor_y, 0.0, 1.6);
	float loft = (0.62 + seed * 1.12 + crest * 1.65 + wake) * strength;
	loft *= wind_shape.z * (0.9 + 0.18 * sin(phase * 0.73 + 3.0 * side));
	float arc = 0.32 + 0.68 * sin(UV.x * 2.65);
	float skim = 0.09 + 0.09 * arc + 0.05 * sin(phase);
	if (distant) {
		skim += 0.24;
		loft *= 1.75;
	}
	float height = mix(skim, -0.12 + UV.y * loft * arc, lifted);
	VERTEX = vec3(xz.x, floor_y + height, xz.y) - anchor;

	// Noise moves through each stream faster than the gust itself.
	stream_uv = vec2(along - travel * (0.68 - transport), side * mix(width, 1.65, lifted));
	stream_uv += INSTANCE_CUSTOM.xy * 95.0;
	float gust = sand_noise_at((center - drift.xz * 0.38) * 0.006);
	float edge = 1.0 - smoothstep(0.30, 0.50, length(relative) / field_width);
	if (distant) {
		// Fade where the near streams end, keeping large cards off the rider.
		edge *= smoothstep(27.0, 44.0, length(xz - anchor.xz));
	}
	density = edge * strength * (0.28 + 1.28 * smoothstep(0.30, 0.72, gust) + crest * 0.65);
	density *= wind_exposure(xz);
	// Don't stretch a sheet down a fault or up a sheer canyon face.
	density *= 1.0 - smoothstep(4.0, 10.0, max(abs(upwind - floor_y), abs(downwind - floor_y)));
}

void fragment() {
	NORMAL = sand_ambient_normal(VIEW_MATRIX);
	vec2 p = sand_flow_uv(stream_uv);
	if (!distant) {
		p.y += 0.40 * (sand_noise_at(p * vec2(0.024, 0.076)) - 0.5);
	}
	float body = sand_noise_at(p * vec2(0.019, 0.11));
	float strands = sand_noise_at(p * vec2(0.033, 0.57));
	float grit = distant ? 0.5 : sand_noise_at(p * vec2(0.23, 1.15));
	float sand = smoothstep(0.42, 0.69, body * 0.48 + strands * 0.35 + grit * 0.17);
	vec2 edge = UV * (1.0 - UV) * 4.0;
	float taper = edge.x * edge.y * edge.y;
	float opacity = taper * density * (0.012 + mix(0.28, 0.31, lifted) * sand);

	opacity *= soft_depth(SCREEN_UV, VERTEX.z, INV_PROJECTION_MATRIX, mix(0.14, 0.48, lifted));
	// Apricot (#DC9568) along the surface, paler where the wind lifts it.
	vec3 sand_tint = mix(vec3(0.7157, 0.3005, 0.1384), WIND_DUST, lifted * 0.62);
	ALBEDO = mix(sand_tint * wind_tint, mix(SALT_GRAIN, SALT_DUST, lifted), salt_fraction) * (0.76 + 0.48 * strands);
	EMISSION = lit_dust(mat3(INV_VIEW_MATRIX) * -VIEW);
	if (beam_count > 0 && opacity > 0.001) {
		EMISSION += laser_scatter((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz, 0.0);
	}
	ALPHA = sand_opacity * clamp(opacity, 0.0, 0.65);
	if (ALPHA <= 0.0) {
		discard;
	}
}
