shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, skip_vertex_transform, fog_disabled;

uniform sampler2D scene : hint_screen_texture, repeat_disable, filter_nearest;
uniform sampler2D depth_tex : hint_depth_texture, repeat_disable, filter_nearest;
uniform sampler2D turbulence : repeat_enable, filter_nearest;
uniform vec4 air; // accumulated wind in XZ, local seconds, heat
instance uniform float shimmer_scale = 1.0;

varying vec3 ray;

void vertex() {
	// Solve the two edges of the horizon band in view space. Camera pitch,
	// roll and zoom move the strip with the dunes. Near objects depth-test out.
	vec3 up = VIEW_MATRIX[1].xyz;
	float x = (UV.x * 2.0 - 1.0) / PROJECTION_MATRIX[0][0];
	float elevation = mix(-0.095, 0.075, UV.y);
	float y = (elevation + up.z - x * up.x) / max(up.y, 0.01);
	vec3 view_ray = vec3(x, y, -1.0);
	ray = mat3(INV_VIEW_MATRIX) * view_ray;
	VERTEX = view_ray * 32.0;
}

float distance_at(vec2 uv, mat4 inv_proj) {
	float z = textureLod(depth_tex, uv, 0.0).r;
	#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
		z = z * 2.0 - 1.0;
	#endif
	vec4 view = inv_proj * vec4(0.0, 0.0, z, 1.0);
	return -view.z / view.w;
}

void fragment() {
	float d = distance_at(SCREEN_UV, INV_PROJECTION_MATRIX);
	float focal = 0.5 * VIEWPORT_SIZE.y * abs(PROJECTION_MATRIX[1][1]);
	// A shallow stretch of ground covers many metres in one screen row.
	// Reject vertical faces and abrupt depth jumps at silhouette edges.
	float slope = abs(dFdy(d)) / max(d, 1.0);
	float ground = smoothstep(3.0, 10.0, slope * focal) * (1.0 - smoothstep(0.08, 0.25, slope));
	ground *= smoothstep(36.0, 92.0, d) * (1.0 - smoothstep(490.0, 980.0, d));
	float h = ray.y;
	float ridge = smoothstep(90.0, 235.0, d) * (1.0 - smoothstep(0.016, 0.067, abs(h - 0.007)));
	ground *= 1.0 - smoothstep(0.025, 0.074, abs(h + 0.020));
	if (max(ridge, ground) < 0.001) {
		discard;
	}

	// The broad shimmer follows the viewing direction. The faster pockets
	// sit on the ground in world space and move across the flats with the wind.
	vec2 bearing = normalize(ray.xz);
	vec2 field = CAMERA_POSITION_WORLD.xz - air.xy;
	float patches = textureLod(turbulence, (field + ray.xz * min(d, 300.0)) * 0.0025, 0.0).r;
	float pockets = ground * smoothstep(0.36, 0.68, patches);
	vec2 drift = bearing * 2.1 + field * 0.003;
	float wave = textureLod(turbulence, drift + vec2(0.35, 1.0) * (h * 5.5 - air.z * 0.08), 0.0).r;
	float curl = textureLod(turbulence, drift * 1.6 + vec2(1.0, -0.32) * (h * 14.0 - air.z * 0.17), 0.0).r;
	float lift = mix(wave - 0.5, curl - 0.5, 0.15 + 0.55 * pockets);
	vec2 ripple = clamp(vec2(curl - 0.5, lift) * 4.0, vec2(-1.0), vec2(1.0));
	float strength = max(ridge * (0.55 + 0.4 * patches), pockets);
	vec2 shift = round(ripple * vec2(0.8, 1.65) * max(1.0, VIEWPORT_SIZE.y / 1080.0) * shimmer_scale);
	float glint = pockets * smoothstep(0.48, 0.73, curl) * (1.0 - smoothstep(0.014, 0.040, abs(h)));
	if (glint <= 0.01 && shift == vec2(0.0)) {
		discard;
	}
	vec2 sample_uv = SCREEN_UV + shift / VIEWPORT_SIZE;
	// Do not pull a nearby silhouette into the air beside it.
	if (distance_at(sample_uv, INV_PROJECTION_MATRIX) < 32.0) {
		discard;
	}
	vec3 color = textureLod(scene, sample_uv, 0.0).rgb;

	// Short, broken reflections of clear sky. Avoid reflecting towers, the
	// rider or the HDR sun into a bright continuous strip across the ground.
	if (glint > 0.01) {
		float sky_offset = 0.090 - 2.0 * h + 0.018 * wave;
		vec2 reflected = SCREEN_UV - vec2(0.0, sky_offset * focal / VIEWPORT_SIZE.y);
		if (reflected.y > 0.0 && textureLod(depth_tex, reflected, 0.0).r == 0.0) {
			vec3 sky = min(textureLod(scene, reflected, 0.0).rgb, vec3(1.25));
			color = mix(color, sky * vec3(1.0, 0.91, 0.84), glint * 0.085);
		}
	}
	ALBEDO = color;
	ALPHA = strength * air.w;
}
