shader_type spatial;

#include "res://shaders/test/terrain_normals.gdshaderinc"
#include "res://shaders/test/desert_sediment.gdshaderinc"

uniform bool bank_weights = false;

#include "res://shaders/test/campaign_ground.gdshaderinc"
#include "res://shaders/test/dune_drift.gdshaderinc"
#include "res://shaders/test/dune_light.gdshaderinc"
#include "res://shaders/test/terrain_skyline.gdshaderinc"

varying vec3 location;
varying vec3 surface_normal;
varying float exposure;

void vertex() {
	location = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	VERTEX.y = terrain_height(VERTEX.y, location.xz - MAIN_CAM_INV_VIEW_MATRIX[3].xz, false);
	surface_normal = MODEL_NORMAL_MATRIX * NORMAL;
	exposure = 1.0 - sand_cover(location.xz);
	// The distant lattice has no local lighting probes.
	dune_fill = skyline_patch ? vec4(0.0) : dune_return(CUSTOM0, 1.0 - exposure);
	if (crossing.x != 0.0) {
		dune_fill *= smoothstep(8.0, 160.0, abs(location.x - crossing.x));
	}
	dune_fill *= 1.0 - smoothstep(310.0, 496.0, distance(location, CAMERA_POSITION_WORLD));
	if (!bank_weights || skyline_patch) {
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
	dune_bed(location, n, distance_m, banks, 1.0, exposure, base, relief, roughness, cavity);
	if (crossing.x != 0.0) {
		mineral_mix(location, distance_m, base, relief, roughness, cavity);
	}
	NORMAL = mat3(VIEW_MATRIX) * surface_relief(n, relief);
	ALBEDO = base * (1.0 - 0.55 * dune_fill.a);
	EMISSION = base * dune_fill.rgb * cavity;
	ROUGHNESS = roughness;
	AO = cavity * (1.0 - dune_fill.a);
	SPECULAR = 0.2;
}
