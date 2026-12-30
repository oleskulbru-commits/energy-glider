shader_type spatial;

uniform sampler2D sand_texture : source_color, filter_linear_mipmap;
uniform vec4 sand_tint : source_color;
uniform sampler2D puff : filter_linear_mipmap;

void vertex() {
	// Face the camera while preserving each particle's scale.
	MODELVIEW_MATRIX = mat4(
		vec4(length(MODEL_MATRIX[0].xyz), 0., 0., 0.),
		vec4(0., length(MODEL_MATRIX[1].xyz), 0., 0.),
		vec4(0., 0., length(MODEL_MATRIX[2].xyz), 0.),
		MODELVIEW_MATRIX[3]);
	MODELVIEW_NORMAL_MATRIX = mat3(1.0);
}

void fragment() {
	// Sample the average grain color just like the sand on the glider.
	ALBEDO = sand_tint.rgb * textureLod(sand_texture, vec2(0.5), 8.0).rgb;
	ROUGHNESS = 0.95;
	ALPHA = COLOR.a * texture(puff, UV).a;
}
