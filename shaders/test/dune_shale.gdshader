shader_type spatial;

#include "res://shaders/test/terrain_normals.gdshaderinc"

uniform sampler2D bedrock : source_color, repeat_enable, filter_nearest_mipmap;
uniform sampler2D bedrock_surface : repeat_enable, filter_nearest_mipmap;
uniform float density;
varying vec3 world;
varying vec3 face;
varying float dust;

void vertex() {
	mat3 m = mat3(MODEL_MATRIX);
	vec3 pivot = MODEL_MATRIX[3].xyz;
	// Thin the scattered fragments into the sand before the batch is culled.
	float visible = 1.0 - smoothstep(86.0, 134.0, distance(pivot, CAMERA_POSITION_WORLD));
	float layer = fract(dot(pivot.xz, vec2(0.139, -0.217)));
	VERTEX.xz *= 0.94 + 0.12 * sin(6.3 * layer + 3.8 * VERTEX.z);
	VERTEX.y += layer * VERTEX.x * 0.27;
	dust = smoothstep(0.18, 0.85, VERTEX.y) * (0.44 + 0.55 * layer);
	VERTEX *= visible;
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 scale2 = vec3(dot(m[0],m[0]), dot(m[1],m[1]), dot(m[2],m[2]));
	face = m * (NORMAL / scale2);
}

void fragment() {
	vec3 n = normalize(face);
	vec2 uv = vec2(world.x, -world.z) * density / vec2(textureSize(bedrock, 0));
	vec4 grain = texture(bedrock, uv);
	vec4 detail = texture(bedrock_surface, uv);
	float cap = smoothstep(0.42, 0.91, n.y) * dust;
	float rock = 0.034 + dot(grain.rgb, vec3(0.27, 0.52, 0.14));
	ALBEDO = rock * mix(vec3(0.38, 0.43, 0.57), vec3(1.54, 0.76, 0.48), cap) * (0.49 + 0.56 * detail.a);
	NORMAL = mat3(VIEW_MATRIX) * surface_relief(n, vec3(detail.r - 0.5, 0.0, 0.5 - detail.g) * 1.52);
	ROUGHNESS = detail.b;
	SPECULAR = 0.18;
}
