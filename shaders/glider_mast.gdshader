shader_type spatial;
render_mode cull_disabled;

#define GLIDER_MAST
varying vec3 fitting_position;

void vertex() {
	fitting_position = VERTEX;
}

// The battens reuse the mast UV islands. Locate the collars and hand grip
// in each fitting's local millimetres on the same pixel grid as the rider.
void mast_finish(vec3 position, inout vec3 colour, inout vec2 rm, float texels_per_m) {
	vec2 p = (floor(position.xy * texels_per_m) + 0.5) * (1000.0 / texels_per_m);
	float grain = sqrt(colour.g);
	float spine = 1.0 - smoothstep(45.0, 59.0, abs(p.x));
	float joint = min(min(abs(p.y - 33.0), abs(p.y - 399.0)), min(abs(p.y - 460.0), abs(p.y - 771.0)));
	joint = min(joint, min(abs(p.y - 832.0), abs(p.y - 1172.0)));
	float neck = (1.0 - smoothstep(17.0, 28.0, joint)) * spine;
	float band = (1.0 - smoothstep(3.0, 7.5, joint)) * spine;
	float grip = step(187.0, -p.x) * step(-p.x, 706.0) * step(1021.0, p.y) * step(p.y, 1140.0);
	vec3 alloy = mix(vec3(0.040, 0.053, 0.069), vec3(0.105, 0.120, 0.145), neck);
	alloy = mix(alloy, vec3(0.145, 0.149, 0.14), smoothstep(0.106, 0.355, grain) * 0.66);
	alloy = mix(alloy, vec3(0.022, 0.029, 0.036), grip);
	alloy = mix(alloy, vec3(0.70, 0.359, 0.074), band * 0.92);
	colour = alloy * (0.81 + grain * 0.78);
	rm = vec2(0.415 + grip * 0.338 + (rm.x - 0.5) * 0.076, mix(0.69, 0.02, grip));
}

#include "glider_sand.gdshaderinc"
