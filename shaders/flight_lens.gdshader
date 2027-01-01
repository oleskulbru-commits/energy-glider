shader_type canvas_item;
render_mode unshaded, blend_disabled;

uniform sampler2D scene : hint_screen_texture, filter_linear, repeat_disable;
#include "res://shaders/taa_sharpen.gdshaderinc"
#include "res://shaders/flight_blur.gdshaderinc"

uniform sampler2D lens_mask : filter_linear, repeat_enable;
uniform bool sharpen;
uniform bool title_lens;
uniform bool aiming;
uniform float intensity = 1.0;
uniform vec4 key_light; // screen XY, energy, disc sample radius in screen heights
uniform vec4 marker;
uniform vec4 burst; // screen XY, energy, age
uniform vec4 burst_color;
uniform bool pickup;
uniform vec4 motion; // speed, separation, landing, motion allowed
uniform vec4 atmosphere; // headlight level, wetness, soot, night
uniform vec4 film;
uniform vec3 conditions; // local grit, ash and canyon sunlight
uniform vec3 drift;

varying flat vec3 visibility;
varying flat vec2 aspect;
varying flat vec2 lens_grid;

float bright(vec2 uv) {
	vec3 c = textureLod(scene, uv, 0.0).rgb;
	return dot(c, vec3(0.40, 0.47, 0.13));
}

float red_lamp(vec2 uv) {
	vec3 c = textureLod(scene, uv, 0.0).rgb;
	return c.r - max(c.g, c.b);
}

void vertex() {
	// Resolve visibility on the four corners of the screen quad, never per pixel.
	// Sampling the actual image catches ridges, overhangs, towers and passing enemies.
	vec2 size = vec2(textureSize(scene, 0));
	aspect = vec2(size.x / size.y, 1.0);
	// 640 x 360 at 16:9. Keep the same square cells on wider displays.
	lens_grid = round(aspect * min(360.0, size.y));
	visibility = vec3(0.0);
	if (key_light.z > 0.0) {
		vec2 p = key_light.xy;
		vec2 r = key_light.w / aspect;
		float level = (bright(p) * 2.0 + bright(p + vec2(r.x, 0.0)) + bright(p - vec2(r.x, 0.0))
				+ bright(p + vec2(0.0, r.y)) + bright(p - vec2(0.0, r.y))) / 6.0;
		vec2 threshold = mix(vec2(0.69, 0.96), vec2(0.24, 0.73), atmosphere.w);
		visibility.x = key_light.z * smoothstep(threshold.x, threshold.y, level);
	}
	if (marker.z > 0.0) {
		// Sample the lamp itself to follow the real blink, including distance fade.
		vec2 p = marker.xy;
		vec2 px = 1.0 / size;
		float lamp = max(red_lamp(p), max(red_lamp(p + vec2(px.x, 0.0)), red_lamp(p - vec2(px.x, 0.0))));
		lamp = max(lamp, max(red_lamp(p + vec2(0.0, px.y)), red_lamp(p - vec2(0.0, px.y))));
		visibility.y = marker.z * smoothstep(0.16, 0.74, lamp);
	}
	if (burst.z > 0.0) {
		visibility.z = burst.z * (pickup ? 1.0 : smoothstep(0.18, 0.67, bright(burst.xy)));
	}
}

// A narrow horizontal diffraction streak and a compact, softer halo.
float streak(vec2 p, float width) {
	vec2 d = p * width;
	// Even the smallest lamp should span a cell when it moves between rows.
	float blade = 1.0 / (1.0 + 76.0 * d.x * d.x + 70000.0 * p.y * p.y);
	float halo = 1.0 / (1.0 + dot(d, d) * 380.0);
	return 0.27 * blade * blade + 0.12 * halo;
}

// The title has room for a longer streak and reflections of the aperture.
// Their centers travel with the sun as the camera swings around the rider.
float aperture(vec2 p) {
	vec2 a = abs(p);
	float radius = max(a.y, dot(a, vec2(0.8660254, 0.5)));
	return (1.0 - smoothstep(0.84, 1.0, radius)) * (0.48 + radius * radius);
}

vec3 sunset_glints(vec2 pos, vec2 origin, vec2 d) {
	vec3 gold = vec3(1.0, 0.79, 0.46);
	float beam = 1.0 / (1.0 + 20.0 * d.x * d.x + 97000.0 * d.y * d.y);
	float spoke = abs(abs(d.x) * 0.8660254 - abs(d.y) * 0.5);
	float rays = 1.0 / (1.0 + 360.0 * dot(d, d) + 62000.0 * spoke * spoke);
	vec3 light = vec3(1.0, 0.94, 0.81) * (0.63 * beam * beam + 0.46 * rays * rays);
	light += gold * (0.16 * aperture((pos + origin * 0.42) * 46.0)
			+ 0.067 * aperture((pos + origin * 1.42) * 14.0));
	light += vec3(0.63, 0.87, 1.0) * 0.21 * aperture((pos + origin * 0.56) * 114.0);
	return light;
}

