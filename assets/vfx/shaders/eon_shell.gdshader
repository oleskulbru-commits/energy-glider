shader_type spatial;

#include "res://shaders/vfx_pixels.gdshaderinc"
#include "res://assets/vfx/shaders/eon_pulse.gdshaderinc"

uniform sampler2D grain : filter_nearest, repeat_enable;
instance uniform float integrity : instance_index(0) = 1.0;
instance uniform float harvest : instance_index(1) = 0.0;
instance uniform vec2 slope : instance_index(2) = vec2(0.0);
varying vec3 local;
varying float spill;

void vertex() {
	local = VERTEX;
	spill = (1.0 - smoothstep(0.22, 1.64, length(VERTEX.xz))) * (0.22 + 0.78 * eon_beat(TIME));
	VERTEX.y += dot(VERTEX.xz, slope) - smoothstep(0.0, 1.0, harvest) * 1.78;
}

void fragment() {
	vec3 p = round(local * VFX_SOFT_TEXELS_PER_M) / VFX_SOFT_TEXELS_PER_M;
	float n = texture(grain, vec2(p.x + 0.7 * p.z, p.y * 2.1 - p.z) * 0.84).r;
	// Crust, fused wall, lip and the still-hot bore are encoded in U.
	float glass = smoothstep(0.36, 0.67, UV.x + (n - 0.5) * 0.6);
	float heat = smoothstep(0.81, 0.98, UV.x + (n - 0.5) * 0.31);
	float edge = pow(1.0 - clamp(dot(VIEW, NORMAL), 0.0, 1.0), 3.0);
	vec3 sky = mat3(INV_VIEW_MATRIX) * reflect(-VIEW, NORMAL);
	float reflected = smoothstep(0.25, 0.68, sky.y);
	vec3 tint = mix(vec3(0.012, 0.031, 0.042), vec3(0.28, 0.63, 0.81), reflected);
	ALBEDO = COLOR.rgb * (0.39 + n * 0.74) * (1.0 - 0.53 * glass);
	METALLIC = 0.12 + glass * 0.36;
	ROUGHNESS = 0.82 - glass * 0.67;
	EMISSION = tint * glass * (0.18 + edge * 1.37)
		+ vec3(1.0, 0.47, 0.032) * (heat * 2.7 + spill * (0.07 + 0.13 * integrity));
}
