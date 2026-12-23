shader_type spatial;
render_mode blend_mix, unshaded, cull_disabled, depth_draw_never;

#include "res://shaders/vfx_pixels.gdshaderinc"
#include "res://shaders/vfx_intensity.gdshaderinc"
#include "res://shaders/fire_light.gdshaderinc"
uniform sampler2D color_tex : filter_nearest, repeat_disable, source_color;
uniform sampler2D depth_texture : hint_depth_texture, repeat_disable, filter_nearest;
uniform vec3 color_tint = vec3(1.0);
uniform vec3 smoke_tint = vec3(0.22, 0.20, 0.18);
uniform float smoke_mix = 0.28;
uniform float emission_strength = 1.0;
uniform float alpha_scale = 0.84;
uniform bool proximity_fade_enabled = true;
uniform float proximity_fade_distance = 1.0;
uniform float camera_fade_distance = 0.0;
uniform bool fire_only = false;
// The two Blender sequences have different white points in the source.
uniform float fire_white_point : hint_range(0.1, 1.0) = 0.86;

void fragment() {
	vec2 uv = vfx_uv(UV, vec2(length(MODEL_MATRIX[0].xyz)), VFX_SOFT_TEXELS_PER_M);
	vec4 col = texture(color_tex, uv);
	float hot = max(col.r, max(col.g, col.b));
	float glow = smoothstep(0.25, 0.6, hot);

	// Red clips early in both source clips. Green and blue keep the folds
	// in the flame visible as it cools. Leave cold smoke out of this grade.
	float heat = dot(col.rgb, vec3(0.15, 0.60, 0.25)) / fire_white_point;
	vec3 fire = blast_radiance(heat * heat) * color_tint * emission_strength;
	vec3 textured = col.rgb * color_tint;
	float smoke_weight = col.a * max(hot, 0.12);
	vec3 cold = mix(textured, smoke_tint * smoke_weight, smoke_mix);
	// Unshaded materials output ALBEDO directly, bypassing EMISSION.
	ALBEDO = mix(cold, fire, glow);
	ALPHA = col.a * alpha_scale;
	// Thin the lingering smoke without dimming the shared hot core.
	ALPHA *= mix(VFX_RESIDUAL, VFX_PEAK, glow);

	// Rockets have a separate wind-driven plume. Keep the white core and
	// orange tongues, fading out the grey smoke in the Blender render.
	if (fire_only) {
		ALPHA *= smoothstep(0.05, 0.24, max(col.r - col.b, hot - 0.42));
	}

	// Let the moving smoke take over before the flipbook fills the camera.
	if (camera_fade_distance > 0.0) {
		ALPHA *= smoothstep(0.32 * camera_fade_distance, camera_fade_distance, length(NODE_POSITION_VIEW));
	}

	if (proximity_fade_enabled && proximity_fade_distance > 0.0) {
		float proximity_depth_tex = textureLod(depth_texture, SCREEN_UV, 0.0).r;
		#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
		vec4 proximity_view_pos = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, proximity_depth_tex * 2.0 - 1.0, 1.0);
		#else
		vec4 proximity_view_pos = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, proximity_depth_tex, 1.0);
		#endif
		proximity_view_pos.xyz /= proximity_view_pos.w;
		ALPHA *= clamp(1.0 - smoothstep(proximity_view_pos.z + proximity_fade_distance, proximity_view_pos.z, VERTEX.z), 0.0, 1.0);
	}
}
