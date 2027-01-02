shader_type spatial;
render_mode skip_vertex_transform, cull_disabled;

#include "res://shaders/vfx_pixels.gdshaderinc"
#include "res://shaders/vfx_intensity.gdshaderinc"
// Linear colours. The rider supplies a separate material on the same liquid shader.
uniform vec3 liquid_dark = vec3(0.115, 0.008, 0.32);
uniform vec3 liquid_light = vec3(0.42, 0.048, 0.84);
uniform vec3 liquid_rim = vec3(0.64, 0.18, 0.96);
uniform vec3 liquid_backlight = vec3(0.10, 0.015, 0.27);
instance uniform float height = 0.56;
instance uniform float seconds;
instance uniform float twist;
instance uniform bool hit_only = false;
instance uniform bool airborne = false;
instance uniform bool shedding = false;
varying flat float tint;
varying flat vec2 along;
varying flat vec2 radii;
varying flat float taper;
varying vec2 offset;

void vertex() {
	vec3 v = INSTANCE_CUSTOM.xyz;
	float thickness = INSTANCE_CUSTOM.w;
	float t = seconds + 0.036;
	bool strand = shedding && COLOR.g > 0.0;
	if (shedding) {
		// Links and landing drops share the limb's batch and clock.
		t = max(0.0, seconds - INSTANCE_CUSTOM.w);
		thickness = COLOR.r;
	} else {
		// Each jet starts as a strand and breaks into beads of different speeds.
		float stream = floor(float(INSTANCE_ID) / 5.0);
		v *= 0.96 + 0.10 * sin(stream * 2.4 + twist * TAU);
	}
	tint = fract(thickness * 68.4 + twist);
	float g = 21.0;
	float landing = (v.y + sqrt(v.y * v.y + 2.0 * g * height)) / g;
	bool free_fall = airborne || hit_only;
	float flight = free_fall ? t : min(t, landing);
	vec3 center = v * flight;
	center.y += height - 0.5 * g * flight * flight;
	if (strand) {
		// The instance sits at the midpoint of a measured flight segment.
		// Its older end falls further, bending the tail away from the limb.
		float fall = max(0.0, t - 0.045);
		center = vec3(0.0, -0.5 * g * fall * fall, 0.0);
		v.y += g * fall * COLOR.g;
	}
	vec3 eye = (MODELVIEW_MATRIX * vec4(center, 1.0)).xyz;
	float splat = free_fall ? 0.0 : smoothstep(landing - 0.028, landing + 0.04, t);
	float volume = free_fall ? 1.0 - smoothstep(0.43, 0.80, t)
			: 1.0 - smoothstep(landing + 0.03, landing + 0.19, t);
	if (hit_only) {
		volume *= 1.0 - smoothstep(0.15, 0.35, t);
	}
	// The rider can overtake the spray. Clear it before it fills the screen.
	volume *= smoothstep(1.25, 3.8, -eye.z);

	// Project the 3D trajectory onto a camera-facing pixel grid. A jet aimed
	// straight at the camera reads as a round drop rather than a long streak.
	float scale = length(MODELVIEW_MATRIX[1].xyz);
	vec3 axis = strand ? v / max(length(v), 0.001) : normalize(v - vec3(0.0, g * flight, 0.0));
	vec3 dir = mat3(MODELVIEW_MATRIX) * axis / scale;
	vec2 projected = dir.xy - eye.xy * (dir.z / min(-0.01, eye.z));
	float extent = length(projected);
	along = extent > 0.001 ? projected / extent : vec2(0.0, 1.0);
	float draw_out = 1.0 - smoothstep(0.12, 0.39, t);
	float stretch = draw_out * min(shedding ? 1.45 : 3.4, length(v) * 0.076 / thickness);
	stretch += 0.36 * smoothstep(0.0, 5.0, g * flight - v.y);
	taper = (0.24 + 0.43 * draw_out) * (1.0 - splat);
	// Flatten to a puddle following the slope on contact.
	vec3 up = MODELVIEW_MATRIX[1].xyz / scale;
	vec2 normal_2d = length(up.xy) > 0.001 ? normalize(up.xy) : vec2(0.0, 1.0);
	if (dot(normal_2d, along) < 0.0) {
		normal_2d *= -1.0;
	}
	along = normalize(mix(along, normal_2d, splat));
	vec2 jet = vec2(1.0, 1.0 + stretch * min(extent, 1.0));
	vec2 pool = vec2(1.85, max(0.22, 1.85 * abs(up.z)));
	radii = thickness * scale * volume * mix(jet, pool, splat);
	if (strand) {
		// Overlap adjacent links at the wound. Uneven thinning makes the
		// strand pull apart into falling beads instead of a solid ribbon.
		float grain = fract(float(INSTANCE_ID) * 0.618 + twist);
		float joined = 1.0 - smoothstep(0.06 + grain * 0.06, 0.18 + grain * 0.04, t);
		float width = thickness * scale * (0.82 + 0.30 * grain);
		volume *= 1.0 - smoothstep(0.05, 0.22 + 0.12 * grain, t);
		float reach = 0.5 * length(v) * extent * scale;
		radii = vec2(width, width + joined * reach) * volume;
		taper = 0.15 + 0.35 * (1.0 - joined);
	}
	float half_width = max(radii.x * (1.0 + taper), radii.y) + 0.5 / VFX_SOFT_TEXELS_PER_M;
	offset = (UV - 0.5) * vec2(2.0, -2.0) * half_width * step(0.025, volume);
	VERTEX = eye + vec3(offset, 0.0);
}

void fragment() {
	vec2 pixel = vfx_offset(offset, vec2(1.0), VFX_SOFT_TEXELS_PER_M);
	vec2 side = vec2(along.y, -along.x);
	vec2 p = vec2(dot(pixel, side), dot(pixel, along)) / max(radii, vec2(0.001));
	p.x /= max(0.32, 1.0 + taper * p.y + 0.12 * sin(p.y * 5.5 + tint * TAU + seconds * 10.0));
	float r2 = dot(p, p);
	if (r2 > 1.0) {
		discard;
	}
	NORMAL = vec3(p.x * side + p.y * along, sqrt(max(0.0, 1.0 - r2)));
	float edge = 1.0 - max(0.0, dot(NORMAL, VIEW));
	vec3 liquid = mix(liquid_dark, liquid_light, tint);
	// Keep the opaque bead and its depth. Only the wet rim catches the flash.
	float rim = hit_only ? VFX_DISCHARGE : VFX_IMPACT;
	ALBEDO = mix(liquid, liquid_rim, edge * edge * rim);
	BACKLIGHT = liquid_backlight;
	ROUGHNESS = 0.31;
	SPECULAR = 0.48;
}
