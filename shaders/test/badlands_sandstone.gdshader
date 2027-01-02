shader_type spatial;

#include "res://shaders/test/terrain_normals.gdshaderinc"

#include "res://shaders/test/badlands_sandstone.gdshaderinc"
#include "res://shaders/test/badlands_regions.gdshaderinc"
#include "res://shaders/test/badlands_light.gdshaderinc"
#include "res://shaders/test/terrain_skyline.gdshaderinc"

uniform sampler2D sand : source_color, repeat_enable, filter_nearest_mipmap;
uniform vec4 sand_tint : source_color;
varying vec3 location;
varying vec3 face_normal;
varying vec4 regions;
varying float height_above_base;
varying float weathering;

void vertex() {
	vec4 transfer = CUSTOM0;
	// Only the combat course's cliff batches carry shoulder flags. UV2
	// holds the tucked position and COLOR holds its matching baked normal.
	if (continuous_beds && INSTANCE_CUSTOM.b == 0.5 &&
			(VERTEX.x < 0.0 ? INSTANCE_CUSTOM.r : INSTANCE_CUSTOM.g) > 0.5) {
		VERTEX.yz = UV2;
		NORMAL = normalize(COLOR.rgb * 2.0 - 1.0);
		transfer = CUSTOM1;
	}
	location = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	regions = continuous_beds ? region_weights(location.xz) : vec4(0.0);
	height_above_base = VERTEX.y * length(MODEL_MATRIX[1].xyz);
	indirect = vec4(0.0, 0.0, 0.0, 1.0);
	if (continuous_beds) {
		// MultiMesh instances stretch each outcrop along three different
		// axes. Undo that scale before testing which ledges can hold sand.
		mat3 axes = mat3(MODEL_MATRIX);
		vec3 scale_sq = vec3(dot(axes[0], axes[0]), dot(axes[1], axes[1]), dot(axes[2], axes[2]));
		if (skyline_enabled) {
			// Keep each formation anchored to its own foot as the distant
			// ridge takes over. Transform world down into the scaled rock.
			vec3 foot_pos = MODEL_MATRIX[3].xyz;
			float d = terrain_range(foot_pos.xz - MAIN_CAM_INV_VIEW_MATRIX[3].xz, true);
			// Preserve the narrow spires above the simpler height field.
			// Westbound this spans 700–940 m, inside the 1,024 m window.
			float t = smoothstep(350.0, 470.0, d);
			vec3 up = vec3(axes[0].y, axes[1].y, axes[2].y) / max(scale_sq, vec3(0.00001));
			VERTEX -= up * (t * max(location.y - foot_pos.y, 0.0)
					+ t * t * t * max(0.0, foot_pos.y + 24.0));
		}
		face_normal = axes * (NORMAL / max(scale_sq, vec3(0.00001)));
		float foot = 1.0 - smoothstep(-0.18, 1.55, height_above_base);
		indirect = rock_irradiance(transfer, regions, normalize(face_normal), foot);
	} else {
		face_normal = MODEL_NORMAL_MATRIX * NORMAL;
	}
	weathering = fract(dot(MODEL_MATRIX[3].xz, vec2(0.127, 0.173)));
}

void fragment() {
	vec3 n = normalize(face_normal);
	vec3 weights = rock_weights(n);
	// The mesh stores recess shading in UV.x and basalt in UV.y.
	float near_detail = sandstone_detail(distance(CAMERA_POSITION_WORLD, location));
	Sandstone stone = sample_sandstone(location, weights, weathering, UV.y, near_detail);
	stone.albedo *= mix(0.87, 1.13, weathering);

	// Drift from the same sand tile as the ground collects in worn recesses.
	vec2 uv = vec2(location.x, -location.z) * (texels_per_metre / float(textureSize(sand, 0).x));
	vec3 drift = texture(sand, uv).rgb * sand_tint.rgb;
	if (continuous_beds) {
		drift *= regional_sand(mineral_field(location.xz), regions);
		stone.albedo = regional_stone(stone, location, n, regions, UV.y, near_detail);
	}
	float dust = smoothstep(0.52, 1.16, n.y + 0.64 * (stone.erosion - 0.5) - 0.18 * stone.relief.z);
	float foot = 1.0 - smoothstep(-0.06, 0.64, height_above_base - 0.7 * (stone.erosion - 0.5));
	dust = max(dust, 0.78 * foot * smoothstep(-0.35, 0.70, n.y + 0.35 * stone.erosion));
	float cover = mix(0.48, 0.26, UV.y) * dust;
	if (continuous_beds) {
		// Wind traps sand against the uphill side of blocks. The broken
		// contact line shares the ground's scale and nearest sampling.
		float skirt = 1.0 - smoothstep(0.0, 2.35, height_above_base - (stone.erosion - 0.5) * 2.6);
		float trapped = skirt * smoothstep(-0.24, 0.83, n.y + 0.6 * stone.erosion);
		cover = max(cover, 0.81 * trapped);
		dust = max(dust, trapped);
	}
	ALBEDO = mix(stone.albedo, drift, cover) * UV.x;
	AO = indirect.a;
	EMISSION = ALBEDO * indirect.rgb;
	ALBEDO *= badlands_sunlight(-VERTEX.z, 1.0 - indirect.a);
	vec3 relief = stone.relief * mix(0.97, 0.33, dust);
	NORMAL = mat3(VIEW_MATRIX) * surface_relief(n, relief);
	ROUGHNESS = mix(stone.roughness, 0.94, cover);
	SPECULAR = 0.17;
}
