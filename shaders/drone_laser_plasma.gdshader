shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, skip_vertex_transform;

#include "res://shaders/vfx_pixels.gdshaderinc"
#include "res://shaders/vfx_intensity.gdshaderinc"
#include "res://shaders/fire_light.gdshaderinc"
uniform sampler2D sand_noise : repeat_enable, filter_nearest;
varying flat vec2 sprite_size;
instance uniform vec3 drift = vec3(0.0);

varying flat vec2 seed;
varying flat float age;

void vertex() {
	// Sweep out along the slope, then pull the roots of the flames up off the sand.
	float id = float(INSTANCE_ID);
	seed = fract((id + 0.39) * vec2(0.414214, 0.732051));
	// Expand at impact speed, then let cooling and breakup take much longer.
	float t = INSTANCE_CUSTOM.y;
	age = min(1.0, t * (0.91 + 0.25 * seed.x) + 0.1 * (1.0 - exp(-12.0 * t)) * (1.0 - t));
	float angle = id * 2.399963 + 0.48 * seed.y;
	vec3 dir = vec3(cos(angle), 0.24 + 1.08 * seed.y, sin(angle));
	float reach = (1.45 + 1.27 * seed.x) * (1.0 - exp(-22.0 * t));
	vec3 tip = normalize(dir) * reach;
	tip.y += 0.85 * age;
	vec3 root = tip * smoothstep(0.12, 1.2, age);
	vec3 axis = mat3(MODELVIEW_MATRIX) * (tip - root);
	vec2 across = vec2(axis.y, -axis.x) / max(length(axis.xy), 0.001);
	float width = (1.35 - 0.46 * seed.x) * smoothstep(0.0, 0.075, t);
	VERTEX = (MODELVIEW_MATRIX * vec4(mix(root, tip, 1.0 - UV.y), 1.0)).xyz;
	// Only the lifted fragments move with the slipstream, slowing to rest.
	float carry = smoothstep(0.48, 0.76, seed.y);
	VERTEX += mat3(VIEW_MATRIX) * drift * carry * t * (2.0 - t);
	sprite_size = vec2(width * length(MODELVIEW_MATRIX[0].xyz), length(axis));
	VERTEX.xy += across * (UV.x - 0.5) * sprite_size.x;
}

void fragment() {
	// Advect the flame texture from the root to the tip. The hot filament
	// burns out first, leaving pockets of orange along the curling edges.
	vec2 uv = vfx_uv(UV, sprite_size, VFX_FINE_TEXELS_PER_M);
	vec2 flow = seed + uv * 0.15 + vec2(0.0, age * 0.4);
	float curl = texture(sand_noise, flow).r - 0.5;
	float detail = texture(sand_noise, flow * 3.3 + vec2(curl * 0.09, 0.0)).r;
	float x = abs(uv.x - 0.5 + curl * 0.28);
	float shape = smoothstep(0.0, 0.19, uv.y) * (1.0 - smoothstep(0.65, 1.0, uv.y));
	float column = 1.0 - smoothstep(0.0, 0.1 + 0.42 * uv.y, x);
	float heat = shape * column + 0.68 * (detail - 0.5) + curl * 0.55 - age * 1.14;
	float flash = (1.0 - smoothstep(0.0, 0.09, age)) * smoothstep(0.78, 1.0, heat);
	ALBEDO = mix(fire_radiance(heat), FIRE_FLASH, flash);
	ALPHA = shape * smoothstep(0.08, 0.52, heat) * (1.0 - smoothstep(0.31, 0.49, x))
		* mix(VFX_TRAIL, VFX_PEAK, flash)
		* smoothstep(1.5, 5.0, -VERTEX.z) * (1.0 - smoothstep(0.47, 0.93, age));
}
