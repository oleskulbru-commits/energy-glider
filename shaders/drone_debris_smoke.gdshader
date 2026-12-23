shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_never, skip_vertex_transform, specular_disabled;

#include "res://shaders/vfx_pixels.gdshaderinc"
#include "res://shaders/vfx_intensity.gdshaderinc"
uniform sampler2D noise_map : repeat_enable, filter_nearest;
uniform bool smolder = false;
varying flat vec2 sprite_size;
varying flat float age;
varying flat vec2 scroll;
varying flat float opacity;

void vertex() {
	age = INSTANCE_CUSTOM.y;
	float seed = fract(float(INSTANCE_ID) * 0.618);
	vec3 eye = MODELVIEW_MATRIX[3].xyz;
	float width = (0.32 + sqrt(age) * 1.55) * (0.82 + 0.38 * seed);
	if (smolder) {
		width *= 0.74;
	}
	sprite_size = vec2(width);
	VERTEX = eye + vec3((UV - 0.5) * vec2(1.0, -1.0) * width, 0.0);
	scroll = vec2(seed, seed * 0.63 - age * 0.14);
	opacity = VFX_RESIDUAL * (1.0 - smoothstep(0.12, 1.0, age)) * smoothstep(1.0, 5.0, -eye.z);
}

void fragment() {
	vec2 p = vfx_uv(UV, sprite_size, VFX_SOFT_TEXELS_PER_M) * 2.0 - 1.0;
	vec2 flow = scroll + p * 0.14;
	float roll = texture(noise_map, flow).r - 0.5;
	float grain = texture(noise_map, flow * 3.7 + vec2(roll, -roll) * 0.23).r - 0.5;
	float soot = clamp(0.55 + roll * 0.93 + grain * 0.56, 0.0, 1.0);
	float edge = 1.0 - smoothstep(0.08, 1.0, dot(p, p) + (0.5 - soot) * 0.8);
	NORMAL = normalize(vec3(p.x, -p.y + grain, 0.9));
	ALBEDO = mix(vec3(0.17, 0.15, 0.14), vec3(0.026, 0.022, 0.02), soot);
	EMISSION = vec3(1.4, 0.30, 0.045) * (1.0 - smoothstep(0.0, 0.19, age)) * edge;
	ALPHA = opacity * edge * soot * 0.87;
	// Cool exhaust needs to stay distinct from the sunlit sand wake.
	if (smolder) {
		ALBEDO *= vec3(0.22, 0.26, 0.32);
		EMISSION *= 0.035;
		ALPHA = opacity * edge * (0.31 + 0.44 * soot);
	}
}
