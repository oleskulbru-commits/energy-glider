shader_type canvas_item;
render_mode unshaded;

uniform float pulse_phase = -1.0;

void vertex() {
	if (pulse_phase >= 0.0) {
		// UV.x is the bar index. Let the soft tail clear the last filled bar before looping.
		float travel = pulse_phase * (UV.y + 4.0);
		float lag = travel - UV.x;
		float wave = smoothstep(0.0, 1.5, lag) * (1.0 - smoothstep(1.5, 4.0, lag));
		// A warm white crest stays visible against bright dunes.
		COLOR.rgb = mix(COLOR.rgb, vec3(1.0, 0.99, 0.90), wave * 0.86);
		COLOR.a *= 0.86 + 0.14 * wave;
	}
}
