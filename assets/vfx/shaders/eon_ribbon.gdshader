shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, skip_vertex_transform, fog_disabled;

#include "res://shaders/vfx_pixels.gdshaderinc"
#include "res://shaders/vfx_intensity.gdshaderinc"
#include "res://assets/vfx/shaders/eon_path.gdshaderinc"

varying float power;
varying float strand;
varying float width_m;
varying float travel;

void vertex() {
	strand = float(INSTANCE_ID);
	float head = seconds - STAGGER * strand;
	float tail = reduced ? 0.12 : 0.235;
	float t = clamp(head - UV.x * tail, 0.0, ABSORB);
	travel = t;
	vec3 center = (MODELVIEW_MATRIX * vec4(heart_path(t, strand), 1.0)).xyz;
	vec3 tangent = mat3(MODELVIEW_MATRIX) * (heart_path(t + 0.003, strand) - heart_path(t - 0.003, strand));
	vec3 across = cross(center, tangent);
	across /= max(length(across), 0.0001);
	float taper = 1.0 - smoothstep(0.02, 1.0, UV.x);
	float fade = smoothstep(0.0, 0.036, t) * (1.0 - smoothstep(ABSORB - 0.125, ABSORB, t));
	power = fade * taper * smoothstep(1.25, 3.65, -center.z);
	width_m = mix(0.08, strand == 0.0 ? 0.79 : 0.52, taper) * fade;
	VERTEX = center + across * (UV.y - 0.5) * width_m;
}

void fragment() {
	float x = 2.0 * UV.y - 1.0;
	float phase = travel * 41.0 - seconds * 13.0 + strand * 4.2;
	float curl = sin(phase) + 0.34 * sin(phase * 2.65);
	float offset = 0.09 * curl * UV.x;
	float q = vfx_offset(vec2(x, 0.0), vec2(0.5 * width_m), VFX_FINE_TEXELS_PER_M).x;
	float core = 1.0 - smoothstep(0.025, 0.137, abs(q - offset));
	float edge = abs(x - offset);
	float wisp = abs(q + 0.25 * curl + 0.045);
	float hair = (1.0 - smoothstep(0.0, 0.078, wisp)) * smoothstep(0.03, 0.31, UV.x);
	float vein = exp(-edge * 6.2) + 0.11 * exp(-edge * 2.4);
	vec3 amber = vec3(1.0, 0.26, 0.016);
	vec3 pearl = vec3(1.0, 0.96, 0.77);
	vec3 tint = mix(amber, pearl, (1.0 - UV.x) * (strand == 0.0 ? 0.91 : 0.37));
	ALBEDO = tint * (2.6 * core + hair * 1.45) * VFX_TRAIL + amber * vein * (1.62 * VFX_RESIDUAL);
	ALPHA = power * (1.0 - smoothstep(0.74, 1.0, abs(x))) * (reduced ? 0.63 : 1.0);
}
