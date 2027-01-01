shader_type spatial;
render_mode cull_disabled;

#include "../sandstone_bounce.gdshaderinc"

// The mirror looks up through the bed. Clip the animated shell as it
// emerges so buried bodies can't appear upside down ahead of the dust.
uniform sampler2D base_map : source_color, filter_nearest_mipmap, repeat_enable;
uniform float brine_level;
instance uniform vec4 sandstone_bounce = vec4(0.0);
varying float height_above_brine;

void vertex() {
	height_above_brine = (MODEL_MATRIX * vec4(VERTEX, 1.0)).y - brine_level;
}

void fragment() {
	if (height_above_brine < 0.0) {
		discard;
	}
	// The ripples break up fine specular detail. Keep just the shell
	// colour, geometric normal and the live bounce from the salt.
	ALBEDO = texture(base_map, UV).rgb;
	ROUGHNESS = 0.82;
	EMISSION = sandstone_return(mat3(INV_VIEW_MATRIX) * NORMAL, ALBEDO, 0.0, sandstone_bounce);
}
