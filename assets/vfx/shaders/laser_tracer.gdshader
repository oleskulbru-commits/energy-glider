shader_type spatial;
render_mode blend_add, unshaded, depth_draw_never;

#include "res://shaders/vfx_pixels.gdshaderinc"
#include "res://shaders/vfx_intensity.gdshaderinc"
uniform vec4 color_tint : source_color = vec4(1.6, 0.21, 0.064, 1.0);
uniform float glow_strength = 2.5;
uniform float scroll_speed = 12.0;
uniform float tile_count = 3.0;
uniform float displacement_strength = 0.09;
uniform sampler2D fire_tex : repeat_enable, filter_nearest;

varying flat vec2 tracer_size;
varying float along;

void vertex() {
	// The capsule's local +Y points forward. Anchor its hot end to the
	// position of the moving light, leaving the entire taper behind it.
	along = clamp(VERTEX.y + 0.5, 0.0, 1.0);
	// Use the full capsule circumference, even on the curved end caps.
	tracer_size = vec2(TAU * 0.18 * length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz));
	vec2 scroll_uv = vec2(UV.x, along) * tile_count + vec2(0.0, TIME * scroll_speed);
	float height = texture(fire_tex, scroll_uv).r;
	VERTEX.xz += NORMAL.xz * (height - 0.5) * displacement_strength * (1.0 - along);
	VERTEX.xz *= 0.055 + 0.94 * pow(along, 3.0);
	VERTEX.y = (along - 0.925) * mix(1.0, 0.45, smoothstep(0.76, 1.0, along));
}

void fragment() {
	vec2 uv = vfx_uv(vec2(UV.x, along), tracer_size, VFX_FINE_TEXELS_PER_M);
	vec4 fire = texture(fire_tex, uv * tile_count + vec2(0.0, TIME * scroll_speed));
	float core = smoothstep(0.28, 0.92, dot(NORMAL, VIEW));
	float hot = smoothstep(0.54, 0.94, uv.y);
	vec3 edge = color_tint.rgb * (0.57 + 0.46 * fire.r + hot * 0.52);
	ALBEDO = glow_strength * (VFX_TRAIL * edge + vec3(3.6, 3.1, 2.45) * core * hot);
	ALPHA = smoothstep(0.0, 0.38, along) * color_tint.a;
}
