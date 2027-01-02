shader_type spatial;
render_mode blend_add, unshaded, cull_disabled, depth_draw_never, fog_disabled;
#include "res://shaders/test/canyons_sun_slits.gdshaderinc"

uniform sampler2D sand_noise : repeat_enable, filter_nearest_mipmap;
uniform int wisps_per_ray;

const float GRAIN_RADIUS = 14.0;

varying flat float amount;
varying flat vec2 offset;
varying flat float grain;

// A world-space field travels with the wind. Wrap only beyond the fade
// radius, so driving through it produces parallax without camera streaks.
vec3 grain_position(vec4 seed, vec3 eye) {
	float phase = seed.w * TAU + dot(drift, vec2(0.16, 0.19));
	vec2 xz = drift * (0.12 + 0.19 * seed.w);
	vec3 motion = vec3(xz.x, 0.0, xz.y) + vec3(0.24, 0.46, 0.33) * sin(phase + seed.xyz * TAU);
	float span = 2.0 * GRAIN_RADIUS;
	return eye + span * (fract(seed.xyz + (motion - eye) / span) - 0.5);
}

float grain_light(vec3 center, float dist) {
	float fade = smoothstep(1.2, 3.5, dist) * (1.0 - smoothstep(9.0, GRAIN_RADIUS, dist));
	vec2 projected = center.xz - sun_slope * center.y;
	float light = 0.0;
	for (int i = 0; i < shaft_count; i++) {
		light = max(light, shaft_light(center, projected, shafts[i]));
	}
	return fade * min(1.0, light * 0.74);
}

void vertex() {
	int grain_id = INSTANCE_ID - shaft_count * 3 * wisps_per_ray;
	grain = float(grain_id >= 0);
	vec3 center;
	vec2 quad;
	if (grain_id >= 0) {
		// Local indices stay stable when another opening enters the fog volume.
		vec4 seed = fract((float(grain_id) + 0.5) * vec4(0.618034, 0.414214, 0.732051, 0.645751));
		center = grain_position(seed, CAMERA_POSITION_WORLD);
		float dist = distance(CAMERA_POSITION_WORLD, center);
		// Cap the apparent size of flecks passing close to the lens.
		float size = min(0.040 + 0.073 * seed.w, 0.0098 * dist);
		quad = (UV - 0.5) * size;
		amount = grain_light(center, dist) * (0.41 + 0.53 * seed.w);
		offset = vec2(0.0);
	} else {
		int ray = INSTANCE_ID / wisps_per_ray;
		int side = ray % 3;
		vec4 shaft = shafts[ray / 3];
		vec4 seed = INSTANCE_CUSTOM;
		float y = seed.z * (reflected_light ? 176.0 : 275.0) + 4.0;
		float height = y - shaft.z;
		// Invert the fog's aperture transform at this wisp's altitude.
		vec2 slit = side == 1 ? FRINGE : (side == 2 ? GLINT : vec2(0.0));
		slit.x /= SLIT_WIDTH;
		slit.y += SLIT_SKEW * slit.x;
		vec2 middle = shaft.xy + sun_slope * y + slit / slit_scale(smoothstep(0.0, 125.0, height));

		// Only the sampling window follows the sun. Sand moves with the
		// wind in world space and fades out before wrapping at the edges.
		vec2 span = vec2(32.0, 13.0);
		vec2 q = fract(seed.xy + (drift * (0.44 + seed.w * 0.33) - middle) / span) - 0.5;
		vec2 xz = middle + q * span;
		center = vec3(xz.x, y, xz.y);
		float dist = distance(CAMERA_POSITION_WORLD, center);
		float fade = smoothstep(15.0, 45.0, dist) * (1.0 - smoothstep(175.0, 260.0, dist));
		float base = side == 1 ? 37.0 : (side == 2 ? 24.0 : 5.0);
		amount = fade * shaft.w * smoothstep(0.0, base, height);
		amount *= reflected_light ? shelf_fade(y) : 0.64;
		amount *= (side == 0 ? 1.0 : 0.61) * max(0.0, 1.0 - 4.0 * dot(q, q));
		offset = seed.xy + drift * vec2(0.0009, -0.0012);
		quad = (UV - 0.5) * vec2(14.0, 5.2) * (0.7 + 0.7 * seed.w);
		quad.y += (seed.w - 0.5) * 0.49 * quad.x;
	}
	quad *= float(amount > 0.0);
	VERTEX = center - MODEL_MATRIX[3].xyz + mat3(INV_VIEW_MATRIX) * vec3(quad, 0.0);
}

void fragment() {
	vec2 uv = UV - 0.5;
	float edge = max(0.0, 1.0 - 4.0 * dot(uv, uv));
	if (grain > 0.5) {
		ALBEDO = vec3(1.0, 0.65, 0.31);
		ALPHA = amount * edge * edge;
	} else {
		float curl = textureLod(sand_noise, offset + uv * vec2(0.29, 0.36), 0.0).r;
		float sand = textureLod(sand_noise, offset.yx + uv * vec2(0.68, 0.78) + 0.07 * curl, 1.0).r;
		float patch = smoothstep(0.31, 0.76, curl * 0.72 + sand * 0.28);
		ALBEDO = scattered_light;
		ALPHA = SHAFT_INTENSITY * 0.11 * amount * edge * edge * patch * (0.72 + 0.68 * sand);
	}
}
