shader_type spatial;
render_mode cull_disabled;
uniform float elapsed;
varying float ochre;

void vertex() {
	float id = float(INSTANCE_ID + 1);
	vec3 seed = fract(sin(id * vec3(17.31, 57.17, 23.91)) * 4375.2);
	float t = elapsed - INSTANCE_CUSTOM.x - seed.z * 0.09;
	float layer = floor(INSTANCE_CUSTOM.w * 0.5);
	float size = INSTANCE_CUSTOM.w - layer * 2.0;
	float cutoff = layer < 0.5 ? 360.0 : 180.0;
	float dist = distance(MODEL_MATRIX[3].xyz, CAMERA_POSITION_WORLD);
	float lift = (6.5 + seed.y * 10.0) * sqrt(size);
	float life = lift / 5.5;
	if (t < 0.0 || t > life || dist >= cutoff) {
		VERTEX = vec3(0.0);
	} else {
		vec3 axis = normalize(seed - vec3(0.5, 0.42, 0.65));
		float angle = seed.x * TAU + t * (3.5 + seed.z * 8.0);
		float c = cos(angle);
		float s = sin(angle);
		VERTEX = VERTEX * c + cross(axis, VERTEX) * s + axis * dot(axis, VERTEX) * (1.0 - c);
		NORMAL = NORMAL * c + cross(axis, NORMAL) * s + axis * dot(axis, NORMAL) * (1.0 - c);
		VERTEX *= size * (0.10 + 0.76 * pow(seed.x, 4.0)) * (1.0 - smoothstep(life * 0.81, life, t));
		VERTEX *= 1.0 - smoothstep(cutoff * 0.75, cutoff, dist);
		vec2 n = INSTANCE_CUSTOM.yz;
		VERTEX.xz += (n * (seed.z - 0.5) * 16.0 + vec2(-n.y, n.x) * (seed.x - 0.5) * 5.0) * t;
		VERTEX.y += lift * t - 5.5 * t * t;
	}
	ochre = seed.z;
}

void fragment() {
	ALBEDO = mix(vec3(0.18, 0.056, 0.023), vec3(0.68, 0.32, 0.12), ochre);
	ROUGHNESS = 0.96;
}
