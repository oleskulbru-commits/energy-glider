shader_type spatial;

#include "res://shaders/test/terrain_normals.gdshaderinc"
#include "res://shaders/test/desert_sediment.gdshaderinc"

uniform bool bank_weights = false;

#include "res://shaders/test/campaign_ground.gdshaderinc"

varying vec3 location;
varying vec3 surface_normal;

void vertex() {
	location = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	surface_normal = MODEL_NORMAL_MATRIX * NORMAL;
	if (!bank_weights) {
		COLOR = dune_banks(location);
	}
}

void fragment() {
	vec3 n = normalize(surface_normal);
	vec3 base, relief;
	float roughness, cavity;
	float distance_m = length(VERTEX);
	vec4 banks = COLOR;
	if (crossing.x != 0.0 && distance_m < 142.0) {
		// Match the adjacent mesh at the join, even on a coarser grid.
		banks = mix(dune_banks(location), banks, smoothstep(8.0, 156.0, abs(crossing.x - location.x)));
	}
	dune_bed(location, n, distance_m, banks, 1.0, base, relief, roughness, cavity);
	if (crossing.x != 0.0) {
		mineral_mix(location, distance_m, base, relief, roughness, cavity);
	}
	NORMAL = mat3(VIEW_MATRIX) * surface_relief(n, relief);
	ALBEDO = base;
	ROUGHNESS = roughness;
	AO = cavity;
	SPECULAR = 0.2;
}
