shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled;

#include "res://shaders/vfx_pixels.gdshaderinc"
#include "res://shaders/vfx_intensity.gdshaderinc"
#include "res://assets/vfx/shaders/eon_pulse.gdshaderinc"

instance uniform float integrity = 1.0;
varying float beat;

void vertex() {
	// Keep the halo behind the heart while the pillar stays vertical.
	vec2 eye = (transpose(mat3(MODEL_MATRIX)) * (CAMERA_POSITION_WORLD - MODEL_MATRIX[3].xyz)).xz;
	eye /= max(length(eye), 0.001);
	VERTEX.xz = VERTEX.x * vec2(eye.y, -eye.x) - eye * 0.57;
	beat = eon_beat(TIME);
}

void fragment() {
	vec2 p = vec2((UV.x - 0.5) * 4.4, (1.0 - UV.y) * 100.0 - 2.0);
	float distance_gain = smoothstep(12.0, 110.0, -VERTEX.z);
	float shaft = exp(-abs(p.x) * mix(17.0, 4.75, distance_gain));
	float taper = smoothstep(0.85, 2.32, p.y) * (1.0 - smoothstep(65.0, 98.0, p.y));
	float glow = exp(-abs(p.x) * 4.1);
	vec3 gold = vec3(1.0, 0.48, 0.087);
	vec3 pale = vec3(1.25, 1.02, 0.64);
	vec3 light = mix(gold, pale, shaft) * 1.85;
	float alpha = taper * (0.58 * shaft + 0.14 * glow);
	if (p.y < 2.65) {
		vec2 q = round(p * VFX_FINE_TEXELS_PER_M) / VFX_FINE_TEXELS_PER_M;
		float r = length(p);
		float a = atan(q.y, q.x + 0.0001);
		float angle = a * 7.0 + TIME * 0.46;
		float curl = sin(angle) * sin(a * 12.0 - TIME * 0.72);
		float rim = 1.28 + 0.014 * curl + beat * 0.025;
		float d = abs(r - rim);
		float eclipse = 1.0 - smoothstep(0.003, 0.024 + abs(curl)*0.011, d);
		float thread = exp(-abs(r - 1.16 - curl * 0.03) * 124.0);
		float rays = pow(max(0.0, cos(a * 49.0 + 0.46 * sin(angle))), 7.0);
		float corona = exp(-d * 8.7) * (1.0 + beat * 0.72);
		float fire = exp(-max(r - rim, 0.0) * (7.4 + curl * 3.3)) * smoothstep(1.24, 1.31, r);
		float rays_mask = rays * fire * (0.7 + 0.52 * sin(a * 20.0));
		// The outer seal breaks in stages as the heart loses integrity.
		float seal = smoothstep(0.08, 0.27, integrity + 0.52 * cos(3.0 * a) + 0.064 * curl);
		float spark = (eclipse + thread * smoothstep(-0.42, 0.56, curl) + rays_mask) * seal;
		float aura = 0.32 * corona + 0.22 * fire;
		// Pearl light behind the beating heart, independent of the world's bloom.
		float radiance = 1.0 - smoothstep(0.42, 1.37, length(p * vec2(1.05, 0.87)));
		radiance *= 0.76 + 0.24 * beat;
		light += vec3(1.8, 1.56, 0.96) * radiance;
		alpha += 0.43 * radiance;
		light += gold * (spark * 2.5 + corona * 0.72) + pale * eclipse * (0.57 + beat);
		alpha += (spark + aura * VFX_RESIDUAL * (0.2 + 0.8 * seal)) * (1.0 - smoothstep(1.72, 2.0, r));
	}
	ALBEDO = light;
	ALPHA = min(1.0, alpha);
}
