// Westbound metres at the beginning and end of each feathered edge.
// Zero edges leave the original weathered sand intact, including the menu.
instance uniform vec4 drift_edges = vec4(0.0);
uniform int dune_preview : hint_enum("Blended", "Pure sand", "Weathered") = 0;

float sand_cover(vec2 pos) {
	if (dune_preview != 0) {
		return dune_preview == 1 ? 1.0 : 0.0;
	}
	float west = -pos.x;
	if (west <= drift_edges.x || west >= drift_edges.w) {
		return 0.0;
	}
	if (west >= drift_edges.y && west <= drift_edges.z) {
		return 1.0;
	}
	// Bend the transition along the wind. The displacement falls to zero
	// at both endpoints so the pure sand stays uninterrupted across tiles.
	float t = min(west - drift_edges.x, drift_edges.w - west) / (drift_edges.y - drift_edges.x);
	float bend = 0.68 * sin(0.016 * pos.y + 0.003 * west)
			+ 0.28 * sin(0.046 * pos.y - 0.013 * west)
			+ 0.13 * sin(0.093 * pos.y + 0.056 * west);
	return smoothstep(0.0, 1.0, t + t * (1.0 - t) * bend);
}
