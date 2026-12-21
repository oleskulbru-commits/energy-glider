shader_type spatial;

uniform sampler2D sand : source_color, repeat_enable, filter_nearest;
uniform sampler2D ripples : hint_normal, repeat_enable, filter_nearest;
uniform sampler2D weathering : repeat_enable, filter_linear_mipmap;
uniform vec4 sand_tint : source_color;
uniform float sand_scale;

varying vec3 location;
varying vec3 surface_normal;

void vertex() {
	location = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	surface_normal = MODEL_NORMAL_MATRIX * NORMAL;
}

void fragment() {
	vec3 n = normalize(surface_normal);
	vec2 uv = vec2(location.x, -location.z) * sand_scale;
	vec3 base = texture(sand, uv).rgb * sand_tint.rgb;
	vec2 wave = texture(ripples, uv).rg * 2.0 - 1.0;
	vec3 detail = vec3(wave.x, 0.0, -wave.y);
	float rock = 0.0;
	if (COLOR.r > 0.0) {
		// Terrain red stores the region weight. Loose rocks also have green set.
		vec2 p = location.xz + vec2(0.31, -0.48) * location.y;
		float bed = texture(weathering, p / 330.0).r;
		float chips = texture(weathering, p / 44.0).r;
		float grit = texture(weathering, p / 6.0).r;
		float patch = bed * 0.59 + chips * 0.41;
		float blend = smoothstep(0.0, 1.0, COLOR.r + (bed - 0.5) * COLOR.r * (1.0 - COLOR.r));
		float face = smoothstep(0.025, 0.32, 1.0 - n.y);
		float mesa = smoothstep(14.0, 27.0, location.y + 4.0 * (chips - 0.5)) * blend;
		float gravel = smoothstep(0.49, 0.64, patch + (grit - 0.5) * 0.32);
		rock = max(COLOR.g, blend * max(max(face, mesa), gravel * 0.76));

		// Windblown sand collects in the wash and breaks up the base of each cliff.
		vec3 silt = mix(vec3(0.48, 0.72, 0.84), vec3(0.91, 1.45, 1.62), bed);
		base *= mix(vec3(1.0), silt * (0.66 + 0.61 * grit), blend);
		float h = location.y + 2.6 * bed + 0.54 * chips + 0.14 * grit;
		float bands = texture(weathering, vec2(h * 0.012, bed * 0.038)).r;
		float vein = texture(weathering, vec2(h * 0.055, chips * 0.043)).r;
		vec3 stone = mix(vec3(0.047, 0.023, 0.019), vec3(0.32, 0.159, 0.068), smoothstep(0.23, 0.82, bands));
		stone *= 0.16 + 0.62 * chips + 0.43 * grit + 0.57 * vein;
		stone *= mix(0.48, 1.0, smoothstep(8.0, 32.0, location.y)) * (1.0 - 0.34 * COLOR.g);
		stone *= 1.0 - 0.31 * smoothstep(0.57, 0.81, chips + (vein - 0.5) * 0.55);
		base = mix(base, stone, rock);
		detail = mix(detail, vec3(chips - 0.5, vein - 0.5, grit - 0.5) * 0.85, rock);
	}
	ALBEDO = base;
	NORMAL = mat3(VIEW_MATRIX) * normalize(n + detail - dot(n, detail) * n);
	ROUGHNESS = 0.94;
	SPECULAR = 0.18;
}
