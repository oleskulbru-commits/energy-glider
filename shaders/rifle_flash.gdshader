shader_type spatial;
render_mode unshaded, blend_add, fog_disabled, depth_draw_never, cull_disabled, skip_vertex_transform;

#include "res://shaders/vfx_pixels.gdshaderinc"
#include "res://shaders/vfx_intensity.gdshaderinc"
varying flat float radius_m;
instance uniform vec3 direction;
instance uniform bool muzzle = false;
instance uniform bool critical = false;
instance uniform bool ricochet = false;
instance uniform bool shotgun = false;
instance uniform float age = 0.0;

varying vec2 local;
varying flat float visibility;
varying flat float phase;

void vertex() {
	vec3 center = MODELVIEW_MATRIX[3].xyz;
	// Put the spark sheet just in front of the struck surface, still depth tested.
	if (!muzzle && center.z < -1.0) {
		center -= normalize(center) * 0.38;
	}
	vec3 axis = mat3(VIEW_MATRIX) * direction;
	vec2 heading = axis.xy - center.xy * (axis.z / min(center.z, -0.01));
	vec2 along = length(heading) > 0.001 ? normalize(heading) : vec2(1.0, 0.0);
	float radius = muzzle ? 0.76 : (critical ? 2.0 : 1.45);
	if (shotgun) {
		radius *= muzzle ? 1.85 : 1.15;
	}
	float pixel = -2.0 * center.z / (PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y);
	radius *= clamp(pixel / 0.065, 1.0, 2.3);
	radius_m = radius;
	local = vec2(UV.x - 0.5, 0.5 - UV.y) * 2.0;
	VERTEX = center;
	VERTEX.xy += radius * (along * local.x + vec2(-along.y, along.x) * local.y);
	float gain = muzzle ? VFX_DISCHARGE : (critical ? VFX_PEAK : VFX_IMPACT);
	visibility = gain * smoothstep(1.25, 3.0, -center.z);
	phase = fract(dot(MODEL_MATRIX[3].xyz, vec3(0.25, 0.43, 0.79))) * TAU;
}

// Thin fragments fly out at different speeds and cool on the way out.
float sparks(vec2 p, float r, float t) {
	float count = muzzle ? 7.0 : 13.0;
	if (shotgun) {
		count += 5.0;
	}
	float sector = (atan(p.y, p.x + 0.00001) / TAU + 0.5) * count;
	float seed = fract(sin(floor(sector) * 71.3 + phase) * 419.2);
	float side = (fract(sector) - 0.2 - seed * 0.6) * (TAU / count) * r;
	float front = (0.32 + seed * 0.65) * (0.2 + 0.8 * t * (2.0 - t));
	float width = max(fwidth(length(local)) * 1.15, 0.021);
	float streak = 1.0 - smoothstep(0.0, width, abs(side));
	float length_r = 0.24 * (1.0 - t) + 0.07;
	return streak * smoothstep(front - length_r, front, r) * (1.0 - smoothstep(front, front + width, r));
}

void fragment() {
	// Muzzle flame and impact sparks share this material.
	float density = muzzle ? VFX_SOFT_TEXELS_PER_M : VFX_FINE_TEXELS_PER_M;
	vec2 cell = vfx_offset(local, vec2(radius_m), density);
	float r = length(cell);
	float fade = 1.0 - age;
	float flash = fade * fade;
	vec3 gold = vec3(1.0, 0.36, 0.055);
	vec3 blue = vec3(0.035, 0.64, 1.0);
	vec3 heat = vec3(5.0, 3.9, 2.5) * exp(-r * r * 65.0);
	heat += gold * (3.0 * exp(-length(local) * 6.0) + exp(-abs(local.y) * 32.0 - abs(local.x) * 3.5));
	vec3 light = heat * flash + vec3(1.0, 0.49, 0.10) * sparks(cell, r, age) * (5.0 * fade);
	if (muzzle || ricochet) {
		// A directional discharge aligned with the new shot.
		float jet = smoothstep(-0.18, 0.08, cell.x) * (1.0 - smoothstep(0.1, 0.98, cell.x));
		if (shotgun) {
			// A pair of hot, uneven gas jets flank the brief blue ignition.
			float spread = cell.x * (0.25 + age * 0.24);
			float tongues = exp(-abs(cell.y - spread) * 21.0);
			tongues += 0.74 * exp(-abs(cell.y + spread * 1.3) * 16.0);
			light += gold * jet * (6.0 * tongues + 2.6 * exp(-abs(local.y) * 9.0)) * flash;
			jet *= flash;
		}
		light += blue * (ricochet ? 6.0 : 3.2) * jet * exp(-abs(local.y) * 28.0) * fade;
	}
	if (critical) {
		float ring = abs(r - 0.68 * (1.0 - fade * fade));
		float arcs = smoothstep(-0.65, 0.15, cos(atan(cell.y, cell.x + 0.00001) * 3.0 + phase));
		light += blue * arcs * (3.0 * exp(-ring * 41.0) + exp(-ring * 14.0)) * fade;
	}
	ALBEDO = light;
	ALPHA = visibility * (1.0 - smoothstep(0.88, 1.0, r));
}
