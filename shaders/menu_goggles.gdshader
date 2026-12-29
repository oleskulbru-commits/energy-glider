shader_type spatial;
render_mode blend_add, unshaded, fog_disabled, depth_draw_never;

// A second reflection on the title's glass. The original instruments and
// their parallax are still drawn by the underlying lens material.
uniform sampler2D landscape : source_color, filter_linear, repeat_disable;
uniform vec2 projection_scale;
uniform float strength = 0.0;
varying vec3 coating_normal;

void vertex() {
	// Slightly flatter than the physical wraparound lens so the setting sun
	// appears above the reticle, with a continuous horizon across the bridge.
	vec2 slope = NORMAL.xy / NORMAL.z;
	slope.x -= 0.41 * sign(VERTEX.x);
	vec3 coating = vec3(slope * vec2(0.365, 0.214) - vec2(0.0, 0.077), 1.0);
	coating_normal = MODELVIEW_NORMAL_MATRIX * coating;
}

void fragment() {
	vec3 ray = mat3(INV_VIEW_MATRIX) * reflect(-VIEW, normalize(coating_normal));
	// The reflection camera looks west (-X), with -Z to its right.
	vec2 offset = -ray.zy * projection_scale / max(0.1, -ray.x);
	float coverage = 1.0 - smoothstep(0.39, 0.5, max(abs(offset.x), abs(offset.y)));
	vec3 sky = texture(landscape, 0.5 + offset).rgb;
	// Restore the bright solar disc lost in tone mapping, keeping the
	// surrounding sky dark enough to see the display through it.
	float sun = smoothstep(0.64, 0.99, min(sky.r, min(sky.g, sky.b)));
	ALBEDO = sky * (0.46 * sky + 3.1 * sun);
	ALPHA = strength * coverage * (1.0 - smoothstep(0.56, 1.0, UV.x));
}
