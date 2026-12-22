shader_type canvas_item;
uniform bool dimmed = false;
uniform sampler2D sunset : filter_nearest, repeat_disable;
uniform float live_mix : hint_range(0.0, 1.0) = 0.0;
void fragment() {
	vec4 tint = texture(TEXTURE, UV);
	if (live_mix > 0.0) {
		// Only the still is cropped. The live camera already fits the window.
		tint = mix(tint, texture(sunset, SCREEN_UV), smoothstep(0.0, 1.0, live_mix));
	}
	COLOR = dimmed ? tint * vec4(0.43,0.45,0.53,1.0) : tint;
}
