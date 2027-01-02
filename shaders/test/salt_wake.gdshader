shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_never, specular_disabled;

uniform float seconds;
uniform float density;
uniform sampler2D weathering : repeat_enable, filter_nearest_mipmap;
varying vec2 position_xz;
varying float across;
varying float age;
varying flat vec2 amounts;

void vertex() {
	age = seconds - INSTANCE_CUSTOM.x + (0.5 - VERTEX.z) * INSTANCE_CUSTOM.w;
	amounts = INSTANCE_CUSTOM.yz;
	float life = max(amounts.x > 0.0 ? 0.76 : 0.0, amounts.y > 0.0 ? 2.2 : 0.0);
	if (seconds - INSTANCE_CUSTOM.x > life) {
		VERTEX = vec3(0.0);
	}
	across = VERTEX.x * length(MODEL_MATRIX[0].xyz);
	position_xz = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

void fragment() {
	vec2 p = (floor(position_xz * density) + 0.5) / density;
	float patch = textureLod(weathering, p * 0.12, 1.0).r;
	float grit = textureLod(weathering, p * 0.39, 2.0).r;
	float d = abs(round(across * density) / density) + (grit - 0.5) * 0.095;
	// A dark swept centre on dry ground. Two thin, diverging edges on brine.
	float dry = (1.0 - smoothstep(0.18, 0.64, d + 0.42 * (patch - 0.5)));
	dry *= amounts.y * (1.0 - smoothstep(0.0, 2.2, age)) * (0.18 + 0.38 * grit);
	float front = 0.26 + 3.15 * age + 0.29 * (patch - 0.5);
	float line = 1.0 - smoothstep(0.01, 0.22, abs(front - d));
	float trough = 1.0 - smoothstep(0.0, 0.41, abs(front - 0.29 - d));
	float wet = amounts.x * (1.0 - smoothstep(0.11, 0.76, age));
	wet *= 1.0 - smoothstep(1.72, 2.25, d);
	float foam = wet * line * smoothstep(0.26, 0.75, 0.6 * patch + 0.4 * grit) * 0.43;
	float dark = dry + wet * trough * 0.18;
	ALBEDO = mix(vec3(0.68, 0.79, 0.80), vec3(0.06, 0.038, 0.03), dark / max(0.001, dark + foam));
	ALPHA = (dark + foam) * smoothstep(0.0, 0.065, age);
}

