#include "glider_dust.gdshaderinc"
#include "sandstone_bounce.gdshaderinc"
#include "texel_density.gdshaderinc"

const float RIDER_TEXELS_PER_M = PROP_TEXELS_PER_M * 2.0;

// Keep the skin's nearest-mip sampling and packed glTF roughness/metalness.
uniform sampler2D base_map : source_color, filter_nearest_mipmap, repeat_enable;
uniform sampler2D orm_map : filter_nearest_mipmap, repeat_enable;
uniform sampler2D normal_map : hint_normal, filter_nearest_mipmap, repeat_enable;
#ifndef GOGGLE_FRAME
uniform vec2 surface_finish = vec2(1.0, 0.5); // Normal strength and specular response.
#endif
uniform sampler2D sand_mask : filter_nearest_mipmap, repeat_enable;
uniform float sand_mask_lod = 0.0;
uniform float coat_limit : hint_range(0.0, 1.0) = 1.0;
uniform sampler2D damage_mask : hint_default_black, filter_nearest_mipmap, repeat_enable;
uniform float damage : hint_range(0.0, 1.0) = 0.0;
uniform vec4 sandstone_bounce = vec4(0.0);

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
#ifdef GOGGLE_FRAME
	// The bevels share the rim's draw call. Their finish is packed in COLOR and UV2.
	if (COLOR.a > 0.5) {
		base.rgb = COLOR.rgb;
		rm = UV2.yx;
		NORMAL_MAP_DEPTH = 0.0;
		SPECULAR = 0.405;
	} else {
		frame_finish(frame_position, base.rgb, rm);
		NORMAL_MAP_DEPTH = 1.0;
		SPECULAR = 0.39;
	}
	if (portrait_finish) {
		portrait_frame(frame_mm, base.rgb, rm);
	}
#else
	vec2 finish = surface_finish;
#ifdef RIDER_HEAD
	// Keep the features under the same sand layer as the rest of the rider.
	head_finish(VERTEX, NORMAL, base.rgb, rm.x, finish);
#endif
	SPECULAR = finish.y;
#endif
#ifdef RIDER_WIND
	if (fabric) {
		base.rgb = sleeve_colour(UV2, base.rgb);
		vec3 facet = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
		if (dot(facet, NORMAL) < 0.0) {
			facet = -facet;
		}
		NORMAL = normalize(mix(NORMAL, facet, 0.228));
		SPECULAR += 0.2 * rm.y;
	}
#endif
#ifdef GLIDER_MAST
	mast_finish(fitting_position, base.rgb, rm, RIDER_TEXELS_PER_M);
#endif
#ifdef SAIL_PANEL
	// The film tiles four times. Its binding follows the whole sail in UV2.
	vec2 mm = (floor(UV2 * RIDER_TEXELS_PER_M) + 0.5) * (1000.0 / RIDER_TEXELS_PER_M);
	float seam = min(min(abs(mm.y - 1160.0), abs(mm.y - 1934.0)), abs(mm.y - 2684.0));
	float tape = step(min(abs(mm.x - 61.0), seam), 5.0);
	ALPHA = base.a * (panel_alpha + 0.036 + 0.045 * step(0.12, base.r) + 0.3 * tape);
	base.rgb = mix(base.rgb, vec3(0.70, 0.359, 0.074), 0.89 * tape);
#endif
	// Open surfaces stay mostly clear. Deep cavities fill first, then the
	// threshold spreads out to shallower, less occluded seams.
	float cavity = textureLod(sand_mask, UV, sand_mask_lod).r;
	float filling = smoothstep(1.0, 1.52, cavity + 0.90 * exposure);
	float coat = coat_limit * (0.36 * exposure * cavity + 0.63 * filling);

	ALBEDO = mix(base.rgb, settled_sand(), coat);
	METALLIC = rm.y * (1.0 - coat);
	ROUGHNESS = mix(rm.x, 0.95, coat);
	NORMAL_MAP = texture(normal_map, uv).rgb;
#ifndef GOGGLE_FRAME
	NORMAL_MAP_DEPTH = finish.x * (1.0 - 0.45 * coat);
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
	// Diffuse return on the finished skin. Use the broad faces of the moving
	// rig so the warmth stays on the underside as Eve banks and the camera turns.
	if (sandstone_bounce.r > 0.0) {
		vec3 n = mat3(INV_VIEW_MATRIX) * NORMAL;
		EMISSION = sandstone_return(n, ALBEDO, METALLIC, sandstone_bounce);
#ifdef SAIL_PANEL
		EMISSION *= 0.55;
#endif
	}
}
