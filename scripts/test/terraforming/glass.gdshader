shader_type spatial;
render_mode cull_disabled, depth_prepass_alpha;

#include "res://scripts/test/terraforming/surface.gdshaderinc"
#include "res://scripts/test/terraforming/indirect.gdshaderinc"
uniform sampler2D dirt : repeat_enable, filter_nearest_mipmap;
uniform float age = 0.0;
varying vec3 p;
varying vec3 facing;

void vertex() {
	probe_position = remnant_position(VERTEX);
	p = VERTEX;
	facing = NORMAL;
}

void fragment() {
	if (!FRONT_FACING) NORMAL = -NORMAL;
	vec3 weights = vec3(UV, 1.0 - UV.x - UV.y);
	float side = min(weights.x, min(weights.y, weights.z));
	vec2 st = UV2 * (PROP_TEXELS_PER_M / vec2(textureSize(dirt, 0)));
	float dust = texture(dirt,st).r;
	float film = 1.0-smoothstep(0.0,0.15,side);
	float runoff = texture(dirt, st * vec2(1.0,0.13)).r;
	float flecks = smoothstep(0.59,0.76,dust + film * 0.14);
	NORMAL = mapped_normal(NORMAL, VERTEX, UV2, (vec2(runoff,dust)-0.5)*(0.045 + film*0.23));
	float fresnel = pow(1.0-clamp(dot(VIEW,NORMAL),0.0,1.0), 2.8);
	float rim = smoothstep(0.0,0.013,side);
	vec3 glaze = pow(COLOR.rgb,vec3(2.2)) * (0.67+0.48*dust);
	ALBEDO = mix(glaze, vec3(0.47,0.29,0.17), film*(0.19*dust+0.22*runoff) + 0.19*flecks);
	float sediment = age * (1.0 - smoothstep(0.3, 10.5, p.y)) * (0.24 + dust);
	ALBEDO = mix(ALBEDO, vec3(0.34, 0.175, 0.11), sediment);
	ALBEDO *= 0.46+rim*0.54;
	ROUGHNESS = 0.16 + 0.25 * sediment + dust * 0.19 + film * 0.23 + flecks * 0.1;
	METALLIC = 0.31;
	SPECULAR = 0.68;
	ALPHA = clamp(0.52 + 0.38*fresnel + 0.21*film + 0.08*dust,0.0,0.98);
	vec4 indirect = remnant_light(probe_position, normalize(facing) * (FRONT_FACING ? 1.0 : -1.0));
	AO = indirect.a;
	EMISSION = indirect.rgb * ALBEDO * 0.49;
}
