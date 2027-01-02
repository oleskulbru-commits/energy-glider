// Two stands of the same vanished reservoir. Height and separation are
// in metres on the waterworks and on the banks, irrespective of UV scale.
float old_shore(float height, float erosion) {
	float h = height + 0.86 * (erosion - 0.5);
	float fringe = 1.0 - smoothstep(0.13, 1.23, abs(h + 0.29));
	float rim = 1.0 - smoothstep(0.04, 0.42, abs(h));
	float low = 1.0 - smoothstep(0.08, 0.68, abs(h + 2.62));
	return 0.46 * fringe + 0.54 * rim + 0.48 * low;
}
