shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;

uniform sampler2D weathering : repeat_enable, filter_nearest;
uniform bool geothermal = false;
varying float phase;

void vertex() {
	phase = fract(MODEL_MATRIX[3].x * 0.211);
	vec3 side = normalize(cross(vec3(0.0, 1.0, 0.0), INV_VIEW_MATRIX[3].xyz - MODEL_MATRIX[3].xyz));
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(vec4(side, 0.0), vec4(0.0, 1.0, 0.0, 0.0),
		vec4(cross(side, vec3(0.0, 1.0, 0.0)), 0.0), MODEL_MATRIX[3]);
}

void fragment() {
	vec2 size = vec2(textureSize(weathering, 0));
	vec2 cell = (floor(UV * size) + 0.5) / size;
	vec2 p = vec2(cell.x - 0.5, 1.0 - cell.y);
	vec2 flow = vec2(phase, -TIME * 0.04);
	float curl = texture(weathering, p * 0.44 + flow).r - 0.5;
	float eddy = texture(weathering, p * 1.23 + flow * 1.7).r - 0.5;
	float height = p.y + curl * 0.22 + eddy * 0.13;
	float drift = 0.22 * p.y * p.y;
	float width = 0.055 + 0.31 * p.y;
	if (geothermal) {
		// A narrow, pale jet breaks up as the crosswind takes hold.
		drift *= 0.83 + 0.59 * phase;
		width *= 0.58 + 0.61 * p.y;
	}
	float d = abs(p.x - drift + (curl + eddy * 0.38) * width);
	float opacity = (1.0 - smoothstep(0.0, width, d)) * (1.0 - smoothstep(0.15, 1.0, height));
	ALBEDO = vec3(0.53, 0.235, 0.13);
	ALPHA = clamp(opacity * (0.65 + curl * 0.55 + eddy * 0.38), 0.0, 0.78)
			* smoothstep(3.0, 22.0, length(VERTEX));
	if (geothermal) {
		ALBEDO = mix(vec3(0.39, 0.36, 0.33), vec3(0.69, 0.56, 0.46), height);
		ALPHA *= (0.51 + 0.32 * eddy) * (1.0 - smoothstep(250.0, 390.0, length(VERTEX)));
	}
}
