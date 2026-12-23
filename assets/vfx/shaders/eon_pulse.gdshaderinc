// A short contraction and a second, fainter beat that travels up the vessels.
float eon_beat(float time) {
	float phase = fract(time * 0.73);
	vec2 d = (vec2(phase) - vec2(0.16, 0.345)) * vec2(21.0, 15.0);
	return exp(-d.x * d.x) + 0.54 * exp(-d.y * d.y);
}
