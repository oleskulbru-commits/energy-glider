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
uniform float visible_span = 1.0;
// The two Blender sequences have different white points in the source.
uniform float fire_white_point : hint_range(0.1, 1.0) = 0.86;
varying flat float camera_fade;

void vertex() {
	// Trim transparent margins in object and UV space together. The texel
	// grid still uses the original world scale. Leave tiny sprites uncropped.
	if (visible_span < 1.0 && length(MODEL_MATRIX[0].xyz) * VFX_SOFT_TEXELS_PER_M >= 32.0) {
		VERTEX.xy *= visible_span;
		UV = (UV - 0.5) * visible_span + 0.5;
	}
	// One distance for the whole billboard. A fully faded blast can cover
	// the viewport at the lens, so give it zero area before rasterization.
	camera_fade = 1.0;
	if (camera_fade_distance > 0.0) {
		camera_fade = smoothstep(0.32 * camera_fade_distance, camera_fade_distance, length(NODE_POSITION_VIEW));
		if (camera_fade <= 0.0) {
			VERTEX = vec3(0.0);
		}
	}
}

void fragment() {
	vec2 uv = vfx_uv(UV, vec2(length(MODEL_MATRIX[0].xyz)), VFX_SOFT_TEXELS_PER_M);
	vec4 col = texture(color_tex, uv);
	float hot = max(col.r, max(col.g, col.b));
	// Rockets have a separate wind-driven plume. Skip transparent and
	// fully cold texels before the fire grade and scene depth fetch.
	ALPHA = col.a * alpha_scale;
	if (fire_only) {
		ALPHA *= smoothstep(0.05, 0.24, max(col.r - col.b, hot - 0.42));
	}
	if (ALPHA <= 0.0) {
		discard;
	}
	float glow = smoothstep(0.25, 0.6, hot);
	if (!fire_only) {
		// Give the cold half-tone smoke more body while keeping the flame
		// and transparent edges of the baked frames intact.
		ALPHA *= 1.0 + 0.25 * (1.0 - glow) * (1.0 - col.a);
	}

	// Red clips early in both source clips. Green and blue keep the folds
	// in the flame visible as it cools. Leave cold smoke out of this grade.
	float heat = dot(col.rgb, vec3(0.15, 0.60, 0.25)) / fire_white_point;
	vec3 fire = blast_radiance(heat * heat) * color_tint * emission_strength;
	vec3 textured = col.rgb * color_tint;
	float smoke_weight = col.a * max(hot, 0.12);
	vec3 cold = mix(textured, smoke_tint * smoke_weight, smoke_mix);
	// Unshaded materials output ALBEDO directly, bypassing EMISSION.
	ALBEDO = mix(cold, fire, glow);
	// Thin the lingering smoke without dimming the shared hot core.
	ALPHA *= mix(VFX_RESIDUAL, VFX_PEAK, glow) * camera_fade;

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
