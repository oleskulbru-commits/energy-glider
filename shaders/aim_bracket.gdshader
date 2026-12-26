shader_type canvas_item;
render_mode unshaded;

// One material for the pool. Each marker keeps its own size and hit response.
instance uniform vec2 half_size = vec2(28.0, 19.0);
instance uniform float hud_scale = 1.0;
instance uniform vec2 cues = vec2(0.0); // Lock progress, hit response.
varying vec2 point;
instance uniform int weapon_mask = 0;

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

	// Keep the four tips open. The side chevrons pull in as the lock settles.
	float gap = round(radius / 3.0);
	float shape = max(abs(p.x + p.y - radius), gap - abs(p.x - p.y));
	float reach = clamp(half_size.x * 0.78, radius + 6.0 * hud_scale, radius + 8.0 * hud_scale);
	float travel = (6.0 * (1.0 - lock) - 1.5 * hit) * hud_scale;
	float tip = max(radius + 3.0, round(reach + travel));
	float chevrons = max(abs(p.x - tip - p.y), p.y - 8.5 * hud_scale);
	shape = min(shape, chevrons);

	// Scale the line weight independently of the sampling grid.
	float distance_px = shape / hud_scale;
	float stroke = 1.0 - smoothstep(0.5, 2.4, distance_px);
	float fringe = 0.28 * (1.0 - smoothstep(1.5, 4.0, distance_px));
	float pip = step(max(p.x, p.y), max(1.0, round(2.0 * hud_scale)));
	vec3 ink = mix(vec3(0.015, 0.08, 0.11), COLOR.rgb, min(1.0, stroke * 1.3));
	ink = mix(ink, vec3(1.0), pip);
	float strength = min(1.0, 0.68 + lock * 0.26 + hit);
	float alpha = max(pip, strength * max(stroke, fringe));
	// Clockwise from noon: rifle, laser, Tesla, rocket, shotgun.
	float radial = abs(length(point) - radius * 0.51) / hud_scale;
	if (weapon_mask != 0 && radial < 2.6) {
		float sector = mod(atan(point.x, -point.y) * (5.0 / TAU) + 5.5, 5.0);
		int slot = int(floor(sector));
		if ((weapon_mask & (1 << slot)) != 0) {
			vec3 tint = vec3(1.0);
			if (slot == 1) tint = vec3(1.0, 0.22, 0.29);
			if (slot == 2) tint = vec3(0.10, 0.88, 1.0);
			if (slot == 3) tint = vec3(1.0, 0.48, 0.08);
			if (slot == 4) tint = vec3(1.0, 0.94, 0.22);
			float edge = max(radial, (abs(fract(sector) - 0.5) - 0.29) * 12.0);
			float outline = 1.0 - smoothstep(1.8, 2.6, edge);
			ink = mix(ink, mix(vec3(0.02, 0.06, 0.09), tint, 1.0 - smoothstep(0.85, 1.65, edge)), outline);
			alpha = max(alpha, outline);
		}
	}
	COLOR = vec4(ink, COLOR.a * alpha);
}
