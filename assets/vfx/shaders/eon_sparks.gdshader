shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, skip_vertex_transform, fog_disabled;

#include "res://shaders/vfx_pixels.gdshaderinc"
#include "res://shaders/vfx_intensity.gdshaderinc"
#include "res://assets/vfx/shaders/eon_path.gdshaderinc"

varying flat float power;
varying flat float diameter;
varying flat float type_id;
varying flat float seed;

void vertex() {
	float id = float(INSTANCE_ID);
	seed = fract(0.233 + id * 0.618034);
	float variation = fract(id * 0.414214);
	vec3 center;
	if (id < 3.0) {
		float t = seconds - id * STAGGER;
		center = heart_path(t, id);
		diameter = (id == 0.0 ? 1.24 : 0.89);
		type_id = 0.0;
		power = smoothstep(0.045, 0.12, t) * (1.0 - smoothstep(0.56, ABSORB, t));
		if (reduced && id > 0.0) {
			power = 0.0;
		}
	} else if (id < 5.0) {
		bool release = id == 3.0;
		float t = release ? seconds / 0.33 : (seconds - 0.53) / 0.37;
		center = release ? source : vec3(0.0, 0.0, 0.34);
		type_id = 1.0;
		diameter = release ? 4.38 : 3.0;
		power = smoothstep(0.0, 0.27, t) * (1.0 - smoothstep(0.32, 1.0, t));
		if (reduced) {
			power = 0.0;
		}
	} else {
		// Shards shed by the heart, then smaller flecks winding off the trailing edge.
		bool at_source = mod(id, 3.0) < 1.0;
		float birth = at_source ? variation * 0.103 : 0.21 + variation * 0.45;
		float life = at_source ? 0.26 : 0.22 + 0.12 * seed;
		float t = clamp((seconds - birth) / life, 0.0, 1.0);
		float a = id * 2.4;
		vec3 drift = vec3(sin(a), 0.3 + seed, cos(a));
		if (at_source) {
			center = source + drift * (0.4 + 1.35 * t * (2.0 - t));
			center.y -= 0.6;
		} else {
			center = heart_path(birth, mod(id, 3.0)) + drift * t * 0.75;
			center.y += t * t * 0.64;
		}
		diameter = mix(0.10, 0.39, seed * seed);
		power = sin(t * 3.14159) * (1.0 - smoothstep(0.78, 0.97, seconds));
		type_id = 2.0;
	}
	vec3 eye = (MODELVIEW_MATRIX * vec4(center, 1.0)).xyz;
	power *= smoothstep(1.15, 3.35, -eye.z) * (reduced ? 0.45 : 1.0);
	VERTEX = eye + vec3((UV - 0.5) * diameter * step(0.001, power), 0.0);
}

void fragment() {
	vec2 p = abs(UV * 2.0 - 1.0);
	vec2 q = abs(vfx_uv(UV, vec2(diameter), VFX_FINE_TEXELS_PER_M) * 2.0 - 1.0);
	vec3 gold = vec3(1.0, 0.45, 0.045);
	vec3 white = vec3(1.0, 0.91, 0.62);
	float r = length(p);
	vec3 light;
	if (type_id == 2.0) {
		float shard = 1.0 - smoothstep(0.12, 0.38, q.x + q.y * 0.59);
		float rays = exp(-12.0 * min(p.x, p.y) - r * 2.97);
		light = mix(gold, white, seed) * (shard * 4.0 + rays * 1.86) * VFX_TRAIL;
	} else {
		float rays = exp(-p.y * 54.0 - p.x * 3.36) + exp(-p.x * 69.0 - p.y * 5.1);
		float bead = 1.0 - smoothstep(0.025, 0.125, length(q));
		float glow = exp(-r * 7.3);
		light = gold * (glow * 2.67 + rays * 2.09) * VFX_DISCHARGE + white * 4.1 * bead;
		if (type_id == 1.0) {
			float d = abs(r - 0.76 * sqrt(power));
			light += gold * (0.6 * exp(-d * 64.0) + 0.12 * exp(-d * 10.0)) * VFX_IMPACT;
		}
	}
	ALBEDO = light;
	ALPHA = power * (1.0 - smoothstep(0.76, 1.0, r));
}
