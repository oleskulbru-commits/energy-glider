shader_type spatial;

varying vec3 reflected_light;

void vertex() {
	// Fake the crystal's blue spill on the inward-facing metal. The large
	// white beacon lights illuminate the ground and skip the pickup's layer.
	float inward = max(dot(NORMAL, -normalize(VERTEX)), 0.0);
	reflected_light = COLOR.rgb * vec3(0.085, 0.11, 0.16)
		+ (COLOR.rgb + 0.14) * vec3(0.012, 0.38, 0.62) * inward;
}

void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 0.48;
	METALLIC = 0.32;
	SPECULAR = 0.32;
	EMISSION = reflected_light;
}
