// The fog and the suspended sand must follow the same three openings.
uniform bool reflected_light;
uniform vec3 scattered_light;
uniform vec2 sun_slope;
uniform int shaft_count;
uniform vec4 shafts[3]; // Projected XZ, height of first sunlit surface, strength.
uniform vec2 drift;

// Scale the fog and wisps together, leaving individual grains unchanged.
const float SHAFT_INTENSITY = 0.75;
const vec2 FRINGE = vec2(-2.0, 40.0);
const vec2 GLINT = vec2(2.0, -32.0);
const float SLIT_WIDTH = 0.38;
const float SLIT_SKEW = 0.06;

float slit_scale(float high) {
	return mix(0.93, 1.13, high);
}

float shelf_fade(float y) {
	return 1.0 - smoothstep(80.0, 180.0, y);
}

// A finite penumbra lets empty fog cells skip the dust lookups entirely.
float aperture(float distance_sq, float radius) {
	float a = max(1.0 - distance_sq / (radius * radius), 0.0);
	return a * a * a;
}

// A grain and the fog at its position see the same aperture and rock shadow.
float shaft_light(vec3 p, vec2 projected, vec4 shaft) {
	vec2 delta = projected - shaft.xy;
	vec2 slit = vec2(SLIT_WIDTH * delta.x, delta.y - SLIT_SKEW * delta.x);
	float height = p.y - shaft.z;
	// Includes the outlying slit even at the widest part of the fan.
	if (dot(slit, slit) > 60.0 * 60.0 || height <= -5.0) {
		return 0.0;
	}
	// Leave space for the fog filter between the three openings.
	// The wider footprints along X keep them stable across depth slices.
	float high = smoothstep(0.0, 125.0, height);
	slit *= slit_scale(high);
	vec2 fringe = slit - FRINGE;
	vec2 glint = slit - GLINT;
	float beam = 1.94 * aperture(dot(slit, slit), 7.5);
	// Let the side rays fade at different heights above the sunlit sand.
	beam += 1.26 * aperture(dot(fringe, fringe), 7.0) * smoothstep(3.0, 37.0, height);
	beam += 1.08 * aperture(dot(glint, glint), 7.6) * smoothstep(-1.0, 24.0, height);
	// Reflected light dies away above the shelf.
	float light = reflected_light ? 1.16 * shelf_fade(p.y) : 0.64;
	return shaft.w * beam * light * (0.96 + 0.46 * high) * smoothstep(-5.0, 5.0, height);
}
