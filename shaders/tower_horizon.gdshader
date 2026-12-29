shader_type spatial;
render_mode unshaded, fog_disabled, depth_draw_never;

#include "res://shaders/mars_dust.gdshaderinc"

uniform vec4 horizon_color : source_color;
uniform float fog_density;

void fragment() {
	// The original steel and windows already receive ordinary distance fog.
	// Use the same blue scattering as the sky, without the solar disc.
	vec3 ray = mat3(INV_VIEW_MATRIX) * -VIEW;
	vec3 offset = ray - dust_sun.xyz;
	float scatter = mars_scatter(ray);
	float d = length(VERTEX);
	vec3 rim = horizon_color.rgb * smoothstep(1400.0, 3200.0, d);
	vec3 air = mars_sun_haze(rim, scatter, dot(offset, offset), MARS_LOW_SUN * dust_sun.w);

	// Start at zero across the 650 m model change and its 20 m margin.
	// A shorter column of dust scatters less light than the open horizon.
	float path = max(d - 670.0, 0.0);
	ALBEDO = air * (1.0 - exp(-0.65 * fog_density * d));
	ALPHA = smoothstep(0.0, 1.0, scatter) * (1.0 - exp(-fog_density * path));
}
