shader_type spatial;
render_mode depth_draw_never, cull_disabled;

uniform vec2 center;
uniform float vortex_scale = 1.0;
uniform sampler2D sand : source_color, repeat_enable, filter_linear_mipmap;
varying vec2 offset;

void vertex() {
	offset = (VERTEX.xz - center) / vortex_scale;
}

void fragment() {
	float r = length(offset);
	float a = atan(offset.y, offset.x + 0.0001);
	float t = TIME / sqrt(vortex_scale);
	float twist = a + 2.8 * log(1.0 + r) + t * 0.42;
	float ridges = sin(6.0 * twist + 0.55 * sin(3.0 * a + r * 0.55 + t * 0.8));
	float radius = r + ridges * 0.32 + 0.13 * sin(10.0 * twist - r);
	float sink = 1.0 - smoothstep(3.4, 8.5, radius);
	float stream = a + 0.13 * r + t * 0.48;
	vec2 grain_uv = vec2(cos(stream), sin(stream)) * r * 0.18 * vortex_scale;
	vec3 grains = texture(sand, grain_uv).rgb;
	float flecks = fract(52.982 * fract(dot(floor(grain_uv * 96.0), vec2(0.06711, 0.00584))));
	grains *= 0.68 + 0.64 * flecks;
	float ripple = 0.5 + 0.5 * sin(radius * 3.4 + 3.0 * a + 3.5 * t + 0.7 * ridges);
	float strand = pow(ripple, 5.0);
	float cascade = pow(0.5 + 0.5 * sin(42.0 * twist - t * 9.0 + 2.0 * ridges), 3.0);
	vec3 ochre = grains * vec3(1.45, 0.83, 0.39);
	ochre *= 0.88 + 0.27 * ridges + 0.16 * ripple;
	ochre += vec3(0.42, 0.22, 0.065) * (strand * 0.48 + cascade * sink);
	float light = smoothstep(3.15, 5.35, radius + cascade * 0.55);
	ALBEDO = mix(vec3(0.009, 0.004, 0.006), ochre, light);
	ROUGHNESS = 1.0;
	ALPHA = 1.0 - smoothstep(16.0, 24.0, radius + 1.1 * ridges);
}
