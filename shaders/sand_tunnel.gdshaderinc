uniform int tunnel_count = 0;
uniform vec4 tunnel_lines[8];  // Entry and exit in world XZ.
uniform vec4 tunnel_shapes[8]; // Bend, scale, leading and trailing gust fronts.
uniform float tunnel_fades[8];

// Same S-curve as Route.offset_at, with straight approaches at either end.
float tunnel_bend(float t, float bend) {
	float s = sin(PI * clamp(t, 0.0, 1.0));
	return bend * sin(TAU * t) * s * s;
}

float sand_gust(int i, float t) {
	vec2 fronts = tunnel_shapes[i].zw;
	t = clamp(t, 0.0, 1.0);
	return tunnel_fades[i] * (smoothstep(t, t + 0.32, fronts.x) - smoothstep(t, t + 0.32, fronts.y));
}

// XY is the local flow including suction, Z is its strength.
vec3 tunnel_current(vec2 pos) {
	vec3 best = vec3(0.0);
	for (int i = 0; i < tunnel_count; i++) {
		vec4 line = tunnel_lines[i];
		vec2 axis = line.zw - line.xy;
		float len = length(axis);
		axis /= len;
		float d = dot(pos - line.xy, axis);
		if (d < -18.0 || d > len + 26.0) { continue; }
		vec2 across = vec2(axis.y, -axis.x);
		vec2 shape = tunnel_shapes[i].xy;
		float t = d / len;
		float side = dot(pos - line.xy, across) - tunnel_bend(t, shape.x);
		float r = shape.y * mix(9.0, 5.0, smoothstep(0.0, 19.0, d));
		float exit_mix = smoothstep(len - 8.0, len + 26.0, d);
		float weight = 1.0 - smoothstep(r * 0.55, r * 1.8 + 6.0, abs(side));
		weight *= sand_gust(i, t) * smoothstep(-18.0, 0.0, d) * (1.0 - exit_mix);
		if (weight > best.z) {
			float slope = (tunnel_bend(t + 0.005, shape.x) - tunnel_bend(t - 0.005, shape.x)) / (0.01 * len);
			float suction = clamp(side / r, -1.0, 1.0) * mix(-0.62, 0.55, exit_mix);
			best = vec3(normalize(axis + across * (slope + suction)), weight);
		}
	}
	return best;
}
