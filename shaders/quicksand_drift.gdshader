shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;

uniform sampler2D heights : filter_linear, repeat_disable;
uniform vec2 center;
uniform float vortex_scale = 1.0;
uniform float half_extent;
varying float opacity;
varying float dust;

void vertex() {
	float id = float(INSTANCE_ID);
	float seed = fract(id * 0.618034);
	float age = fract(id * 0.3571 + TIME * (0.13 + seed * 0.09) / sqrt(vortex_scale));
	float radius = mix(22.0, 2.5, age) * vortex_scale;
	float a = TAU * fract(sin(id * 71.17) * 891.37) - age * (3.5 + 3.0 * age);
	vec2 p = radius * vec2(cos(a), sin(a));
	float span = float(textureSize(heights, 0).x);
	vec2 texel = 0.5 + (p / (2.0 * half_extent)) * ((span - 1.0) / span);
	float h = textureLod(heights, texel, 0.0).r;
	dust = 1.0 - step(0.16, seed);
	float lift = sin(PI * age) * (0.45 + 2.3 * seed * seed + dust);
	vec3 pos = vec3(center.x + p.x, h + lift * vortex_scale, center.y + p.y);
	vec2 size = mix(vec2(0.035 + seed * 0.065), vec2(4.3, 1.8), dust);
	VERTEX = (VIEW_MATRIX * vec4(pos, 1.0)).xyz + vec3(VERTEX.xy * size * sqrt(vortex_scale), 0.0);
	MODELVIEW_MATRIX = mat4(1.0);
	opacity = sin(PI * age) * mix(0.84, 0.11, dust);
}

void fragment() {
	float falloff = 1.0 - smoothstep(0.04, 0.5, length(UV - 0.5));
	ALBEDO = mix(vec3(1.0, 0.65, 0.28), vec3(0.85, 0.38, 0.14), dust);
	ALPHA = falloff * opacity;
}
