// Exposure as a fraction of the last frame.
uniform float blur_shutter;
uniform sampler2D flight_velocity : hint_default_black, filter_nearest, repeat_disable;

vec3 blur_flight(vec2 uv, vec2 pixel, vec3 center) {
	if (blur_shutter <= 0.0) {
		return center;
	}
	vec2 velocity = textureLod(flight_velocity, uv, 0.0).xy;
	float speed = length(velocity / pixel);
	float span = min(speed * blur_shutter, min(0.012 / pixel.y, 18.0));
	if (span < 0.75) {
		return center;
	}
	// A symmetric shutter keeps edges centred. Stop a background streak at
	// a slower silhouette (the rider, a tower or an enemy crossing the view).
	vec2 step_uv = velocity * (span / (speed * 7.0));
	vec3 sum = center;
	float weight = 1.0;
	for (int side = -1; side <= 1; side += 2) {
		vec2 step_side = step_uv * float(side);
		vec2 other = textureLod(flight_velocity, uv + 3.0 * step_side, 0.0).xy;
		float match_speed = smoothstep(0.12, 0.68, dot(other, velocity) / dot(velocity, velocity));
		vec3 taps = textureLod(scene, uv + step_side, 0.0).rgb
				+ textureLod(scene, uv + 2.0 * step_side, 0.0).rgb
				+ textureLod(scene, uv + 3.0 * step_side, 0.0).rgb;
		sum += taps * match_speed;
		weight += 3.0 * match_speed;
	}
	return mix(center, sum / weight, smoothstep(0.75, 2.4, span));
}
