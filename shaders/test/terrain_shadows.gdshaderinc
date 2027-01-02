// Same view-depth interval as the last directional cascade, in metres.
// Only take over as the real shadow disappears. Leave baked bounce and
// atmospheric scattering intact, even at the far end of the terrain.
uniform vec2 terrain_shadow_fade = vec2(0.0);

float distant_sunlight(float depth_m, float shelter) {
	if (depth_m <= terrain_shadow_fade.x || terrain_shadow_fade.y <= terrain_shadow_fade.x) {
		return 1.0;
	}
	float fade = smoothstep(terrain_shadow_fade.x, terrain_shadow_fade.y, depth_m);
	// The remaining real shadow already attenuates the surface. Compensate
	// for this overlap so a deeply shaded floor doesn't brighten halfway.
	return 1.0 - shelter * fade / (1.0 - shelter * (1.0 - fade));
}
