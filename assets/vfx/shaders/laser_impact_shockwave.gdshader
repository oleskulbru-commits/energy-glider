shader_type spatial;
render_mode blend_add, unshaded, cull_front, depth_draw_never, depth_test_disabled;

uniform vec4 color_tint : source_color = vec4(1.6, 0.21, 0.064, 1.0);
uniform float glow_strength = 2.5;
uniform float fade = 1.0;
uniform float ring_progress = 0.0;
uniform float ring_width = 0.14;
uniform float ring_softness = 0.035;
uniform float radial_tiles = 4.0;
uniform float scroll_speed = 6.0;
uniform sampler2D fire_tex : repeat_enable, filter_nearest;
#include "res://shaders/sand_pixels.gdshaderinc"
#include "res://shaders/vfx_intensity.gdshaderinc"
#include "res://shaders/fire_light.gdshaderinc"
uniform sampler2D depth_texture : hint_depth_texture, repeat_disable, filter_nearest;

varying mat4 view_to_box;

void vertex() {
	view_to_box = inverse(MODELVIEW_MATRIX);
}

void fragment() {
	// Project onto the visible dune within a shallow volume aligned to the impact normal.
	float depth = textureLod(depth_texture, SCREEN_UV, 0.0).r;
	#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	depth = depth * 2.0 - 1.0;
	#endif
	vec4 local = view_to_box * INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	vec3 surface = local.xyz / local.w;
	// Sample the whole wave on the ground reticle grid, including the flame and noise.
	vec2 metres_per_unit = vec2(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[2].xyz));
	vec2 centered = vfx_offset(surface.xz, metres_per_unit, VFX_TEXELS_PER_M) / 2.1;
	float radius = length(centered);
	if (radius > 1.0 || abs(surface.y) >= 0.425) {
		discard;
	}

	float angle = atan(centered.y, centered.x + 0.000001);
	float coarse = sand_noise_at(centered * 0.32);
	float grit = sand_noise_at(centered * 1.4);
	float crust = smoothstep(0.38, 0.69, 0.72 * coarse + 0.28 * grit);
	float dist_to_ring = abs(radius + (coarse - 0.5) * 0.24 - ring_progress);
	float ring_mask = 1.0 - smoothstep(ring_width, ring_width + ring_softness, dist_to_ring);

	vec2 fire_uv = vec2(
		fract(radius * radial_tiles - TIME * scroll_speed),
		fract(angle / TAU * 2.0 + 0.5)
	);
	vec4 fire = texture(fire_tex, fire_uv);
	float lum = max(fire.r, max(fire.g, fire.b));
	// Fractured patches of heat fade back to the scorch left underneath.
	float flash = (1.0 - smoothstep(0.08, 0.38, ring_progress)) * exp(-radius * 9.0);
	float front = ring_mask * crust * crust * (0.12 + lum) * (1.0 - ring_progress);
	float heat = exp(-radius * 4.7) * crust * (0.5 + grit);
	ALBEDO = color_tint.rgb * glow_strength * (VFX_TRAIL * heat + (0.7 * VFX_IMPACT) * front);
	ALBEDO += FIRE_FLASH * flash * 0.52;
	ALPHA = fade * color_tint.a * (1.0 - smoothstep(0.18, 0.425, abs(surface.y)));
	ALPHA *= 1.0 - smoothstep(0.90, 1.0, radius);
}
