#include "res://shaders/distant_atmosphere.gdshaderinc"

uniform sampler2D weathering : repeat_enable, filter_nearest;
varying vec3 rock;

// Tuck only the outermost peaks under the dune rim before the 4 km far
// plane cuts a vertical slice through them. Keep the nearer ridges fixed.
float range_height(vec3 p, vec2 eye) {
	return mix(p.y, -30.0, smoothstep(2680.0, 3550.0, distance(p.xz, eye)));
}
