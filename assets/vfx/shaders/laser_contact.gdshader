shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, skip_vertex_transform;

#include "res://shaders/vfx_pixels.gdshaderinc"
#include "res://shaders/vfx_intensity.gdshaderinc"
uniform sampler2D vapor_noise : repeat_enable, filter_nearest;
varying flat float radius_m;
instance uniform bool emitter = false;
instance uniform float heat = 1.0;
instance uniform float pulse = 0.0;
instance uniform float critical = 0.0;
instance uniform float power = 1.0;

varying vec2 local;
varying flat float fade;

void vertex() {
	vec3 eye = MODELVIEW_MATRIX[3].xyz;
	if (!emitter && eye.z < -1.0) {
		eye -= normalize(eye) * 0.21;
	}
	float pixel = -2.0 * eye.z / (VIEWPORT_SIZE.y * abs(PROJECTION_MATRIX[1][1]));
	local = vec2(UV.x - 0.5, 0.5 - UV.y) * 2.0;
	float size = (emitter ? 0.47 : 1.1) * clamp(pixel / 0.048, 1.0, 2.1);
	radius_m = size * sqrt(power);
	VERTEX = eye + vec3(local * radius_m, 0.0);
	// A steady contact is quieter than its damage pulses. Keep the
	// existing heat/cooldown and attenuation along a chain independent.
	float peak = mix(VFX_IMPACT, VFX_PEAK, critical);
	float gain = emitter ? VFX_DISCHARGE : mix(VFX_RESIDUAL, peak, pulse);
	fade = gain * smoothstep(0.9, 2.3, -eye.z);
}

void fragment() {
	vec2 cell = vfx_offset(local, vec2(radius_m), VFX_FINE_TEXELS_PER_M);
	float r = length(local);
	vec3 ember = vec3(1.0, 0.16, 0.024);
	vec3 white = vec3(1.0, 0.85, 0.61);
	vec3 blue = vec3(0.10, 0.55, 1.0);
	float alive = heat * heat;
	vec3 light;
	if (emitter) {
		// Blue-white ignition snaps down to a compact, steady aperture.
		light = mix(ember, blue, pulse) * exp(-r * 7.0) * (2.1 + 4.0 * pulse);
		light += white * 4.0 * (1.0 - smoothstep(0.07, 0.19, length(cell)));
		light += blue * exp(-abs(local.y) * 41.0 - abs(local.x) * 2.8) * pulse * 7.0;
	} else {
		vec2 p = local / (0.72 + 0.55 * pulse);
		float d = length(cell) / (0.72 + 0.55 * pulse);
		light = ember * exp(-length(p) * 8.0) * (2.8 + 3.0 * pulse);
		light += white * (4.8 + 3.0 * pulse) * exp(-d * d * 130.0) * alive;
		light += mix(ember, blue, critical) * pulse * 4.5 * exp(-abs(p.y) * 37.0 - abs(p.x) * 3.8);
		// The thin plume stays attached to the hot contact and dissipates upwards.
		vec2 uv = cell * vec2(0.49, 0.24) - vec2(0.0, TIME * 0.39);
		float curl = texture(vapor_noise, uv * 0.7).r - 0.5;
		float mist = smoothstep(0.36, 0.71, texture(vapor_noise, uv + curl * 0.32).r);
		float width = max(0.04, 0.10 + cell.y * 0.26);
		float plume = 1.0 - smoothstep(0.0, width, abs(cell.x + curl * cell.y));
		plume *= smoothstep(0.04, 0.25, cell.y) * (1.0 - smoothstep(0.28, 1.0, cell.y));
		light += vec3(0.45, 0.34, 0.25) * mist * plume;
	}
	ALBEDO = light * power * heat;
	ALPHA = fade * (1.0 - smoothstep(0.77, 1.0, r));
}
