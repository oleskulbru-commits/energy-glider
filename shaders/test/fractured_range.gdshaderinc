#include "res://shaders/distant_atmosphere.gdshaderinc"

uniform sampler2D weathering : repeat_enable, filter_nearest;
uniform vec4 atmosphere;
varying vec3 rock;

// Tuck only the outermost peaks under the dune rim before the 4 km far
// plane cuts a vertical slice through them. Keep the nearer ridges fixed.
float range_height(vec3 p, vec2 eye) {
	return mix(p.y, -30.0, smoothstep(2680.0, 3550.0, distance(p.xz, eye)));
}

vec4 range_fog(vec3 ray, float d, float height) {
	// Dust collects at the foot of the slopes. The divide behind them
	// stays visible above it, with progressively less contrast at distance.
	float low = 1.0 - smoothstep(14.0, 148.0, height);
	float slope = mix(0.34, 0.54, smoothstep(940.0, 2020.0, d));
	float amount = 1.0 - exp(-atmosphere.a * d * mix(slope, 1.0, low));
	float veil = mix(0.80 * smoothstep(1160.0, 3100.0, d), smoothstep(1150.0, 2110.0, d), low);
	float blue = mars_scatter(ray);
	vec3 dust = atmosphere.rgb * mix(vec3(0.77, 0.68, 0.65), vec3(1.0), low);
	dust = mix(dust, vec3(0.20, 0.58, 0.94), blue * smoothstep(380.0, 1660.0, d));
	return vec4(mix(dust, distant_sky(ray, blue), veil), mix(amount, 1.0, veil));
}
