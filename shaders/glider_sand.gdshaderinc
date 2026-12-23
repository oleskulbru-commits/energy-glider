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
uniform sampler2D damage_mask : hint_default_black, filter_nearest_mipmap, repeat_enable;
uniform float damage : hint_range(0.0, 1.0) = 0.0;

#ifdef SAIL_PANEL
uniform vec4 panel_uv;
uniform float panel_alpha;
#else
uniform bool fabric = false;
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
	if (damage > 0.0) {
		// Untiled UVs keep a single wound on the moving skin and folding sail.
		// R = coverage, G = surface detail, B = coverage * onset.
		vec3 mark = texture(damage_mask, UV).rgb;
		float onset = mark.b / max(mark.r, 0.001);
		float wear = mark.r * smoothstep(onset, onset + 0.09, damage);
#ifdef SAIL_PANEL
		// The dark, singed rim is denser than the translucent solar film.
		vec3 rim = mix(vec3(0.015, 0.009, 0.007), vec3(0.64, 0.24, 0.054), mark.g);
		ALBEDO = mix(ALBEDO, rim, wear);
		ALPHA = mix(ALPHA, 0.95, wear) * (1.0 - smoothstep(0.42, 0.78, mark.g * wear));
		METALLIC *= 1.0 - wear;
		ROUGHNESS = mix(ROUGHNESS, 0.90, wear);
#else
		if (fabric) {
			// Preserve the weave and shading of the sleeves under the stain.
			vec3 stain = vec3(0.18, 0.005, 0.008) * (0.35 + mark.g) * (0.32 + base.r);
			ALBEDO = mix(ALBEDO, stain, wear * 0.94);
			ROUGHNESS = mix(ROUGHNESS, 0.74, wear);
			METALLIC *= 1.0 - wear;
		} else {
			vec3 scar = mix(vec3(0.009, 0.006, 0.005), vec3(0.76, 0.71, 0.61), mark.g);
			ALBEDO = mix(ALBEDO, scar, wear);
			ROUGHNESS = mix(ROUGHNESS, 0.96 - 0.68 * mark.g, wear);
			METALLIC = mix(METALLIC, mark.g, wear);
		}
#endif
	}
}
