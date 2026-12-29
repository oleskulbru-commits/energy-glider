shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_never, skip_vertex_transform, specular_disabled;
#include "res://shaders/sand_scattering.gdshaderinc"

instance uniform float seconds;
instance uniform float strength;
instance uniform bool launch;
instance uniform bool impact = false;
instance uniform float density_scale = 1.0;
varying flat float opacity;
varying flat vec2 scroll;
varying flat vec2 sprite_size;
varying flat vec2 transfer;

void vertex() {
	float t = min(1.0, seconds / (launch ? 0.52 : 0.88));
	float seed = fract(float(INSTANCE_ID) * 0.618034);
	float radius = 1.0 - pow(1.0 - t, 3.0);
	vec2 path = INSTANCE_CUSTOM.xy * radius;
	float h = mix(0.0, INSTANCE_CUSTOM.z, min(1.0, radius * 2.0))
			+ (INSTANCE_CUSTOM.w - INSTANCE_CUSTOM.z) * max(0.0, radius * 2.0 - 1.0);
	float roll = sin(t * PI) * (0.25 + 0.48 * seed);
	vec2 size = vec2(1.45 + radius * 2.1, 0.5 + 1.35 * roll + t * 1.3);
	size *= length(MODEL_MATRIX[0].xyz) * (launch ? 0.51 : 1.0);
	// Keep all 32 spokes for launches, glider landings and distant hits.
	// Close impacts can hand alternating puffs to their neighbours. Only
	// merge a second pair while the ring is still tightly bunched.
	transfer = vec2(0.0);
	if (impact) {
		float projected = size.x * abs(PROJECTION_MATRIX[1].y) / max(1.0, -MODELVIEW_MATRIX[3].z);
		float pair = smoothstep(0.24, 0.52, projected);
		transfer.x = (INSTANCE_ID & 1) == 0 ? pair : -pair;
		transfer.y = ((INSTANCE_ID & 2) == 0 ? pair : -pair) * (1.0 - smoothstep(0.22, 0.48, radius));
	}
	size *= 0.79 + seed * 0.39;
	vec3 eye = MODELVIEW_MATRIX[3].xyz + mat3(VIEW_MATRIX) * vec3(path.x, h + 0.17 * size.y, path.y);
	sprite_size = size;
	opacity = density_scale * strength * (launch ? 0.48 : 0.85) * smoothstep(0.0, 0.08, t)
			* (1.0 - smoothstep(0.23, 1.0, t));
	// Collapse merged puffs and those fully faded by soft_depth at the lens.
	float lens_fade = smoothstep(0.6, 3.4, -eye.z);
	float draw = step(-0.999, min(transfer.x, transfer.y)) * step(0.0001, opacity * lens_fade);
	VERTEX = eye + vec3((UV - 0.5) * vec2(1.0, -1.0) * size * draw, 0.0);
	scroll = vec2(seed * 2.9, seed - t * 0.19);
	COLOR.rgb = spray_tint(INSTANCE_ID, t);
}

void fragment() {
	vec2 p = sand_particle_uv(UV, sprite_size) * 2.0 - 1.0;
	float r2 = dot(p, p);
	if (r2 >= 1.0) {
		discard;
	}
	vec4 dust = sand_cloud(scroll, p * (0.5 * sprite_size), COLOR.rgb);
	float edge = 1.0 - smoothstep(0.05, 1.0, r2);
	NORMAL = sand_ambient_normal(VIEW_MATRIX);
	ALBEDO = dust.rgb;
	float fade = soft_depth(SCREEN_UV, VERTEX.z, INV_PROJECTION_MATRIX, 0.32);
	ALPHA = sand_opacity * opacity * edge * (0.23 + 0.95 * dust.a) * fade;
	// Two overlapping samples of opacity a give a + a * (1 - a).
	ALPHA *= 1.0 + transfer.x - max(transfer.x, 0.0) * ALPHA;
	ALPHA *= 1.0 + transfer.y - max(transfer.y, 0.0) * ALPHA;
	if (ALPHA <= (impact ? 0.003 : 0.0)) {
		discard;
	}
}
