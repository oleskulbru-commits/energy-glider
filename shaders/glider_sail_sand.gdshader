shader_type spatial;
render_mode cull_disabled, depth_prepass_alpha;

#define SAIL_PANEL
#include "glider_sand.gdshaderinc"

// Signed draft, travelling ripple amplitude (metres), phase (radians).
uniform vec3 sail_wind;

vec2 billow(vec2 p) {
	// UV2 measures distance from the mast and height in the open bind pose.
	// Pin the film at the battens, boom and both sloping ends of the sail.
	vec2 span;
	if (p.y < 0.79) {
		span = vec2(0.37 + p.x * 0.35, 0.79);
	} else if (p.y < 1.16) {
		span = vec2(0.79, 1.16);
	} else if (p.y < 1.46) {
		span = vec2(1.16, 1.46);
	} else if (p.y < 1.934) {
		span = vec2(1.46, 1.934);
	} else if (p.y < 2.31) {
		span = vec2(1.934, 2.31);
	} else if (p.y < 2.684) {
		span = vec2(2.31, 2.684);
	} else {
		span = vec2(2.684, 3.235);
	}
	float v = clamp((p.y - span.x - 0.016) / (span.y - span.x - 0.032), 0.0, 1.0);
	float arch = 4.0 * v * (1.0 - v);
	float width = 1.05 - 0.38 * smoothstep(1.4, 2.7, p.y);
	float edge = smoothstep(0.45, 1.0, p.x / width);
	float free = smoothstep(0.145, 0.48, p.x) * arch * smoothstep(0.0, 0.42, span.y - span.x);
	float wave = sin(sail_wind.z - p.x * 8.7 + p.y * 3.6);
	float ripple = sin(sail_wind.z * 1.71 - p.x * 14.5 - p.y * 6.4);
	float flutter = (0.74 * wave + 0.26 * ripple) * sail_wind.y;
	// As the film curves, the loose edge draws back towards the mast (+X).
	float draw_in = 0.55 * edge * edge * (sail_wind.y + flutter);
	float depth = sail_wind.x * (1.0 - 0.36 * edge) + flutter * (0.38 + edge);
	return free * vec2(draw_in, depth);
}

void vertex() {
	if (sail_wind.y > 0.0 || sail_wind.x != 0.0) {
		vec2 offset = billow(UV2);
		VERTEX.xz += offset;
		// Follow the curve with the existing solar cell normal map. U runs
		// towards negative X, and both faces share the same displacement.
		vec2 du = (billow(UV2 + vec2(0.004, 0.0)) - offset) / 0.004;
		vec2 dv = (billow(UV2 + vec2(0.0, 0.004)) - offset) / 0.004;
		NORMAL.x = (NORMAL.x + NORMAL.z * du.y) / max(1.0 - du.x, 0.1);
		NORMAL.y -= dot(NORMAL.xz, dv);
		NORMAL = normalize(NORMAL);
		TANGENT = normalize(TANGENT - dot(TANGENT, NORMAL) * NORMAL);
		BINORMAL = normalize(BINORMAL - dot(BINORMAL, NORMAL) * NORMAL);
	}
}
