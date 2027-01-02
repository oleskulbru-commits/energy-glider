shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, specular_disabled, skip_vertex_transform;
#include "res://shaders/sand_scattering.gdshaderinc"
#include "res://shaders/vfx_intensity.gdshaderinc"
#include "res://shaders/fire_light.gdshaderinc"

instance uniform float seconds;
instance uniform vec3 wind;
varying flat float lag;
varying flat float fade;
varying flat float heat;
varying flat vec2 scroll;
varying flat vec2 sprite_size;

void vertex() {
	float seed = fract(float(INSTANCE_ID) * 0.618034);
	lag = INSTANCE_CUSTOM.w;
	float delay = lag * 0.44;
	float t = max(0.0, seconds - delay);
	float scale = length(MODEL_MATRIX[0].xyz);
	float cutoff = 0.001;
	vec3 velocity = INSTANCE_CUSTOM.xyz;
	vec3 pos = velocity * t;
	pos.y -= 11.0 * t * t;
	vec3 eye = (MODELVIEW_MATRIX * vec4(pos, 1.0)).xyz;
	vec2 q = (UV - 0.5) * vec2(1.0, -1.0);
	heat = 1.0 - smoothstep(0.08, 0.82, t);
	fade = step(delay, seconds) * (1.0 - smoothstep(0.63, 1.21, t));
	if (lag == 0.0) {
		vec3 tangent = mat3(MODELVIEW_MATRIX) * (velocity - vec3(0.0, 22.0 * t, 0.0));
		vec2 along = length(tangent.xy) > 0.001 ? normalize(tangent.xy) : vec2(0.0, 1.0);
		fade *= VFX_IMPACT;
		sprite_size = vec2(0.18, 0.21 + 0.33 * heat);
		q = along * q.y * sprite_size.y + vec2(along.y, -along.x) * q.x * sprite_size.x;
	} else {
		vec3 drift = wind * delay * 0.23 + vec3(seed - 0.5, 0.8, 0.5 - seed) * delay;
		eye += mat3(VIEW_MATRIX) * drift;
		sprite_size = vec2((0.52 + 1.3 * lag) * (0.82 + 0.36 * seed));
		q *= sprite_size;
		// Keep every hot tip. As the smoke occupies more of the screen,
		// transfer adjacent samples to one quad before rasterization.
		float projected = scale * sprite_size.x * abs(PROJECTION_MATRIX[1].y) / max(1.0, -eye.z);
		int sample_id = INSTANCE_ID % 15 - 1; // TRAIL_STEPS, excluding the tip.
		float first = smoothstep(0.075, 0.16, projected);
		float second = smoothstep(0.19, 0.34, projected);
		float weight = 1.0 + ((sample_id & 1) == 0 ? first : -first);
		weight *= 1.0 + ((sample_id & 2) == 0 ? second : -second);
		// Only enlarged drone bursts can fill the lens with overlapping
		// trails. Use one depth per arc so paired samples agree on the merge.
		if (scale > 1.5) {
			float depth = max(1.0, -MODELVIEW_MATRIX[3].z);
			float close = smoothstep(0.4, 0.75, scale * abs(PROJECTION_MATRIX[1].y) / depth);
			float third = close * smoothstep(0.14, 0.30, seconds);
			weight *= 1.0 + ((sample_id & 4) == 0 ? third : -third);
			cutoff = mix(cutoff, 0.01, close);
		}
		fade *= (1.0 - lag) * (0.52 * VFX_RESIDUAL) * weight;
		fade /= 1.0 + 0.32 * max(weight - 1.0, 0.0) * (1.0 - lag);
		fade *= smoothstep(0.7, 2.8, -eye.z);
	}
	sprite_size *= scale;
	VERTEX = eye + vec3(q * scale * step(cutoff, fade), 0.0);
	scroll = vec2(seed, seed - delay * 0.29);
}

void fragment() {
	// Each hot fragment (zero lag) carries a chain of softer smoke puffs.
	float density = lag == 0.0 ? VFX_FINE_TEXELS_PER_M : VFX_SOFT_TEXELS_PER_M;
	vec2 p = vfx_uv(UV, sprite_size, density) * 2.0 - 1.0;
	float r2 = dot(p, p);
	// Both the hot fragments and their smoke fade inside the unit circle.
	if (r2 >= 1.0) {
		discard;
	}
	NORMAL = sand_ambient_normal(VIEW_MATRIX);
	if (lag == 0.0) {
		ALBEDO = vec3(0.035, 0.024, 0.018);
		EMISSION = fire_radiance(heat) * heat;
		ALPHA = fade * smoothstep(0.8, 2.6, -VERTEX.z) * (1.0 - smoothstep(0.5, 1.0, r2));
	} else {
		float cloud = sand_noise_at(scroll + p * 0.095);
		ALBEDO = vec3(0.077, 0.074, 0.069) + vec3(cloud * 0.076);
		EMISSION = FIRE_ORANGE * heat * exp(-lag * 8.0);
		float mask = 1.0 - smoothstep(0.13, 0.85, r2 + 0.30 * (cloud - 0.5));
		ALPHA = fade * mask * soft_depth(SCREEN_UV, VERTEX.z, INV_PROJECTION_MATRIX, 0.25);
	}
	if (ALPHA <= 0.0) {
		discard;
	}
}
