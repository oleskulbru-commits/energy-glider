shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, fog_disabled;

uniform float intensity;

void vertex() {
	MODELVIEW_MATRIX = mat4(vec4(1.,0.,0.,0.), vec4(0.,1.,0.,0.),
			vec4(0.,0.,1.,0.), MODELVIEW_MATRIX[3]);
}

void fragment() {
	vec2 uv = UV - 0.5;
	float r = length(uv);
	float halo = exp(-r * 10.0) * (1.0 - smoothstep(0.3, 0.5, r));
	float core = exp(-r * r * 1180.0);
	float glint = exp(-abs(uv.y) * 180.0 - abs(uv.x) * 9.5);
	ALBEDO = (vec3(3.4, 1.9, 1.2) * core + vec3(0.89, 0.22, 0.092) * halo
			+ vec3(0.45, 0.16, 0.058) * glint) * intensity;
	ALPHA = 0.91 + 0.09 * sin(TIME * 23.0);
}
