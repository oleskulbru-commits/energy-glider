shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_never, skip_vertex_transform, specular_disabled;
#include "res://shaders/sand_scattering.gdshaderinc"

uniform vec4 gust;
varying flat vec2 size_m;
varying flat vec2 offset;
varying flat float opacity;

void vertex() {
	vec4 seed = INSTANCE_CUSTOM;
	float age = fract(seed.x + gust.z * 0.094);
	float h = age * age;
	float spin = gust.z * 1.83 + seed.y * TAU - age * 8.0;
	float skirt = 1.0 - smoothstep(0.0, 0.23, age);
	float radius = (0.78 + 3.9 * h + skirt * 4.6) * (0.46 + 0.61 * seed.z);
	vec2 spiral = vec2(cos(spin), sin(spin)) * radius;
	spiral += gust.xy * (h * 7.2 + sin(6.1 * age - gust.z * 0.94) * age * 1.85);
	spiral += vec2(-gust.y, gust.x) * age * sin(10.3 * age - gust.z * 0.67);
	vec3 center = vec3(spiral.x, 0.2 + h * 29.0, spiral.y);
	size_m = vec2(3.7 + 10.4 * h + skirt * 3.6, 4.4 + 9.7 * h - skirt * 1.92);
	size_m *= 0.76 + 0.46 * seed.w;
	offset = seed.yz * 6.0 + vec2(0.027, -0.035) * gust.z;
	VERTEX = (MODELVIEW_MATRIX * vec4(center, 1.0)).xyz;
	float clearance = smoothstep(3.0, 16.0, -VERTEX.z);
	VERTEX.xy += (UV - 0.5) * size_m * clearance;
	opacity = gust.w * clearance * smoothstep(0.0, 0.07, age) * (1.0 - smoothstep(0.40, 1.0, age));
}

void fragment() {
	vec2 p = sand_particle_uv(UV, size_m) - 0.5;
	vec4 puff = sand_cloud_at(offset + p * 0.38, mix(WIND_DUST, SALT_DUST, salt_fraction));
	float edge = max(1.0 - dot(p, p) * 4.0, 0.0);
	NORMAL = sand_ambient_normal(VIEW_MATRIX);
	ALBEDO = puff.rgb;
	ALPHA = sand_opacity * opacity * edge * edge * (0.043 + 0.25 * puff.a)
			* soft_depth(SCREEN_UV, VERTEX.z, INV_PROJECTION_MATRIX, 0.82);
}
