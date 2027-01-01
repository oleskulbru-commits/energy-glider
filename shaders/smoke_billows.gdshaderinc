uniform sampler2D noise_map : repeat_enable, filter_nearest_mipmap;

// Sample a prefiltered mip on the pixel grid. Contrast the broad shapes
// together so the finer folds don't cut pinholes through the cloud.
vec2 smoke_billow(vec2 p, vec2 scroll, float drift) {
	vec2 flow = scroll + p * 0.078;
	float body = textureLod(noise_map, flow, 1.0).r;
	vec2 warped = flow * 2.0 + vec2(0.072, -0.072) * (body - 0.5);
	float fold = textureLod(noise_map, warped + vec2(0.0, drift), 1.0).r;
	return vec2(smoothstep(0.19, 0.81, mix(body, fold, 0.30)), fold);
}

// Move the outline with the rolling body, feathering to zero inside the quad.
float smoke_mask(float r2, float density) {
	float shape = r2 + (0.5 - density) * 0.56;
	return (1.0 - smoothstep(0.18, 0.89, shape)) * (1.0 - smoothstep(0.78, 1.0, r2));
}
