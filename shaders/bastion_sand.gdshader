shader_type spatial;

uniform sampler2D sand : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform vec4 tint : source_color;
uniform float wrap_limit = 0.0;
varying vec3 pos;
varying vec3 weights;
varying float wall_z;

void vertex() {
	pos = VERTEX;
	wall_z = MODEL_MATRIX[3].z + VERTEX.z;
	weights = pow(abs(NORMAL), vec3(4.0));
}

void fragment() {
	if (wrap_limit > 0.0 && abs(wall_z) > wrap_limit) {
		discard;
	}
	vec3 w = weights / dot(weights, vec3(1.0));
	vec3 uv = pos * 0.1;
	vec3 grains = texture(sand, uv.zy).rgb * w.x
		+ texture(sand, uv.xz).rgb * w.y
		+ texture(sand, uv.xy).rgb * w.z;
	float drift = pos.y + 0.5*sin(pos.z*0.38 + pos.x*0.6) + 0.19*sin(pos.z*0.87 + pos.y);
	float layers = 0.055*sin(drift*3.0) + 0.025*sin(drift*11.0);
	ALBEDO = grains * tint.rgb * (0.89 + 0.14*w.y + layers);
	ROUGHNESS = 0.96;
	SPECULAR = 0.16;
}
