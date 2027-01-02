// Broad world-space faces catch floor light and favour the nearer canyon wall.
vec3 sandstone_return(vec3 n, vec3 albedo, float metallic, vec4 bounce) {
	float facing = smoothstep(-0.52, 1.0, -n.y + 0.55 * n.z * bounce.w);
	return albedo * bounce.rgb * facing * (1.0 - 0.5 * metallic);
}
