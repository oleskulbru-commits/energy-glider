// The brine camera omits unresolved points of light. Keep star_gain
// independent because it also compensates the moons for night haze.
uniform bool show_stars = true;
uniform float star_gain = 1.0;

float stars(vec3 ray) {
	if (!show_stars) {
		return 0.0;
	}
	vec2 p = ray.xz / (1.0 + ray.y) * 340.0;
	vec2 cell = floor(p);
	vec3 h = fract(cell.xyx * vec3(0.1031, 0.1030, 0.0973));
	h += dot(h, h.yxz + 33.33);
	h = fract((h.xxy + h.yzz) * h.zyx);
	vec2 delta = fract(p) - (0.25 + 0.5 * h.xy);
	return smoothstep(0.977, 1.0, h.z) * exp(-70.0 * dot(delta, delta));
}
