shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

uniform float length_m = 100.0;
uniform bool reverse_flow = false;
uniform float reverse_blend = 0.0;
uniform vec2 fronts;
uniform float feather;

uniform float opacity = 1.0;

// Stagger each lane so the tips of passing gusts never form a solid wall.
float wisps(vec2 uv, float lanes, float speed, float spacing, float width) {
	float lane = uv.y * lanes;
	float seed = fract(sin(mod(floor(lane), lanes) * 39.37 + lanes) * 913.61);
	float phase = fract((uv.x - TIME * speed) / spacing + seed);
	float taper = smoothstep(0.0, 0.48, phase) * (1.0 - smoothstep(0.48, 0.63, phase));
	float edge = abs(fract(lane) - 0.5);
	float aa = max(fwidth(lane), 0.001);
	float w = width * (0.35 + seed) * taper;
	return taper * (1.0 - smoothstep(w, w + aa, edge)) * w / (w + aa);
}

vec4 streaks(float d, vec2 uv) {
	float t = d / length_m;
	float fade = smoothstep(0.0, 2.5, d) * (1.0 - smoothstep(length_m - 18.0, length_m, d));
	fade *= smoothstep(t, t + feather, fronts.x) - smoothstep(t, t + feather, fronts.y);
	float curl = uv.y - d * 0.009 + TIME * 0.045 + 0.016 * sin(d * 0.31 - TIME * 3.0);
	float strands = wisps(vec2(d, curl), 14.0, 20.0, 30.0, 0.065);
	float trails = wisps(vec2(d, curl + 0.014), 14.0, 20.0, 30.0, 0.025);
	float gusts = wisps(vec2(d, curl - 0.003 * d), 9.0, 25.0, 19.0, 0.048);
	return vec4(mix(vec3(0.50, 0.84, 1.0), vec3(1.1, 1.3, 1.4), strands),
		fade * (0.64 * strands + 0.28 * trails + 0.39 * gusts));
}

void fragment() {
	float blend = reverse_flow ? 1.0 : reverse_blend;
	vec4 wind = streaks(blend >= 1.0 ? length_m - UV.x : UV.x, UV);
	if (blend > 0.0 && blend < 1.0) {
		wind = mix(wind, streaks(length_m - UV.x, UV), blend);
	}
	ALBEDO = wind.rgb;
	ALPHA = opacity * wind.a * (1.0 - smoothstep(410.0, 500.0, length(VERTEX)));
}
