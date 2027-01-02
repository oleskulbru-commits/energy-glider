shader_type spatial;
render_mode cull_disabled;

#define RIDER_WIND
uniform sampler2D sleeve_ink : source_color, filter_nearest_mipmap, repeat_disable;

// Both sleeves wrap the central 16 texels of a padded 32x32 transfer in UV2.
// Keep the low mips from tinting the rest of the jacket at a distance.
vec3 sleeve_colour(vec2 uv, vec3 base) {
	vec2 bounds = step(abs(uv - 0.5), vec2(0.25));
	vec4 dye = texture(sleeve_ink, uv);
	vec3 ink = dye.rgb * (0.73 + 0.64 * clamp(base.g, 0.0, 0.54));
	return mix(base, ink, bounds.x * bounds.y * dye.a * 0.926);
}

// Same surface pass as the rest of the glider, including dust and suit damage.
#include "glider_sand.gdshaderinc"
#include "rider_motion.gdshaderinc"

void vertex() {
	VERTEX += rider_offset(VERTEX_ID, mat3(MODEL_MATRIX), fabric);
}
