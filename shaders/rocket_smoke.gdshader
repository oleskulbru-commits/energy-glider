shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_never, skip_vertex_transform, specular_disabled;

#include "res://shaders/vfx_pixels.gdshaderinc"
#include "res://shaders/vfx_intensity.gdshaderinc"
#include "res://shaders/smoke_billows.gdshaderinc"
varying flat vec2 sprite_size;
uniform sampler2D depth_map : hint_depth_texture, repeat_disable, filter_nearest;
uniform float life;
uniform bool impact = false;
uniform bool drone = false;
instance uniform float seconds;
instance uniform vec2 wind_path;
instance uniform float seed_phase;
varying flat float age;
varying flat float opacity;
varying flat vec2 scroll;
varying flat float heat;

// At most half an 8-bit alpha step per layer, even on a screen-sized puff.
const float TRAIL_EDGE_ALPHA = 0.5 / 255.0;

// Each adjacent pair gradually hands its opacity to one member. The losing
// quad collapses before rasterization. Stable IDs keep this independent of
// camera motion, and each trail's ring buffer wraps on a multiple of eight.
float merge_pair(int id, int bit, float blend) {
	return 1.0 + ((id & bit) == 0 ? blend : -blend);
}

void vertex() {
	age = impact ? seconds : max(0.0, seconds - INSTANCE_CUSTOM.x);
	float t = age / life;
	float arc = INSTANCE_CUSTOM.w;
	float phase = seed_phase + (impact ? float(INSTANCE_ID) * 2.4 : arc);
	float seed = fract(phase * 19.761);
	vec3 shift;
	float diameter;
	float density;
	float weight = 1.0;
	float cutoff = 0.001;
	if (impact) {
		// Lower lobes push out around the blast. The hotter central ones
		// climb faster, roll over and catch more wind as they cool.
		float lift = fract(float(INSTANCE_ID) * 0.713 + 0.35);
		float spread = 1.0 - exp(-age * 5.4);
		float angle = phase + age * (seed - 0.5);
		vec2 radial = vec2(cos(angle), sin(angle)) * (2.8 - lift * 2.1);
		// Scale the blast itself. Wind still moves every plume in world metres.
		float size = length(MODEL_MATRIX[0].xyz);
		vec2 path = radial * size * spread + wind_path * (0.11 + lift * 0.13) * spread;
		float rise = spread * (0.22 + 1.85 * lift) + age * (0.55 + 1.48 * lift);
		shift = vec3(path.x, rise * size, path.y);
		diameter = size * (1.1 + 2.7 * spread + 1.5 * age) * (0.81 + 0.39 * seed);
		// Use the whole plume's projected size so both members of each
		// pair agree. Close volleys merge earlier, after the initial flash.
		float projected = size * (1.1 + 2.7 * spread + 1.5 * age)
				* abs(PROJECTION_MATRIX[1].y) / max(1.0, -MODELVIEW_MATRIX[3].z);
		float near = smoothstep(0.24, 0.58, projected);
		float large = step(1.5, size);
		float first = max(large * smoothstep(0.10, 0.33, age), near * smoothstep(0.08, 0.21, age));
		float second = max(large * smoothstep(0.47, 0.90, age), near * smoothstep(0.22, 0.42, age));
		// A close drone volley can stack several screen-filling lobes.
		// Hand off the first two pairs under the flash, then combine
		// the remaining overlapping pairs as the plume fills the lens.
		float crowded = large * smoothstep(0.64, 1.0, projected);
		first = max(first, crowded * smoothstep(0.025, 0.078, age));
		second = max(second, crowded * smoothstep(0.065, 0.14, age));
		weight = merge_pair(INSTANCE_ID, 1, first) * merge_pair(INSTANCE_ID, 2, second);
		// Keep lobes 0 and 12 on opposite sides of the burst. Keeping
		// 0 and 8 would leave both low and only 20 degrees apart.
		float third = crowded * smoothstep(0.15, 0.26, age);
		weight *= merge_pair(INSTANCE_ID, 4, INSTANCE_ID < 8 ? third : -third);
		// Skip almost transparent lobes before they cover the whole screen.
		cutoff = mix(cutoff, 0.01, crowded);
		density = smoothstep(0.025, 0.19, age) * (0.84 - 0.33 * t);
		density *= 1.0 - smoothstep(0.29 + 0.18 * seed, 1.0, t);
		heat = (1.0 - smoothstep(0.06, 0.67, age)) * (0.63 - 0.42 * lift);
	} else {
		// The fast jet catches the wind gradually. Neighbouring samples
		// roll together, then shear into smaller wisps.
		float launch = 1.0 - smoothstep(0.0, 2.0, arc);
		vec2 wind = (wind_path - INSTANCE_CUSTOM.yz) * (0.065 + 0.24 * smoothstep(0.0, 2.7, age));
		vec3 eddy = vec3(sin(phase * 1.35 - age * 1.8),
				cos(phase * 1.15 + age * 1.5), sin(phase * 0.87 + age * 1.7));
		eddy += 0.36 * vec3(sin(phase * 3.1), cos(phase * 4.3), sin(phase * 3.8));
		shift = vec3(wind.x, age * (0.44 + seed * 0.13), wind.y);
		// Keep fresh exhaust on the nozzle axis. The same samples open
		// into the full turbulent trail as they cool, even after impact.
		float spread = min(age / 0.26, 1.0);
		spread = mix(spread, smoothstep(0.0, 1.0, spread), 0.5);
		// Keep neighbouring curls connected as the older samples merge.
		if (!drone) {
			eddy *= 1.0 - 0.32 * smoothstep(0.42, 2.2, age);
		}
		shift += eddy * (0.026 + 0.29 * age + 0.09 * age * age) * spread;
		diameter = 1.34 + 1.02 * sqrt(age) + age * 0.77 + launch * 0.54;
		diameter *= 0.86 + 0.27 * seed + 0.09 * sin(phase * 2.6 - age * 3.0);
		diameter = mix(0.15, diameter, spread);
		density = (0.87 - launch * 0.36) / (1.0 + age * 1.1 + age * age * 0.54);
		// The exhaust condenses just behind the visible motor flame.
		density *= mix(0.18, 1.0, smoothstep(0.0, 0.056, age));
		density *= 1.0 - smoothstep(0.68, 1.0, t);
		heat = (1.0 - smoothstep(0.0, 0.09, age)) * (0.21 + launch * 0.15);
		if (drone) {
			diameter *= 0.44;
			density *= 0.66;
			heat = 0.42 * (1.0 - smoothstep(0.015, 0.22, age));
			// A cooled drone trail has grown wider than two sample spacings.
			// Preserve the tight nozzle detail and pair only the older exhaust.
			weight = merge_pair(INSTANCE_ID, 1, smoothstep(0.25, 0.46, age));
		} else {
			// Preserve the full 40 cm spacing at the nozzle. As each puff
			// grows, spacing increases to 80 cm, 1.6 m and finally 3.2 m.
			weight = merge_pair(INSTANCE_ID, 1, smoothstep(0.14, 0.31, age));
			weight *= merge_pair(INSTANCE_ID, 2, smoothstep(0.45, 0.85, age));
			weight *= merge_pair(INSTANCE_ID, 4, smoothstep(1.42, 2.12, age));
		}
	}
	vec3 eye = MODELVIEW_MATRIX[3].xyz + mat3(VIEW_MATRIX) * shift;
	// Thin the column as the glider flies through it, before it fills the view.
	opacity = density * smoothstep(1.35, impact ? 8.5 : 6.1, -eye.z);
	// Approximate compositing several soft samples without making their
	// dense cores opaque. Keep a weight of one identical to fresh exhaust.
	opacity = min(0.98, opacity * weight / (1.0 + 0.32 * max(weight - 1.0, 0.0) * opacity));
	// Apply the same gain to fresh and merged puffs, after the opacity cap.
	opacity *= impact ? VFX_RESIDUAL : VFX_TRAIL;
	vec2 q = (UV - 0.5) * vec2(1.0, -1.0);
	sprite_size = vec2(diameter);
	vec2 offset = q * diameter;
	if (!impact && arc > 0.0 && diameter < 1.0) {
		// Bridge the sample spacing only along the projected flight path.
		vec2 tangent = MODELVIEW_MATRIX[0].xy;
		offset += tangent * dot(q, tangent) * (1.0 - diameter);
		sprite_size += tangent * tangent * (1.0 - diameter);
	}
	VERTEX = eye + vec3(offset * step(cutoff, opacity), 0.0);
	scroll = vec2(phase * 0.043 + seed * 0.27, seed * 0.69 - age * 0.052);
}

