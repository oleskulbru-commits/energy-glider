// Interior regions can move or disappear. Convert the four transitions to
// coverage in geographic order, then send each weight to its own material.
uniform ivec4 region_order = ivec4(1, 2, 3, 4);

vec4 region_coverage(vec4 passed) {
	vec4 w = passed - vec4(passed.yzw, 0.0);
	vec4 coverage = vec4(0.0);
	coverage[region_order.x - 1] += w.x;
	coverage[region_order.y - 1] += w.y;
	coverage[region_order.z - 1] += w.z;
	coverage[region_order.w - 1] += w.w;
	return coverage;
}
