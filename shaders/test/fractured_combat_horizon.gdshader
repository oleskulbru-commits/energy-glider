shader_type spatial;
render_mode specular_disabled;

#include "res://shaders/test/fractured_range.gdshaderinc"
#include "res://shaders/test/fractured_beds.gdshaderinc"
#include "res://shaders/test/terrain_normals.gdshaderinc"

uniform sampler2D cliff_color : source_color, repeat_enable, filter_nearest_mipmap;
uniform sampler2D cliff_surface : repeat_enable, filter_nearest_mipmap;
varying vec3 face;

void vertex() {
	VERTEX.y = range_height(VERTEX, CAMERA_POSITION_WORLD.xz - MODEL_MATRIX[3].xz);
	rock = VERTEX;
	face = NORMAL;
}

void fragment() {
	float d = length(VERTEX);
	vec3 n = normalize(face);
	// Repeated beds are interrupted by vertical joints and broad tilted
	// seams. Only large features should read through the dust at this range.
	vec2 strike = rock.xz + rock.y * vec2(0.10, -0.05);
	float wear = texture(weathering, strike * 0.007).r;
	float ribs = texture(weathering, strike * 0.016 + rock.y * vec2(-0.0012, 0.002) + 0.04 * wear).r;
	float h = rock.y + dot(rock.xz, vec2(0.035, -0.067)) + 4.0 * wear;
	float layer = texture(weathering, vec2(h * 0.007, wear * 0.064 + 0.0008 * rock.x)).r;
	vec3 axis = n * n;
	axis *= axis;
	axis /= max(dot(axis, vec3(1.0)), 0.001);
	vec3 uv = vec3(rock.x, -h, rock.z) / 79.0;
	vec3 scan = texture(cliff_color, uv.zy).rgb * axis.x + texture(cliff_color, uv.xz).rgb * axis.y
			+ texture(cliff_color, uv.xy).rgb * axis.z;
	vec4 sx = texture(cliff_surface, uv.zy);
	vec4 sy = texture(cliff_surface, uv.xz);
	vec4 sz = texture(cliff_surface, uv.xy);
	vec3 bump = vec3(0.0, sx.g - 0.5, sx.r - 0.5) * axis.x
			+ vec3(sy.r - 0.5, 0.0, 0.5 - sy.g) * axis.y + vec3(sz.rg - 0.5, 0.0) * axis.z;
	float detail = clamp(dot(scan, vec3(1.21, 2.31, 0.59)) + 0.32, 0.42, 1.75);
	detail *= 0.30 + 0.83 * dot(axis, vec3(sx.a, sy.a, sz.a));
	float near_range = 1.0 - smoothstep(1180.0, 2360.0, d);
	vec3 beds = fault_beds(rock * 0.61, ribs, d);
	vec3 oxide = mix(vec3(0.145, 0.044, 0.029), vec3(0.47, 0.19, 0.11), smoothstep(0.26, 0.75, layer));
	vec3 stone = mix(oxide, (0.12 + 0.32 * layer) * beds, 0.46);
	// Deep gullies expose dark rock. Dust gathers on the broken shelves
	// and continuous slopes of rubble below the hard cap.
	float ledge = smoothstep(0.28, 0.82, n.y) * smoothstep(0.35, 1.02, UV.x);
	float apron = 1.0 - smoothstep(0.14, 0.40, UV.y + 0.2 * (wear - 0.5));
	// Resistant pale beds break through the softer red walls at the same
	// elevation on adjacent buttresses, even when their caps have collapsed.
	float bed = h * 0.019 + 0.076 * ribs + 0.044 * sin(0.019 * rock.x);
	float seam = abs(fract(bed) - 0.5);
	float shelf = (1.0 - smoothstep(0.04, 0.11, seam)) * smoothstep(0.24, 0.66, wear);
	stone = mix(stone, vec3(0.64, 0.32, 0.19), near_range * (0.42 * shelf + 0.26 * ledge));
	stone *= clamp(UV.x, 0.25, 1.16) * (0.39 + 0.99 * wear);
	stone *= mix(1.0, detail * (0.40 + 1.14 * ribs), near_range);
	stone *= 0.76 + 0.58 * ledge;
	stone = mix(stone, vec3(0.36, 0.17, 0.105) * (0.48 + 0.78 * wear), 0.68 * apron);
	NORMAL = mat3(VIEW_MATRIX) * surface_relief(n, 2.15 * near_range * bump);
	ALBEDO = stone;
	ROUGHNESS = 1.0;
	EMISSION = vec3(0.0);
	mountain_horizon(mat3(INV_VIEW_MATRIX) * -VIEW, d, ALBEDO, EMISSION);
}
