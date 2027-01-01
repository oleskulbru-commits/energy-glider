shader_type spatial;
render_mode specular_disabled;

#include "res://shaders/test/fractured_range.gdshaderinc"

void vertex() {
	VERTEX.y = range_height(VERTEX, CAMERA_POSITION_WORLD.xz - MODEL_MATRIX[3].xz);
	rock = VERTEX;
}

void fragment() {
	// The skyline is always hundreds of metres away. Resolve only the
	// broad iron bands and fractures and let the scene fog take the rest.
	float erosion = texture(weathering, (rock.xz + rock.y * vec2(0.17, -0.06)) * 0.008).r;
	float h = rock.y + dot(rock.xz, vec2(0.11, -0.14)) + 9.0 * erosion;
	float layer = smoothstep(0.30, 0.72, texture(weathering, vec2(h * 0.0038, erosion * 0.049)).r);
	vec3 stone = mix(vec3(0.155, 0.037, 0.020), vec3(0.56, 0.22, 0.101), layer);
	ALBEDO = stone * clamp(UV.x, 0.29, 1.1) * (0.47 + 0.88 * erosion);
	ROUGHNESS = 1.0;
	EMISSION = vec3(0.0);
	mountain_horizon(mat3(INV_VIEW_MATRIX) * -VIEW, length(VERTEX), ALBEDO, EMISSION);
}
