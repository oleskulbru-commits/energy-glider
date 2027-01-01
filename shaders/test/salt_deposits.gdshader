shader_type spatial;

#include "res://shaders/test/terrain_normals.gdshaderinc"
#include "res://shaders/test/salt_light.gdshaderinc"

// Salt on steel uses the finer prop grid. Both finishes use the same
// world-space high-water datum, independent of the mesh's scale.
uniform sampler2D salt_color : source_color, repeat_enable, filter_nearest_mipmap;
uniform sampler2D salt_surface : repeat_enable, filter_nearest_mipmap;
uniform sampler2D mud_color : source_color, repeat_enable, filter_nearest_mipmap;
uniform sampler2D stencils : hint_default_black, repeat_disable, filter_nearest_mipmap;
uniform float texels_per_metre;
uniform float high_water;
uniform bool industrial = false;
// Gauges sample three sectors. The larger platforms also sample the wet
// fraction independently along the intake and the two banks.
instance uniform vec3 bed_tones = vec3(2.0);
instance uniform vec3 bed_wetness = vec3(-1.0);
varying vec3 location;
varying vec3 face_normal;
varying float above_base;

void vertex() {
	location = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	face_normal = MODEL_NORMAL_MATRIX * NORMAL;
	above_base = VERTEX.y * length(MODEL_MATRIX[1].xyz);
	vec4 regions = salt_regions(-location.x);
	// Decode the square-root transfer before interpolating across a face.
	vec4 transfer = CUSTOM0 * CUSTOM0;
	vec3 tones = industrial ? bed_tones : INSTANCE_CUSTOM.xyz * 4.0;
	mat3 bed = mat3(bed_color(tones.x), bed_color(tones.y), bed_color(tones.z));
	vec3 bounce = salt_bounce(regions);
	vec3 weights = transfer.gba;
	vec3 reflected = vec3(0.0);
	if (industrial && bed_wetness.x >= 0.0) {
		vec3 pool = transfer.gba * bed_wetness;
		vec3 brine = works_salt * vec3(0.38, 0.78, 1.18) + works_sky * 0.36;
		weights -= pool;
		reflected = brine * dot(pool, vec3(1.0));
	}
	reflected += bounce * (bed * weights);
	float open = dot(transfer.gba, vec3(1.0));
	if (industrial) {
		vec3 steel_sky = works_sky * mix(vec3(1.0), vec3(0.63, 0.89, 1.16), regions.y);
		indirect.rgb = steel_sky * transfer.r + reflected;
		indirect.a = clamp(0.18 + 0.87 * transfer.r + 0.38 * open, 0.18, 1.0);
	} else {
		// Exposed caps see sky. Recesses gather the reflected bed and
		// retain a cool half-light under the projecting garden shelves.
		float cap = max(0.0, face_normal.y);
		float access = clamp(transfer.r + open, 0.0, 1.0);
		float toe = 1.0 - smoothstep(0.0, 0.58, above_base);
		vec3 sky = works_sky * (transfer.r * (0.38 + 0.44 * cap));
		float shelter = 1.0 - transfer.r;
		float garden = regions.z * shelter;
		reflected *= mix(vec3(1.0), vec3(0.54, 0.90, 1.54), garden);
		indirect.rgb = (sky + reflected) * (1.0 - 0.80 * toe);
		indirect.a = mix(0.16, 1.0, access) * (1.0 - 0.48 * toe);
		indirect.a *= 1.0 - 0.12 * shelter - 0.34 * garden;
	}
}

vec4 scan(sampler2D source, vec3 uv, vec3 w) {
	return texture(source, uv.zy) * w.x + texture(source, uv.xz) * w.y + texture(source, uv.xy) * w.z;
}

