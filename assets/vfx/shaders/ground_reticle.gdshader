shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled;

#include "res://shaders/vfx_pixels.gdshaderinc"
uniform vec3 warning_color : source_color;
uniform vec3 imminent_color : source_color;
instance uniform float radius_m;
instance uniform float remaining;
instance uniform float seconds_left;
varying vec2 ground;

void vertex() {
	ground = VERTEX.xz;
}

void fragment() {
	// Keep the fallback mesh in step with the projected warning pattern.
	const float RADIUS = 18.0;
	vec2 cells = abs(ground) * (RADIUS / radius_m);
	vec2 p = (floor(abs(ground) * VFX_TEXELS_PER_M) + 0.5) * (RADIUS / (radius_m * VFX_TEXELS_PER_M));
	float major = max(p.x, p.y);
	float minor = min(p.x, p.y);
	float closing = smoothstep(0.05, 0.96, 1.0 - remaining);
	float urgent = 1.0 - smoothstep(0.12, 0.34, seconds_left);
	float gap = round(mix(5.0, 2.0, closing));
	// Keep distant arcs at least one screen pixel wide at shallow angles.
	float footprint = fwidth(length(cells));
	float width = max(0.95 + 0.45 * urgent, min(1.65, 0.53 * footprint));
	float rim = max(abs(length(p) - RADIUS) - width, gap - minor);
	// Four notches close on a two-pixel centre in whole pixel steps.
	float reach = round(mix(13.0, 3.0, closing));
	float arrow = max(abs(major - reach - minor) - 1.0, minor - 3.0);
	float shape = min(rim, min(arrow, major - 1.0));
	float stroke = step(shape, 0.0);
	float border = step(shape, 1.0);
	vec3 ink = mix(warning_color, imminent_color, urgent);
	float brightness = 1.12 + 0.36 * closing + 0.8 * urgent;
	ALBEDO = mix(vec3(0.012, 0.025, 0.046), ink * brightness, stroke);
	ALPHA = border * (0.56 + 0.22 * closing + 0.17 * urgent) * (0.55 + 0.45 * stroke);
}
