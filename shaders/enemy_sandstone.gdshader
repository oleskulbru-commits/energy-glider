shader_type spatial;
render_mode cull_disabled;

#include "sandstone_bounce.gdshaderinc"

// Reuse the opaque enemy finishes' original UVs and packed glTF channels.
uniform sampler2D base_map : source_color, filter_nearest_mipmap, repeat_enable;
uniform sampler2D orm_map : filter_nearest_mipmap, repeat_enable;
uniform sampler2D normal_map : hint_normal, filter_nearest_mipmap, repeat_enable;
instance uniform vec4 sandstone_bounce = vec4(0.0);

void fragment() {
	ALBEDO = texture(base_map, UV).rgb;
	vec2 rm = texture(orm_map, UV).gb;
	ROUGHNESS = rm.x;
	METALLIC = rm.y;
	NORMAL_MAP = texture(normal_map, UV).rgb;
	EMISSION = sandstone_return(mat3(INV_VIEW_MATRIX) * NORMAL, ALBEDO, METALLIC, sandstone_bounce);
}
