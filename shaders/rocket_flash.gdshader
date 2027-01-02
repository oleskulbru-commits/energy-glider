shader_type spatial;
render_mode blend_mix, unshaded, depth_draw_never, cull_disabled, skip_vertex_transform;

#include "res://shaders/vfx_pixels.gdshaderinc"
#include "res://shaders/vfx_intensity.gdshaderinc"
#include "res://shaders/fire_light.gdshaderinc"
uniform sampler2D sand_noise : repeat_enable, filter_nearest;
varying flat float radius_m;
instance uniform bool launch;
instance uniform bool critical;
instance uniform float phase;
instance uniform float seconds;
varying flat float visibility;
varying vec2 p;

void vertex() {
	vec3 eye = MODELVIEW_MATRIX[3].xyz;
	if (eye.z < -1.0) {
		eye -= normalize(eye) * (launch ? 0.15 : 0.46);
	}
	p = (UV * 2.0 - 1.0) * vec2(1.0, -1.0);
	float radius = launch ? 1.02 : (critical ? 5.0 : 4.1);
	radius_m = radius * length(MODEL_MATRIX[0].xyz);
	visibility = smoothstep(1.4, 4.0, -eye.z) * (launch ? VFX_DISCHARGE : VFX_PEAK);
	// The mesh outlives the last visible lobe. Collapse it before rasterization.
	float end = launch ? 0.95 * 0.12 : 0.87 * 0.38;
	VERTEX = eye + vec3(p * (visibility > 0.0 && seconds < end ? radius_m : 0.0), 0.0);
}

void fragment() {
	float age = seconds / (launch ? 0.12 : 0.38);
	float flash = 1.0 - smoothstep(0.0, launch ? 0.95 : 0.19, age);
	vec2 uv = vfx_offset(p, vec2(radius_m), VFX_SOFT_TEXELS_PER_M);
	float radius = length(uv);
	if (radius >= 1.0) {
		discard;
	}
	// Only the ignition can reach the flash colour. Composite the expanding
	// front over the flipbook so a volley cannot add up to a white disc.
	float spark = 0.0;
	float coverage = 0.0;
	float heat = 0.0;
	if (flash > 0.0) {
		float halo = exp(-radius * 8.5);
		float core = exp(-radius * radius * 46.0);
		float streak = exp(-abs(p.y) * 48.0 - abs(p.x) * 4.5);
		spark = clamp(core + 0.72 * streak, 0.0, 1.0);
		coverage = min(1.0, halo + 0.85 * core + 0.65 * streak) * flash;
		heat = 0.45 + 0.55 * spark;
	}
	if (!launch) {
		// Break the expanding front up into lobes as the fireball takes over.
		float progress = 1.0 - pow(1.0 - clamp(age, 0.0, 1.0), 3.0);
		vec2 flow = (uv - vec2(0.0, 0.20 * age)) / (0.26 + progress);
		vec2 st = flow * 0.24 + vec2(phase, -seconds * 0.22);
		float billow = texture(sand_noise, st).r;
		float folds = texture(sand_noise, st * 3.4 + billow * 0.16).r;
		float f = length(flow) + 0.72 * billow + 0.36 * folds;
		float front = 1.0 - smoothstep(0.74, 1.10, f);
		float lobe = front * (1.0 - smoothstep(0.08, 0.87, age));
		heat = max(heat * flash, 0.28 + 0.72 * lobe);
		coverage = max(coverage, 0.84 * lobe);
	}
	if (coverage <= 0.0) {
		discard;
	}
	vec3 front_light = launch ? fire_radiance(heat) : blast_radiance(heat);
	vec3 ignition = launch ? FIRE_FLASH : FIRE_FLASH * BLAST_GAIN;
	ALBEDO = mix(front_light, ignition, spark * flash);
	ALPHA = coverage * visibility * (1.0 - smoothstep(0.73, 1.0, radius));
}
