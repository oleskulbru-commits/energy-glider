shader_type spatial;

#include "res://shaders/texel_density.gdshaderinc"
#include "res://shaders/test/terrain_normals.gdshaderinc"
#include "res://shaders/test/desert_sediment.gdshaderinc"
#include "res://shaders/test/dune_bed.gdshaderinc"

// In mesh order, eight heights around the shaft then four per support.
instance uniform vec4 shaft_a;
instance uniform vec4 shaft_b;
instance uniform vec4 shoe_a;
instance uniform vec4 shoe_b;
instance uniform vec4 shoe_c;
instance uniform vec4 shoe_d;
varying vec3 location;
varying vec3 surface_normal;
varying vec3 bank;

void vertex() {
	vec4 h[6] = {shaft_a, shaft_b, shoe_a, shoe_b, shoe_c, shoe_d};
	int a = int(UV.x);
	int b = int(UV.y);
	// Settle into the ground before the near mesh is culled.
	float distance_m = length(MODEL_MATRIX[3].xyz - CAMERA_POSITION_WORLD);
	VERTEX.y -= smoothstep(60.0, 96.0, distance_m) * 0.5;
	bank = VERTEX;
	VERTEX.y += mix(h[a / 4][a % 4], h[b / 4][b % 4], fract(UV.x));
	location = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	surface_normal = MODEL_NORMAL_MATRIX * NORMAL;
}

void fragment() {
	// Reveal the native rock or salt through thinning grains. Keep the
	// breakup on the sand grid even in the last kilometres of a campaign.
	vec2 cell = floor(bank.xz * WORLD_TEXELS_PER_M);
	float grain = textureLod(sand_noise, cell * 0.033, 0.0).r;
	float patch = textureLod(sand_noise, cell * 0.006, 1.0).r;
	ALPHA = smoothstep(-0.014, 0.135, bank.y + (patch - 0.5) * 0.18 + (grain - 0.5) * 0.08);
	vec3 n = normalize(surface_normal);
	vec3 base, relief;
	float roughness, cavity;
	dune_bed(location, n, length(VERTEX), vec4(0.0), 1.0, 0.0, base, relief, roughness, cavity);
	NORMAL = mat3(VIEW_MATRIX) * surface_relief(n, relief);
	ALBEDO = base;
	AO = cavity;
	ROUGHNESS = roughness;
	SPECULAR = 0.2;
}
