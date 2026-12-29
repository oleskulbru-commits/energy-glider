shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_never, specular_disabled;
#include "res://shaders/sand_scattering.gdshaderinc"

uniform vec2 drift;
uniform vec2 wind_dir;
uniform float window_x = 0.0;
uniform vec2 shore_distances = vec2(1000.0);
varying vec2 flow;
varying float weight;
varying flat float wall;

void vertex() {
	vec2 origin = INSTANCE_CUSTOM.xy;
	float seed = INSTANCE_CUSTOM.z;
	float layer = INSTANCE_CUSTOM.w;
	wall = step(0.0, layer);
	vec2 span = vec2(1160.0, 528.0);
	vec2 anchor = origin - vec2(window_x, 0.0);
	vec2 center = mod(anchor + drift * mix(0.25 + 0.35 * seed, 0.78, wall) + span * 0.5, span) - span * 0.5;
	vec2 side = vec2(-wind_dir.y, wind_dir.x);
	// Shared curl along a front, with the salt peeling off in thinner layers.
	float width = mix(42.0 + 54.0 * seed, 183.0 + 40.0 * seed, wall);
	float x = (UV.x - 0.5) * width;
	float h = 1.0 - UV.y;
	float curl = sin(0.075 * x + origin.y + dot(drift, vec2(0.018, 0.011)));
	float roll = sin(seed * TAU + x * 0.126 - dot(drift, vec2(0.052, 0.035)));
	vec2 curtain = side * x + wind_dir * (13.0 * (layer - 0.5) + 5.5 * curl + 2.1 * roll + h * 4.5);
	vec2 streamer = wind_dir * x + side * (x * 0.14 + 1.5 * roll + 0.5 * curl + h * 0.72);
	vec2 pos = center + mix(streamer, curtain, wall);
	float height = mix(1.15 + 0.65 * seed + roll * 0.29, 4.8 + curl + 1.4 * roll + 2.0 * seed, wall);
	VERTEX = vec3(pos.x, mix(-0.72, height, h), pos.y);
	// Fade before wrapping. Keep these low sheets inside the level lake bed.
	float edge = max(abs(center.x) / span.x, abs(center.y) / span.y);
	float basin = length(pos / vec2(615.0, 282.0));
	weight = (1.0 - smoothstep(0.38, 0.50, edge)) * (1.0 - smoothstep(0.72, 1.0, basin));
	// Near a short crossing, even one curtain may span the biome boundary.
	float shore = min(shore_distances.x - pos.x, shore_distances.y + pos.x);
	weight *= smoothstep(0.0, 180.0, shore);
	flow = vec2(x, VERTEX.y) + seed * vec2(71.0, 16.0);
	flow.x -= dot(drift, vec2(0.51, 0.32)) * mix(0.85, 0.25, wall);
	flow.y -= dot(drift, vec2(0.053, 0.012));
}

void fragment() {
	vec2 p = sand_flow_uv(flow);
	float swirl = sand_noise_at(p * vec2(0.009, 0.042));
	p.y += 1.85 * (swirl - 0.5);
	float body = sand_noise_at(p * vec2(0.022, 0.095));
	float strand = sand_noise_at(p * vec2(0.053, 0.48));
	float sheet = smoothstep(0.31, 0.73, 0.46 * swirl + 0.36 * body + 0.18 * strand);
	float taper = smoothstep(0.0, 0.22, min(UV.x, 1.0 - UV.x)) * smoothstep(0.0, 0.76, UV.y);
	float opacity = weight * taper * (0.036 + 0.36 * sheet) * mix(1.0, 0.81, wall);
	opacity *= soft_depth(SCREEN_UV, VERTEX.z, INV_PROJECTION_MATRIX, 0.82);
	NORMAL = sand_ambient_normal(VIEW_MATRIX);
	ALBEDO = mix(SALT_GRAIN, SALT_DUST, 0.46 + 0.54 * body);
	ALPHA = sand_opacity * opacity;
}

