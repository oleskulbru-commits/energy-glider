shader_type spatial;

// All moving parts share one opaque surface per assembly. UV.x is the part
// number, UV2 is the offset in metres from the gun axis or optical centre.
uniform mat3 metres_to_local;
uniform vec3 signal_color;
// Charge, residual heat, shaft angle or tube number, kick (-1 on death).
// Slot zero is reserved for terrain bounce on the armour surface.
instance uniform vec4 mechanism : instance_index(1) = vec4(0.0);

varying vec3 glow;
varying vec3 finish;

void vertex() {
	int part = int(round(UV.x));
	float power = mechanism.x;
	float heat = mechanism.y;
	float pulse = 0.77 + 0.23 * sin(TIME * 16.0);
	float light = 0.0;
	vec3 delta = vec3(0.0);
	finish = vec3(0.034, 0.031, 0.029);
	if (part <= 2) {
		// Paired pupils move together behind the lip of the dark lens.
		float t = TIME + mechanism.z;
		if (UV.y > 0.5) {
			delta.xy = (1.0 - power) * vec2(0.024 * sin(t * 1.61), 0.014 * sin(t * 2.24));
		}
		light = (part == 1 ? 1.5 : 4.0) + power * pulse * 6.5;
	} else if (part == 3) {
		light = 0.26 + power * pulse * 6.0;
	} else if (part <= 6) {
		float c = cos(mechanism.z);
		float s = sin(mechanism.z);
		mat2 spin = mat2(vec2(c, s), vec2(-s, c));
		delta.xy = spin * UV2 - UV2;
		delta.z = -0.046 * max(mechanism.w, 0.0);
		mat3 axes = mat3(normalize(metres_to_local[0]), normalize(metres_to_local[1]), normalize(metres_to_local[2]));
		vec3 n = transpose(axes) * NORMAL;
		NORMAL = axes * vec3(spin * n.xy, n.z);
		finish *= part == 6 ? 0.09 : (part == 4 ? 1.75 : 3.6);
		light = part == 6 ? 0.0 : heat * heat * (part == 5 ? 0.74 : 0.11);
	} else if (part == 7) {
		// The inner edges slide in, leaving the outer edges inside the bezel.
		delta.xy = -UV2 * (1.0 - smoothstep(0.11, 0.20, length(UV2))) * power * 0.54;
		finish *= 3.1;
		light = 0.35 * power;
	} else if (part == 8) {
		light = 0.98 + 11.0 * power + 5.0 * heat;
	} else if (part == 9) {
		light = 0.18 + 2.3 * power * pulse + 1.6 * heat;
	} else {
		bool selected = part - 10 == int(round(mechanism.z));
		light = 0.24 + (selected ? 6.0 * power * pulse : 0.0);
	}
	VERTEX += metres_to_local * delta;
	vec3 color = part == 2 ? mix(signal_color, vec3(1.0), 0.74) : signal_color;
	glow = color * light * (mechanism.w < 0.0 ? 0.04 : 1.0);
}

void fragment() {
	ALBEDO = finish;
	ROUGHNESS = 0.41;
	METALLIC = 0.58;
	EMISSION = glow;
}
