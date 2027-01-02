// The only continuous texture is radiance in space. Surface maps use
// nearest mipmaps and have their own measured texel grid.
uniform sampler3D light_field : filter_linear, repeat_disable;
uniform vec3 probe_origin;
uniform vec3 probe_spacing;
uniform vec3 left_offset;
uniform vec3 right_offset;
uniform vec2 gap_edges = vec2(-1.0,1.0);
// Three sluices on each bank. Each entry stores the present XZ position
// and the YZ displacement from the baked layout.
uniform bool has_gates = false;
uniform vec4 gate_offsets[6];
varying vec3 probe_position;
uniform vec3 works_sky;
uniform vec3 works_salt;
uniform vec3 bed_reflectance;

vec3 remnant_position(vec3 p) {
	// The vault ends move with opposite sides of the actual fracture.
	vec3 shifted = p - mix(left_offset, right_offset, smoothstep(gap_edges.x,gap_edges.y,p.x));
	if (has_gates) {
		int side = p.x < 0.0 ? 0 : 3;
		for (int i = 0; i < 3; i++) {
			vec4 gate = gate_offsets[side + i];
			float weight = 1.0 - smoothstep(10.0,24.0,distance(p.xz,gate.xy));
			shifted.yz -= weight * gate.zw;
		}
	}
	return shifted;
}

// R/G hold open sky and exposed ground. B/A store the corresponding
// reflected flux at 3x scale. Keep the directional sun and shadows live.
vec4 remnant_light(vec3 p, vec3 face_normal) {
	vec3 probe = (p - probe_origin) / probe_spacing + face_normal * 0.74;
	vec3 coords = (probe + 0.5) / vec3(textureSize(light_field, 0));
	vec4 transport = textureLod(light_field, coords, 0.0);
	float sky_weight = 0.5 + 0.5 * face_normal.y;
	float exposure = mix(transport.g, transport.r, sky_weight);
	float reach = 1.0 / (1.0 + max(p.y,0.0) * 0.052);
	vec3 sky = works_sky * (transport.r * sky_weight + transport.b / 3.0);
	vec3 bed = works_salt * bed_reflectance * reach;
	vec3 bounce = bed * (transport.g * (1.0 - sky_weight) + transport.a / 3.0);
	return vec4(sky + bounce, mix(0.47,1.0,exposure));
}