void fragment() {
	// Only the light, grime and displacement field use the coarse grid.
	// Read the underlying scene at native resolution with subpixel offsets.
	vec2 lens_uv = (floor(SCREEN_UV * lens_grid) + 0.5) / lens_grid;
	vec2 p = lens_uv - 0.5;
	vec2 pos = p * aspect;
	vec2 r = p * p * 4.0;
	float rim = smoothstep(0.13, 1.0, r.x + r.y - r.x * r.y);
	float move = motion.w * intensity * rim;
	vec2 uv = SCREEN_UV - p * (0.0065 * motion.x + 0.0075 * motion.z) * move;
	vec2 impact = (lens_uv - burst.xy) * aspect;
	if (visibility.z > 0.0 && move > 0.0) {
		float wave = length(impact) - burst.w * (pickup ? 0.87 : 1.36);
		float impulse = 1.0 - smoothstep(0.0, 0.24, abs(wave));
		uv += (lens_uv - burst.xy) * impulse * move * visibility.z * (pickup ? 0.047 : -0.04);
	}
	vec3 rgb = textureLod(scene, uv, 0.0).rgb;
	if (sharpen) {
		rgb = sharpen_scene(uv, SCREEN_PIXEL_SIZE, rgb);
	}
	rgb = blur_flight(uv, SCREEN_PIXEL_SIZE, rgb);
	if (motion.y * move > 0.0) {
		vec2 shift = p * 0.0016 * motion.y * move;
		rgb.r = mix(rgb.r, textureLod(scene, uv + shift, 0.0).r, 0.32);
		rgb.b = mix(rgb.b, textureLod(scene, uv - shift, 0.0).b, 0.32);
	}

	vec3 light = vec3(0.0);
	vec3 reflection = vec3(0.0);
	vec3 warm = mix(vec3(1.0, 0.81, 0.56), vec3(1.0, 0.59, 0.24), atmosphere.w);
	if (visibility.x > 0.0) {
		vec2 origin = (key_light.xy - 0.5) * aspect;
		vec2 d = pos - origin;
		float distance2 = dot(d, d);
		float scatter = 1.0 / (1.0 + distance2 * 4.0);
		light += visibility.x * warm * (streak(d, 1.0 + atmosphere.w) + 0.099 * scatter);
		reflection += visibility.x * warm * (0.27 + 1.65 * scatter);
		// Two faint internal reflections along the optical axis, with a brighter lip.
		vec2 g = pos + origin * 0.68;
		float edge = dot(g, g);
		float ghost = (1.0 - smoothstep(0.008, 0.011, edge)) * (0.022 + 2.9 * edge);
		g = pos + origin * 1.16;
		light += visibility.x * (vec3(0.51, 0.77, 0.81) * ghost
				+ warm * 0.048 * (1.0 - smoothstep(0.0003, 0.0011, dot(g, g))));
		if (title_lens) {
			light += visibility.x * sunset_glints(pos, origin, d);
		}
	}
	if (visibility.y > 0.0) {
		vec2 d = (lens_uv - marker.xy) * aspect;
		vec3 red = visibility.y * vec3(1.0, 0.13, 0.055);
		light += red * streak(d, 2.1);
		reflection += red / (1.0 + 7.0 * dot(d, d));
	}
	if (visibility.z > 0.0) {
		vec3 color = burst_color.rgb * visibility.z;
		float glare = 1.0 / (1.0 + 7.0 * dot(impact, impact));
		light += color * (streak(impact, 1.25) + 0.14 * glare);
		reflection += color * (0.35 + 2.3 * glare);
	}

	vec2 glass_uv = pos * vec2(0.5625, 1.0) + 0.5;
	vec4 mask = textureLod(lens_mask, glass_uv, 0.0);
	// The headlight return stays low in the frame. Sun glints can catch brine instead.
	float bottom = smoothstep(0.1, 0.53, pos.y);
	reflection += vec3(0.26, 0.59, 1.0) * atmosphere.x * bottom * 0.72;
	reflection += vec3(0.85, 0.67, 0.45) * conditions.z * (0.65 - pos.y);
	float brine = atmosphere.y;
	float water = brine * bottom * smoothstep(0.6, 0.94, max(rgb.b, rgb.r));
	light += water * vec3(0.12, 0.125, 0.13) * (1.0 - atmosphere.x);
	float load = dot(film, vec4(1.0));
	float grit = dot(film, vec4(1.0, 1.15, 0.65, 0.77));
	float grain = mask.r * (0.59 * grit + film.y * mask.r * 0.26);
	if (drift.z > 0.001) {
		grain += textureLod(lens_mask, glass_uv - drift.xy, 0.0).r * drift.z * 0.23;
	}
	vec3 tint = vec3(1.0, 0.79, 0.55) + film.y * vec3(0.0, -0.36, -0.33)
			+ film.z * vec3(0.0, 0.18, 0.53) - film.w * vec3(0.51, 0.24, 0.02);
	float drops = mask.b * (brine * 0.82 + film.z * 0.54);
	vec3 residue = grain * tint + vec3(0.78, 0.9, 1.0) * drops
			+ mask.g * (0.095 + 0.34 * load) + mask.a * 0.14 * load;
	float soot = mask.a * (0.34 * atmosphere.z + 0.14 * film.w + 0.08 * conditions.y * load);
	float shadow = soot + grain * (0.13 + 0.16 * conditions.x) + drops * 0.18;
	float gain = intensity * (aiming ? 0.28 : 1.0);
	float shade = rim * (shadow + atmosphere.x * rim * 0.067);
	vec3 scatter = residue * (reflection + vec3(0.08 + water)) * rim;
	// Limit additive glare in highlights and keep the sight line clear.
	vec3 optics = light * (0.55 + 0.45 * rim) + scatter;
	rgb = rgb * (1.0 - min(shade * gain, 0.44)) + optics * (1.0 - rgb) * gain;
	COLOR = vec4(rgb, 1.0);
}
