shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_never, specular_disabled, skip_vertex_transform;
#include "res://shaders/sand_scattering.gdshaderinc"

instance uniform float density_scale = 1.0;

varying flat vec2 scroll;
varying flat vec2 sprite_size;
varying flat float age;

void vertex() {
	age = INSTANCE_CUSTOM.y;
	COLOR.rgb = spray_tint(INSTANCE_ID, age);
	scroll = fract(float(INSTANCE_ID) * vec2(0.618034, 0.414214));
	// Each world-space puff retains the bolt's lateral axis at emission.
	float side = (INSTANCE_ID % 2 == 0) ? 1.0 : -1.0;
	vec3 outwards = MODELVIEW_MATRIX[0].xyz * side;
	float spread = (1.0 - exp(-age * 3.8)) * (0.84 + 1.17 * scroll.x);
	vec3 eye = MODELVIEW_MATRIX[3].xyz + outwards * (0.08 + spread);
	eye -= VIEW_MATRIX[1].xyz * 0.39;
	float width = (0.34 + 2.23 * sqrt(age)) * (0.79 + scroll.y * 0.45);
	sprite_size = vec2(width, width * 0.64);
	VERTEX = eye + vec3(VERTEX.xy * sprite_size, 0.0);
}

void fragment() {
	vec2 p = sand_particle_uv(UV, sprite_size) - 0.5;
	vec4 cloud = sand_cloud(scroll - vec2(0.0, age * 0.095), p * sprite_size, COLOR.rgb);
	NORMAL = sand_ambient_normal(VIEW_MATRIX);
	ALBEDO = cloud.rgb;
	EMISSION = vec3(1.05, 0.052, 0.018) * (1.0 - smoothstep(0.0, 0.27, age));
	float edge = 1.0 - smoothstep(0.015, 0.245, dot(p, p));
	float fade = soft_depth(SCREEN_UV, VERTEX.z, INV_PROJECTION_MATRIX, 0.32);
	ALPHA = sand_opacity * density_scale * (0.16 + 0.53 * cloud.a) * edge * (1.0 - age) * fade;
}
