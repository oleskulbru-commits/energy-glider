uniform sampler2D settled_sand : source_color, filter_nearest_mipmap, repeat_enable;
uniform vec4 deposit_tint : source_color;

// Use the same sand scan, density and prevailing wind as the ground. Only
// low, unlit metal collects this layer. The windward faces stay scoured.
void tower_dust(vec3 p, vec3 n, inout vec3 base, inout float metalness,
		inout float roughness, inout float access) {
	if (p.y < 2.1) {
		vec2 wind = vec2(0.94, -0.341);
		float lee = smoothstep(-0.8, 0.7, dot(n.xz, wind));
		float shelf = max(0.0, n.y);
		vec2 uv = abs(n.y) > max(abs(n.x), abs(n.z)) ? p.xz * vec2(1.0, -1.0)
				: vec2(abs(n.x) > abs(n.z) ? p.z : p.x, -p.y);
		vec3 sand = texture(settled_sand, uv * WORLD_TEXELS_PER_M / float(textureSize(settled_sand, 0).x)).rgb;
		float across = dot(p.xz, vec2(-wind.y, wind.x));
		float line = 0.09 + 0.38 * lee + 0.14 * sin(across * 2.3) + 0.09 * sin(across * 5.1);
		float grains = clamp(0.5 + (sand.r - 0.38) * 2.1, 0.0, 1.0);
		float bank = 1.0 - smoothstep(line - 0.3, line + 0.27, p.y - 0.24 * grains);
		float veil = (0.07 + 0.12 * lee + 0.35 * shelf) * (1.0 - smoothstep(0.28, 2.1, p.y));
		float amount = clamp((bank * 0.54 + veil) * (0.46 + 0.68 * grains), 0.0, 0.82);
		base = mix(base, sand * deposit_tint.rgb, amount);
		metalness *= 1.0 - amount;
		roughness = mix(roughness, 0.93, amount);
		access *= mix(0.48, 1.0, smoothstep(-0.06, 0.32, p.y));
	}
}
