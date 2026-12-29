shader_type spatial;

#include "res://shaders/test/terrain_normals.gdshaderinc"

#include "res://shaders/test/badlands_sandstone.gdshaderinc"
#include "res://shaders/test/fractured_haze.gdshaderinc"
#include "res://shaders/test/fractured_beds.gdshaderinc"

uniform sampler2D sand : source_color, repeat_enable, filter_nearest_mipmap;
uniform sampler2D weathering : repeat_enable, filter_nearest;
uniform sampler2D plate_color : source_color, repeat_enable, filter_nearest_mipmap;
uniform sampler2D plate_surface : repeat_enable, filter_nearest_mipmap;
uniform vec4 sand_tint : source_color;
uniform bool weathered_beds = false;
varying vec3 p;
varying vec3 surface_normal;

void vertex() {
	p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	surface_normal = MODEL_NORMAL_MATRIX * NORMAL;
}

void fragment() {
	vec3 n = normalize(surface_normal);
	float steep = 1.0 - smoothstep(0.5, 0.86, abs(n.y));
	vec3 weights = rock_weights(n);
	float near_detail = sandstone_detail(length(VERTEX));
	Sandstone stone = sample_sandstone(p, weights, 0.0, 0.0, near_detail);
	vec3 cell = (floor(p * texels_per_metre) + 0.5) / texels_per_metre;
	float oxide = texture(weathering, cell.xz * 0.023 + cell.y * vec2(0.008, -0.022)).r;
	// Let the Badlands sandstone show through between the fracture seams.
	float lightness = dot(stone.albedo, vec3(0.30, 0.55, 0.15));
	stone.albedo *= 0.86 + 0.35 * oxide;
	stone.albedo = mix(stone.albedo, lightness * fault_beds(cell, oxide, length(VERTEX)), 0.43 * steep);
	float lip = smoothstep(0.83, 1.11, UV.x) * smoothstep(0.14, 0.59, n.y);
	stone.albedo *= 1.0 + vec3(0.20, 0.28, 0.33) * lip;

	// Freshly fractured columns retain a narrow weathered rind at the tips.
	if (UV.y > 0.5) {
		vec3 dyke = (0.048 + lightness * 0.71) * vec3(0.66, 0.51, 0.49);
		stone.albedo = mix(dyke, stone.albedo, 0.34 * oxide + 0.27 * lip);
	}
	if (weathered_beds) {
		float exposure = steep * (1.0 - 0.76 * UV.y);
		stone.albedo *= mix(vec3(1.0), sandstone_sheets(cell, oxide, length(VERTEX)), exposure);
		// Dust catches on the upper bevels. A fresh split is cooler below.
		float shelf = smoothstep(0.03, 0.49, n.y) * smoothstep(0.66, 1.05, UV.x);
		stone.albedo *= mix(vec3(0.97, 1.0, 1.04), vec3(1.19, 1.24, 1.23), shelf);
	}

	// Tilted tops expose the same weathered crust and red sand as their plate.
	float top = smoothstep(0.39, 0.9, n.y);
	if (top > 0.001) {
		vec2 uv = p.xz * texels_per_metre / vec2(textureSize(plate_color, 0));
		vec4 rock = texture(plate_color, uv);
		vec4 cap = texture(plate_surface, uv);
		vec3 crust_tint = fault_crust(rock.rgb, oxide);
		vec2 dune_uv = vec2(p.x, -p.z) * texels_per_metre / vec2(textureSize(sand, 0));
		vec3 dune = texture(sand, dune_uv).rgb * sand_tint.rgb;
		float dust = 0.72 * smoothstep(0.42, 0.85, oxide + 0.36 * rock.a);
		stone.albedo = mix(stone.albedo, mix(crust_tint, dune, dust), top);
		stone.relief = mix(stone.relief, vec3(cap.r - 0.5, 0.0, 0.5 - cap.g) * 2.0, top);
		stone.roughness = mix(stone.roughness, mix(cap.b, 0.96, dust), top);
	}
	// UV.x follows the recess under each lip and the joints between blocks.
	ALBEDO = stone.albedo * mix(1.0, clamp(UV.x, 0.28, 1.18), 0.87);
	NORMAL = mat3(VIEW_MATRIX) * surface_relief(n, stone.relief * 0.89);
	ROUGHNESS = stone.roughness;
	SPECULAR = 0.16;
	FOG = fault_dust(CAMERA_POSITION_WORLD, p, 0.0, weathering);
}
