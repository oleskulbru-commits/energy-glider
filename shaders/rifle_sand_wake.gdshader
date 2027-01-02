shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_never, specular_disabled, skip_vertex_transform;
#include "res://shaders/sand_scattering.gdshaderinc"

instance uniform float elapsed;
instance uniform vec3 wind;
instance uniform float density_scale = 1.0;

varying flat float age;
varying flat float density;
varying flat float path_center;
varying flat vec2 sprite_size;

void vertex() {
	age = clamp(elapsed - INSTANCE_CUSTOM.x, 0.0, 1.0);
	float step_m = INSTANCE_CUSTOM.y;
	float travel = INSTANCE_CUSTOM.z + 0.5 * step_m;
	float altitude = INSTANCE_CUSTOM.w;
	float spread = age * (2.0 - age);
	// Let the slug clear each strip before the wind starts bending it.
	float drift = smoothstep(0.16, 1.0, age);
	float curl = sin(travel * 1.35 - age * 4.8);
	vec3 center = MODEL_MATRIX[3].xyz;
	center += wind * (0.10 * drift);
	center.y += drift * (0.14 + 0.09 * curl);
	vec3 eye = (VIEW_MATRIX * vec4(center, 1.0)).xyz;
	vec3 axis = -MODELVIEW_MATRIX[2].xyz;
	vec2 line = axis.xy - eye.xy * (axis.z / min(eye.z, -0.01));
	float projected = length(line);
	vec2 along = projected > 0.001 ? line / projected : vec2(1.0, 0.0);
	vec2 across = vec2(-along.y, along.x);
	// Overlapping wisps spread apart as the pressure wave rolls outwards.
	float half_width = 0.085 + (0.45 + 0.11 * curl) * spread;
	float half_length = 0.94 * step_m * min(projected, 1.7) + 0.46 * half_width;
	vec2 p = UV * 2.0 - 1.0;
	VERTEX = eye;
	VERTEX.xy += along * p.x * half_length + across * p.y * half_width;
	path_center = travel;
	sprite_size = 2.0 * vec2(half_length, half_width);
	density = smoothstep(0.0, 0.065, age) * (1.0 - smoothstep(0.21, 1.0, age));
	density *= (1.0 - smoothstep(2.4, 7.5, altitude)) * smoothstep(0.0, 6.0, length(wind));
	density *= (1.0 - smoothstep(40.0, 68.0, -eye.z)) * mix(0.45, 1.0, min(projected * 3.0, 1.0));
	if (eye.z > -0.8 || density < 0.001) {
		VERTEX = eye;
	}
}

void fragment() {
	NORMAL = sand_ambient_normal(VIEW_MATRIX);
	vec2 p = 2.0 * sand_particle_uv(UV, sprite_size) - 1.0;
	p.x = path_center + p.x * 0.5 * sprite_size.x;
	float curl = 0.19 * sin(p.x * 2.2 - age * 6.0) + 0.08 * sin(p.x * 6.2 + age * 7.2);
	p.y += curl * smoothstep(0.10, 0.68, age);
	// Keep a channel of clearer air between two ragged edges of lifted sand.
	float edge = abs(abs(p.y) - mix(0.27, 0.47, age));
	float roll = 1.0 - smoothstep(0.04, 0.45, edge);
	vec4 cloud = sand_cloud(vec2(-age * 0.08, age * 0.12), vec2(p.x, p.y * 0.5 * sprite_size.y),
			mix(WIND_GRAIN, WIND_DUST, age));
	float taper = 1.0 - smoothstep(0.12, 1.0, abs(UV.x * 2.0 - 1.0));
	taper *= 1.0 - smoothstep(0.6, 1.0, abs(UV.y * 2.0 - 1.0));
	float opacity = density * taper * (0.14 + 0.86 * roll) * (0.12 + 0.73 * cloud.a);
	ALBEDO = cloud.rgb;
	ALPHA = sand_opacity * density_scale * opacity * soft_depth(SCREEN_UV, VERTEX.z, INV_PROJECTION_MATRIX, 0.38);
	if (ALPHA <= 0.0) {
		discard;
	}
}
