shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;

uniform float density;
uniform float day = 1.0;
uniform sampler2D weathering : repeat_enable, filter_nearest;
varying float phase;
varying float amount;
varying vec2 fall_size;

void vertex() {
	phase = fract(dot(MODEL_MATRIX[3].xz, vec2(0.271, -0.113)));
	fall_size = vec2(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz));
	float d = distance(CAMERA_POSITION_WORLD, MODEL_MATRIX[3].xyz);
	amount = (1.0 - smoothstep(172.0, 265.0, d)) * smoothstep(0.7, 4.0, d);
	if (UV2.x > 4.5) {
		// Dust curls up from below the lip and shears downwind. Use a
		// horizontal billboard so the dust keeps its height in a dive.
		vec3 eye = INV_VIEW_MATRIX[3].xyz - MODEL_MATRIX[3].xyz;
		vec3 right = normalize(vec3(eye.z + 0.001, 0.0, -eye.x));
		float lift = UV.y;
		float width = (0.24 + 0.83 * lift) * (6.2 + 5.0 * phase);
		vec3 offset = right * (UV.x - 0.5) * width;
		offset += vec3(-3.1, 0.0, 1.2) * lift * lift;
		offset.y = lift * (4.6 + 4.3 * phase) - 2.4;
		VERTEX = phase > 0.58 ? MODEL_MATRIX[3].xyz + offset : MODEL_MATRIX[3].xyz;
		MODELVIEW_MATRIX = VIEW_MATRIX;
		amount *= smoothstep(0.58, 0.85, phase) * smoothstep(3.0, 12.0, length(eye.xz));
	} else if (UV2.x > 0.5) {
		// A loose stone occasionally breaks away and accelerates into the dust.
		float t = fract(phase + 0.247 * UV2.x + TIME * 0.159);
		float age = min(1.0, t * 2.0);
		amount *= 1.0 - smoothstep(0.66, 1.0, age);
		vec2 corner = (UV - 0.5) * (0.39 + 0.19 * sin(UV2.x * 3.6));
		float angle = 12.0 * age + UV2.x;
		vec2 rotated = mat2(vec2(cos(angle), sin(angle)), vec2(-sin(angle), cos(angle))) * corner;
		vec3 drop = vec3(sin(phase * 5.0 + UV2.x * 9.0) * (0.12 + age * 0.56),
				-1.61 * age * age, -age * 3.2);
		// Face the rider even directly overhead. Keep the chips uniform in
		// world units under the long, non-uniformly scaled cascade transform.
		VERTEX = (MODEL_MATRIX * vec4(drop, 1.0)).xyz + mat3(INV_VIEW_MATRIX) * vec3(rotated, 0.0);
		MODELVIEW_MATRIX = VIEW_MATRIX;
	} else {
		fall_size.y *= 1.66;
		VERTEX.y *= 1.66;
		VERTEX.x *= 0.61 + 2.3 * UV.y;
		VERTEX.z = -UV.y * (2.5 + 2.1 * phase);
		VERTEX.x += (phase - 0.5) * UV.y * 0.46;
	}
}

void fragment() {
	if (UV2.x > 4.5) {
		vec2 flow = vec2(phase + TIME * 0.036, phase - TIME * 0.084);
		float eddy = texture(weathering, UV * vec2(0.18, 0.30) + flow).r;
		float billow = texture(weathering, UV * 0.42 + flow * 1.6).r;
		float drift = abs(UV.x - 0.5 + (eddy - 0.5) * 0.32);
		float veil = (1.0 - smoothstep(0.05, 0.46, drift)) * smoothstep(0.0, 0.28, UV.y);
		veil *= 1.0 - smoothstep(0.31, 1.0, UV.y - 0.19 * (billow - 0.5));
		ALBEDO = mix(vec3(0.24, 0.082, 0.032), vec3(0.72, 0.42, 0.21), UV.y);
		ALPHA = amount * veil * smoothstep(0.20, 0.84, 0.72 * eddy + 0.28 * billow) * 0.48;
	} else if (UV2.x > 0.5) {
		ALBEDO = vec3(0.09, 0.031, 0.011) * (0.28 + UV.x);
		vec2 edge = abs(UV - 0.5);
		ALPHA = amount * (1.0 - smoothstep(0.36, 0.45, max(edge.x, edge.y) + 0.27 * min(edge.x, edge.y)));
	} else {
		vec2 grid = max(fall_size * density, vec2(1.0));
		vec2 p = (floor(UV * grid) + 0.5) / grid;
		float t = sqrt(max(p.y, 0.001)) - TIME * 0.32;
		float plume = texture(weathering, vec2(p.x * 0.57 + phase, t * 0.82)).r;
		float strand = texture(weathering, vec2(p.x * 2.37 - phase, t * 0.26)).r;
		float wind = 0.19 * p.y * sin(p.y * 7.6 - TIME * 1.14 + phase * 11.4);
		float w = abs(p.x - 0.5 + wind + (plume - 0.5) * (p.y + 0.17));
		float stream = 1.0 - smoothstep(0.015, 0.32 + p.y * 0.19, w);
		// A thin denser thread breaks up into a broad, wind-torn veil.
		float thread = 1.0 - smoothstep(0.018, 0.12 + p.y * 0.13, w);
		float grains = smoothstep(0.22, 0.88, plume * 0.53 + strand * 0.55);
		float flow = 0.62 + 0.15 * sin(phase * 50.0 + TIME * 1.27);
		ALBEDO = mix(vec3(0.63, 0.32, 0.14), vec3(0.086, 0.037, 0.026), sqrt(p.y));
		ALPHA = amount * (stream * grains * flow + 0.21 * thread * (1.0 - p.y))
				* (1.0 - smoothstep(0.12, 0.96, p.y));
	}
	ALBEDO *= mix(vec3(0.064, 0.078, 0.16), vec3(1.0), day);
}
