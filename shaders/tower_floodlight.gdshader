shader_type spatial;
render_mode unshaded, blend_add, cull_front, depth_draw_never, depth_test_disabled, fog_disabled;

// The back faces of the tapered volume bound the work to the lamp's footprint.
// Integrate only the dust between the eye and solid geometry (including dunes).
uniform sampler2D depth_tex : hint_depth_texture, repeat_disable, filter_nearest;
uniform vec3 light_tint : source_color = vec3(1.0, 0.81, 0.52);
varying vec3 eye;
varying vec3 exit_point;

void vertex() {
	// Lamp is at the top of the 30 m mesh, shining along local -Y.
	vec3 lamp = vec3(0.0, 15.0, 0.0);
	eye = inverse(MODELVIEW_MATRIX)[3].xyz - lamp;
	exit_point = VERTEX - lamp;
}

void fragment() {
	float depth = textureLod(depth_tex, SCREEN_UV, 0.0).r;
	vec4 hit = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	vec3 ray = exit_point - eye;
	float far_t = length(ray);
	vec3 dir = ray / far_t;
	float start = max(0.0, far_t - 40.0);
	float end = min(far_t, length(hit.xyz) / max(hit.w, 1e-6));
	if (start >= end) {
		discard;
	}

	float step_m = (end - start) / 12.0;
	vec3 point = eye + dir * (start + 0.5 * step_m);
	float dust = 0.0;
	for (int i = 0; i < 12; i++) {
		float d = max(0.0, -point.y);
		float radius = 0.9 + 0.46 * d;
		float falloff = max(0.0, 1.0 - dot(point.xz, point.xz) / (radius * radius));
		float fade = smoothstep(0.0, 1.0, d) * (1.0 - smoothstep(12.0, 30.0, d));
		dust += falloff * falloff * fade / (1.0 + 0.12 * d);
		point += dir * step_m;
	}
	ALBEDO = light_tint * (dust * step_m * 0.035);
	ALPHA = 1.0 - smoothstep(155.0, 220.0, length(eye));
}
