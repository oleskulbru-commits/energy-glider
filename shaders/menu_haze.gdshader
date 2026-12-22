shader_type canvas_item;
uniform bool dimmed = false;
uniform bool motion = true;
void fragment() {
	vec2 uv = UV;
	if (motion) {
		float band = exp(-abs(uv.y - 0.63)*17.0);
		uv.x += 0.0009 * band * sin(uv.y*225.0 + TIME*2.0) * sin(uv.x*60.0 + TIME);
	}
	vec4 tint = texture(TEXTURE, uv);
	// The title stays on the left even when the artwork is cropped to fit.
	float shade = (1.0 - smoothstep(0.28, 0.51, SCREEN_UV.x))
			* (1.0 - smoothstep(0.27, 0.49, SCREEN_UV.y));
	tint.rgb *= 1.0 - 0.65 * shade;
	COLOR = dimmed ? tint * vec4(0.43,0.45,0.53,1.0) : tint;
}