void fragment() {
	vec3 n = normalize(face_normal);
	vec3 w = n * n;
	w *= w;
	w /= max(0.001, w.x + w.y + w.z);
	vec3 uv = location * (texels_per_metre / float(textureSize(salt_color, 0).x));
	uv.yz *= -1.0;
	vec4 salt = scan(salt_color, uv, w);
	vec4 grains = scan(salt_surface, uv, w);
	vec4 mud = scan(mud_color, uv, w);
	float grain = 0.62 * salt.a + 0.38 * mud.a;
	float line = location.y - high_water + (grain - 0.5) * 0.26;
	float tide = 1.0 - smoothstep(0.075, 0.21, abs(line));
	float submerged = 1.0 - smoothstep(-0.14, 0.03, line);
	vec3 chalk = (salt.rgb * vec3(1.97, 1.99, 2.04) + vec3(0.14, 0.14, 0.13))
			* (0.55 + 0.55 * grains.a);
	float coat;
	if (industrial) {
		// UV2 carries metal content and short-range occlusion baked on the assembly.
		// The same scans that texture the pan break up the paint and high-water crust.
		float metal = UV2.x;
		float cavity = 1.0 - UV2.y;
		float concrete = 1.0 - smoothstep(0.0, 0.12, metal);
		float ledge = max(0.0, n.y);
		float shelter = max(0.0, dot(n.xz, vec2(0.88, 0.47)));
		vec3 ink = texture(stencils, UV).rgb;
		vec3 paint = mix(COLOR.rgb, vec3(0.91, 0.82, 0.59), ink.r);
		paint = mix(paint, vec3(0.84, 0.11, 0.023), ink.g);
		paint = mix(paint, vec3(0.021, 0.029, 0.036), ink.b);
		float wear = grain + 0.53 * (mud.a - 0.5) + 0.19 * cavity + 0.055 * submerged;
		float rust = smoothstep(0.51, 0.68, wear) * metal;
		vec3 oxide = mud.rgb * vec3(0.89, 0.34, 0.12);
		// Chip the topcoat and stencils together on exposed faces.
		float chip = smoothstep(0.51, 0.62, salt.a + 0.53 * (grains.g - 0.5));
		paint = mix(paint, vec3(0.18, 0.16, 0.14), 0.73 * chip * metal);
		paint = mix(paint * (0.72 + 0.46 * mud.a), oxide, rust * 0.86);
		float mineral = smoothstep(0.38, 0.75, salt.a + 0.18 * shelter + 0.34 * cavity);
		float edge = abs(line + (mud.a - 0.5) * 0.33);
		float rim = (1.0 - smoothstep(0.024, 0.14 + 0.19 * mineral, edge)) * (0.37 + 0.55 * mineral);
		float residue = submerged * (0.06 + 0.29 * mineral + 0.16 * concrete);
		coat = max(rim, residue + ledge * mineral * (0.095 + 0.20 * concrete));
		if (bed_wetness.x >= 0.0) {
			// Crust catches on concrete toes and the lee of the intake.
			float foot = above_base + (0.5 - grain) * 0.79 + (grains.g - 0.5) * 0.24;
			float bank = 1.0 - smoothstep(-0.09, 0.12, foot - 0.22 - 0.21 * concrete - 0.18 * shelter);
			coat = max(coat, bank * (0.54 + 0.41 * mineral));
			chalk *= 1.0 + bank * 0.52;
		}
		ALBEDO = mix(paint, chalk * (0.69 + 0.32 * rim), coat) * UV2.y;
		METALLIC = metal * 0.52 * (1.0 - coat) * (1.0 - rust);
		ROUGHNESS = mix(0.52, 0.94, max(concrete, max(rust, coat)));
	} else {
		// Pale caps break away to reveal iron-rich, undercut beds.
		float h = location.y + 0.49 * (grain - 0.5) + 0.16 * sin(location.x * 1.02 + location.z * 0.62);
		float band = smoothstep(0.58, 0.96, sin(h * 10.2 + 0.27 * location.z) + 0.28 * sin(h * 5.1));
		float shelf = 0.43 + 0.46 * n.y + 0.31 * grain - 0.43 * UV.y;
		coat = max(tide, smoothstep(0.18, 0.83, shelf + 0.26 * band));
		vec3 clay = mud.rgb * mix(vec3(1.01, 0.73, 0.59), vec3(1.14, 0.51, 0.29), UV.y);
		vec3 mineral = mix(clay, chalk * vec3(1.12, 1.03, 0.95), coat);
		float foot = smoothstep(0.0, 0.46, above_base);
		ALBEDO = mineral * UV.x * mix(0.78, 1.03, foot) * (1.0 + 0.23 * tide);
		ALBEDO *= 0.52 + 0.48 * indirect.a;
		// Pulverised salt along the cut scatters the return from below.
		float undercut = 1.0 - smoothstep(-0.48, 0.21, n.y);
		ALBEDO = mix(ALBEDO, vec3(dot(ALBEDO, vec3(0.24, 0.68, 0.08))), 0.55 * undercut);
		ROUGHNESS = mix(0.88, 0.65, coat);
	}
	AO = indirect.a;
	EMISSION = ALBEDO * indirect.rgb;
	vec2 rg = (grains.rg - 0.5) * (0.26 + 0.84 * coat);
	vec3 bump = w.x * vec3(0.0, -rg.y, -rg.x) + w.y * vec3(rg.x, 0.0, -rg.y)
			+ w.z * vec3(rg.x, -rg.y, 0.0);
	NORMAL = mat3(VIEW_MATRIX) * surface_relief(n, bump);
	SPECULAR = 0.18;
}
