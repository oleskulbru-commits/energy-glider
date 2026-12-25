shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, skip_vertex_transform;

uniform vec3 wind;
uniform float age;
uniform float strength;
varying float fade;
varying float tint;

void vertex() {
	vec3 seed = fract(sin(float(INSTANCE_ID + 1) * vec3(12.97, 3.31, 0.71)) * 4375.31);
	float phase = age * 3.0 + seed.y * 60.0;
	vec3 travel = wind * (17.0 + 18.0 * seed.z);
	vec3 pos = seed * 32.0 + travel * age + vec3(0.0, sin(phase), cos(phase));
	// Wrap in world space so turning or moving through the grit gives parallax.
	vec3 offset = mod(pos - CAMERA_POSITION_WORLD + 16.0, 32.0) - 16.0;
	vec3 center = mat3(VIEW_MATRIX) * offset;
	vec3 motion = mat3(VIEW_MATRIX) * (travel + vec3(0.0, 3.0*cos(phase), -3.0*sin(phase)));
	vec3 across = normalize(cross(normalize(center), motion) + vec3(0.0001));
	VERTEX = center + motion * VERTEX.x * 0.009 + across * VERTEX.y * (0.012 + seed.x * 0.035);
	float d = length(offset);
	fade = smoothstep(0.55, 2.2, d) * (1.0 - smoothstep(8.0, 15.9, d)) * strength;
	tint = fract(seed.x * 23.1);
}

void fragment() {
	ALBEDO = mix(vec3(0.049, 0.012, 0.005), vec3(1.6, 0.82, 0.32), tint * tint);
	ALPHA = fade * 0.78 * (1.0 - smoothstep(0.0, 0.5, length(UV - 0.5)));
}
