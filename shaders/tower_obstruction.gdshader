shader_type spatial;

uniform vec4 lens_color : source_color;
uniform vec4 lamp_color : source_color;
uniform float peak_energy;
uniform float lens_roughness;

void fragment() {
	// One short flash every two seconds. TIME keeps all mast lights and LODs in phase.
	float t = mod(TIME, 2.0);
	float flash = smoothstep(0.0, 0.10, t) * (1.0 - smoothstep(0.40, 0.65, t));
	ALBEDO = lens_color.rgb * COLOR.rgb;
	ROUGHNESS = lens_roughness;
	EMISSION = lamp_color.rgb * (peak_energy * flash);
}
