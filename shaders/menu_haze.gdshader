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
	tint.rgb *= 1.0 - 0.65 * (1.0-smoothstep(0.28,0.56,uv.x)) * (1.0-smoothstep(0.14,0.38,uv.y));
	COLOR = dimmed ? tint * vec4(0.43,0.45,0.53,1.0) : tint;
}
