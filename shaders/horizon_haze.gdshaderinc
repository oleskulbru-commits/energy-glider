// Scene-local dust in front of the visible sky, including its clouds.
// Leave the sky cubemap alone so ambient lighting and reflections stay put.
uniform vec4 horizon_haze : source_color = vec4(0.0);

vec3 hazy_sky(vec3 background, float elevation, float night) {
	if (horizon_haze.a <= 0.0) {
		return background;
	}
	// The longest sightlines through suspended dust run along the wash.
	// Fade with the view direction so the haze stays level as the camera banks.
	float layer = 1.0 - smoothstep(0.07, 0.80, elevation);
	float opacity = horizon_haze.a * layer * layer * (1.0 - night);
	return mix(background, horizon_haze.rgb * 0.90, opacity);
}
