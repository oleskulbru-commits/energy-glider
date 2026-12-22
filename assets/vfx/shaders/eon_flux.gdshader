shader_type spatial;
render_mode unshaded;

instance uniform float integrity : hint_range(0.0, 1.0) = 1.0;

varying vec3 glow;

void vertex() {
	// The three cells have different minimum charges in U. All other lights use zero.
	// V stores guide brightness, with 1 reserved for the facets of the core.
	float intensity = UV.y * 3.6;
	if (UV.y > 0.95) {
		intensity = 2.2 + 0.42 * sin(TIME * 2.4 - VERTEX.y * 7.0);
	}
	glow = COLOR.rgb * mix(0.018, intensity, step(UV.x, integrity));
}

void fragment() {
	ALBEDO = glow;
}
