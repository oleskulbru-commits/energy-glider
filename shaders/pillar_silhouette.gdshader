shader_type spatial;
render_mode specular_disabled, fog_disabled, depth_draw_never;

void fragment() {
	// Leave most of the fogged stone visible and follow the sun's color.
	ALBEDO = vec3(0.34, 0.265, 0.20);
	ROUGHNESS = 1.0;
	ALPHA = 0.42 * smoothstep(750.0, 2000.0, length(VERTEX));
}
