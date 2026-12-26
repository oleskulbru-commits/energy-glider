shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, skip_vertex_transform;

instance uniform vec3 tail_world;
uniform bool scatter = false;
instance uniform vec2 volley; // Travelled distance and maximum reach in metres.

#include "res://shaders/vfx_pixels.gdshaderinc"
#include "res://shaders/vfx_intensity.gdshaderinc"
const float GLOW_SCALE = 0.4 * VFX_TRAIL;
varying flat float scale_m;

varying vec2 local;
varying flat float span;
varying flat float visibility;
varying flat float core_scale;

void vertex() {
	vec3 tip = MODELVIEW_MATRIX[3].xyz;
	vec3 tail = (VIEW_MATRIX * vec4(tail_world, 1.0)).xyz;
	float brightness = 1.0;
	if (scatter) {
		vec3 axis = -MODELVIEW_MATRIX[2].xyz;
		float distance_m = volley.x * INSTANCE_CUSTOM.x;
		tip += axis * distance_m;
		tail = tip - axis * min(distance_m, INSTANCE_CUSTOM.y);
		brightness = INSTANCE_CUSTOM.z * (1.0 - smoothstep(0.35, 1.0, distance_m / volley.y));
	}
	// Face the camera across the wake, keeping the actual depth at both ends.
	// Project onto the plane of the tip to handle off-axis, end-on shots.
	tail = mix(tip, tail, clamp((-tip.z - 1.0) / max(tail.z - tip.z, 0.001), 0.0, 1.0));
	vec2 line = tip.xy - tail.xy * (tip.z / min(tail.z, -0.01));
	float length_m = length(line);
	vec2 along = length_m > 0.001 ? line / length_m : vec2(1.0, 0.0);
	vec2 across = vec2(-along.y, along.x);
	float pixel = -2.0 * tip.z / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y);
	float scale = clamp(pixel / 0.045, 1.0, 3.5);
	// Keep the glint from flickering between pixels without growing the halo.
	core_scale = clamp(pixel / (scale * 0.030), 1.0, 2.2);
	scale_m = scale;
	span = length_m / scale;
	vec2 padding = vec2(UV.x - 0.5, 0.5 - UV.y) * 0.84;
	local = padding - vec2(span * (1.0 - UV.x), 0.0);
	VERTEX = mix(tail, tip, UV.x);
	VERTEX.xy += (along * padding.x + across * padding.y) * scale;
	visibility = brightness * smoothstep(1.25, 3.0, -tip.z) * smoothstep(0.0, 0.24, length(tip - tail));
}

void fragment() {
	// Keep a sharp white glint inside a warm copper jacket.
	float body = min(0.16, span * 0.32);
	float slug = length(vec2(local.x - clamp(local.x, -body, 0.0), local.y));
	vec2 cell = vfx_offset(local, vec2(scale_m), VFX_FINE_TEXELS_PER_M);
	float jacket = length(vec2(cell.x - clamp(cell.x, -body, 0.0), cell.y)) / core_scale;
	vec3 copper = vec3(1.0, 0.39, 0.08);
	vec3 core = copper * (1.0 - smoothstep(0.023, 0.041, jacket));
	core += vec3(3.8, 3.3, 2.6) * (1.0 - smoothstep(0.009, 0.028, jacket));

	// Thin ion trace behind the jacket. Fade the halo before the quad edge,
	// where even a little additive light shows as a rectangle at night.
	float taper = smoothstep(-span - 0.001, 0.0, local.x);
	float y = abs(cell.y) / (0.4 + 0.6 * taper);
	float trail = taper * smoothstep(0.0, 0.065, -local.x - body);
	vec3 ion = vec3(0.42, 0.72, 1.0) * (2.2 * exp(-y * 42.0) + 0.25 * exp(-y * 22.0));
	ion += vec3(0.6, 1.8, 2.0) * (1.0 - smoothstep(0.004, 0.021, y));
	vec3 halo = copper * (2.9 * exp(-slug * 24.0) + exp(-length(local) * 16.0));
	if (scatter) {
		ion *= 0.45;
		halo *= 0.35;
	}
	halo *= 1.0 - smoothstep(0.12, 0.34, slug);
	// Preserve the apparent energy of the thin streak within its centre cell.
	float coverage = min(1.0, 0.04 * core_scale * scale_m * VFX_FINE_TEXELS_PER_M);
	// Fog adds light even to black additive pixels. Mask it to the luminous
	// streak while preserving the original premultiplied brightness.
	vec3 energy = core * coverage + GLOW_SCALE * (halo + ion * trail * coverage);
	float mask = min(1.0, max(energy.r, max(energy.g, energy.b)));
	ALBEDO = energy / max(mask, 0.00001);
	ALPHA = visibility * mask;
}
