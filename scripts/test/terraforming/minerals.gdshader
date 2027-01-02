shader_type spatial;

#include "res://scripts/test/terraforming/surface.gdshaderinc"
#include "res://scripts/test/terraforming/indirect.gdshaderinc"
#include "res://shaders/test/brine_reflection.gdshaderinc"
#include "res://shaders/test/old_shore.gdshaderinc"

uniform sampler2D grain : repeat_enable, filter_nearest_mipmap;
uniform sampler2D crust : source_color, repeat_enable, filter_nearest_mipmap;
uniform sampler2D fines : source_color, repeat_enable, filter_nearest_mipmap;
uniform sampler2D crust_surface : repeat_enable, filter_nearest_mipmap;
uniform sampler2D fines_surface : repeat_enable, filter_nearest_mipmap;
uniform float waterline;
uniform bool saline;
varying vec3 pos;
varying vec3 face;

void vertex() {
	probe_position = remnant_position(VERTEX);
	pos = VERTEX;
	face = NORMAL;
}

// Project a shelf onto the closest flat or 45-degree plane. On an
// overhang the old XZ projection could collapse a whole face to a line.
// A single discrete projection preserves crisp nearest-filtered grains.
vec2 shelf_metres(vec3 p) {
	vec3 f = cross(dFdx(p),dFdy(p));
	vec3 a = abs(f);
	float peak = max(max(a.x,a.z),a.y);
	float low = min(min(a.x,a.z),a.y);
	if ((a.x+a.y+a.z-low) * 0.70710678 > peak) {
		if (a.x == low) return vec2(p.x,(p.z-sign(f.z*f.y)*p.y)*0.70710678);
		if (a.z == low) return vec2(p.z,(p.x-sign(f.x*f.y)*p.y)*0.70710678);
		return vec2((p.x-sign(f.x*f.z)*p.z)*0.70710678,p.y);
	}
	if (a.y == peak) return p.xz;
	return a.x > a.z ? p.zy : p.xy;
}

