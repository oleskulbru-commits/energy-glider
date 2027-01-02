// One physical pixel size for Eve's portrait. Evaluate in each mesh's rest
// coordinates so the pattern follows her head through the title orbit.
const float CELL_MM = 1.6;
// The face coordinates are relative to 1.6 m. Use the lip seam as the grid origin.
const float MOUTH_MM = 74.0;

float portrait_grain(vec2 cell) {
	float grain = sin(dot(cell, vec2(0.83, 0.57))) + sin(dot(cell, vec2(1.59, -1.01)));
	return round(grain);
}

// Soften marks smaller than a screen pixel as the camera pulls away.
float portrait_detail(vec2 mm) {
	float span_mm = max(fwidth(mm.x), fwidth(mm.y));
	return 1.0 - smoothstep(0.55 * CELL_MM, 1.6 * CELL_MM, span_mm);
}
