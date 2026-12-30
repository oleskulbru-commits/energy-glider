shader_type spatial;
render_mode depth_draw_never, cull_disabled;

uniform vec2 center;
uniform float vortex_scale = 1.0;
uniform float pool_half_length = 0.0;
uniform float pool_radius = 0.0;
uniform vec2 pool_growth = vec2(0.0);
uniform float pool_spacing = 0.0;
uniform vec2 ocean = vec2(0.0);
uniform float growth_time = 0.0;
uniform sampler2D sand : source_color, repeat_enable, filter_linear_mipmap;
varying vec2 offset;

// World-locked breakup keeps the shoreline still as ripples travel through it.
float shore_noise(vec2 p) {
	vec2 cell = floor(p);
	vec2 f = smoothstep(vec2(0.0), vec2(1.0), fract(p));
	vec4 h = fract(sin(dot(cell, vec2(127.1, 311.7)) + vec4(0.0, 127.1, 311.7, 438.8)) * 43758.54);
	return mix(mix(h.x, h.y, f.x), mix(h.z, h.w, f.x), f.y) - 0.5;
}

void vertex() {
	offset = (VERTEX.xz - center) / vortex_scale;
}

void fragment() {
	bool pool = pool_half_length > 0.0 || ocean.x > 0.0;
	float coverage = 1.0;
	float ripple_strength = 1.0;
	vec2 flow = offset;
	if (ocean.x > 0.0) {
		vec2 q = abs(offset) - ocean;
		float half_length = ocean.x+23.0;
		float sector = clamp(floor((half_length-offset.x)/(half_length*0.5)),0.0,3.0);
		float reach = smoothstep(0.0,3.5,8.0*growth_time-sector*1.47);
		if (reach <= 0.0) { discard; }
		q.y = max(q.y,abs(offset.y)-reach*(ocean.y+25.0));
		float edge = max(q.x,q.y) - 7.0*sin(offset.y*0.059+offset.x*0.027);
		if (edge > 16.0) { discard; }
		edge += 6.0*shore_noise(offset*0.18);
		coverage = 1.0-smoothstep(-10.0,10.0,edge);
		ripple_strength = 1.0-smoothstep(-17.0,2.0,edge);
		flow = vec2(offset.x+5.0*sin(offset.y*0.09),offset.y*0.22);
	} else if (pool) {
		vec2 p = offset;
		float edge = 1000.0;
		float growth = 0.0;
		for (int i = 0; i < 2; i++) {
			if (pool_growth[i] <= 0.0) { continue; }
			p.x = offset.x + float(i) * pool_spacing;
			float d = length(vec2(p.x, max(abs(p.y)-pool_half_length, 0.0)));
			if (d > pool_radius + 66.0) { continue; }
			float spread = 30.0 + 11.0*sin(p.y*0.059+p.x*0.027) + 7.0*sin(p.y*0.131-p.x*0.051) + 4.0*sin(p.x*0.113+p.y*0.23);
			float candidate = d - pool_radius - spread * pool_growth[i];
			if (candidate < edge) {
				edge = candidate;
				growth = pool_growth[i];
			}
		}
		p = offset;
		if (edge > 13.0) { discard; }
		if (edge > -21.0) {
			float bank = edge + 6.0 * shore_noise(p * 0.18) + 2.0 * shore_noise(p * 0.73);
			coverage = 1.0 - smoothstep(-10.0, 9.0, bank);
			// Let the bright crests dissolve before the sand color fades out.
			ripple_strength = 1.0 - smoothstep(-17.0, 2.0, bank);
		}
		coverage *= smoothstep(0.0, 0.1, growth);
		// Bend the existing sand strands along the stone instead of drawing a throat.
		flow = vec2(p.x + 3.0*sin(p.y*0.09), p.y*0.22);
	}
	float r = length(flow);
	float a = atan(flow.y, flow.x + 0.0001);
	float t = TIME / sqrt(vortex_scale);
	float twist = a + 2.8 * log(1.0 + r) + t * 0.42;
	float ridges = sin(6.0 * twist + 0.55 * sin(3.0 * a + r * 0.55 + t * 0.8));
	float radius = r + ridges * 0.32 + 0.13 * sin(10.0 * twist - r);
	float sink = pool ? 0.0 : 1.0 - smoothstep(3.4, 8.5, radius);
	float stream = a + 0.13 * r + t * 0.48;
	vec2 grain_uv = vec2(cos(stream), sin(stream)) * r * 0.18 * vortex_scale;
	vec3 grains = texture(sand, grain_uv).rgb;
	float flecks = fract(52.982 * fract(dot(floor(grain_uv * 96.0), vec2(0.06711, 0.00584))));
	grains *= 0.68 + 0.64 * flecks;
	float ripple = 0.5 + 0.5 * sin(radius * 3.4 + 3.0 * a + 3.5 * t + 0.7 * ridges);
	float strand = pow(ripple, 5.0);
	float cascade = pow(0.5 + 0.5 * sin(42.0 * twist - t * 9.0 + 2.0 * ridges), 3.0);
	vec3 ochre = grains * vec3(1.45, 0.83, 0.39);
	ochre *= mix(0.96, 0.88 + 0.27 * ridges + 0.16 * ripple, ripple_strength);
	ochre += vec3(0.42, 0.22, 0.065) * (strand * 0.48 * ripple_strength + cascade * sink);
	float light = smoothstep(3.15, 5.35, radius + cascade * 0.55);
	ALBEDO = pool ? ochre : mix(vec3(0.009, 0.004, 0.006), ochre, light);
	ROUGHNESS = 1.0;
	ALPHA = pool ? coverage : 1.0 - smoothstep(16.0, 24.0, radius + 1.1 * ridges);
}
