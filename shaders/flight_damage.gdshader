shader_type canvas_item;
render_mode unshaded;

// Keep the hit cue in peripheral vision and the flight instruments readable.
void fragment() {
	float rim = smoothstep(0.28, 1.25, length((UV - 0.5) * 2.0));
	COLOR.a *= mix(0.07, 1.0, rim);
}
