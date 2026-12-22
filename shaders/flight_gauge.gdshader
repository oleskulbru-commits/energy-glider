shader_type canvas_item;
render_mode unshaded;

// Each half of the windshield is a small mirrored quad. Coordinates below are
// relative to the rider, in the same 1280 x 720 design space as the lettering.
uniform bool left_side = false;
uniform vec4 tint : source_color = vec4(0.5, 0.93, 1.0, 1.0);
uniform float fill : hint_range(0.0, 1.0) = 1.0;
uniform float hit = 0.0;
uniform float heal = 0.0;
uniform float cooling = -1.0;
uniform float solar_head = -1.0;

float strip(float d, float half_width, float aa) {
	return 1.0 - smoothstep(half_width - aa, half_width + aa, abs(d));
}

void fragment() {
	vec2 p = vec2(72.0 + 208.0 * (left_side ? 1.0 - UV.x : UV.x), 208.0 * UV.y - 104.0);
	float aa = max(fwidth(p.y) * 0.58, 0.42);
	// Tear a few rows of light during a hit. Text is on a separate, steady layer.
	float row = floor(p.y * 0.17);
	float noise = fract(sin(row * 43.3 + floor(hit * 10.0) * 7.1) * 192.72);
	float glitch = step(0.72, noise) * hit;
	p.x += (noise - 0.85) * 48.0 * glitch;
	float radius = length(p);
	float angle = degrees(atan(p.y, p.x));
	float a = abs(angle);
	float y = abs(p.y);
	vec3 ink = tint.rgb;
	float wash = 1.0 - smoothstep(0.33, 1.0, length((p - vec2(165.0, 0.0)) / vec2(114.0, 99.0)));
	wash *= smoothstep(72.0, 99.0, p.x);
	float fan = smoothstep(98.0, 123.0, radius) * (1.0 - smoothstep(133.0, 270.0, p.x));
	float edge = y - 47.0 - 0.12 * (p.x - 119.0);
	float pane = fan * (1.0 - smoothstep(-1.0, 1.0, edge));
	float light = strip(edge, 0.54, aa) * fan * 0.56;
	light += strip(radius - 104.0, 0.51, aa) * step(a, 33.0) * 0.58;

	float ticks = strip(mod(angle + 5.0, 10.0) - 5.0, 0.29, aa * 0.43);
	light += ticks * strip(radius - 125.0, 2.8, aa) * step(a, 31.0) * 0.76;

	float progress = (33.0 - angle) / 66.0;
	float gauge = strip(radius - 115.0, 2.25, aa) * step(a, 33.0);
	float segment = strip(fract(progress * 22.0) - 0.5, 0.421, aa * 0.125);
	// During overheat only the inner track and its pointer measure time.
	float marker = cooling >= 0.0 ? cooling : fill;
	float pointer = strip(radius - 102.0, 3.6, aa)
		* (1.0 - smoothstep(0.0, aa * 0.9, abs(progress - marker) * 119.0 - (107.0 - radius) * 0.4));
	float lit = gauge * segment * step(progress, fill);
	float halo = (1.0 - smoothstep(0.0, 22.0, abs(radius - 115.0))) * step(a, 34.0);
	// Keep the critical-health frame red while the filled segments pulse green.
	vec3 recovery = vec3(0.21, 1.0, 0.48);
	vec3 dark = vec3(0.023, 0.077, 0.131) + ink * (halo * 0.10 + pane * 0.06);
	dark += recovery * halo * heal * 0.42 * step(progress, fill);
	float backdrop = 0.75 * max(wash * 0.36, max(pane * 0.12, gauge * 0.47));
	float lit_alpha = clamp(max(light, lit + pointer), 0.0, 1.0);
	vec3 glow = mix(mix(ink, recovery, heal * lit), vec3(1.0), pointer);
	if (cooling >= 0.0) {
		float arc = strip(radius - 104.0, 1.75, aa) * step(a, 33.0) * step(progress, cooling);
		lit_alpha = max(lit_alpha, arc);
		glow = mix(glow, vec3(1.0, 0.78, 0.47), arc * (1.0 - pointer));
	}
	if (solar_head > -1.0) {
		// Sunlight skims two or three segments, with a softer trailing edge.
		float lag = solar_head - progress;
		float glint = smoothstep(-0.055, 0.0, lag) * (1.0 - smoothstep(0.0, 0.15, lag));
		float sweep = gauge * segment * glint;
		lit_alpha = max(lit_alpha, sweep * 0.68);
		glow = mix(glow, vec3(1.0, 0.91, 0.63), sweep);
	}
	float alpha = max(backdrop, lit_alpha);
	vec3 color = mix(dark, glow, lit_alpha / max(0.001, alpha));
	COLOR = vec4(color, alpha * (1.0 - glitch * 0.72)) * COLOR;
}
