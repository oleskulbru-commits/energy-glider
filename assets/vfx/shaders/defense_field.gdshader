shader_type spatial;
render_mode unshaded, cull_back, depth_draw_never, shadows_disabled, fog_disabled;

#include "res://shaders/vfx_intensity.gdshaderinc"
#include "res://shaders/vfx_pixels.gdshaderinc"

uniform sampler2D scene_color : hint_screen_texture, repeat_disable, filter_nearest;
instance uniform float phantom = 0.0;
instance uniform float protocol = 0.0;
instance uniform float reduced = 0.0;
varying vec3 local_pos;

void vertex() {
	local_pos = VERTEX;
}

void fragment() {
	float rim = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float y = round(local_pos.y * VFX_FINE_TEXELS_PER_M) / VFX_FINE_TEXELS_PER_M;
	float band = fract(y * 2.4 - TIME * 1.7);
	float line = smoothstep(0.87, 1.0, band);
	float edge = pow(rim, 2.6);
	// A short sideways ripple through the rider for Phantom. Leave the scene
	// untouched in reduced effects mode and during sustained protection.
	float ripple = sin(24.0 * y + TIME * 45.0) + 0.5 * sin(y * 53.0 - TIME * 19.0);
	float falloff = 1.0 - smoothstep(0.25, 0.87, rim);
	float offset = ripple * 0.007 * phantom * (1.0 - reduced) * falloff;
	vec3 scene = textureLod(scene_color, SCREEN_UV + vec2(offset, 0.0), 0.0).rgb;
	float streak = smoothstep(0.68, 1.35, abs(ripple));
	vec3 phase = vec3(0.42, 0.17, 1.0) * (0.045 + streak * 0.52) * falloff * phantom;
	vec3 guard = vec3(0.06, 0.72, 1.0) * (0.027 + 1.35 * edge + 0.14 * line) * protocol;
	ALBEDO = scene + (phase * VFX_IMPACT + guard * VFX_RESIDUAL) * (1.0 - reduced * 0.52);
	ALPHA = max(phantom * falloff, protocol * 0.78);
}
