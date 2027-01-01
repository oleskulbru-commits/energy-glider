vec3 sharpen_scene(vec2 uv, vec2 pixel, vec3 center) {
	// Use one render pixel even when the HUD uses a different logical size.
	vec2 dx = vec2(pixel.x, 0.0);
	vec2 dy = vec2(0.0, pixel.y);
	vec3 neighbors = (
		textureLod(scene, uv + dx, 0.0).rgb +
		textureLod(scene, uv - dx, 0.0).rgb +
		textureLod(scene, uv + dy, 0.0).rgb +
		textureLod(scene, uv - dy, 0.0).rgb
	) * 0.25;
	// Limit each channel to six display levels around bright silhouettes.
	vec3 detail = clamp((center - neighbors) * 0.26, vec3(-0.024), vec3(0.024));
	return center + detail;
}
