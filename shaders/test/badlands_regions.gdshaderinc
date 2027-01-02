// The combat course sets these on both materials. Keep this additional
// palette local to Badlands. Other biomes share the underlying rock scans.
#include "res://shaders/test/region_order.gdshaderinc"
uniform vec4 region_edges = vec4(0.0);
uniform float region_origin = 0.0;
uniform float region_radius = 485.0;

// Matches Course.region_at in badlands_combat_height.gd. A long, wavy
// blend lets different sides of a valley enter a region at different times.
vec4 region_weights(vec2 p) {
	float west = -p.x + 118.0 * sin(0.0068 * p.y - 0.0012 * (p.x + region_origin));
	return region_coverage(smoothstep(region_edges - region_radius, region_edges + region_radius, vec4(west)));
}

vec3 regional_sand(float deposit, vec4 weights) {
	// Buff windblown sand, ferric sand, pale silt, rose dust and cinders.
	// Keep patches of warm dust in the last area to lead into the arena.
	vec3 tint = vec3(1.14, 1.46, 1.09) * (1.0 - dot(weights, vec4(1.0)));
	tint += vec3(1.12, 0.78, 0.73) * weights.x;
	tint += vec3(1.32, 1.88, 2.15) * weights.y;
	tint += vec3(0.96, 0.87, 1.41) * weights.z;
	vec3 ash = mix(vec3(0.31, 0.50, 0.87), vec3(1.05, 0.72, 0.64),
			smoothstep(0.11, 0.68, deposit));
	tint += ash * weights.w;
	return sand_minerals(deposit) * tint;
}

vec3 regional_stone(Sandstone stone, vec3 p, vec3 normal, vec4 weights, float basalt, float near_detail) {
	// Erosion follows the tilt of the physical ledges, including across
	// separate wall meshes. Colour is independent of the camera and LOD.
	float h = bed_height(p);
	float wash = mineral_field(p.xz);
	float band = h + 3.2 * wash + 0.48 * sin(0.12 * p.x + 0.08 * p.z + 0.26 * h);
	// Mineral lenses thin out at different points along the same outcrop.
	float strike = dot(p.xz, vec2(-0.071, 0.049));
	float exposure = 0.5 + 0.32 * sin(strike + 0.087 * band + 3.1 * wash)
			+ 0.18 * sin(0.129 * p.z + 0.031 * p.x - 0.21 * h);
	float pale = smoothstep(0.42, 0.86, sin(0.35 * band + 0.45 * sin(0.77 * band))
			+ 0.47 * (exposure - 0.5) - 0.22 * (stone.erosion - 0.5));
	float hard = smoothstep(0.42, 0.92, cos(0.62 * band + 0.56 * sin(0.23 * band)));

	// Windward Bluffs. Sand-polished ribs and muted yellow-brown faces.
	vec3 buff = mix(vec3(1.02, 1.25, 0.97), vec3(1.27, 1.87, 1.48), 0.47 * hard + 0.53 * wash);
	// Rust Spires. Deep haematite cuts under the iron-red needles.
	vec3 iron = mix(vec3(1.13, 0.77, 0.67), vec3(0.61, 0.51, 0.62), hard * 0.68);
	vec3 tint = buff * (1.0 - dot(weights, vec4(1.0))) + iron * weights.x;
	// Pale Basin. A light deposit follows the old shoreline at low elevation.
	float marl = 1.0 - smoothstep(11.0, 26.0, band);
	vec3 chalk = mix(vec3(1.12, 1.46, 1.56), vec3(1.60, 2.61, 3.26), max(marl, pale));
	tint += chalk * weights.y;
	// Painted Steps. Plum shale interleaved with cream sandstone.
	vec3 shale = mix(vec3(0.60, 0.67, 1.34), vec3(1.12, 0.99, 1.28), 0.73 * hard);
	tint += mix(shale, vec3(1.54, 2.05, 2.32), pale * (0.62 + 0.38 * exposure)) * weights.z;
	// Cinder Crown. Cool jointed rock sits above a rusty basal contact.
	float dark = smoothstep(3.0, 21.0, band - 5.0 * wash);
	vec3 lava = mix(vec3(0.92, 0.62, 0.56), vec3(0.22, 0.48, 0.96), 0.36 + 0.64 * dark);
	lava = mix(lava, vec3(0.49, 0.60, 0.76), basalt) * (0.92 + 0.18 * hard);
	tint += lava * weights.w;

	// Bleached upper edges face the sky. Oxides gather in the soft cuts,
	// leaving cooler, dark rock visible where the crust has split away.
	float shelf = smoothstep(0.24, 0.86, normal.y - 0.28 * (stone.erosion - 0.5));
	float top = smoothstep(14.0, 58.0, h + 13.0 * exposure);
	float fresh = smoothstep(0.38, 0.93, stone.erosion) * (1.0 - shelf);
	float bleached = (0.29 + 0.71 * top) * (0.26 + 0.74 * shelf) * (1.0 - 0.65 * basalt);
	tint *= mix(vec3(0.72, 0.76, 0.90), vec3(1.16, 1.21, 1.05), exposure);
	tint *= 1.0 + vec3(0.22, 0.49, 0.59) * bleached - vec3(0.24, 0.16, 0.13) * fresh;
	// Broken light seams run across bedding. Fade them before they become
	// subpixel streaks at riding speed.
	float trace = h + 0.38 * dot(p.xz, vec2(0.8, 0.6)) + 1.7 * sin(strike + 0.19 * band);
	float vein = 1.0 - smoothstep(0.046, 0.122, abs(sin(0.63 * trace + 0.11 * stone.erosion)));
	vein *= near_detail * smoothstep(0.49, 0.80, exposure) * (1.0 - shelf) * (1.0 - basalt);
	vec3 hue = stone.albedo * tint;
	return hue + vein * vec3(0.091, 0.072, 0.054);
}
