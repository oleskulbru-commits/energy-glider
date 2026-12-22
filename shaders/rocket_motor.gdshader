shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, skip_vertex_transform;
#include "res://shaders/vfx_pixels.gdshaderinc"
#include "res://shaders/vfx_intensity.gdshaderinc"
uniform sampler2D background : hint_screen_texture, repeat_disable, filter_nearest;
uniform vec3 flame_color = vec3(3.6, 0.69, 0.075);
uniform vec3 core_color = vec3(4.0, 3.4, 2.5);
uniform vec3 edge_color = vec3(0.34, 0.065, 0.01);
instance uniform float boost = 0.0;
varying vec2 jet;

void vertex() {
	vec3 eye = MODELVIEW_MATRIX[3].xyz;
	vec3 axis = normalize(MODELVIEW_MATRIX[2].xyz);
	vec3 side = cross(axis, normalize(-eye));
	float across = length(side);
	side = across > 0.001 ? side / across : vec3(1.0, 0.0, 0.0);
	// Keep a visible aperture when looking directly up the exhaust.
	vec3 tail = mix(normalize(cross(side, axis)), axis, smoothstep(0.0, 0.24, across));
	jet = vec2(UV.x * 2.0 - 1.0, UV.y * 1.14 - 0.09);
	float burn = 1.64 + 0.74 * boost + 0.09 * sin(TIME * 113.0);
	VERTEX = eye + side * jet.x * 0.38 + tail * jet.y * burn;
}

void fragment() {
	vec2 cell = vfx_offset(jet, vec2(0.38, 1.64 + 0.74 * boost), VFX_SOFT_TEXELS_PER_M);
	float s = cell.y;
	float t = TIME * 44.0;
	float wave = sin(23.0 * s - t) + 0.48 * sin(57.0 * s - 1.47 * t);
	// Start inside the nozzle, then let the jet flare past the fins.
	float throat = mix(0.42, 1.0, smoothstep(0.0, 0.26, s));
	float r = abs(cell.x + wave * s * 0.075) / throat;
	float taper = max(0.0, 1.0 - s);
	float cells = 0.76 + 0.24 * sin(32.0 * s + wave * 0.6);
	float width = max(0.025, 0.33 * taper * cells + 0.04 * wave * s);
	float tail = smoothstep(-0.035, 0.025, s) * (1.0 - smoothstep(0.56 + 0.055 * wave, 1.0, s));
	float flame = (1.0 - smoothstep(0.2 * width, width * 1.5, r)) * tail;
	float hot = (1.0 - smoothstep(0.0, width * 0.84, r)) * (1.0 - smoothstep(0.03, 0.62, s)) * tail;
	vec2 port = jet * vec2(10.0, 32.0);
	float aperture = exp(-dot(port, port));
	float heat = (1.0 - smoothstep(0.14, 0.88, abs(jet.x + wave * s * 0.075) / throat)) * tail;
	vec2 warp = vec2(wave, sin(30.0 * s + jet.x * 5.0 - t)) * heat * 1.6 / VIEWPORT_SIZE;
	vec3 scene = textureLod(background, SCREEN_UV + warp, 0.0).rgb;
	vec3 fire = flame_color * flame + core_color * (hot + aperture);
	ALBEDO = scene + (fire + heat * edge_color) * mix(VFX_TRAIL, VFX_PEAK, boost);
	ALPHA = smoothstep(0.6, 2.1, -VERTEX.z) * max(heat, max(flame, aperture));
}
