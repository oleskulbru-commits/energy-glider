shader_type spatial;

#include "res://shaders/test/terrain_normals.gdshaderinc"
#include "res://shaders/test/fractured_haze.gdshaderinc"
#include "res://shaders/test/fractured_light.gdshaderinc"
#include "res://shaders/test/fractured_beds.gdshaderinc"

uniform sampler2D plate_color : source_color, repeat_enable, filter_nearest_mipmap;
uniform sampler2D plate_surface : repeat_enable, filter_nearest_mipmap;
uniform sampler2D cliff_color : source_color, repeat_enable, filter_nearest_mipmap;
uniform sampler2D cliff_surface : repeat_enable, filter_nearest_mipmap;
uniform sampler2D weathering : repeat_enable, filter_nearest;
uniform float density;
varying vec3 position;
varying vec3 face;
varying float exposure;
varying flat float basalt;
varying flat float rim_y;
varying vec4 indirect;

void vertex() {
	// Vary the broken edge in place, even for fragments batched together.
	vec2 phase = fract(MODEL_MATRIX[3].xz * vec2(0.547, 0.313) + MODEL_MATRIX[3].zx * 0.217);
	float ridge = dot(VERTEX.xz, vec2(3.2, 1.9)) + phase.x * 6.28;
	VERTEX.y *= 0.86 + 0.24 * sin(ridge) + 0.20 * phase.y;
	VERTEX.xz *= 0.94 + 0.11 * cos(ridge + phase.y * 4.7);
	exposure = smoothstep(-0.03, 0.79, VERTEX.y);
	position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// Correct the normal for the very different thicknesses of rim flakes.
	mat3 m = mat3(MODEL_MATRIX);
	vec3 scale2 = vec3(dot(m[0],m[0]), dot(m[1],m[1]), dot(m[2],m[2]));
	// Dark, freshly exposed stones are more frequent in the fine gravel.
	basalt = smoothstep(0.17, 0.83, phase.y) * (1.0 - smoothstep(0.09, 0.59, scale2.x));
	face = m * (NORMAL / max(scale2, vec3(0.000001)));
	rim_y = INSTANCE_CUSTOM.g > 0.5 ? INSTANCE_CUSTOM.r : MODEL_MATRIX[3].y;
	indirect = fault_light(CUSTOM0 * CUSTOM0, normalize(face));
}

void fragment() {
	vec3 n = normalize(face);
	vec3 cell = (floor(position * density) + 0.5) / density;
	float dust = texture(weathering, cell.xz * 0.12 + cell.y * 0.05).r;
	vec3 w = n * n;
	w *= w;
	w /= max(dot(w, vec3(1.0)), 0.001);
	vec3 p = position * density / float(textureSize(cliff_color, 0).x);
	vec2 t = vec2(position.x, -position.z) * density / float(textureSize(plate_color, 0).x);
	vec4 cap = texture(plate_color, t);
	vec4 top = texture(plate_surface, t);
	vec4 x = texture(cliff_surface, p.zy);
	vec4 z = texture(cliff_surface, p.xy);
	vec3 scan = texture(cliff_color, p.zy).rgb * w.x + texture(cliff_color, p.xy).rgb * w.z;
	vec3 wall = fault_wall(scan, 1.0 - w.y, fault_beds(cell, dust, length(VERTEX)));
	vec3 crust = fault_crust(cap.rgb, dust) * (0.84 + 0.38 * cap.a);
	vec4 surface = w.x * x + w.y * top + w.z * z;
	float ore = UV.y * smoothstep(0.48, 0.9, dust + 0.31 * cap.a);
	vec3 stone = mix(wall + w.y * crust, vec3(0.43, 0.27, 0.15), 0.52 * ore);
	float rind = smoothstep(0.42, 0.83, n.y + 0.54 * (dust - 0.5));
	stone *= mix(vec3(1.0), vec3(1.23, 1.28, 1.28), rind);
	vec3 fresh = (0.031 + 0.45 * dot(stone, vec3(0.3, 0.55, 0.15))) * vec3(0.91, 0.82, 0.80);
	stone = mix(stone, fresh, basalt * (1.0 - 0.28 * rind));
	ALBEDO = stone * mix(0.55, 1.08, exposure) * clamp(UV.x, 0.46, 1.15) * (0.59 + 0.5 * surface.a);
	float drop = max(0.0, rim_y - position.y);
	AO = indirect.a;
	ALBEDO *= vec3(0.78, 0.88, 1.0) * mix(0.54, 1.0, AO) * exp(-0.022 * drop);
	EMISSION = ALBEDO * fault_fill(indirect, drop);
	vec3 relief = vec3(w.z * z.x + w.y * top.x, w.x * x.y + w.z * z.y, w.x * x.x + w.y * top.y);
	NORMAL = mat3(VIEW_MATRIX) * surface_relief(n, 1.72 * (relief - 0.5 * (1.0 - w)));
	ROUGHNESS = surface.b;
	SPECULAR = 0.12 + 0.12 * ore;
	FOG = fault_dust(CAMERA_POSITION_WORLD, position, drop, weathering);
}
