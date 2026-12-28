shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;

varying float flow;
varying float seed;
varying float drop;
uniform sampler2D lips : filter_nearest, repeat_disable;
uniform vec2 across;
uniform int spacing;

float turbulence(vec2 p) {
	vec2 w = fract(p);
	w = w*w*(3.0-2.0*w);
	vec4 v = fract(sin(dot(floor(p), vec2(71.13, 16.5)) + vec4(0.0,71.13,16.5,87.63)) * 4119.7);
	return mix(mix(v.x, v.y, w.x), mix(v.z, v.w, w.x), w.y);
}

void vertex() {
	int row = (INSTANCE_ID / 2) * spacing;
	int bank = INSTANCE_ID % 2;
	vec3 lip = texelFetch(lips, ivec2(bank, row), 0).xyz;
	vec4 island = texelFetch(lips, ivec2(bank + 2, row), 0);
	vec3 other = island.w > 0.0 ? island.xyz : texelFetch(lips, ivec2(1 - bank, row), 0).xyz;
	vec2 inward = bank == 0 ? across : -across;
	seed = fract(sin(float(INSTANCE_ID + 1) * 53.91) * 3417.91);
	float gap = dot(other.xz - lip.xz, inward);
	float dist = distance(lip, CAMERA_POSITION_WORLD);
	flow = smoothstep(0.6, 3.0, gap) * (1.0 - smoothstep(95.0, 280.0, dist));
	drop = UV.y;
	float seconds = drop * (1.35 + seed * 0.78);
	vec3 pos = lip;
	pos.y += 0.07 - 5.6 * seconds * seconds;
	pos.xz += inward * min(gap * 0.42, (0.76 + 0.92 * seed) * seconds);
	float width = (0.56 + 1.45 * seed) * (0.34 + drop * 1.75);
	pos += INV_VIEW_MATRIX[0].xyz * (VERTEX.x * width + 0.15 * drop * sin(seconds * 4.0 + TIME));
	VERTEX = (VIEW_MATRIX * vec4(flow < 0.01 ? lip : pos, 1.0)).xyz;
	MODELVIEW_MATRIX = mat4(1.0);
}

void fragment() {
	if (flow < 0.01) { discard; }
	float time = drop * (1.35 + seed * 0.78) - TIME;
	float tide = turbulence(vec2(seed * 45.0, time * 0.62));
	float strands = turbulence(vec2(UV.x * 13.0 + seed * 77.0, time * 6.0));
	float grit = turbulence(vec2(UV.x * 55.0, time * 52.0));
	float edge = 1.0 - smoothstep(0.06, 0.5, abs(UV.x - 0.5) + (grit - 0.5) * 0.16);
	ALBEDO = vec3(0.97, 0.5, 0.18) * (0.6 + grit * 0.5) * exp(-drop * drop * 2.6);
	ALPHA = flow * edge * smoothstep(0.11, 0.7, tide) * (0.18 + 0.6 * strands + 0.2 * grit)
		* (1.0 - smoothstep(0.45, 1.0, drop)) * (1.0 - smoothstep(1.0, 1.68, drop * (1.35 + seed * 0.78)));
}