void fragment() {
	// Keep sediment and faults aligned across adjoining pours and broken ends.
	vec3 n = normalize(face);
	vec2 xy = abs(n.x) > abs(n.z) ? pos.zy : pos.xy;
	if (abs(n.y) > 0.71) {
		xy = pos.xz;
	}
	// Civil works use the panel and barrel unwraps, measured in metres.
	bool cast_wall = UV2.x < 0.5;
	bool crystal = UV2.x >= 1.5 && UV2.x < 2.5;
	float rate = cast_wall ? PROP_TEXELS_PER_M : WORLD_TEXELS_PER_M;
	vec2 metres = crystal ? shelf_metres(pos) : UV;
	vec2 px = metres * rate;
	vec2 uv = px / vec2(textureSize(crust, 0));
	vec2 clay_uv = px / vec2(textureSize(fines, 0));
	vec4 salt = texture(crust, uv);
	vec4 mud = texture(fines, clay_uv);
	vec4 crystals = texture(crust_surface, uv);
	vec4 clay = texture(fines_surface, clay_uv);
	float grit = texture(grain, px / vec2(textureSize(grain, 0))).r;
	float broad = texture(grain, xy * 0.014).r;
	float scar = 0.37 * grit + 0.41 * broad + 0.22 * mud.a;
	vec3 base = pow(COLOR.rgb, vec3(2.2));
	vec3 chalk = (salt.rgb * 1.88 + vec3(0.14, 0.13, 0.12)) * (0.63 + 0.46 * salt.a + 0.23 * grit);
	float chalk_mix = crystal ? 1.0 : 0.0;
	float rough = 0.88;
	float occlusion = 1.0;
	float wet = 0.0;
	vec3 sky_light = vec3(0.0);
	if (UV2.x >= 2.5) {
		// UV2.y is distance in metres to the nearest bank. Concentric washes
		// of different salts cling to the foreshore as each cell dries out.
		float deposit = COLOR.a - 0.47 + (scar - 0.49) * 1.16 + (broad - 0.5) * 0.49;
		if (deposit < 0.0) {
			discard;
		}
		float d = UV2.y + (broad - 0.5) * 3.2 + (scar - 0.5) * 2.6;
		float band = 0.5 + 0.5 * cos(d * 5.3);
		float rim = 1.0 - smoothstep(0.45, 3.9, min(d + 0.88 * band, deposit * 39.0));
		float bloom = smoothstep(0.46, 0.67, scar + 0.044 * band);
		base *= (0.41 + 0.49 * mud.a + 0.49 * scar + 0.22 * salt.a);
		chalk_mix = clamp(0.84 * rim + 0.56 * bloom, 0.0, 1.0);
		base = mix(base, chalk, chalk_mix);
		base *= 0.69 + 0.31 * smoothstep(-0.15, 0.59, d);
		rough = mix(0.39, 0.9, max(rim, bloom));
		// Each cell retains a different amount of water. Keep the chalk
		// shelves dry and break the mirror around emergent mud islands.
		float fill = clamp((UV2.x - 3.0) / 0.36, 0.0, 1.0);
		wet = smoothstep(0.16, 0.57, fill + 0.70 * (0.48 - broad) + 0.38 * (0.48 - scar));
		wet *= (1.0 - rim) * smoothstep(0.0, 0.18, deposit);
		base = mix(base, base * vec3(0.24, 0.39, 0.44), wet);
		rough = mix(rough, 0.29, wet);
		if (sky_ready && wet > 0.0 && -VERTEX.z < 210.0) {
			vec3 world = (MODEL_MATRIX * vec4(pos, 1.0)).xyz;
			vec2 cell = (floor(world.xz * rate) + 0.5) / rate;
			float weight;
			vec3 mirror = reflected_sky(cell, world.y, CAMERA_POSITION_WORLD, grit,
					max(length(dFdx(world.xz)), length(dFdy(world.xz))), weight);
			weight *= wet * (1.0 - smoothstep(89.0, 210.0, -VERTEX.z));
			sky_light = mirror * weight;
			base *= 1.0 - weight;
		}
	} else if (UV2.x >= 1.5) {
		base *= 0.44 + 0.69 * chalk + 0.25 * grit;
		occlusion = UV2.y;
	} else {
		// Vertical iron leaching, lifted slurry seams, and remnants of the
		// old waterline. The broken aggregate has no formwork lines.
		float runs = texture(grain, xy * vec2(0.049, 0.0021)).r;
		float drip = texture(grain, xy * vec2(0.094, 0.008)).r;
		float wall = 1.0 - abs(n.y);
		float y = pos.y + (scar - 0.5) * 1.23;
		float level = waterline;
		float below = 1.0 - smoothstep(level - 0.3, level, y);
		float bloom = saline ? brine_rims(pos.y,level,grit) : old_shore(pos.y - level, scar);
		float rust = smoothstep(0.48, 0.67, 0.57*runs + 0.26*drip + 0.17*scar);
		base *= 0.13 + 0.78*scar + 0.61*mud.a + 0.19*grit;
		float streak = smoothstep(0.38,0.68,runs + (grit - 0.5) * 0.26);
		base *= 1.0 - wall * (1.0 - streak) * 0.32;
		if (UV2.x < 0.5) {
			vec2 grid = (floor(xy * rate) + 0.5) / rate;
			vec2 seam = abs(fract(grid / vec2(4.05,1.56) + 0.5) - 0.5);
			float course = 1.0 - smoothstep(0.0, 0.036, min(seam.x, seam.y));
			float fade = 1.0 - smoothstep(60.0, 165.0, length(VERTEX));
			base *= 1.0 - 0.29 * course * wall * fade;
			// Paired form-tie sockets inside each poured section.
			vec2 tie = (seam - vec2(0.12,0.19)) * vec2(4.05,1.56);
			float hole = 1.0 - smoothstep(0.047,0.089,length(tie));
			base *= 1.0 - hole * wall * fade * 0.64;
			base = mix(base, vec3(0.29,0.088,0.032) * (0.52 + grit), rust * wall * 0.72);
		} else {
			base *= 0.31 + 1.12 * salt.a;
		}
		base *= 1.0 - 0.34 * below;
		base *= 0.66 + 0.34 * smoothstep(-0.18, 4.3, y);
		chalk_mix = (0.55 * bloom + 0.4 * below * scar) * (saline ? 1.0 : 0.69);
		base = mix(base, chalk, chalk_mix);
		float dust = (1.0 - smoothstep(0.0, 1.65, y)) * 0.61 + max(n.y, 0.0) * scar * 0.39;
		base = mix(base, saline ? chalk : vec3(0.42,0.148,0.052) * (0.5 + grit), dust);
		occlusion = UV2.y;
	}
	vec4 surface = mix(clay, crystals, chalk_mix);
	NORMAL = mapped_normal(NORMAL, VERTEX, metres, (surface.rg - 0.5) * (cast_wall ? 0.85 : 1.12) * (1.0 - wet));
	SPECULAR = 0.5 * (1.0 - wet);
	rough += (surface.b - 0.75) * 0.36;
	occlusion *= surface.a;
	ALBEDO = base * occlusion;
	ROUGHNESS = clamp(rough + (grit - 0.5) * 0.22, 0.23, 1.0);
	vec4 indirect = remnant_light(probe_position, n);
	AO = occlusion * indirect.a;
	EMISSION = indirect.rgb * ALBEDO + sky_light;
}
