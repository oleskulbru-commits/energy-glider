shader_type spatial;
render_mode specular_schlick_ggx;

#include "res://scripts/test/terraforming/surface.gdshaderinc"
#include "res://scripts/test/terraforming/indirect.gdshaderinc"
#include "res://shaders/test/old_shore.gdshaderinc"
uniform sampler2D finish : source_color, repeat_enable, filter_nearest_mipmap;
uniform sampler2D steel_normal : hint_normal, repeat_enable, filter_nearest_mipmap;
uniform sampler2D soil_surface : repeat_enable, filter_nearest_mipmap;
uniform bool saline;
uniform float waterline;
uniform sampler2D orm : repeat_enable, filter_nearest_mipmap;
uniform sampler2D grain : repeat_enable, filter_nearest_mipmap;

uniform float age : hint_range(0.0, 1.0);
uniform bool reservoir;
uniform vec2 scour_axis;
uniform vec2 cable_wind;
varying vec3 local;
varying vec3 facing;

void vertex() {
	probe_position = remnant_position(VERTEX);
	local = VERTEX;
	facing = NORMAL;
	if (COLOR.a < 0.999) {
		float phase = dot(VERTEX.xz, vec2(0.14, 0.09)) + age * 12.0;
		float gust = sin(TIME * 1.64 + phase) + 0.36 * sin(TIME * 3.25 + phase * 1.72);
		VERTEX.xz += cable_wind * ((1.0 - COLOR.a) * gust * 0.19);
	}
}

