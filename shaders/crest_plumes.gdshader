shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_never, specular_disabled, shadows_disabled;

#include "res://shaders/sand_pixels.gdshaderinc"
#include "res://shaders/sand_whirlwind.gdshaderinc"
uniform vec4 wind; // Direction in XZ, distance travelled, opacity.
uniform float surge;

varying vec2 flow_uv;
varying float density;

void vertex() {
	vec3 crest = MODEL_MATRIX[3].xyz;
	float distance_xz = length(crest.xz - CAMERA_POSITION_WORLD.xz);
	float fade = smoothstep(68.0, 115.0, distance_xz) * (1.0 - smoothstep(370.0, 500.0, distance_xz));
	// Collapse unused strips before rasterization, even in a densely loaded area.
	VERTEX = vec3(0.0);
	density = 0.0;
	flow_uv = vec2(0.0);
	if (fade > 0.0) {
		// Seed by the ridge position so streaming never re-rolls a visible gust.
		vec2 seed = fract(crest.xz * vec2(0.0317, 0.0673) + crest.zx * vec2(0.0759, 0.0213));
		float gust = 0.5 + 0.5 * sin(seed.x * TAU + wind.z * (0.044 + 0.024 * seed.y));
		// Slice a broad, wind-aligned plume through the crest. Seen end-on
		// this exposes its width instead of a flickering, edge-on strip.
		vec2 view = normalize(CAMERA_POSITION_WORLD.xz - crest.xz);
		vec2 right = vec2(view.y, -view.x);
		float pull;
		vec4 vortex = sand_vortex(crest.xz, pull);
		vec2 direction = wind.xy;
		if (pull > 0.0) {
			vec2 heading;
			spiral_path(crest.xz, vortex, 0.0, heading);
			float angle = atan(heading.y * wind.x - heading.x * wind.y, dot(wind.xy, heading) + 0.00001) * pull;
			direction = wind.xy * cos(angle) + vec2(-wind.y, wind.x) * sin(angle);
		}
		vec2 across = vec2(-direction.y, direction.x);
		float side = dot(right, direction);
		float crosswind = dot(right, across);
		float width_sq = 0.12;
		float span = sqrt(side * side + width_sq * crosswind * crosswind);
		float length_m = mix(50.0, 88.0, seed.y) * (1.0 + 0.32 * surge);
		float offset = (UV.x - 0.5) * span + 0.37 * side;
		VERTEX.xz = (direction * side + across * width_sq * crosswind) * (length_m * offset / (span * span));
		float along = dot(VERTEX.xz, direction);
		float lateral = dot(VERTEX.xz, across);
		float wave = sin(0.15 * along - 0.109 * wind.z + seed.y * TAU);
		// Start lifting at the lip so even end-on gusts clear the skyline.
		float arch = smoothstep(-0.15, 0.34, along / length_m);
		float lift = mix(7.0, 15.0, seed.x) * (0.68 + 0.54 * gust + 0.13 * wave);
		lift *= 1.0 + surge * (0.65 + 0.55 * gust);
		float bottom = -1.8 - 2.5 * arch;
		float top = lift * (0.46 + 0.54 * arch) + 0.045 * along;
		// Carry the tail upward with the gust while the base stays on the dune.
		VERTEX.y = mix(bottom, top, UV.y) + arch * (1.5 + 3.0 * gust);
		VERTEX.y += pull * arch * 12.0;
		flow_uv = vec2(along - 0.85 * wind.z + lateral, UV.y * 11.0 + lateral * 0.22) + seed * 115.0;
		float range = length(crest.xz + VERTEX.xz - CAMERA_POSITION_WORLD.xz);
		density = fade * smoothstep(62.0, 100.0, range) * wind.w * (0.42 + 0.58 * gust);
		density *= 1.0 + surge;
		density *= 1.0 - smoothstep(0.1, 0.87, along / length_m);
	}
}

void fragment() {
	// Broken wisps peel off a denser, slower core, then dissipate downwind.
	vec2 flow = sand_flow_uv(flow_uv);
	float billow = sand_noise_at(flow * vec2(0.0055, 0.019));
	vec2 strands_uv = flow * vec2(0.011, 0.064);
	strands_uv += vec2(-0.0024 * wind.z, 0.13 * billow);
	float strands = sand_noise_at(strands_uv);
	float powder = smoothstep(0.33, 0.69, 0.64 * billow + 0.36 * strands);
	float taper = smoothstep(0.0, 0.22, min(UV.x, 1.0 - UV.x));
	float edge = smoothstep(0.0, 0.23, UV.y) * (1.0 - smoothstep(0.44, 1.0, UV.y));
	NORMAL = -VIEW_MATRIX[1].xyz;
	// Salmon peach (#E5A17B) at the lip, lightening up the plume.
	ALBEDO = vec3(0.7835, 0.3564, 0.1981) * (0.75 + 0.30 * strands + 0.25 * UV.y);
	ALPHA = density * taper * edge * (0.085 + 0.75 * powder);
}

void light() {
	if (LIGHT_IS_DIRECTIONAL) {
		float backlight = pow(max(0.0, dot(-VIEW, LIGHT)), 4.0);
		DIFFUSE_LIGHT += LIGHT_COLOR * (0.53 + 0.74 * backlight) / PI;
	}
}
