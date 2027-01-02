// Shared with the real terrain. Overlap opaque surfaces in depth so the
// silhouette stays solid in motion, with or without temporal anti-aliasing.
uniform bool skyline_enabled = false;
instance uniform bool skyline_patch = false;

// Dunes always have two tiles. The Badlands window has four tiles west,
// two east and three laterally. Leave room for the chase camera, buffered
// rows and delivery of the first new strip in either direction.
float terrain_range(vec2 offset, bool badlands) {
	if (!badlands) {
		return length(offset);
	}
	return max(max(-0.5 * offset.x, offset.x), abs(offset.y) * 0.68);
}

float terrain_height(float y, vec2 offset, bool badlands) {
	if (!skyline_enabled) {
		return y;
	}
	float d = terrain_range(offset, badlands);
	if (!skyline_patch) {
		// Retain the detailed crest until the matching coarse grid is up.
		float drop = smoothstep(327.0, 464.0, d);
		return mix(y, min(y, -24.0), drop * drop);
	}
	// Hide the far edge below the original procedural horizon before the
	// cache moves. The 35 cm setback separates coincident grid samples.
	float outer = badlands ? smoothstep(1180.0, 1630.0, length(offset))
			: smoothstep(780.0, 1120.0, length(offset));
	float rise = smoothstep(234.0, 321.0, d) * (1.0 - outer);
	return mix(min(y, -24.0), y - 0.35, rise);
}
