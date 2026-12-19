shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_back;

uniform float strength = 1.0;

void fragment() {
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.5);
	float band = exp(-abs(UV.y - 0.5) * 45.0);
	ALBEDO = mix(vec3(0.03, 0.5, 1.0), vec3(0.7, 1.6, 2.1), rim);
	ALPHA = strength * (0.06 + 0.8 * rim + 0.35 * band);
}
