shader_type spatial;

#include "res://shaders/texel_density.gdshaderinc"
#include "res://shaders/tower_indirect.gdshaderinc"
#include "res://shaders/tower_dust.gdshaderinc"

// Shared finish for the service bays, radar and its distant silhouette.
uniform sampler2D steel : source_color, filter_nearest_mipmap, repeat_enable;
uniform sampler2D stencils : filter_nearest_mipmap, repeat_disable;
uniform float texels_per_metre = WORLD_TEXELS_PER_M;
uniform bool has_deck_wear = false;
uniform sampler2D deck_wear : filter_nearest_mipmap, repeat_disable;
instance uniform int relay_number = 0;
uniform bool tower_bake = false;
// Solis has its own gate and work light transfer.
instance uniform bool solis_bake = false;
instance uniform vec3 gate_sky = vec3(0.0);
instance uniform vec3 gate_ground = vec3(0.0);
varying vec4 indirect_light;
varying vec3 local_position;
varying vec3 local_normal;

void vertex() {
	local_position = VERTEX;
	local_normal = NORMAL;
	indirect_light = vec4(0.0, 0.0, 0.0, 1.0);
	// The original Solis transfer covers the room and fades out along the
	// apron. All other exterior corners have a zero gate weight.
	if (solis_bake && (COLOR.a > 0.5 || dot(CUSTOM0, CUSTOM0) > 0.0)) {
		// Decode before interpolation. R/G see sky and sand through the gate.
		// B/A hold only the reflected light from the white and blue fixtures.
		vec4 bounce = CUSTOM0 * CUSTOM0;
		indirect_light.rgb = gate_sky * bounce.r * 0.55 + gate_ground * bounce.g * 0.38
				+ vec3(0.105, 0.18, 0.29) * bounce.b + vec3(0.018, 0.045, 0.11) * bounce.a;
	} else if (tower_bake) {
		indirect_light = tower_indirect(solis_bake || relay_number < 0 ? CUSTOM1 : CUSTOM0);
	}
	// The two red enamel paints become teal on B+ sites. Keep the bare metals,
	// white markings, hazard stripes and warm entrance lamps unchanged.
	if (relay_number < 0 && COLOR.r > 0.4 && COLOR.g < COLOR.r * 0.23) {
		COLOR.rgb = COLOR.r > 0.6 ? vec3(0.032, 0.396, 0.474) : vec3(0.025, 0.269, 0.343);
	}
}

vec3 markings(vec2 uv) {
	// Keep the gradients from the continuous plate across the cell boundary.
	vec2 dx = dFdx(uv);
	vec2 dy = dFdy(uv);
	vec2 p = uv * 256.0 - vec2(40.0, 47.0);
	if (abs(p.x) < 29.0 && p.y > -39.0 && p.y < -26.0) {
		// The header row carries UPGRADE, HOME and BONUS at 80 texel intervals.
		uv.x += (relay_number < 0 ? 160.0 : (relay_number == 0 ? 80.0 : 0.0)) / 256.0;
	} else if (abs(p.x) < 32.0 && abs(p.y) < 22.0) {
		bool right = p.x >= 0.0;
		// Cells 10 and 11 carry the B+ insignia of a bonus tower.
		int digit = relay_number < 0 ? (right ? 11 : 10) : (right ? relay_number % 10 : relay_number / 10);
		vec2 cell = vec2(float(digit % 6) * 32.0, 144.0 + float(digit / 6) * 48.0);
		uv = (cell + vec2(p.x + (right ? 0.0 : 32.0), p.y + 24.0)) / 256.0;
	}
	return textureGrad(stencils, uv, dx, dy).rgb;
}

