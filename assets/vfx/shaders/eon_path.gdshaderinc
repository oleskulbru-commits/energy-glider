// Local to the moving board. Both the ribbons and their hot tips follow this path.
instance uniform float seconds = 0.0;
instance uniform vec3 source = vec3(0.0);
instance uniform vec3 side = vec3(1.0, 0.0, 0.0);
instance uniform bool reduced = false;

const float LAND = 0.32;
const float ABSORB = 0.73;
const float STAGGER = 0.026;

vec3 heart_path(float t, float strand) {
	float u = clamp(t / LAND, 0.0, 1.0);
	float v = clamp((t - LAND) / (ABSORB - LAND), 0.0, 1.0);
	float phase = strand * 2.0944;
	float arc = sin(3.14159 * u);
	// The streams split around the heart, wind upwards and disappear into the rider.
	vec3 bow = side * (sin(phase) * 1.72) + vec3(0.0, 0.85 + 0.76 * cos(phase), 0.0);
	float angle = phase + 5.7 * v + 1.4 * u;
	float radius = (1.55 + 0.32 * sin(phase + 3.5 * v)) * (1.0 - smoothstep(0.31, 1.0, v));
	float height = -0.41 + 1.21 * v + 0.29 * sin(angle + 0.7);
	vec3 orbit = vec3(cos(angle) * radius, height * (1.0 - smoothstep(0.69, 1.0, v)), sin(angle) * radius);
	return mix(source, orbit, smoothstep(0.0, 1.0, u)) + bow * arc * arc;
}
