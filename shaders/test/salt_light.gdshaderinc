#include "res://shaders/test/region_order.gdshaderinc"

uniform vec4 region_edges;
uniform float region_fade = 0.0;
uniform vec3 works_sky;
uniform vec3 works_salt;
uniform vec3 salt_tints[5];
uniform vec3 bed_tints[5];
varying vec4 indirect;

// The single-pan showcase has no regional bias. In the campaign use
// the same world-space edges for the lake, the rocks and the machinery.
vec4 salt_regions(float west) {
	if (region_fade <= 0.0) {
		return vec4(0.0);
	}
	vec4 passed = smoothstep(region_edges - vec4(region_fade),
			region_edges + vec4(region_fade), vec4(west));
	return region_coverage(passed);
}

vec3 salt_bounce(vec4 weights) {
	if (region_fade <= 0.0) {
		return works_salt;
	}
	// Shoreline dust, silver flats, oxidised plant, garden shade, deep lake.
	vec3 tint = salt_tints[0] * (1.0 - dot(weights, vec4(1.0)));
	tint += salt_tints[1] * weights.x + salt_tints[2] * weights.y;
	tint += salt_tints[3] * weights.z + salt_tints[4] * weights.w;
	return works_salt * tint;
}

// The directional samples are palette coordinates from SaltFlatsLight.bed.
// Keep the mineral and diffuse brine responses independent of the mirror.
vec3 bed_color(float tone) {
	vec3 dry = mix(bed_tints[0], bed_tints[1], min(tone, 1.0));
	dry = mix(dry, bed_tints[2], clamp(tone - 1.0, 0.0, 1.0));
	vec3 wet = mix(bed_tints[3], bed_tints[4], max(tone - 3.0, 0.0));
	return mix(dry, wet, clamp(tone - 2.0, 0.0, 1.0));
}
