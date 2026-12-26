shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, fog_disabled, shadows_disabled;

uniform sampler3D billows : repeat_enable, filter_linear;
uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;
uniform float age;
uniform float strength;
uniform float length_m;
uniform vec3 strike_position;
uniform float strike_side;
uniform float strike_time = -10.0;
uniform float strike_gain = 0.0;
varying vec3 curtain_position;

void vertex() {
	curtain_position = VERTEX;
}

void fragment() {
	float distance_m = length(VERTEX);
	float reach = 1.0 - smoothstep(60.0, 285.0, distance_m);
	float ends = smoothstep(-80.0, 10.0, UV.x) * smoothstep(-80.0, 10.0, length_m - UV.x);
	float fade = strength * reach * ends * smoothstep(0.0, 4.0, distance_m);
	if (fade < 0.001) { discard; }

	// Curl long strands along the current, with finer grains lifting out of them.
	vec2 q = vec2(UV.x - age * 23.0, UV.y - age * 3.0);
	float swirl = textureLod(billows, vec3(q * vec2(0.006, 0.014), age * 0.04), 0.0).r;
	q.y += swirl * 13.0 + sin(q.x * 0.065) * 2.0;
	float silk = textureLod(billows, vec3(q * vec2(0.012, 0.12), age * 0.08), 0.0).r;
	float strand = pow(max(0.0, cos(q.y * 0.85 + silk * 3.0)), 12.0);
	float height = 1.0 - smoothstep(18.0, 145.0, UV.y + 42.0 * (swirl - 0.5));
	float depth = textureLod(scene_depth, SCREEN_UV, 0.0).r;
	vec4 terrain = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	float gap = length(terrain.xyz) / max(terrain.w, 0.000001) - distance_m;
	float foot = 1.0 - smoothstep(0.0, 8.0, gap);
	// Soften distant intersections and the silhouette where a bend turns away.
	fade *= smoothstep(0.0, max(0.15, distance_m * 0.018), gap);
	fade *= mix(0.3, 1.0, smoothstep(0.0, 0.12, abs(dot(NORMAL, VIEW))));
	vec2 grain = vec2(q.x, UV.y - age * 6.0) / 2.8;
	vec2 cell = floor(grain);
	vec2 seed = fract(sin(vec2(dot(cell, vec2(13.1,71.7)), dot(cell, vec2(89.2,17.3)))) * 4375.3);
	float spark = (1.0 - smoothstep(0.0, 0.09, length(fract(grain) - 0.2 - seed * 0.6)))
		* smoothstep(0.2, 0.95, sin(age * 4.0 + seed.x * 38.0));
	float gold = strand * silk + foot + spark * 5.0;
	float elapsed = age - strike_time;
	vec3 pulse = vec3(0.0);
	if (elapsed >= 0.0 && elapsed < 1.35 && UV2.x * strike_side > 0.0) {
		vec2 delta = curtain_position.xy - strike_position.xy;
		float r = length(delta * vec2(0.72, 1.0));
		float wave = abs(r - elapsed * 82.0 + (swirl - 0.5) * 9.0);
		float arc = exp(-wave * 0.29) * (0.6 + silk + strand);
		float bloom = exp(-r * 0.15 - elapsed * 6.0);
		float response = strike_gain * (1.0 - smoothstep(0.0, 1.35, elapsed));
		pulse = response * smoothstep(0.0, 15.0, distance_m)
			* (vec3(1.4, 2.4, 5.0) * bloom + vec3(2.2, 1.35, 0.4) * arc);
	}
	ALBEDO = vec3(1.0, 0.96, 0.88) * (0.46 + swirl + silk * 0.45) + vec3(1.7, 0.92, 0.21) * gold;
	ALBEDO += pulse;
	ALPHA = fade * height * clamp(0.12 + swirl * 0.42 + silk * 0.23 + gold * 0.42 + pulse.g * 0.3, 0.0, 1.0);
}
