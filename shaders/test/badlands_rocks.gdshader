shader_type spatial;

#include "res://shaders/test/terrain_normals.gdshaderinc"
#include "res://shaders/texel_density.gdshaderinc"

// Both packed maps store surface slope in RG, tint in B and shading in A.
uniform sampler2D crust : repeat_enable, filter_nearest_mipmap;
uniform sampler2D bedding : repeat_enable, filter_nearest_mipmap;
uniform sampler2D sand : source_color, repeat_enable, filter_nearest_mipmap;
uniform vec4 sand_tint : source_color;
uniform float texels_per_metre = WORLD_TEXELS_PER_M;
varying vec3 location;
varying vec3 face_normal;
varying float height_above_base;
varying float weathering;

void vertex() {
	location = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	face_normal = MODEL_NORMAL_MATRIX * NORMAL;
	height_above_base = VERTEX.y * length(MODEL_MATRIX[1].xyz);
	// Keep variation stable when a chunk's instances are batched again.
	weathering = fract(dot(MODEL_MATRIX[3].xz, vec2(0.127, 0.173)));
}

void fragment() {
	vec3 n = normalize(face_normal);
	vec3 weights = n * n;
	weights *= weights;
	weights /= dot(weights, vec3(1.0));
	float scale = texels_per_metre / float(textureSize(crust, 0).x);
	vec3 p = location * scale;

	// Vary the fractures per formation, keeping the same world-space
	// texel density on its upright faces and exposed crown.
	vec3 q = p + vec3(0.83, 0.71, -0.57) * weathering;
	vec4 c_x = texture(crust, q.zy + vec2(0.37, 0.16));
	vec4 c_y = texture(crust, q.xz);
	vec4 c_z = texture(crust, q.xy + vec2(0.12, 0.57));
	vec4 chip = weights.x * c_x + weights.y * c_y + weights.z * c_z;
	vec2 dx = c_x.rg * 2.0 - 1.0;
	vec2 dy = c_y.rg * 2.0 - 1.0;
	vec2 dz = c_z.rg * 2.0 - 1.0;
	vec3 relief = weights.x * vec3(0.0, dx.y, dx.x) + weights.y * vec3(dy.x, 0.0, dy.y)
			+ weights.z * vec3(dz, 0.0);

	// Continuous beds cross adjacent pieces of a formation. A small dip
	// changes where they meet each face without stretching the cracks.
	vec2 strike = vec2(0.8, -0.6);
	float h = p.y + dot(p.xz, vec2(0.026, 0.018)) + 0.039 * sin(p.x * 1.53 + p.z * 1.81);
	vec4 bed = texture(bedding, vec2(dot(p.xz, strike), h));
	float layers = (1.0 - weights.y) * (1.0 - UV.y);
	vec2 slope = bed.rg * 2.0 - 1.0;
	relief += vec3(slope.x * strike.x, slope.y, slope.x * strike.y) * layers;

	// UV.x carries the recess shading, UV.y distinguishes dark basalt.
	float pigment = mix(chip.b, bed.b, 0.65 * layers) + 0.11 * (weathering - 0.5);
	vec3 stone = mix(vec3(0.059, 0.023, 0.016), vec3(0.229, 0.089, 0.039),
			smoothstep(0.23, 0.67, pigment));
	stone = mix(stone, vec3(0.378, 0.197, 0.101), smoothstep(0.58, 0.86, pigment));
	vec3 basalt = mix(vec3(0.031, 0.022, 0.021), vec3(0.150, 0.093, 0.066),
			smoothstep(0.27, 0.73, chip.b));
	float flake = smoothstep(0.67, 0.87, chip.b + 0.24 * length(relief));
	basalt = mix(basalt, vec3(0.29, 0.151, 0.070), 0.72 * flake);
	stone = mix(stone, basalt, UV.y);
	float cavity = max(0.15, chip.a * mix(0.72, bed.a, layers) / (0.72 * 0.72));

	// Fine drift collects in patches on shelves, sharing the ground's
	// actual color map, projection and texel spacing.
	vec2 dust_uv = vec2(location.x, -location.z) * (texels_per_metre / float(textureSize(sand, 0).x));
	vec3 drift = texture(sand, dust_uv).rgb * sand_tint.rgb;
	float dust = smoothstep(0.52, 1.16, n.y + 0.64 * (chip.b - 0.5) - 0.18 * relief.z);
	float foot = 1.0 - smoothstep(-0.06, 0.64, height_above_base + 0.7 * (chip.b - 0.5));
	dust = max(dust, 0.78 * foot * smoothstep(-0.35, 0.70, n.y + 0.35 * chip.a));
	float cover = mix(0.48, 0.26, UV.y) * dust;
	ALBEDO = mix(stone, drift, cover) * UV.x * mix(cavity, 1.0, cover);
	relief *= mix(0.82, 0.33, dust);
	NORMAL = mat3(VIEW_MATRIX) * surface_relief(n, relief);
	ROUGHNESS = mix(0.93, 0.75, UV.y) + 0.06 * dust;
	SPECULAR = 0.17;
}
