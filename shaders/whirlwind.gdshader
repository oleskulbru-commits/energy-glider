shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;

varying vec4 tint;
varying float seed;
varying float cloud;
uniform vec2 ground_slope;
uniform float width_factor = 1.0;
uniform float height_factor = 1.0;
uniform float spin_rate = 1.0;
uniform float formation = 1.0;
uniform float dissipation = 0.0;
uniform float spin_clock;

float hash(float n) {
	return fract(sin(n) * 43758.5453);
}

float noise2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = smoothstep(vec2(0.0), vec2(1.0), fract(p));
	float n = i.x + i.y * 57.0;
	return mix(mix(hash(n), hash(n + 1.0), f.x),
		mix(hash(n + 57.0), hash(n + 58.0), f.x), f.y);
}

void vertex() {
	float id = float(INSTANCE_ID) + 1.0;
	seed = hash(id * 1.79);
	float lane = hash(id * 7.42);
	float phase = hash(id * 3.17);
	bool core = id <= 340.0;
	bool skirt = !core && id <= 620.0;
	bool plume = id <= 1180.0;
	bool wisp = !plume && id <= 1340.0;
	cloud = plume ? 1.0 : 0.0;
	float age = fract(phase + spin_clock * (skirt ? 0.32 : 0.135) * (0.85 + 0.3 * seed));
	float growth = smoothstep(0.18, 1.0, formation);
	// The crown frays first, with individual clumps peeling off at different times.
	float breakup = smoothstep(0.36 - 0.36 * age + 0.08 * seed, 0.92 - 0.31 * age, dissipation);
	float h = skirt ? 0.085 * age * age : age * mix(0.04, 1.0, growth);
	h *= 1.0 - smoothstep(0.12, 0.96, dissipation) * (1.0 - seed * 0.18);
	// A narrow, wandering foot opens into a windswept crown.
	vec2 bend = vec2(sin(h * 6.0 - TIME * 0.83), cos(h * 5.0 + TIME * 1.1)) * h * 3.6;
	bend.y += 6.0 * h * h;
	float width = 0.5 * width_factor * 10.0 + height_factor * (10.0 * h * h - 2.8 * (1.0 - exp(-h * 19.0)));
	float radius = skirt ? 3.0 * width_factor + 13.0 * height_factor * (1.0 - age) : width * (0.44 + lane * 0.76);
	// Two winding bands, with loose grains breaking away from the core.
	float a = spin_clock * spin_rate * 2.7 - h * 14.0 + PI * mod(id, 2.0) + seed * 2.3;
	// Fill the gaps between the sunlit outer spirals with churning, shaded sand.
	if (core) {
		a = spin_clock * spin_rate * 3.1 - h * 10.0 + seed * TAU;
		radius = width * 0.52 * sqrt(lane);
	}
	if (skirt || !plume) {
		a = spin_clock * spin_rate * 1.8 + age * 5.0 + lane * TAU;
		radius *= 0.9 + seed * 0.65;
	}
	if (skirt) {
		radius += height_factor * (9.0 * (1.0 - smoothstep(0.0, 0.4, formation)) + 12.0 * dissipation);
	} else {
		radius *= mix(0.54, 1.0, growth);
		radius += breakup * height_factor * (3.0 + 13.0 * lane);
		a += breakup * (seed - 0.5) * 3.0;
	}
	vec2 radial = vec2(cos(a), sin(a));
	vec2 p = bend * height_factor + radius * radial;
	p += vec2(1.0, 0.38) * height_factor * breakup * (skirt ? 3.0 : 9.0);
	vec3 pos = vec3(p.x, h * 56.0 * height_factor - 0.6, p.y);
	pos.y += dot(p, ground_slope) * (1.0 - smoothstep(0.0, 0.16, h));
	float size = (0.7 + seed * 0.65) * (skirt ? 7.0 : 3.6 + h * 9.0);
	vec2 extent = vec2(size, size * 0.78) * height_factor;
	float alpha = skirt ? 0.34 : 0.37;
	if (core) {
		extent = vec2(1.0, 0.87) * (size * height_factor + width * 0.5);
		alpha = 0.52;
	}
	if (!plume) {
		extent = wisp ? vec2(width * 0.86, 0.12 + seed * 0.24) : vec2(0.075 + seed * 0.21) * sqrt(height_factor);
		alpha = wisp ? 0.58 : 0.95;
	}
	vec3 tangent = mat3(MODELVIEW_MATRIX) * vec3(-radial.y, 0.24, radial.x);
	vec2 axis = normalize(tangent.xy + vec2(0.0001));
	vec2 corner = VERTEX.xy * extent;
	if (!plume) {
		corner = mat2(axis, vec2(-axis.y, axis.x)) * corner;
	}
	VERTEX = (MODELVIEW_MATRIX * vec4(pos, 1.0)).xyz + vec3(corner, 0.0);
	MODELVIEW_MATRIX = mat4(1.0);
	float light = clamp(0.48 + 0.4 * radial.y + 0.24 * seed, 0.0, 1.0);
	vec3 sand = mix(vec3(0.19, 0.064, 0.035), vec3(1.0, 0.61, 0.29), light);
	if (core) { sand *= vec3(0.48, 0.36, 0.31); }
	if (wisp) { sand = vec3(1.0, 0.79, 0.48); }
	float fade = smoothstep(0.0, core ? 0.035 : 0.1, age) * (1.0 - smoothstep(0.69, 1.0, age));
	float reveal = skirt ? smoothstep(0.0, 0.29, formation) : smoothstep(0.17, 0.73, formation);
	float remaining = skirt ? 1.0 - smoothstep(0.36, 1.0, dissipation) : 1.0 - breakup;
	tint = vec4(sand, alpha * fade * reveal * remaining);
}

void fragment() {
	vec2 p = UV - 0.5;
	float mask = 1.0 - smoothstep(0.02, 0.5, length(p));
	if (cloud > 0.5) {
		vec2 q = UV * 4.0 + vec2(seed * 61.0, TIME * 0.38);
		mask *= 0.25 + noise2(q) * 0.8 + noise2(q * 2.7) * 0.4;
	}
	ALBEDO = tint.rgb;
	ALPHA = tint.a * mask;
}
