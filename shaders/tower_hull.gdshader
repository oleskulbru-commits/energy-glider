shader_type spatial;

#include "res://shaders/texel_density.gdshaderinc"
#include "res://shaders/tower_indirect.gdshaderinc"
#include "res://shaders/tower_dust.gdshaderinc"

uniform sampler2D albedo_tex : source_color, filter_nearest_mipmap, repeat_enable;
uniform sampler2D orm : filter_nearest_mipmap, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_nearest_mipmap, repeat_enable;
uniform vec2 uv_scale;
uniform float metal;
uniform float reflectivity;
uniform float relief;
uniform bool has_ao;
instance uniform bool bonus_relay = false;
varying vec4 indirect;
varying vec3 local_position;
varying vec3 local_normal;

void vertex() {
	local_position = VERTEX;
	local_normal = NORMAL;
	UV *= uv_scale;
	indirect = tower_indirect(bonus_relay ? CUSTOM1 : CUSTOM0);
}

void fragment() {
	vec3 finish = texture(orm, UV).rgb;
	ALBEDO = COLOR.rgb * texture(albedo_tex, UV).rgb;
	METALLIC = metal * finish.b;
	SPECULAR = reflectivity;
	ROUGHNESS = finish.g;
	NORMAL_MAP = texture(normal_tex, UV).rgb;
	NORMAL_MAP_DEPTH = relief;
	float occlusion = has_ao ? finish.r : 1.0;
	AO = occlusion * indirect.a;
	tower_dust(local_position, local_normal, ALBEDO, METALLIC, ROUGHNESS, AO);
	EMISSION = ALBEDO * indirect.rgb * occlusion;
}
