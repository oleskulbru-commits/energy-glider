// Cliff coverage still needs the triangle slope even on smooth terrain.
// Use it for the rock masks independently of the lighting normal.
vec3 terrain_face(vec3 position, vec3 fallback) {
	vec3 face = cross(dFdx(position), dFdy(position));
	float area_squared = dot(face, face);
	if (area_squared < 1e-24) {
		return fallback;
	}
	return face * ((dot(face, position) > 0.0 ? -1.0 : 1.0) * inversesqrt(area_squared));
}

// Project the scanned relief onto the smoothed surface.
vec3 surface_relief(vec3 n, vec3 detail) {
	return normalize(n + detail - n * dot(n, detail));
}
