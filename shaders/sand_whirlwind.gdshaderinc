uniform int storm_count = 0;
uniform float storm_strengths[8];
uniform vec4 storms[8]; // World XZ, core radius and outer reach in metres.

// Use one centre per strip so its vertices cannot split between vortices.
vec4 sand_vortex(vec2 point, out float pull) {
	vec4 vortex = vec4(0.0);
	pull = 0.0;
	for (int i = 0; i < storm_count; i++) {
		vec4 s = storms[i];
		float weight = storm_strengths[i] * (1.0 - smoothstep(s.z, s.w, distance(point, s.xy)));
		if (weight > pull) {
			pull = weight;
			vortex = s;
		}
	}
	return vortex;
}

// Positive rotation about the funnel matches whirlwind.gdshader (+X toward +Z).
vec2 spiral_path(vec2 point, vec4 vortex, float metres, out vec2 heading) {
	vec2 delta = point - vortex.xy;
	float r = max(length(delta), 0.01);
	vec2 radial = delta / r;
	float turn = smoothstep(0.0, vortex.w - vortex.z, vortex.w - r);
	float inward = mix(0.93, 0.36, turn);
	float orbit = sqrt(1.0 - inward * inward);
	float next_r = max(r - metres * inward, vortex.z * 0.16);
	float a = metres * orbit / max(0.5 * (r + next_r), 1.0);
	vec2 dir = mat2(vec2(cos(a), sin(a)), vec2(-sin(a), cos(a))) * radial;
	heading = vec2(-dir.y, dir.x) * orbit - dir * inward;
	return vortex.xy + next_r * dir;
}

float sand_lift(vec2 point, vec4 vortex) {
	return 1.0 - smoothstep(0.48 * vortex.z, 1.55 * vortex.z + 5.0, distance(point, vortex.xy));
}