void fragment() {
	// UVs are in metres. UV2 carries the surface family and baked shelter.
	bool stone = UV2.x >= 2.5;
	bool wood = UV2.x >= 0.5 && UV2.x < 1.5;
	float rate = (wood || stone) ? WORLD_TEXELS_PER_M : PROP_TEXELS_PER_M;
	vec2 px = UV * rate;
	vec2 st = px / vec2(textureSize(finish, 0));
	vec2 grain_uv = px / vec2(textureSize(grain, 0));
	vec3 c = pow(COLOR.rgb, vec3(2.2));
	vec3 face = normalize(facing);
	vec4 indirect = remnant_light(probe_position, face);
	float ao = UV2.y;
	float gloss = 0.0;
	float metal = 0.0;
	float n = texture(grain, grain_uv).r;
	float mottling = texture(grain, grain_uv * 0.23).r;
	vec2 relief = vec2(0.0);
	if (wood) {
		float knot = texture(grain, grain_uv * vec2(1.0,0.35)).r;
		float bark = texture(grain, vec2(grain_uv.x + knot * 0.014, grain_uv.y * 0.11)).r;
		float split = smoothstep(0.34, 0.4, bark);
		c *= (0.28 + 0.73 * split) * (0.28 + 1.1 * bark + 0.36 * n);
		c = mix(c, vec3(0.066,0.031,0.023), 0.72*smoothstep(0.52,0.66,knot));
		relief = vec2(bark - 0.5, n - 0.5) * vec2(0.55,0.22);
	} else if (stone) {
		vec4 aggregate = texture(soil_surface, px / vec2(textureSize(soil_surface, 0)));
		relief = (aggregate.rg - 0.5) * 1.28;
		ao *= aggregate.a;
		c *= 0.51 + 0.62 * n + 0.36 * mottling;
		gloss = 0.28 * (1.0 - aggregate.b);
	} else {
		vec3 coat = texture(finish, st).rgb;
		vec3 pbr = texture(orm, st).rgb;
		relief = (texture(steel_normal, st).rg - 0.5) * 1.44;
		float exposure = smoothstep(0.66, 0.96, indirect.a) * ao;
		float blast = max(0.0, -dot(face.xz, scour_axis)) * exposure * age;
		float wear = clamp(0.22 * age + (0.53 - mottling) * 2.1 + (0.38 - n) * 1.6 + 0.39 * blast, 0.0, 1.0);
		float flake = smoothstep(0.57,0.74,wear + (0.51 - pbr.g) * 0.43);
		bool bare = UV2.x > 1.5;
		c *= bare ? (0.66 + 0.51 * coat + 0.19*n) : (0.46 + coat * 0.91);
		c = mix(c, vec3(0.18,0.071,0.035) * (0.65 + n), (bare ? 0.33 : 0.67)*wear);
		// Use the light bake to bleach exposed paint. Gravity carries oxide
		// down adjacent panels regardless of their individual UV seams.
		float faded = (bare ? 0.035 : 0.23) * (exposure + blast) * (0.4 + mottling);
		c = mix(c, vec3(dot(c, vec3(0.34,0.55,0.11))) + vec3(0.085,0.071,0.057), faded);
		vec2 wall = abs(face.x) > abs(face.z) ? local.zy : local.xy;
		float streak = texture(grain, wall * vec2(0.086,0.0046)).r;
		float run = smoothstep(0.55,0.71,streak + (n - 0.5)*0.19) * (1.0 - abs(face.y));
		float rust = (1.0 - ao * indirect.a) * smoothstep(0.35, 0.63, mottling);
		float oxide = (run + 0.62 * rust) * (0.15 + age*0.51) * (saline ? 1.0 : 0.76);
		c = mix(c, vec3(0.235,0.068,0.024)*(0.54 + n), oxide);
		float cut = flake * smoothstep(0.43 - 0.18 * blast,0.62,n) * (1.0 - oxide);
		c = mix(c, vec3(0.09,0.05,0.035)*(0.55+coat), flake * 0.66);
		c = mix(c, vec3(0.29,0.26,0.23) * (0.6 + pbr.g), cut);
		ao *= pbr.r;
		metal = mix(bare ? 0.56 : 0.11 + pbr.b * 0.52, 0.12, flake);
		metal = mix(metal, 0.71, cut) * (1.0 - 0.68 * oxide);
		gloss = ((1.0 - pbr.g) * 0.62 + (bare ? 0.21 : 0.11)) * (1.0 - 0.63*wear) + 0.22 * cut;
	}
	// Reddish sediment catches on upward faces. A salt and sand tide line
	// wraps roots and foundations in object space, across panel seams.
	vec2 coord = (local.xz + vec2(0.29, 0.63) * local.y) * 0.058;
	float stain = texture(grain, coord).r;
	float soil = 1.0 - smoothstep(-0.22, 0.94 + 0.66 * age, local.y + 1.75 * (stain - 0.5));
	float ledge = smoothstep(0.23, 0.96, face.y) * smoothstep(0.25, 0.65, stain);
	float sand = clamp(soil * (0.21 + age * 0.28) + ledge * (0.22 + age * 0.51), 0.0, 0.78);
	vec3 powder = vec3(0.47, 0.17, 0.082) * (0.46 + 0.77 * n);
	if (saline) {
		float rings = brine_rims(local.y,waterline,n);
		sand = max(sand, rings * (0.26 + 0.41 * stain));
		powder = vec3(0.82,0.72,0.58) * (0.54 + 0.72 * n);
	} else if (reservoir) {
		float rim = old_shore(local.y - waterline, stain) * (0.31 + 0.35 * n);
		c = mix(c, vec3(0.56, 0.39, 0.26), rim);
		gloss *= 1.0 - rim;
		metal *= 1.0 - rim;
	}
	c = mix(c, powder, sand);
	NORMAL = mapped_normal(NORMAL, VERTEX, UV, relief * (1.0 - 0.48*sand));
	gloss *= 1.0 - sand;
	metal *= 1.0 - sand;
	ALBEDO = c * clamp(ao, 0.06, 1.0);
	ROUGHNESS = clamp(0.93 - gloss + (0.5 - n)*0.21, 0.24, 1.0);
	METALLIC = metal;
	AO = ao * indirect.a;
	EMISSION = indirect.rgb * ALBEDO;
}