void fragment() {
	vec3 n = normalize(local_normal);
	vec3 w = n * n;
	w *= w;
	w /= max(0.001, w.x + w.y + w.z);
	// On the shared hangar mesh, exterior panels have zero vertex alpha.
	// They retain the outdoor scale even where they meet the finer interior.
	float density = mix(WORLD_TEXELS_PER_M, texels_per_metre, COLOR.a);
	vec3 p = local_position * (density / float(textureSize(steel, 0).x));
	p.y = -p.y;
	vec3 alloy = texture(steel, p.zy).rgb * w.x + texture(steel, p.xz).rgb * w.y + texture(steel, p.xy).rgb * w.z;
	vec3 ink = markings(UV);
	// UV2 contains the finish and short-range occlusion baked in Blender.
	float metal = min(UV2.x, 1.0);
	float ao = UV2.y;
	float rust = smoothstep(0.055, 0.23, alloy.r - alloy.b) * metal;
	float chip = (1.0 - smoothstep(0.16, 0.44, alloy.g)) * metal;
	vec3 paint = mix(COLOR.rgb, vec3(0.98, 0.865, 0.616), ink.r);
	paint = mix(paint, vec3(0.024, 0.036, 0.042), ink.b);
	paint = mix(paint, vec3(0.172, 0.149, 0.128), chip * 0.78);
	paint = mix(paint, vec3(0.268, 0.075, 0.024), rust * 0.72);
	float dust = (0.09 * max(0.0, n.y) + 0.16 * (1.0 - smoothstep(0.1, 1.8, local_position.y))) * alloy.r;
	ALBEDO = mix(paint * (0.65 + 0.59 * alloy), vec3(0.56, 0.295, 0.146), dust) * ao;
	METALLIC = 0.42 * metal * (1.0 - rust);
	ROUGHNESS = mix(0.56, 0.91, max(rust, 1.0 - metal));
	EMISSION = COLOR.rgb * max(0.0, UV2.x - 1.0) * 2.3 + vec3(0.15, 0.105, 0.05) * ink.r * ao;
	if (has_deck_wear) {
		// The 1024-square wear map covers 20 metres, aligned with the deck plates.
		vec2 deck_uv = vec2(-local_position.z, local_position.x) * 0.05 + 0.5;
		vec3 wear = texture(deck_wear, deck_uv).rgb;
		float deck = (1.0 - smoothstep(0.035, 0.18, abs(local_position.y)))
				* smoothstep(0.32, 0.9, n.y) * (1.0 - step(1.01, UV2.x))
				* (1.0 - smoothstep(0.47, 0.5, max(abs(deck_uv.x - 0.5), abs(deck_uv.y - 0.5))));
		wear *= deck;
		ALBEDO = mix(ALBEDO, vec3(0.32, 0.36, 0.39) * ao, wear.b);
		ALBEDO = mix(ALBEDO, vec3(0.51, 0.167, 0.057) * (0.68 + 0.61 * alloy.r) * ao, wear.r);
		ALBEDO *= 1.0 - wear.g * 0.83;
		ROUGHNESS = mix(mix(ROUGHNESS, 0.96, wear.r), 0.29, wear.g);
		METALLIC *= 1.0 - wear.r;
	}
	AO = indirect_light.a;
	// Leave the deck, launch plates and guide strips clear.
	bool exposed = !solis_bake || (COLOR.a < 0.5 && n.y < 0.5);
	if (tower_bake && exposed && UV2.x <= 1.0 && ink.r < 0.01 && ink.b < 0.01) {
		tower_dust(local_position, n, ALBEDO, METALLIC, ROUGHNESS, AO);
	}
	if (solis_bake && COLOR.a > 0.5) {
		// Cut open-sky fill under the roof, with a gradual return across the apron.
		float shelter = smoothstep(-13.1, -7.9, local_position.x);
		AO = mix(1.0, 0.024, shelter);
		ALBEDO *= mix(vec3(1.0), vec3(0.4, 0.54, 0.66), shelter);
		ROUGHNESS *= mix(1.0, 0.73, shelter);
		// Cold work tubes and blue guide strips. Keep the sign and amber indicators.
		if (UV2.x > 1.3 && COLOR.b > 0.9) {
			EMISSION *= COLOR.r > 0.5 ? vec3(4.0, 5.1, 6.4) : vec3(0.2, 1.65, 1.45);
		}
	}
	EMISSION += ALBEDO * indirect_light.rgb;
}
