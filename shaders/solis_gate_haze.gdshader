shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, fog_disabled;

// A thin sunlit layer of dust just inside the west gate.
uniform sampler2D depth_tex : hint_depth_texture, repeat_disable, filter_nearest;
instance uniform vec3 daylight = vec3(0.0);
varying float opacity;

void vertex() {
	float distance_in_bay = dot(CAMERA_POSITION_WORLD - NODE_POSITION_WORLD, MODEL_MATRIX[2].xyz);
	opacity = smoothstep(3.8, 9.2, distance_in_bay);
	// Drop the quad before it could cover the camera on the way out.
	VERTEX *= step(3.8, distance_in_bay);
}

void fragment() {
	// Fade against the frame and the glider as it passes through the dust.
	float depth = textureLod(depth_tex, SCREEN_UV, 0.0).r;
	vec4 hit = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	float thickness = smoothstep(0.0, 2.2, VERTEX.z - hit.z / max(hit.w, 1e-6));
	vec2 p = abs(UV * 2.0 - 1.0);
	float falloff = (1.0 - smoothstep(0.4, 1.0, p.x)) * (1.0 - smoothstep(0.15, 1.0, p.y));
	ALBEDO = daylight;
	ALPHA = opacity * thickness * falloff;
}
