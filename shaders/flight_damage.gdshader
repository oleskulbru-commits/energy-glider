shader_type canvas_item;
render_mode unshaded;

uniform sampler2D scene : hint_screen_texture, filter_nearest, repeat_disable;
uniform float desaturation : hint_range(0.0, 1.0) = 0.0;
uniform float critical = 0.0;

// Separate vivid reds from orange sand and the dusty pink of the horizon.
float red_mask(vec3 rgb) {
	float chroma = rgb.r - min(rgb.g, rgb.b);
	float saturation = chroma / max(rgb.r, 0.16);
	float distance_from_red = abs(rgb.g - rgb.b) / max(chroma, 0.001);
	return smoothstep(0.44, 0.65, saturation) * (1.0 - smoothstep(0.06, 0.18, distance_from_red));
}

// Keep the hit cue in peripheral vision and the flight instruments readable.
void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	float rim = smoothstep(0.28, 1.25, length(p));
	float hit = COLOR.a * mix(0.07, 1.0, rim);
	if (desaturation > 0.0) {
		vec3 rgb = textureLod(scene, SCREEN_UV, 0.0).rgb;
		float luma = dot(rgb, vec3(0.2126, 0.7152, 0.0722));
		vec3 base = mix(rgb, vec3(luma), desaturation * (1.0 - red_mask(rgb)));
		// Add the heartbeat and impact after grading. Protect bright HUD lettering.
		float edge = 1.0 - (1.0 - p.x * p.x) * (1.0 - p.y * p.y);
		float warning = critical * smoothstep(0.24, 1.0, edge) * (1.0 - smoothstep(0.72, 0.95, luma));
		base = mix(base, vec3(0.68, 0.015, 0.035), warning);
		COLOR = vec4(mix(base, COLOR.rgb, hit), 1.0);
	} else {
		COLOR.a = hit;
	}
}
