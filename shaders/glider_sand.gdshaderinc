// Keep the skin's nearest-mip sampling and packed glTF roughness/metalness.
uniform sampler2D base_map : source_color, filter_nearest_mipmap, repeat_enable;
uniform sampler2D orm_map : filter_nearest_mipmap, repeat_enable;
uniform sampler2D normal_map : hint_normal, filter_nearest_mipmap, repeat_enable;
uniform sampler2D sand_mask : filter_nearest_mipmap, repeat_enable;
uniform float sand_mask_lod = 0.0;
uniform sampler2D sand_texture : source_color, filter_nearest_mipmap;
uniform vec4 sand_tint : source_color;
uniform float exposure : hint_range(0.0, 1.0) = 0.0;
uniform float coat_limit : hint_range(0.0, 1.0) = 1.0;

#ifdef SAIL_PANEL
uniform vec4 panel_uv;
uniform float panel_alpha;
#endif

void fragment() {
	vec2 uv = UV;
#ifdef SAIL_PANEL
	// Only the solar cells tile. The dust follows the whole folding panel.
	uv = UV * panel_uv.xy + panel_uv.zw;
#endif
	vec4 base = texture(base_map, uv);
	vec2 rm = texture(orm_map, uv).gb;
	vec3 detail = texture(normal_map, uv).rgb;
	// Open surfaces stay mostly clear. Deep cavities fill first, then the
	// threshold spreads out to shallower, less occluded seams.
	float cavity = textureLod(sand_mask, UV, sand_mask_lod).r;
	float filling = smoothstep(1.0, 1.52, cavity + 0.90 * exposure);
	float coat = coat_limit * (0.36 * exposure * cavity + 0.63 * filling);
	// The same albedo and tint as the ground. Its last mip gives the average
	// grain colour without projecting dune-scale ripples onto the suit.
	vec3 powder = sand_tint.rgb * textureLod(sand_texture, vec2(0.5), 8.0).rgb;

	ALBEDO = mix(base.rgb, powder, coat);
	METALLIC = rm.y * (1.0 - coat);
	ROUGHNESS = mix(rm.x, 0.95, coat);
	NORMAL_MAP = detail;
	NORMAL_MAP_DEPTH = 1.0 - 0.45 * coat;
#ifdef SAIL_PANEL
	ALPHA = base.a * panel_alpha;
#endif
}
