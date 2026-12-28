shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_never, specular_disabled;

uniform float field_width;
uniform float surge;
uniform int base_streams;
uniform bool distant = false;
uniform bool spiral = false;
uniform bool tunnel_lane = false;
#include "res://shaders/wind_sand.gdshaderinc"

varying vec2 stream_uv;
varying float density;
varying flat float lifted;

void vertex() {
	// The lower streams spread over the surface. The others curl
	// upwards, carrying more sand where the wind crosses a convex ridge.
	lifted = float(INSTANCE_ID % 2 == 0);
	vec3 anchor = MODEL_MATRIX[3].xyz;
	if (tunnel_lane) {
		int i = INSTANCE_ID / 12;
		vec4 line = tunnel_lines[i];
		vec2 axis = line.zw - line.xy;
		float len = length(axis);
		axis /= len;
		vec2 across = vec2(axis.y, -axis.x);
		float seed = INSTANCE_CUSTOM.z;
		float scale = tunnel_shapes[i].y;
		float d = mix(-16.0, len + 24.0, UV.x);
		float t = d / len;
		float side = UV.y - 0.5;
		float spread = 1.0 - smoothstep(-16.0, 19.0, d) + smoothstep(len - 9.0, len + 24.0, d);
		float lane = (float(INSTANCE_ID % 12) + seed) / 6.0 - 1.0;
		float width = (1.0 + seed * 0.85 + spread) * scale;
		float sway = sin(d * 0.14 - travel * 0.52 + seed * TAU);
		float lateral = (lane * (4.4 + 8.0 * spread) + sway * 0.45) * scale;
		vec2 center = line.xy + axis * d + across * (tunnel_bend(t, tunnel_shapes[i].x) + lateral);
		vec2 xz = center + across * side * width;
		float gust = sand_gust(i, t);
		float loft = 0.0;
		float retained = 1.0;
		if (storm_count > 0 && gust > 0.0) {
			float pull;
			vec4 storm = sand_vortex(center, pull);
			// Different strands break away at slightly different distances.
			float capture = contested_pull(pull, gust * (0.65 + 0.35 * seed));
			if (capture > 0.0) {
				vec2 heading;
				float path = min(32.0, storm.z * 1.35 + 5.0) * capture;
				vec2 swept = spiral_path(center, storm, path, heading);
				xz += (swept - center) * capture;
				float rise = sand_lift(xz, storm) * capture;
				loft = rise * sqrt(storm.z) * (2.5 + 2.0 * seed);
				retained = 1.0 - smoothstep(0.5, 0.96, rise);
			}
		}
		// Broad Bastion currents spread sand horizontally without lifting it above the walls.
		float y = height_at(xz) + 0.25 + loft + min(scale, 3.0) * (0.4 + seed * 1.4 + 0.32 * sway + lifted * UV.y * 1.6);
		VERTEX = vec3(xz.x, y, xz.y) - anchor;
		float flow = d - travel * (2.6 + 1.4 * seed);
		stream_uv = vec2(flow, side * width) + INSTANCE_CUSTOM.xy * 95.0;
		density = strength * gust * retained * (1.0 - smoothstep(87.0, 120.0, length(VERTEX.xz)));
		density *= 0.6 + 3.2 * smoothstep(-0.4, 1.0, sin(flow * 0.27 + TAU * seed));
	} else if (spiral) {
		vec4 storm = storms[INSTANCE_ID / 12];
		float power = storm_strengths[INSTANCE_ID / 12];
		int index = INSTANCE_ID % 12;
		float t = UV.x;
		float seed = INSTANCE_CUSTOM.z;
		float side = UV.y - 0.5;
		float rise = smoothstep(0.45, 1.0, t);
		float width = (2.5 + 3.5 * seed) * sqrt(storm.z / 10.0);
		float radius = mix(storm.w, storm.z * 0.58, t) + width * side;
		float angle = TAU * float(index) / 12.0 + seed * 0.32 + t * t * 4.7;
		angle += travel * 0.023 + 0.11 * sin(9.0 * t - travel * 0.13 + seed * TAU);
		vec2 xz = storm.xy + vec2(cos(angle), sin(angle)) * radius;
		float retained = 1.0;
		if (tunnel_count > 0) {
			vec3 current = tunnel_current(xz);
			float pull = 1.0 - smoothstep(storm.z, storm.w, radius);
			float diverted = current.z * (1.0 - contested_pull(pull, current.z));
			xz += current.xy * diverted * min(10.0, width * 2.0);
			retained -= 0.8 * diverted;
		}
		float lift = power * rise * rise * sqrt(storm.z) * (7.0 + 5.0 * seed);
		float y = height_at(xz) + 0.28 + lift + UV.y * width * (0.4 + rise);
		VERTEX = vec3(xz.x, y, xz.y) - anchor;
		stream_uv = vec2(t * storm.w * 1.6 - travel * (1.85 + seed), side * width) + INSTANCE_CUSTOM.xy * 95.0;
		density = strength * power * retained * (1.0 - smoothstep(88.0, 120.0, length(VERTEX.xz)));
		density *= 2.4 * (0.65 + 0.35 * sin(seed * TAU + travel * 0.22));
	} else {
		float seed = INSTANCE_CUSTOM.z;
		float transport = mix(0.18, 0.42, INSTANCE_CUSTOM.w);
		vec2 relative = mod(INSTANCE_CUSTOM.xy * field_width + drift.xz * transport
				- anchor.xz, field_width) - 0.5 * field_width;
		vec2 center = anchor.xz + relative;
		vec3 current = tunnel_current(center);
		vec2 direction = wind_dir;
		if (current.z > 0.0) {
			// Keep strips from flipping when a headwind crosses 180 degrees.
			vec2 blended = mix(wind_dir, current.xy, current.z);
			direction = blended / max(0.25, length(blended));
		}
		vec2 across = vec2(-direction.y, direction.x);
		float len = distant ? mix(18.0, 36.0, seed) : mix(7.0, 21.0, seed);
		len *= 1.0 + 0.38 * surge;
		float width = distant ? mix(3.2, 6.4, INSTANCE_CUSTOM.w) : mix(0.75, 2.65, INSTANCE_CUSTOM.w);
		float along = (UV.x - 0.5) * len;
		float side = UV.y - 0.5;
		float phase = seed * TAU + along * (distant ? 0.19 : 0.46) - travel * 0.16;
		float bend = 0.32 * sin(phase) + 0.14 * sin(phase * 1.8 + seed);
		vec2 xz = center + direction * along + across * (bend + side * width * mix(1.0, 0.48, lifted));
		float pull;
		vec4 vortex = sand_vortex(center, pull);
		pull = contested_pull(pull, current.z);
		float rise = 0.0;
		if (pull > 0.0) {
			vec2 heading;
			vec2 curve = spiral_path(center, vortex, along, heading);
			vec2 swept = curve + vec2(-heading.y, heading.x) * (bend + side * width * mix(1.0, 0.48, lifted));
			xz = mix(xz, swept, pull);
			rise = sand_lift(xz, vortex) * pull;
		}

		float floor_y = height_at(xz);
		float upwind = height_at(xz - wind_dir * 4.0);
		float downwind = height_at(xz + wind_dir * 4.0);
		float crest = smoothstep(0.03, 0.7, 2.0 * floor_y - upwind - downwind);
		float wake = clamp(upwind - floor_y, 0.0, 1.6);
		float loft = (0.62 + seed * 1.12 + crest * 1.65 + wake) * strength;
		loft *= 0.9 + 0.18 * sin(phase * 0.73 + 3.0 * side);
		loft *= 1.0 + surge * (0.75 + crest);
		float arc = 0.32 + 0.68 * sin(UV.x * 2.65);
		float skim = 0.09 + 0.09 * arc + 0.05 * sin(phase);
		if (distant) {
			skim += 0.24;
			loft *= 1.75;
		}
		float height = mix(skim, -0.12 + UV.y * loft * arc, lifted);
		height += rise * sqrt(vortex.z) * (1.0 + 2.8 * seed + 1.7 * UV.y * lifted);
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
		density *= 1.0 + 0.55 * surge;
		if (!distant && INSTANCE_ID >= base_streams) {
			float onset = float(INSTANCE_ID - base_streams) / float(base_streams);
			density *= smoothstep(onset, onset + 0.12, surge);
		}
		density *= (1.0 + pull * 1.9) * (1.0 - smoothstep(0.78, 1.0, rise));
	}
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
	if (tunnel_lane) {
		edge.x = smoothstep(0.0, 0.10, UV.x) * (1.0 - smoothstep(0.86, 1.0, UV.x));
	}
	float taper = edge.x * edge.y * edge.y;
	float opacity = taper * density * (0.012 + mix(0.28, 0.31, lifted) * sand);

	opacity *= soft_depth(SCREEN_UV, VERTEX.z, INV_PROJECTION_MATRIX, mix(0.14, 0.48, lifted));
	// Apricot (#DC9568) along the surface, paler where the wind lifts it.
	ALBEDO = mix(vec3(0.7157, 0.3005, 0.1384), WIND_DUST, lifted * 0.62)
			* (0.76 + 0.48 * strands);
	if (beam_count > 0 && opacity > 0.001) {
		EMISSION = laser_scatter((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz, 0.0);
	}
	ALPHA = sand_opacity * clamp(opacity, 0.0, 0.65);
}
