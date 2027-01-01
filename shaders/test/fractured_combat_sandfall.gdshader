shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;

uniform sampler2D weathering : repeat_enable, filter_nearest;
uniform float density;
uniform float day = 1.0;
varying flat float phase;
varying flat float strength;
varying flat vec2 grid;

void vertex() {
	// One six-quad batch per fall. The spill splits into two ribbons
	// with different throws, three dislodged pebbles and a wisp of dust.
	vec3 origin = MODEL_MATRIX[3].xyz;
	vec3 eye = CAMERA_POSITION_WORLD - origin;
	phase = fract(dot(origin.xz, vec2(0.271, -0.113)));
	float d = length(eye);
	strength = (1.0 - smoothstep(172.0, 265.0, d)) * smoothstep(0.7, 4.0, d);
	grid = max(vec2(1.0), density * vec2(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz)));
	if (UV2.x < 1.5) {
		float split = UV2.x;
		float spread = 0.79 - 0.42 * split + UV.y * 1.93;
		VERTEX.x = (UV.x - 0.5) * spread + (split - 0.36) * (0.22 + phase * 0.3);
		VERTEX.y = -UV.y * (1.60 - 0.38 * split);
		VERTEX.z = -UV.y * (2.2 + 1.9 * phase + 1.22 * split) - 0.06 * split;
		strength *= 1.0 - 0.46 * split;
	} else if (UV2.x < 4.5) {
		float age = fract(TIME * 0.235 + phase + UV2.x * 0.319);
		float angle = 15.0 * age + UV2.x * 4.9;
		vec2 spin = vec2(cos(angle), sin(angle));
		vec2 corner = mat2(spin, vec2(-spin.y, spin.x)) * ((UV - 0.5) * vec2(0.27, 0.18));
		vec3 drop = vec3(sin(phase * 4.0 + UV2.x * 2.7) * (0.18 + age * 0.42),
			-1.55 * age * age, -age * (2.1 + UV2.x * 0.53));
		VERTEX = (MODEL_MATRIX * vec4(drop, 1.0)).xyz + mat3(INV_VIEW_MATRIX) * vec3(corner, 0.0);
		MODELVIEW_MATRIX = VIEW_MATRIX;
		strength *= 1.0 - smoothstep(0.55, 0.96, age);
	} else {
		float lift = UV.y;
		vec3 right = vec3(eye.z, 0.0, -eye.x) / max(length(eye.xz), 0.001);
		vec3 puff = right * (UV.x - 0.5) * (2.0 + lift * 8.7);
		puff += vec3(-3.5, 0.0, 1.3) * lift * lift;
		puff.y = lift * (4.6 + 4.3 * phase) - 2.4;
		VERTEX = origin + puff;
		MODELVIEW_MATRIX = VIEW_MATRIX;
		strength *= smoothstep(0.44, 0.88, phase) * smoothstep(3.0, 12.0, length(eye.xz));
	}
}

void fragment() {
	// MSAA can evaluate a covered sample just outside the spill's top edge.
	// Bound the travel time there so a negative square root cannot hit bloom.
	vec2 uv = clamp(UV, vec2(0.0), vec2(1.0));
	if (UV2.x < 1.5) {
		vec2 p = (floor(uv * grid) + 0.5) / grid;
		float age = sqrt(min(p.y, 1.0));
		float time = age - TIME * (0.32 + 0.05 * UV2.x);
		float seed = phase + 0.31 * UV2.x;
		float plume = texture(weathering, vec2(p.x * 0.59 + seed, time * 0.74)).r;
		float grain = texture(weathering, vec2(p.x * 2.7 - seed, time * 0.29)).r;
		float drift = p.y * 0.17 * sin(7.4 * p.y - 1.07 * TIME + 12.0 * seed);
		float edge = abs(p.x - 0.5 + drift + (plume - 0.5) * (p.y + 0.13));
		float veil = 1.0 - smoothstep(0.03, 0.35 + p.y * 0.13, edge);
		float core = 1.0 - smoothstep(0.01, 0.12 + p.y * 0.09, edge);
		float flow = smoothstep(0.19, 0.8, 0.48 * plume + 0.52 * grain);
		ALBEDO = mix(vec3(0.60, 0.30, 0.13), vec3(0.065, 0.027, 0.021), age);
		ALPHA = strength * (0.68 * veil * flow + 0.22 * core * (1.0 - age))
				* (1.0 - smoothstep(0.12, 0.94, p.y));
	} else if (UV2.x < 4.5) {
		ALBEDO = vec3(0.16, 0.064, 0.023) * (0.41 + uv.x);
		ALPHA = strength * (1.0 - smoothstep(0.38, 0.5, length(uv - 0.5)));
	} else {
		vec2 drift = vec2(phase + TIME * 0.04, phase - TIME * 0.092);
		float eddy = texture(weathering, uv * 0.24 + drift).r;
		float billow = texture(weathering, uv * 0.44 + drift * 1.7).r;
		float cloud = length((uv - 0.5) * vec2(1.0, 0.86) + 0.27 * (eddy - 0.5));
		ALBEDO = mix(vec3(0.29, 0.12, 0.05), vec3(0.75, 0.42, 0.21), uv.y);
		ALPHA = strength * (1.0 - smoothstep(0.07, 0.43, cloud))
				* smoothstep(0.20, 0.84, 0.72 * eddy + 0.28 * billow) * 0.48;
	}
	ALBEDO *= mix(vec3(0.064, 0.078, 0.16), vec3(1.0), day);
}
