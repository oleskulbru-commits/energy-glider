shader_type spatial;
render_mode unshaded, blend_add, cull_front, depth_draw_never, depth_test_disabled, fog_disabled;

uniform sampler2D depth_tex : hint_depth_texture, repeat_disable, filter_nearest;
varying vec3 eye;
varying vec3 exit_point;

void vertex() {
	eye = inverse(MODELVIEW_MATRIX)[3].xyz;
	exit_point = VERTEX;
}

void fragment() {
	float depth = textureLod(depth_tex, SCREEN_UV, 0.0).r;
	vec4 hit = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	vec3 dir = normalize(exit_point - eye);
	float scene_t = length(hit.xyz) / max(hit.w, 1e-6);
	float end = min(length(exit_point - eye), scene_t);

	// The halo is symmetric about the tower and stops at foreground geometry.
	vec3 halo = eye + dir * clamp(-dot(eye, dir), 0.0, end);
	float h2 = dot(halo.xz, halo.xz);
	float v2 = halo.y * halo.y;
	// Broaden and brighten the halo as the windows shrink to a few pixels.
	float distance_m = length(eye);
	float distant = smoothstep(150.0, 750.0, distance_m);
	float glow = 0.065 * exp2(-(h2 / 100.0 + v2 / 38.0) * mix(1.0, 0.82, distant));
	float core = 0.10 * exp2(-h2 / 80.0 - v2 / 7.5);

	// The glazed wall flares out from 8.52 to 9.51 m. Light its interior,
	// leaving the projecting steel uprights and railings in silhouette.
	vec3 surface = eye + dir * scene_t;
	float glass = 1.0 - smoothstep(8.97, 9.06, length(surface.xz) - 0.214 * surface.y);
	glass *= 1.0 - smoothstep(1.9, 2.3, abs(surface.y));
	ALBEDO = vec3(1.0, 0.47, 0.14) * glow + vec3(1.0, 0.59, 0.23) * (core + 0.22 * glass);
	ALBEDO *= mix(1.0, 1.55, distant);
	ALPHA = 1.0 - smoothstep(750.0, 2850.0, distance_m);
}
