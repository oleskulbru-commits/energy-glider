shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_never, specular_disabled, skip_vertex_transform;
#include "res://shaders/sand_scattering.gdshaderinc"

instance uniform float density_scale = 1.0;

varying flat vec2 sample_offset;
varying flat float age;
varying flat float jet;
varying flat vec2 sprite_size;

void vertex() {
	// Several grains share each launch direction, forming irregular fans
	// on the impact plane. The outside layer spreads low across the sand.
	float id = float(INSTANCE_ID);
	float group = floor(id / 3.0);
	jet = step(group, 8.0);
	sample_offset = fract((id + 0.73) * vec2(0.618034, 0.414214));
	float angle = 2.399963 * group + sample_offset.x * mix(0.68, 0.15, jet);
	float slope = fract(group * 0.732 + 0.19);
	float t = INSTANCE_CUSTOM.y;
	age = min(1.0, t * (1.0 + 0.37 * sample_offset.y + 0.24 * jet));
	COLOR.rgb = spray_tint(INSTANCE_ID, age);
	float reach = (1.0 - exp(-5.4 * t)) * (0.59 + 0.61 * sample_offset.y);
	float radius = reach * (1.92 + slope * 1.12 - jet * 1.27);
	float lift = mix(0.14, 0.78 + 1.01 * slope, jet);
	float height = max(0.03, lift * reach - 2.85 * t * t);
	vec3 local = vec3(cos(angle) * radius, height, sin(angle) * radius);
	vec3 v = mat3(MODELVIEW_MATRIX) * local;
	vec3 center = MODELVIEW_MATRIX[3].xyz + v;
	vec2 axis = v.xy / max(length(v.xy), 0.001);
	vec2 side = vec2(axis.y, -axis.x);
	float width = (0.44 + 1.38 * sqrt(t)) * (1.0 + sample_offset.x) * (1.0 - 0.66 * jet);
	float length_m = width * 1.12 + jet * min(1.0, length(v)) * (1.4 - age);
	sprite_size = vec2(width, length_m);
	VERTEX = center + vec3(axis * length_m * VERTEX.y + side * width * VERTEX.x, 0.0);
}

void fragment() {
	vec2 p = sand_particle_uv(UV, sprite_size) - 0.5;
	vec4 dust = sand_cloud(sample_offset + vec2(0.0, age * 0.14), p * sprite_size, COLOR.rgb);
	float edge = 1.0 - smoothstep(0.01, 0.24, dot(p, p));
	float hot = 1.0 - smoothstep(0.01, 0.34, age);
	NORMAL = sand_ambient_normal(VIEW_MATRIX);
	ALBEDO = dust.rgb * (1.0 - jet * 0.25);
	EMISSION = vec3(0.89, 0.105, 0.021) * hot * (0.4 + dust.a);
	float fade = 1.0 - smoothstep(0.16, 0.98, age);
	ALPHA = sand_opacity * density_scale * (0.26 + dust.a) * edge * fade *
		soft_depth(SCREEN_UV, VERTEX.z, INV_PROJECTION_MATRIX, 0.24) * smoothstep(0.8, 3.8, -VERTEX.z);
}
