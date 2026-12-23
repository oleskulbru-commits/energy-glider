shader_type canvas_item;
render_mode unshaded;

// One material for the pool. Each marker keeps its own size and hit response.
instance uniform vec2 half_size = vec2(28.0, 19.0);
instance uniform float hud_scale = 1.0;
instance uniform vec2 cues = vec2(0.0); // Lock progress, hit response.
varying vec2 point;

void vertex() {
	point = VERTEX;
}

void fragment() {
	// Sample every pixel in the game viewport. The final nearest upscale
	// already gives the icon the same pixel edges as the rest of the HUD.
	vec2 p = floor(abs(point)) + 0.5;
	float lock = cues.x;
	float hit = cues.y;
	float radius = round(clamp(half_size.y * 0.65, 18.0 * hud_scale, 27.0 * hud_scale));

	// Four open tips join into the laser's diamond as the lock settles.
	float gap = round((1.0 - lock) * 9.0 * hud_scale);
	float shape = max(abs(p.x + p.y - radius), gap - abs(p.x - p.y));
	if (lock > 0.0 || hit > 0.0) {
		float reach = clamp(half_size.x * 0.78, radius + 12.0 * hud_scale, radius + 21.0 * hud_scale);
		float tip = round(reach) + gap - round(hit * 6.0 * hud_scale);
		float chevrons = max(abs(p.x - tip - p.y), p.y - 8.5 * hud_scale);
		shape = min(shape, chevrons);
	}

	// Scale the line weight independently of the sampling grid.
	float distance_px = shape / hud_scale;
	float stroke = 1.0 - smoothstep(0.5, 2.4, distance_px);
	float fringe = 0.28 * (1.0 - smoothstep(1.5, 4.0, distance_px));
	float pip = step(1.0, lock) * step(max(p.x, p.y), max(1.0, round(2.0 * hud_scale)));
	vec3 ink = mix(vec3(0.015, 0.08, 0.11), COLOR.rgb, min(1.0, stroke * 1.3));
	ink = mix(ink, vec3(0.95, 1.0, 0.98), pip);
	float strength = min(1.0, 0.68 + lock * 0.26 + hit);
	COLOR = vec4(ink, COLOR.a * strength * max(pip, max(stroke, fringe)));
}