void fragment() {
	// The number of cells grows with the plume, including stretched trails.
	vec2 uv = vfx_uv(UV, sprite_size, VFX_SOFT_TEXELS_PER_M);
	vec2 p = uv * 2.0 - 1.0;
	float r2 = dot(p, p);
	if (r2 >= 1.0) {
		discard;
	}
	vec2 billow = smoke_billow(p, scroll, age * 0.064);
	float density = billow.x;
	if (!impact && !drone) {
		density = mix(density, 0.5, 0.18 * smoothstep(0.3, 2.0, age));
	}
	float mask = smoke_mask(r2, density);
	float depth = textureLod(depth_map, SCREEN_UV, 0.0).r;
	vec4 surface = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	float gap = VERTEX.z - surface.z / max(surface.w, 0.00001);
	float body = mix(0.32, 1.0, smoothstep(0.08, 0.72, density));
	ALPHA = opacity * mask * body * smoothstep(0.0, 0.86, gap);
	// Overlapping wisps otherwise run Forward+ lighting and shadows on every
	// layer. Keep hot exhaust intact and let the cutoff fade with each puff.
	float cutoff = impact ? 0.003 : 0.0;
	if (!impact && !drone && heat == 0.0) {
		cutoff = min(TRAIL_EDGE_ALPHA, opacity * 0.125);
	}
	if (ALPHA <= cutoff) {
		discard;
	}
	// Shade the dense interior with soot and leave the upper curls sunlit.
	float fold = billow.y - 0.5;
	float shade = clamp(0.54 - 0.32 * p.y - 0.40 * (density - 0.5) + 0.24 * fold, 0.0, 1.0);
	NORMAL = normalize(vec3(p.x, -p.y + fold * 0.35, 0.65));
	ALBEDO = mix(vec3(0.042, 0.038, 0.036), vec3(0.295, 0.29, 0.275), shade);
	if (impact) {
		ALBEDO *= 0.40;
	}
	vec3 glow = drone ? vec3(0.085, 0.49, 1.8) : vec3(1.14, 0.27, 0.045);
	EMISSION = glow * heat * mask * (1.2 - density);
}

void light() {
	float wrap = 0.25 + 0.47 * max(0.0, dot(NORMAL, LIGHT));
	float silver = pow(max(0.0, dot(-VIEW, LIGHT)), 5.0);
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * (wrap + 0.19 * silver) / PI;
}
