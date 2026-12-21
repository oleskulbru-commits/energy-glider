shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, fog_disabled;

uniform float charge;
uniform float pulse;
uniform float spin = 1.0;
uniform float phase;
uniform float clarity;
uniform float opacity = 1.0;

float stroke(float d, float width, float aa) {
	return 1.0 - smoothstep(width - aa, width + aa, abs(d));
}

// Local coordinates within each cartouche, in units of glyph height.
float inscription(vec2 p, float id, float aa) {
	float d;
	if (id < 1.0) {
		// Ankh
		d = abs(length(p - vec2(0.0, 0.46)) - 0.32);
		d = min(d, max(abs(p.x), abs(p.y + 0.32) - 0.48));
		d = min(d, max(abs(p.y - 0.08), abs(p.x) - 0.53));
	} else if (id < 2.0) {
		// Eye and pupil
		d = min(abs(length(vec2(p.x, abs(p.y) + 0.46)) - 0.86), length(p) - 0.1);
	} else {
		// Two nested chevrons
		d = max(abs(abs(p.y + abs(p.x) * 1.1 - 0.31) - 0.32), abs(p.x) - 0.69);
	}
	return stroke(d, 0.083, aa);
}

void fragment() {
	vec2 p = (UV * 2.0 - 1.0) * (52.0 / 38.0);
	float aa = max(fwidth(p.x), fwidth(p.y)) * 0.72;
	p.x += (sin(p.y * 37.0 + TIME * 3.1) + sin(p.y * 63.0 - TIME * 2.2)) * mix(0.005, 0.001, clarity);
	float r = length(p);
	float a = atan(p.y, p.x + 0.00001);
	float turn = (a - spin * phase) / TAU;
	float band = stroke(r - 0.71, 0.103, aa);
	float edges = max(stroke(r - 0.813, 0.013, aa), stroke(r - 0.607, 0.011, aa));
	float fine = max(stroke(r - 0.566, 0.004, aa), stroke(r - 0.864, 0.005, aa));
	float cell = turn * 24.0;
	vec2 mark = vec2((fract(cell) - 0.5) * 0.186, r - 0.71);
	float glyph = inscription(mark / 0.087, mod(floor(cell), 3.0), aa / 0.087) * band;
	// Four bright travellers with tapering wakes, on a separate outer rail.
	float orbit = fract(-spin * turn * 4.0);
	float gem = min(orbit, 1.0 - orbit) * 1.38 + abs(r - 0.864) * 0.77;
	float jewel = stroke(gem, 0.064, aa);
	float wake = exp(-orbit * 7.0) * stroke(r - 0.864, 0.019, aa);
	float light = max(edges, fine * 0.74);
	light = max(light, glyph * mix(0.28, 1.0, clarity));
	light = max(light, max(jewel, wake) * mix(0.42, 1.0, clarity));
	float halo = exp(-abs(r - 0.71) * 7.0) * 0.55 + exp(-gem * 12.0);
	vec3 gold = mix(vec3(0.95, 0.38, 0.035), vec3(0.42, 0.115, 0.012), band);
	float power = charge + pulse * (0.14 + 0.14 * sin(TIME * 9.0));
	float aura = power * exp(-3.8 * abs(r - 0.71));
	float trim = max(edges, max(fine, max(glyph, jewel)));
	vec3 base = mix(gold, vec3(1.65, 1.02, 0.33), light);
	ALBEDO = base + vec3(1.0, 0.59, 0.13) * (aura + power * trim * 1.9);
	float body = (1.0 - smoothstep(0.935, 1.0, r)) * (halo + band * 0.52 + light);
	ALPHA = opacity * min(1.0, body + aura * (1.0 - smoothstep(1.15, 1.36, r)));
}
