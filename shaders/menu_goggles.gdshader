shader_type spatial;
render_mode unshaded, fog_disabled;

#define MENU_GOGGLES
#include "goggle_display.gdshaderinc"

// Only the captured landscape supplies the portrait's mirror image.
uniform sampler2D landscape : source_color, filter_linear, repeat_disable;
uniform vec2 projection_scale;
uniform float strength = 0.0;

void fragment() {
	vec3 ray = mat3(INV_VIEW_MATRIX) * reflect(-VIEW, normalize(coating_normal));
	// The reflection camera looks west (-X), with -Z to its right.
	vec2 offset = -ray.zy * projection_scale / max(0.1, -ray.x);
	float coverage = 1.0 - smoothstep(0.39, 0.5, max(abs(offset.x), abs(offset.y)));
	vec3 sky = texture(landscape, 0.5 + offset).rgb;
	// Restore the bright solar disc lost in tone mapping, keeping the
	// surrounding sky dark enough to see the display through it.
	float sun = smoothstep(0.64, 0.99, min(sky.r, min(sky.g, sky.b)));
	vec3 mirror = sky * (0.46 * sky + 3.1 * sun);
	float mask = strength * coverage * (1.0 - smoothstep(0.56, 1.0, UV.x));
	ALBEDO = mirror * mask + display_colour(UV.x);
}
