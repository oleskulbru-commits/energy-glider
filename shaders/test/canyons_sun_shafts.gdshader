shader_type fog;

uniform sampler2D weathering : repeat_enable, filter_linear;
uniform vec3 eye;
uniform vec2 sun_slope;
uniform int shaft_count;
uniform vec4 shafts[3]; // Projected XZ, height of first sunlit surface, strength.

void fog() {
	vec3 p = WORLD_POSITION;
	float distance_m = length(p - eye);
	float fade = smoothstep(8.0, 34.0, distance_m) * (1.0 - smoothstep(212.0, 278.0, distance_m));
	vec2 projected = p.xz - sun_slope * p.y;
	float density = 0.0;
	for (int i = 0; i < shaft_count; i++) {
		vec4 shaft = shafts[i];
		vec2 delta = projected - shaft.xy;
		// The broad penumbra and the narrow neighbouring slit share the
		// sun's direction. Shadow maps cut both against the actual walls.
		vec2 slit = vec2(0.48 * delta.x, delta.y + 0.16 * delta.x);
		float r2 = dot(slit, slit);
		vec2 split = slit - vec2(-4.0, 14.0);
		float beam = exp(-r2 / 38.0) + 0.10 * exp(-r2 / 335.0);
		beam += 0.29 * exp(-dot(split, split) / 18.0);
		density += shaft.w * beam * smoothstep(-5.0, 14.0, p.y - shaft.z);
	}
	vec2 flow = p.xz * 0.0033 + p.y * vec2(0.0009, -0.0012) - TIME * vec2(0.0012, 0.0003);
	float dust = textureLod(weathering, flow, 0.0).r;
	DENSITY = 0.0037 * density * fade * (0.66 + 0.7 * dust);
	ALBEDO = vec3(1.0, 0.75, 0.57);
}
