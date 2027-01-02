shader_type spatial;
render_mode blend_mix, unshaded, cull_disabled, depth_draw_never;

#include "res://shaders/vfx_pixels.gdshaderinc"
#include "res://shaders/vfx_intensity.gdshaderinc"
uniform vec4 color_tint : source_color = vec4(1.0, 0.31, 0.075, 1.0);
uniform float glow_strength = 3.0;
uniform float scroll_speed = 4.0;
uniform float beam_tile_count = 4.0;
uniform float beam_width_scale = 1.0;
uniform float uv_length_scale = 1.0;
uniform float uv_width_scale = 1.0;
uniform sampler2D scene : hint_screen_texture, filter_nearest, repeat_disable;
// The ribbon selects its pass so saving material defaults cannot turn the core into a second refraction pass.
instance uniform bool is_core = false;
instance uniform float power = 1.0;
instance uniform float pulse = 0.0;
// Gameplay shares materials across all bounces. Previews can still use the
// material's beam_tile_count without an instance override.
instance uniform float ribbon_tiles = 0.0;

void vertex() {
	// Allow at least one pixel for the hot filament even at long range.
	if (is_core) {
		float z = -(MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).z;
		float pixel = 2.0 * z / (VIEWPORT_SIZE.y * abs(PROJECTION_MATRIX[1][1]));
		VERTEX.x *= max(1.0, pixel * 36.0);
	}
}

void fragment() {
	float x = (UV.x * 2.0 - 1.0) * uv_width_scale;
	float r = abs(x);
	vec2 size_m = vec2(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz));
	vec2 cell = vfx_uv(UV, size_m, VFX_FINE_TEXELS_PER_M);
	float tiles = ribbon_tiles > 0.0 ? ribbon_tiles : beam_tile_count;
	float travel = (1.0 - cell.y) * tiles * uv_length_scale;
	float t = TIME * scroll_speed;
	float fade = smoothstep(0.55, 1.55, -VERTEX.z);
	float drive = power * (1.0 + pulse * 0.38);
	if (is_core) {
		float aa = clamp(fwidth(x) * 0.58, 0.018, 0.49);
		float radius = 0.70 / beam_width_scale;
		float line = 1.0 - smoothstep(radius - aa, radius + aa, abs(cell.x * 2.0 - 1.0) * uv_width_scale);
		vec3 hot = mix(vec3(1.0, 0.26, 0.06), vec3(1.0, 0.91, 0.76), line);
		ALBEDO = hot * (0.52 * glow_strength * drive);
		ALPHA = fade * max(line, 0.54 * (1.0 - smoothstep(0.28, 0.98, r)));
	} else {
		// Refract only a thin layer of hot air. The filament remains ruler straight.
		float curl = sin(travel * 8.7 - t * 2.4 + x * 3.0)
				+ 0.56 * sin(travel * 18.4 + t * 3.2 - x * 7.0);
		float heat = smoothstep(0.08, 0.33, r) * (1.0 - smoothstep(0.4, 0.98, r));
		vec2 offset = vec2(0.38 * curl, curl - 0.45) * heat * power * 1.48 / VIEWPORT_SIZE;
		vec3 behind = textureLod(scene, SCREEN_UV + offset, 0.0).rgb;
		float band = exp(-r * 11.5) + 0.075 * exp(-r * 3.4);
		ALBEDO = behind + color_tint.rgb * glow_strength * drive * (band * VFX_RESIDUAL);
		ALPHA = fade * (1.0 - smoothstep(0.34, 1.0, r)) * color_tint.a;
	}
}
